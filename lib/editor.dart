import 'dart:async';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import 'markdown_controller.dart';
import 'markdown_shortcuts.dart';
import 'note_store.dart';
import 'notes.dart';

Future<Note?> editNote(
  BuildContext context,
  NoteStore store, [
  Note? existing,
]) async {
  final note =
      existing ??
      await showDialog<Note>(context: context, builder: (_) => _NewNote(store));
  if (note == null || !context.mounted) return null;
  return Navigator.of(
    context,
    rootNavigator: true,
  ).push<Note>(MaterialPageRoute(builder: (_) => NoteEditor(store, note)));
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
  const NoteEditor(this.store, this.note, {super.key});
  final NoteStore store;
  final Note note;
  @override
  State<NoteEditor> createState() => _EditorState();
}

class _EditorState extends State<NoteEditor> with WidgetsBindingObserver {
  late Note saved = widget.note;
  late final text = MarkdownController(text: saved.markdown);
  late final focus = FocusNode(onKeyEvent: handleKey);

  KeyEventResult handleKey(FocusNode node, KeyEvent event) {
    if (!MarkdownController.desktop(context)) return KeyEventResult.ignored;
    final keys = HardwareKeyboard.instance;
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

  Timer? pending;
  bool saving = false, closing = false;
  String? error;
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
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
        if (closing) Navigator.pop(context, saved);
      }
    }
  }

  void finish() {
    closing = true;
    save();
  }

  @override
  Widget build(BuildContext context) => PopScope<Note>(
    canPop: false,
    onPopInvokedWithResult: (done, _) {
      if (!done) finish();
    },
    child: Scaffold(
      appBar: AppBar(
        leading: BackButton(onPressed: finish),
        title: Column(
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
          IconButton(
            tooltip: 'Done',
            onPressed: finish,
            icon: const Icon(Icons.check),
          ),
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
                  child: TextField(
                    controller: text,
                    focusNode: focus,
                    autofocus: true,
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
                    onChanged: scheduleSave,
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    ),
  );
}
