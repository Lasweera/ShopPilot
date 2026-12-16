import { useQuery } from '@tanstack/react-query';
import { Link } from 'react-router-dom';
import { api } from '../api';
import { useAuth } from '../auth';
import { Query } from '../components/Query';
import { Table } from '../components/Table';
import { when } from '../format';
import type { Dashboard as Data } from '../types';

function Stat({ n, label, to }: { n: number; label: string; to?: string }) {
  const body = (<><div className="stat">{n}</div><div className="stat-label">{label}</div></>);
  return to ? <Link className="card" to={to}>{body}</Link> : <div className="card">{body}</div>;
}

export function Dashboard() {
  const { can } = useAuth();
  const q = useQuery({ queryKey: ['dashboard'], queryFn: () => api<Data>('/dashboard') });
  return (
    <>
      <h1>Dashboard</h1>
      <Query q={q}>
        {(d) => (
          <>
            <div className="cards">
              <Stat n={d.paymentsToCheck} label="Payments to check" to={can('FINANCE') ? '/payments' : undefined} />
              <Stat n={d.pendingPayments} label="Orders waiting for payment" />
              <Stat n={d.activeLicenses} label="Active licences" to="/licences" />
              <Stat n={d.businesses} label="Registered businesses" to="/businesses" />
            </div>
            <h2>Recently issued</h2>
            {d.recent.length ? (
              <Table head={['Business', 'Plan', 'Issued']}>
                {d.recent.map((r, i) => <tr key={i}><td>{r.business}</td><td>{r.plan}</td><td>{when(r.issuedAt)}</td></tr>)}
              </Table>
            ) : <p className="empty">No licences yet.</p>}
          </>
        )}
      </Query>
    </>
  );
}
