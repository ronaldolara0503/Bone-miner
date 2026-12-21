import { Bone, Dog, Warehouse, TrendingUp, Clock, ShieldCheck } from 'lucide-react';
import type { DogStatus } from '@/useGame';
import { formatBones, formatDuration } from '@/useGame';
import type { Tab } from './Nav';

interface HomeProps {
  bones: number;
  warehouseBones: number;
  usdt: number;
  capacity: number;
  storageLevel: number;
  dogStatuses: DogStatus[];
  goTo: (t: Tab) => void;
}

export default function Home({ bones, warehouseBones, usdt, capacity, storageLevel, dogStatuses, goTo }: HomeProps) {
  const activeCount = dogStatuses.filter((d) => d.active).length;
  const totalPending = dogStatuses.reduce((sum, d) => sum + (d.active ? d.pending : 0), 0);
  const fillPct = Math.min(100, (warehouseBones / capacity) * 100);

  const stats = [
    { label: 'Huesos disponibles', value: formatBones(bones), icon: Bone, accent: 'text-amber-300' },
    { label: 'En almacén', value: formatBones(warehouseBones), icon: Warehouse, accent: 'text-gold-300' },
    { label: 'USDT retirable', value: usdt.toFixed(2), icon: TrendingUp, accent: 'text-emerald-300' },
    { label: 'Nivel almacén', value: `${storageLevel + 1}/5`, icon: Dog, accent: 'text-sky-300' },
  ];

  return (
    <div className="space-y-5">
      {/* Hero */}
      <section className="relative overflow-hidden rounded-3xl border border-gold-900/40 bg-gradient-to-br from-ink-700 via-ink-800 to-ink-900 p-6 shadow-card">
        <div className="absolute -right-10 -top-10 h-40 w-40 rounded-full bg-gold-500/10 blur-3xl" />
        <div className="relative">
          <p className="text-xs font-semibold uppercase tracking-widest text-gold-500">Bienvenido a</p>
          <h1 className="mt-1 text-3xl font-extrabold tracking-tight text-gold-200">Bone Miner</h1>
          <p className="mt-2 text-sm leading-relaxed text-gray-400">
            Compra perros mineros, acumula huesos en tu almacén y retira en USDT
            los que minen tus perros: 1.000 huesos = 1 USDT.
          </p>
          <div className="mt-4 flex gap-2">
            <button
              onClick={() => goTo('dogs')}
              className="rounded-2xl bg-gradient-to-r from-gold-300 to-gold-500 px-5 py-2.5 text-sm font-bold text-ink-900 shadow-gold transition-transform active:scale-95"
            >
              Comprar perros
            </button>
            <button
              onClick={() => goTo('storage')}
              className="rounded-2xl bg-ink-600 px-5 py-2.5 text-sm font-bold text-gray-200 ring-1 ring-gray-700 transition-transform active:scale-95"
            >
              Mejorar almacén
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

      {/* Storage bar */}
      <section className="rounded-2xl border border-ink-500 bg-ink-700 p-4 shadow-card">
        <div className="flex items-center justify-between text-sm">
          <span className="font-semibold text-gray-300">Almacén</span>
          <span className="tabular text-gray-400">
            {formatBones(warehouseBones)} / {formatBones(capacity)}
          </span>
        </div>
        <div className="mt-2 h-2.5 overflow-hidden rounded-full bg-ink-500">
          <div
            className={`h-full rounded-full transition-all duration-500 ${
              fillPct >= 95 ? 'bg-red-500' : 'bg-gradient-to-r from-gold-300 to-gold-500'
            }`}
            style={{ width: `${fillPct}%` }}
          />
        </div>
        {fillPct >= 95 && (
          <p className="mt-2 flex items-center gap-1.5 text-xs font-medium text-red-300">
            <ShieldCheck className="h-3.5 w-3.5" />
            Almacén casi lleno — mejora para no perder producción
          </p>
        )}
      </section>

      {/* Active dogs summary */}
      <section>
        <h2 className="mb-3 px-1 text-sm font-bold uppercase tracking-wider text-gray-400">
          Producción en curso
        </h2>
        {activeCount === 0 ? (
          <div className="rounded-2xl border border-dashed border-ink-400 bg-ink-700/50 p-6 text-center">
            <Dog className="mx-auto h-8 w-8 text-gray-600" />
            <p className="mt-2 text-sm text-gray-500">No tienes perros activos.</p>
            <button
              onClick={() => goTo('dogs')}
              className="mt-3 text-sm font-bold text-gold-300 underline-offset-2 hover:underline"
            >
              Comprar mi primer perro →
            </button>
          </div>
        ) : (
          <div className="space-y-3">
            {dogStatuses
              .filter((d) => d.active)
              .map((d) => (
                <div key={d.typeId} className="rounded-2xl border border-ink-500 bg-ink-700 p-4 shadow-card">
                  <div className="flex items-center gap-3">
                    <span className="text-2xl">{d.dog?.emoji}</span>
                    <div className="flex-1">
                      <p className="font-bold text-gray-100">{d.dog?.name}</p>
                      <p className="text-xs text-gray-500">{formatBones(d.dog?.perDay ?? 0)} huesos/día</p>
                    </div>
                    <div className="text-right">
                      <p className="font-bold tabular text-gold-300">+{formatBones(d.pending)}</p>
                      <p className="text-[10px] text-gray-500">pendiente</p>
                    </div>
                  </div>
                  <div className="mt-3 flex items-center gap-3">
                    <div className="h-1.5 flex-1 overflow-hidden rounded-full bg-ink-500">
                      <div
                        className="h-full rounded-full bg-gold-400 transition-all"
                        style={{ width: `${Math.min(100, (d.pending / d.cap) * 100)}%` }}
                      />
                    </div>
                    <span className="flex items-center gap-1 text-xs tabular text-gray-400">
                      <Clock className="h-3 w-3" />
                      {formatDuration(d.msRemaining)}
                    </span>
                  </div>
                </div>
              ))}
            <div className="rounded-2xl bg-gold-500/5 px-4 py-3 text-center text-sm">
              <span className="text-gray-400">Total acumulado: </span>
              <span className="font-bold tabular text-gold-300">+{formatBones(totalPending)} huesos</span>
            </div>
          </div>
        )}
      </section>

      <p className="px-2 text-center text-[11px] leading-relaxed text-gray-600">
        Depósitos y retiros en USDT por la red BEP20. Comprueba siempre la dirección
        y la red antes de confirmar cada operación.
      </p>

      <p className="text-center">
        <button
          onClick={() => goTo('rules')}
          className="text-xs font-bold text-gold-300 underline-offset-2 hover:underline"
        >
          Reglas y soporte
        </button>
      </p>
    </div>
  );
}
