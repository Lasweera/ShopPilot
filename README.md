# ShopPilot

Retail point-of-sale and shop management, in one repository.

| Folder | What it is |
|---|---|
| `mobile/` | The app (Flutter) for Windows and Android. Local encrypted database, works offline, syncs when it can. |
| `backend/` | The server (NestJS, PostgreSQL, Prisma). |
| `web/admin-panel/` | The Super Admin panel: React, TypeScript and Vite. The backend serves the built files at `/admin-panel/`. |
| `docs/` | Release checklist, status log, the specification compared with the app, licensing notes. |

Start with:

- `docs/RELEASE.md`: what must be done before the first customer, and how to build for release.
- `docs/DEVELOPMENT_STATUS.md`: what was built, stage by stage.
- `docs/V4_GAP_CHECK.md`: the product specification compared with the app.
- `docs/LICENSING.md`: licences, payments and the admin panel.

## Run it locally

Server (needs PostgreSQL; copy `backend/.env.example` to `backend/.env` and fill it in):

```
cd backend
npm ci
npx prisma migrate deploy
npm run start
```

Admin panel (build it once; the backend then serves it at `http://localhost:3000/admin-panel/`; create an admin first: `docs/LICENSING.md`):

```
cd web/admin-panel
npm ci
npm run build
```

While working on the panel, `npm run dev` serves it with hot reload at `http://localhost:5173/admin-panel/` and sends API calls to the backend on port 3000.

App:

```
cd mobile
flutter pub get
flutter run -d windows
```

On the Android emulator the server is reached after `adb reverse tcp:3000 tcp:3000`.

## Tests

```
cd backend && npm run test:e2e         # set TEST_DATABASE_URL to a Postgres that can create databases
cd mobile && flutter test --update-goldens
cd web/admin-panel && npm test          # type-check with `npm run typecheck`
```

CI (`.github/workflows/ci.yml`) runs both, plus the package audit and a secret scan.
