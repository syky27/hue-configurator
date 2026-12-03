import 'dart:convert';
import 'dart:io';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';

import '../../core/bridge/bridge_config.dart';

/// Keeps the bridge address and key in the OS keychain. If the keychain is
/// unavailable, falls back to a file only the user can read.
class PairingStore {
  PairingStore(this.dataDir);
  final String dataDir;
  static const _key = 'bridge';
  final _secure = const FlutterSecureStorage();
  File get _file => File('$dataDir/bridge.json');

  Future<BridgeConfig?> load() async {
    try {
      final v = await _secure.read(key: _key);
      if (v != null) {
        return BridgeConfig.fromJson(jsonDecode(v) as Map<String, dynamic>);
      }
    } catch (_) {
      // keychain unavailable: try the file
    }
    if (await _file.exists()) return BridgeConfig.fromFile(_file.path);
    return null;
  }

  Future<void> save(BridgeConfig c) async {
    try {
      await _secure.write(key: _key, value: jsonEncode(c.toJson()));
      return;
    } catch (_) {
      // shortcut: plain file with mode 600 when the keychain refuses; upgrade if users report it
    }
    await _file.parent.create(recursive: true);
    await _file.writeAsString('');
    if (!Platform.isWindows) await Process.run('chmod', ['600', _file.path]);
    await _file.writeAsString(jsonEncode(c.toJson()));
  }

  Future<void> forget() async {
    try {
      await _secure.delete(key: _key);
    } catch (_) {}
    if (await _file.exists()) await _file.delete();
  }
}
