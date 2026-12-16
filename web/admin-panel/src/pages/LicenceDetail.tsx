import { useMutation, useQuery, useQueryClient } from '@tanstack/react-query';
import { useState } from 'react';
import { Link, useParams } from 'react-router-dom';
import { api } from '../api';
import { useAuth } from '../auth';
import { FormDialog, InfoDialog, ReasonDialog } from '../components/Dialogs';
import { Pill, StatusPill } from '../components/Pill';
import { Query } from '../components/Query';
import { Table } from '../components/Table';
import { money, when, words } from '../format';
import type { Device, LicenceDetail as Detail, Refund } from '../types';

type Dialog =
  | { kind: 'key'; key: string }
  | { kind: 'suspend' | 'reactivate' | 'revoke' | 'refund' }
  | { kind: 'device'; device: Device };

function RefundForm({ l, onClose, onSaved }: { l: Detail; onClose(): void; onSaved(): void }) {
  const [amount, setAmount] = useState('');
  const [reason, setReason] = useState('');
  const [ref, setRef] = useState('');
  return (
    <FormDialog
      title={`Record a refund for ${l.business.name}`}
      note="Only after the money has gone back to the customer at the bank."
      action="Record refund"
      onClose={onClose}
      onSubmit={async () => {
        const n = Number(amount);
        if (!(n > 0)) throw new Error('Enter the amount.');
        if (reason.trim().length < 3) throw new Error('Write a reason.');
        await api(`/orders/${l.orderId}/refund`, { method: 'POST', body: { amount: n, reason: reason.trim(), reference: ref.trim() || undefined } });
        onSaved();
      }}
    >
      <label htmlFor="amt">Amount refunded</label>
      <input id="amt" inputMode="decimal" required value={amount} onChange={(e) => setAmount(e.target.value)} />
      <label htmlFor="why">Reason (kept in the audit trail)</label>
      <textarea id="why" rows={3} maxLength={300} value={reason} onChange={(e) => setReason(e.target.value)} />
      <label htmlFor="ref">Bank reference of the refund (optional)</label>
      <input id="ref" maxLength={80} value={ref} onChange={(e) => setRef(e.target.value)} />
    </FormDialog>
  );
}

export function LicenceDetail() {
  const { id = '' } = useParams();
  const { can, isTop } = useAuth();
  const qc = useQueryClient();
  const [dialog, setDialog] = useState<Dialog | null>(null);
  const [keyError, setKeyError] = useState('');
  const close = () => setDialog(null);

  const q = useQuery({ queryKey: ['licence', id], queryFn: () => api<Detail>(`/licenses/${id}`) });
  const refunds = useQuery({ queryKey: ['refunds', id], queryFn: () => api<Refund[]>(`/licenses/${id}/refunds`) });
  const reload = () => {
    void qc.invalidateQueries({ queryKey: ['licence', id] });
    void qc.invalidateQueries({ queryKey: ['refunds', id] });
    void qc.invalidateQueries({ queryKey: ['licences'] });
  };
  const post = useMutation({ mutationFn: (v: { path: string; body?: unknown }) => api(v.path, { method: 'POST', body: v.body }), onSuccess: reload });

  const showKey = async () => {
    setKeyError('');
    try {
      const { key } = await api<{ key: string }>(`/licenses/${id}/resend`, { method: 'POST' });
      setDialog({ kind: 'key', key });
    } catch (e) { setKeyError((e as Error).message); }
  };
  const act = (path: string) => (reason: string) => post.mutateAsync({ path: `/licenses/${id}/${path}`, body: { reason } });

  return (
    <Query q={q}>
      {(l) => (
        <>
          <div className="row spread"><h1>{l.business.name}</h1><StatusPill status={l.status} /></div>
          <p>{l.plan.name}: up to {l.plan.maxDevices} device(s), {l.plan.maxUsers} user(s), {l.plan.maxBranches} branch(es)</p>
          {l.reason && <p className="error">Reason: {l.reason}</p>}
          {keyError && <p className="error" role="alert">{keyError}</p>}
          <div className="row">
            {l.status === 'ACTIVE' && can('SUPPORT', 'FINANCE') && <button className="btn" onClick={() => void showKey()}>Show licence key</button>}
            {isTop && l.status === 'ACTIVE' && <button className="btn danger" onClick={() => setDialog({ kind: 'suspend' })}>Suspend</button>}
            {isTop && l.status === 'SUSPENDED' && <button className="btn primary" onClick={() => setDialog({ kind: 'reactivate' })}>Reactivate</button>}
            {isTop && l.status !== 'REVOKED' && <button className="btn danger" onClick={() => setDialog({ kind: 'revoke' })}>Revoke</button>}
            <Link className="btn" to="/licences">Back</Link>
          </div>

          <h2>Refunds</h2>
          <Query q={refunds}>
            {(rows) => rows.length ? (
              <Table head={['When', 'Amount', 'Reason', 'Bank reference', 'By']}>
                {rows.map((r, i) => <tr key={i}><td>{when(r.createdAt)}</td><td>{money(r.amount, r.currency)}</td><td>{r.reason}</td><td>{r.reference}</td><td>{r.adminEmail}</td></tr>)}
              </Table>
            ) : <p className="note">None recorded.</p>}
          </Query>
          {can('FINANCE') && l.status !== 'REVOKED' && <div className="row" style={{ marginTop: 8 }}><button className="btn" onClick={() => setDialog({ kind: 'refund' })}>Record a refund</button></div>}
          <p className="note">This records a refund you have already made at the bank. ShopPilot does not move money.</p>

          <h2>Devices</h2>
          {l.devices.length ? (
            <Table head={['Device', 'Last user', 'Last seen', 'Status', '']}>
              {l.devices.map((d) => (
                <tr key={d.id}>
                  <td>{d.name}</td><td>{d.lastUser}</td><td>{when(d.lastSeenAt)}</td>
                  <td>{d.revokedAt ? <Pill text="Deactivated" kind="mute" /> : <Pill text="Active" kind="ok" />}</td>
                  <td>{!d.revokedAt && can('SUPPORT') && <button className="btn danger" onClick={() => setDialog({ kind: 'device', device: d })}>Deactivate</button>}</td>
                </tr>
              ))}
            </Table>
          ) : <p className="note">No devices yet.</p>}

          <h2>History</h2>
          <Table head={['When', 'What', 'By', 'Reason']}>
            {l.events.map((e, i) => <tr key={i}><td>{when(e.createdAt)}</td><td>{words(e.type)}</td><td>{e.actor}</td><td>{e.reason}</td></tr>)}
          </Table>

          {dialog?.kind === 'key' && (
            <InfoDialog title="Licence key" onClose={close}>
              <p className="note">Send this to the owner. Treat it like a password.</p>
              <textarea rows={6} readOnly value={dialog.key} aria-label="Licence key" />
            </InfoDialog>
          )}
          {dialog?.kind === 'suspend' && <ReasonDialog title="Suspend this licence" text={`${l.business.name} will be locked out of shop work the next time its devices check in.`} action="Suspend" danger onSubmit={act('suspend')} onClose={close} />}
          {dialog?.kind === 'reactivate' && <ReasonDialog title="Reactivate this licence" text="The shop can work again." action="Reactivate" onSubmit={act('reactivate')} onClose={close} />}
          {dialog?.kind === 'revoke' && <ReasonDialog title="Revoke this licence" text="Revoking is for exceptional cases and cannot be undone." action="Revoke" danger needsCheck="I understand this cannot be undone." onSubmit={act('revoke')} onClose={close} />}
          {dialog?.kind === 'device' && (
            <ReasonDialog title={`Deactivate ${dialog.device.name}`} text="This device stops working at its next check. Other devices are not affected." action="Deactivate" danger
              onSubmit={(reason) => post.mutateAsync({ path: `/devices/${l.business.id}/${encodeURIComponent(dialog.device.id)}/deactivate`, body: { reason } })} onClose={close} />
          )}
          {dialog?.kind === 'refund' && <RefundForm l={l} onClose={close} onSaved={reload} />}
        </>
      )}
    </Query>
  );
}
