import 'dart:convert';
import 'dart:io';

import '../bridge/bridge.dart';

/// The whole bridge state at one moment: the restore point.
class Snapshot {
  Snapshot(this.takenAt, this.resources, {this.reason = beforeAllow});
  final DateTime takenAt;
  final List<Map<String, dynamic>> resources;

  /// Why it was taken, in the words the backups list shows.
  final String reason;

  static const beforeAllow = 'Before “Allow changes”';
  static const firstConnection = 'First connection';
  static const fromFile = 'From a file';
  static String madeByYou(String? note) => note == null || note.trim().isEmpty
      ? 'Made by you'
      : 'Made by you · “${note.trim()}”';

  Map<String, dynamic>? find(String type, String id) {
    for (final r in resources) {
      if (r['id'] == id && r['type'] == type) return r;
    }
    return null;
  }

  static Future<Snapshot> take(Bridge b, {String reason = beforeAllow}) async =>
      Snapshot(DateTime.now().toUtc(), await b.getAll(), reason: reason);

  Future<void> save(String path) async {
    final f = File(path);
    await f.parent.create(recursive: true);
    await f.writeAsString('');
    if (!Platform.isWindows) await Process.run('chmod', ['600', path]);
    await f.writeAsString(
      jsonEncode({
        'takenAt': takenAt.toIso8601String(),
        'reason': reason,
        'resources': resources,
      }),
    );
  }

  /// The setup as a file to share: no hardware serials (MAC addresses,
  /// bridge id). A snapshot never holds the bridge key.
  String exportJson() => const JsonEncoder.withIndent('  ').convert({
    'takenAt': takenAt.toIso8601String(),
    'reason': reason,
    'resources': _withoutSerials(resources),
  });

  static Object? _withoutSerials(Object? v) => v is Map
      ? {
          for (final e in v.entries)
            if (!const {
              'mac_address',
              'serial_number',
              'bridge_id',
            }.contains(e.key))
              e.key: _withoutSerials(e.value),
        }
      : v is List
      ? v.map(_withoutSerials).toList()
      : v;

  /// Reads the app's format or a raw bridge response (`{errors, data}`).
  /// App files from before reasons were kept were all taken on "Allow changes".
  static Future<Snapshot> load(String path) async {
    final f = File(path);
    final j = jsonDecode(await f.readAsString()) as Map<String, dynamic>;
    final rs = ((j['resources'] ?? j['data']) as List)
        .cast<Map<String, dynamic>>();
    final at = j['takenAt'] != null
        ? DateTime.parse(j['takenAt'] as String)
        : (await f.lastModified()).toUtc();
    return Snapshot(
      at,
      rs,
      reason:
          j['reason'] as String? ??
          (j['resources'] != null ? beforeAllow : fromFile),
    );
  }

  /// Snapshots saved in `dir`, newest first, with their paths. Files that
  /// cannot be read are left out.
  static Future<List<(String, Snapshot)>> listIn(String dir) async {
    final d = Directory(dir);
    if (!await d.exists()) return const [];
    final out = <(String, Snapshot)>[];
    await for (final f in d.list()) {
      if (f is! File || !f.path.endsWith('.json')) continue;
      try {
        out.add((f.path, await load(f.path)));
      } catch (_) {}
    }
    return out..sort((a, b) => b.$2.takenAt.compareTo(a.$2.takenAt));
  }

  /// `<dir>/<yyyy-mm-ddThh-mm-ss>.json`
  static String fileNameFor(DateTime t) =>
      '${t.toUtc().toIso8601String().split('.').first.replaceAll(':', '-')}.json';
}
