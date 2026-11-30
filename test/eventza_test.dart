import 'dart:convert';
import 'dart:io';

import 'package:eventza/models/invite_event.dart';
import 'package:eventza/models/reminder_lead.dart';
import 'package:eventza/services/csv_backup.dart';
import 'package:eventza/services/digest_builder.dart';
import 'package:eventza/services/gemini_parser.dart';
import 'package:eventza/services/settings_store.dart';
import 'package:eventza/services/url_shortener.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';

InviteEvent ev(String name, int h, String venue, {int day = 5}) => InviteEvent(
  id: name,
  name: name,
  date: DateTime(2026, 12, day),
  hour: h,
  minute: 0,
  venue: venue,
);

void main() {
  final sangeet = ev('Sharma Sangeet', 18, 'Taj Hall');
  final mehendi = ev('Verma Mehendi', 16, 'Green Lawns');
  // Dec 5 2026 is a Saturday; the year only shows once it is no longer current.
  final d = DigestBuilder.formatDate(sangeet);

  test('the event date is in every message', () {
    expect(d, startsWith('Sat 5 Dec'));
    // Custom templates without {date} still get the date.
    expect(
      DigestBuilder.eventLine(sangeet, '{event_name} at {venue}'),
      'Sharma Sangeet at Taj Hall on $d',
    );
    // ...and {date} lets you place it yourself, without repeating it.
    expect(
      DigestBuilder.eventLine(sangeet, '{date}: {event_name}'),
      '$d: Sharma Sangeet',
    );
  });

  test('old saved default template is upgraded to include the date', () async {
    SharedPreferences.setMockInitialValues({
      'template': '{event_name}, {time}, {venue}',
    });
    expect((await SettingsStore().load()).template, defaultEventTemplate);
    expect(defaultEventTemplate, contains('{date}'));
    SharedPreferences.setMockInitialValues({'template': 'custom {venue}'});
    expect((await SettingsStore().load()).template, 'custom {venue}');
  });

  test('reminder times keep their minutes (10:30, 9:05)', () async {
    SharedPreferences.setMockInitialValues({});
    final store = SettingsStore();
    await store.save(
      const AppSettings(
        morningHour: 10,
        morningMinute: 30,
        eveningHour: 9,
        eveningMinute: 5,
      ),
    );
    final back = await store.load();
    expect(back.morningHour, 10);
    expect(back.morningMinute, 30);
    expect(back.eveningHour, 9);
    expect(back.eveningMinute, 5);
    // Existing installs that only stored whole hours still load.
    SharedPreferences.setMockInitialValues({'morningHour': 7});
    final old = await SettingsStore().load();
    expect(old.morningHour, 7);
    expect(old.morningMinute, 0);
  });

  test('CSV export then import returns identical events', () {
    final tricky = InviteEvent(
      id: 'abc-1',
      name: 'Sharma, "Sangeet"\nNight',
      date: DateTime(2026, 12, 5),
      hour: 18,
      minute: 30,
      venue: 'Taj Hall, Delhi',
      address: '12 MG Road',
      invitedBy: 'Mr. & Mrs. Sharma',
      reminderLead: ReminderLead.both,
    );
    final noTime = InviteEvent(
      id: 'abc-2',
      name: 'Reception',
      date: DateTime(2027, 1, 2),
      venue: '',
    );
    final csv = CsvBackup.encode([tricky, noTime]);
    expect(csv.startsWith('\uFEFFid,event_name,date,time,'), isTrue);
    final back = CsvBackup.decode(csv);
    expect(back.skipped, 0);
    expect(back.events.length, 2);
    final a = back.events[0];
    expect(a.id, 'abc-1');
    expect(a.name, tricky.name);
    expect(a.venue, 'Taj Hall, Delhi');
    expect(a.invitedBy, 'Mr. & Mrs. Sharma');
    expect(a.hour, 18);
    expect(a.minute, 30);
    expect(a.reminderLead, ReminderLead.both);
    final b = back.events[1];
    expect(b.hasTime, isFalse);
    expect(b.address, isNull);
    expect(b.invitedBy, isNull);
    expect(b.date, DateTime(2027, 1, 2));
  });

  test('CSV import tolerates Excel line endings and rejects other files', () {
    const text =
        'id,event_name,date,time,venue\r\nx1,Haldi,2026-12-04,10:00,Villa\r\n,,,\r\nx2,Bad,not-a-date,,\r\n';
    final r = CsvBackup.decode(text);
    expect(r.events.single.name, 'Haldi');
    expect(r.skipped, 1);
    expect(() => CsvBackup.decode('a,b\n1,2'), throwsFormatException);
  });

  test('map round trip', () {
    final back = InviteEvent.fromMap(sangeet.toMap());
    expect(back.name, sangeet.name);
    expect(back.date, sangeet.date);
    expect(back.hour, 18);
    expect(back.reminderLead, ReminderLead.morningOf);
  });

  test('multi-invite digest matches the design doc', () {
    final text = DigestBuilder.digest([sangeet, mehendi], defaultEventTemplate);
    expect(
      text.startsWith(
        'Today: Sharma Sangeet, $d, 6 PM, Taj Hall · Verma Mehendi, $d, 4 PM, Green Lawns. Add to calendar: https://calendar.google.com/',
      ),
      isTrue,
    );
  });

  test('tomorrow prefix and on-demand wording', () {
    expect(
      DigestBuilder.digest([sangeet], defaultEventTemplate, prefix: 'Tomorrow'),
      startsWith('Tomorrow: Sharma Sangeet, $d, 6 PM, Taj Hall.'),
    );
    expect(
      DigestBuilder.onDemand(sangeet, defaultEventTemplate),
      startsWith('New invite added: Sharma Sangeet, $d, 6 PM, Taj Hall.'),
    );
  });

  test('template with {calendar_link} does not repeat links', () {
    final text = DigestBuilder.digest([
      sangeet,
    ], '{event_name} {calendar_link}');
    expect('calendar.google.com'.allMatches(text).length, 1);
    expect(text, isNot(contains('Add to calendar')));
  });

  test('calendar link carries date, time and venue', () {
    final link = Uri.parse(DigestBuilder.calendarLink(sangeet));
    expect(link.queryParameters['dates'], '20261205T180000/20261205T210000');
    expect(link.queryParameters['location'], 'Taj Hall');
    expect(link.queryParameters['text'], 'Sharma Sangeet');
  });

  test('message says who the invitation is from', () {
    final e = sangeet.copyWith(invitedBy: 'Sharma family');
    expect(
      DigestBuilder.eventLine(e, defaultEventTemplate),
      'Sharma Sangeet, $d, 6 PM, Taj Hall (invitation from Sharma family)',
    );
    // A template that places {invited_by} itself is not doubled up.
    final custom = DigestBuilder.eventLine(
      e,
      '{event_name} by {invited_by} {date}',
    );
    expect(custom, 'Sharma Sangeet by Sharma family $d');
    // Nothing is added when there is no host.
    expect(
      DigestBuilder.eventLine(sangeet, defaultEventTemplate),
      'Sharma Sangeet, $d, 6 PM, Taj Hall',
    );
    final link = Uri.parse(DigestBuilder.calendarLink(e));
    expect(link.queryParameters['details'], 'Invitation from Sharma family');
  });

  test('invited_by survives the database map round trip', () {
    final e = sangeet.copyWith(invitedBy: 'Sharma family');
    expect(InviteEvent.fromMap(e.toMap()).invitedBy, 'Sharma family');
  });

  test('parses a Gemini response', () {
    final inner = jsonEncode({
      'events': [
        {
          'event_name': 'Haldi',
          'date': '2026-12-04',
          'time': '10:30',
          'venue': 'Rose Villa',
          'address': '',
          'invited_by': ' Sharma family ',
        },
        {'event_name': 'Reception', 'date': '2026-12-06', 'venue': 'Taj'},
      ],
    });
    final body = jsonEncode({
      'candidates': [
        {
          'content': {
            'parts': [
              {'text': inner},
            ],
          },
        },
      ],
    });
    final events = GeminiParser.parseResponse(
      body,
      '/x.jpg',
      ReminderLead.both,
    );
    expect(events.length, 2);
    expect(events[0].hour, 10);
    expect(events[0].minute, 30);
    expect(events[0].address, isNull);
    expect(events[0].invitedBy, 'Sharma family');
    expect(events[1].invitedBy, isNull);
    expect(events[1].hasTime, isFalse);
    expect(events[1].reminderLead, ReminderLead.both);
  });

  test('bad Gemini response gives a friendly error', () {
    expect(
      () => GeminiParser.parseResponse('{}', '/x', ReminderLead.both),
      throwsA(isA<ParseException>()),
    );
  });

  test(
    'short links replace long ones; failures fall back to full URL',
    () async {
      SharedPreferences.setMockInitialValues({});
      final full = DigestBuilder.calendarLink(sangeet);
      final ok = UrlShortener(
        client: MockClient(
          (_) async =>
              http.Response('{"shorturl":"https://is.gd/abc123"}', 200),
        ),
      );
      final short = await ok.shortenAll([full]);
      final text = DigestBuilder.digest(
        [sangeet],
        defaultEventTemplate,
        short: short,
      );
      expect(text, endsWith('Add to calendar: https://is.gd/abc123'));
      expect(text.length, lessThan(120));

      SharedPreferences.setMockInitialValues({});
      final down = UrlShortener(
        client: MockClient((_) async => http.Response('', 500)),
      );
      final none = await down.shortenAll([full]);
      expect(none, isEmpty);
      expect(
        DigestBuilder.digest([sangeet], defaultEventTemplate, short: none),
        contains('calendar.google.com'),
      );
    },
  );

  test('two photos are both sent to Gemini in one request', () async {
    final dir = Directory.systemTemp.createTempSync('eventza');
    final a = File('${dir.path}/a.jpg')..writeAsBytesSync([1, 2, 3]);
    final b = File('${dir.path}/b.jpg')..writeAsBytesSync([4, 5, 6]);
    late Map sent;
    final reply = jsonEncode({
      'candidates': [
        {
          'content': {
            'parts': [
              {
                'text': jsonEncode({
                  'events': [
                    {
                      'event_name': 'Haldi',
                      'date': '2026-12-04',
                      'venue': 'Rose Villa',
                      'invited_by': 'Verma family',
                    },
                  ],
                }),
              },
            ],
          },
        },
      ],
    });
    final parser = GeminiParser(
      apiKey: 'k',
      model: 'm',
      client: MockClient((req) async {
        sent = jsonDecode(req.body) as Map;
        return http.Response(reply, 200);
      }),
    );
    final events = await parser.parse([a, b], lead: ReminderLead.morningOf);
    final parts = (sent['contents'][0]['parts'] as List);
    expect(parts.where((p) => (p as Map).containsKey('inline_data')).length, 2);
    expect(parts.first['text'], contains('two photos'));
    expect(events.single.invitedBy, 'Verma family');
    dir.deleteSync(recursive: true);
  });
}
