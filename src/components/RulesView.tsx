import type { ReactNode } from 'react';
import {
  ScrollText, PiggyBank, Send, Bone, Dog, Users, Gift, LifeBuoy, ArrowLeft,
} from 'lucide-react';
import { formatBones, BONES_PER_USDT, MIN_DEPOSIT_USDT, MIN_WITHDRAWAL_BONES, type GameApi } from '@/useGame';
import type { Tab } from '@/components/Nav';

interface RulesViewProps {
  api: GameApi;
  goTo: (t: Tab) => void;
}

function Section({
  icon: Icon,
  title,
  children,
  accent,
}: {
  icon: typeof PiggyBank;
  title: string;
  children: ReactNode;
  accent: string;
}) {
  return (
    <section className="rounded-3xl border border-white/5 bg-ink-800 p-5">
      <div className="flex items-center gap-2">
        <span className={`grid h-9 w-9 place-items-center rounded-xl bg-white/5 ${accent}`}>
          <Icon className="h-5 w-5" />
        </span>
        <h3 className="font-bold text-gray-50">{title}</h3>
      </div>
      <div className="mt-3 space-y-2 text-sm leading-relaxed text-gray-400">{children}</div>
    </section>
  );
}

export default function RulesView({ api, goTo }: RulesViewProps) {
  const minWithdrawalUsdt = MIN_WITHDRAWAL_BONES / BONES_PER_USDT;

  return (
    <div className="space-y-4">
      <div className="flex items-center gap-2">
        <button
          onClick={() => goTo('home')}
          className="grid h-9 w-9 place-items-center rounded-xl bg-white/5 text-gray-300 transition hover:text-gold-300"
          aria-label="Volver"
        >
          <ArrowLeft className="h-5 w-5" />
        </button>
        <ScrollText className="h-5 w-5 text-gold-400" />
        <h2 className="text-lg font-extrabold text-gray-50">Reglas y soporte</h2>
      </div>

      <Section icon={PiggyBank} title="Depósitos" accent="text-emerald-300">
        <p>
          Solo aceptamos <strong className="text-gray-200">USDT por la red BEP20</strong>. El depósito mínimo es de{' '}
          <strong className="text-gray-200">{MIN_DEPOSIT_USDT} USDT</strong> y se convierte a{' '}
          <strong className="text-gray-200">{formatBones(BONES_PER_USDT)} huesos por cada USDT</strong>.
        </p>
        <p>
          Cada depósito lo revisa el administrador antes de acreditarse. Envía siempre a la dirección mostrada en tu
          billetera y conserva el hash de la transacción: lo necesitarás al registrar el depósito.
        </p>
        <p>
          Si envías por otra red o a otra dirección, el depósito no se acredita automáticamente. Escribe a soporte con
          el hash de la transacción.
        </p>
      </Section>

      <Section icon={Send} title="Retiros" accent="text-sky-300">
        <p>
          El retiro mínimo es de <strong className="text-gray-200">{minWithdrawalUsdt} USDT</strong> (
          {formatBones(MIN_WITHDRAWAL_BONES)} huesos minados) y necesitas al menos{' '}
          <strong className="text-gray-200">5 referidos</strong> registrados.
        </p>
        <p>
          <strong className="text-gray-200">Solo son retirables los huesos minados por tus perros</strong>, que son los
          que se guardan en el almacén. Los huesos del saldo gastable (saldo inicial, referidos, recompensa diaria,
          anuncios y depósitos) sirven para jugar, pero no se retiran directamente.
        </p>
        <p>Los retiros también se revisan y pagan manualmente. Comprueba bien tu dirección BEP20 antes de solicitar.</p>
      </Section>

      <Section icon={Bone} title="Los dos saldos" accent="text-gold-300">
        <p>
          <strong className="text-gray-200">Saldo gastable:</strong> para comprar perros y mejorar el almacén. No es
          retirable directamente.
        </p>
        <p>
          <strong className="text-gray-200">Almacén:</strong> ahí entra lo que minan tus perros, y es el saldo
          retirable. Si trasladas huesos del almacén al saldo gastable, dejan de ser retirables.
        </p>
      </Section>

      <Section icon={Dog} title="Perros" accent="text-amber-300">
        <p>
          El Cachorro se puede comprar sin haber depositado. El Sabueso, el Pastor, el Husky y el León Dorado se
          desbloquean cuando tienes al menos un depósito aprobado.
        </p>
        <p>
          Cada perro produce durante 7 días y tiene un tope de acumulación: entra a reclamar antes de que se llene
          para no perder producción.
        </p>
      </Section>

      <Section icon={Users} title="Referidos" accent="text-violet-300">
        <p>
          Ganas huesos cuando alguien se registra con tu enlace o código: 10 huesos por los referidos 1 a 9 y 15 por
          los referidos 10 a 20, con un máximo de 255 huesos.
        </p>
        <p>
          <strong className="text-gray-200">El fraude se castiga con baneo.</strong> Crear cuentas múltiples para
          cobrar recompensas propias, registrar depósitos falsos o abusar de las recompensas hará que la cuenta sea
          baneada y pierda el acceso al juego y a sus fondos del juego.
        </p>
      </Section>

      <Section icon={Gift} title="Recompensas" accent="text-lime-300">
        <p>
          <strong className="text-gray-200">Diaria:</strong> 10 huesos una vez al día por entrar y reclamar en la
          pestaña Recompensas.
        </p>
        <p>
          <strong className="text-gray-200">Anuncios:</strong> cada anuncio completado suma a tres recompensas:
          15 huesos al completar 5 anuncios en un día (una vez al día), 2 huesos por anuncio acumulados
          en la semana (un reclamo por semana) y 1 hueso por anuncio acumulado en el mes (un reclamo por mes),
          cuando la sección de anuncios esté activa. Solo cuentan los anuncios que el proveedor confirma.
        </p>
      </Section>

      <Section icon={LifeBuoy} title="Soporte" accent="text-rose-300">
        {api.supportContact ? (
          <p>
            Para depósitos no reconocidos, retiros o cualquier problema con tu cuenta, escribe a{' '}
            <strong className="text-gray-200">{api.supportContact}</strong> indicando el correo de tu cuenta y, si es
            un depósito o retiro, el hash de la transacción.
          </p>
        ) : (
          <p>
            Para depósitos no reconocidos, retiros o cualquier problema con tu cuenta, contacta con el administrador
            indicando el correo de tu cuenta y, si es un depósito o retiro, el hash de la transacción.
          </p>
        )}
      </Section>
    </div>
  );
}
