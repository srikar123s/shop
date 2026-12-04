import 'package:flutter/material.dart';

class AppDocumentationScreen extends StatefulWidget {
  const AppDocumentationScreen({super.key});

  @override
  State<AppDocumentationScreen> createState() => _AppDocumentationScreenState();
}

class _AppDocumentationScreenState extends State<AppDocumentationScreen> {
  final TextEditingController _searchController = TextEditingController();
  String _searchQuery = '';

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final sections = _getDocSections();
    final filteredSections = _searchQuery.isEmpty
        ? sections
        : sections.where((sec) {
            final matchesTitle =
                sec.title.toLowerCase().contains(_searchQuery.toLowerCase());
            final matchesContent = sec.items.any((item) =>
                item.topic.toLowerCase().contains(_searchQuery.toLowerCase()) ||
                item.details.toLowerCase().contains(_searchQuery.toLowerCase()));
            return matchesTitle || matchesContent;
          }).toList();

    return Scaffold(
      appBar: AppBar(
        title: const Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'App Documentation',
              style: TextStyle(fontWeight: FontWeight.bold, fontSize: 18),
            ),
            Text(
              'Complete Pin-to-Pin Feature & Operation Guide',
              style: TextStyle(fontSize: 11, color: Colors.black54),
            ),
          ],
        ),
      ),
      body: Column(
        children: [
          // Search & Filter Header
          Container(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
            decoration: BoxDecoration(
              color: const Color(0xFF0F766E).withValues(alpha: 0.05),
              border: Border(
                bottom: BorderSide(color: Colors.grey.shade200),
              ),
            ),
            child: TextField(
              controller: _searchController,
              decoration: InputDecoration(
                hintText:
                    'Search features (e.g. Last Rate, UPI, Walk-in, Driver, Khata, Sync)...',
                hintStyle: TextStyle(fontSize: 13, color: Colors.grey.shade500),
                prefixIcon: const Icon(Icons.search, size: 20),
                suffixIcon: _searchQuery.isNotEmpty
                    ? IconButton(
                        icon: const Icon(Icons.clear, size: 18),
                        onPressed: () {
                          _searchController.clear();
                          setState(() => _searchQuery = '');
                        },
                      )
                    : null,
                filled: true,
                fillColor: Colors.white,
                contentPadding: const EdgeInsets.symmetric(vertical: 0, horizontal: 16),
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(12),
                  borderSide: BorderSide(color: Colors.grey.shade300),
                ),
                enabledBorder: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(12),
                  borderSide: BorderSide(color: Colors.grey.shade300),
                ),
              ),
              onChanged: (val) => setState(() => _searchQuery = val.trim()),
            ),
          ),

          // Content List
          Expanded(
            child: filteredSections.isEmpty
                ? Center(
                    child: Padding(
                      padding: const EdgeInsets.all(32),
                      child: Column(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          Icon(Icons.search_off_rounded,
                              size: 48, color: Colors.grey.shade400),
                          const SizedBox(height: 12),
                          Text(
                            'No documentation matches "$_searchQuery"',
                            style: TextStyle(
                                fontWeight: FontWeight.bold,
                                color: Colors.grey.shade700),
                          ),
                          const SizedBox(height: 6),
                          Text(
                            'Try searching for terms like "khata", "qr", "bluetooth", "gst", or "sync".',
                            style: TextStyle(fontSize: 12, color: Colors.grey.shade500),
                            textAlign: TextAlign.center,
                          ),
                        ],
                      ),
                    ),
                  )
                : ListView.builder(
                    padding: const EdgeInsets.all(16),
                    itemCount: filteredSections.length,
                    itemBuilder: (context, index) {
                      final sec = filteredSections[index];
                      return _buildSectionCard(sec, theme);
                    },
                  ),
          ),
        ],
      ),
    );
  }

  Widget _buildSectionCard(_DocSection sec, ThemeData theme) {
    return Card(
      margin: const EdgeInsets.only(bottom: 16),
      elevation: 1,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
      clipBehavior: Clip.antiAlias,
      child: ExpansionTile(
        shape: const Border(),
        collapsedShape: const Border(),
          key: PageStorageKey<String>('doc_${sec.title}_${_searchQuery.isNotEmpty}'),
          initiallyExpanded: _searchQuery.isNotEmpty || sec.initiallyExpanded,
          leading: Container(
            padding: const EdgeInsets.all(8),
            decoration: BoxDecoration(
              color: sec.color.withValues(alpha: 0.12),
              borderRadius: BorderRadius.circular(10),
            ),
            child: Icon(sec.icon, color: sec.color, size: 22),
          ),
          title: Text(
            sec.title,
            style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 15),
          ),
          subtitle: Text(
            sec.subtitle,
            style: TextStyle(fontSize: 11, color: Colors.grey.shade600),
          ),
          children: sec.items.map((item) {
            return Container(
              width: double.infinity,
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 14),
              decoration: BoxDecoration(
                border: Border(
                  top: BorderSide(color: Colors.grey.shade100),
                ),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Container(
                        width: 6,
                        height: 6,
                        decoration: BoxDecoration(
                          color: sec.color,
                          shape: BoxShape.circle,
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          item.topic,
                          style: const TextStyle(
                            fontWeight: FontWeight.bold,
                            fontSize: 13.5,
                          ),
                        ),
                      ),
                      if (item.tag != null)
                        Container(
                          padding: const EdgeInsets.symmetric(
                              horizontal: 6, vertical: 2),
                          decoration: BoxDecoration(
                            color: Colors.grey.shade100,
                            borderRadius: BorderRadius.circular(6),
                            border: Border.all(color: Colors.grey.shade300),
                          ),
                          child: Text(
                            item.tag!,
                            style: TextStyle(
                              fontSize: 9.5,
                              fontWeight: FontWeight.bold,
                              color: Colors.grey.shade700,
                            ),
                          ),
                        ),
                    ],
                  ),
                  const SizedBox(height: 6),
                  Padding(
                    padding: const EdgeInsets.only(left: 14),
                    child: Text(
                      item.details,
                      style: TextStyle(
                        fontSize: 12.5,
                        color: Colors.grey.shade800,
                        height: 1.45,
                      ),
                    ),
                  ),
                  if (item.tip != null) ...[
                    const SizedBox(height: 8),
                    Container(
                      margin: const EdgeInsets.only(left: 14),
                      padding: const EdgeInsets.all(10),
                      decoration: BoxDecoration(
                        color: Colors.amber.shade50,
                        borderRadius: BorderRadius.circular(8),
                        border: Border.all(color: Colors.amber.shade200),
                      ),
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Icon(Icons.lightbulb_outline,
                              size: 16, color: Colors.amber.shade900),
                          const SizedBox(width: 8),
                          Expanded(
                            child: Text(
                              item.tip!,
                              style: TextStyle(
                                fontSize: 11.5,
                                color: const Color(0xFF451A03),
                                fontWeight: FontWeight.w500,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ],
              ),
            );
          }).toList(),
        ),
    );
  }

  List<_DocSection> _getDocSections() {
    return [
      // Section 1: Dual Variants, Roles & Outbox Sync
      _DocSection(
        title: '1. App Architecture, Roles & Sync',
        subtitle:
            'Shop Wholesale vs Shop Retail, 5 device permissions & offline outbox queue',
        icon: Icons.hub_outlined,
        color: const Color(0xFF0F766E),
        initiallyExpanded: true,
        items: [
          _DocItem(
            topic: 'Two Distinct Production APKs',
            tag: 'CORE ARCHITECTURE',
            details:
                'The app builds into two independent Android applications that can run side-by-side:\n'
                '• Shop Wholesale (app-wholesale-cloud-release.apk): Multi-device Cloud Sync, family Master/Partner pairing, Khata Book, procurement tracking, delivery partners, and cloud storage management.\n'
                '• Shop Retail (app-retail-local-release.apk): Pure standalone offline counter billing with zero cloud sync overhead.',
            tip:
                'Both APKs have distinct package IDs and app names so you can install both on one phone without conflict.',
          ),
          _DocItem(
            topic: 'Family Device Pairing & Approval',
            tag: 'SECURITY & FAMILY',
            details:
                '• Master Device (👑): Creates the shop profile, sets business details, and controls device permissions.\n'
                '• Partner Devices (👥): Join via 6-character Shop Code or QR scan, and must be explicitly approved on the Master Device before receiving synced data.',
          ),
          _DocItem(
            topic: '5 Granular Device Permissions',
            tag: 'PERMISSIONS',
            details:
                'Master Device can enable/lock 5 separate permissions for each connected phone:\n'
                '• Allow Changing Unit Prices (lock rates during counter billing)\n'
                '• Allow Managing Products (locks adding, editing, quick-pricing, stale-rate confirming, active toggles, Excel import & deleting products — write controls & FABs are hidden when locked)\n'
                '• Allow Closing Counter Orders\n'
                '• Allow Editing Quantity Step Shortcuts\n'
                '• Allow Viewing Grand Totals & Counters',
          ),
          _DocItem(
            topic: 'Offline SQLite & Sync Outbox Queue',
            tag: 'SYNC ENGINE',
            details:
                'All billing, Khata, catalog, and delivery entries write immediately to local SQLite so counter work never lags offline.\n'
                'When offline on Shop Wholesale, pending syncs wait in the Sync Outbox Queue, display a pending badge + Retry banner on Home, flush automatically when returning to the app, and flush automatically before manual Cloud Sync.',
          ),
        ],
      ),

      // Section 2: Home Dashboard, Walk-in & Saved Drafts
      _DocSection(
        title: '2. Home Dashboard, 1-Tap Walk-in & Drafts',
        subtitle:
            '1-Tap Walk-in, Saved Draft Orders, Pending/Procurement cards & stale price banners',
        icon: Icons.dashboard_customize_outlined,
        color: const Color(0xFF14B8A6),
        items: [
          _DocItem(
            topic: '1-Tap Walk-in Counter Billing',
            tag: 'FAST COUNTER',
            details:
                'Tap "1-Tap Walk-in" in the Home Create Order hero card to jump straight into item selection for walk-in counter buyers without filling out phone or address forms.',
          ),
          _DocItem(
            topic: 'Saved Draft Orders Card & Customer Draft Badges',
            tag: 'DRAFT RECOVERY',
            details:
                'Unfinished carts are saved automatically per customer. Active drafts appear in the "Saved Draft Orders" section on Home (1 tap to resume) and show a "Draft (X items)" badge in Customer Selection.',
            tip:
                'You can build a large order across multiple interruptions or switch between different customers — each customer keeps their own saved draft.',
          ),
          _DocItem(
            topic: 'Live Counter KPIs & Stale Price Caution Banner',
            tag: 'DASHBOARD CARDS',
            details:
                '• Pending Orders Card: Live open bill count with ">3 days" urgent badge; taps straight into Pending History.\n'
                '• Procurement Card: Live items waiting to be procured; taps into Procurement List.\n'
                '• Market Price Caution Banner: Alerts when items exceed your configured rate freshness threshold (15–90 days) and jumps directly to old-rate items.\n'
                '• Manage Products Review Dot: Highlights newly added custom items flagged for rate/category review.',
          ),
          _DocItem(
            topic: 'Family Member Attribution ("Taken by")',
            tag: 'ATTRIBUTION',
            details:
                'Every order automatically records which family/staff device created it and displays it on Recent Orders, Order Details, History, Procurement, and Staff Leaderboards.',
          ),
        ],
      ),

      // Section 3: Order Creation, Last Rate Memory & Search
      _DocSection(
        title: '3. Smart Billing, Last Rate Memory & Search',
        subtitle:
            'Customer Last Rate memory, Telugu + Voice search, "Other" items & Preview counter actions',
        icon: Icons.shopping_cart_checkout_outlined,
        color: const Color(0xFF3B82F6),
        items: [
          _DocItem(
            topic: 'Customer-Specific Last Completed Rate & Use Max Chips',
            tag: 'SMART PRICING',
            details:
                'When creating a bill for a returning customer, the app checks their past COMPLETED/CLOSED bills (ignoring deleted or open bills) per product, variant, and unit:\n'
                '• Automatically pre-fills the customer\'s Last Rate instead of always charging catalog Max.\n'
                '• Displays comparison chips showing both "Last Rate" and "Max: ₹..." with 1-tap "Use Max" / "Use Last" toggles.\n'
                '• Highlights when catalog Max rates were updated higher after the customer\'s last purchase so you never undercharge accidentally.',
            tip:
                'Even if a customer ordered 5 items spread across multiple recent bills or variants, each product independently recalls its own latest completed rate for that variant/unit.',
          ),
          _DocItem(
            topic: 'Bilingual Telugu/English Search & Voice AI',
            tag: 'SMART SEARCH',
            details:
                'Search works across product names and categories in both English and Telugu (for example, typing "పెయింట్స్" also matches "Paints" in Billing, Price List, and Product Admin).\n'
                'Tap the Mic icon on Product, Customer, Price List, Admin, Khata, or History search bars to search hands-free by voice.',
          ),
          _DocItem(
            topic: 'Inline Quick Catalog Add & Editable "Other" Items',
            tag: 'AUTO-CATALOG',
            details:
                '• If a searched item isn\'t in the catalog yet, use "+ Add [Name]" to enter rate, unit, and presets, add to cart immediately, and save to catalog flagged as "Needs Review".\n'
                '• Custom "Other" items in your cart can be tapped to edit name, quantity, unit, rate, description, or notes without deleting and re-adding.',
          ),
          _DocItem(
            topic: 'Cart Continuity, Round-Off & Post-Save Actions Sheet',
            tag: 'COUNTER SPEED',
            details:
                '• Your cart summary bar stays pinned even while typing in search.\n'
                '• In Order Preview, tap the Grand Total to apply counter round-offs (or Reset anytime), toggle GST, Flat/% Discounts, and Extra Charges (loading/auto/cutting).\n'
                '• Going back from Preview preserves adjusted GST/discount/charges cleanly in your cart.\n'
                '• Immediately after saving a bill, a Counter Actions Sheet lets you record Paid Cash, Paid UPI, open UPI QR, Print 58mm, or Share in 1 tap.',
          ),
        ],
      ),

      // Section 4: Billing, Discounts & Tax Engine
      _DocSection(
        title: '4. Discounts, GST & Payment Controls',
        subtitle: 'Tax rates, clamped discounts, extra charges & Advance Credit apply',
        icon: Icons.calculate_outlined,
        color: const Color(0xFF8B5CF6),
        items: [
          _DocItem(
            topic: 'GST, Clamped Discounts & Extra Charges',
            tag: 'BILL ENGINE',
            details:
                '• Add standard (5%, 12%, 18%, 28%) or custom GST rates.\n'
                '• Apply Flat (₹) or Percentage (%) discounts — strictly clamped between ₹0 and bill total (0–100%) to prevent negative invoices.\n'
                '• Itemize delivery, loading, cutting, or packing charges clearly on invoices.',
          ),
          _DocItem(
            topic: 'Record Payment with Full/50% Chips & Advance Adjust',
            tag: 'PAYMENT DIALOG',
            details:
                'When recording payment on an open or completed order:\n'
                '• Use "Full" or "50%" quick-fill chips for instant counter entry.\n'
                '• If the customer holds existing Advance Credit, apply it directly onto the bill without creating duplicate Cash collection rows in daily reports.',
          ),
        ],
      ),

      // Section 5: Fulfillment & Partial Closing
      _DocSection(
        title: '5. Fulfillment, Shortages & Repeat Order',
        subtitle: 'Dual-linked Given/Short counters, auto-save flush & billing only delivered items',
        icon: Icons.fact_check_outlined,
        color: const Color(0xFFEC4899),
        items: [
          _DocItem(
            topic: 'Dual-Linked Counters & Auto-Save Flush',
            tag: 'FULFILLMENT UI',
            details:
                'Adjusting GIVEN automatically updates NOT GIVEN (SHORT), with 1-tap chips ([All Given], [1 Short], [2 Short], [5 Short], [None Given]).\n'
                'Pending counter changes flush automatically to SQLite whenever you tap Close Order, UPI QR, Record Payment, or press Back — eliminating lost updates.',
          ),
          _DocItem(
            topic: 'Closing Orders with Shortages (Strict Delivered Billing)',
            tag: 'PARTIAL CLOSE',
            details:
                'When unfulfilled units remain while closing a bill, choose between:\n'
                '• Deliver All 100%: Marks remaining items given and bills the full order.\n'
                '• Close & Bill Delivered: Bills the customer strictly for delivered quantities (adjusting subtotal, GST, discounts & total) and sends shortages to your Procurement List.',
            tip:
                'Marking items procured later in Procurement does NOT alter a closed bill or the customer\'s Khata balance. Bill newly arrived goods cleanly in a new order when handed over.',
          ),
          _DocItem(
            topic: '1-Tap "Repeat Order" (Duplicate Past Bill)',
            tag: 'PRODUCTIVITY',
            details:
                'Open any past order and tap Repeat Order in the top bar to load all its items, variants, and quantities into a fresh cart in 1 second.',
          ),
        ],
      ),

      // Section 6: Khata Book, Receipts & Dynamic QR
      _DocSection(
        title: '6. Khata Book (Udhaar), Statements & UPI QR',
        subtitle: 'Search by location, Advance ₹ on settled accounts, WhatsApp & locked receipts',
        icon: Icons.account_balance_wallet_outlined,
        color: const Color(0xFFD97706),
        items: [
          _DocItem(
            topic: 'Search by Village/Location, Smart Sorting & Advance ₹',
            tag: 'KHATA LIST',
            details:
                '• Search Khata customers by Name, Phone Number, or Address/Village.\n'
                '• Sort by Highest Due, Most Overdue (>30d), Recent Activity, or Name.\n'
                '• Receive Advance Payments ("Advance ₹") even on settled ₹0 customer cards.\n'
                '• Toggle "Send WhatsApp payment receipt" remembers your preference automatically.',
          ),
          _DocItem(
            topic: 'Passbook, Advance Credit Settlement & Locked Bills',
            tag: 'PASSBOOK SECURITY',
            details:
                '• 🔴 YOU GAVE (Bills & Manual Udhaar) vs 🟢 YOU GOT (Cash/UPI/Cheque/Bank collections) with automatic running balance.\n'
                '• Overpaying above due balance lets you either Cap at Due or record the surplus as Advance Credit (shown clearly as ADVANCE CREDIT on statements).\n'
                '• Tapping closed bills opens locked read-only receipts preserving sequential customer bill numbers on both Share and 58mm Print.',
          ),
          _DocItem(
            topic: 'WhatsApp Reminders, Market Summary & Balance-Due QR',
            tag: 'COLLECTIONS',
            details:
                '• Phone numbers with spaces, leading 0/00, or +91 normalize automatically for reliable WhatsApp links.\n'
                '• Dynamic NPCI UPI QR codes on A4 PDFs, thermal receipts, and Customer Statements encode the exact remaining balance due.\n'
                '• Share Market Udhaar Summary exports strictly the currently filtered list.',
          ),
        ],
      ),

      // Section 7: Procurement Management
      _DocSection(
        title: '7. Procurement List & Godown Purchasing',
        subtitle: 'Order context, Group Similar Items, 4s Undo & WhatsApp buy-list sharing',
        icon: Icons.inventory_2_outlined,
        color: const Color(0xFF0284C7),
        items: [
          _DocItem(
            topic: 'Full Shortage Context & Order Jump',
            tag: 'GODOWN TRACKING',
            details:
                'Each shortage displays product details, pending qty, customer name, location, order ID (#ORD-...), and date. Tap any card to jump directly to its Order Details.',
          ),
          _DocItem(
            topic: 'Group Similar Items, Mark Procured & 4-Second UNDO',
            tag: 'WORKFLOW',
            details:
                '• Toggle "Group Similar Items" to combine matching shortages across multiple customers when buying at the market or godown.\n'
                '• Mark individual items, grouped items, or Mark All as Procured — with an instant 4-second UNDO button if tapped by mistake.\n'
                '• Share clean category-grouped or item-grouped buy-lists via WhatsApp.',
          ),
        ],
      ),

      // Section 8: Delivery Partners & Tempo Settlements
      _DocSection(
        title: '8. Delivery Partners & Tempo/Auto Ledger',
        subtitle: 'Pay Per Box, Pay for Line, Advances & capped advance settlements',
        icon: Icons.local_shipping_outlined,
        color: const Color(0xFF0EA5E9),
        items: [
          _DocItem(
            topic: 'Driver Passbook: Per Box, Line Fare & Advances',
            tag: 'DELIVERY LEDGER',
            details:
                'Track tempo/auto partners and saved drop locations with 3 clear entry modes:\n'
                '• Pay Per Box: Pick location, enter total boxes (calculates total accurately even for single-tier custom rates), and add notes.\n'
                '• Pay for Line: Fixed full route fare (e.g., ₹700–₹1500).\n'
                '• Give Advance / Pay Cash: Record bulk advances or payouts.',
          ),
          _DocItem(
            topic: 'Smart Advance Recovery & Delete Guard',
            tag: 'SETTLEMENT SAFETY',
            details:
                'Choose whether to cut earned trip pay from a driver\'s Advance Balance (Cut Full, Pay Full Cash, or Pay Later), with deductions safely capped at available earned/advance amounts.\n'
                'Partners with an unsettled positive due or advance balance cannot be deleted until settled.',
          ),
        ],
      ),

      // Section 9: Notifications & Scheduling
      _DocSection(
        title: '9. Automated Notifications & Custom Reminders',
        subtitle: 'Pending orders, procurement, closing report, Khata, backup & custom alerts',
        icon: Icons.notifications_active_outlined,
        color: const Color(0xFFD97706),
        items: [
          _DocItem(
            topic: 'Complete Alert Categories & Schedules',
            tag: 'ALERTS ENGINE',
            details:
                'Configure notification modes (Custom Times, Every 1 Hour, Every 2 Hours) and cloud-synced settings for:\n'
                '• Pending Orders & Procurement reminders\n'
                '• Daily Closing Report summary notification (excludes deleted bills)\n'
                '• Market Price Caution (15–90 days)\n'
                '• Overdue Khata Follow-up & Credit Limit alerts\n'
                '• Driver / Delivery Partner reminders & Unpriced Item warnings\n'
                '• Local Backup Reminders (tapping opens Storage Management)\n'
                '• Custom Shop Reminders with custom title, note, time & weekdays.',
            tip:
                'If alarms delay on Android phones, open Settings > Autostart & Battery Saver Guide and set Battery to Unrestricted.',
          ),
        ],
      ),

      // Section 10: Thermal Printing, PDF & Delivery Challan
      _DocSection(
        title: '10. Thermal Printing (58mm) & PDF Invoices',
        subtitle: 'Bluetooth receipts with UPI QR, A4 tax invoices & no-price Delivery Challan',
        icon: Icons.print_outlined,
        color: const Color(0xFF475569),
        items: [
          _DocItem(
            topic: '58mm Bluetooth Thermal Print, A4 PDF & Delivery Challan',
            tag: 'PRINT & SHARE',
            details:
                '• Thermal Print (58mm): Compact POS slip with shop info, sequential bill number, itemized totals, and balance-due QR.\n'
                '• A4 PDF Invoice: Customer name, phone, address, GSTIN, Paid & Balance Due rows, Dynamic UPI QR, and Digital Stamp/Signature.\n'
                '• Delivery Challan: Dispatch slip listing items, quantities, and delivery address with prices omitted.',
          ),
        ],
      ),

      // Section 11: Evening Closing & Lifetime Analytics
      _DocSection(
        title: '11. Evening Closing & Lifetime Business Report',
        subtitle: 'Date stepping, Cash/UPI/Other breakdowns, FIFO DSO & 5 lifetime tabs',
        icon: Icons.analytics_outlined,
        color: const Color(0xFF059669),
        items: [
          _DocItem(
            topic: 'Evening Closing Report (Any Date)',
            tag: 'DAY-END REPORT',
            details:
                'Use < and > arrows to check today or any past date. Displays net sales (excluding manual khata_debit entries), Cash / UPI / Other Collections / Credit (Udhaar) totals, itemized collection notes/modes, and 1-tap WhatsApp sharing.',
          ),
          _DocItem(
            topic: 'Lifetime Business Report (5 Tabs) & Top Selling',
            tag: 'ANALYTICS',
            details:
                '• Financial Health: Turnover, collections, and FIFO Days Sales Outstanding (DSO).\n'
                '• Customer Loyalty: Top debtors, overdue ageing & dormant customers.\n'
                '• Products & Inventory: Top & least selling items (plus Today / Week / Month / All-Time view in Top Selling Products).\n'
                '• Partner Leaderboard: Sales breakdown per family/staff device.\n'
                '• Collections Ledger: Latest 100 payments searchable by name, phone, or location.',
          ),
        ],
      ),

      // Section 12: Catalog Excel, Price List & Stale Confirmation
      _DocSection(
        title: '12. Catalog Admin, Excel Export & Price List',
        subtitle: 'Import/Export .xlsx, Needs Review, Confirm All stale rates & digital rate cards',
        icon: Icons.table_chart_outlined,
        color: const Color(0xFF6366F1),
        items: [
          _DocItem(
            topic: 'Excel/CSV Import, Catalog Export (.xlsx) & Stale Rate Batch Confirm',
            tag: 'CATALOG TOOLS',
            details:
                '• Bulk upload via .xlsx or .csv (safely parses currency formats like "Rs. 120", "INR 400", "₹ 1,250.50") or export your full product catalog via "Export Catalog (.xlsx)".\n'
                '• Filter by "Needs Review" or "Old Rates >Xd", then verify single items or use "Confirm All" in 1 tap.\n'
                '• Share customer-friendly PDF/WhatsApp Price Lists or publish Cloud Public Rate Cards.',
          ),
        ],
      ),

      // Section 13: Settings, Backups & Storage Management
      _DocSection(
        title: '13. Shop Settings, Storage & DB Backup/Restore',
        subtitle: 'Branding, Digital Stamp, Language, Storage Monitor & .db Backup/Restore',
        icon: Icons.settings_suggest_outlined,
        color: const Color(0xFF334155),
        items: [
          _DocItem(
            topic: 'Branding, Language (English / తెలుగు) & Data Safety',
            tag: 'CUSTOMIZATION',
            details:
                'Set Shop Name, Phone, Address, GSTIN, UPI ID, and Authorized Signatory stamp, switch between English and తెలుగు anytime, or use protected History/Catalog/Factory resets with double confirmation.',
          ),
          _DocItem(
            topic: 'Storage Management, Backup Timestamp & .db Restore',
            tag: 'BACKUP & STORAGE',
            details:
                'Open Storage Management from Settings or Backup Notifications to inspect database & cloud usage, view archive/cleanup audit logs, check your exact "Last backup" timestamp, export a full ".db" backup, or restore a ".db" backup with confirmation (also available from History).',
          ),
        ],
      ),
    ];
  }
}

class _DocSection {
  const _DocSection({
    required this.title,
    required this.subtitle,
    required this.icon,
    required this.color,
    required this.items,
    this.initiallyExpanded = false,
  });

  final String title;
  final String subtitle;
  final IconData icon;
  final Color color;
  final List<_DocItem> items;
  final bool initiallyExpanded;
}

class _DocItem {
  const _DocItem({
    required this.topic,
    required this.details,
    this.tag,
    this.tip,
  });

  final String topic;
  final String details;
  final String? tag;
  final String? tip;
}
