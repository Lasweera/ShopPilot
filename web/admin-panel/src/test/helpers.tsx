import { QueryClient, QueryClientProvider } from '@tanstack/react-query';
import { render } from '@testing-library/react';
import type { ReactElement } from 'react';
import { MemoryRouter } from 'react-router-dom';
import { AuthProvider } from '../auth';

export function renderApp(ui: ReactElement, route = '/') {
  const client = new QueryClient({ defaultOptions: { queries: { retry: false } } });
  return render(
    <QueryClientProvider client={client}>
      <AuthProvider>
        <MemoryRouter initialEntries={[route]}>{ui}</MemoryRouter>
      </AuthProvider>
    </QueryClientProvider>,
  );
}

/** Replaces fetch with a fake that answers by URL (and records every call). */
export function fakeApi(routes: Record<string, unknown | ((init?: RequestInit) => unknown)>, status = 200) {
  const calls: { url: string; init?: RequestInit }[] = [];
  globalThis.fetch = vi.fn(async (url: RequestInfo | URL, init?: RequestInit) => {
    const path = String(url).replace('/api/v1/admin', '');
    calls.push({ url: path, init });
    const hit = routes[path] ?? routes[path.split('?')[0]];
    if (hit === undefined) return new Response(JSON.stringify({ message: `no route ${path}` }), { status: 404 });
    const body = typeof hit === 'function' ? (hit as (i?: RequestInit) => unknown)(init) : hit;
    return new Response(JSON.stringify(body), { status });
  }) as typeof fetch;
  return calls;
}
