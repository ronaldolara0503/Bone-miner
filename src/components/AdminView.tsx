import { useCallback, useEffect, useState } from 'react';
import { ShieldCheck, Loader2, Check, X, Banknote, Users, Inbox, Wallet, LifeBuoy, Ban, Undo2, Megaphone } from 'lucide-react';
import { supabase } from '@/lib/supabase';
import { formatBones, formatUsdt } from '@/useGame';

interface AdminDeposit {
  id: string;
  user_id: string;
  user_email?: string | null;
  amount_usdt: number;
  tx_hash: string;
  status: string;
  created_at: string;
}

interface AdminWithdrawal {
  id: string;
  user_id: string;
  user_email?: string | null;
  bones_amount: number;
  usdt_amount: number;
  wallet_address: string;
  status: string;
  payout_tx_hash?: string | null;
  created_at: string;
}

interface AdminUser {
  id: string;
  email?: string | null;
  bones: number;
  warehouse_bones: number;
  is_admin: boolean;
  is_banned: boolean;
  banned_reason?: string | null;
  created_at: string;
}

interface AdConfig {
  views_needed: number;
  daily_bones: number;
  weekly_per_ad: number;
  monthly_per_ad: number;
}

interface AdminData {
  ok: boolean;
  error?: string;
  total_users?: number;
  pending_deposits?: number;
  pending_withdrawals?: number;
  deposit_address?: string;
  support_contact?: string;
  ad_config?: AdConfig;
  users?: AdminUser[];
  deposits?: AdminDeposit[];
  withdrawals?: AdminWithdrawal[];
}

interface AdminViewProps {
  onToast: (msg: string, variant?: 'info' | 'error' | 'success') => void;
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

function fmtDate(iso: string): string {
  const d = new Date(iso);
  return `${d.toLocaleDateString('es-ES', { day: '2-digit', month: 'short' })} · ${d.toLocaleTimeString('es-ES', { hour: '2-digit', minute: '2-digit' })}`;
}

export default function AdminView({ onToast }: AdminViewProps) {
  const [data, setData] = useState<AdminData | null>(null);
  const [loading, setLoading] = useState(true);
  const [busyId, setBusyId] = useState<string | null>(null);
  const [address, setAddress] = useState('');
  const [savingAddress, setSavingAddress] = useState(false);
  const [contact, setContact] = useState('');
  const [savingContact, setSavingContact] = useState(false);
  const [adViews, setAdViews] = useState('5');
  const [adDaily, setAdDaily] = useState('15');
  const [adWeekly, setAdWeekly] = useState('2');
  const [adMonthly, setAdMonthly] = useState('1');
  const [savingAdConfig, setSavingAdConfig] = useState(false);
  const [payoutHashes, setPayoutHashes] = useState<Record<string, string>>({});

  const load = useCallback(async () => {
    const { data: res, error } = await supabase.rpc('get_admin_data');
    if (error || !res) {
      setLoading(false);
      return;
    }
    const parsed = res as AdminData;
    setData(parsed);
    if (parsed.deposit_address) setAddress(parsed.deposit_address);
    if (parsed.support_contact) setContact(parsed.support_contact);
    if (parsed.ad_config) {
      setAdViews(String(parsed.ad_config.views_needed));
      setAdDaily(String(parsed.ad_config.daily_bones));
      setAdWeekly(String(parsed.ad_config.weekly_per_ad));
      setAdMonthly(String(parsed.ad_config.monthly_per_ad));
    }
    setLoading(false);
  }, []);

  useEffect(() => { load(); }, [load]);

  const reviewDeposit = async (id: string, approve: boolean) => {
    setBusyId(id);
    const { data: res, error } = await supabase.rpc('admin_review_deposit', {
      p_deposit_id: id,
      p_approve: approve,
    });
    setBusyId(null);
    const result = (res ?? {}) as { ok?: boolean; error?: string };
    if (error || !result.ok) {
      onToast(result.error ?? 'No se pudo revisar el depósito.', 'error');
      return;
    }
    onToast(approve ? 'Depósito aprobado y huesos acreditados.' : 'Depósito rechazado.', 'success');
    load();
  };

  const reviewWithdrawal = async (id: string, action: 'approve' | 'reject' | 'pay') => {
    setBusyId(id);
    const { data: res, error } = await supabase.rpc('admin_review_withdrawal', {
      p_withdrawal_id: id,
      p_action: action,
      p_payout_tx_hash: action === 'pay' ? (payoutHashes[id] ?? '') : null,
    });
    setBusyId(null);
    const result = (res ?? {}) as { ok?: boolean; error?: string };
    if (error || !result.ok) {
      onToast(result.error ?? 'No se pudo revisar el retiro.', 'error');
      return;
    }
    onToast(
      action === 'pay' ? 'Retiro marcado como pagado.'
        : action === 'approve' ? 'Retiro aprobado.'
        : 'Retiro rechazado y huesos devueltos al almacén.',
      'success',
    );
    load();
  };

  const saveAddress = async () => {
    setSavingAddress(true);
    const { data: res, error } = await supabase.rpc('admin_set_deposit_address', { p_address: address.trim() });
    setSavingAddress(false);
    const result = (res ?? {}) as { ok?: boolean; error?: string };
    if (error || !result.ok) {
      onToast(result.error ?? 'No se pudo guardar la dirección.', 'error');
      return;
    }
    onToast('Dirección de depósito guardada.', 'success');
    load();
  };

  const setBan = async (u: AdminUser) => {
    if (!u.is_banned) {
      if (!window.confirm(`¿Banear a ${u.email ?? u.id} por fraude? Perderá el acceso al juego.`)) return;
      const reason = window.prompt('Motivo del baneo (opcional):', 'Fraude') ?? '';
      setBusyId(u.id);
      const { data: res, error } = await supabase.rpc('admin_set_ban', {
        p_user_id: u.id,
        p_ban: true,
        p_reason: reason.trim() || null,
      });
      setBusyId(null);
      const result = (res ?? {}) as { ok?: boolean; error?: string };
      if (error || !result.ok) {
        onToast(result.error ?? 'No se pudo banear al usuario.', 'error');
        return;
      }
      onToast('Usuario baneado.', 'success');
      load();
    } else {
      if (!window.confirm(`¿Quitar el baneo a ${u.email ?? u.id}?`)) return;
      setBusyId(u.id);
      const { data: res, error } = await supabase.rpc('admin_set_ban', {
        p_user_id: u.id,
        p_ban: false,
        p_reason: null,
      });
      setBusyId(null);
      const result = (res ?? {}) as { ok?: boolean; error?: string };
      if (error || !result.ok) {
        onToast(result.error ?? 'No se pudo quitar el baneo.', 'error');
        return;
      }
      onToast('Baneo retirado.', 'success');
      load();
    }
  };

  const saveAdConfig = async () => {
    const views = parseInt(adViews, 10);
    const daily = parseInt(adDaily, 10);
    const weekly = parseInt(adWeekly, 10);
    const monthly = parseInt(adMonthly, 10);
    if ([views, daily, weekly, monthly].some((n) => Number.isNaN(n) || n < 0)) {
      onToast('Revisa las cantidades de anuncios: deben ser números válidos.', 'error');
      return;
    }
    setSavingAdConfig(true);
    const { data: res, error } = await supabase.rpc('admin_set_ad_config', {
      p_views_needed: views,
      p_daily_bones: daily,
      p_weekly_per_ad: weekly,
      p_monthly_per_ad: monthly,
    });
    setSavingAdConfig(false);
    const result = (res ?? {}) as { ok?: boolean; error?: string };
    if (error || !result.ok) {
      onToast(result.error ?? 'No se pudo guardar la configuración de anuncios.', 'error');
      return;
    }
    onToast('Configuración de anuncios guardada.', 'success');
    load();
  };

  const saveContact = async () => {
    setSavingContact(true);
    const { data: res, error } = await supabase.rpc('admin_set_support_contact', { p_contact: contact.trim() });
    setSavingContact(false);
    const result = (res ?? {}) as { ok?: boolean; error?: string };
    if (error || !result.ok) {
      onToast(result.error ?? 'No se pudo guardar el contacto.', 'error');
      return;
    }
    onToast('Contacto de soporte guardado.', 'success');
    load();
  };

  if (loading) {
    return (
      <div className="flex items-center justify-center py-16">
        <Loader2 className="h-6 w-6 animate-spin text-gold-400" />
      </div>
    );
  }

  if (!data?.ok) {
    return (
      <div className="rounded-2xl border border-red-800/40 bg-red-950/20 p-6 text-center">
        <ShieldCheck className="mx-auto h-8 w-8 text-red-400" />
        <p className="mt-2 text-sm text-red-200">Este panel es solo para administradores.</p>
      </div>
    );
  }

  const deposits = data.deposits ?? [];
  const withdrawals = data.withdrawals ?? [];

  return (
    <div className="space-y-5">
      <div className="px-1">
        <h1 className="text-xl font-extrabold text-gold-200">Panel de administrador</h1>
        <p className="text-sm text-gray-500">Depósitos, retiros y configuración del juego.</p>
      </div>

      <section className="grid grid-cols-3 gap-3">
        <div className="rounded-2xl border border-ink-500 bg-ink-700 p-4 shadow-card">
          <Users className="h-5 w-5 text-sky-300" />
          <p className="mt-2 text-xl font-extrabold tabular text-gray-100">{data.total_users ?? 0}</p>
          <p className="text-xs text-gray-500">Usuarios</p>
        </div>
        <div className="rounded-2xl border border-ink-500 bg-ink-700 p-4 shadow-card">
          <Inbox className="h-5 w-5 text-amber-300" />
          <p className="mt-2 text-xl font-extrabold tabular text-gray-100">{data.pending_deposits ?? 0}</p>
          <p className="text-xs text-gray-500">Depósitos pendientes</p>
        </div>
        <div className="rounded-2xl border border-ink-500 bg-ink-700 p-4 shadow-card">
          <Banknote className="h-5 w-5 text-emerald-300" />
          <p className="mt-2 text-xl font-extrabold tabular text-gray-100">{data.pending_withdrawals ?? 0}</p>
          <p className="text-xs text-gray-500">Retiros por atender</p>
        </div>
      </section>

      <section className="rounded-3xl border border-ink-500 bg-ink-700 p-5 shadow-card">
        <div className="flex items-center gap-2">
          <Wallet className="h-5 w-5 text-emerald-400" />
          <h2 className="font-bold text-gray-100">Dirección de depósito USDT (BEP20)</h2>
        </div>
        <p className="mt-1 text-xs text-gray-500">Los usuarios enviarán sus depósitos a esta dirección.</p>
        <div className="mt-3 flex gap-2">
          <input
            value={address}
            onChange={(e) => setAddress(e.target.value)}
            placeholder="0x..."
            className="min-w-0 flex-1 rounded-xl border border-ink-500 bg-ink-800 px-3 py-2.5 text-sm text-gray-100 placeholder:text-gray-600 focus:border-gold-500 focus:outline-none"
          />
          <button
            onClick={saveAddress}
            disabled={savingAddress}
            className="shrink-0 rounded-xl bg-gradient-to-r from-gold-300 to-gold-500 px-4 py-2.5 text-sm font-bold text-ink-900 transition-transform active:scale-95 disabled:opacity-40"
          >
            {savingAddress ? <Loader2 className="h-4 w-4 animate-spin" /> : 'Guardar'}
          </button>
        </div>

        <div className="mt-5 border-t border-ink-500 pt-4">
          <div className="flex items-center gap-2">
            <LifeBuoy className="h-5 w-5 text-rose-300" />
            <h3 className="font-bold text-gray-100">Contacto de soporte</h3>
          </div>
          <p className="mt-1 text-xs text-gray-500">Se muestra en la página «Reglas y soporte». Puede ser un correo o un usuario de Telegram.</p>
          <div className="mt-3 flex gap-2">
            <input
              value={contact}
              onChange={(e) => setContact(e.target.value)}
              placeholder="soporte@tucorreo.com o @tuTelegram"
              className="min-w-0 flex-1 rounded-xl border border-ink-500 bg-ink-800 px-3 py-2.5 text-sm text-gray-100 placeholder:text-gray-600 focus:border-gold-500 focus:outline-none"
            />
            <button
              onClick={saveContact}
              disabled={savingContact}
              className="shrink-0 rounded-xl bg-gradient-to-r from-gold-300 to-gold-500 px-4 py-2.5 text-sm font-bold text-ink-900 transition-transform active:scale-95 disabled:opacity-40"
            >
              {savingContact ? <Loader2 className="h-4 w-4 animate-spin" /> : 'Guardar'}
            </button>
          </div>
        </div>

        <div className="mt-5 border-t border-ink-500 pt-4">
          <div className="flex items-center gap-2">
            <Megaphone className="h-5 w-5 text-fuchsia-300" />
            <h3 className="font-bold text-gray-100">Recompensas por anuncios</h3>
          </div>
          <p className="mt-1 text-xs text-gray-500">
            Cantidades del sistema de anuncios (diario, semanal y mensual). Se aplican sin tocar el código.
          </p>
          <div className="mt-3 grid grid-cols-2 gap-2">
            <label className="block">
              <span className="mb-1 block text-[11px] font-semibold text-gray-400">Anuncios diarios necesarios</span>
              <input
                value={adViews}
                onChange={(e) => setAdViews(e.target.value)}
                inputMode="numeric"
                className="w-full rounded-xl border border-ink-500 bg-ink-800 px-3 py-2.5 text-sm text-gray-100 focus:border-gold-500 focus:outline-none"
              />
            </label>
            <label className="block">
              <span className="mb-1 block text-[11px] font-semibold text-gray-400">Recompensa diaria (huesos)</span>
              <input
                value={adDaily}
                onChange={(e) => setAdDaily(e.target.value)}
                inputMode="numeric"
                className="w-full rounded-xl border border-ink-500 bg-ink-800 px-3 py-2.5 text-sm text-gray-100 focus:border-gold-500 focus:outline-none"
              />
            </label>
            <label className="block">
              <span className="mb-1 block text-[11px] font-semibold text-gray-400">Semanal: huesos por anuncio</span>
              <input
                value={adWeekly}
                onChange={(e) => setAdWeekly(e.target.value)}
                inputMode="numeric"
                className="w-full rounded-xl border border-ink-500 bg-ink-800 px-3 py-2.5 text-sm text-gray-100 focus:border-gold-500 focus:outline-none"
              />
            </label>
            <label className="block">
              <span className="mb-1 block text-[11px] font-semibold text-gray-400">Mensual: huesos por anuncio</span>
              <input
                value={adMonthly}
                onChange={(e) => setAdMonthly(e.target.value)}
                inputMode="numeric"
                className="w-full rounded-xl border border-ink-500 bg-ink-800 px-3 py-2.5 text-sm text-gray-100 focus:border-gold-500 focus:outline-none"
              />
            </label>
          </div>
          <button
            onClick={saveAdConfig}
            disabled={savingAdConfig}
            className="mt-3 w-full rounded-xl bg-gradient-to-r from-gold-300 to-gold-500 px-4 py-2.5 text-sm font-bold text-ink-900 transition-transform active:scale-95 disabled:opacity-40"
          >
            {savingAdConfig ? <Loader2 className="mx-auto h-4 w-4 animate-spin" /> : 'Guardar recompensas'}
          </button>
        </div>
      </section>

      <section>
        <h2 className="mb-3 px-1 text-sm font-bold uppercase tracking-wider text-gray-400">Depósitos</h2>
        {deposits.length === 0 ? (
          <p className="rounded-2xl border border-dashed border-ink-400 bg-ink-700/50 p-5 text-center text-sm text-gray-500">Sin depósitos todavía.</p>
        ) : (
          <div className="space-y-2">
            {deposits.map((d) => (
              <div key={d.id} className="rounded-2xl border border-ink-500 bg-ink-700 p-4 shadow-card">
                <div className="flex items-center justify-between gap-2">
                  <p className="text-sm font-bold text-emerald-300">{formatUsdt(Number(d.amount_usdt))} USDT</p>
                  <span className={`rounded-full px-2.5 py-0.5 text-[11px] font-bold ${statusClass(d.status)}`}>{statusLabel(d.status)}</span>
                </div>
                <p className="mt-1 truncate text-xs text-gray-400">{d.user_email ?? d.user_id}</p>
                <p className="truncate text-[11px] text-gray-600">Hash: {d.tx_hash}</p>
                <p className="text-[11px] text-gray-600">{fmtDate(d.created_at)}</p>
                {d.status === 'pending' && (
                  <div className="mt-3 flex gap-2">
                    <button
                      onClick={() => reviewDeposit(d.id, true)}
                      disabled={busyId === d.id}
                      className="flex flex-1 items-center justify-center gap-1.5 rounded-xl bg-emerald-500/90 py-2 text-sm font-bold text-white transition-transform active:scale-95 disabled:opacity-40"
                    >
                      {busyId === d.id ? <Loader2 className="h-4 w-4 animate-spin" /> : <Check className="h-4 w-4" />} Aprobar
                    </button>
                    <button
                      onClick={() => reviewDeposit(d.id, false)}
                      disabled={busyId === d.id}
                      className="flex flex-1 items-center justify-center gap-1.5 rounded-xl bg-red-500/80 py-2 text-sm font-bold text-white transition-transform active:scale-95 disabled:opacity-40"
                    >
                      <X className="h-4 w-4" /> Rechazar
                    </button>
                  </div>
                )}
              </div>
            ))}
          </div>
        )}
      </section>

      <section>
        <h2 className="mb-3 px-1 text-sm font-bold uppercase tracking-wider text-gray-400">Retiros</h2>
        {withdrawals.length === 0 ? (
          <p className="rounded-2xl border border-dashed border-ink-400 bg-ink-700/50 p-5 text-center text-sm text-gray-500">Sin retiros todavía.</p>
        ) : (
          <div className="space-y-2">
            {withdrawals.map((w) => (
              <div key={w.id} className="rounded-2xl border border-ink-500 bg-ink-700 p-4 shadow-card">
                <div className="flex items-center justify-between gap-2">
                  <p className="text-sm font-bold text-gray-100">
                    {formatUsdt(Number(w.usdt_amount))} USDT
                    <span className="ml-2 text-xs font-medium text-gray-500">({formatBones(w.bones_amount)} huesos)</span>
                  </p>
                  <span className={`rounded-full px-2.5 py-0.5 text-[11px] font-bold ${statusClass(w.status)}`}>{statusLabel(w.status)}</span>
                </div>
                <p className="mt-1 truncate text-xs text-gray-400">{w.user_email ?? w.user_id}</p>
                <p className="truncate text-[11px] text-gray-600">Destino: {w.wallet_address}</p>
                {w.payout_tx_hash && <p className="truncate text-[11px] text-gray-600">Pago: {w.payout_tx_hash}</p>}
                <p className="text-[11px] text-gray-600">{fmtDate(w.created_at)}</p>
                {w.status === 'pending' && (
                  <div className="mt-3 flex gap-2">
                    <button
                      onClick={() => reviewWithdrawal(w.id, 'approve')}
                      disabled={busyId === w.id}
                      className="flex flex-1 items-center justify-center gap-1.5 rounded-xl bg-sky-500/90 py-2 text-sm font-bold text-white transition-transform active:scale-95 disabled:opacity-40"
                    >
                      {busyId === w.id ? <Loader2 className="h-4 w-4 animate-spin" /> : <Check className="h-4 w-4" />} Aprobar
                    </button>
                    <button
                      onClick={() => reviewWithdrawal(w.id, 'reject')}
                      disabled={busyId === w.id}
                      className="flex flex-1 items-center justify-center gap-1.5 rounded-xl bg-red-500/80 py-2 text-sm font-bold text-white transition-transform active:scale-95 disabled:opacity-40"
                    >
                      <X className="h-4 w-4" /> Rechazar
                    </button>
                  </div>
                )}
                {w.status === 'approved' && (
                  <div className="mt-3 space-y-2">
                    <input
                      value={payoutHashes[w.id] ?? ''}
                      onChange={(e) => setPayoutHashes((prev) => ({ ...prev, [w.id]: e.target.value }))}
                      placeholder="Hash del pago (txid)"
                      className="w-full rounded-xl border border-ink-500 bg-ink-800 px-3 py-2.5 text-sm text-gray-100 placeholder:text-gray-600 focus:border-gold-500 focus:outline-none"
                    />
                    <div className="flex gap-2">
                      <button
                        onClick={() => reviewWithdrawal(w.id, 'pay')}
                        disabled={busyId === w.id}
                        className="flex flex-1 items-center justify-center gap-1.5 rounded-xl bg-emerald-500/90 py-2 text-sm font-bold text-white transition-transform active:scale-95 disabled:opacity-40"
                      >
                        {busyId === w.id ? <Loader2 className="h-4 w-4 animate-spin" /> : <Banknote className="h-4 w-4" />} Marcar pagado
                      </button>
                      <button
                        onClick={() => reviewWithdrawal(w.id, 'reject')}
                        disabled={busyId === w.id}
                        className="flex flex-1 items-center justify-center gap-1.5 rounded-xl bg-red-500/80 py-2 text-sm font-bold text-white transition-transform active:scale-95 disabled:opacity-40"
                      >
                        <X className="h-4 w-4" /> Rechazar
                      </button>
                    </div>
                  </div>
                )}
              </div>
            ))}
          </div>
        )}
      </section>

      <section>
        <h2 className="mb-3 px-1 text-sm font-bold uppercase tracking-wider text-gray-400">
          Jugadores ({data.total_users ?? 0})
        </h2>
        {(data.users ?? []).length === 0 ? (
          <p className="rounded-2xl border border-dashed border-ink-400 bg-ink-700/50 p-5 text-center text-sm text-gray-500">Sin jugadores todavía.</p>
        ) : (
          <div className="space-y-2">
            {(data.users ?? []).map((u) => (
              <div key={u.id} className="rounded-2xl border border-ink-500 bg-ink-700 p-4 shadow-card">
                <div className="flex items-center justify-between gap-2">
                  <p className="min-w-0 truncate text-sm font-bold text-gray-100">{u.email ?? u.id}</p>
                  {u.is_admin ? (
                    <span className="rounded-full bg-gold-500/15 px-2.5 py-0.5 text-[11px] font-bold text-gold-300">Admin</span>
                  ) : u.is_banned ? (
                    <span className="rounded-full bg-red-500/15 px-2.5 py-0.5 text-[11px] font-bold text-red-300">Baneado</span>
                  ) : (
                    <span className="rounded-full bg-emerald-500/15 px-2.5 py-0.5 text-[11px] font-bold text-emerald-300">Activo</span>
                  )}
                </div>
                <p className="mt-1 text-[11px] text-gray-500">
                  Gastable: <span className="tabular text-gray-300">{formatBones(u.bones)}</span> · Almacén:{' '}
                  <span className="tabular text-gray-300">{formatBones(u.warehouse_bones)}</span> · Desde {fmtDate(u.created_at)}
                </p>
                {u.is_banned && u.banned_reason && (
                  <p className="mt-1 text-[11px] text-red-300/80">Motivo: {u.banned_reason}</p>
                )}
                {!u.is_admin && (
                  <button
                    onClick={() => setBan(u)}
                    disabled={busyId === u.id}
                    className={`mt-3 flex w-full items-center justify-center gap-1.5 rounded-xl py-2 text-sm font-bold text-white transition-transform active:scale-95 disabled:opacity-40 ${
                      u.is_banned ? 'bg-sky-500/90' : 'bg-red-500/80'
                    }`}
                  >
                    {busyId === u.id ? (
                      <Loader2 className="h-4 w-4 animate-spin" />
                    ) : u.is_banned ? (
                      <>
                        <Undo2 className="h-4 w-4" /> Quitar baneo
                      </>
                    ) : (
                      <>
                        <Ban className="h-4 w-4" /> Banear por fraude
                      </>
                    )}
                  </button>
                )}
              </div>
            ))}
          </div>
        )}
      </section>
    </div>
  );
}
