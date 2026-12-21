import { useEffect, useState, useCallback } from 'react';
import {
  Gift, CalendarCheck, Megaphone, Loader2, CheckCircle2, Bone,
  CalendarDays, CalendarRange, History,
} from 'lucide-react';
import { supabase } from '@/lib/supabase';
import { formatBones, type GameApi } from '@/useGame';

interface DailyRewardData {
  amount: number;
  claimed_today: boolean;
  claim_day: string;
}

interface AdHistoryEntry {
  operation: string;
  amount: number;
  created_at: string;
}

interface AdRewardsStatus {
  config: {
    views_needed: number;
    daily_bones: number;
    weekly_per_ad: number;
    monthly_per_ad: number;
  };
  daily: {
    views_today: number;
    views_needed: number;
    bones: number;
    claimed_today: boolean;
    can_claim: boolean;
  };
  weekly: {
    period_start: string;
    period_end: string;
    valid_ads: number;
    per_ad: number;
    accrued_bones: number;
    claimed_bones: number | null;
    claimed: boolean;
    can_claim: boolean;
  };
  monthly: {
    period_start: string;
    period_end: string;
    valid_ads: number;
    per_ad: number;
    accrued_bones: number;
    claimed_bones: number | null;
    claimed: boolean;
    can_claim: boolean;
  };
  history: AdHistoryEntry[];
}

interface RewardsViewProps {
  api: GameApi;
  onToast: (msg: string, variant?: 'info' | 'error' | 'success') => void;
}

function fmtDay(isoDate: string): string {
  const d = new Date(`${isoDate}T12:00:00`);
  return d.toLocaleDateString('es-ES', { day: 'numeric', month: 'short' });
}

function fmtDateTime(iso: string): string {
  const d = new Date(iso);
  return `${d.toLocaleDateString('es-ES', { day: '2-digit', month: 'short' })} · ${d.toLocaleTimeString('es-ES', { hour: '2-digit', minute: '2-digit' })}`;
}

function adHistoryLabel(op: string): string {
  switch (op) {
    case 'ad_reward': return 'Recompensa diaria por anuncios';
    case 'ad_reward_weekly': return 'Recompensa semanal por anuncios';
    case 'ad_reward_monthly': return 'Recompensa mensual por anuncios';
    default: return op;
  }
}

export default function RewardsView({ api, onToast }: RewardsViewProps) {
  const [data, setData] = useState<DailyRewardData | null>(null);
  const [ads, setAds] = useState<AdRewardsStatus | null>(null);
  const [loading, setLoading] = useState(true);
  const [claiming, setClaiming] = useState(false);
  const [claimingDaily, setClaimingDaily] = useState(false);
  const [claimingWeekly, setClaimingWeekly] = useState(false);
  const [claimingMonthly, setClaimingMonthly] = useState(false);

  const load = useCallback(async () => {
    const [dailyRes, adsRes] = await Promise.all([
      supabase.rpc('get_daily_reward'),
      supabase.rpc('get_ad_rewards_status'),
    ]);
    if (!dailyRes.error && dailyRes.data) {
      setData(dailyRes.data as DailyRewardData);
    }
    if (!adsRes.error && adsRes.data) {
      setAds(adsRes.data as AdRewardsStatus);
    }
    setLoading(false);
  }, []);

  useEffect(() => {
    load();
  }, [load]);

  const handleClaim = async () => {
    setClaiming(true);
    const { data: result, error } = await supabase.rpc('claim_daily_reward');
    setClaiming(false);

    if (error || !result) {
      onToast('No se pudo reclamar la recompensa. Inténtalo de nuevo.', 'error');
      return;
    }

    const res = result as { ok: boolean; error?: string; amount?: number };
    if (!res.ok) {
      onToast(res.error ?? 'Ya reclamaste la recompensa de hoy.', 'error');
      setData((d) => (d ? { ...d, claimed_today: true } : d));
      return;
    }

    onToast(`¡Recompensa diaria reclamada! +${formatBones(res.amount ?? 10)} huesos`, 'success');
    setData((d) => (d ? { ...d, claimed_today: true } : d));
    await api.reload();
  };

  const handleClaimAds = async (
    rpc: 'claim_ad_reward' | 'claim_ad_reward_weekly' | 'claim_ad_reward_monthly',
    setBusy: (b: boolean) => void,
    successMsg: string,
    fallbackAmount: number,
  ) => {
    setBusy(true);
    const { data: result, error } = await supabase.rpc(rpc);
    setBusy(false);

    if (error || !result) {
      onToast('No se pudo reclamar la recompensa. Inténtalo de nuevo.', 'error');
      return;
    }

    const res = result as { ok: boolean; error?: string; amount?: number };
    if (!res.ok) {
      onToast(res.error ?? 'Todavía no puedes reclamar esta recompensa.', 'error');
      await load();
      return;
    }

    onToast(`${successMsg} +${formatBones(res.amount ?? fallbackAmount)} huesos`, 'success');
    await load();
    await api.reload();
  };

  if (loading) {
    return (
      <div className="flex items-center justify-center py-20">
        <Loader2 className="h-6 w-6 animate-spin text-gold-400" />
      </div>
    );
  }

  const amount = data?.amount ?? 10;
  const claimed = data?.claimed_today ?? false;
  const cfg = ads?.config;
  const daily = ads?.daily;
  const weekly = ads?.weekly;
  const monthly = ads?.monthly;
  const history = ads?.history ?? [];

  return (
    <div className="space-y-4">
      <div className="flex items-center gap-2">
        <Gift className="h-5 w-5 text-gold-400" />
        <h2 className="text-lg font-extrabold text-gray-50">Recompensas</h2>
      </div>

      {/* Daily login reward */}
      <section className="rounded-3xl border border-white/5 bg-ink-800 p-5">
        <div className="flex items-start gap-3">
          <div className="grid h-11 w-11 shrink-0 place-items-center rounded-2xl bg-lime-500/10 text-lime-300">
            <CalendarCheck className="h-6 w-6" />
          </div>
          <div className="min-w-0 flex-1">
            <h3 className="font-bold text-gray-50">Recompensa diaria</h3>
            <p className="mt-0.5 text-sm text-gray-400">
              Entra cada día y reclama <span className="font-bold text-gold-300">{formatBones(amount)} huesos</span> gratis.
              Se suman a tu saldo gastable y quedan registrados en tu billetera como recompensa diaria.
            </p>
          </div>
        </div>

        {claimed ? (
          <div className="mt-4 flex items-center gap-2 rounded-2xl bg-emerald-500/10 px-4 py-3 text-sm font-semibold text-emerald-300">
            <CheckCircle2 className="h-5 w-5 shrink-0" />
            Ya reclamaste la recompensa de hoy. Vuelve mañana por más.
          </div>
        ) : (
          <button
            onClick={handleClaim}
            disabled={claiming}
            className="mt-4 flex w-full items-center justify-center gap-2 rounded-2xl bg-gold-500 px-4 py-3 font-extrabold text-ink-900 transition hover:bg-gold-400 disabled:opacity-60"
          >
            {claiming ? (
              <Loader2 className="h-5 w-5 animate-spin" />
            ) : (
              <Bone className="h-5 w-5" />
            )}
            Reclamar {formatBones(amount)} huesos
          </button>
        )}
      </section>

      {/* Ad rewards — three independent tracks fed by the same valid ad:
          daily goal, weekly accrual and monthly accrual. Views only move
          when the provider's server confirms each task (S2S postback). */}
      <section className="rounded-3xl border border-white/5 bg-ink-800 p-5">
        <div className="flex items-start gap-3">
          <div className="grid h-11 w-11 shrink-0 place-items-center rounded-2xl bg-fuchsia-500/10 text-fuchsia-300">
            <Megaphone className="h-6 w-6" />
          </div>
          <div className="min-w-0 flex-1">
            <h3 className="font-bold text-gray-50">Gana huesos con anuncios</h3>
            <p className="mt-0.5 text-sm text-gray-400">
              Cada anuncio completado suma a las tres recompensas a la vez: la meta diaria,
              el acumulado semanal y el acumulado mensual. Todo va a tu saldo gastable.
            </p>
          </div>
        </div>

        {/* Daily ad goal */}
        <div className="mt-4 rounded-2xl border border-white/5 bg-white/[0.02] p-4">
          <div className="flex items-center gap-2">
            <CalendarDays className="h-4 w-4 text-fuchsia-300" />
            <h4 className="text-sm font-bold text-gray-100">Meta diaria</h4>
          </div>
          <p className="mt-1 text-sm text-gray-400">
            Completa <span className="font-bold text-gray-200">{daily?.views_needed ?? cfg?.views_needed ?? 5} anuncios</span> hoy y gana{' '}
            <span className="font-bold text-gold-300">{formatBones(daily?.bones ?? cfg?.daily_bones ?? 15)} huesos</span>.
          </p>
          <div className="mt-3">
            <div className="flex items-center justify-between text-xs font-semibold text-gray-400">
              <span>Anuncios de hoy</span>
              <span className="tabular">
                {Math.min(daily?.views_today ?? 0, daily?.views_needed ?? 5)} / {daily?.views_needed ?? 5}
              </span>
            </div>
            <div className="mt-1.5 h-2 overflow-hidden rounded-full bg-white/5">
              <div
                className="h-full rounded-full bg-fuchsia-400 transition-all"
                style={{
                  width: `${Math.min(100, ((daily?.views_today ?? 0) / Math.max(1, daily?.views_needed ?? 5)) * 100)}%`,
                }}
              />
            </div>
          </div>

          {daily?.claimed_today ? (
            <div className="mt-3 flex items-center gap-2 rounded-2xl bg-emerald-500/10 px-4 py-3 text-sm font-semibold text-emerald-300">
              <CheckCircle2 className="h-5 w-5 shrink-0" />
              Ya ganaste la meta diaria de hoy. Vuelve mañana.
            </div>
          ) : daily?.can_claim ? (
            <button
              onClick={() => handleClaimAds('claim_ad_reward', setClaimingDaily, '¡Meta diaria reclamada!', daily?.bones ?? 15)}
              disabled={claimingDaily}
              className="mt-3 flex w-full items-center justify-center gap-2 rounded-2xl bg-gold-500 px-4 py-3 font-extrabold text-ink-900 transition hover:bg-gold-400 disabled:opacity-60"
            >
              {claimingDaily ? (
                <Loader2 className="h-5 w-5 animate-spin" />
              ) : (
                <Bone className="h-5 w-5" />
              )}
              Reclamar {formatBones(daily.bones)} huesos
            </button>
          ) : (
            <button
              disabled
              className="mt-3 w-full cursor-not-allowed rounded-2xl bg-white/5 px-4 py-3 font-extrabold text-gray-500"
            >
              Te faltan {(daily?.views_needed ?? 5) - Math.min(daily?.views_today ?? 0, daily?.views_needed ?? 5)} anuncios hoy
            </button>
          )}
        </div>

        {/* Weekly accrual */}
        <div className="mt-3 rounded-2xl border border-white/5 bg-white/[0.02] p-4">
          <div className="flex items-center gap-2">
            <CalendarRange className="h-4 w-4 text-sky-300" />
            <h4 className="text-sm font-bold text-gray-100">Acumulado semanal</h4>
          </div>
          <p className="mt-1 text-sm text-gray-400">
            Cada anuncio de esta semana suma <span className="font-bold text-gold-300">{formatBones(weekly?.per_ad ?? cfg?.weekly_per_ad ?? 2)} huesos</span>.
            Reclámalos una vez por semana.
          </p>
          {weekly && (
            <p className="mt-2 text-xs font-semibold text-gray-500">
              Semana del {fmtDay(weekly.period_start)} al {fmtDay(weekly.period_end)} · {weekly.valid_ads} anuncios válidos ·{' '}
              <span className="text-gold-300">{formatBones(weekly.accrued_bones)} huesos acumulados</span>
            </p>
          )}

          {weekly?.claimed ? (
            <div className="mt-3 flex items-center gap-2 rounded-2xl bg-emerald-500/10 px-4 py-3 text-sm font-semibold text-emerald-300">
              <CheckCircle2 className="h-5 w-5 shrink-0" />
              Ya reclamaste esta semana{weekly.claimed_bones != null ? `: +${formatBones(weekly.claimed_bones)} huesos` : ''}.
            </div>
          ) : weekly?.can_claim ? (
            <button
              onClick={() => handleClaimAds('claim_ad_reward_weekly', setClaimingWeekly, '¡Recompensa semanal reclamada!', weekly?.accrued_bones ?? 0)}
              disabled={claimingWeekly}
              className="mt-3 flex w-full items-center justify-center gap-2 rounded-2xl bg-gold-500 px-4 py-3 font-extrabold text-ink-900 transition hover:bg-gold-400 disabled:opacity-60"
            >
              {claimingWeekly ? (
                <Loader2 className="h-5 w-5 animate-spin" />
              ) : (
                <Bone className="h-5 w-5" />
              )}
              Reclamar {formatBones(weekly.accrued_bones)} huesos
            </button>
          ) : (
            <button
              disabled
              className="mt-3 w-full cursor-not-allowed rounded-2xl bg-white/5 px-4 py-3 font-extrabold text-gray-500"
            >
              Sin huesos semanales por reclamar todavía
            </button>
          )}
        </div>

        {/* Monthly accrual */}
        <div className="mt-3 rounded-2xl border border-white/5 bg-white/[0.02] p-4">
          <div className="flex items-center gap-2">
            <CalendarRange className="h-4 w-4 text-violet-300" />
            <h4 className="text-sm font-bold text-gray-100">Acumulado mensual</h4>
          </div>
          <p className="mt-1 text-sm text-gray-400">
            Cada anuncio de este mes suma <span className="font-bold text-gold-300">{formatBones(monthly?.per_ad ?? cfg?.monthly_per_ad ?? 1)} hueso</span>.
            Reclámalos una vez por mes.
          </p>
          {monthly && (
            <p className="mt-2 text-xs font-semibold text-gray-500">
              Mes del {fmtDay(monthly.period_start)} al {fmtDay(monthly.period_end)} · {monthly.valid_ads} anuncios válidos ·{' '}
              <span className="text-gold-300">{formatBones(monthly.accrued_bones)} huesos acumulados</span>
            </p>
          )}

          {monthly?.claimed ? (
            <div className="mt-3 flex items-center gap-2 rounded-2xl bg-emerald-500/10 px-4 py-3 text-sm font-semibold text-emerald-300">
              <CheckCircle2 className="h-5 w-5 shrink-0" />
              Ya reclamaste este mes{monthly.claimed_bones != null ? `: +${formatBones(monthly.claimed_bones)} huesos` : ''}.
            </div>
          ) : monthly?.can_claim ? (
            <button
              onClick={() => handleClaimAds('claim_ad_reward_monthly', setClaimingMonthly, '¡Recompensa mensual reclamada!', monthly?.accrued_bones ?? 0)}
              disabled={claimingMonthly}
              className="mt-3 flex w-full items-center justify-center gap-2 rounded-2xl bg-gold-500 px-4 py-3 font-extrabold text-ink-900 transition hover:bg-gold-400 disabled:opacity-60"
            >
              {claimingMonthly ? (
                <Loader2 className="h-5 w-5 animate-spin" />
              ) : (
                <Bone className="h-5 w-5" />
              )}
              Reclamar {formatBones(monthly.accrued_bones)} huesos
            </button>
          ) : (
            <button
              disabled
              className="mt-3 w-full cursor-not-allowed rounded-2xl bg-white/5 px-4 py-3 font-extrabold text-gray-500"
            >
              Sin huesos mensuales por reclamar todavía
            </button>
          )}
        </div>

        <p className="mt-3 text-center text-xs text-gray-500">
          Los anuncios cuentan solo cuando el proveedor confirma que cada tarea se completó.
          El proveedor se conecta en la última fase del proyecto.
        </p>

        {/* Claim history */}
        {history.length > 0 && (
          <div className="mt-4 border-t border-white/5 pt-4">
            <div className="flex items-center gap-2">
              <History className="h-4 w-4 text-gray-400" />
              <h4 className="text-sm font-bold text-gray-100">Recompensas reclamadas</h4>
            </div>
            <div className="mt-2 space-y-1.5">
              {history.map((h, i) => (
                <div key={i} className="flex items-center justify-between rounded-xl bg-white/[0.02] px-3 py-2">
                  <div className="min-w-0">
                    <p className="truncate text-sm font-semibold text-gray-200">{adHistoryLabel(h.operation)}</p>
                    <p className="text-[11px] text-gray-500">{fmtDateTime(h.created_at)}</p>
                  </div>
                  <span className="shrink-0 text-sm font-bold text-emerald-300">+{formatBones(h.amount)}</span>
                </div>
              ))}
            </div>
          </div>
        )}
      </section>
    </div>
  );
}
