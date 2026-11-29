import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';

import '../models/invite_event.dart';
import '../models/reminder_lead.dart';
import '../theme.dart';

/// Editable card for one event. Calls [onChanged] with every edit.
class EventForm extends StatefulWidget {
  const EventForm({
    super.key,
    required this.event,
    required this.onChanged,
    this.onRemove,
  });

  final InviteEvent event;
  final ValueChanged<InviteEvent> onChanged;
  final VoidCallback? onRemove;

  @override
  State<EventForm> createState() => _EventFormState();
}

class _EventFormState extends State<EventForm> {
  late final _name = TextEditingController(text: widget.event.name);
  late final _venue = TextEditingController(text: widget.event.venue);
  late final _address = TextEditingController(text: widget.event.address ?? '');
  late final _invitedBy = TextEditingController(
    text: widget.event.invitedBy ?? '',
  );
  late InviteEvent _e = widget.event;

  void _emit(InviteEvent e) {
    setState(() => _e = e);
    widget.onChanged(e);
  }

  Future<void> _pickDate() async {
    final d = await showDatePicker(
      context: context,
      initialDate: _e.date,
      firstDate: DateTime(2020),
      lastDate: DateTime(2100),
    );
    if (d != null) _emit(_e.copyWith(date: DateTime(d.year, d.month, d.day)));
  }

  Future<void> _pickTime() async {
    final t = await showTimePicker(
      context: context,
      initialTime: TimeOfDay(hour: _e.hour ?? 18, minute: _e.minute ?? 0),
    );
    if (t != null) _emit(_e.copyWith(hour: t.hour, minute: t.minute));
  }

  @override
  void dispose() {
    _name.dispose();
    _venue.dispose();
    _address.dispose();
    _invitedBy.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final time = _e.hasTime
        ? TimeOfDay(hour: _e.hour!, minute: _e.minute ?? 0).format(context)
        : 'Add time';
    return Card(
      elevation: 0,
      color: Colors.white,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(Brand.cardRadius),
        side: const BorderSide(color: Brand.hairline),
      ),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            TextField(
              controller: _name,
              decoration: const InputDecoration(labelText: 'Event name'),
              onChanged: (v) => _emit(_e.copyWith(name: v)),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: _invitedBy,
              textCapitalization: TextCapitalization.words,
              decoration: const InputDecoration(
                labelText: 'Invitation from',
                hintText: 'e.g. Sharma family',
              ),
              onChanged: (v) => _emit(_e.copyWith(invitedBy: v)),
            ),
            const SizedBox(height: 12),
            Row(
              children: [
                Expanded(
                  child: OutlinedButton.icon(
                    onPressed: _pickDate,
                    icon: const Icon(Icons.calendar_today, size: 18),
                    label: Text(DateFormat('EEE, d MMM y').format(_e.date)),
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: OutlinedButton.icon(
                    onPressed: _pickTime,
                    icon: const Icon(Icons.schedule, size: 18),
                    label: Text(time),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 12),
            TextField(
              controller: _venue,
              decoration: const InputDecoration(labelText: 'Venue'),
              onChanged: (v) => _emit(_e.copyWith(venue: v)),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: _address,
              decoration: const InputDecoration(
                labelText: 'Address (optional)',
              ),
              onChanged: (v) => _emit(_e.copyWith(address: v)),
            ),
            const SizedBox(height: 12),
            DropdownButtonFormField<ReminderLead>(
              initialValue: _e.reminderLead,
              decoration: const InputDecoration(labelText: 'Remind me'),
              items: [
                for (final r in ReminderLead.values)
                  DropdownMenuItem(value: r, child: Text(r.label)),
              ],
              onChanged: (r) {
                if (r != null) _emit(_e.copyWith(reminderLead: r));
              },
            ),
            if (widget.onRemove != null)
              Align(
                alignment: Alignment.centerRight,
                child: TextButton.icon(
                  onPressed: widget.onRemove,
                  icon: const Icon(Icons.delete_outline),
                  label: const Text('Remove'),
                ),
              ),
          ],
        ),
      ),
    );
  }
}
