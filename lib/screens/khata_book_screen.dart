import 'dart:io';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:share_plus/share_plus.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:shop/database/database_helper.dart';
import 'package:shop/l10n/app_localizations.dart';
import 'package:shop/models/customer.dart';
import 'package:shop/repositories/customer_repository.dart';
import 'package:shop/repositories/order_repository.dart';
import 'package:shop/repositories/product_repository.dart';
import 'package:shop/screens/customer_khata_passbook_screen.dart';
import 'package:shop/services/excel_customer_service.dart';
import 'package:shop/services/invoice_pdf_service.dart';
import 'package:shop/services/shop_customization_service.dart';
import 'package:shop/services/top_notification_service.dart';
import 'package:shop/services/voice_search_service.dart';
import 'package:shop/widgets/customer_import_dialog.dart';
import 'package:shop/widgets/khata_recent_bills_grid.dart';
import 'package:shop/widgets/phone_picker_modal.dart';

class KhataBookScreen extends StatefulWidget {
  const KhataBookScreen({
    super.key,
    required this.customerRepository,
    required this.orderRepository,
    required this.productRepository,
    this.initialFilter = 'due',
  });

  final CustomerRepository customerRepository;
  final OrderRepository orderRepository;
  final ProductRepository productRepository;
  final String initialFilter;

  @override
  State<KhataBookScreen> createState() => _KhataBookScreenState();
}

class _KhataBookScreenState extends State<KhataBookScreen> {
  static const int _pageSize = 60;
  final TextEditingController _searchController = TextEditingController();
  List<Map<String, dynamic>> _khataList = [];
  List<Map<String, dynamic>> _filteredList = [];
  Map<String, dynamic> _metrics = {};
  bool _loading = true;
  int _visibleCount = _pageSize;
  String _filter = 'due'; // 'due', 'overdue30', 'all', 'settled'
  String _sortBy = 'due_desc'; // 'due_desc', 'ageing_desc', 'name_asc', 'recent'
  String? _selectedLocation;

  List<String> get _allLocations {
    final locs = _khataList
        .map((item) => (item['customer_location'] as String?)?.trim() ?? '')
        .where((loc) => loc.isNotEmpty)
        .toSet()
        .toList()
      ..sort();
    return locs;
  }

  double get _locationTotalDue {
    final list = _selectedLocation == null
        ? _khataList
        : _khataList.where((item) => ((item['customer_location'] as String?)?.trim() ?? '') == _selectedLocation);
    return list.fold(0.0, (sum, item) {
      final due = (item['balance_due'] as num?)?.toDouble() ?? 0.0;
      return sum + (due > 0 ? due : 0.0);
    });
  }

  double get _locationTotalCollected {
    final list = _selectedLocation == null
        ? _khataList
        : _khataList.where((item) => ((item['customer_location'] as String?)?.trim() ?? '') == _selectedLocation);
    return list.fold(0.0, (sum, item) {
      final paid = (item['total_paid'] as num?)?.toDouble() ?? 0.0;
      return sum + paid;
    });
  }

  @override
  void initState() {
    super.initState();
    _filter = widget.initialFilter;
    _loadKhata();
  }

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  Future<void> _loadKhata() async {
    setState(() => _loading = true);
    try {
      final list = await DatabaseHelper.instance.getCustomerKhataList();
      final metrics = await DatabaseHelper.instance.getKhataSummaryMetrics(list);
      if (!mounted) return;
      setState(() {
        _khataList = list;
        _metrics = metrics;
        _visibleCount = _pageSize;
        _computeFilteredAndSortedList();
        _loading = false;
      });
    } catch (e, stack) {
      debugPrint('Error loading khata list: $e\n$stack');
      if (!mounted) return;
      setState(() {
        _loading = false;
      });
    }
  }

  void _computeFilteredAndSortedList() {
    final query = _searchController.text.trim().toLowerCase();
    var list = _khataList.where((item) {
      final due = (item['balance_due'] as num?)?.toDouble() ?? 0.0;
      final days = (item['days_overdue'] as num?)?.toInt() ?? 0;

      if (_filter == 'due' && due <= 0.01) return false;
      if (_filter == 'advance' && due >= -0.01) return false;
      if (_filter == 'overdue30' && (due <= 0.01 || days < 30)) return false;
      if (_filter == 'over_limit' && item['is_over_limit'] != true) return false;
      if (_filter == 'settled' && (due > 0.01 || due < -0.01)) return false;

      if (_selectedLocation != null) {
        final loc = (item['customer_location'] as String?)?.trim() ?? '';
        if (loc != _selectedLocation) return false;
      }

      final name = (item['customer_name'] as String?)?.toLowerCase() ?? '';
      final phone = (item['customer_phone'] as String?)?.toLowerCase() ?? '';
      final locText =
          (item['customer_location'] as String?)?.toLowerCase() ?? '';
      if (query.isNotEmpty &&
          !name.contains(query) &&
          !phone.contains(query) &&
          !locText.contains(query)) {
        return false;
      }
      return true;
    }).toList();

    // Sort list
    if (_sortBy == 'due_desc') {
      list.sort((a, b) {
        final dueA = (a['balance_due'] as num?)?.toDouble() ?? 0.0;
        final dueB = (b['balance_due'] as num?)?.toDouble() ?? 0.0;
        return dueB.compareTo(dueA);
      });
    } else if (_sortBy == 'ageing_desc') {
      list.sort((a, b) {
        final daysA = (a['days_overdue'] as num?)?.toInt() ?? 0;
        final daysB = (b['days_overdue'] as num?)?.toInt() ?? 0;
        return daysB.compareTo(daysA);
      });
    } else if (_sortBy == 'name_asc') {
      list.sort((a, b) {
        final nameA = (a['customer_name'] as String? ?? '').toLowerCase();
        final nameB = (b['customer_name'] as String? ?? '').toLowerCase();
        return nameA.compareTo(nameB);
      });
    } else if (_sortBy == 'recent') {
      DateTime latestActivity(Map<String, dynamic> row) {
        final ord = DateTime.tryParse(row['last_order_date']?.toString() ?? '');
        final pay = DateTime.tryParse(row['last_payment_date']?.toString() ?? '');
        if (ord == null) return pay ?? DateTime.fromMillisecondsSinceEpoch(0);
        if (pay == null) return ord;
        return ord.isAfter(pay) ? ord : pay;
      }

      list.sort((a, b) => latestActivity(b).compareTo(latestActivity(a)));
    }

    _filteredList = list;
  }

  void _applyFilterAndSort() {
    setState(() {
      _visibleCount = _pageSize;
      _computeFilteredAndSortedList();
    });
  }

  Future<void> _importCustomersFile() async {
    try {
      final result = await FilePicker.platform.pickFiles(
        type: FileType.custom,
        allowedExtensions: ['xlsx', 'csv'],
      );
      if (result == null || result.files.isEmpty || result.files.first.path == null) {
        return;
      }

      final file = File(result.files.first.path!);
      final parsedList = await ExcelCustomerService.parseCustomersFromFile(
        file,
        widget.customerRepository,
      );

      if (!mounted) return;

      if (parsedList.isEmpty) {
        TopNotificationService.showTopNotification(
          context: context,
          message:
              'No valid customers found in file. Please ensure shop/customer names are present.',
        );
        return;
      }

      await showCustomerImportDialog(
        context: context,
        candidates: parsedList,
        customerRepository: widget.customerRepository,
        onImportComplete: () => _loadKhata(),
      );
    } catch (e) {
      if (!mounted) return;
      TopNotificationService.showTopNotification(
        context: context,
        message: 'Failed to read file: $e',
      );
    }
  }

  Future<void> _callCustomer(String? rawPhone, {String customerName = 'Customer'}) async {
    if (rawPhone == null || rawPhone.isEmpty) {
      TopNotificationService.showTopNotification(
        context: context,
        message: 'No phone number recorded for this customer',
      );
      return;
    }
    final numbers = Customer.extractNumbers(rawPhone);
    if (numbers.isEmpty) {
      TopNotificationService.showTopNotification(
        context: context,
        message: 'No valid phone number found',
      );
      return;
    }

    String phoneToCall = numbers.first;
    if (numbers.length > 1) {
      final chosen = await showPhonePickerModal(
        context: context,
        customerName: customerName,
        phoneNumbers: numbers,
        actionTitle: 'Call Customer',
      );
      if (chosen == null) return;
      phoneToCall = chosen;
    }

    final clean = phoneToCall.replaceAll(RegExp(r'[^0-9+]'), '');
    final uri = Uri(scheme: 'tel', path: clean);
    try {
      if (await canLaunchUrl(uri)) {
        await launchUrl(uri);
      } else {
        await launchUrl(uri, mode: LaunchMode.externalApplication);
      }
    } catch (_) {
      if (!mounted) return;
      TopNotificationService.showTopNotification(
        context: context,
        message: 'Could not dial $phoneToCall',
      );
    }
  }

  Future<void> _sendWhatsAppMessage(String? rawPhone, String text, {String customerName = 'Customer'}) async {
    if (rawPhone != null && rawPhone.isNotEmpty) {
      final numbers = Customer.extractNumbers(rawPhone);
      String? phoneToMsg;
      if (numbers.length > 1) {
        phoneToMsg = await showPhonePickerModal(
          context: context,
          customerName: customerName,
          phoneNumbers: numbers,
          actionTitle: 'Send WhatsApp Reminder',
        );
        if (phoneToMsg == null) return;
      } else if (numbers.isNotEmpty) {
        phoneToMsg = numbers.first;
      }

      if (phoneToMsg != null && phoneToMsg.isNotEmpty) {
        final fullPhone = Customer.formatWhatsAppPhone(phoneToMsg);
        final encoded = Uri.encodeComponent(text);
        final appUri = Uri.parse('whatsapp://send?phone=$fullPhone&text=$encoded');
        final webUri = Uri.parse('https://wa.me/$fullPhone?text=$encoded');
        try {
          if (await canLaunchUrl(appUri)) {
            await launchUrl(appUri, mode: LaunchMode.externalApplication);
            return;
          }
          if (await canLaunchUrl(webUri)) {
            await launchUrl(webUri, mode: LaunchMode.externalApplication);
            return;
          }
        } catch (_) {}
      }
    }
    // Fallback to SharePlus
    await Share.share(text);
  }

  void _showWhatsAppReminderOptions(Map<String, dynamic> item) {
    final customerName = item['customer_name'] as String;
    final customerPhone = item['customer_phone'] as String?;
    final balanceDue = (item['balance_due'] as num?)?.toDouble() ?? 0.0;
    final days = (item['days_overdue'] as num?)?.toInt() ?? 0;
    final shopName = ShopCustomizationService.instance.shopName;
    final upiId = ShopCustomizationService.instance.upiId;
    final dueStr = balanceDue.toStringAsFixed(2);

    final templates = [
      {
        'title': '🌟 Friendly / Gentle Reminder',
        'desc': 'Polite reminder with UPI ID',
        'text':
            '🙏 *Payment Reminder from $shopName*\nDear *$customerName*,\nThis is a gentle reminder that a balance of *₹ $dueStr* is pending in your account.'
                '${upiId.isNotEmpty ? "\n\nYou can pay via UPI to: *$upiId*" : ""}'
                '\n\nPlease settle at your earliest convenience. Thank you! - *$shopName*',
      },
      {
        'title': '⚠️ Overdue Notice (${days > 0 ? "$days days pending" : "Urgent"})',
        'desc': 'For older pending balances',
        'text':
            '⚠️ *Account Due Notice - $shopName*\nDear *$customerName*,\nYour bill balance of *₹ $dueStr* has been pending for *$days days*.'
                '${upiId.isNotEmpty ? "\nPay instantly via UPI: *$upiId*" : ""}'
                '\nPlease clear this balance today to avoid disruption in credit supply.\nThank you! - *$shopName*',
      },
      if (upiId.trim().isNotEmpty)
        {
          'title': '💳 Clear Amount + UPI Details',
          'desc': 'Includes your UPI ID & exact balance for fast GPay/PhonePe payment',
          'text':
              '💳 *Pay Bill Easily - $shopName*\nCustomer: *$customerName*\nAmount Due: *₹ $dueStr*\n'
                  'UPI ID: *${upiId.trim()}*\n_(Open GPay / PhonePe / Paytm → Pay to UPI ID above)_\n'
                  'Thank you! - *$shopName*',
        },
    ];

    showModalBottomSheet<void>(
      context: context,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (ctx) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(18, 18, 18, 20),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  const Row(
                    children: [
                      Icon(Icons.chat_outlined, color: Color(0xFF25D366)),
                      SizedBox(width: 8),
                      Text(
                        'Send WhatsApp Reminder',
                        style: TextStyle(
                            fontSize: 17, fontWeight: FontWeight.bold),
                      ),
                    ],
                  ),
                  IconButton(
                    icon: const Icon(Icons.close),
                    onPressed: () => Navigator.pop(ctx),
                  ),
                ],
              ),
              const SizedBox(height: 6),
              Text(
                'Select reminder template for $customerName (Due: ₹ $dueStr):',
                style: TextStyle(fontSize: 13, color: Colors.grey.shade600),
              ),
              const SizedBox(height: 14),
              ...templates.map((t) {
                return Card(
                  margin: const EdgeInsets.only(bottom: 10),
                  elevation: 0,
                  color: Colors.grey.shade50,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(12),
                    side: BorderSide(color: Colors.grey.shade300),
                  ),
                  child: ListTile(
                    title: Text(t['title']!,
                        style: const TextStyle(
                            fontWeight: FontWeight.bold, fontSize: 14)),
                    subtitle: Text(t['desc']!,
                        style: const TextStyle(fontSize: 12)),
                    trailing: const Icon(Icons.send_rounded,
                        color: Color(0xFF25D366), size: 20),
                    onTap: () async {
                      Navigator.pop(ctx);
                      await _sendWhatsAppMessage(
                        customerPhone,
                        t['text']!,
                        customerName: customerName,
                      );
                    },
                  ),
                );
              }),
            ],
          ),
        ),
      ),
    );
  }

  Future<void> _showQuickReceivePaymentDialog(Map<String, dynamic> item) async {
    final customerId = item['customer_id'] as int;
    final customerName = item['customer_name'] as String;
    final customerPhone = item['customer_phone'] as String?;
    final balanceDue = (item['balance_due'] as num?)?.toDouble() ?? 0.0;

    final recentBills = await DatabaseHelper.instance
        .getCustomerRecentBillsForKhata(customerId, limit: 6);
    if (!mounted) return;

    final amountCtrl = TextEditingController(
      text: balanceDue > 0
          ? (balanceDue % 1 == 0
              ? balanceDue.toInt().toString()
              : balanceDue.toStringAsFixed(2))
          : '',
    );
    final prefs = await SharedPreferences.getInstance();
    if (!mounted) return;
    final notesCtrl = TextEditingController();
    String paymentMode = 'Cash';
    bool sendWhatsAppReceipt = prefs.getBool('khata_send_wa_receipt') ?? false;

    try {
      final received = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDState) => AlertDialog(
          shape:
              RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
          title: Row(
            children: [
              Container(
                padding: const EdgeInsets.all(6),
                decoration: BoxDecoration(
                  color: Colors.teal.shade50,
                  borderRadius: BorderRadius.circular(8),
                ),
                child: const Icon(Icons.payments_outlined,
                    color: Color(0xFF0F766E), size: 22),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  'Receive Payment - $customerName',
                  style: const TextStyle(
                      fontWeight: FontWeight.bold, fontSize: 16),
                  overflow: TextOverflow.ellipsis,
                ),
              ),
            ],
          ),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                  decoration: BoxDecoration(
                    color: Colors.red.shade50,
                    borderRadius: BorderRadius.circular(8),
                    border: Border.all(color: Colors.red.shade200),
                  ),
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      const Text('Total Balance Due:',
                          style: TextStyle(
                              fontSize: 12, fontWeight: FontWeight.bold)),
                      Text(
                        '₹ ${balanceDue.toStringAsFixed(2)}',
                        style: TextStyle(
                            fontSize: 15,
                            fontWeight: FontWeight.bold,
                            color: Colors.red.shade800),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 12),

                // Quick Amount Chips
                Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  children: [
                    if (balanceDue > 0)
                      ActionChip(
                        label: Text('Full (₹${balanceDue.toStringAsFixed(0)})'),
                        backgroundColor: Colors.teal.shade50,
                        onPressed: () => setDState(() {
                          amountCtrl.text = balanceDue % 1 == 0
                              ? balanceDue.toInt().toString()
                              : balanceDue.toStringAsFixed(2);
                        }),
                      ),
                    ActionChip(
                      label: const Text('₹500'),
                      onPressed: () => setDState(() => amountCtrl.text = '500'),
                    ),
                    ActionChip(
                      label: const Text('₹1,000'),
                      onPressed: () =>
                          setDState(() => amountCtrl.text = '1000'),
                    ),
                    ActionChip(
                      label: const Text('₹2,000'),
                      onPressed: () =>
                          setDState(() => amountCtrl.text = '2000'),
                    ),
                    ActionChip(
                      label: const Text('₹5,000'),
                      onPressed: () =>
                          setDState(() => amountCtrl.text = '5000'),
                    ),
                  ],
                ),
                KhataRecentBillsGrid(
                  bills: recentBills,
                  currentAmountText: amountCtrl.text,
                  onSelectAmount: (amount) => setDState(() {
                    amountCtrl.text = amount % 1 == 0
                        ? amount.toInt().toString()
                        : amount.toStringAsFixed(2);
                  }),
                ),
                const SizedBox(height: 12),

                TextField(
                  controller: amountCtrl,
                  keyboardType:
                      const TextInputType.numberWithOptions(decimal: true),
                  decoration: const InputDecoration(
                    labelText: 'Amount Received (₹) *',
                    border: OutlineInputBorder(),
                    prefixText: '₹ ',
                    isDense: true,
                  ),
                  autofocus: true,
                  onChanged: (val) => setDState(() {}),
                ),
                Builder(
                  builder: (context) {
                    final entered =
                        double.tryParse(amountCtrl.text.trim()) ?? 0.0;
                    if (entered > balanceDue && entered > 0) {
                      final advance = balanceDue <= 0 ? entered : entered - balanceDue;
                      return Container(
                        margin: const EdgeInsets.only(top: 8),
                        padding: const EdgeInsets.all(8),
                        decoration: BoxDecoration(
                          color: Colors.amber.shade50,
                          borderRadius: BorderRadius.circular(8),
                          border: Border.all(color: Colors.amber.shade300),
                        ),
                        child: Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Icon(Icons.info_outline,
                                size: 16, color: Colors.amber.shade900),
                            const SizedBox(width: 6),
                            Expanded(
                              child: Text(
                                balanceDue > 0
                                    ? 'Current due is ₹${balanceDue.toStringAsFixed(2)}. The extra ₹${advance.toStringAsFixed(2)} will be credited as ADVANCE PAYMENT for future bills.'
                                    : 'No pending due. ₹${advance.toStringAsFixed(2)} will be credited as ADVANCE PAYMENT for future bills.',
                                style: TextStyle(
                                    fontSize: 11,
                                    color: Colors.amber.shade900,
                                    fontWeight: FontWeight.bold),
                              ),
                            ),
                          ],
                        ),
                      );
                    }
                    return const SizedBox.shrink();
                  },
                ),
                const SizedBox(height: 14),

                const Text('Payment Mode:',
                    style:
                        TextStyle(fontSize: 12, fontWeight: FontWeight.bold)),
                const SizedBox(height: 6),
                Wrap(
                  spacing: 8,
                  children: [
                    'Cash',
                    'UPI',
                    'Cheque',
                    'Bank Transfer',
                  ].map((mode) {
                    final isSel = paymentMode == mode;
                    return ChoiceChip(
                      label: Text(mode),
                      selected: isSel,
                      selectedColor: const Color(0xFF0F766E),
                      labelStyle: TextStyle(
                        color: isSel ? Colors.white : Colors.black87,
                        fontWeight:
                            isSel ? FontWeight.bold : FontWeight.normal,
                      ),
                      onSelected: (val) {
                        if (val) setDState(() => paymentMode = mode);
                      },
                    );
                  }).toList(),
                ),
                const SizedBox(height: 12),

                TextField(
                  controller: notesCtrl,
                  decoration: const InputDecoration(
                    labelText: 'Notes / Reference (Optional)',
                    border: OutlineInputBorder(),
                    hintText: 'e.g. Paid at counter / GPay ref',
                    isDense: true,
                  ),
                ),
                const SizedBox(height: 10),

                CheckboxListTile(
                  contentPadding: EdgeInsets.zero,
                  visualDensity: VisualDensity.compact,
                  title: const Text('Send WhatsApp confirmation receipt',
                      style: TextStyle(fontSize: 12)),
                  value: sendWhatsAppReceipt,
                  onChanged: (val) {
                    final next = val ?? false;
                    prefs.setBool('khata_send_wa_receipt', next);
                    setDState(() => sendWhatsAppReceipt = next);
                  },
                ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('Cancel'),
            ),
            FilledButton(
              style: FilledButton.styleFrom(
                backgroundColor: const Color(0xFF0F766E),
              ),
              onPressed: () => Navigator.pop(ctx, true),
              child: const Text('Save Payment'),
            ),
          ],
        ),
      ),
    );

    if (received == true && mounted) {
      double amount = double.tryParse(amountCtrl.text.trim()) ?? 0.0;
      if (amount <= 0) return;

      if (amount > balanceDue) {
        final advance = balanceDue <= 0 ? amount : amount - balanceDue;
        final confirmAdvance = await showDialog<String>(
          context: context,
          builder: (actx) => AlertDialog(
            shape:
                RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
            title: const Row(
              children: [
                Icon(Icons.account_balance_wallet_outlined,
                    color: Color(0xFF0F766E)),
                SizedBox(width: 8),
                Text('Advance Payment Notice'),
              ],
            ),
            content: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('Customer\'s balance due is ₹${balanceDue.toStringAsFixed(2)}.'),
                Text('Entered payment: ₹${amount.toStringAsFixed(2)}.\n'),
                Container(
                  padding: const EdgeInsets.all(10),
                  decoration: BoxDecoration(
                    color: Colors.teal.shade50,
                    borderRadius: BorderRadius.circular(8),
                    border: Border.all(color: Colors.teal.shade200),
                  ),
                  child: Text(
                    'The remaining amount of ₹${advance.toStringAsFixed(2)} will be considered as ADVANCE PAYMENT and will be settled with future bills.',
                    style: const TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w600,
                        color: Color(0xFF0F766E)),
                  ),
                ),
                const SizedBox(height: 12),
                const Text(
                    'Would you like to accept this advance or cap at the exact balance due?'),
              ],
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(actx, 'cancel'),
                child: const Text('Cancel'),
              ),
              if (balanceDue > 0)
                OutlinedButton(
                  onPressed: () => Navigator.pop(actx, 'cap_due'),
                  child: Text('Cap at ₹${balanceDue.toStringAsFixed(2)}'),
                ),
              FilledButton(
                style: FilledButton.styleFrom(
                    backgroundColor: const Color(0xFF0F766E)),
                onPressed: () => Navigator.pop(actx, 'advance'),
                child: Text('Accept ₹${advance.toStringAsFixed(2)} as Advance'),
              ),
            ],
          ),
        );

        if (confirmAdvance == null || confirmAdvance == 'cancel') return;
        if (confirmAdvance == 'cap_due' && balanceDue > 0) {
          amount = balanceDue;
        }
      }

      final currentPending = balanceDue > 0 ? balanceDue : 0.0;
      final advanceAmt = amount > currentPending ? (amount - currentPending) : 0.0;
      final advanceNote = advanceAmt > 0
          ? 'Includes ₹${advanceAmt.toStringAsFixed(2)} Advance Payment (to settle with future bills)'
          : '';
      final finalNotes = [
        if (notesCtrl.text.trim().isNotEmpty) notesCtrl.text.trim(),
        if (advanceNote.isNotEmpty) advanceNote,
      ].join(' | ');

      await DatabaseHelper.instance.recordCustomerKhataPayment(
        customerId: customerId,
        amount: amount,
        paymentMode: paymentMode.toLowerCase(),
        notes: finalNotes,
      );

      await _loadKhata();

      if (!mounted) return;
      TopNotificationService.showTopNotification(
        context: context,
        message:
            'Received ₹ ${amount.toStringAsFixed(2)} from $customerName via $paymentMode',
      );

      if (sendWhatsAppReceipt) {
        final shopName = ShopCustomizationService.instance.shopName;
        final remainingDue = balanceDue - amount;
        final remainingStr = remainingDue <= 0
            ? (remainingDue < 0
                ? '₹ 0.00 (Advance Credit: ₹${(-remainingDue).toStringAsFixed(2)} - will settle with future bills)'
                : '₹ 0.00 (All dues cleared)')
            : '₹ ${remainingDue.toStringAsFixed(2)}';
        final receiptMsg =
            '🙏 *Payment Received with Thanks!*\nReceived: *₹ ${amount.toStringAsFixed(2)}*\nMode: *$paymentMode*\nFrom: *$customerName*'
            '${finalNotes.isNotEmpty ? "\nNote: $finalNotes" : ""}'
            '\nRemaining Balance: *$remainingStr*'
            '\nThank you for your business! - *$shopName*';
        await _sendWhatsAppMessage(
          customerPhone,
          receiptMsg,
          customerName: customerName,
        );
      }
    }
  } finally {
    amountCtrl.dispose();
    notesCtrl.dispose();
  }
}

  void _openCustomerPassbook(Map<String, dynamic> item) async {
    final customerId = item['customer_id'] as int;
    final name = item['customer_name'] as String;
    final phone = item['customer_phone'] as String?;

    await Navigator.push(
      context,
      MaterialPageRoute<void>(
        builder: (_) => CustomerKhataPassbookScreen(
          customerId: customerId,
          customerName: name,
          customerPhone: phone,
          customerRepository: widget.customerRepository,
          orderRepository: widget.orderRepository,
          productRepository: widget.productRepository,
        ),
      ),
    );
    await _loadKhata();
  }

  Future<void> _shareCustomerStatement(Map<String, dynamic> item) async {
    final customerId = item['customer_id'] as int;
    final name = item['customer_name'] as String;
    final phone = item['customer_phone'] as String?;
    final totalDue = (item['balance_due'] as num?)?.toDouble() ?? 0.0;
    final totalBilled = (item['total_billed'] as num?)?.toDouble() ?? 0.0;
    final totalPaid = (item['total_paid'] as num?)?.toDouble() ?? 0.0;

    final entries =
        await DatabaseHelper.instance.getCustomerKhataLedger(customerId);

    await InvoicePdfService.instance.shareCustomerKhataStatement(
      customerName: name,
      customerPhone: phone,
      ledgerEntries: entries,
      totalDue: totalDue,
      totalBilled: totalBilled,
      totalPaid: totalPaid,
    );
  }

  Future<void> _exportMarketSummary() async {
    final targetList = _filteredList.isNotEmpty ? _filteredList : _khataList;
    await InvoicePdfService.instance.shareKhataMarketSummary(
      targetList,
      _metrics,
    );
  }

  @override
  Widget build(BuildContext context) {
    final currency = NumberFormat.currency(locale: 'en_IN', symbol: '₹ ');

    final totalDue = (_metrics['totalMarketDue'] as num?)?.toDouble() ?? 0.0;
    final overdue30 = (_metrics['overdue30Days'] as num?)?.toDouble() ?? 0.0;
    final collectedToday =
        (_metrics['collectedToday'] as num?)?.toDouble() ?? 0.0;
    final dueCount = (_metrics['dueCustomersCount'] as num?)?.toInt() ?? 0;
    final settledCount =
        (_metrics['settledCustomersCount'] as num?)?.toInt() ?? 0;
    final overLimitCount =
        (_metrics['overLimitCustomersCount'] as num?)?.toInt() ?? 0;
    final advanceCount = _khataList
        .where((i) => ((i['balance_due'] as num?)?.toDouble() ?? 0.0) < -0.01)
        .length;

    return Scaffold(
      appBar: AppBar(
        title: Text(
          AppLocalizations.of(context).t('khataBookTitle'),
          style: const TextStyle(fontWeight: FontWeight.bold),
        ),
        actions: [
          IconButton(
            tooltip: 'Import Customers & Opening Balances from Excel / CSV',
            icon: const Icon(Icons.file_upload_outlined),
            onPressed: _importCustomersFile,
          ),
          IconButton(
            tooltip: AppLocalizations.of(context).t('exportMarketReportPdf'),
            icon: const Icon(Icons.picture_as_pdf_outlined),
            onPressed: _exportMarketSummary,
          ),
          IconButton(
            tooltip: AppLocalizations.of(context).t('refresh'),
            icon: const Icon(Icons.refresh_rounded),
            onPressed: _loadKhata,
          ),
        ],
      ),
      body: Column(
        children: [
          // Total Balance Due Financial Dashboard Banner
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 14),
            decoration: const BoxDecoration(
              gradient: LinearGradient(
                colors: [Color(0xFF0F172A), Color(0xFF1E293B)],
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
              ),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          AppLocalizations.of(context).t('totalMarketUdhaar'),
                          style: const TextStyle(
                            color: Color(0xFFCBD5E1),
                            fontSize: 11,
                            fontWeight: FontWeight.w800,
                            letterSpacing: 0.5,
                          ),
                        ),
                        const SizedBox(height: 4),
                        Text(
                          currency.format(totalDue),
                          style: const TextStyle(
                            color: Colors.white,
                            fontSize: 24,
                            fontWeight: FontWeight.w900,
                          ),
                        ),
                      ],
                    ),
                    Container(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 10, vertical: 6),
                      decoration: BoxDecoration(
                        color: Colors.white.withValues(alpha: 0.2),
                        borderRadius: BorderRadius.circular(10),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.end,
                        children: [
                          Text(
                            AppLocalizations.of(context).t('activeBorrowers'),
                            style: const TextStyle(
                                color: Colors.white70, fontSize: 10),
                          ),
                          Text(
                            '$dueCount Customers',
                            style: const TextStyle(
                              color: Colors.white,
                              fontWeight: FontWeight.bold,
                              fontSize: 13,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 10),

                // Quick Analytics Stat Badges
                Row(
                  children: [
                    Expanded(
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 6, vertical: 6),
                        decoration: BoxDecoration(
                          color: Colors.black.withValues(alpha: 0.2),
                          borderRadius: BorderRadius.circular(8),
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            const Text(
                              '⚠️ >30d Due',
                              style: TextStyle(
                                  color: Color(0xFFFCA5A5), fontSize: 9),
                            ),
                            Text(
                              currency.format(overdue30),
                              style: const TextStyle(
                                color: Colors.white,
                                fontWeight: FontWeight.bold,
                                fontSize: 11,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                    const SizedBox(width: 4),
                    Expanded(
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 6, vertical: 6),
                        decoration: BoxDecoration(
                          color: overLimitCount > 0
                              ? Colors.red.shade900.withValues(alpha: 0.5)
                              : Colors.black.withValues(alpha: 0.2),
                          borderRadius: BorderRadius.circular(8),
                          border: overLimitCount > 0
                              ? Border.all(color: Colors.redAccent, width: 0.8)
                              : null,
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              AppLocalizations.of(context).t('overLimitBadge'),
                              style: TextStyle(
                                  color: overLimitCount > 0
                                      ? Colors.amberAccent
                                      : const Color(0xFFFCA5A5),
                                  fontSize: 9),
                            ),
                            Text(
                              '$overLimitCount Accounts',
                              style: const TextStyle(
                                color: Colors.white,
                                fontWeight: FontWeight.bold,
                                fontSize: 11,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                    const SizedBox(width: 4),
                    Expanded(
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 6, vertical: 6),
                        decoration: BoxDecoration(
                          color: Colors.black.withValues(alpha: 0.2),
                          borderRadius: BorderRadius.circular(8),
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              AppLocalizations.of(context).t('recoveryBadge'),
                              style: const TextStyle(
                                  color: Color(0xFF86EFAC), fontSize: 9),
                            ),
                            Text(
                              currency.format(collectedToday),
                              style: const TextStyle(
                                color: Colors.white,
                                fontWeight: FontWeight.bold,
                                fontSize: 11,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),

          // Location Filter & Metrics Banner
          if (_allLocations.isNotEmpty)
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                decoration: BoxDecoration(
                  color: _selectedLocation != null ? const Color(0xFFF0FDFA) : Colors.white,
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(
                    color: _selectedLocation != null ? const Color(0xFF0F766E) : Colors.grey.shade300,
                    width: _selectedLocation != null ? 1.5 : 1,
                  ),
                  boxShadow: [
                    BoxShadow(
                      color: Colors.black.withValues(alpha: 0.03),
                      blurRadius: 4,
                      offset: const Offset(0, 2),
                    ),
                  ],
                ),
                child: Column(
                  children: [
                    Row(
                      children: [
                        const Icon(Icons.location_on, size: 18, color: Color(0xFF0F766E)),
                        const SizedBox(width: 6),
                        const Text(
                          'Location:',
                          style: TextStyle(fontSize: 12, fontWeight: FontWeight.bold, color: Color(0xFF0F766E)),
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: DropdownButtonHideUnderline(
                            child: DropdownButton<String?>(
                              value: _selectedLocation,
                              isDense: true,
                              style: const TextStyle(
                                fontSize: 13,
                                color: Color(0xFF0F766E),
                                fontWeight: FontWeight.w700,
                              ),
                              items: [
                                const DropdownMenuItem<String?>(
                                  value: null,
                                  child: Text('All Locations (Market Total)'),
                                ),
                                ..._allLocations.map((loc) => DropdownMenuItem<String?>(
                                      value: loc,
                                      child: Text(loc, overflow: TextOverflow.ellipsis),
                                    )),
                              ],
                              onChanged: (val) {
                                setState(() {
                                  _selectedLocation = val;
                                  _applyFilterAndSort();
                                });
                              },
                            ),
                          ),
                        ),
                        if (_selectedLocation != null)
                          GestureDetector(
                            onTap: () {
                              setState(() {
                                _selectedLocation = null;
                                _applyFilterAndSort();
                              });
                            },
                            child: const Padding(
                              padding: EdgeInsets.all(4),
                              child: Icon(Icons.close, size: 16, color: Colors.grey),
                            ),
                          ),
                      ],
                    ),
                    if (_selectedLocation != null) ...[
                      const Divider(height: 12),
                      Row(
                        mainAxisAlignment: MainAxisAlignment.spaceAround,
                        children: [
                          Column(
                            children: [
                              Text(
                                '$_selectedLocation Total Due',
                                style: TextStyle(fontSize: 10, color: Colors.grey.shade600, fontWeight: FontWeight.w600),
                              ),
                              const SizedBox(height: 2),
                              Text(
                                currency.format(_locationTotalDue),
                                style: const TextStyle(
                                  fontSize: 15,
                                  fontWeight: FontWeight.w900,
                                  color: Colors.red,
                                ),
                              ),
                            ],
                          ),
                          Container(height: 24, width: 1, color: Colors.grey.shade300),
                          Column(
                            children: [
                              Text(
                                '$_selectedLocation Total Collected',
                                style: TextStyle(fontSize: 10, color: Colors.grey.shade600, fontWeight: FontWeight.w600),
                              ),
                              const SizedBox(height: 2),
                              Text(
                                currency.format(_locationTotalCollected),
                                style: const TextStyle(
                                  fontSize: 15,
                                  fontWeight: FontWeight.w900,
                                  color: Color(0xFF0F766E),
                                ),
                              ),
                            ],
                          ),
                        ],
                      ),
                    ],
                  ],
                ),
              ),
            ),

          // Search and Sort Row
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 6),
            child: Row(
              children: [
                Expanded(
                  child: TextField(
                    controller: _searchController,
                    decoration: InputDecoration(
                      hintText: AppLocalizations.of(context).t('searchCustomerKhataHint'),
                      prefixIcon: const Icon(Icons.search, size: 20),
                      isDense: true,
                      contentPadding: const EdgeInsets.symmetric(
                          vertical: 10, horizontal: 12),
                      border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(12),
                      ),
                      suffixIcon: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          if (_searchController.text.isNotEmpty)
                            IconButton(
                              icon: const Icon(Icons.clear, size: 18),
                              onPressed: () {
                                _searchController.clear();
                                _applyFilterAndSort();
                              },
                            ),
                          IconButton(
                            tooltip: 'Voice Search',
                            icon: const Icon(Icons.mic,
                                color: Color(0xFF0F766E), size: 20),
                            onPressed: () async {
                              final text = await VoiceSearchService.instance
                                  .recordSpeech(
                                context,
                                title: 'Search Khata',
                                hint: 'Say customer name (e.g. Srikar)...',
                              );
                              if (text != null && text.trim().isNotEmpty) {
                                _searchController.text = text.trim();
                                _applyFilterAndSort();
                              }
                            },
                          ),
                        ],
                      ),
                    ),
                    onChanged: (_) => _applyFilterAndSort(),
                  ),
                ),
                const SizedBox(width: 8),
                PopupMenuButton<String>(
                  tooltip: 'Sort List',
                  icon: Container(
                    padding: const EdgeInsets.all(8),
                    decoration: BoxDecoration(
                      border: Border.all(color: Colors.grey.shade400),
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: const Icon(Icons.sort_rounded, size: 20),
                  ),
                  onSelected: (val) {
                    setState(() => _sortBy = val);
                    _applyFilterAndSort();
                  },
                  itemBuilder: (ctx) => [
                    PopupMenuItem(
                      value: 'due_desc',
                      child: Text(AppLocalizations.of(ctx).t('sortHighestDue')),
                    ),
                    PopupMenuItem(
                      value: 'ageing_desc',
                      child: Text(AppLocalizations.of(ctx).t('sortOldestPending')),
                    ),
                    PopupMenuItem(
                      value: 'name_asc',
                      child: Text(AppLocalizations.of(ctx).t('sortNameAsc')),
                    ),
                    const PopupMenuItem(
                      value: 'recent',
                      child: Text('Recent Activity'),
                    ),
                  ],
                ),
              ],
            ),
          ),

          // Filter Segmented Buttons
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: Row(
                children: [
                  ChoiceChip(
                    label: Text('${AppLocalizations.of(context).t('filterWithBalance')} ($dueCount)'),
                    selected: _filter == 'due',
                    selectedColor: Colors.red.shade100,
                    onSelected: (val) {
                      if (val) {
                        setState(() => _filter = 'due');
                        _applyFilterAndSort();
                      }
                    },
                    visualDensity: VisualDensity.compact,
                  ),
                  if (advanceCount > 0) ...[
                    const SizedBox(width: 6),
                    ChoiceChip(
                      label: Text('${AppLocalizations.of(context).t('filterAdvance')} ($advanceCount)'),
                      selected: _filter == 'advance',
                      selectedColor: Colors.teal.shade100,
                      onSelected: (val) {
                        if (val) {
                          setState(() => _filter = 'advance');
                          _applyFilterAndSort();
                        }
                      },
                      visualDensity: VisualDensity.compact,
                    ),
                  ],
                  if (overLimitCount > 0) ...[
                    const SizedBox(width: 6),
                    ChoiceChip(
                      label: Text('🛑 ${AppLocalizations.of(context).t('filterOverLimit')} ($overLimitCount)'),
                      selected: _filter == 'over_limit',
                      selectedColor: Colors.red.shade200,
                      onSelected: (val) {
                        if (val) {
                          setState(() => _filter = 'over_limit');
                          _applyFilterAndSort();
                        }
                      },
                      visualDensity: VisualDensity.compact,
                    ),
                  ],
                  const SizedBox(width: 6),
                  ChoiceChip(
                    label: Text('⚠️ ${AppLocalizations.of(context).t('filterOverdue30')}'),
                    selected: _filter == 'overdue30',
                    selectedColor: Colors.amber.shade100,
                    onSelected: (val) {
                      if (val) {
                        setState(() => _filter = 'overdue30');
                        _applyFilterAndSort();
                      }
                    },
                    visualDensity: VisualDensity.compact,
                  ),
                  const SizedBox(width: 6),
                  ChoiceChip(
                    label: Text('${AppLocalizations.of(context).t('filterAllCustomers')} (${_khataList.length})'),
                    selected: _filter == 'all',
                    onSelected: (val) {
                      if (val) {
                        setState(() => _filter = 'all');
                        _applyFilterAndSort();
                      }
                    },
                    visualDensity: VisualDensity.compact,
                  ),
                  const SizedBox(width: 6),
                  ChoiceChip(
                    label: Text('${AppLocalizations.of(context).t('filterSettled')} ($settledCount)'),
                    selected: _filter == 'settled',
                    selectedColor: Colors.green.shade100,
                    onSelected: (val) {
                      if (val) {
                        setState(() => _filter = 'settled');
                        _applyFilterAndSort();
                      }
                    },
                    visualDensity: VisualDensity.compact,
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 6),

          // Customers Khata List
          Expanded(
            child: _loading
                ? const Center(child: CircularProgressIndicator())
                : _filteredList.isEmpty
                    ? Center(
                        child: Column(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            Icon(Icons.account_balance_wallet_outlined,
                                size: 54, color: Colors.grey.shade400),
                            const SizedBox(height: 12),
                            Text(
                              _filter == 'due'
                                  ? AppLocalizations.of(context).t('noPendingBalanceMsg')
                                  : AppLocalizations.of(context).t('noKhataCustomersMsg'),
                              style: TextStyle(
                                fontSize: 15,
                                fontWeight: FontWeight.bold,
                                color: Colors.grey.shade700,
                              ),
                            ),
                          ],
                        ),
                      )
                    : ListView.separated(
                        padding: const EdgeInsets.fromLTRB(16, 4, 16, 24),
                        itemCount: (_filteredList.length > _visibleCount
                            ? _visibleCount + 1
                            : _filteredList.length),
                        separatorBuilder: (_, __) => const SizedBox(height: 8),
                        itemBuilder: (context, index) {
                          if (_filteredList.length > _visibleCount &&
                              index == _visibleCount) {
                            return Padding(
                              padding: const EdgeInsets.symmetric(vertical: 8),
                              child: Center(
                                child: OutlinedButton.icon(
                                  onPressed: () => setState(() {
                                    _visibleCount += _pageSize;
                                  }),
                                  icon: const Icon(Icons.expand_more),
                                  label: Text(
                                    'Show More Customers ($_visibleCount / ${_filteredList.length})',
                                  ),
                                ),
                              ),
                            );
                          }
                          final item = _filteredList[index];
                          final name = item['customer_name'] as String;
                          final phone = item['customer_phone'] as String?;
                          final totalBilled =
                              (item['total_billed'] as num?)?.toDouble() ?? 0.0;
                          final totalPaid =
                              (item['total_paid'] as num?)?.toDouble() ?? 0.0;
                          final balanceDue =
                              (item['balance_due'] as num?)?.toDouble() ?? 0.0;
                          final orderCount =
                              (item['order_count'] as num?)?.toInt() ?? 0;
                          final daysOverdue =
                              (item['days_overdue'] as num?)?.toInt() ?? 0;
                          final hasDue = balanceDue > 0.01;
                          final isAdvance = balanceDue < -0.01;
                          final advanceAmt = -balanceDue;

                          return Card(
                            elevation: 1,
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(14),
                              side: BorderSide(
                                color: isAdvance
                                    ? const Color(0xFF0F766E)
                                    : (hasDue
                                        ? (daysOverdue >= 30
                                            ? Colors.red.shade400
                                            : Colors.red.shade200)
                                        : Colors.green.shade200),
                                width: (isAdvance || (hasDue && daysOverdue >= 30))
                                    ? 1.5
                                    : 1,
                              ),
                            ),
                            child: InkWell(
                              borderRadius: BorderRadius.circular(14),
                              onTap: () => _openCustomerPassbook(item),
                              child: Padding(
                                padding: const EdgeInsets.all(12),
                                child: Column(
                                  children: [
                                    Row(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.start,
                                      children: [
                                        CircleAvatar(
                                          radius: 20,
                                          backgroundColor: isAdvance
                                              ? const Color(0xFFCCFBF1)
                                              : (hasDue
                                                  ? (daysOverdue >= 30
                                                      ? Colors.red.shade100
                                                      : Colors.orange.shade100)
                                                  : Colors.green.shade100),
                                          child: Text(
                                            name.isNotEmpty
                                                ? name[0].toUpperCase()
                                                : 'C',
                                            style: TextStyle(
                                              fontWeight: FontWeight.bold,
                                              color: isAdvance
                                                  ? const Color(0xFF0F766E)
                                                  : (hasDue
                                                      ? (daysOverdue >= 30
                                                          ? Colors.red.shade900
                                                          : Colors.orange.shade900)
                                                      : Colors.green.shade900),
                                            ),
                                          ),
                                        ),
                                        const SizedBox(width: 12),
                                        Expanded(
                                          child: Column(
                                            crossAxisAlignment:
                                                CrossAxisAlignment.start,
                                            children: [
                                              Row(
                                                children: [
                                                  Expanded(
                                                    child: Text(
                                                      name,
                                                      style: const TextStyle(
                                                        fontWeight:
                                                            FontWeight.bold,
                                                        fontSize: 16,
                                                      ),
                                                      overflow:
                                                          TextOverflow.ellipsis,
                                                    ),
                                                  ),
                                                  if (hasDue &&
                                                      daysOverdue > 0)
                                                    Container(
                                                      padding: const EdgeInsets
                                                          .symmetric(
                                                          horizontal: 6,
                                                          vertical: 2),
                                                      decoration: BoxDecoration(
                                                        color: daysOverdue >= 30
                                                            ? Colors
                                                                .red.shade50
                                                            : Colors
                                                                .orange.shade50,
                                                        borderRadius:
                                                            BorderRadius
                                                                .circular(6),
                                                        border: Border.all(
                                                          color: daysOverdue >=
                                                                  30
                                                              ? Colors
                                                                  .red.shade300
                                                              : Colors.orange
                                                                  .shade300,
                                                        ),
                                                      ),
                                                      child: Text(
                                                        daysOverdue >= 30
                                                            ? '⚠️ $daysOverdue d'
                                                            : '⏱️ $daysOverdue d',
                                                        style: TextStyle(
                                                          fontSize: 10,
                                                          fontWeight:
                                                              FontWeight.bold,
                                                          color: daysOverdue >=
                                                                  30
                                                              ? Colors
                                                                  .red.shade800
                                                              : Colors.orange
                                                                  .shade800,
                                                        ),
                                                      ),
                                                    ),
                                                ],
                                              ),
                                              const SizedBox(height: 2),
                                              if (phone != null &&
                                                  phone.isNotEmpty)
                                                Row(
                                                  children: [
                                                    Flexible(
                                                      child: Text(
                                                        Customer.extractNumbers(phone).isNotEmpty
                                                            ? Customer.extractNumbers(phone).join(' • ')
                                                            : phone,
                                                      style: TextStyle(
                                                        fontSize: 12,
                                                        color: Colors
                                                            .grey.shade600,
                                                      ),
                                                    ),
                                                  ),
                                                    if (Customer.extractNumbers(phone).length > 1) ...[
                                                      const SizedBox(width: 4),
                                                      Container(
                                                        padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 1),
                                                        decoration: BoxDecoration(
                                                          color: Colors.blue.shade50,
                                                          borderRadius: BorderRadius.circular(4),
                                                          border: Border.all(color: Colors.blue.shade200, width: 0.5),
                                                        ),
                                                        child: Text(
                                                          '${Customer.extractNumbers(phone).length} phones',
                                                          style: TextStyle(
                                                            fontSize: 10,
                                                            fontWeight: FontWeight.bold,
                                                            color: Colors.blue.shade800,
                                                          ),
                                                        ),
                                                      ),
                                                    ],
                                                    const SizedBox(width: 4),
                                                    InkWell(
                                                      onTap: () =>
                                                          _callCustomer(phone, customerName: name),
                                                      child: const Padding(
                                                        padding:
                                                            EdgeInsets.all(2),
                                                        child: Icon(
                                                          Icons.phone,
                                                          size: 13,
                                                          color:
                                                              Color(0xFF0F766E),
                                                        ),
                                                      ),
                                                    ),
                                                  ],
                                                ),
                                              const SizedBox(height: 2),
                                              if (((item['customer_location'] as String?)?.trim() ?? '').isNotEmpty) ...[
                                                Row(
                                                  children: [
                                                    Icon(Icons.location_on_outlined, size: 12, color: Colors.grey.shade600),
                                                    const SizedBox(width: 3),
                                                    Expanded(
                                                      child: Text(
                                                        (item['customer_location'] as String).trim(),
                                                        style: TextStyle(
                                                          fontSize: 11,
                                                          fontWeight: FontWeight.w500,
                                                          color: Colors.grey.shade700,
                                                        ),
                                                        maxLines: 1,
                                                        overflow: TextOverflow.ellipsis,
                                                      ),
                                                    ),
                                                  ],
                                                ),
                                                const SizedBox(height: 2),
                                              ],
                                              Text(
                                                '$orderCount closed bills • Billed: ₹ ${totalBilled.toStringAsFixed(0)} • Collected: ₹ ${totalPaid.toStringAsFixed(0)}',
                                                style: TextStyle(
                                                  fontSize: 11,
                                                  color: Colors.grey.shade600,
                                                ),
                                              ),
                                              if ((item['credit_limit'] as num?)?.toDouble() != null &&
                                                  ((item['credit_limit'] as num?)?.toDouble() ?? 0) > 0) ...[
                                                const SizedBox(height: 3),
                                                Row(
                                                  children: [
                                                    Icon(
                                                      item['is_over_limit'] == true
                                                          ? Icons.warning_amber_rounded
                                                          : Icons.shield_outlined,
                                                      size: 13,
                                                      color: item['is_over_limit'] == true
                                                          ? Colors.red.shade800
                                                          : Colors.teal.shade700,
                                                    ),
                                                    const SizedBox(width: 4),
                                                    Text(
                                                      item['is_over_limit'] == true
                                                          ? '⚠️ Over Limit by ₹ ${(balanceDue - (item['credit_limit'] as num).toDouble()).toStringAsFixed(0)} (Limit ₹ ${(item['credit_limit'] as num).toDouble().toStringAsFixed(0)})'
                                                          : 'Credit Limit: ₹ ${(item['credit_limit'] as num).toDouble().toStringAsFixed(0)}',
                                                      style: TextStyle(
                                                        fontSize: 11,
                                                        fontWeight: FontWeight.w700,
                                                        color: item['is_over_limit'] == true
                                                            ? Colors.red.shade800
                                                            : Colors.teal.shade800,
                                                      ),
                                                    ),
                                                  ],
                                                ),
                                              ],
                                            ],
                                          ),
                                        ),
                                        const SizedBox(width: 8),
                                        Column(
                                          crossAxisAlignment:
                                              CrossAxisAlignment.end,
                                          children: [
                                            Text(
                                              isAdvance
                                                  ? 'ADVANCE PAYMENT'
                                                  : (hasDue
                                                      ? 'BALANCE DUE'
                                                      : 'SETTLED'),
                                              style: TextStyle(
                                                fontSize: 10,
                                                fontWeight: FontWeight.w800,
                                                color: isAdvance
                                                    ? const Color(0xFF0F766E)
                                                    : (hasDue
                                                        ? Colors.red.shade800
                                                        : Colors.green.shade800),
                                              ),
                                            ),
                                            const SizedBox(height: 2),
                                            Text(
                                              isAdvance
                                                  ? currency.format(advanceAmt)
                                                  : currency.format(balanceDue),
                                              style: TextStyle(
                                                fontSize: 16,
                                                fontWeight: FontWeight.w900,
                                                color: isAdvance
                                                    ? const Color(0xFF0F766E)
                                                    : (hasDue
                                                        ? Colors.red.shade800
                                                        : Colors.green.shade800),
                                              ),
                                            ),
                                            if (isAdvance)
                                              Text(
                                                AppLocalizations.of(context).t('advanceWithShop'),
                                                style: const TextStyle(
                                                  fontSize: 9,
                                                  fontWeight: FontWeight.w600,
                                                  color: Color(0xFF0F766E),
                                                ),
                                              ),
                                          ],
                                        ),
                                      ],
                                    ),
                                    const Divider(height: 14),

                                    // Action Toolbar on Each Card
                                    Row(
                                      mainAxisAlignment:
                                          MainAxisAlignment.spaceBetween,
                                      children: [
                                        // Left: Open Passbook indicator
                                        TextButton.icon(
                                          style: TextButton.styleFrom(
                                            visualDensity:
                                                VisualDensity.compact,
                                            padding: const EdgeInsets.symmetric(
                                                horizontal: 6),
                                            foregroundColor: Colors.blueGrey,
                                          ),
                                          icon: const Icon(
                                              Icons.menu_book_outlined,
                                              size: 15),
                                          label: Text(
                                              AppLocalizations.of(context).t('passbookBtn'),
                                              style: const TextStyle(fontSize: 12)),
                                          onPressed: () =>
                                              _openCustomerPassbook(item),
                                        ),

                                        // Right: Actions
                                        Row(
                                          children: [
                                            IconButton(
                                              tooltip: 'Statement PDF',
                                              icon: const Icon(
                                                Icons.picture_as_pdf_outlined,
                                                size: 18,
                                                color: Colors.blueGrey,
                                              ),
                                              visualDensity:
                                                  VisualDensity.compact,
                                              onPressed: () =>
                                                  _shareCustomerStatement(item),
                                            ),
                                              if (hasDue) ...[
                                                OutlinedButton.icon(
                                                  style: OutlinedButton.styleFrom(
                                                    visualDensity:
                                                        VisualDensity.compact,
                                                    padding: const EdgeInsets
                                                        .symmetric(
                                                        horizontal: 8,
                                                        vertical: 4),
                                                    foregroundColor:
                                                        const Color(0xFF25D366),
                                                    side: const BorderSide(
                                                        color: Color(0xFF25D366)),
                                                  ),
                                                  icon: const Icon(
                                                      Icons.chat_outlined,
                                                      size: 14),
                                                  label: const Text('Remind',
                                                      style: TextStyle(
                                                          fontSize: 12)),
                                                  onPressed: () =>
                                                      _showWhatsAppReminderOptions(
                                                          item),
                                                ),
                                                const SizedBox(width: 6),
                                              ],
                                              FilledButton.icon(
                                                style: FilledButton.styleFrom(
                                                  visualDensity:
                                                      VisualDensity.compact,
                                                  padding: const EdgeInsets
                                                      .symmetric(
                                                      horizontal: 10,
                                                      vertical: 4),
                                                  backgroundColor:
                                                      const Color(0xFF0F766E),
                                                ),
                                                icon: const Icon(
                                                    Icons.payments_outlined,
                                                    size: 14),
                                                label: Text(
                                                    hasDue
                                                        ? AppLocalizations.of(context)
                                                            .t('receiveRupeeBtn')
                                                        : 'Advance ₹',
                                                    style: const TextStyle(
                                                        fontSize: 12)),
                                                onPressed: () =>
                                                    _showQuickReceivePaymentDialog(
                                                        item),
                                              ),
                                          ],
                                        ),
                                      ],
                                    ),
                                  ],
                                ),
                              ),
                            ),
                          );
                        },
                      ),
          ),
        ],
      ),
    );
  }
}
