import 'package:share_plus/share_plus.dart';
import 'package:url_launcher/url_launcher.dart';

import '../models/invite_event.dart';
import 'digest_builder.dart';
import 'url_shortener.dart';

class ShareService {
  /// Opens WhatsApp with [text] pre-filled (wa.me deep link); the user picks
  /// the group and taps send. Falls back to the system share sheet.
  static Future<void> toWhatsApp(String text) async {
    final uri = Uri.parse('https://wa.me/?text=${Uri.encodeComponent(text)}');
    var opened = false;
    try {
      opened = await launchUrl(uri, mode: LaunchMode.externalApplication);
    } catch (_) {}
    if (!opened) {
      await SharePlus.instance.share(ShareParams(text: text));
    }
  }

  /// Shortens the calendar links for [events], builds the message with
  /// [build], and opens WhatsApp with it.
  static Future<void> shareBuilt(
    List<InviteEvent> events,
    String Function(Map<String, String> short) build,
  ) async {
    final short = await UrlShortener().shortenAll(
      DigestBuilder.linksFor(events),
    );
    await toWhatsApp(build(short));
  }
}
