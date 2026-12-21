import { useEffect, useState, useCallback } from 'react';
import {
  Users, Copy, Check, Gift, Bone, TrendingUp, Loader2, Link2, Award,
} from 'lucide-react';
import { supabase } from '@/lib/supabase';
import { formatBones } from '@/useGame';

interface ReferralHistoryEntry {
  referred_id: string;
  reward_amount: number;
  rewarded: boolean;
  created_at: string;
}

interface ReferralData {
  referral_code: string;
  total_referrals: number;
  rewarded_count: number;
  bones_earned: number;
  next_reward: number;
  max_referrals: number;
  max_bones: number;
  history: ReferralHistoryEntry[];
}

interface ReferralsViewProps {
  onToast: (msg: string, variant?: 'info' | 'error' | 'success') => void;
}

export default function ReferralsView({ onToast }: ReferralsViewProps) {
  const [data, setData] = useState<ReferralData | null>(null);
  const [loading, setLoading] = useState(true);
  const [copied, setCopied] = useState(false);

  const load = useCallback(async () => {
    const { data: result, error } = await supabase.rpc('get_referral_data');
    if (error || !result) {
      setLoading(false);
      return;
    }
    setData(result as ReferralData);
    setLoading(false);
  }, []);

  useEffect(() => {
    load();
  }, [load]);

  const handleCopyLink = async () => {
    if (!data) return;
    const link = `${window.location.origin}${window.location.pathname}?ref=${data.referral_code}`;
    try {
      await navigator.clipboard.writeText(link);
      setCopied(true);
      onToast('Enlace copiado al portapapeles.', 'success');
      setTimeout(() => setCopied(false), 2000);
    } catch {
      onToast('No se pudo copiar el enlace.', 'error');
    }
  };

  const handleCopyCode = async () => {
    if (!data) return;
    try {
      await navigator.clipboard.writeText(data.referral_code);
      onToast('Código copiado.', 'success');
    } catch {
      onToast('No se pudo copiar el código.', 'error');
    }
  };

  if (loading) {
    return (
      <div className="flex items-center justify-center py-20">
        <Loader2 className="h-6 w-6 animate-spin text-gold-400" />
      </div>
    );
  }

  if (!data) {
    return (
      <div className="py-20 text-center text-sm text-gray-500">
        No se pudo cargar la información de referidos.
      </div>
    );
  }

  const progressPct = Math.min(100, (data.rewarded_count / data.max_referrals) * 100);
  const atLimit = data.rewarded_count >= data.max_referrals;
  const link = `${window.location.origin}${window.location.pathname}?ref=${data.referral_code}`;

  const stats = [
    { label: 'Referidos totales', value: data.total_referrals, icon: Users, accent: 'text-sky-300' },
    { label: 'Con recompensa', value: data.rewarded_count, icon: Award, accent: 'text-emerald-300' },
    { label: 'Huesos ganados', value: formatBones(data.bones_earned), icon: Bone, accent: 'text-gold-300' },
    { label: 'Próxima recompensa', value: atLimit ? '—' : `+${data.next_reward}`, icon: TrendingUp, accent: 'text-amber-300' },
  ];

  return (
    <div className="space-y-5">
      <div className="px-1">
        <h1 className="text-xl font-extrabold text-gold-200">Referidos</h1>
        <p className="text-sm text-gray-500">Invita amigos y gana huesos.</p>
      </div>

      {/* Referral code + link card */}
      <section className="rounded-3xl border border-gold-900/40 bg-gradient-to-br from-ink-700 to-ink-800 p-5 shadow-card">
        <div className="flex items-center gap-2">
          <Gift className="h-5 w-5 text-gold-400" />
          <h2 className="font-bold text-gray-100">Tu código de invitación</h2>
        </div>

        <div className="mt-3 flex items-center gap-2">
          <div className="flex-1 rounded-xl bg-ink-900 px-4 py-3 text-center">
            <p className="text-2xl font-extrabold tracking-widest text-gold-300">
              {data.referral_code}
            </p>
          </div>
          <button
            onClick={handleCopyCode}
            className="grid h-12 w-12 shrink-0 place-items-center rounded-xl bg-ink-600 text-gray-300 ring-1 ring-gray-700 transition-colors hover:text-white"
            title="Copiar código"
          >
            <Copy className="h-5 w-5" />
          </button>
        </div>

        <div className="mt-3">
          <label className="mb-1.5 block text-xs font-semibold uppercase tracking-wider text-gray-400">
            Enlace personal
          </label>
          <div className="flex items-center gap-2">
            <div className="flex-1 truncate rounded-xl bg-ink-900 px-3 py-2.5 text-xs text-gray-400">
              {link}
            </div>
            <button
              onClick={handleCopyLink}
              className={`flex shrink-0 items-center gap-1.5 rounded-xl px-3 py-2.5 text-xs font-bold transition-all active:scale-95 ${
                copied
                  ? 'bg-emerald-500/15 text-emerald-300 ring-1 ring-emerald-500/30'
                  : 'bg-gold-500/15 text-gold-300 ring-1 ring-gold-500/30'
              }`}
            >
              {copied ? <Check className="h-4 w-4" /> : <Link2 className="h-4 w-4" />}
              {copied ? 'Copiado' : 'Copiar'}
            </button>
          </div>
        </div>
      </section>

      {/* Stats grid */}
      <section className="grid grid-cols-2 gap-3">
        {stats.map((s) => {
          const Icon = s.icon;
          return (
            <div key={s.label} className="rounded-2xl border border-ink-500 bg-ink-700 p-4 shadow-card">
              <Icon className={`h-5 w-5 ${s.accent}`} />
              <p className="mt-2 text-xl font-extrabold tabular text-gray-100">{s.value}</p>
              <p className="text-xs text-gray-500">{s.label}</p>
            </div>
          );
        })}
      </section>

      {/* Progress bar */}
      <section className="rounded-2xl border border-ink-500 bg-ink-700 p-4 shadow-card">
        <div className="flex items-center justify-between text-sm">
          <span className="font-semibold text-gray-300">Progreso de recompensas</span>
          <span className="tabular text-gray-400">
            {data.rewarded_count} / {data.max_referrals}
          </span>
        </div>
        <div className="mt-2 h-3 overflow-hidden rounded-full bg-ink-500">
          <div
            className={`h-full rounded-full transition-all duration-500 ${
              atLimit ? 'bg-emerald-500' : 'bg-gradient-to-r from-gold-300 to-gold-500'
            }`}
            style={{ width: `${progressPct}%` }}
          />
        </div>
        <div className="mt-2 flex items-center justify-between text-xs">
          <span className="text-gray-500">
            Máximo: {formatBones(data.max_bones)} huesos
          </span>
          {atLimit ? (
            <span className="font-semibold text-emerald-300">Límite alcanzado</span>
          ) : (
            <span className="text-gray-500">
              {formatBones(data.bones_earned)} / {formatBones(data.max_bones)} ganados
            </span>
          )}
        </div>
      </section>

      {/* Reward tiers info */}
      <section className="rounded-2xl border border-ink-500 bg-ink-700 p-4 shadow-card">
        <h2 className="mb-3 text-sm font-bold uppercase tracking-wider text-gray-400">
          Cómo funcionan las recompensas
        </h2>
        <div className="space-y-2 text-xs">
          <div className="flex items-center justify-between rounded-lg bg-ink-800 px-3 py-2">
            <span className="text-gray-400">Referidos 1–9</span>
            <span className="font-bold tabular text-gold-300">10 huesos c/u</span>
          </div>
          <div className="flex items-center justify-between rounded-lg bg-ink-800 px-3 py-2">
            <span className="text-gray-400">Referidos 10–20</span>
            <span className="font-bold tabular text-gold-300">15 huesos c/u</span>
          </div>
          <div className="flex items-center justify-between rounded-lg bg-ink-800 px-3 py-2">
            <span className="text-gray-400">Referido 21 en adelante</span>
            <span className="font-bold tabular text-gray-500">Sin recompensa</span>
          </div>
          <div className="flex items-center justify-between rounded-lg bg-gold-500/5 px-3 py-2 ring-1 ring-gold-700/30">
            <span className="text-gray-300">Máximo acumulado</span>
            <span className="font-bold tabular text-gold-300">255 huesos</span>
          </div>
        </div>
      </section>

      {/* Reward history */}
      <section>
        <h2 className="mb-3 px-1 text-sm font-bold uppercase tracking-wider text-gray-400">
          Historial de recompensas
        </h2>
        {data.history.length === 0 ? (
          <div className="rounded-2xl border border-dashed border-ink-400 bg-ink-700/50 p-6 text-center">
            <Users className="mx-auto h-8 w-8 text-gray-600" />
            <p className="mt-2 text-sm text-gray-500">
              Aún no tienes referidos. Comparte tu enlace para empezar a ganar huesos.
            </p>
          </div>
        ) : (
          <div className="space-y-2">
            {data.history.map((entry, idx) => {
              const date = new Date(entry.created_at);
              const dateStr = date.toLocaleDateString('es-ES', {
                day: '2-digit', month: 'short', year: 'numeric',
              });
              const rewardNum = data.history.length - idx;
              return (
                <div
                  key={entry.referred_id}
                  className="flex items-center gap-3 rounded-2xl border border-ink-500 bg-ink-700 p-3 shadow-card"
                >
                  <div className={`grid h-9 w-9 shrink-0 place-items-center rounded-xl text-xs font-extrabold ${
                    entry.reward_amount > 0
                      ? 'bg-gold-500/15 text-gold-300'
                      : 'bg-ink-600 text-gray-500'
                  }`}>
                    #{rewardNum}
                  </div>
                  <div className="flex-1">
                    <p className="text-xs font-medium text-gray-300">
                      {entry.reward_amount > 0 ? 'Recompensa concedida' : 'Sin recompensa (límite)'}
                    </p>
                    <p className="text-[10px] text-gray-600">{dateStr}</p>
                  </div>
                  <div className="text-right">
                    {entry.reward_amount > 0 ? (
                      <p className="flex items-center gap-1 text-sm font-bold tabular text-gold-300">
                        <Bone className="h-3 w-3" />
                        +{formatBones(entry.reward_amount)}
                      </p>
                    ) : (
                      <p className="text-sm font-bold text-gray-600">—</p>
                    )}
                  </div>
                </div>
              );
            })}
          </div>
        )}
      </section>
    </div>
  );
}
