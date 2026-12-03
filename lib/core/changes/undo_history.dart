import 'dart:convert';
import 'dart:io';
import 'dart:math';

import '../bridge/bridge.dart';
import '../safety/restore.dart';
import '../safety/write_guard.dart';

class UndoEntry {
  UndoEntry(this.id, this.at, this.summary, this.before, this.created);
  final String id;
  final DateTime at;
  final String summary;
  final List<Map<String, dynamic>> before;
  final List<({String type, String id})> created;
}

/// Before every write the app saves what it is about to change here, so each
/// applied change set can be undone later, also after a restart.
class UndoLog {
  UndoLog(this.dir);
  final String dir;

  File _file(String id) => File('$dir/$id.json');

  Future<void> _save(UndoEntry e) async {
    await Directory(dir).create(recursive: true);
    await _file(e.id).writeAsString(
      jsonEncode({
        'id': e.id,
        'at': e.at.toIso8601String(),
        'summary': e.summary,
        'before': e.before,
        'created': [
          for (final c in e.created) {'type': c.type, 'id': c.id},
        ],
      }),
    );
  }

  Future<UndoEntry> _load(String id) async {
    final j =
        jsonDecode(await _file(id).readAsString()) as Map<String, dynamic>;
    return UndoEntry(
      j['id'] as String,
      DateTime.parse(j['at'] as String),
      j['summary'] as String,
      (j['before'] as List).cast<Map<String, dynamic>>(),
      [
        for (final c in j['created'] as List)
          (type: c['type'] as String, id: c['id'] as String),
      ],
    );
  }

  Future<String> record(
    List<Map<String, dynamic>> before,
    String summary,
  ) async {
    final now = DateTime.now();
    final id = '${now.millisecondsSinceEpoch}-${Random().nextInt(1 << 20)}';
    await _save(UndoEntry(id, now, summary, before, const []));
    return id;
  }

  Future<void> addCreated(String entryId, String type, String id) async {
    final e = await _load(entryId);
    await _save(
      UndoEntry(e.id, e.at, e.summary, e.before, [
        ...e.created,
        (type: type, id: id),
      ]),
    );
  }

  Future<List<UndoEntry>> list() async {
    final d = Directory(dir);
    if (!await d.exists()) return [];
    final ids = await d
        .list()
        .where((f) => f.path.endsWith('.json'))
        .map((f) => f.uri.pathSegments.last.replaceAll('.json', ''))
        .toList();
    final entries = [for (final id in ids) await _load(id)];
    return entries..sort((a, b) => b.at.compareTo(a.at));
  }

  /// Puts back what entry `id` changed. Returns failures (empty = all undone).
  Future<List<String>> undo(String id, Bridge b) async {
    final e = await _load(id);
    final ids = {
      for (final r in e.before) r['id'] as String,
      for (final c in e.created) c.id,
    };
    final plan = planRestore(
      e.before,
      await b.getAll(),
      onlyIds: ids,
      includeMotionToggles: true,
    );
    final failures = <String>[...plan.warnings];
    for (final s in plan.steps) {
      try {
        if (s is DeleteStep &&
            (s.type == 'room' || s.type == 'zone') &&
            b is GuardedBridge) {
          await b.confirmedDelete(s.type, s.id);
        } else {
          failures.addAll(await applyRestore(RestorePlan([s], const []), b));
        }
      } catch (err) {
        failures.add('${s.summary}: $err');
      }
    }
    if (failures.isEmpty) await _file(id).delete();
    return failures;
  }
}
