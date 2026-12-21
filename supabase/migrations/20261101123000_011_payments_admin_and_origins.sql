/*
# 011 — Pagos USDT BEP20, panel de administrador y origen de los huesos

Decisiones de Ronaldo (2026-11-01):
- Solo los huesos MINADOS por perros se pueden intercambiar por USDT.
  En el modelo actual los minados son `warehouse_bones` (producción
  reclamada de los perros). Los huesos de anuncios y de referidos van
  al saldo gastable (`bones`), que NO es retirable directamente.
- Retiro mínimo: 0,5 USDT = 500 huesos minados.
- Depósito mínimo: 1 USDT. Conversión: 1.000 huesos = 1 USDT.
- El Sabueso (perro nº 2 del catálogo, id 2) exige un depósito aprobado.

Modelo de pagos (aprobación manual, sin claves privadas en el sistema):
- Depósito: el usuario envía USDT BEP20 a la dirección oficial del juego
  (configurable por el admin en app_config) y registra importe + hash.
  El admin lo aprueba en el panel → se acreditan huesos gastables
  (importe × 1.000) y el usuario queda marcado como "ha depositado".
- Retiro: el usuario pide retirar huesos minados (≥ 500) a su dirección
  BEP20. El importe se descuenta del almacén al pedirlo (queda retenido).
  El admin lo aprueba y lo marca pagado con el hash del pago; si lo
  rechaza, los huesos vuelven al almacén.
- Transferencia: el usuario puede pasar huesos del almacén a su saldo
  gastable (para comprar perros/mejoras). Al hacerlo dejan de ser
  retirables: solo se retira lo que permanece en el almacén.

Admin:
- profiles.is_admin marca a los administradores. Para dar el rol a una
  cuenta ya registrada, ejecutar en el SQL Editor de Supabase:
    UPDATE profiles SET is_admin = true
    WHERE id = (SELECT id FROM auth.users WHERE email = 'TU_CORREO');
- Todas las funciones de admin comprueban is_admin en el servidor.
*/

-- ── profiles.is_admin ───────────────────────────────────────

ALTER TABLE profiles ADD COLUMN IF NOT EXISTS is_admin boolean NOT NULL DEFAULT false;

-- ── app_config ──────────────────────────────────────────────

CREATE TABLE IF NOT EXISTS app_config (
  key text PRIMARY KEY,
  value text NOT NULL DEFAULT ''
);

ALTER TABLE app_config ENABLE ROW LEVEL SECURITY;

GRANT SELECT ON app_config TO authenticated;
REVOKE INSERT, UPDATE, DELETE ON app_config FROM authenticated;

DROP POLICY IF EXISTS "select_public_config" ON app_config;
CREATE POLICY "select_public_config"
  ON app_config FOR SELECT
  TO authenticated
  USING (key IN ('deposit_usdt_address', 'bones_per_usdt', 'min_deposit_usdt', 'min_withdrawal_usdt'));

INSERT INTO app_config (key, value) VALUES
  ('deposit_usdt_address', ''),
  ('bones_per_usdt', '1000'),
  ('min_deposit_usdt', '1'),
  ('min_withdrawal_usdt', '0.5')
ON CONFLICT (key) DO NOTHING;

-- ── deposits ────────────────────────────────────────────────

CREATE TABLE IF NOT EXISTS deposits (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  user_id uuid NOT NULL REFERENCES profiles(id) ON DELETE CASCADE,
  amount_usdt numeric NOT NULL CHECK (amount_usdt > 0),
  tx_hash text NOT NULL UNIQUE,
  status text NOT NULL DEFAULT 'pending' CHECK (status IN ('pending', 'approved', 'rejected')),
  created_at timestamptz NOT NULL DEFAULT now(),
  reviewed_at timestamptz,
  reviewed_by uuid REFERENCES profiles(id)
);

ALTER TABLE deposits ENABLE ROW LEVEL SECURITY;

GRANT SELECT ON deposits TO authenticated;
REVOKE INSERT, UPDATE, DELETE ON deposits FROM authenticated;

DROP POLICY IF EXISTS "select_own_deposits" ON deposits;
CREATE POLICY "select_own_deposits"
  ON deposits FOR SELECT
  TO authenticated
  USING (auth.uid() = user_id);

CREATE INDEX IF NOT EXISTS idx_deposits_user_id ON deposits(user_id, created_at);
CREATE INDEX IF NOT EXISTS idx_deposits_status ON deposits(status, created_at);

-- ── withdrawals ─────────────────────────────────────────────

CREATE TABLE IF NOT EXISTS withdrawals (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  user_id uuid NOT NULL REFERENCES profiles(id) ON DELETE CASCADE,
  bones_amount bigint NOT NULL CHECK (bones_amount > 0),
  usdt_amount numeric NOT NULL CHECK (usdt_amount > 0),
  wallet_address text NOT NULL,
  status text NOT NULL DEFAULT 'pending' CHECK (status IN ('pending', 'approved', 'paid', 'rejected')),
  payout_tx_hash text,
  created_at timestamptz NOT NULL DEFAULT now(),
  reviewed_at timestamptz,
  reviewed_by uuid REFERENCES profiles(id)
);

ALTER TABLE withdrawals ENABLE ROW LEVEL SECURITY;

GRANT SELECT ON withdrawals TO authenticated;
REVOKE INSERT, UPDATE, DELETE ON withdrawals FROM authenticated;

DROP POLICY IF EXISTS "select_own_withdrawals" ON withdrawals;
CREATE POLICY "select_own_withdrawals"
  ON withdrawals FOR SELECT
  TO authenticated
  USING (auth.uid() = user_id);

CREATE INDEX IF NOT EXISTS idx_withdrawals_user_id ON withdrawals(user_id, created_at);
CREATE INDEX IF NOT EXISTS idx_withdrawals_status ON withdrawals(status, created_at);

-- ── Utilidades internas ─────────────────────────────────────

CREATE OR REPLACE FUNCTION is_current_user_admin()
RETURNS boolean
LANGUAGE sql
SECURITY DEFINER SET search_path = public
AS $$
  SELECT COALESCE((SELECT is_admin FROM profiles WHERE id = auth.uid()), false);
$$;

REVOKE EXECUTE ON FUNCTION is_current_user_admin() FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION is_current_user_admin() TO authenticated;

CREATE OR REPLACE FUNCTION config_value(p_key text)
RETURNS text
LANGUAGE sql
SECURITY DEFINER SET search_path = public
AS $$
  SELECT value FROM app_config WHERE key = p_key;
$$;

REVOKE EXECUTE ON FUNCTION config_value(text) FROM PUBLIC, anon, authenticated;

-- ── request_deposit ─────────────────────────────────────────

CREATE OR REPLACE FUNCTION request_deposit(p_amount_usdt numeric, p_tx_hash text)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER SET search_path = public
AS $$
DECLARE
  v_uid uuid := auth.uid();
  v_min numeric := COALESCE(config_value('min_deposit_usdt')::numeric, 1);
  v_rate bigint := COALESCE(config_value('bones_per_usdt')::bigint, 1000);
  v_hash text := trim(COALESCE(p_tx_hash, ''));
BEGIN
  IF v_uid IS NULL THEN
    RETURN jsonb_build_object('ok', false, 'error', 'No autenticado.');
  END IF;

  IF p_amount_usdt IS NULL OR p_amount_usdt < v_min THEN
    RETURN jsonb_build_object('ok', false, 'error', 'El depósito mínimo es de ' || v_min || ' USDT.');
  END IF;

  IF length(v_hash) < 10 OR length(v_hash) > 128 THEN
    RETURN jsonb_build_object('ok', false, 'error', 'El hash de la transacción no es válido.');
  END IF;

  IF EXISTS (SELECT 1 FROM deposits WHERE tx_hash = v_hash) THEN
    RETURN jsonb_build_object('ok', false, 'error', 'Ese hash ya fue registrado.');
  END IF;

  INSERT INTO deposits (user_id, amount_usdt, tx_hash)
  VALUES (v_uid, p_amount_usdt, v_hash);

  INSERT INTO operation_log (user_id, operation, amount)
  VALUES (v_uid, 'deposit_request', floor(p_amount_usdt * v_rate)::bigint);

  RETURN jsonb_build_object('ok', true);
END;
$$;

REVOKE EXECUTE ON FUNCTION request_deposit(numeric, text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION request_deposit(numeric, text) TO authenticated;

-- ── admin_review_deposit ────────────────────────────────────

CREATE OR REPLACE FUNCTION admin_review_deposit(p_deposit_id uuid, p_approve boolean)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER SET search_path = public
AS $$
DECLARE
  v_uid uuid := auth.uid();
  v_dep deposits%ROWTYPE;
  v_rate bigint := COALESCE(config_value('bones_per_usdt')::bigint, 1000);
  v_bones bigint;
BEGIN
  IF v_uid IS NULL OR NOT is_current_user_admin() THEN
    RETURN jsonb_build_object('ok', false, 'error', 'Solo administradores.');
  END IF;

  SELECT * INTO v_dep FROM deposits WHERE id = p_deposit_id FOR UPDATE;
  IF NOT FOUND THEN
    RETURN jsonb_build_object('ok', false, 'error', 'Depósito no encontrado.');
  END IF;

  IF v_dep.status <> 'pending' THEN
    RETURN jsonb_build_object('ok', false, 'error', 'Este depósito ya fue revisado.');
  END IF;

  IF p_approve THEN
    v_bones := floor(v_dep.amount_usdt * v_rate)::bigint;
    UPDATE deposits SET status = 'approved', reviewed_at = now(), reviewed_by = v_uid
    WHERE id = p_deposit_id;
    UPDATE profiles SET bones = bones + v_bones WHERE id = v_dep.user_id;
    INSERT INTO operation_log (user_id, operation, amount)
    VALUES (v_dep.user_id, 'deposit_approved', v_bones);
  ELSE
    UPDATE deposits SET status = 'rejected', reviewed_at = now(), reviewed_by = v_uid
    WHERE id = p_deposit_id;
    INSERT INTO operation_log (user_id, operation, amount)
    VALUES (v_dep.user_id, 'deposit_rejected', floor(v_dep.amount_usdt * v_rate)::bigint);
  END IF;

  RETURN jsonb_build_object('ok', true);
END;
$$;

REVOKE EXECUTE ON FUNCTION admin_review_deposit(uuid, boolean) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION admin_review_deposit(uuid, boolean) TO authenticated;

-- ── request_withdrawal ──────────────────────────────────────

CREATE OR REPLACE FUNCTION request_withdrawal(p_bones_amount bigint, p_wallet_address text)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER SET search_path = public
AS $$
DECLARE
  v_uid uuid := auth.uid();
  v_rate bigint := COALESCE(config_value('bones_per_usdt')::bigint, 1000);
  v_min_bones bigint := (COALESCE(config_value('min_withdrawal_usdt')::numeric, 0.5) * COALESCE(config_value('bones_per_usdt')::bigint, 1000))::bigint;
  v_address text := trim(COALESCE(p_wallet_address, ''));
  v_warehouse bigint;
  v_usdt numeric;
BEGIN
  IF v_uid IS NULL THEN
    RETURN jsonb_build_object('ok', false, 'error', 'No autenticado.');
  END IF;

  IF p_bones_amount IS NULL OR p_bones_amount < v_min_bones THEN
    RETURN jsonb_build_object('ok', false, 'error',
      'El retiro mínimo es de 0,5 USDT (' || v_min_bones || ' huesos minados).');
  END IF;

  IF v_address !~ '^0x[0-9a-fA-F]{40}$' THEN
    RETURN jsonb_build_object('ok', false, 'error', 'Dirección BEP20 no válida.');
  END IF;

  SELECT warehouse_bones INTO v_warehouse FROM profiles WHERE id = v_uid FOR UPDATE;
  IF v_warehouse IS NULL THEN
    RETURN jsonb_build_object('ok', false, 'error', 'Perfil no encontrado.');
  END IF;

  IF v_warehouse < p_bones_amount THEN
    RETURN jsonb_build_object('ok', false, 'error',
      'No tienes suficientes huesos minados en el almacén. Solo se retiran los huesos minados por tus perros.');
  END IF;

  v_usdt := p_bones_amount::numeric / v_rate::numeric;

  UPDATE profiles SET warehouse_bones = warehouse_bones - p_bones_amount WHERE id = v_uid;

  INSERT INTO withdrawals (user_id, bones_amount, usdt_amount, wallet_address)
  VALUES (v_uid, p_bones_amount, v_usdt, v_address);

  INSERT INTO operation_log (user_id, operation, amount)
  VALUES (v_uid, 'withdrawal_request', p_bones_amount);

  RETURN jsonb_build_object('ok', true, 'usdt_amount', v_usdt);
END;
$$;

REVOKE EXECUTE ON FUNCTION request_withdrawal(bigint, text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION request_withdrawal(bigint, text) TO authenticated;

-- ── admin_review_withdrawal ─────────────────────────────────

CREATE OR REPLACE FUNCTION admin_review_withdrawal(p_withdrawal_id uuid, p_action text, p_payout_tx_hash text DEFAULT NULL)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER SET search_path = public
AS $$
DECLARE
  v_uid uuid := auth.uid();
  v_w withdrawals%ROWTYPE;
  v_hash text := trim(COALESCE(p_payout_tx_hash, ''));
BEGIN
  IF v_uid IS NULL OR NOT is_current_user_admin() THEN
    RETURN jsonb_build_object('ok', false, 'error', 'Solo administradores.');
  END IF;

  SELECT * INTO v_w FROM withdrawals WHERE id = p_withdrawal_id FOR UPDATE;
  IF NOT FOUND THEN
    RETURN jsonb_build_object('ok', false, 'error', 'Retiro no encontrado.');
  END IF;

  IF p_action = 'approve' THEN
    IF v_w.status <> 'pending' THEN
      RETURN jsonb_build_object('ok', false, 'error', 'Solo se puede aprobar un retiro pendiente.');
    END IF;
    UPDATE withdrawals SET status = 'approved', reviewed_at = now(), reviewed_by = v_uid
    WHERE id = p_withdrawal_id;

  ELSIF p_action = 'reject' THEN
    IF v_w.status NOT IN ('pending', 'approved') THEN
      RETURN jsonb_build_object('ok', false, 'error', 'Este retiro ya está cerrado.');
    END IF;
    UPDATE withdrawals SET status = 'rejected', reviewed_at = now(), reviewed_by = v_uid
    WHERE id = p_withdrawal_id;
    UPDATE profiles SET warehouse_bones = warehouse_bones + v_w.bones_amount
    WHERE id = v_w.user_id;
    INSERT INTO operation_log (user_id, operation, amount)
    VALUES (v_w.user_id, 'withdrawal_rejected', v_w.bones_amount);

  ELSIF p_action = 'pay' THEN
    IF v_w.status <> 'approved' THEN
      RETURN jsonb_build_object('ok', false, 'error', 'Primero hay que aprobar el retiro.');
    END IF;
    IF length(v_hash) < 10 OR length(v_hash) > 128 THEN
      RETURN jsonb_build_object('ok', false, 'error', 'Falta el hash del pago.');
    END IF;
    UPDATE withdrawals
    SET status = 'paid', payout_tx_hash = v_hash, reviewed_at = now(), reviewed_by = v_uid
    WHERE id = p_withdrawal_id;
    INSERT INTO operation_log (user_id, operation, amount)
    VALUES (v_w.user_id, 'withdrawal_paid', v_w.bones_amount);

  ELSE
    RETURN jsonb_build_object('ok', false, 'error', 'Acción no válida.');
  END IF;

  RETURN jsonb_build_object('ok', true);
END;
$$;

REVOKE EXECUTE ON FUNCTION admin_review_withdrawal(uuid, text, text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION admin_review_withdrawal(uuid, text, text) TO authenticated;

-- ── transfer_warehouse_bones ────────────────────────────────

CREATE OR REPLACE FUNCTION transfer_warehouse_bones(p_amount bigint)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER SET search_path = public
AS $$
DECLARE
  v_uid uuid := auth.uid();
  v_warehouse bigint;
BEGIN
  IF v_uid IS NULL THEN
    RETURN jsonb_build_object('ok', false, 'error', 'No autenticado.');
  END IF;

  IF p_amount IS NULL OR p_amount <= 0 THEN
    RETURN jsonb_build_object('ok', false, 'error', 'Cantidad no válida.');
  END IF;

  SELECT warehouse_bones INTO v_warehouse FROM profiles WHERE id = v_uid FOR UPDATE;
  IF v_warehouse IS NULL THEN
    RETURN jsonb_build_object('ok', false, 'error', 'Perfil no encontrado.');
  END IF;

  IF v_warehouse < p_amount THEN
    RETURN jsonb_build_object('ok', false, 'error', 'No tienes tantos huesos en el almacén.');
  END IF;

  UPDATE profiles
  SET warehouse_bones = warehouse_bones - p_amount,
      bones = bones + p_amount
  WHERE id = v_uid;

  INSERT INTO operation_log (user_id, operation, amount)
  VALUES (v_uid, 'transfer', p_amount);

  RETURN jsonb_build_object('ok', true);
END;
$$;

REVOKE EXECUTE ON FUNCTION transfer_warehouse_bones(bigint) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION transfer_warehouse_bones(bigint) TO authenticated;

-- ── get_wallet_data ─────────────────────────────────────────

CREATE OR REPLACE FUNCTION get_wallet_data()
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER SET search_path = public
AS $$
DECLARE
  v_uid uuid := auth.uid();
  v_deposits jsonb;
  v_withdrawals jsonb;
BEGIN
  IF v_uid IS NULL THEN
    RAISE EXCEPTION 'Not authenticated';
  END IF;

  SELECT jsonb_agg(to_jsonb(d) ORDER BY d.created_at DESC) INTO v_deposits
  FROM (SELECT * FROM deposits WHERE user_id = v_uid ORDER BY created_at DESC LIMIT 20) d;

  SELECT jsonb_agg(to_jsonb(w) ORDER BY w.created_at DESC) INTO v_withdrawals
  FROM (SELECT * FROM withdrawals WHERE user_id = v_uid ORDER BY created_at DESC LIMIT 20) w;

  RETURN jsonb_build_object(
    'deposit_address', COALESCE(config_value('deposit_usdt_address'), ''),
    'bones_per_usdt', COALESCE(config_value('bones_per_usdt')::bigint, 1000),
    'min_deposit_usdt', COALESCE(config_value('min_deposit_usdt')::numeric, 1),
    'min_withdrawal_usdt', COALESCE(config_value('min_withdrawal_usdt')::numeric, 0.5),
    'has_deposited', EXISTS (SELECT 1 FROM deposits WHERE user_id = v_uid AND status = 'approved'),
    'deposits', COALESCE(v_deposits, '[]'::jsonb),
    'withdrawals', COALESCE(v_withdrawals, '[]'::jsonb)
  );
END;
$$;

REVOKE EXECUTE ON FUNCTION get_wallet_data() FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION get_wallet_data() TO authenticated;

-- ── get_admin_data ──────────────────────────────────────────

CREATE OR REPLACE FUNCTION get_admin_data()
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER SET search_path = public
AS $$
DECLARE
  v_uid uuid := auth.uid();
  v_deposits jsonb;
  v_withdrawals jsonb;
  v_users bigint;
  v_pending_dep bigint;
  v_pending_wd bigint;
BEGIN
  IF v_uid IS NULL OR NOT is_current_user_admin() THEN
    RETURN jsonb_build_object('ok', false, 'error', 'Solo administradores.');
  END IF;

  SELECT count(*) INTO v_users FROM profiles;
  SELECT count(*) INTO v_pending_dep FROM deposits WHERE status = 'pending';
  SELECT count(*) INTO v_pending_wd FROM withdrawals WHERE status IN ('pending', 'approved');

  SELECT jsonb_agg(x.obj ORDER BY x.created_at DESC) INTO v_deposits
  FROM (
    SELECT d.created_at,
           to_jsonb(d) || jsonb_build_object('user_email', u.email) AS obj
    FROM deposits d
    LEFT JOIN auth.users u ON u.id = d.user_id
    ORDER BY d.created_at DESC LIMIT 50
  ) x;

  SELECT jsonb_agg(x.obj ORDER BY x.created_at DESC) INTO v_withdrawals
  FROM (
    SELECT w.created_at,
           to_jsonb(w) || jsonb_build_object('user_email', u.email) AS obj
    FROM withdrawals w
    LEFT JOIN auth.users u ON u.id = w.user_id
    ORDER BY w.created_at DESC LIMIT 50
  ) x;

  RETURN jsonb_build_object(
    'ok', true,
    'total_users', v_users,
    'pending_deposits', v_pending_dep,
    'pending_withdrawals', v_pending_wd,
    'deposit_address', COALESCE(config_value('deposit_usdt_address'), ''),
    'deposits', COALESCE(v_deposits, '[]'::jsonb),
    'withdrawals', COALESCE(v_withdrawals, '[]'::jsonb)
  );
END;
$$;

REVOKE EXECUTE ON FUNCTION get_admin_data() FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION get_admin_data() TO authenticated;

-- ── admin_set_deposit_address ───────────────────────────────

CREATE OR REPLACE FUNCTION admin_set_deposit_address(p_address text)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER SET search_path = public
AS $$
DECLARE
  v_uid uuid := auth.uid();
  v_address text := trim(COALESCE(p_address, ''));
BEGIN
  IF v_uid IS NULL OR NOT is_current_user_admin() THEN
    RETURN jsonb_build_object('ok', false, 'error', 'Solo administradores.');
  END IF;

  IF v_address <> '' AND v_address !~ '^0x[0-9a-fA-F]{40}$' THEN
    RETURN jsonb_build_object('ok', false, 'error', 'Dirección BEP20 no válida.');
  END IF;

  INSERT INTO app_config (key, value) VALUES ('deposit_usdt_address', v_address)
  ON CONFLICT (key) DO UPDATE SET value = EXCLUDED.value;

  RETURN jsonb_build_object('ok', true);
END;
$$;

REVOKE EXECUTE ON FUNCTION admin_set_deposit_address(text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION admin_set_deposit_address(text) TO authenticated;

-- ── buy_dog con bloqueo del Sabueso (reemplaza la de 006) ───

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

  -- Regla de Ronaldo (2026-11-01): el Sabueso (id 2) exige un depósito aprobado.
  IF p_type_id = 2 AND NOT EXISTS (
    SELECT 1 FROM deposits WHERE user_id = v_uid AND status = 'approved'
  ) THEN
    RETURN jsonb_build_object('ok', false, 'error',
      'El Sabueso requiere haber depositado al menos 1 USDT. Haz tu depósito en la billetera y espera su aprobación.');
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

-- ── get_game_state con is_admin y has_deposited ─────────────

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
    'is_admin', COALESCE((v_profile->>'is_admin')::boolean, false),
    'has_deposited', EXISTS (SELECT 1 FROM deposits WHERE user_id = v_uid AND status = 'approved'),
    'server_time', extract(epoch from now()) * 1000
  );
END;
$$;

REVOKE EXECUTE ON FUNCTION get_game_state() FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION get_game_state() TO authenticated;
