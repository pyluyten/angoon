import 'package:flutter_staggered_grid_view/flutter_staggered_grid_view.dart';
import 'package:material_ui/material_ui.dart';

import 'list_preferences.dart';
import 'markdown_syntax.dart';
import 'notes.dart';
import 'theme.dart';

Text _previewText(
  Note note,
  String value,
  ColorScheme colors, {
  TextStyle? style,
  int? maxLines,
  TextOverflow? overflow,
}) {
  final spans = <TextSpan>[];
  var offset = 0;
  for (final match in tagToken.allMatches(value)) {
    final tag = match[0]!;
    if (!note.tags.contains(tag.toLowerCase())) continue;
    if (offset < match.start) {
      spans.add(TextSpan(text: value.substring(offset, match.start)));
    }
    spans.add(TextSpan(text: tag, style: tagStyle(colors)));
    offset = match.end;
  }
  if (spans.isEmpty) {
    return Text(value, style: style, maxLines: maxLines, overflow: overflow);
  }
  if (offset < value.length) spans.add(TextSpan(text: value.substring(offset)));
  return Text.rich(
    TextSpan(children: spans),
    style: style,
    maxLines: maxLines,
    overflow: overflow,
  );
}

class NoteResults extends StatelessWidget {
  const NoteResults({
    super.key,
    required this.label,
    this.lastCommitSeconds,
    required this.results,
    required this.preferences,
    required this.selecting,
    required this.marked,
    required this.onTap,
    this.onLongPress,
    this.controller,
    this.emptyMessage = 'No notes found',
  });

  final String label, emptyMessage;
  final int? lastCommitSeconds;
  final List<Note> results;
  final ListPreferences preferences;
  final bool selecting;
  final bool Function(Note) marked;
  final ValueChanged<Note> onTap;
  final ValueChanged<Note>? onLongPress;
  final ScrollController? controller;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final text = Theme.of(context).textTheme;
    final seconds = lastCommitSeconds;
    final date = seconds == null || seconds.abs() > 8640000000000
        ? ''
        : '  ·  Last commit ${DateTime.fromMillisecondsSinceEpoch(seconds * 1000).toString().substring(0, 16)}';
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(20, 10, 20, 12),
          child: Text(
            '$label  ·  ${results.length} note${results.length == 1 ? '' : 's'}$date',
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: text.labelLarge?.copyWith(color: colors.primary),
          ),
        ),
        Expanded(
          child: results.isEmpty
              ? Center(
                  child: SingleChildScrollView(
                    padding: const EdgeInsets.all(20),
                    child: Text(emptyMessage),
                  ),
                )
              : preferences.grid
              ? NoteGrid(
                  key: ValueKey(preferences.order),
                  controller: controller,
                  notes: results,
                  excerpts: preferences.excerpts,
                  selected: marked,
                  onTap: onTap,
                  onLongPress: onLongPress,
                )
              : ListView.separated(
                  key: ValueKey(preferences.order),
                  controller: controller,
                  padding: const EdgeInsets.only(bottom: 88),
                  keyboardDismissBehavior:
                      ScrollViewKeyboardDismissBehavior.onDrag,
                  itemCount: results.length,
                  separatorBuilder: (_, _) =>
                      const Divider(indent: 20, endIndent: 20, height: 1),
                  itemBuilder: (context, i) {
                    final note = results[i];
                    return ListTile(
                      onLongPress: onLongPress == null
                          ? null
                          : () => onLongPress!(note),
                      selected: marked(note),
                      selectedTileColor: colors.secondaryContainer,
                      selectedColor: colors.onSecondaryContainer,
                      contentPadding: const EdgeInsets.symmetric(
                        horizontal: 20,
                        vertical: 6,
                      ),
                      title: _previewText(
                        note,
                        note.title,
                        colors,
                        style: text.titleMedium?.copyWith(
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      subtitle: !preferences.excerpts
                          ? null
                          : _previewText(
                              note,
                              note.body.replaceAll(RegExp(r'\s+'), ' '),
                              colors,
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                            ),
                      trailing: selecting
                          ? Icon(
                              marked(note)
                                  ? Icons.check_circle
                                  : Icons.radio_button_unchecked,
                            )
                          : Icon(Icons.chevron_right, color: colors.outline),
                      onTap: () => onTap(note),
                    );
                  },
                ),
        ),
      ],
    );
  }
}

class NoteGrid extends StatelessWidget {
  const NoteGrid({
    super.key,
    required this.notes,
    required this.excerpts,
    required this.selected,
    required this.onTap,
    this.onLongPress,
    this.controller,
  });

  final List<Note> notes;
  final bool excerpts;
  final bool Function(Note) selected;
  final ValueChanged<Note> onTap;
  final ValueChanged<Note>? onLongPress;
  final ScrollController? controller;

  static final _task = RegExp(r'^[ \t]*[-*+] \[([ xX])\] ', multiLine: true);
  static final _heading = RegExp(r'^#{1,6} +', multiLine: true);

  String preview(String body) => body
      .replaceAllMapped(_task, (m) => m[1] == ' ' ? '☐ ' : '☑ ')
      .replaceAll(_heading, '')
      .replaceAll('**', '');

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    return LayoutBuilder(
      builder: (context, constraints) {
        final minWidth = MediaQuery.textScalerOf(context).scale(14) * 10;
        final columns = (constraints.maxWidth / minWidth).floor().clamp(1, 4);
        return MasonryGridView.count(
          controller: controller,
          crossAxisCount: columns,
          crossAxisSpacing: 10,
          mainAxisSpacing: 10,
          padding: const EdgeInsets.fromLTRB(12, 4, 12, 96),
          keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
          itemCount: notes.length,
          itemBuilder: (context, index) {
            final note = notes[index];
            final current = selected(note);
            final body = excerpts ? preview(note.body) : '';
            final ink = current
                ? colors.onSecondaryContainer
                : colors.onSurface;
            return Semantics(
              selected: current,
              child: Material(
                clipBehavior: Clip.antiAlias,
                color: current ? colors.secondaryContainer : colors.surface,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(14),
                  side: BorderSide(
                    color: current ? colors.primary : colors.outlineVariant,
                  ),
                ),
                child: InkWell(
                  onTap: () => onTap(note),
                  onLongPress: onLongPress == null
                      ? null
                      : () => onLongPress!(note),
                  child: Padding(
                    padding: const EdgeInsets.all(14),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Expanded(
                              child: _previewText(
                                note,
                                note.title,
                                colors,
                                maxLines: 3,
                                overflow: TextOverflow.ellipsis,
                                style: theme.textTheme.titleMedium?.copyWith(
                                  height: 1.25,
                                  fontWeight: FontWeight.w600,
                                  color: ink,
                                ),
                              ),
                            ),
                            if (current)
                              Icon(
                                Icons.check_circle,
                                size: 18,
                                color: colors.primary,
                              ),
                          ],
                        ),
                        if (body.isNotEmpty) ...[
                          const SizedBox(height: 8),
                          _previewText(
                            note,
                            body,
                            colors,
                            maxLines: 10,
                            overflow: TextOverflow.ellipsis,
                            style: theme.textTheme.bodyMedium?.copyWith(
                              color: current ? ink : colors.onSurfaceVariant,
                              height: 1.35,
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),
                ),
              ),
            );
          },
        );
      },
    );
  }
}
