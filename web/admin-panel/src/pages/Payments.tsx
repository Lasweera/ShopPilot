import { useMutation, useQuery, useQueryClient } from '@tanstack/react-query';
import { useState } from 'react';
import { api } from '../api';
import { ConfirmDialog, InfoDialog, ReasonDialog } from '../components/Dialogs';
import { Pill, StatusPill } from '../components/Pill';
import { Query } from '../components/Query';
import { Table } from '../components/Table';
import { day, money, when } from '../format';
import type { Payment } from '../types';

const FILTERS: [string, string][] = [['SUBMITTED', 'Waiting to be checked'], ['APPROVED', 'Approved'], ['REJECTED', 'Rejected'], ['', 'All']];

function Slip({ id, onClose }: { id: string; onClose(): void }) {
  const q = useQuery({ queryKey: ['slip', id], queryFn: () => api<{ data: string }>(`/payments/${id}/receipt`) });
  return (
    <InfoDialog title="Transfer slip" onClose={onClose}>
      <Query q={q}>
        {({ data }) => <img src={`data:image/${data.startsWith('/9j/') ? 'jpeg' : 'png'};base64,${data}`} alt="Photo of the transfer slip" />}
      </Query>
    </InfoDialog>
  );
}

export function Payments() {
  const qc = useQueryClient();
  const [status, setStatus] = useState('SUBMITTED');
  const [dialog, setDialog] = useState<{ kind: 'slip' | 'approve' | 'reject'; p: Payment } | null>(null);
  const q = useQuery({ queryKey: ['payments', status], queryFn: () => api<Payment[]>('/payments' + (status ? `?status=${status}` : '')) });
  const refresh = () => { void qc.invalidateQueries({ queryKey: ['payments'] }); void qc.invalidateQueries({ queryKey: ['dashboard'] }); };
  const approve = useMutation({ mutationFn: (id: string) => api(`/payments/${id}/approve`, { method: 'POST' }), onSuccess: refresh });
  const reject = useMutation({ mutationFn: (v: { id: string; reason: string }) => api(`/payments/${v.id}/reject`, { method: 'POST', body: { reason: v.reason } }), onSuccess: refresh });
  const close = () => setDialog(null);

  return (
    <>
      <div className="row spread">
        <h1>Payments</h1>
        <select aria-label="Show" value={status} onChange={(e) => setStatus(e.target.value)} style={{ width: 'auto' }}>
          {FILTERS.map(([v, t]) => <option key={v} value={v}>{t}</option>)}
        </select>
      </div>
      <p className="note">Approve only after you have seen the money in the bank account.</p>
      <Query q={q}>
        {(rows) => rows.length ? (
          <Table head={['Sent', 'Business', 'Order', 'Bank reference', 'Amount', 'Status', '']}>
            {rows.map((p) => (
              <tr key={p.id}>
                <td>{when(p.createdAt)}</td>
                <td>{p.business.name}</td>
                <td>{p.orderReference}<br /><span className="note">{p.plan}</span></td>
                <td>{p.bankReference} {p.duplicateReference && <Pill text="Used before" kind="bad" />}<br /><span className="note">Transfer {day(p.transferDate)}</span></td>
                <td>{money(p.amount, p.currency)}{p.amount !== p.expectedAmount && <><br /><Pill text={`Price ${money(p.expectedAmount, p.currency)}`} kind="warn" /></>}</td>
                <td><StatusPill status={p.status} />{p.reason && <div className="note">{p.reason}</div>}</td>
                <td>
                  <div className="row">
                    {p.hasReceipt && <button className="btn" onClick={() => setDialog({ kind: 'slip', p })}>Slip</button>}
                    {p.status === 'SUBMITTED' && <button className="btn primary" onClick={() => setDialog({ kind: 'approve', p })}>Approve</button>}
                    {p.status === 'SUBMITTED' && <button className="btn danger" onClick={() => setDialog({ kind: 'reject', p })}>Reject</button>}
                  </div>
                </td>
              </tr>
            ))}
          </Table>
        ) : <p className="empty">Nothing here.</p>}
      </Query>

      {dialog?.kind === 'slip' && <Slip id={dialog.p.id} onClose={close} />}
      {dialog?.kind === 'approve' && (
        <ConfirmDialog
          title="Approve this payment?"
          action="Approve and issue licence"
          check={`I have seen ${money(dialog.p.expectedAmount, dialog.p.currency)} credited in the bank account with this reference. A slip alone is not proof.`}
          onSubmit={() => approve.mutateAsync(dialog.p.id)}
          onClose={close}
        >
          <p>{dialog.p.business.name}: {dialog.p.plan}, order {dialog.p.orderReference}</p>
          <p>Bank reference {dialog.p.bankReference}, {money(dialog.p.amount, dialog.p.currency)}</p>
          {dialog.p.duplicateReference && <p className="error">This bank reference has been used more than once. Check the bank carefully.</p>}
        </ConfirmDialog>
      )}
      {dialog?.kind === 'reject' && (
        <ReasonDialog title="Reject this payment" text={`${dialog.p.business.name} will see the reason and can send new details.`} action="Reject" danger
          onSubmit={(reason) => reject.mutateAsync({ id: dialog.p.id, reason })} onClose={close} />
      )}
    </>
  );
}
