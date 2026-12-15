import 'dart:io';

import 'editor.dart';

import 'package:material_ui/material_ui.dart';

import 'clone_page.dart';
import 'git_engine.dart';
import 'note_store.dart';
import 'list_preferences.dart';
import 'main_menu.dart';
import 'notes.dart';
import 'reader.dart';
import 'sync_page.dart';

class Notebook extends StatefulWidget {
  const Notebook({
    super.key,
    this.previewNotes,
    this.previewStore,
    this.previewCloned = false,
    this.previewSettings,
    this.previewSync,
  });
  final NoteStore? previewStore;
  final List<Note>? previewNotes;
  final bool previewCloned;
  final ListPreferences? previewSettings;
  final Future<void> Function()? previewSync;
  @override
  State<Notebook> createState() => _NotebookState();
}

class _NotebookState extends State<Notebook> {
  late final AndroidGitEngine engine = AndroidGitEngine();
  NoteStore? store;
  late final preferences = widget.previewSettings ?? ListPreferences();
  late final Future<void> settings =
      Platform.isAndroid && widget.previewNotes == null
      ? engine.root.then(preferences.load)
      : Future.value();
  void changed() {
    setState(() {});
    savePreferences(context, preferences);
  }

  void switchBook(bool useLocal) {
    if (local == useLocal) return;
    local = useLocal;
    search.clear();
    refresh();
  }

  bool local = false;
  bool hasClone = false;
  bool cloned = false;
  void refresh() {
    if (mounted) {
      setState(() {
        notes = load();
      });
    }
  }

  Future<void> create() async {
    final note = await editNote(context, store!);
    if (!mounted) return;
    if (note != null) search.clear();
    refresh();
  }

  late Future<List<Note>> notes = load();

  Future<List<Note>> load() async {
    await settings;
    final preview = widget.previewNotes;
    if (preview != null) {
      cloned = widget.previewCloned;
      store = widget.previewStore;
      return store == null ? preview : await store!.read();
    }
    final directory = await engine.notebook();
    hasClone = directory != null;
    cloned = hasClone && !local;
    if (!Platform.isAndroid) return loadDemoNotes();
    store = cloned
        ? NoteStore(directory!)
        : await NoteStore.local(await engine.root);
    return store!.read();
  }

  Future<void> openClone() async {
    final done = await Navigator.push<bool>(
      context,
      MaterialPageRoute(builder: (_) => ClonePage(engine)),
    );
    if (mounted && done == true) {
      local = false;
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
    return FutureBuilder<List<Note>>(
      future: notes,
      builder: (context, snapshot) {
        final ready = snapshot.connectionState == ConnectionState.done;
        final preview = widget.previewNotes != null;
        return Scaffold(
          drawer: MainMenu(
            preferences: preferences,
            changed: changed,
            active: cloned ? 'Dépôt Git' : 'Carnet local',
            books: {
              if (!preview || !cloned) 'Carnet local': () => switchBook(true),
              if (hasClone || cloned) 'Dépôt Git': () => switchBook(false),
            },
            clone: ready && !preview && !hasClone ? openClone : null,
          ),
          floatingActionButton: ready && snapshot.hasData && store != null
              ? FloatingActionButton(
                  heroTag: null,
                  tooltip: 'Nouvelle note',
                  shape: const CircleBorder(),
                  onPressed: create,
                  child: const Icon(Icons.add),
                )
              : null,
          body: SafeArea(
            child: Column(
              children: [
                NoteToolbar(
                  search: search,
                  onChanged: (_) => setState(() {}),
                  order: preferences.order,
                  onOrder: (order) {
                    preferences.order = order;
                    changed();
                  },
                  sync:
                      ready &&
                          cloned &&
                          (!preview || widget.previewSync != null)
                      ? () async {
                          await (widget.previewSync?.call() ??
                              showSync(context, engine));
                          refresh();
                        }
                      : null,
                ),
                Expanded(
                  child: Builder(
                    builder: (context) {
                      if (snapshot.hasError) {
                        return const Center(
                          child: Text('Impossible de charger les notes.'),
                        );
                      }
                      if (!snapshot.hasData) {
                        return const Center(child: CircularProgressIndicator());
                      }
                      final results =
                          snapshot.requireData
                              .where((note) => note.matches(search.text))
                              .toList()
                            ..sort(preferences.order.compare);
                      return Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Padding(
                            padding: const EdgeInsets.fromLTRB(20, 14, 20, 6),
                            child: Text(
                              '${cloned ? 'Dépôt Git' : 'Carnet local'}  ·  ${results.length} note${results.length == 1 ? '' : 's'}',
                              style: text.labelLarge?.copyWith(
                                color: colors.primary,
                              ),
                            ),
                          ),
                          Expanded(
                            child: results.isEmpty
                                ? const Center(
                                    child: Text('Aucune note trouvée'),
                                  )
                                : ListView.separated(
                                    key: ValueKey(preferences.order),
                                    padding: const EdgeInsets.only(bottom: 88),
                                    keyboardDismissBehavior:
                                        ScrollViewKeyboardDismissBehavior
                                            .onDrag,
                                    itemCount: results.length,
                                    separatorBuilder: (_, _) => const Divider(
                                      indent: 20,
                                      endIndent: 20,
                                      height: 1,
                                    ),
                                    itemBuilder: (context, i) {
                                      final note = results[i];
                                      return ListTile(
                                        contentPadding:
                                            const EdgeInsets.symmetric(
                                              horizontal: 20,
                                              vertical: 6,
                                            ),
                                        title: Text(
                                          note.title,
                                          style: text.titleMedium?.copyWith(
                                            fontWeight: FontWeight.w600,
                                          ),
                                        ),
                                        subtitle: !preferences.excerpts
                                            ? null
                                            : Text(
                                                note.body.replaceAll(
                                                  RegExp(r'\s+'),
                                                  ' ',
                                                ),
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
                                              builder: (_) => Reader(
                                                note,
                                                store: store,
                                                onChange: refresh,
                                              ),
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
              ],
            ),
          ),
        );
      },
    );
  }
}
