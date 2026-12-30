import 'share_menu.dart';

import 'package:material_ui/material_ui.dart';

import 'notes.dart';
import 'wiki_links.dart';

class NoteTools extends StatelessWidget {
  const NoteTools({super.key, required this.onFind, required this.onTags});
  final VoidCallback onFind, onTags;

  @override
  Widget build(BuildContext context) => Row(
    mainAxisSize: MainAxisSize.min,
    children: [
      IconButton(
        tooltip: 'Find in note',
        icon: const Icon(Icons.search),
        onPressed: onFind,
      ),
      IconButton(
        tooltip: 'Tags',
        icon: const Icon(Icons.label_outline),
        onPressed: onTags,
      ),
    ],
  );
}

enum _NoteAction { text, file, gist, copy, backlinks, history, agenda }

class NoteMenu extends StatelessWidget {
  const NoteMenu({
    super.key,
    required this.note,
    required this.notebook,
    required this.onOpen,
    this.sharing,
    this.onHistory,
    this.onAgenda,
  });

  final Note note;
  final Iterable<Note> notebook;
  final ValueChanged<Note> onOpen;
  final NoteSharing? sharing;
  final VoidCallback? onHistory;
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
      _NoteAction.text => sharing?.onText?.call(),
      _NoteAction.file => sharing?.onFile(),
      _NoteAction.gist => sharing?.gist(context, note),
      _NoteAction.copy => sharing?.onCopy?.call(),
      _NoteAction.backlinks => showBacklinks(context),
      _NoteAction.history => onHistory?.call(),
      _NoteAction.agenda => onAgenda?.call(),
    },
    itemBuilder: (_) => [
      if (sharing case final share?) ...[
        if (share.onText != null)
          _item(_NoteAction.text, Icons.share_outlined, 'Share text'),
        _item(_NoteAction.file, Icons.file_present_outlined, 'Share .md file'),
        _item(_NoteAction.gist, Icons.cloud_upload_outlined, 'Share via Gist'),
        if (share.onCopy != null)
          _item(_NoteAction.copy, Icons.copy_outlined, share.copyLabel),
        const PopupMenuDivider(),
      ],
      _item(_NoteAction.backlinks, Icons.link, 'Backlinks'),
      if (onHistory != null)
        _item(_NoteAction.history, Icons.history, 'History'),
      if (onAgenda != null)
        _item(_NoteAction.agenda, Icons.event_outlined, 'Add to agenda'),
    ],
  );

  PopupMenuItem<_NoteAction> _item(
    _NoteAction action,
    IconData icon,
    String label,
  ) => PopupMenuItem(
    value: action,
    child: Row(children: [Icon(icon), const SizedBox(width: 12), Text(label)]),
  );
}
