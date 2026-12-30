import 'package:material_ui/material_ui.dart';

import 'git_engine.dart';
import 'native/api/git.dart' show SyncAction, SyncStatus;
import 'sync_page.dart';

/// The local snapshot remains useful even when the SSH check fails.
mixin NotebookSync<T extends StatefulWidget> on State<T> {
  SyncEngine? _engine;
  SyncStatus? _local;
  bool? _remoteDiffers;
  int _session = 0;
  int _read = 0;

  int? get lastCommitSeconds => _local?.lastCommitSeconds;

  bool get syncPending {
    final s = _local;
    if (s == null) return false;
    return s.blocked ||
        s.changes.isNotEmpty ||
        (_remoteDiffers ?? ((s.ahead ?? 0) > 0 || (s.behind ?? 0) > 0));
  }

  // Check the server once on entering a repository. Edits only reread local state.
  Future<void> refreshSync(SyncEngine? engine) async {
    if (!mounted) return;
    final entering = !identical(engine, _engine);
    if (entering) {
      _session++;
      _engine = engine;
      _local = null;
      _remoteDiffers = null;
    }
    if (engine == null) return;
    final session = _session;
    final read = ++_read;
    try {
      final status = await engine.sync(SyncAction.inspect);
      if (!mounted || session != _session) return;
      if (read == _read) setState(() => _local = status);
      if (!entering) return;
      final remote = await engine.sync(SyncAction.probe);
      if (!mounted || session != _session) return;
      setState(() => _remoteDiffers = remote.remoteDiffers);
    } catch (_) {
      // Sync shows detailed errors and provides a manual retry.
    }
  }

  Future<void> openSync(SyncEngine engine) async {
    final session = ++_session;
    await showSync(
      context,
      engine,
      initial: _local,
      onFetched: () {
        // Only a successful fetch supersedes the last advertised remote tip.
        if (mounted && session == _session) _remoteDiffers = null;
      },
    );
  }
}
