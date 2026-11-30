import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import 'providers.dart';
import 'models/invite_event.dart';
import 'screens/home_screen.dart';
import 'screens/message_preview_screen.dart';
import 'services/digest_builder.dart';
import 'theme.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  runApp(const ProviderScope(child: EventzaApp()));
}

class EventzaApp extends ConsumerStatefulWidget {
  const EventzaApp({super.key});

  @override
  ConsumerState<EventzaApp> createState() => _EventzaAppState();
}

final navigatorKey = GlobalKey<NavigatorState>();

class _EventzaAppState extends ConsumerState<EventzaApp>
    with WidgetsBindingObserver {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _bootstrap();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  /// Re-create reminders every time the app comes to the foreground, so they
  /// are never stale after a reboot, time change or app update.
  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      ref.read(eventsProvider.notifier).reschedule().catchError((_) {});
    }
  }

  Future<void> _bootstrap() async {
    final notifications = ref.read(notificationProvider);
    // Each step is isolated: a failure in one (e.g. a permission prompt) must
    // never stop the others from running.
    try {
      await notifications.init();
      notifications.taps.listen(_openDigest);
    } catch (e) {
      debugPrint('Notification setup failed: $e');
    }
    try {
      await notifications.requestPermissions();
    } catch (e) {
      debugPrint('Notification permission request failed: $e');
    }
    await ref.read(eventsProvider.notifier).reschedule();
    try {
      final launch = await notifications.launchPayload();
      if (launch != null) _openDigest(launch);
    } catch (e) {
      debugPrint('Launch payload failed: $e');
    }
  }

  /// A digest notification was tapped: show the message with a Share button.
  Future<void> _openDigest(String payload) async {
    final parts = payload.split('|');
    final template = (await ref.read(settingsProvider.future)).template;

    // Payload 'test' comes from Settings → "Send a test reminder".
    if (parts[0] == 'test') {
      final sample = InviteEvent(
        id: 'test',
        name: 'Sharma Sangeet',
        date: DateTime.now(),
        hour: 18,
        minute: 0,
        venue: 'Taj Hall',
      );
      _push('Test message', [
        sample,
      ], (short) => DigestBuilder.digest([sample], template, short: short));
      return;
    }

    if (parts.length != 2) return;
    final date = DateTime.tryParse(parts[1]);
    if (date == null) return;
    final tomorrow = parts[0] == 'tomorrow';
    final events = (await ref.read(eventsProvider.future))
        .where(
          (e) =>
              e.date == DateTime(date.year, date.month, date.day) &&
              (tomorrow ? e.reminderLead.evening : e.reminderLead.morning),
        )
        .toList();
    if (events.isEmpty) return;
    _push(
      tomorrow ? 'Tomorrow\'s invites' : 'Today\'s invites',
      events,
      (short) => DigestBuilder.digest(
        events,
        template,
        prefix: tomorrow ? 'Tomorrow' : 'Today',
        short: short,
      ),
    );
  }

  void _push(
    String title,
    List<InviteEvent> events,
    String Function(Map<String, String>) build,
  ) {
    navigatorKey.currentState?.push(
      MaterialPageRoute(
        builder: (_) =>
            MessagePreviewScreen(title: title, events: events, build: build),
      ),
    );
  }

  @override
  Widget build(BuildContext context) => MaterialApp(
    title: 'Eventza',
    navigatorKey: navigatorKey,
    debugShowCheckedModeBanner: false,
    theme: buildTheme(),
    home: const HomeScreen(),
  );
}
