import 'dart:async';
import 'dart:convert';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:flutter_timezone/flutter_timezone.dart';
import 'package:intl/intl.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:timezone/data/latest_all.dart' as tz;
import 'package:timezone/timezone.dart' as tz;
import 'package:shop/app_keys.dart';
import 'package:shop/database/database_helper.dart';
import 'package:shop/repositories/customer_repository.dart';
import 'package:shop/repositories/delivery_repository.dart';
import 'package:shop/repositories/order_repository.dart';
import 'package:shop/repositories/product_repository.dart';
import 'package:shop/screens/delivery_partners_screen.dart';
import 'package:shop/screens/history_screen.dart';
import 'package:shop/screens/khata_book_screen.dart';
import 'package:shop/screens/procurement_screen.dart';
import 'package:shop/screens/simple_product_admin_screen.dart';
import 'package:shop/screens/storage_management_screen.dart';
import 'package:shop/services/backup_service.dart';

enum NotificationScheduleMode {
  threeTimesDaily, // Legacy
  hourly, // Every 1 hour from 7 AM - 9 PM
  every2Hours, // Every 2 hours from 8 AM - 8 PM
  scheduled, // Custom user-defined times of day
}

/// User-defined custom shop reminder (title, optional note, time, and optional weekdays).
class CustomReminderItem {
  const CustomReminderItem({
    required this.id,
    required this.title,
    this.note = '',
    required this.hour,
    required this.minute,
    this.weekdays = const <int>[], // 1=Mon..7=Sun; empty = every day
    this.enabled = true,
  });

  final int id;
  final String title;
  final String note;
  final int hour;
  final int minute;
  final List<int> weekdays;
  final bool enabled;

  CustomReminderItem copyWith({
    int? id,
    String? title,
    String? note,
    int? hour,
    int? minute,
    List<int>? weekdays,
    bool? enabled,
  }) {
    return CustomReminderItem(
      id: id ?? this.id,
      title: title ?? this.title,
      note: note ?? this.note,
      hour: hour ?? this.hour,
      minute: minute ?? this.minute,
      weekdays: weekdays ?? this.weekdays,
      enabled: enabled ?? this.enabled,
    );
  }

  Map<String, dynamic> toMap() => {
        'id': id,
        'title': title,
        'note': note,
        'hour': hour,
        'minute': minute,
        'weekdays': weekdays,
        'enabled': enabled,
      };

  factory CustomReminderItem.fromMap(Map<String, dynamic> map) {
    final rawDays = map['weekdays'] as List<dynamic>? ?? const [];
    return CustomReminderItem(
      id: (map['id'] as num?)?.toInt() ??
          DateTime.now().millisecondsSinceEpoch & 0x7FFFFFFF,
      title: (map['title'] as String?) ?? 'Shop Reminder',
      note: (map['note'] as String?) ?? '',
      hour: ((map['hour'] as num?)?.toInt() ?? 9).clamp(0, 23),
      minute: ((map['minute'] as num?)?.toInt() ?? 0).clamp(0, 59),
      weekdays: rawDays
          .map((e) => (e as num?)?.toInt() ?? 0)
          .where((d) => d >= 1 && d <= 7)
          .toList(),
      enabled: map['enabled'] != false,
    );
  }
}

class AppNotificationService {
  AppNotificationService._();
  static final AppNotificationService instance = AppNotificationService._();

  static const MethodChannel _nativeChannel =
      MethodChannel('com.example.shop/background_notifications');

  final FlutterLocalNotificationsPlugin _notificationsPlugin =
      FlutterLocalNotificationsPlugin();

  Timer? _periodicTimer;
  bool _initialized = false;
  bool _timezoneConfigured = false;
  bool _isRescheduling = false;
  bool _pendingReschedule = false;
  Completer<void>? _rescheduleCompleter;

  static const String _channelId = 'shop_alerts_high_priority_v1';
  static const String _legacyChannelId = 'shop_order_reminders';
  static const String _channelName = 'Shop Urgent Alerts & Reminders';
  static const String _channelDesc =
      'Important business reminders, order updates, and counter notifications';

  static const String _prefEnabledKey = 'hourly_reminders_enabled';
  static const String _prefLastNotifiedKey = 'last_notified_slot_key';

  // Category specific keys
  static const String _prefPendingEnabledKey = 'notif_pending_orders_enabled';
  static const String _prefPendingModeKey =
      'notif_pending_orders_mode'; // 'scheduled', 'hourly', 'two_hours'
  static const String _prefPendingTimesKey =
      'notif_pending_orders_times'; // string list ["10:00", "14:00", "19:00"]

  static const String _prefProcureEnabledKey = 'notif_procure_enabled';
  static const String _prefProcureTimesKey =
      'notif_procure_times'; // string list ["09:30", "17:30"]

  static const String _prefDailyReportEnabledKey =
      'notif_daily_report_enabled';
  static const String _prefDailyReportTimeKey =
      'notif_daily_report_time'; // string "21:00"

  static const String _prefKhataOverdueEnabledKey =
      'notif_khata_overdue_enabled';
  static const String _prefKhataOverdueTimeKey = 'notif_khata_overdue_time';
  static const String _prefKhataOverdueDaysKey = 'notif_khata_overdue_days';
  static const String _prefCreditLimitEnabledKey =
      'notif_credit_limit_alert_enabled';

  static const String _prefDriverPayoutEnabledKey =
      'notif_driver_payout_enabled';
  static const String _prefDriverPayoutTimeKey = 'notif_driver_payout_time';
  static const String _prefDriverPayoutDayKey =
      'notif_driver_payout_day'; // 0 = daily, 1..7 = Mon..Sun

  static const String _prefUnpricedEnabledKey = 'notif_unpriced_items_enabled';
  static const String _prefUnpricedTimeKey = 'notif_unpriced_items_time';

  static const String _prefOrderPaymentPushEnabledKey =
      'notif_order_payment_push_enabled';

  static const String _prefBackupEnabledKey = 'notif_backup_reminder_enabled';
  static const String _prefBackupTimeKey = 'notif_backup_reminder_time';
  static const String _prefBackupDaysKey = 'notif_backup_reminder_days';
  static const String _prefLastBackupAtKey = 'last_backup_at';
  static const String _prefBackupBaselineAtKey = 'backup_reminder_baseline_at';

  static const String _prefCustomRemindersKey = 'notif_custom_reminders';

  bool get _isAndroid =>
      !kIsWeb && defaultTargetPlatform == TargetPlatform.android;

  Future<void> initialize() async {
    DatabaseHelper.onCreditLimitAlert = checkAndNotifyCreditLimit;
    if (_initialized) return;

    try {
      const androidSettings =
          AndroidInitializationSettings('@mipmap/ic_launcher');
      const initSettings = InitializationSettings(android: androidSettings);

      await _notificationsPlugin.initialize(
        initSettings,
        onDidReceiveNotificationResponse: (response) {
          handlePayload(response.payload);
        },
      );

      // Listen for warm-start taps coming from native Android notifications
      if (_isAndroid) {
        _nativeChannel.setMethodCallHandler((call) async {
          if (call.method == 'onNotificationTap') {
            final payload = call.arguments?.toString();
            handlePayload(payload);
          }
        });
      }

      // Create high-priority Notification Channels for Android 8.0+ (do NOT prompt runtime dialogs here).
      final androidNotificationDetails =
          _notificationsPlugin.resolvePlatformSpecificImplementation<
              AndroidFlutterLocalNotificationsPlugin>();
      if (androidNotificationDetails != null) {
        await androidNotificationDetails.createNotificationChannel(
          const AndroidNotificationChannel(
            _channelId,
            _channelName,
            description: _channelDesc,
            importance: Importance.max,
            playSound: true,
            enableVibration: true,
          ),
        );
        await androidNotificationDetails.createNotificationChannel(
          const AndroidNotificationChannel(
            _legacyChannelId,
            'Shop Order & Cloud Reminders',
            description: _channelDesc,
            importance: Importance.max,
            playSound: true,
            enableVibration: true,
          ),
        );
      }
      _initialized = true;
    } catch (e) {
      debugPrint('[AppNotificationService] Plugin init error: $e');
    }

    await _configureLocalTimeZone();

    // Schedule native OS alarms + JobScheduler watchdog
    await rescheduleBackgroundNotifications().catchError((e) {
      debugPrint('Error rescheduling background notifications: $e');
    });

    // Periodic foreground check every 5 minutes (does NOT run on startup so opening the app never blasts alerts)
    _periodicTimer?.cancel();
    _periodicTimer = Timer.periodic(const Duration(minutes: 5), (_) {
      checkAndNotify();
    });
  }

  /// Checks whether the app was cold-started by tapping a native background notification.
  Future<void> checkAndConsumeInitialPayload() async {
    if (!_isAndroid) return;
    try {
      final payload =
          await _nativeChannel.invokeMethod<String>('getInitialPayload');
      if (payload != null && payload.isNotEmpty) {
        handlePayload(payload);
      }
    } catch (_) {}

    try {
      final launchDetails =
          await _notificationsPlugin.getNotificationAppLaunchDetails();
      final payload = launchDetails?.notificationResponse?.payload;
      if ((launchDetails?.didNotificationLaunchApp ?? false) &&
          payload != null &&
          payload.isNotEmpty) {
        handlePayload(payload);
      }
    } catch (_) {}
  }

  /// Configures the native local timezone so that alarms match the phone's wall-clock time.
  Future<void> _configureLocalTimeZone() async {
    if (_timezoneConfigured) return;
    try {
      tz.initializeTimeZones();
      final dynamic info = await FlutterTimezone.getLocalTimezone();
      String timeZoneName;
      if (info is String) {
        timeZoneName = info;
      } else {
        try {
          timeZoneName = info.identifier as String;
        } catch (_) {
          timeZoneName = info.toString();
        }
      }
      tz.setLocalLocation(tz.getLocation(timeZoneName));
      _timezoneConfigured = true;
      debugPrint(
          '[AppNotificationService] Local timezone configured: $timeZoneName');
    } catch (e) {
      debugPrint('[AppNotificationService] FlutterTimezone lookup error: $e');
      try {
        tz.initializeTimeZones();
        final offset = DateTime.now().timeZoneOffset;
        for (final loc in tz.timeZoneDatabase.locations.values) {
          if (loc.currentTimeZone.offset == offset.inMilliseconds) {
            tz.setLocalLocation(loc);
            _timezoneConfigured = true;
            debugPrint(
                '[AppNotificationService] Matched fallback timezone: ${loc.name}');
            break;
          }
        }
        if (!_timezoneConfigured) {
          tz.setLocalLocation(tz.getLocation('Asia/Kolkata'));
          _timezoneConfigured = true;
        }
      } catch (_) {}
    }
  }

  /// Calculates the next occurrence of a given hour and minute in the device's local timezone.
  tz.TZDateTime _nextInstanceOfTime(int hour, int minute) {
    final now = tz.TZDateTime.now(tz.local);
    var scheduledDate = tz.TZDateTime(
      tz.local,
      now.year,
      now.month,
      now.day,
      hour,
      minute,
    );
    if (scheduledDate.isBefore(now)) {
      scheduledDate = scheduledDate.add(const Duration(days: 1));
    }
    return scheduledDate;
  }

  /// Safe zonedSchedule fallback when native Android MethodChannel is unavailable.
  Future<void> _safeZonedSchedule({
    required int id,
    required String title,
    required String body,
    required tz.TZDateTime scheduledDate,
    required NotificationDetails notificationDetails,
    required String payload,
    DateTimeComponents? matchDateTimeComponents,
    bool useAlarmClock = true,
  }) async {
    if (useAlarmClock) {
      try {
        await _notificationsPlugin.zonedSchedule(
          id,
          title,
          body,
          scheduledDate,
          notificationDetails,
          androidScheduleMode: AndroidScheduleMode.alarmClock,
          uiLocalNotificationDateInterpretation:
              UILocalNotificationDateInterpretation.absoluteTime,
          matchDateTimeComponents: matchDateTimeComponents,
          payload: payload,
        );
        return;
      } catch (_) {}
    }

    try {
      await _notificationsPlugin.zonedSchedule(
        id,
        title,
        body,
        scheduledDate,
        notificationDetails,
        androidScheduleMode: AndroidScheduleMode.exactAllowWhileIdle,
        uiLocalNotificationDateInterpretation:
            UILocalNotificationDateInterpretation.absoluteTime,
        matchDateTimeComponents: matchDateTimeComponents,
        payload: payload,
      );
      return;
    } catch (_) {}

    try {
      await _notificationsPlugin.zonedSchedule(
        id,
        title,
        body,
        scheduledDate,
        notificationDetails,
        androidScheduleMode: AndroidScheduleMode.inexactAllowWhileIdle,
        uiLocalNotificationDateInterpretation:
            UILocalNotificationDateInterpretation.absoluteTime,
        matchDateTimeComponents: matchDateTimeComponents,
        payload: payload,
      );
    } catch (err) {
      debugPrint(
          '[AppNotificationService] Fallback zonedSchedule error: $err');
    }
  }

  /// Schedules a 30-second test alarm to verify background alarm delivery when app is closed.
  Future<void> scheduleTestBackgroundAlarm({int delaySeconds = 30}) async {
    if (_isAndroid) {
      try {
        await _nativeChannel.invokeMethod<bool>(
          'scheduleTestAlarm',
          {'delaySeconds': delaySeconds},
        );
        return;
      } catch (e) {
        debugPrint(
            '[AppNotificationService] Native test alarm unavailable, using plugin fallback: $e');
      }
    }

    await _configureLocalTimeZone();
    final now = tz.TZDateTime.now(tz.local);
    final scheduledDate = now.add(Duration(seconds: delaySeconds));

    const testDetails = AndroidNotificationDetails(
      _channelId,
      _channelName,
      channelDescription: _channelDesc,
      importance: Importance.max,
      priority: Priority.high,
      color: Color(0xFF0F766E),
      playSound: true,
      enableVibration: true,
      visibility: NotificationVisibility.public,
      styleInformation: BigTextStyleInformation(''),
    );

    await _safeZonedSchedule(
      id: 999,
      title: '⏰ Closed-App Alarm Test SUCCESS!',
      body:
          'Exact native alarm fired on schedule ($delaySeconds s)! Your notifications will ring on time even when the app is closed.',
      scheduledDate: scheduledDate,
      notificationDetails: const NotificationDetails(android: testDetails),
      payload: 'test_alarm',
      useAlarmClock: true,
    );
  }

  /// Returns real-time Android system health diagnostics for background notification delivery.
  Future<Map<String, dynamic>> getNotificationDiagnostics() async {
    if (_isAndroid) {
      try {
        final raw = await _nativeChannel
            .invokeMapMethod<String, dynamic>('getNotificationDiagnostics');
        if (raw != null) return raw;
      } catch (_) {}
    }
    return <String, dynamic>{
      'notificationsEnabled': await areNotificationsEnabled(),
      'exactAlarmsAllowed': await canScheduleExactAlarms(),
      'ignoringBatteryOptimizations': true,
      'activeNativeAlarmsCount': 0,
      'periodicJobScheduled': false,
      'dbExists': false,
      'manufacturer': '',
      'sdkInt': 34,
    };
  }

  Future<bool> requestIgnoreBatteryOptimizations() async {
    if (!_isAndroid) return true;
    try {
      return (await _nativeChannel
              .invokeMethod<bool>('requestIgnoreBatteryOptimizations')) ??
          false;
    } catch (_) {
      return false;
    }
  }

  Future<bool> openExactAlarmSettings() async {
    if (!_isAndroid) return true;
    try {
      return (await _nativeChannel
              .invokeMethod<bool>('openExactAlarmSettings')) ??
          false;
    } catch (_) {
      return false;
    }
  }

  Future<bool> openNotificationSettings() async {
    if (!_isAndroid) return true;
    try {
      return (await _nativeChannel
              .invokeMethod<bool>('openNotificationSettings')) ??
          false;
    } catch (_) {
      return false;
    }
  }

  Future<bool> openAutostartSettings() async {
    if (!_isAndroid) return true;
    try {
      return (await _nativeChannel
              .invokeMethod<bool>('openAutostartSettings')) ??
          false;
    } catch (_) {
      return false;
    }
  }

  /// Check if exact alarms can be scheduled on this device (Android 12+).
  Future<bool> canScheduleExactAlarms() async {
    if (_isAndroid) {
      try {
        final diag = await _nativeChannel
            .invokeMapMethod<String, dynamic>('getNotificationDiagnostics');
        if (diag != null && diag.containsKey('exactAlarmsAllowed')) {
          return diag['exactAlarmsAllowed'] == true;
        }
      } catch (_) {}
    }
    try {
      final androidDetails =
          _notificationsPlugin.resolvePlatformSpecificImplementation<
              AndroidFlutterLocalNotificationsPlugin>();
      return (await androidDetails?.canScheduleExactNotifications()) ?? true;
    } catch (_) {
      return true;
    }
  }

  /// Prompts Android system settings to grant exact alarm scheduling if needed.
  Future<void> requestExactAlarmsPermission() async {
    if (_isAndroid) {
      final opened = await openExactAlarmSettings();
      if (opened) return;
    }
    try {
      final androidDetails =
          _notificationsPlugin.resolvePlatformSpecificImplementation<
              AndroidFlutterLocalNotificationsPlugin>();
      await androidDetails?.requestExactAlarmsPermission();
    } catch (_) {}
  }

  /// Check if the user has enabled notifications in Android system settings.
  Future<bool> areNotificationsEnabled() async {
    if (_isAndroid) {
      try {
        final diag = await _nativeChannel
            .invokeMapMethod<String, dynamic>('getNotificationDiagnostics');
        if (diag != null && diag.containsKey('notificationsEnabled')) {
          return diag['notificationsEnabled'] == true;
        }
      } catch (_) {}
    }
    try {
      final androidDetails =
          _notificationsPlugin.resolvePlatformSpecificImplementation<
              AndroidFlutterLocalNotificationsPlugin>();
      return (await androidDetails?.areNotificationsEnabled()) ?? true;
    } catch (_) {
      return true;
    }
  }

  /// Explicitly requests system notification permission on Android 13+.
  Future<bool?> requestNotificationsPermission() async {
    try {
      final androidDetails =
          _notificationsPlugin.resolvePlatformSpecificImplementation<
              AndroidFlutterLocalNotificationsPlugin>();
      return await androidDetails?.requestNotificationsPermission();
    } catch (e) {
      debugPrint(
          '[AppNotificationService] requestNotificationsPermission error: $e');
      return null;
    }
  }

  /// Fires an instant 1-second heads-up test notification to verify sound & banner.
  Future<bool> showInstantTestNotification() async {
    final androidDetails =
        _notificationsPlugin.resolvePlatformSpecificImplementation<
            AndroidFlutterLocalNotificationsPlugin>();
    final areEnabled = (await androidDetails?.areNotificationsEnabled()) ?? true;
    if (!areEnabled) {
      await requestNotificationsPermission();
    }

    const testDetails = AndroidNotificationDetails(
      _channelId,
      _channelName,
      channelDescription: _channelDesc,
      importance: Importance.max,
      priority: Priority.high,
      color: Color(0xFF0F766E),
      playSound: true,
      enableVibration: true,
      visibility: NotificationVisibility.public,
      styleInformation: BigTextStyleInformation(''),
    );

    await _notificationsPlugin.show(
      888,
      '🔔 Notification Test SUCCESS!',
      'Sound, vibration, and banner are working on this phone!',
      const NotificationDetails(android: testDetails),
      payload: 'test_instant',
    );
    return areEnabled;
  }

  /// Shows immediate heads-up notification when an order or broadcast arrives from another device.
  Future<void> showLiveOrderNotification({
    required String title,
    required String body,
    String payload = 'pending_orders',
  }) async {
    const details = AndroidNotificationDetails(
      _channelId,
      _channelName,
      channelDescription: _channelDesc,
      importance: Importance.max,
      priority: Priority.high,
      color: Color(0xFF0F766E),
      playSound: true,
      enableVibration: true,
      visibility: NotificationVisibility.public,
      styleInformation: BigTextStyleInformation(''),
    );

    await _notificationsPlugin.show(
      DateTime.now().millisecondsSinceEpoch ~/ 1000,
      title,
      body,
      const NotificationDetails(android: details),
      payload: payload,
    );
  }

  /// Exports the complete active notification schedule to a map for cloud sync and native Android scheduler.
  Future<Map<String, dynamic>> exportNotificationSettingsMap() async {
    final prefs = await SharedPreferences.getInstance();
    var lastBackupAt = prefs.getString(_prefLastBackupAtKey);
    if (lastBackupAt == null || lastBackupAt.isEmpty) {
      lastBackupAt = prefs.getString(_prefBackupBaselineAtKey);
      if (lastBackupAt == null || lastBackupAt.isEmpty) {
        lastBackupAt = DateTime.now().toIso8601String();
        await prefs.setString(_prefBackupBaselineAtKey, lastBackupAt);
      }
    }
    final customReminders = await getCustomReminders();
    return {
      'enabled': await isEnabled(),
      'pending_enabled': await isPendingOrdersEnabled(),
      'pending_mode': await getPendingOrdersMode(),
      'pending_times': prefs.getStringList(_prefPendingTimesKey) ??
          ['10:00', '14:00', '19:00'],
      'procure_enabled': await isProcurementEnabled(),
      'procure_times':
          prefs.getStringList(_prefProcureTimesKey) ?? ['09:30', '17:30'],
      'daily_report_enabled': await isDailyReportEnabled(),
      'daily_report_time':
          prefs.getString(_prefDailyReportTimeKey) ?? '21:00',
      'price_caution_enabled': await isPriceCautionEnabled(),
      'price_caution_days': await getPriceCautionDays(),
      'khata_overdue_enabled': await isKhataOverdueEnabled(),
      'khata_overdue_time': _formatTimeOfDay(await getKhataOverdueTime()),
      'khata_overdue_days': await getKhataOverdueDays(),
      'credit_limit_alert_enabled': await isCreditLimitAlertEnabled(),
      'driver_payout_enabled': await isDriverPayoutEnabled(),
      'driver_payout_time': _formatTimeOfDay(await getDriverPayoutTime()),
      'driver_payout_day': await getDriverPayoutDay(),
      'unpriced_items_enabled': await isUnpricedItemsEnabled(),
      'unpriced_items_time': _formatTimeOfDay(await getUnpricedItemsTime()),
      'order_payment_push_enabled': await isOrderPaymentPushEnabled(),
      'backup_reminder_enabled': await isBackupReminderEnabled(),
      'backup_reminder_time': _formatTimeOfDay(await getBackupReminderTime()),
      'backup_reminder_days': await getBackupReminderDays(),
      'last_backup_at': lastBackupAt,
      'custom_reminders': customReminders.map((e) => e.toMap()).toList(),
    };
  }

  /// Applies notification schedule received from the cloud (Firestore) and reschedules native alarms.
  Future<void> applyCloudNotificationSettings(Map<String, dynamic> map) async {
    final prefs = await SharedPreferences.getInstance();
    if (map.containsKey('enabled')) {
      await prefs.setBool(_prefEnabledKey, map['enabled'] == true);
    }
    if (map.containsKey('pending_enabled')) {
      await prefs.setBool(
          _prefPendingEnabledKey, map['pending_enabled'] == true);
    }
    if (map.containsKey('pending_mode') && map['pending_mode'] is String) {
      await prefs.setString(
          _prefPendingModeKey, map['pending_mode'] as String);
    }
    if (map.containsKey('pending_times') && map['pending_times'] is List) {
      final list =
          (map['pending_times'] as List).map((e) => e.toString()).toList();
      await prefs.setStringList(_prefPendingTimesKey, list);
    }
    if (map.containsKey('procure_enabled')) {
      await prefs.setBool(
          _prefProcureEnabledKey, map['procure_enabled'] == true);
    }
    if (map.containsKey('procure_times') && map['procure_times'] is List) {
      final list =
          (map['procure_times'] as List).map((e) => e.toString()).toList();
      await prefs.setStringList(_prefProcureTimesKey, list);
    }
    if (map.containsKey('daily_report_enabled')) {
      await prefs.setBool(
          _prefDailyReportEnabledKey, map['daily_report_enabled'] == true);
    }
    if (map.containsKey('daily_report_time') &&
        map['daily_report_time'] is String) {
      await prefs.setString(
          _prefDailyReportTimeKey, map['daily_report_time'] as String);
    }
    if (map.containsKey('price_caution_enabled')) {
      await prefs.setBool(
          'price_caution_enabled', map['price_caution_enabled'] == true);
    }
    if (map.containsKey('price_caution_days') &&
        map['price_caution_days'] is num) {
      await prefs.setInt(
          'price_caution_days', (map['price_caution_days'] as num).toInt());
    }
    if (map.containsKey('khata_overdue_enabled')) {
      await prefs.setBool(
          _prefKhataOverdueEnabledKey, map['khata_overdue_enabled'] == true);
    }
    if (map.containsKey('khata_overdue_time') &&
        map['khata_overdue_time'] is String) {
      await prefs.setString(
          _prefKhataOverdueTimeKey, map['khata_overdue_time'] as String);
    }
    if (map.containsKey('khata_overdue_days') &&
        map['khata_overdue_days'] is num) {
      await prefs.setInt(
          _prefKhataOverdueDaysKey, (map['khata_overdue_days'] as num).toInt());
    }
    if (map.containsKey('credit_limit_alert_enabled')) {
      await prefs.setBool(_prefCreditLimitEnabledKey,
          map['credit_limit_alert_enabled'] == true);
    }
    if (map.containsKey('driver_payout_enabled')) {
      await prefs.setBool(
          _prefDriverPayoutEnabledKey, map['driver_payout_enabled'] == true);
    }
    if (map.containsKey('driver_payout_time') &&
        map['driver_payout_time'] is String) {
      await prefs.setString(
          _prefDriverPayoutTimeKey, map['driver_payout_time'] as String);
    }
    if (map.containsKey('driver_payout_day') &&
        map['driver_payout_day'] is num) {
      await prefs.setInt(
          _prefDriverPayoutDayKey, (map['driver_payout_day'] as num).toInt());
    }
    if (map.containsKey('unpriced_items_enabled')) {
      await prefs.setBool(
          _prefUnpricedEnabledKey, map['unpriced_items_enabled'] == true);
    }
    if (map.containsKey('unpriced_items_time') &&
        map['unpriced_items_time'] is String) {
      await prefs.setString(
          _prefUnpricedTimeKey, map['unpriced_items_time'] as String);
    }
    if (map.containsKey('order_payment_push_enabled')) {
      await prefs.setBool(_prefOrderPaymentPushEnabledKey,
          map['order_payment_push_enabled'] == true);
    }
    if (map.containsKey('backup_reminder_enabled')) {
      await prefs.setBool(
          _prefBackupEnabledKey, map['backup_reminder_enabled'] == true);
    }
    if (map.containsKey('backup_reminder_time') &&
        map['backup_reminder_time'] is String) {
      await prefs.setString(
          _prefBackupTimeKey, map['backup_reminder_time'] as String);
    }
    if (map.containsKey('backup_reminder_days') &&
        map['backup_reminder_days'] is num) {
      await prefs.setInt(
          _prefBackupDaysKey, (map['backup_reminder_days'] as num).toInt());
    }
    if (map.containsKey('custom_reminders') &&
        map['custom_reminders'] is List) {
      final list = (map['custom_reminders'] as List)
          .whereType<Map<dynamic, dynamic>>()
          .map((m) => CustomReminderItem.fromMap(m.cast<String, dynamic>()))
          .toList();
      await prefs.setString(
        _prefCustomRemindersKey,
        jsonEncode(list.map((e) => e.toMap()).toList()),
      );
    }
    await rescheduleBackgroundNotifications();
    debugPrint(
        '[AppNotificationService] Applied cloud notification settings & rescheduled alarms.');
  }

  /// Registers native Android AlarmManager exact background alarms + persisted JobScheduler watchdog.
  /// Serialized with an internal queue lock so overlapping callers never cancel each other's alarms.
  Future<void> rescheduleBackgroundNotifications() async {
    if (_isRescheduling) {
      _pendingReschedule = true;
      return _rescheduleCompleter?.future ?? Future<void>.value();
    }

    _isRescheduling = true;
    _rescheduleCompleter = Completer<void>();

    try {
      do {
        _pendingReschedule = false;
        await _executeReschedulePass();
      } while (_pendingReschedule);
    } finally {
      _isRescheduling = false;
      final done = _rescheduleCompleter;
      _rescheduleCompleter = null;
      if (done != null && !done.isCompleted) {
        done.complete();
      }
    }
  }

  Future<void> _executeReschedulePass() async {
    // 1. Clean up any legacy plugin alarm IDs (200..299) once so they never duplicate native alarms
    try {
      final pending =
          await _notificationsPlugin.pendingNotificationRequests();
      for (final p in pending) {
        if (p.id >= 200 && p.id <= 299) {
          await _notificationsPlugin.cancel(p.id);
        }
      }
    } catch (_) {}

    // 2. Primary on Android: sync config to native ShopAlarmScheduler (reads live SQLite in background)
    if (_isAndroid) {
      try {
        final configMap = await exportNotificationSettingsMap();
        final scheduledCount = await _nativeChannel.invokeMethod<int>(
          'saveAndScheduleAlarms',
          {'config': jsonEncode(configMap)},
        );
        debugPrint(
            '[AppNotificationService] Native ShopAlarmScheduler armed $scheduledCount exact alarms.');
        return;
      } catch (e) {
        debugPrint(
            '[AppNotificationService] Native alarm channel unavailable ($e); using plugin fallback.');
      }
    }

    // 3. Fallback when running outside native Android host (or MethodChannel absent in unit tests)
    try {
      final overallEnabled = await isEnabled();
      if (!overallEnabled) {
        await _notificationsPlugin.cancelAll();
        return;
      }

      await _configureLocalTimeZone();

      const androidPendingDetails = AndroidNotificationDetails(
        _channelId,
        _channelName,
        channelDescription: _channelDesc,
        importance: Importance.max,
        priority: Priority.high,
        color: Color(0xFF0F766E),
        playSound: true,
        enableVibration: true,
        visibility: NotificationVisibility.public,
        styleInformation: BigTextStyleInformation(''),
      );

      const androidProcureDetails = AndroidNotificationDetails(
        _channelId,
        _channelName,
        channelDescription: _channelDesc,
        importance: Importance.max,
        priority: Priority.high,
        color: Color(0xFFE11D48),
        playSound: true,
        enableVibration: true,
        visibility: NotificationVisibility.public,
        styleInformation: BigTextStyleInformation(''),
      );

      const androidReportDetails = AndroidNotificationDetails(
        _channelId,
        _channelName,
        channelDescription: _channelDesc,
        importance: Importance.max,
        priority: Priority.high,
        color: Color(0xFF3B82F6),
        playSound: true,
        enableVibration: true,
        visibility: NotificationVisibility.public,
        styleInformation: BigTextStyleInformation(''),
      );

      int notifIdCounter = 200;

      final pendingEnabled = await isPendingOrdersEnabled();
      if (pendingEnabled) {
        final mode = await getPendingOrdersMode();
        if (mode == 'hourly') {
          for (int h = 7; h <= 21; h++) {
            await _safeZonedSchedule(
              id: notifIdCounter++,
              title: '📋 Hourly Pending Orders Check',
              body: 'Check unfulfilled orders and update counter bills.',
              scheduledDate: _nextInstanceOfTime(h, 0),
              notificationDetails:
                  const NotificationDetails(android: androidPendingDetails),
              matchDateTimeComponents: DateTimeComponents.time,
              payload: 'pending_orders',
            );
          }
        } else if (_isTwoHourMode(mode)) {
          for (int h = 8; h <= 20; h += 2) {
            await _safeZonedSchedule(
              id: notifIdCounter++,
              title: '📋 Pending Orders Check',
              body: 'Check unfulfilled orders and update counter bills.',
              scheduledDate: _nextInstanceOfTime(h, 0),
              notificationDetails:
                  const NotificationDetails(android: androidPendingDetails),
              matchDateTimeComponents: DateTimeComponents.time,
              payload: 'pending_orders',
            );
          }
        } else {
          final times = await getPendingOrdersTimes();
          for (final t in times) {
            await _safeZonedSchedule(
              id: notifIdCounter++,
              title: '📋 Pending Orders Reminder',
              body: 'You have open orders to fulfill and close. Tap to view.',
              scheduledDate: _nextInstanceOfTime(t.hour, t.minute),
              notificationDetails:
                  const NotificationDetails(android: androidPendingDetails),
              matchDateTimeComponents: DateTimeComponents.time,
              payload: 'pending_orders',
            );
          }
        }
      }

      final procureEnabled = await isProcurementEnabled();
      if (procureEnabled) {
        final times = await getProcurementTimes();
        for (final t in times) {
          await _safeZonedSchedule(
            id: notifIdCounter++,
            title: '📦 Procurement List Reminder',
            body:
                'Items needed for customer orders. Tap to view procurement list.',
            scheduledDate: _nextInstanceOfTime(t.hour, t.minute),
            notificationDetails:
                const NotificationDetails(android: androidProcureDetails),
            matchDateTimeComponents: DateTimeComponents.time,
            payload: 'procurement',
          );
        }
      }

      final reportEnabled = await isDailyReportEnabled();
      if (reportEnabled) {
        final t = await getDailyReportTime();
        await _safeZonedSchedule(
          id: notifIdCounter++,
          title: '📊 Daily Shop Sales Summary',
          body:
              'Review today\'s completed orders, collections, and daily revenue.',
          scheduledDate: _nextInstanceOfTime(t.hour, t.minute),
          notificationDetails:
              const NotificationDetails(android: androidReportDetails),
          matchDateTimeComponents: DateTimeComponents.time,
          payload: 'daily_report',
        );
      }
    } catch (e) {
      debugPrint(
          '[AppNotificationService] Background notification fallback error: $e');
    }
  }

  static bool _isTwoHourMode(String mode) =>
      mode == 'two_hours' || mode == 'every2hours';

  void handlePayload(String? payload) {
    if (payload == null || payload.isEmpty) return;
    final nav = navigatorKey.currentState;
    if (nav == null) return;

    final db = DatabaseHelper.instance;
    final orderRepo = OrderRepository(db);
    final custRepo = CustomerRepository(db);
    final prodRepo = ProductRepository(db);
    final backupSvc = BackupService(db);

    if (payload == 'pending_orders' || payload == 'orders') {
      nav.push(
        MaterialPageRoute<void>(
          builder: (_) => HistoryScreen(
            orderRepository: orderRepo,
            backupService: backupSvc,
            customerRepository: custRepo,
            productRepository: prodRepo,
            initialFilter: HistoryFilter.pending,
          ),
        ),
      );
    } else if (payload == 'procurement') {
      nav.push(
        MaterialPageRoute<void>(
          builder: (_) => ProcurementScreen(
            orderRepository: orderRepo,
            customerRepository: custRepo,
            productRepository: prodRepo,
          ),
        ),
      );
    } else if (payload == 'stale_prices' || payload == 'manage_products') {
      nav.push(
        MaterialPageRoute<void>(
          builder: (_) => SimpleProductAdminScreen(
            productRepository: prodRepo,
            initialOnlyStalePrices: true,
          ),
        ),
      );
    } else if (payload == 'daily_report') {
      nav.push(
        MaterialPageRoute<void>(
          builder: (_) => HistoryScreen(
            orderRepository: orderRepo,
            backupService: backupSvc,
            customerRepository: custRepo,
            productRepository: prodRepo,
            initialFilter: HistoryFilter.today,
          ),
        ),
      );
    } else if (payload == 'khata' || payload == 'khata_overdue') {
      nav.push(
        MaterialPageRoute<void>(
          builder: (_) => KhataBookScreen(
            customerRepository: custRepo,
            orderRepository: orderRepo,
            productRepository: prodRepo,
            initialFilter:
                payload == 'khata_overdue' ? 'overdue30' : 'due',
          ),
        ),
      );
    } else if (payload == 'drivers' || payload == 'driver_payout') {
      nav.push(
        MaterialPageRoute<void>(
          builder: (_) => const DeliveryPartnersScreen(),
        ),
      );
    } else if (payload == 'backup') {
      nav.push(
        MaterialPageRoute<void>(
          builder: (_) => const StorageManagementScreen(),
        ),
      );
    } else if (payload == 'unpriced_items') {
      nav.push(
        MaterialPageRoute<void>(
          builder: (_) => HistoryScreen(
            orderRepository: orderRepo,
            backupService: backupSvc,
            customerRepository: custRepo,
            productRepository: prodRepo,
            initialFilter: HistoryFilter.pending,
          ),
        ),
      );
    } else if (payload.startsWith('custom_reminder:')) {
      final reminderId = int.tryParse(payload.split(':').last);
      if (reminderId != null && nav.context.mounted) {
        unawaited(_showCustomReminderDialog(nav.context, reminderId));
      }
    }
  }

  Future<void> _showCustomReminderDialog(
      BuildContext context, int reminderId) async {
    final list = await getCustomReminders();
    CustomReminderItem? match;
    for (final item in list) {
      if (item.id == reminderId) {
        match = item;
        break;
      }
    }
    if (match == null || !context.mounted) return;
    await showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Row(
          children: [
            const Icon(Icons.notifications_active_rounded,
                color: Color(0xFF0F766E)),
            const SizedBox(width: 8),
            Expanded(child: Text(match!.title)),
          ],
        ),
        content: Text(
          match.note.trim().isNotEmpty
              ? match.note
              : 'Scheduled shop reminder at ${_formatTimeOfDay(TimeOfDay(hour: match.hour, minute: match.minute))}.',
        ),
        actions: [
          FilledButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('OK'),
          ),
        ],
      ),
    );
  }

  Future<bool> isEnabled() async {
    final prefs = await SharedPreferences.getInstance();
    return prefs.getBool(_prefEnabledKey) ?? true;
  }

  Future<void> setEnabled(bool enabled) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(_prefEnabledKey, enabled);
    if (enabled) {
      await rescheduleBackgroundNotifications();
      unawaited(checkAndNotify(force: true));
    } else {
      await rescheduleBackgroundNotifications();
      try {
        await _notificationsPlugin.cancelAll();
      } catch (_) {}
    }
  }

  // --- Pending Orders Reminder Preferences ---
  Future<bool> isPendingOrdersEnabled() async {
    final prefs = await SharedPreferences.getInstance();
    return prefs.getBool(_prefPendingEnabledKey) ?? true;
  }

  Future<void> setPendingOrdersEnabled(bool enabled) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(_prefPendingEnabledKey, enabled);
    await rescheduleBackgroundNotifications();
  }

  Future<String> getPendingOrdersMode() async {
    final prefs = await SharedPreferences.getInstance();
    return prefs.getString(_prefPendingModeKey) ?? 'scheduled';
  }

  Future<void> setPendingOrdersMode(String mode) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_prefPendingModeKey, mode);
    await rescheduleBackgroundNotifications();
  }

  Future<List<TimeOfDay>> getPendingOrdersTimes() async {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getStringList(_prefPendingTimesKey);
    if (raw == null || raw.isEmpty) {
      return [
        const TimeOfDay(hour: 10, minute: 0),
        const TimeOfDay(hour: 14, minute: 0),
        const TimeOfDay(hour: 19, minute: 0),
      ];
    }
    return raw.map(_parseTimeOfDay).toList();
  }

  Future<void> setPendingOrdersTimes(List<TimeOfDay> times) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setStringList(
        _prefPendingTimesKey, times.map(_formatTimeOfDay).toList());
    await rescheduleBackgroundNotifications();
  }

  // --- Procurement List Reminder Preferences ---
  Future<bool> isProcurementEnabled() async {
    final prefs = await SharedPreferences.getInstance();
    return prefs.getBool(_prefProcureEnabledKey) ?? true;
  }

  Future<void> setProcurementEnabled(bool enabled) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(_prefProcureEnabledKey, enabled);
    await rescheduleBackgroundNotifications();
  }

  Future<List<TimeOfDay>> getProcurementTimes() async {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getStringList(_prefProcureTimesKey);
    if (raw == null || raw.isEmpty) {
      return [
        const TimeOfDay(hour: 9, minute: 30),
        const TimeOfDay(hour: 17, minute: 30),
      ];
    }
    return raw.map(_parseTimeOfDay).toList();
  }

  Future<void> setProcurementTimes(List<TimeOfDay> times) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setStringList(
        _prefProcureTimesKey, times.map(_formatTimeOfDay).toList());
    await rescheduleBackgroundNotifications();
  }

  // --- Daily Report Preferences ---
  Future<bool> isDailyReportEnabled() async {
    final prefs = await SharedPreferences.getInstance();
    return prefs.getBool(_prefDailyReportEnabledKey) ?? true;
  }

  Future<void> setDailyReportEnabled(bool enabled) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(_prefDailyReportEnabledKey, enabled);
    await rescheduleBackgroundNotifications();
  }

  Future<TimeOfDay> getDailyReportTime() async {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString(_prefDailyReportTimeKey);
    if (raw == null || raw.isEmpty) {
      return const TimeOfDay(hour: 21, minute: 0); // 9:00 PM
    }
    return _parseTimeOfDay(raw);
  }

  Future<void> setDailyReportTime(TimeOfDay time) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_prefDailyReportTimeKey, _formatTimeOfDay(time));
    await rescheduleBackgroundNotifications();
  }

  // --- Legacy Compatibility ---
  Future<NotificationScheduleMode> getScheduleMode() async {
    final mode = await getPendingOrdersMode();
    if (mode == 'hourly') return NotificationScheduleMode.hourly;
    if (_isTwoHourMode(mode)) return NotificationScheduleMode.every2Hours;
    return NotificationScheduleMode.scheduled;
  }

  Future<void> setScheduleMode(NotificationScheduleMode mode) async {
    if (mode == NotificationScheduleMode.hourly) {
      await setPendingOrdersMode('hourly');
    } else if (mode == NotificationScheduleMode.every2Hours) {
      await setPendingOrdersMode('two_hours');
    } else {
      await setPendingOrdersMode('scheduled');
    }
  }

  Future<TimeOfDay> getMorningTime() async {
    final times = await getPendingOrdersTimes();
    return times.isNotEmpty ? times.first : const TimeOfDay(hour: 10, minute: 0);
  }

  Future<void> setMorningTime(TimeOfDay time) async {
    final times = await getPendingOrdersTimes();
    if (times.isNotEmpty) {
      times[0] = time;
    } else {
      times.add(time);
    }
    await setPendingOrdersTimes(times);
  }

  Future<TimeOfDay> getMiddayTime() async {
    final times = await getPendingOrdersTimes();
    return times.length > 1 ? times[1] : const TimeOfDay(hour: 14, minute: 0);
  }

  Future<void> setMiddayTime(TimeOfDay time) async {
    final times = await getPendingOrdersTimes();
    if (times.length > 1) {
      times[1] = time;
    } else {
      times.add(time);
    }
    await setPendingOrdersTimes(times);
  }

  Future<TimeOfDay> getEveningTime() async {
    final times = await getPendingOrdersTimes();
    return times.length > 2 ? times[2] : const TimeOfDay(hour: 19, minute: 0);
  }

  Future<void> setEveningTime(TimeOfDay time) async {
    final times = await getPendingOrdersTimes();
    if (times.length > 2) {
      times[2] = time;
    } else {
      times.add(time);
    }
    await setPendingOrdersTimes(times);
  }

  // Price caution threshold days (default 30 days)
  Future<int> getPriceCautionDays() async {
    final prefs = await SharedPreferences.getInstance();
    return prefs.getInt('price_caution_days') ?? 30;
  }

  Future<void> setPriceCautionDays(int days) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setInt('price_caution_days', days);
    await rescheduleBackgroundNotifications();
  }

  Future<bool> isPriceCautionEnabled() async {
    final prefs = await SharedPreferences.getInstance();
    return prefs.getBool('price_caution_enabled') ?? true;
  }

  Future<void> setPriceCautionEnabled(bool enabled) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool('price_caution_enabled', enabled);
    await rescheduleBackgroundNotifications();
  }

  // --- Overdue Khata Follow-up Preferences ---
  Future<bool> isKhataOverdueEnabled() async {
    final prefs = await SharedPreferences.getInstance();
    return prefs.getBool(_prefKhataOverdueEnabledKey) ?? true;
  }

  Future<void> setKhataOverdueEnabled(bool enabled) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(_prefKhataOverdueEnabledKey, enabled);
    await rescheduleBackgroundNotifications();
  }

  Future<TimeOfDay> getKhataOverdueTime() async {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString(_prefKhataOverdueTimeKey);
    if (raw == null || raw.isEmpty) return const TimeOfDay(hour: 11, minute: 0);
    return _parseTimeOfDay(raw);
  }

  Future<void> setKhataOverdueTime(TimeOfDay time) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_prefKhataOverdueTimeKey, _formatTimeOfDay(time));
    await rescheduleBackgroundNotifications();
  }

  Future<int> getKhataOverdueDays() async {
    final prefs = await SharedPreferences.getInstance();
    return prefs.getInt(_prefKhataOverdueDaysKey) ?? 30;
  }

  Future<void> setKhataOverdueDays(int days) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setInt(_prefKhataOverdueDaysKey, days);
    await rescheduleBackgroundNotifications();
  }

  // --- Credit Limit Alert Preferences ---
  Future<bool> isCreditLimitAlertEnabled() async {
    final prefs = await SharedPreferences.getInstance();
    return prefs.getBool(_prefCreditLimitEnabledKey) ?? true;
  }

  Future<void> setCreditLimitAlertEnabled(bool enabled) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(_prefCreditLimitEnabledKey, enabled);
    await rescheduleBackgroundNotifications();
  }

  // --- Driver Payout Preferences ---
  Future<bool> isDriverPayoutEnabled() async {
    final prefs = await SharedPreferences.getInstance();
    return prefs.getBool(_prefDriverPayoutEnabledKey) ?? true;
  }

  Future<void> setDriverPayoutEnabled(bool enabled) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(_prefDriverPayoutEnabledKey, enabled);
    await rescheduleBackgroundNotifications();
  }

  Future<TimeOfDay> getDriverPayoutTime() async {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString(_prefDriverPayoutTimeKey);
    if (raw == null || raw.isEmpty) return const TimeOfDay(hour: 20, minute: 0);
    return _parseTimeOfDay(raw);
  }

  Future<void> setDriverPayoutTime(TimeOfDay time) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_prefDriverPayoutTimeKey, _formatTimeOfDay(time));
    await rescheduleBackgroundNotifications();
  }

  Future<int> getDriverPayoutDay() async {
    final prefs = await SharedPreferences.getInstance();
    return prefs.getInt(_prefDriverPayoutDayKey) ?? 0;
  }

  Future<void> setDriverPayoutDay(int weekdayOrZeroForDaily) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setInt(
        _prefDriverPayoutDayKey, weekdayOrZeroForDaily.clamp(0, 7));
    await rescheduleBackgroundNotifications();
  }

  // --- Unpriced Items Reminder Preferences ---
  Future<bool> isUnpricedItemsEnabled() async {
    final prefs = await SharedPreferences.getInstance();
    return prefs.getBool(_prefUnpricedEnabledKey) ?? true;
  }

  Future<void> setUnpricedItemsEnabled(bool enabled) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(_prefUnpricedEnabledKey, enabled);
    await rescheduleBackgroundNotifications();
  }

  Future<TimeOfDay> getUnpricedItemsTime() async {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString(_prefUnpricedTimeKey);
    if (raw == null || raw.isEmpty) return const TimeOfDay(hour: 18, minute: 30);
    return _parseTimeOfDay(raw);
  }

  Future<void> setUnpricedItemsTime(TimeOfDay time) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_prefUnpricedTimeKey, _formatTimeOfDay(time));
    await rescheduleBackgroundNotifications();
  }

  // --- Multi-Device Order Closed & Payment Collected Push ---
  Future<bool> isOrderPaymentPushEnabled() async {
    final prefs = await SharedPreferences.getInstance();
    return prefs.getBool(_prefOrderPaymentPushEnabledKey) ?? true;
  }

  Future<void> setOrderPaymentPushEnabled(bool enabled) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(_prefOrderPaymentPushEnabledKey, enabled);
    await rescheduleBackgroundNotifications();
  }

  // --- Backup Reminder Preferences ---
  Future<bool> isBackupReminderEnabled() async {
    final prefs = await SharedPreferences.getInstance();
    return prefs.getBool(_prefBackupEnabledKey) ?? true;
  }

  Future<void> setBackupReminderEnabled(bool enabled) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(_prefBackupEnabledKey, enabled);
    await rescheduleBackgroundNotifications();
  }

  Future<TimeOfDay> getBackupReminderTime() async {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString(_prefBackupTimeKey);
    if (raw == null || raw.isEmpty) return const TimeOfDay(hour: 20, minute: 30);
    return _parseTimeOfDay(raw);
  }

  Future<void> setBackupReminderTime(TimeOfDay time) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_prefBackupTimeKey, _formatTimeOfDay(time));
    await rescheduleBackgroundNotifications();
  }

  Future<int> getBackupReminderDays() async {
    final prefs = await SharedPreferences.getInstance();
    return prefs.getInt(_prefBackupDaysKey) ?? 7;
  }

  Future<void> setBackupReminderDays(int days) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setInt(_prefBackupDaysKey, days);
    await rescheduleBackgroundNotifications();
  }

  // --- Custom Owner Reminders ---
  Future<List<CustomReminderItem>> getCustomReminders() async {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString(_prefCustomRemindersKey);
    if (raw == null || raw.trim().isEmpty) return [];
    try {
      final list = jsonDecode(raw) as List<dynamic>;
      return list
          .whereType<Map<dynamic, dynamic>>()
          .map((m) => CustomReminderItem.fromMap(m.cast<String, dynamic>()))
          .toList();
    } catch (_) {
      return [];
    }
  }

  Future<void> setCustomReminders(List<CustomReminderItem> reminders) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(
      _prefCustomRemindersKey,
      jsonEncode(reminders.map((e) => e.toMap()).toList()),
    );
    await rescheduleBackgroundNotifications();
  }

  /// Immediate Credit Limit Alert check triggered after closing an order onto Khata or recording manual debit.
  Future<void> checkAndNotifyCreditLimit({
    required int customerId,
    required String customerName,
    required double balanceDue,
    required double creditLimit,
  }) async {
    try {
      if (!(await isEnabled()) || !(await isCreditLimitAlertEnabled())) return;
      if (creditLimit <= 0 || balanceDue < creditLimit * 0.8) return;

      final prefs = await SharedPreferences.getInstance();
      final now = DateTime.now();
      final dayPrefix = '${now.year}-${now.month}-${now.day}';
      final isExceeded = balanceDue > creditLimit;
      final tier = isExceeded ? 'over' : 'near';
      final slot = '$dayPrefix-credit-$customerId-$tier';
      final key = '${_prefLastNotifiedKey}_credit_$customerId';
      if (prefs.getString(key) == slot) return;

      final title = isExceeded
          ? '🚨 Credit Limit Exceeded: $customerName'
          : '⚠️ Near Credit Limit: $customerName';
      final body = isExceeded
          ? 'Due ₹${balanceDue.toStringAsFixed(0)} exceeded limit ₹${creditLimit.toStringAsFixed(0)}. Tap to review Khata.'
          : 'Due ₹${balanceDue.toStringAsFixed(0)} reached ${((balanceDue / creditLimit) * 100).round()}% of limit ₹${creditLimit.toStringAsFixed(0)}.';

      await _showSimpleNotification(
        id: 1200 + (customerId % 500),
        title: title,
        body: body,
        color: isExceeded ? const Color(0xFFDC2626) : const Color(0xFFD97706),
        payload: 'khata',
      );
      await prefs.setString(key, slot);
    } catch (e) {
      debugPrint('[AppNotificationService] Credit limit alert error: $e');
    }
  }

  // --- String Time Converters ---
  String _formatTimeOfDay(TimeOfDay t) =>
      '${t.hour.toString().padLeft(2, '0')}:${t.minute.toString().padLeft(2, '0')}';

  TimeOfDay _parseTimeOfDay(String s) {
    try {
      final parts = s.split(':');
      if (parts.length >= 2) {
        return TimeOfDay(
          hour: int.parse(parts[0]),
          minute: int.parse(parts[1]),
        );
      }
    } catch (_) {}
    return const TimeOfDay(hour: 9, minute: 0);
  }

  Future<void> _syncDedupeSlot(String key, String slot) async {
    if (!_isAndroid) return;
    try {
      await _nativeChannel.invokeMethod<bool>(
        'syncDedupeSlot',
        {'key': key, 'slot': slot},
      );
    } catch (_) {}
  }

  Future<bool> _isSlotAlreadyNotified(
    SharedPreferences prefs,
    String flutterKey,
    String nativeKey,
    String slot,
  ) async {
    if (prefs.getString(flutterKey) == slot) return true;
    if (!_isAndroid) return false;
    try {
      final nativeDone = await _nativeChannel.invokeMethod<bool>(
        'isDedupeSlotNotified',
        {'key': nativeKey, 'slot': slot},
      );
      if (nativeDone == true) {
        await prefs.setString(flutterKey, slot);
        return true;
      }
    } catch (_) {}
    return false;
  }

  /// Checks order, procurement, daily report, and price caution according to user schedule.
  Future<void> checkAndNotify({bool force = false}) async {
    try {
      final enabled = await isEnabled();
      if (!enabled) return;

      final now = DateTime.now();
      final prefs = await SharedPreferences.getInstance();
      final dayPrefix = '${now.year}-${now.month}-${now.day}';

      final orderRepo = OrderRepository(DatabaseHelper.instance);
      final stats = await orderRepo.getPendingAndProcurementStats();

      // 1. URGENT OVERDUE ORDERS CHECK (>3 days old, max once per day)
      if (stats.oldPendingCount > 0) {
        final overdueSlot = '$dayPrefix-overdue';
        if (force ||
            !(await _isSlotAlreadyNotified(
              prefs,
              '${_prefLastNotifiedKey}_overdue',
              'notif_overdue',
              overdueSlot,
            ))) {
          await _showOverdueNotification(
              stats.oldPendingCount, stats.pendingCount);
          await prefs.setString(
              '${_prefLastNotifiedKey}_overdue', overdueSlot);
          await _syncDedupeSlot('notif_overdue', overdueSlot);
        }
      }

      // 2. PENDING ORDERS REMINDERS (Custom times / hourly / 2-hourly)
      final pendingOn = await isPendingOrdersEnabled();
      if (pendingOn && stats.pendingCount > 0) {
        final mode = await getPendingOrdersMode();
        bool shouldNotifyPending = force;
        String pendingSlot = '$dayPrefix-pending';

        if (!force) {
          if (mode == 'hourly') {
            if (now.hour >= 7 && now.hour <= 21) {
              pendingSlot = '$dayPrefix-pending-hourly-${now.hour}';
              shouldNotifyPending = !(await _isSlotAlreadyNotified(
                prefs,
                '${_prefLastNotifiedKey}_pending_$pendingSlot',
                'notif_pending_$pendingSlot',
                pendingSlot,
              ));
            }
          } else if (_isTwoHourMode(mode)) {
            if (now.hour >= 8 && now.hour <= 20 && now.hour % 2 == 0) {
              pendingSlot = '$dayPrefix-pending-2hr-${now.hour}';
              shouldNotifyPending = !(await _isSlotAlreadyNotified(
                prefs,
                '${_prefLastNotifiedKey}_pending_$pendingSlot',
                'notif_pending_$pendingSlot',
                pendingSlot,
              ));
            }
          } else {
            final times = await getPendingOrdersTimes();
            for (final t in times) {
              final nowTotal = now.hour * 60 + now.minute;
              final targetTotal = t.hour * 60 + t.minute;
              if ((nowTotal - targetTotal).abs() <= 15 &&
                  nowTotal >= targetTotal - 1) {
                pendingSlot = '$dayPrefix-pending-${t.hour}:${t.minute}';
                shouldNotifyPending = !(await _isSlotAlreadyNotified(
                  prefs,
                  '${_prefLastNotifiedKey}_pending_$pendingSlot',
                  'notif_pending_$pendingSlot',
                  pendingSlot,
                ));
                break;
              }
            }
          }
        }

        if (shouldNotifyPending) {
          String pendingTitle =
              '📋 ${stats.pendingCount} Pending Counter Orders';
          String pendingBody =
              'You have ${stats.pendingCount} unclosed customer order(s). Tap here to review and finalize.';
          if (now.hour <= 10) {
            pendingTitle =
                '🌅 Morning Status: ${stats.pendingCount} Open Orders';
          } else if (now.hour >= 20) {
            pendingTitle =
                '🌙 Closing Reminder: ${stats.pendingCount} Unclosed Bills';
            pendingBody =
                'Day-end closing! Close counter orders to update daily sales & khata balances.';
          }

          const androidDetails = AndroidNotificationDetails(
            _channelId,
            _channelName,
            channelDescription: _channelDesc,
            importance: Importance.max,
            priority: Priority.high,
            color: Color(0xFF0F766E),
            styleInformation: BigTextStyleInformation(''),
          );
          await _notificationsPlugin.show(
            101,
            pendingTitle,
            pendingBody,
            const NotificationDetails(android: androidDetails),
            payload: 'pending_orders',
          );
          await prefs.setString(
              '${_prefLastNotifiedKey}_pending_$pendingSlot', pendingSlot);
          await _syncDedupeSlot('notif_pending_$pendingSlot', pendingSlot);
        }
      }

      // 3. PROCUREMENT LIST REMINDERS
      final procureOn = await isProcurementEnabled();
      if (procureOn && stats.toProcureCount > 0) {
        bool shouldNotifyProcure = force;
        String procureSlot = '$dayPrefix-procure';

        if (!force) {
          final times = await getProcurementTimes();
          for (final t in times) {
            final nowTotal = now.hour * 60 + now.minute;
            final targetTotal = t.hour * 60 + t.minute;
            if ((nowTotal - targetTotal).abs() <= 15 &&
                nowTotal >= targetTotal - 1) {
              procureSlot = '$dayPrefix-procure-${t.hour}:${t.minute}';
              shouldNotifyProcure = !(await _isSlotAlreadyNotified(
                prefs,
                '${_prefLastNotifiedKey}_procure_$procureSlot',
                'notif_procure_$procureSlot',
                procureSlot,
              ));
              break;
            }
          }
        }

        if (shouldNotifyProcure) {
          const androidDetails = AndroidNotificationDetails(
            _channelId,
            _channelName,
            channelDescription: _channelDesc,
            importance: Importance.max,
            priority: Priority.high,
            color: Color(0xFFE11D48),
            styleInformation: BigTextStyleInformation(''),
          );
          await _notificationsPlugin.show(
            102,
            '📦 Procurement: ${stats.toProcureCount} Item(s) Short / Needed',
            'Items are short or out of stock for customer orders. Tap to view procurement list.',
            const NotificationDetails(android: androidDetails),
            payload: 'procurement',
          );
          await prefs.setString(
              '${_prefLastNotifiedKey}_procure_$procureSlot', procureSlot);
          await _syncDedupeSlot('notif_procure_$procureSlot', procureSlot);
        }
      }

      // 4. DAILY SHOP SUMMARY REPORT
      final dailyReportOn = await isDailyReportEnabled();
      if (dailyReportOn) {
        final reportTime = await getDailyReportTime();
        final reportSlot = '$dayPrefix-daily-report';
        final nowTotal = now.hour * 60 + now.minute;
        final targetTotal = reportTime.hour * 60 + reportTime.minute;
        bool shouldNotifyReport = force ||
            ((nowTotal - targetTotal).abs() <= 15 &&
                nowTotal >= targetTotal - 1 &&
                !(await _isSlotAlreadyNotified(
                  prefs,
                  '${_prefLastNotifiedKey}_report',
                  'notif_report',
                  reportSlot,
                )));

        if (shouldNotifyReport) {
          final db = await DatabaseHelper.instance.database;
          final todayIso = DateFormat('yyyy-MM-dd').format(now);
          final todayOrders = await db.rawQuery('''
            SELECT COUNT(*) as count, COALESCE(SUM(estimate_total), 0.0) as total_sales
            FROM orders
            WHERE date(created_at) = ?
              AND deleted_at IS NULL
              AND LOWER(status) IN ('completed', 'closed')
          ''', [todayIso]);
          final totalSales =
              (todayOrders.first['total_sales'] as num?)?.toDouble() ?? 0.0;
          final completedCount =
              (todayOrders.first['count'] as num?)?.toInt() ?? 0;

          final todayPayments = await db.rawQuery('''
            SELECT COALESCE(SUM(amount), 0.0) as total_collected
            FROM customer_payments
            WHERE date(created_at) = ?
          ''', [todayIso]);
          final totalCollected =
              (todayPayments.first['total_collected'] as num?)?.toDouble() ??
                  0.0;

          await _showDailyReportNotification(
            totalSales: totalSales,
            completedCount: completedCount,
            totalCollected: totalCollected,
            pendingCount: stats.pendingCount,
          );
          await prefs.setString('${_prefLastNotifiedKey}_report', reportSlot);
          await _syncDedupeSlot('notif_report', reportSlot);
        }
      }

      // 5. MARKET PRICE CAUTION CHECK
      if (force || (now.hour >= 8 && now.hour <= 11)) {
        final priceCautionOn = await isPriceCautionEnabled();
        if (priceCautionOn) {
          final cautionDays = await getPriceCautionDays();
          final prodRepo = ProductRepository(DatabaseHelper.instance);
          final staleCount =
              await prodRepo.getStalePriceCount(thresholdDays: cautionDays);
          final priceCautionSlot = '$dayPrefix-price-caution';
          if (staleCount > 0 &&
              (force ||
                  !(await _isSlotAlreadyNotified(
                    prefs,
                    '${_prefLastNotifiedKey}_price_caution',
                    'notif_price_caution',
                    priceCautionSlot,
                  )))) {
            await _showStalePriceNotification(staleCount, cautionDays);
            await prefs.setString(
                '${_prefLastNotifiedKey}_price_caution', priceCautionSlot);
            await _syncDedupeSlot('notif_price_caution', priceCautionSlot);
          } else if (staleCount == 0) {
            await _notificationsPlugin.cancel(104);
          }
        }
      }

      // 6. OVERDUE KHATA / UDHAAR FOLLOW-UP ALERT
      if (await isKhataOverdueEnabled()) {
        final target = await getKhataOverdueTime();
        final slot = '$dayPrefix-khata-overdue';
        if (force ||
            (_isTimeNearNow(now, target) &&
                !(await _isSlotAlreadyNotified(
                  prefs,
                  '${_prefLastNotifiedKey}_khata_overdue',
                  'notif_khata_overdue',
                  slot,
                )))) {
          final daysThreshold = await getKhataOverdueDays();
          final khataList = await DatabaseHelper.instance.getCustomerKhataList();
          final overdueRows = khataList.where((row) {
            final due = (row['balance_due'] as num?)?.toDouble() ?? 0.0;
            final days = (row['days_overdue'] as num?)?.toInt() ?? 0;
            return due > 0.01 && days >= daysThreshold;
          }).toList();
          if (overdueRows.isNotEmpty) {
            final totalDue = overdueRows.fold<double>(
                0.0,
                (sum, r) =>
                    sum + ((r['balance_due'] as num?)?.toDouble() ?? 0.0));
            await _showSimpleNotification(
              id: 106,
              title:
                  '📒 ${overdueRows.length} Overdue Khata Account(s) (>$daysThreshold d)',
              body:
                  '₹${totalDue.toStringAsFixed(0)} overdue udhaar pending collection. Tap to open Khata Book.',
              color: const Color(0xFFB45309),
              payload: 'khata_overdue',
            );
            await prefs.setString('${_prefLastNotifiedKey}_khata_overdue', slot);
            await _syncDedupeSlot('notif_khata_overdue', slot);
          }
        }
      }

      // 7. CREDIT LIMIT EXCEEDED MORNING CHECK
      if (force || (now.hour >= 8 && now.hour <= 11)) {
        if (await isCreditLimitAlertEnabled()) {
          final slot = '$dayPrefix-credit-limit-summary';
          if (force ||
              !(await _isSlotAlreadyNotified(
                prefs,
                '${_prefLastNotifiedKey}_credit_summary',
                'notif_credit_summary',
                slot,
              ))) {
            final khataList =
                await DatabaseHelper.instance.getCustomerKhataList();
            final overLimit = khataList
                .where((r) => r['is_over_limit'] == true)
                .toList();
            if (overLimit.isNotEmpty) {
              await _showSimpleNotification(
                id: 107,
                title:
                    '🚨 ${overLimit.length} Customer(s) Over Credit Limit',
                body:
                    'Review Khata credit limits before billing new credit orders.',
                color: const Color(0xFFDC2626),
                payload: 'khata',
              );
              await prefs.setString(
                  '${_prefLastNotifiedKey}_credit_summary', slot);
              await _syncDedupeSlot('notif_credit_summary', slot);
            }
          }
        }
      }

      // 8. DRIVER PAYOUT / SETTLEMENT REMINDER
      if (await isDriverPayoutEnabled()) {
        final payoutDay = await getDriverPayoutDay();
        final matchesDay = payoutDay == 0 || payoutDay == now.weekday;
        if (matchesDay) {
          final target = await getDriverPayoutTime();
          final slot = '$dayPrefix-driver-payout';
          if (force ||
              (_isTimeNearNow(now, target) &&
                  !(await _isSlotAlreadyNotified(
                    prefs,
                    '${_prefLastNotifiedKey}_driver_payout',
                    'notif_driver_payout',
                    slot,
                  )))) {
            final partners =
                await DeliveryRepository().getPartnersWithSummary();
            final payable =
                partners.where((p) => p.payableBalance > 0.01).toList();
            if (payable.isNotEmpty) {
              final totalToPay = payable.fold<double>(
                  0.0, (sum, p) => sum + p.payableBalance);
              await _showSimpleNotification(
                id: 108,
                title:
                    '🚚 Driver Khata: ₹${totalToPay.toStringAsFixed(0)} To Pay',
                body:
                    '${payable.length} driver(s) have pending delivery settlements. Tap to view Driver Khata.',
                color: const Color(0xFFEA580C),
                payload: 'driver_payout',
              );
              await prefs.setString(
                  '${_prefLastNotifiedKey}_driver_payout', slot);
              await _syncDedupeSlot('notif_driver_payout', slot);
            }
          }
        }
      }

      // 9. UNPRICED ITEMS REMINDER
      if (await isUnpricedItemsEnabled()) {
        final target = await getUnpricedItemsTime();
        final slot = '$dayPrefix-unpriced-items';
        if (force ||
            (_isTimeNearNow(now, target) &&
                !(await _isSlotAlreadyNotified(
                  prefs,
                  '${_prefLastNotifiedKey}_unpriced',
                  'notif_unpriced',
                  slot,
                )))) {
          final db = await DatabaseHelper.instance.database;
          final rows = await db.rawQuery('''
            SELECT COUNT(DISTINCT o.id) AS ord_cnt, COUNT(oi.id) AS item_cnt
            FROM order_items oi
            JOIN orders o ON oi.order_id = o.id
            WHERE o.deleted_at IS NULL
              AND UPPER(o.status) NOT IN ('COMPLETED', 'CLOSED')
              AND COALESCE(oi.unit_price, 0) <= 0
          ''');
          final ordCnt = (rows.first['ord_cnt'] as num?)?.toInt() ?? 0;
          final itemCnt = (rows.first['item_cnt'] as num?)?.toInt() ?? 0;
          if (ordCnt > 0 && itemCnt > 0) {
            await _showSimpleNotification(
              id: 109,
              title: '💰 $itemCnt Unpriced Item(s) in $ordCnt Open Order(s)',
              body:
                  'Add rates for unpriced items before closing customer bills.',
              color: const Color(0xFF0F766E),
              payload: 'unpriced_items',
            );
            await prefs.setString('${_prefLastNotifiedKey}_unpriced', slot);
            await _syncDedupeSlot('notif_unpriced', slot);
          }
        }
      }

      // 10. BACKUP REMINDER
      if (await isBackupReminderEnabled()) {
        final target = await getBackupReminderTime();
        final slot = '$dayPrefix-backup-reminder';
        if (force ||
            (_isTimeNearNow(now, target) &&
                !(await _isSlotAlreadyNotified(
                  prefs,
                  '${_prefLastNotifiedKey}_backup',
                  'notif_backup',
                  slot,
                )))) {
          final backupDays = await getBackupReminderDays();
          final rawLast = prefs.getString(_prefLastBackupAtKey) ??
              prefs.getString(_prefBackupBaselineAtKey);
          final lastDt = rawLast != null ? DateTime.tryParse(rawLast) : null;
          final isDue = lastDt == null ||
              now.difference(lastDt).inDays >= backupDays;
          if (isDue) {
            await _showSimpleNotification(
              id: 110,
              title: '💾 Shop Database Backup Due',
              body:
                  'It has been ${lastDt == null ? backupDays : now.difference(lastDt).inDays}+ day(s) since your last backup. Tap to export a backup.',
              color: const Color(0xFF4F46E5),
              payload: 'backup',
            );
            await prefs.setString('${_prefLastNotifiedKey}_backup', slot);
            await _syncDedupeSlot('notif_backup', slot);
          }
        }
      }

      // 11. CUSTOM OWNER REMINDERS
      final customReminders = await getCustomReminders();
      for (final rem in customReminders) {
        if (!rem.enabled) continue;
        final matchesDay =
            rem.weekdays.isEmpty || rem.weekdays.contains(now.weekday);
        if (!matchesDay) continue;
        final target = TimeOfDay(hour: rem.hour, minute: rem.minute);
        final slot = '$dayPrefix-custom-${rem.id}';
        if (force ||
            (_isTimeNearNow(now, target) &&
                !(await _isSlotAlreadyNotified(
                  prefs,
                  '${_prefLastNotifiedKey}_custom_${rem.id}',
                  'notif_custom_${rem.id}',
                  slot,
                )))) {
          await _showSimpleNotification(
            id: 2000 + (rem.id % 10000),
            title: '🔔 ${rem.title}',
            body: rem.note.trim().isNotEmpty
                ? rem.note
                : 'Scheduled shop reminder.',
            color: const Color(0xFF0F766E),
            payload: 'custom_reminder:${rem.id}',
          );
          await prefs.setString(
              '${_prefLastNotifiedKey}_custom_${rem.id}', slot);
          await _syncDedupeSlot('notif_custom_${rem.id}', slot);
        }
      }
    } catch (e) {
      debugPrint('[AppNotificationService] Error checking notifications: $e');
    }
  }

  bool _isTimeNearNow(DateTime now, TimeOfDay target) {
    final nowTotal = now.hour * 60 + now.minute;
    final targetTotal = target.hour * 60 + target.minute;
    return (nowTotal - targetTotal).abs() <= 15 && nowTotal >= targetTotal - 1;
  }

  Future<void> _showSimpleNotification({
    required int id,
    required String title,
    required String body,
    required Color color,
    required String payload,
  }) async {
    final androidDetails = AndroidNotificationDetails(
      _channelId,
      _channelName,
      channelDescription: _channelDesc,
      importance: Importance.max,
      priority: Priority.high,
      color: color,
      playSound: true,
      enableVibration: true,
      visibility: NotificationVisibility.public,
      styleInformation: const BigTextStyleInformation(''),
    );
    await _notificationsPlugin.show(
      id,
      title,
      body,
      NotificationDetails(android: androidDetails),
      payload: payload,
    );
  }

  Future<void> _showDailyReportNotification({
    required double totalSales,
    required int completedCount,
    required double totalCollected,
    required int pendingCount,
  }) async {
    const androidDetails = AndroidNotificationDetails(
      _channelId,
      _channelName,
      channelDescription: _channelDesc,
      importance: Importance.max,
      priority: Priority.high,
      color: Color(0xFF0F766E),
      styleInformation: BigTextStyleInformation(''),
    );
    final title = '📊 Daily Shop Report: ₹${totalSales.toStringAsFixed(0)} Sales';
    final body =
        'Completed $completedCount orders today. Collected: ₹${totalCollected.toStringAsFixed(0)}. Open pending orders: $pendingCount. Tap for details.';

    await _notificationsPlugin.show(
      105,
      title,
      body,
      const NotificationDetails(android: androidDetails),
      payload: 'daily_report',
    );
  }

  Future<void> _showOverdueNotification(
      int oldOrdersCount, int totalPending) async {
    const androidDetails = AndroidNotificationDetails(
      _channelId,
      _channelName,
      channelDescription: _channelDesc,
      importance: Importance.max,
      priority: Priority.high,
      color: Color(0xFFDC2626),
      styleInformation: BigTextStyleInformation(''),
    );
    const details = NotificationDetails(android: androidDetails);

    await _notificationsPlugin.show(
      103,
      '⚠️ URGENT: $oldOrdersCount Order(s) >3 Days Old!',
      '$totalPending total orders pending. $oldOrdersCount order(s) taken over 3 days ago are still not closed! Tap to review.',
      details,
      payload: 'pending_orders',
    );
  }

  Future<void> _showStalePriceNotification(int count, int days) async {
    const androidDetails = AndroidNotificationDetails(
      _channelId,
      _channelName,
      channelDescription: _channelDesc,
      importance: Importance.max,
      priority: Priority.high,
      color: Color(0xFFD97706),
      styleInformation: BigTextStyleInformation(''),
    );
    const details = NotificationDetails(android: androidDetails);

    await _notificationsPlugin.show(
      104,
      '🏷️ Market Price Check: $count Product(s) Outdated',
      '$count item rate(s) have not been updated for >$days days. Market rates may have changed. Tap to review.',
      details,
      payload: 'stale_prices',
    );
  }

  void dispose() {
    _periodicTimer?.cancel();
  }
}
