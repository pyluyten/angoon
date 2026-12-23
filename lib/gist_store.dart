import 'dart:convert';
import 'dart:io';
import 'dart:typed_data' show BytesBuilder;

import 'package:flutter/services.dart';

import 'gist.dart';
import 'git_engine.dart' show clearKeyBytes;

/// One protected record per profile. Keep the destination inside the
/// record so changing ordinary preferences cannot redirect a saved token.
class GistStore {
  const GistStore(this.profile);
  final String profile;
  static const _channel = MethodChannel('angoon/storage');

  Future<String?> read(String endpoint) async {
    final bytes = await access('gistRead');
    if (bytes == null) return null;
    try {
      final record = jsonDecode(utf8.decode(bytes));
      return record['url'] == endpoint ? record['token'] as String : null;
    } finally {
      clearKeyBytes(bytes);
    }
  }

  Future<void> save(String endpoint, String token) async {
    if (gistUri(endpoint) == null || token.trim().isEmpty) {
      throw const FormatException();
    }
    final bytes = utf8.encode(
      jsonEncode({'url': endpoint, 'token': token.trim()}),
    );
    try {
      await access('gistSave', bytes);
    } finally {
      clearKeyBytes(bytes);
    }
  }

  Future<void> forget() async {
    await access('gistForget');
  }

  Future<Uint8List?> access(String method, [Uint8List? bytes]) async {
    if (!Platform.isLinux) {
      return _channel.invokeMethod<Uint8List>(method, {'secret': ?bytes});
    }
    final command = switch (method) {
      'gistRead' => 'lookup',
      'gistForget' => 'clear',
      _ => 'store',
    };
    final process = await Process.start('secret-tool', [
      command,
      if (bytes != null) '--label=Angoon · Gist token',
      'application',
      'angoon',
      'purpose',
      'gist',
      'profile',
      profile,
    ]);
    final output = process.stdout.fold(
      BytesBuilder(),
      (buffer, chunk) => buffer..add(chunk),
    );
    final errors = process.stderr.drain<void>();
    try {
      if (bytes != null) process.stdin.add(bytes);
      await process.stdin.close();
      final status = await process.exitCode.timeout(
        const Duration(seconds: 30),
      );
      await errors;
      final data = (await output).takeBytes();
      if (status != 0) throw StateError('Keyring unavailable or token absent.');
      return data.isEmpty ? null : data;
    } finally {
      process.kill();
    }
  }
}
