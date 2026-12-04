import 'dart:convert';
import 'dart:io';
import 'dart:math';

import '../bridge/bridge.dart';
import '../safety/restore.dart';
import '../safety/write_guard.dart';

typedef Ref = ({String type, String id});
typedef Written = ({String type, String id, Map<String, dynamic> body});

class UndoEntry {
  UndoEntry(
    this.id,
    this.at,
    this.summary,
    this.before,
    this.created,
    this.written,
  );
  final String id;
  final DateTime at;
  final String summary;

  /// Full JSON of each resource before the change set was applied.
  final List<Map<String, dynamic>> before;
  final List<Ref> created;

  /// Every PUT body the app sent, in order.
  final List<Written> written;
}

class UndoPlan {
  UndoPlan(this.steps, this.conflicts, this.warnings);
  final List<RestoreStep> steps;

  /// Resources changed again after this entry was applied; undo overwrites them.
  final List<String> conflicts;
  final List<String> warnings;
}

/// `source` cut down to the keys present in `shape` (recursively for maps).
Map<String, dynamic> project(Map source, Map shape) => {
  for (final k in shape.keys)
    k as String: shape[k] is Map && source[k] is Map
        ? project(source[k] as Map, shape[k] as Map)
        : jsonCopy(source[k]),
};

Iterable<String> _rids(Object? v) sync* {
  if (v is Map) {
    if (v['rid'] is String) yield v['rid'] as String;
    for (final x in v.values) {
      yield* _rids(x);
    }
  } else if (v is List) {
    for (final x in v) {
      yield* _rids(x);
    }
  }
}

/// Before every write the app saves what it is about to change here, so each
/// applied change set can be undone later, also after a restart. Undo puts
/// back only the fields the app wrote.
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
        'written': [
          for (final w in e.written)
            {'type': w.type, 'id': w.id, 'body': w.body},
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
      [
        for (final w in (j['written'] as List? ?? const []))
          (
            type: w['type'] as String,
            id: w['id'] as String,
            body: (w['body'] as Map).cast<String, dynamic>(),
          ),
      ],
    );
  }

  Future<String> record(
    List<Map<String, dynamic>> before,
    String summary,
  ) async {
    final now = DateTime.now();
    final id = '${now.millisecondsSinceEpoch}-${Random().nextInt(1 << 20)}';
    await _save(UndoEntry(id, now, summary, before, const [], const []));
    return id;
  }

  Future<void> addCreated(String entryId, String type, String id) async {
    final e = await _load(entryId);
    await _save(
      UndoEntry(e.id, e.at, e.summary, e.before, [
        ...e.created,
        (type: type, id: id),
      ], e.written),
    );
  }

  Future<void> addWritten(
    String entryId,
    String type,
    String id,
    Map<String, dynamic> body,
  ) async {
    final e = await _load(entryId);
    await _save(
      UndoEntry(e.id, e.at, e.summary, e.before, e.created, [
        ...e.written,
        (type: type, id: id, body: jsonCopy(body)),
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

  /// What undoing entry `id` would write, and what changed since it was applied.
  Future<UndoPlan> planUndo(String id, Bridge b) async {
    final e = await _load(id);
    final live = {for (final r in await b.getAll()) r['id'] as String: r};
    final before = {for (final r in e.before) r['id'] as String: r};
    String label(Map r) =>
        '${r['type']} “${r['metadata']?['name'] ?? r['name'] ?? r['id']}”';

    // What the app wrote to each resource, merged in order.
    final wrote = <String, (String, Map<String, dynamic>)>{};
    for (final w in e.written) {
      final cur = wrote[w.id]?.$2 ?? <String, dynamic>{};
      deepMerge(cur, w.body);
      wrote[w.id] = (w.type, cur);
    }

    final steps = <RestoreStep>[],
        conflicts = <String>[],
        warnings = <String>[];
    for (final MapEntry(key: rid, value: (type, shape)) in wrote.entries) {
      final was = before[rid], now = live[rid];
      if (was == null) continue;
      if (now == null) {
        warnings.add('${label(was)} is no longer on the bridge; skipped.');
        continue;
      }
      final body = project(was, shape);
      if (body['participants'] is List) {
        body['participants'] = [
          for (final x in body['participants'] as List)
            {'resource': x['resource']},
        ];
      }
      final missing = _rids(body).where((x) => !live.containsKey(x)).toSet();
      if (missing.isNotEmpty) {
        warnings.add(
          '${label(was)} refers to ${missing.join(', ')}, which is no longer on the bridge; skipped.',
        );
        continue;
      }
      if (!jsonEquals(project(now, shape), shape)) {
        conflicts.add('${label(now)} was changed after this was applied.');
      }
      steps.add(PutStep(type, rid, body, 'Put back ${label(was)}'));
    }
    for (final c in e.created) {
      final now = live[c.id];
      if (now == null) continue;
      steps.add(
        DeleteStep(
          c.type,
          c.id,
          'Delete ${label(now)} (created by this change)',
        ),
      );
    }
    return UndoPlan(steps, conflicts, warnings);
  }

  /// Writes an undo plan. A fully successful undo removes the entry.
  Future<List<String>> applyUndo(String id, UndoPlan plan, Bridge b) async {
    final failures = <String>[];
    for (final s in plan.steps) {
      try {
        if (s is DeleteStep &&
            (s.type == 'room' || s.type == 'zone' || s.type == 'scene') &&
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

  Future<List<String>> undo(String id, Bridge b) async =>
      applyUndo(id, await planUndo(id, b), b);
}
