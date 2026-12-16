import { createContext, useCallback, useContext, useEffect, useMemo, useState, type ReactNode } from 'react';
import { useQueryClient } from '@tanstack/react-query';
import { api, setToken, setUnauthorizedHandler } from './api';
import type { Admin, AdminRole, LoginResult } from './types';

const KEY = 'sp-admin-session';

function load(): { token: string; admin: Admin } | null {
  try { return JSON.parse(sessionStorage.getItem(KEY) || 'null'); } catch { return null; }
}
function save(v: { token: string; admin: Admin } | null) {
  try { if (v) sessionStorage.setItem(KEY, JSON.stringify(v)); else sessionStorage.removeItem(KEY); } catch { /* private window */ }
}

interface AuthValue {
  admin: Admin | null;
  notice: string;
  signIn(email: string, password: string, code: string): Promise<void>;
  signOut(message?: string): void;
  /** Super admins can do everything; others only what their role lists. */
  can(...roles: AdminRole[]): boolean;
  isTop: boolean;
}

const Ctx = createContext<AuthValue | null>(null);

export function AuthProvider({ children }: { children: ReactNode }) {
  const qc = useQueryClient();
  const [session, setSession] = useState(() => {
    const s = load();
    if (s) setToken(s.token);
    return s;
  });
  const [notice, setNotice] = useState('');

  const signOut = useCallback((message?: string) => {
    setToken(null);
    save(null);
    setSession(null);
    setNotice(message ?? '');
    qc.clear();
  }, [qc]);

  useEffect(() => setUnauthorizedHandler(() => signOut('Your session ended. Sign in again.')), [signOut]);

  const signIn = useCallback(async (email: string, password: string, code: string) => {
    const r = await api<LoginResult>('/login', { method: 'POST', body: { email, password, code } });
    setToken(r.token);
    save(r);
    setNotice('');
    setSession(r);
  }, []);

  const value = useMemo<AuthValue>(() => {
    const role = session?.admin.role;
    const isTop = role === 'SUPER_ADMIN';
    return { admin: session?.admin ?? null, notice, signIn, signOut, isTop, can: (...roles) => isTop || (!!role && roles.includes(role)) };
  }, [session, notice, signIn, signOut]);

  return <Ctx.Provider value={value}>{children}</Ctx.Provider>;
}

export function useAuth() {
  const v = useContext(Ctx);
  if (!v) throw new Error('useAuth must be used inside AuthProvider');
  return v;
}
