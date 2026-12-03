import '../bridge/bridge.dart';
import '../home/home.dart';
import 'event_spec.dart';
import 'scene_match.dart';

/// Switch models this app can edit; others are shown read-only.
const editableModels = {'Hue wall switch module', 'Hue tap dial switch'};

/// One column of the switch table: a button (or the dial) with what a press
/// and a hold (dial: turning to minimum) do.
class ButtonColumn {
  const ButtonColumn(
    this.label,
    this.resourceId,
    this.press,
    this.hold,
    this.editable,
  );
  final String label;
  final String resourceId;
  final String? press;
  final String? hold;

  /// False when an event uses an action this app does not understand.
  final bool editable;
}

const knownKinds = {
  'time_based_extended',
  'time_based',
  'recall_single_extended',
  'recall_single',
  'scene_cycle_extended',
  'scene_cycle',
  'action',
};

const _actionNames = {
  'all_off': 'All off',
  'do_nothing': 'Nothing',
  'last_on': 'Last state',
  'dim_up': 'Brighter',
};

String? accessoriesScriptId(Home h) {
  for (final s in h.ofType('behavior_script')) {
    if (s['metadata']?['name'] == 'Hue Accessories') return s['id'] as String;
  }
  return null;
}

String _target(Map entry, Home h) {
  final where = entry['where'] as List? ?? const [];
  if (where.isEmpty) return '';
  final g = where.first['group'];
  return g == null ? '' : h.nameOf(g['rid'] as String);
}

/// Short text for one event value, e.g. `Time scenes · Hallway`. `null` if
/// the app does not understand the action.
String? summarize(Object? value, String target, Home h, {bool rotary = false}) {
  if (value is! Map || value.isEmpty) return null;
  final kind = value.keys.first as String;
  final v = value[kind];
  String withTarget(String s) => target.isEmpty ? s : '$s · $target';
  switch (kind) {
    case 'time_based_extended':
    case 'time_based':
      return withTarget('Time scenes');
    case 'scene_cycle_extended':
    case 'scene_cycle':
      return withTarget('Scene cycle');
    case 'action':
      return _actionNames[v] ?? v.toString();
    case 'recall_single_extended':
    case 'recall_single':
      final actions = (v is Map ? v['actions'] : v) as List? ?? const [];
      if (actions.isEmpty) return withTarget('Recall');
      final a = actions.first['action'];
      if (a is Map && a['recall'] != null) {
        return withTarget(h.nameOf(a['recall']['rid'] as String));
      }
      if (rotary && a == 'last_on') return withTarget('Dim');
      return _actionNames[a] ?? a.toString();
  }
  return null;
}

List<ButtonColumn> columnsFor(SwitchRow s, Home h) {
  final cfg = s.programId == null
      ? null
      : (h.byId(s.programId!)?['configuration'] as Map?);
  final buttons = (cfg?['buttons'] as Map?) ?? const {};
  final out = <ButtonColumn>[];
  final controls = s.buttonIds.keys.toList()..sort();
  for (final c in controls) {
    final id = s.buttonIds[c]!;
    final e = (buttons[id] as Map?) ?? const {};
    final t = _target(e, h);
    final hasPress = e['on_short_release'] != null,
        hasHold = e['on_long_press'] != null;
    final press = hasPress ? summarize(e['on_short_release'], t, h) : null;
    final hold = hasHold ? summarize(e['on_long_press'], t, h) : null;
    out.add(
      ButtonColumn(
        s.model.contains('wall switch') ? 'Rocker $c' : 'Button $c',
        id,
        hasPress ? press ?? 'Set in the Hue app' : null,
        hasHold ? hold ?? 'Set in the Hue app' : null,
        (!hasPress || specFromValue(e['on_short_release'], h) != null) &&
            (!hasHold || specFromValue(e['on_long_press'], h) != null),
      ),
    );
  }
  if (s.rotaryId != null) {
    final e = ((cfg?['rotaries'] as Map?)?[s.rotaryId] as Map?) ?? const {};
    final t = _target(e, h);
    final on = e['on_dim_on'] == null
        ? null
        : summarize(e['on_dim_on'], t, h, rotary: true);
    final off = e['on_dim_off'] == null
        ? null
        : summarize(e['on_dim_off'], t, h);
    out.add(
      ButtonColumn(
        'Dial',
        s.rotaryId!,
        on,
        off == null ? null : 'At minimum: ${off.toLowerCase()}',
        e['on_dim_on'] == null || on != null,
      ),
    );
  }
  return out;
}

class PasteResult {
  PasteResult({
    required this.configuration,
    this.unmatchedScenes = const [],
    this.matchedScenes = const {},
    this.incompatibleReason,
    this.createsProgram = false,
  });
  final Map<String, dynamic> configuration;
  final List<String> unmatchedScenes;
  final Map<String, String> matchedScenes;
  final String? incompatibleReason;
  final bool createsProgram;
}

String modeLabel(String? mode) => switch (mode) {
  'switch_single_rocker' => 'single rocker',
  'switch_dual_rocker' => 'dual rocker',
  'switch_single_pushbutton' => 'single push button',
  'switch_dual_pushbutton' => 'dual push button',
  _ => mode ?? 'unknown mode',
};

/// Skeleton configuration for a switch that has no program yet.
Map<String, dynamic> emptyConfiguration(SwitchRow s, Home h) => {
  'device': {'rid': s.deviceId, 'rtype': 'device'},
  'model_id': h.byId(s.deviceId)?['product_data']?['model_id'],
  'buttons': <String, dynamic>{},
  if (s.rotaryId != null) 'rotaries': <String, dynamic>{},
};

/// The source switch's program rewritten for `target`. With
/// `retargetGroupId`, actions aimed at the source switch's room are aimed at
/// that group instead and their scenes are matched by name there.
PasteResult pasteProgram({
  required SwitchRow source,
  required SwitchRow target,
  required Home h,
  String? retargetGroupId,
  Map<String, String> sceneOverrides = const {},
}) {
  final src = source.programId == null
      ? null
      : (h.byId(source.programId!)?['configuration'] as Map<String, dynamic>?);
  String? reason;
  if (src == null) {
    reason = '${source.name} has no program to copy';
  } else if (!editableModels.contains(source.model)) {
    reason = '${source.model} switches: edit in the Hue app';
  } else if (source.model != target.model) {
    reason =
        '${target.name} is a ${target.model}; the source is a ${source.model}';
  } else if (source.mode != target.mode) {
    reason =
        '${target.name} is a ${modeLabel(target.mode)}; the source is a ${modeLabel(source.mode)}';
  }
  if (reason != null) {
    return PasteResult(configuration: const {}, incompatibleReason: reason);
  }

  final cfg = jsonCopy(src!);
  cfg['device'] = {'rid': target.deviceId, 'rtype': 'device'};
  final modelId = h.byId(target.deviceId)?['product_data']?['model_id'];
  if (modelId != null) cfg['model_id'] = modelId;
  final idMap = {
    for (final c in source.buttonIds.keys)
      if (target.buttonIds[c] != null)
        source.buttonIds[c]!: target.buttonIds[c]!,
    if (source.rotaryId != null && target.rotaryId != null)
      source.rotaryId!: target.rotaryId!,
  };
  final retarget = retargetGroupId != null && retargetGroupId != source.roomId;
  final groupType = retarget
      ? ((h.byId(retargetGroupId)?['type'] as String?) ?? 'room')
      : null;
  final scenesToMap = <String>{};

  Map<String, dynamic> remap(Map entries) {
    final out = <String, dynamic>{};
    for (final e in entries.entries) {
      final newId = idMap[e.key];
      if (newId == null) continue;
      final entry = Map<String, dynamic>.from(e.value as Map);
      if (retarget) {
        var hit = false;
        entry['where'] = [
          for (final w in entry['where'] as List? ?? const [])
            if (w['group']?['rid'] == source.roomId)
              () {
                hit = true;
                return {
                  'group': {'rid': retargetGroupId, 'rtype': groupType},
                };
              }()
            else
              w,
        ];
        if (hit) {
          entry['_retarget'] = true;
          scenesToMap.addAll(sceneIdsIn(entry));
        }
      }
      out[newId] = entry;
    }
    return out;
  }

  cfg['buttons'] = remap(cfg['buttons'] as Map? ?? const {});
  if (cfg['rotaries'] != null) cfg['rotaries'] = remap(cfg['rotaries'] as Map);

  var match = SceneMatch(const {}, const []);
  if (scenesToMap.isNotEmpty) {
    match = matchScenes(
      scenesToMap,
      retargetGroupId!,
      h,
      overrides: sceneOverrides,
    );
  }
  for (final part in ['buttons', 'rotaries']) {
    final m = cfg[part] as Map?;
    if (m == null) continue;
    for (final k in m.keys.toList()) {
      final entry = m[k] as Map<String, dynamic>;
      if (entry.remove('_retarget') == true && match.mapped.isNotEmpty) {
        m[k] = replaceScenes(entry, match.mapped);
      }
    }
  }
  return PasteResult(
    configuration: cfg,
    unmatchedScenes: match.unmatched,
    matchedScenes: match.mapped,
    createsProgram: target.programId == null,
  );
}

/// A copy of `configuration` with one event of one button (or rotary) set.
Map<String, dynamic> setEvent(
  Map configuration,
  String resourceId,
  String event,
  Object? value, {
  List<Map<String, dynamic>>? where,
  bool rotary = false,
}) {
  final cfg = jsonCopy(Map<String, dynamic>.from(configuration));
  final part =
      rotary || (cfg['rotaries'] as Map?)?.containsKey(resourceId) == true
      ? 'rotaries'
      : 'buttons';
  final entries = (cfg[part] ??= <String, dynamic>{}) as Map;
  final entry = (entries[resourceId] ??= <String, dynamic>{}) as Map;
  if (value == null) {
    entry.remove(event);
  } else {
    entry[event] = value;
  }
  if (where != null) entry['where'] = where;
  return cfg;
}

/// After a button's target group changed for `editedEvent`, its other events
/// still recall scenes of the old group. Matches them by name in `groupId`.
({Map<String, dynamic> configuration, List<String> unmatched})
rematchOtherEvents(
  Map configuration,
  String resourceId,
  String editedEvent,
  String groupId,
  Home h,
) {
  final cfg = jsonCopy(Map<String, dynamic>.from(configuration));
  final part = (cfg['rotaries'] as Map?)?.containsKey(resourceId) == true
      ? 'rotaries'
      : 'buttons';
  final entry = ((cfg[part] as Map?) ?? const {})[resourceId] as Map?;
  final unmatched = <String>[];
  if (entry == null) return (configuration: cfg, unmatched: unmatched);
  for (final k in entry.keys.toList()) {
    if (k == editedEvent || k == 'where') continue;
    final ids = sceneIdsIn(entry[k]).toList();
    if (ids.isEmpty) continue;
    final m = matchScenes(ids, groupId, h);
    unmatched.addAll(m.unmatched.map(h.nameOf));
    entry[k] = replaceScenes(entry[k], m.mapped);
  }
  return (configuration: cfg, unmatched: unmatched);
}
