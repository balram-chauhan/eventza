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
  ReminderDiagnostics? _diag;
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
    await _refreshStatus(rebuild: false);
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

  /// "Test now" shows a notification immediately: if it fails, notifications
  /// are blocked. "Test in 1 min" checks scheduled alarms: if only this one
  /// fails, the phone is blocking background alarms (battery settings).
  Future<void> _runTest({required bool now}) async {
    final n = ref.read(notificationProvider);
    final messenger = ScaffoldMessenger.of(context);
    try {
      await n.requestPermissions();
      if (now) {
        await n.showTestNow();
        messenger.showSnackBar(
          const SnackBar(
            content: Text('Sent. You should see it in the notification bar.'),
          ),
        );
      } else {
        await n.scheduleTest();
        messenger.showSnackBar(
          const SnackBar(
            content: Text('Scheduled. Close the app and wait about a minute.'),
          ),
        );
      }
    } catch (e) {
      messenger.showSnackBar(
        SnackBar(
          content: Text('Test failed: $e'),
          duration: const Duration(seconds: 8),
        ),
      );
    }
    await _refreshStatus();
  }

  Future<void> _refreshStatus({bool rebuild = true}) async {
    final n = ref.read(notificationProvider);
    _upcoming = await n.upcoming();
    _diag = await n.diagnostics();
    if (rebuild && mounted) setState(() {});
  }

  Widget _check(String label, bool? ok, {String? hint}) {
    if (ok == null) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.only(bottom: 2),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(
            ok ? Icons.check_circle : Icons.error,
            size: 16,
            color: ok ? Brand.green : Colors.red.shade600,
          ),
          const SizedBox(width: 6),
          Expanded(
            child: Text(
              ok || hint == null ? label : '$label. $hint',
              style: const TextStyle(fontSize: 13),
            ),
          ),
        ],
      ),
    );
  }

  Widget _reminderStatus() {
    final fmt = DateFormat('EEE d MMM, h:mm a');
    final d = _diag;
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
            'Reminder status',
            style: Theme.of(context).textTheme.labelMedium,
          ),
          const SizedBox(height: 6),
          if (d != null) ...[
            _check(
              d.notificationsEnabled == true
                  ? 'Notifications allowed'
                  : 'Notifications are blocked',
              d.notificationsEnabled,
              hint: 'Turn them on in Settings → Apps → Eventza → Notifications',
            ),
            _check(
              d.exactAlarmsAllowed == true
                  ? 'On-time alarms allowed'
                  : 'On-time alarms not allowed',
              d.exactAlarmsAllowed,
              hint: 'Reminders may arrive late. Allow "Alarms & reminders" for Eventza',
            ),
            _check(
              '${d.pendingCount} reminder${d.pendingCount == 1 ? '' : 's'} scheduled',
              d.pendingCount > 0 || _upcoming.isEmpty,
              hint: 'Some saved reminders are missing',
            ),
            if (d.lastError != null)
              _check('Last problem: ${d.lastError}', false),
          ],
          const SizedBox(height: 6),
          if (_upcoming.isEmpty)
            const Text(
              'No upcoming reminders. They are set when an event is saved.',
              style: TextStyle(color: Brand.muted, fontSize: 13),
            )
          else ...[
            const Text('Next:', style: TextStyle(fontSize: 13)),
            for (final r in _upcoming.take(4))
              Text(
                '${fmt.format(r.at)}  ·  ${r.body}',
                style: const TextStyle(fontSize: 13),
              ),
          ],
          const SizedBox(height: 6),
          Text(
            'Time zone: ${d?.timeZone ?? '…'}',
            style: const TextStyle(color: Brand.muted, fontSize: 12.5),
          ),
          const SizedBox(height: 4),
          const Text(
            'If reminders still do not arrive, set Eventza to unrestricted '
            'battery use (Apps → Eventza → Battery).',
            style: TextStyle(color: Brand.muted, fontSize: 12.5),
          ),
        ],
      ),
    );
  }

  Future<void> _save() async {
    // Keep the messenger so the toast can show on the screen we return to.
    final messenger = ScaffoldMessenger.of(context);
    final navigator = Navigator.of(context);
    final s = _s.copyWith(
      template: _template.text.trim().isEmpty
          ? defaultEventTemplate
          : _template.text.trim(),
      model: _model.text.trim().isEmpty
          ? defaultGeminiModel
          : _model.text.trim(),
    );
    try {
      if (!usesProxy) {
        await ref.read(settingsStoreProvider).saveApiKey(_key.text);
      }
      await ref.read(settingsProvider.notifier).apply(s);
    } catch (e) {
      messenger.showSnackBar(
        SnackBar(content: Text('Could not save settings: $e')),
      );
      return;
    }
    navigator.pop();
    messenger
      ..hideCurrentSnackBar()
      ..showSnackBar(
        const SnackBar(
          content: Text('Settings saved'),
          backgroundColor: Brand.green,
          duration: Duration(seconds: 3),
        ),
      );
  }

  String _timeLabel(int h, int m) =>
      TimeOfDay(hour: h, minute: m).format(context);

  Future<void> _pickTime(bool morning) async {
    final t = await showTimePicker(
      context: context,
      initialTime: TimeOfDay(
        hour: morning ? _s.morningHour : _s.eveningHour,
        minute: morning ? _s.morningMinute : _s.eveningMinute,
      ),
    );
    if (t == null) return;
    setState(
      () => _s = morning
          ? _s.copyWith(morningHour: t.hour, morningMinute: t.minute)
          : _s.copyWith(eveningHour: t.hour, eveningMinute: t.minute),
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
            trailing: Text(_timeLabel(_s.morningHour, _s.morningMinute)),
            onTap: () => _pickTime(true),
          ),
          ListTile(
            contentPadding: EdgeInsets.zero,
            title: const Text('Evening-before digest time'),
            trailing: Text(_timeLabel(_s.eveningHour, _s.eveningMinute)),
            onTap: () => _pickTime(false),
          ),
          _reminderStatus(),
          const SizedBox(height: 8),
          Row(
            children: [
              Expanded(
                child: OutlinedButton(
                  onPressed: () => _runTest(now: true),
                  style: OutlinedButton.styleFrom(
                    minimumSize: const Size(0, 48),
                  ),
                  child: const Text('Test now'),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: OutlinedButton(
                  onPressed: () => _runTest(now: false),
                  style: OutlinedButton.styleFrom(
                    minimumSize: const Size(0, 48),
                  ),
                  child: const Text('Test in 1 min'),
                ),
              ),
            ],
          ),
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
