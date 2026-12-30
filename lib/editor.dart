import 'note_menu.dart';
import 'note_selection.dart';
import 'desktop_shortcuts.dart';

import 'dart:async';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import 'insert_image.dart';
import 'insert_link.dart';
import 'note_images.dart';
import 'markdown_controller.dart';
import 'markdown_shortcuts.dart';
import 'note_store.dart';
import 'notes.dart';

Future<Note?> editNote(
  BuildContext context,
  NoteStore store,
  Iterable<Note> notebook, [
  Note? existing,
  bool find = false,
  int? offset,
  VoidCallback? onClose,
]) async {
  Note? last;
  var current = existing;
  while (true) {
    if (!context.mounted) break;
    final note =
        current ??
        await showDialog<Note>(
          context: context,
          builder: (_) => _NewNote(store),
        );
    if (note == null || !context.mounted) break;
    var createNext = false;
    last = await Navigator.of(context, rootNavigator: true).push<Note>(
      MaterialPageRoute(
        builder: (_) => NoteEditor(
          store,
          note,
          notebook: notebook,
          find: find,
          offset: offset,
          onClose: onClose,
          onNew: () => createNext = true,
        ),
      ),
    );
    if (!createNext || last == null) break;
    notebook = [
      ...notebook.where((item) => item.filename != last!.filename),
      last,
    ];
    current = null;
    find = false;
    offset = null;
  }
  return last;
}

class _NewNote extends StatefulWidget {
  const _NewNote(this.store);
  final NoteStore store;
  @override
  State<_NewNote> createState() => _NewNoteState();
}

class _NewNoteState extends State<_NewNote> {
  final name = TextEditingController();
  String? error;
  bool busy = false;
  void suggest() {
    name.text = suggestedName(DateTime.now());
    name.selection = TextSelection(
      baseOffset: 0,
      extentOffset: name.text.length,
    );
  }

  @override
  void initState() {
    super.initState();
    suggest();
  }

  @override
  void dispose() {
    name.dispose();
    super.dispose();
  }

  Future<void> create() async {
    if (busy) return;
    setState(() => busy = true);
    try {
      final note = await widget.store.create(name.text);
      if (mounted) Navigator.pop(context, note);
    } catch (e) {
      if (mounted) {
        setState(() {
          busy = false;
          error = e is FormatException
              ? e.message
              : 'Could not create the note. Check the name and folder.';
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) => PopScope(
    canPop: !busy,
    child: AlertDialog(
      title: const Text('New note'),
      scrollable: true,
      content: TextField(
        controller: name,
        autofocus: true,
        enabled: !busy,
        onSubmitted: (_) => create(),
        decoration: InputDecoration(
          labelText: 'File name',
          suffixText: '.md',
          errorText: error,
          errorMaxLines: 3,
          suffixIcon: IconButton(
            tooltip: 'Use timestamp',
            icon: const Icon(Icons.schedule),
            onPressed: suggest,
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: busy ? null : () => Navigator.pop(context),
          child: const Text('Cancel'),
        ),
        FilledButton(
          onPressed: busy ? null : create,
          child: const Text('Create'),
        ),
      ],
    ),
  );
}

class NoteEditor extends StatefulWidget {
  const NoteEditor(
    this.store,
    this.note, {
    super.key,
    this.notebook = const [],
    this.find = false,
    this.onNew,
    this.onClose,
    this.offset,
  });
  final int? offset;
  final VoidCallback? onNew, onClose;
  final bool find;
  final Iterable<Note> notebook;
  final NoteStore store;
  final Note note;
  @override
  State<NoteEditor> createState() => _EditorState();
}

class _EditorState extends State<NoteEditor> with WidgetsBindingObserver {
  late Note saved = widget.note;
  late final text = MarkdownController(text: saved.markdown);
  late final focus = FocusNode(onKeyEvent: handleKey);

  late bool finding = widget.find;
  final query = TextEditingController();
  late final queryFocus = FocusNode(
    onKeyEvent: (_, event) {
      if (event is KeyDownEvent &&
          event.logicalKey == LogicalKeyboardKey.escape) {
        stopFind();
        return KeyEventResult.handled;
      }
      return KeyEventResult.ignored;
    },
  );
  TextSelection beforeFind = const TextSelection.collapsed(offset: 0);
  List<Match> matches = [];
  int current = 0;

  Future<void> editTags() async {
    final before = text.value;
    final updated = await editNoteTags(
      context,
      (note, markdown) async => Note.parse(note.filename, markdown),
      widget.notebook,
      Note.parse(saved.filename, before.text),
    );
    if (!mounted || updated == null || text.text != before.text) return;
    final markdown = updated.markdown;
    final caret = before.selection.extentOffset;
    final suffix = caret < 0 ? '' : before.text.substring(caret);
    final offset = markdown.endsWith(suffix)
        ? markdown.length - suffix.length
        : caret.clamp(0, markdown.length);
    text.value = TextEditingValue(
      text: markdown,
      selection: TextSelection.collapsed(offset: offset),
    );
    focus.requestFocus();
    await save();
  }

  void startFind() {
    if (text.selection.isValid) beforeFind = text.selection;
    setState(() => finding = true);
    query.selection = TextSelection(
      baseOffset: 0,
      extentOffset: query.text.length,
    );
    queryFocus.requestFocus();
    search(query.text);
  }

  void search(String value) {
    matches = value.isEmpty
        ? []
        : RegExp(
            RegExp.escape(value),
            caseSensitive: false,
            unicode: true,
          ).allMatches(text.text).toList();
    showMatch(0);
  }

  void showMatch(int index) {
    setState(() {
      current = matches.isEmpty ? 0 : index % matches.length;
      text.highlightSelection(matches.isNotEmpty);
      text.selection = matches.isEmpty
          ? beforeFind
          : TextSelection(
              baseOffset: matches[current].start,
              extentOffset: matches[current].end,
            );
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted || !finding || !text.selection.isValid) return;
        focus.context
            ?.findAncestorStateOfType<EditableTextState>()
            ?.bringIntoView(text.selection.extent);
      });
    });
  }

  void stopFind() {
    setState(() {
      finding = false;
      matches = [];
      text.highlightSelection(false);
    });
    focus.requestFocus();
  }

  Widget findBar() => Row(
    children: [
      Expanded(
        child: TextField(
          focusNode: queryFocus,
          controller: query,
          autofocus: true,
          decoration: InputDecoration(
            hintText: 'Find in note',
            border: InputBorder.none,
            suffixText: query.text.isEmpty
                ? null
                : '${matches.isEmpty ? 0 : current + 1}/${matches.length}',
          ),
          onChanged: search,
          textInputAction: TextInputAction.search,
          onEditingComplete: () => showMatch(current + 1),
        ),
      ),
      IconButton(
        tooltip: 'Previous match',
        onPressed: matches.isEmpty ? null : () => showMatch(current - 1),
        icon: const Icon(Icons.keyboard_arrow_up),
      ),
      IconButton(
        tooltip: 'Next match',
        onPressed: matches.isEmpty ? null : () => showMatch(current + 1),
        icon: const Icon(Icons.keyboard_arrow_down),
      ),
    ],
  );

  KeyEventResult handleKey(FocusNode node, KeyEvent event) {
    if (!MarkdownController.desktop(context)) return KeyEventResult.ignored;
    final keys = HardwareKeyboard.instance;
    if (!closing &&
        event is KeyDownEvent &&
        event.logicalKey == LogicalKeyboardKey.keyF &&
        (keys.isControlPressed || keys.isMetaPressed)) {
      startFind();
      return KeyEventResult.handled;
    }
    if (closing ||
        event is KeyUpEvent ||
        keys.isControlPressed ||
        keys.isMetaPressed) {
      return KeyEventResult.ignored;
    }
    final before = text.text;
    final handled = markdownShortcut(
      text,
      event.logicalKey,
      shift: keys.isShiftPressed,
      alt: keys.isAltPressed,
    );
    if (before != text.text) scheduleSave(text.text);
    return handled ? KeyEventResult.handled : KeyEventResult.ignored;
  }

  bool pasting = false;

  Future<void> paste({Uint8List? inserted, EditableTextState? toolbar}) async {
    if (pasting || closing) return;
    pasting = true;
    final before = text.value;
    toolbar?.hideToolbar();
    try {
      Uint8List? png;
      PlatformException? imageError;
      try {
        png = await clipboardImage(inserted);
      } on PlatformException catch (e) {
        imageError = e;
      }
      if (!mounted || closing || text.text != before.text) return;
      final image = png;
      if (image == null && toolbar != null) {
        if (toolbar.mounted) {
          await toolbar.pasteText(SelectionChangedCause.toolbar);
        }
        return;
      }
      final String? replacement;
      if (image == null) {
        replacement = (await Clipboard.getData(Clipboard.kTextPlain))?.text;
        if (replacement == null && imageError != null) throw imageError;
      } else {
        replacement = await showDialog<String>(
          context: context,
          barrierDismissible: false,
          builder: (_) => InsertImageDialog(
            NoteImages(widget.store.directory),
            saved.filename,
            image,
          ),
        );
      }
      if (!mounted ||
          closing ||
          replacement == null ||
          text.text != before.text) {
        return;
      }
      final range = before.selection.isValid
          ? before.selection
          : TextSelection.collapsed(offset: before.text.length);
      text.value = TextEditingValue(
        text: before.text.replaceRange(range.start, range.end, replacement),
        selection: TextSelection.collapsed(
          offset: range.start + replacement.length,
        ),
      );
      focus.requestFocus();
      scheduleSave(text.text);
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(switch (e) {
              FormatException() => e.message,
              PlatformException(message: final message?)
                  when message.isNotEmpty =>
                message,
              _ => 'Could not paste this clipboard content.',
            }),
          ),
        );
      }
    } finally {
      pasting = false;
    }
  }

  Future<void> insertLink(EditableTextState editor) async {
    final before = text.value;
    editor.hideToolbar();
    final link = await showDialog<String>(
      context: context,
      builder: (_) => InsertLinkDialog(
        widget.notebook,
        Note.parse(saved.filename, before.text),
      ),
    );
    if (!mounted ||
        !editor.mounted ||
        closing ||
        link == null ||
        text.text != before.text) {
      return;
    }
    // Long press can select a word automatically. Keep it intact.
    final offset = before.selection.isValid
        ? before.selection.end
        : before.text.length;
    focus.requestFocus();
    editor.userUpdateTextEditingValue(
      TextEditingValue(
        text: before.text.replaceRange(offset, offset, link),
        selection: TextSelection.collapsed(offset: offset + link.length),
      ),
      SelectionChangedCause.toolbar,
    );
  }

  Widget contextMenu(BuildContext context, EditableTextState state) {
    final items = [...state.contextMenuButtonItems];
    final index = items.indexWhere(
      (item) => item.kind == ContextMenuButtonKind.paste,
    );
    final button = ContextMenuButtonItem(
      kind: ContextMenuButtonKind.paste,
      onPressed: () => paste(toolbar: state),
    );
    // Flutter may omit Paste when the clipboard has an image but no text.
    if (index < 0) {
      items.add(button);
    } else {
      items[index] = button;
    }
    items.insert(
      index < 0 ? items.length : index + 1,
      ContextMenuButtonItem(
        label: 'Insert note link',
        onPressed: () => insertLink(state),
      ),
    );
    return AdaptiveTextSelectionToolbar.buttonItems(
      anchors: state.contextMenuAnchors,
      buttonItems: items,
    );
  }

  Timer? pending;
  bool saving = false, closing = false;
  String? error;
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    if (widget.offset case final offset?) {
      text.selection = TextSelection.collapsed(offset: offset);
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state != AppLifecycleState.resumed && pending != null) save();
  }

  void scheduleSave(String _) {
    if (error != null || closing) return;
    final firstChange = pending == null;
    pending?.cancel();
    pending = Timer(const Duration(milliseconds: 300), save);
    if (firstChange) setState(() {});
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    pending?.cancel();
    query.dispose();
    queryFocus.dispose();
    focus.dispose();
    text.dispose();
    super.dispose();
  }

  // Serialize writes and coalesce keystrokes while a write is in flight.
  Future<void> save() async {
    pending?.cancel();
    pending = null;
    if (saving) return;
    setState(() {
      saving = true;
      error = null;
    });
    try {
      while (mounted && pending == null && text.text != saved.markdown) {
        saved = await widget.store.save(saved, text.text);
      }
    } catch (e) {
      pending?.cancel();
      pending = null;
      error = e is FormatException
          ? e.message
          : 'Could not save on this device.';
      closing = false;
    } finally {
      if (mounted) {
        setState(() => saving = false);
        if (closing) {
          afterSave?.call();
          Navigator.pop(context, saved);
        }
      }
    }
  }

  VoidCallback? afterSave;
  void finish([VoidCallback? next]) {
    if (closing) return;
    afterSave = next;
    closing = true;
    save();
  }

  @override
  Widget build(BuildContext context) => DesktopShortcuts(
    save: save,
    close: () => finish(widget.onClose),
    create: widget.onNew == null ? null : () => finish(widget.onNew),
    child: PopScope<Note>(
      canPop: false,
      onPopInvokedWithResult: (done, _) {
        if (!done) finding ? stopFind() : finish();
      },
      child: Scaffold(
        appBar: AppBar(
          leading: BackButton(onPressed: finding ? stopFind : finish),
          titleSpacing: finding ? 0 : null,
          title: finding
              ? findBar()
              : Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(saved.filename, overflow: TextOverflow.ellipsis),
                    Text(
                      error != null
                          ? 'Unsaved'
                          : pending != null
                          ? 'Pending changes'
                          : saving
                          ? 'Saving…'
                          : 'Saved on this device',
                      style: Theme.of(context).textTheme.labelSmall,
                    ),
                  ],
                ),
          actions: [
            if (finding)
              IconButton(
                tooltip: 'Edit here',
                onPressed: stopFind,
                icon: const Icon(Icons.edit_outlined),
              )
            else ...[
              NoteTools(onFind: startFind, onTags: editTags),
              IconButton(
                tooltip: 'Done',
                onPressed: finish,
                icon: const Icon(Icons.check),
              ),
            ],
          ],
        ),
        body: SafeArea(
          child: Column(
            children: [
              if (error != null)
                MaterialBanner(
                  content: Text(error!),
                  actions: [
                    TextButton(
                      onPressed: () =>
                          Clipboard.setData(ClipboardData(text: text.text)),
                      child: const Text('Copy'),
                    ),
                    TextButton(onPressed: save, child: const Text('Try again')),
                    TextButton(
                      onPressed: () async {
                        final discard = await showDialog<bool>(
                          context: context,
                          builder: (ctx) => AlertDialog(
                            title: const Text('Discard unsaved changes?'),
                            actions: [
                              TextButton(
                                onPressed: () => Navigator.pop(ctx, false),
                                child: const Text('Keep writing'),
                              ),
                              TextButton(
                                onPressed: () => Navigator.pop(ctx, true),
                                child: const Text('Discard'),
                              ),
                            ],
                          ),
                        );
                        if (discard == true && context.mounted) {
                          Navigator.pop(context, saved);
                        }
                      },
                      child: const Text('Exit'),
                    ),
                  ],
                ),
              Expanded(
                child: Center(
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 780),
                    child: Actions(
                      actions: {
                        PasteTextIntent: CallbackAction<PasteTextIntent>(
                          onInvoke: (_) => paste(),
                        ),
                      },
                      child: TextField(
                        contextMenuBuilder: contextMenu,
                        contentInsertionConfiguration: Platform.isAndroid
                            ? ContentInsertionConfiguration(
                                allowedMimeTypes: const [
                                  'image/png',
                                  'image/jpeg',
                                  'image/webp',
                                  'image/gif',
                                ],
                                onContentInserted: (content) {
                                  if (content.data != null) {
                                    paste(inserted: content.data);
                                  }
                                },
                              )
                            : null,
                        controller: text,
                        focusNode: focus,
                        autofocus: !finding,
                        onTap: finding ? stopFind : null,
                        expands: true,
                        minLines: null,
                        maxLines: null,
                        textAlignVertical: TextAlignVertical.top,
                        keyboardType: TextInputType.multiline,
                        textCapitalization: TextCapitalization.sentences,
                        smartQuotesType: SmartQuotesType.disabled,
                        smartDashesType: SmartDashesType.disabled,
                        style: Theme.of(context).textTheme.bodyLarge
                            ?.copyWith(height: 1.55),
                        decoration: const InputDecoration(
                          contentPadding: EdgeInsets.all(20),
                          border: InputBorder.none,
                          hintText: 'Write your note in Markdown…',
                        ),
                        onChanged: (value) {
                          if (finding) stopFind();
                          scheduleSave(value);
                        },
                      ),
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    ),
  );
}
