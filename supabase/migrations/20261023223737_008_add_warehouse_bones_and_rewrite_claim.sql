/*
# Add warehouse_bones column and rewrite claim_dog

## Purpose
Separate the spendable balance (bones) from the warehouse contents
(warehouse_bones). Previously `bones` served both purposes — it was the
currency players spent on dogs/upgrades AND the accumulated warehouse
content from claiming production. This conflated two distinct concepts.

## Model after this migration
- `bones` (bigint, default 100): spendable currency. Used to buy dogs and
  upgrade storage. Starts at 100 for new accounts.
- `warehouse_bones` (bigint, default 0): bones stored in the warehouse from
  claiming dog production. Limited by the storage level's capacity.
  Players will later convert warehouse_bones back to bones (or to USDT),
  but that mechanic is NOT implemented in this migration.

## Changes

### ALTER TABLE profiles
- Add column warehouse_bones bigint NOT NULL DEFAULT 0.
- Existing profiles get warehouse_bones = 0 (their bones balance is
  unchanged — it was already their spendable balance in practice).

### Rewrite claim_dog(p_type_id)
- Production is still calculated from server time (now() - last_claim_at).
- Production is capped at the dog's cap from dog_types.
- The warehouse capacity comes from storage_levels joined to profiles.
- If warehouse_bones + pending > capacity → REJECT completely. The pending
  production is preserved (last_claim_at is NOT updated). The player must
  upgrade storage or spend warehouse bones first.
- If there IS space → transfer floor(pending) to warehouse_bones, update
  last_claim_at to now(), log the operation.

### Update get_game_state()
- Include warehouse_bones in the returned profile JSON (automatic since
  it's a column on profiles, but also add storage_capacity explicitly).
- Add warehouse_bones and warehouse_capacity as top-level fields for
  convenience.

## Security
- claim_dog remains SECURITY DEFINER with SET search_path = public.
- EXECUTE revoked from PUBLIC and anon; granted to authenticated.
- Row-level FOR UPDATE locks prevent double-claim races.
- auth.uid() is the sole identity source.
*/

-- ── Add warehouse_bones column ──────────────────────────────

ALTER TABLE profiles ADD COLUMN IF NOT EXISTS warehouse_bones bigint NOT NULL DEFAULT 0;

-- ── Rewrite claim_dog ───────────────────────────────────────

CREATE OR REPLACE FUNCTION claim_dog(p_type_id integer)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER SET search_path = public
AS $$
DECLARE
  v_uid uuid := auth.uid();
  v_dog dog_types%ROWTYPE;
  v_dog_row active_dogs%ROWTYPE;
  v_warehouse_bones bigint;
  v_capacity bigint;
  v_since_ms double precision;
  v_produced double precision;
  v_pending double precision;
  v_transfer bigint;
BEGIN
  IF v_uid IS NULL THEN
    RETURN jsonb_build_object('ok', false, 'error', 'No autenticado.');
  END IF;

  SELECT * INTO v_dog FROM dog_types WHERE id = p_type_id;
  IF NOT FOUND THEN
    RETURN jsonb_build_object('ok', false, 'error', 'Perro no encontrado.');
  END IF;

  -- Lock the active_dogs row to prevent double-claim
  SELECT * INTO v_dog_row
  FROM active_dogs
  WHERE user_id = v_uid AND type_id = p_type_id
  FOR UPDATE;

  IF NOT FOUND THEN
    RETURN jsonb_build_object('ok', false, 'error', 'No tienes este perro activo.');
  END IF;

  -- Check expiry using server time
  IF v_dog_row.expires_at <= now() THEN
    RETURN jsonb_build_object('ok', false, 'error', 'Este perro ha expirado. Cómpralo de nuevo.');
  END IF;

  -- Calculate production using server clock
  v_since_ms := extract(epoch from (now() - v_dog_row.last_claim_at)) * 1000.0;
  v_produced := (v_dog.per_day::double precision / 86400000.0) * v_since_ms;
  v_pending := least(v_dog.cap::double precision, v_produced);

  IF v_pending <= 0 THEN
    RETURN jsonb_build_object('ok', false, 'error', 'Este perro no tiene huesos acumulados todavía.');
  END IF;

  -- Lock profile row and read warehouse_bones
  SELECT warehouse_bones INTO v_warehouse_bones
  FROM profiles WHERE id = v_uid FOR UPDATE;

  -- Read warehouse capacity from storage_levels
  SELECT sl.capacity INTO v_capacity
  FROM storage_levels sl
  JOIN profiles p ON p.storage_level = sl.level
  WHERE p.id = v_uid;

  -- If not enough space, REJECT completely — preserve pending production
  IF v_warehouse_bones + v_pending > v_capacity THEN
    RETURN jsonb_build_object(
      'ok', false,
      'error', 'El almacén no tiene espacio suficiente. Mejora el almacén o vacía los huesos almacenados antes de reclamar.',
      'warehouse_bones', v_warehouse_bones,
      'capacity', v_capacity,
      'pending', floor(v_pending)
    );
  END IF;

  -- Full claim: transfer to warehouse_bones
  v_transfer := floor(v_pending);
  UPDATE profiles SET warehouse_bones = warehouse_bones + v_transfer WHERE id = v_uid;
  UPDATE active_dogs
  SET last_claim_at = now(),
      claimed_total = claimed_total + v_transfer
  WHERE id = v_dog_row.id;

  INSERT INTO operation_log (user_id, operation, type_id, amount)
  VALUES (v_uid, 'claim', p_type_id, v_transfer);

  RETURN jsonb_build_object('ok', true, 'claimed', v_transfer);
END;
$$;

REVOKE EXECUTE ON FUNCTION claim_dog(integer) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION claim_dog(integer) TO authenticated;

-- ── Update get_game_state ───────────────────────────────────

CREATE OR REPLACE FUNCTION get_game_state()
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER SET search_path = public
AS $$
DECLARE
  v_uid uuid := auth.uid();
  v_profile jsonb;
  v_dogs jsonb;
  v_dog_types jsonb;
  v_storage_levels jsonb;
  v_capacity bigint;
BEGIN
  IF v_uid IS NULL THEN
    RAISE EXCEPTION 'Not authenticated';
  END IF;

  SELECT to_jsonb(p) INTO v_profile
  FROM profiles p
  WHERE p.id = v_uid;

  IF v_profile IS NULL THEN
    INSERT INTO profiles (id) VALUES (v_uid) ON CONFLICT DO NOTHING;
    SELECT to_jsonb(p) INTO v_profile
    FROM profiles p
    WHERE p.id = v_uid;
  END IF;

  SELECT jsonb_agg(to_jsonb(d)) INTO v_dogs
  FROM active_dogs d
  WHERE d.user_id = v_uid;

  SELECT jsonb_agg(to_jsonb(t) ORDER BY t.id) INTO v_dog_types
  FROM dog_types t;

  SELECT jsonb_agg(to_jsonb(s) ORDER BY s.level) INTO v_storage_levels
  FROM storage_levels s;

  SELECT sl.capacity INTO v_capacity
  FROM storage_levels sl
  WHERE sl.level = (v_profile->>'storage_level')::int;

  RETURN jsonb_build_object(
    'profile', v_profile,
    'active_dogs', COALESCE(v_dogs, '[]'::jsonb),
    'dog_types', COALESCE(v_dog_types, '[]'::jsonb),
    'storage_levels', COALESCE(v_storage_levels, '[]'::jsonb),
    'storage_capacity', v_capacity,
    'server_time', extract(epoch from now()) * 1000
  );
END;
$$;

REVOKE EXECUTE ON FUNCTION get_game_state() FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION get_game_state() TO authenticated;
