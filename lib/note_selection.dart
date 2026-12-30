import 'markdown_syntax.dart';

import 'package:material_ui/material_ui.dart';

import 'note_store.dart';
import 'notes.dart';
import 'tag_edit.dart';

mixin NoteSelection<T extends StatefulWidget> on State<T> {
  final _marked = <String, Note>{};
  bool get selecting => _marked.isNotEmpty;
  bool marked(Note note) => _marked.containsKey(note.filename);

  void toggleNote(Note note) {
    FocusScope.of(context).unfocus();
    setState(() {
      if (_marked.remove(note.filename) == null) _marked[note.filename] = note;
    });
  }

  void cancelSelection() => setState(_marked.clear);

  Widget selectionBar(
    NoteStore store,
    List<Note> notebook,
    bool git,
    VoidCallback reload,
  ) {
    final colors = Theme.of(context).colorScheme;
    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (done, _) {
        if (!done && mounted) cancelSelection();
      },
      child: SizedBox(
        height: 64,
        child: Row(
          children: [
            IconButton(
              tooltip: 'Exit selection',
              icon: const Icon(Icons.close),
              onPressed: cancelSelection,
            ),
            Expanded(
              child: Text(
                '${_marked.length} selected',
                style: Theme.of(context).textTheme.titleMedium,
              ),
            ),
            IconButton(
              tooltip: 'Tags',
              icon: const Icon(Icons.label_outline),
              onPressed: () async {
                final result = await showDialog<String>(
                  context: context,
                  barrierDismissible: false,
                  builder: (_) =>
                      _EditTags(store.save, notebook, _marked.values.toList()),
                );
                if (!mounted || result == null) return;
                cancelSelection();
                reload();
                if (context.mounted && result.isNotEmpty) {
                  ScaffoldMessenger.of(context)
                      .showSnackBar(SnackBar(content: Text(result)));
                }
              },
            ),
            IconButton(
              tooltip: 'Delete selected notes',
              color: colors.error,
              icon: const Icon(Icons.delete_outline),
              onPressed: () async {
                final result = await showDialog<bool>(
                  context: context,
                  barrierDismissible: false,
                  builder: (_) =>
                      _DeleteNotes(store, _marked.values.toList(), git),
                );
                if (!mounted || result == null) return;
                cancelSelection();
                reload();
                if (!result) {
                  ScaffoldMessenger.of(context).showSnackBar(
                    const SnackBar(
                      content: Text(
                        'Deletion stopped. Check the files in the refreshed list.',
                      ),
                    ),
                  );
                }
              },
            ),
          ],
        ),
      ),
    );
  }
}

class _DeleteNotes extends StatefulWidget {
  const _DeleteNotes(this.store, this.notes, this.git);
  final NoteStore store;
  final List<Note> notes;
  final bool git;
  @override
  State<_DeleteNotes> createState() => _DeleteNotesState();
}

class _DeleteNotesState extends State<_DeleteNotes> {
  bool busy = false;
  Future<void> delete() async {
    if (busy) return;
    setState(() => busy = true);
    try {
      await widget.store.deleteNotes(widget.notes);
      if (mounted) Navigator.pop(context, true);
    } catch (_) {
      if (mounted) Navigator.pop(context, false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final count = widget.notes.length;
    return PopScope<bool>(
      canPop: !busy,
      child: AlertDialog(
        title: Text(count == 1 ? 'Delete this note?' : 'Delete $count notes?'),
        content: SizedBox(
          width: 380,
          child: ListView.builder(
            shrinkWrap: true,
            itemCount: count + 1,
            itemBuilder: (_, i) => Padding(
              padding: const EdgeInsets.only(bottom: 10),
              child: i == 0
                  ? Text(
                      widget.git
                          ? 'Angoon will delete these files on this device. Open Sync to commit and synchronize the deletions.'
                          : 'This will permanently delete the files from this device.',
                    )
                  : Text(
                      widget.notes[i - 1].filename,
                      style: TextStyle(
                        fontWeight: FontWeight.bold,
                        color: colors.primary,
                      ),
                    ),
            ),
          ),
        ),
        actions: [
          TextButton(
            onPressed: busy ? null : () => Navigator.pop(context),
            child: const Text('Cancel'),
          ),
          FilledButton(
            style: FilledButton.styleFrom(
              backgroundColor: colors.error,
              foregroundColor: colors.onError,
            ),
            onPressed: busy ? null : delete,
            child: const Text('Delete'),
          ),
        ],
      ),
    );
  }
}

Future<Note?> editNoteTags(
  BuildContext context,
  Future<Note> Function(Note, String) save,
  Iterable<Note> notes,
  Note note,
) async {
  Note? result;
  final error = await showDialog<String>(
    context: context,
    builder: (_) => _EditTags(
      save,
      [...notes.where((n) => n.filename != note.filename), note],
      [note],
      onSaved: (updated) => result = updated,
    ),
  );
  if (context.mounted && error != null && error.isNotEmpty) {
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(error)));
  }
  return result;
}

class _EditTags extends StatefulWidget {
  const _EditTags(this.save, this.notebook, this.selected, {this.onSaved});
  final ValueChanged<Note>? onSaved;
  final Future<Note> Function(Note, String) save;
  final List<Note> notebook;
  final List<Note> selected;

  @override
  State<_EditTags> createState() => _EditTagsState();
}

class _EditTagsState extends State<_EditTags> {
  late final tags = {for (final note in widget.notebook) ...note.tags}.toList()
    ..sort();
  final counts = <String, int>{};
  final changes = <String, bool>{};
  bool busy = false;

  @override
  void initState() {
    super.initState();
    for (final note in widget.selected) {
      for (final tag in note.tags) {
        counts[tag] = (counts[tag] ?? 0) + 1;
      }
    }
  }

  final input = TextEditingController();
  String? invalid;

  @override
  void dispose() {
    input.dispose();
    super.dispose();
  }

  bool addTag() {
    var tag = input.text.trim().toLowerCase();
    if (tag.isEmpty) return true;
    if (!tag.startsWith('#')) tag = '#$tag';
    if (tagToken.matchAsPrefix(tag)?.end != tag.length) {
      setState(() => invalid = 'Enter one tag, for example #ideas');
      return false;
    }
    setState(() {
      invalid = null;
      tags.remove(tag);
      tags.insert(0, tag);
      changes[tag] = true;
      input.clear();
    });
    return true;
  }

  Future<void> apply() async {
    if (!addTag()) return;
    if (busy) return;
    setState(() => busy = true);
    var saved = 0;
    for (final note in widget.selected) {
      try {
        final updated = editTags(note, changes);
        if (updated == note.markdown) continue;
        final result = await widget.save(note, updated);
        widget.onSaved?.call(result);
        saved++;
      } catch (_) {
        if (mounted) {
          Navigator.pop(
            context,
            'Could not update ${note.filename}. Notes saved before stopping: $saved.',
          );
        }
        return;
      }
    }
    if (mounted) Navigator.pop(context, '');
  }

  Widget option(String tag) {
    final count = counts[tag] ?? 0;
    final total = widget.selected.length;
    final mixed = count > 0 && count < total;
    final initial = mixed ? null : count == total;
    final value = changes[tag] ?? initial;
    return CheckboxListTile(
      title: Text(tag),
      subtitle: mixed
          ? Text(switch (value) {
              null => '$count of $total notes',
              true => 'Add to all',
              false => 'Remove from all',
            })
          : null,
      value: value,
      tristate: mixed,
      controlAffinity: ListTileControlAffinity.leading,
      onChanged: busy
          ? null
          : (_) => setState(() {
              // Mixed -> all -> none -> unchanged.
              final next = value != true;
              if (next == initial || (mixed && value == false)) {
                changes.remove(tag);
              } else {
                changes[tag] = next;
              }
            }),
    );
  }

  @override
  Widget build(BuildContext context) => PopScope<String>(
    canPop: !busy,
    child: AlertDialog(
      title: const Text('Tags'),
      contentPadding: const EdgeInsets.only(top: 12),
      content: SizedBox(
        width: 380,
        child: ListView.builder(
          shrinkWrap: true,
          itemCount: tags.length + 1,
          itemBuilder: (_, i) => i > 0
              ? option(tags[i - 1])
              : Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 20),
                  child: TextField(
                    controller: input,
                    enabled: !busy,
                    decoration: InputDecoration(
                      labelText: 'New tag',
                      errorText: invalid,
                      suffixIcon: IconButton(
                        tooltip: 'Add tag',
                        icon: const Icon(Icons.add),
                        onPressed: busy ? null : addTag,
                      ),
                    ),
                    onChanged: (_) => setState(() => invalid = null),
                    onSubmitted: (_) => addTag(),
                  ),
                ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: busy ? null : () => Navigator.pop(context),
          child: const Text('Cancel'),
        ),
        FilledButton(
          onPressed: busy || (changes.isEmpty && input.text.trim().isEmpty)
              ? null
              : apply,
          child: Text(busy ? 'Saving…' : 'Apply'),
        ),
      ],
    ),
  );
}
