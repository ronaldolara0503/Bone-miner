/*
# 013 — Correcciones de Ronaldo (2026-11-01)

1. Bloqueo por depósito ampliado: el Sabueso NO será el único perro
   bloqueado hasta depositar. TODOS los perros a partir del nº 2
   (Sabueso, Pastor, Husky y León Dorado) exigirán un depósito aprobado.
   El Cachorro (nº 1) será el único que se puede comprar sin depositar.

2. Requisitos para retirar: el mínimo se mantiene en 0,5 USDT
   (500 huesos minados), y se añade el requisito de tener al menos
   5 referidos registrados. El requisito se guarda en app_config
   ('min_referrals_to_withdraw') por si se ajusta en el futuro.

Nota: los porcentajes de ganancia de los perros NO se tocan en esta
migración; quedan pendientes de la escala que apruebe Ronaldo.
*/

INSERT INTO app_config (key, value) VALUES ('min_referrals_to_withdraw', '5')
ON CONFLICT (key) DO NOTHING;

-- ── buy_dog: bloqueo para type_id >= 2 ──────────────────────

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

  -- Regla corregida (2026-11-01): solo el Cachorro (id 1) se compra sin
  -- depositar; todos los demás exigen un depósito aprobado.
  IF p_type_id >= 2 AND NOT EXISTS (
    SELECT 1 FROM deposits WHERE user_id = v_uid AND status = 'approved'
  ) THEN
    RETURN jsonb_build_object('ok', false, 'error',
      'Este perro requiere haber depositado al menos 1 USDT. Solo el Cachorro se puede comprar sin depositar. Haz tu depósito en la billetera y espera su aprobación.');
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

-- ── request_withdrawal: requisito de referidos ──────────────

CREATE OR REPLACE FUNCTION request_withdrawal(p_bones_amount bigint, p_wallet_address text)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER SET search_path = public
AS $$
DECLARE
  v_uid uuid := auth.uid();
  v_rate bigint := COALESCE(config_value('bones_per_usdt')::bigint, 1000);
  v_min_bones bigint := (COALESCE(config_value('min_withdrawal_usdt')::numeric, 0.5) * COALESCE(config_value('bones_per_usdt')::bigint, 1000))::bigint;
  v_min_refs integer := COALESCE(config_value('min_referrals_to_withdraw')::integer, 5);
  v_address text := trim(COALESCE(p_wallet_address, ''));
  v_warehouse bigint;
  v_usdt numeric;
  v_referrals bigint;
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

  -- Requisito de referidos (2026-11-01)
  SELECT count(*) INTO v_referrals FROM referrals WHERE inviter_id = v_uid;
  IF v_referrals < v_min_refs THEN
    RETURN jsonb_build_object('ok', false, 'error',
      'Para retirar necesitas al menos ' || v_min_refs || ' referidos. Ahora tienes ' || v_referrals || '.');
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

-- ── get_wallet_data: añade referral_count ───────────────────

CREATE OR REPLACE FUNCTION get_wallet_data()
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER SET search_path = public
AS $$
DECLARE
  v_uid uuid := auth.uid();
  v_deposits jsonb;
  v_withdrawals jsonb;
  v_bones bigint;
  v_warehouse bigint;
  v_mined bigint;
  v_referrals_earned bigint;
  v_ads bigint;
  v_dep_credited bigint;
  v_spent bigint;
  v_wd_net bigint;
  v_current bigint;
  v_initial_other bigint;
  v_total_earned bigint;
  v_referral_count bigint;
BEGIN
  IF v_uid IS NULL THEN
    RAISE EXCEPTION 'Not authenticated';
  END IF;

  SELECT bones, warehouse_bones INTO v_bones, v_warehouse
  FROM profiles WHERE id = v_uid;

  IF v_bones IS NULL THEN
    RETURN jsonb_build_object('ok', false, 'error', 'Perfil no encontrado.');
  END IF;

  SELECT COALESCE(sum(amount) FILTER (WHERE operation = 'claim'), 0),
         COALESCE(sum(amount) FILTER (WHERE operation = 'referral_reward'), 0),
         COALESCE(sum(amount) FILTER (WHERE operation = 'ad_reward'), 0),
         COALESCE(sum(amount) FILTER (WHERE operation = 'deposit_approved'), 0),
         COALESCE(sum(amount) FILTER (WHERE operation IN ('buy', 'upgrade')), 0),
         COALESCE(sum(amount) FILTER (WHERE operation = 'withdrawal_request'), 0)
           - COALESCE(sum(amount) FILTER (WHERE operation = 'withdrawal_rejected'), 0)
  INTO v_mined, v_referrals_earned, v_ads, v_dep_credited, v_spent, v_wd_net
  FROM operation_log
  WHERE user_id = v_uid;

  SELECT count(*) INTO v_referral_count FROM referrals WHERE inviter_id = v_uid;

  v_current := v_bones + v_warehouse;
  v_initial_other := v_current - (v_mined + v_referrals_earned + v_ads + v_dep_credited) + v_spent + v_wd_net;
  v_total_earned := v_mined + v_referrals_earned + v_ads + v_dep_credited + v_initial_other;

  SELECT jsonb_agg(to_jsonb(d) ORDER BY d.created_at DESC) INTO v_deposits
  FROM (SELECT * FROM deposits WHERE user_id = v_uid ORDER BY created_at DESC LIMIT 20) d;

  SELECT jsonb_agg(to_jsonb(w) ORDER BY w.created_at DESC) INTO v_withdrawals
  FROM (SELECT * FROM withdrawals WHERE user_id = v_uid ORDER BY created_at DESC LIMIT 20) w;

  RETURN jsonb_build_object(
    'deposit_address', COALESCE(config_value('deposit_usdt_address'), ''),
    'bones_per_usdt', COALESCE(config_value('bones_per_usdt')::bigint, 1000),
    'min_deposit_usdt', COALESCE(config_value('min_deposit_usdt')::numeric, 1),
    'min_withdrawal_usdt', COALESCE(config_value('min_withdrawal_usdt')::numeric, 0.5),
    'min_referrals_to_withdraw', COALESCE(config_value('min_referrals_to_withdraw')::integer, 5),
    'referral_count', v_referral_count,
    'has_deposited', EXISTS (SELECT 1 FROM deposits WHERE user_id = v_uid AND status = 'approved'),
    'deposits', COALESCE(v_deposits, '[]'::jsonb),
    'withdrawals', COALESCE(v_withdrawals, '[]'::jsonb),
    'bones_breakdown', jsonb_build_object(
      'mined', v_mined,
      'referrals', v_referrals_earned,
      'ads', v_ads,
      'deposits', v_dep_credited,
      'initial_other', v_initial_other,
      'total_earned', v_total_earned,
      'current_total', v_current,
      'in_warehouse', v_warehouse,
      'spendable', v_bones,
      'spent', v_spent,
      'withdrawn_net', v_wd_net
    )
  );
END;
$$;

REVOKE EXECUTE ON FUNCTION get_wallet_data() FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION get_wallet_data() TO authenticated;
