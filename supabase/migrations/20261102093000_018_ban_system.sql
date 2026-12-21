/*
# 018 — Baneo por fraude (decisión de Ronaldo, 2026-11-02)

Regla de Ronaldo: la cuenta detectada haciendo fraude será baneada.

- profiles gana: is_banned, banned_reason, banned_at.
- get_game_state() devuelve is_banned y banned_reason; la interfaz
  muestra una pantalla de cuenta suspendida y no deja jugar.
- Bloqueo en el servidor: las funciones que mueven huesos o dinero
  quedan envueltas por una comprobación de baneo. La función
  original se renombra a *_v1 sin permisos para clientes y la nueva
  función pública comprueba el baneo antes de llamarla:
  buy_dog, claim_dog, upgrade_storage, transfer_warehouse_bones,
  request_deposit, request_withdrawal, claim_daily_reward y
  claim_ad_reward.
  ⚠️ Si una migración futura reemplaza alguna de estas funciones,
  debe mantener la comprobación de baneo (o repetir este patrón).
- admin_set_ban(user, ban, reason): solo administradores; no se
  puede banear a otro administrador ni a uno mismo.
- get_admin_data() añade la lista de usuarios (correo, saldos,
  estado) para poder banear/desbanear desde el panel, y de ahí sale
  también el total de jugadores registrados.
*/

ALTER TABLE profiles ADD COLUMN IF NOT EXISTS is_banned boolean NOT NULL DEFAULT false;
ALTER TABLE profiles ADD COLUMN IF NOT EXISTS banned_reason text;
ALTER TABLE profiles ADD COLUMN IF NOT EXISTS banned_at timestamptz;

CREATE OR REPLACE FUNCTION is_current_user_banned()
RETURNS boolean
LANGUAGE sql
STABLE SECURITY DEFINER SET search_path = public
AS $$
  SELECT COALESCE((SELECT is_banned FROM profiles WHERE id = auth.uid()), false);
$$;

REVOKE EXECUTE ON FUNCTION is_current_user_banned() FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION is_current_user_banned() TO authenticated;

-- ── Envoltura antibaneo para las funciones de juego/dinero ───

-- buy_dog(integer)
ALTER FUNCTION buy_dog(integer) RENAME TO buy_dog_v1;
REVOKE EXECUTE ON FUNCTION buy_dog_v1(integer) FROM PUBLIC, anon, authenticated;
CREATE OR REPLACE FUNCTION buy_dog(p_type_id integer)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path = public
AS $$
BEGIN
  IF is_current_user_banned() THEN
    RETURN jsonb_build_object('ok', false, 'error', 'Tu cuenta está suspendida por fraude. Contacta con soporte.');
  END IF;
  RETURN buy_dog_v1(p_type_id);
END;
$$;
REVOKE EXECUTE ON FUNCTION buy_dog(integer) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION buy_dog(integer) TO authenticated;

-- claim_dog(integer)
ALTER FUNCTION claim_dog(integer) RENAME TO claim_dog_v1;
REVOKE EXECUTE ON FUNCTION claim_dog_v1(integer) FROM PUBLIC, anon, authenticated;
CREATE OR REPLACE FUNCTION claim_dog(p_type_id integer)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path = public
AS $$
BEGIN
  IF is_current_user_banned() THEN
    RETURN jsonb_build_object('ok', false, 'error', 'Tu cuenta está suspendida por fraude. Contacta con soporte.');
  END IF;
  RETURN claim_dog_v1(p_type_id);
END;
$$;
REVOKE EXECUTE ON FUNCTION claim_dog(integer) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION claim_dog(integer) TO authenticated;

-- upgrade_storage()
ALTER FUNCTION upgrade_storage() RENAME TO upgrade_storage_v1;
REVOKE EXECUTE ON FUNCTION upgrade_storage_v1() FROM PUBLIC, anon, authenticated;
CREATE OR REPLACE FUNCTION upgrade_storage()
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path = public
AS $$
BEGIN
  IF is_current_user_banned() THEN
    RETURN jsonb_build_object('ok', false, 'error', 'Tu cuenta está suspendida por fraude. Contacta con soporte.');
  END IF;
  RETURN upgrade_storage_v1();
END;
$$;
REVOKE EXECUTE ON FUNCTION upgrade_storage() FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION upgrade_storage() TO authenticated;

-- transfer_warehouse_bones(bigint)
ALTER FUNCTION transfer_warehouse_bones(bigint) RENAME TO transfer_warehouse_bones_v1;
REVOKE EXECUTE ON FUNCTION transfer_warehouse_bones_v1(bigint) FROM PUBLIC, anon, authenticated;
CREATE OR REPLACE FUNCTION transfer_warehouse_bones(p_amount bigint)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path = public
AS $$
BEGIN
  IF is_current_user_banned() THEN
    RETURN jsonb_build_object('ok', false, 'error', 'Tu cuenta está suspendida por fraude. Contacta con soporte.');
  END IF;
  RETURN transfer_warehouse_bones_v1(p_amount);
END;
$$;
REVOKE EXECUTE ON FUNCTION transfer_warehouse_bones(bigint) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION transfer_warehouse_bones(bigint) TO authenticated;

-- request_deposit(numeric, text)
ALTER FUNCTION request_deposit(numeric, text) RENAME TO request_deposit_v1;
REVOKE EXECUTE ON FUNCTION request_deposit_v1(numeric, text) FROM PUBLIC, anon, authenticated;
CREATE OR REPLACE FUNCTION request_deposit(p_amount_usdt numeric, p_tx_hash text)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path = public
AS $$
BEGIN
  IF is_current_user_banned() THEN
    RETURN jsonb_build_object('ok', false, 'error', 'Tu cuenta está suspendida por fraude. Contacta con soporte.');
  END IF;
  RETURN request_deposit_v1(p_amount_usdt, p_tx_hash);
END;
$$;
REVOKE EXECUTE ON FUNCTION request_deposit(numeric, text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION request_deposit(numeric, text) TO authenticated;

-- request_withdrawal(bigint, text)
ALTER FUNCTION request_withdrawal(bigint, text) RENAME TO request_withdrawal_v1;
REVOKE EXECUTE ON FUNCTION request_withdrawal_v1(bigint, text) FROM PUBLIC, anon, authenticated;
CREATE OR REPLACE FUNCTION request_withdrawal(p_bones_amount bigint, p_wallet_address text)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path = public
AS $$
BEGIN
  IF is_current_user_banned() THEN
    RETURN jsonb_build_object('ok', false, 'error', 'Tu cuenta está suspendida por fraude. Contacta con soporte.');
  END IF;
  RETURN request_withdrawal_v1(p_bones_amount, p_wallet_address);
END;
$$;
REVOKE EXECUTE ON FUNCTION request_withdrawal(bigint, text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION request_withdrawal(bigint, text) TO authenticated;

-- claim_daily_reward()
ALTER FUNCTION claim_daily_reward() RENAME TO claim_daily_reward_v1;
REVOKE EXECUTE ON FUNCTION claim_daily_reward_v1() FROM PUBLIC, anon, authenticated;
CREATE OR REPLACE FUNCTION claim_daily_reward()
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path = public
AS $$
BEGIN
  IF is_current_user_banned() THEN
    RETURN jsonb_build_object('ok', false, 'error', 'Tu cuenta está suspendida por fraude. Contacta con soporte.');
  END IF;
  RETURN claim_daily_reward_v1();
END;
$$;
REVOKE EXECUTE ON FUNCTION claim_daily_reward() FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION claim_daily_reward() TO authenticated;

-- claim_ad_reward()
ALTER FUNCTION claim_ad_reward() RENAME TO claim_ad_reward_v1;
REVOKE EXECUTE ON FUNCTION claim_ad_reward_v1() FROM PUBLIC, anon, authenticated;
CREATE OR REPLACE FUNCTION claim_ad_reward()
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path = public
AS $$
BEGIN
  IF is_current_user_banned() THEN
    RETURN jsonb_build_object('ok', false, 'error', 'Tu cuenta está suspendida por fraude. Contacta con soporte.');
  END IF;
  RETURN claim_ad_reward_v1();
END;
$$;
REVOKE EXECUTE ON FUNCTION claim_ad_reward() FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION claim_ad_reward() TO authenticated;

-- ── get_game_state + is_banned (base: migración 017) ─────────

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
    'is_banned', COALESCE((v_profile->>'is_banned')::boolean, false),
    'banned_reason', v_profile->>'banned_reason',
    'has_deposited', EXISTS (SELECT 1 FROM deposits WHERE user_id = v_uid AND status = 'approved'),
    'support_contact', COALESCE(config_value('support_contact'), ''),
    'server_time', extract(epoch from now()) * 1000
  );
END;
$$;

REVOKE EXECUTE ON FUNCTION get_game_state() FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION get_game_state() TO authenticated;

-- ── admin_set_ban ────────────────────────────────────────────

CREATE OR REPLACE FUNCTION admin_set_ban(p_user_id uuid, p_ban boolean, p_reason text DEFAULT NULL)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER SET search_path = public
AS $$
DECLARE
  v_uid uuid := auth.uid();
  v_target profiles%ROWTYPE;
BEGIN
  IF v_uid IS NULL OR NOT is_current_user_admin() THEN
    RETURN jsonb_build_object('ok', false, 'error', 'Solo administradores.');
  END IF;

  IF p_user_id = v_uid THEN
    RETURN jsonb_build_object('ok', false, 'error', 'No puedes banearte a ti mismo.');
  END IF;

  SELECT * INTO v_target FROM profiles WHERE id = p_user_id;
  IF v_target.id IS NULL THEN
    RETURN jsonb_build_object('ok', false, 'error', 'Usuario no encontrado.');
  END IF;

  IF v_target.is_admin THEN
    RETURN jsonb_build_object('ok', false, 'error', 'No se puede banear a un administrador.');
  END IF;

  UPDATE profiles
  SET is_banned = p_ban,
      banned_reason = CASE WHEN p_ban THEN NULLIF(trim(COALESCE(p_reason, '')), '') ELSE NULL END,
      banned_at = CASE WHEN p_ban THEN now() ELSE NULL END
  WHERE id = p_user_id;

  RETURN jsonb_build_object('ok', true, 'is_banned', p_ban);
END;
$$;

REVOKE EXECUTE ON FUNCTION admin_set_ban(uuid, boolean, text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION admin_set_ban(uuid, boolean, text) TO authenticated;

-- ── get_admin_data + lista de usuarios (base: migración 017) ─

CREATE OR REPLACE FUNCTION get_admin_data()
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER SET search_path = public
AS $$
DECLARE
  v_uid uuid := auth.uid();
  v_deposits jsonb;
  v_withdrawals jsonb;
  v_users_list jsonb;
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

  SELECT jsonb_agg(x.obj ORDER BY x.created_at DESC) INTO v_users_list
  FROM (
    SELECT p.created_at,
           jsonb_build_object(
             'id', p.id,
             'email', u.email,
             'bones', p.bones,
             'warehouse_bones', p.warehouse_bones,
             'is_admin', p.is_admin,
             'is_banned', p.is_banned,
             'banned_reason', p.banned_reason,
             'created_at', p.created_at
           ) AS obj
    FROM profiles p
    LEFT JOIN auth.users u ON u.id = p.id
    ORDER BY p.created_at DESC LIMIT 200
  ) x;

  RETURN jsonb_build_object(
    'ok', true,
    'total_users', v_users,
    'pending_deposits', v_pending_dep,
    'pending_withdrawals', v_pending_wd,
    'deposit_address', COALESCE(config_value('deposit_usdt_address'), ''),
    'support_contact', COALESCE(config_value('support_contact'), ''),
    'users', COALESCE(v_users_list, '[]'::jsonb),
    'deposits', COALESCE(v_deposits, '[]'::jsonb),
    'withdrawals', COALESCE(v_withdrawals, '[]'::jsonb)
  );
END;
$$;

REVOKE EXECUTE ON FUNCTION get_admin_data() FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION get_admin_data() TO authenticated;
