import { useMutation, useQuery, useQueryClient } from '@tanstack/react-query';
import { useState } from 'react';
import { api } from '../api';
import { useAuth } from '../auth';
import { FormDialog } from '../components/Dialogs';
import { Query } from '../components/Query';
import { Table } from '../components/Table';
import { money } from '../format';
import type { Plan } from '../types';

const FIELDS: [keyof Plan, string][] = [['code', 'Code (letters, numbers, dashes)'], ['name', 'Name'], ['amount', 'Price'], ['currency', 'Currency'], ['maxDevices', 'Devices'], ['maxUsers', 'Users'], ['maxBranches', 'Branches']];

function PlanForm({ onClose }: { onClose(): void }) {
  const qc = useQueryClient();
  const [f, setF] = useState<Record<string, string>>({ code: '', name: '', amount: '', currency: 'LKR', maxDevices: '2', maxUsers: '5', maxBranches: '1' });
  const save = useMutation({
    mutationFn: () => api('/plans', {
      method: 'PUT',
      body: { code: f.code.trim(), name: f.name.trim(), amount: Number(f.amount), currency: f.currency.trim(), maxDevices: Number(f.maxDevices), maxUsers: Number(f.maxUsers), maxBranches: Number(f.maxBranches), active: true },
    }),
    onSuccess: () => qc.invalidateQueries({ queryKey: ['plans'] }),
  });
  return (
    <FormDialog title="New or changed plan" note="Using an existing code changes that plan. Prices never change licences already sold." action="Save plan" onClose={onClose} onSubmit={() => save.mutateAsync()}>
      {FIELDS.map(([k, label]) => (
        <div key={k}>
          <label htmlFor={k}>{label}</label>
          <input id={k} required value={f[k]} onChange={(e) => setF({ ...f, [k]: e.target.value })} />
        </div>
      ))}
    </FormDialog>
  );
}

export function Plans() {
  const { isTop } = useAuth();
  const [adding, setAdding] = useState(false);
  const q = useQuery({ queryKey: ['plans'], queryFn: () => api<Plan[]>('/plans') });
  return (
    <>
      <div className="row spread">
        <h1>Plans</h1>
        {isTop && <button className="btn primary" onClick={() => setAdding(true)}>Add or change a plan</button>}
      </div>
      <Query q={q}>
        {(rows) => rows.length ? (
          <Table head={['Code', 'Name', 'Price', 'Devices', 'Users', 'Branches', 'On sale']}>
            {rows.map((p) => <tr key={p.code}><td>{p.code}</td><td>{p.name}</td><td>{money(p.amount, p.currency)}</td><td>{p.maxDevices}</td><td>{p.maxUsers}</td><td>{p.maxBranches}</td><td>{p.active ? 'Yes' : 'No'}</td></tr>)}
          </Table>
        ) : <p className="empty">No plans yet.</p>}
      </Query>
      {adding && <PlanForm onClose={() => setAdding(false)} />}
    </>
  );
}
