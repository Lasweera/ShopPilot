# ShopPilot threat model

Written 2026-12-16 from the code as it is. Review it before each major release and after any incident. It does not replace the independent penetration test V4 requires before a broad launch.

## What we protect

1. A shop's sales, stock, customer names and phone numbers, and supplier and staff records.
2. Money records: cash shifts, credit balances, refunds, licence payments.
3. Sign-in secrets, the licence signing key and admin accounts.

## Who might attack

- Another shop using the same server.
- A dishonest or departed staff member.
- Whoever finds or steals a till, phone or laptop.
- Someone on the internet with no account.
- Someone who gets into the hosting account.

## Threats and what is in place

| Threat | In place | Still open |
|---|---|---|
| One shop reads or changes another's data | Every query is scoped by `businessId` from the signed token; an automated cross-business attack test runs with the server suites | Independent penetration test |
| Password guessing | Hashed passwords, strict rate limit on sign-in, optional two-step sign-in for owners, required two-step sign-in for admins | No check against known leaked passwords |
| Staff does more than their role | Roles and limits are enforced on the server; approvals for discounts and credit; audit trail | A role with a permission can still misuse it: owners should read the activity log |
| Lost or stolen device | Local database is encrypted; owner can block a device and end its sessions | A device that is unlocked and signed in is as good as its user |
| Till falsifies offline records | Server recalculates totals and tax; client references stop double posting; shifts are reconciled against counted cash | A till can simply not record a sale. Stock counts are the control |
| Two devices overwrite each other | Product edits carry the values they started from and are refused on conflict | Other record types use last write wins |
| Admin account taken over | Argon2id passwords, TOTP required, lockout after 5 tries, email alert on lockout and on a sign-in from a new address, admin audit trail | Alerts need SMTP to be configured. Consider an IP allow-list for `/admin-panel/` |
| Forged licence | Licences are signed with Ed25519; the app holds only the public key | A modified app can skip its own check; server-side enforcement covers online use |
| Malicious upload or import | Size limits, field validation, row limits, CSV cells that look like formulas are escaped on export | Pictures are not virus scanned |
| Picture links guessed | Receipt pictures are only returned through authenticated, shop-scoped endpoints; file references are checked against the owning shop | Files on disk are not encrypted by the app: use an encrypted volume |
| Denial of service | Per-address rate limit, body size limits | No protection against a large distributed flood: that belongs at the host or CDN |
| Secrets leak from the repository | `.env` is not tracked; secret scan in CI; production refuses weak secrets | Rotate anything that is ever pasted into a chat or ticket |
| Data leaks through monitoring | Metrics are off without a token; error alerts carry method, endpoint and status only, with ids removed | Host logs are outside the app's control |
