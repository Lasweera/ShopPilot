import { useState, type FormEvent } from 'react';
import { useAuth } from '../auth';

export function Login() {
  const { signIn, notice } = useAuth();
  const [email, setEmail] = useState('');
  const [password, setPassword] = useState('');
  const [code, setCode] = useState('');
  const [error, setError] = useState('');
  const [busy, setBusy] = useState(false);

  const submit = async (e: FormEvent) => {
    e.preventDefault();
    setBusy(true);
    setError('');
    try {
      await signIn(email.trim(), password, code.trim());
    } catch (err) {
      setError((err as Error).message);
      setPassword('');
      setCode('');
      setBusy(false);
    }
  };

  return (
    <div className="login">
      <h1>ShopPilot Admin</h1>
      <p className="note">For the ShopPilot operator only.</p>
      <form onSubmit={submit}>
        <label htmlFor="email">Email</label>
        <input id="email" type="email" autoComplete="username" required autoFocus value={email} onChange={(e) => setEmail(e.target.value)} />
        <label htmlFor="password">Password</label>
        <input id="password" type="password" autoComplete="current-password" required value={password} onChange={(e) => setPassword(e.target.value)} />
        <label htmlFor="code">Six-digit code from your authenticator app</label>
        <input id="code" inputMode="numeric" autoComplete="one-time-code" maxLength={6} required value={code} onChange={(e) => setCode(e.target.value)} />
        <p className="error" role="alert">{error || notice}</p>
        <button className="btn primary" type="submit" disabled={busy}>Sign in</button>
      </form>
    </div>
  );
}
