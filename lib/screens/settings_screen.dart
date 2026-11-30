import 'dart:convert';
import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';

import '../models/reminder_lead.dart';
import '../providers.dart';
import '../services/digest_builder.dart';

import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';

import '../services/csv_backup.dart';
import '../services/notification_service.dart';
import '../theme.dart';
import '../services/gemini_parser.dart';
import '../services/settings_store.dart';
import '../models/invite_event.dart';

class SettingsScreen extends ConsumerStatefulWidget {
  const SettingsScreen({super.key});

  @override
  ConsumerState<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends ConsumerState<SettingsScreen> {
  final _key = TextEditingController();
  final _template = TextEditingController();
  final _model = TextEditingController();
  AppSettings _s = const AppSettings();
  bool _ready = false;
  List<ScheduledReminder> _upcoming = const [];
  bool _hideKey = true;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    _s = await ref.read(settingsProvider.future);
    _key.text = await ref.read(settingsStoreProvider).apiKey() ?? '';
    _template.text = _s.template;
    _model.text = _s.model;
    _upcoming = await ref.read(notificationProvider).upcoming();
    if (mounted) setState(() => _ready = true);
  }

  /// Shares every event as a CSV file (save to Drive, email, WhatsApp...).
  Future<void> _export() async {
    final messenger = ScaffoldMessenger.of(context);
    final events = await ref.read(eventsProvider.future);
    if (events.isEmpty) {
      messenger.showSnackBar(
        const SnackBar(content: Text('No events to export yet.')),
      );
      return;
    }
    try {
      final dir = await getTemporaryDirectory();
      final file = File('${dir.path}/${CsvBackup.fileName()}');
      await file.writeAsBytes(CsvBackup.bytes(events));
      await SharePlus.instance.share(
        ShareParams(
          files: [XFile(file.path, mimeType: 'text/csv')],
          subject: 'Eventza backup',
          text: 'Eventza backup: ${events.length} events',
        ),
      );
    } catch (e) {
      messenger.showSnackBar(SnackBar(content: Text('Export failed: $e')));
    }
  }

  /// Restores events from an exported CSV. Matching events are updated and
  /// missing ones are added; nothing is deleted.
  Future<void> _import() async {
    final messenger = ScaffoldMessenger.of(context);
    try {
      final picked = await FilePicker.pickFile();
      if (picked == null) return;
      final text = utf8.decode(
        await picked.readAsBytes(),
        allowMalformed: true,
      );
      final result = CsvBackup.decode(text);
      if (result.events.isEmpty) {
        messenger.showSnackBar(
          const SnackBar(content: Text('No events found in that file.')),
        );
        return;
      }
      await ref.read(eventsProvider.notifier).save(result.events);
      final skipped = result.skipped == 0
          ? ''
          : ' (${result.skipped} rows skipped)';
      messenger.showSnackBar(
        SnackBar(
          content: Text('Imported ${result.events.length} events$skipped'),
          backgroundColor: Brand.green,
        ),
      );
    } on FormatException catch (e) {
      messenger.showSnackBar(SnackBar(content: Text(e.message)));
    } catch (e) {
      messenger.showSnackBar(SnackBar(content: Text('Import failed: $e')));
    }
  }

  Widget _reminderStatus() {
    final fmt = DateFormat('EEE d MMM, h:mm a');
    final tzName = ref.read(notificationProvider).timeZoneName;
    return Container(
      margin: const EdgeInsets.only(top: 8),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(Brand.buttonRadius),
        border: Border.all(color: Brand.hairline),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'Scheduled reminders',
            style: Theme.of(context).textTheme.labelMedium,
          ),
          const SizedBox(height: 6),
          if (_upcoming.isEmpty)
            const Text(
              'None scheduled. Reminders are set when an event is saved.',
              style: TextStyle(color: Brand.muted),
            )
          else
            for (final r in _upcoming.take(4))
              Padding(
                padding: const EdgeInsets.only(bottom: 4),
                child: Text('${fmt.format(r.at)}  ·  ${r.body}'),
              ),
          const SizedBox(height: 4),
          Text(
            'Time zone: $tzName',
            style: const TextStyle(color: Brand.muted, fontSize: 12.5),
          ),
          const SizedBox(height: 4),
          const Text(
            'If a reminder does not arrive, allow unrestricted battery use for '
            'Eventza in your phone settings (Apps → Eventza → Battery).',
            style: TextStyle(color: Brand.muted, fontSize: 12.5),
          ),
        ],
      ),
    );
  }

  Future<void> _save() async {
    final s = _s.copyWith(
      template: _template.text.trim().isEmpty
          ? defaultEventTemplate
          : _template.text.trim(),
      model: _model.text.trim().isEmpty
          ? defaultGeminiModel
          : _model.text.trim(),
    );
    await ref.read(settingsStoreProvider).saveApiKey(_key.text);
    await ref.read(settingsProvider.notifier).apply(s);
    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Settings saved'),
          backgroundColor: Brand.green,
        ),
      );
      Navigator.pop(context);
    }
  }

  String _hourLabel(int h) => TimeOfDay(hour: h, minute: 0).format(context);

  Future<void> _pickHour(bool morning) async {
    final t = await showTimePicker(
      context: context,
      initialTime: TimeOfDay(
        hour: morning ? _s.morningHour : _s.eveningHour,
        minute: 0,
      ),
    );
    if (t == null) return;
    setState(
      () => _s = morning
          ? _s.copyWith(morningHour: t.hour)
          : _s.copyWith(eveningHour: t.hour),
    );
  }

  @override
  void dispose() {
    _key.dispose();
    _template.dispose();
    _model.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (!_ready) {
      return const Scaffold(body: Center(child: CircularProgressIndicator()));
    }
    final sample = InviteEvent(
      id: 'x',
      name: 'Sharma Sangeet',
      date: DateTime(2026, 12, 5),
      hour: 18,
      minute: 0,
      venue: 'Taj Hall',
      invitedBy: 'Sharma family',
    );
    final preview = DigestBuilder.digest([
      sample,
    ], _template.text.trim().isEmpty ? defaultEventTemplate : _template.text);
    return Scaffold(
      appBar: AppBar(title: const Text('Settings')),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          if (!usesProxy) ...[
            Text(
              'Developer: Gemini key',
              style: Theme.of(context).textTheme.titleMedium,
            ),
            const SizedBox(height: 8),
            TextField(
              controller: _key,
              obscureText: _hideKey,
              autocorrect: false,
              enableSuggestions: false,
              decoration: InputDecoration(
                labelText: 'Gemini API key',
                helperText: 'Only for development builds without the proxy. Stored securely on this device.',
                suffixIcon: IconButton(
                  icon: Icon(
                    _hideKey ? Icons.visibility : Icons.visibility_off,
                  ),
                  onPressed: () => setState(() => _hideKey = !_hideKey),
                ),
              ),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: _model,
              decoration: const InputDecoration(labelText: 'Gemini model'),
            ),
          ],
          const Divider(height: 40),
          Text('Reminders', style: Theme.of(context).textTheme.titleMedium),
          const SizedBox(height: 8),
          DropdownButtonFormField<ReminderLead>(
            initialValue: _s.cadence,
            decoration: const InputDecoration(
              labelText: 'Default for new invites',
            ),
            items: [
              for (final r in ReminderLead.values)
                DropdownMenuItem(value: r, child: Text(r.label)),
            ],
            onChanged: (r) => setState(() => _s = _s.copyWith(cadence: r)),
          ),
          ListTile(
            contentPadding: EdgeInsets.zero,
            title: const Text('Morning digest time'),
            trailing: Text(_hourLabel(_s.morningHour)),
            onTap: () => _pickHour(true),
          ),
          ListTile(
            contentPadding: EdgeInsets.zero,
            title: const Text('Evening-before digest time'),
            trailing: Text(_hourLabel(_s.eveningHour)),
            onTap: () => _pickHour(false),
          ),
          _reminderStatus(),
          const Divider(height: 40),
          Text(
            'Message template',
            style: Theme.of(context).textTheme.titleMedium,
          ),
          const SizedBox(height: 8),
          TextField(
            controller: _template,
            onChanged: (_) => setState(() {}),
            decoration: const InputDecoration(
              labelText: 'Per-event line',
              helperText: '{event_name} {date} {time} {venue} {invited_by} {calendar_link}',
            ),
          ),
          const SizedBox(height: 12),
          Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: Colors.black.withValues(alpha: 0.04),
              borderRadius: BorderRadius.circular(12),
            ),
            child: Text(preview, style: const TextStyle(fontSize: 13)),
          ),
          TextButton(
            onPressed: () =>
                setState(() => _template.text = defaultEventTemplate),
            child: const Text('Reset to default'),
          ),
          const SizedBox(height: 16),
          OutlinedButton.icon(
            onPressed: () async {
              final n = ref.read(notificationProvider);
              final messenger = ScaffoldMessenger.of(context);
              await n.requestPermissions();
              await n.scheduleTest();
              messenger.showSnackBar(
                const SnackBar(
                  content: Text(
                    'Test reminder arrives in about 1 minute. '
                    'Put the app in the background.',
                  ),
                ),
              );
            },
            icon: const Icon(Icons.notifications_active_outlined),
            label: const Text('Send a test reminder'),
            style: OutlinedButton.styleFrom(
              minimumSize: const Size.fromHeight(48),
            ),
          ),
          const Divider(height: 40),
          Text('Backup', style: Theme.of(context).textTheme.titleMedium),
          const SizedBox(height: 4),
          const Text(
            'Export all your events to a CSV file before installing a new '
            'version, then import it to get them back. Importing adds missing '
            'events and updates matching ones; nothing is deleted.',
            style: TextStyle(color: Brand.muted),
          ),
          const SizedBox(height: 12),
          OutlinedButton.icon(
            onPressed: _export,
            icon: const Icon(Icons.upload_file),
            label: const Text('Export all events (CSV)'),
          ),
          const SizedBox(height: 8),
          OutlinedButton.icon(
            onPressed: _import,
            icon: const Icon(Icons.download),
            label: const Text('Import events from CSV'),
          ),
          const SizedBox(height: 24),
          FilledButton(onPressed: _save, child: const Text('Save')),
        ],
      ),
    );
  }
}
