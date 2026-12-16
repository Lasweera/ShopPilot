# ShopPilot - Backend (NestJS + Prisma)

Multi-tenant POS SaaS API. Every business-owned table carries a
`businessId`, and every query is scoped to the caller's own business via
their JWT - never from client input.

## What's new in this round

- **Business branding**: businesses can have a logo (`Business.logoBase64`),
  settable at registration (optional) or later via `PATCH /business/me`.
  Shown in the app drawer, and cached on-device to personalize the login
  screen for returning devices.
- **Email case-sensitivity fix**: login/register/invite now normalize
  emails to lowercase before lookup/storage, so `Name@Example.com` and
  `name@example.com` are always treated as the same account.
- **Image upload validation**: avatar/logo uploads are checked for actual
  JPEG/PNG magic bytes and a size cap, not just trusted blindly - see
  `src/common/image-validation.ts`.
- **Security hardening**: `helmet` for standard HTTP headers, rate
  limiting (`@nestjs/throttler`) globally and more strictly on
  login/register.
- **Staff deletion**: `DELETE /staff/:id` now genuinely deletes the user
  (not just deactivates) - safe against historical data because
  `Order.staff` uses `onDelete: SetNull`.
- **Self-service profile**: `GET/PATCH /auth/me`, `PATCH /auth/change-password`,
  `DELETE /auth/me` (deactivate + anonymize, password-confirmed; blocked
  for the OWNER role to avoid orphaning the business).

## Setup

```bash
npm install
docker compose up -d
cp .env.example .env   # set JWT_SECRET; SMTP_* optional (see file for how)
npx prisma migrate dev --name init
npm run start:dev
```

If you're upgrading an existing database rather than starting fresh, use
a descriptive migration name instead, e.g.:
```bash
npx prisma migrate dev --name add_branding_and_security
```

## API overview

| Area | Endpoints |
|---|---|
| Auth | `POST /auth/register`, `POST /auth/login`, `GET/PATCH /auth/me`, `PATCH /auth/change-password`, `DELETE /auth/me` |
| Business | `GET /business/me` (any role), `PATCH /business/me` (OWNER/ADMIN - name/logo) |
| Items | full CRUD, tenant-scoped |
| Inventory | full CRUD; `POST` upserts by `(itemId, batchNumber)` |
| Suppliers | full CRUD |
| Purchases | `POST` (transactional restock + history), `GET`, `GET/:id` - immutable, no update/delete |
| Orders | `POST` (cart), `PATCH /:id/items`, `PATCH /:id/cancel`, `POST /:id/checkout` (FIFO stock deduction, split payments) |
| Staff | `GET`, `POST /invite` (real email sent), `PATCH /:id/role`, `PATCH /:id/(de)activate`, `DELETE /:id` |
| Reports | `GET /sales-summary`, `GET /low-stock`, `GET /expiring-soon` |

## Project structure

```
src/
  auth/          # register/login/profile self-service
  business/      # business name + logo (branding)
  items/ inventory/ suppliers/ purchases/ orders/ staff/ reports/
  mail/          # SMTP invite emails, degrades gracefully if unconfigured
  common/        # image-validation.ts - shared avatar/logo upload safety check
  prisma/
prisma/
  schema.prisma
```

## Known gaps for a real production rollout

- No refresh tokens - access tokens simply expire per `JWT_EXPIRES_IN`.
- No pagination on list endpoints yet.
- No automated tests.
- No refund/void flow for completed sales.
- CORS is wide open for development convenience - restrict allowed
  origins before shipping.
