import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import 'package:url_launcher/url_launcher.dart';

import 'git_engine.dart';
import 'hosting.dart';

class ClonePage extends StatefulWidget {
  final GitEngine engine;
  final bool laboratory;
  final bool existing;
  final String? bookName;
  final String? demoUrl;
  const ClonePage(
    this.engine, {
    super.key,
    this.laboratory = false,
    this.existing = false,
    this.bookName,
    this.demoUrl,
  });
  @override
  State<ClonePage> createState() => _ClonePageState();
}

class _ClonePageState extends State<ClonePage> {
  final address = TextEditingController();
  Hosting? hosting;
  final project = TextEditingController();
  final branch = TextEditingController();
  String? publicKey;
  String? error;
  String? progress;
  bool loaded = false;

  @override
  void initState() {
    super.initState();
    if (widget.demoUrl != null) {
      address.text = widget.demoUrl!;
    } else {
      hosting = Hosting.github;
    }
    loadKey();
  }

  Future<void> loadKey() => run('Reading key…', () async {
    publicKey = await widget.engine.publicKey();
    loaded = true;
  });

  @override
  void dispose() {
    project.dispose();
    address.dispose();
    branch.dispose();
    super.dispose();
  }

  Future<void> run(String label, Future<void> Function() task) async {
    if (progress != null) return;
    setState(() {
      progress = label;
      error = null;
    });
    try {
      await task();
    } catch (e) {
      error = e is PlatformException ? e.message ?? e.code : e.toString();
    } finally {
      if (mounted) setState(() => progress = null);
    }
  }

  Future<void> browse(Uri uri) => run('Opening browser…', () async {
    if (!await launchUrl(uri, mode: LaunchMode.externalApplication)) {
      throw StateError('Could not open the browser.');
    }
  });

  Future<void> clone() async {
    final url = hosting == null
        ? address.text.trim()
        : hosting!.project(project.text)?.address ?? '';
    final ref = branch.text.trim();
    if (url.isEmpty) {
      setState(() => error = 'Enter an SSH address.');
      return;
    }
    await run('Connecting over SSH and cloning…', () async {
      final host = await widget.engine.clone(url, ref);
      if (!mounted) return;
      if (host != null) {
        final accepted = await showDialog<bool>(
          context: context,
          builder: (context) => AlertDialog(
            title: const Text('Verify SSH server'),
            scrollable: true,
            content: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  host.endpoint,
                  style: Theme.of(context).textTheme.titleMedium,
                ),
                const SizedBox(height: 12),
                SelectableText(
                  host.fingerprint,
                  style: const TextStyle(fontFamily: 'monospace'),
                ),
                const SizedBox(height: 12),
                const Text(
                  'Compare this fingerprint with the one published by your hosting provider or supplied by your administrator. Confirm only if they match.',
                ),
              ],
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(context, false),
                child: const Text('Cancel'),
              ),
              FilledButton(
                onPressed: () => Navigator.pop(context, true),
                child: const Text('Confirm and clone'),
              ),
            ],
          ),
        );
        if (accepted != true || !mounted) return;
        final pending = await widget.engine.clone(
          url,
          ref,
          approved: host.fingerprint,
        );
        if (pending != null) throw StateError('Server not verified');
      }
      if (mounted) Navigator.pop(context, true);
    });
  }

  @override
  Widget build(BuildContext context) {
    final busy = progress != null;
    final theme = Theme.of(context);
    final target = hosting?.project(project.text);
    final demo = widget.demoUrl != null;
    final margin = widget.laboratory
        ? ((MediaQuery.sizeOf(context).width - 620) / 2).clamp(
            20.0,
            double.infinity,
          )
        : 20.0;
    return PopScope(
      canPop: !busy,
      child: Scaffold(
        appBar: AppBar(
          title: Text(widget.existing ? 'Git setup' : 'Clone a repository'),
        ),
        body: SafeArea(
          child: ListView(
            padding: EdgeInsets.symmetric(horizontal: margin, vertical: 20),
            children: [
              if (widget.bookName != null)
                Padding(
                  padding: const EdgeInsets.only(bottom: 16),
                  child: Text(
                    widget.bookName!,
                    style: theme.textTheme.titleMedium,
                  ),
                ),
              if (widget.existing) ...[
                const Text(
                  'This repository is already cloned. You can copy the public key or open the project settings. Your local copy will stay in place.',
                ),
                const SizedBox(height: 16),
              ],
              if (!demo) ...[
                SegmentedButton<String>(
                  segments: const [
                    ButtonSegment(value: 'github', label: Text('GitHub')),
                    ButtonSegment(value: 'gitlab', label: Text('GitLab')),
                    ButtonSegment(value: 'manual', label: Text('SSH')),
                  ],
                  selected: {hosting?.name ?? 'manual'},
                  showSelectedIcon: false,
                  onSelectionChanged: busy
                      ? null
                      : (values) => setState(() {
                          hosting = values.first == 'manual'
                              ? null
                              : Hosting.values.byName(values.first);
                          error = null;
                        }),
                ),
                const SizedBox(height: 24),
              ],
              Text(
                '1. Authorize this device',
                style: theme.textTheme.titleLarge,
              ),
              const SizedBox(height: 12),
              Text(
                demo
                    ? 'This demo runs on your computer. Angoon will authorize the session key automatically and delete the notebook when you close the lab.'
                    : 'Add this public key to the repository on your hosting service. Read access is enough to clone. Enable write access to push changes.',
              ),
              const SizedBox(height: 12),
              if (!loaded && !busy)
                OutlinedButton(
                  onPressed: loadKey,
                  child: const Text('Try again'),
                ),
              if (loaded && publicKey == null)
                FilledButton.tonalIcon(
                  icon: const Icon(Icons.key),
                  label: const Text('Generate Ed25519 key'),
                  onPressed: busy
                      ? null
                      : () => run('Generating key…', () async {
                          publicKey = await widget.engine.createKey();
                        }),
                ),
              if (publicKey != null) ...[
                SelectableText(
                  publicKey!,
                  style: const TextStyle(fontFamily: 'monospace', fontSize: 13),
                ),
                OutlinedButton.icon(
                  icon: const Icon(Icons.copy),
                  label: const Text('Copy public key'),
                  onPressed: busy
                      ? null
                      : () async {
                          await Clipboard.setData(
                            ClipboardData(text: publicKey!),
                          );
                          if (context.mounted) {
                            ScaffoldMessenger.of(context).showSnackBar(
                              const SnackBar(
                                content: Text('Public key copied'),
                              ),
                            );
                          }
                        },
                ),
              ],
              if (!widget.existing || hosting != null) ...[
                const SizedBox(height: 28),
                Text(
                  widget.existing
                      ? '2. Repository settings'
                      : '2. Choose a repository',
                  style: theme.textTheme.titleLarge,
                ),
                const SizedBox(height: 16),
              ],
              if (hosting != null) ...[
                TextField(
                  controller: project,
                  autocorrect: false,
                  enableSuggestions: false,
                  keyboardType: TextInputType.url,
                  onChanged: (_) => setState(() {
                    error = null;
                  }),
                  enabled: !busy,
                  decoration: InputDecoration(
                    labelText: hosting == Hosting.github
                        ? 'Owner / repository'
                        : 'Group or account / project',
                    hintText: 'alice/my-notes',
                    helperText:
                        'Or paste the repository URL from ${hosting!.host}',
                    helperMaxLines: 2,
                    errorText: target == null && project.text.isNotEmpty
                        ? 'Expected format: alice/my-notes'
                        : null,
                    border: const OutlineInputBorder(),
                  ),
                ),
                if (target != null)
                  Padding(
                    padding: const EdgeInsets.only(top: 10),
                    child: SelectableText(
                      target.address,
                      style: TextStyle(
                        color: theme.colorScheme.primary,
                        fontFamily: 'monospace',
                      ),
                    ),
                  ),
                Wrap(
                  spacing: 8,
                  children: [
                    if (!widget.existing)
                      TextButton.icon(
                        onPressed: busy
                            ? null
                            : () => browse(hosting!.createUrl),
                        icon: const Icon(Icons.open_in_new, size: 16),
                        label: const Text('Create on website'),
                      ),
                    TextButton.icon(
                      onPressed: busy || target == null
                          ? null
                          : () => browse(target.settingsUrl),
                      icon: const Icon(Icons.key, size: 16),
                      label: const Text('Open deploy keys'),
                    ),
                  ],
                ),
                Text(
                  'On ${hosting!.label}, open Deploy keys, paste the public key and save.'
                  '${widget.existing ? '' : ' For a new repository, add a Markdown file first.'}',
                  style: theme.textTheme.bodySmall,
                ),
              ] else if (!widget.existing)
                TextField(
                  controller: address,
                  readOnly: demo,
                  enabled: !busy,
                  autocorrect: false,
                  enableSuggestions: false,
                  decoration: const InputDecoration(
                    labelText: 'SSH address',
                    hintText: 'git@server:group/notes.git',
                    border: OutlineInputBorder(),
                  ),
                ),
              if (!widget.existing) ...[
                const SizedBox(height: 16),
                TextField(
                  controller: branch,
                  enabled: !busy,
                  autocorrect: false,
                  enableSuggestions: false,
                  decoration: const InputDecoration(
                    labelText: 'Branch (optional)',
                    hintText: 'Default branch',
                    border: OutlineInputBorder(),
                  ),
                ),
                const SizedBox(height: 16),
                Text(
                  widget.laboratory
                      ? 'Changes stay in your Linux profile. Sync is manual.'
                      : 'Angoon stores notes in its private storage on this device. Sync is manual.',
                ),
                const SizedBox(height: 12),
                FilledButton.icon(
                  onPressed:
                      busy ||
                          publicKey == null ||
                          (hosting != null && target == null)
                      ? null
                      : clone,
                  icon: const Icon(Icons.download),
                  label: const Text('Clone'),
                ),
              ],
              if (progress != null) ...[
                const LinearProgressIndicator(),
                Text(progress!),
              ],
              if (error != null)
                SelectableText(
                  error!,
                  style: TextStyle(color: theme.colorScheme.error),
                ),
            ],
          ),
        ),
      ),
    );
  }
}
