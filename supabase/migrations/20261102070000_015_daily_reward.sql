/*
# 015 — Pestaña de recompensas: recompensa diaria por iniciar sesión

Decisión de Ronaldo (2026-11-02): nueva pestaña «Recompensas».

- Recompensa diaria: 10 huesos por día por entrar y reclamar.
  Se acredita al saldo gastable (profiles.bones), NO al almacén,
  por lo que no es retirable directamente (igual que referidos
  y anuncios; solo lo minado por perros se retira).
  Se registra en operation_log como 'daily_reward' y aparece como
  categoría propia en el desglose de la billetera.
- El «día» se calcula en la zona horaria del juego, guardada en
  app_config ('daily_reward_timezone', por defecto America/Havana),
  no en UTC.
- Un reclamo por día y cuenta, garantizado por la clave primaria
  de daily_reward_claims (user_id, claim_day) en el servidor.
- La parte de anuncios de la pestaña queda preparada en la interfaz,
  pero sin pagar todavía: las recompensas por anuncios se activan en
  la fase de anuncios (la última), con la categoría 'ad_reward'.

Configuración:
- 'daily_reward_bones' = 10 (cambiable sin tocar código)
- 'daily_reward_timezone' = 'America/Havana'
*/

INSERT INTO app_config (key, value) VALUES
  ('daily_reward_bones', '10'),
  ('daily_reward_timezone', 'America/Havana')
ON CONFLICT (key) DO NOTHING;

CREATE TABLE IF NOT EXISTS daily_reward_claims (
  user_id uuid NOT NULL REFERENCES profiles(id) ON DELETE CASCADE,
  claim_day date NOT NULL,
  created_at timestamptz NOT NULL DEFAULT now(),
  PRIMARY KEY (user_id, claim_day)
);

ALTER TABLE daily_reward_claims ENABLE ROW LEVEL SECURITY;

DROP POLICY IF EXISTS "select_own_daily_claims" ON daily_reward_claims;
CREATE POLICY "select_own_daily_claims" ON daily_reward_claims
  FOR SELECT TO authenticated
  USING (user_id = auth.uid());

CREATE OR REPLACE FUNCTION daily_reward_today()
RETURNS date
LANGUAGE sql
STABLE SECURITY DEFINER SET search_path = public
AS $$
  SELECT (now() AT TIME ZONE COALESCE(config_value('daily_reward_timezone'), 'America/Havana'))::date;
$$;

REVOKE EXECUTE ON FUNCTION daily_reward_today() FROM PUBLIC, anon, authenticated;

-- ── Estado de la recompensa diaria del usuario ───────────────

CREATE OR REPLACE FUNCTION get_daily_reward()
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER SET search_path = public
AS $$
DECLARE
  v_uid uuid := auth.uid();
  v_amount bigint := COALESCE(config_value('daily_reward_bones')::bigint, 10);
  v_day date := daily_reward_today();
  v_claimed boolean;
BEGIN
  IF v_uid IS NULL THEN
    RAISE EXCEPTION 'Not authenticated';
  END IF;

  SELECT EXISTS (
    SELECT 1 FROM daily_reward_claims WHERE user_id = v_uid AND claim_day = v_day
  ) INTO v_claimed;

  RETURN jsonb_build_object(
    'amount', v_amount,
    'claimed_today', v_claimed,
    'claim_day', v_day
  );
END;
$$;

REVOKE EXECUTE ON FUNCTION get_daily_reward() FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION get_daily_reward() TO authenticated;

-- ── Reclamar la recompensa diaria ────────────────────────────

CREATE OR REPLACE FUNCTION claim_daily_reward()
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER SET search_path = public
AS $$
DECLARE
  v_uid uuid := auth.uid();
  v_amount bigint := COALESCE(config_value('daily_reward_bones')::bigint, 10);
  v_day date := daily_reward_today();
  v_inserted integer;
BEGIN
  IF v_uid IS NULL THEN
    RAISE EXCEPTION 'Not authenticated';
  END IF;

  IF NOT EXISTS (SELECT 1 FROM profiles WHERE id = v_uid) THEN
    RETURN jsonb_build_object('ok', false, 'error', 'Perfil no encontrado.');
  END IF;

  INSERT INTO daily_reward_claims (user_id, claim_day)
  VALUES (v_uid, v_day)
  ON CONFLICT (user_id, claim_day) DO NOTHING;

  GET DIAGNOSTICS v_inserted = ROW_COUNT;

  IF v_inserted = 0 THEN
    RETURN jsonb_build_object(
      'ok', false,
      'error', 'Ya reclamaste la recompensa de hoy. Vuelve mañana.',
      'claimed_today', true,
      'amount', v_amount
    );
  END IF;

  UPDATE profiles SET bones = bones + v_amount WHERE id = v_uid;

  INSERT INTO operation_log (user_id, operation, amount)
  VALUES (v_uid, 'daily_reward', v_amount);

  RETURN jsonb_build_object(
    'ok', true,
    'amount', v_amount,
    'claimed_today', true,
    'claim_day', v_day
  );
END;
$$;

REVOKE EXECUTE ON FUNCTION claim_daily_reward() FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION claim_daily_reward() TO authenticated;

-- ── get_wallet_data: el desglose suma la categoría diaria ────
-- (misma versión de la migración 013 + 'daily_reward')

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
  v_daily bigint;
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
         COALESCE(sum(amount) FILTER (WHERE operation = 'daily_reward'), 0),
         COALESCE(sum(amount) FILTER (WHERE operation = 'deposit_approved'), 0),
         COALESCE(sum(amount) FILTER (WHERE operation IN ('buy', 'upgrade')), 0),
         COALESCE(sum(amount) FILTER (WHERE operation = 'withdrawal_request'), 0)
           - COALESCE(sum(amount) FILTER (WHERE operation = 'withdrawal_rejected'), 0)
  INTO v_mined, v_referrals_earned, v_ads, v_daily, v_dep_credited, v_spent, v_wd_net
  FROM operation_log
  WHERE user_id = v_uid;

  SELECT count(*) INTO v_referral_count FROM referrals WHERE inviter_id = v_uid;

  v_current := v_bones + v_warehouse;
  v_initial_other := v_current - (v_mined + v_referrals_earned + v_ads + v_daily + v_dep_credited) + v_spent + v_wd_net;
  v_total_earned := v_mined + v_referrals_earned + v_ads + v_daily + v_dep_credited + v_initial_other;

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
      'daily', v_daily,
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
