const BASE = '/api/v1/admin';

export class ApiError extends Error {
  constructor(message: string, public status: number) {
    super(message);
  }
}

let token: string | null = null;
let onUnauthorized: () => void = () => {};
export const setToken = (t: string | null) => { token = t; };
export const setUnauthorizedHandler = (fn: () => void) => { onUnauthorized = fn; };

interface Options { method?: 'GET' | 'POST' | 'PUT'; body?: unknown }

export async function api<T>(path: string, { method = 'GET', body }: Options = {}): Promise<T> {
  const res = await fetch(BASE + path, {
    method,
    headers: { 'content-type': 'application/json', ...(token ? { authorization: `Bearer ${token}` } : {}) },
    body: body === undefined ? undefined : JSON.stringify(body),
  });
  let data: { message?: string | string[] } | null = null;
  try { data = await res.json(); } catch { /* no body */ }
  if (res.status === 401 && token && path !== '/login') {
    onUnauthorized();
    throw new ApiError('Your session ended. Sign in again.', 401);
  }
  if (!res.ok) {
    const m = Array.isArray(data?.message) ? data.message.join(', ') : data?.message;
    throw new ApiError(m || `Something went wrong (${res.status})`, res.status);
  }
  return data as T;
}
