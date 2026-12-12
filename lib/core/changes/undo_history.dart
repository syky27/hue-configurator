import 'dart:convert';
import 'dart:io';
import 'dart:math';

import '../home/power_on.dart';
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

/// Recreates a deleted resource; later steps that refer to [oldId] get the
/// new id.
class RecreateStep extends PostStep {
  RecreateStep(super.type, super.body, super.summary, this.oldId);
  final String oldId;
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
        late = <RestoreStep>[],
        conflicts = <String>[],
        warnings = <String>[];
    bool isGroup(String t) => t == 'room' || t == 'zone';
    // deleted rooms and zones come back first (with new ids), so the scenes
    // and programs put back after them can refer to them
    final gone =
        e.deleted
            .where((d) => before[d.id] != null && !live.containsKey(d.id))
            .toList()
          ..sort(
            (a, b) => (isGroup(a.type) ? 0 : 1) - (isGroup(b.type) ? 0 : 1),
          );
    final coming = {
      for (final d in gone)
        if (isGroup(d.type)) d.id,
    };
    bool unknown(String x) => !live.containsKey(x) && !coming.contains(x);

    final recreate = <RecreateStep>[];
    for (final d in gone) {
      final was = before[d.id]!;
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
        final lost = [
          for (final a in acts)
            if (!live.containsKey(a['target']?['rid'])) a['target']?['rid'],
        ];
        if (lost.isNotEmpty) {
          body['actions'] = [
            for (final a in acts)
              if (live.containsKey(a['target']?['rid'])) a,
          ];
          warnings.add(
            '${label(was)}: ${lost.length} light(s) no longer on the bridge were left out.',
          );
        }
      }
      final missing = _rids(body).where(unknown).toSet();
      if (missing.isNotEmpty) {
        warnings.add(
          '${label(was)} refers to ${missing.join(', ')}, which is no longer on the bridge; not recreated.',
        );
        continue;
      }
      recreate.add(RecreateStep(d.type, body, 'Recreate ${label(was)}', d.id));
      coming.add(d.id);
      if (isGroup(d.type)) {
        warnings.add(
          '${label(was)} comes back with a new ID, so Hue app widgets and Home Assistant entities that used it need linking again.',
        );
      }
    }

    for (final MapEntry(key: rid, value: (type, shape)) in wrote.entries) {
      final was = before[rid], now = live[rid];
      if (was == null || coming.contains(rid)) continue;
      if (now == null) {
        warnings.add('${label(was)} is no longer on the bridge; skipped.');
        continue;
      }
      final body = project(was, shape);
      if (type == 'light' && shape.containsKey('powerup')) {
        final settings = restorablePowerOn(was['powerup']);
        if (settings == null || now['powerup'] is! Map) {
          warnings.add(
            '${label(was)} has no restorable power-on setting; skipped.',
          );
          continue;
        }
        body['powerup'] = settings;
      }
      if (body['participants'] is List) {
        body['participants'] = [
          for (final x in body['participants'] as List)
            {'resource': x['resource']},
        ];
      }
      final missing = _rids(body).where(unknown).toSet();
      if (missing.isNotEmpty) {
        warnings.add(
          '${label(was)} refers to ${missing.join(', ')}, which is no longer on the bridge; skipped.',
        );
        continue;
      }
      if (!jsonEquals(project(now, shape), shape)) {
        conflicts.add('${label(now)} was changed after this was applied.');
      }
      final refsNew = _rids(body).any((x) => !live.containsKey(x));
      (refsNew ? late : steps).add(
        PutStep(type, rid, body, 'Put back ${label(was)}'),
      );
    }

    // a recreated room gets back its devices that are not in another room
    // once the other rooms are put back
    final roomKids = <String, Object?>{
      for (final r in live.values)
        if (r['type'] == 'room') r['id'] as String: r['children'],
      for (final p in [...steps, ...late])
        if (p is PutStep && p.type == 'room' && p.body['children'] != null)
          p.id: p.body['children'],
    };
    final taken = {for (final k in roomKids.values) ..._rids(k)};
    for (final r in recreate.where((r) => isGroup(r.type))) {
      r.body['children'] = [
        for (final c in before[r.oldId]!['children'] as List? ?? const [])
          if (live.containsKey(c['rid']) &&
              (r.type == 'zone' || !taken.contains(c['rid'])))
            jsonCopy(c),
      ];
    }
    final putBack = {for (final p in late.whereType<PutStep>()) p.id};
    for (final p in live.values) {
      if (p['type'] != 'behavior_instance' || putBack.contains(p['id'])) {
        continue;
      }
      for (final r in recreate.where((r) => isGroup(r.type))) {
        if (_rids(p['configuration']).contains(r.oldId)) {
          warnings.add(
            '${label(p)} still points at the deleted ${label(before[r.oldId]!)}; point it again after undo.',
          );
        }
      }
    }

    for (final c in e.created) {
      final now = live[c.id];
      if (now == null) continue;
      late.add(
        DeleteStep(
          c.type,
          c.id,
          'Delete ${label(now)} (created by this change)',
        ),
      );
    }
    return UndoPlan([...steps, ...recreate, ...late], conflicts, warnings);
  }

  /// Writes an undo plan. A fully successful undo removes the entry.
  Future<List<String>> applyUndo(String id, UndoPlan plan, Bridge b) async {
    final failures = <String>[];
    // old id → id of the resource recreated in its place
    final ids = <String, String>{};
    Map<String, dynamic> withNewIds(Map<String, dynamic> body) => ids.isEmpty
        ? body
        : jsonDecode(
                ids.entries.fold(
                  jsonEncode(body),
                  (s, e) => s.replaceAll('"${e.key}"', '"${e.value}"'),
                ),
              )
              as Map<String, dynamic>;
    for (final s in plan.steps) {
      try {
        if (s is RecreateStep) {
          ids[s.oldId] = await b.post(s.type, withNewIds(s.body));
        } else if (s is DeleteStep &&
            (s.type == 'room' || s.type == 'zone' || s.type == 'scene') &&
            b is GuardedBridge) {
          await b.confirmedDelete(s.type, s.id);
        } else {
          final step = s is PutStep
              ? PutStep(s.type, s.id, withNewIds(s.body), s.summary)
              : s;
          failures.addAll(await applyRestore(RestorePlan([step], const []), b));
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
