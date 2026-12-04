import 'dart:convert';

import '../bridge/bridge.dart';
import '../changes/change_set.dart';
import '../home/home.dart';
import '../programs/switch_program.dart' show accessoriesScriptId, summarize;
import 'restore.dart';

enum DiffGroup { switches, rooms, scenes, motion }

/// `deleted`: only in the "from" side (gone now). `added`: only in "to".
enum DiffKind { changed, added, deleted }

/// One difference between two setups, in words.
class DiffRow {
  DiffRow(
    this.group,
    this.what,
    this.setting,
    this.from,
    this.to,
    this.units, {
    this.kind = DiffKind.changed,
  });
  final DiffGroup group;
  final String what;
  final String setting;
  final String from;
  final String to;
  final DiffKind kind;

  /// What putting this row back writes: `<id>/<field>` for a field of the
  /// restorable part, `<id>/+` to recreate, `<id>/-` to delete, `<id>/scene`
  /// for a scene. Rows sharing a unit are put back together. Empty: this row
  /// cannot be put back.
  final Set<String> units;
}

String? _nameOf(Map r) => (r['metadata']?['name'] ?? r['name']) as String?;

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

/// Short text for a program value: scenes and rooms it names.
String _describe(Object? v, Home h) {
  if (v == null) return 'Nothing';
  final names = {
    for (final id in _rids(v))
      if (h.byId(id) != null) h.nameOf(id),
  };
  return names.isEmpty ? 'Custom' : names.join(' + ');
}

const _events = {
  'on_short_release': 'press',
  'on_initial_press': 'press',
  'on_long_press': 'hold',
  'on_repeat': 'hold',
};

/// Differences between two setups (backups, a file or the live bridge), in
/// the parts restore can put back plus scenes. On/off of programs and motion
/// areas is left out, like restore's default.
List<DiffRow> compareSetups(
  List<Map<String, dynamic>> from,
  List<Map<String, dynamic>> to,
) {
  final f = Home(from), t = Home(to);
  final scripts = {accessoriesScriptId(f), accessoriesScriptId(t)};
  final rows = <DiffRow>[];
  final switchIds = {
    for (final s in [...f.switches(), ...t.switches()]) s.deviceId,
  };

  String nameIn(String id) => t.byId(id) != null ? t.nameOf(id) : f.nameOf(id);
  Map<String, dynamic>? either(String id) => t.byId(id) ?? f.byId(id);

  DiffGroup groupOf(Map<String, dynamic> r) {
    switch (r['type']) {
      case 'behavior_instance':
        return r['configuration']?['source'] != null
            ? DiffGroup.motion
            : DiffGroup.switches;
      case 'device':
        if (switchIds.contains(r['id'])) return DiffGroup.switches;
        final motion = (r['services'] as List? ?? const []).any(
          (s) => s['rtype'] == 'motion',
        );
        return motion ? DiffGroup.motion : DiffGroup.rooms;
      case 'room' || 'zone':
        return DiffGroup.rooms;
    }
    return DiffGroup.motion;
  }

  String whatOf(Map<String, dynamic> r) {
    final id = r['id'] as String;
    switch (r['type']) {
      case 'behavior_instance':
        final c = r['configuration'] as Map? ?? const {};
        final who = (c['device']?['rid'] ?? c['source']?['rid']) as String?;
        return who != null && either(who) != null
            ? nameIn(who)
            : (_nameOf(r) ?? 'Program');
      case 'convenience_area_motion' || 'security_area_motion':
        final owner = r['owner']?['rid'] as String?;
        return owner == null ? 'Motion area' : nameIn(owner);
      case 'scene':
        final g = r['group']?['rid'] as String?;
        final name = _nameOf(r) ?? 'Scene';
        return g == null || either(g) == null ? name : '$name · ${nameIn(g)}';
    }
    return nameIn(id);
  }

  String kindLabel(Map<String, dynamic> r) => switch (r['type']) {
    'behavior_instance' => 'Program',
    'room' => 'Room',
    'zone' => 'Zone',
    'device' => 'Device',
    'scene' => 'Scene',
    _ => 'Motion area',
  };

  bool inScope(Map<String, dynamic> r) =>
      r['type'] == 'scene' ||
      (restorableTypes.contains(r['type']) &&
          (r['type'] != 'behavior_instance' ||
              scripts.contains(r['script_id'])));

  final ids = <String>{
    for (final r in from) r['id'] as String,
    for (final r in to) r['id'] as String,
  };
  for (final id in ids) {
    final a = f.byId(id), b = t.byId(id);
    final r = (b ?? a)!;
    if (!inScope(r)) continue;
    final group = r['type'] == 'scene' ? DiffGroup.scenes : groupOf(r);
    if (a == null || b == null) {
      final type = r['type'];
      final units = a == null
          ? {
              if (const {
                'behavior_instance',
                'room',
                'zone',
                'scene',
              }.contains(type))
                '$id/-',
            }
          : {if (type == 'behavior_instance' || type == 'scene') '$id/+'};
      final size = r['type'] == 'scene'
          ? '${(r['actions'] as List? ?? const []).length} lights'
          : kindLabel(r);
      rows.add(
        DiffRow(
          group,
          whatOf(r),
          kindLabel(r),
          a == null ? '—' : size,
          '',
          units,
          kind: a == null ? DiffKind.added : DiffKind.deleted,
        ),
      );
      continue;
    }
    final pa = restorablePart(a), pb = restorablePart(b);
    for (final k in pa.keys) {
      if (k == 'children' || jsonEquals(pa[k], pb[k])) continue;
      final unit = r['type'] == 'scene' ? '$id/scene' : '$id/$k';
      void add(String setting, String x, String y) =>
          rows.add(DiffRow(group, whatOf(r), setting, x, y, {unit}));
      switch (k) {
        case 'metadata' || 'name':
          final na = _nameOf(a) ?? '', nb = _nameOf(b) ?? '';
          na == nb
              ? add('Icon', '${pa[k]?['archetype']}', '${pb[k]?['archetype']}')
              : add('Name', na, nb);
        case 'actions':
          add(
            'Lights and colours',
            '${(pa[k] as List? ?? const []).length} lights',
            '${(pb[k] as List? ?? const []).length} lights',
          );
        case 'participants':
          add(
            'Sensor lights',
            '${(pa[k] as List? ?? const []).length} lights',
            '${(pb[k] as List? ?? const []).length} lights',
          );
        case 'sensitivity':
          add(
            'Sensitivity',
            '${pa[k]?['sensitivity']}',
            '${pb[k]?['sensitivity']}',
          );
        case 'algorithm_mode':
          add('Detection', '${pa[k]}', '${pb[k]}');
        case 'configuration':
          rows.addAll(
            _programRows(
              pa[k] as Map? ?? const {},
              pb[k] as Map? ?? const {},
              f,
              t,
            ).map((x) => DiffRow(group, whatOf(r), x.$1, x.$2, x.$3, {unit})),
          );
        default:
          add(k, 'Different', 'Different');
      }
    }
  }

  // Room membership, one row per device that moved.
  final devices = <String>{
    for (final g in [...f.ofType('room'), ...t.ofType('room')])
      ..._rids(g['children']),
  };
  for (final d in devices) {
    final ra = f.roomOfDevice(d), rb = t.roomOfDevice(d);
    if (ra == rb) continue;
    final dev = either(d);
    rows.add(
      DiffRow(
        dev == null ? DiffGroup.rooms : groupOf(dev),
        nameIn(d),
        'Room',
        ra == null ? 'No room' : f.nameOf(ra),
        rb == null ? 'No room' : t.nameOf(rb),
        {
          if (ra != null) '$ra/children',
          if (rb != null && f.byId(rb) != null) '$rb/children',
        },
      ),
    );
  }
  // Zone membership, one row per light added or removed.
  for (final z in f.ofType('zone')) {
    final zb = t.byId(z['id'] as String);
    if (zb == null) continue;
    final ka = _rids(z['children']).toSet(), kb = _rids(zb['children']).toSet();
    for (final l in {...ka.difference(kb), ...kb.difference(ka)}) {
      rows.add(
        DiffRow(
          DiffGroup.rooms,
          nameIn(l),
          'Zone “${t.nameOf(z['id'] as String)}”',
          ka.contains(l) ? 'In zone' : 'Not in zone',
          kb.contains(l) ? 'In zone' : 'Not in zone',
          {'${z['id']}/children'},
        ),
      );
    }
  }
  return rows..sort((x, y) {
    final g = x.group.index.compareTo(y.group.index);
    return g != 0 ? g : x.what.toLowerCase().compareTo(y.what.toLowerCase());
  });
}

/// Rows `(setting, from, to)` for two program configurations: one per
/// button event, plus one per other part (dial, motion times).
List<(String, String, String)> _programRows(Map a, Map b, Home f, Home t) {
  final out = <(String, String, String)>[];
  final ba = a['buttons'] as Map? ?? const {},
      bb = b['buttons'] as Map? ?? const {};
  for (final rid in {...ba.keys, ...bb.keys}) {
    final ea = ba[rid] as Map? ?? const {}, eb = bb[rid] as Map? ?? const {};
    final n = (t.byId(rid) ?? f.byId(rid))?['metadata']?['control_id'];
    String target(Map e, Home h) {
      final g = (e['where'] as List?)?.firstOrNull?['group']?['rid'];
      return g is String && h.byId(g) != null ? h.nameOf(g) : '';
    }

    for (final ev in {...ea.keys, ...eb.keys}) {
      if (ev == 'where' || jsonEquals(ea[ev], eb[ev])) continue;
      out.add((
        'Button ${n ?? '?'} · ${_events[ev] ?? ev}',
        summarize(ea[ev], target(ea, f), f) ?? _describe(ea[ev], f),
        summarize(eb[ev], target(eb, t), t) ?? _describe(eb[ev], t),
      ));
    }
    if (!jsonEquals(ea['where'], eb['where'])) {
      out.add((
        'Button ${n ?? '?'} · room',
        _describe(ea['where'], f),
        _describe(eb['where'], t),
      ));
    }
  }
  for (final k in {...a.keys, ...b.keys}) {
    if (k == 'buttons' || jsonEquals(a[k], b[k])) continue;
    out.add((
      switch (k) {
        'rotaries' => 'Dial · turn',
        'motion' => 'Times and scenes',
        _ => k,
      },
      _describe(a[k], f),
      _describe(b[k], t),
    ));
  }
  return out;
}

/// Body to create `scene` again (it gets a new id). Untested on a real bridge.
Map<String, dynamic> sceneCreateBody(Map<String, dynamic> scene) => {
  for (final k in const [
    'metadata',
    'group',
    'actions',
    'palette',
    'speed',
    'auto_dynamic',
  ])
    if (scene[k] != null) k: jsonCopy(scene[k]),
};

/// The writes that put back the rows with these `units` (see [DiffRow.units])
/// from `from` onto the live bridge, as pending changes. Uses the restore
/// planner and writes only the selected fields; `includeToggles` also puts
/// back the on/off of those programs and motion areas.
({List<Change> changes, List<String> warnings}) restoreSelected(
  List<Map<String, dynamic>> from,
  List<Map<String, dynamic>> live,
  Set<String> units, {
  bool includeToggles = false,
}) {
  final fields = <String, Set<String>>{};
  for (final u in units) {
    final i = u.lastIndexOf('/');
    (fields[u.substring(0, i)] ??= {}).add(u.substring(i + 1));
  }
  final types = {
    for (final r in [...live, ...from]) r['id']: r['type'],
  };
  final scenes = {
    for (final id in fields.keys)
      if (types[id] == 'scene') id,
  };
  final plan = planRestore(
    from,
    live,
    onlyIds: fields.keys.toSet().difference(scenes),
    includeToggles: includeToggles,
    deleteNew: true,
  );
  final changes = <Change>[];
  final warnings = [...plan.warnings];
  for (final s in plan.steps) {
    switch (s) {
      case PutStep():
        final keep = {...fields[s.id]!, if (includeToggles) 'enabled'};
        final body = {
          for (final e in s.body.entries)
            if (keep.contains(e.key)) e.key: e.value,
        };
        if (body.isNotEmpty) {
          changes.add(RestoreWrite(Op('PUT', s.type, s.id, body), s.summary));
        }
      case PostStep():
        changes.add(RestoreWrite(Op('POST', s.type, null, s.body), s.summary));
      case DeleteStep():
        if (fields[s.id]!.contains('-')) {
          changes.add(
            RestoreWrite(Op('DELETE', s.type, s.id, const {}), s.summary),
          );
        }
    }
  }
  final f = Home(from), l = Home(live);
  for (final id in scenes) {
    final a = f.byId(id), b = l.byId(id);
    final label = 'scene “${_nameOf((a ?? b)!) ?? id}”';
    if (a == null) {
      changes.add(
        RestoreWrite(Op('DELETE', 'scene', id, const {}), 'Delete $label'),
      );
      continue;
    }
    final body = b == null ? sceneCreateBody(a) : restorablePart(a);
    final missing = _rids(body).where((x) => l.byId(x) == null).toSet();
    if (missing.isNotEmpty) {
      warnings.add(
        'Skipped $label: it refers to ${missing.join(', ')}, which is not on this bridge.',
      );
      continue;
    }
    changes.add(
      RestoreWrite(
        b == null
            ? Op('POST', 'scene', null, body)
            : Op('PUT', 'scene', id, body),
        '${b == null ? 'Recreate' : 'Restore'} $label',
      ),
    );
  }
  return (changes: changes, warnings: warnings);
}

/// A setup from a file, with its ids changed to this bridge's where the
/// resource matches by type and name (lights, rooms, scenes, …) or, for
/// unnamed parts such as buttons, by owner and number. Lights that match
/// nothing are listed; anything that refers to them is skipped by restore.
({List<Map<String, dynamic>> resources, List<String> unmatchedLights})
matchByName(List<Map<String, dynamic>> file, List<Map<String, dynamic>> live) {
  final liveById = {for (final r in live) r['id'] as String: r};
  final byName = <String, String>{};
  for (final r in live) {
    final n = _nameOf(r);
    if (n != null) byName.putIfAbsent('${r['type']}|$n', () => r['id']);
  }
  bool same(Map r) => liveById[r['id']]?['type'] == r['type'];
  final map = <String, String>{};
  for (final r in file) {
    final n = _nameOf(r);
    if (same(r) || n == null) continue;
    if (byName['${r['type']}|$n'] case final id?) map[r['id'] as String] = id;
  }
  for (final r in file) {
    final owner = r['owner']?['rid'];
    if (same(r) || _nameOf(r) != null || owner is! String) continue;
    final o = map[owner] ?? owner;
    for (final x in live) {
      if (x['type'] == r['type'] &&
          x['owner']?['rid'] == o &&
          x['metadata']?['control_id'] == r['metadata']?['control_id']) {
        map[r['id'] as String] = x['id'] as String;
        break;
      }
    }
  }
  final unmatched = [
    for (final r in file)
      if (r['type'] == 'light' && !same(r) && !map.containsKey(r['id']))
        _nameOf(r) ?? r['id'] as String,
  ];
  final json = map.entries.fold(
    jsonEncode(file),
    (s, e) => s.replaceAll('"${e.key}"', '"${e.value}"'),
  );
  return (
    resources: (jsonDecode(json) as List).cast<Map<String, dynamic>>(),
    unmatchedLights: unmatched,
  );
}

/// Every step of a restore plan as a pending change.
List<Change> planChanges(RestorePlan p) => [
  for (final s in p.steps)
    RestoreWrite(switch (s) {
      PutStep() => Op('PUT', s.type, s.id, s.body),
      PostStep() => Op('POST', s.type, null, s.body),
      DeleteStep() => Op('DELETE', s.type, s.id, const {}),
    }, s.summary),
];
