import 'dart:convert';
import 'dart:io';

import '../bridge/bridge.dart';

/// The whole bridge state at one moment: the restore point.
class Snapshot {
  Snapshot(this.takenAt, this.resources);
  final DateTime takenAt;
  final List<Map<String, dynamic>> resources;

  Map<String, dynamic>? find(String type, String id) {
    for (final r in resources) {
      if (r['id'] == id && r['type'] == type) return r;
    }
    return null;
  }

  static Future<Snapshot> take(Bridge b) async =>
      Snapshot(DateTime.now().toUtc(), await b.getAll());

  Future<void> save(String path) async {
    final f = File(path);
    await f.parent.create(recursive: true);
    await f.writeAsString('');
    if (!Platform.isWindows) await Process.run('chmod', ['600', path]);
    await f.writeAsString(
      jsonEncode({
        'takenAt': takenAt.toIso8601String(),
        'resources': resources,
      }),
    );
  }

  /// Reads the app's format or a raw bridge response (`{errors, data}`).
  static Future<Snapshot> load(String path) async {
    final f = File(path);
    final j = jsonDecode(await f.readAsString()) as Map<String, dynamic>;
    final rs = ((j['resources'] ?? j['data']) as List)
        .cast<Map<String, dynamic>>();
    final at = j['takenAt'] != null
        ? DateTime.parse(j['takenAt'] as String)
        : (await f.lastModified()).toUtc();
    return Snapshot(at, rs);
  }

  /// `<dir>/<yyyy-mm-ddThh-mm-ss>.json`
  static String fileNameFor(DateTime t) =>
      '${t.toUtc().toIso8601String().split('.').first.replaceAll(':', '-')}.json';
}
