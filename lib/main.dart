import 'clone_page.dart';
import 'git_engine.dart';

import "package:flutter/services.dart";
import "package:flutter_markdown_plus/flutter_markdown_plus.dart";
import "package:markdown/markdown.dart" as md;
import "package:url_launcher/url_launcher.dart";
import 'package:material_ui/material_ui.dart';

import 'notes.dart';

void main() => runApp(const Angoon());

class Angoon extends StatelessWidget {
  const Angoon({super.key});

  ThemeData theme(Brightness brightness) => ThemeData(
    colorScheme: ColorScheme.fromSeed(
      seedColor: const Color(0xff14685e),
      brightness: brightness,
    ),
  );

  @override
  Widget build(BuildContext context) => MaterialApp(
    title: 'Angoon',
    debugShowCheckedModeBanner: false,
    theme: theme(Brightness.light),
    darkTheme: theme(Brightness.dark),
    home: const Notebook(),
  );
}

class Notebook extends StatefulWidget {
  const Notebook({super.key});
  @override
  State<Notebook> createState() => _NotebookState();
}

class _NotebookState extends State<Notebook> {
  final GitEngine engine = AndroidGitEngine();
  bool cloned = false;
  late Future<List<Note>> notes = load();

  Future<List<Note>> load() async {
    final directory = await engine.notebook();
    cloned = directory != null;
    return directory == null ? loadDemoNotes() : loadRepositoryNotes(directory);
  }

  Future<void> openClone() async {
    final done = await Navigator.push<bool>(
      context,
      MaterialPageRoute(builder: (_) => ClonePage(engine)),
    );
    if (mounted && done == true) {
      search.clear();
      setState(() {
        cloned = true;
        notes = load();
      });
    }
  }

  final search = TextEditingController();

  @override
  void dispose() {
    search.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final text = Theme.of(context).textTheme;
    return Scaffold(
      appBar: AppBar(
        title: const Text('Angoon'),
        leading: Icon(Icons.auto_stories_outlined, color: colors.primary),
        titleSpacing: 0,
        actions: [
          FutureBuilder<List<Note>>(
            future: notes,
            builder: (_, snapshot) =>
                snapshot.connectionState == ConnectionState.done && !cloned
                ? TextButton.icon(
                    onPressed: openClone,
                    icon: const Icon(Icons.download),
                    label: const Text('Cloner'),
                  )
                : const SizedBox.shrink(),
          ),
        ],
      ),
      body: SafeArea(
        child: FutureBuilder<List<Note>>(
          future: notes,
          builder: (context, snapshot) {
            if (snapshot.hasError) {
              return const Center(
                child: Text('Impossible de charger les notes.'),
              );
            }
            if (!snapshot.hasData) {
              return const Center(child: CircularProgressIndicator());
            }
            final results = snapshot.requireData
                .where((note) => note.matches(search.text))
                .toList();
            return Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 16,
                    vertical: 8,
                  ),
                  child: TextField(
                    controller: search,
                    onChanged: (_) => setState(() {}),
                    decoration: InputDecoration(
                      filled: true,
                      fillColor: colors.surfaceContainerHigh,
                      border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(26),
                        borderSide: BorderSide.none,
                      ),
                      prefixIcon: const Icon(Icons.search),
                      hintText: 'Rechercher dans les notes',
                      suffixIcon: search.text.isEmpty
                          ? null
                          : IconButton(
                              tooltip: 'Effacer',
                              icon: const Icon(Icons.close),
                              onPressed: () => setState(search.clear),
                            ),
                    ),
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(20, 14, 20, 6),
                  child: Text(
                    '${cloned ? 'Dépôt Git' : 'Carnet local'}  ·  ${results.length} note${results.length == 1 ? '' : 's'}',
                    style: text.labelLarge?.copyWith(color: colors.primary),
                  ),
                ),
                Expanded(
                  child: results.isEmpty
                      ? const Center(child: Text('Aucune note trouvée'))
                      : ListView.separated(
                          keyboardDismissBehavior:
                              ScrollViewKeyboardDismissBehavior.onDrag,
                          itemCount: results.length,
                          separatorBuilder: (_, _) => const Divider(
                            indent: 20,
                            endIndent: 20,
                            height: 1,
                          ),
                          itemBuilder: (context, i) {
                            final note = results[i];
                            return ListTile(
                              contentPadding: const EdgeInsets.symmetric(
                                horizontal: 20,
                                vertical: 6,
                              ),
                              title: Text(
                                note.title,
                                style: text.titleMedium?.copyWith(
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                              subtitle: Text(
                                note.body.replaceAll(RegExp(r'\s+'), ' '),
                                maxLines: 2,
                                overflow: TextOverflow.ellipsis,
                              ),
                              trailing: Icon(
                                Icons.chevron_right,
                                color: colors.outline,
                              ),
                              onTap: () {
                                FocusScope.of(context).unfocus();
                                Navigator.push(
                                  context,
                                  MaterialPageRoute<void>(
                                    builder: (_) => Reader(note),
                                  ),
                                );
                              },
                            );
                          },
                        ),
                ),
              ],
            );
          },
        ),
      ),
    );
  }
}

class Reader extends StatelessWidget {
  final Note note;
  const Reader(this.note, {super.key});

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
    return Scaffold(
      appBar: AppBar(title: Text(note.filename)),
      body: SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(22),
          child: SelectionArea(
            child: MarkdownBody(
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
                h1: text.headlineMedium!.copyWith(fontWeight: FontWeight.w600),
                h2: text.titleLarge!.copyWith(color: colors.primary),
                h3: text.titleMedium,
                a: TextStyle(
                  color: colors.primary,
                  decoration: TextDecoration.underline,
                ),
                listBullet: paragraph,
                blockSpacing: 16,
                code: TextStyle(
                  fontFamily: 'monospace',
                  color: colors.onSurface,
                  backgroundColor: colors.surfaceContainerHigh,
                ),
                codeblockDecoration: BoxDecoration(
                  color: colors.surfaceContainerHigh,
                  borderRadius: BorderRadius.circular(10),
                ),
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
    );
  }
}
