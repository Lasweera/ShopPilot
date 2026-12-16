# ShopPilot: build status against the product specification

Spec: `Downloads/retail_pos_product_feature_specification.docx`. Updated as work proceeds. Nothing is deployed.

## Stages (in order)
1. **Catalogue and tax**: PRD-01..07, 09, 10; POS-06; SYS-02 (currency, rounding, tax); INV-05, INV-13; invoice numbering; cost snapshot per sale line; audit log table.
2. **Purchasing and stock**: PUR-01..08; INV-09, INV-10; FIN-04; NEW-07.
3. **Customers, staff, control**: CUS-05..07; EMP-03, 06, 07; NEW-09; POS-11 exchanges; POS-12 search; POS-14.
4. **Money and reports**: FIN-02, 03, 05, 06; REP-01..10; PRD-05 export.
5. **Devices and system**: branches (SYS-03, INV-11, NEW-17); PRD-08; INT-01, INT-04; SYS-04, SYS-05.
6. **Insights**: NEW-01..06, 08, 10..16, 18.

## Progress
- **Stage 1 done** (backend test `s1.js`, app tests): PRD-01..07, 09, 10, POS-06, SYS-02 currency/rounding/tax, INV-05, INV-13, invoice numbers, cost snapshot, audit log + screen. Migration `20261213040000_catalogue_and_tax`.
  - Left for later stages: serial entry on the purchase screen (stage 2), CSV export of reports (stage 4).

## Needs something from the owner (built as far as possible)
- INT-02 payment terminals: a payment provider and merchant account.
- INT-03 SMS: a messaging provider account (email and share sheet work without).
- NEW-01/04/11 AI features: an Anthropic API key on the server.
- INT-01 printers: real hardware to verify.
- SYS-02 languages: translated text for any language other than English.
- SYS-04 restore: database backups at the hosting provider.

## Done before this plan
Checkout (cart, discounts, split payment, hold, custom items), returns, stock adjust/count/ledger, customers with credit, shifts, expenses, offline sync.

## Backend code backup taken before stage 1
Session scratchpad `before-full`. The project is not a git repository.

**Stage 2 done** (purchase orders, receiving with damaged goods, supplier invoices/payments/balances/returns, cost history and comparison, cost-rise alert, stock value). Migration `20261213050000_purchasing` counts earlier purchases as paid. FIN-04 combined receivables/payables view moves to stage 4.

**Stage 3 done** (customer groups and pricing, loyalty points, emailed receipts with consent, price override, manager approval requests incl. remote, exchanges, sales search, shift on each sale). Voids: there is no separate void; cancelling a completed sale is a full refund, under the refund permission. Approval notices are polled every 20s while the app is open (no push notifications). Migration `20261213060000_customers_approvals`. Device on each sale moves to stage 5; copy of customer statement to stage 4.

**Stage 4 done** (16 reports with CSV and PDF export, gross profit/tax/cash from recorded costs, receivables and payables, expense receipt photos, profit on dashboard). Also fixed a stage 1 bug: Dashboard and Reports failed to load when anything was low on stock. Migration `20261213070000_expense_attachments`. PDFs use a Latin-only built-in font; other scripts print as '?'.

**Stage 5 done** (branches with their own stock, transfers with send/count-in/cancel and suggested moves, device list with block and branch assignment, barcode label sheets, ESC/POS network printer and cash drawer, full data download, read-only API keys). Suspending a staff member now takes effect at once. Migration `20261213080000_branches_devices_api`.
Left out: Bluetooth/USB printers (need a plugin), payment terminals (INT-02) and SMS (INT-03) need a provider account, app translation (SYS-02) needs translators, restore-from-backup is done with the database host's backups.

**Stage 6 done** (Assistant page: questions in everyday words, daily briefing, reorder suggestions, slow/dead stock, expiry risk, unusual activity, health explanation, end-of-day checklist; scan-to-count and "what changed it" on stock counts; invoice and receipt reading from a photo; customer receipt links with warranty dates; setup checklist on the dashboard). Migration `20261213090000_insights_receipts`.

Needs the owner:
- `ANTHROPIC_API_KEY` on the server turns on photo reading and open questions (`ANTHROPIC_MODEL` optional, default `claude-opus-5-5`). Photos of invoices/receipts and sales totals are then sent to Anthropic. The common questions work without it. Tested against a stand-in server only, never the real service.
- Voice search (NEW-14) is not built: it needs a speech plugin. The keyboard's microphone key works in any search box.
- PDF invoices are accepted by the server; the app only picks photos.

**Before using the new app:** deploy the backend and run `npx prisma migrate deploy`. The new app does not work fully against the old server.


Stage 8: all server test files and 60 app checks pass; release APK built (`mobile/build/app/outputs/flutter-apk/app-release.apk`, signed with the debug key, so it needs a real key before Play Store). Not tried on a real device or printer. `mobile/test/widget_test.dart` is the old Flutter template and does not compile.

**Stage 9 (gaps found on re-reading the specification) done.** Stock staff role (counts, adjusts, receives, transfers; no selling, money or customers); device name in the activity log; own units, selling in parts, and receiving by the box; receipt header line, logo/cashier switches, logo on the receipt printer; PDF invoices; delivery trip cost in transfer suggestions. Migration `20261213100000_stock_role_units_receipts`. Server tests s1-s7 and e2e1-4 pass; 65 app checks pass.

Not tried on a device: the Android PDF chooser (`MainActivity.kt`) and logo printing. Own units and box buying are not part of CSV import/export. Cost per piece from a box price is rounded to 2 decimals, so a total can differ slightly from the invoice.

Still needs the owner: voice search (speech plugin), Bluetooth/USB printers (model), card terminals and SMS (provider accounts), translations, AI key, release signing key, deployment.

**Receipt printing:** besides network printers, the app now prints over Bluetooth and USB on Android (`Printers.kt`) and to installed printers on Windows (`lib/core/windows_printer.dart`). Choose under Settings, Printer and data. Not yet tried with a physical printer.


**Stage 10: voice, languages, restore.** These replace the "still needs" notes above about voice search, translations and restore.

- **Voice (NEW-14), Android only.** The microphone in the top bar uses the phone's own speech recogniser. It opens a screen by name, finds products (adding one to the sale needs a yes), and for owners and managers passes a question to the Assistant. Command words in Sinhala and Tamil are limited to "open/show", "find" and "add". Not tried on a device.
- **Languages (SYS-02).** English, Sinhala and Tamil, chosen per device under Settings. Text is wrapped in `tr()` (`lib/core/i18n.dart`); translations are in `i18n_si.dart` and `i18n_ta.dart`, keyed by the English. New text shows in English until it is added to both. The translations were written by the AI and need checking by a native speaker. Still English: printed and PDF receipts and report PDFs (Latin letters only), date pickers and other built-in Flutter text, and messages sent by the server.
- **Restore (SYS-04).** Settings, Printer and data, "Restore from a copy" puts a downloaded export into an empty shop (`POST /business/restore`, owner only). Staff get new passwords, shown once. API keys, devices and pending approvals are not restored. Needs the backend deployed; there is no new migration for it.
- **Database backups.** The download is per shop and manual. Also turn on automatic backups at the database host, or run `pg_dump "$DATABASE_URL" -Fc -f shoppilot.dump` on a schedule and keep copies elsewhere; test one with `pg_restore` into a spare database.

All server test files pass; 75 app checks pass; release APK built.

## Stage 11: Windows desktop

- Database: Windows and Linux use `sqflite_common_ffi` with the SQLite built into Windows (`winsqlite3`, set under `hooks:` in pubspec.yaml). Data is kept in `%APPDATA%\ShopPilot`. Setup is in `lib/core/offline/desktop_database.dart`.
- Build: `flutter build windows --release`. Needs Visual Studio Build Tools with the MSVC compiler and the C++ ATL of the same version (not the Preview ATL).
- Checked: clean build, log-in screen opens, secure storage write/read/delete, database write/read. Desktop-size screenshots come from widget tests.
- Still to check: everything after log-in on a real window, keyboard and mouse use, window sizes, printing. Still to do: installer (include the Visual C++ runtime), app name and company in `windows/runner/Runner.rc`. Voice and camera scanning are phone-only.

## Stage 12: Remember me and Figma screens

- Log-in has a "Remember me" tick (on by default). Unticked, the login is dropped the next time the app starts; unsynced sales are kept. Passwords are never stored for it.
- Settings: only Change password sits under Security now.
- Figma (file 2TOSayhTRcPO2hkshNGrGC): Settings, Log in and More brought up to date; screens 23-43 added. These are drawings made from the app's screens, not exports. Sinhala text is shown in English there because Figma has no Sinhala font.
- `lib/core/api/api_config.dart` points at http://localhost:3000; restore the live address before release.

## Stage 13: v2 development, first batch (2026-12-14)

- v2 quick wins: darker status colours, below-cost warning and margin, blind stock count, full bulk price preview, last backup and last sync times, repeat a purchase order.
- Customer and supplier import (paste from a spreadsheet, managers only).
- Customer credit limit and days to pay; supplier days to pay; overdue amounts. A cashier going over a limit needs manager approval; managers and owners are warned only.
- Database migration `20261214000000_credit_terms`: run `npx prisma migrate deploy` when deploying, then restart the server.
- Gap list and remaining order: `V2_GAP_CHECK.md`.

## Stage 14: v2 cash close and store credit (2026-12-14)

- Closing a shift can count card, bank transfer and other totals; a manager marks closed shifts as checked (not their own, unless owner).
- Store credit: a return can go to the customer's account beyond what was owed. A negative balance is their credit, spent through "On account" without needing approval.
- Database migration `20261214010000_shift_tenders`.

## Stage 15: v2 special orders and deposits (2026-12-14)

- New "Special orders" screen: take an order with a deposit, move it through Taken / On order / Ready, collect the balance (which records the sale and deducts stock), or cancel and give the deposit back.
- Deposits count in the cash shift. Inventory shows how many are reserved (information only).
- Not covered: serial-numbered products, paying the balance on account, linking to purchase orders, automatic customer messages (there is a copy button).
- Database migration `20261214020000_special_orders`.

## Stage 16: V4 foundation (2026-12-15)

- The product is now ShopPilot on screens and windows. New colours from V4.
- Simple and Advanced modes (Settings, owner or admin). New businesses start in Simple.
- The AI helpers (invoice and receipt reading, the assistant) are off by default and need Advanced mode and a switch; the server refuses them while off.
- Database migration `20261215000000_modes`.
- Next from `V4_GAP_CHECK.md`: licensing and payments, then the Super Admin panel.

## Stage 17: V4 licensing core (2026-12-15)

- Server: licence plans, orders, bank-transfer payment submissions, admin approval, signed Ed25519 licence keys, device limits, admin accounts with Argon2id and authenticator codes, admin audit. Operator set-up: `docs/LICENSING.md`.
- App: Licence screen (Settings, owner), purchase and payment flow, manual key entry, and a lock screen when the server requires a licence. Keys are checked offline with a built-in Ed25519 check (tested against RFC 8032 vectors).
- `LICENSE_ENFORCEMENT` is off by default in development.
- A development signing key was added to `backend/.env`. Make a new production key and put its public half in the app before release.
- Database migration `20261215010000_licensing`.

## Stage 18: Super Admin web panel (2026-12-15)

- `web/admin-panel/` (rebuilt in Stage 31 as React, TypeScript and Vite; it began as plain HTML, CSS and JavaScript) served at `/admin-panel/`. Separate sign-in, role-aware screens, reasons required for serious actions, approval needs a "seen the money in the bank" tick.
- Tried in a browser against a throwaway database: sign-in, approve, reject, suspend, audit trail.
- Not done: support requests, invoices for approved payments, approval emails.

## Stage 19: plan limits and payment emails (2026-12-15)

- Users and branches are limited by the plan once licences are enforced (`PLAN_LIMIT`).
- Owner emailed when a payment is approved (with a payment receipt) or rejected (with the reason). Tested against a pretend mail server.
- No database change.

## Stage 20: V4 security (2026-12-15)

- Argon2id passwords (old ones upgrade on sign-in). Access tokens last 15 minutes (`JWT_ACCESS_EXPIRES_IN`); the app renews them with a rotating refresh token. Sessions can be listed and ended; ending one works at once.
- Email check and password reset by six-digit code. Sensitive actions (buy a licence, add staff, backup, restore) need a checked email when the server can send email. Existing accounts count as checked.
- Account lock-out after repeated wrong passwords.
- New automated tests: sign-in security, and a cross-business attack test over about 60 routes and lists.
- Database migration `20261215020000_security`.
- Old signed-in apps lose their session after at most a day and must sign in again once.

## Stage 21: V4 offline and recovery, first part (2026-12-15)

- Stock changes, stock counts and expenses can be made with no connection. They are kept on the device, shown at once, and sent in order (`API_CALL` outbox entries; each carries a `clientRef`).
- Oversell policy (`oversellPolicy`): an offline sale that arrives when stock ran short is accepted (batch `OVERSOLD` goes negative, audit `OVERSOLD`) or refused. Inventory shows "Oversold: count it".
- Backups are locked with a passphrase (scrypt + AES-256-GCM) on download and opened on restore.
- Database migration `20261215030000_oversell_policy`.
- Not done: encrypted on-device database (needs a package such as SQLCipher), offline returns, shifts, cash movements, customer payments.

## Stage 22: encrypted local database (2026-12-15)

- The on-device database is now SQLite3MultipleCiphers on Windows and Android (`sqflite_common_ffi` on both). `pubspec.yaml` hook `source: sqlite3mc`; the build downloads `sqlite3mc.dll` (Windows) and `libsqlite3mc*.so` (Android) from the sqlite3.dart GitHub releases, hash-checked. Android APK grew by about 6 MB.
- The key is random, kept in secure storage (`local_db_key`). A database from an earlier version is encrypted in place at first start. If the key is ever lost, the old file is kept aside (`shoppilot.db.unreadable-...`) and a fresh database starts; data returns from the server, but anything still waiting to sync in the old file would not.
- Tested: new database unreadable on disk, old plain database migrated with its queue intact, wrong key keeps the old file; the real Windows app creates an encrypted file.
- Not tested: Android at runtime. Try it on the emulator before relying on it.

Android check (2026-12-16): the owner opened the encrypted-database build on the Android emulator and logged in without problems. Reminder: after an emulator restart run `adb reverse tcp:3000 tcp:3000`.

## Stage 23: V4 daily helpers (2026-12-16)

- The old "Assistant" page is now "Shop helpers" and is always available to managers (it holds the briefing, reorder, slow stock, expiry, unusual activity, close the day, and the new items). It does not need the AI switch; only the optional AI answers do.
- New: Start of day (device checks, shop checks, owner's own checklist lines ticked per day), Product Information Card and look-up (long-press a product on the till, or Products menu), Usual items on an empty till, and a required reason when a closed drawer is over or short.
- Database migration `20261216000000_helpers`.
- A product from another business now answers "not found" (was "forbidden").

## Stage 24: offline returns (2026-12-16)

- While online the app saves the last month's sales (up to 60) with what can still be returned (`GET /returns/recent`). Offline, Transactions shows them and a return can be taken against any of them; it is queued (`API_CALL` /returns with a `clientRef`), the saved copy is updated so the same goods can't come back twice, and the stock list shows the goods back.
- A cashier who needs approval for refunds (`cashierCanRefund` off) must still be online. Managers and owners can take returns offline.
- The server checks each return again when it arrives; a refusal waits on the Sync screen.
- Sales made offline and not yet sent cannot be returned until they are sent. No database change.

## Stage 25: bundles and size grid (2026-12-16)

- Bundles (kits): an item with `isBundle` and parts (`BundleComponent`). It has no stock of its own: its stock shows as what the scarcest part allows; selling it (online or offline) takes the parts out of stock and costs what they cost; a return with "put back in stock" restocks the parts. No nesting, no serial-numbered parts, nothing can be bought or counted into a bundle. Parts are included in backups.
- Size and colour grid: `POST /items/:id/variants` makes every size x colour variant (name, code like SHIRT-M-RED, price copied, optional opening stock); repeats add only what is new. In the app: product menu, "Add sizes and colours".
- Database migration `20261216010000_bundles`.
- The bundle switch shows in Advanced mode.

## Stage 26: offline shifts (2026-12-16)

- A shift can be opened, have cash put in or taken out, and be closed with no connection. The app keeps the last shift figures the server gave (`shift_snapshot`, refreshed after anything that moves cash) and adds what is waiting to be sent: offline sales (cash less change, card and bank totals), cash moves, drawer expenses, refunds.
- Opening and closing carry a `clientRef` (`Shift.openRef`, `Shift.closeRef`) so sending them twice does nothing the second time.
- The server works the shift out again at close. A difference between this device's figure and the server's shows as a difference to explain (a reason is required), never as a wrong ledger. Times are the server's when each item arrives, in order.
- Closing is still held back while sales are waiting to send and there IS a connection (the server's figure would miss them); with no connection the device's own figure is used.
- Database migration `20261216020000_shift_refs`.
- Not done: customer payments and new customers offline (the customer list is not saved on the device).

## Stage 27: release preparation (2026-12-16)

- Server tests moved into the project (`backend/test/e2e`, run with `npm run test:e2e`, Postgres via `TEST_DATABASE_URL`); app tests moved into `mobile/test` with machine-independent font loading. CI workflows added for both.
- `npm audit fix` applied (approved): 26 findings down to 14, all needing major upgrades (see RELEASE.md section 4).
- Production start-up check (`src/config/production.ts`), trust-proxy and CORS allow-list settings, a complete `.env.example`, package renamed `shoppilot-backend`.
- The server address and licence public key are now `--dart-define` build settings (`API_BASE_URL`, `LICENSE_PUBLIC_KEY`); Android release signing reads `android/key.properties`; `tools/build-release.ps1` refuses development values.
- `RELEASE.md` at the project root lists everything only the owner can do.

## Stage 28: NestJS 12 (2026-12-16)

- Upgraded @nestjs/common, core, platform-express, config, jwt, passport, mapped-types to 12, throttler to 6.8, nodemailer to 10. One code change (`getOrThrow` for the JWT secret). All 14 e2e suites pass; rate limiting checked on a running server.
- npm audit: 4 findings left, all via bcrypt's install tooling (see RELEASE.md section 4). Backup of the old package.json and lock file is in the session scratchpad only.

## Stage 29: remaining V4 features, batch (2026-12-17)

- bcrypt replaced by bcryptjs (npm audit: 0 findings).
- Clock drift (X-Device-Time / X-Server-Time, Device.clockSkewSec, audit CLOCK_DRIFT), return disposition (DAMAGED / SUPPLIER_RETURN), negative-stock policy (`allowNegativeStock`).
- XLSX export for reports (own zip writer, no package).
- Offline customers: `Customer.clientRef`, CREATE_CUSTOMER outbox, offline customer payments, customer screen works from the saved list.
- Admin panel: support requests, refund records, businesses CSV export (logged). Shop side: "Contact ShopPilot".
- Optional two-step sign-in for any user (`mfaSecret`, `mfaEnabledAt`; `code` on login).
- Accountant role (read-only), shop category / timezone / language, sample products, Shelf gap finder.
- Migrations 20261217000000_policies, 20261217010000_customer_ref, 20261217020000_support_mfa, 20261217030000_roles_setup.
- 18 server suites and 119 app tests pass. The admin panel support, refund and export pages were then clicked through in a browser (2026-12-17) and worked.

## Stage 30: the last optional features (2026-12-18)

- Offline: customer history kept for offline reading; a customer made offline can be edited before it is sent.
- Shop category suggests turning on Advanced mode and presets new electronics products (serials, 12-month warranty).
- Alternate selling units (`ItemUnit`, `OrderItem.unitName/unitFactor`): a box takes its units out of stock, costs what they cost, returns put the units back. Cart lines are per product and unit; works offline.
- Owner-made roles (`StaffRole`, `User.staffRoleId`): name, base access, and cashier limits (discount, refund, credit, one-off item, price). Takes effect at once.
- Oversell policy "reserve per till" (`RESERVE_DEVICE`): each till may sell only stock / active tills while offline.
- Storage places (`StorageLocation`, `Inventory.locationId`): label where each batch is kept.
- Migrations 20261218000000_item_units, 20261218010000_staff_roles, 20261218020000_locations.
- 21 server suites and 128 app tests pass; npm audit 0.

## Stage 31: admin panel rebuilt in React + TypeScript + Vite (2026-12-16)

- `web/admin-panel` is now a Vite project: React 19, TypeScript (strict), React Router (hash routes, so no server fallback is needed), TanStack Query for server data, native `<dialog>` for dialogs. No UI library; the earlier look is kept in `src/styles.css`.
- Same pages and rules as before: sign-in with authenticator code, dashboard, payments (approve needs the bank check ticked, reject needs a reason, slip viewer, repeated bank reference warning), businesses with search and CSV export, licences (key, suspend, reactivate, revoke, devices, refunds, history), support requests, plans, audit trail. Pages follow the admin role (super admin, support, finance).
- The sign-in token lives only in memory and `sessionStorage`; text is rendered by React, never as HTML.
- 8 tests (Vitest and Testing Library): sign-in, role-based menu, approval gate, reason gate, licence actions by role, formatting. Checked in a browser against a demo server: sign-in, dashboard, payments, businesses, licence page, over-refund refusal, refund, audit trail, plans, support.
- Backend now serves `web/admin-panel/dist` (run `npm run build` there); `ADMIN_PANEL_DIR` overrides the folder.

## Stage 32: sync problems screen (2026-12-16)

- Sync status now separates "Needs your attention" (changes the server refused) from "Waiting to send". Each entry opens a details sheet: when it was made on the device, what it holds (a sale shows items, total, customer), why it was refused in plain words, what to do, and Try again / Discard. "Try again" is hidden when retrying cannot help (licence, permission, duplicate). Customers made offline now show their name.
- Code: `mobile/lib/features/sync/sync_problem.dart` (reason wording), `sync_status_screen.dart`. Test: `mobile/test/sync_problem_test.dart`.
- Figma: **not yet updated** (the Figma tool call limit for the free plan was reached). Update the Sync status screen in file 2TOSayhTRcPO2hkshNGrGC once the limit resets.

## Stage 33: more of the shop works offline (2026-12-16)

- Changing a saved product (name, price, SKU, cost and so on) and changing a saved customer now work with no connection: the change shows at once, waits in the queue and is sent in order. A product or customer made offline and then edited has its waiting copy changed, so only one create is sent. Units, bundle parts and a new picture appear after the change is sent.
- `SyncService.patchOrQueue` and `PATCH` support in queued calls. Changes set values, so a repeat is harmless; the last change sent stands.
- Test: `mobile/test/offline_edit_test.dart`. 135 app tests pass.
- Left online on purpose: supplier accounts and payments, transfers, staff, settings, approvals, receipts by e-mail.

## Stage 34: supplier invoice due dates and reminders (2026-12-16)

- Each supplier invoice can carry its own pay-by date (`Purchase.dueDate`, migration `20261218030000_purchase_due`). Without one, the supplier's usual days to pay apply, as before. An invoice with neither is not tracked.
- `GET /purchasing/payables` lists every unpaid invoice, soonest first, marked OVERDUE, DUE_SOON (next 7 days) or LATER, with totals. Part payments settle the oldest invoice first. The supplier page now lists its unpaid invoices (`openInvoices`).
- The receive-goods form has an optional "Pay by" date. The start-of-day checklist shows a "Supplier invoices on time" line for managers and opens Suppliers.
- Test: `backend/test/e2e/s30.js`. 135 app tests pass. Figma still needs the Sync status screen, the Unpaid invoices block and the Pay by button added.

## Stage 35: status notes tidied (2026-12-16)

- `V4_GAP_CHECK.md` rows that still said Missing or Partial for finished work (licensing, admin panel, staff roles, XLSX, encrypted backup, purchasing, CI scans) now say Done. Penetration test is listed as an owner item.
- `RELEASE.md` test counts and paths corrected (22 server suites, 135 app tests, `backend`).

## Stage 36: manager shift check and tab names (2026-12-16)

- Closed shifts: a manager can mark one checked or "needs follow-up" and add a note (`Shift.reviewOutcome`, `reviewNote`, migration `20261218040000_shift_review_note`). Shown on the shift list and details, and in the audit trail.
- Bottom tabs renamed to match V4: POS is now Sell, Inventory is now Stock.
- Test: `backend/test/e2e/s11.js` extended. 135 app tests pass.
- Not done: gating more fields in Simple mode (needs a decision on which fields), and the Super Admin customer-data export (a privacy decision, see V4_GAP_CHECK.md). Figma still needs the Sync status screen, Unpaid invoices block, Pay by button, shift check note box and the two tab names.

## Stage 37: Simple mode fields

V4 says Simple mode shows essential fields and hides optional ones behind expansion, but lists no fields, so the choice follows those rules.

- Product form: in Simple, brand, description, SKU, other barcodes, "bought in" pack name and size, serial numbers and warranty move into a collapsed "More options" card. It opens by itself when the product already has any of them. Fields stay built, so saved values are kept and checked. Advanced shows them in place as before.
- Quick add (`features/items/quick_add.dart`): in Simple, "Add product" opens a small dialog with name, price and optional barcode, with a "More details" button to the full form. Advanced opens the full form.
- Customer form: group, credit limit and days to pay show only in Advanced, or when the customer already has them.
- Not changed: purchase receiving (invoice number and tax share one row and the invoice scan fills them), and the supplier terms fields.
- Tests: 137 app tests pass (2 new in `test/simple_mode_test.dart`); analyzer unchanged at 36 info items. Sinhala and Tamil added for 5 new strings.
- Not done: Figma update (tool limit earlier).

## Stage 38: Gift receipts

- Receipt screen has a gift icon that opens a Gift receipt: items and quantities (and serial numbers) with no prices, discounts, totals, payments or customer name. It prints and copies the same way. No return, link or email buttons on it.
- Test added; 138 app tests pass; analyzer unchanged at 36 info items. Sinhala and Tamil added.
- Checked against V4 section 6: FEFO picking (earliest expiry first on sale), wastage adjustment, variants, serial and warranty, unit conversions and bundles were already built. Gift receipts were the one missing category item.

## Stage 39: Receipt numbering

- Settings, Currency and tax: prefix, digits (3 to 9) and next receipt number, with a preview. The server refuses a lower next number, so a receipt number is never used twice. New column `Business.invoiceDigits` (migration `20261218050000_invoice_digits`, applied to local `pos_db`).
- New server suite s31 (23 suites now pass); 138 app tests pass; analyzer unchanged.
- Not changed: shop category still only sets electronics defaults (serial numbers, 12 months warranty) and picks the sample products. V4 asks category to configure defaults, but which defaults is a shop-by-shop judgement, so none were guessed.
- Figma: Currency and tax sheet gains Digits and Next receipt number fields (add to FIGMA_PENDING.md).

## Stage 40: the remaining V4 items (2026-12-16)

Built, in the order of the list:

1. Product edit conflicts between devices (409 `EDIT_CONFLICT`, "Keep theirs" / "Save mine", "Send mine anyway" in Sync status). Suite s32.
2. Offline reports: saved figures with their time, and a count of sales not sent yet.
3. Import templates (XLSX and CSV) for products, opening stock, customers, suppliers.
4. `MIN_APP_VERSION`: older apps get 426 `UPDATE_REQUIRED` and keep their queue. Suite s33.
5. Shop's own payment types (stored as OTHER with `Payment.label`).
6. Shop category suggests the extras that kind of shop uses, and product detail ideas.
7. Advanced extras can be switched on one by one in Simple mode (`Business.features`).
8. Custom product details (`Item.attributes`).
9. Tax rate with a start date (`Business.nextTaxRate`, `nextTaxFrom`). Items 5, 7, 8, 9: suite s34.
10. Date and amount format settings. Applied to the till, receipts, sales history, dashboard, stock expiry and shared date helpers; some less used screens still write their own dates.
11. Device recorded on new stock movements (`StockMovement.deviceId`); older lines show none.
12. Stock movement export (XLSX, CSV, up to 50,000 lines).
13. Label sizes: three A4 layouts and two label-printer sizes. Not yet tried on a physical label printer.
14. Background jobs for imports over 200 rows and the movement export (`X-Background` header, `GET /jobs/:id`).
15. Private file storage for expense receipts and payment slips when `FILE_STORAGE_DIR` is set. Suite s35 (with 14 and 16).
16. Metrics (`METRICS_TOKEN`) and server error alerts (`ERROR_WEBHOOK_URL`).
17. Performance suite s37. On the development laptop: 20,000 products listed in 1.3 s; 500 offline sales sent in 40 s (p95 104 ms per sale), with rate limiting off.
18. Admin alerts for lockouts and new sign-in addresses; `scripts/admin.js reset-admin`. Suite s36.
19. Shop app in the browser. `flutter build web`, with `sqflite_common_ffi_web` and `mobile/web/sqlite3.wasm` (sqlite3 3.5.2, matches the hash pinned by the package; replace it when the `sqlite3` package is upgraded). Checked in a browser against a local server: sign in, sell, sell with the server cut off, reload with the sale still waiting, and the sale arriving once. Not checked: other browsers than the app's Chromium, file downloads and pickers, camera. Limits are in RELEASE.md, section 7.

Also fixed while testing 19 (all platforms): sales still waiting when the app was closed were not sent on the next start unless the connection dropped and came back. They are now sent at startup.

Documents: `THREAT_MODEL.md`, `INCIDENT_RESPONSE.md`, `RECOVERY.md`, `HELP.md`, `RELEASE_NOTES.md`.

Migrations: `20261218060000_v4_remaining`, `20261218070000_jobs` (applied to local `pos_db`).

Found while testing, not changed: the global rate limit is 100 requests a minute per address. A queued sale is two requests, so one till sends about 50 queued sales a minute and tills behind the same router share that allowance.

## Stage 41: data export for a shop, rate limits for tills (2026-12-16)

- Admin panel, Businesses: **Export data** downloads one shop's records as JSON, the same contents as the owner's own backup. Super Admin only, needs a written reason, logged as `BUSINESS_DATA_EXPORT`. Server test s38, panel tests in `App.test.tsx`.
- Rate limits: signed-in requests are counted per session (300 a minute per route) instead of per internet address, so tills behind one router no longer share a limit. Requests without a valid sign-in stay at 100 a minute per route per address, and one address is capped at 1,500 a minute in total (`RATE_LIMIT_PER_IP`). Server test s39.
- The app resumes syncing by itself about a minute after the server answers "too many requests". Before, the rest of the queue waited for a reconnect or a manual sync. This timer has no automated test of its own.
