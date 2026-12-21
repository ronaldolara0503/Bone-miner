import { useState } from 'react';
import { Warehouse, ChevronUp, Check, Lock, Loader2 } from 'lucide-react';
import { STORAGE_LEVELS } from '@/dogs';
import { formatBones } from '@/useGame';
import type { GameApi } from '@/useGame';

interface StorageViewProps {
  api: GameApi;
  onToast: (msg: string, variant?: 'info' | 'error' | 'success') => void;
}

export default function StorageView({ api, onToast }: StorageViewProps) {
  const [busy, setBusy] = useState(false);
  const current = STORAGE_LEVELS[api.storageLevel];
  const next = STORAGE_LEVELS[api.storageLevel + 1];
  const fillPct = Math.min(100, (api.warehouseBones / api.storageCapacity) * 100);

  const handleUpgrade = async () => {
    setBusy(true);
    const r = await api.upgradeStorage();
    setBusy(false);
    if (!r.ok) onToast(r.error ?? 'No se pudo mejorar.', 'error');
    else onToast(`¡Almacén mejorado al nivel ${api.storageLevel + 2}!`, 'success');
  };

  return (
    <div className="space-y-5">
      <div className="px-1">
        <h1 className="text-xl font-extrabold text-gold-200">Almacén</h1>
        <p className="text-sm text-gray-500">Mejora la capacidad máxima de tus huesos.</p>
      </div>

      {/* Current state */}
      <section className="rounded-3xl border border-gold-900/40 bg-gradient-to-br from-ink-700 to-ink-800 p-5 shadow-card">
        <div className="flex items-center gap-3">
          <div className="grid h-12 w-12 place-items-center rounded-2xl bg-gold-500/10 ring-1 ring-gold-500/30">
            <Warehouse className="h-6 w-6 text-gold-300" />
          </div>
          <div>
            <p className="text-xs uppercase tracking-wider text-gray-500">Nivel actual</p>
            <p className="text-lg font-extrabold text-gold-200">
              Nivel {api.storageLevel + 1} · {formatBones(current.capacity)} huesos
            </p>
          </div>
        </div>
        <div className="mt-4">
          <div className="flex justify-between text-xs">
            <span className="text-gray-400">Ocupado</span>
            <span className="tabular text-gray-300">
              {formatBones(api.warehouseBones)} / {formatBones(api.storageCapacity)}
            </span>
          </div>
          <div className="mt-1.5 h-3 overflow-hidden rounded-full bg-ink-500">
            <div
              className={`h-full rounded-full transition-all duration-500 ${
                fillPct >= 95 ? 'bg-red-500' : 'bg-gradient-to-r from-gold-300 to-gold-500'
              }`}
              style={{ width: `${fillPct}%` }}
            />
          </div>
          {fillPct >= 95 && (
            <p className="mt-2 text-xs font-medium text-red-300">
              Almacén casi lleno. Mejora para seguir acumulando.
            </p>
          )}
        </div>
        <div className="mt-3 flex items-center gap-2 rounded-xl bg-ink-800 px-3 py-2 text-xs">
          <span className="text-gray-500">Huesos disponibles para gastar:</span>
          <span className="tabular font-bold text-amber-300">{formatBones(api.bones)}</span>
        </div>
      </section>

      {/* Levels list */}
      <section>
        <h2 className="mb-3 px-1 text-sm font-bold uppercase tracking-wider text-gray-400">
          Todos los niveles
        </h2>
        <div className="space-y-2.5">
          {STORAGE_LEVELS.map((lvl, idx) => {
            const isCurrent = idx === api.storageLevel;
            const isPast = idx < api.storageLevel;
            const isNext = idx === api.storageLevel + 1;
            const canBuy = isNext && next && api.bones >= next.upgradeCost;

            return (
              <div
                key={idx}
                className={`flex items-center gap-3 rounded-2xl border p-4 shadow-card transition-colors ${
                  isCurrent
                    ? 'border-gold-600/50 bg-gold-500/5'
                    : isPast
                      ? 'border-ink-600 bg-ink-700/50'
                      : 'border-ink-500 bg-ink-700'
                }`}
              >
                <div
                  className={`grid h-10 w-10 shrink-0 place-items-center rounded-xl text-sm font-extrabold ${
                    isPast
                      ? 'bg-emerald-500/15 text-emerald-300'
                      : isCurrent
                        ? 'bg-gold-500/20 text-gold-300'
                        : 'bg-ink-600 text-gray-500'
                  }`}
                >
                  {isPast ? <Check className="h-5 w-5" /> : idx + 1}
                </div>
                <div className="flex-1">
                  <p className="font-bold text-gray-100">Nivel {idx + 1}</p>
                  <p className="text-xs text-gray-500">Capacidad: {formatBones(lvl.capacity)} huesos</p>
                </div>
                {isCurrent ? (
                  <span className="rounded-full bg-gold-500/15 px-3 py-1 text-xs font-bold text-gold-300">
                    Actual
                  </span>
                ) : isPast ? (
                  <span className="text-xs text-gray-600">Completado</span>
                ) : isNext ? (
                  <button
                    onClick={handleUpgrade}
                    disabled={!canBuy || busy}
                    className="flex items-center gap-1.5 rounded-2xl bg-gradient-to-r from-gold-300 to-gold-500 px-4 py-2 text-xs font-bold text-ink-900 transition-transform active:scale-95 disabled:cursor-not-allowed disabled:opacity-40"
                  >
                    {busy ? (
                      <Loader2 className="h-4 w-4 animate-spin" />
                    ) : canBuy ? (
                      <>
                        <ChevronUp className="h-4 w-4" />
                        {formatBones(lvl.upgradeCost)}
                      </>
                    ) : (
                      <>
                        <Lock className="h-3.5 w-3.5" />
                        {formatBones(lvl.upgradeCost)}
                      </>
                    )}
                  </button>
                ) : (
                  <span className="flex items-center gap-1 text-xs tabular text-gray-600">
                    <Lock className="h-3.5 w-3.5" />
                    {formatBones(lvl.upgradeCost)}
                  </span>
                )}
              </div>
            );
          })}
        </div>
      </section>

      {!next && (
        <div className="rounded-2xl border border-emerald-700/40 bg-emerald-500/5 p-4 text-center text-sm text-emerald-300">
          ¡Almacén al máximo! Has alcanzado la capacidad de 100.000 huesos.
        </div>
      )}
    </div>
  );
}
