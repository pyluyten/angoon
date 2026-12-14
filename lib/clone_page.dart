import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import 'git_engine.dart';

class ClonePage extends StatefulWidget {
  final GitEngine engine;
  const ClonePage(this.engine, {super.key});
  @override
  State<ClonePage> createState() => _ClonePageState();
}

class _ClonePageState extends State<ClonePage> {
  final address = TextEditingController();
  final branch = TextEditingController();
  String? publicKey;
  String? error;
  String? progress;
  bool loaded = false;

  @override
  void initState() {
    super.initState();
    loadKey();
  }

  Future<void> loadKey() => run('Lecture de la clé…', () async {
    publicKey = await widget.engine.publicKey();
    loaded = true;
  });

  @override
  void dispose() {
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

  Future<void> clone() async {
    final url = address.text.trim();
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
    return PopScope(
      canPop: !busy,
      child: Scaffold(
        appBar: AppBar(title: const Text('Cloner un dépôt')),
        body: SafeArea(
          child: ListView(
            padding: const EdgeInsets.all(20),
            children: [
              Text(
                '1. Autoriser cet appareil',
                style: theme.textTheme.titleLarge,
              ),
              const SizedBox(height: 12),
              const Text(
                'Ajoute cette clé publique au dépôt chez ton hébergeur. Un accès en lecture suffit.',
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
              const SizedBox(height: 28),
              Text('2. Choisir le dépôt', style: theme.textTheme.titleLarge),
              const SizedBox(height: 16),
              TextField(
                controller: address,
                enabled: !busy,
                autocorrect: false,
                enableSuggestions: false,
                decoration: const InputDecoration(
                  labelText: 'Adresse SSH',
                  hintText: 'git@serveur:groupe/notes.git',
                  border: OutlineInputBorder(),
                ),
              ),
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
              const Text(
                'Les notes seront stockées sur cet appareil dans l’espace privé d’Angoon. Aucune synchronisation automatique.',
              ),
              const SizedBox(height: 12),
              FilledButton.icon(
                onPressed: busy || publicKey == null ? null : clone,
                icon: const Icon(Icons.download),
                label: const Text('Cloner'),
              ),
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
