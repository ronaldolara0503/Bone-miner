import { useEffect, useState, useCallback } from 'react';
import { Wallet, Bone, Warehouse, TrendingUp, History, Loader2, ArrowDownLeft, ArrowUpRight, Gift, ArrowRightLeft, Send, PiggyBank, CheckCircle2, XCircle, ChevronDown, ChevronUp, Dog, Users, Megaphone, Sparkles, CalendarCheck } from 'lucide-react';
import { formatBones, formatUsdt, BONES_PER_USDT, MIN_WITHDRAWAL_BONES, MIN_DEPOSIT_USDT, type GameApi } from '@/useGame';
import { supabase } from '@/lib/supabase';
import { DOGS } from '@/dogs';

interface OperationEntry {
  id: string;
  operation: string;
  type_id: number | null;
  amount: number;
  created_at: string;
}

interface DepositEntry {
  id: string;
  amount_usdt: number;
  tx_hash: string;
  status: string;
  created_at: string;
}

interface WithdrawalEntry {
  id: string;
  bones_amount: number;
  usdt_amount: number;
  wallet_address: string;
  status: string;
  payout_tx_hash?: string | null;
  created_at: string;
}

interface BonesBreakdown {
  mined: number;
  referrals: number;
  ads: number;
  daily?: number;
  deposits: number;
  initial_other: number;
  total_earned: number;
  current_total: number;
  in_warehouse: number;
  spendable: number;
  spent: number;
  withdrawn_net: number;
}

interface WalletData {
  deposit_address: string;
  bones_per_usdt: number;
  min_deposit_usdt: number;
  min_withdrawal_usdt: number;
  min_referrals_to_withdraw?: number;
  referral_count?: number;
  has_deposited: boolean;
  deposits: DepositEntry[];
  withdrawals: WithdrawalEntry[];
  bones_breakdown?: BonesBreakdown;
}

interface WalletViewProps {
  api: GameApi;
  onToast: (msg: string, variant?: 'info' | 'error' | 'success') => void;
}

function operationLabel(op: string): string {
  switch (op) {
    case 'buy': return 'Compra de perro';
    case 'claim': return 'Reclamación de huesos';
    case 'upgrade': return 'Mejora de almacén';
    case 'referral_reward': return 'Recompensa por referido';
    case 'ad_reward': return 'Recompensa diaria por anuncios';
    case 'ad_reward_weekly': return 'Recompensa semanal por anuncios';
    case 'ad_reward_monthly': return 'Recompensa mensual por anuncios';
    case 'daily_reward': return 'Recompensa diaria';
    case 'deposit_request': return 'Depósito solicitado';
    case 'deposit_approved': return 'Depósito aprobado';
    case 'deposit_rejected': return 'Depósito rechazado';
    case 'withdrawal_request': return 'Retiro solicitado';
    case 'withdrawal_rejected': return 'Retiro rechazado (devuelto)';
    case 'withdrawal_paid': return 'Retiro pagado';
    case 'transfer': return 'Traslado a saldo gastable';
    default: return op;
  }
}

function operationIcon(op: string) {
  switch (op) {
    case 'buy': return ArrowUpRight;
    case 'claim': return ArrowDownLeft;
    case 'upgrade': return ArrowUpRight;
    case 'referral_reward': return Gift;
    case 'ad_reward': return Megaphone;
    case 'ad_reward_weekly': return Megaphone;
    case 'ad_reward_monthly': return Megaphone;
    case 'daily_reward': return CalendarCheck;
    case 'deposit_approved': return PiggyBank;
    case 'deposit_request': return PiggyBank;
    case 'withdrawal_paid': return Send;
    case 'withdrawal_request': return Send;
    case 'transfer': return ArrowRightLeft;
    default: return History;
  }
}

function statusLabel(s: string): string {
  switch (s) {
    case 'pending': return 'Pendiente';
    case 'approved': return 'Aprobado';
    case 'rejected': return 'Rechazado';
    case 'paid': return 'Pagado';
    default: return s;
  }
}

function statusClass(s: string): string {
  switch (s) {
    case 'pending': return 'bg-amber-500/15 text-amber-300';
    case 'approved': return 'bg-sky-500/15 text-sky-300';
    case 'paid': return 'bg-emerald-500/15 text-emerald-300';
    case 'rejected': return 'bg-red-500/15 text-red-300';
    default: return 'bg-ink-600 text-gray-400';
  }
}

const inputClass = 'w-full rounded-xl border border-ink-500 bg-ink-800 px-3 py-2.5 text-sm text-gray-100 placeholder:text-gray-600 focus:border-gold-500 focus:outline-none';

export default function WalletView({ api, onToast }: WalletViewProps) {
  const [history, setHistory] = useState<OperationEntry[]>([]);
  const [loadingHistory, setLoadingHistory] = useState(true);
  const [wallet, setWallet] = useState<WalletData | null>(null);
  const [busy, setBusy] = useState<string | null>(null);
  const [showBreakdown, setShowBreakdown] = useState(false);

  const [depAmount, setDepAmount] = useState('');
  const [depHash, setDepHash] = useState('');
  const [wdBones, setWdBones] = useState('');
  const [wdAddress, setWdAddress] = useState('');
  const [transferAmount, setTransferAmount] = useState('');

  const loadAll = useCallback(async () => {
    const [{ data: hist }, { data: wdata }] = await Promise.all([
      supabase
        .from('operation_log')
        .select('id, operation, type_id, amount, created_at')
        .order('created_at', { ascending: false })
        .limit(20),
      supabase.rpc('get_wallet_data'),
    ]);
    if (hist) setHistory(hist as OperationEntry[]);
    if (wdata) setWallet(wdata as WalletData);
    setLoadingHistory(false);
  }, []);

  useEffect(() => { loadAll(); }, [loadAll]);

  const withdrawableUsdt = api.warehouseBones / BONES_PER_USDT;
  const hasDeposited = wallet?.has_deposited ?? api.hasDeposited;
  const depositAddress = wallet?.deposit_address ?? '';
  const totalBones = api.bones + api.warehouseBones;
  const breakdown = wallet?.bones_breakdown;
  const breakdownRows = breakdown
    ? [
        { label: 'Minados por tus perros', amount: breakdown.mined, icon: Dog, accent: 'text-gold-300' },
        { label: 'Por referidos', amount: breakdown.referrals, icon: Users, accent: 'text-sky-300' },
        { label: 'Por anuncios', amount: breakdown.ads, icon: Megaphone, accent: 'text-fuchsia-300' },
        { label: 'Recompensa diaria', amount: breakdown.daily ?? 0, icon: CalendarCheck, accent: 'text-lime-300' },
        { label: 'Por depósitos', amount: breakdown.deposits, icon: PiggyBank, accent: 'text-emerald-300' },
        { label: 'Saldo inicial y otros', amount: breakdown.initial_other, icon: Sparkles, accent: 'text-amber-300' },
      ]
    : [];

  const handleDeposit = async () => {
    const amount = Number(depAmount);
    if (!amount || amount < MIN_DEPOSIT_USDT) {
      onToast(`El depósito mínimo es de ${MIN_DEPOSIT_USDT} USDT.`, 'error');
      return;
    }
    if (depHash.trim().length < 10) {
      onToast('Pega el hash de tu transacción.', 'error');
      return;
    }
    setBusy('deposit');
    const { data, error } = await supabase.rpc('request_deposit', {
      p_amount_usdt: amount,
      p_tx_hash: depHash.trim(),
    });
    setBusy(null);
    const result = (data ?? {}) as { ok?: boolean; error?: string };
    if (error || !result.ok) {
      onToast(result.error ?? 'No se pudo registrar el depósito.', 'error');
      return;
    }
    onToast('Depósito registrado. Queda pendiente de aprobación.', 'success');
    setDepAmount('');
    setDepHash('');
    loadAll();
  };

  const handleWithdrawal = async () => {
    const bones = Math.floor(Number(wdBones));
    if (!bones || bones < MIN_WITHDRAWAL_BONES) {
      onToast(`El retiro mínimo es de ${MIN_WITHDRAWAL_BONES} huesos minados (0,5 USDT).`, 'error');
      return;
    }
    if (!/^0x[0-9a-fA-F]{40}$/.test(wdAddress.trim())) {
      onToast('Dirección BEP20 no válida.', 'error');
      return;
    }
    setBusy('withdrawal');
    const { data, error } = await supabase.rpc('request_withdrawal', {
      p_bones_amount: bones,
      p_wallet_address: wdAddress.trim(),
    });
    setBusy(null);
    const result = (data ?? {}) as { ok?: boolean; error?: string };
    if (error || !result.ok) {
      onToast(result.error ?? 'No se pudo solicitar el retiro.', 'error');
      return;
    }
    onToast('Retiro solicitado. Los huesos quedan retenidos hasta su revisión.', 'success');
    setWdBones('');
    await api.reload();
    loadAll();
  };

  const handleTransfer = async () => {
    const amount = Math.floor(Number(transferAmount));
    if (!amount || amount <= 0) {
      onToast('Escribe cuántos huesos quieres trasladar.', 'error');
      return;
    }
    setBusy('transfer');
    const r = await api.transferWarehouse(amount);
    setBusy(null);
    if (!r.ok) {
      onToast(r.error ?? 'No se pudo trasladar.', 'error');
      return;
    }
    onToast('Huesos trasladados a tu saldo gastable.', 'success');
    setTransferAmount('');
    loadAll();
  };

  return (
    <div className="space-y-5">
      <div className="px-1">
        <h1 className="text-xl font-extrabold text-gold-200">Billetera</h1>
        <p className="text-sm text-gray-500">Depósitos y retiros en USDT por BEP20.</p>
      </div>

      {/* Total bones card — tap to see the origin breakdown */}
      <section className="overflow-hidden rounded-3xl border border-gold-800/40 bg-gradient-to-br from-gold-950/30 to-ink-800 shadow-card">
        <button
          onClick={() => setShowBreakdown((v) => !v)}
          className="block w-full p-5 text-left"
        >
          <div className="flex items-center justify-between">
            <div className="flex items-center gap-2">
              <div className="grid h-10 w-10 place-items-center rounded-xl bg-gold-500/10 ring-1 ring-gold-500/30">
                <Bone className="h-5 w-5 text-gold-400" />
              </div>
              <div>
                <p className="text-xs uppercase tracking-wider text-gray-500">Huesos totales</p>
                <p className="text-sm text-gray-400">Toca para ver cómo los conseguiste</p>
              </div>
            </div>
            {showBreakdown
              ? <ChevronUp className="h-5 w-5 text-gray-500" />
              : <ChevronDown className="h-5 w-5 text-gray-500" />}
          </div>
          <p className="mt-4 text-4xl font-extrabold tabular text-gold-300">{formatBones(totalBones)}</p>
          <p className="mt-1 text-xs text-gray-500">
            Equivalen a {formatUsdt(totalBones / BONES_PER_USDT)} USDT en total · retirables: {formatUsdt(withdrawableUsdt)} USDT (solo minados)
          </p>
        </button>

        {showBreakdown && (
          <div className="border-t border-ink-500/60 px-5 py-4">
            {!breakdown ? (
              <p className="flex items-center gap-2 text-sm text-gray-500">
                <Loader2 className="h-4 w-4 animate-spin" /> Cargando tu registro de huesos…
              </p>
            ) : (
              <>
                <p className="text-xs font-bold uppercase tracking-wider text-gray-400">Cómo has conseguido tus huesos</p>
                <div className="mt-3 space-y-2">
                  {breakdownRows.map((row) => {
                    const Icon = row.icon;
                    const pct = breakdown.total_earned > 0
                      ? Math.round((row.amount / breakdown.total_earned) * 100)
                      : 0;
                    return (
                      <div key={row.label} className="flex items-center gap-3">
                        <Icon className={`h-4 w-4 shrink-0 ${row.accent}`} />
                        <span className="flex-1 text-sm text-gray-300">{row.label}</span>
                        <span className="text-sm font-bold tabular text-gray-100">{formatBones(row.amount)}</span>
                        <span className="w-10 text-right text-xs tabular text-gray-500">{pct}%</span>
                      </div>
                    );
                  })}
                  <div className="flex items-center gap-3 border-t border-ink-500/60 pt-2">
                    <span className="flex-1 text-sm font-bold text-gray-200">Total conseguido</span>
                    <span className="text-sm font-extrabold tabular text-gold-300">{formatBones(breakdown.total_earned)}</span>
                    <span className="w-10" />
                  </div>
                </div>

                <p className="mt-4 text-xs font-bold uppercase tracking-wider text-gray-400">Dónde están ahora</p>
                <div className="mt-2 space-y-1.5 text-sm">
                  <div className="flex justify-between">
                    <span className="text-gray-400">En el almacén (minados, retirables)</span>
                    <span className="font-bold tabular text-gray-100">{formatBones(breakdown.in_warehouse)}</span>
                  </div>
                  <div className="flex justify-between">
                    <span className="text-gray-400">Saldo gastable</span>
                    <span className="font-bold tabular text-gray-100">{formatBones(breakdown.spendable)}</span>
                  </div>
                  <div className="flex justify-between">
                    <span className="text-gray-400">Gastados en perros y mejoras</span>
                    <span className="font-bold tabular text-gray-100">{formatBones(breakdown.spent)}</span>
                  </div>
                  <div className="flex justify-between">
                    <span className="text-gray-400">En retiros (pagados o en curso)</span>
                    <span className="font-bold tabular text-gray-100">{formatBones(breakdown.withdrawn_net)}</span>
                  </div>
                </div>
              </>
            )}
          </div>
        )}
      </section>

      {/* Withdrawable USDT card */}
      <section className="rounded-3xl border border-emerald-800/40 bg-gradient-to-br from-emerald-950/40 to-ink-800 p-5 shadow-card">
        <div className="flex items-center justify-between">
          <div className="flex items-center gap-2">
            <div className="grid h-10 w-10 place-items-center rounded-xl bg-emerald-500/10 ring-1 ring-emerald-500/30">
              <TrendingUp className="h-5 w-5 text-emerald-400" />
            </div>
            <div>
              <p className="text-xs uppercase tracking-wider text-gray-500">USDT retirable</p>
              <p className="text-sm text-gray-400">Solo huesos minados por perros</p>
            </div>
          </div>
          <Wallet className="h-6 w-6 text-emerald-500/50" />
        </div>
        <p className="mt-4 text-4xl font-extrabold tabular text-emerald-300">{formatUsdt(withdrawableUsdt)}</p>
        <p className="mt-1 text-xs text-gray-500">
          {formatBones(api.warehouseBones)} huesos minados · 1.000 huesos = 1 USDT · retiro mínimo 0,5 USDT
        </p>
        {hasDeposited && (
          <p className="mt-2 flex items-center gap-1.5 text-xs font-semibold text-emerald-300">
            <CheckCircle2 className="h-4 w-4" /> Ya tienes un depósito aprobado: todos los perros están desbloqueados.
          </p>
        )}
      </section>

      {/* Balances */}
      <section className="grid grid-cols-2 gap-3">
        <div className="rounded-3xl border border-amber-800/40 bg-gradient-to-br from-amber-950/30 to-ink-800 p-4 shadow-card">
          <div className="flex items-center gap-2">
            <Bone className="h-4 w-4 text-amber-400" />
            <p className="text-xs uppercase tracking-wider text-gray-500">Huesos gastables</p>
          </div>
          <p className="mt-2 text-2xl font-extrabold tabular text-amber-300">{formatBones(api.bones)}</p>
          <p className="mt-1 text-[11px] text-gray-500">Para perros y mejoras. No retirables directamente.</p>
        </div>
        <div className="rounded-3xl border border-gold-800/40 bg-gradient-to-br from-gold-950/30 to-ink-800 p-4 shadow-card">
          <div className="flex items-center gap-2">
            <Warehouse className="h-4 w-4 text-gold-400" />
            <p className="text-xs uppercase tracking-wider text-gray-500">En almacén (minados)</p>
          </div>
          <p className="mt-2 text-2xl font-extrabold tabular text-gold-300">{formatBones(api.warehouseBones)}</p>
          <p className="mt-1 text-[11px] text-gray-500">Los únicos que puedes retirar en USDT.</p>
        </div>
      </section>

      {/* Deposit */}
      <section className="rounded-3xl border border-ink-500 bg-ink-700 p-5 shadow-card">
        <div className="flex items-center gap-2">
          <PiggyBank className="h-5 w-5 text-emerald-400" />
          <h2 className="font-bold text-gray-100">Depositar USDT (BEP20)</h2>
        </div>
        <p className="mt-1 text-xs leading-relaxed text-gray-500">
          Envía mínimo {MIN_DEPOSIT_USDT} USDT por la red BEP20 a la dirección del juego y registra aquí el hash.
          Al aprobarse, se acredita en huesos gastables (1 USDT = 1.000 huesos) y desbloquea todos los demás perros.
        </p>
        {depositAddress ? (
          <p className="mt-3 break-all rounded-xl bg-ink-800 px-3 py-2 font-mono text-xs text-emerald-200">{depositAddress}</p>
        ) : (
          <p className="mt-3 rounded-xl bg-amber-950/30 px-3 py-2 text-xs text-amber-300">
            La dirección de depósito aún no está configurada. Vuelve a intentarlo más tarde.
          </p>
        )}
        <div className="mt-3 space-y-2">
          <input value={depAmount} onChange={(e) => setDepAmount(e.target.value)} inputMode="decimal" placeholder="Cantidad en USDT (mín. 1)" className={inputClass} />
          <input value={depHash} onChange={(e) => setDepHash(e.target.value)} placeholder="Hash de la transacción (txid)" className={inputClass} />
          <button
            onClick={handleDeposit}
            disabled={busy === 'deposit'}
            className="flex w-full items-center justify-center gap-2 rounded-2xl bg-gradient-to-r from-emerald-400 to-emerald-600 py-2.5 text-sm font-bold text-white transition-transform active:scale-95 disabled:opacity-40"
          >
            {busy === 'deposit' ? <Loader2 className="h-4 w-4 animate-spin" /> : 'Registrar depósito'}
          </button>
        </div>
        {wallet && wallet.deposits.length > 0 && (
          <div className="mt-4 space-y-2">
            {wallet.deposits.map((d) => (
              <div key={d.id} className="flex items-center justify-between gap-2 rounded-xl bg-ink-800 px-3 py-2">
                <div className="min-w-0">
                  <p className="text-sm font-bold text-gray-200">{formatUsdt(Number(d.amount_usdt))} USDT</p>
                  <p className="truncate text-[11px] text-gray-600">{d.tx_hash}</p>
                </div>
                <span className={`shrink-0 rounded-full px-2.5 py-0.5 text-[11px] font-bold ${statusClass(d.status)}`}>{statusLabel(d.status)}</span>
              </div>
            ))}
          </div>
        )}
      </section>

      {/* Withdrawal */}
      <section className="rounded-3xl border border-ink-500 bg-ink-700 p-5 shadow-card">
        <div className="flex items-center gap-2">
          <Send className="h-5 w-5 text-sky-400" />
          <h2 className="font-bold text-gray-100">Retirar USDT (BEP20)</h2>
        </div>
        <p className="mt-1 text-xs leading-relaxed text-gray-500">
          Solo puedes retirar huesos minados por tus perros que estén en el almacén.
          Mínimo: {formatBones(MIN_WITHDRAWAL_BONES)} huesos (0,5 USDT). Los huesos de anuncios,
          referidos y depósitos no se retiran directamente.
        </p>
        {(() => {
          const minRefs = wallet?.min_referrals_to_withdraw ?? 5;
          const refCount = wallet?.referral_count ?? 0;
          const reqs = [
            {
              ok: api.warehouseBones >= MIN_WITHDRAWAL_BONES,
              label: `Al menos ${formatBones(MIN_WITHDRAWAL_BONES)} huesos minados en el almacén`,
              detail: `tienes ${formatBones(api.warehouseBones)}`,
            },
            {
              ok: refCount >= minRefs,
              label: `Al menos ${minRefs} referidos`,
              detail: `tienes ${refCount}`,
            },
          ];
          return (
            <div className="mt-3 space-y-1.5 rounded-xl bg-ink-800 px-3 py-2.5">
              <p className="text-[11px] font-bold uppercase tracking-wider text-gray-500">Requisitos para retirar</p>
              {reqs.map((r) => (
                <p key={r.label} className="flex items-center gap-2 text-xs">
                  {r.ok
                    ? <CheckCircle2 className="h-4 w-4 shrink-0 text-emerald-400" />
                    : <XCircle className="h-4 w-4 shrink-0 text-red-400" />}
                  <span className={r.ok ? 'text-gray-300' : 'text-gray-400'}>{r.label}</span>
                  <span className="ml-auto shrink-0 tabular text-gray-500">{r.detail}</span>
                </p>
              ))}
            </div>
          );
        })()}
        <div className="mt-3 space-y-2">
          <input value={wdBones} onChange={(e) => setWdBones(e.target.value)} inputMode="numeric" placeholder="Huesos minados a retirar" className={inputClass} />
          <input value={wdAddress} onChange={(e) => setWdAddress(e.target.value)} placeholder="Tu dirección BEP20 (0x...)" className={inputClass} />
          <button
            onClick={handleWithdrawal}
            disabled={busy === 'withdrawal'}
            className="flex w-full items-center justify-center gap-2 rounded-2xl bg-gradient-to-r from-sky-400 to-sky-600 py-2.5 text-sm font-bold text-white transition-transform active:scale-95 disabled:opacity-40"
          >
            {busy === 'withdrawal' ? <Loader2 className="h-4 w-4 animate-spin" /> : 'Solicitar retiro'}
          </button>
        </div>
        {wallet && wallet.withdrawals.length > 0 && (
          <div className="mt-4 space-y-2">
            {wallet.withdrawals.map((w) => (
              <div key={w.id} className="flex items-center justify-between gap-2 rounded-xl bg-ink-800 px-3 py-2">
                <div className="min-w-0">
                  <p className="text-sm font-bold text-gray-200">{formatUsdt(Number(w.usdt_amount))} USDT</p>
                  <p className="truncate text-[11px] text-gray-600">{formatBones(w.bones_amount)} huesos · {w.wallet_address}</p>
                </div>
                <span className={`shrink-0 rounded-full px-2.5 py-0.5 text-[11px] font-bold ${statusClass(w.status)}`}>{statusLabel(w.status)}</span>
              </div>
            ))}
          </div>
        )}
      </section>

      {/* Transfer warehouse -> spendable */}
      <section className="rounded-3xl border border-ink-500 bg-ink-700 p-5 shadow-card">
        <div className="flex items-center gap-2">
          <ArrowRightLeft className="h-5 w-5 text-gold-400" />
          <h2 className="font-bold text-gray-100">Trasladar a saldo gastable</h2>
        </div>
        <p className="mt-1 text-xs leading-relaxed text-gray-500">
          Pasa huesos del almacén a tu saldo para comprar perros o mejorar.
          Ojo: al trasladarlos dejan de ser retirables.
        </p>
        <div className="mt-3 flex gap-2">
          <input value={transferAmount} onChange={(e) => setTransferAmount(e.target.value)} inputMode="numeric" placeholder="Cantidad de huesos" className={inputClass} />
          <button
            onClick={handleTransfer}
            disabled={busy === 'transfer'}
            className="shrink-0 rounded-2xl bg-gradient-to-r from-gold-300 to-gold-500 px-4 py-2.5 text-sm font-bold text-ink-900 transition-transform active:scale-95 disabled:opacity-40"
          >
            {busy === 'transfer' ? <Loader2 className="h-4 w-4 animate-spin" /> : 'Trasladar'}
          </button>
        </div>
      </section>

      {/* Operation history */}
      <section>
        <h2 className="mb-3 px-1 text-sm font-bold uppercase tracking-wider text-gray-400">
          Historial de movimientos
        </h2>
        {loadingHistory ? (
          <div className="flex items-center justify-center py-8">
            <Loader2 className="h-5 w-5 animate-spin text-gold-400" />
          </div>
        ) : history.length === 0 ? (
          <div className="rounded-2xl border border-dashed border-ink-400 bg-ink-700/50 p-6 text-center">
            <History className="mx-auto h-8 w-8 text-gray-600" />
            <p className="mt-2 text-sm text-gray-500">
              Aún no tienes movimientos. Compra un perro o mejora tu almacén para empezar.
            </p>
          </div>
        ) : (
          <div className="space-y-2">
            {history.map((entry) => {
              const Icon = operationIcon(entry.operation);
              const isIncome = ['claim', 'referral_reward', 'ad_reward', 'ad_reward_weekly', 'ad_reward_monthly', 'daily_reward', 'deposit_approved', 'transfer', 'withdrawal_rejected'].includes(entry.operation);
              const dog = entry.type_id ? DOGS.find((d) => d.id === entry.type_id) : null;
              const date = new Date(entry.created_at);
              const dateStr = date.toLocaleDateString('es-ES', { day: '2-digit', month: 'short' });
              const timeStr = date.toLocaleTimeString('es-ES', { hour: '2-digit', minute: '2-digit' });

              return (
                <div key={entry.id} className="flex items-center gap-3 rounded-2xl border border-ink-500 bg-ink-700 p-3 shadow-card">
                  <div className={`grid h-9 w-9 shrink-0 place-items-center rounded-xl ${isIncome ? 'bg-emerald-500/10 text-emerald-400' : 'bg-red-500/10 text-red-400'}`}>
                    <Icon className="h-4 w-4" />
                  </div>
                  <div className="min-w-0 flex-1">
                    <p className="text-xs font-medium text-gray-300">
                      {operationLabel(entry.operation)}
                      {dog && <span className="text-gray-500"> · {dog.emoji} {dog.name}</span>}
                    </p>
                    <p className="text-[10px] text-gray-600">{dateStr} · {timeStr}</p>
                  </div>
                  <div className="text-right">
                    <p className={`text-sm font-bold tabular ${isIncome ? 'text-emerald-300' : 'text-red-300'}`}>
                      {isIncome ? '+' : '−'}{formatBones(entry.amount)}
                    </p>
                    <p className="text-[10px] text-gray-600">huesos</p>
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
