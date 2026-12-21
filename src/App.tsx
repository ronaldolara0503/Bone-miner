import { useState } from 'react';
import { Loader2, Ban, LogOut } from 'lucide-react';
import Header from '@/components/Header';
import Nav, { type Tab } from '@/components/Nav';
import HomeView from '@/components/HomeView';
import DogsView from '@/components/DogsView';
import StorageView from '@/components/StorageView';
import WalletView from '@/components/WalletView';
import ReferralsView from '@/components/ReferralsView';
import RewardsView from '@/components/RewardsView';
import RulesView from '@/components/RulesView';
import AdminView from '@/components/AdminView';
import Toast from '@/components/Toast';
import AuthView, { SetNewPasswordView } from '@/components/AuthView';
import { useAuth } from '@/hooks/useAuth';
import { useGame } from '@/useGame';

export default function App() {
  const { loading, session, passwordRecovery, clearPasswordRecovery } = useAuth();
  const [tab, setTab] = useState<Tab>('home');
  const [toast, setToast] = useState<{ msg: string; variant: 'info' | 'error' | 'success' } | null>(null);

  const showToast = (msg: string, variant: 'info' | 'error' | 'success' = 'info') =>
    setToast({ msg, variant });

  if (loading) {
    return (
      <div className="flex min-h-screen items-center justify-center bg-ink-900">
        <Loader2 className="h-8 w-8 animate-spin text-gold-400" />
      </div>
    );
  }

  if (passwordRecovery) {
    return (
      <div className="min-h-screen bg-ink-900 text-gray-100">
        <SetNewPasswordView
          onDone={() => {
            clearPasswordRecovery();
            showToast('Contraseña actualizada. Ya estás dentro.', 'success');
          }}
        />
        {toast && (
          <Toast message={toast.msg} variant={toast.variant} onClose={() => setToast(null)} />
        )}
      </div>
    );
  }

  if (!session) {
    return (
      <div className="min-h-screen bg-ink-900 text-gray-100">
        <AuthView />
      </div>
    );
  }

  return <Game tab={tab} setTab={setTab} showToast={showToast} toast={toast} onCloseToast={() => setToast(null)} />;
}

function Game({
  tab,
  setTab,
  showToast,
  toast,
  onCloseToast,
}: {
  tab: Tab;
  setTab: (t: Tab) => void;
  showToast: (msg: string, variant?: 'info' | 'error' | 'success') => void;
  toast: { msg: string; variant: 'info' | 'error' | 'success' } | null;
  onCloseToast: () => void;
}) {
  const api = useGame();
  const withdrawableUsdt = api.warehouseBones / 1000;

  if (api.loading) {
    return (
      <div className="flex min-h-screen items-center justify-center bg-ink-900">
        <Loader2 className="h-8 w-8 animate-spin text-gold-400" />
      </div>
    );
  }

  if (api.isBanned) {
    return (
      <div className="flex min-h-screen items-center justify-center bg-ink-900 px-4 text-gray-100">
        <div className="w-full max-w-sm space-y-5 text-center">
          <div className="mx-auto grid h-16 w-16 place-items-center rounded-2xl bg-red-500/10 ring-1 ring-red-500/30">
            <Ban className="h-8 w-8 text-red-400" />
          </div>
          <div>
            <h1 className="text-xl font-extrabold text-red-300">Cuenta suspendida</h1>
            <p className="mt-2 text-sm leading-relaxed text-gray-400">
              Esta cuenta fue baneada por fraude y no puede jugar, reclamar recompensas ni mover fondos.
            </p>
            {api.bannedReason && (
              <p className="mt-3 rounded-xl bg-white/5 px-4 py-3 text-xs text-gray-300">
                Motivo: {api.bannedReason}
              </p>
            )}
            {api.supportContact && (
              <p className="mt-3 text-xs text-gray-500">
                Si crees que es un error, escribe a soporte: <span className="font-bold text-gray-300">{api.supportContact}</span>
              </p>
            )}
          </div>
          <button
            onClick={api.signOut}
            className="mx-auto flex items-center gap-2 rounded-xl bg-white/5 px-4 py-2.5 text-sm font-bold text-gray-200 transition hover:bg-white/10"
          >
            <LogOut className="h-4 w-4" />
            Cerrar sesión
          </button>
        </div>
      </div>
    );
  }

  return (
    <div className="min-h-screen bg-ink-900 text-gray-100">
      <Header
        bones={api.bones}
        warehouseBones={api.warehouseBones}
        usdt={withdrawableUsdt}
        capacity={api.storageCapacity}
        onSignOut={api.signOut}
      />

      <main className="mx-auto max-w-2xl px-4 pb-28 pt-5">
        {tab === 'home' && (
          <HomeView
            bones={api.bones}
            warehouseBones={api.warehouseBones}
            usdt={withdrawableUsdt}
            capacity={api.storageCapacity}
            storageLevel={api.storageLevel}
            dogStatuses={api.dogStatuses}
            goTo={setTab}
          />
        )}
        {tab === 'dogs' && <DogsView api={api} onToast={showToast} />}
        {tab === 'storage' && <StorageView api={api} onToast={showToast} />}
        {tab === 'wallet' && <WalletView api={api} onToast={showToast} />}
        {tab === 'referrals' && <ReferralsView onToast={showToast} />}
        {tab === 'rewards' && <RewardsView api={api} onToast={showToast} />}
        {tab === 'rules' && <RulesView api={api} goTo={setTab} />}
        {tab === 'admin' && api.isAdmin && <AdminView onToast={showToast} />}
      </main>

      <Nav tab={tab} setTab={setTab} isAdmin={api.isAdmin} />

      {toast && (
        <Toast
          message={toast.msg}
          variant={toast.variant}
          onClose={onCloseToast}
        />
      )}
    </div>
  );
}
