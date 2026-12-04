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
    this.written, [
    this.deleted = const [],
  ]);
  final String id;
  final DateTime at;
  final String summary;

  /// Full JSON of each resource before the change set was applied.
  final List<Map<String, dynamic>> before;
  final List<Ref> created;

  /// Every PUT body the app sent, in order.
  final List<Written> written;

  /// Resources the app deleted (their full JSON is in [before]).
  final List<Ref> deleted;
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
    // built-in Philips scene pictures are not resources on the bridge
    if (v['rid'] is String && v['rtype'] != 'public_image') {
      yield v['rid'] as String;
    }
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
        'deleted': [
          for (final d in e.deleted) {'type': d.type, 'id': d.id},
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
      [
        for (final d in (j['deleted'] as List? ?? const []))
          (type: d['type'] as String, id: d['id'] as String),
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
      UndoEntry(
        e.id,
        e.at,
        e.summary,
        e.before,
        [...e.created, (type: type, id: id)],
        e.written,
        e.deleted,
      ),
    );
  }

  Future<void> addDeleted(String entryId, String type, String id) async {
    final e = await _load(entryId);
    await _save(
      UndoEntry(e.id, e.at, e.summary, e.before, e.created, e.written, [
        ...e.deleted,
        (type: type, id: id),
      ]),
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
      ], e.deleted),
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
    for (final d in e.deleted) {
      final was = before[d.id];
      if (was == null || live.containsKey(d.id)) continue;
      const writable = [
        'metadata',
        'group',
        'actions',
        'palette',
        'speed',
        'auto_dynamic',
        // schedules (behavior_instance)
        'script_id',
        'enabled',
        'configuration',
      ];
      final body = {
        for (final k in writable)
          if (was[k] != null) k: jsonCopy(was[k]),
      };
      // scenes can keep actions for lights that were removed since; drop those
      if (body['actions'] is List) {
        final acts = body['actions'] as List;
        final gone = [
          for (final a in acts)
            if (!live.containsKey(a['target']?['rid'])) a['target']?['rid'],
        ];
        if (gone.isNotEmpty) {
          body['actions'] = [
            for (final a in acts)
              if (live.containsKey(a['target']?['rid'])) a,
          ];
          warnings.add(
            '${label(was)}: ${gone.length} light(s) no longer on the bridge were left out.',
          );
        }
      }
      final missing = _rids(body).where((x) => !live.containsKey(x)).toSet();
      if (missing.isNotEmpty) {
        warnings.add(
          '${label(was)} refers to ${missing.join(', ')}, which is no longer on the bridge; not recreated.',
        );
        continue;
      }
      steps.add(PostStep(d.type, body, 'Recreate ${label(was)}'));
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
