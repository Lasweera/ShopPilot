import { useMutation, useQuery, useQueryClient } from '@tanstack/react-query';
import { useState } from 'react';
import { api } from '../api';
import { FormDialog } from '../components/Dialogs';
import { StatusPill } from '../components/Pill';
import { Query } from '../components/Query';
import { Table } from '../components/Table';
import { when } from '../format';
import type { SupportRequest } from '../types';

const FILTERS: [string, string][] = [['OPEN', 'Open'], ['IN_PROGRESS', 'In progress'], ['CLOSED', 'Closed'], ['', 'All']];

export function Support() {
  const qc = useQueryClient();
  const [status, setStatus] = useState('OPEN');
  const [target, setTarget] = useState<{ r: SupportRequest; to: 'IN_PROGRESS' | 'CLOSED' } | null>(null);
  const [note, setNote] = useState('');
  const q = useQuery({ queryKey: ['support', status], queryFn: () => api<SupportRequest[]>('/support' + (status ? `?status=${status}` : '')) });
  const save = useMutation({
    mutationFn: (v: { id: string; status: string; note?: string }) => api(`/support/${v.id}`, { method: 'POST', body: { status: v.status, note: v.note } }),
    onSuccess: () => qc.invalidateQueries({ queryKey: ['support'] }),
  });
  const open = (r: SupportRequest, to: 'IN_PROGRESS' | 'CLOSED') => { setNote(''); setTarget({ r, to }); };

  return (
    <>
      <div className="row spread">
        <h1>Support requests</h1>
        <select aria-label="Show" value={status} onChange={(e) => setStatus(e.target.value)} style={{ width: 'auto' }}>
          {FILTERS.map(([v, t]) => <option key={v} value={v}>{t}</option>)}
        </select>
      </div>
      <Query q={q}>
        {(rows) => rows.length ? (
          <Table head={['Received', 'From', 'Business', 'About', 'Message', 'Status', '']}>
            {rows.map((r) => (
              <tr key={r.id}>
                <td>{when(r.createdAt)}</td>
                <td>{r.name}<br /><span className="note">{r.email}</span></td>
                <td>{r.business}</td>
                <td>{r.category.toLowerCase()}</td>
                <td>{r.message}{r.note && <div className="note">Note: {r.note}</div>}</td>
                <td><StatusPill status={r.status} /></td>
                <td>
                  <div className="row">
                    {r.status !== 'IN_PROGRESS' && <button className="btn" onClick={() => open(r, 'IN_PROGRESS')}>Working on it</button>}
                    {r.status !== 'CLOSED' && <button className="btn primary" onClick={() => open(r, 'CLOSED')}>Close</button>}
                  </div>
                </td>
              </tr>
            ))}
          </Table>
        ) : <p className="empty">Nothing here.</p>}
      </Query>
      {target && (
        <FormDialog title={target.to === 'CLOSED' ? 'Close this request' : 'Mark as in progress'} action="Save" onClose={() => setTarget(null)}
          onSubmit={() => save.mutateAsync({ id: target.r.id, status: target.to, note: note.trim() || undefined })}>
          <label htmlFor="note">Note (optional, for the team)</label>
          <textarea id="note" rows={3} maxLength={500} value={note} onChange={(e) => setNote(e.target.value)} />
        </FormDialog>
      )}
    </>
  );
}
