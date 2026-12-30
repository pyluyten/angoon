import 'desktop_shortcuts.dart';
import 'share_menu.dart';
import 'editor.dart';

import 'dart:io';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import 'clone_page.dart';
import 'repositories.dart';
import 'repository_actions.dart';
import 'linux_engine.dart';
import 'note_history.dart';
import 'note_menu.dart';
import 'note_store.dart';
import 'note_grid.dart';
import 'note_graph.dart';
import 'note_selection.dart';
import 'list_preferences.dart';
import 'main_menu.dart';
import 'notes.dart';
import 'reader.dart';
import 'notebook_sync.dart';

enum _Source { samples, clone, folder }

class DesktopNotebook extends StatefulWidget {
  const DesktopNotebook({
    super.key,
    this.environment,
    this.engine,
    this.settings,
  });
  final LinuxGitEngine? engine;
  final ListPreferences? settings;
  final Map<String, String>? environment;
  @override
  State<DesktopNotebook> createState() => _DesktopNotebookState();
}

class _DesktopNotebookState extends State<DesktopNotebook>
    with
        NotebookSync<DesktopNotebook>,
        NoteSelection<DesktopNotebook>,
        WikiNavigation<DesktopNotebook> {
  late final env = widget.environment ?? Platform.environment;
  late final engine = widget.engine ?? LinuxGitEngine.fromEnvironment(env);
  late final preferences = widget.settings ?? ListPreferences();
  void changed() {
    setState(() => notes.sort(preferences.order.compare));
    if (scroll.hasClients) scroll.jumpTo(0);
    savePreferences(context, preferences);
  }

  final search = TextEditingController();
  final focus = FocusNode();
  final shortcuts = FocusNode();
  final scroll = ScrollController();
  _Source source = _Source.samples;
  late final books = Repositories(engine);
  NoteStore? store;
  Future<void> edit([Note? note, bool find = false, int? offset]) async {
    var closed = false;
    final result = await editNote(
      context,
      store!,
      notes,
      note,
      find,
      offset,
      () => closed = true,
    );
    if (!mounted) return;
    if (result != null) {
      if (closed || result.filename != note?.filename) history.clear();
      selected = result.filename;
      if (result.filename != note?.filename && !result.matches(search.text)) {
        search.clear();
      }
      reading = !closed;
    }
    await load();
  }

  Directory? folder;
  Directory? clone;
  String? selected;
  List<Note> notes = [];
  bool loading = false;
  bool reading = false;
  String? error;

  @override
  void initState() {
    super.initState();
    final initial = env['ANGOON_NOTES_DIR'];
    if (initial != null && initial.isNotEmpty) folder = Directory(initial);
    load(initial: true);
  }

  @override
  void dispose() {
    focus.dispose();
    shortcuts.dispose();
    search.dispose();
    scroll.dispose();
    if (widget.engine == null) engine.dispose();
    super.dispose();
  }

  Future<void> load({_Source? target, bool initial = false}) async {
    if (loading) return;
    setState(() {
      loading = true;
      error = null;
    });
    try {
      if (initial && widget.engine == null) {
        await preferences.load(await engine.root);
        await books.load();
      }
      clone = await books.current.notebook();
      if (!mounted) return;
      if (initial) {
        target = folder != null
            ? _Source.folder
            : clone != null
            ? _Source.clone
            : _Source.samples;
      }
      if (target != null) {
        history.clear();
        source = target;
        search.clear();
        selected = switch (source) {
          _Source.samples => 'ideas.md',
          _Source.clone when env['ANGOON_DEMO_URL'] != null => 'welcome.md',
          _ => null,
        };
        notes = [];
        reading = false;
        if (scroll.hasClients) scroll.jumpTo(0);
      }
      store = switch (source) {
        _Source.samples when widget.engine == null => await NoteStore.local(
          await engine.root,
        ),
        _Source.clone when clone != null => NoteStore(clone!),
        _ => null,
      };
      refreshSync(
        source == _Source.clone && clone != null ? books.current : null,
      );
      notes = switch (source) {
        _Source.samples => await (store?.read() ?? loadDemoNotes()),
        _Source.folder => await loadRepositoryNotes(folder!, skipHidden: true),
        _Source.clone =>
          clone == null
              ? throw StateError('The repository has moved.')
              : await loadRepositoryNotes(clone!),
      };
      notes.sort(preferences.order.compare);
    } catch (e) {
      notes = [];
      error = 'Could not read notes.\n$e';
    } finally {
      if (mounted) {
        setState(() {
          loading = false;
        });
      }
    }
  }

  Future<void> share(Note note) async {
    try {
      await const MethodChannel('angoon/linux').invokeMethod<void>('share', {
        'filename': note.filename.split('/').last,
        'markdown': note.markdown,
      });
    } on PlatformException {
      if (mounted) message('Could not share this note.');
    }
  }

  Future<void> openClone() async {
    if (await addRepository(
          context,
          books,
          linux: true,
          demo: env['ANGOON_DEMO_URL'],
        ) &&
        mounted) {
      await load(target: _Source.clone);
    }
  }

  Future<void> removeBook(String name) async {
    final wasActive = source == _Source.clone && books.active == name;
    if (await removeRepository(context, books, name) && mounted) {
      await load(
        target: wasActive
            ? (books.active == null ? _Source.samples : _Source.clone)
            : null,
      );
    }
  }

  void message(String text) => ScaffoldMessenger.of(context)
    ..hideCurrentSnackBar()
    ..showSnackBar(
      SnackBar(content: Text(text), duration: const Duration(seconds: 2)),
    );

  void filter(String value) {
    if (scroll.hasClients) scroll.jumpTo(0);
    setState(() {
      reading = false;
    });
  }

  void follow(Note sourceNote, String target) {
    if (loading) return;
    final origin = store;
    followWikiLink(target, sourceNote, notes, origin, (destination, created) {
      // The user may have switched notebooks while the file was being created.
      if (loading || store != origin) return;
      if (created) {
        setState(() {
          notes = [...notes, destination]..sort(preferences.order.compare);
        });
      }
      if (!reading || selected != sourceNote.filename) return;
      rememberSource(sourceNote);
      select(destination, linked: true);
    });
  }

  void back() {
    setState(() {
      if (history.isEmpty) {
        reading = false;
      } else {
        selected = history.removeLast();
      }
    });
  }

  void select(Note note, {bool linked = false}) {
    if (!linked) history.clear();
    shortcuts.requestFocus();
    setState(() {
      selected = note.filename;
      reading = true;
    });
  }

  @override
  Widget build(BuildContext context) {
    final results = search.text.trim().isEmpty
        ? notes
        : notes.where((n) => n.matches(search.text)).toList();
    final note = reading
        ? notes.where((n) => n.filename == selected).firstOrNull
        : results.firstOrNull;
    final showList = selecting || !reading || note == null;
    return DesktopShortcuts(
      create: !loading && !selecting && store != null ? () => edit() : null,
      close: showList
          ? null
          : () => setState(() {
              history.clear();
              reading = false;
            }),
      child: CallbackShortcuts(
        bindings: selecting
            ? {
                const SingleActivator(LogicalKeyboardKey.escape):
                    cancelSelection,
              }
            : {
                const SingleActivator(
                  LogicalKeyboardKey.keyF,
                  control: true,
                ): () {
                  if (!showList && store != null && !loading) {
                    edit(note, true);
                    return;
                  }
                  setState(() {
                    reading = false;
                  });
                  focus.requestFocus();
                  search.selection = TextSelection(
                    baseOffset: 0,
                    extentOffset: search.text.length,
                  );
                },
                const SingleActivator(LogicalKeyboardKey.escape): () {
                  if (reading) {
                    back();
                    return;
                  }
                  search.clear();
                  filter('');
                  focus.unfocus();
                },
              },
        child: Focus(
          focusNode: shortcuts,
          autofocus: true,
          child: Scaffold(
            drawer: selecting || !showList || loading
                ? null
                : MainMenu(
                    graph: error != null
                        ? null
                        : () async {
                            final note = await openGraph(context, notes);
                            if (mounted && note != null) select(note);
                          },
                    preferences: preferences,
                    changed: changed,
                    active: switch (source) {
                      _Source.samples => localBook,
                      _Source.clone => books.active ?? legacyBook,
                      _Source.folder => folder!.path,
                    },
                    books: {
                      localBook: () => load(target: _Source.samples),
                      for (final name in books.names)
                        name: () {
                          books.select(name);
                          load(target: _Source.clone);
                        },
                      if (folder != null)
                        folder!.path: () => load(target: _Source.folder),
                    },
                    repositories: books.names,
                    assist: env['ANGOON_DEMO_URL'] == null
                        ? (name) => Navigator.push<bool>(
                            context,
                            MaterialPageRoute(
                              builder: (_) => ClonePage(
                                books[name],
                                existing: true,
                                laboratory: true,
                                bookName: bookLabel(name),
                              ),
                            ),
                          )
                        : null,
                    remove: removeBook,
                    clone: clone != null && env['ANGOON_DEMO_URL'] != null
                        ? null
                        : openClone,
                  ),
            floatingActionButton:
                showList && !loading && !selecting && store != null
                ? FloatingActionButton(
                    heroTag: null,
                    tooltip: 'New note',
                    shape: const CircleBorder(),
                    onPressed: () => edit(),
                    child: const Icon(Icons.add),
                  )
                : null,
            body: SafeArea(
              child: IndexedStack(
                index: showList ? 0 : 1,
                children: [
                  overview(context, results, note),
                  if (!showList) reader(context, note),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget overview(BuildContext context, List<Note> results, Note? active) {
    final label = switch (source) {
      _Source.samples => bookLabel(localBook),
      _Source.clone => bookLabel(books.active ?? legacyBook),
      _Source.folder =>
        folder!.uri.pathSegments.where((p) => p.isNotEmpty).lastOrNull ??
            'Folder',
    };
    return Column(
      children: [
        if (selecting)
          selectionBar(store!, notes, source == _Source.clone, () {
            reading = false;
            load();
          })
        else
          NoteToolbar(
            syncPending: syncPending,
            search: search,
            focus: focus,
            onChanged: filter,
            onSubmit: (_) {
              if (active != null) select(active);
            },
            preferences: preferences,
            changed: changed,
            sync: source == _Source.clone && !loading
                ? () async {
                    await openSync(books.current);
                    if (mounted) await load();
                  }
                : null,
          ),
        Expanded(
          child: loading
              ? const Center(child: CircularProgressIndicator())
              : NoteResults(
                  lastCommitSeconds: lastCommitSeconds,
                  controller: scroll,
                  label: label,
                  results: results,
                  preferences: preferences,
                  selecting: selecting,
                  marked: marked,
                  onTap: (note) => selecting ? toggleNote(note) : select(note),
                  onLongPress: store == null ? null : toggleNote,
                  emptyMessage:
                      error ??
                      (notes.isEmpty ? 'No Markdown files' : 'No notes found'),
                ),
        ),
      ],
    );
  }

  Widget reader(BuildContext context, Note note) {
    final colors = Theme.of(context).colorScheme;
    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
          child: Row(
            children: [
              BackButton(onPressed: back),
              Expanded(
                child: Tooltip(
                  message: note.filename,
                  child: Text(
                    note.filename,
                    overflow: TextOverflow.ellipsis,
                    style: Theme.of(context).textTheme.titleSmall,
                  ),
                ),
              ),
              ShareMenu(
                note: note,
                endpoint: preferences.gistUrl,
                store: preferences.gistStore,
                onFile: () => share(note),
              ),
              IconButton(
                tooltip: 'Copy Markdown',
                icon: const Icon(Icons.copy_outlined, size: 20),
                onPressed: () async {
                  await Clipboard.setData(ClipboardData(text: note.markdown));
                  if (mounted) message('Markdown copied');
                },
              ),
              NoteMenu(
                note: note,
                notebook: notes,
                onFind: loading || store == null
                    ? null
                    : () => edit(note, true),
                onTags: loading || store == null
                    ? null
                    : () async {
                        final updated = await editNoteTags(
                          context,
                          store!,
                          notes,
                          note,
                        );
                        if (mounted && updated != null) await load();
                      },
                onHistory: source == _Source.clone && !loading && store != null
                    ? () async {
                        final restored = await showNoteHistory(
                          context,
                          books.current,
                          store!,
                          note,
                        );
                        if (mounted && restored != null) await load();
                      }
                    : null,
                onOpen: (source) {
                  rememberSource(note);
                  select(source, linked: true);
                },
              ),
            ],
          ),
        ),
        const Divider(height: 1),
        Expanded(
          child: KeyedSubtree(
            key: ObjectKey(note),
            child: NoteContent(
              note,
              directory: store?.directory ?? folder,
              onEdit: loading || store == null
                  ? null
                  : (offset) => edit(note, false, offset),
              onWiki: (target) => follow(note, target),
              onTag: (tag) {
                history.clear();
                search.text = tag;
                filter(tag);
              },
            ),
          ),
        ),
        const Divider(height: 1),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 12),
          child: Row(
            children: [
              Icon(
                store == null ? Icons.lock_outline : Icons.mouse_outlined,
                size: 15,
                color: colors.onSurfaceVariant,
              ),
              const SizedBox(width: 7),
              Expanded(
                child: Text(
                  store == null ? 'Read only' : 'Click to edit',
                  style: Theme.of(context).textTheme.labelMedium,
                ),
              ),
              Text(
                'Markdown preview',
                style: Theme.of(context).textTheme.labelMedium
                    ?.copyWith(color: colors.primary),
              ),
            ],
          ),
        ),
      ],
    );
  }
}
