# ShopPilot

Retail point-of-sale and shop management, in one repository.

| Folder | What it is |
|---|---|
| `mobile/` | The app (Flutter) for Windows and Android. Local encrypted database, works offline, syncs when it can. |
| `backend/` | The server (NestJS, PostgreSQL, Prisma). |
| `web/` | The Super Admin panel (plain HTML, CSS and JavaScript). The backend serves it at `/admin-panel/`. |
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

The admin panel is then at `http://localhost:3000/admin-panel/` (create an admin first: `docs/LICENSING.md`).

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
```

CI (`.github/workflows/ci.yml`) runs both, plus the package audit and a secret scan.
