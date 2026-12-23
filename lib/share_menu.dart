import 'dart:io';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import 'gist.dart';
import 'notes.dart';

enum _Share { text, file, gist }

class ShareMenu extends StatelessWidget {
  const ShareMenu({
    super.key,
    required this.note,
    required this.endpoint,
    required this.onFile,
    this.onText,
    this.copyText = false,
  });
  final Note note;
  final String endpoint;
  final VoidCallback onFile;
  final VoidCallback? onText;
  final bool copyText;

  @override
  Widget build(BuildContext context) => PopupMenuButton<_Share>(
    tooltip: 'Share a copy',
    icon: const Icon(Icons.share_outlined),
    itemBuilder: (_) => [
      if (onText != null)
        PopupMenuItem(
          value: _Share.text,
          child: Text(copyText ? 'Copy text' : 'Share text'),
        ),
      const PopupMenuItem(value: _Share.file, child: Text('Share .md file')),
      const PopupMenuItem(value: _Share.gist, child: Text('Share via Gist')),
    ],
    onSelected: (choice) {
      switch (choice) {
        case _Share.text:
          onText!();
        case _Share.file:
          onFile();
        case _Share.gist:
          showDialog<void>(
            context: context,
            barrierDismissible: false,
            builder: (_) => _GistDialog(note, endpoint),
          );
      }
    },
  );
}

Future<String?> editGistUrl(BuildContext context, String current) async {
  final form = GlobalKey<FormFieldState<String>>();
  var url = current;
  return showDialog<String>(
    context: context,
    builder: (ctx) => AlertDialog(
      title: const Text('Gist API URL'),
      scrollable: true,
      content: TextFormField(
        key: form,
        initialValue: current,
        keyboardType: TextInputType.url,
        autocorrect: false,
        decoration: const InputDecoration(
          helperText: 'HTTPS endpoint for creating Gists',
        ),
        onChanged: (value) => url = value.trim(),
        validator: (value) => gistUri(value!.trim()) == null
            ? 'Use HTTPS without credentials, query or fragment.'
            : null,
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(ctx, defaultGistUrl),
          child: const Text('Reset'),
        ),
        TextButton(
          onPressed: () => Navigator.pop(ctx),
          child: const Text('Cancel'),
        ),
        FilledButton(
          onPressed: () {
            if (form.currentState!.validate()) {
              Navigator.pop(ctx, gistUri(url).toString());
            }
          },
          child: const Text('Save'),
        ),
      ],
    ),
  );
}

class _GistDialog extends StatefulWidget {
  const _GistDialog(this.note, this.endpoint);
  final Note note;
  final String endpoint;

  @override
  State<_GistDialog> createState() => _GistDialogState();
}

class _GistDialogState extends State<_GistDialog> {
  final token = TextEditingController();
  bool busy = false;
  String? error;
  Uri? link;

  @override
  void dispose() {
    token.dispose();
    super.dispose();
  }

  Future<void> publish() async {
    if (busy || token.text.trim().isEmpty) return;
    setState(() {
      busy = true;
      error = null;
    });
    try {
      link = await createGist(widget.endpoint, widget.note, token.text);
    } on HttpException catch (e) {
      error = e.message;
    } catch (_) {
      error =
          'Could not confirm publication. Check your Gists before retrying.';
    } finally {
      if (mounted) {
        token.clear();
        setState(() => busy = false);
      }
    }
  }

  @override
  Widget build(BuildContext context) => PopScope(
    canPop: !busy,
    child: AlertDialog(
      scrollable: true,
      title: Text(link == null ? 'Share via Gist' : 'Gist created'),
      content: link != null
          ? SelectableText(link.toString())
          : Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  widget.note.filename.split('/').last,
                  style: Theme.of(context).textTheme.titleMedium,
                ),
                const SizedBox(height: 8),
                const Text(
                  'Anyone with the link can read this unlisted copy. Only send your note and token to a trusted server.',
                ),
                const SizedBox(height: 8),
                Text(
                  widget.endpoint,
                  style: TextStyle(
                    color: Theme.of(context).colorScheme.primary,
                  ),
                ),
                TextField(
                  controller: token,
                  obscureText: true,
                  autocorrect: false,
                  enableSuggestions: false,
                  enabled: !busy,
                  onChanged: (_) => setState(() {}),
                  decoration: const InputDecoration(
                    labelText: 'Access token',
                    helperText: 'Requires Gists write access. Not saved.',
                    helperMaxLines: 2,
                  ),
                ),
                if (error != null)
                  Text(
                    error!,
                    style: TextStyle(
                      color: Theme.of(context).colorScheme.error,
                    ),
                  ),
              ],
            ),
      actions: [
        TextButton(
          onPressed: busy ? null : () => Navigator.pop(context),
          child: Text(link == null ? 'Cancel' : 'Close'),
        ),
        if (link == null)
          FilledButton(
            onPressed: busy || token.text.trim().isEmpty ? null : publish,
            child: Text(busy ? 'Creating…' : 'Create Gist'),
          )
        else
          FilledButton(
            onPressed: () async {
              await Clipboard.setData(ClipboardData(text: link.toString()));
              if (context.mounted) Navigator.pop(context);
            },
            child: const Text('Copy link'),
          ),
      ],
    ),
  );
}
