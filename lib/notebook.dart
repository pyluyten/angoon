import 'desktop_shortcuts.dart';

import 'dart:io';

import 'package:flutter/services.dart';

import 'editor.dart';

import 'package:material_ui/material_ui.dart';

import 'clone_page.dart';
import 'repositories.dart';
import 'repository_actions.dart';
import 'git_engine.dart';
import 'note_store.dart';
import 'note_grid.dart';
import 'note_graph.dart';
import 'note_selection.dart';
import 'list_preferences.dart';
import 'main_menu.dart';
import 'notes.dart';
import 'reader.dart';
import 'notebook_sync.dart';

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
  final SyncEngine? previewSync;
  @override
  State<Notebook> createState() => _NotebookState();
}

class _NotebookState extends State<Notebook>
    with NotebookSync<Notebook>, NoteSelection<Notebook> {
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

  Future<void> create(List<Note> notebook) async {
    final note = await editNote(context, store!, notebook);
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
      refreshSync(cloned ? widget.previewSync : null);
      store = widget.previewStore;
      return store == null ? preview : await store!.read();
    }
    final directory = await books.current.notebook();
    cloned = directory != null && !local;
    refreshSync(cloned ? books.current : null);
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

  Future<void> openNote(Note note, List<Note> notebook) async {
    if (selecting) return toggleNote(note);
    FocusScope.of(context).unfocus();
    final tag = await Navigator.push<String>(
      context,
      MaterialPageRoute<String>(
        builder: (_) => Reader(
          note,
          historyEngine: cloned ? books.current : null,
          gistUrl: preferences.gistUrl,
          gistStore: preferences.gistStore,
          notes: notebook,
          store: store,
          onChange: refresh,
        ),
      ),
    );
    if (mounted && tag != null) setState(() => search.text = tag);
  }

  final search = TextEditingController();

  @override
  void dispose() {
    search.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<List<Note>>(
      future: notes,
      builder: (context, snapshot) {
        final ready = snapshot.connectionState == ConnectionState.done;
        final preview = widget.previewNotes != null;
        return DesktopShortcuts(
          autofocus: true,
          create: !selecting && ready && snapshot.hasData && store != null
              ? () => create(snapshot.requireData)
              : null,
          child: Scaffold(
            drawer: selecting || !ready
                ? null
                : MainMenu(
                    graph: !snapshot.hasData
                        ? null
                        : () async {
                            final note = await openGraph(
                              context,
                              snapshot.requireData,
                            );
                            if (mounted && note != null) {
                              await openNote(note, snapshot.requireData);
                            }
                          },
                    preferences: preferences,
                    changed: changed,
                    active: cloned ? books.active ?? legacyBook : localBook,
                    books: {
                      if (!preview || !cloned)
                        localBook: () => switchBook(true),
                      if (preview && cloned)
                        legacyBook: () => switchBook(false),
                      for (final name in books.names)
                        name: () {
                          books.select(name);
                          showBook();
                        },
                    },
                    repositories: books.names,
                    openFolder: Platform.isWindows
                        ? (name) => openRepositoryFolder(context, books[name])
                        : null,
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
                    onPressed: () => create(snapshot.requireData),
                    child: const Icon(Icons.add),
                  )
                : null,
            body: SafeArea(
              child: Column(
                children: [
                  if (selecting)
                    selectionBar(store!, snapshot.requireData, cloned, refresh)
                  else
                    NoteToolbar(
                      syncPending: syncPending,
                      search: search,
                      onChanged: (_) => setState(() {}),
                      preferences: preferences,
                      changed: changed,
                      sync:
                          ready &&
                              cloned &&
                              (!preview || widget.previewSync != null)
                          ? () async {
                              await openSync(
                                widget.previewSync ?? books.current,
                              );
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
                          return const Center(
                            child: CircularProgressIndicator(),
                          );
                        }
                        final results =
                            snapshot.requireData
                                .where((note) => note.matches(search.text))
                                .toList()
                              ..sort(preferences.order.compare);
                        return NoteResults(
                          lastCommitSeconds: lastCommitSeconds,
                          label: bookLabel(
                            cloned ? books.active ?? legacyBook : localBook,
                          ),
                          results: results,
                          preferences: preferences,
                          selecting: selecting,
                          marked: marked,
                          onTap: (note) => openNote(note, snapshot.requireData),
                          onLongPress: store == null ? null : toggleNote,
                        );
                      },
                    ),
                  ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }
}
