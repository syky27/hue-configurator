import 'dart:convert';

import '../bridge/bridge.dart';

sealed class RestoreStep {
  String get summary;
}

class PutStep extends RestoreStep {
  PutStep(this.type, this.id, this.body, this.summary);
  final String type;
  final String id;
  final Map<String, dynamic> body;
  @override
  final String summary;
}

class PostStep extends RestoreStep {
  PostStep(this.type, this.body, this.summary);
  final String type;
  final Map<String, dynamic> body;
  @override
  final String summary;
}

class DeleteStep extends RestoreStep {
  DeleteStep(this.type, this.id, this.summary);
  final String type;
  final String id;
  @override
  final String summary;
}

class RestorePlan {
  RestorePlan(this.steps, this.warnings);
  final List<RestoreStep> steps;
  final List<String> warnings;
}

/// Resource types restore puts back, and the part of each it restores.
/// Everything else (light state, motion reports, battery, scenes) is left alone.
const restorableTypes = {
  'device',
  'behavior_instance',
  'room',
  'zone',
  'motion_area_configuration',
  'convenience_area_motion',
  'security_area_motion',
};

/// Types restore may delete when the app created them.
const _deletableTypes = {'behavior_instance', 'room', 'zone'};

/// `withToggles`: include the on/off of motion areas and programs. Off by
/// default, because schedules and the Hue app switch these on and off at
/// runtime and restoring that blindly could turn motion (and so lights) back on.
Map<String, dynamic> restorablePart(
  Map<String, dynamic> r, {
  bool withToggles = false,
}) {
  final m = (r['metadata'] as Map?) ?? const {};
  switch (r['type']) {
    case 'device':
      return {
        'metadata': {
          'name': m['name'],
          if (m['archetype'] != null) 'archetype': m['archetype'],
        },
      };
    case 'behavior_instance':
      return {
        if (withToggles) 'enabled': r['enabled'],
        'configuration': r['configuration'],
        'metadata': {'name': m['name']},
      };
    case 'room':
    case 'zone':
      return {
        'metadata': {
          'name': m['name'],
          if (m['archetype'] != null) 'archetype': m['archetype'],
        },
        'children': r['children'],
      };
    case 'smart_scene':
      return {
        'metadata': {'name': m['name']},
        'week_timeslots': r['week_timeslots'],
        'transition_duration': r['transition_duration'],
      };
    case 'scene':
      // used for the stale check only; restore does not touch scenes
      return {
        'metadata': {'name': m['name']},
        'actions': r['actions'],
      };
    case 'motion_area_configuration':
      return {
        if (withToggles) 'enabled': r['enabled'],
        'name': r['name'],
        // sensor lights; their live health status is not configuration
        'participants': [
          for (final x in r['participants'] as List? ?? const [])
            {'resource': x['resource']},
        ],
      };
    case 'convenience_area_motion':
      return {
        if (withToggles) 'enabled': r['enabled'],
        'sensitivity': {'sensitivity': r['sensitivity']?['sensitivity']},
        if (r['algorithm_mode'] != null) 'algorithm_mode': r['algorithm_mode'],
      };
    case 'security_area_motion':
      return {
        if (withToggles) 'enabled': r['enabled'],
        'sensitivity': {'sensitivity': r['sensitivity']?['sensitivity']},
      };
  }
  return const {};
}

Object? _canon(Object? v) {
  if (v is Map) {
    final keys = v.keys.map((k) => k.toString()).toList()..sort();
    return {for (final k in keys) k: _canon(v[k])};
  }
  if (v is List) return v.map(_canon).toList();
  return v;
}

bool jsonEquals(Object? a, Object? b) =>
    jsonEncode(_canon(a)) == jsonEncode(_canon(b));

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

String _label(Map<String, dynamic> r) =>
    '${r['type']} "${r['metadata']?['name'] ?? r['name'] ?? r['id']}"';

/// What to write so that `live` matches `target` again in every restorable
/// field. `onlyIds` limits it to those resource ids (used by undo).
RestorePlan planRestore(
  List<Map<String, dynamic>> target,
  List<Map<String, dynamic>> live, {
  Set<String>? onlyIds,
  bool includeToggles = false,
  bool deleteNew = false,
}) {
  // Only programs of the script this app edits (switches and motion areas).
  final scriptId = target
      .where(
        (r) =>
            r['type'] == 'behavior_script' &&
            r['metadata']?['name'] == 'Hue Accessories',
      )
      .map((r) => r['id'])
      .firstOrNull;
  bool inScope(Map<String, dynamic> r) =>
      restorableTypes.contains(r['type']) &&
      (r['type'] != 'behavior_instance' || r['script_id'] == scriptId) &&
      (onlyIds == null || onlyIds.contains(r['id']));
  final liveById = {for (final r in live) r['id'] as String: r};
  final targetIds = {for (final r in target) r['id'] as String};
  final warnings = <String>[];
  final losing = <PutStep>[],
      puts = <PutStep>[],
      posts = <PostStep>[],
      deletes = <DeleteStep>[];

  bool refsOk(Map<String, dynamic> body, Map<String, dynamic> r) {
    final missing = _rids(
      body,
    ).where((id) => !liveById.containsKey(id)).toSet();
    if (missing.isEmpty) return true;
    warnings.add(
      'Skipped ${_label(r)}: it refers to ${missing.join(', ')}, which is no longer on the bridge.',
    );
    return false;
  }

  for (final t in target.where(inScope)) {
    final want = jsonCopy(restorablePart(t, withToggles: includeToggles));
    final l = liveById[t['id']];
    if (l == null) {
      if (t['type'] == 'behavior_instance') {
        final body = {...want, 'script_id': t['script_id']};
        if (refsOk(body, t)) {
          posts.add(
            PostStep('behavior_instance', body, 'Recreate ${_label(t)}'),
          );
        }
      } else {
        warnings.add(
          '${_label(t)} is no longer on the bridge; restore cannot bring it back.',
        );
      }
      continue;
    }
    if (want['children'] is List) {
      final kids = want['children'] as List;
      final gone = [
        for (final c in kids)
          if (!liveById.containsKey(c['rid'])) c['rid'] as String,
      ];
      if (gone.isNotEmpty) {
        want['children'] = [
          for (final c in kids)
            if (liveById.containsKey(c['rid'])) c,
        ];
        warnings.add(
          '${_label(t)}: ${gone.join(', ')} no longer on the bridge; restored the other members.',
        );
      }
    }
    if (jsonEquals(want, restorablePart(l, withToggles: includeToggles))) {
      continue;
    }
    if (!refsOk(want, t)) continue;
    final step = PutStep(
      t['type'] as String,
      t['id'] as String,
      want,
      'Restore ${_label(t)}',
    );
    final losesChildren =
        (t['type'] == 'room' || t['type'] == 'zone') &&
        _rids(l['children']).any((id) => !_rids(t['children']).contains(id));
    (losesChildren ? losing : puts).add(step);
  }

  for (final l in live.where(inScope)) {
    if (deleteNew &&
        !targetIds.contains(l['id']) &&
        _deletableTypes.contains(l['type'])) {
      deletes.add(
        DeleteStep(
          l['type'] as String,
          l['id'] as String,
          'Delete ${_label(l)} (not in snapshot)',
        ),
      );
    }
  }
  return RestorePlan([...losing, ...puts, ...deletes, ...posts], warnings);
}

/// Runs the plan step by step; a failed step is reported and the rest still run.
Future<List<String>> applyRestore(RestorePlan p, Bridge b) async {
  final failures = <String>[];
  for (final s in p.steps) {
    try {
      switch (s) {
        case PutStep():
          await b.put(s.type, s.id, s.body);
        case PostStep():
          await b.post(s.type, s.body);
        case DeleteStep():
          await b.delete(s.type, s.id);
      }
    } catch (e) {
      failures.add('${s.summary}: $e');
    }
  }
  return failures;
}
