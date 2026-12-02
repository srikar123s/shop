import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:intl/intl.dart';
import 'package:shop/database/database_helper.dart';
import 'package:shop/l10n/app_localizations.dart';
import 'package:shop/repositories/product_repository.dart';
import 'package:shop/screens/app_documentation_screen.dart';
import 'package:shop/screens/quantity_shortcuts_screen.dart';
import 'package:shop/screens/shop_sync_screen.dart';
import 'package:shop/screens/simple_product_admin_screen.dart';
import 'package:shop/screens/storage_management_screen.dart';
import 'package:shop/services/app_notification_service.dart';
import 'package:shop/services/fcm_service.dart';
import 'package:shop/services/invoice_pdf_service.dart';
import 'package:shop/services/shop_customization_service.dart';
import 'package:shop/services/shop_sync_service.dart';
import 'package:shop/services/storage_monitor_service.dart';
import 'package:shop/services/top_notification_service.dart';

class ShopSettingsScreen extends StatefulWidget {
  const ShopSettingsScreen({
    super.key,
    required this.productRepository,
    required this.locale,
    required this.onLocaleChanged,
  });

  final ProductRepository productRepository;
  final Locale locale;
  final ValueChanged<Locale> onLocaleChanged;

  @override
  State<ShopSettingsScreen> createState() => _ShopSettingsScreenState();
}

class _ShopSettingsScreenState extends State<ShopSettingsScreen>
    with WidgetsBindingObserver {
  final _customService = ShopCustomizationService.instance;
  bool _remindersEnabled = true;

  // Background delivery diagnostics
  Map<String, dynamic> _diagnostics = const <String, dynamic>{};
  bool _pushingCloudTest = false;

  // Category specific notification settings
  bool _pendingOrdersEnabled = true;
  String _pendingMode = 'scheduled';
  List<TimeOfDay> _pendingTimes = [
    const TimeOfDay(hour: 10, minute: 0),
    const TimeOfDay(hour: 14, minute: 0),
    const TimeOfDay(hour: 19, minute: 0),
  ];

  bool _procurementEnabled = true;
  List<TimeOfDay> _procurementTimes = [
    const TimeOfDay(hour: 9, minute: 30),
    const TimeOfDay(hour: 17, minute: 30),
  ];

  bool _dailyReportEnabled = true;
  TimeOfDay _dailyReportTime = const TimeOfDay(hour: 21, minute: 0);

  int _priceCautionDays = 30;
  bool _priceCautionEnabled = true;

  bool _khataOverdueEnabled = true;
  TimeOfDay _khataOverdueTime = const TimeOfDay(hour: 11, minute: 0);
  int _khataOverdueDays = 30;
  bool _creditLimitAlertEnabled = true;

  bool _driverPayoutEnabled = true;
  TimeOfDay _driverPayoutTime = const TimeOfDay(hour: 20, minute: 0);
  int _driverPayoutDay = 0;

  bool _unpricedItemsEnabled = true;
  TimeOfDay _unpricedItemsTime = const TimeOfDay(hour: 18, minute: 30);

  bool _orderPaymentPushEnabled = true;

  bool _backupReminderEnabled = true;
  TimeOfDay _backupReminderTime = const TimeOfDay(hour: 20, minute: 30);
  int _backupReminderDays = 7;

  List<CustomReminderItem> _customReminders = [];

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _customService.addListener(_onServiceUpdate);
    _loadNotificationPref();
    _refreshDiagnostics();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      _refreshDiagnostics();
      AppNotificationService.instance.rescheduleBackgroundNotifications();
    }
  }

  Future<void> _refreshDiagnostics() async {
    final diag = await AppNotificationService.instance.getNotificationDiagnostics();
    if (mounted) {
      setState(() => _diagnostics = diag);
    }
  }

  Future<void> _loadNotificationPref() async {
    final enabled = await AppNotificationService.instance.isEnabled();
    final pendingOn = await AppNotificationService.instance.isPendingOrdersEnabled();
    final pendingMode = await AppNotificationService.instance.getPendingOrdersMode();
    final pendingTimes = await AppNotificationService.instance.getPendingOrdersTimes();
    final procureOn = await AppNotificationService.instance.isProcurementEnabled();
    final procureTimes = await AppNotificationService.instance.getProcurementTimes();
    final dailyOn = await AppNotificationService.instance.isDailyReportEnabled();
    final dailyTime = await AppNotificationService.instance.getDailyReportTime();
    final cautionDays = await AppNotificationService.instance.getPriceCautionDays();
    final cautionEnabled = await AppNotificationService.instance.isPriceCautionEnabled();
    final khataOverdueOn = await AppNotificationService.instance.isKhataOverdueEnabled();
    final khataOverdueTime = await AppNotificationService.instance.getKhataOverdueTime();
    final khataOverdueDays = await AppNotificationService.instance.getKhataOverdueDays();
    final creditLimitOn = await AppNotificationService.instance.isCreditLimitAlertEnabled();
    final driverPayoutOn = await AppNotificationService.instance.isDriverPayoutEnabled();
    final driverPayoutTime = await AppNotificationService.instance.getDriverPayoutTime();
    final driverPayoutDay = await AppNotificationService.instance.getDriverPayoutDay();
    final unpricedOn = await AppNotificationService.instance.isUnpricedItemsEnabled();
    final unpricedTime = await AppNotificationService.instance.getUnpricedItemsTime();
    final orderPaymentPushOn = await AppNotificationService.instance.isOrderPaymentPushEnabled();
    final backupOn = await AppNotificationService.instance.isBackupReminderEnabled();
    final backupTime = await AppNotificationService.instance.getBackupReminderTime();
    final backupDays = await AppNotificationService.instance.getBackupReminderDays();
    final customReminders = await AppNotificationService.instance.getCustomReminders();

    if (mounted) {
      setState(() {
        _remindersEnabled = enabled;
        _pendingOrdersEnabled = pendingOn;
        _pendingMode = pendingMode;
        _pendingTimes = pendingTimes;
        _procurementEnabled = procureOn;
        _procurementTimes = procureTimes;
        _dailyReportEnabled = dailyOn;
        _dailyReportTime = dailyTime;
        _priceCautionDays = cautionDays;
        _priceCautionEnabled = cautionEnabled;
        _khataOverdueEnabled = khataOverdueOn;
        _khataOverdueTime = khataOverdueTime;
        _khataOverdueDays = khataOverdueDays;
        _creditLimitAlertEnabled = creditLimitOn;
        _driverPayoutEnabled = driverPayoutOn;
        _driverPayoutTime = driverPayoutTime;
        _driverPayoutDay = driverPayoutDay;
        _unpricedItemsEnabled = unpricedOn;
        _unpricedItemsTime = unpricedTime;
        _orderPaymentPushEnabled = orderPaymentPushOn;
        _backupReminderEnabled = backupOn;
        _backupReminderTime = backupTime;
        _backupReminderDays = backupDays;
        _customReminders = customReminders;
      });
    }
  }

  Future<void> _pickTime({
    required TimeOfDay current,
    required ValueChanged<TimeOfDay> onSaved,
  }) async {
    final picked = await showTimePicker(
      context: context,
      initialTime: current,
    );
    if (!mounted) return;
    if (picked != null) {
      onSaved(picked);
      setState(() {});
    }
  }

  void _syncNotificationSchedule() {
    if (ShopSyncService.instance.isConnected) {
      unawaited(ShopSyncService.instance.syncNotificationSettingsToCloud());
    }
    unawaited(_refreshDiagnostics());
  }

  Future<void> _addPendingTime() async {
    final picked = await showTimePicker(
      context: context,
      initialTime: const TimeOfDay(hour: 12, minute: 0),
    );
    if (!mounted) return;
    if (picked != null) {
      _pendingTimes.add(picked);
      _pendingTimes.sort((a, b) => (a.hour * 60 + a.minute).compareTo(b.hour * 60 + b.minute));
      await AppNotificationService.instance.setPendingOrdersTimes(_pendingTimes);
      _syncNotificationSchedule();
      if (!mounted) return;
      setState(() {});
    }
  }

  Future<void> _removePendingTime(int index) async {
    if (index >= 0 && index < _pendingTimes.length) {
      _pendingTimes.removeAt(index);
      await AppNotificationService.instance.setPendingOrdersTimes(_pendingTimes);
      _syncNotificationSchedule();
      if (!mounted) return;
      setState(() {});
    }
  }

  Future<void> _addProcureTime() async {
    final picked = await showTimePicker(
      context: context,
      initialTime: const TimeOfDay(hour: 16, minute: 0),
    );
    if (!mounted) return;
    if (picked != null) {
      _procurementTimes.add(picked);
      _procurementTimes.sort((a, b) => (a.hour * 60 + a.minute).compareTo(b.hour * 60 + b.minute));
      await AppNotificationService.instance.setProcurementTimes(_procurementTimes);
      _syncNotificationSchedule();
      if (!mounted) return;
      setState(() {});
    }
  }

  Future<void> _removeProcureTime(int index) async {
    if (index >= 0 && index < _procurementTimes.length) {
      _procurementTimes.removeAt(index);
      await AppNotificationService.instance.setProcurementTimes(_procurementTimes);
      _syncNotificationSchedule();
      if (!mounted) return;
      setState(() {});
    }
  }

  static const _weekdayLabels = <int, String>{
    1: 'Mon',
    2: 'Tue',
    3: 'Wed',
    4: 'Thu',
    5: 'Fri',
    6: 'Sat',
    7: 'Sun',
  };

  Future<void> _showCustomReminderEditor({CustomReminderItem? existing}) async {
    final titleCtrl = TextEditingController(text: existing?.title ?? '');
    final noteCtrl = TextEditingController(text: existing?.note ?? '');
    var selectedTime = existing != null
        ? TimeOfDay(hour: existing.hour, minute: existing.minute)
        : const TimeOfDay(hour: 9, minute: 0);
    final selectedDays = Set<int>.from(existing?.weekdays ?? const []);

    final saved = await showDialog<CustomReminderItem>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDState) => AlertDialog(
          title: Text(existing == null ? 'Add Custom Reminder' : 'Edit Custom Reminder'),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                TextField(
                  controller: titleCtrl,
                  textCapitalization: TextCapitalization.sentences,
                  decoration: const InputDecoration(
                    labelText: 'Reminder Title *',
                    hintText: 'e.g. Order Cement Stock',
                    border: OutlineInputBorder(),
                  ),
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: noteCtrl,
                  textCapitalization: TextCapitalization.sentences,
                  maxLines: 2,
                  decoration: const InputDecoration(
                    labelText: 'Note (Optional)',
                    hintText: 'e.g. Call wholesale supplier',
                    border: OutlineInputBorder(),
                  ),
                ),
                const SizedBox(height: 12),
                ActionChip(
                  avatar: const Icon(Icons.access_time, size: 18, color: Color(0xFF0F766E)),
                  label: Text('Time: ${_formatTimeOfDay(selectedTime)} (Tap to change)'),
                  onPressed: () async {
                    final picked = await showTimePicker(
                      context: ctx,
                      initialTime: selectedTime,
                    );
                    if (picked != null) {
                      setDState(() => selectedTime = picked);
                    }
                  },
                ),
                const SizedBox(height: 12),
                const Text(
                  'Repeat Days (leave all unselected for Daily):',
                  style: TextStyle(fontSize: 11, fontWeight: FontWeight.w600, color: Colors.grey),
                ),
                const SizedBox(height: 6),
                Wrap(
                  spacing: 6,
                  runSpacing: 4,
                  children: _weekdayLabels.entries.map((e) {
                    final isSel = selectedDays.contains(e.key);
                    return FilterChip(
                      label: Text(e.value),
                      selected: isSel,
                      onSelected: (v) {
                        setDState(() {
                          if (v) {
                            selectedDays.add(e.key);
                          } else {
                            selectedDays.remove(e.key);
                          }
                        });
                      },
                    );
                  }).toList(),
                ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: const Text('CANCEL'),
            ),
            FilledButton(
              onPressed: () {
                final title = titleCtrl.text.trim();
                if (title.isEmpty) return;
                final sortedDays = selectedDays.toList()..sort();
                Navigator.pop(
                  ctx,
                  CustomReminderItem(
                    id: existing?.id ??
                        (DateTime.now().millisecondsSinceEpoch & 0x7FFFFFFF),
                    title: title,
                    note: noteCtrl.text.trim(),
                    hour: selectedTime.hour,
                    minute: selectedTime.minute,
                    weekdays: sortedDays,
                    enabled: existing?.enabled ?? true,
                  ),
                );
              },
              child: const Text('SAVE'),
            ),
          ],
        ),
      ),
    );
    titleCtrl.dispose();
    noteCtrl.dispose();
    if (saved == null) return;

    final updated = List<CustomReminderItem>.from(_customReminders);
    if (existing != null) {
      final idx = updated.indexWhere((e) => e.id == existing.id);
      if (idx >= 0) {
        updated[idx] = saved;
      } else {
        updated.add(saved);
      }
    } else {
      updated.add(saved);
    }
    await AppNotificationService.instance.setCustomReminders(updated);
    _syncNotificationSchedule();
    if (mounted) {
      setState(() => _customReminders = updated);
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _customService.removeListener(_onServiceUpdate);
    super.dispose();
  }

  void _onServiceUpdate() {
    if (mounted) setState(() {});
  }

  String _formatTimeOfDay(TimeOfDay time) {
    final now = DateTime.now();
    final dt = DateTime(now.year, now.month, now.day, time.hour, time.minute);
    return DateFormat('hh:mm a').format(dt);
  }

  bool _requireOwnerForProfileEdit(String settingName) {
    if (ShopSyncService.instance.isOwner) return true;
    TopNotificationService.showTopNotification(
      context: context,
      message: 'Permission Denied: Only Shop Owner can edit $settingName.',
      isError: true,
    );
    return false;
  }

  Future<void> _editShopNameDialog() async {
    if (!_requireOwnerForProfileEdit('Shop Name')) return;
    final controller = TextEditingController(text: _customService.shopName);
    try {
      final saved = await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: const Text('Change Shop Name',
              style: TextStyle(fontWeight: FontWeight.bold)),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text(
                'This shop name will appear on the top bar, WhatsApp shares, and printed/image receipts.',
                style: TextStyle(fontSize: 13, color: Colors.grey),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: controller,
                decoration: const InputDecoration(
                  labelText: 'Shop Name',
                  hintText: 'e.g. Sri Sai Hardware, YKR Traders',
                  border: OutlineInputBorder(),
                ),
                autofocus: true,
              ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('CANCEL'),
            ),
            FilledButton(
              style: FilledButton.styleFrom(
                backgroundColor: const Color(0xFF0F766E),
              ),
              onPressed: () => Navigator.pop(ctx, true),
              child: const Text('SAVE'),
            ),
          ],
        ),
      );

      final text = controller.text.trim();
      if (saved == true && text.isNotEmpty) {
        await _customService.setShopName(text);
        if (mounted) {
          TopNotificationService.showTopNotification(
            context: context,
            message: 'Shop name updated to "$text"!',
          );
        }
      }
    } finally {
      controller.dispose();
    }
  }

  Future<void> _editFieldDialog({
    required String title,
    required String label,
    required String initialValue,
    required Future<void> Function(String) onSave,
    String? hint,
    TextInputType? keyboardType,
  }) async {
    final controller = TextEditingController(text: initialValue);
    try {
      final saved = await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: Text(title, style: const TextStyle(fontWeight: FontWeight.bold)),
          content: TextField(
            controller: controller,
            keyboardType: keyboardType,
            decoration: InputDecoration(
              labelText: label,
              hintText: hint,
              border: const OutlineInputBorder(),
            ),
            autofocus: true,
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('CANCEL'),
            ),
            FilledButton(
              style: FilledButton.styleFrom(
                backgroundColor: const Color(0xFF0F766E),
              ),
              onPressed: () => Navigator.pop(ctx, true),
              child: const Text('SAVE'),
            ),
          ],
        ),
      );

      final text = controller.text.trim();
      if (saved == true) {
        await onSave(text);
        if (mounted) {
          TopNotificationService.showTopNotification(
            context: context,
            message: '$title updated!',
          );
        }
      }
    } finally {
      controller.dispose();
    }
  }

  Future<void> _clearOrderHistoryDialog() async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Clear All Order History?'),
        content: const Text(
          'This will permanently delete all past orders and billing receipts.\n\nYour Products Catalog and Customer List will remain safe.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('CANCEL'),
          ),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: Colors.red),
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('CLEAR ORDERS'),
          ),
        ],
      ),
    );
    if (confirmed == true && mounted) {
      await DatabaseHelper.instance.clearOrderHistory();
      if (!mounted) return;
      TopNotificationService.showTopNotification(
        context: context,
        message: 'All past order history cleared successfully.',
      );
    }
  }

  Future<void> _clearProductsCatalogDialog() async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Clear Products Catalog?'),
        content: const Text(
          'This will permanently delete all products and items from your catalog.\n\nYour Past Orders and Customer List will remain safe.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('CANCEL'),
          ),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: Colors.red),
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('CLEAR PRODUCTS'),
          ),
        ],
      ),
    );
    if (confirmed == true && mounted) {
      await DatabaseHelper.instance.clearProductsCatalog();
      if (!mounted) return;
      TopNotificationService.showTopNotification(
        context: context,
        message: 'Products catalog cleared.',
      );
    }
  }

  Future<void> _resetAllShopDataDialog() async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Reset All Shop Data?'),
        content: const Text(
          'CAUTION: This will delete ALL orders, ALL products, and ALL customers.\n\nThe app will reset to its initial clean state.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('CANCEL'),
          ),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: Colors.red.shade900),
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('RESET EVERYTHING'),
          ),
        ],
      ),
    );
    if (confirmed == true && mounted) {
      await DatabaseHelper.instance.resetAllShopData();
      if (!mounted) return;
      TopNotificationService.showTopNotification(
        context: context,
        message: 'All shop data has been reset.',
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final s = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final globalShortcuts = _customService.globalShortcuts;
    final shortcutLabels = globalShortcuts
        .map((c) => '+${c % 1 == 0 ? c.toInt() : c}')
        .join('  ');

    return Scaffold(
      appBar: AppBar(title: Text(s.t('shopSettings'))),
      body: ListView(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
        children: <Widget>[
          // Shop Name & Branding
          Text(
            'SHOP BRANDING & IDENTITY',
            style: TextStyle(
              fontSize: 12,
              fontWeight: FontWeight.w800,
              color: Colors.grey.shade700,
              letterSpacing: 0.5,
            ),
          ),
          const SizedBox(height: 8),
          Card(
            child: ListTile(
              contentPadding:
                  const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
              leading: Container(
                padding: const EdgeInsets.all(8),
                decoration: BoxDecoration(
                  color: const Color(0xFF0F766E).withValues(alpha: 0.1),
                  borderRadius: BorderRadius.circular(10),
                ),
                child: const Icon(Icons.storefront_rounded,
                    color: Color(0xFF0F766E), size: 24),
              ),
              title: Text(
                _customService.shopName,
                style:
                    const TextStyle(fontWeight: FontWeight.bold, fontSize: 16),
              ),
              subtitle: const Text(
                'Shown in header, receipts, and order estimates',
                style: TextStyle(fontSize: 12, color: Colors.grey),
              ),
              trailing: FilledButton.tonal(
                style: FilledButton.styleFrom(
                  visualDensity: VisualDensity.compact,
                ),
                onPressed: _editShopNameDialog,
                child: const Text('Change'),
              ),
            ),
          ),
          const SizedBox(height: 20),

          // Invoice, UPI & Digital Stamp
          Text(
            s.t('invoiceUpiStampSection'),
            style: TextStyle(
              fontSize: 12,
              fontWeight: FontWeight.w800,
              color: Colors.grey.shade700,
              letterSpacing: 0.5,
            ),
          ),
          const SizedBox(height: 8),
          Card(
            child: Column(
              children: [
                ListTile(
                  leading: const Icon(Icons.phone_outlined,
                      color: Color(0xFF0F766E)),
                  title: Text(s.t('shopPhoneNumber'),
                      style: const TextStyle(
                          fontWeight: FontWeight.bold, fontSize: 14)),
                  subtitle: Text(
                    _customService.shopPhone.isNotEmpty
                        ? _customService.shopPhone
                        : 'Not set (tap to add)',
                    style: TextStyle(
                        fontSize: 12,
                        color: _customService.shopPhone.isNotEmpty
                            ? Colors.black87
                            : Colors.grey),
                  ),
                  trailing: const Icon(Icons.chevron_right, color: Colors.grey),
                  onTap: () {
                    if (!_requireOwnerForProfileEdit('Shop Phone Number')) return;
                    _editFieldDialog(
                      title: 'Shop Phone Number',
                      label: 'Phone / WhatsApp',
                      hint: 'e.g. 9392449356',
                      initialValue: _customService.shopPhone,
                      keyboardType: TextInputType.phone,
                      onSave: _customService.setShopPhone,
                    );
                  },
                ),
                const Divider(height: 1),
                ListTile(
                  leading: const Icon(Icons.location_on_outlined,
                      color: Color(0xFF0F766E)),
                  title: Text(s.t('shopAddress'),
                      style: const TextStyle(
                          fontWeight: FontWeight.bold, fontSize: 14)),
                  subtitle: Text(
                    _customService.shopAddress.isNotEmpty
                        ? _customService.shopAddress
                        : 'Not set (tap to add)',
                    style: TextStyle(
                        fontSize: 12,
                        color: _customService.shopAddress.isNotEmpty
                            ? Colors.black87
                            : Colors.grey),
                  ),
                  trailing: const Icon(Icons.chevron_right, color: Colors.grey),
                  onTap: () {
                    if (!_requireOwnerForProfileEdit('Shop Address')) return;
                    _editFieldDialog(
                      title: 'Shop Address',
                      label: 'Address Line',
                      hint: 'e.g. Main Bazaar, Beside Old Bus Stand',
                      initialValue: _customService.shopAddress,
                      onSave: _customService.setShopAddress,
                    );
                  },
                ),
                const Divider(height: 1),
                ListTile(
                  leading:
                      const Icon(Icons.qr_code_2, color: Color(0xFF0F766E)),
                  title: Text(s.t('upiIdLabel'),
                      style: const TextStyle(
                          fontWeight: FontWeight.bold, fontSize: 14)),
                  subtitle: Text(
                    _customService.upiId.isNotEmpty
                        ? _customService.upiId
                        : 'Not set (tap to add for dynamic QR codes)',
                    style: TextStyle(
                        fontSize: 12,
                        color: _customService.upiId.isNotEmpty
                            ? Colors.black87
                            : Colors.grey),
                  ),
                  trailing: const Icon(Icons.chevron_right, color: Colors.grey),
                  onTap: () {
                    if (!_requireOwnerForProfileEdit('UPI Payment settings')) {
                      return;
                    }
                    _editFieldDialog(
                      title: 'UPI ID for Scan & Pay',
                      label: 'UPI ID (e.g. 9392449356@ybl)',
                      hint: 'merchant@oksbi or 9876543210@paytm',
                      initialValue: _customService.upiId,
                      onSave: _customService.setUpiId,
                    );
                  },
                ),
                const Divider(height: 1),
                ListTile(
                  leading: const Icon(Icons.verified_outlined,
                      color: Color(0xFF0F766E)),
                  title: Text(s.t('gstinLabel'),
                      style: const TextStyle(
                          fontWeight: FontWeight.bold, fontSize: 14)),
                  subtitle: Text(
                    _customService.gstin.isNotEmpty
                        ? _customService.gstin
                        : 'Not set (tap to add)',
                    style: TextStyle(
                        fontSize: 12,
                        color: _customService.gstin.isNotEmpty
                            ? Colors.black87
                            : Colors.grey),
                  ),
                  trailing: const Icon(Icons.chevron_right, color: Colors.grey),
                  onTap: () {
                    if (!_requireOwnerForProfileEdit('GSTIN Number')) return;
                    _editFieldDialog(
                      title: 'GSTIN Number',
                      label: '15-digit GSTIN',
                      hint: 'e.g. 36AAACG1234F1Z5',
                      initialValue: _customService.gstin,
                      onSave: _customService.setGstin,
                    );
                  },
                ),
                const Divider(height: 1),
                ListTile(
                  leading: const Icon(Icons.approval_outlined,
                      color: Color(0xFF0F766E)),
                  title: Text(s.t('digitalStampTitle'),
                      style: const TextStyle(
                          fontWeight: FontWeight.bold, fontSize: 14)),
                  subtitle: Text(
                    _customService.digitalStamp.isNotEmpty
                        ? _customService.digitalStamp
                        : 'Default: Authorized Signatory / For ${_customService.shopName}',
                    style: const TextStyle(fontSize: 12, color: Colors.black87),
                  ),
                  trailing: const Icon(Icons.chevron_right, color: Colors.grey),
                  onTap: () {
                    if (!_requireOwnerForProfileEdit('Digital Stamp')) return;
                    _editFieldDialog(
                      title: 'Digital Stamp Text',
                      label: 'Stamp / Signatory Line',
                      hint:
                          'e.g. Authorized Signatory / For ${_customService.shopName}',
                      initialValue: _customService.digitalStamp,
                      onSave: _customService.setDigitalStamp,
                    );
                  },
                ),
                const Divider(height: 1),
                ListTile(
                  leading: const Icon(Icons.campaign_outlined,
                      color: Color(0xFF16A34A)),
                  title: const Text('WhatsApp Rate Channel Link',
                      style: TextStyle(
                          fontWeight: FontWeight.bold, fontSize: 14)),
                  subtitle: Text(
                    _customService.whatsappChannelUrl.isNotEmpty
                        ? _customService.whatsappChannelUrl
                        : 'Optional: Add your free WhatsApp Channel invite link for bills & rate card',
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                        fontSize: 12,
                        color: _customService.whatsappChannelUrl.isNotEmpty
                            ? Colors.black87
                            : Colors.grey),
                  ),
                  trailing: const Icon(Icons.chevron_right, color: Colors.grey),
                  onTap: () {
                    if (!_requireOwnerForProfileEdit('WhatsApp Channel Link')) {
                      return;
                    }
                    _editFieldDialog(
                      title: 'WhatsApp Rate Channel Link',
                      label: 'Channel Invite URL',
                      hint: 'https://whatsapp.com/channel/...',
                      initialValue: _customService.whatsappChannelUrl,
                      onSave: _customService.setWhatsappChannelUrl,
                    );
                  },
                ),
                if (!_customService.isPureOfflineMode &&
                    ShopSyncService.instance.liveRateCardUrl != null) ...[
                  const Divider(height: 1),
                  ListTile(
                    leading: const Icon(Icons.qr_code_2_rounded,
                        color: Color(0xFF0F766E)),
                    title: const Text('Counter Live Rate QR Poster',
                        style: TextStyle(
                            fontWeight: FontWeight.bold, fontSize: 14)),
                    subtitle: Text(
                      ShopSyncService.instance.liveRateCardUrl!,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(fontSize: 12, color: Colors.teal),
                    ),
                    trailing: FilledButton.tonalIcon(
                      icon: const Icon(Icons.print_outlined, size: 16),
                      label: const Text('Print QR'),
                      onPressed: () async {
                        final shopCode =
                            ShopSyncService.instance.currentShop?.shopCode ?? '';
                        await InvoicePdfService.instance
                            .printCounterRateQrPoster(
                          shopName: _customService.shopName,
                          shopCode: shopCode,
                          rateUrl: ShopSyncService.instance.liveRateCardUrl!,
                          whatsappChannelUrl: _customService.whatsappChannelUrl,
                          shopPhone: _customService.shopPhone,
                        );
                      },
                    ),
                  ),
                ],
              ],
            ),
          ),
          const SizedBox(height: 20),

          // Quantity Step Shortcuts (+ chips)
          Text(
            s.t('orderingShortcutsSection'),
            style: TextStyle(
              fontSize: 12,
              fontWeight: FontWeight.w800,
              color: Colors.grey.shade700,
              letterSpacing: 0.5,
            ),
          ),
          const SizedBox(height: 8),
          Card(
            child: ListTile(
              contentPadding:
                  const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
              leading: Container(
                padding: const EdgeInsets.all(8),
                decoration: BoxDecoration(
                  color: Colors.amber.shade50,
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Icon(Icons.touch_app_rounded,
                    color: Colors.amber.shade900, size: 24),
              ),
              title: const Text(
                'Quantity Step Shortcuts (+ chips)',
                style: TextStyle(fontWeight: FontWeight.bold),
              ),
              subtitle: Padding(
                padding: const EdgeInsets.only(top: 4),
                child: Text(
                  'Default: $shortcutLabels\nTap to configure for all or specific items',
                  style: TextStyle(fontSize: 12, color: Colors.grey.shade700),
                ),
              ),
              trailing: const Icon(Icons.chevron_right, color: Colors.grey),
              onTap: () {
                if (!ShopSyncService.instance.canChangeShortcuts) {
                  TopNotificationService.showTopNotification(
                    context: context,
                    message:
                        'Permission Denied: Only Master Device can modify quantity shortcuts.',
                    isError: true,
                  );
                  return;
                }
                Navigator.push(
                  context,
                  MaterialPageRoute<void>(
                    builder: (_) => QuantityShortcutsScreen(
                      productRepository: widget.productRepository,
                    ),
                  ),
                );
              },
            ),
          ),
          const SizedBox(height: 20),

          // Language Preferences
          Text(
            s.t('language').toUpperCase(),
            style: TextStyle(
              fontSize: 12,
              fontWeight: FontWeight.w800,
              color: Colors.grey.shade700,
              letterSpacing: 0.5,
            ),
          ),
          const SizedBox(height: 8),
          Card(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Icon(Icons.translate,
                          color: theme.colorScheme.primary, size: 20),
                      const SizedBox(width: 10),
                      const Text(
                        'Display Language',
                        style: TextStyle(
                            fontWeight: FontWeight.bold, fontSize: 15),
                      ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  SizedBox(
                    width: double.infinity,
                    child: SegmentedButton<String>(
                      segments: const <ButtonSegment<String>>[
                        ButtonSegment<String>(
                          value: 'en',
                          label: Text('English',
                              style: TextStyle(fontWeight: FontWeight.w700)),
                          icon: Icon(Icons.language, size: 16),
                        ),
                        ButtonSegment<String>(
                          value: 'te',
                          label: Text('తెలుగు',
                              style: TextStyle(fontWeight: FontWeight.w700)),
                        ),
                      ],
                      selected: <String>{widget.locale.languageCode},
                      onSelectionChanged: (selection) =>
                          widget.onLocaleChanged(Locale(selection.first)),
                    ),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 20),

          // Order & Procurement Reminders
          Text(
            'ORDER & PROCUREMENT NOTIFICATIONS',
            style: TextStyle(
              fontSize: 12,
              fontWeight: FontWeight.w800,
              color: Colors.grey.shade700,
              letterSpacing: 0.5,
            ),
          ),
          const SizedBox(height: 8),
          Card(
            child: Column(
              children: [
                SwitchListTile(
                  contentPadding:
                      const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
                  secondary: Container(
                    padding: const EdgeInsets.all(8),
                    decoration: BoxDecoration(
                      color: Colors.teal.shade50,
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: Icon(Icons.notifications_active_outlined,
                        color: Colors.teal.shade700),
                  ),
                  title: const Text(
                    'Shop Reminders & Notifications',
                    style: TextStyle(fontWeight: FontWeight.bold),
                  ),
                  subtitle: const Text(
                    'Automated alerts for pending orders, procurement, and daily summaries.',
                    style: TextStyle(fontSize: 12, color: Colors.grey),
                  ),
                  value: _remindersEnabled,
                  onChanged: (val) async {
                    await AppNotificationService.instance.setEnabled(val);
                    _syncNotificationSchedule();
                    await _refreshDiagnostics();
                    if (!mounted) return;
                    setState(() => _remindersEnabled = val);
                  },
                ),
                if (_remindersEnabled) ...[
                  const Divider(height: 1),

                  // SECTION 1: PENDING ORDERS NOTIFICATIONS
                  Padding(
                    padding:
                        const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Icon(Icons.assignment_outlined,
                                size: 20, color: Colors.teal.shade800),
                            const SizedBox(width: 8),
                            const Expanded(
                              child: Text(
                                'Pending Orders Reminders',
                                style: TextStyle(
                                  fontSize: 13,
                                  fontWeight: FontWeight.bold,
                                  color: Color(0xFF0F766E),
                                ),
                              ),
                            ),
                            Switch(
                              value: _pendingOrdersEnabled,
                              onChanged: (val) async {
                                await AppNotificationService.instance
                                    .setPendingOrdersEnabled(val);
                                _syncNotificationSchedule();
                                if (!mounted) return;
                                setState(() => _pendingOrdersEnabled = val);
                              },
                            ),
                          ],
                        ),
                        if (_pendingOrdersEnabled) ...[
                          const SizedBox(height: 6),
                          const Text(
                            'Reminder Frequency:',
                            style: TextStyle(
                                fontSize: 11,
                                fontWeight: FontWeight.w600,
                                color: Colors.grey),
                          ),
                          const SizedBox(height: 6),
                          Wrap(
                            spacing: 8,
                            runSpacing: 6,
                            children: [
                              ChoiceChip(
                                label: const Text('Custom Times / Day'),
                                selected: _pendingMode == 'scheduled',
                                onSelected: (sel) async {
                                  if (sel) {
                                    await AppNotificationService.instance
                                        .setPendingOrdersMode('scheduled');
                                    _syncNotificationSchedule();
                                    if (!mounted) return;
                                    setState(() => _pendingMode = 'scheduled');
                                  }
                                },
                              ),
                              ChoiceChip(
                                label: const Text('Every 1 Hour'),
                                selected: _pendingMode == 'hourly',
                                onSelected: (sel) async {
                                  if (sel) {
                                    await AppNotificationService.instance
                                        .setPendingOrdersMode('hourly');
                                    _syncNotificationSchedule();
                                    if (!mounted) return;
                                    setState(() => _pendingMode = 'hourly');
                                  }
                                },
                              ),
                              ChoiceChip(
                                label: const Text('Every 2 Hours'),
                                selected: _pendingMode == 'two_hours',
                                onSelected: (sel) async {
                                  if (sel) {
                                    await AppNotificationService.instance
                                        .setPendingOrdersMode('two_hours');
                                    _syncNotificationSchedule();
                                    if (!mounted) return;
                                    setState(() => _pendingMode = 'two_hours');
                                  }
                                },
                              ),
                            ],
                          ),
                          const SizedBox(height: 8),
                          if (_pendingMode == 'scheduled') ...[
                            Text(
                              'Alert Times (${_pendingTimes.length} times set):',
                              style: const TextStyle(
                                  fontSize: 11,
                                  fontWeight: FontWeight.w600,
                                  color: Colors.black87),
                            ),
                            const SizedBox(height: 6),
                            Wrap(
                              spacing: 8,
                              runSpacing: 6,
                              crossAxisAlignment: WrapCrossAlignment.center,
                              children: [
                                for (int i = 0; i < _pendingTimes.length; i++)
                                  InputChip(
                                    avatar: const Icon(Icons.access_time,
                                        size: 16, color: Color(0xFF0F766E)),
                                    label: Text(
                                        _formatTimeOfDay(_pendingTimes[i])),
                                    onDeleted: () => _removePendingTime(i),
                                    deleteIconColor: Colors.red.shade400,
                                    onPressed: () => _pickTime(
                                      current: _pendingTimes[i],
                                      onSaved: (t) async {
                                        _pendingTimes[i] = t;
                                        _pendingTimes.sort((a, b) =>
                                            (a.hour * 60 + a.minute).compareTo(
                                                b.hour * 60 + b.minute));
                                        await AppNotificationService.instance
                                            .setPendingOrdersTimes(
                                                _pendingTimes);
                                        _syncNotificationSchedule();
                                        if (!mounted) return;
                                        setState(() {});
                                      },
                                    ),
                                  ),
                                ActionChip(
                                  avatar: const Icon(Icons.add_alarm,
                                      size: 16, color: Color(0xFF0F766E)),
                                  label: const Text('+ Add Time'),
                                  onPressed: _addPendingTime,
                                ),
                              ],
                            ),
                          ] else ...[
                            Text(
                              _pendingMode == 'hourly'
                                  ? '• Fires every 1 hour during shop hours (7:00 AM - 9:00 PM).'
                                  : '• Fires every 2 hours during shop hours (7:00 AM - 9:00 PM).',
                              style: TextStyle(
                                  fontSize: 11, color: Colors.grey.shade600),
                            ),
                          ],
                        ],
                      ],
                    ),
                  ),

                  const Divider(height: 1),

                  // SECTION 2: PROCUREMENT LIST NOTIFICATIONS
                  Padding(
                    padding:
                        const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Icon(Icons.inventory_2_outlined,
                                size: 20, color: Colors.indigo.shade700),
                            const SizedBox(width: 8),
                            const Expanded(
                              child: Text(
                                'Procurement List Reminders',
                                style: TextStyle(
                                  fontSize: 13,
                                  fontWeight: FontWeight.bold,
                                  color: Color(0xFF3730A3),
                                ),
                              ),
                            ),
                            Switch(
                              value: _procurementEnabled,
                              onChanged: (val) async {
                                await AppNotificationService.instance
                                    .setProcurementEnabled(val);
                                _syncNotificationSchedule();
                                if (!mounted) return;
                                setState(() => _procurementEnabled = val);
                              },
                            ),
                          ],
                        ),
                        if (_procurementEnabled) ...[
                          const SizedBox(height: 6),
                          Text(
                            'Procurement Alert Times (${_procurementTimes.length} times set):',
                            style: const TextStyle(
                                fontSize: 11,
                                fontWeight: FontWeight.w600,
                                color: Colors.black87),
                          ),
                          const SizedBox(height: 6),
                          Wrap(
                            spacing: 8,
                            runSpacing: 6,
                            crossAxisAlignment: WrapCrossAlignment.center,
                            children: [
                              for (int i = 0; i < _procurementTimes.length; i++)
                                InputChip(
                                  avatar: const Icon(Icons.alarm,
                                      size: 16, color: Color(0xFF3730A3)),
                                  label: Text(
                                      _formatTimeOfDay(_procurementTimes[i])),
                                  onDeleted: () => _removeProcureTime(i),
                                  deleteIconColor: Colors.red.shade400,
                                  onPressed: () => _pickTime(
                                    current: _procurementTimes[i],
                                    onSaved: (t) async {
                                      _procurementTimes[i] = t;
                                      _procurementTimes.sort((a, b) =>
                                          (a.hour * 60 + a.minute).compareTo(
                                              b.hour * 60 + b.minute));
                                      await AppNotificationService.instance
                                          .setProcurementTimes(
                                              _procurementTimes);
                                      _syncNotificationSchedule();
                                      if (!mounted) return;
                                      setState(() {});
                                    },
                                  ),
                                ),
                              ActionChip(
                                avatar: const Icon(Icons.add_alarm,
                                    size: 16, color: Color(0xFF3730A3)),
                                label: const Text('+ Add Time'),
                                onPressed: _addProcureTime,
                              ),
                            ],
                          ),
                        ],
                      ],
                    ),
                  ),

                  const Divider(height: 1),

                  // SECTION 3: DAILY BUSINESS CLOSING REPORT
                  Padding(
                    padding:
                        const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Icon(Icons.assessment_outlined,
                                size: 20, color: Colors.deepOrange.shade700),
                            const SizedBox(width: 8),
                            const Expanded(
                              child: Text(
                                'Daily Business Summary Report',
                                style: TextStyle(
                                  fontSize: 13,
                                  fontWeight: FontWeight.bold,
                                  color: Color(0xFFC2410C),
                                ),
                              ),
                            ),
                            Switch(
                              value: _dailyReportEnabled,
                              onChanged: (val) async {
                                await AppNotificationService.instance
                                    .setDailyReportEnabled(val);
                                _syncNotificationSchedule();
                                if (!mounted) return;
                                setState(() => _dailyReportEnabled = val);
                              },
                            ),
                          ],
                        ),
                        if (_dailyReportEnabled) ...[
                          const SizedBox(height: 6),
                          const Text(
                            'Daily report summarizes total sales, completed orders, and collections.',
                            style: TextStyle(fontSize: 11, color: Colors.grey),
                          ),
                          const SizedBox(height: 6),
                          ActionChip(
                            avatar: const Icon(Icons.nightlight_round,
                                size: 16, color: Color(0xFFC2410C)),
                            label: Text(
                                'Report Time: ${_formatTimeOfDay(_dailyReportTime)} (Tap to edit)'),
                            onPressed: () => _pickTime(
                              current: _dailyReportTime,
                              onSaved: (t) async {
                                _dailyReportTime = t;
                                await AppNotificationService.instance
                                    .setDailyReportTime(t);
                                _syncNotificationSchedule();
                                if (!mounted) return;
                                setState(() {});
                              },
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),

                  const Divider(height: 1),
                  ListTile(
                    contentPadding:
                        const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
                    leading: Container(
                      padding: const EdgeInsets.all(8),
                      decoration: BoxDecoration(
                        color: Colors.amber.shade50,
                        borderRadius: BorderRadius.circular(10),
                      ),
                      child: Icon(Icons.price_change_outlined,
                          color: Colors.amber.shade900, size: 22),
                    ),
                    title: const Text(
                      'Market Price Caution Alert',
                      style:
                          TextStyle(fontWeight: FontWeight.bold, fontSize: 13),
                    ),
                    subtitle: const Text(
                      'Warns when product rates haven\'t been updated for market price changes',
                      style: TextStyle(fontSize: 11, color: Colors.grey),
                    ),
                    trailing: Switch(
                      value: _priceCautionEnabled,
                      onChanged: (val) async {
                        await AppNotificationService.instance
                            .setPriceCautionEnabled(val);
                        if (!mounted) return;
                        setState(() => _priceCautionEnabled = val);
                      },
                    ),
                  ),
                  if (_priceCautionEnabled) ...[
                    Padding(
                      padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            mainAxisAlignment: MainAxisAlignment.spaceBetween,
                            children: [
                              const Text(
                                'Caution alert if price not updated for:',
                                style: TextStyle(
                                    fontSize: 12,
                                    fontWeight: FontWeight.w600,
                                    color: Color(0xFF92400E)),
                              ),
                              Container(
                                padding: const EdgeInsets.symmetric(
                                    horizontal: 8, vertical: 2),
                                decoration: BoxDecoration(
                                  color: const Color(0xFFFEF3C7),
                                  borderRadius: BorderRadius.circular(6),
                                  border:
                                      Border.all(color: const Color(0xFFF59E0B)),
                                ),
                                child: Text(
                                  '$_priceCautionDays Days',
                                  style: const TextStyle(
                                      fontWeight: FontWeight.bold,
                                      fontSize: 11,
                                      color: Color(0xFFB45309)),
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 8),
                          Wrap(
                            spacing: 6,
                            runSpacing: 6,
                            children: [15, 30, 45, 60, 90].map((d) {
                              return ChoiceChip(
                                label: Text(
                                    '$d Days${d == 30 ? ' (Default)' : ''}'),
                                selected: _priceCautionDays == d,
                                onSelected: (sel) async {
                                  if (sel) {
                                    await AppNotificationService.instance
                                        .setPriceCautionDays(d);
                                    if (!mounted) return;
                                    setState(() => _priceCautionDays = d);
                                  }
                                },
                              );
                            }).toList(),
                          ),
                        ],
                      ),
                    ),
                  ],
                  const Divider(height: 1),

                  // SECTION 5: OVERDUE KHATA / UDHAAR FOLLOW-UP
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Icon(Icons.menu_book_rounded,
                                size: 20, color: Colors.amber.shade900),
                            const SizedBox(width: 8),
                            const Expanded(
                              child: Text(
                                'Overdue Khata / Udhaar Follow-up',
                                style: TextStyle(
                                  fontSize: 13,
                                  fontWeight: FontWeight.bold,
                                  color: Color(0xFF92400E),
                                ),
                              ),
                            ),
                            Switch(
                              value: _khataOverdueEnabled,
                              onChanged: (val) async {
                                await AppNotificationService.instance
                                    .setKhataOverdueEnabled(val);
                                _syncNotificationSchedule();
                                if (!mounted) return;
                                setState(() => _khataOverdueEnabled = val);
                              },
                            ),
                          ],
                        ),
                        if (_khataOverdueEnabled) ...[
                          const Text(
                            'Reminds you to follow up with customers whose Udhaar is overdue.',
                            style: TextStyle(fontSize: 11, color: Colors.grey),
                          ),
                          const SizedBox(height: 6),
                          ActionChip(
                            avatar: const Icon(Icons.access_time,
                                size: 16, color: Color(0xFF92400E)),
                            label: Text(
                                'Alert Time: ${_formatTimeOfDay(_khataOverdueTime)} (Tap to edit)'),
                            onPressed: () => _pickTime(
                              current: _khataOverdueTime,
                              onSaved: (t) async {
                                _khataOverdueTime = t;
                                await AppNotificationService.instance
                                    .setKhataOverdueTime(t);
                                _syncNotificationSchedule();
                              },
                            ),
                          ),
                          const SizedBox(height: 6),
                          Wrap(
                            spacing: 6,
                            runSpacing: 6,
                            children: [15, 30, 45, 60].map((d) {
                              return ChoiceChip(
                                label: Text('>$d Days${d == 30 ? ' (Default)' : ''}'),
                                selected: _khataOverdueDays == d,
                                onSelected: (sel) async {
                                  if (sel) {
                                    await AppNotificationService.instance
                                        .setKhataOverdueDays(d);
                                    _syncNotificationSchedule();
                                    if (!mounted) return;
                                    setState(() => _khataOverdueDays = d);
                                  }
                                },
                              );
                            }).toList(),
                          ),
                        ],
                      ],
                    ),
                  ),

                  const Divider(height: 1),

                  // SECTION 6: CREDIT LIMIT ALERT
                  SwitchListTile(
                    contentPadding:
                        const EdgeInsets.symmetric(horizontal: 16, vertical: 2),
                    secondary: Icon(Icons.warning_amber_rounded,
                        color: Colors.red.shade700),
                    title: const Text(
                      'Customer Credit Limit Alerts',
                      style: TextStyle(fontWeight: FontWeight.bold, fontSize: 13),
                    ),
                    subtitle: const Text(
                      'Alerts when a customer reaches 80% or crosses their Khata credit limit.',
                      style: TextStyle(fontSize: 11, color: Colors.grey),
                    ),
                    value: _creditLimitAlertEnabled,
                    onChanged: (val) async {
                      await AppNotificationService.instance
                          .setCreditLimitAlertEnabled(val);
                      _syncNotificationSchedule();
                      if (!mounted) return;
                      setState(() => _creditLimitAlertEnabled = val);
                    },
                  ),

                  const Divider(height: 1),

                  // SECTION 7: DRIVER PAYOUT REMINDER
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Icon(Icons.local_shipping_outlined,
                                size: 20, color: Colors.deepOrange.shade700),
                            const SizedBox(width: 8),
                            const Expanded(
                              child: Text(
                                'Driver Khata Payout Reminder',
                                style: TextStyle(
                                  fontSize: 13,
                                  fontWeight: FontWeight.bold,
                                  color: Color(0xFF9A3412),
                                ),
                              ),
                            ),
                            Switch(
                              value: _driverPayoutEnabled,
                              onChanged: (val) async {
                                await AppNotificationService.instance
                                    .setDriverPayoutEnabled(val);
                                _syncNotificationSchedule();
                                if (!mounted) return;
                                setState(() => _driverPayoutEnabled = val);
                              },
                            ),
                          ],
                        ),
                        if (_driverPayoutEnabled) ...[
                          const Text(
                            'Reminds when drivers have pending settlement balances.',
                            style: TextStyle(fontSize: 11, color: Colors.grey),
                          ),
                          const SizedBox(height: 6),
                          ActionChip(
                            avatar: const Icon(Icons.access_time,
                                size: 16, color: Color(0xFF9A3412)),
                            label: Text(
                                'Time: ${_formatTimeOfDay(_driverPayoutTime)} (Tap to edit)'),
                            onPressed: () => _pickTime(
                              current: _driverPayoutTime,
                              onSaved: (t) async {
                                _driverPayoutTime = t;
                                await AppNotificationService.instance
                                    .setDriverPayoutTime(t);
                                _syncNotificationSchedule();
                              },
                            ),
                          ),
                          const SizedBox(height: 6),
                          Wrap(
                            spacing: 6,
                            runSpacing: 6,
                            children: const <int, String>{
                              0: 'Daily',
                              6: 'Every Sat',
                              7: 'Every Sun',
                              5: 'Every Fri',
                              1: 'Every Mon',
                            }.entries.map((e) {
                              return ChoiceChip(
                                label: Text(e.value),
                                selected: _driverPayoutDay == e.key,
                                onSelected: (sel) async {
                                  if (sel) {
                                    await AppNotificationService.instance
                                        .setDriverPayoutDay(e.key);
                                    _syncNotificationSchedule();
                                    if (!mounted) return;
                                    setState(() => _driverPayoutDay = e.key);
                                  }
                                },
                              );
                            }).toList(),
                          ),
                        ],
                      ],
                    ),
                  ),

                  const Divider(height: 1),

                  // SECTION 8: UNPRICED ITEMS REMINDER
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            const Icon(Icons.currency_rupee_rounded,
                                size: 20, color: Color(0xFF0F766E)),
                            const SizedBox(width: 8),
                            const Expanded(
                              child: Text(
                                'Unpriced Order Items Reminder',
                                style: TextStyle(
                                  fontSize: 13,
                                  fontWeight: FontWeight.bold,
                                  color: Color(0xFF0F766E),
                                ),
                              ),
                            ),
                            Switch(
                              value: _unpricedItemsEnabled,
                              onChanged: (val) async {
                                await AppNotificationService.instance
                                    .setUnpricedItemsEnabled(val);
                                _syncNotificationSchedule();
                                if (!mounted) return;
                                setState(() => _unpricedItemsEnabled = val);
                              },
                            ),
                          ],
                        ),
                        if (_unpricedItemsEnabled) ...[
                          const Text(
                            'Alerts if open orders still have ₹0 items needing rates before closing.',
                            style: TextStyle(fontSize: 11, color: Colors.grey),
                          ),
                          const SizedBox(height: 6),
                          ActionChip(
                            avatar: const Icon(Icons.access_time,
                                size: 16, color: Color(0xFF0F766E)),
                            label: Text(
                                'Check Time: ${_formatTimeOfDay(_unpricedItemsTime)} (Tap to edit)'),
                            onPressed: () => _pickTime(
                              current: _unpricedItemsTime,
                              onSaved: (t) async {
                                _unpricedItemsTime = t;
                                await AppNotificationService.instance
                                    .setUnpricedItemsTime(t);
                                _syncNotificationSchedule();
                              },
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),

                  if (!_customService.isPureOfflineMode) ...[
                    const Divider(height: 1),
                    SwitchListTile(
                      contentPadding:
                          const EdgeInsets.symmetric(horizontal: 16, vertical: 2),
                      secondary: Icon(Icons.cloud_done_outlined,
                          color: Colors.teal.shade700),
                      title: const Text(
                        'Order Closed & Payment Live Push',
                        style: TextStyle(fontWeight: FontWeight.bold, fontSize: 13),
                      ),
                      subtitle: const Text(
                        'Send live FCM push notifications when connected devices close bills or collect payments.',
                        style: TextStyle(fontSize: 11, color: Colors.grey),
                      ),
                      value: _orderPaymentPushEnabled,
                      onChanged: (val) async {
                        await AppNotificationService.instance
                            .setOrderPaymentPushEnabled(val);
                        _syncNotificationSchedule();
                        if (!mounted) return;
                        setState(() => _orderPaymentPushEnabled = val);
                      },
                    ),
                  ],

                  const Divider(height: 1),

                  // SECTION 9: DATABASE BACKUP REMINDER
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Icon(Icons.backup_outlined,
                                size: 20, color: Colors.indigo.shade700),
                            const SizedBox(width: 8),
                            const Expanded(
                              child: Text(
                                'Database Backup Reminder',
                                style: TextStyle(
                                  fontSize: 13,
                                  fontWeight: FontWeight.bold,
                                  color: Color(0xFF3730A3),
                                ),
                              ),
                            ),
                            Switch(
                              value: _backupReminderEnabled,
                              onChanged: (val) async {
                                await AppNotificationService.instance
                                    .setBackupReminderEnabled(val);
                                _syncNotificationSchedule();
                                if (!mounted) return;
                                setState(() => _backupReminderEnabled = val);
                              },
                            ),
                          ],
                        ),
                        if (_backupReminderEnabled) ...[
                          const Text(
                            'Reminds you to export a shop database backup if overdue.',
                            style: TextStyle(fontSize: 11, color: Colors.grey),
                          ),
                          const SizedBox(height: 6),
                          ActionChip(
                            avatar: const Icon(Icons.access_time,
                                size: 16, color: Color(0xFF3730A3)),
                            label: Text(
                                'Time: ${_formatTimeOfDay(_backupReminderTime)} (Tap to edit)'),
                            onPressed: () => _pickTime(
                              current: _backupReminderTime,
                              onSaved: (t) async {
                                _backupReminderTime = t;
                                await AppNotificationService.instance
                                    .setBackupReminderTime(t);
                                _syncNotificationSchedule();
                              },
                            ),
                          ),
                          const SizedBox(height: 6),
                          Wrap(
                            spacing: 6,
                            runSpacing: 6,
                            children: [1, 3, 7, 15, 30].map((d) {
                              return ChoiceChip(
                                label: Text('Every $d d${d == 7 ? ' (Default)' : ''}'),
                                selected: _backupReminderDays == d,
                                onSelected: (sel) async {
                                  if (sel) {
                                    await AppNotificationService.instance
                                        .setBackupReminderDays(d);
                                    _syncNotificationSchedule();
                                    if (!mounted) return;
                                    setState(() => _backupReminderDays = d);
                                  }
                                },
                              );
                            }).toList(),
                          ),
                        ],
                      ],
                    ),
                  ),

                  const Divider(height: 1),

                  // SECTION 10: CUSTOM OWNER REMINDERS
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            const Icon(Icons.edit_notifications_outlined,
                                size: 20, color: Color(0xFF0F766E)),
                            const SizedBox(width: 8),
                            const Expanded(
                              child: Text(
                                'Custom Owner Reminders',
                                style: TextStyle(
                                  fontSize: 13,
                                  fontWeight: FontWeight.bold,
                                  color: Color(0xFF0F766E),
                                ),
                              ),
                            ),
                            TextButton.icon(
                              onPressed: () => _showCustomReminderEditor(),
                              icon: const Icon(Icons.add_alarm, size: 16),
                              label: const Text('Add'),
                            ),
                          ],
                        ),
                        if (_customReminders.isEmpty)
                          Text(
                            'Create your own custom reminders (e.g. supplier orders, rent, stock check).',
                            style: TextStyle(fontSize: 11, color: Colors.grey.shade600),
                          )
                        else
                          ..._customReminders.map((rem) {
                            final daySummary = rem.weekdays.isEmpty
                                ? 'Daily'
                                : rem.weekdays
                                    .map((d) => _weekdayLabels[d] ?? '')
                                    .where((s) => s.isNotEmpty)
                                    .join(', ');
                            final timeText = _formatTimeOfDay(
                              TimeOfDay(hour: rem.hour, minute: rem.minute),
                            );
                            return ListTile(
                              dense: true,
                              contentPadding: EdgeInsets.zero,
                              onTap: () => _showCustomReminderEditor(existing: rem),
                              title: Text(
                                rem.title,
                                style: const TextStyle(
                                    fontWeight: FontWeight.w600, fontSize: 13),
                              ),
                              subtitle: Text(
                                '$timeText • $daySummary${rem.note.isNotEmpty ? ' — ${rem.note}' : ''}',
                                maxLines: 2,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(fontSize: 11),
                              ),
                              trailing: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Switch(
                                    value: rem.enabled,
                                    onChanged: (val) async {
                                      final updated = _customReminders
                                          .map((e) => e.id == rem.id
                                              ? e.copyWith(enabled: val)
                                              : e)
                                          .toList();
                                      await AppNotificationService.instance
                                          .setCustomReminders(updated);
                                      _syncNotificationSchedule();
                                      if (!mounted) return;
                                      setState(() => _customReminders = updated);
                                    },
                                  ),
                                  IconButton(
                                    icon: const Icon(Icons.delete_outline,
                                        size: 18, color: Colors.redAccent),
                                    onPressed: () async {
                                      final updated = _customReminders
                                          .where((e) => e.id != rem.id)
                                          .toList();
                                      await AppNotificationService.instance
                                          .setCustomReminders(updated);
                                      _syncNotificationSchedule();
                                      if (!mounted) return;
                                      setState(() => _customReminders = updated);
                                    },
                                  ),
                                ],
                              ),
                            );
                          }),
                      ],
                    ),
                  ),
                ],
                const Divider(height: 1),
                _buildClosedAppHealthCard(),
                const Divider(height: 1),
                ListTile(
                  contentPadding:
                      const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
                  leading: Container(
                    padding: const EdgeInsets.all(8),
                    decoration: BoxDecoration(
                      color: Colors.green.shade50,
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: Icon(Icons.notifications_active, color: Colors.green.shade700),
                  ),
                  title: const Text('Instant Test Notification (1s)',
                      style:
                          TextStyle(fontWeight: FontWeight.w600, fontSize: 13)),
                  subtitle: const Text(
                    'Fires immediate sound & heads-up banner to verify system permissions.',
                    style: TextStyle(fontSize: 11, color: Colors.grey),
                  ),
                  trailing: FilledButton(
                    style: FilledButton.styleFrom(
                      backgroundColor: const Color(0xFF0F766E),
                      visualDensity: VisualDensity.compact,
                    ),
                    child: const Text('Test Now'),
                    onPressed: () async {
                      final enabled = await AppNotificationService.instance
                          .showInstantTestNotification();
                      await _refreshDiagnostics();
                      if (context.mounted) {
                        if (enabled) {
                          TopNotificationService.showTopNotification(
                            context: context,
                            message:
                                '🔔 Notification sent! Check status bar and sound.',
                          );
                        } else {
                          TopNotificationService.showTopNotification(
                            context: context,
                            message:
                                '⚠️ System notifications are BLOCKED! Tap "Fix" above to allow notifications.',
                            duration: const Duration(seconds: 5),
                            isError: true,
                          );
                        }
                      }
                    },
                  ),
                ),
                const Divider(height: 1),
                ListTile(
                  contentPadding:
                      const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
                  leading: Container(
                    padding: const EdgeInsets.all(8),
                    decoration: BoxDecoration(
                      color: Colors.teal.shade50,
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: Icon(Icons.alarm, color: Colors.teal.shade700),
                  ),
                  title: const Text('Test Closed-App Alarm (30s delay)',
                      style:
                          TextStyle(fontWeight: FontWeight.w600, fontSize: 13)),
                  subtitle: const Text(
                    'Schedules native OS alarm + SQLite check in 30s. Swipe close the app to verify!',
                    style: TextStyle(fontSize: 11, color: Colors.grey),
                  ),
                  trailing: FilledButton.tonal(
                    style: FilledButton.styleFrom(
                      visualDensity: VisualDensity.compact,
                    ),
                    child: const Text('Test 30s'),
                    onPressed: () async {
                      await AppNotificationService.instance
                          .scheduleTestBackgroundAlarm();
                      await _refreshDiagnostics();
                      final targetTime = DateFormat('hh:mm:ss a')
                          .format(DateTime.now().add(const Duration(seconds: 30)));
                      final batteryOk =
                          _diagnostics['ignoringBatteryOptimizations'] != false;
                      final exactOk =
                          _diagnostics['exactAlarmsAllowed'] != false;
                      if (context.mounted) {
                        TopNotificationService.showTopNotification(
                          context: context,
                          message: batteryOk && exactOk
                              ? '⏰ Native closed-app alarm set for $targetTime! Close or lock the app to test.'
                              : '⏰ Alarm set for $targetTime — tap "Unrestricted Battery" above if phone suppresses closed-app alarms.',
                          duration: const Duration(seconds: 5),
                          isError: !(batteryOk && exactOk),
                        );
                      }
                    },
                  ),
                ),
                const Divider(height: 1),
                ListTile(
                  contentPadding:
                      const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
                  leading: Container(
                    padding: const EdgeInsets.all(8),
                    decoration: BoxDecoration(
                      color: Colors.blue.shade50,
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: const Icon(Icons.cloud_upload_outlined,
                        color: Color(0xFF2563EB)),
                  ),
                  title: const Text('Multi-Device Cloud Push (FCM)',
                      style:
                          TextStyle(fontWeight: FontWeight.w600, fontSize: 13)),
                  subtitle: const Text(
                    'Tests Firestore -> Cloud Function -> FCM push delivery to closed partner devices.',
                    style: TextStyle(fontSize: 11, color: Colors.grey),
                  ),
                  trailing: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      IconButton(
                        tooltip: 'View Device FCM Token',
                        icon: const Icon(Icons.key_rounded, size: 18),
                        onPressed: () {
                          final token = FCMService.instance.fcmToken ?? 'Generating token...';
                          showDialog<void>(
                            context: context,
                            builder: (ctx) => AlertDialog(
                              title: const Text('Device FCM Push Token'),
                              content: SelectableText(
                                token,
                                style: const TextStyle(fontSize: 12, fontFamily: 'monospace'),
                              ),
                              actions: [
                                TextButton.icon(
                                  icon: const Icon(Icons.copy, size: 16),
                                  label: const Text('Copy Token'),
                                  onPressed: () {
                                    Clipboard.setData(ClipboardData(text: token));
                                    Navigator.pop(ctx);
                                    TopNotificationService.showTopNotification(
                                      context: context,
                                      message: 'FCM Token copied to clipboard!',
                                    );
                                  },
                                ),
                                TextButton(
                                  onPressed: () => Navigator.pop(ctx),
                                  child: const Text('Close'),
                                ),
                              ],
                            ),
                          );
                        },
                      ),
                      FilledButton.tonal(
                        style: FilledButton.styleFrom(
                          visualDensity: VisualDensity.compact,
                        ),
                        onPressed: _pushingCloudTest
                            ? null
                            : () async {
                                final currentShop = ShopSyncService.instance.currentShop;
                                if (currentShop == null) {
                                  TopNotificationService.showTopNotification(
                                    context: context,
                                    message:
                                        '⚠️ Link or create a shop in Cloud Sync first to push to all devices!',
                                    isError: true,
                                  );
                                  return;
                                }
                                setState(() => _pushingCloudTest = true);
                                final res = await FCMService.instance.broadcastCloudAlert(
                                  shopCode: currentShop.shopCode,
                                  title: '📢 Cloud Alert: ${currentShop.shopName}',
                                  body: 'Cloud push verified across connected devices!',
                                  senderDeviceId: ShopSyncService.instance.deviceId,
                                  data: {'screen': 'home'},
                                );
                                if (!res.ok) {
                                  if (mounted) setState(() => _pushingCloudTest = false);
                                  if (context.mounted) {
                                    TopNotificationService.showTopNotification(
                                      context: context,
                                      message:
                                          '❌ Cloud push failed: ${res.error ?? "Firestore permission denied"}',
                                      duration: const Duration(seconds: 5),
                                      isError: true,
                                    );
                                  }
                                  return;
                                }

                                final dispatchStatus = await FCMService.instance.waitForBroadcastDispatch(
                                  shopCode: currentShop.shopCode,
                                  docId: res.docId!,
                                );
                                if (mounted) setState(() => _pushingCloudTest = false);
                                if (context.mounted) {
                                  if (dispatchStatus.dispatched) {
                                    TopNotificationService.showTopNotification(
                                      context: context,
                                      message:
                                          '☁️ FCM push dispatched by cloud to all "${currentShop.shopCode}" devices!',
                                    );
                                  } else {
                                    TopNotificationService.showTopNotification(
                                      context: context,
                                      message: dispatchStatus.error != null
                                          ? '⚠️ Cloud Function error: ${dispatchStatus.error}'
                                          : 'ℹ️ Queued in Firestore for open devices. Closed-device FCM push requires Firebase Functions deployed (scheduled reminders work offline via native alarms!).',
                                      duration: const Duration(seconds: 6),
                                      isError: dispatchStatus.error != null,
                                    );
                                  }
                                }
                              },
                        child: Text(_pushingCloudTest ? 'Sending...' : 'Push All'),
                      ),
                    ],
                  ),
                ),
                const Divider(height: 1),
                ListTile(
                  contentPadding:
                      const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
                  leading: Container(
                    padding: const EdgeInsets.all(8),
                    decoration: BoxDecoration(
                      color: Colors.amber.shade50,
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: Icon(Icons.battery_charging_full_rounded,
                        color: Colors.amber.shade800),
                  ),
                  title: const Text('Autostart & Battery Saver Guide',
                      style:
                          TextStyle(fontWeight: FontWeight.w600, fontSize: 13)),
                  subtitle: const Text(
                    'Ensure alarms ring when app is closed on Xiaomi, Vivo, Samsung, Realme devices.',
                    style: TextStyle(fontSize: 11, color: Colors.grey),
                  ),
                  trailing: OutlinedButton(
                    style: OutlinedButton.styleFrom(
                      visualDensity: VisualDensity.compact,
                    ),
                    onPressed: _showBatteryGuideDialog,
                    child: const Text('Guide'),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 20),

          // Inventory & Catalog
          Text(
            'INVENTORY & CATALOG',
            style: TextStyle(
              fontSize: 12,
              fontWeight: FontWeight.w800,
              color: Colors.grey.shade700,
              letterSpacing: 0.5,
            ),
          ),
          const SizedBox(height: 8),
          Card(
            child: ListTile(
              contentPadding:
                  const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
              leading: Container(
                padding: const EdgeInsets.all(8),
                decoration: BoxDecoration(
                  color: Colors.teal.shade50,
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Icon(Icons.inventory_2_outlined,
                    color: Colors.teal.shade700),
              ),
              title: Text(
                s.t('manageProducts'),
                style: const TextStyle(fontWeight: FontWeight.bold),
              ),
              subtitle: Text(
                s.t('manageProductsHint'),
                style: TextStyle(fontSize: 12, color: Colors.grey.shade600),
              ),
              trailing: const Icon(Icons.chevron_right, color: Colors.grey),
              onTap: () {
                Navigator.push(
                  context,
                  MaterialPageRoute<void>(
                    builder: (_) => SimpleProductAdminScreen(
                        productRepository: widget.productRepository),
                  ),
                );
              },
            ),
          ),
          const SizedBox(height: 20),

          // Shop Cloud Sync & Partner Access
          if (!_customService.isPureOfflineMode &&
              !const bool.fromEnvironment('STANDALONE_LOCAL',
                  defaultValue: false)) ...[
            Text(
              'SHOP CLOUD SYNC & PARTNERS',
              style: TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w800,
                color: Colors.grey.shade700,
                letterSpacing: 0.5,
              ),
            ),
            const SizedBox(height: 8),
            Card(
              child: ListTile(
                contentPadding:
                    const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
                leading: Container(
                  padding: const EdgeInsets.all(8),
                  decoration: BoxDecoration(
                    color: Colors.indigo.shade50,
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: Icon(Icons.cloud_sync_rounded,
                      color: Colors.indigo.shade700),
                ),
                title: Text(s.t('shopSyncPartnerDevices'),
                    style: const TextStyle(fontWeight: FontWeight.bold)),
                subtitle: Text(
                  ShopSyncService.instance.hasShop
                      ? 'Connected to ${ShopSyncService.instance.currentShop?.shopName} (${ShopSyncService.instance.currentShop?.shopCode})'
                      : 'Pair & sync products and live orders with family / partner devices',
                  style: const TextStyle(fontSize: 12),
                ),
                trailing: const Icon(Icons.chevron_right, color: Colors.grey),
                onTap: () {
                  Navigator.push(
                    context,
                    MaterialPageRoute<void>(
                      builder: (_) => const ShopSyncScreen(),
                    ),
                  );
                },
              ),
            ),
            const SizedBox(height: 8),
            Card(
              child: ListTile(
                contentPadding:
                    const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
                leading: Container(
                  padding: const EdgeInsets.all(8),
                  decoration: BoxDecoration(
                    color: Colors.teal.shade50,
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: Icon(Icons.storage_rounded,
                      color: Colors.teal.shade700),
                ),
                title: Text(
                  s.t('storageManagement'),
                  style: const TextStyle(fontWeight: FontWeight.bold),
                ),
                subtitle: Text(
                  StorageMonitorService.instance.status != null
                      ? '${StorageMonitorService.instance.status!.utilizationPercent.toStringAsFixed(1)}% used • ${StorageMonitorService.instance.status!.remainingMb.toStringAsFixed(1)} MB free'
                      : 'Monitor cloud storage, auto-archiving & backups',
                  style: const TextStyle(fontSize: 12),
                ),
                trailing: const Icon(Icons.chevron_right, color: Colors.grey),
                onTap: () {
                  Navigator.push(
                    context,
                    MaterialPageRoute<void>(
                      builder: (_) => const StorageManagementScreen(),
                    ),
                  );
                },
              ),
            ),
            const SizedBox(height: 20),
          ],

          // Data Management & Clear (Master Device / Local Only)
          if (const bool.fromEnvironment('STANDALONE_LOCAL',
                  defaultValue: false) ||
              _customService.isPureOfflineMode ||
              !ShopSyncService.instance.hasShop ||
              ShopSyncService.instance.currentShop?.isOwner == true) ...[
            Text(
              'DATA MANAGEMENT & CLEAR',
              style: TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w800,
                color: Colors.red.shade800,
                letterSpacing: 0.5,
              ),
            ),
            const SizedBox(height: 8),
            Card(
              child: Column(
                children: [
                  ListTile(
                    contentPadding:
                        const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
                    leading: Container(
                      padding: const EdgeInsets.all(8),
                      decoration: BoxDecoration(
                        color: Colors.amber.shade50,
                        borderRadius: BorderRadius.circular(10),
                      ),
                      child: Icon(Icons.receipt_long_outlined,
                          color: Colors.amber.shade800),
                    ),
                    title: const Text('Clear Past Order History',
                        style: TextStyle(fontWeight: FontWeight.bold)),
                    subtitle: const Text(
                      'Delete all past orders and bills. Products and customers remain safe.',
                      style: TextStyle(fontSize: 12, color: Colors.grey),
                    ),
                    trailing: FilledButton.tonal(
                      style: FilledButton.styleFrom(
                        foregroundColor: Colors.red.shade800,
                        backgroundColor: Colors.red.shade50,
                        visualDensity: VisualDensity.compact,
                      ),
                      onPressed: _clearOrderHistoryDialog,
                      child: const Text('Clear Orders'),
                    ),
                  ),
                  const Divider(height: 1),
                  ListTile(
                    contentPadding:
                        const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
                    leading: Container(
                      padding: const EdgeInsets.all(8),
                      decoration: BoxDecoration(
                        color: Colors.orange.shade50,
                        borderRadius: BorderRadius.circular(10),
                      ),
                      child: Icon(Icons.inventory_2_outlined,
                          color: Colors.orange.shade800),
                    ),
                    title: const Text('Clear Products Catalog',
                        style: TextStyle(fontWeight: FontWeight.bold)),
                    subtitle: const Text(
                      'Delete all products from inventory. Past orders remain safe.',
                      style: TextStyle(fontSize: 12, color: Colors.grey),
                    ),
                    trailing: FilledButton.tonal(
                      style: FilledButton.styleFrom(
                        foregroundColor: Colors.red.shade800,
                        backgroundColor: Colors.red.shade50,
                        visualDensity: VisualDensity.compact,
                      ),
                      onPressed: _clearProductsCatalogDialog,
                      child: const Text('Clear Catalog'),
                    ),
                  ),
                  const Divider(height: 1),
                  ListTile(
                    contentPadding:
                        const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
                    leading: Container(
                      padding: const EdgeInsets.all(8),
                      decoration: BoxDecoration(
                        color: Colors.red.shade50,
                        borderRadius: BorderRadius.circular(10),
                      ),
                      child:
                          const Icon(Icons.delete_forever, color: Colors.red),
                    ),
                    title: const Text('Reset All Shop Data',
                        style: TextStyle(
                            fontWeight: FontWeight.bold, color: Colors.red)),
                    subtitle: const Text(
                      'Factory reset: delete all orders, products, and customers.',
                      style: TextStyle(fontSize: 12, color: Colors.grey),
                    ),
                    trailing: FilledButton(
                      style: FilledButton.styleFrom(
                        backgroundColor: Colors.red.shade700,
                        visualDensity: VisualDensity.compact,
                      ),
                      onPressed: _resetAllShopDataDialog,
                      child: const Text('Reset All'),
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 20),
          ],

          // Documentation & User Manual
          Text(
            s.t('helpManualSection'),
            style: TextStyle(
              fontSize: 12,
              fontWeight: FontWeight.w800,
              color: Colors.grey.shade700,
              letterSpacing: 0.5,
            ),
          ),
          const SizedBox(height: 8),
          Card(
            child: ListTile(
              contentPadding:
                  const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
              leading: Container(
                padding: const EdgeInsets.all(8),
                decoration: BoxDecoration(
                  color: const Color(0xFF0F766E).withValues(alpha: 0.12),
                  borderRadius: BorderRadius.circular(10),
                ),
                child: const Icon(Icons.menu_book_rounded,
                    color: Color(0xFF0F766E), size: 24),
              ),
              title: const Text(
                'App Documentation & User Manual',
                style: TextStyle(fontWeight: FontWeight.bold, fontSize: 15),
              ),
              subtitle: const Text(
                'Detailed pin-to-pin guide for orders, khata, sync, thermal printing & settings',
                style: TextStyle(fontSize: 12, color: Colors.grey),
              ),
              trailing: const Icon(Icons.chevron_right, color: Colors.grey),
              onTap: () {
                Navigator.push(
                  context,
                  MaterialPageRoute<void>(
                    builder: (_) => const AppDocumentationScreen(),
                  ),
                );
              },
            ),
          ),
          const SizedBox(height: 20),

          // App Details
          Text(
            s.t('aboutSection'),
            style: TextStyle(
              fontSize: 12,
              fontWeight: FontWeight.w800,
              color: Colors.grey.shade700,
              letterSpacing: 0.5,
            ),
          ),
          const SizedBox(height: 8),
          Card(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Row(
                children: [
                  Container(
                    padding: const EdgeInsets.all(8),
                    decoration: BoxDecoration(
                      color: Colors.blue.shade50,
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: Icon(Icons.info_outline, color: Colors.blue.shade700),
                  ),
                  const SizedBox(width: 12),
                  Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        _customService.shopName,
                        style: const TextStyle(
                            fontWeight: FontWeight.bold, fontSize: 14),
                      ),
                      const SizedBox(height: 2),
                      const Text(
                        'Version ${String.fromEnvironment('APP_VERSION', defaultValue: '1.2.0')} • Offline SQLite DB & Cloud Ready',
                        style: TextStyle(fontSize: 12, color: Colors.grey),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildClosedAppHealthCard() {
    final notifsOk = _diagnostics['notificationsEnabled'] != false;
    final exactOk = _diagnostics['exactAlarmsAllowed'] != false;
    final batteryOk = _diagnostics['ignoringBatteryOptimizations'] == true;
    final activeAlarms = (_diagnostics['activeNativeAlarmsCount'] as int?) ?? 0;
    final jobActive = _diagnostics['periodicJobScheduled'] == true;
    final mfg = (_diagnostics['manufacturer'] as String?) ?? '';

    final allReady = notifsOk && exactOk && batteryOk;

    return Container(
      margin: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: allReady ? const Color(0xFFF0FDF4) : const Color(0xFFFFFBEB),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(
          color: allReady ? const Color(0xFF86EFAC) : const Color(0xFFFCD34D),
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(
                allReady ? Icons.verified_user_rounded : Icons.tune_rounded,
                size: 18,
                color: allReady
                    ? const Color(0xFF15803D)
                    : const Color(0xFFB45309),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  allReady
                      ? 'Closed-App Delivery Ready ($activeAlarms alarms${jobActive ? " + watchdog" : ""})'
                      : 'Closed-App Delivery Health Check',
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w700,
                    color: allReady
                        ? const Color(0xFF166534)
                        : const Color(0xFF92400E),
                  ),
                ),
              ),
              IconButton(
                visualDensity: VisualDensity.compact,
                padding: EdgeInsets.zero,
                constraints: const BoxConstraints(),
                tooltip: 'Refresh status',
                icon: const Icon(Icons.refresh, size: 18),
                onPressed: _refreshDiagnostics,
              ),
            ],
          ),
          const SizedBox(height: 8),
          _buildDiagRow(
            label: 'System Notifications',
            ok: notifsOk,
            okText: 'Allowed',
            badText: 'Blocked',
            actionLabel: notifsOk ? 'Settings' : 'Enable',
            onTap: () async {
              if (!notifsOk) {
                await AppNotificationService.instance
                    .requestNotificationsPermission();
                final nowOk = await AppNotificationService.instance
                    .areNotificationsEnabled();
                if (!nowOk) {
                  await AppNotificationService.instance
                      .openNotificationSettings();
                }
              } else {
                await AppNotificationService.instance
                    .openNotificationSettings();
              }
              await _refreshDiagnostics();
            },
          ),
          const SizedBox(height: 6),
          _buildDiagRow(
            label: 'Battery Background Mode',
            ok: batteryOk,
            okText: 'Unrestricted',
            badText: 'Optimized (May Kill Alarms)',
            actionLabel: batteryOk ? 'View' : 'Fix Now',
            onTap: () async {
              await AppNotificationService.instance
                  .requestIgnoreBatteryOptimizations();
              await _refreshDiagnostics();
            },
          ),
          const SizedBox(height: 6),
          _buildDiagRow(
            label: 'Exact Alarms Permission',
            ok: exactOk,
            okText: 'Allowed',
            badText: 'Restricted',
            actionLabel: exactOk ? 'Settings' : 'Allow',
            onTap: () async {
              await AppNotificationService.instance.openExactAlarmSettings();
              await _refreshDiagnostics();
            },
          ),
          if (mfg.isNotEmpty) ...[
            const SizedBox(height: 8),
            Row(
              children: [
                Expanded(
                  child: Text(
                    'Device: $mfg — allow Autostart / Background Activity directly for this app:',
                    style: const TextStyle(fontSize: 11, color: Colors.black54),
                  ),
                ),
                const SizedBox(width: 8),
                TextButton(
                  style: TextButton.styleFrom(
                    visualDensity: VisualDensity.compact,
                    padding: const EdgeInsets.symmetric(horizontal: 10),
                  ),
                  onPressed: () async {
                    await AppNotificationService.instance.openAutostartSettings();
                  },
                  child: const Text('Autostart / App Info',
                      style: TextStyle(fontSize: 11, fontWeight: FontWeight.w700)),
                ),
              ],
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildDiagRow({
    required String label,
    required bool ok,
    required String okText,
    required String badText,
    required String actionLabel,
    required VoidCallback onTap,
  }) {
    return Row(
      children: [
        Icon(
          ok ? Icons.check_circle : Icons.warning_amber_rounded,
          size: 16,
          color: ok ? const Color(0xFF16A34A) : const Color(0xFFD97706),
        ),
        const SizedBox(width: 6),
        Expanded(
          child: Text(
            '$label: ${ok ? okText : badText}',
            style: TextStyle(
              fontSize: 11.5,
              fontWeight: FontWeight.w600,
              color: ok ? Colors.black87 : const Color(0xFF92400E),
            ),
          ),
        ),
        SizedBox(
          height: 26,
          child: OutlinedButton(
            style: OutlinedButton.styleFrom(
              padding: const EdgeInsets.symmetric(horizontal: 10),
              visualDensity: VisualDensity.compact,
              side: BorderSide(
                color: ok ? Colors.grey.shade400 : const Color(0xFFD97706),
              ),
            ),
            onPressed: onTap,
            child: Text(
              actionLabel,
              style: TextStyle(
                fontSize: 11,
                fontWeight: FontWeight.w700,
                color: ok ? Colors.black87 : const Color(0xFFB45309),
              ),
            ),
          ),
        ),
      ],
    );
  }

  void _showBatteryGuideDialog() {
    showModalBottomSheet<void>(
      context: context,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (ctx) {
        return Padding(
          padding: const EdgeInsets.fromLTRB(20, 20, 20, 30),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Container(
                    padding: const EdgeInsets.all(8),
                    decoration: BoxDecoration(
                      color: const Color(0xFFCCFBF1),
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: const Icon(Icons.battery_saver, color: Color(0xFF0F766E)),
                  ),
                  const SizedBox(width: 12),
                  const Expanded(
                    child: Text(
                      'Ensure Closed-App Notifications Ring',
                      style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 14),
              const Text(
                'Phones with aggressive power-saving (Xiaomi HyperOS/MIUI, Vivo FuntouchOS, Samsung OneUI, Realme) can delay alarms when apps are swiped away. Follow these 3 quick steps:',
                style: TextStyle(fontSize: 12, color: Colors.black87),
              ),
              const SizedBox(height: 12),
              _buildGuideStep('1', 'Long-press the Shop app icon on your home screen > Tap "App Info" (ⓘ).'),
              const SizedBox(height: 8),
              _buildGuideStep('2', 'Tap Battery / Battery Saver > Choose "Unrestricted" or "No restrictions".'),
              const SizedBox(height: 8),
              _buildGuideStep('3', 'Enable "Autostart" / "Allow background activity" if your phone shows this option.'),
              const SizedBox(height: 16),
              SizedBox(
                width: double.infinity,
                child: FilledButton.icon(
                  style: FilledButton.styleFrom(
                    backgroundColor: const Color(0xFF0F766E),
                    padding: const EdgeInsets.symmetric(vertical: 12),
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                  ),
                  icon: const Icon(Icons.check, size: 18),
                  label: const Text('GOT IT'),
                  onPressed: () => Navigator.pop(ctx),
                ),
              ),
            ],
          ),
        );
      },
    );
  }

  Widget _buildGuideStep(String number, String text) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Container(
          width: 22,
          height: 22,
          alignment: Alignment.center,
          decoration: const BoxDecoration(
            color: Color(0xFF0F766E),
            shape: BoxShape.circle,
          ),
          child: Text(
            number,
            style: const TextStyle(color: Colors.white, fontSize: 11, fontWeight: FontWeight.bold),
          ),
        ),
        const SizedBox(width: 10),
        Expanded(
          child: Text(text, style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w500)),
        ),
      ],
    );
  }
}
