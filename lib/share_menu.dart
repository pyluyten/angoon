import 'dart:io';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import 'gist.dart';
import 'gist_store.dart';
import 'notes.dart';

enum _Share { text, file, gist }

class ShareMenu extends StatelessWidget {
  const ShareMenu({
    super.key,
    required this.note,
    required this.endpoint,
    required this.onFile,
    this.store,
    this.onText,
    this.copyText = false,
  });
  final GistStore? store;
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
            builder: (_) => _GistDialog(note, endpoint, store),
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
  const _GistDialog(this.note, this.endpoint, this.store);
  final GistStore? store;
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
  bool remember = false;
  String? saved;
  bool loading = false;

  @override
  void initState() {
    super.initState();
    if (widget.store != null) loadToken();
  }

  Future<void> loadToken() async {
    loading = true;
    String? value;
    try {
      value = await widget.store!.read(widget.endpoint);
    } catch (_) {
      // A locked or unavailable keyring must not prevent one-time sharing.
    }
    if (mounted) {
      setState(() {
        saved = value;
        loading = false;
      });
    }
  }

  @override
  void dispose() {
    token.dispose();
    super.dispose();
  }

  Future<void> publish() async {
    final value = saved ?? token.text.trim();
    if (busy || loading || value.isEmpty) return;
    setState(() {
      busy = true;
      error = null;
    });
    try {
      link = await createGist(widget.endpoint, widget.note, value);
      if (remember && saved == null) {
        try {
          await widget.store!.save(widget.endpoint, value);
        } catch (_) {
          error = 'Gist created, but the token could not be saved.';
        }
      }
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
          ? Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                SelectableText(link.toString()),
                if (error != null) Text(error!),
              ],
            )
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
                if (loading)
                  const LinearProgressIndicator()
                else if (saved != null)
                  ListTile(
                    contentPadding: EdgeInsets.zero,
                    title: const Text('Using saved token'),
                    trailing: TextButton(
                      onPressed: busy
                          ? null
                          : () => setState(() => saved = null),
                      child: const Text('Change'),
                    ),
                  )
                else ...[
                  TextField(
                    controller: token,
                    obscureText: true,
                    autocorrect: false,
                    enableSuggestions: false,
                    enabled: !busy,
                    onChanged: (_) => setState(() {}),
                    decoration: const InputDecoration(
                      labelText: 'Access token',
                      helperText: 'Requires Gists write access.',
                      helperMaxLines: 2,
                    ),
                  ),
                  if (widget.store != null)
                    CheckboxListTile(
                      contentPadding: EdgeInsets.zero,
                      title: const Text('Remember token'),
                      subtitle: const Text(
                        'Replace any saved Gist token on this device after sharing.',
                      ),
                      value: remember,
                      onChanged: busy
                          ? null
                          : (value) => setState(() => remember = value!),
                    ),
                ],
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
            onPressed:
                busy || loading || (saved == null && token.text.trim().isEmpty)
                ? null
                : publish,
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

Future<void> manageGistToken(
  BuildContext context,
  String endpoint,
  GistStore store,
) => showDialog<void>(
  context: context,
  barrierDismissible: false,
  builder: (_) => _TokenSettings(endpoint, store),
);

class _TokenSettings extends StatefulWidget {
  const _TokenSettings(this.endpoint, this.store);
  final String endpoint;
  final GistStore store;
  @override
  State<_TokenSettings> createState() => _TokenSettingsState();
}

class _TokenSettingsState extends State<_TokenSettings> {
  final token = TextEditingController();
  bool busy = false;
  String? error;

  @override
  void dispose() {
    token.dispose();
    super.dispose();
  }

  Future<void> change({required bool forget}) async {
    if (busy) return;
    setState(() => busy = true);
    try {
      if (forget) {
        await widget.store.forget();
      } else {
        await widget.store.save(widget.endpoint, token.text);
      }
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            forget
                ? 'Gist token forgotten.'
                : 'Gist token saved on this device.',
          ),
        ),
      );
      Navigator.pop(context);
    } catch (_) {
      if (mounted) {
        setState(() {
          busy = false;
          error = forget
              ? 'No token found or secure storage unavailable.'
              : 'Could not save token. Check secure storage.';
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) => PopScope(
    canPop: !busy,
    child: AlertDialog(
      title: const Text('Gist access token'),
      scrollable: true,
      content: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(widget.endpoint),
          const SizedBox(height: 12),
          const Text(
            'Only one token is stored on this device. Saving replaces the previous token. Forget removes it even if the API URL has changed.',
          ),
          TextField(
            controller: token,
            obscureText: true,
            autocorrect: false,
            enableSuggestions: false,
            enabled: !busy,
            onChanged: (_) => setState(() {}),
            decoration: const InputDecoration(labelText: 'Access token'),
          ),
          if (error != null)
            Text(
              error!,
              style: TextStyle(color: Theme.of(context).colorScheme.error),
            ),
        ],
      ),
      actions: [
        TextButton(
          onPressed: busy ? null : () => change(forget: true),
          child: const Text('Forget token'),
        ),
        TextButton(
          onPressed: busy ? null : () => Navigator.pop(context),
          child: const Text('Cancel'),
        ),
        FilledButton(
          onPressed: busy || token.text.trim().isEmpty
              ? null
              : () => change(forget: false),
          child: const Text('Remember token'),
        ),
      ],
    ),
  );
}
