import { useQuery } from '@tanstack/react-query';
import { useEffect, useState } from 'react';
import { Link } from 'react-router-dom';
import { api } from '../api';
import { useAuth } from '../auth';
import { StatusPill } from '../components/Pill';
import { Query } from '../components/Query';
import { Table } from '../components/Table';
import { day, toCsv } from '../format';
import type { BusinessExportRow, BusinessRow } from '../types';

function useDebounced(value: string, ms = 300) {
  const [v, setV] = useState(value);
  useEffect(() => { const t = setTimeout(() => setV(value), ms); return () => clearTimeout(t); }, [value, ms]);
  return v;
}

export function Businesses() {
  const { isTop } = useAuth();
  const [search, setSearch] = useState('');
  const [exportError, setExportError] = useState('');
  const term = useDebounced(search.trim());
  const q = useQuery({ queryKey: ['businesses', term], queryFn: () => api<BusinessRow[]>('/businesses' + (term ? `?q=${encodeURIComponent(term)}` : '')) });

  const exportCsv = async () => {
    setExportError('');
    try {
      const rows = await api<BusinessExportRow[]>('/export/businesses');
      const csv = toCsv(['business', 'owner', 'email', 'registered', 'licence', 'plan'], rows as unknown as Record<string, unknown>[]);
      const a = document.createElement('a');
      a.href = URL.createObjectURL(new Blob([csv], { type: 'text/csv' }));
      a.download = `businesses-${new Date().toISOString().slice(0, 10)}.csv`;
      document.body.append(a);
      a.click();
      a.remove();
    } catch (e) { setExportError((e as Error).message); }
  };

  return (
    <>
      <div className="row spread">
        <h1>Businesses</h1>
        {isTop && <button className="btn" onClick={exportCsv}>Export (CSV)</button>}
      </div>
      {exportError && <p className="error" role="alert">{exportError}</p>}
      <input type="search" placeholder="Search by business name or owner email" aria-label="Search" value={search} onChange={(e) => setSearch(e.target.value)} />
      <div style={{ height: 12 }} />
      <Query q={q}>
        {(rows) => rows.length ? (
          <Table head={['Business', 'Owner', 'Registered', 'Licence', 'Devices', '']}>
            {rows.map((b, i) => (
              <tr key={b.licenseId ?? i}>
                <td>{b.name}</td>
                <td>{b.owner && <>{b.owner.name}<br /><span className="note">{b.owner.email}</span></>}</td>
                <td>{day(b.createdAt)}</td>
                <td><StatusPill status={b.licenseStatus} />{b.plan && <div className="note">{b.plan}</div>}</td>
                <td>{b.devices}</td>
                <td>{b.licenseId && <Link className="btn" to={`/licences/${b.licenseId}`}>Open</Link>}</td>
              </tr>
            ))}
          </Table>
        ) : <p className="empty">No businesses match.</p>}
      </Query>
    </>
  );
}
