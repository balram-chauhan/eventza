import 'package:share_plus/share_plus.dart';
import 'package:url_launcher/url_launcher.dart';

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
}
