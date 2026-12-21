import { useState, type FormEvent } from 'react';
import { Bone, LogIn, UserPlus, Loader2, Gift, MailCheck, KeyRound } from 'lucide-react';
import { useAuth } from '@/hooks/useAuth';
import { supabase } from '@/lib/supabase';

function getReferralCodeFromURL(): string | null {
  try {
    const params = new URLSearchParams(window.location.search);
    return params.get('ref');
  } catch {
    return null;
  }
}

export default function AuthView() {
  const { signUp, signIn, resetPassword } = useAuth();
  const [mode, setMode] = useState<'login' | 'signup' | 'reset'>('login');
  const [email, setEmail] = useState('');
  const [password, setPassword] = useState('');
  const [error, setError] = useState<string | null>(null);
  const [notice, setNotice] = useState<string | null>(null);
  const [busy, setBusy] = useState(false);

  const urlRefCode = getReferralCodeFromURL();

  const handleSubmit = async (e: FormEvent) => {
    e.preventDefault();
    setError(null);
    setNotice(null);
    setBusy(true);

    if (mode === 'reset') {
      const result = await resetPassword(email.trim());
      setBusy(false);
      if (result.error) {
        setError(result.error);
      } else {
        setNotice('Si el correo está registrado, te enviamos un enlace para crear una contraseña nueva. Revisa tu bandeja de entrada.');
      }
      return;
    }

    const result = mode === 'login'
      ? await signIn(email.trim(), password)
      : await signUp(email.trim(), password, urlRefCode ?? undefined);

    setBusy(false);

    if (result.error) {
      setError(result.error);
    }
  };

  const switchMode = () => {
    setMode(mode === 'login' ? 'signup' : 'login');
    setError(null);
    setNotice(null);
  };

  return (
    <div className="flex min-h-screen items-center justify-center px-4">
      <div className="w-full max-w-sm space-y-6">
        {/* Logo / title */}
        <div className="text-center">
          <div className="mx-auto grid h-16 w-16 place-items-center rounded-2xl bg-gradient-to-br from-gold-300 to-gold-600 shadow-gold-lg">
            <Bone className="h-8 w-8 text-ink-900" />
          </div>
          <h1 className="mt-4 text-2xl font-extrabold tracking-tight text-gold-200">Bone Miner</h1>
          <p className="mt-1 text-sm text-gray-500">
            {mode === 'login'
              ? 'Inicia sesión para continuar'
              : mode === 'signup'
                ? 'Crea tu cuenta para empezar'
                : 'Recupera el acceso a tu cuenta'}
          </p>
        </div>

        {/* Referral banner */}
        {urlRefCode && mode === 'signup' && (
          <div className="flex items-center gap-2.5 rounded-2xl border border-gold-700/40 bg-gold-500/5 px-4 py-3">
            <Gift className="h-5 w-5 shrink-0 text-gold-400" />
            <div className="text-xs">
              <p className="font-bold text-gold-300">Invitación recibida</p>
              <p className="text-gray-400">
                Te registras con el código <span className="font-bold tabular text-gold-200">{urlRefCode.toUpperCase()}</span>.
                Quien te invitó recibirá una recompensa.
              </p>
            </div>
          </div>
        )}

        {/* Form */}
        <form onSubmit={handleSubmit} className="space-y-4 rounded-2xl border border-ink-500 bg-ink-700 p-6 shadow-card">
          <div>
            <label className="mb-1.5 block text-xs font-semibold uppercase tracking-wider text-gray-400">
              Correo electrónico
            </label>
            <input
              type="email"
              required
              value={email}
              onChange={(e) => setEmail(e.target.value)}
              placeholder="tu@correo.com"
              className="w-full rounded-xl border border-ink-400 bg-ink-800 px-4 py-3 text-sm text-gray-100 placeholder-gray-600 outline-none transition-colors focus:border-gold-500/50 focus:ring-1 focus:ring-gold-500/30"
            />
          </div>

          {mode !== 'reset' && (
            <div>
              <label className="mb-1.5 block text-xs font-semibold uppercase tracking-wider text-gray-400">
                Contraseña
              </label>
              <input
                type="password"
                required
                minLength={6}
                value={password}
                onChange={(e) => setPassword(e.target.value)}
                placeholder="Mínimo 6 caracteres"
                className="w-full rounded-xl border border-ink-400 bg-ink-800 px-4 py-3 text-sm text-gray-100 placeholder-gray-600 outline-none transition-colors focus:border-gold-500/50 focus:ring-1 focus:ring-gold-500/30"
              />
            </div>
          )}

          {error && (
            <div className="rounded-xl bg-red-500/10 px-4 py-3 text-xs font-medium text-red-300 ring-1 ring-red-500/30">
              {error}
            </div>
          )}

          {notice && (
            <div className="flex items-start gap-2 rounded-xl bg-emerald-500/10 px-4 py-3 text-xs font-medium text-emerald-300 ring-1 ring-emerald-500/30">
              <MailCheck className="mt-0.5 h-4 w-4 shrink-0" />
              {notice}
            </div>
          )}

          <button
            type="submit"
            disabled={busy}
            className="flex w-full items-center justify-center gap-2 rounded-xl bg-gradient-to-r from-gold-300 to-gold-500 py-3 text-sm font-bold text-ink-900 shadow-gold transition-transform active:scale-95 disabled:cursor-not-allowed disabled:opacity-50"
          >
            {busy ? (
              <Loader2 className="h-4 w-4 animate-spin" />
            ) : mode === 'login' ? (
              <>
                <LogIn className="h-4 w-4" />
                Iniciar sesión
              </>
            ) : mode === 'signup' ? (
              <>
                <UserPlus className="h-4 w-4" />
                Crear cuenta
              </>
            ) : (
              <>
                <MailCheck className="h-4 w-4" />
                Enviar enlace de recuperación
              </>
            )}
          </button>

          {mode === 'login' && (
            <p className="text-center">
              <button
                type="button"
                onClick={() => { setMode('reset'); setError(null); setNotice(null); }}
                className="text-xs font-semibold text-gray-400 underline-offset-2 hover:text-gold-300 hover:underline"
              >
                ¿Olvidaste tu contraseña?
              </button>
            </p>
          )}
        </form>

        {/* Switch mode */}
        {mode === 'reset' ? (
          <p className="text-center text-sm text-gray-500">
            <button
              onClick={() => { setMode('login'); setError(null); setNotice(null); }}
              className="font-bold text-gold-300 underline-offset-2 hover:underline"
            >
              Volver a iniciar sesión
            </button>
          </p>
        ) : (
          <p className="text-center text-sm text-gray-500">
            {mode === 'login' ? '¿No tienes cuenta?' : '¿Ya tienes cuenta?'}{' '}
            <button
              onClick={switchMode}
              className="font-bold text-gold-300 underline-offset-2 hover:underline"
            >
              {mode === 'login' ? 'Regístrate' : 'Inicia sesión'}
            </button>
          </p>
        )}

        <p className="px-2 text-center text-[11px] leading-relaxed text-gray-600">
          Bone Miner es un juego de minería virtual con depósitos y retiros de USDT
          por la red BEP20. Revisa siempre la dirección y la red antes de operar.
        </p>
      </div>
    </div>
  );
}

export function SetNewPasswordView({ onDone }: { onDone: () => void }) {
  const [password, setPassword] = useState('');
  const [confirm, setConfirm] = useState('');
  const [error, setError] = useState<string | null>(null);
  const [busy, setBusy] = useState(false);

  const handleSubmit = async (e: FormEvent) => {
    e.preventDefault();
    setError(null);
    if (password.length < 6) {
      setError('La contraseña debe tener al menos 6 caracteres.');
      return;
    }
    if (password !== confirm) {
      setError('Las contraseñas no coinciden.');
      return;
    }
    setBusy(true);
    const { error: err } = await supabase.auth.updateUser({ password });
    setBusy(false);
    if (err) {
      setError('No se pudo guardar la contraseña. El enlace puede haber caducado; pide uno nuevo.');
      return;
    }
    onDone();
  };

  return (
    <div className="flex min-h-screen items-center justify-center px-4">
      <div className="w-full max-w-sm space-y-6">
        <div className="text-center">
          <div className="mx-auto grid h-16 w-16 place-items-center rounded-2xl bg-gradient-to-br from-gold-300 to-gold-600 shadow-gold-lg">
            <KeyRound className="h-8 w-8 text-ink-900" />
          </div>
          <h1 className="mt-4 text-2xl font-extrabold tracking-tight text-gold-200">Contraseña nueva</h1>
          <p className="mt-1 text-sm text-gray-500">Escribe la contraseña nueva para tu cuenta.</p>
        </div>

        <form onSubmit={handleSubmit} className="space-y-4 rounded-2xl border border-ink-500 bg-ink-700 p-6 shadow-card">
          <div>
            <label className="mb-1.5 block text-xs font-semibold uppercase tracking-wider text-gray-400">
              Contraseña nueva
            </label>
            <input
              type="password"
              required
              minLength={6}
              value={password}
              onChange={(e) => setPassword(e.target.value)}
              placeholder="Mínimo 6 caracteres"
              className="w-full rounded-xl border border-ink-400 bg-ink-800 px-4 py-3 text-sm text-gray-100 placeholder-gray-600 outline-none transition-colors focus:border-gold-500/50 focus:ring-1 focus:ring-gold-500/30"
            />
          </div>
          <div>
            <label className="mb-1.5 block text-xs font-semibold uppercase tracking-wider text-gray-400">
              Repetir contraseña
            </label>
            <input
              type="password"
              required
              minLength={6}
              value={confirm}
              onChange={(e) => setConfirm(e.target.value)}
              placeholder="Repite la contraseña"
              className="w-full rounded-xl border border-ink-400 bg-ink-800 px-4 py-3 text-sm text-gray-100 placeholder-gray-600 outline-none transition-colors focus:border-gold-500/50 focus:ring-1 focus:ring-gold-500/30"
            />
          </div>

          {error && (
            <div className="rounded-xl bg-red-500/10 px-4 py-3 text-xs font-medium text-red-300 ring-1 ring-red-500/30">
              {error}
            </div>
          )}

          <button
            type="submit"
            disabled={busy}
            className="flex w-full items-center justify-center gap-2 rounded-xl bg-gradient-to-r from-gold-300 to-gold-500 py-3 text-sm font-bold text-ink-900 shadow-gold transition-transform active:scale-95 disabled:cursor-not-allowed disabled:opacity-50"
          >
            {busy ? <Loader2 className="h-4 w-4 animate-spin" /> : 'Guardar contraseña'}
          </button>
        </form>
      </div>
    </div>
  );
}
