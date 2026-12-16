import 'package:material_ui/material_ui.dart';

import 'note_store.dart';
import 'notes.dart';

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

  Widget selectionBar(NoteStore store, bool git, VoidCallback reload) {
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
              tooltip: 'Quitter la sélection',
              icon: const Icon(Icons.close),
              onPressed: cancelSelection,
            ),
            Expanded(
              child: Text(
                '${_marked.length} sélectionnée${_marked.length == 1 ? '' : 's'}',
                style: Theme.of(context).textTheme.titleMedium,
              ),
            ),
            IconButton(
              tooltip: 'Supprimer la sélection',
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
                        'Suppression interrompue. Vérifie les fichiers dans la liste actualisée.',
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
        title: Text(
          count == 1 ? 'Supprimer cette note ?' : 'Supprimer $count notes ?',
        ),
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
                          ? 'Les fichiers seront supprimés sur cet appareil. Pour partager les suppressions, crée un commit puis utilise GO dans Sync.'
                          : 'Les fichiers seront supprimés définitivement de cet appareil.',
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
            child: const Text('Annuler'),
          ),
          FilledButton(
            style: FilledButton.styleFrom(
              backgroundColor: colors.error,
              foregroundColor: colors.onError,
            ),
            onPressed: busy ? null : delete,
            child: const Text('Supprimer'),
          ),
        ],
      ),
    );
  }
}
