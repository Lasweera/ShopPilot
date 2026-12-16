import { useQuery } from '@tanstack/react-query';
import { useEffect, useState } from 'react';
import { Link } from 'react-router-dom';
import { api } from '../api';
import { useAuth } from '../auth';
import { ReasonDialog } from '../components/Dialogs';
import { StatusPill } from '../components/Pill';
import { Query } from '../components/Query';
import { Table } from '../components/Table';
import { day, toCsv } from '../format';
import type { BusinessExportRow, BusinessRow } from '../types';

function download(name: string, type: string, text: string) {
  const a = document.createElement('a');
  a.href = URL.createObjectURL(new Blob([text], { type }));
  a.download = name;
  document.body.append(a);
  a.click();
  a.remove();
  setTimeout(() => URL.revokeObjectURL(a.href), 30_000);
}

function useDebounced(value: string, ms = 300) {
  const [v, setV] = useState(value);
  useEffect(() => { const t = setTimeout(() => setV(value), ms); return () => clearTimeout(t); }, [value, ms]);
  return v;
}

export function Businesses() {
  const { isTop } = useAuth();
  const [search, setSearch] = useState('');
  const [exportError, setExportError] = useState('');
  const [exporting, setExporting] = useState<BusinessRow | null>(null);
  const term = useDebounced(search.trim());
  const q = useQuery({ queryKey: ['businesses', term], queryFn: () => api<BusinessRow[]>('/businesses' + (term ? `?q=${encodeURIComponent(term)}` : '')) });

  const exportCsv = async () => {
    setExportError('');
    try {
      const rows = await api<BusinessExportRow[]>('/export/businesses');
      const csv = toCsv(['business', 'owner', 'email', 'registered', 'licence', 'plan'], rows as unknown as Record<string, unknown>[]);
      download(`businesses-${new Date().toISOString().slice(0, 10)}.csv`, 'text/csv', csv);
    } catch (e) { setExportError((e as Error).message); }
  };

  const exportShop = async (b: BusinessRow, reason: string) => {
    const data = await api<unknown>(`/businesses/${b.id}/export`, { method: 'POST', body: { reason } });
    const slug = b.name.replace(/[^\p{L}\p{M}\p{N}]+/gu, '-').replace(/^-+|-+$/g, '') || 'business';
    download(`${slug}-data-${new Date().toISOString().slice(0, 10)}.json`, 'application/json', JSON.stringify(data, null, 2));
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
              <tr key={b.id ?? i}>
                <td>{b.name}</td>
                <td>{b.owner && <>{b.owner.name}<br /><span className="note">{b.owner.email}</span></>}</td>
                <td>{day(b.createdAt)}</td>
                <td><StatusPill status={b.licenseStatus} />{b.plan && <div className="note">{b.plan}</div>}</td>
                <td>{b.devices}</td>
                <td>
                  <div className="row">
                    {b.licenseId && <Link className="btn" to={`/licences/${b.licenseId}`}>Open</Link>}
                    {isTop && <button className="btn" onClick={() => setExporting(b)}>Export data</button>}
                  </div>
                </td>
              </tr>
            ))}
          </Table>
        ) : <p className="empty">No businesses match.</p>}
      </Query>
      {exporting && (
        <ReasonDialog
          title={`Export the data of ${exporting.name}`}
          text="Downloads everything this shop has stored, including its customers, sales and staff names, as one file that is not encrypted. Passwords are left out."
          action="Download"
          needsCheck="The owner asked for this, or the law requires it."
          onSubmit={(reason) => exportShop(exporting, reason)}
          onClose={() => setExporting(null)}
        />
      )}
    </>
  );
}
