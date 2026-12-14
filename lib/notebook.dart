import 'package:material_ui/material_ui.dart';

import 'clone_page.dart';
import 'git_engine.dart';
import 'notes.dart';
import 'reader.dart';

class Notebook extends StatefulWidget {
  const Notebook({super.key, this.previewNotes, this.previewCloned = false});
  final List<Note>? previewNotes;
  final bool previewCloned;
  @override
  State<Notebook> createState() => _NotebookState();
}

class _NotebookState extends State<Notebook> {
  late final GitEngine engine = AndroidGitEngine();
  bool cloned = false;
  late Future<List<Note>> notes = load();

  Future<List<Note>> load() async {
    final preview = widget.previewNotes;
    if (preview != null) {
      cloned = widget.previewCloned;
      return preview;
    }
    final directory = await engine.notebook();
    cloned = directory != null;
    return directory == null ? loadDemoNotes() : loadRepositoryNotes(directory);
  }

  Future<void> openClone() async {
    final done = await Navigator.push<bool>(
      context,
      MaterialPageRoute(builder: (_) => ClonePage(engine)),
    );
    if (mounted && done == true) {
      search.clear();
      setState(() {
        cloned = true;
        notes = load();
      });
    }
  }

  final search = TextEditingController();

  @override
  void dispose() {
    search.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final text = Theme.of(context).textTheme;
    return Scaffold(
      appBar: AppBar(
        title: const Text('Angoon'),
        leading: Icon(Icons.auto_stories_outlined, color: colors.primary),
        titleSpacing: 0,
        actions: [
          if (widget.previewNotes == null)
            FutureBuilder<List<Note>>(
              future: notes,
              builder: (_, snapshot) =>
                  snapshot.connectionState == ConnectionState.done && !cloned
                  ? TextButton.icon(
                      onPressed: openClone,
                      icon: const Icon(Icons.download),
                      label: const Text('Cloner'),
                    )
                  : const SizedBox.shrink(),
            ),
        ],
      ),
      body: SafeArea(
        child: FutureBuilder<List<Note>>(
          future: notes,
          builder: (context, snapshot) {
            if (snapshot.hasError) {
              return const Center(
                child: Text('Impossible de charger les notes.'),
              );
            }
            if (!snapshot.hasData) {
              return const Center(child: CircularProgressIndicator());
            }
            final results = snapshot.requireData
                .where((note) => note.matches(search.text))
                .toList();
            return Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 16,
                    vertical: 8,
                  ),
                  child: TextField(
                    controller: search,
                    onChanged: (_) => setState(() {}),
                    decoration: InputDecoration(
                      filled: true,
                      fillColor: colors.surfaceContainerHigh,
                      border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(26),
                        borderSide: BorderSide.none,
                      ),
                      prefixIcon: const Icon(Icons.search),
                      hintText: 'Rechercher dans les notes',
                      suffixIcon: search.text.isEmpty
                          ? null
                          : IconButton(
                              tooltip: 'Effacer',
                              icon: const Icon(Icons.close),
                              onPressed: () => setState(search.clear),
                            ),
                    ),
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(20, 14, 20, 6),
                  child: Text(
                    '${cloned ? 'Dépôt Git' : 'Carnet local'}  ·  ${results.length} note${results.length == 1 ? '' : 's'}',
                    style: text.labelLarge?.copyWith(color: colors.primary),
                  ),
                ),
                Expanded(
                  child: results.isEmpty
                      ? const Center(child: Text('Aucune note trouvée'))
                      : ListView.separated(
                          keyboardDismissBehavior:
                              ScrollViewKeyboardDismissBehavior.onDrag,
                          itemCount: results.length,
                          separatorBuilder: (_, _) => const Divider(
                            indent: 20,
                            endIndent: 20,
                            height: 1,
                          ),
                          itemBuilder: (context, i) {
                            final note = results[i];
                            return ListTile(
                              contentPadding: const EdgeInsets.symmetric(
                                horizontal: 20,
                                vertical: 6,
                              ),
                              title: Text(
                                note.title,
                                style: text.titleMedium?.copyWith(
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                              subtitle: Text(
                                note.body.replaceAll(RegExp(r'\s+'), ' '),
                                maxLines: 2,
                                overflow: TextOverflow.ellipsis,
                              ),
                              trailing: Icon(
                                Icons.chevron_right,
                                color: colors.outline,
                              ),
                              onTap: () {
                                FocusScope.of(context).unfocus();
                                Navigator.push(
                                  context,
                                  MaterialPageRoute<void>(
                                    builder: (_) => Reader(note),
                                  ),
                                );
                              },
                            );
                          },
                        ),
                ),
              ],
            );
          },
        ),
      ),
    );
  }
}
