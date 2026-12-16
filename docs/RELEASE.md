# ShopPilot release checklist

Written 2026-12-16. Paths are from the repository root: `backend/` (server), `mobile/` (app), `web/` (admin panel), `docs/`. Everything marked **Done** was checked on this machine. Everything marked **You** needs a decision, an account or a physical thing only you can supply.

## 1. What is ready

| Area | State |
|---|---|
| Server tests | **Done.** 22 end-to-end suites (sign-in security, cross-business attack test, licensing, offline, bundles, shifts, and more), each on its own throwaway database. Run: `npm run test:e2e` in `backend` (set `TEST_DATABASE_URL` to a Postgres user that can create databases). |
| App tests | **Done.** 135 tests in `mobile/test`. Run: `flutter test --update-goldens`. |
| CI | **Done (files only).** `.github/workflows/ci.yml` runs the tests, `npm audit`, and a secret scan on every push. They run only once the code is in GitHub. |
| Production safety check | **Done.** With `NODE_ENV=production` the server refuses to start without a real `JWT_SECRET`, a different `ADMIN_JWT_SECRET`, `LICENSE_PRIVATE_KEY`, and (when licences are enforced) the bank details. It warns about missing email and licence enforcement. |
| Server address and licence key | **Done.** No source editing: they are build settings (section 3). The build script refuses development values. |
| Secret scan | **Done.** No keys, tokens or private keys found in the project files; `.env` is not tracked by git. |
| Dependency scan | **Partly.** See section 4. |

## 2. Server set-up (You)

1. **Host**: any host that runs Node 24 and PostgreSQL 16, behind HTTPS. Set `TRUST_PROXY` if more than one proxy sits in front.
2. **Environment** (see `backend/.env.example`): `NODE_ENV=production`, `DATABASE_URL`, `JWT_SECRET`, `ADMIN_JWT_SECRET`, `LICENSE_PRIVATE_KEY`, `LICENSE_ENFORCEMENT=on`, `BANK_*`, `SMTP_*`, `CORS_ORIGINS` (only if you run a web app).
   Make a secret: `node -e "console.log(require('crypto').randomBytes(48).toString('base64url'))"`
3. **Licence signing key**: `node scripts/admin.js make-keys`. Keep it somewhere safe and backed up. If it is lost, every issued licence key becomes unverifiable. The development key in your local `.env` must never be used in production.
4. **Database**: `npx prisma migrate deploy` (also in `npm run start:render`). Back the database up on a schedule and test a restore.
5. **First admin and plans**: `node scripts/admin.js create-admin ...` and `create-plan ...` (see `docs/LICENSING.md`). Build the panel first (`npm ci && npm run build` in `web/admin-panel`) and deploy its `dist/` folder next to the server. The panel is at `/admin-panel/`; put it behind the same HTTPS, and consider restricting it by IP at the host.
6. **Email**: needed for address checks, password resets and payment emails. Without it new owners cannot verify their address (sensitive actions are then not blocked, by design, but resets do not work).

## 3. Building the apps (You run it; the scripts guard it)

**Android signing** (once): make a keystore and keep it, plus its passwords, safe and backed up. If it is lost you can never update the app in the store.

```powershell
keytool -genkey -v -keystore $HOME\shoppilot-upload.jks -keyalg RSA -keysize 2048 -validity 10000 -alias shoppilot
```

Then create `mobile\android\key.properties` (it is ignored by git):

```
storeFile=C:\\Users\\<you>\\shoppilot-upload.jks
storePassword=...
keyAlias=shoppilot
keyPassword=...
```

**Build** (from `mobile`):

```powershell
.\tools\build-release.ps1 -ApiBaseUrl https://your-server/api/v1 -LicensePublicKey <publicKey from GET /api/v1/license/status>
```

It refuses http addresses, localhost, the development licence key and an unsigned Android build, runs analyse and the tests, then builds the APK, the Play Store bundle and the Windows app.

**Still on you**
- **App id**: Android uses `com.example.shoppilot`. Choose your real id (for example `lk.yourcompany.shoppilot`) *before* the first store upload; it cannot change afterwards. It is in `android/app/build.gradle.kts` (`namespace` and `applicationId`).
- **Version**: `version: 0.3.0` in `pubspec.yaml`. Raise the `+N` number for every store upload.
- **Icon and name**: replace the default launcher icons and `windows/runner/resources/app_icon.ico` with ShopPilot's.
- **Windows**: the app runs from the Release folder or an installer you make (for example with Inno Setup or MSIX). Code-signing certificate is optional but stops Windows SmartScreen warnings.
- **Database file** is `shoppilot.db`. A database from before the rename is copied over on first start (`desktop_database.dart`).

## 4. Dependency findings still open

NestJS was upgraded to 12 (with `@nestjs/config`, `jwt`, `passport`, `mapped-types`, `throttler` 6.8 and `nodemailer` 10) on 2026-12-16; all 14 server suites pass on it and rate limiting still works. `npm audit` went from 26 findings, to 14, to **4**:

| Package | Why it remains | Practical risk here |
|---|---|---|
| `tar` (critical), `@mapbox/node-pre-gyp` (high), `rimraf`, `glob` (moderate) | Only pulled in by `bcrypt`, at install time, to download its native file | Not loaded when the server runs. Removing it needs `bcrypt` replaced (for example by the pure-JavaScript `bcryptjs`, which only checks old password hashes) |

CI fails on high or critical findings, so it will flag these four until `bcrypt` is replaced. That swap is a small change and was not done yet because it goes beyond the NestJS upgrade you approved.

## 5. Before the first customer (You)

- **Real-device test** with your actual receipt printer(s), barcode scanner and cash drawer, on the Windows and Android devices shops will use. Record which models work; publish only those.
- **Android real device**: install the signed APK, log in, sell offline, reconnect, and watch it sync. Do the same on Windows.
- **Restore drill**: download an encrypted backup, restore it into an empty business, and check the numbers.
- **Licence drill end to end** with a real bank transfer for the smallest amount you will accept: order, payment details, approve in the panel, key arrives, app unlocks, suspend and reactivate.
- **Legal and policy** (V4 asks for professional review): terms of service, privacy notice, the perpetual licence agreement and support policy, tax wording on receipts for Sri Lanka, refund rules for licences.
- **Pricing and limits**: set the real plans (price, devices, users, branches) *before* selling. Do not change them for existing buyers afterwards.
- **Penetration test** by someone independent (V4 requires this before broad launch). The automated cross-business test is a start, not a replacement.
- **Monitoring**: uptime check on `/api/v1/health`, error alerts, and a database backup alert. Decide who is contacted and how.
- **Sinhala and Tamil text**: have a native reader go through the screens; the translations were written by the assistant and are unchecked.
- **Support route**: an email address or phone shown to customers, and someone answering it.

## 6. Known gaps (not blockers, from V4_GAP_CHECK.md)

Status last tidied 2026-12-16. Everything in the V4 launch scope is built; what is left is the owner items in section 5, plus the points below.


Supplier accounts, supplier payments, branch transfers, staff and settings changes need a connection by design. The Figma file has not yet been updated for the Sync status screen (see DEVELOPMENT_STATUS.md, Stage 32).

## 7. The browser version

Build it from `mobile`:

```powershell
flutter build web --release --no-web-resources-cdn --dart-define=API_BASE_URL=https://your-server/api/v1
```

Upload the contents of `mobile\build\web` to any static host with HTTPS (sign-in storage needs a secure page), serve `.wasm` as `application/wasm`, and add the site's address to `CORS_ORIGINS` on the server.

What is different from the Windows and Android apps:

- **The local database is not encrypted.** Cached products, customers and unsent sales are readable by anyone who can use that browser profile. Do not recommend it for shared computers.
- **Clearing the browser's site data deletes unsent sales.** Private windows lose them when closed.
- **Use one tab.** Two tabs share one local database and have not been made safe together.
- **Selling offline works while the app is loaded.** Opening or reloading the page needs the web host to be reachable.
- **No receipt printer, cash drawer, camera barcode scanning or voice input.** USB barcode scanners type like a keyboard and are unaffected.
- Sinhala and Tamil letters are drawn with a font the browser fetches from Google the first time they appear.
