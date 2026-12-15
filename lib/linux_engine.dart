import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'git_engine.dart';

/// Linux data lives outside the checkout. The loopback demo uses a temporary
/// profile and never talks to Secret Service.
class LinuxGitEngine extends NativeGitEngine {
  LinuxGitEngine(this.home, {this.sessionOnly = false});

  factory LinuxGitEngine.fromEnvironment(Map<String, String> env) {
    final data = env['XDG_DATA_HOME'];
    final base = data != null && data.startsWith('/')
        ? data
        : '${env['HOME']}/.local/share';
    final home = env['ANGOON_LAB_HOME'] ?? '$base/angoon-lab';
    if (!home.startsWith('/') || home == '/') {
      throw ArgumentError(
        'ANGOON_LAB_HOME doit désigner un dossier absolu dédié.',
      );
    }
    return LinuxGitEngine(
      Directory(home),
      sessionOnly: env['ANGOON_SESSION_KEY'] == '1',
    );
  }

  final Directory home;
  final bool sessionOnly;
  Uint8List? _sessionKey;
  String? _sessionPublic;

  File get _publicFile =>
      File('${home.path}/${sessionOnly ? 'session' : 'identity'}.pub');
  @override
  Future<String> get root async => home.path;

  @override
  Future<String?> publicKey() async {
    if (sessionOnly) return _sessionPublic;
    if (!await _publicFile.exists()) return null;
    final key = (await _publicFile.readAsString()).trim();
    if (!key.startsWith('ssh-ed25519 ')) {
      throw StateError('Clé publique Linux illisible.');
    }
    return key;
  }

  // The keyring identifies each private key by its public counterpart.
  // Never send the secret in command arguments, logs or environment variables.
  List<String> _attributes(String publicLine) => [
    'application',
    'angoon-lab',
    'public-key',
    publicLine,
  ];

  @override
  Future<void> storeIdentity(String publicLine, Uint8List bytes) async {
    if (await publicKey() != null) {
      throw StateError('Une identité existe déjà.');
    }
    await home.create(recursive: true);
    if (sessionOnly) {
      // A Flutter hot restart discards the old in-memory identity.
      final pending = File('${_publicFile.path}.new');
      await pending.create(exclusive: true);
      await pending.writeAsString('$publicLine\n', flush: true);
      await pending.rename(_publicFile.path);
      _sessionKey = Uint8List.fromList(bytes);
      _sessionPublic = publicLine;
      return;
    }
    final process = await Process.start('secret-tool', [
      'store',
      '--label=Angoon · Clé SSH Linux',
      ..._attributes(publicLine),
    ]);
    unawaited(process.stdout.drain<void>());
    unawaited(process.stderr.drain<void>());
    process.stdin.add(bytes);
    await process.stdin.close();
    if (await process.exitCode != 0) {
      throw StateError(
        'Impossible de sauvegarder la clé. Déverrouille le trousseau Linux.',
      );
    }
    await _publicFile.create(exclusive: true);
    await _publicFile.writeAsString('$publicLine\n', flush: true);
  }

  @override
  Future<Uint8List> unlock() async {
    // A preloaded disposable repository has no identity until the first fetch.
    if (sessionOnly && _sessionKey == null) await createKey();
    if (_sessionKey != null) return Uint8List.fromList(_sessionKey!);
    final line = await publicKey();
    if (line == null) throw StateError('Génère une clé Linux.');
    final result = await Process.run('secret-tool', [
      'lookup',
      ..._attributes(line),
    ], stdoutEncoding: null);
    final bytes = result.stdout as Uint8List;
    if (result.exitCode != 0 || bytes.isEmpty) {
      throw StateError('Clé introuvable. Vérifie le trousseau Linux.');
    }
    return bytes;
  }

  void dispose() {
    final bytes = _sessionKey;
    if (bytes != null) clearKeyBytes(bytes);
    _sessionKey = null;
    _sessionPublic = null;
  }
}
