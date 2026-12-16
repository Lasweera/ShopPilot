# Incident response and vulnerability patching

Written 2026-12-16. Fill in the contacts before the first customer.

## Contacts

| Role | Who | How |
|---|---|---|
| Decides and talks to customers | _fill in_ | |
| Can change the server | _fill in_ | |
| Hosting support | _fill in_ | |

## How serious

| Level | Examples | Start work within | Tell affected shops |
|---|---|---|---|
| 1 | Data exposed, admin account or signing key stolen, sales being lost | 1 hour | As soon as the facts are known, and within 72 hours |
| 2 | Server down, sync broken for many shops, wrong totals | 4 hours | Same day |
| 3 | One feature broken with a workaround | Next working day | In the release notes |

## The steps

1. **Write down** the time, who noticed and what they saw. Keep a running log.
2. **Contain.** Take the smallest action that stops the harm:
   - a shop account misused: suspend it in the admin panel, or block the device in the shop's settings
   - an admin account misused: `node scripts/admin.js reset-admin <email>`, then rotate `ADMIN_JWT_SECRET` and restart
   - shop tokens at risk: rotate `JWT_SECRET` and restart (everyone signs in again)
   - a bad release: redeploy the previous build. Do not reverse a database migration without a backup
3. **Preserve evidence** before cleaning up: copy the server logs, `AuditLog` and `AdminAudit`, and take a database snapshot.
4. **Recover** using `RECOVERY.md`. Tills keep selling offline while the server is down, so tell shops not to reinstall the app or clear its data: unsent sales are on the device.
5. **Tell people** what happened, what data was involved, what we did and what they should do. Check the legal duty to notify under Sri Lanka's Personal Data Protection Act with a lawyer.
6. **Review within a week**: cause, what slowed us down, one or two changes, and a test that would have caught it.

## If the licence signing key leaks

Make a new pair, ship an app update that trusts the new public key, reissue live licences, then retire the old key. Raise `MIN_APP_VERSION` only after shops have had time to update.

## Vulnerability patch process

- CI runs `npm audit` on every push. Read Dependabot or GitHub security alerts weekly.
- Update Flutter packages and npm packages monthly, on a branch, with the full test suites.
- Deadlines from the day we know: **critical** and reachable, 48 hours; **high**, 7 days; **moderate**, 30 days; **low**, next regular update.
- A finding we decide not to fix is written down in `RELEASE.md` with the reason.
- A fix that old apps must not run without: publish the app first, then set `MIN_APP_VERSION` on the server. Old apps are told to update and keep their unsent work.
- Reports from outside: give a security email address on the website, answer within 3 working days, and do not threaten people who report in good faith.

## Monitoring that feeds this

- Uptime check on `GET /api/v1/health`.
- `ERROR_WEBHOOK_URL`: a message when the server answers with a 5xx (at most one a minute).
- `METRICS_TOKEN`: enables `GET /api/v1/metrics` in Prometheus format, read with `Authorization: Bearer <token>`.
