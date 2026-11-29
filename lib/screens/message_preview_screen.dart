import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../models/invite_event.dart';
import '../services/digest_builder.dart';
import '../services/share_service.dart';
import '../services/url_shortener.dart';
import '../theme.dart';

/// Shows the message that will be sent, so it can be read, edited and then
/// shared to WhatsApp with one tap.
class MessagePreviewScreen extends StatefulWidget {
  const MessagePreviewScreen({
    super.key,
    required this.title,
    required this.events,
    required this.build,
  });

  final String title;
  final List<InviteEvent> events;
  final String Function(Map<String, String> short) build;

  @override
  State<MessagePreviewScreen> createState() => _MessagePreviewScreenState();
}

class _MessagePreviewScreenState extends State<MessagePreviewScreen> {
  final _text = TextEditingController();
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final short = await UrlShortener().shortenAll(
      DigestBuilder.linksFor(widget.events),
    );
    if (!mounted) return;
    setState(() {
      _text.text = widget.build(short);
      _loading = false;
    });
  }

  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: Text(widget.title)),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : ListView(
              padding: const EdgeInsets.all(16),
              children: [
                const Text(
                  'This message is ready to send. You can edit it first.',
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: _text,
                  minLines: 5,
                  maxLines: 12,
                  decoration: const InputDecoration(labelText: 'Message'),
                ),
                const SizedBox(height: 16),
                FilledButton.icon(
                  onPressed: () => ShareService.toWhatsApp(_text.text),
                  icon: const Icon(Icons.send),
                  label: const Text('Share on WhatsApp'),
                ),
                const SizedBox(height: 8),
                OutlinedButton.icon(
                  onPressed: () async {
                    final messenger = ScaffoldMessenger.of(context);
                    await Clipboard.setData(ClipboardData(text: _text.text));
                    messenger.showSnackBar(
                      const SnackBar(
                        content: Text('Message copied'),
                        backgroundColor: Brand.green,
                      ),
                    );
                  },
                  icon: const Icon(Icons.copy, color: Brand.teal),
                  label: const Text('Copy message'),
                  style: OutlinedButton.styleFrom(
                    minimumSize: const Size.fromHeight(48),
                  ),
                ),
              ],
            ),
    );
  }
}
