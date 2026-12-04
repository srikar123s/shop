# Hardware Shop Operating System (Shop Wholesale & Shop Retail)

An offline-first point-of-sale (POS), smart billing, godown procurement, delivery partner settlement, and contractor ledger (**Khata Book**) system tailored for family-run wholesale and retail hardware, paint, electrical, and building-material stores.

---

## Dual Production APK Flavors

The project builds into two distinct production Android apps that can run side-by-side on the same device:

| Application | APK File Name | Target Use Case | Architecture |
|---|---|---|---|
| **Shop Wholesale** | `app-wholesale-cloud-release.apk` | Multi-counter store collaboration, contractor Khata ledgers, procurement tracking, delivery partners, cloud sync | SQLite + Firebase Cloud Sync + Offline Sync Outbox + Family Pairing |
| **Shop Retail** | `app-retail-local-release.apk` | Fast single-counter billing and walk-in checkout | Pure Standalone SQLite (`STANDALONE_LOCAL=true`, zero cloud overhead) |

---

## Complete Feature Architecture

### 1. Family Device Collaboration, Roles & Offline Sync Outbox
* **Master Device (Owner)** & **Partner Devices**: Family members join via the 6-character Shop Code or QR code and require explicit Master approval before accessing synced shop data.
* **5 Granular Device Permissions** (enforced at UI & action level):
  * `canChangePrice`: Allow changing unit prices during billing.
  * `canManageProducts`: Allow adding, editing, importing (`xlsx`/`csv`), confirming stale rates, toggling active state, or deleting catalog products. When locked, catalog write controls and FABs are hidden.
  * `canCloseOrders`: Allow closing counter orders.
  * `canChangeShortcuts`: Allow editing global/product quantity step shortcuts.
  * `canViewBillTotals`: Allow viewing grand totals and counters.
* **Resilient Sync Outbox Queue (`sync_outbox`)**: Offline changes queue locally with retry backoff, display a pending-count pill and `Retry` banner on Home when items await upload, flush automatically on app resume, and flush prior to manual **Upload & Sync** in Shop Sync.

### 2. Home Dashboard, Saved Drafts & 1-Tap Walk-in
* **1-Tap Walk-in Billing**: Direct hero action on Home to start a walk-in counter bill immediately without mandatory phone/address entry.
* **Saved Draft Orders Banner & Customer Draft Badges**: Non-empty carts persist per customer in local preferences (`DraftOrderService`), appear in the **Saved Draft Orders** card on Home, and show `Draft (X items)` pills in Customer Selection so carts are never lost across calls or restarts.
* **Live Counter KPIs**:
  * **Pending Orders Card**: Live count of open orders with overdue `>3 days` warning badges.
  * **Procurement Card**: Live count of shortages queued for procurement.
  * **Market Price Caution Banner**: Warns when catalog rates have exceeded the configured freshness window (15–90 days, default 30) and links directly to stale items.
  * **Manage Products Review Indicator**: Highlights quick-added `"Other"` items waiting for rate/category review.
* **Family Attribution**: Every order tracks `taken_by` across Recent Orders, Order Details, and History.

### 3. Smart Billing, Customer Rate Memory & Voice/Telugu Search
* **Customer-Specific Last Completed Rate Memory**: Automatically looks up the latest **completed/closed** delivered rate charged to each returning customer (per product, variant, and unit), pre-fills **Last Rate** in product selection, shows the catalog **Max** rate with **1-tap `Use Max` / `Use Last` chips**, and alerts when catalog Max prices were raised since the customer's last bill.
* **Hierarchical Variant Matrix & Bulk Selection**: Supports multi-step configurations (e.g., Size → Colour → Brand) with unit conversions and combination-specific prices.
* **Bilingual Catalog & Reverse Telugu Search**: Switch seamlessly between English and Telugu (`తెలుగు`), search in either English or Telugu script (e.g., typing Telugu terms such as `పెయింట్స్` matches `Paints` across Product Selection, Price List, and Product Admin), and search by category or product name.
* **Voice Search AI**: Microphone search on products, price list, admin catalog, customers, Khata, and History.
* **Cart Continuity, `"Other"` Item Editing & Quick Catalog Creation**: Persistent cart summary bar stays visible during searches; custom `"Other"` items support unit, rate, description, notes, and in-cart editing while flagging new items with `needs_review = 1`.
* **Taxes, Discounts, Round-Off & Post-Save Counter Sheet**:
  * Bill Engine supports custom GST rates (`5%`, `12%`, `18%`, `28%`, or custom), Flat `₹` or `%` discounts (clamped safely to prevent negative totals), and itemized extra charges (Delivery, Loading, Cutting).
  * `OrderPreviewScreen` includes rounded/exact Grand Total editing with a 1-tap Reset, syncs charges back when returning to edit items, and opens a **Post-Save Counter Actions Sheet** (`Paid Cash`, `Paid UPI`, `UPI QR`, `Print 58mm`, `Share`, `Done`) right after saving.

### 4. Auto-Saved Fulfillment & Partial-Delivery Billing
* **Dual-Linked Fulfillment Counters (`GIVEN ⇄ NOT GIVEN / SHORT`)**: Synchronized counters with 1-tap chips (`All Given`, `1 Short`, `2 Short`, `5 Short`, `None Given`).
* **Guaranteed Auto-Save Flush**: Pending fulfillment changes auto-flush immediately before closing an order, opening UPI QR, recording payments, or pressing Back (`PopScope`).
* **Fair Partial Closing & Procurement Isolation**:
  * Closing an order with unfulfilled items gives two explicit choices: **Deliver All 100%** or **Close & Bill Delivered** (bills the customer strictly for delivered quantities, recalculating GST/discounts/total accordingly).
  * Unfulfilled shortages are placed on the **Procurement List**.
  * **Strict Ledger Separation**: Marking items as procured in Procurement only updates purchasing checklists and **never mutates closed customer bills or Khata balances**.
* **1-Tap Repeat Order & Payment Helpers**: Duplicate past bills into a new cart in 1 tap; record payments with `Full` / `50%` quick chips or apply existing customer **Advance** credit (`applyCustomerAdvanceToOrder`) without double-counting cash inflows.

### 5. Procurement Management
* **Rich Shortage Context**: Each procurement card displays product specs, pending quantity, customer name, location, order ID (`#ORD-...`), and date; tapping opens the underlying order.
* **Group Similar Items & Undo**: Toggle **Group Similar Items** to combine demand across orders, mark individual or grouped items as procured with a **4-second `UNDO` bar**, mark all procured with confirmation, or share categorized market buy-lists.

### 6. Khata Book (Contractor Ledgers), Locked Receipts & PDF/QR
* **Search, Sort & Quick Settlement**: Filter/sort accounts by `Highest`, `Overdue (>30d)`, `Recent`, or `Name`; search by customer name, phone, or village/location; accept **Advance ₹** even on settled (`₹0`) accounts with optional persisted WhatsApp receipt opt-in.
* **Immutable Closed Bills & Read-Only Receipts**: Closed bills posted to Khata are locked and open in an authentic receipt view preserving sequential customer bill numbers (`customerBillNumber`) on Share and 58mm Thermal Print.
* **Advance Detection & Overdue Ageing**: Detects overpayments to let you either cap at the due balance or credit the surplus as customer advance (`ADVANCE CREDIT`), and flags overdue accounts (`>30d`).
* **Smart WhatsApp & Dynamic UPI QR**: Normalizes Indian/international phone numbers (`0`, `00`, `+91`, spaces) for direct `wa.me` links, embeds NPCI UPI QR codes encoded with the exact remaining **balance due** on A4 invoices, thermal receipts, and A4 Customer Statements, and exports filtered **Market Udhaar Summary** PDFs.

### 7. Delivery Partners & Settlements
* Manage fleet/auto drivers and saved drop locations in [delivery_partners_screen.dart](file:///c:/Users/srikar/Downloads/all%20projects/shop/lib/screens/delivery_partners_screen.dart) and [delivery_partner_passbook_screen.dart](file:///c:/Users/srikar/Downloads/all%20projects/shop/lib/screens/delivery_partner_passbook_screen.dart).
* Supports **Pay Per Box** (location, box count, custom rate), **Pay for Line** (fixed route fare), **Give Advance / Pay Cash**, smart advance-cut settlement (`cut_full`, `pay_full`, `pay_later`, capped at earned vs advance balance), and deletion protection while a partner has an unsettled balance.

### 8. Evening Closing, Lifetime Analytics & Order History
* **Evening Closing Report**: Browse any date (`<` / `>`), review sales excluding manual `khata_debit` adjustments, inspect Cash / UPI / Other Collections / Udhaar breakdowns plus collection notes/modes, and share 1-tap day-end WhatsApp summaries.
* **Lifetime Business Report (5 Tabs)**:
  * **Financial Health**: Lifetime turnover, collections, net due, and accurate FIFO **Days Sales Outstanding (DSO)**.
  * **Customer Loyalty & Ageing**: Top debtors, overdue ageing buckets, and dormant accounts.
  * **Products & Inventory**: Top-selling & least-selling inventory (`Top Selling` supports Today / Week / Month / All Time by Qty or Revenue).
  * **Partner Leaderboard**: Sales attributed per family/staff member.
  * **Collections Ledger**: Searchable recent `(latest 100)` payments by name, phone, or location.
* **Scalable Order History**: SQL-pushed status/date filters, normalized multi-format phone search, monthly order totals, and safe `.db` restore confirmation.

### 9. Catalog Excel Tools, Price List, Notifications & Storage Backups
* **Price List & Public Rate Card**: Filter recently changed rates, share PDF/WhatsApp price lists, or publish cloud rate cards.
* **Excel Catalog Tools (`xlsx` / `csv`)**: Currency-safe rate parsing (`Rs.`, `INR`, `₹`), **Export Catalog (`.xlsx`)**, `Needs Review` & `Old Rates` filters, and **Confirm All** batch stale-rate verification.
* **Notifications Engine**: Configurable schedules (`Custom Times`, `Hourly`, `Every 2 Hours`) for Pending Orders, Procurement, Daily Closing Report, Market Price Caution (`15–90d`), Overdue Khata Follow-up, Credit Limit alerts, Driver reminders, Unpriced Items, Scheduled Backups (tapping opens **Storage Management**), and Custom Reminders, plus Autostart/Battery Saver guidance.
* **Storage Management & Local Backups**: Monitor cloud/local storage, view cleanup archives & audit logs, see `Last backup` timestamp, download `.db` backups, and restore `.db` backups with double confirmation.

---

## Database Architecture (SQLite)

Powered by `sqflite` (`DatabaseHelper` + DAOs) with UUID `cloud_id` sync metadata and soft deletes (`deleted_at`):
* `customers`: Customer profiles, normalized multi-phone entries, addresses, credit limits, active state.
* `products` & `product_options`: Catalog items, JSON pricing/unit configurations, multi-step options, review flags, and `price_updated_at`.
* `orders`, `order_items`, & `order_item_options`: Order headers (`status`, `estimate_total`, `paid_amount`, `payment_mode`, `taken_by`, `notes` JSON breakdown), line items (`quantity_ordered`, `quantity_given`, `procurement_status`, `product_snapshot`), and selected options.
* `customer_payments`: Cash, UPI, cheque, bank transfer collections, and manual Udhaar ledger entries.
* `price_changes`: Historical catalog rate changes for audit & Price List highlights.
* `delivery_partners`, `delivery_locations`, & `delivery_transactions`: Per-Box, Line, and Advance/Payout ledger entries.
* `sync_outbox`, `storage_archives`, & `storage_audit_logs`: Offline sync queue with retry backoff and storage archive tracking.

---

## Building APKs & Verification

Build both signed flavors (requires `android\key.properties`; copy from `android\key.properties.example`):

```cmd
.\build_both_apks.bat
```

Outputs placed in `build\app\outputs\flutter-apk\`:
1. `app-wholesale-cloud-release.apk` (Cloud Sync flavor)
2. `app-retail-local-release.apk` (Standalone Local flavor via `--dart-define=STANDALONE_LOCAL=true`)

Run static analysis and automated tests:

```cmd
flutter analyze
flutter test --no-pub
```
