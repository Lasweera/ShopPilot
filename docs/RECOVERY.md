# Recovery targets

Written 2026-12-16. These are proposed targets. They are only true once the backups below are switched on at your host and a restore has been tried.

## Targets

| What fails | Data we accept losing (RPO) | Time to be working again (RTO) |
|---|---|---|
| Server process crashes | Nothing | 5 minutes (host restarts it) |
| Bad release | Nothing | 30 minutes (redeploy the previous build) |
| Database lost or corrupted | 15 minutes (point-in-time recovery) or 24 hours (nightly dumps only) | 4 hours |
| Hosting provider or region lost | 24 hours | 1 working day |
| A shop's till or phone is lost | Only the sales it had not sent yet | 30 minutes (sign in on another device) |

Selling does not wait for any of these: a signed-in till keeps selling offline and sends its queue when the server is back.

## What has to be set up

1. PostgreSQL point-in-time recovery at the host, plus a nightly `pg_dump` stored with a different provider, kept 30 days.
2. If `FILE_STORAGE_DIR` is set, that folder is backed up on the same schedule. A database backup alone will not contain those pictures.
3. A copy of the production environment values, including `LICENSE_PRIVATE_KEY`, in a password manager two people can open.
4. An alert when the nightly backup does not appear.

## Restoring the database

1. Stop the server so nothing writes.
2. Restore into a **new** database. Keep the damaged one until the restore is checked.
3. `npx prisma migrate deploy` against the new database.
4. Point `DATABASE_URL` at it, start the server, and check: sign in as a test shop, today's sales total, one product's stock, the admin panel.
5. Let tills sync. Their queued sales carry references, so ones the server already has are not posted twice. Sales that were synced *after* the restore point are gone from the server: compare the day's receipts and re-enter them.

## Drill

Do a full restore into a scratch database before launch and then every three months. Write the date and how long it took here:

| Date | Who | Time taken | Problems |
|---|---|---|---|
