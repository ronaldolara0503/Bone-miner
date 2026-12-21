/*
# Create server-side economic functions: buy_dog, claim_dog, upgrade_storage

## Purpose
Move all economic logic from the browser to the server. These three
SECURITY DEFINER functions are the ONLY way to mutate game state
(bones balance, active dogs, storage level). The client calls them
via supabase.rpc() and cannot bypass them.

## Functions Created

### buy_dog(p_type_id integer) → jsonb
- Reads price and duration from dog_types (server-side, not client-supplied).
- Checks the player has enough bones.
- Checks the player doesn't already own an active (non-expired) dog of that type.
- Atomically deducts bones and inserts a new active_dogs row.
- Logs the operation in operation_log.
- Uses SELECT ... FOR UPDATE to lock the profile row, preventing concurrent
  purchases from creating a negative balance.

### claim_dog(p_type_id integer) → jsonb
- Reads the active dog row with FOR UPDATE lock (prevents double-claim).
- Checks expiry against now() (server clock, not client clock).
- Calculates production: (per_day / 86400000.0) * ms_since_last_claim,
  capped at the dog's cap from dog_types.
- Checks storage capacity from storage_levels against current bones.
- If storage is nearly full, transfers only what fits (partial claim).
- Atomically transfers bones to profile and updates last_claim_at.
- Logs the operation in operation_log.

### upgrade_storage() → jsonb
- Reads current storage_level and bones from profiles with FOR UPDATE.
- Reads upgrade_cost from storage_levels for the next level.
- Checks bones >= upgrade_cost.
- Atomically deducts cost and increments storage_level.
- Logs the operation in operation_log.

## Security
- All three functions are SECURITY DEFINER with SET search_path = public.
- Each derives the caller from auth.uid() — never from a parameter.
- EXECUTE revoked from PUBLIC and anon; granted to authenticated only.
- The functions bypass RLS (SECURITY DEFINER) but validate auth.uid()
  internally, so a caller can only operate on their own data.
- All prices, caps, and costs are read from dog_types/storage_levels
  inside the function — client-supplied values are never trusted.
- Row-level locks (SELECT FOR UPDATE) prevent race conditions on
  concurrent calls by the same user.
*/

-- ── buy_dog ─────────────────────────────────────────────────

CREATE OR REPLACE FUNCTION buy_dog(p_type_id integer)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER SET search_path = public
AS $$
DECLARE
  v_uid uuid := auth.uid();
  v_dog dog_types%ROWTYPE;
  v_bones bigint;
  v_exists integer;
BEGIN
  IF v_uid IS NULL THEN
    RETURN jsonb_build_object('ok', false, 'error', 'No autenticado.');
  END IF;

  SELECT * INTO v_dog FROM dog_types WHERE id = p_type_id;
  IF NOT FOUND THEN
    RETURN jsonb_build_object('ok', false, 'error', 'Perro no encontrado.');
  END IF;

  SELECT bones INTO v_bones FROM profiles WHERE id = v_uid FOR UPDATE;

  IF v_bones IS NULL THEN
    RETURN jsonb_build_object('ok', false, 'error', 'Perfil no encontrado.');
  END IF;

  SELECT 1 INTO v_exists
  FROM active_dogs
  WHERE user_id = v_uid AND type_id = p_type_id AND expires_at > now();

  IF v_exists IS NOT NULL THEN
    RETURN jsonb_build_object('ok', false, 'error', 'Ya tienes este perro activo. Solo se permite uno de cada tipo.');
  END IF;

  IF v_bones < v_dog.price THEN
    RETURN jsonb_build_object('ok', false, 'error', 'No tienes suficientes huesos.');
  END IF;

  UPDATE profiles SET bones = bones - v_dog.price WHERE id = v_uid;

  INSERT INTO active_dogs (user_id, type_id, purchased_at, expires_at, last_claim_at, claimed_total)
  VALUES (v_uid, p_type_id, now(), now() + v_dog.duration_days * interval '1 day', now(), 0)
  ON CONFLICT (user_id, type_id) DO UPDATE
    SET purchased_at = now(),
        expires_at = now() + v_dog.duration_days * interval '1 day',
        last_claim_at = now(),
        claimed_total = 0;

  INSERT INTO operation_log (user_id, operation, type_id, amount)
  VALUES (v_uid, 'buy', p_type_id, v_dog.price);

  RETURN jsonb_build_object('ok', true);
END;
$$;

REVOKE EXECUTE ON FUNCTION buy_dog(integer) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION buy_dog(integer) TO authenticated;

-- ── claim_dog ───────────────────────────────────────────────

CREATE OR REPLACE FUNCTION claim_dog(p_type_id integer)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER SET search_path = public
AS $$
DECLARE
  v_uid uuid := auth.uid();
  v_dog dog_types%ROWTYPE;
  v_dog_row active_dogs%ROWTYPE;
  v_bones bigint;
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

  SELECT * INTO v_dog_row
  FROM active_dogs
  WHERE user_id = v_uid AND type_id = p_type_id
  FOR UPDATE;

  IF NOT FOUND THEN
    RETURN jsonb_build_object('ok', false, 'error', 'No tienes este perro activo.');
  END IF;

  IF v_dog_row.expires_at <= now() THEN
    RETURN jsonb_build_object('ok', false, 'error', 'Este perro ha expirado. Cómpralo de nuevo.');
  END IF;

  v_since_ms := extract(epoch from (now() - v_dog_row.last_claim_at)) * 1000.0;
  v_produced := (v_dog.per_day::double precision / 86400000.0) * v_since_ms;
  v_pending := least(v_dog.cap::double precision, v_produced);

  IF v_pending <= 0 THEN
    RETURN jsonb_build_object('ok', false, 'error', 'Este perro no tiene huesos acumulados todavía.');
  END IF;

  SELECT bones INTO v_bones FROM profiles WHERE id = v_uid FOR UPDATE;

  SELECT sl.capacity INTO v_capacity
  FROM storage_levels sl
  JOIN profiles p ON p.storage_level = sl.level
  WHERE p.id = v_uid;

  IF v_bones + v_pending > v_capacity THEN
    v_transfer := v_capacity - v_bones;
    IF v_transfer <= 0 THEN
      RETURN jsonb_build_object('ok', false, 'error',
        'El almacén está lleno. Mejora el almacén para poder reclamar más huesos.');
    END IF;
    UPDATE profiles SET bones = v_capacity WHERE id = v_uid;
    UPDATE active_dogs
    SET last_claim_at = now(),
        claimed_total = claimed_total + v_transfer
    WHERE id = v_dog_row.id;

    INSERT INTO operation_log (user_id, operation, type_id, amount)
    VALUES (v_uid, 'claim', p_type_id, v_transfer);

    RETURN jsonb_build_object('ok', true, 'claimed', v_transfer, 'partial', true);
  END IF;

  v_transfer := floor(v_pending);
  UPDATE profiles SET bones = bones + v_transfer WHERE id = v_uid;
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

-- ── upgrade_storage ─────────────────────────────────────────

CREATE OR REPLACE FUNCTION upgrade_storage()
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER SET search_path = public
AS $$
DECLARE
  v_uid uuid := auth.uid();
  v_bones bigint;
  v_level integer;
  v_next storage_levels%ROWTYPE;
BEGIN
  IF v_uid IS NULL THEN
    RETURN jsonb_build_object('ok', false, 'error', 'No autenticado.');
  END IF;

  SELECT bones, storage_level INTO v_bones, v_level
  FROM profiles WHERE id = v_uid FOR UPDATE;

  IF v_bones IS NULL THEN
    RETURN jsonb_build_object('ok', false, 'error', 'Perfil no encontrado.');
  END IF;

  SELECT * INTO v_next FROM storage_levels WHERE level = v_level + 1;
  IF NOT FOUND THEN
    RETURN jsonb_build_object('ok', false, 'error', 'El almacén ya está al nivel máximo.');
  END IF;

  IF v_bones < v_next.upgrade_cost THEN
    RETURN jsonb_build_object('ok', false, 'error', 'No tienes suficientes huesos para mejorar.');
  END IF;

  UPDATE profiles
  SET bones = bones - v_next.upgrade_cost,
      storage_level = v_level + 1,
      storage_updated_at = now()
  WHERE id = v_uid;

  INSERT INTO operation_log (user_id, operation, amount)
  VALUES (v_uid, 'upgrade', v_next.upgrade_cost);

  RETURN jsonb_build_object('ok', true);
END;
$$;

REVOKE EXECUTE ON FUNCTION upgrade_storage() FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION upgrade_storage() TO authenticated;
