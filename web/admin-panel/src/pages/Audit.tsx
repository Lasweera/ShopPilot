import { useQuery } from '@tanstack/react-query';
import { useEffect, useState } from 'react';
import { api } from '../api';
import { Query } from '../components/Query';
import { Table } from '../components/Table';
import { when, words } from '../format';
import type { AuditRow } from '../types';

export function Audit() {
  const [search, setSearch] = useState('');
  const [term, setTerm] = useState('');
  useEffect(() => { const t = setTimeout(() => setTerm(search.trim()), 300); return () => clearTimeout(t); }, [search]);
  const q = useQuery({ queryKey: ['audit', term], queryFn: () => api<AuditRow[]>('/audit' + (term ? `?q=${encodeURIComponent(term)}` : '')) });
  return (
    <>
      <h1>Audit trail</h1>
      <input type="search" placeholder="Search by action or admin" aria-label="Search" value={search} onChange={(e) => setSearch(e.target.value)} />
      <div style={{ height: 12 }} />
      <Query q={q}>
        {(rows) => rows.length ? (
          <Table head={['When', 'Admin', 'Action', 'Target', 'Detail', 'From']}>
            {rows.map((a, i) => <tr key={i}><td>{when(a.createdAt)}</td><td>{a.adminEmail}</td><td>{words(a.action)}</td><td>{a.target}</td><td>{a.detail}</td><td>{a.ip}</td></tr>)}
          </Table>
        ) : <p className="empty">Nothing found.</p>}
      </Query>
    </>
  );
}
