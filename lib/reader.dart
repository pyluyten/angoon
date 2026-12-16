import 'dart:io';

import 'editor.dart';
import 'git_engine.dart';

import 'package:flutter/services.dart';
import 'package:flutter_markdown_plus/flutter_markdown_plus.dart';
import 'package:markdown/markdown.dart' as md;
import 'package:material_ui/material_ui.dart';
import 'package:url_launcher/url_launcher.dart';

import 'note_store.dart';
import 'notes.dart';

class Reader extends StatefulWidget {
  final Note note;
  final NoteStore? store;
  final VoidCallback? onChange;
  const Reader(this.note, {super.key, this.store, this.onChange});
  @override
  State<Reader> createState() => _ReaderState();
}

class _ReaderState extends State<Reader> {
  late Note note = widget.note;
  bool get tapToEdit =>
      widget.store != null &&
      Theme.of(context).platform == TargetPlatform.android;

  Future<void> edit() async {
    final result = await editNote(context, widget.store!, note);
    if (!mounted) return;
    widget.onChange?.call();
    if (result != null) setState(() => note = result);
  }

  Future<void> share(bool file) async {
    try {
      await AndroidGitEngine.storage.invokeMethod<void>('share', {
        'text': note.markdown,
        if (file) 'file': note.filename.split('/').last,
      });
    } on PlatformException {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Impossible de partager cette note.')),
      );
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      title: Text(note.filename),
      actions: [
        if (Platform.isAndroid)
          PopupMenuButton<bool>(
            tooltip: 'Partager une copie',
            icon: const Icon(Icons.share_outlined),
            onSelected: share,
            itemBuilder: (_) => const [
              PopupMenuItem(value: false, child: Text('Partager le texte')),
              PopupMenuItem(
                value: true,
                child: Text('Partager le fichier .md'),
              ),
            ],
          ),
        if (widget.store != null && !tapToEdit)
          IconButton(
            tooltip: 'Modifier',
            onPressed: edit,
            icon: const Icon(Icons.edit_outlined),
          ),
      ],
    ),
    body: SafeArea(child: NoteContent(note, onEdit: tapToEdit ? edit : null)),
  );
}

class NoteContent extends StatelessWidget {
  final Note note;
  final VoidCallback? onEdit;
  const NoteContent(this.note, {super.key, this.onEdit});

  Widget selectable(Widget content) => SelectionArea(
    child: onEdit == null
        ? content
        : Semantics(
            onTapHint: 'Modifier la note',
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: onEdit,
              child: content,
            ),
          ),
  );

  Future<void> openLink(BuildContext context, String? href) async {
    final uri = Uri.tryParse(href ?? '');
    if (uri != null &&
        {'http', 'https'}.contains(uri.scheme) &&
        uri.host.isNotEmpty) {
      try {
        if (await launchUrl(uri, mode: LaunchMode.externalApplication)) return;
      } on PlatformException {
        // Aucun navigateur disponible.
      }
    }
    if (context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Impossible d’ouvrir ce lien.')),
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
                data: '# ${note.title}\n\n${note.body}',
                extensionSet: md.ExtensionSet.gitHubFlavored,
                onTapLink: (_, href, _) => openLink(context, href),
                imageBuilder: (_, title, alt) => Text(alt ?? title ?? 'Image'),
                checkboxBuilder: (checked) => Icon(
                  checked ? Icons.check_box : Icons.check_box_outline_blank,
                  color: colors.primary,
                  size: 21,
                  semanticLabel: checked ? 'Terminée' : 'À faire',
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
