import 'dart:io';

import 'package:flutter/services.dart';

import 'editor.dart';

import 'package:material_ui/material_ui.dart';

import 'clone_page.dart';
import 'repositories.dart';
import 'repository_actions.dart';
import 'git_engine.dart';
import 'note_store.dart';
import 'note_selection.dart';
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

class _NotebookState extends State<Notebook> with NoteSelection<Notebook> {
  late final ChannelGitEngine engine = Platform.isWindows
      ? WindowsGitEngine()
      : AndroidGitEngine();
  late final books = Repositories(engine);
  NoteStore? store;
  late final preferences = widget.previewSettings ?? ListPreferences();
  late final Future<void> settings =
      (Platform.isAndroid || Platform.isWindows) && widget.previewNotes == null
      ? Future.wait([engine.root.then(preferences.load), books.load()])
            .then((_) {})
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
    final directory = await books.current.notebook();
    cloned = directory != null && !local;
    if (!Platform.isAndroid && !Platform.isWindows) return loadDemoNotes();
    store = cloned
        ? NoteStore(directory!)
        : await NoteStore.local(await engine.root);
    if (Platform.isAndroid) {
      try {
        await ChannelGitEngine.storage.invokeMethod<void>('documentsChanged');
      } on PlatformException {
        // A picker refresh failure must not block reading local notes.
      }
    }
    return store!.read();
  }

  Future<void> openClone() async {
    if (await addRepository(context, books) && mounted) showBook();
  }

  void showBook() {
    local = false;
    search.clear();
    refresh();
  }

  Future<void> removeBook(String name) async {
    final wasActive = books.active == name;
    if (await removeRepository(context, books, name) && mounted) {
      if (wasActive && !local) search.clear();
      refresh();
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
          drawer: selecting || !ready
              ? null
              : MainMenu(
                  preferences: preferences,
                  changed: changed,
                  active: cloned ? books.active ?? legacyBook : localBook,
                  books: {
                    if (!preview || !cloned) localBook: () => switchBook(true),
                    if (preview && cloned) legacyBook: () => switchBook(false),
                    for (final name in books.names)
                      name: () {
                        books.select(name);
                        showBook();
                      },
                  },
                  repositories: books.names,
                  assist: ready
                      ? (name) => Navigator.push<bool>(
                          context,
                          MaterialPageRoute(
                            builder: (_) => ClonePage(
                              books[name],
                              existing: true,
                              bookName: bookLabel(name),
                            ),
                          ),
                        )
                      : null,
                  remove: ready ? removeBook : null,
                  clone:
                      ready &&
                          !preview &&
                          (Platform.isAndroid || Platform.isWindows)
                      ? openClone
                      : null,
                ),
          floatingActionButton:
              !selecting && ready && snapshot.hasData && store != null
              ? FloatingActionButton(
                  heroTag: null,
                  tooltip: 'New note',
                  shape: const CircleBorder(),
                  onPressed: create,
                  child: const Icon(Icons.add),
                )
              : null,
          body: SafeArea(
            child: Column(
              children: [
                if (selecting)
                  selectionBar(store!, cloned, refresh)
                else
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
                                showSync(context, books.current));
                            refresh();
                          }
                        : null,
                  ),
                Expanded(
                  child: Builder(
                    builder: (context) {
                      if (snapshot.hasError) {
                        return const Center(
                          child: Text('Could not load notes.'),
                        );
                      }
                      if (!ready || !snapshot.hasData) {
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
                              '${bookLabel(cloned ? books.active ?? legacyBook : localBook)}  ·  ${results.length} note${results.length == 1 ? '' : 's'}',
                              style: text.labelLarge?.copyWith(
                                color: colors.primary,
                              ),
                            ),
                          ),
                          Expanded(
                            child: results.isEmpty
                                ? const Center(child: Text('No notes found'))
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
                                        onLongPress: store == null
                                            ? null
                                            : () => toggleNote(note),
                                        selected: marked(note),
                                        selectedTileColor:
                                            colors.secondaryContainer,
                                        selectedColor:
                                            colors.onSecondaryContainer,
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
                                        trailing: selecting
                                            ? Icon(
                                                marked(note)
                                                    ? Icons.check_circle
                                                    : Icons
                                                          .radio_button_unchecked,
                                              )
                                            : Icon(
                                                Icons.chevron_right,
                                                color: colors.outline,
                                              ),
                                        onTap: selecting
                                            ? () => toggleNote(note)
                                            : () {
                                                FocusScope.of(context)
                                                    .unfocus();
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
