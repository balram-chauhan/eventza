import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:http/http.dart' as http;
import 'package:uuid/uuid.dart';

import '../models/invite_event.dart';
import '../models/reminder_lead.dart';

class ParseException implements Exception {
  ParseException(this.message);
  final String message;
  @override
  String toString() => message;
}

/// Build-time proxy config (`--dart-define=EVENTZA_API_URL=... EVENTZA_APP_TOKEN=...`).
/// When set, the Gemini key lives on the proxy and phones never need one.
const proxyUrl = String.fromEnvironment('EVENTZA_API_URL');
const proxyToken = String.fromEnvironment('EVENTZA_APP_TOKEN');
bool get usesProxy => proxyUrl.isNotEmpty;

/// Reads an invite with Gemini: through the proxy when configured, otherwise
/// directly with a developer-supplied key.
class GeminiParser {
  GeminiParser({this.apiKey, required this.model, http.Client? client})
    : _client = client ?? http.Client();

  final String? apiKey;
  final String model;
  final http.Client _client;

  static const _schema = {
    'type': 'OBJECT',
    'properties': {
      'events': {
        'type': 'ARRAY',
        'items': {
          'type': 'OBJECT',
          'properties': {
            'event_name': {'type': 'STRING'},
            'date': {'type': 'STRING', 'description': 'YYYY-MM-DD'},
            'time': {
              'type': 'STRING',
              'description': 'HH:mm 24-hour, empty if not stated',
            },
            'venue': {'type': 'STRING'},
            'address': {'type': 'STRING'},
            'invited_by': {
              'type': 'STRING',
              'description':
                  'Host/family the invitation is from, e.g. Sharma family',
            },
          },
          'required': ['event_name', 'date', 'venue'],
        },
      },
    },
    'required': ['events'],
  };

  Future<List<InviteEvent>> parse(
    List<File> images, {
    required ReminderLead lead,
    DateTime? today,
  }) async {
    final now = today ?? DateTime.now();
    final two = images.length > 1;
    final prompt =
        'You are given ${two ? 'two photos' : 'one photo'} of the same '
        'invitation${two ? ' (e.g. front and back, or two pages): combine them' : ''}. '
        'It may be e.g. a wedding with '
        'several ceremonies such as haldi, mehendi, sangeet, wedding, '
        'reception). Extract EVERY separate event as its own entry with name '
        '(include the family/host name if shown, e.g. "Sharma Sangeet"), '
        'date, 24-hour time, venue and street address if present. Today is '
        '${now.toIso8601String().substring(0, 10)}; if the year is missing, '
        'choose the next upcoming occurrence. Leave time empty if not stated. '
        'Also fill invited_by with the host or family the invitation is from, '
        'exactly as shown (e.g. "Sharma family", "Mr. & Mrs. Verma"); use the '
        'same value for every event unless different hosts are shown, and '
        'leave it empty if not shown. Return only JSON.';

    final uri = usesProxy
        ? Uri.parse(proxyUrl)
        : Uri.https(
            'generativelanguage.googleapis.com',
            '/v1beta/models/$model:generateContent',
          );
    final payload = jsonEncode({
      'contents': [
        {
          'parts': [
            {'text': prompt},
            for (final image in images)
              {
                'inline_data': {
                  'mime_type': _mime(image.path),
                  'data': base64Encode(await image.readAsBytes()),
                },
              },
          ],
        },
      ],
      'generationConfig': {
        'responseMimeType': 'application/json',
        'responseSchema': _schema,
        'temperature': 0,
      },
    });
    final headers = {
      'Content-Type': 'application/json',
      if (usesProxy) 'x-eventza-token': proxyToken,
      if (!usesProxy) 'x-goog-api-key': apiKey ?? '',
    };

    // Gemini is often briefly overloaded (503/429). Retry those quickly; retry a
    // timeout only once so a scan never hangs for minutes.
    const retryStatuses = {429, 500, 502, 503, 504};
    http.Response? res;
    var timeouts = 0;
    for (var attempt = 1; attempt <= 3; attempt++) {
      try {
        res = await _client
            .post(uri, headers: headers, body: payload)
            .timeout(const Duration(seconds: 50));
      } on TimeoutException {
        if (++timeouts >= 2) {
          throw ParseException(
            'Gemini is taking too long right now. Please try again in a minute.',
          );
        }
        continue;
      } on SocketException {
        throw ParseException('No internet connection. Try again online.');
      }
      if (!retryStatuses.contains(res.statusCode)) break;
      if (attempt < 3) {
        await Future<void>.delayed(Duration(seconds: 2 * attempt));
      }
    }
    if (res == null) {
      throw ParseException('Gemini did not respond. Please try again.');
    }

    if (res.statusCode != 200) {
      var detail = '';
      try {
        detail = (jsonDecode(res.body)['error']['message'] as String?) ?? '';
      } catch (_) {}
      if (res.statusCode == 503 || res.statusCode == 429) {
        throw ParseException(
          'Gemini is busy right now (${res.statusCode}). Please try again in a minute.',
        );
      }
      throw ParseException('Gemini error ${res.statusCode}. $detail'.trim());
    }
    return parseResponse(res.body, images.first.path, lead);
  }

  /// Visible for testing.
  static List<InviteEvent> parseResponse(
    String body,
    String imagePath,
    ReminderLead lead,
  ) {
    try {
      final text =
          jsonDecode(body)['candidates'][0]['content']['parts'][0]['text']
              as String;
      final list = (jsonDecode(text)['events'] as List).cast<Map>();
      const uuid = Uuid();
      return [
        for (final m in list)
          () {
            final d = DateTime.parse(m['date'] as String);
            final t = (m['time'] as String?)?.trim() ?? '';
            final parts = RegExp(r'^(\d{1,2}):(\d{2})').firstMatch(t);
            return InviteEvent(
              id: uuid.v4(),
              name: (m['event_name'] as String).trim(),
              date: DateTime(d.year, d.month, d.day),
              hour: parts == null ? null : int.parse(parts.group(1)!),
              minute: parts == null ? null : int.parse(parts.group(2)!),
              venue: ((m['venue'] as String?) ?? '').trim(),
              address: ((m['address'] as String?) ?? '').trim().isEmpty
                  ? null
                  : (m['address'] as String).trim(),
              invitedBy: _clean(m['invited_by']),
              sourceImage: imagePath,
              reminderLead: lead,
            );
          }(),
      ];
    } catch (_) {
      throw ParseException(
        'Could not read any events from that image. Try a clearer photo.',
      );
    }
  }

  static String? _clean(Object? v) {
    final t = (v as String?)?.trim() ?? '';
    return t.isEmpty ? null : t;
  }

  static String _mime(String path) {
    final l = path.toLowerCase();
    if (l.endsWith('.png')) return 'image/png';
    if (l.endsWith('.webp')) return 'image/webp';
    if (l.endsWith('.heic')) return 'image/heic';
    return 'image/jpeg';
  }
}
