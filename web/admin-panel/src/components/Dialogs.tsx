import { useState, type ReactNode } from 'react';
import { Modal } from './Modal';

function useAction(onDone: () => void) {
  const [error, setError] = useState('');
  const [busy, setBusy] = useState(false);
  const run = async (fn: () => Promise<unknown>) => {
    setError('');
    setBusy(true);
    try { await fn(); onDone(); } catch (e) { setError((e as Error).message); setBusy(false); }
  };
  return { error, setError, busy, run };
}

interface ReasonProps {
  title: string;
  text: string;
  action: string;
  danger?: boolean;
  /** Extra tick-box wording for actions that cannot be undone. */
  needsCheck?: string;
  onSubmit(reason: string): Promise<unknown>;
  onClose(): void;
}

/** Asks for a written reason before something serious; the reason goes into the audit trail. */
export function ReasonDialog({ title, text, action, danger, needsCheck, onSubmit, onClose }: ReasonProps) {
  const [reason, setReason] = useState('');
  const [sure, setSure] = useState(false);
  const { error, setError, busy, run } = useAction(onClose);

  const submit = () => {
    if (reason.trim().length < 3) return setError('Write a reason.');
    if (needsCheck && !sure) return setError('Tick the box to confirm.');
    void run(() => onSubmit(reason.trim()));
  };

  return (
    <Modal onClose={onClose}>
      <h2>{title}</h2>
      <p>{text}</p>
      <label htmlFor="reason">Reason (kept in the audit trail)</label>
      <textarea id="reason" rows={3} maxLength={300} value={reason} onChange={(e) => setReason(e.target.value)} />
      {needsCheck && (
        <label className="check" htmlFor="sure">
          <input id="sure" type="checkbox" checked={sure} onChange={(e) => setSure(e.target.checked)} />
          {needsCheck}
        </label>
      )}
      <p className="error" role="alert">{error}</p>
      <div className="row">
        <button className={`btn ${danger ? 'danger' : 'primary'}`} disabled={busy} onClick={submit}>{action}</button>
        <button className="btn" onClick={onClose}>Cancel</button>
      </div>
    </Modal>
  );
}

interface ConfirmProps {
  title: string;
  action: string;
  /** Wording of the tick-box that must be ticked first. */
  check: string;
  children: ReactNode;
  onSubmit(): Promise<unknown>;
  onClose(): void;
}

export function ConfirmDialog({ title, action, check, children, onSubmit, onClose }: ConfirmProps) {
  const [ticked, setTicked] = useState(false);
  const { error, setError, busy, run } = useAction(onClose);
  return (
    <Modal onClose={onClose}>
      <h2>{title}</h2>
      {children}
      <label className="check" htmlFor="seen">
        <input id="seen" type="checkbox" checked={ticked} onChange={(e) => setTicked(e.target.checked)} />
        {check}
      </label>
      <p className="error" role="alert">{error}</p>
      <div className="row">
        <button className="btn primary" disabled={busy} onClick={() => (ticked ? void run(onSubmit) : setError('Tick the box to confirm.'))}>{action}</button>
        <button className="btn" onClick={onClose}>Cancel</button>
      </div>
    </Modal>
  );
}

/** A small form in a dialog: the caller supplies the fields and the save action. */
export function FormDialog({ title, action, children, onSubmit, onClose, note }: { title: string; action: string; children: ReactNode; onSubmit(): Promise<unknown>; onClose(): void; note?: string }) {
  const { error, busy, run } = useAction(onClose);
  return (
    <Modal onClose={onClose}>
      <form onSubmit={(e) => { e.preventDefault(); void run(onSubmit); }}>
        <h2>{title}</h2>
        {note && <p className="note">{note}</p>}
        {children}
        <p className="error" role="alert">{error}</p>
        <div className="row">
          <button className="btn primary" type="submit" disabled={busy}>{action}</button>
          <button className="btn" type="button" onClick={onClose}>Cancel</button>
        </div>
      </form>
    </Modal>
  );
}

export function InfoDialog({ title, children, onClose }: { title: string; children: ReactNode; onClose(): void }) {
  return (
    <Modal onClose={onClose}>
      <h2>{title}</h2>
      {children}
      <div className="row"><button className="btn" onClick={onClose}>Close</button></div>
    </Modal>
  );
}
