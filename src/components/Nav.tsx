import { Home, Dog, Warehouse, Wallet, Users, Gift, ShieldCheck } from 'lucide-react';

export type Tab = 'home' | 'dogs' | 'storage' | 'wallet' | 'referrals' | 'rewards' | 'admin' | 'rules';

interface NavProps {
  tab: Tab;
  setTab: (t: Tab) => void;
  isAdmin?: boolean;
}

const BASE_ITEMS: { id: Tab; label: string; icon: typeof Home }[] = [
  { id: 'home', label: 'Inicio', icon: Home },
  { id: 'dogs', label: 'Mis perros', icon: Dog },
  { id: 'storage', label: 'Almacén', icon: Warehouse },
  { id: 'wallet', label: 'Billetera', icon: Wallet },
  { id: 'referrals', label: 'Referidos', icon: Users },
  { id: 'rewards', label: 'Recompensas', icon: Gift },
];

export default function Nav({ tab, setTab, isAdmin }: NavProps) {
  const items = isAdmin
    ? [...BASE_ITEMS, { id: 'admin' as Tab, label: 'Admin', icon: ShieldCheck }]
    : BASE_ITEMS;

  return (
    <nav className="fixed bottom-0 left-0 right-0 z-20 border-t border-gold-900/40 bg-ink-800/95 backdrop-blur-lg pb-[env(safe-area-inset-bottom)]">
      <div className="mx-auto flex max-w-2xl items-stretch justify-around px-2">
        {items.map((item) => {
          const Icon = item.icon;
          const active = tab === item.id;
          return (
            <button
              key={item.id}
              onClick={() => setTab(item.id)}
              className={`relative flex flex-1 flex-col items-center gap-1 py-2.5 text-[11px] font-semibold transition-colors ${
                active ? 'text-gold-300' : 'text-gray-500'
              }`}
            >
              {active && (
                <span className="absolute -top-px h-0.5 w-8 rounded-full bg-gold-400 shadow-gold" />
              )}
              <Icon className={`h-5 w-5 ${active ? 'scale-110' : ''} transition-transform`} />
              {item.label}
            </button>
          );
        })}
      </div>
    </nav>
  );
}
