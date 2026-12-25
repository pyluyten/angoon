import 'package:material_ui/material_ui.dart';

import 'notes.dart';
import 'wiki_links.dart';

class InsertLinkDialog extends StatefulWidget {
  const InsertLinkDialog(this.notebook, this.current, {super.key});
  final Iterable<Note> notebook;
  final Note current;

  @override
  State<InsertLinkDialog> createState() => _InsertLinkState();
}

class _InsertLinkState extends State<InsertLinkDialog> {
  late final notes =
      widget.notebook
          .where((note) => note.filename != widget.current.filename)
          .toList()
        ..sort(
          (a, b) => a.title.toLowerCase().compareTo(b.title.toLowerCase()),
        );
  late List<Note> results = notes;
  String? error;

  void select(Note note) {
    final link = wikiLinkFor([widget.current, ...notes], note);
    if (link == null) {
      setState(
        () => error = 'This note cannot be linked by its title or file name.',
      );
      return;
    }
    Navigator.pop(context, link);
  }

  @override
  Widget build(BuildContext context) => Dialog(
    child: SizedBox(
      width: 440,
      height: 420,
      child: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 12, 8, 8),
            child: Row(
              children: [
                Expanded(
                  child: TextField(
                    autofocus: true,
                    decoration: const InputDecoration(
                      hintText: 'Find a note',
                      prefixIcon: Icon(Icons.search),
                    ),
                    textInputAction: TextInputAction.search,
                    onChanged: (query) => setState(() {
                      error = null;
                      results = notes
                          .where((note) => note.matchesName(query))
                          .toList();
                    }),
                    onSubmitted: (_) {
                      if (results.isNotEmpty) select(results.first);
                    },
                  ),
                ),
                const CloseButton(),
              ],
            ),
          ),
          if (error != null)
            Text(
              error!,
              style: TextStyle(color: Theme.of(context).colorScheme.error),
            ),
          Expanded(
            child: results.isEmpty
                ? Center(
                    child: Text(
                      notes.isEmpty
                          ? 'No other notes in this notebook.'
                          : 'No notes found',
                    ),
                  )
                : ListView.builder(
                    key: ObjectKey(results),
                    itemCount: results.length,
                    itemBuilder: (_, index) {
                      final note = results[index];
                      return ListTile(
                        title: Text(
                          note.title,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                        subtitle: Text(
                          note.filename,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                        onTap: () => select(note),
                      );
                    },
                  ),
          ),
        ],
      ),
    ),
  );
}
