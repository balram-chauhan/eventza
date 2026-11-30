import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter/painting.dart' show Color;
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:flutter_timezone/flutter_timezone.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:timezone/data/latest_all.dart' as tzdata;
import 'package:timezone/timezone.dart' as tz;

import '../models/invite_event.dart';
import 'digest_builder.dart';
import 'settings_store.dart';

class ScheduledReminder {
  const ScheduledReminder(this.at, this.title, this.body);
  final DateTime at;
  final String title;
  final String body;
}

/// What the phone currently allows, shown in Settings to find why reminders
/// might not arrive.
class ReminderDiagnostics {
  const ReminderDiagnostics({
    required this.notificationsEnabled,
    required this.exactAlarmsAllowed,
    required this.pendingCount,
    required this.lastError,
    required this.timeZone,
  });
  final bool? notificationsEnabled; // null = not applicable on this platform
  final bool? exactAlarmsAllowed;
  final int pendingCount;
  final String? lastError;
  final String timeZone;
}

/// Payload: `today|2026-11-25` or `tomorrow|2026-11-25` (the event date).
class NotificationService {
  final _plugin = FlutterLocalNotificationsPlugin();
  final _taps = StreamController<String>.broadcast();

  /// Emits the payload of every notification the user taps.
  Stream<String> get taps => _taps.stream;

  static const _maxScheduled = 40; // iOS caps pending notifications at 64.
  static const _testId = 9999;
  static const _testNowId = 9998;

  static const _androidDetails = AndroidNotificationDetails(
    'eventza_digest',
    'Invite digests',
    channelDescription: 'Daily digest of your wedding invites',
    importance: Importance.high,
    priority: Priority.high,
    icon: 'ic_stat_eventza',
    color: Color(0xFFF5A623),
  );

  /// Name of the time zone reminders are scheduled in (shown in Settings).
  String timeZoneName = 'unknown';

  Future<void> init() async {
    tzdata.initializeTimeZones();
    await _resolveTimeZone();

    await _plugin.initialize(
      settings: const InitializationSettings(
        android: AndroidInitializationSettings('ic_stat_eventza'),
        iOS: DarwinInitializationSettings(),
      ),
      onDidReceiveNotificationResponse: (r) {
        if (r.payload != null && r.payload!.isNotEmpty) _taps.add(r.payload!);
      },
    );
  }

  /// Finds the device's time zone. If the platform lookup fails, pick a zone
  /// with the same UTC offset instead of silently falling back to UTC.
  Future<void> _resolveTimeZone() async {
    try {
      final info = await FlutterTimezone.getLocalTimezone();
      tz.setLocalLocation(tz.getLocation(info.identifier));
      timeZoneName = info.identifier;
      return;
    } catch (e) {
      debugPrint('Time zone lookup failed: $e');
    }
    final offset = DateTime.now().timeZoneOffset;
    final match = tz.timeZoneDatabase.locations.values.where(
      (l) => l.currentTimeZone.offset == offset,
    );
    if (match.isNotEmpty) {
      final pick = match.firstWhere(
        (l) => l.name == 'Asia/Kolkata',
        orElse: () => match.first,
      );
      tz.setLocalLocation(pick);
      timeZoneName = '${pick.name} (matched by offset)';
    } else {
      timeZoneName = 'UTC (could not detect)';
    }
  }

  /// Payload of the notification that cold-started the app, if any.
  Future<String?> launchPayload() async {
    final d = await _plugin.getNotificationAppLaunchDetails();
    if (d?.didNotificationLaunchApp ?? false) {
      return d!.notificationResponse?.payload;
    }
    return null;
  }

  AndroidFlutterLocalNotificationsPlugin? get _android => _plugin
      .resolvePlatformSpecificImplementation<
        AndroidFlutterLocalNotificationsPlugin
      >();
  IOSFlutterLocalNotificationsPlugin? get _ios => _plugin
      .resolvePlatformSpecificImplementation<
        IOSFlutterLocalNotificationsPlugin
      >();

  Future<bool> requestPermissions() async {
    final a = await _android?.requestNotificationsPermission();
    final i = await _ios?.requestPermissions(
      alert: true,
      badge: true,
      sound: true,
    );
    // Exact alarms make reminders fire on time while the phone is idle.
    final android = _android;
    if (android != null) {
      try {
        if (await android.canScheduleExactNotifications() == false) {
          await android.requestExactAlarmsPermission();
        }
      } catch (e) {
        debugPrint('Exact alarm permission check failed: $e');
      }
    }
    return (a ?? true) && (i ?? true);
  }

  // ---- scheduling -------------------------------------------------------

  Future<void> _queue = Future.value();

  /// Rebuilds the reminders for [events]. Runs one at a time, never throws
  /// (problems are recorded for Settings), and leaves test reminders alone.
  Future<void> reschedule(List<InviteEvent> events, AppSettings s) {
    final run = _queue.then((_) => _reschedule(events, s));
    _queue = run.catchError((_) {});
    return run;
  }

  Future<void> _reschedule(List<InviteEvent> events, AppSettings s) async {
    if (kIsWeb) return;
    final prefs = await SharedPreferences.getInstance();
    final record = <Map<String, Object>>[];
    final errors = <String>[];
    try {
      // Cancel our own reminders only (not the test ones).
      for (final p in await _plugin.pendingNotificationRequests()) {
        if (p.id != _testId && p.id != _testNowId) {
          await _plugin.cancel(id: p.id);
        }
      }

      final byDate = <DateTime, List<InviteEvent>>{};
      for (final e in events) {
        byDate.putIfAbsent(e.date, () => []).add(e);
      }
      final dates = byDate.keys.toList()..sort();
      final now = DateTime.now();
      var id = 1;

      Future<void> schedule(
        DateTime at,
        List<InviteEvent> list,
        bool tomorrow,
        DateTime eventDate,
      ) async {
        if (!at.isAfter(now) || record.length >= _maxScheduled) return;
        final sorted = [...list]
          ..sort((a, b) => a.startsAt.compareTo(b.startsAt));
        final ymd = eventDate.toIso8601String().substring(0, 10);
        final title = DigestBuilder.notificationTitle(
          sorted.length,
          tomorrow: tomorrow,
        );
        final body = sorted.map((e) => e.name).join(' · ');
        try {
          await _scheduleOne(
            id: id++,
            at: at,
            title: title,
            body: body,
            payload: '${tomorrow ? 'tomorrow' : 'today'}|$ymd',
          );
          record.add({
            'at': at.millisecondsSinceEpoch,
            'title': title,
            'body': body,
          });
        } catch (e) {
          errors.add('$ymd: $e');
        }
      }

      for (final date in dates) {
        final all = byDate[date]!;
        final morning = all.where((e) => e.reminderLead.morning).toList();
        final evening = all.where((e) => e.reminderLead.evening).toList();
        if (morning.isNotEmpty) {
          await schedule(
            DateTime(
              date.year,
              date.month,
              date.day,
              s.morningHour,
              s.morningMinute,
            ),
            morning,
            false,
            date,
          );
        }
        if (evening.isNotEmpty) {
          final eve = date.subtract(const Duration(days: 1));
          await schedule(
            DateTime(
              eve.year,
              eve.month,
              eve.day,
              s.eveningHour,
              s.eveningMinute,
            ),
            evening,
            true,
            date,
          );
        }
      }
    } catch (e) {
      errors.add('$e');
    }
    await prefs.setString('scheduled_reminders', jsonEncode(record));
    if (errors.isEmpty) {
      await prefs.remove('schedule_error');
    } else {
      debugPrint('Reminder scheduling problems: $errors');
      await prefs.setString('schedule_error', errors.first);
    }
  }

  /// The reminders that are currently scheduled and still in the future.
  Future<List<ScheduledReminder>> upcoming() async {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString('scheduled_reminders');
    if (raw == null) return const [];
    final nowMs = DateTime.now().millisecondsSinceEpoch;
    return [
      for (final m in (jsonDecode(raw) as List).cast<Map>())
        if ((m['at'] as int) > nowMs)
          ScheduledReminder(
            DateTime.fromMillisecondsSinceEpoch(m['at'] as int),
            m['title'] as String,
            m['body'] as String,
          ),
    ]..sort((a, b) => a.at.compareTo(b.at));
  }

  Future<ReminderDiagnostics> diagnostics() async {
    final prefs = await SharedPreferences.getInstance();
    bool? enabled;
    bool? exact;
    var pending = 0;
    try {
      enabled = await _android?.areNotificationsEnabled();
      exact = await _android?.canScheduleExactNotifications();
      pending = (await _plugin.pendingNotificationRequests())
          .where((p) => p.id != _testId && p.id != _testNowId)
          .length;
    } catch (e) {
      debugPrint('Diagnostics failed: $e');
    }
    return ReminderDiagnostics(
      notificationsEnabled: enabled,
      exactAlarmsAllowed: exact,
      pendingCount: pending,
      lastError: prefs.getString('schedule_error'),
      timeZone: timeZoneName,
    );
  }

  // ---- tests ------------------------------------------------------------

  /// Shows a notification immediately. If this works but the 1-minute test
  /// does not, the phone is blocking scheduled alarms (battery/permissions).
  Future<void> showTestNow() => _plugin.show(
    id: _testNowId,
    title: 'Eventza test notification',
    body: 'Notifications are working. Tap to see a sample message.',
    notificationDetails: const NotificationDetails(
      android: _androidDetails,
      iOS: DarwinNotificationDetails(),
    ),
    payload: 'test',
  );

  /// A reminder in ~1 minute. Errors are thrown so Settings can show them.
  Future<void> scheduleTest() => _scheduleOne(
    id: _testId,
    at: DateTime.now().add(const Duration(minutes: 1)),
    title: 'Eventza test reminder',
    body: 'Reminders are working. Tap to see a sample message.',
    payload: 'test',
  );

  Future<void> _scheduleOne({
    required int id,
    required DateTime at,
    required String title,
    required String body,
    required String payload,
  }) async {
    final android = _android;
    final ios = _ios;
    if (android != null) {
      // Android only needs the absolute moment, so hand it over in UTC. This
      // cannot be thrown off by a wrong or unknown local time zone name.
      final when = tz.TZDateTime.from(at, tz.UTC);
      Future<void> go(AndroidScheduleMode mode) => android.zonedSchedule(
        id: id,
        title: title,
        body: body,
        scheduledDate: when,
        payload: payload,
        notificationDetails: _androidDetails,
        scheduleMode: mode,
      );
      try {
        // Exact: Android may delay inexact alarms by hours while idle.
        await go(AndroidScheduleMode.exactAllowWhileIdle);
      } catch (e) {
        debugPrint('Exact alarm unavailable, using inexact: $e');
        await go(AndroidScheduleMode.inexactAllowWhileIdle);
      }
    } else if (ios != null) {
      await ios.zonedSchedule(
        id: id,
        title: title,
        body: body,
        scheduledDate: tz.TZDateTime.from(at, tz.local),
        payload: payload,
        notificationDetails: const DarwinNotificationDetails(),
      );
    }
  }
}
