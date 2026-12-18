import 'package:material_ui/material_ui.dart';

import 'notes.dart';
import 'wiki_links.dart';

enum _NoteAction { backlinks }

class NoteMenu extends StatelessWidget {
  const NoteMenu({
    super.key,
    required this.note,
    required this.notebook,
    required this.onOpen,
  });

  final Note note;
  final Iterable<Note> notebook;
  final ValueChanged<Note> onOpen;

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
      _NoteAction.backlinks => showBacklinks(context),
    },
    itemBuilder: (_) => const [
      PopupMenuItem(
        value: _NoteAction.backlinks,
        child: Row(
          children: [Icon(Icons.link), SizedBox(width: 12), Text('Backlinks')],
        ),
      ),
    ],
  );
}
