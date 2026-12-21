/*
# 019 — Recompensas por anuncios en tres vías (decisión de Ronaldo, 2026-11-13)

Reorganización del sistema de recompensas publicitarias pedida por
Ronaldo el 2026-11-13. Sustituye la regla plana de la migración 016
(20 huesos por 5 anuncios, una vez al día) por TRES vías
independientes que se alimentan del mismo anuncio válido:

A. DIARIA: completar 5 anuncios válidos hoy → reclamar 15 Bones.
   Una sola vez por día. (La recompensa diaria por iniciar sesión
   de la migración 015 es otro sistema y no cambia.)
B. SEMANAL: cada anuncio válido acumula 2 Bones durante la semana;
   el acumulado se reclama una sola vez por semana.
C. MENSUAL: cada anuncio válido acumula 1 Bone durante el mes;
   el acumulado se reclama una sola vez por mes.

Un mismo anuncio válido suma a las tres vías a la vez. Ejemplo de
Ronaldo: 5 anuncios en un día = 15 Bones diarios reclamables +
10 Bones acumulados en la semana + 5 Bones acumulados en el mes.

PERIODOS (una sola zona horaria, la del juego):
- Zona: la de 'daily_reward_timezone' (America/Havana).
- Día: daily_reward_today() (00:00–23:59 hora local).
- Semana: empieza el LUNES 00:00 hora local y termina el domingo.
- Mes: mes natural, del día 1 al último día, hora local.

SEGURIDAD:
- Ningún contador se mueve desde el navegador. La ÚNICA puerta de
  entrada es record_ad_conversion(), ejecutable solo por el rol
  service_role (la Edge Function S2S tras validar la firma del
  proveedor). No existe función pública para sumar anuncios.
- Cada conversión se registra individualmente en ad_conversions
  con UNIQUE (proveedor, id de transacción): un postback repetido
  o reintentado nunca cuenta dos veces.
- Los reclamos son atómicos (SELECT ... FOR UPDATE) y únicos por
  periodo: reclamar dos veces el mismo periodo es imposible.
- Las nuevas funciones de reclamo mantienen la comprobación de
  baneo de la migración 018 (is_current_user_banned()).
- Los huesos de anuncios van al saldo gastable (nunca retirables
  directamente) y quedan en operation_log como 'ad_reward'
  (diaria), 'ad_reward_weekly' y 'ad_reward_monthly'; el desglose
  de la billetera los suma todos en la categoría «Por anuncios».

PROVEEDOR: todavía NO hay proveedor seleccionado ni conectado.
Esta migración es neutral: record_ad_conversion() recibe el nombre
del proveedor como dato, así que sirve igual para OfferwallApi,
ayeT-Studios u otro con postback S2S. No se simula ningún anuncio
ni se acredita nada por anuncios de prueba (llegan marcados como
'test' y nunca cuentan). Este archivo sustituye al borrador de
postback de OfferwallApi del 2026-11-11, que nunca se aplicó.

CONFIGURACIÓN (panel Admin, sin tocar código):
- ad_reward_views_needed  = 5   (anuncios diarios necesarios)
- ad_reward_bones         = 15  (recompensa diaria; la 016 dejó 20)
- ad_weekly_bones_per_ad  = 2   (nuevo)
- ad_monthly_bones_per_ad = 1   (nuevo)

No se toca nada de perros, almacén, compras, producción,
depósitos, retiros ni la conversión de huesos a USDT.
*/

-- ── Configuración ────────────────────────────────────────────

INSERT INTO app_config (key, value) VALUES
  ('ad_reward_bones', '15'),
  ('ad_reward_views_needed', '5'),
  ('ad_weekly_bones_per_ad', '2'),
  ('ad_monthly_bones_per_ad', '1')
ON CONFLICT (key) DO UPDATE SET value = EXCLUDED.value;

-- ── Ayudantes de periodo (internos) ──────────────────────────

-- Lunes de la semana de una fecha (la semana empieza el lunes).
CREATE OR REPLACE FUNCTION ad_week_start(p_day date)
RETURNS date
LANGUAGE sql
IMMUTABLE
AS $$
  SELECT p_day - (EXTRACT(isodow FROM p_day)::int - 1);
$$;

REVOKE EXECUTE ON FUNCTION ad_week_start(date) FROM PUBLIC, anon, authenticated;

-- Día 1 del mes de una fecha.
CREATE OR REPLACE FUNCTION ad_month_start(p_day date)
RETURNS date
LANGUAGE sql
IMMUTABLE
AS $$
  SELECT (date_trunc('month', p_day::timestamp))::date;
$$;

REVOKE EXECUTE ON FUNCTION ad_month_start(date) FROM PUBLIC, anon, authenticated;

-- ── Registro individual de conversiones ──────────────────────
-- Una fila por transacción del proveedor. UNIQUE(provider,
-- external_tx_id) es la barrera antiduplicados. Sin políticas
-- para clientes: nadie lee ni escribe esta tabla desde la web.

CREATE TABLE IF NOT EXISTS ad_conversions (
  id bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
  user_id uuid REFERENCES profiles(id) ON DELETE SET NULL,
  sub_id_raw text NOT NULL,
  provider text NOT NULL,
  external_tx_id text NOT NULL,
  status text NOT NULL DEFAULT 'credited'
    CHECK (status IN ('credited', 'charged_back', 'test')),
  provider_reward numeric,
  payout_usd numeric,
  offer_name text,
  counted boolean NOT NULL DEFAULT false,
  needs_review boolean NOT NULL DEFAULT false,
  day date,
  week_start date,
  month_start date,
  created_at timestamptz NOT NULL DEFAULT now(),
  charged_back_at timestamptz,
  UNIQUE (provider, external_tx_id)
);

ALTER TABLE ad_conversions ENABLE ROW LEVEL SECURITY;

-- ── Contadores semanal y mensual ─────────────────────────────
-- El contador diario sigue siendo ad_reward_progress (016).

CREATE TABLE IF NOT EXISTS ad_period_counters (
  user_id uuid NOT NULL REFERENCES profiles(id) ON DELETE CASCADE,
  period_kind text NOT NULL CHECK (period_kind IN ('week', 'month')),
  period_start date NOT NULL,
  valid_ads integer NOT NULL DEFAULT 0,
  claimed_bones bigint,
  claimed_at timestamptz,
  updated_at timestamptz NOT NULL DEFAULT now(),
  PRIMARY KEY (user_id, period_kind, period_start)
);

ALTER TABLE ad_period_counters ENABLE ROW LEVEL SECURITY;

DROP POLICY IF EXISTS "select_own_ad_period_counters" ON ad_period_counters;
CREATE POLICY "select_own_ad_period_counters" ON ad_period_counters
  FOR SELECT TO authenticated
  USING (user_id = auth.uid());

-- ── Única puerta de entrada de anuncios: el postback S2S ─────
-- La llama SOLO la Edge Function (service_role) después de
-- validar la firma del proveedor. p_event_type:
-- 'credit' | 'chargeback' | 'test'.

CREATE OR REPLACE FUNCTION record_ad_conversion(
  p_sub_id text,
  p_provider text,
  p_external_tx_id text,
  p_event_type text,
  p_provider_reward numeric DEFAULT NULL,
  p_payout_usd numeric DEFAULT NULL,
  p_offer_name text DEFAULT NULL
)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER SET search_path = public
AS $$
DECLARE
  v_uid uuid := NULL;
  v_profile profiles%ROWTYPE;
  v_day date := daily_reward_today();
  v_week date;
  v_month date;
  v_row ad_conversions%ROWTYPE;
  v_inserted_id bigint;
BEGIN
  IF COALESCE(trim(p_provider), '') = '' OR COALESCE(trim(p_external_tx_id), '') = '' THEN
    RETURN jsonb_build_object('counted', false, 'reason', 'invalid_params');
  END IF;

  IF p_event_type NOT IN ('credit', 'chargeback', 'test') THEN
    RETURN jsonb_build_object('counted', false, 'reason', 'invalid_event_type');
  END IF;

  v_week := ad_week_start(v_day);
  v_month := ad_month_start(v_day);

  BEGIN
    v_uid := p_sub_id::uuid;
  EXCEPTION WHEN others THEN
    v_uid := NULL;
  END;

  IF v_uid IS NOT NULL THEN
    SELECT * INTO v_profile FROM profiles WHERE id = v_uid;
    IF v_profile.id IS NULL THEN
      v_uid := NULL;
    END IF;
  END IF;

  -- Anuncios de prueba: se registran para auditoría, nunca cuentan.
  IF p_event_type = 'test' THEN
    INSERT INTO ad_conversions (user_id, sub_id_raw, provider, external_tx_id,
      status, provider_reward, payout_usd, offer_name, counted, day, week_start, month_start)
    VALUES (v_uid, p_sub_id, p_provider, p_external_tx_id,
      'test', p_provider_reward, p_payout_usd, p_offer_name, false, v_day, v_week, v_month)
    ON CONFLICT (provider, external_tx_id) DO NOTHING;
    RETURN jsonb_build_object('counted', false, 'reason', 'test');
  END IF;

  -- Chargeback: actúa sobre la conversión ya registrada.
  IF p_event_type = 'chargeback' THEN
    SELECT * INTO v_row FROM ad_conversions
    WHERE provider = p_provider AND external_tx_id = p_external_tx_id
    FOR UPDATE;

    IF v_row.id IS NULL THEN
      -- Chargeback sin crédito conocido: se guarda para revisión.
      INSERT INTO ad_conversions (user_id, sub_id_raw, provider, external_tx_id,
        status, provider_reward, payout_usd, offer_name, counted, needs_review,
        day, week_start, month_start, charged_back_at)
      VALUES (v_uid, p_sub_id, p_provider, p_external_tx_id,
        'charged_back', p_provider_reward, p_payout_usd, p_offer_name, false, true,
        v_day, v_week, v_month, now())
      ON CONFLICT (provider, external_tx_id) DO NOTHING;
      RETURN jsonb_build_object('counted', false, 'reason', 'unknown_credit');
    END IF;

    IF v_row.status = 'charged_back' THEN
      RETURN jsonb_build_object('counted', false, 'reason', 'duplicate');
    END IF;

    UPDATE ad_conversions
    SET status = 'charged_back', charged_back_at = now()
    WHERE id = v_row.id;

    IF v_row.counted AND v_row.user_id IS NOT NULL THEN
      -- Revertir en cada periodo SOLO si ese periodo no se reclamó;
      -- si ya se pagó, queda marcado para revisión del admin.
      UPDATE ad_reward_progress
      SET views_count = GREATEST(views_count - 1, 0), updated_at = now()
      WHERE user_id = v_row.user_id AND day = v_row.day AND claimed = false;

      IF NOT FOUND THEN
        UPDATE ad_conversions SET needs_review = true WHERE id = v_row.id;
      END IF;

      UPDATE ad_period_counters
      SET valid_ads = GREATEST(valid_ads - 1, 0), updated_at = now()
      WHERE user_id = v_row.user_id AND period_kind = 'week'
        AND period_start = v_row.week_start AND claimed_at IS NULL;

      IF NOT FOUND THEN
        UPDATE ad_conversions SET needs_review = true WHERE id = v_row.id;
      END IF;

      UPDATE ad_period_counters
      SET valid_ads = GREATEST(valid_ads - 1, 0), updated_at = now()
      WHERE user_id = v_row.user_id AND period_kind = 'month'
        AND period_start = v_row.month_start AND claimed_at IS NULL;

      IF NOT FOUND THEN
        UPDATE ad_conversions SET needs_review = true WHERE id = v_row.id;
      END IF;

      RETURN jsonb_build_object('counted', false, 'reversed', true);
    END IF;

    RETURN jsonb_build_object('counted', false, 'reversed', false);
  END IF;

  -- Crédito: insertar la conversión; si ya existía, es duplicado.
  INSERT INTO ad_conversions (user_id, sub_id_raw, provider, external_tx_id,
    status, provider_reward, payout_usd, offer_name, counted, needs_review,
    day, week_start, month_start)
  VALUES (v_uid, p_sub_id, p_provider, p_external_tx_id,
    'credited', p_provider_reward, p_payout_usd, p_offer_name, false,
    (v_uid IS NULL), v_day, v_week, v_month)
  ON CONFLICT (provider, external_tx_id) DO NOTHING
  RETURNING id INTO v_inserted_id;

  IF v_inserted_id IS NULL THEN
    RETURN jsonb_build_object('counted', false, 'reason', 'duplicate');
  END IF;

  IF v_uid IS NULL THEN
    RETURN jsonb_build_object('counted', false, 'reason', 'user_not_found');
  END IF;

  IF v_profile.is_banned THEN
    RETURN jsonb_build_object('counted', false, 'reason', 'banned');
  END IF;

  -- Sumar el anuncio a las tres vías en la misma transacción.
  INSERT INTO ad_reward_progress (user_id, day, views_count)
  VALUES (v_uid, v_day, 1)
  ON CONFLICT (user_id, day)
  DO UPDATE SET views_count = ad_reward_progress.views_count + 1, updated_at = now();

  INSERT INTO ad_period_counters (user_id, period_kind, period_start, valid_ads)
  VALUES (v_uid, 'week', v_week, 1)
  ON CONFLICT (user_id, period_kind, period_start)
  DO UPDATE SET valid_ads = ad_period_counters.valid_ads + 1, updated_at = now();

  INSERT INTO ad_period_counters (user_id, period_kind, period_start, valid_ads)
  VALUES (v_uid, 'month', v_month, 1)
  ON CONFLICT (user_id, period_kind, period_start)
  DO UPDATE SET valid_ads = ad_period_counters.valid_ads + 1, updated_at = now();

  UPDATE ad_conversions SET counted = true WHERE id = v_inserted_id;

  RETURN jsonb_build_object('counted', true);
END;
$$;

REVOKE EXECUTE ON FUNCTION record_ad_conversion(text, text, text, text, numeric, numeric, text)
  FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION record_ad_conversion(text, text, text, text, numeric, numeric, text)
  TO service_role;

-- ── Estado completo de las tres vías + historial ─────────────

CREATE OR REPLACE FUNCTION get_ad_rewards_status()
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER SET search_path = public
AS $$
DECLARE
  v_uid uuid := auth.uid();
  v_daily_bones bigint := COALESCE(config_value('ad_reward_bones')::bigint, 15);
  v_needed integer := COALESCE(config_value('ad_reward_views_needed')::integer, 5);
  v_weekly_per integer := COALESCE(config_value('ad_weekly_bones_per_ad')::integer, 2);
  v_monthly_per integer := COALESCE(config_value('ad_monthly_bones_per_ad')::integer, 1);
  v_day date := daily_reward_today();
  v_week date;
  v_month date;
  v_views integer := 0;
  v_claimed boolean := false;
  v_week_ads integer := 0;
  v_week_claimed bigint;
  v_month_ads integer := 0;
  v_month_claimed bigint;
  v_history jsonb;
BEGIN
  IF v_uid IS NULL THEN
    RAISE EXCEPTION 'Not authenticated';
  END IF;

  v_week := ad_week_start(v_day);
  v_month := ad_month_start(v_day);

  SELECT views_count, claimed INTO v_views, v_claimed
  FROM ad_reward_progress
  WHERE user_id = v_uid AND day = v_day;
  v_views := COALESCE(v_views, 0);
  v_claimed := COALESCE(v_claimed, false);

  SELECT valid_ads, claimed_bones INTO v_week_ads, v_week_claimed
  FROM ad_period_counters
  WHERE user_id = v_uid AND period_kind = 'week' AND period_start = v_week;
  v_week_ads := COALESCE(v_week_ads, 0);

  SELECT valid_ads, claimed_bones INTO v_month_ads, v_month_claimed
  FROM ad_period_counters
  WHERE user_id = v_uid AND period_kind = 'month' AND period_start = v_month;
  v_month_ads := COALESCE(v_month_ads, 0);

  SELECT jsonb_agg(x.obj ORDER BY x.created_at DESC) INTO v_history
  FROM (
    SELECT created_at,
           jsonb_build_object(
             'operation', operation,
             'amount', amount,
             'created_at', created_at
           ) AS obj
    FROM operation_log
    WHERE user_id = v_uid
      AND operation IN ('ad_reward', 'ad_reward_weekly', 'ad_reward_monthly')
    ORDER BY created_at DESC
    LIMIT 15
  ) x;

  RETURN jsonb_build_object(
    'config', jsonb_build_object(
      'views_needed', v_needed,
      'daily_bones', v_daily_bones,
      'weekly_per_ad', v_weekly_per,
      'monthly_per_ad', v_monthly_per
    ),
    'daily', jsonb_build_object(
      'views_today', v_views,
      'views_needed', v_needed,
      'bones', v_daily_bones,
      'claimed_today', v_claimed,
      'can_claim', (NOT v_claimed AND v_views >= v_needed)
    ),
    'weekly', jsonb_build_object(
      'period_start', v_week,
      'period_end', v_week + 6,
      'valid_ads', v_week_ads,
      'per_ad', v_weekly_per,
      'accrued_bones', v_week_ads * v_weekly_per,
      'claimed_bones', v_week_claimed,
      'claimed', v_week_claimed IS NOT NULL,
      'can_claim', (v_week_claimed IS NULL AND v_week_ads * v_weekly_per > 0)
    ),
    'monthly', jsonb_build_object(
      'period_start', v_month,
      'period_end', (v_month + interval '1 month - 1 day')::date,
      'valid_ads', v_month_ads,
      'per_ad', v_monthly_per,
      'accrued_bones', v_month_ads * v_monthly_per,
      'claimed_bones', v_month_claimed,
      'claimed', v_month_claimed IS NOT NULL,
      'can_claim', (v_month_claimed IS NULL AND v_month_ads * v_monthly_per > 0)
    ),
    'history', COALESCE(v_history, '[]'::jsonb)
  );
END;
$$;

REVOKE EXECUTE ON FUNCTION get_ad_rewards_status() FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION get_ad_rewards_status() TO authenticated;

-- ── Reclamar la vía semanal (una vez por semana) ─────────────

CREATE OR REPLACE FUNCTION claim_ad_reward_weekly()
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER SET search_path = public
AS $$
DECLARE
  v_uid uuid := auth.uid();
  v_per integer := COALESCE(config_value('ad_weekly_bones_per_ad')::integer, 2);
  v_week date := ad_week_start(daily_reward_today());
  v_ads integer;
  v_claimed_at timestamptz;
  v_bones bigint;
BEGIN
  IF v_uid IS NULL THEN
    RAISE EXCEPTION 'Not authenticated';
  END IF;

  IF is_current_user_banned() THEN
    RETURN jsonb_build_object('ok', false, 'error', 'Tu cuenta está suspendida por fraude. Contacta con soporte.');
  END IF;

  SELECT valid_ads, claimed_at INTO v_ads, v_claimed_at
  FROM ad_period_counters
  WHERE user_id = v_uid AND period_kind = 'week' AND period_start = v_week
  FOR UPDATE;

  IF v_ads IS NULL OR v_ads <= 0 THEN
    RETURN jsonb_build_object('ok', false, 'error', 'Todavía no tienes huesos acumulados esta semana.');
  END IF;

  IF v_claimed_at IS NOT NULL THEN
    RETURN jsonb_build_object('ok', false, 'error', 'Ya reclamaste la recompensa semanal de esta semana.', 'claimed', true);
  END IF;

  v_bones := v_ads::bigint * v_per;

  IF v_bones <= 0 THEN
    RETURN jsonb_build_object('ok', false, 'error', 'Todavía no tienes huesos acumulados esta semana.');
  END IF;

  UPDATE ad_period_counters
  SET claimed_bones = v_bones, claimed_at = now(), updated_at = now()
  WHERE user_id = v_uid AND period_kind = 'week' AND period_start = v_week;

  UPDATE profiles SET bones = bones + v_bones WHERE id = v_uid;

  INSERT INTO operation_log (user_id, operation, amount)
  VALUES (v_uid, 'ad_reward_weekly', v_bones);

  RETURN jsonb_build_object('ok', true, 'amount', v_bones, 'valid_ads', v_ads, 'period_start', v_week);
END;
$$;

REVOKE EXECUTE ON FUNCTION claim_ad_reward_weekly() FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION claim_ad_reward_weekly() TO authenticated;

-- ── Reclamar la vía mensual (una vez por mes) ────────────────

CREATE OR REPLACE FUNCTION claim_ad_reward_monthly()
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER SET search_path = public
AS $$
DECLARE
  v_uid uuid := auth.uid();
  v_per integer := COALESCE(config_value('ad_monthly_bones_per_ad')::integer, 1);
  v_month date := ad_month_start(daily_reward_today());
  v_ads integer;
  v_claimed_at timestamptz;
  v_bones bigint;
BEGIN
  IF v_uid IS NULL THEN
    RAISE EXCEPTION 'Not authenticated';
  END IF;

  IF is_current_user_banned() THEN
    RETURN jsonb_build_object('ok', false, 'error', 'Tu cuenta está suspendida por fraude. Contacta con soporte.');
  END IF;

  SELECT valid_ads, claimed_at INTO v_ads, v_claimed_at
  FROM ad_period_counters
  WHERE user_id = v_uid AND period_kind = 'month' AND period_start = v_month
  FOR UPDATE;

  IF v_ads IS NULL OR v_ads <= 0 THEN
    RETURN jsonb_build_object('ok', false, 'error', 'Todavía no tienes huesos acumulados este mes.');
  END IF;

  IF v_claimed_at IS NOT NULL THEN
    RETURN jsonb_build_object('ok', false, 'error', 'Ya reclamaste la recompensa mensual de este mes.', 'claimed', true);
  END IF;

  v_bones := v_ads::bigint * v_per;

  IF v_bones <= 0 THEN
    RETURN jsonb_build_object('ok', false, 'error', 'Todavía no tienes huesos acumulados este mes.');
  END IF;

  UPDATE ad_period_counters
  SET claimed_bones = v_bones, claimed_at = now(), updated_at = now()
  WHERE user_id = v_uid AND period_kind = 'month' AND period_start = v_month;

  UPDATE profiles SET bones = bones + v_bones WHERE id = v_uid;

  INSERT INTO operation_log (user_id, operation, amount)
  VALUES (v_uid, 'ad_reward_monthly', v_bones);

  RETURN jsonb_build_object('ok', true, 'amount', v_bones, 'valid_ads', v_ads, 'period_start', v_month);
END;
$$;

REVOKE EXECUTE ON FUNCTION claim_ad_reward_monthly() FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION claim_ad_reward_monthly() TO authenticated;

-- ── Billetera: la categoría «Por anuncios» suma las 3 vías ───
-- (misma versión de la migración 015, solo cambia ese filtro)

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
         COALESCE(sum(amount) FILTER (WHERE operation IN ('ad_reward', 'ad_reward_weekly', 'ad_reward_monthly')), 0),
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

-- ── Admin: ver la configuración de anuncios ──────────────────
-- (misma versión de la migración 018 + el objeto 'ad_config')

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
    'ad_config', jsonb_build_object(
      'views_needed', COALESCE(config_value('ad_reward_views_needed')::integer, 5),
      'daily_bones', COALESCE(config_value('ad_reward_bones')::bigint, 15),
      'weekly_per_ad', COALESCE(config_value('ad_weekly_bones_per_ad')::integer, 2),
      'monthly_per_ad', COALESCE(config_value('ad_monthly_bones_per_ad')::integer, 1)
    ),
    'users', COALESCE(v_users_list, '[]'::jsonb),
    'deposits', COALESCE(v_deposits, '[]'::jsonb),
    'withdrawals', COALESCE(v_withdrawals, '[]'::jsonb)
  );
END;
$$;

REVOKE EXECUTE ON FUNCTION get_admin_data() FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION get_admin_data() TO authenticated;

-- ── Admin: cambiar las cantidades de anuncios ────────────────

CREATE OR REPLACE FUNCTION admin_set_ad_config(
  p_views_needed integer,
  p_daily_bones bigint,
  p_weekly_per_ad integer,
  p_monthly_per_ad integer
)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER SET search_path = public
AS $$
BEGIN
  IF auth.uid() IS NULL OR NOT is_current_user_admin() THEN
    RETURN jsonb_build_object('ok', false, 'error', 'Solo administradores.');
  END IF;

  IF p_views_needed IS NULL OR p_views_needed < 1 OR p_views_needed > 50 THEN
    RETURN jsonb_build_object('ok', false, 'error', 'Los anuncios diarios necesarios deben estar entre 1 y 50.');
  END IF;

  IF p_daily_bones IS NULL OR p_daily_bones < 0 OR p_daily_bones > 100000 THEN
    RETURN jsonb_build_object('ok', false, 'error', 'La recompensa diaria debe estar entre 0 y 100.000 huesos.');
  END IF;

  IF p_weekly_per_ad IS NULL OR p_weekly_per_ad < 0 OR p_weekly_per_ad > 1000 THEN
    RETURN jsonb_build_object('ok', false, 'error', 'La recompensa semanal por anuncio debe estar entre 0 y 1.000 huesos.');
  END IF;

  IF p_monthly_per_ad IS NULL OR p_monthly_per_ad < 0 OR p_monthly_per_ad > 1000 THEN
    RETURN jsonb_build_object('ok', false, 'error', 'La recompensa mensual por anuncio debe estar entre 0 y 1.000 huesos.');
  END IF;

  INSERT INTO app_config (key, value) VALUES
    ('ad_reward_views_needed', p_views_needed::text),
    ('ad_reward_bones', p_daily_bones::text),
    ('ad_weekly_bones_per_ad', p_weekly_per_ad::text),
    ('ad_monthly_bones_per_ad', p_monthly_per_ad::text)
  ON CONFLICT (key) DO UPDATE SET value = EXCLUDED.value;

  RETURN jsonb_build_object(
    'ok', true,
    'views_needed', p_views_needed,
    'daily_bones', p_daily_bones,
    'weekly_per_ad', p_weekly_per_ad,
    'monthly_per_ad', p_monthly_per_ad
  );
END;
$$;

REVOKE EXECUTE ON FUNCTION admin_set_ad_config(integer, bigint, integer, integer) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION admin_set_ad_config(integer, bigint, integer, integer) TO authenticated;
