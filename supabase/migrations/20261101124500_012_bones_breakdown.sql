/*
# 012 — Registro de huesos por origen (desglose en la billetera)

Petición de Ronaldo (2026-11-01): todas las cuentas tendrán un registro
de huesos. En la billetera se verá la cantidad total de huesos y de USDT,
y al tocar los huesos se mostrará cómo se consiguieron:
minados, referidos, anuncios, depósitos, etc.

Implementación:
- El desglose se calcula desde operation_log, que ya registra todas las
  operaciones económicas (claim, referral_reward, deposit_approved,
  buy, upgrade, withdrawal_request, withdrawal_rejected, transfer).
- Cuando se integren los anuncios (última fase), sus recompensas se
  registrarán con la operación 'ad_reward' y aparecerán aquí sin
  cambios adicionales.
- 'initial_other' es el saldo inicial (100 huesos para cuentas nuevas)
  más cualquier ajuste: se calcula como residuo para que el desglose
  siempre cuadre con el total conseguido.

Se reemplaza get_wallet_data() de la migración 011 añadiendo el campo
'bones_breakdown' con esta estructura:
{
  "mined": ...,          -- sum(claim)
  "referrals": ...,      -- sum(referral_reward)
  "ads": ...,            -- sum(ad_reward)  [fase de anuncios]
  "deposits": ...,       -- sum(deposit_approved)
  "initial_other": ...,  -- saldo inicial y ajustes (residuo)
  "total_earned": ...,   -- suma de los orígenes anteriores
  "current_total": ...,  -- bones + warehouse_bones
  "in_warehouse": ...,   -- warehouse_bones (minados, retirables)
  "spendable": ...,      -- bones (gastables, no retirables directos)
  "spent": ...,          -- sum(buy) + sum(upgrade)
  "withdrawn_net": ...   -- sum(withdrawal_request) - sum(withdrawal_rejected)
}
*/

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
  v_referrals bigint;
  v_ads bigint;
  v_dep_credited bigint;
  v_spent bigint;
  v_wd_net bigint;
  v_current bigint;
  v_initial_other bigint;
  v_total_earned bigint;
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
  INTO v_mined, v_referrals, v_ads, v_dep_credited, v_spent, v_wd_net
  FROM operation_log
  WHERE user_id = v_uid;

  v_current := v_bones + v_warehouse;
  -- Residuo: saldo inicial (y ajustes) para que los orígenes cuadren.
  v_initial_other := v_current - (v_mined + v_referrals + v_ads + v_dep_credited) + v_spent + v_wd_net;
  v_total_earned := v_mined + v_referrals + v_ads + v_dep_credited + v_initial_other;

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
    'withdrawals', COALESCE(v_withdrawals, '[]'::jsonb),
    'bones_breakdown', jsonb_build_object(
      'mined', v_mined,
      'referrals', v_referrals,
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
