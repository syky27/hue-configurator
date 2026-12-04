import '../bridge/bridge.dart';
import '../changes/change_set.dart';
import '../home/home.dart';
import 'event_spec.dart';
import 'scene_match.dart';

/// A switch model this app can edit, keyed by product name in [switchModels].
class SwitchModel {
  const SwitchModel(
    this.chip,
    this.columns, {
    this.dims = false,
    this.tested = true,
  });

  /// Short name for the filter chips.
  final String chip;

  /// Table columns. Button models map them to buttons by `control_id` order.
  final List<String> columns;

  /// Has dimming buttons, so Brighter / Dimmer are offered.
  final bool dims;

  /// False: the program format is the one the other models use, untested on
  /// a real bridge with this model.
  final bool tested;
}

const switchModels = {
  // RDM001, RDM004
  'Hue wall switch module': SwitchModel('Wall module', [
    'Rocker 1',
    'Rocker 2',
  ]),
  // RDM002
  'Hue tap dial switch': SwitchModel('Tap dial', [
    'Button 1',
    'Button 2',
    'Button 3',
    'Button 4',
    'Dial',
  ]),
  // RWL020, RWL021, RWL022. Untested on a real bridge.
  'Hue dimmer switch': SwitchModel(
    'Dimmer',
    ['On', 'Brighter', 'Dimmer', 'Off / Hue'],
    dims: true,
    tested: false,
  ),
  // ROM001, RDM003: one button, shown as its press, hold and time slots.
  // Untested on a real bridge.
  'Hue smart button': SwitchModel(
    'Smart button',
    ['Press', 'Hold', 'Time of day'],
    dims: true,
    tested: false,
  ),
};

/// Switch models this app can edit; others are shown read-only.
final editableModels = switchModels.keys.toSet();

const _lastOnSlot = {
  'actions': [
    {'action': 'last_on'},
  ],
  'start_time': {'hour': 0, 'minute': 0},
};

/// The Hue app's usual programs by button `control_id`, for a switch that has
/// none yet. Untested on a real bridge.
const _defaultButtons = <String, Map<int, Map<String, dynamic>>>{
  'Hue dimmer switch': {
    1: {
      'on_short_release': {
        'time_based_extended': {
          'slots': [_lastOnSlot],
          'with_off': {'enabled': false},
        },
      },
    },
    2: {
      'on_short_release': {'action': 'dim_up'},
      'on_repeat': {'action': 'dim_up'},
    },
    3: {
      'on_short_release': {'action': 'dim_down'},
      'on_repeat': {'action': 'dim_down'},
    },
    4: {
      'on_short_release': {'action': 'all_off'},
    },
  },
  'Hue smart button': {
    1: {
      'on_short_release': {
        'time_based_extended': {
          'slots': [_lastOnSlot],
          'with_off': {'enabled': true},
        },
      },
      // shortcut: the Hue app dims up and down in turn; the action name for
      // that is unknown, so a hold dims up.
      'on_repeat': {'action': 'dim_up'},
    },
  },
};

bool _isDim(Object? v) =>
    v is Map && (v['action'] == 'dim_up' || v['action'] == 'dim_down');

/// What holding the button does: `on_long_press` (once) or `on_repeat`
/// (keeps going while held, used for dimming).
Object? holdValue(Map? entry) => entry?['on_long_press'] ?? entry?['on_repeat'];

/// One column of the switch table: a button (or the dial) with what a press
/// and a hold (dial: turning to minimum) do.
class ButtonColumn {
  const ButtonColumn(
    this.label,
    this.resourceId,
    this.press,
    this.hold,
    this.editable, {
    this.holdPrefix = 'Hold: ',
  });
  final String label;
  final String resourceId;
  final String? press;
  final String? hold;

  /// False when an event uses an action this app does not understand.
  final bool editable;

  /// Put before [hold] in the cell.
  final String holdPrefix;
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
  'dim_down': 'Dimmer',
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
  final labels = switchModels[s.model]?.columns ?? const [];
  for (final c in controls) {
    final id = s.buttonIds[c]!;
    final e = (buttons[id] as Map?) ?? const {};
    final t = _target(e, h);
    final pressV = e['on_short_release'], holdV = holdValue(e);
    String? text(Object? v) =>
        v == null ? null : summarize(v, t, h) ?? 'Set in the Hue app';
    final editable =
        specFromValue(pressV, h) != null && specFromValue(holdV, h) != null;
    if (s.model == 'Hue smart button') {
      return [..._smartButton(id, pressV, holdV, t, h, editable, text)];
    }
    out.add(
      ButtonColumn(
        labels.elementAtOrNull(c - 1) ?? 'Button $c',
        id,
        text(pressV),
        text(holdV),
        editable,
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
        holdPrefix: '',
      ),
    );
  }
  return out;
}

/// A smart button's one button as three columns: what a press does, what
/// holding does, and the press's scenes by time of day.
Iterable<ButtonColumn> _smartButton(
  String id,
  Object? press,
  Object? hold,
  String target,
  Home h,
  bool editable,
  String? Function(Object?) text,
) sync* {
  final timed = press is Map
      ? (press['time_based_extended'] ?? press['time_based']) as Map?
      : null;
  String withTarget(String x) => target.isEmpty ? x : '$x · $target';
  yield ButtonColumn(
    'Press',
    id,
    timed == null
        ? text(press)
        : withTarget(timed['with_off']?['enabled'] == true ? 'On / off' : 'On'),
    null,
    editable,
  );
  yield ButtonColumn('Hold', id, text(hold), null, editable);
  String two(Object? n) => '${n ?? 0}'.padLeft(2, '0');
  final slots = [
    for (final s in timed?['slots'] as List? ?? const [])
      () {
        final a = (s['actions'] as List?)?.firstOrNull?['action'];
        final scene = a is Map && a['recall'] != null
            ? h.nameOf(a['recall']['rid'] as String)
            : 'Last state';
        return '${two(s['start_time']?['hour'])}:${two(s['start_time']?['minute'])} $scene';
      }(),
  ];
  yield ButtonColumn(
    'Time of day',
    id,
    press == null
        ? null
        : slots.length > 1
        ? slots.first
        : 'Same all day',
    slots.length > 1 ? slots.skip(1).join(' · ') : null,
    editable,
    holdPrefix: '',
  );
}

class PasteResult {
  PasteResult({
    required this.configuration,
    this.unmatchedScenes = const [],
    this.matchedScenes = const {},
    this.incompatibleReason,
    this.createsProgram = false,
    this.missingScenes = const [],
    this.newScenes = const [],
    this.skipEmptiesButton = false,
  });
  final Map<String, dynamic> configuration;
  final List<String> unmatchedScenes;
  final Map<String, String> matchedScenes;
  final String? incompatibleReason;
  final bool createsProgram;

  /// Source scene ids with no same-named scene in the target group (even if
  /// an override or a new scene fills them). These need a decision.
  final List<String> missingScenes;

  /// Scenes to create first (with `createMissing`); the configuration refers
  /// to them by [WriteScene.ref].
  final List<WriteScene> newScenes;

  /// Skipping the missing scenes would leave a button action with no scene.
  final bool skipEmptiesButton;
}

const _wallModule = 'Hue wall switch module';

/// Holding a button is reported: every model except a wall switch module
/// wired to rockers (a rocker only flips).
bool canHold(SwitchRow r) =>
    r.model != _wallModule || (r.mode?.endsWith('pushbutton') ?? false);

/// A hold can dim (keeps dimming while held). For a wall switch module in
/// push button mode this is untested on a real bridge.
bool canDim(SwitchRow r) =>
    (switchModels[r.model]?.dims ?? false) ||
    (r.model == _wallModule && canHold(r));

Map<String, dynamic>? _inputConfig(SwitchRow r, Home h) => h
    .ofType('switch_input_configuration')
    .where((x) => x['owner']?['rid'] == r.deviceId)
    .firstOrNull;

/// Modes the bridge lists for a wall switch module; empty for other switches.
List<String> switchModesOf(SwitchRow r, Home h) => [
  for (final m
      in _inputConfig(r, h)?['switch_mode']?['mode_values'] as List? ??
          const [])
    m as String,
];

/// `set` once the module uses its mode; something else (e.g. `changing`)
/// while a battery module has not picked up a new one yet.
String? switchModeStatus(SwitchRow r, Home h) =>
    _inputConfig(r, h)?['switch_mode']?['status'] as String?;

/// Sets what is wired to a wall switch module. Null when it already has that
/// mode or has no input configuration. Untested on a real bridge.
UpdateResource? setSwitchMode(SwitchRow r, String mode, Home h) {
  final cfg = _inputConfig(r, h);
  if (cfg == null || r.mode == mode) return null;
  return UpdateResource(
    'switch_input_configuration',
    cfg['id'] as String,
    {
      'switch_mode': {'mode': mode},
    },
    'Set “${r.name}” to ${modeLabel(mode)}',
  );
}

String modeLabel(String? mode) => switch (mode) {
  'switch_single_rocker' => 'single rocker',
  'switch_dual_rocker' => 'dual rocker',
  'switch_single_pushbutton' => 'single push button',
  'switch_dual_pushbutton' => 'dual push button',
  _ => mode ?? 'unknown mode',
};

/// Skeleton configuration for a switch that has no program yet, with the
/// model's usual button actions aimed at its room.
Map<String, dynamic> emptyConfiguration(SwitchRow s, Home h) => {
  'device': {'rid': s.deviceId, 'rtype': 'device'},
  'model_id': h.byId(s.deviceId)?['product_data']?['model_id'],
  'buttons': <String, dynamic>{
    for (final e in (_defaultButtons[s.model] ?? const {}).entries)
      if (s.buttonIds[e.key] case final String id)
        id: {
          ...jsonCopy(e.value),
          if (s.roomId != null)
            'where': [
              {
                'group': {'rid': s.roomId, 'rtype': 'room'},
              },
            ],
        },
  },
  if (s.rotaryId != null) 'rotaries': <String, dynamic>{},
};

/// The source switch's program rewritten for `target`. With
/// `retargetGroupId`, actions aimed at the source switch's room are aimed at
/// that group instead and their scenes are matched by name there.
/// A scene with no match and no override is dropped from its action (an
/// action left with no scene is removed), or with `createMissing` copied into
/// the group as a new scene.
PasteResult pasteProgram({
  required SwitchRow source,
  required SwitchRow target,
  required Home h,
  String? retargetGroupId,
  Map<String, String> sceneOverrides = const {},
  bool createMissing = false,
  String? onlyResource,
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
  if (onlyResource != null) {
    for (final part in ['buttons', 'rotaries']) {
      (cfg[part] as Map?)?.removeWhere((k, _) => k != onlyResource);
    }
  }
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
  var missing = const <String>[];
  if (scenesToMap.isNotEmpty) {
    missing = matchScenes(scenesToMap, retargetGroupId!, h).unmatched;
    match = matchScenes(
      scenesToMap,
      retargetGroupId,
      h,
      overrides: sceneOverrides,
    );
  }
  final newScenes = <WriteScene>[];
  final refs = <String, String>{};
  if (createMissing) {
    for (final id in match.unmatched) {
      final ref = refs[id] = newSceneRef(id, retargetGroupId!);
      final name = h.nameOf(id);
      newScenes.add(
        WriteScene(
          null,
          copySceneBody(id, retargetGroupId, h),
          name: name,
          ref: ref,
          summary: 'New scene “$name” in ${h.nameOf(retargetGroupId)}',
        ),
      );
    }
  }
  var empties = false;
  for (final part in ['buttons', 'rotaries']) {
    final m = cfg[part] as Map?;
    if (m == null) continue;
    for (final k in m.keys.toList()) {
      final entry = m[k] as Map<String, dynamic>;
      if (entry.remove('_retarget') != true) continue;
      final mapped =
          replaceScenes(entry, {...match.mapped, ...refs})
              as Map<String, dynamic>;
      final dropped = dropScenes(mapped, match.unmatched.toSet());
      empties |= dropped.emptied;
      final next = createMissing ? mapped : dropped.entry;
      if (next.keys.every((x) => x == 'where')) {
        m.remove(k);
      } else {
        m[k] = next;
      }
    }
  }
  return PasteResult(
    configuration: onlyResource == null
        ? cfg
        : _mergeOne(cfg, idMap[onlyResource], target, h),
    unmatchedScenes: match.unmatched,
    matchedScenes: match.mapped,
    createsProgram: target.programId == null,
    missingScenes: missing,
    newScenes: newScenes,
    skipEmptiesButton: empties,
  );
}

/// The target's own program with only the pasted button (or dial) `id`
/// taken from `pasted`.
Map<String, dynamic> _mergeOne(
  Map<String, dynamic> pasted,
  String? id,
  SwitchRow target,
  Home h,
) {
  final own = target.programId == null
      ? null
      : h.byId(target.programId!)?['configuration'] as Map<String, dynamic>?;
  if (own == null || id == null) return pasted;
  final out = jsonCopy(own);
  for (final part in ['buttons', 'rotaries']) {
    final mine = (pasted[part] as Map?)?[id];
    if (mine != null) {
      (out[part] ??= <String, dynamic>{})[id] = mine;
    } else {
      (out[part] as Map?)?.remove(id);
    }
  }
  return out;
}

/// Placeholder id of the copy of `sceneId` to be created in `groupId`; the
/// same for every switch pasted into that group.
String newSceneRef(String sceneId, String groupId) =>
    '${pendingRefPrefix}scene:$sceneId:$groupId';

/// A button entry without the actions (time slots, cycle steps, recalls)
/// that use `sceneIds`. An event left with no action is removed; `emptied`
/// tells whether that happened.
({Map<String, dynamic> entry, bool emptied}) dropScenes(
  Map<String, dynamic> entry,
  Set<String> sceneIds,
) {
  Object? drop(Object? v) => v is List
      ? [
          for (final x in v)
            if (!sceneIdsIn(x).any(sceneIds.contains)) drop(x),
        ]
      : v is Map
      ? {for (final e in v.entries) e.key as String: drop(e.value)}
      : v;
  final out = <String, dynamic>{};
  var emptied = false;
  for (final e in entry.entries) {
    if (e.key == 'where' || !sceneIdsIn(e.value).any(sceneIds.contains)) {
      out[e.key] = e.value;
      continue;
    }
    final v = drop(e.value) as Map;
    final inner = v.values.firstOrNull;
    final list = inner is List ? inner : (inner?['slots'] ?? inner?['actions']);
    if (list is List && list.isEmpty) {
      emptied = true;
    } else {
      out[e.key] = v;
    }
  }
  return (entry: out, emptied: emptied);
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
  if (event == 'on_long_press' || event == 'on_repeat') {
    // one hold action: dimming repeats while held, anything else fires once
    entry.remove('on_long_press');
    entry.remove('on_repeat');
    event = _isDim(value) ? 'on_repeat' : 'on_long_press';
  }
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
