import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/painting.dart' show Color;
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:flutter_timezone/flutter_timezone.dart';
import 'package:timezone/data/latest_all.dart' as tzdata;
import 'package:timezone/timezone.dart' as tz;

import '../models/invite_event.dart';
import 'digest_builder.dart';
import 'settings_store.dart';

/// Payload: `today|2026-11-25` or `tomorrow|2026-11-25` (the event date).
class NotificationService {
  final _plugin = FlutterLocalNotificationsPlugin();
  final _taps = StreamController<String>.broadcast();

  /// Emits the payload of every notification the user taps.
  Stream<String> get taps => _taps.stream;

  static const _maxScheduled = 40; // iOS caps pending notifications at 64.

  Future<void> init() async {
    tzdata.initializeTimeZones();
    try {
      final info = await FlutterTimezone.getLocalTimezone();
      tz.setLocalLocation(tz.getLocation(info.identifier));
    } catch (_) {
      // Falls back to UTC if the zone can't be resolved.
    }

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

    final byDate = <DateTime, List<InviteEvent>>{};
    for (final e in events) {
      byDate.putIfAbsent(e.date, () => []).add(e);
    }
    final dates = byDate.keys.toList()..sort();
    final now = tz.TZDateTime.now(tz.local);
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
      await _scheduleOne(
        id: id++,
        at: at,
        title: DigestBuilder.notificationTitle(
          sorted.length,
          tomorrow: tomorrow,
        ),
        body: sorted.map((e) => e.name).join(' · '),
        payload: '${tomorrow ? 'tomorrow' : 'today'}|$ymd',
      );
      scheduled++;
    }

    for (final date in dates) {
      final all = byDate[date]!;
      final morning = all.where((e) => e.reminderLead.morning).toList();
      final evening = all.where((e) => e.reminderLead.evening).toList();
      if (morning.isNotEmpty) {
        await schedule(
          tz.TZDateTime(
            tz.local,
            date.year,
            date.month,
            date.day,
            s.morningHour,
          ),
          morning,
          false,
          date,
        );
      }
      if (evening.isNotEmpty) {
        final eve = date.subtract(const Duration(days: 1));
        await schedule(
          tz.TZDateTime(tz.local, eve.year, eve.month, eve.day, s.eveningHour),
          evening,
          true,
          date,
        );
      }
    }
  }

  /// Debug aid: a reminder in ~1 minute that opens today's digest flow.
  Future<void> scheduleTest() => _scheduleOne(
    id: 9999,
    at: tz.TZDateTime.now(tz.local).add(const Duration(minutes: 1)),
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
      await android.zonedSchedule(
        id: id,
        title: title,
        body: body,
        scheduledDate: at,
        payload: payload,
        notificationDetails: const AndroidNotificationDetails(
          'eventza_digest',
          'Invite digests',
          channelDescription: 'Daily digest of your wedding invites',
          importance: Importance.high,
          priority: Priority.high,
          icon: 'ic_stat_eventza',
          color: Color(0xFFF5A623),
        ),
        // Inexact keeps us clear of the exact-alarm permission; a digest
        // landing a few minutes late is fine.
        scheduleMode: AndroidScheduleMode.inexactAllowWhileIdle,
      );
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
