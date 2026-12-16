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

  Future<void> loadKey() => run('Lecture de la clé…', () async {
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

  Future<void> browse(Uri uri) => run('Ouverture du navigateur…', () async {
    if (!await launchUrl(uri, mode: LaunchMode.externalApplication)) {
      throw StateError('Impossible d’ouvrir le navigateur.');
    }
  });

  Future<void> clone() async {
    final url = hosting == null
        ? address.text.trim()
        : hosting!.project(project.text)?.address ?? '';
    final ref = branch.text.trim();
    if (url.isEmpty) {
      setState(() => error = 'Saisis une adresse SSH.');
      return;
    }
    await run('Connexion SSH et clonage…', () async {
      final host = await widget.engine.clone(url, ref);
      if (!mounted) return;
      if (host != null) {
        final accepted = await showDialog<bool>(
          context: context,
          builder: (context) => AlertDialog(
            title: const Text('Vérifier le serveur SSH'),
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
                  'Compare cette empreinte avec celle publiée par ton hébergeur ou fournie par l’administrateur. Confirme seulement si elles correspondent.',
                ),
              ],
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(context, false),
                child: const Text('Annuler'),
              ),
              FilledButton(
                onPressed: () => Navigator.pop(context, true),
                child: const Text('Confirmer et cloner'),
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
        if (pending != null) throw StateError('Serveur non confirmé');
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
          title: Text(widget.existing ? 'Assistant Git' : 'Cloner un dépôt'),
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
                  'Ce dépôt est déjà cloné. Tu peux copier la clé publique ou ouvrir les réglages du projet. Le dépôt actuel reste en place.',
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
                '1. Autoriser cet appareil',
                style: theme.textTheme.titleLarge,
              ),
              const SizedBox(height: 12),
              Text(
                demo
                    ? 'Essai local sur cet ordinateur. La clé de session sera autorisée automatiquement et le carnet supprimé à la fermeture du laboratoire.'
                    : 'Ajoute cette clé publique au dépôt chez ton hébergeur. La lecture suffit pour cloner. Pour envoyer des modifications, autorise aussi l’écriture.',
              ),
              const SizedBox(height: 12),
              if (!loaded && !busy)
                OutlinedButton(
                  onPressed: loadKey,
                  child: const Text('Réessayer'),
                ),
              if (loaded && publicKey == null)
                FilledButton.tonalIcon(
                  icon: const Icon(Icons.key),
                  label: const Text('Générer une clé Ed25519'),
                  onPressed: busy
                      ? null
                      : () => run('Création de la clé…', () async {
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
                  label: const Text('Copier la clé publique'),
                  onPressed: busy
                      ? null
                      : () async {
                          await Clipboard.setData(
                            ClipboardData(text: publicKey!),
                          );
                          if (context.mounted) {
                            ScaffoldMessenger.of(context).showSnackBar(
                              const SnackBar(
                                content: Text('Clé publique copiée'),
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
                      ? '2. Réglages du dépôt'
                      : '2. Choisir le dépôt',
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
                        ? 'Propriétaire / dépôt'
                        : 'Groupe ou compte / projet',
                    hintText: 'alice/mes-notes',
                    helperText:
                        'Ou colle le lien du dépôt sur ${hosting!.host}',
                    helperMaxLines: 2,
                    errorText: target == null && project.text.isNotEmpty
                        ? 'Format attendu : alice/mes-notes'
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
                        label: const Text('Créer sur le site'),
                      ),
                    TextButton.icon(
                      onPressed: busy || target == null
                          ? null
                          : () => browse(target.settingsUrl),
                      icon: const Icon(Icons.key, size: 16),
                      label: const Text('Ouvrir les clés de déploiement'),
                    ),
                  ],
                ),
                Text(
                  'Sur ${hosting!.label}, ouvre Deploy keys, colle la clé publique et valide.'
                  '${widget.existing ? '' : ' Pour un nouveau dépôt, ajoute un premier fichier Markdown.'}',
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
                    labelText: 'Adresse SSH',
                    hintText: 'git@serveur:groupe/notes.git',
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
                    labelText: 'Branche (facultatif)',
                    hintText: 'Branche par défaut',
                    border: OutlineInputBorder(),
                  ),
                ),
                const SizedBox(height: 16),
                Text(
                  widget.laboratory
                      ? 'Les modifications restent dans le profil Linux. Aucune synchronisation automatique.'
                      : 'Les notes seront stockées sur cet appareil dans l’espace privé d’Angoon. Aucune synchronisation automatique.',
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
                  label: const Text('Cloner'),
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
