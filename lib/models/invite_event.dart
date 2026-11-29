import 'reminder_lead.dart';

/// One ceremony / event extracted from an invitation.
class InviteEvent {
  InviteEvent({
    required this.id,
    required this.name,
    required this.date,
    this.hour,
    this.minute,
    required this.venue,
    this.address,
    this.invitedBy,
    this.sourceImage,
    this.reminderLead = ReminderLead.morningOf,
  });

  final String id;
  final String name;

  /// Date only (time components are zero).
  final DateTime date;
  final int? hour;
  final int? minute;
  final String venue;
  final String? address;

  /// Who the invitation is from, e.g. "Sharma family".
  final String? invitedBy;
  final String? sourceImage;
  final ReminderLead reminderLead;

  bool get hasTime => hour != null;
  bool get hasInvitedBy => (invitedBy ?? '').trim().isNotEmpty;

  DateTime get startsAt =>
      DateTime(date.year, date.month, date.day, hour ?? 0, minute ?? 0);

  InviteEvent copyWith({
    String? name,
    DateTime? date,
    int? hour,
    int? minute,
    bool clearTime = false,
    String? venue,
    String? address,
    String? invitedBy,
    String? sourceImage,
    ReminderLead? reminderLead,
  }) => InviteEvent(
    id: id,
    name: name ?? this.name,
    date: date ?? this.date,
    hour: clearTime ? null : (hour ?? this.hour),
    minute: clearTime ? null : (minute ?? this.minute),
    venue: venue ?? this.venue,
    address: address ?? this.address,
    invitedBy: invitedBy ?? this.invitedBy,
    sourceImage: sourceImage ?? this.sourceImage,
    reminderLead: reminderLead ?? this.reminderLead,
  );

  Map<String, Object?> toMap() => {
    'id': id,
    'event_name': name,
    'date': _ymd(date),
    'time': hasTime ? '${_pad(hour!)}:${_pad(minute ?? 0)}' : null,
    'venue': venue,
    'address': address,
    'invited_by': invitedBy,
    'source_image': sourceImage,
    'reminder_lead': reminderLead.name,
  };

  factory InviteEvent.fromMap(Map<String, Object?> m) {
    final d = DateTime.parse(m['date']! as String);
    final t = m['time'] as String?;
    return InviteEvent(
      id: m['id']! as String,
      name: m['event_name']! as String,
      date: DateTime(d.year, d.month, d.day),
      hour: t == null ? null : int.parse(t.split(':')[0]),
      minute: t == null ? null : int.parse(t.split(':')[1]),
      venue: (m['venue'] as String?) ?? '',
      address: m['address'] as String?,
      invitedBy: m['invited_by'] as String?,
      sourceImage: m['source_image'] as String?,
      reminderLead: ReminderLead.fromName(m['reminder_lead'] as String?),
    );
  }

  static String _pad(int n) => n.toString().padLeft(2, '0');
  static String _ymd(DateTime d) => '${d.year}-${_pad(d.month)}-${_pad(d.day)}';
}
