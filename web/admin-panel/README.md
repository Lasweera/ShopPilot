# ShopPilot Admin panel

The operator's web panel: payments, licences, businesses, support requests, plans and the audit trail.

**Stack:** React 19, TypeScript (strict), Vite, React Router, TanStack Query, Vitest and Testing Library. No UI library.

```
npm ci
npm run dev        # http://localhost:5173/admin-panel/ , API calls go to the backend on port 3000
npm run build      # type-check, then build into dist/ (the backend serves this folder)
npm test
```

## How it is organised

```
src/
  api.ts          one fetch wrapper: bearer token, JSON errors, sign-out on 401
  auth.tsx        sign-in state, role checks (super admin / support / finance)
  types.ts        the shapes the admin API returns
  components/     Modal (native dialog), Reason / Confirm / Form dialogs, Table, Pill, Query (loading/error/loaded)
  pages/          one file per screen
  test/           Vitest helpers (fake fetch)
```

## Decisions

- **Hash routes** (`/admin-panel/#/payments`): the NestJS server only has to serve static files, with no fallback rules.
- **Safety gates live in the dialogs**: approving a payment needs the "I have seen the money" tick, and suspend, revoke, reject and deactivate need a written reason that is stored in the audit trail. The server enforces them too.
- **Token** is kept in memory and `sessionStorage`, so closing the tab signs out.
- **Roles** only decide what the menu and buttons show; the server checks every request.
