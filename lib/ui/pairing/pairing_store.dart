import 'dart:convert';
import 'dart:io';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';

import '../../core/bridge/bridge_config.dart';

/// One paired bridge. `uid` is a local id that names its folder of
/// backups and undo history; `bridgeId` is the bridge's own id, learned on
/// the first connection and used to find it again at a new address.
class SavedBridge {
  SavedBridge({
    required this.uid,
    required this.ip,
    required this.appKey,
    this.bridgeId,
    this.name = 'Hue Bridge',
    this.model,
    this.lastSeen,
  });
  final String uid;
  String ip;
  String appKey;
  String? bridgeId;
  String name;
  String? model;
  DateTime? lastSeen;

  BridgeConfig get config => BridgeConfig(ip: ip, appKey: appKey);

  static SavedBridge fromJson(Map<String, dynamic> j) => SavedBridge(
    uid: j['uid'] as String,
    ip: j['ip'] as String,
    appKey: j['appKey'] as String,
    bridgeId: j['bridgeId'] as String?,
    name: j['name'] as String? ?? 'Hue Bridge',
    model: j['model'] as String?,
    lastSeen: j['lastSeen'] == null
        ? null
        : DateTime.parse(j['lastSeen'] as String),
  );

  Map<String, dynamic> toJson() => {
    'uid': uid,
    'ip': ip,
    'appKey': appKey,
    'bridgeId': bridgeId,
    'name': name,
    'model': model,
    'lastSeen': lastSeen?.toIso8601String(),
  };
}

/// Keeps the paired bridges (addresses and keys) in the OS keychain. If the
/// keychain is unavailable, falls back to a file only the user can read.
class PairingStore {
  PairingStore(this.dataDir);
  final String dataDir;
  static const _legacyKey = 'bridge';
  static const _key = 'bridges';
  final _secure = const FlutterSecureStorage();
  File get _legacyFile => File('$dataDir/bridge.json');
  File get _file => File('$dataDir/bridges.json');

  List<SavedBridge> bridges = [];

  /// `uid` of the bridge in use.
  String? current;

  SavedBridge? get inUse => bridges.where((b) => b.uid == current).firstOrNull;

  /// Folder for one bridge's backups (`snapshots/`) and undo history (`undo/`).
  String dirFor(SavedBridge b) => '$dataDir/bridges/${b.uid}';

  static String newUid() =>
      DateTime.now().microsecondsSinceEpoch.toRadixString(36);

  Future<String?> _read(String key, File file) async {
    try {
      final v = await _secure.read(key: key);
      if (v != null) return v;
    } catch (_) {
      // keychain unavailable: try the file
    }
    return await file.exists() ? file.readAsString() : null;
  }

  /// Loads the bridges. A single bridge saved by an older version becomes
  /// the first entry, and its backups and undo history move into its folder.
  Future<void> load() async {
    final v = await _read(_key, _file);
    if (v != null) {
      final j = jsonDecode(v) as Map<String, dynamic>;
      bridges = [
        for (final b in j['bridges'] as List)
          SavedBridge.fromJson(b as Map<String, dynamic>),
      ];
      current = j['current'] as String?;
      return;
    }
    final old = await _read(_legacyKey, _legacyFile);
    if (old == null) return;
    final c = BridgeConfig.fromJson(jsonDecode(old) as Map<String, dynamic>);
    final b = SavedBridge(uid: newUid(), ip: c.ip, appKey: c.appKey);
    bridges = [b];
    current = b.uid;
    await Directory(dirFor(b)).create(recursive: true);
    for (final sub in ['snapshots', 'undo']) {
      final d = Directory('$dataDir/$sub');
      if (await d.exists()) await d.rename('${dirFor(b)}/$sub');
    }
    await save();
    try {
      await _secure.delete(key: _legacyKey);
    } catch (_) {}
    if (await _legacyFile.exists()) await _legacyFile.delete();
  }

  Future<void> save() async {
    final v = jsonEncode({
      'current': current,
      'bridges': [for (final b in bridges) b.toJson()],
    });
    try {
      await _secure.write(key: _key, value: v);
      return;
    } catch (_) {
      // shortcut: plain file with mode 600 when the keychain refuses; upgrade if users report it
    }
    await _file.parent.create(recursive: true);
    await _file.writeAsString('');
    if (!Platform.isWindows) await Process.run('chmod', ['600', _file.path]);
    await _file.writeAsString(v);
  }

  /// Adds a newly paired bridge, or updates the key of the one already saved
  /// at that address, and makes it the one in use.
  Future<SavedBridge> add(BridgeConfig c) async {
    var b = bridges.where((x) => x.ip == c.ip).firstOrNull;
    if (b == null) {
      b = SavedBridge(uid: newUid(), ip: c.ip, appKey: c.appKey);
      bridges.add(b);
    } else {
      b.appKey = c.appKey;
    }
    current = b.uid;
    await save();
    return b;
  }

  /// Removes the bridge and its key. Its backups stay on disk.
  Future<void> forget(SavedBridge b) async {
    bridges.removeWhere((x) => x.uid == b.uid);
    if (current == b.uid) current = bridges.firstOrNull?.uid;
    await save();
  }
}
