import 'dart:async';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import 'markdown_controller.dart';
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
              : 'Création impossible. Vérifie le nom et le dossier.';
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) => PopScope(
    canPop: !busy,
    child: AlertDialog(
      title: const Text('Nouvelle note'),
      scrollable: true,
      content: TextField(
        controller: name,
        autofocus: true,
        enabled: !busy,
        onSubmitted: (_) => create(),
        decoration: InputDecoration(
          labelText: 'Nom du fichier',
          suffixText: '.md',
          errorText: error,
          errorMaxLines: 3,
          suffixIcon: IconButton(
            tooltip: 'Utiliser l’horodatage',
            icon: const Icon(Icons.schedule),
            onPressed: suggest,
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: busy ? null : () => Navigator.pop(context),
          child: const Text('Annuler'),
        ),
        FilledButton(
          onPressed: busy ? null : create,
          child: const Text('Créer'),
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
          : 'Échec de la sauvegarde locale.';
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
                  ? 'Non enregistré'
                  : pending != null
                  ? 'Modifications en attente'
                  : saving
                  ? 'Enregistrement…'
                  : 'Enregistré sur cet appareil',
              style: Theme.of(context).textTheme.labelSmall,
            ),
          ],
        ),
        actions: [
          IconButton(
            tooltip: 'Terminer',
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
                    child: const Text('Copier'),
                  ),
                  TextButton(onPressed: save, child: const Text('Réessayer')),
                  TextButton(
                    onPressed: () async {
                      final discard = await showDialog<bool>(
                        context: context,
                        builder: (ctx) => AlertDialog(
                          title: const Text(
                            'Abandonner les modifications non enregistrées ?',
                          ),
                          actions: [
                            TextButton(
                              onPressed: () => Navigator.pop(ctx, false),
                              child: const Text('Continuer à écrire'),
                            ),
                            TextButton(
                              onPressed: () => Navigator.pop(ctx, true),
                              child: const Text('Abandonner'),
                            ),
                          ],
                        ),
                      );
                      if (discard == true && context.mounted) {
                        Navigator.pop(context, saved);
                      }
                    },
                    child: const Text('Quitter'),
                  ),
                ],
              ),
            Expanded(
              child: Center(
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 780),
                  child: TextField(
                    controller: text,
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
                      hintText: 'Écris ta note en Markdown…',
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
