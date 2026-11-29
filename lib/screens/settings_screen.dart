import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../models/reminder_lead.dart';
import '../providers.dart';
import '../services/digest_builder.dart';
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
    if (mounted) setState(() => _ready = true);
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
              helperText:
                  '{event_name} {time} {venue} {invited_by} {calendar_link}',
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
          const SizedBox(height: 12),
          FilledButton(onPressed: _save, child: const Text('Save')),
        ],
      ),
    );
  }
}
