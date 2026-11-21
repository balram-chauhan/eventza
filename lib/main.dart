import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import 'providers.dart';
import 'screens/home_screen.dart';
import 'services/digest_builder.dart';
import 'services/share_service.dart';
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

class _EventzaAppState extends ConsumerState<EventzaApp> {
  @override
  void initState() {
    super.initState();
    _bootstrap();
  }

  Future<void> _bootstrap() async {
    final notifications = ref.read(notificationProvider);
    await notifications.init();
    await notifications.requestPermissions();
    notifications.taps.listen(_openDigest);
    await ref.read(eventsProvider.notifier).reschedule();
    final launch = await notifications.launchPayload();
    if (launch != null) _openDigest(launch);
  }

  /// A digest notification was tapped: open WhatsApp with the message ready.
  Future<void> _openDigest(String payload) async {
    final parts = payload.split('|');
    if (parts.length != 2) return;
    final date = DateTime.tryParse(parts[1]);
    if (date == null) return;
    final events = (await ref.read(eventsProvider.future))
        .where((e) =>
            e.date == DateTime(date.year, date.month, date.day) &&
            (parts[0] == 'tomorrow'
                ? e.reminderLead.evening
                : e.reminderLead.morning))
        .toList();
    if (events.isEmpty) return;
    final template = (await ref.read(settingsProvider.future)).template;
    await ShareService.shareBuilt(
      events,
      (short) => DigestBuilder.digest(
        events,
        template,
        prefix: parts[0] == 'tomorrow' ? 'Tomorrow' : 'Today',
        short: short,
      ),
    );
  }

  @override
  Widget build(BuildContext context) => MaterialApp(
        title: 'Eventza',
        debugShowCheckedModeBanner: false,
        theme: buildTheme(),
        home: const HomeScreen(),
      );
}
