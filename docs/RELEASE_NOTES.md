# Release notes

## Unreleased (next version after 0.3.0)

**New**
- Download a ready-made template for importing products, opening stock, customers and suppliers.
- Add your own payment types, such as Cheque or a QR code.
- Switch on single extras without turning on all of Advanced mode. Choosing your kind of shop suggests the right ones.
- Record your own details on a product, such as material or shade.
- Set a new tax rate in advance, with the date it starts.
- Choose how dates and amounts are written.
- Export the stock history to Excel or CSV. It now also shows which device made each change.
- Print labels on A4 sheets of 14, 24 or 40, or on a 50 x 30 mm or 40 x 25 mm label printer.

- ShopPilot also runs in a web browser.

**Better**
- Several tills in one shop can sync at the same time without slowing each other down.
- Sales that were waiting when the app was closed are sent as soon as it opens again.
- If two people edit the same product at once, you are asked which change to keep.
- Reports open without internet, show when the figures are from and say how many sales are still waiting to sync.
- Large imports run in the background instead of timing out.
- The app is now called ShopPilot throughout. Data saved by the earlier app is brought over on first start on Windows.

**For whoever runs the server**
- `MIN_APP_VERSION` tells old apps to update.
- `FILE_STORAGE_DIR` keeps receipt pictures as private files instead of in the database.
- `METRICS_TOKEN` and `ERROR_WEBHOOK_URL` turn on metrics and error alerts.
- Admins are emailed about lockouts and sign-ins from a new address. `node scripts/admin.js reset-admin <email>` recovers an admin account.
- Two new database migrations: run `npx prisma migrate deploy`.
