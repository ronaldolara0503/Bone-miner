import { Bone, Warehouse, LogOut } from 'lucide-react';
import { formatBones, formatUsdt } from '@/useGame';

interface HeaderProps {
  bones: number;
  warehouseBones: number;
  usdt: number;
  capacity: number;
  onSignOut: () => void;
}

export default function Header({ bones, warehouseBones, usdt, capacity, onSignOut }: HeaderProps) {
  const full = warehouseBones >= capacity;
  return (
    <header className="sticky top-0 z-20 border-b border-gold-900/40 bg-ink-900/90 backdrop-blur-lg">
      <div className="mx-auto flex max-w-2xl items-center justify-between px-4 py-3">
        <div className="flex items-center gap-2">
          <div className="grid h-9 w-9 place-items-center rounded-xl bg-gradient-to-br from-gold-300 to-gold-600 shadow-gold">
            <Bone className="h-5 w-5 text-ink-900" />
          </div>
          <div className="leading-tight">
            <p className="text-base font-extrabold tracking-tight text-gold-300">Bone Miner</p>
            <p className="text-[10px] uppercase tracking-widest text-gray-500">Minería de huesos</p>
          </div>
        </div>
        <div className="flex items-center gap-2">
          <div
            className={`flex items-center gap-1.5 rounded-full px-3 py-1.5 text-sm font-bold tabular ${
              full ? 'bg-red-500/15 text-red-300 ring-1 ring-red-500/40' : 'bg-ink-700 text-gold-200'
            }`}
            title="Huesos en el almacén"
          >
            <Warehouse className="h-4 w-4 text-gold-400" />
            {formatBones(warehouseBones)}
            <span className="ml-0.5 text-[10px] font-medium text-gray-500">/ {formatBones(capacity)}</span>
          </div>
          <div
            className="flex items-center gap-1.5 rounded-full bg-ink-700 px-3 py-1.5 text-sm font-bold tabular text-amber-200"
            title="Huesos disponibles para gastar"
          >
            <Bone className="h-4 w-4 text-amber-400" />
            {formatBones(bones)}
          </div>
          <button
            onClick={onSignOut}
            className="grid h-8 w-8 place-items-center rounded-full bg-ink-700 text-gray-500 transition-colors hover:text-gray-200"
            title="Cerrar sesión"
          >
            <LogOut className="h-4 w-4" />
          </button>
        </div>
      </div>
    </header>
  );
}
