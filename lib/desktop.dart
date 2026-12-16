import 'editor.dart';

import 'dart:io';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import 'clone_page.dart';
import 'repositories.dart';
import 'repository_actions.dart';
import 'linux_engine.dart';
import 'mobile_preview.dart';
import 'note_store.dart';
import 'note_selection.dart';
import 'list_preferences.dart';
import 'main_menu.dart';
import 'notes.dart';
import 'reader.dart';
import 'sync_page.dart';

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
    with NoteSelection<DesktopNotebook> {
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
  final scroll = ScrollController();
  _Source source = _Source.samples;
  late final books = Repositories(engine);
  NoteStore? store;
  Future<void> edit([Note? note]) async {
    final result = await editNote(context, store!, note);
    if (!mounted) return;
    if (result != null) {
      selected = result.filename;
      if (!result.matches(search.text)) search.clear();
      reading = true;
    }
    await load();
  }

  Directory? folder;
  Directory? clone;
  String? selected;
  List<Note> notes = [];
  bool sourceView = false;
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
        source = target;
        search.clear();
        selected = switch (source) {
          _Source.samples => 'idees.md',
          _Source.clone when env['ANGOON_DEMO_URL'] != null => 'accueil.md',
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
      notes = switch (source) {
        _Source.samples => await (store?.read() ?? loadDemoNotes()),
        _Source.folder => await loadRepositoryNotes(folder!, skipHidden: true),
        _Source.clone =>
          clone == null
              ? throw StateError('Le dépôt a été déplacé.')
              : await loadRepositoryNotes(clone!),
      };
      notes.sort(preferences.order.compare);
    } catch (e) {
      notes = [];
      error = 'Lecture impossible.\n$e';
    } finally {
      if (mounted) {
        setState(() {
          loading = false;
        });
      }
    }
  }

  Future<void> openFolder() async {
    if (loading) return;
    try {
      final path = await const MethodChannel('angoon/linux')
          .invokeMethod<String>('chooseDirectory');
      if (!mounted || path == null || loading) return;
      if (path == '/' || path == env['HOME']) {
        message('Choisis un sous-dossier contenant tes notes.');
        return;
      }
      folder = Directory(path);
      await load(target: _Source.folder);
    } on PlatformException catch (e) {
      if (mounted) message(e.message ?? 'Impossible d’ouvrir ce dossier.');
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

  void select(Note note) {
    focus.unfocus();
    setState(() {
      selected = note.filename;
      reading = true;
    });
  }

  @override
  Widget build(BuildContext context) {
    final wide = MediaQuery.sizeOf(context).width >= 800;
    final results = search.text.trim().isEmpty
        ? notes
        : notes.where((n) => n.matches(search.text)).toList();
    final note =
        results.where((n) => n.filename == selected).firstOrNull ??
        results.firstOrNull;
    final showList = selecting || wide || !reading || note == null;
    return CallbackShortcuts(
      bindings: selecting
          ? {const SingleActivator(LogicalKeyboardKey.escape): cancelSelection}
          : {
              const SingleActivator(
                LogicalKeyboardKey.keyF,
                control: true,
              ): () {
                setState(() {
                  reading = false;
                });
                focus.requestFocus();
                search.selection = TextSelection(
                  baseOffset: 0,
                  extentOffset: search.text.length,
                );
              },
              const SingleActivator(LogicalKeyboardKey.keyO, control: true):
                  openFolder,
              const SingleActivator(LogicalKeyboardKey.f5): () => load(),
              const SingleActivator(LogicalKeyboardKey.escape): () {
                if (!wide && reading) {
                  setState(() => reading = false);
                  return;
                }
                search.clear();
                filter('');
                focus.unfocus();
              },
            },
      child: Focus(
        autofocus: true,
        child: Scaffold(
          drawer: selecting || !showList || loading
              ? null
              : MainMenu(
                  preferences: preferences,
                  changed: changed,
                  active: switch (source) {
                    _Source.samples => 'Carnet local',
                    _Source.clone => books.active ?? legacyBook,
                    _Source.folder => folder!.path,
                  },
                  books: {
                    'Carnet local': () => load(target: _Source.samples),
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
                              bookName: name,
                            ),
                          ),
                        )
                      : null,
                  remove: removeBook,
                  clone: clone != null && env['ANGOON_DEMO_URL'] != null
                      ? null
                      : openClone,
                  open: openFolder,
                ),
          body: Row(
            children: [
              if (showList)
                SizedBox(
                  width: wide
                      ? (MediaQuery.sizeOf(context).width * .31).clamp(308, 384)
                      : MediaQuery.sizeOf(context).width,
                  child: sidebar(context, results, note, wide),
                ),
              if (wide) const VerticalDivider(width: 1),
              if (wide || !showList)
                Expanded(child: reader(context, note, wide)),
            ],
          ),
        ),
      ),
    );
  }

  Widget sidebar(
    BuildContext context,
    List<Note> results,
    Note? active,
    bool wide,
  ) {
    final colors = Theme.of(context).colorScheme;
    final text = Theme.of(context).textTheme;
    final label = switch (source) {
      _Source.samples => 'Carnet local',
      _Source.clone => books.active ?? legacyBook,
      _Source.folder =>
        folder!.uri.pathSegments.where((p) => p.isNotEmpty).lastOrNull ??
            'Dossier',
    };
    return ColoredBox(
      color: colors.surfaceContainerLow,
      child: Column(
        children: [
          if (selecting)
            selectionBar(store!, source == _Source.clone, () {
              reading = false;
              load();
            })
          else
            NoteToolbar(
              search: search,
              focus: focus,
              onChanged: filter,
              onSubmit: (_) {
                if (active != null) select(active);
              },
              order: preferences.order,
              onOrder: (order) {
                preferences.order = order;
                changed();
              },
              sync: source == _Source.clone && !loading
                  ? () async {
                      await showSync(context, books.current);
                      if (mounted) await load();
                    }
                  : null,
            ),
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 21, 20, 10),
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    label,
                    overflow: TextOverflow.ellipsis,
                    style: text.titleSmall?.copyWith(color: colors.primary),
                  ),
                ),
                Text(
                  '${results.length} note${results.length == 1 ? '' : 's'}',
                  style: text.labelMedium?.copyWith(
                    color: colors.onSurfaceVariant,
                  ),
                ),
              ],
            ),
          ),
          Expanded(
            child: loading
                ? const Center(child: CircularProgressIndicator())
                : results.isEmpty
                ? Center(
                    child: Padding(
                      padding: const EdgeInsets.all(20),
                      child: SingleChildScrollView(
                        child: Text(
                          error ??
                              (notes.isEmpty
                                  ? 'Aucun fichier Markdown'
                                  : 'Aucune note trouvée'),
                        ),
                      ),
                    ),
                  )
                : ListView.builder(
                    controller: scroll,
                    itemCount: results.length,
                    padding: const EdgeInsets.symmetric(horizontal: 10),
                    itemBuilder: (_, i) {
                      final note = results[i];
                      final current = selecting
                          ? marked(note)
                          : wide && active == note;
                      return Padding(
                        padding: const EdgeInsets.only(bottom: 4),
                        child: Material(
                          color: current
                              ? colors.secondaryContainer
                              : Colors.transparent,
                          borderRadius: BorderRadius.circular(14),
                          clipBehavior: Clip.antiAlias,
                          child: ListTile(
                            onLongPress: store == null
                                ? null
                                : () => toggleNote(note),
                            onTap: () =>
                                selecting ? toggleNote(note) : select(note),
                            trailing: selecting
                                ? Icon(
                                    marked(note)
                                        ? Icons.check_circle
                                        : Icons.radio_button_unchecked,
                                  )
                                : null,
                            selected: current,
                            selectedColor: colors.onSecondaryContainer,
                            contentPadding: const EdgeInsets.symmetric(
                              horizontal: 14,
                              vertical: 5,
                            ),
                            title: Text(
                              note.title,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: text.titleMedium?.copyWith(
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                            subtitle: !preferences.excerpts
                                ? null
                                : Text(
                                    note.body
                                        .replaceAll(RegExp(r'[*#\x60_]+'), '')
                                        .replaceAll(RegExp(r'\s+'), ' '),
                                    maxLines: 2,
                                    overflow: TextOverflow.ellipsis,
                                    style: text.bodyMedium?.copyWith(
                                      color: colors.onSurfaceVariant,
                                    ),
                                  ),
                          ),
                        ),
                      );
                    },
                  ),
          ),
          const Divider(height: 1),
          if (!selecting)
            Padding(
              padding: const EdgeInsets.all(12),
              child: Row(
                children: [
                  IconButton(
                    tooltip: 'Aperçu mobile',
                    icon: const Icon(Icons.phone_android_outlined),
                    onPressed: loading || error != null
                        ? null
                        : () =>
                              showDialog<void>(
                                context: context,
                                builder: (_) => MobilePreview(
                                  notes,
                                  store: store,
                                  settings: preferences,
                                  onSync: source == _Source.clone
                                      ? () => showSync(context, books.current)
                                      : null,
                                  cloned: source == _Source.clone,
                                ),
                              ).then((_) {
                                if (mounted && store != null) load();
                              }),
                  ),
                  IconButton(
                    tooltip: 'Ouvrir un dossier (Ctrl+O)',
                    onPressed: loading ? null : openFolder,
                    icon: const Icon(Icons.folder_open_outlined),
                  ),
                  IconButton(
                    tooltip: 'Actualiser (F5)',
                    onPressed: loading ? null : () => load(),
                    icon: const Icon(Icons.refresh),
                  ),
                  const Spacer(),
                  if (store != null)
                    FloatingActionButton.small(
                      heroTag: null,
                      tooltip: 'Nouvelle note',
                      shape: const CircleBorder(),
                      onPressed: loading ? null : () => edit(),
                      child: const Icon(Icons.add),
                    ),
                ],
              ),
            ),
        ],
      ),
    );
  }

  Widget reader(BuildContext context, Note? note, bool wide) {
    final colors = Theme.of(context).colorScheme;
    if (note == null) {
      return Center(
        child: Icon(
          Icons.auto_stories_outlined,
          size: 64,
          color: colors.outlineVariant,
        ),
      );
    }
    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
          child: Row(
            children: [
              if (!wide)
                BackButton(onPressed: () => setState(() => reading = false))
              else
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 10),
                  child: Icon(
                    Icons.description_outlined,
                    color: colors.primary,
                    size: 20,
                  ),
                ),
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
              if (!selecting && store != null)
                IconButton(
                  tooltip: 'Modifier',
                  icon: const Icon(Icons.edit_outlined),
                  onPressed: loading ? null : () => edit(note),
                ),
              IconButton(
                tooltip: sourceView
                    ? 'Afficher le rendu'
                    : 'Afficher la source',
                icon: Icon(sourceView ? Icons.visibility_outlined : Icons.code),
                onPressed: () => setState(() => sourceView = !sourceView),
              ),
              IconButton(
                tooltip: 'Copier le Markdown',
                icon: const Icon(Icons.copy_outlined, size: 20),
                onPressed: () async {
                  await Clipboard.setData(ClipboardData(text: note.markdown));
                  if (mounted) message('Markdown copié');
                },
              ),
            ],
          ),
        ),
        const Divider(height: 1),
        Expanded(
          child: KeyedSubtree(
            key: ObjectKey(note),
            child: sourceView
                ? SingleChildScrollView(
                    primary: false,
                    padding: const EdgeInsets.all(26),
                    child: Align(
                      alignment: Alignment.topLeft,
                      child: SelectableText(
                        note.markdown,
                        style: const TextStyle(
                          fontFamily: 'monospace',
                          height: 1.55,
                        ),
                      ),
                    ),
                  )
                : NoteContent(note),
          ),
        ),
        const Divider(height: 1),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 12),
          child: Row(
            children: [
              Icon(
                store == null ? Icons.lock_outline : Icons.edit_outlined,
                size: 15,
                color: colors.onSurfaceVariant,
              ),
              const SizedBox(width: 7),
              Expanded(
                child: Text(
                  store == null ? 'Lecture seule' : 'Édition locale',
                  style: Theme.of(context).textTheme.labelMedium,
                ),
              ),
              Text(
                sourceView ? 'Source Markdown' : 'Aperçu Markdown',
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
