import { sentence } from '../format';

type Kind = 'ok' | 'bad' | 'warn' | 'mute';
const KINDS: Record<string, Kind> = {
  ACTIVE: 'ok', APPROVED: 'ok', VERIFIED: 'ok',
  SUSPENDED: 'warn', SUBMITTED: 'warn', PAYMENT_SUBMITTED: 'warn', IN_PROGRESS: 'warn',
  REVOKED: 'bad', REJECTED: 'bad',
};

export const Pill = ({ text, kind }: { text: string; kind: Kind }) => <span className={`pill ${kind}`}>{text}</span>;
export const StatusPill = ({ status }: { status: string }) => <Pill text={sentence(status)} kind={KINDS[status] ?? 'mute'} />;
