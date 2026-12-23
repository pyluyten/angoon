import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import 'git_engine.dart';
import 'native/api/git.dart' show NoteRevision, RevisionContent;
import 'note_store.dart';
import 'notes.dart';
import 'reader.dart' show NoteContent;

Future<Note?> showNoteHistory(
  BuildContext context,
  HistoryEngine engine,
  NoteStore store,
  Note note,
) => Navigator.push<Note>(
  context,
  MaterialPageRoute(builder: (_) => _HistoryPage(engine, store, note)),
);

class _HistoryPage extends StatefulWidget {
  const _HistoryPage(this.engine, this.store, this.note);
  final HistoryEngine engine;
  final NoteStore store;
  final Note note;
  @override
  State<_HistoryPage> createState() => _HistoryState();
}

class _HistoryState extends State<_HistoryPage> {
  // Newest first. A null entry is the uncommitted working copy.
  final versions = <NoteRevision?>[];
  int index = 0;
  int? dragging;
  int? unavailable;
  String? head;
  bool dirty = false;
  bool scanning = true;
  bool saving = false;
  bool preview = false;
  String? error;
  RevisionContent? content;
  String get path => widget.note.filename;

  @override
  void initState() {
    super.initState();
    scan();
  }

  Future<void> scan() async {
    String? cursor;
    try {
      do {
        final page = await widget.engine.historyPage(path, cursor: cursor);
        if (!mounted) return;
        if (head != null && page.head != head) {
          throw StateError('History changed');
        }
        final first = versions.isEmpty;
        head = page.head;
        if (cursor == null) {
          dirty = page.dirty;
          if (dirty) versions.add(null);
        }
        versions.addAll(page.revisions);
        cursor = page.next;
        if (first && versions.isNotEmpty) select(0);
        if (cursor == null || page.revisions.isNotEmpty) {
          setState(() => scanning = cursor != null);
        }
      } while (cursor != null);
    } catch (_) {
      if (mounted) {
        setState(() {
          scanning = false;
          error = 'Could not read history. Reopen the note and try again.';
        });
      }
    }
  }

  Future<void> select(int target) async {
    if (saving || target < 0 || target >= versions.length) return;
    final id = versions[target]?.id;
    setState(() {
      index = target;
      dragging = null;
      unavailable = null;
      content = null;
    });
    try {
      final result = await widget.engine.revision(
        path,
        id: id,
        working: id == null ? widget.note.markdown : '',
      );
      if (mounted && target == index) setState(() => content = result);
    } catch (_) {
      if (mounted && target == index) setState(() => unavailable = target);
    }
  }

  Future<void> restore() async {
    final version = versions[index]!;
    final markdown = content!.markdown;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Restore this version?'),
        content: Text(
          'Replace $path with the version from ${version.id.substring(0, 7)}? Only this note will change. You can review it before committing in Sync.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Restore'),
          ),
        ],
      ),
    );
    if (!mounted || confirmed != true) return;
    setState(() => saving = true);
    try {
      final state = await widget.engine.historyPage(path);
      if (!mounted) return;
      if (state.dirty || state.head != head) {
        throw StateError('History changed');
      }
      final restored = await widget.store.save(widget.note, markdown);
      if (mounted) Navigator.pop(context, restored);
    } catch (_) {
      if (mounted) {
        setState(() {
          saving = false;
          error = 'Could not restore safely. Reopen the note and check local changes.';
        });
      }
    }
  }

  String date(NoteRevision version) {
    if (version.seconds.abs() > 8640000000000) return 'Unknown date';
    final local = DateTime.fromMillisecondsSinceEpoch(version.seconds * 1000);
    return local.toString().substring(0, 16);
  }

  Widget navigation(BuildContext context) {
    final position = dragging ?? index;
    final version = versions[position];
    final last = versions.length - 1;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 12),
      child: Column(
        children: [
          Row(
            children: [
              IconButton(
                tooltip: 'Older version',
                onPressed: index < last && !saving
                    ? () => select(index + 1)
                    : null,
                icon: const Icon(Icons.chevron_left),
              ),
              Expanded(
                child: Center(
                  child: Text(
                    version == null
                        ? 'Working copy'
                        : scanning
                        ? 'Loading history…'
                        : 'Version ${versions.length - position} of ${versions.length - (dirty ? 1 : 0)}',
                    style: Theme.of(context).textTheme.titleMedium,
                  ),
                ),
              ),
              IconButton(
                tooltip: 'Newer version',
                onPressed: index > 0 && !saving
                    ? () => select(index - 1)
                    : null,
                icon: const Icon(Icons.chevron_right),
              ),
            ],
          ),
          if (scanning) const LinearProgressIndicator(),
          if (last > 0)
            Slider(
              max: last.toDouble(),
              divisions: last,
              value: (last - position).toDouble(),
              onChanged: saving || scanning
                  ? null
                  : (value) => setState(() => dragging = last - value.round()),
              onChangeEnd: (value) => select(last - value.round()),
            ),
          if (version != null) ...[
            Text(
              '${date(version)} · ${version.id.substring(0, 7)}',
              style: Theme.of(context).textTheme.labelLarge,
            ),
            Text(
              '${version.author} · ${version.summary}',
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              textAlign: TextAlign.center,
            ),
          ] else
            Text(
              versions.length == 1 && !scanning
                  ? 'Not committed yet'
                  : 'Changes since the last commit',
            ),
          const SizedBox(height: 10),
          SegmentedButton<bool>(
            showSelectedIcon: false,
            segments: const [
              ButtonSegment(
                value: false,
                label: Text('Changes'),
                icon: Icon(Icons.difference_outlined),
              ),
              ButtonSegment(
                value: true,
                label: Text('Preview'),
                icon: Icon(Icons.visibility_outlined),
              ),
            ],
            selected: {preview},
            onSelectionChanged: (v) => setState(() => preview = v.single),
          ),
          const SizedBox(height: 12),
        ],
      ),
    );
  }

  Widget body(BuildContext context) {
    final data = content;
    if (error != null) {
      return Center(
        child: Padding(padding: const EdgeInsets.all(24), child: Text(error!)),
      );
    }
    if (versions.isEmpty) {
      return Center(
        child: scanning
            ? const CircularProgressIndicator()
            : const Text('No history for this note.'),
      );
    }
    return LayoutBuilder(
      builder: (_, bounds) => Column(
        children: [
          ConstrainedBox(
            constraints: BoxConstraints(maxHeight: bounds.maxHeight * .62),
            child: SingleChildScrollView(child: navigation(context)),
          ),
          const Divider(height: 1),
          Expanded(
            child: data == null || dragging != null
                ? Center(
                    child: unavailable == index && dragging == null
                        ? const Text('This version could not be displayed.')
                        : const CircularProgressIndicator(),
                  )
                : preview
                ? NoteContent(
                    Note.parse(path, data.markdown),
                    directory: widget.store.directory,
                    key: ValueKey(index),
                    onWiki: (_) {},
                    onTag: (_) {},
                  )
                : _Changes(data.lines, key: ValueKey(index)),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final canRestore =
        !saving &&
        !dirty &&
        index > 0 &&
        error == null &&
        content != null &&
        dragging == null &&
        content!.markdown != widget.note.markdown;
    return PopScope<Note>(
      canPop: !saving,
      child: CallbackShortcuts(
        bindings: {
          const SingleActivator(LogicalKeyboardKey.arrowLeft): () =>
              select(index + 1),
          const SingleActivator(LogicalKeyboardKey.arrowRight): () =>
              select(index - 1),
        },
        child: Focus(
          autofocus: true,
          child: Scaffold(
            appBar: AppBar(title: Text('History · $path')),
            body: SafeArea(
              child: Center(
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 820),
                  child: body(context),
                ),
              ),
            ),
            bottomNavigationBar: versions.length < 2 || error != null
                ? null
                : SafeArea(
                    top: false,
                    child: Padding(
                      padding: const EdgeInsets.all(12),
                      child: dirty
                          ? const Text(
                              'Commit this note in Sync before restoring a version.',
                              textAlign: TextAlign.center,
                            )
                          : Center(
                              heightFactor: 1,
                              child: FilledButton.icon(
                                onPressed: canRestore ? restore : null,
                                icon: const Icon(Icons.restore),
                                label: Text(
                                  saving
                                      ? 'Restoring…'
                                      : 'Restore this version',
                                ),
                              ),
                            ),
                    ),
                  ),
          ),
        ),
      ),
    );
  }
}

class _Changes extends StatelessWidget {
  const _Changes(this.lines, {super.key});
  final List<String> lines;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final dark = colors.brightness == Brightness.dark;
    if (lines.isEmpty) return const Center(child: Text('No text changes.'));
    return SelectionArea(
      child: ListView.builder(
        padding: const EdgeInsets.symmetric(vertical: 12, horizontal: 8),
        itemCount: lines.length,
        itemBuilder: (_, i) {
          final line = lines[i];
          final color = switch (line[0]) {
            '+' => dark ? Colors.green.shade200 : Colors.green.shade900,
            '-' => dark ? Colors.red.shade200 : Colors.red.shade900,
            '@' => colors.primary,
            _ => colors.onSurface,
          };
          return ColoredBox(
            color: color == colors.onSurface
                ? Colors.transparent
                : color.withValues(alpha: 0.09),
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 3, horizontal: 8),
              child: Text(
                line,
                style: TextStyle(
                  fontFamily: 'monospace',
                  height: 1.45,
                  color: color,
                ),
              ),
            ),
          );
        },
      ),
    );
  }
}
