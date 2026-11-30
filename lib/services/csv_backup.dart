import 'dart:convert';

import 'package:uuid/uuid.dart';

import '../models/invite_event.dart';
import '../models/reminder_lead.dart';

class CsvImportResult {
  CsvImportResult(this.events, this.skipped);
  final List<InviteEvent> events;

  /// Rows that were blank or unreadable (e.g. no valid date).
  final int skipped;
}

/// Exports/imports every event as a plain CSV file, so data survives a
/// reinstall or app upgrade. IDs are kept, so importing the same file twice
/// updates events instead of duplicating them.
class CsvBackup {
  static const header = [
    'id',
    'event_name',
    'date',
    'time',
    'venue',
    'address',
    'invited_by',
    'reminder_lead',
  ];

  /// UTF-8 text with a BOM so Excel/Sheets show non-English names correctly.
  static String encode(List<InviteEvent> events) {
    final rows = <List<String>>[
      header,
      for (final e in events)
        [
          e.id,
          e.name,
          _ymd(e.date),
          e.hasTime ? '${_pad(e.hour!)}:${_pad(e.minute ?? 0)}' : '',
          e.venue,
          e.address ?? '',
          e.invitedBy ?? '',
          e.reminderLead.name,
        ],
    ];
    return '﻿${rows.map((r) => r.map(_cell).join(',')).join('\r\n')}\r\n';
  }

  static CsvImportResult decode(String text) {
    final rows = _parse(text.startsWith('﻿') ? text.substring(1) : text);
    if (rows.isEmpty) throw const FormatException('The file is empty.');
    final head = rows.first.map((c) => c.trim().toLowerCase()).toList();
    int col(String name) => head.indexOf(name);
    final iName = col('event_name');
    final iDate = col('date');
    if (iName < 0 || iDate < 0) {
      throw const FormatException(
        'This does not look like an Eventza backup (missing columns).',
      );
    }
    String cell(List<String> r, String name) {
      final i = col(name);
      return (i < 0 || i >= r.length) ? '' : r[i].trim();
    }

    final events = <InviteEvent>[];
    var skipped = 0;
    for (final r in rows.skip(1)) {
      if (r.every((c) => c.trim().isEmpty)) continue;
      final name = cell(r, 'event_name');
      final date = DateTime.tryParse(cell(r, 'date'));
      if (name.isEmpty || date == null) {
        skipped++;
        continue;
      }
      final t = RegExp(r'^(\d{1,2}):(\d{2})').firstMatch(cell(r, 'time'));
      final id = cell(r, 'id');
      final address = cell(r, 'address');
      final from = cell(r, 'invited_by');
      events.add(
        InviteEvent(
          id: id.isEmpty ? const Uuid().v4() : id,
          name: name,
          date: DateTime(date.year, date.month, date.day),
          hour: t == null ? null : int.parse(t.group(1)!),
          minute: t == null ? null : int.parse(t.group(2)!),
          venue: cell(r, 'venue'),
          address: address.isEmpty ? null : address,
          invitedBy: from.isEmpty ? null : from,
          reminderLead: ReminderLead.fromName(cell(r, 'reminder_lead')),
        ),
      );
    }
    return CsvImportResult(events, skipped);
  }

  static String _cell(String v) =>
      RegExp(r'[",\r\n]').hasMatch(v) ? '"${v.replaceAll('"', '""')}"' : v;

  /// RFC 4180: quoted cells may contain commas, quotes ("") and line breaks.
  static List<List<String>> _parse(String s) {
    final rows = <List<String>>[];
    var row = <String>[];
    final cell = StringBuffer();
    var quoted = false;
    for (var i = 0; i < s.length; i++) {
      final c = s[i];
      if (quoted) {
        if (c == '"') {
          if (i + 1 < s.length && s[i + 1] == '"') {
            cell.write('"');
            i++;
          } else {
            quoted = false;
          }
        } else {
          cell.write(c);
        }
      } else if (c == '"') {
        quoted = true;
      } else if (c == ',') {
        row.add(cell.toString());
        cell.clear();
      } else if (c == '\n' || c == '\r') {
        if (c == '\r' && i + 1 < s.length && s[i + 1] == '\n') i++;
        row.add(cell.toString());
        cell.clear();
        rows.add(row);
        row = <String>[];
      } else {
        cell.write(c);
      }
    }
    if (cell.isNotEmpty || row.isNotEmpty) {
      row.add(cell.toString());
      rows.add(row);
    }
    return rows;
  }

  static String _pad(int n) => n.toString().padLeft(2, '0');
  static String _ymd(DateTime d) => '${d.year}-${_pad(d.month)}-${_pad(d.day)}';

  /// File name like eventza-backup-2026-11-30.csv
  static String fileName([DateTime? now]) {
    final d = now ?? DateTime.now();
    return 'eventza-backup-${_ymd(d)}.csv';
  }

  static List<int> bytes(List<InviteEvent> events) =>
      utf8.encode(encode(events));
}
