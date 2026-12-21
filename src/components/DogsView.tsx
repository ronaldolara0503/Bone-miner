import { useState } from 'react';
import { Bone, Clock, CheckCircle2, Lock, Loader2 } from 'lucide-react';
import type { DogStatus, GameApi } from '@/useGame';
import { formatBones, formatDuration } from '@/useGame';

interface DogsViewProps {
  api: GameApi;
  onToast: (msg: string, variant?: 'info' | 'error' | 'success') => void;
}

function progressPct(d: DogStatus): number {
  if (d.cap <= 0) return 0;
  return Math.min(100, (d.pending / d.cap) * 100);
}

export default function DogsView({ api, onToast }: DogsViewProps) {
  const [pendingOp, setPendingOp] = useState<number | null>(null);

  const handleBuy = async (typeId: number) => {
    setPendingOp(typeId);
    const r = await api.buyDog(typeId);
    setPendingOp(null);
    if (!r.ok) onToast(r.error ?? 'No se pudo comprar.', 'error');
    else onToast('¡Perro comprado! Ya está minando huesos.', 'success');
  };

  const handleClaim = async (typeId: number) => {
    setPendingOp(typeId);
    const r = await api.claimDog(typeId);
    setPendingOp(null);
    if (!r.ok) {
      onToast(r.error ?? 'No se pudo reclamar.', 'error');
      return;
    }
    onToast(`Huesos reclamados: ${formatBones(r.claimed ?? 0)}.`, 'success');
  };

  return (
    <div className="space-y-4">
      <div className="px-1">
        <h1 className="text-xl font-extrabold text-gold-200">Mis perros</h1>
        <p className="text-sm text-gray-500">Compra perros mineros. Cada uno dura 7 días.</p>
      </div>

      {api.dogStatuses.map((d) => {
        const dog = d.dog;
        if (!dog) return null;
        const canAfford = api.bones >= dog.price;
        const needsDeposit = dog.id >= 2 && !api.hasDeposited;
        const isFull = api.warehouseBones >= api.storageCapacity;
        const isBusy = pendingOp === d.typeId;

        return (
          <div
            key={d.typeId}
            className={`overflow-hidden rounded-3xl border shadow-card transition-colors ${
              d.active
                ? 'border-gold-700/50 bg-gradient-to-br from-ink-700 to-ink-800'
                : 'border-ink-500 bg-ink-700'
            }`}
          >
            {/* Top row */}
            <div className="flex items-center gap-3 p-4">
              <div
                className={`grid h-14 w-14 shrink-0 place-items-center rounded-2xl text-3xl ${
                  d.active ? 'bg-gold-500/10 ring-1 ring-gold-500/30' : 'bg-ink-600'
                }`}
              >
                {dog.emoji}
              </div>
              <div className="min-w-0 flex-1">
                <div className="flex items-center gap-2">
                  <p className="font-bold text-gray-100">{dog.name}</p>
                  <span className="rounded-full bg-ink-600 px-2 py-0.5 text-[10px] font-bold text-gray-400">
                    #{dog.id}
                  </span>
                </div>
                <p className="text-xs text-gray-500">
                  {formatBones(dog.perDay)} huesos/día · límite {formatBones(dog.cap)}
                </p>
              </div>
              <div className="text-right">
                <p className="flex items-center gap-1 text-sm font-bold tabular text-gold-300">
                  <Bone className="h-3.5 w-3.5" />
                  {formatBones(dog.price)}
                </p>
                <p className="text-[10px] text-gray-600">precio</p>
              </div>
            </div>

            {/* Active state body */}
            {d.active && d.activeRecord ? (
              <div className="border-t border-ink-500/60 px-4 pb-4 pt-3">
                <div className="flex items-center justify-between text-xs">
                  <span className="text-gray-400">Acumulado</span>
                  <span className="tabular font-bold text-gold-300">
                    {formatBones(d.pending)} / {formatBones(d.cap)}
                  </span>
                </div>
                <div className="mt-1.5 h-2 overflow-hidden rounded-full bg-ink-500">
                  <div
                    className={`h-full rounded-full transition-all duration-500 ${
                      progressPct(d) >= 100 ? 'bg-amber-500 shimmer' : 'bg-gradient-to-r from-gold-300 to-gold-500'
                    }`}
                    style={{ width: `${progressPct(d)}%` }}
                  />
                </div>
                <div className="mt-2 flex items-center justify-between text-xs">
                  <span className="flex items-center gap-1 tabular text-gray-400">
                    <Clock className="h-3 w-3" />
                    {formatDuration(d.msRemaining)}
                  </span>
                  {progressPct(d) >= 100 && (
                    <span className="font-semibold text-amber-300">Límite alcanzado</span>
                  )}
                </div>

                <button
                  onClick={() => handleClaim(d.typeId)}
                  disabled={d.pending < 1 || isBusy}
                  className="mt-3 flex w-full items-center justify-center gap-2 rounded-2xl bg-gradient-to-r from-gold-300 to-gold-500 py-2.5 text-sm font-bold text-ink-900 transition-transform active:scale-95 disabled:cursor-not-allowed disabled:opacity-40"
                >
                  {isBusy ? (
                    <Loader2 className="h-4 w-4 animate-spin" />
                  ) : (
                    'Reclamar huesos'
                  )}
                </button>
              </div>
            ) : d.expired && d.activeRecord ? (
              <div className="border-t border-ink-500/60 px-4 pb-4 pt-3">
                <p className="mb-3 flex items-center gap-2 text-sm text-gray-400">
                  <Clock className="h-4 w-4 text-red-400" />
                  Este perro ha expirado. Puedes comprarlo de nuevo.
                </p>
                <button
                  onClick={() => handleBuy(d.typeId)}
                  disabled={!canAfford || needsDeposit || isBusy}
                  className="w-full rounded-2xl bg-gradient-to-r from-gold-300 to-gold-500 py-2.5 text-sm font-bold text-ink-900 transition-transform active:scale-95 disabled:cursor-not-allowed disabled:opacity-40"
                >
                  {isBusy ? (
                    <Loader2 className="mx-auto h-4 w-4 animate-spin" />
                  ) : needsDeposit ? 'Requiere depósito de 1 USDT' : canAfford ? 'Comprar de nuevo' : 'Huesos insuficientes'}
                </button>
              </div>
            ) : (
              <div className="border-t border-ink-500/60 px-4 pb-4 pt-3">
                <button
                  onClick={() => handleBuy(d.typeId)}
                  disabled={!canAfford || needsDeposit || isBusy}
                  className="w-full rounded-2xl bg-gradient-to-r from-gold-300 to-gold-500 py-2.5 text-sm font-bold text-ink-900 transition-transform active:scale-95 disabled:cursor-not-allowed disabled:opacity-40"
                >
                  {isBusy ? (
                    <Loader2 className="mx-auto h-4 w-4 animate-spin" />
                  ) : needsDeposit ? (
                    <span className="flex items-center justify-center gap-1.5 opacity-80">
                      <Lock className="h-4 w-4" /> Requiere depósito de 1 USDT
                    </span>
                  ) : canAfford ? (
                    <span className="flex items-center justify-center gap-1.5">
                      <Bone className="h-4 w-4" /> Comprar por {formatBones(dog.price)}
                    </span>
                  ) : (
                    <span className="flex items-center justify-center gap-1.5 opacity-80">
                      <Lock className="h-4 w-4" /> Necesitas {formatBones(dog.price)} huesos
                    </span>
                  )}
                </button>
                {needsDeposit && (
                  <p className="mt-2 text-center text-xs text-amber-300">
                    Este perro se desbloquea con un depósito aprobado de al menos 1 USDT. Solo el Cachorro se puede comprar sin depositar.
                  </p>
                )}
                {isFull && canAfford && !needsDeposit && (
                  <p className="mt-2 text-center text-xs text-amber-300">
                    Tu almacén está lleno — no podrás reclamar hasta mejorar.
                  </p>
                )}
              </div>
            )}
          </div>
        );
      })}

      <div className="rounded-2xl border border-dashed border-ink-400 bg-ink-700/40 p-3 text-center text-xs text-gray-500">
        <CheckCircle2 className="mx-auto mb-1 h-4 w-4 text-gray-600" />
        Solo un perro de cada tipo activo a la vez. Al expirar (7 días) puedes volver a comprarlo.
      </div>
    </div>
  );
}
