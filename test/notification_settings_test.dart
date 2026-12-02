import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:shop/services/app_notification_service.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('Notification Settings & Preferences Tests', () {
    setUp(() {
      SharedPreferences.setMockInitialValues({});
    });

    test('Default notification settings are initialized properly', () async {
      final notif = AppNotificationService.instance;

      expect(await notif.isEnabled(), isTrue);
      expect(await notif.isPendingOrdersEnabled(), isTrue);
      expect(await notif.getPendingOrdersMode(), 'scheduled');

      final pendingTimes = await notif.getPendingOrdersTimes();
      expect(pendingTimes.length, 3);
      expect(pendingTimes[0].hour, 10);
      expect(pendingTimes[1].hour, 14);
      expect(pendingTimes[2].hour, 19);

      expect(await notif.isProcurementEnabled(), isTrue);
      final procureTimes = await notif.getProcurementTimes();
      expect(procureTimes.length, 2);
      expect(procureTimes[0].hour, 9);
      expect(procureTimes[0].minute, 30);
      expect(procureTimes[1].hour, 17);
      expect(procureTimes[1].minute, 30);

      expect(await notif.isDailyReportEnabled(), isTrue);
      final dailyTime = await notif.getDailyReportTime();
      expect(dailyTime.hour, 21);
      expect(dailyTime.minute, 0);

      expect(await notif.isPriceCautionEnabled(), isTrue);
      expect(await notif.getPriceCautionDays(), 30);
    });

    test('Custom times and modes can be configured and persisted', () async {
      final notif = AppNotificationService.instance;

      // Configure pending orders mode to every 2 hours ('two_hours')
      await notif.setPendingOrdersMode('two_hours');
      expect(await notif.getPendingOrdersMode(), 'two_hours');
      expect(await notif.getScheduleMode(), NotificationScheduleMode.every2Hours);

      // Configure pending orders mode to hourly
      await notif.setPendingOrdersMode('hourly');
      expect(await notif.getPendingOrdersMode(), 'hourly');

      // Export & apply cloud settings preserve schedule cleanly
      final exported = await notif.exportNotificationSettingsMap();
      expect(exported['pending_mode'], 'hourly');
      await notif.applyCloudNotificationSettings({
        'enabled': true,
        'pending_enabled': true,
        'pending_mode': 'two_hours',
        'pending_times': ['09:00', '15:00'],
        'procure_enabled': true,
        'procure_times': ['11:15'],
        'daily_report_enabled': true,
        'daily_report_time': '20:30',
        'price_caution_enabled': true,
        'price_caution_days': 45,
      });
      expect(await notif.getPendingOrdersMode(), 'two_hours');
      expect(await notif.getScheduleMode(), NotificationScheduleMode.every2Hours);
      expect(await notif.getPriceCautionDays(), 45);
      await notif.setPendingOrdersMode('hourly');

      // Configure custom pending times
      final customPendingTimes = [
        const TimeOfDay(hour: 8, minute: 15),
        const TimeOfDay(hour: 13, minute: 45),
        const TimeOfDay(hour: 18, minute: 0),
        const TimeOfDay(hour: 21, minute: 30),
      ];
      await notif.setPendingOrdersTimes(customPendingTimes);
      final savedPendingTimes = await notif.getPendingOrdersTimes();
      expect(savedPendingTimes.length, 4);
      expect(savedPendingTimes[0].hour, 8);
      expect(savedPendingTimes[0].minute, 15);
      expect(savedPendingTimes[3].hour, 21);
      expect(savedPendingTimes[3].minute, 30);

      // Configure custom procurement times
      final customProcureTimes = [
        const TimeOfDay(hour: 7, minute: 0),
        const TimeOfDay(hour: 12, minute: 0),
        const TimeOfDay(hour: 17, minute: 0),
      ];
      await notif.setProcurementTimes(customProcureTimes);
      final savedProcureTimes = await notif.getProcurementTimes();
      expect(savedProcureTimes.length, 3);
      expect(savedProcureTimes[0].hour, 7);
      expect(savedProcureTimes[1].hour, 12);
      expect(savedProcureTimes[2].hour, 17);

      // Configure daily report time
      await notif.setDailyReportTime(const TimeOfDay(hour: 20, minute: 45));
      final savedDailyTime = await notif.getDailyReportTime();
      expect(savedDailyTime.hour, 20);
      expect(savedDailyTime.minute, 45);

      // Configure price caution days
      await notif.setPriceCautionDays(45);
      expect(await notif.getPriceCautionDays(), 45);

      await notif.setPriceCautionEnabled(false);
      expect(await notif.isPriceCautionEnabled(), isFalse);
    });

    test('New custom notifications (Khata, Credit Limit, Driver, Unpriced, Backup, Custom Reminders) persist and sync', () async {
      final notif = AppNotificationService.instance;

      expect(await notif.isKhataOverdueEnabled(), isTrue);
      expect(await notif.getKhataOverdueDays(), 30);
      expect(await notif.isCreditLimitAlertEnabled(), isTrue);
      expect(await notif.isDriverPayoutEnabled(), isTrue);
      expect(await notif.getDriverPayoutDay(), 0);
      expect(await notif.isUnpricedItemsEnabled(), isTrue);
      expect(await notif.isOrderPaymentPushEnabled(), isTrue);
      expect(await notif.isBackupReminderEnabled(), isTrue);
      expect(await notif.getBackupReminderDays(), 7);
      expect(await notif.getCustomReminders(), isEmpty);

      await notif.setKhataOverdueDays(45);
      await notif.setKhataOverdueTime(const TimeOfDay(hour: 10, minute: 30));
      await notif.setCreditLimitAlertEnabled(false);
      await notif.setDriverPayoutDay(6);
      await notif.setDriverPayoutTime(const TimeOfDay(hour: 19, minute: 45));
      await notif.setUnpricedItemsTime(const TimeOfDay(hour: 18, minute: 15));
      await notif.setOrderPaymentPushEnabled(false);
      await notif.setBackupReminderDays(3);
      await notif.setCustomReminders([
        const CustomReminderItem(
          id: 101,
          title: 'Order Cement',
          note: 'Call distributor',
          hour: 9,
          minute: 15,
          weekdays: [1, 4],
          enabled: true,
        ),
      ]);

      final exported = await notif.exportNotificationSettingsMap();
      expect(exported['khata_overdue_days'], 45);
      expect(exported['khata_overdue_time'], '10:30');
      expect(exported['credit_limit_alert_enabled'], isFalse);
      expect(exported['driver_payout_day'], 6);
      expect(exported['driver_payout_time'], '19:45');
      expect(exported['unpriced_items_time'], '18:15');
      expect(exported['order_payment_push_enabled'], isFalse);
      expect(exported['backup_reminder_days'], 3);
      expect((exported['custom_reminders'] as List).length, 1);

      SharedPreferences.setMockInitialValues({});
      await notif.applyCloudNotificationSettings(exported);

      expect(await notif.getKhataOverdueDays(), 45);
      expect((await notif.getKhataOverdueTime()).minute, 30);
      expect(await notif.isCreditLimitAlertEnabled(), isFalse);
      expect(await notif.getDriverPayoutDay(), 6);
      expect((await notif.getUnpricedItemsTime()).hour, 18);
      expect(await notif.isOrderPaymentPushEnabled(), isFalse);
      expect(await notif.getBackupReminderDays(), 3);
      final reminders = await notif.getCustomReminders();
      expect(reminders.length, 1);
      expect(reminders.first.title, 'Order Cement');
      expect(reminders.first.weekdays, [1, 4]);
    });
  });
}
