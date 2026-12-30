import 'package:flutter/rendering.dart';

import 'desktop_shortcuts.dart';
import 'note_selection.dart';
import 'share_menu.dart';

import 'dart:io';

import 'editor.dart';
import 'gist.dart';
import 'gist_store.dart';
import 'git_engine.dart';

import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:flutter_markdown_plus/flutter_markdown_plus.dart';
import 'package:markdown/markdown.dart' as md;
import 'package:material_ui/material_ui.dart';
import 'package:url_launcher/url_launcher.dart';

import 'markdown_syntax.dart';
import 'note_history.dart';
import 'note_images.dart';
import 'note_image_view.dart';
import 'note_menu.dart';
import 'note_store.dart';
import 'notes.dart';
import 'theme.dart';
import 'wiki_links.dart';

mixin WikiNavigation<T extends StatefulWidget> on State<T> {
  final history = <String>[];
  bool _opening = false;

  void rememberSource(Note source) {
    if (history.length >= 100) history.removeAt(0);
    history.add(source.filename);
  }

  Future<void> followWikiLink(
    String target,
    Note source,
    Iterable<Note> notebook,
    NoteStore? store,
    void Function(Note note, bool created) open,
  ) async {
    if (_opening) return;
    _opening = true;
    try {
      final match = resolveWikiLink(notebook, target);
      if (match?.filename == source.filename) return;
      if (match == null && store == null) {
        throw const FormatException(
          'This notebook is read only. Cannot create a note.',
        );
      }
      final destination = match ?? await store!.create(target);
      if (!mounted) return;
      open(destination, match == null);
    } on Exception catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            e is FormatException ? e.message : 'Could not open this note.',
          ),
        ),
      );
    } finally {
      _opening = false;
    }
  }
}

class Reader extends StatefulWidget {
  final Note note;
  final NoteStore? store;
  final VoidCallback? onChange;
  final List<Note> notes;
  final HistoryEngine? historyEngine;
  final String gistUrl;
  final GistStore? gistStore;
  const Reader(
    this.note, {
    super.key,
    this.store,
    this.onChange,
    this.historyEngine,
    this.gistUrl = defaultGistUrl,
    this.gistStore,
    this.notes = const [],
  });
  @override
  State<Reader> createState() => _ReaderState();
}

class _ReaderState extends State<Reader> with WikiNavigation<Reader> {
  late final notebook = {
    for (final item in widget.notes) item.filename: item,
    widget.note.filename: widget.note,
  };

  void back() => setState(() => note = notebook[history.removeLast()]!);

  void follow(String target) {
    final source = note;
    followWikiLink(target, source, notebook.values, widget.store, (
      destination,
      created,
    ) {
      notebook[destination.filename] = destination;
      if (created) widget.onChange?.call();
      if (note != source) return;
      rememberSource(source);
      setState(() => note = destination);
    });
  }

  late Note note = widget.note;
  Future<void> edit([
    bool find = false,
    int? offset,
    bool create = false,
  ]) async {
    var closed = false;
    final result = await editNote(
      context,
      widget.store!,
      notebook.values,
      create ? null : note,
      find,
      offset,
      () => closed = true,
    );
    if (!mounted) return;
    widget.onChange?.call();
    if (closed) {
      Navigator.pop(context);
      return;
    }
    if (result != null) {
      notebook[result.filename] = result;
      setState(() => note = result);
    }
  }

  Future<void> addToAgenda() async {
    // Bound the intent payload without splitting a Unicode character.
    String excerpt(String text, int limit) {
      if (text.length <= limit) return text;
      final prefix = text.characters.take(limit).toString();
      return prefix == text ? text : '$prefix…';
    }

    final body = note.body;
    try {
      await const MethodChannel('angoon/agenda')
          .invokeMethod<void>('addEvent', {
            'title': excerpt(note.title, 256),
            'description': excerpt(body.isEmpty ? note.filename : body, 4000),
          });
    } on PlatformException catch (error) {
      if (!mounted) return;
      final message = error.code == 'unavailable'
          ? 'No calendar app available.'
          : 'Could not open the calendar.';
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(message)));
    }
  }

  Future<void> share(bool file) async {
    try {
      await ChannelGitEngine.storage.invokeMethod<void>('share', {
        'text': note.markdown,
        if (file) 'file': note.filename.split('/').last,
      });
      if (Platform.isWindows && !file && mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Markdown copied to clipboard.')),
        );
      }
    } on PlatformException {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Could not share this note.')),
      );
    }
  }

  @override
  Widget build(BuildContext context) => PopScope(
    canPop: history.isEmpty,
    onPopInvokedWithResult: (popped, _) {
      if (!popped && history.isNotEmpty) back();
    },
    child: DesktopShortcuts(
      close: () => Navigator.pop(context),
      create: widget.store == null ? null : () => edit(false, null, true),
      child: CallbackShortcuts(
        bindings: {
          if (widget.store != null)
            const SingleActivator(LogicalKeyboardKey.keyF, control: true): () =>
                edit(true),
        },
        child: Focus(
          autofocus: true,
          child: Scaffold(
            appBar: AppBar(
              leading: history.isEmpty ? null : BackButton(onPressed: back),
              title: Text(note.filename),
              actions: [
                if (widget.store != null)
                  NoteTools(
                    onFind: () => edit(true),
                    onTags: () async {
                      final updated = await editNoteTags(
                        context,
                        widget.store!.save,
                        notebook.values,
                        note,
                      );
                      if (!mounted || updated == null) return;
                      notebook[updated.filename] = updated;
                      setState(() => note = updated);
                      widget.onChange?.call();
                    },
                  ),
                NoteMenu(
                  note: note,
                  notebook: notebook.values,
                  sharing: Platform.isAndroid || Platform.isWindows
                      ? NoteSharing(
                          endpoint: widget.gistUrl,
                          store: widget.gistStore,
                          onText: Platform.isAndroid
                              ? () => share(false)
                              : null,
                          onFile: () => share(true),
                          onCopy: Platform.isWindows
                              ? () => share(false)
                              : null,
                          copyLabel: 'Copy text',
                        )
                      : null,
                  onHistory:
                      widget.historyEngine == null || widget.store == null
                      ? null
                      : () async {
                          final restored = await showNoteHistory(
                            context,
                            widget.historyEngine!,
                            widget.store!,
                            note,
                          );
                          if (!mounted || restored == null) return;
                          notebook[restored.filename] = restored;
                          setState(() => note = restored);
                          widget.onChange?.call();
                        },
                  onAgenda: Theme.of(context).platform == TargetPlatform.android
                      ? addToAgenda
                      : null,
                  onOpen: (source) {
                    rememberSource(note);
                    setState(() => note = source);
                  },
                ),
              ],
            ),
            body: SafeArea(
              child: NoteContent(
                note,
                directory: widget.store?.directory,
                key: ObjectKey(note),
                onWiki: follow,
                onTag: (tag) => Navigator.pop(context, tag),
                onEdit: widget.store == null
                    ? null
                    : (offset) => edit(false, offset),
              ),
            ),
          ),
        ),
      ),
    ),
  );
}

class NoteContent extends StatefulWidget {
  final Directory? directory;
  final Note note;
  final ValueChanged<int?>? onEdit;
  final ValueChanged<String> onWiki;
  final ValueChanged<String> onTag;
  const NoteContent(
    this.note, {
    super.key,
    this.onEdit,
    this.directory,
    required this.onWiki,
    required this.onTag,
  });

  @override
  State<NoteContent> createState() => _NoteContentState();
}

class _NoteContentState extends State<NoteContent> {
  late final tags = _TagBuilder((tag) => widget.onTag(tag));

  @override
  void dispose() {
    tags.dispose();
    super.dispose();
  }

  // Rendered Markdown may omit punctuation or contain a synthetic title.
  // Only position the caret when the clicked text maps to the source.
  int? sourceOffset(Offset position) {
    final hit = HitTestResult();
    WidgetsBinding.instance.hitTestInView(
      hit,
      position,
      View.of(context).viewId,
    );
    for (final entry in hit.path) {
      final paragraph = entry.target;
      if (paragraph is! RenderParagraph) continue;
      final visible = paragraph.text.toPlainText(includeSemanticsLabels: false);
      final index = paragraph
          .getPositionForOffset(paragraph.globalToLocal(position))
          .offset;
      final source = widget.note.markdown;
      final start = source.indexOf(visible);
      if (start >= 0 && start == source.lastIndexOf(visible)) {
        return start + index;
      }
      for (final word in RegExp(r'[^\s\uFFFC]+').allMatches(visible)) {
        if (word.start > index || word.end < index) continue;
        final token = word[0]!;
        final at = source.indexOf(token);
        if (at >= 0 && at == source.lastIndexOf(token)) {
          return at + index - word.start;
        }
      }
      break;
    }
    return null;
  }

  Widget selectable(Widget content) => SelectionArea(
    child: widget.onEdit == null
        ? content
        : Semantics(
            onTapHint: 'Edit note',
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTapUp: (details) =>
                  widget.onEdit!(sourceOffset(details.globalPosition)),
              child: content,
            ),
          ),
  );

  Future<void> openLink(
    BuildContext context,
    String label,
    String? href,
  ) async {
    if (href == WikiSyntax.hrefFor(label)) {
      widget.onWiki(label);
      return;
    }
    final uri = Uri.tryParse(href ?? '');
    if (uri != null &&
        {'http', 'https'}.contains(uri.scheme) &&
        uri.host.isNotEmpty) {
      try {
        if (await launchUrl(uri, mode: LaunchMode.externalApplication)) return;
      } on PlatformException {
        // No browser available.
      }
    }
    if (context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Could not open this link.')),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final text = theme.textTheme;
    final colors = theme.colorScheme;
    final paragraph = text.bodyLarge!.copyWith(
      height: 1.55,
      color: colors.onSurface,
    );
    return SingleChildScrollView(
      primary: false,
      padding: const EdgeInsets.all(22),
      child: Align(
        alignment: Alignment.topCenter,
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 720),
          child: SizedBox(
            width: double.infinity,
            child: selectable(
              MarkdownBody(
                data: '# ${widget.note.title}\n\n${widget.note.body}',
                inlineSyntaxes: noteSyntaxes(),
                builders: {'hashtag': tags},
                extensionSet: md.ExtensionSet.gitHubFlavored,
                onTapLink: (label, href, _) => openLink(context, label, href),
                imageBuilder: (uri, title, alt) {
                  final label = alt ?? title ?? 'Image';
                  final directory = widget.directory;
                  if (directory == null || uri.hasScheme || uri.hasAuthority) {
                    return Text(label);
                  }
                  return NoteImage(
                    NoteImages(directory),
                    widget.note.filename,
                    uri,
                    label,
                  );
                },
                checkboxBuilder: (checked) => Icon(
                  checked ? Icons.check_box : Icons.check_box_outline_blank,
                  color: colors.primary,
                  size: 21,
                  semanticLabel: checked ? 'Completed' : 'To do',
                ),
                styleSheet: MarkdownStyleSheet(
                  p: paragraph,
                  h1: text.headlineMedium!.copyWith(
                    fontWeight: FontWeight.w600,
                  ),
                  h2: text.titleLarge!.copyWith(color: colors.primary),
                  h3: text.titleMedium,
                  a: TextStyle(
                    color: colors.primary,
                    decoration: TextDecoration.underline,
                  ),
                  listBullet: paragraph,
                  blockSpacing: 16,
                  code: TextStyle(
                    fontSize: 15,
                    fontFamily: 'monospace',
                    color: colors.onSurface,
                    backgroundColor: colors.surfaceContainerHigh,
                  ),
                  codeblockDecoration: BoxDecoration(
                    color: colors.surfaceContainerHigh,
                    borderRadius: BorderRadius.circular(10),
                  ),
                  blockquote: paragraph,
                  blockquoteDecoration: BoxDecoration(
                    color: colors.surfaceContainer,
                    border: Border(
                      left: BorderSide(color: colors.primary, width: 3),
                    ),
                  ),
                  tableHead: paragraph.copyWith(fontWeight: FontWeight.bold),
                  tableBody: paragraph,
                  tableBorder: TableBorder.all(color: colors.outlineVariant),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _TagBuilder extends MarkdownElementBuilder {
  _TagBuilder(this.onTag);
  final ValueChanged<String> onTag;
  final _taps = <String, TapGestureRecognizer>{};

  void dispose() {
    for (final tap in _taps.values) {
      tap.dispose();
    }
  }

  @override
  Widget visitElementAfterWithContext(
    BuildContext context,
    md.Element element,
    TextStyle? preferredStyle,
    TextStyle? parentStyle,
  ) {
    final colors = Theme.of(context).colorScheme;
    final tag = element.textContent;
    return Text.rich(
      TextSpan(
        text: tag,
        recognizer: _taps.putIfAbsent(
          tag,
          () => TapGestureRecognizer()..onTap = () => onTag(tag),
        ),
        style: (parentStyle ?? const TextStyle()).merge(tagStyle(colors)),
      ),
    );
  }
}
