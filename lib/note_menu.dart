import 'package:material_ui/material_ui.dart';

import 'notes.dart';
import 'wiki_links.dart';

enum _NoteAction { find, tags, backlinks, history, agenda }

class NoteMenu extends StatelessWidget {
  const NoteMenu({
    super.key,
    required this.note,
    required this.notebook,
    required this.onOpen,
    this.onFind,
    this.onTags,
    this.onHistory,
    this.onAgenda,
  });

  final Note note;
  final Iterable<Note> notebook;
  final ValueChanged<Note> onOpen;
  final VoidCallback? onFind, onTags, onHistory;
  final VoidCallback? onAgenda;

  Future<void> showBacklinks(BuildContext context) async {
    final sources = backlinks(notebook, note);
    final selected = await showDialog<Note>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Backlinks'),
        contentPadding: const EdgeInsets.only(top: 16),
        content: sources.isEmpty
            ? const Padding(
                padding: EdgeInsets.symmetric(horizontal: 24),
                child: Text('No other notes link to this note.'),
              )
            : SizedBox(
                width: 440,
                child: ListView.builder(
                  shrinkWrap: true,
                  itemCount: sources.length,
                  itemBuilder: (context, index) {
                    final source = sources[index];
                    return ListTile(
                      contentPadding: const EdgeInsets.symmetric(
                        horizontal: 24,
                      ),
                      title: Text(
                        source.title,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                      ),
                      subtitle: Text(source.filename),
                      trailing: const Icon(Icons.chevron_right),
                      onTap: () => Navigator.pop(context, source),
                    );
                  },
                ),
              ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Close'),
          ),
        ],
      ),
    );
    if (context.mounted && selected != null) onOpen(selected);
  }

  @override
  Widget build(BuildContext context) => PopupMenuButton<_NoteAction>(
    tooltip: 'Note actions',
    icon: const Icon(Icons.more_vert),
    onSelected: (action) => switch (action) {
      _NoteAction.find => onFind?.call(),
      _NoteAction.tags => onTags?.call(),
      _NoteAction.backlinks => showBacklinks(context),
      _NoteAction.history => onHistory?.call(),
      _NoteAction.agenda => onAgenda?.call(),
    },
    itemBuilder: (_) => [
      if (onFind != null)
        const PopupMenuItem(
          value: _NoteAction.find,
          child: Row(
            children: [
              Icon(Icons.search),
              SizedBox(width: 12),
              Text('Find in note'),
            ],
          ),
        ),
      if (onTags != null)
        const PopupMenuItem(
          value: _NoteAction.tags,
          child: Row(
            children: [
              Icon(Icons.label_outline),
              SizedBox(width: 12),
              Text('Tags'),
            ],
          ),
        ),
      const PopupMenuItem(
        value: _NoteAction.backlinks,
        child: Row(
          children: [Icon(Icons.link), SizedBox(width: 12), Text('Backlinks')],
        ),
      ),
      if (onHistory != null)
        const PopupMenuItem(
          value: _NoteAction.history,
          child: Row(
            children: [
              Icon(Icons.history),
              SizedBox(width: 12),
              Text('History'),
            ],
          ),
        ),
      if (onAgenda != null)
        const PopupMenuItem(
          value: _NoteAction.agenda,
          child: Row(
            children: [
              Icon(Icons.event_outlined),
              SizedBox(width: 12),
              Text('Add to agenda'),
            ],
          ),
        ),
    ],
  );
}
