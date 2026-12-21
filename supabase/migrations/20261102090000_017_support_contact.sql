/*
# 017 — Contacto de soporte configurable

Para la página de «Reglas y soporte»:

- Nueva clave de app_config: 'support_contact' (correo o usuario de
  Telegram que Ronaldo configure desde el panel Admin).
- get_game_state() devuelve 'support_contact' para mostrarlo en la
  página de reglas.
- get_admin_data() lo devuelve y admin_set_support_contact() permite
  guardarlo (solo administradores, máximo 120 caracteres).

La recuperación de contraseña no necesita migración: usa el flujo
estándar de Supabase Auth (resetPasswordForEmail + updateUser).
*/

INSERT INTO app_config (key, value) VALUES ('support_contact', '')
ON CONFLICT (key) DO NOTHING;

-- ── get_game_state + support_contact (base: migración 011) ───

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
    'support_contact', COALESCE(config_value('support_contact'), ''),
    'server_time', extract(epoch from now()) * 1000
  );
END;
$$;

REVOKE EXECUTE ON FUNCTION get_game_state() FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION get_game_state() TO authenticated;

-- ── get_admin_data + support_contact (base: migración 011) ───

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
    'support_contact', COALESCE(config_value('support_contact'), ''),
    'deposits', COALESCE(v_deposits, '[]'::jsonb),
    'withdrawals', COALESCE(v_withdrawals, '[]'::jsonb)
  );
END;
$$;

REVOKE EXECUTE ON FUNCTION get_admin_data() FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION get_admin_data() TO authenticated;

-- ── admin_set_support_contact ────────────────────────────────

CREATE OR REPLACE FUNCTION admin_set_support_contact(p_contact text)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER SET search_path = public
AS $$
DECLARE
  v_uid uuid := auth.uid();
  v_contact text := trim(COALESCE(p_contact, ''));
BEGIN
  IF v_uid IS NULL OR NOT is_current_user_admin() THEN
    RETURN jsonb_build_object('ok', false, 'error', 'Solo administradores.');
  END IF;

  IF length(v_contact) > 120 THEN
    RETURN jsonb_build_object('ok', false, 'error', 'El contacto es demasiado largo.');
  END IF;

  INSERT INTO app_config (key, value) VALUES ('support_contact', v_contact)
  ON CONFLICT (key) DO UPDATE SET value = EXCLUDED.value;

  RETURN jsonb_build_object('ok', true);
END;
$$;

REVOKE EXECUTE ON FUNCTION admin_set_support_contact(text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION admin_set_support_contact(text) TO authenticated;
