import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:image_picker/image_picker.dart';
import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path_provider/path_provider.dart';
import 'package:url_launcher/url_launcher.dart';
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
              subtitle: const Text(
                'Add a second photo for the back or another page',
              ),
              onTap: () => Navigator.pop(c, 'camera'),
            ),
            ListTile(
              leading: const Icon(Icons.photo_library),
              title: const Text('Upload from gallery'),
              subtitle: const Text('Choose up to 2 images'),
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
    final source = choice == 'camera'
        ? ImageSource.camera
        : ImageSource.gallery;

    final key = await ref.read(settingsStoreProvider).apiKey();
    if (!usesProxy && (key == null || key.isEmpty)) {
      if (!mounted) return;
      _snack('Add your Gemini API key in Settings first.');
      Navigator.push(
        context,
        MaterialPageRoute(builder: (_) => const SettingsScreen()),
      );
      return;
    }

    final picked = await _pickImages(source);
    if (picked.isEmpty || !mounted) return;

    setState(() => _busy = true);
    try {
      final settings = await ref.read(settingsProvider.future);
      // Keep our own copy so the original scan survives cache clean-ups.
      final saved = [for (final p in picked) await _persistImage(File(p.path))];
      final events = await GeminiParser(
        apiKey: key,
        model: settings.model,
      ).parse(saved, lead: settings.cadence);
      if (!mounted) return;
      if (events.isEmpty) {
        _snack('No events found in that invitation.');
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

  /// One or two photos of the same invitation (front/back or two pages).
  Future<List<XFile>> _pickImages(ImageSource source) async {
    final picker = ImagePicker();
    if (source == ImageSource.gallery) {
      final files = await picker.pickMultiImage(
        maxWidth: 1600,
        imageQuality: 80,
        limit: 2,
      );
      if (files.length > 2) _snack('Using the first 2 images.');
      return files.take(2).toList();
    }
    final first = await picker.pickImage(
      source: source,
      maxWidth: 1600,
      imageQuality: 80,
    );
    if (first == null || !mounted) return [];
    final addSecond = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: const Text('Add a second photo?'),
        content: const Text(
          'Invitations often have details on the back or on another page.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(c, false),
            child: const Text('Done'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(c, true),
            child: const Text('Add second photo'),
          ),
        ],
      ),
    );
    if (addSecond == true) {
      final second = await picker.pickImage(
        source: source,
        maxWidth: 1600,
        imageQuality: 80,
      );
      if (second != null) return [first, second];
    }
    return [first];
  }

  Future<File> _persistImage(File f) async {
    final dir = Directory(
      '${(await getApplicationDocumentsDirectory()).path}/invites',
    )..createSync(recursive: true);
    return f.copy('${dir.path}/${const Uuid().v4()}.jpg');
  }

  void _snack(String m) =>
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(m)));

  void _openMessage(
    String title,
    List<InviteEvent> events,
    String Function(Map<String, String>) build,
  ) {
    Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) =>
            MessagePreviewScreen(title: title, events: events, build: build),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final events = ref.watch(eventsProvider);
    final settings = ref.watch(settingsProvider).value ?? const AppSettings();
    final all = events.value ?? const <InviteEvent>[];
    final today = _day(DateTime.now());
    final todays = all.where((e) => e.date == today).toList();

    return Scaffold(
      appBar: AppBar(
        titleSpacing: 20,
        title: Row(
          children: [
            ClipRRect(
              borderRadius: BorderRadius.circular(9), // ~25% squircle
              child: Image.asset(
                'assets/brand/mark_tile.png',
                width: 36,
                height: 36,
              ),
            ),
            const SizedBox(width: 10),
            const Text('Eventza'),
          ],
        ),
        actions: [
          Padding(
            padding: const EdgeInsets.only(right: 16),
            child: SizedBox(
              width: 40,
              height: 40,
              child: OutlinedButton(
                style: OutlinedButton.styleFrom(
                  padding: EdgeInsets.zero,
                  minimumSize: const Size(40, 40),
                ),
                onPressed: () => Navigator.push(
                  context,
                  MaterialPageRoute(builder: (_) => const SettingsScreen()),
                ),
                child: const Icon(Icons.settings_outlined, size: 20),
              ),
            ),
          ),
        ],
      ),
      body: Stack(
        children: [
          Column(
            children: [
              Expanded(
                child: events.when(
                  loading: () =>
                      const Center(child: CircularProgressIndicator()),
                  error: (e, _) =>
                      Center(child: Text('Could not load events: $e')),
                  data: (list) => _EventList(
                    events: list,
                    template: settings.template,
                    onShare: (title, evs, build) =>
                        _openMessage(title, evs, build),
                  ),
                ),
              ),
              // Actions stacked at the bottom: primary, then secondary.
              SafeArea(
                top: false,
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(20, 8, 20, 16),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      if (todays.isNotEmpty) ...[
                        FilledButton(
                          onPressed: () => _openMessage(
                            "Today's invites",
                            todays,
                            (short) => DigestBuilder.digest(
                              todays,
                              settings.template,
                              short: short,
                            ),
                          ),
                          child: const Text("Share Today's Invites"),
                        ),
                        const SizedBox(height: 10),
                      ],
                      OutlinedButton(
                        onPressed: _busy ? null : _scan,
                        child: const Text('Scan New Invite'),
                      ),
                    ],
                  ),
                ),
              ),
            ],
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

typedef _ShareFn = void Function(
  String title,
  List<InviteEvent> events,
  String Function(Map<String, String>) build,
);

class _EventList extends ConsumerWidget {
  const _EventList({
    required this.events,
    required this.template,
    required this.onShare,
  });

  final List<InviteEvent> events;
  final String template;
  final _ShareFn onShare;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final now = DateTime.now();
    final today = _day(now);
    final todays = events.where((e) => e.date == today).toList();
    final later = events.where((e) => e.date.isAfter(today)).toList();
    final past = events.where((e) => e.date.isBefore(today)).toList().reversed;

    return ListView(
      padding: const EdgeInsets.fromLTRB(20, 8, 20, 16),
      children: [
        // Heading: "Today" with the date beneath in Muted Text.
        Text('Today', style: Theme.of(context).textTheme.headlineMedium),
        const SizedBox(height: 2),
        Text(
          DateFormat('EEEE, d MMMM').format(now),
          style: const TextStyle(color: Brand.muted, fontSize: 14.5),
        ),
        const SizedBox(height: 16),
        if (todays.isEmpty)
          _Empty(hasEvents: events.isNotEmpty)
        else
          for (final e in todays)
            _EventCard(event: e, template: template, onShare: onShare),
        ..._section(context, 'Coming up', later),
        ..._section(context, 'Past', past.toList(), dim: true),
      ],
    );
  }

  List<Widget> _section(
    BuildContext c,
    String label,
    List<InviteEvent> list, {
    bool dim = false,
  }) {
    if (list.isEmpty) return const [];
    final out = <Widget>[
      Padding(
        padding: const EdgeInsets.only(top: 16, bottom: 8),
        child: Text(
          label.toUpperCase(),
          style: Theme.of(c).textTheme.labelMedium
              ?.copyWith(color: Brand.muted, letterSpacing: 0.8),
        ),
      ),
    ];
    DateTime? last;
    for (final e in list) {
      if (last != e.date) {
        last = e.date;
        out.add(
          Padding(
            padding: const EdgeInsets.only(top: 4, bottom: 6),
            child: Text(
              DateFormat('EEEE, d MMMM').format(e.date),
              style: Theme.of(c).textTheme.labelMedium
                  ?.copyWith(color: Brand.teal, fontWeight: FontWeight.w600),
            ),
          ),
        );
      }
      out.add(
        _EventCard(event: e, template: template, onShare: onShare, dim: dim),
      );
    }
    return out;
  }
}

class _Empty extends StatelessWidget {
  const _Empty({required this.hasEvents});
  final bool hasEvents;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 24),
    child: Column(
      children: [
        const Icon(
          Icons.mark_email_unread_outlined,
          size: 56,
          color: Brand.marigold,
        ),
        const SizedBox(height: 12),
        Text(
          hasEvents ? 'No invites today' : 'Every invite, remembered.',
          style: Theme.of(context).textTheme.titleMedium,
        ),
        const SizedBox(height: 6),
        Text(
          hasEvents
              ? 'Your upcoming invites are listed below.'
              : 'Scan or upload a wedding invitation and we will remind '
                    'you on the day.',
          textAlign: TextAlign.center,
          style: const TextStyle(color: Brand.muted),
        ),
      ],
    ),
  );
}

/// Event card: white, 1px Hairline border, 14px radius. Name 16/700, time +
/// venue in Muted Text, and an "Add to calendar" link in Deep Teal.
class _EventCard extends ConsumerWidget {
  const _EventCard({
    required this.event,
    required this.template,
    required this.onShare,
    this.dim = false,
  });

  final InviteEvent event;
  final String template;
  final _ShareFn onShare;
  final bool dim;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final when = event.hasTime
        ? DateFormat('h:mm a')
              .format(DateTime(2000, 1, 1, event.hour!, event.minute ?? 0))
        : 'Time TBA';
    final details = [when, if (event.venue.isNotEmpty) event.venue].join(' · ');

    return Dismissible(
      key: ValueKey(event.id),
      direction: DismissDirection.endToStart,
      background: Container(
        margin: const EdgeInsets.only(bottom: 12),
        decoration: BoxDecoration(
          color: Colors.red.shade400,
          borderRadius: BorderRadius.circular(Brand.cardRadius),
        ),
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
                  child: const Text('Cancel'),
                ),
                TextButton(
                  onPressed: () => Navigator.pop(c, true),
                  child: const Text('Delete'),
                ),
              ],
            ),
          ) ??
          false,
      onDismissed: (_) => ref.read(eventsProvider.notifier).remove(event.id),
      child: Opacity(
        opacity: dim ? 0.55 : 1,
        child: Container(
          margin: const EdgeInsets.only(bottom: 12),
          decoration: BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.circular(Brand.cardRadius),
            border: Border.all(color: Brand.hairline),
          ),
          child: Material(
            color: Colors.transparent,
            borderRadius: BorderRadius.circular(Brand.cardRadius),
            child: InkWell(
              borderRadius: BorderRadius.circular(Brand.cardRadius),
              onTap: () => Navigator.push(
                context,
                MaterialPageRoute(
                  builder: (_) => ReviewScreen(events: [event], editing: true),
                ),
              ),
              child: Padding(
                padding: const EdgeInsets.fromLTRB(16, 14, 8, 6),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      event.name,
                      style: Theme.of(context).textTheme.titleMedium,
                    ),
                    const SizedBox(height: 4),
                    Text(
                      details,
                      style: const TextStyle(
                        color: Brand.muted,
                        fontSize: 14.5,
                      ),
                    ),
                    if (event.hasInvitedBy) ...[
                      const SizedBox(height: 2),
                      Text(
                        'Invitation from ${event.invitedBy!.trim()}',
                        style: const TextStyle(
                          color: Brand.muted,
                          fontSize: 13,
                        ),
                      ),
                    ],
                    Row(
                      children: [
                        TextButton(
                          style: TextButton.styleFrom(
                            padding: EdgeInsets.zero,
                            minimumSize: const Size(0, 44),
                            tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                          ),
                          onPressed: () => launchUrl(
                            Uri.parse(DigestBuilder.calendarLink(event)),
                            mode: LaunchMode.externalApplication,
                          ),
                          child: const Text('Add to calendar'),
                        ),
                        const Spacer(),
                        IconButton(
                          tooltip: 'Send to family on WhatsApp',
                          icon: const Icon(
                            Icons.share_outlined,
                            color: Brand.muted,
                            size: 20,
                          ),
                          onPressed: () => onShare(
                            event.name,
                            [event],
                            (short) =>
                                DigestBuilder.onDemand(event, template, short),
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
