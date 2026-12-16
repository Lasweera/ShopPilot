import { NavLink, Outlet } from 'react-router-dom';
import { useAuth } from '../auth';
import type { AdminRole } from '../types';
import { words } from '../format';

const NAV: [string, string, AdminRole[]][] = [
  ['/', 'Dashboard', []],
  ['/payments', 'Payments', ['FINANCE']],
  ['/businesses', 'Businesses', ['SUPPORT', 'FINANCE']],
  ['/licences', 'Licences', ['SUPPORT', 'FINANCE']],
  ['/support', 'Support', ['SUPPORT']],
  ['/plans', 'Plans', []],
  ['/audit', 'Audit trail', ['FINANCE']],
];

export function Layout() {
  const { admin, can, signOut } = useAuth();
  return (
    <div className="shell">
      <nav aria-label="Main">
        <div className="brand">ShopPilot Admin</div>
        {NAV.filter(([, , roles]) => can(...roles)).map(([to, label]) => (
          <NavLink key={to} to={to} end={to === '/'}>{label}</NavLink>
        ))}
        <div className="who">
          {admin?.name}<br />{admin && words(admin.role)}<br />
          <button className="btn" style={{ marginTop: 8 }} onClick={() => signOut()}>Sign out</button>
        </div>
      </nav>
      <main id="main" tabIndex={-1}><Outlet /></main>
    </div>
  );
}
