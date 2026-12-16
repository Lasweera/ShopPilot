# ShopPilot against feature specification v2

Checked on 2026-12-14 by reading the app and server code. Nothing was run or tried by hand for this check.
**Done** = the behaviour is there. **Partial** = some of it is. **Missing** = not found.

## P0: needed for a first release (section 24)

| Item | Status | Note |
|---|---|---|
| Fast checkout, barcode/SKU, taxes, discounts, receipts | Done | |
| Products and variants | Done | |
| Sales history and basic returns | Done | |
| Stock on hand, automatic deduction, opening stock | Done | Selling more than is in stock is blocked |
| Supplier records and purchase receiving | Done | |
| Cash management and shift close | Done | |
| Roles, permissions and audit log | Done | |
| Backup and export | Done | Restore works into an empty shop only |
| Core reports | Done | |
| Offline sales queue and sync status | Done | A resent sale is recognised, so it isn't saved twice |
| Data import | Done | Products, customers and suppliers by pasting from a spreadsheet. Opening debts aren't imported |

Outside the feature list, a first release still needs: the new backend deployed, the live address restored in `api_config.dart`, a release signing key, and tests on real devices and a printer.

## Daily workflows (section 19.1)

| Feature | Status | What is missing |
|---|---|---|
| Opening and closing checklist | Partial | Closing checklist only; no opening checklist |
| Cash drawer reconciliation | Done | Card, bank and other totals are counted; a manager can mark a shift as checked. Cash drops are recorded as cash taken out |
| Supplier invoice capture | Done | Photo reading needs the AI key; you review before saving |
| Stock on order | Partial | Used for reorder advice, but not shown beside stock. No "reserved" or "available" |
| Reorder suggestions | Partial | Supplier minimum order, seasons, cash limit |
| Blind and cycle counts | Partial | Counts are now blind; no approval for big differences |
| Price and margin guardrails | Done | Below-cost warning and margin added. Cost is compared with the selling price as entered, without separating tax |
| Special orders and deposits | Done | No serial-numbered goods, no paying the balance on account, no link to a supplier order |
| Customer credit | Partial | Limit, due date and overdue amount added. No ageing bands or reminders |
| Supplier balances | Partial | Due date and overdue amount added. No ageing bands or reminders |
| Bulk price changes | Partial | Preview lists every product; no scheduling |
| Returns, exchanges, store credit | Done | Store credit is kept on the customer's account |
| Bundles and kits | Missing | |
| Units and weighed barcodes | Partial | Barcodes that carry weight or price |
| Expiry, batch, warranty | Partial | Near-expiry markdowns; searching by serial number not confirmed |
| Staff time clock | Missing | |
| Manager approval inbox | Partial | Cash paid-outs and stock write-offs don't need approval |
| Task and reminder centre | Missing | |
| Quick product lookup | Partial | Synonyms; other branches' and incoming stock in the lookup |
| Data import assistant | Partial | Column mapping (headings must match), opening debts |
| Hardware self-test | Partial | Test print only |
| Backup and recovery | Done | Last copy and last queued send are shown per device |

## Seller conveniences (section 19.2)

| Feature | Status |
|---|---|
| Supplier price history | Done |
| Held sales | Done (quotes and layaway missing) |
| Receipt search | Partial: not by phone, cashier or payment reference |
| Messaging consent | Done for receipts |
| Accountant export | Partial: CSV, no XLSX |
| Sinhala and Tamil | Partial: screens yes, printed receipts and PDFs no |
| Guided onboarding | Partial: setup checklist; no sample data or printer pairing step |
| Negative-stock control | Partial: blocked, with no authorised override |
| Promotions | Partial: customer group discount and loyalty points only |
| Repeat a purchase order | Done |
| Landed cost (freight and fees) | Missing |
| Reserved stock | Partial: shown in inventory; the till can still sell it |

## Design and accessibility (sections 22 and 23)

- **Colours:** the darker v2 success, warning, error and secondary text colours are now applied in the app. The Figma file still has the old ones.
- **In place:** Inter, spacing scale, sidebar and bottom navigation, loading and error states, POS keyboard shortcuts.
- **Not verified:** contrast measurements, full keyboard use, focus order, touch target sizes, Sinhala and Tamil rendering on a real device.

## Section 19.3 (by shop type)

Optional by design. Variants, serial numbers, warranty, batches and expiry exist. Repair tickets, gift cards, gift receipts and size-colour grids do not.

## Suggested order

1. Finish release basics (deploy, signing, device tests) and customer/supplier import.
2. Quick wins: done on 2026-12-14.
3. Money control: credit limits and due dates, supplier due dates, per-payment-type cash close, store credit.
4. Larger features: bundles, tasks, time clock, landed cost.

Correction: the first version of this check said bulk price changes had no preview. There was one, showing three products.
