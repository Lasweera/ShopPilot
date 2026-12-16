import type { UseQueryResult } from '@tanstack/react-query';
import type { ReactNode } from 'react';

/** Loading, failed and loaded in one place, so every page handles all three. */
export function Query<T>({ q, children }: { q: UseQueryResult<T>; children: (data: T) => ReactNode }) {
  if (q.isPending) return <p className="note" role="status">Loading…</p>;
  if (q.isError) {
    return (
      <div>
        <p className="error" role="alert">{q.error.message}</p>
        <button className="btn" onClick={() => q.refetch()}>Try again</button>
      </div>
    );
  }
  return <>{children(q.data)}</>;
}
