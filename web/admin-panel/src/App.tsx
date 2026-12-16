import { Navigate, Route, Routes } from 'react-router-dom';
import { useAuth } from './auth';
import { Layout } from './components/Layout';
import { Audit } from './pages/Audit';
import { Businesses } from './pages/Businesses';
import { Dashboard } from './pages/Dashboard';
import { LicenceDetail } from './pages/LicenceDetail';
import { Licences } from './pages/Licences';
import { Login } from './pages/Login';
import { Payments } from './pages/Payments';
import { Plans } from './pages/Plans';
import { Support } from './pages/Support';

export function App() {
  const { admin } = useAuth();
  if (!admin) return <Login />;
  return (
    <Routes>
      <Route element={<Layout />}>
        <Route index element={<Dashboard />} />
        <Route path="payments" element={<Payments />} />
        <Route path="businesses" element={<Businesses />} />
        <Route path="licences" element={<Licences />} />
        <Route path="licences/:id" element={<LicenceDetail />} />
        <Route path="support" element={<Support />} />
        <Route path="plans" element={<Plans />} />
        <Route path="audit" element={<Audit />} />
        <Route path="*" element={<Navigate to="/" replace />} />
      </Route>
    </Routes>
  );
}
