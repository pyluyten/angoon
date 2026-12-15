import 'package:material_ui/material_ui.dart';

import 'git_engine.dart';
import 'markdown_controller.dart';
import 'native/api/git.dart';

class MergePage extends StatefulWidget {
  const MergePage(this.engine, {super.key});
  final MergeEngine engine;
  @override
  State<MergePage> createState() => _MergePageState();
}

class _MergePageState extends State<MergePage> {
  late final Future<MergePlan> preview = widget.engine.preview();
  final choices = <int, MergeChoice>{};
  final drafts = <int, String>{};
  bool applying = false;
  String? error;

  Future<void> apply(MergePlan plan) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Créer le commit de fusion ?'),
        content: Text(
          'Les choix validés et les changements sans conflit seront appliqués à la branche ${plan.branch}. L’envoi se fera ensuite avec GO.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Revoir'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Créer le commit'),
          ),
        ],
      ),
    );
    if (!mounted || confirmed != true) return;
    setState(() {
      applying = true;
      error = null;
    });
    try {
      final result = await widget.engine.apply(plan, [
        for (var i = 0; i < plan.conflicts.length; i++) choices[i]!,
      ]);
      if (mounted) Navigator.pop(context, result);
    } catch (e) {
      if (mounted) {
        setState(() {
          applying = false;
          error = e.toString();
        });
      }
    }
  }

  Future<void> detail(int i, ConflictFile file, bool edit) async {
    final result = await Navigator.push<String>(
      context,
      MaterialPageRoute(
        builder: (_) => _Versions(file, edit: edit, draft: drafts[i]),
      ),
    );
    if (result == null || !mounted) return;
    setState(() {
      drafts[i] = result;
      choices[i] = MergeChoice(path: file.path, side: 'manual', text: result);
    });
  }

  Widget row(int i, ConflictFile file) {
    final both = file.local != null && file.remote != null;
    final info = !file.supported
        ? 'Conflit non pris en charge'
        : file.local == null
        ? 'Supprimée sur cet appareil'
        : file.remote == null
        ? 'Supprimée sur le serveur'
        : file.base == null
        ? 'Créée des deux côtés'
        : 'Modifiée des deux côtés';
    final selected = choices[i]?.side;
    Widget option(String id, String label) => ChoiceChip(
      label: Text(label),
      selected: selected == id,
      onSelected: applying
          ? null
          : (value) {
              if (id == 'manual') {
                detail(i, file, true);
                return;
              }
              setState(() {
                if (value) {
                  choices[i] = MergeChoice(path: file.path, side: id, text: '');
                } else {
                  choices.remove(i);
                }
              });
            },
    );
    return Padding(
      padding: const EdgeInsets.only(bottom: 14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          ListTile(
            contentPadding: EdgeInsets.zero,
            title: Text(
              file.path.split('/').last,
              style: Theme.of(context).textTheme.titleMedium,
            ),
            subtitle: Text(info),
            trailing: const Icon(Icons.chevron_right),
            onTap: applying ? null : () => detail(i, file, false),
          ),
          if (file.supported)
            Wrap(
              spacing: 8,
              children: [
                if (both) ...[
                  option('local', 'Local'),
                  option('remote', 'Distant'),
                  option('manual', 'Fusionner'),
                ] else ...[
                  option(file.local == null ? 'remote' : 'local', 'Conserver'),
                  option(file.local == null ? 'local' : 'remote', 'Supprimer'),
                ],
              ],
            )
          else
            const Text(
              'La fusion est suspendue. Consulte le chemin et les versions pour identifier le problème.',
            ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) => PopScope<SyncStatus>(
    canPop: !applying,
    child: Scaffold(
      appBar: AppBar(title: const Text('Fusion des notes')),
      body: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 680),
            child: FutureBuilder<MergePlan>(
              future: preview,
              builder: (context, snapshot) {
                if (snapshot.hasError) {
                  return Padding(
                    padding: const EdgeInsets.all(20),
                    child: SelectableText(snapshot.error.toString()),
                  );
                }
                if (!snapshot.hasData) return const CircularProgressIndicator();
                final plan = snapshot.requireData;
                final files = plan.conflicts;
                final ready =
                    !applying &&
                    choices.length == files.length &&
                    files.every((f) => f.supported);
                return Column(
                  children: [
                    Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 18,
                        vertical: 10,
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          Text(
                            files.isEmpty
                                ? 'Fusion possible sans conflit'
                                : '${choices.length} / ${files.length} conflits résolus',
                            style: Theme.of(context).textTheme.titleMedium,
                          ),
                          if (files.isNotEmpty) ...[
                            const SizedBox(height: 8),
                            LinearProgressIndicator(
                              value: choices.length / files.length,
                            ),
                            const SizedBox(height: 8),
                            const Text(
                              'Touche un fichier pour comparer les versions.',
                            ),
                          ],
                        ],
                      ),
                    ),
                    Expanded(
                      child: ListView.builder(
                        padding: const EdgeInsets.symmetric(horizontal: 18),
                        itemCount: files.length + 1,
                        itemBuilder: (_, i) {
                          if (i < files.length) return row(i, files[i]);
                          return ExpansionTile(
                            initiallyExpanded: files.isEmpty,
                            title: Text(
                              'Changements distants (${plan.incoming.length})',
                            ),
                            children: [
                              for (final path in plan.incoming)
                                ListTile(title: Text(path)),
                            ],
                          );
                        },
                      ),
                    ),
                    if (error != null)
                      Flexible(
                        child: SingleChildScrollView(
                          padding: const EdgeInsets.all(12),
                          child: SelectableText(
                            error!,
                            style: TextStyle(
                              color: Theme.of(context).colorScheme.error,
                            ),
                          ),
                        ),
                      ),
                    if (applying) const LinearProgressIndicator(),
                    Padding(
                      padding: const EdgeInsets.all(12),
                      child: Row(
                        children: [
                          Expanded(
                            child: OutlinedButton(
                              onPressed: applying
                                  ? null
                                  : () => Navigator.pop(context),
                              child: const Text('Annuler'),
                            ),
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: FilledButton(
                              onPressed: ready ? () => apply(plan) : null,
                              child: const Text('Appliquer'),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                );
              },
            ),
          ),
        ),
      ),
    ),
  );
}

class _Versions extends StatefulWidget {
  const _Versions(this.file, {required this.edit, this.draft});
  final ConflictFile file;
  final bool edit;
  final String? draft;
  @override
  State<_Versions> createState() => _VersionsState();
}

class _VersionsState extends State<_Versions> {
  late final text = MarkdownController(text: widget.draft);
  @override
  void dispose() {
    text.dispose();
    super.dispose();
  }

  Future<void> useVersion(String value) async {
    if (text.text == value) return;
    if (text.text.isNotEmpty) {
      final replace = await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: const Text('Remplacer le brouillon ?'),
          content: const Text(
            'Le texte en cours sera remplacé par cette version.',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('Annuler'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(ctx, true),
              child: const Text('Remplacer'),
            ),
          ],
        ),
      );
      if (!mounted || replace != true) return;
    }
    text.text = value;
  }

  Widget version(String label, String? value, String? other) {
    final theme = Theme.of(context);
    final lines = value?.split('\n') ?? [];
    final comparison = other?.split('\n') ?? [];
    int start = 0, end = 0;
    while (start < lines.length &&
        start < comparison.length &&
        lines[start] == comparison[start]) {
      start++;
    }
    while (end < lines.length - start &&
        end < comparison.length - start &&
        lines[lines.length - 1 - end] ==
            comparison[comparison.length - 1 - end]) {
      end++;
    }
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              label,
              style: theme.textTheme.titleMedium?.copyWith(
                color: theme.colorScheme.primary,
              ),
            ),
            const SizedBox(height: 8),
            if (value == null)
              const Text('Absent')
            else if (value.isEmpty)
              const Text('Fichier vide')
            else
              SelectableText.rich(
                TextSpan(
                  style: const TextStyle(fontFamily: 'monospace'),
                  children: [
                    for (var i = 0; i < lines.length; i++)
                      TextSpan(
                        text: '${lines[i]}${i == lines.length - 1 ? '' : '\n'}',
                        style: i >= start && i < lines.length - end
                            ? TextStyle(
                                backgroundColor:
                                    theme.colorScheme.tertiaryContainer,
                                color: theme.colorScheme.onTertiaryContainer,
                              )
                            : null,
                      ),
                  ],
                ),
              ),
            if (widget.edit && value != null)
              TextButton(
                onPressed: () => useVersion(value),
                child: const Text('Utiliser comme point de départ'),
              ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final f = widget.file;
    return Scaffold(
      appBar: AppBar(
        title: Text(widget.edit ? 'Fusion manuelle' : 'Comparaison'),
      ),
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.all(14),
          children: [
            SelectableText(
              f.path,
              style: Theme.of(context).textTheme.titleMedium,
            ),
            version('Sur cet appareil', f.local, f.remote),
            version('Sur le serveur', f.remote, f.local),
            if (f.base != null) version('Version commune', f.base, f.base),
            if (!widget.edit && widget.draft != null)
              version('Brouillon de fusion', widget.draft, f.local),
            if (widget.edit) ...[
              const SizedBox(height: 14),
              TextField(
                controller: text,
                minLines: 5,
                maxLines: null,
                decoration: const InputDecoration(
                  labelText: 'Résultat Markdown',
                  border: OutlineInputBorder(),
                ),
              ),
              const SizedBox(height: 12),
              ValueListenableBuilder<TextEditingValue>(
                valueListenable: text,
                builder: (context, value, _) => FilledButton(
                  onPressed: value.text.isEmpty
                      ? null
                      : () => Navigator.pop(context, value.text),
                  child: const Text('Valider ce brouillon'),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}
