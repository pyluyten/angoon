import 'merge_page.dart';

import 'package:material_ui/material_ui.dart';

import 'git_engine.dart';
import 'native/api/git.dart' show SyncAction, SyncStatus;

Future<void> showSync(
  BuildContext context,
  SyncEngine engine, {
  SyncStatus? initial,
  VoidCallback? onFetched,
}) async {
  final synced = await Navigator.push<bool>(
    context,
    MaterialPageRoute<bool>(
      builder: (_) => SyncPage(engine, initial: initial, onFetched: onFetched),
    ),
  );
  if (synced == true && context.mounted) {
    ScaffoldMessenger.of(context)
        .showSnackBar(const SnackBar(content: Text('Notes synchronized')));
  }
}

class SyncPage extends StatefulWidget {
  const SyncPage(this.engine, {super.key, this.initial, this.onFetched});
  final VoidCallback? onFetched;
  final SyncStatus? initial;
  final SyncEngine engine;
  @override
  State<SyncPage> createState() => _SyncPageState();
}

class _SyncPageState extends State<SyncPage> {
  SyncStatus? status;
  SyncAction? busy;
  String? error;
  String? result;
  TimeOfDay? checked;
  final message = TextEditingController(text: 'Update notes');
  @override
  void initState() {
    super.initState();
    status = widget.initial;
    run(SyncAction.fetch);
  }

  @override
  void dispose() {
    message.dispose();
    super.dispose();
  }

  Future<void> resolve() async {
    final merged = await Navigator.push<SyncStatus>(
      context,
      MaterialPageRoute(
        builder: (_) => MergePage(widget.engine as MergeEngine),
      ),
    );
    if (!mounted) return;
    if (merged == null) return;
    setState(() {
      status = merged;
      checked = TimeOfDay.now();
      result = 'Merge saved on this device. Push changes to share it.';
    });
  }

  Future<void> run(SyncAction action) async {
    if (busy != null) return;
    if (action == SyncAction.commit) FocusScope.of(context).unfocus();
    var committed = false;
    setState(() {
      busy = action;
      error = null;
      result = null;
    });
    try {
      if (action == SyncAction.fetch) {
        final local = await widget.engine.sync(SyncAction.inspect);
        if (!mounted) return;
        setState(() => status = local);
      }
      if (action == SyncAction.commit) {
        final saved = await widget.engine.sync(
          SyncAction.commit,
          message: message.text.trim(),
          expected: status!.changes,
        );
        if (!mounted) return;
        committed = true;
        setState(() {
          status = saved;
          message.text = 'Update notes';
          busy = SyncAction.go;
        });
        if (saved.blocked || saved.changes.isNotEmpty) return;
        if ((saved.behind ?? 0) > 0) {
          if (widget.engine is MergeEngine) await resolve();
          return;
        }
        action = SyncAction.go;
      }
      final updated = await widget.engine.sync(action);
      if (!mounted) return;
      status = updated;
      checked = TimeOfDay.now();
      widget.onFetched?.call();
      if (action == SyncAction.go &&
          !updated.blocked &&
          updated.changes.isEmpty &&
          updated.ahead == 0 &&
          updated.behind == 0) {
        Navigator.pop(context, true);
      }
    } catch (e) {
      if (!mounted) return;
      error = committed
          ? 'Commit saved on this device. Sync failed.\n$e'
          : e.toString();
      checked = null;
      try {
        status = await widget.engine.sync(SyncAction.inspect);
      } catch (_) {
        status = null;
      }
    } finally {
      if (mounted) setState(() => busy = null);
    }
  }

  Widget primaryAction() {
    final s = status;
    final String label;
    VoidCallback? press;
    if (busy != null) {
      label = switch (busy) {
        SyncAction.commit => 'Creating commit…',
        SyncAction.go => 'Syncing…',
        _ => 'Checking…',
      };
    } else if (error != null ||
        s == null ||
        checked == null ||
        s.ahead == null ||
        s.behind == null) {
      label = 'Try again';
      press = () => run(SyncAction.fetch);
    } else if (s.blocked) {
      label = 'Check repository';
      press = () => run(SyncAction.fetch);
    } else if (s.changes.isNotEmpty) {
      label = s.behind! > 0 ? 'Commit & Review' : 'Commit & Sync';
      if (message.text.trim().isNotEmpty) press = () => run(SyncAction.commit);
    } else if (s.ahead! > 0 && s.behind! > 0) {
      label = 'Resolve changes';
      if (widget.engine is MergeEngine) press = resolve;
    } else if (s.ahead! > 0 || s.behind! > 0) {
      label = s.ahead! > 0 ? 'Push changes' : 'Pull changes';
      press = () => run(SyncAction.go);
    } else {
      label = 'Done';
      press = () => Navigator.pop(context);
    }
    return Padding(
      padding: const EdgeInsets.fromLTRB(18, 12, 18, 16),
      child: SizedBox(
        width: double.infinity,
        height: 48,
        child: FilledButton(
          onPressed: press,
          child: Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              if (busy != null) ...[
                const SizedBox.square(
                  dimension: 18,
                  child: CircularProgressIndicator(strokeWidth: 2),
                ),
                const SizedBox(width: 12),
              ],
              Text(label),
            ],
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final s = status;
    final theme = Theme.of(context);
    final waiting = busy != null;
    final known = checked != null && s?.ahead != null && s?.behind != null;
    final diverged = known && s!.ahead! > 0 && s.behind! > 0;
    final clean = s != null && !s.blocked && s.changes.isEmpty;
    final same = known && s!.ahead == 0 && s.behind == 0;
    return PopScope(
      canPop: !waiting,
      child: Scaffold(
        appBar: AppBar(title: const Text('Sync')),
        body: SafeArea(
          child: Align(
            alignment: Alignment.topCenter,
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 650),
              child: Column(
                children: [
                  Expanded(
                    child: ListView(
                      padding: const EdgeInsets.all(18),
                      children: [
                        if (s != null)
                          ListTile(
                            contentPadding: EdgeInsets.zero,
                            leading: const Icon(Icons.account_tree_outlined),
                            title: Text(s.branch),
                            subtitle: Text(
                              checked == null
                                  ? 'Git repository'
                                  : 'Checked at ${checked!.format(context)}',
                            ),
                            trailing: IconButton(
                              tooltip: 'Refresh',
                              icon: const Icon(Icons.refresh),
                              onPressed: waiting
                                  ? null
                                  : () => run(SyncAction.fetch),
                            ),
                          ),
                        if (error != null)
                          SelectableText(
                            error!,
                            style: TextStyle(color: theme.colorScheme.error),
                          ),
                        if (result != null)
                          Text(
                            result!,
                            style: TextStyle(color: theme.colorScheme.primary),
                          ),
                        if (s != null) ...[
                          const SizedBox(height: 16),
                          Text(
                            'Local changes',
                            style: theme.textTheme.titleMedium,
                          ),
                          if (s.changes.isEmpty) const Text('No changes.'),
                          for (final change in s.changes)
                            ListTile(
                              dense: true,
                              contentPadding: EdgeInsets.zero,
                              leading: Icon(switch (change[0]) {
                                '+' => Icons.add,
                                'M' => Icons.edit_outlined,
                                'D' => Icons.delete_outline,
                                _ => Icons.warning_amber,
                              }),
                              title: Text(change.substring(2)),
                              subtitle: change.startsWith('D ')
                                  ? const Text('Deleted')
                                  : null,
                            ),
                          if (s.blocked)
                            const Text(
                              'Check the repository. Angoon can only commit added, modified or deleted Markdown notes and PNG files in image/ without conflicts. If a file is marked deleted in Git but still exists in the notes folder, remove it in Angoon or restore it in Git first.',
                            ),
                          if (!s.blocked && s.changes.isNotEmpty) ...[
                            TextField(
                              controller: message,
                              enabled: !waiting,
                              onChanged: (_) => setState(() {}),
                              decoration: const InputDecoration(
                                labelText: 'Commit message',
                              ),
                            ),
                          ],
                          const Divider(height: 40),
                          Text(
                            'Remote status',
                            style: theme.textTheme.titleMedium,
                          ),
                          if (known) ...[
                            ListTile(
                              leading: const Icon(Icons.arrow_upward),
                              title: Text(
                                '${s.ahead} commit${s.ahead == 1 ? '' : 's'} to push',
                              ),
                            ),
                            ListTile(
                              leading: const Icon(Icons.arrow_downward),
                              title: Text(
                                '${s.behind} commit${s.behind == 1 ? '' : 's'} to pull',
                              ),
                            ),
                            if (same && clean)
                              const Text('Everything is up to date.'),
                            if (diverged)
                              const Text(
                                'The branches have diverged. Review the merge before confirming. No files have been replaced.',
                              ),
                            if (!s.blocked &&
                                s.changes.isNotEmpty &&
                                s.behind! > 0)
                              const Text(
                                'Your changes will be committed locally before you review the merge.',
                              ),
                          ] else if (!waiting)
                            const Text(
                              'Remote status unknown. Check your connection and tracking branch.',
                            ),
                        ],
                      ],
                    ),
                  ),
                  primaryAction(),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
