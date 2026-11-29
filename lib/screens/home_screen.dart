import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:image_picker/image_picker.dart';
import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path_provider/path_provider.dart';
import 'package:uuid/uuid.dart';

import '../models/invite_event.dart';
import '../providers.dart';
import '../services/digest_builder.dart';
import '../services/gemini_parser.dart';
import '../services/settings_store.dart';
import '../theme.dart';
import 'message_preview_screen.dart';
import 'review_screen.dart';
import 'settings_screen.dart';

DateTime _day(DateTime d) => DateTime(d.year, d.month, d.day);

class HomeScreen extends ConsumerStatefulWidget {
  const HomeScreen({super.key});

  @override
  ConsumerState<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends ConsumerState<HomeScreen> {
  bool _busy = false;

  Future<void> _scan() async {
    final choice = await showModalBottomSheet<String>(
      context: context,
      builder: (c) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ListTile(
              leading: const Icon(Icons.photo_camera),
              title: const Text('Take a photo'),
              onTap: () => Navigator.pop(c, 'camera'),
            ),
            ListTile(
              leading: const Icon(Icons.photo_library),
              title: const Text('Upload from gallery'),
              onTap: () => Navigator.pop(c, 'gallery'),
            ),
            ListTile(
              leading: const Icon(Icons.edit_calendar_outlined),
              title: const Text('Enter manually'),
              subtitle: const Text('Type the details yourself, no scan'),
              onTap: () => Navigator.pop(c, 'manual'),
            ),
          ],
        ),
      ),
    );
    if (choice == null || !mounted) return;

    if (choice == 'manual') {
      final settings = await ref.read(settingsProvider.future);
      if (!mounted) return;
      final today = _day(DateTime.now());
      await Navigator.push(
        context,
        MaterialPageRoute(
          builder: (_) => ReviewScreen(
            manual: true,
            events: [
              InviteEvent(
                id: const Uuid().v4(),
                name: '',
                date: today,
                venue: '',
                reminderLead: settings.cadence,
              ),
            ],
          ),
        ),
      );
      return;
    }
    final source =
        choice == 'camera' ? ImageSource.camera : ImageSource.gallery;

    final key = await ref.read(settingsStoreProvider).apiKey();
    if (!usesProxy && (key == null || key.isEmpty)) {
      if (!mounted) return;
      _snack('Add your Gemini API key in Settings first.');
      Navigator.push(
          context, MaterialPageRoute(builder: (_) => const SettingsScreen()));
      return;
    }

    final picked = await ImagePicker()
        .pickImage(source: source, maxWidth: 1600, imageQuality: 80);
    if (picked == null || !mounted) return;

    setState(() => _busy = true);
    try {
      final settings = await ref.read(settingsProvider.future);
      // Keep our own copy so the original scan survives cache clean-ups.
      final saved = await _persistImage(File(picked.path));
      final events = await GeminiParser(apiKey: key, model: settings.model)
          .parse(saved, lead: settings.cadence);
      if (!mounted) return;
      if (events.isEmpty) {
        _snack('No events found in that image.');
        return;
      }
      await Navigator.push(
        context,
        MaterialPageRoute(builder: (_) => ReviewScreen(events: events)),
      );
    } on ParseException catch (e) {
      _snack(e.message);
    } catch (e) {
      _snack('Something went wrong: $e');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<File> _persistImage(File f) async {
    final dir = Directory('${(await getApplicationDocumentsDirectory()).path}/invites')
      ..createSync(recursive: true);
    return f.copy('${dir.path}/${const Uuid().v4()}.jpg');
  }

  void _snack(String m) => ScaffoldMessenger.of(context)
      .showSnackBar(SnackBar(content: Text(m)));

  @override
  Widget build(BuildContext context) {
    final events = ref.watch(eventsProvider);
    final settings = ref.watch(settingsProvider).value ?? const AppSettings();
    return Scaffold(
      appBar: AppBar(
        title: const Text('Eventza',
            style: TextStyle(fontWeight: FontWeight.w800)),
        actions: [
          IconButton(
            icon: const Icon(Icons.settings_outlined),
            onPressed: () => Navigator.push(context,
                MaterialPageRoute(builder: (_) => const SettingsScreen())),
          ),
        ],
      ),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: _busy ? null : _scan,
        icon: const Icon(Icons.document_scanner_outlined),
        label: const Text('Add invite'),
      ),
      body: Stack(
        children: [
          events.when(
            loading: () => const Center(child: CircularProgressIndicator()),
            error: (e, _) => Center(child: Text('Could not load events: $e')),
            data: (list) => list.isEmpty
                ? const _Empty()
                : _EventList(events: list, template: settings.template),
          ),
          if (_busy)
            Container(
              color: Colors.black38,
              child: const Center(
                child: Card(
                  child: Padding(
                    padding: EdgeInsets.all(24),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        CircularProgressIndicator(),
                        SizedBox(height: 16),
                        Text('Reading your invite…'),
                      ],
                    ),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

class _Empty extends StatelessWidget {
  const _Empty();

  @override
  Widget build(BuildContext context) => Center(
        child: Padding(
          padding: const EdgeInsets.all(32),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Icon(Icons.mark_email_unread_outlined,
                  size: 64, color: Brand.marigold),
              const SizedBox(height: 16),
              Text('Every invite, remembered.',
                  style: Theme.of(context).textTheme.titleLarge),
              const SizedBox(height: 8),
              const Text(
                'Scan or upload a wedding invitation and we will remind you '
                'on the day.',
                textAlign: TextAlign.center,
              ),
            ],
          ),
        ),
      );
}

class _EventList extends ConsumerWidget {
  const _EventList({required this.events, required this.template});

  final List<InviteEvent> events;
  final String template;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final today = _day(DateTime.now());
    final upcoming = events.where((e) => !e.date.isBefore(today)).toList();
    final past = events.where((e) => e.date.isBefore(today)).toList().reversed;
    final todays = upcoming.where((e) => e.date == today).toList();

    final children = <Widget>[
      if (todays.isNotEmpty)
        _TodayBanner(
          count: todays.length,
          onShare: () => Navigator.push(
            context,
            MaterialPageRoute(
              builder: (_) => MessagePreviewScreen(
                title: "Today's invites",
                events: todays,
                build: (short) =>
                    DigestBuilder.digest(todays, template, short: short),
              ),
            ),
          ),
        ),
      ..._grouped(context, ref, upcoming),
      if (past.isNotEmpty) ...[
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 24, 16, 4),
          child: Text('Past', style: Theme.of(context).textTheme.labelLarge),
        ),
        for (final e in past) _EventTile(event: e, template: template, dim: true),
      ],
      const SizedBox(height: 88),
    ];
    return ListView(children: children);
  }

  List<Widget> _grouped(BuildContext c, WidgetRef ref, List<InviteEvent> list) {
    final out = <Widget>[];
    DateTime? last;
    for (final e in list) {
      if (last != e.date) {
        last = e.date;
        out.add(Padding(
          padding: const EdgeInsets.fromLTRB(16, 20, 16, 4),
          child: Text(
            DateFormat('EEEE, d MMMM').format(e.date).toUpperCase(),
            style: Theme.of(c).textTheme.labelMedium?.copyWith(
                  color: Brand.teal,
                  fontWeight: FontWeight.w700,
                  letterSpacing: 0.8,
                ),
          ),
        ));
      }
      out.add(_EventTile(event: e, template: template));
    }
    return out;
  }
}

class _TodayBanner extends StatelessWidget {
  const _TodayBanner({required this.count, required this.onShare});

  final int count;
  final VoidCallback onShare;

  @override
  Widget build(BuildContext context) => Container(
        margin: const EdgeInsets.all(16),
        padding: const EdgeInsets.all(16),
        decoration: BoxDecoration(
          color: Brand.marigold.withValues(alpha: 0.18),
          borderRadius: BorderRadius.circular(16),
        ),
        child: Row(
          children: [
            Expanded(
              child: Text(
                '$count invite${count == 1 ? '' : 's'} today',
                style: Theme.of(context).textTheme.titleMedium,
              ),
            ),
            FilledButton.icon(
              onPressed: onShare,
              style: FilledButton.styleFrom(minimumSize: const Size(0, 44)),
              icon: const Icon(Icons.send, size: 18),
              label: const Text('Share'),
            ),
          ],
        ),
      );
}

class _EventTile extends ConsumerWidget {
  const _EventTile({required this.event, required this.template, this.dim = false});

  final InviteEvent event;
  final String template;
  final bool dim;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return Dismissible(
      key: ValueKey(event.id),
      direction: DismissDirection.endToStart,
      background: Container(
        color: Colors.red.shade400,
        alignment: Alignment.centerRight,
        padding: const EdgeInsets.only(right: 24),
        child: const Icon(Icons.delete, color: Colors.white),
      ),
      confirmDismiss: (_) async =>
          await showDialog<bool>(
            context: context,
            builder: (c) => AlertDialog(
              title: Text('Delete ${event.name}?'),
              actions: [
                TextButton(
                    onPressed: () => Navigator.pop(c, false),
                    child: const Text('Cancel')),
                TextButton(
                    onPressed: () => Navigator.pop(c, true),
                    child: const Text('Delete')),
              ],
            ),
          ) ??
          false,
      onDismissed: (_) => ref.read(eventsProvider.notifier).remove(event.id),
      child: Opacity(
        opacity: dim ? 0.5 : 1,
        child: ListTile(
          title: Text(event.name,
              style: const TextStyle(fontWeight: FontWeight.w600)),
          subtitle: Text(
              '${DigestBuilder.formatTime(event)} · ${event.venue}'),
          trailing: IconButton(
            tooltip: 'Send to family on WhatsApp',
            icon: const Icon(Icons.share_outlined, color: Brand.teal),
            onPressed: () => Navigator.push(
              context,
              MaterialPageRoute(
                builder: (_) => MessagePreviewScreen(
                  title: event.name,
                  events: [event],
                  build: (short) =>
                      DigestBuilder.onDemand(event, template, short),
                ),
              ),
            ),
          ),
          onTap: () => Navigator.push(
            context,
            MaterialPageRoute(
              builder: (_) => ReviewScreen(events: [event], editing: true),
            ),
          ),
        ),
      ),
    );
  }
}
