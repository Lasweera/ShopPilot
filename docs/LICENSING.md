# ShopPilot licensing: set-up for the operator

## One-time set-up

1. **Signing key.** Make a new one for production and keep it secret:
   `node scripts/admin.js make-keys`
   Put the printed line in the server's environment as `LICENSE_PRIVATE_KEY`. The matching public key is shown by `GET /api/v1/license/status` (`publicKey`) and must be copied into `mobile/lib/core/license/license.dart` (`licensePublicKey`) before building the app for release.
2. **Bank details** shown to customers, in the environment: `BANK_NAME`, `BANK_ACCOUNT_NAME`, `BANK_ACCOUNT_NUMBER`, `BANK_BRANCH`.
3. **Admin accounts.** Every admin needs a password and an authenticator app:
   `node scripts/admin.js create-admin you@example.com "Your Name" SUPER_ADMIN`
   Roles: `SUPER_ADMIN` (everything), `FINANCE` (payments, licence lookup, audit), `SUPPORT` (businesses, licences, devices). The password and authenticator key are shown once.
4. **Plans:**
   `node scripts/admin.js create-plan standard "Standard" 25000 2 5 1`
   (code, name, price in LKR, devices, users, branches).
5. **Enforcement.** Set `LICENSE_ENFORCEMENT=on` to refuse shop work without a live licence. Leave it `off` while developing.

## Day to day

Admin API (all under `/api/v1/admin`, sign in with `POST /login` using email, password and the six-digit code):

| Task | Call |
|---|---|
| Payments to check | `GET /payments?status=SUBMITTED` |
| Approve (after seeing the money in the bank) | `POST /payments/:id/approve` |
| Reject with reason | `POST /payments/:id/reject` `{reason}` |
| Find a business | `GET /businesses?q=` |
| Licence history | `GET /licenses/:id` |
| Show the key again | `POST /licenses/:id/resend` |
| Suspend, reactivate, revoke (SUPER_ADMIN, reason required) | `POST /licenses/:id/suspend`, `/reactivate`, `/revoke` |
| Deactivate a lost device | `POST /devices/:businessId/:id/deactivate` |
| Audit | `GET /audit` |

**The panel** (build it first with `npm ci && npm run build` in `web/admin-panel`): open `http://<server>/admin-panel/` in a browser and sign in with the email, password and authenticator code. It has Dashboard, Payments (approve only after ticking that you have seen the money; reject with a reason; view the slip), Businesses, Licences (show key, suspend, reactivate, revoke, deactivate devices), Plans and Audit trail. What each admin sees depends on their role. The calls above are what it uses.

## Emails

When a payment is approved or rejected, the owner is emailed (approval doubles as the payment receipt; the licence key itself is never emailed). This needs the server's mail settings (`SMTP_HOST`, `SMTP_PORT`, `SMTP_USER`, `SMTP_PASS`, `SMTP_FROM`). Without them nothing is sent and the app simply shows the new state when it checks.

## Limits

With enforcement on, a business cannot add more users than its plan allows (everyone active counts, owner included), nor more branches than the plan allows (the main shop counts as one). Restoring a deactivated user counts too. The message tells the owner what to do.

## What the app does

- It keeps the signed key on the device and checks it offline against the embedded public key.
- Online, it asks the server for the state each time it starts, so a suspension reaches it then. A device that is fully offline keeps working on its last valid key; this is the documented limit and cannot be changed.
- The server refuses shop requests from an unlicensed, suspended or revoked business (when enforcement is on), and from devices beyond the plan's allowance.
