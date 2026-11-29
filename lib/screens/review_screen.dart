import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../models/invite_event.dart';
import '../providers.dart';
import '../services/digest_builder.dart';
import '../theme.dart';
import '../widgets/event_form.dart';
import 'message_preview_screen.dart';

/// Review & correct extracted events (or edit one saved event) before saving.
class ReviewScreen extends ConsumerStatefulWidget {
  const ReviewScreen({
    super.key,
    required this.events,
    this.editing = false,
    this.manual = false,
  });

  final List<InviteEvent> events;
  final bool editing;

  /// A blank event typed in by hand (no scan).
  final bool manual;

  @override
  ConsumerState<ReviewScreen> createState() => _ReviewScreenState();
}

class _ReviewScreenState extends ConsumerState<ReviewScreen> {
  late List<InviteEvent> _events = [...widget.events];
  bool _saving = false;

  Future<List<InviteEvent>?> _save() async {
    final valid = _events.where((e) => e.name.trim().isNotEmpty).toList();
    if (valid.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Add at least one event name.')),
      );
      return null;
    }
    setState(() => _saving = true);
    try {
      await ref.read(eventsProvider.notifier).save(valid);
      return valid;
    } catch (e) {
      if (mounted) {
        setState(() => _saving = false);
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text('Could not save: $e')));
      }
      return null;
    }
  }

  /// Back to the home screen, whatever screens were stacked above it.
  void _goHome() => Navigator.of(context).popUntil((r) => r.isFirst);

  Future<void> _saveAndPop() async {
    final saved = await _save();
    if (saved != null && mounted) _goHome();
  }

  /// Save, then show the message with a Share button (back returns home).
  Future<void> _saveAndShare() async {
    final saved = await _save();
    if (saved == null || !mounted) return;
    final template = (await ref.read(settingsProvider.future)).template;
    if (!mounted) return;
    Navigator.of(context).pushReplacement(
      MaterialPageRoute(
        builder: (_) => MessagePreviewScreen(
          title: 'Share with family',
          events: saved,
          build: (short) => saved.length == 1
              ? DigestBuilder.onDemand(saved.first, template, short)
              : DigestBuilder.digest(
                  saved,
                  template,
                  prefix: 'New invites added',
                  short: short,
                ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: Text(
          widget.manual
              ? 'New event'
              : widget.editing
              ? 'Edit event'
              : 'Review ${_events.length} event${_events.length == 1 ? '' : 's'}',
        ),
      ),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          if (!widget.editing && !widget.manual)
            const Padding(
              padding: EdgeInsets.only(bottom: 12),
              child: Text(
                'Check what we read from the invite and fix anything '
                'that looks off before saving.',
              ),
            ),
          for (final e in _events)
            Padding(
              key: ValueKey(e.id),
              padding: const EdgeInsets.only(bottom: 12),
              child: EventForm(
                event: e,
                onChanged: (n) =>
                    _events = [for (final x in _events) x.id == n.id ? n : x],
                onRemove:
                    _events.length > 1 && !widget.editing && !widget.manual
                    ? () => setState(
                        () => _events = _events
                            .where((x) => x.id != e.id)
                            .toList(),
                      )
                    : null,
              ),
            ),
          const SizedBox(height: 4),
          FilledButton(
            onPressed: _saving ? null : _saveAndPop,
            child: Text(widget.editing ? 'Save changes' : 'Save events'),
          ),
          const SizedBox(height: 8),
          OutlinedButton.icon(
            onPressed: _saving ? null : _saveAndShare,
            icon: const Icon(Icons.share, color: Brand.teal),
            label: const Text('Save & send to family on WhatsApp'),
            style: OutlinedButton.styleFrom(
              minimumSize: const Size.fromHeight(48),
            ),
          ),
        ],
      ),
    );
  }
}
