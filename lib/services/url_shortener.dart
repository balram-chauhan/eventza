import 'dart:convert';

import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';

/// Shortens long Google Calendar URLs with is.gd (free, no key). Falls back to
/// the full URL on any failure, so a message can always be sent.
///
/// Privacy note: the event name, date and venue are inside the URL, so they are
/// sent to is.gd when a link is shortened.
class UrlShortener {
  UrlShortener({http.Client? client}) : _client = client ?? http.Client();
  final http.Client _client;

  static const _prefix = 'short:';

  Future<Map<String, String>> shortenAll(Iterable<String> urls) async {
    final prefs = await SharedPreferences.getInstance();
    final out = <String, String>{};
    for (final url in urls.toSet()) {
      final cached = prefs.getString('$_prefix$url');
      if (cached != null) {
        out[url] = cached;
        continue;
      }
      final short = await _shorten(url);
      if (short != null) {
        out[url] = short;
        await prefs.setString('$_prefix$url', short);
      }
    }
    return out;
  }

  Future<String?> _shorten(String url) async {
    try {
      final res = await _client
          .get(
            Uri.https('is.gd', '/create.php', {'format': 'json', 'url': url}),
          )
          .timeout(const Duration(seconds: 8));
      if (res.statusCode != 200) return null;
      final short = jsonDecode(res.body)['shorturl'] as String?;
      return (short != null && short.startsWith('http')) ? short : null;
    } catch (_) {
      return null;
    }
  }
}
