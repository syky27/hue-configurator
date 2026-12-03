import '../home/home.dart';

class SceneMatch {
  SceneMatch(this.mapped, this.unmatched);

  /// Source scene id → scene id in the target group.
  final Map<String, String> mapped;

  /// Source scene ids with no same-named scene in the target group.
  final List<String> unmatched;
}

/// Finds, for each scene, the scene with the same name in `targetGroupId`.
SceneMatch matchScenes(
  Iterable<String> sceneIds,
  String targetGroupId,
  Home h, {
  Map<String, String> overrides = const {},
}) {
  final byName = {
    for (final s in h.scenesIn(targetGroupId))
      s['metadata']['name'] as String: s['id'] as String,
  };
  final mapped = <String, String>{}, unmatched = <String>[];
  for (final id in sceneIds.toSet()) {
    final hit = overrides[id] ?? byName[h.nameOf(id)];
    if (hit != null) {
      mapped[id] = hit;
    } else {
      unmatched.add(id);
    }
  }
  return SceneMatch(mapped, unmatched);
}

/// Scene ids referenced anywhere inside a JSON value.
Iterable<String> sceneIdsIn(Object? v) sync* {
  if (v is Map) {
    if (v['rtype'] == 'scene' && v['rid'] is String) yield v['rid'] as String;
    for (final x in v.values) {
      yield* sceneIdsIn(x);
    }
  } else if (v is List) {
    for (final x in v) {
      yield* sceneIdsIn(x);
    }
  }
}

/// Copy of a JSON value with scene references replaced by `map`.
Object? replaceScenes(Object? v, Map<String, String> map) {
  if (v is Map) {
    if (v['rtype'] == 'scene' && map[v['rid']] != null) {
      return {...v, 'rid': map[v['rid']]};
    }
    return {
      for (final e in v.entries) e.key as String: replaceScenes(e.value, map),
    };
  }
  if (v is List) return v.map((x) => replaceScenes(x, map)).toList();
  return v;
}
