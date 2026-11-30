import 'package:intl/intl.dart';

import '../models/invite_event.dart';

/// Builds Google Calendar "add event" links and the WhatsApp digest text.
class DigestBuilder {
  /// Prefilled Google Calendar URL (date, time, venue). No third-party
  /// shortener is used, so no event data leaves the device.
  static String calendarLink(InviteEvent e, {int durationHours = 3}) {
    final String dates;
    if (e.hasTime) {
      final start = e.startsAt;
      final end = start.add(Duration(hours: durationHours));
      final f = DateFormat("yyyyMMdd'T'HHmmss");
      dates = '${f.format(start)}/${f.format(end)}';
    } else {
      final f = DateFormat('yyyyMMdd');
      dates =
          '${f.format(e.date)}/${f.format(e.date.add(const Duration(days: 1)))}';
    }
    final location = [
      e.venue,
      if ((e.address ?? '').isNotEmpty) e.address,
    ].join(', ');
    return Uri.https('calendar.google.com', '/calendar/render', {
      'action': 'TEMPLATE',
      'text': e.name,
      'dates': dates,
      'location': location,
      if (e.hasInvitedBy) 'details': 'Invitation from ${e.invitedBy!.trim()}',
    }).toString();
  }

  /// "Sat 5 Dec" (the year is added only when it isn't the current year).
  static String formatDate(InviteEvent e) {
    final sameYear = e.date.year == DateTime.now().year;
    return DateFormat(sameYear ? 'EEE d MMM' : 'EEE d MMM y').format(e.date);
  }

  static String formatTime(InviteEvent e) {
    if (!e.hasTime) return 'time TBA';
    final dt = DateTime(2000, 1, 1, e.hour!, e.minute ?? 0);
    return DateFormat(e.minute == 0 ? 'h a' : 'h:mm a').format(dt);
  }

  /// Applies the editable per-event template.
  static String eventLine(
    InviteEvent e,
    String template, [
    Map<String, String> short = const {},
  ]) {
    final from = e.hasInvitedBy ? e.invitedBy!.trim() : '';
    final line = template
        .replaceAll('{event_name}', e.name)
        .replaceAll('{date}', formatDate(e))
        .replaceAll('{time}', formatTime(e))
        .replaceAll('{venue}', e.venue)
        .replaceAll('{invited_by}', from)
        .replaceAll('{calendar_link}', _link(e, short));
    // Unless the template places them, always say the date and who the
    // invitation is from.
    var out = line;
    if (!template.contains('{date}')) out += ' on ${formatDate(e)}';
    if (from.isNotEmpty && !template.contains('{invited_by}')) {
      out += ' (invitation from $from)';
    }
    return out;
  }

  /// "Today: A, 6 PM, Hall · B, 4 PM, Lawns. Add to calendar: l1 · l2"
  /// [prefix] is "Today" or "Tomorrow", or pass [onDemand] for a new invite.
  static String digest(
    List<InviteEvent> events,
    String template, {
    String prefix = 'Today',
    Map<String, String> short = const {},
  }) {
    if (events.isEmpty) return '';
    final lines = events.map((e) => eventLine(e, template, short)).join(' · ');
    return '$prefix: $lines${_calendarTail(events, template, short)}';
  }

  /// Full URLs for [events]; hand these to the shortener first.
  static List<String> linksFor(Iterable<InviteEvent> events) =>
      events.map(calendarLink).toList();

  static String _link(InviteEvent e, Map<String, String> short) {
    final full = calendarLink(e);
    return short[full] ?? full;
  }

  static String onDemand(
    InviteEvent e,
    String template, [
    Map<String, String> short = const {},
  ]) =>
      'New invite added: ${eventLine(e, template, short)}'
      '${_calendarTail([e], template, short)}';

  /// Links are appended only when the template doesn't already embed them.
  static String _calendarTail(
    List<InviteEvent> events,
    String template,
    Map<String, String> short,
  ) {
    if (template.contains('{calendar_link}')) return '';
    return '. Add to calendar: ${events.map((e) => _link(e, short)).join(' · ')}';
  }

  static String notificationTitle(int count, {required bool tomorrow}) {
    final when = tomorrow ? 'tomorrow' : 'today';
    return '$count invite${count == 1 ? '' : 's'} $when — tap to share with family';
  }
}
