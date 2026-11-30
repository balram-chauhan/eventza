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

/// Payload: `today|2026-11-25` or `tomorrow|2026-11-25` (the event date).
class NotificationService {
  final _plugin = FlutterLocalNotificationsPlugin();
  final _taps = StreamController<String>.broadcast();

  /// Name of the time zone reminders are scheduled in (shown in Settings).
  String timeZoneName = 'unknown';

  /// Finds the device's time zone. If the platform lookup fails, pick a zone
  /// with the same UTC offset instead of silently falling back to UTC, which
  /// would shift every reminder by hours.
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

  /// An absolute instant for [hour]:00 on [date] in the DEVICE's own clock, so
  /// the alarm fires at the right moment even if the zone name is off.
  tz.TZDateTime _at(DateTime date, int hour) => tz.TZDateTime.from(
    DateTime(date.year, date.month, date.day, hour),
    tz.local,
  );

  /// Emits the payload of every notification the user taps.
  Stream<String> get taps => _taps.stream;

  static const _maxScheduled = 40; // iOS caps pending notifications at 64.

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

  /// Payload of the notification that cold-started the app, if any.
  Future<String?> launchPayload() async {
    final d = await _plugin.getNotificationAppLaunchDetails();
    if (d?.didNotificationLaunchApp ?? false) {
      return d!.notificationResponse?.payload;
    }
    return null;
  }

  Future<bool> requestPermissions() async {
    final android = _plugin
        .resolvePlatformSpecificImplementation<
          AndroidFlutterLocalNotificationsPlugin
        >();
    final ios = _plugin
        .resolvePlatformSpecificImplementation<
          IOSFlutterLocalNotificationsPlugin
        >();
    final a = await android?.requestNotificationsPermission();
    final i = await ios?.requestPermissions(
      alert: true,
      badge: true,
      sound: true,
    );
    return (a ?? true) && (i ?? true);
  }

  /// Rebuilds every pending reminder from the stored events.
  Future<void> reschedule(List<InviteEvent> events, AppSettings s) async {
    if (kIsWeb) return;
    await _plugin.cancelAll();
    final record = <Map<String, Object>>[];

    final byDate = <DateTime, List<InviteEvent>>{};
    for (final e in events) {
      byDate.putIfAbsent(e.date, () => []).add(e);
    }
    final dates = byDate.keys.toList()..sort();
    final now = tz.TZDateTime.from(DateTime.now(), tz.local);
    var scheduled = 0;
    var id = 1;

    Future<void> schedule(
      tz.TZDateTime at,
      List<InviteEvent> list,
      bool tomorrow,
      DateTime eventDate,
    ) async {
      if (!at.isAfter(now) || scheduled >= _maxScheduled) return;
      final sorted = [...list]
        ..sort((a, b) => a.startsAt.compareTo(b.startsAt));
      final ymd = eventDate.toIso8601String().substring(0, 10);
      final title = DigestBuilder.notificationTitle(
        sorted.length,
        tomorrow: tomorrow,
      );
      final body = sorted.map((e) => e.name).join(' · ');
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
      scheduled++;
    }

    for (final date in dates) {
      final all = byDate[date]!;
      final morning = all.where((e) => e.reminderLead.morning).toList();
      final evening = all.where((e) => e.reminderLead.evening).toList();
      if (morning.isNotEmpty) {
        await schedule(_at(date, s.morningHour), morning, false, date);
      }
      if (evening.isNotEmpty) {
        final eve = date.subtract(const Duration(days: 1));
        await schedule(_at(eve, s.eveningHour), evening, true, date);
      }
    }
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString('scheduled_reminders', jsonEncode(record));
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

  /// Debug aid: a reminder in ~1 minute that opens today's digest flow.
  Future<void> scheduleTest() => _scheduleOne(
    id: 9999,
    at: tz.TZDateTime.from(
      DateTime.now().add(const Duration(minutes: 1)),
      tz.local,
    ),
    title: 'Eventza test reminder',
    body: 'Reminders are working. Tap to see a sample message.',
    payload: 'test',
  );

  Future<void> _scheduleOne({
    required int id,
    required tz.TZDateTime at,
    required String title,
    required String body,
    required String payload,
  }) async {
    final android = _plugin
        .resolvePlatformSpecificImplementation<
          AndroidFlutterLocalNotificationsPlugin
        >();
    final ios = _plugin
        .resolvePlatformSpecificImplementation<
          IOSFlutterLocalNotificationsPlugin
        >();
    if (android != null) {
      const details = AndroidNotificationDetails(
        'eventza_digest',
        'Invite digests',
        channelDescription: 'Daily digest of your wedding invites',
        importance: Importance.high,
        priority: Priority.high,
        icon: 'ic_stat_eventza',
        color: Color(0xFFF5A623),
      );
      Future<void> go(AndroidScheduleMode mode) => android.zonedSchedule(
        id: id,
        title: title,
        body: body,
        scheduledDate: at,
        payload: payload,
        notificationDetails: details,
        scheduleMode: mode,
      );
      try {
        // Exact: Android may delay inexact alarms by hours while the phone is
        // idle overnight, which made morning reminders arrive late or not at all.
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
        scheduledDate: at,
        payload: payload,
        notificationDetails: const DarwinNotificationDetails(),
      );
    }
  }
}

class ScheduledReminder {
  const ScheduledReminder(this.at, this.title, this.body);
  final DateTime at;
  final String title;
  final String body;
}
