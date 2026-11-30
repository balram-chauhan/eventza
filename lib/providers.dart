import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'data/event_db.dart';
import 'models/invite_event.dart';
import 'services/notification_service.dart';
import 'services/settings_store.dart';

final dbProvider = Provider((_) => EventDb());
final settingsStoreProvider = Provider((_) => SettingsStore());
final notificationProvider = Provider((_) => NotificationService());

final settingsProvider = AsyncNotifierProvider<SettingsNotifier, AppSettings>(
  SettingsNotifier.new,
);

class SettingsNotifier extends AsyncNotifier<AppSettings> {
  @override
  Future<AppSettings> build() => ref.read(settingsStoreProvider).load();

  Future<void> apply(AppSettings s) async {
    await ref.read(settingsStoreProvider).save(s);
    state = AsyncData(s);
    // New reminder times apply to saved events; a scheduling problem must
    // not make saving the settings fail.
    await ref.read(eventsProvider.notifier).reschedule();
  }
}

final eventsProvider = AsyncNotifierProvider<EventsNotifier, List<InviteEvent>>(
  EventsNotifier.new,
);

class EventsNotifier extends AsyncNotifier<List<InviteEvent>> {
  @override
  Future<List<InviteEvent>> build() => ref.read(dbProvider).all();

  Future<void> save(Iterable<InviteEvent> events) async {
    final db = ref.read(dbProvider);
    for (final e in events) {
      await db.upsert(e);
    }
    state = AsyncData(await db.all());
    await _safeReschedule();
  }

  Future<void> remove(String id) async {
    final db = ref.read(dbProvider);
    await db.delete(id);
    state = AsyncData(await db.all());
    await _safeReschedule();
  }

  /// Reminders are secondary: if scheduling fails (permissions, OEM limits)
  /// the event is still saved and the screen can move on.
  Future<void> _safeReschedule() async {
    try {
      await reschedule().timeout(const Duration(seconds: 10));
    } catch (e) {
      debugPrint('Could not schedule reminders: $e');
    }
  }

  Future<void> reschedule() async {
    try {
      final events = state.value ?? await future;
      final settings = await ref.read(settingsProvider.future);
      await ref
          .read(notificationProvider)
          .reschedule(events, settings)
          .timeout(const Duration(seconds: 20));
    } catch (e) {
      debugPrint('Could not schedule reminders: $e');
    }
  }
}
