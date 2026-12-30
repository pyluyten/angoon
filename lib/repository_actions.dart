import 'dart:io';

import 'package:url_launcher/url_launcher.dart';
import 'package:material_ui/material_ui.dart';

import 'clone_page.dart';
import 'git_engine.dart';
import 'native/api/git.dart';
import 'repositories.dart';

Future<void> openRepositoryFolder(
  BuildContext context,
  NativeGitEngine repository, {
  Future<bool> Function(Uri) launch = launchUrl,
}) async {
  try {
    final folder = await repository.notebook();
    if (folder != null &&
        await FileSystemEntity.type(folder.path, followLinks: false) ==
            FileSystemEntityType.directory &&
        await launch(folder.absolute.uri)) {
      return;
    }
  } on Exception {
    // The checkout may be gone or the desktop may have no file handler.
  }
  if (context.mounted) {
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(content: Text('Could not open the repository folder.')),
    );
  }
}

Future<bool> addRepository(
  BuildContext context,
  Repositories books, {
  bool linux = false,
  String? demo,
}) async {
  final name = demo != null
      ? legacyBook
      : await showDialog<String>(
          context: context,
          builder: (_) => _NameDialog(books),
        );
  if (name == null || !context.mounted) return false;
  try {
    final engine = demo != null ? books.profile : await books.prepare(name);
    if (!context.mounted) return false;
    final success = await Navigator.push<bool>(
      context,
      MaterialPageRoute(
        builder: (_) => ClonePage(
          engine,
          laboratory: linux,
          demoUrl: demo,
          bookName: bookLabel(name),
        ),
      ),
    );
    if (success != true) return false;
    await books.register(name, engine);
    return true;
  } catch (e) {
    if (context.mounted) {
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text('Could not add repository. $e')));
    }
    return false;
  }
}

class _NameDialog extends StatefulWidget {
  const _NameDialog(this.books);
  final Repositories books;
  @override
  State<_NameDialog> createState() => _NameDialogState();
}

class _NameDialogState extends State<_NameDialog> {
  String name = '';
  String? error;
  void submit() {
    final issue = widget.books.names.contains(name)
        ? 'This name is already in use.'
        : Repositories.validate(name);
    if (issue == null) {
      Navigator.pop(context, name);
    } else {
      setState(() => error = issue);
    }
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: const Text('Add Git repository'),
    scrollable: true,
    content: TextField(
      autofocus: true,
      decoration: InputDecoration(
        labelText: 'Notebook name',
        hintText: 'Work',
        errorText: error,
        errorMaxLines: 2,
      ),
      onChanged: (s) => name = s.trim(),
      onSubmitted: (_) => submit(),
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.pop(context),
        child: const Text('Cancel'),
      ),
      FilledButton(onPressed: submit, child: const Text('Continue')),
    ],
  );
}

Future<bool> removeRepository(
  BuildContext context,
  Repositories books,
  String name,
) async {
  return await showDialog<bool>(
        context: context,
        barrierDismissible: false,
        builder: (_) => _RemoveDialog(books, name),
      ) ??
      false;
}

class _RemoveDialog extends StatefulWidget {
  const _RemoveDialog(this.books, this.name);
  final Repositories books;
  final String name;
  @override
  State<_RemoveDialog> createState() => _RemoveDialogState();
}

class _RemoveDialogState extends State<_RemoveDialog> {
  late final engine = widget.books[widget.name];
  late final inspection = engine.sync(SyncAction.inspect);
  bool deleting = false;
  String? error;
  String typed = '';

  bool clean(SyncStatus? state) =>
      state != null &&
      !state.blocked &&
      state.changes.isEmpty &&
      state.ahead == 0;

  Future<void> remove(SyncStatus? status) async {
    if (deleting) return;
    setState(() => deleting = true);
    try {
      if (clean(status)) {
        final latest = await engine.sync(SyncAction.inspect);
        if (!clean(latest) || latest.branch != status!.branch) {
          throw StateError('The repository has changed. Check its status.');
        }
      }
      await widget.books.remove(widget.name);
      if (mounted) Navigator.pop(context, true);
    } catch (e) {
      if (mounted) {
        setState(() {
          error = 'Could not remove repository. $e';
          deleting = false;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) => PopScope<bool>(
    canPop: !deleting,
    child: FutureBuilder<SyncStatus>(
      future: inspection,
      builder: (context, snapshot) {
        final status = snapshot.data;
        final name = bookLabel(widget.name);
        final ready = snapshot.connectionState == ConnectionState.done;
        final colors = Theme.of(context).colorScheme;
        return AlertDialog(
          scrollable: true,
          title: Text('Remove “$name” from this device?'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text(
                'This deletes the local files and Git history. The server and other notebooks are unaffected. The SSH key stays on this device.',
              ),
              const SizedBox(height: 12),
              if (!ready || deleting)
                const LinearProgressIndicator()
              else if (error != null)
                Text(error!, style: TextStyle(color: colors.error))
              else if (!clean(status)) ...[
                Text(
                  status == null || status.blocked || status.ahead == null
                      ? 'Angoon could not verify that all changes were pushed.'
                      : 'Changed or added files: ${status.changes.length}. Commits ahead at last check: ${status.ahead}.',
                ),
                const SizedBox(height: 12),
                Text('Unpushed changes will be lost. Type “$name” to confirm.'),
                TextField(
                  autocorrect: false,
                  enableSuggestions: false,
                  onChanged: (value) => setState(() => typed = value),
                ),
              ],
            ],
          ),
          actions: [
            TextButton(
              onPressed: deleting ? null : () => Navigator.pop(context, false),
              child: const Text('Cancel'),
            ),
            FilledButton(
              style: FilledButton.styleFrom(
                backgroundColor: colors.error,
                foregroundColor: colors.onError,
              ),
              onPressed:
                  !ready ||
                      deleting ||
                      error != null ||
                      (!clean(status) && typed != name)
                  ? null
                  : () => remove(status),
              child: const Text('Delete'),
            ),
          ],
        );
      },
    ),
  );
}
