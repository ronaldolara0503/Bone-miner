import { AlertTriangle, Info, X } from 'lucide-react';
import { useEffect } from 'react';

interface ToastProps {
  message: string;
  onClose: () => void;
  variant?: 'info' | 'error' | 'success';
}

export default function Toast({ message, onClose, variant = 'info' }: ToastProps) {
  useEffect(() => {
    const id = setTimeout(onClose, 3200);
    return () => clearTimeout(id);
  }, [onClose]);

  const styles = {
    info: 'bg-ink-700 text-gray-100 ring-gray-600',
    error: 'bg-red-950/90 text-red-200 ring-red-500/40',
    success: 'bg-emerald-950/90 text-emerald-200 ring-emerald-500/40',
  }[variant];

  const Icon = variant === 'error' ? AlertTriangle : Info;

  return (
    <div className="pointer-events-none fixed inset-x-0 top-20 z-40 flex justify-center px-4">
      <div
        className={`animate-pop pointer-events-auto flex max-w-sm items-start gap-2 rounded-2xl px-4 py-3 text-sm font-medium shadow-card ring-1 ${styles}`}
      >
        <Icon className="mt-0.5 h-4 w-4 shrink-0" />
        <span className="flex-1">{message}</span>
        <button onClick={onClose} className="shrink-0 opacity-60 hover:opacity-100">
          <X className="h-4 w-4" />
        </button>
      </div>
    </div>
  );
}
