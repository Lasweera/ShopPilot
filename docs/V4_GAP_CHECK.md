# ShopPilot V4 against the app

First checked on 2026-12-15 by reading the code and the V4 document; rows brought up to date on 2026-12-16 after the later work. Automated tests were run, but the apps have not been tried on real shop hardware.
**Done** = there. **Partial** = some of it. **Missing** = not found.
The app is called ShopPilot throughout, including the package, database file and native channels.

## What changed from v2

- The product is renamed **ShopPilot**, with new colours (Evergreen, Ivory, Tangerine, Ink).
- A whole **commercial side** is new: lifetime licences, bank-transfer orders, manual payment checking, signed licence keys, device limits and a separate **Super Admin web panel**.
- **Simple and Advanced modes** are new.
- **AI, SMS, GPS, payment gateways, full accounting and restaurant features are excluded at launch.** The app has an AI invoice reader and an assistant screen that use an AI key. These need a decision.
- Security is stricter: Argon2id passwords, refresh tokens, email checks, admin MFA, encrypted local database, tenant-isolation tests.

## Launch scope (section 3)

| V4 launch item | Status | Note |
|---|---|---|
| Register, set up business, owner sign-in | Done | Email verification, shop category with matching sample products (added and removed in one step) |
| Licence order, bank details, proof submission | Done | |
| Super Admin approval and licence issue | Done | Separate admin accounts with authenticator code; React panel |
| Manual licence key entry | Done | Also fetched automatically after sign-in |
| Checkout, receipts, products, barcodes, basic returns | Done | |
| Stock ledger, receiving, adjustments, low stock | Done | |
| Suppliers, purchases, customers, expenses, cash | Done | |
| Staff roles, permissions, audit history | Done | Owner-made roles and a read-only Accountant role |
| Daily reports, CSV/XLSX import and export | Done | CSV, XLSX and PDF export; import covers products, customers, suppliers |
| Offline sales, queued sync, conflict visibility | Mostly | Queue and retry work. Sync status shows refused changes with the reason and what to do. Offline now covers sales, returns, shifts, expenses, stock, customers (new, edited, payments), products (new and edited) and purchases. Still online-only by design: supplier accounts and payments, transfers between branches, staff and settings, approvals, e-mailing receipts |
| Encrypted backup and tested restore | Done | Passphrase-encrypted backup file; restore tested; local database encrypted |
| Hardware baseline and security testing | Partial | Test print only; no tested-hardware list; no penetration test |

## Functional requirements (section 5)

| Area | Status | Gaps |
|---|---|---|
| 5.1 Business setup | Mostly | Shop category, timezone, language stored; sample products added and removed in one step. Category only picks the sample set |
| 5.2 Checkout | Done | Receipt numbering: prefix, number of digits and next number (never lower, so no repeats) |
| 5.3 Returns | Mostly | Reasons, restock choice, and now damaged / back to supplier / written off recorded per line |
| 5.4 Catalogue | Done | Bundles and kits done (parts leave stock, offline too, returns put parts back). Size and colour grid done. Alternate selling units (box, dozen, metre) done for normal products; not for bundles, serial-numbered goods or special orders |
| 5.5 Inventory | Done | Negative-stock policy, named storage places per shop (a batch sits in one place; stock is not split across places) |
| 5.6 Purchasing | Done | Supplier invoices carry a pay-by date (or the supplier's days to pay); overdue and due-soon list; start-of-day reminder |
| 5.7 Customers and credit | Done | Limits, due dates, collections |
| 5.8 Expenses and cash | Done | Cash close by payment type and sign-off |
| 5.9 Staff and shifts | Mostly | Read-only Accountant role added. Owner-made roles are built (name, a base access, and the cashier limits it may use without asking) |
| 5.10 Reports | Done | Sales by cashier (Staff) and by category exist; exports are CSV, XLSX and PDF |
| 5.11 Productivity helpers | Done | Done: Shop Memory (usual items on the till), Start of day checklist with the owner's own lines, Shop Health Snapshot, Unsold Stock Watch (slow and dead stock), Product Information Card and look-up, Cash Difference Explanation, Where Did My Stock Go, Supplier Price Watch, Saved Carts, Bulk Price Preview, Credit and Supplier Due lists, Quick Repeat Purchase. Shelf Gap Finder done. Closed shifts get a manager check with an outcome (OK or needs follow-up) and a note |

## Product modes and design (sections 4 and 7)

| Item | Status |
|---|---|
| Simple and Advanced modes | Done: switch in Settings. V4 gives rules, not a field list, so Simple hides special orders, transfers, stock value, wholesale and tax fields, and customer groups and credit terms. Brand, description, SKU, other barcodes, pack details, serial numbers and warranty sit behind a collapsed "More options". Adding a product in Simple is a Quick add (name, price, barcode). The setup checklist on Home already existed |
| Navigation: Home, Sell, Products, Stock, Purchases, Customers, Reports, More | Done: tabs now read Sell and Stock; the rest already matched |
| New colour tokens | Done (Evergreen, Ivory, Tangerine on badges, Ink) |
| Inter, spacing scale, 44px controls | Done |
| Online/offline state, last sync, queue count | Done |

## Offline and sync (section 8)

| Item | Status |
|---|---|
| Cached catalogue, offline sales, receipts | Done |
| Offline stock changes, stock counts, expenses | Done (kept on the device, sent in order, shown at once) |
| Offline returns | Done for the last month's 60 sales saved on the device (taken with no connection, sent in order). A cashier who needs approval for refunds still has to be online |
| Offline shifts: open, cash in and out, close | Done (expected cash worked out on the device from the last figures plus what was done since; the server checks it again on arrival) |
| Offline customer payments and new customers | Done (new customers get a made-up id that is replaced when sent; payments kept and sent in order; shift cash includes them) |
| Outbox with duplicate protection | Done for sales, items, suppliers, purchases, stock changes, counts, expenses |
| Failed items wait for review (retry or discard) without blocking the rest | Done (Sync status screen); acts as the conflict list |
| Oversell policy | Done: offline sales are accepted when stock ran short (stock goes negative on an "OVERSOLD" batch, flagged and audited) or refused; owner chooses in Advanced mode.  |
| Encrypted backup file | Done (passphrase, AES-256-GCM; restore asks for it) |
| Encrypted local database on the device | Done on Windows and Android (the owner logged in on the Android emulator with it, 2026-12-16). The key lives in the device's secure storage; an existing database is encrypted in place |
| Device clock drift detection | Done (the device sends its time, the server records the difference and logs drift over 5 minutes; Start of day warns) |

## Security (section 12)

| Item | Status |
|---|---|
| Password hashing | Done: Argon2id for new passwords; older bcrypt hashes upgrade at next sign-in. Admin accounts also Argon2id |
| Short-lived access tokens (15 min), rotating refresh tokens, replay detection | Done (server and app) |
| Session list, end one, end all; staff removal, device release and password change end sessions at once | Done |
| Email verification (needed for licence purchase, adding staff, backup and restore when the server can send email) | Done |
| Password reset by emailed code | Done |
| Rate limits and lock-out (5 wrong tries locks 5 minutes) | Done |
| MFA | Admins: done. Owners and staff: done, optional (authenticator code; those users sign in online only) |
| Server-side permissions on every action | Done |
| Tenant isolation | Done, with an automated test that attacks about 60 routes and lists with another business's ids (one weak spot found and fixed) |
| Append-only audit | Done |
| Encrypted local data and backups | Done (device database and backup files) |
| Dependency and secret scanning in CI | Done (npm audit, gitleaks in the CI workflow) |
| Independent penetration test | Owner item, before launch |

## Licensing, payments and admin (sections 13 and 14)

| Item | Status |
|---|---|
| Plans, one licence per business, orders with unique reference | Done |
| Bank-transfer details, payment submission with optional slip photo | Done |
| Admin approval, duplicate-reference and amount checks, one licence only, repeat-safe | Done |
| Signed licence key, checked offline in the app, bound to the business | Done |
| Manual key entry, automatic retrieval after sign-in | Done |
| Suspend, reactivate, revoke with reason; admin audit trail | Done (API) |
| Device limit by plan, owner can release a device | Done |
| User and branch limits from the plan | Done (server refuses over the limit, with a clear message) |
| Separate admin identity, Argon2id, mandatory authenticator code, lock-out | Done |
| Super Admin web panel | Done: dashboard, payments queue, businesses, licences, devices, plans, support requests, audit, and export of one shop's data (Super Admin only, with a reason, audited) |
| Receipt after verification and refund records | Done (refunds are recorded in the panel; ShopPilot does not move money) |
| Support requests | Done (shop sends, admin panel lists and closes them) |
| Email the owner on approval or rejection | Done (needs the server's mail settings) |
| Lifetime terms, update policy, legal review | Owner decision |

## Suggested build order

1. **Foundation: done 2026-12-15** (rename, colours, modes, AI helpers off by default).
2. **Commercial core (Phase 3): done 2026-12-15** (API and app). Limits and emails done.
3. **Super Admin panel: done 2026-12-15** (first as plain web pages, rebuilt 2026-12-16 in React, TypeScript and Vite; served at `/admin-panel/`).
4. **Security: done 2026-12-15** (except owner MFA and the encrypted local database, which belongs with step 5).
5. **Offline and recovery: done** (stock, counts, expenses, returns, shifts, customers, product edits; oversell policy; encrypted backups and database; clock drift).
6. **Productivity helpers:** Daily Shop Checklist, Shop Memory, Product Information Card, Unsold Stock Watch and the rest.
7. **Category modules and pilot.**

## Decisions needed from the owner

- AI invoice reader and assistant: hidden by default for launch; keep or remove later?
- Super Admin panel: decided, a separate React web app.
- Licence terms the app must enforce: devices, users and branches per package, and what happens when a limit is reached.
- Which offline oversell policy (permit and reconcile, reserve per device, or restrict).

## Update 2026-12-16 (Stage 40)

Closed since the check above: edit conflicts, offline report labelling, import templates, minimum app version, custom payment types, category-driven extras, per-feature Advanced switches, custom attributes, dated tax rates, date and number formats, device on stock movements, movement export, label sizes, background imports and exports, private file storage, metrics and error alerts, performance tests, admin alerts and recovery, and the threat model, incident, recovery, help and release-note documents. Details and limits are in DEVELOPMENT_STATUS.md, Stage 40.

The shop app in the web browser is also built (limits in RELEASE.md, section 7). Owner items (hosting, signing, real-device tests, legal review, penetration test) are in RELEASE.md.
