import 'dart:io';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import 'clone_page.dart';
import 'linux_engine.dart';
import 'mobile_preview.dart';
import 'notes.dart';
import 'reader.dart';

enum _Source { samples, clone, folder }

class DesktopNotebook extends StatefulWidget {
  const DesktopNotebook({super.key, this.environment, this.engine});
  final LinuxGitEngine? engine;
  final Map<String, String>? environment;
  @override
  State<DesktopNotebook> createState() => _DesktopNotebookState();
}

class _DesktopNotebookState extends State<DesktopNotebook> {
  late final env = widget.environment ?? Platform.environment;
  late final engine = widget.engine ?? LinuxGitEngine.fromEnvironment(env);
  final search = TextEditingController();
  final focus = FocusNode();
  final scroll = ScrollController();
  _Source source = _Source.samples;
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
      clone = await engine.notebook();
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
      notes = switch (source) {
        _Source.samples => await loadDemoNotes(),
        _Source.folder => await loadRepositoryNotes(folder!, skipHidden: true),
        _Source.clone =>
          clone == null
              ? throw StateError('Le dépôt a été déplacé.')
              : await loadRepositoryNotes(clone!),
      };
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
    final success = await Navigator.push<bool>(
      context,
      MaterialPageRoute(
        builder: (_) => ClonePage(
          engine,
          laboratory: true,
          demoUrl: env['ANGOON_DEMO_URL'],
        ),
      ),
    );
    if (mounted && success == true) await load(target: _Source.clone);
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
    final showList = wide || !reading || note == null;
    return CallbackShortcuts(
      bindings: {
        const SingleActivator(LogicalKeyboardKey.keyF, control: true): () {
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
      _Source.samples => 'Exemples',
      _Source.clone => 'Dépôt Git',
      _Source.folder =>
        folder!.uri.pathSegments.where((p) => p.isNotEmpty).lastOrNull ??
            'Dossier',
    };
    return ColoredBox(
      color: colors.surfaceContainerLow,
      child: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 14, 12, 12),
            child: Row(
              children: [
                Icon(
                  Icons.auto_stories_outlined,
                  color: colors.primary,
                  size: 28,
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Text(
                    'Angoon',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: text.headlineSmall?.copyWith(
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
                IconButton(
                  tooltip: 'Aperçu mobile',
                  icon: const Icon(Icons.phone_android_outlined),
                  onPressed: loading || error != null
                      ? null
                      : () => showDialog<void>(
                          context: context,
                          builder: (_) => MobilePreview(
                            notes,
                            cloned: source == _Source.clone,
                          ),
                        ),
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
              ],
            ),
          ),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 14),
            child: TextField(
              focusNode: focus,
              controller: search,
              onChanged: filter,
              onSubmitted: (_) {
                if (active != null) select(active);
              },
              decoration: InputDecoration(
                hintText: 'Rechercher',
                filled: true,
                fillColor: colors.surfaceContainerHigh,
                prefixIcon: const Icon(Icons.search),
                suffixIcon: search.text.isEmpty
                    ? Center(
                        widthFactor: 1,
                        child: Text(
                          'Ctrl F',
                          style: text.labelMedium?.copyWith(
                            color: colors.onSurfaceVariant,
                          ),
                        ),
                      )
                    : IconButton(
                        tooltip: 'Effacer',
                        icon: const Icon(Icons.close),
                        onPressed: () {
                          search.clear();
                          filter('');
                        },
                      ),
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(14),
                  borderSide: BorderSide.none,
                ),
              ),
            ),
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
                      final current = wide && active == note;
                      return Padding(
                        padding: const EdgeInsets.only(bottom: 4),
                        child: Material(
                          color: current
                              ? colors.secondaryContainer
                              : Colors.transparent,
                          borderRadius: BorderRadius.circular(14),
                          clipBehavior: Clip.antiAlias,
                          child: ListTile(
                            onTap: () => select(note),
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
                            subtitle: Text(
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
          Padding(
            padding: const EdgeInsets.all(12),
            child: Row(
              children: [
                Expanded(
                  child: PopupMenuButton<_Source>(
                    enabled: !loading,
                    tooltip: 'Changer de carnet',
                    onSelected: (value) => load(target: value),
                    itemBuilder: (_) => [
                      const PopupMenuItem(
                        value: _Source.samples,
                        child: Text('Exemples'),
                      ),
                      if (clone != null)
                        const PopupMenuItem(
                          value: _Source.clone,
                          child: Text('Dépôt Git'),
                        ),
                      if (folder != null)
                        PopupMenuItem(
                          value: _Source.folder,
                          child: Text(folder!.path),
                        ),
                    ],
                    child: Padding(
                      padding: const EdgeInsets.all(10),
                      child: Row(
                        children: [
                          Icon(
                            Icons.collections_bookmark_outlined,
                            size: 19,
                            color: colors.primary,
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: Text(
                              'Carnets',
                              overflow: TextOverflow.ellipsis,
                              style: text.labelLarge,
                            ),
                          ),
                          const Icon(Icons.expand_more, size: 18),
                        ],
                      ),
                    ),
                  ),
                ),
                const SizedBox(width: 10),
                if (clone == null)
                  FilledButton.icon(
                    onPressed: loading ? null : openClone,
                    icon: const Icon(Icons.download),
                    label: const Text('Cloner'),
                  )
                else if (source != _Source.clone)
                  TextButton(
                    onPressed: () => load(target: _Source.clone),
                    child: const Text('Dépôt Git'),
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
                Icons.lock_outline,
                size: 15,
                color: colors.onSurfaceVariant,
              ),
              const SizedBox(width: 7),
              Expanded(
                child: Text(
                  'Lecture seule',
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
