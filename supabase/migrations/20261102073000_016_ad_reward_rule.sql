/*
# 016 — Regla de recompensa por anuncios (decisión de Ronaldo, 2026-11-02)

Regla fijada por Ronaldo: **20 huesos por cada 5 anuncios, y esa
recompensa solo se puede ganar una vez al día** por cuenta.

Esta migración deja lista la estructura y las reglas en el servidor:

- Configuración en app_config: 'ad_reward_bones' = 20 y
  'ad_reward_views_needed' = 5 (cambiables sin tocar código).
- Tabla ad_reward_progress: progreso por usuario y día (el día se
  calcula con daily_reward_today(), zona America/Havana).
  views_count solo lo podrá incrementar la integración real de
  anuncios cuando la red confirme cada visualización/tarea
  (postback del servidor); NO hay ninguna función pública para
  sumar vistas desde el cliente, así que no se puede falsear.
- get_ad_reward_status(): progreso de hoy, si ya reclamó y si
  puede reclamar.
- claim_ad_reward(): si hoy lleva >= 5 vistas confirmadas y aún
  no reclamó, acredita 20 huesos al saldo gastable y lo registra
  como 'ad_reward' (aparece en la categoría «Por anuncios» del
  desglose de la billetera). Esos huesos no son retirables
  directamente: solo lo minado por perros se retira.
- Las vistas de un día no se acumulan para el siguiente: cada día
  empieza en 0 y el máximo útil es una recompensa diaria.

La conexión con la empresa de anuncios (OfferwallApi) sigue siendo
la última fase: esta migración no muestra anuncios por sí sola.
*/

INSERT INTO app_config (key, value) VALUES
  ('ad_reward_bones', '20'),
  ('ad_reward_views_needed', '5')
ON CONFLICT (key) DO NOTHING;

CREATE TABLE IF NOT EXISTS ad_reward_progress (
  user_id uuid NOT NULL REFERENCES profiles(id) ON DELETE CASCADE,
  day date NOT NULL,
  views_count integer NOT NULL DEFAULT 0,
  claimed boolean NOT NULL DEFAULT false,
  updated_at timestamptz NOT NULL DEFAULT now(),
  PRIMARY KEY (user_id, day)
);

ALTER TABLE ad_reward_progress ENABLE ROW LEVEL SECURITY;

DROP POLICY IF EXISTS "select_own_ad_progress" ON ad_reward_progress;
CREATE POLICY "select_own_ad_progress" ON ad_reward_progress
  FOR SELECT TO authenticated
  USING (user_id = auth.uid());

-- ── Estado de la recompensa por anuncios de hoy ──────────────

CREATE OR REPLACE FUNCTION get_ad_reward_status()
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER SET search_path = public
AS $$
DECLARE
  v_uid uuid := auth.uid();
  v_bones bigint := COALESCE(config_value('ad_reward_bones')::bigint, 20);
  v_needed integer := COALESCE(config_value('ad_reward_views_needed')::integer, 5);
  v_day date := daily_reward_today();
  v_views integer := 0;
  v_claimed boolean := false;
BEGIN
  IF v_uid IS NULL THEN
    RAISE EXCEPTION 'Not authenticated';
  END IF;

  SELECT views_count, claimed INTO v_views, v_claimed
  FROM ad_reward_progress
  WHERE user_id = v_uid AND day = v_day;

  v_views := COALESCE(v_views, 0);
  v_claimed := COALESCE(v_claimed, false);

  RETURN jsonb_build_object(
    'bones', v_bones,
    'views_needed', v_needed,
    'views_today', v_views,
    'claimed_today', v_claimed,
    'can_claim', (NOT v_claimed AND v_views >= v_needed)
  );
END;
$$;

REVOKE EXECUTE ON FUNCTION get_ad_reward_status() FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION get_ad_reward_status() TO authenticated;

-- ── Reclamar la recompensa por anuncios (una vez al día) ─────

CREATE OR REPLACE FUNCTION claim_ad_reward()
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER SET search_path = public
AS $$
DECLARE
  v_uid uuid := auth.uid();
  v_bones bigint := COALESCE(config_value('ad_reward_bones')::bigint, 20);
  v_needed integer := COALESCE(config_value('ad_reward_views_needed')::integer, 5);
  v_day date := daily_reward_today();
  v_views integer;
  v_claimed boolean;
BEGIN
  IF v_uid IS NULL THEN
    RAISE EXCEPTION 'Not authenticated';
  END IF;

  IF NOT EXISTS (SELECT 1 FROM profiles WHERE id = v_uid) THEN
    RETURN jsonb_build_object('ok', false, 'error', 'Perfil no encontrado.');
  END IF;

  SELECT views_count, claimed INTO v_views, v_claimed
  FROM ad_reward_progress
  WHERE user_id = v_uid AND day = v_day
  FOR UPDATE;

  IF v_claimed IS NULL THEN
    RETURN jsonb_build_object(
      'ok', false,
      'error', 'Todavía no completas los anuncios de hoy.',
      'views_today', 0,
      'views_needed', v_needed
    );
  END IF;

  IF v_claimed THEN
    RETURN jsonb_build_object(
      'ok', false,
      'error', 'Ya ganaste la recompensa por anuncios de hoy. Vuelve mañana.',
      'claimed_today', true
    );
  END IF;

  IF v_views < v_needed THEN
    RETURN jsonb_build_object(
      'ok', false,
      'error', 'Te faltan anuncios por completar hoy.',
      'views_today', v_views,
      'views_needed', v_needed
    );
  END IF;

  UPDATE ad_reward_progress
  SET claimed = true, updated_at = now()
  WHERE user_id = v_uid AND day = v_day;

  UPDATE profiles SET bones = bones + v_bones WHERE id = v_uid;

  INSERT INTO operation_log (user_id, operation, amount)
  VALUES (v_uid, 'ad_reward', v_bones);

  RETURN jsonb_build_object(
    'ok', true,
    'amount', v_bones,
    'claimed_today', true
  );
END;
$$;

REVOKE EXECUTE ON FUNCTION claim_ad_reward() FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION claim_ad_reward() TO authenticated;
