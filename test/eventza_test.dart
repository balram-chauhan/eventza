import 'dart:convert';

import 'package:eventza/models/invite_event.dart';
import 'package:eventza/models/reminder_lead.dart';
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

  test('map round trip', () {
    final back = InviteEvent.fromMap(sangeet.toMap());
    expect(back.name, sangeet.name);
    expect(back.date, sangeet.date);
    expect(back.hour, 18);
    expect(back.reminderLead, ReminderLead.morningOf);
  });

  test('multi-invite digest matches the design doc', () {
    final text =
        DigestBuilder.digest([sangeet, mehendi], defaultEventTemplate);
    expect(
      text.startsWith(
          'Today: Sharma Sangeet, 6 PM, Taj Hall · Verma Mehendi, 4 PM, Green Lawns. Add to calendar: https://calendar.google.com/'),
      isTrue,
    );
  });

  test('tomorrow prefix and on-demand wording', () {
    expect(DigestBuilder.digest([sangeet], defaultEventTemplate, prefix: 'Tomorrow'),
        startsWith('Tomorrow: Sharma Sangeet, 6 PM, Taj Hall.'));
    expect(DigestBuilder.onDemand(sangeet, defaultEventTemplate),
        startsWith('New invite added: Sharma Sangeet, 6 PM, Taj Hall.'));
  });

  test('template with {calendar_link} does not repeat links', () {
    final text = DigestBuilder.digest([sangeet], '{event_name} {calendar_link}');
    expect('calendar.google.com'.allMatches(text).length, 1);
    expect(text, isNot(contains('Add to calendar')));
  });

  test('calendar link carries date, time and venue', () {
    final link = Uri.parse(DigestBuilder.calendarLink(sangeet));
    expect(link.queryParameters['dates'], '20261205T180000/20261205T210000');
    expect(link.queryParameters['location'], 'Taj Hall');
    expect(link.queryParameters['text'], 'Sharma Sangeet');
  });

  test('parses a Gemini response', () {
    final inner = jsonEncode({
      'events': [
        {
          'event_name': 'Haldi',
          'date': '2026-12-04',
          'time': '10:30',
          'venue': 'Rose Villa',
          'address': ''
        },
        {'event_name': 'Reception', 'date': '2026-12-06', 'venue': 'Taj'},
      ]
    });
    final body = jsonEncode({
      'candidates': [
        {
          'content': {
            'parts': [
              {'text': inner}
            ]
          }
        }
      ]
    });
    final events =
        GeminiParser.parseResponse(body, '/x.jpg', ReminderLead.both);
    expect(events.length, 2);
    expect(events[0].hour, 10);
    expect(events[0].minute, 30);
    expect(events[0].address, isNull);
    expect(events[1].hasTime, isFalse);
    expect(events[1].reminderLead, ReminderLead.both);
  });

  test('bad Gemini response gives a friendly error', () {
    expect(() => GeminiParser.parseResponse('{}', '/x', ReminderLead.both),
        throwsA(isA<ParseException>()));
  });

  test('short links replace long ones; failures fall back to full URL', () async {
    SharedPreferences.setMockInitialValues({});
    final full = DigestBuilder.calendarLink(sangeet);
    final ok = UrlShortener(
        client: MockClient((_) async =>
            http.Response('{"shorturl":"https://is.gd/abc123"}', 200)));
    final short = await ok.shortenAll([full]);
    final text = DigestBuilder.digest([sangeet], defaultEventTemplate, short: short);
    expect(text, endsWith('Add to calendar: https://is.gd/abc123'));
    expect(text.length, lessThan(120));

    SharedPreferences.setMockInitialValues({});
    final down = UrlShortener(client: MockClient((_) async => http.Response('', 500)));
    final none = await down.shortenAll([full]);
    expect(none, isEmpty);
    expect(DigestBuilder.digest([sangeet], defaultEventTemplate, short: none),
        contains('calendar.google.com'));
  });
}
