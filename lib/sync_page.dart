import 'merge_page.dart';

import 'package:material_ui/material_ui.dart';

import 'git_engine.dart';
import 'native/api/git.dart' show SyncAction, SyncStatus;

Future<void> showSync(BuildContext context, SyncEngine engine) async {
  await Navigator.push<void>(
    context,
    MaterialPageRoute(builder: (_) => SyncPage(engine)),
  );
}

class SyncPage extends StatefulWidget {
  const SyncPage(this.engine, {super.key});
  final SyncEngine engine;
  @override
  State<SyncPage> createState() => _SyncPageState();
}

class _SyncPageState extends State<SyncPage> {
  SyncStatus? status;
  SyncAction? busy;
  String? error;
  String? result;
  TimeOfDay? checked;
  final message = TextEditingController(text: 'Mise à jour des notes');
  @override
  void initState() {
    super.initState();
    run(SyncAction.fetch);
  }

  @override
  void dispose() {
    message.dispose();
    super.dispose();
  }

  Future<void> resolve() async {
    final merged = await Navigator.push<SyncStatus>(
      context,
      MaterialPageRoute(
        builder: (_) => MergePage(widget.engine as MergeEngine),
      ),
    );
    if (!mounted) return;
    if (merged == null) return;
    setState(() {
      status = merged;
      checked = TimeOfDay.now();
      result =
          'Fusion enregistrée sur cet appareil. Appuie sur GO pour l’envoyer.';
    });
  }

  Future<void> run(SyncAction action) async {
    if (busy != null) return;
    setState(() {
      busy = action;
      error = null;
      result = null;
    });
    try {
      if (action == SyncAction.fetch) {
        final local = await widget.engine.sync(SyncAction.inspect);
        if (!mounted) return;
        setState(() => status = local);
      }
      final updated = await widget.engine.sync(
        action,
        message: message.text.trim(),
        expected: status?.changes ?? const [],
      );
      if (!mounted) return;
      status = updated;
      if (action == SyncAction.commit) {
        result = 'Commit créé sur cet appareil.';
      } else {
        checked = TimeOfDay.now();
        if (action == SyncAction.go) result = 'Synchronisation terminée.';
      }
    } catch (e) {
      if (!mounted) return;
      error = e.toString();
      checked = null;
      try {
        status = await widget.engine.sync(SyncAction.inspect);
      } catch (_) {
        status = null;
      }
    } finally {
      if (mounted) setState(() => busy = null);
    }
  }

  @override
  Widget build(BuildContext context) {
    final s = status;
    final theme = Theme.of(context);
    final waiting = busy != null;
    final retry = error != null;
    final known = checked != null && s?.ahead != null && s?.behind != null;
    final diverged = known && s!.ahead! > 0 && s.behind! > 0;
    final clean = s != null && !s.blocked && s.changes.isEmpty;
    final same = known && s!.ahead == 0 && s.behind == 0;
    final canMerge = diverged && clean && widget.engine is MergeEngine;
    final ready = known && clean && !same && !diverged;
    return PopScope(
      canPop: !waiting,
      child: Scaffold(
        appBar: AppBar(
          title: const Text('Synchronisation'),
          actions: [
            Padding(
              padding: const EdgeInsets.only(right: 12),
              child: FilledButton(
                onPressed: waiting || (!retry && !ready && !canMerge)
                    ? null
                    : canMerge
                    ? resolve
                    : () => run(retry ? SyncAction.fetch : SyncAction.go),
                child: waiting
                    ? const SizedBox.square(
                        dimension: 18,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : Text(
                        retry
                            ? 'Réessayer'
                            : canMerge
                            ? 'Résoudre'
                            : 'GO',
                      ),
              ),
            ),
          ],
        ),
        body: SafeArea(
          child: Align(
            alignment: Alignment.topCenter,
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 650),
              child: ListView(
                padding: const EdgeInsets.all(18),
                children: [
                  if (s != null)
                    ListTile(
                      contentPadding: EdgeInsets.zero,
                      leading: const Icon(Icons.account_tree_outlined),
                      title: Text(s.branch),
                      subtitle: Text(
                        checked == null
                            ? 'Dépôt Git'
                            : 'Vérifié à ${checked!.format(context)}',
                      ),
                      trailing: IconButton(
                        tooltip: 'Actualiser',
                        icon: const Icon(Icons.refresh),
                        onPressed: waiting ? null : () => run(SyncAction.fetch),
                      ),
                    ),
                  if (waiting)
                    Text(switch (busy) {
                      SyncAction.go => 'Synchronisation…',
                      SyncAction.commit => 'Création du commit…',
                      _ => 'Vérification du serveur…',
                    }),
                  if (error != null)
                    SelectableText(
                      error!,
                      style: TextStyle(color: theme.colorScheme.error),
                    ),
                  if (result != null)
                    Text(
                      result!,
                      style: TextStyle(color: theme.colorScheme.primary),
                    ),
                  if (s != null) ...[
                    const SizedBox(height: 16),
                    Text(
                      'Modifications locales',
                      style: theme.textTheme.titleMedium,
                    ),
                    if (s.changes.isEmpty) const Text('Aucun fichier modifié.'),
                    for (final change in s.changes)
                      ListTile(
                        dense: true,
                        contentPadding: EdgeInsets.zero,
                        leading: Icon(switch (change[0]) {
                          '+' => Icons.add,
                          'M' => Icons.edit_outlined,
                          'D' => Icons.delete_outline,
                          _ => Icons.warning_amber,
                        }),
                        title: Text(change.substring(2)),
                        subtitle: change.startsWith('D ')
                            ? const Text('Suppression')
                            : null,
                      ),
                    if (s.blocked)
                      const Text(
                        'Dépôt à vérifier. Seules les notes Markdown ajoutées, modifiées ou supprimées sans conflit peuvent être commitées ici.',
                      ),
                    if (!s.blocked && s.changes.isNotEmpty) ...[
                      TextField(
                        controller: message,
                        enabled: !waiting,
                        onChanged: (_) => setState(() {}),
                        decoration: const InputDecoration(
                          labelText: 'Message du commit',
                        ),
                      ),
                      const SizedBox(height: 12),
                      FilledButton.tonalIcon(
                        onPressed: waiting || message.text.trim().isEmpty
                            ? null
                            : () => run(SyncAction.commit),
                        icon: const Icon(Icons.commit),
                        label: const Text('Créer un commit'),
                      ),
                    ],
                    const Divider(height: 40),
                    Text(
                      'Échanges avec le serveur',
                      style: theme.textTheme.titleMedium,
                    ),
                    if (known) ...[
                      ListTile(
                        leading: const Icon(Icons.arrow_upward),
                        title: Text(
                          '${s.ahead} commit${s.ahead == 1 ? '' : 's'} à envoyer',
                        ),
                      ),
                      ListTile(
                        leading: const Icon(Icons.arrow_downward),
                        title: Text(
                          '${s.behind} commit${s.behind == 1 ? '' : 's'} à récupérer',
                        ),
                      ),
                      if (same && clean) const Text('Tout est synchronisé.'),
                      if (diverged)
                        const Text(
                          'Les historiques ont divergé. Examine la fusion avant de la valider. Aucun fichier remplacé.',
                        ),
                      if (ready)
                        Text(
                          s.ahead! > 0
                              ? 'GO enverra les commits locaux. Une clé autorisée en écriture est nécessaire.'
                              : 'GO mettra les fichiers locaux à jour.',
                        ),
                    ] else if (!waiting)
                      const Text(
                        'État distant inconnu. Vérifie la connexion et la branche de suivi.',
                      ),
                  ],
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
