import { useQuery } from '@tanstack/react-query';
import { Link } from 'react-router-dom';
import { api } from '../api';
import { StatusPill } from '../components/Pill';
import { Query } from '../components/Query';
import { Table } from '../components/Table';
import { when } from '../format';
import type { LicenceRow } from '../types';

export function Licences() {
  const q = useQuery({ queryKey: ['licences'], queryFn: () => api<LicenceRow[]>('/licenses') });
  return (
    <>
      <h1>Licences</h1>
      <Query q={q}>
        {(rows) => rows.length ? (
          <Table head={['Business', 'Plan', 'Status', 'Issued', '']}>
            {rows.map((l) => (
              <tr key={l.id}>
                <td>{l.business.name}</td><td>{l.plan}</td><td><StatusPill status={l.status} /></td><td>{when(l.issuedAt)}</td>
                <td><Link className="btn" to={`/licences/${l.id}`}>Open</Link></td>
              </tr>
            ))}
          </Table>
        ) : <p className="empty">No licences yet.</p>}
      </Query>
    </>
  );
}
