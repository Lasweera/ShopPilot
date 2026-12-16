# ShopPilot V4 against the app

Checked on 2026-12-15 by reading the code and the V4 document. Nothing was run for this check.
**Done** = there. **Partial** = some of it. **Missing** = not found.
The app is now called ShopPilot on screens, windows and the server. Internal names (package, database file, native channels) still say xpertpos so existing data keeps working.

## What changed from v2

- The product is renamed **ShopPilot**, with new colours (Evergreen, Ivory, Tangerine, Ink).
- A whole **commercial side** is new: lifetime licences, bank-transfer orders, manual payment checking, signed licence keys, device limits and a separate **Super Admin web panel**.
- **Simple and Advanced modes** are new.
- **AI, SMS, GPS, payment gateways, full accounting and restaurant features are excluded at launch.** The app has an AI invoice reader and an assistant screen that use an AI key. These need a decision.
- Security is stricter: Argon2id passwords, refresh tokens, email checks, admin MFA, encrypted local database, tenant-isolation tests.

## Launch scope (section 3)

| V4 launch item | Status | Note |
|---|---|---|
| Register, set up business, owner sign-in | Partial | Works. No email verification, no sample-data separation, no business category choice |
| Licence order, bank details, proof submission | **Missing** | |
| Super Admin approval and licence issue | **Missing** | No admin panel or admin accounts |
| Manual licence key entry | **Missing** | |
| Checkout, receipts, products, barcodes, basic returns | Done | |
| Stock ledger, receiving, adjustments, low stock | Done | |
| Suppliers, purchases, customers, expenses, cash | Done | |
| Staff roles, permissions, audit history | Done | Roles are fixed, not editable templates; no read-only/accountant role |
| Daily reports, CSV/XLSX import and export | Partial | CSV and PDF; no XLSX; import covers products, customers, suppliers |
| Offline sales, queued sync, conflict visibility | Partial | Queue and retry work. No conflict queue screen, no sync for every record type |
| Encrypted backup and tested restore | Partial | Backup file and restore work. The file and the local database are not encrypted |
| Hardware baseline and security testing | Partial | Test print only; no tested-hardware list; no penetration test |

## Functional requirements (section 5)

| Area | Status | Gaps |
|---|---|---|
| 5.1 Business setup | Mostly | Shop category, timezone, language stored; sample products added and removed in one step. Category only picks the sample set |
| 5.2 Checkout | Done | Receipt numbering is configurable by prefix only |
| 5.3 Returns | Mostly | Reasons, restock choice, and now damaged / back to supplier / written off recorded per line |
| 5.4 Catalogue | Done | Bundles and kits done (parts leave stock, offline too, returns put parts back). Size and colour grid done. Alternate selling units (box, dozen, metre) done for normal products; not for bundles, serial-numbered goods or special orders |
| 5.5 Inventory | Done | Negative-stock policy, named storage places per shop (a batch sits in one place; stock is not split across places) |
| 5.6 Purchasing | Mostly | Supplier invoice due dates partly done |
| 5.7 Customers and credit | Done | Limits, due dates, collections |
| 5.8 Expenses and cash | Done | Cash close by payment type and sign-off |
| 5.9 Staff and shifts | Mostly | Read-only Accountant role added. Owner-made roles are built (name, a base access, and the cashier limits it may use without asking) |
| 5.10 Reports | Done | Sales by cashier (Staff) and by category exist; exports are CSV, XLSX and PDF |
| 5.11 Productivity helpers | Mostly | Done: Shop Memory (usual items on the till), Start of day checklist with the owner's own lines, Shop Health Snapshot, Unsold Stock Watch (slow and dead stock), Product Information Card and look-up, Cash Difference Explanation, Where Did My Stock Go, Supplier Price Watch, Saved Carts, Bulk Price Preview, Credit and Supplier Due lists, Quick Repeat Purchase. Missing: Shelf Gap Finder (P2), a manager review step beyond "mark as checked" |

## Product modes and design (sections 4 and 7)

| Item | Status |
|---|---|
| Simple and Advanced modes | Partial: switch in Settings; hides special orders, transfers, stock value, customer groups, wholesale and tax fields in Simple. More fields can be gated later |
| Navigation: Home, Sell, Products, Stock, Purchases, Customers, Reports, More | Partial: close but named differently |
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
| Penetration test, dependency and secret scanning in CI | Missing (before launch) |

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
| Super Admin web panel | Done: dashboard, payments queue, businesses, licences, devices, plans, audit. Not built: support requests, customer-data export |
| Receipt after verification and refund records | Done (refunds are recorded in the panel; ShopPilot does not move money) |
| Support requests | Done (shop sends, admin panel lists and closes them) |
| Email the owner on approval or rejection | Done (needs the server's mail settings) |
| Lifetime terms, update policy, legal review | Owner decision |

## Suggested build order

1. **Foundation: done 2026-12-15** (rename, colours, modes, AI helpers off by default).
2. **Commercial core (Phase 3): done 2026-12-15** (API and app). Limits and emails done.
3. **Super Admin panel: done 2026-12-15** (plain web pages at `/admin-panel/`).
4. **Security: done 2026-12-15** (except owner MFA and the encrypted local database, which belongs with step 5).
5. **Offline and recovery: partly done 2026-12-15** (offline stock, counts, expenses; oversell policy; encrypted backups). Encrypted local database done. Offline returns and shifts done. Still to do: offline customer payments and new customers, clock drift.
6. **Productivity helpers:** Daily Shop Checklist, Shop Memory, Product Information Card, Unsold Stock Watch and the rest.
7. **Category modules and pilot.**

## Decisions needed from the owner

- AI invoice reader and assistant: hide, keep, or remove for launch?
- Super Admin panel: Flutter web inside the same project, or a separate small web app?
- Licence terms the app must enforce: devices, users and branches per package, and what happens when a limit is reached.
- Which offline oversell policy (permit and reconcile, reserve per device, or restrict).
