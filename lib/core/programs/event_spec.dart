import '../home/home.dart';

/// What a button event does, in editable form (scenes by name).
enum EventKind {
  timeScenes,
  oneScene,
  sceneCycle,
  allOff,
  nothing,
  dimUp,
  dimDown,
}

/// Only offered on switches with dimming buttons (dimmer, smart button).
const dimKinds = {EventKind.dimUp, EventKind.dimDown};

const eventKindLabels = {
  EventKind.timeScenes: 'Scenes by time of day',
  EventKind.oneScene: 'One scene',
  EventKind.sceneCycle: 'Cycle through scenes',
  EventKind.allOff: 'All off',
  EventKind.nothing: 'Nothing',
  EventKind.dimUp: 'Brighter',
  EventKind.dimDown: 'Dimmer',
};

class Slot {
  const Slot(this.hour, this.minute, this.sceneName);
  final int hour;
  final int minute;

  /// null = "last state" (turn on as they were).
  final String? sceneName;
}

class EventSpec {
  EventSpec(
    this.kind, {
    this.slots = const [],
    this.sceneName,
    this.cycle = const [],
    bool? withOff,
  }) : withOff = withOff ?? kind != EventKind.oneScene;
  final EventKind kind;
  final List<Slot> slots;
  final String? sceneName;
  final List<String> cycle;

  /// A second press turns the lights off.
  final bool withOff;
}

String? _sceneName(Object? action, Home h) =>
    action is Map && action['recall'] != null
    ? h.nameOf(action['recall']['rid'] as String)
    : null;

/// Reads an event value; null when the app does not understand it.
EventSpec? specFromValue(Object? value, Home h) {
  if (value == null) return EventSpec(EventKind.nothing);
  if (value is! Map || value.length != 1) return null;
  final kind = value.keys.first;
  final v = value[kind];
  bool withOff(Object? x) => x is Map && x['with_off']?['enabled'] == true;
  switch (kind) {
    case 'action':
      if (v == 'all_off') return EventSpec(EventKind.allOff);
      if (v == 'do_nothing') return EventSpec(EventKind.nothing);
      if (v == 'dim_up') return EventSpec(EventKind.dimUp);
      if (v == 'dim_down') return EventSpec(EventKind.dimDown);
      return null;
    case 'time_based_extended':
      return EventSpec(
        EventKind.timeScenes,
        withOff: withOff(v),
        slots: [
          for (final s in (v['slots'] as List? ?? const []))
            Slot(
              s['start_time']?['hour'] as int? ?? 0,
              s['start_time']?['minute'] as int? ?? 0,
              _sceneName((s['actions'] as List?)?.firstOrNull?['action'], h),
            ),
        ],
      );
    case 'recall_single_extended':
      final a = (v['actions'] as List?)?.firstOrNull?['action'];
      final name = _sceneName(a, h);
      if (name == null) return null;
      return EventSpec(
        EventKind.oneScene,
        sceneName: name,
        withOff: withOff(v),
      );
    case 'scene_cycle_extended':
      return EventSpec(
        EventKind.sceneCycle,
        withOff: withOff(v),
        cycle: [
          for (final s in (v['slots'] as List? ?? const []))
            if (_sceneName((s as List).firstOrNull?['action'], h)
                case final String n)
              n,
        ],
      );
  }
  return null;
}

class BuiltValue {
  BuiltValue(this.value, this.unmatched);

  /// The event value, or null to remove the event (do nothing).
  final Object? value;
  final List<String> unmatched;
}

/// Builds the event value with scene names resolved in `groupId`.
BuiltValue buildValue(EventSpec spec, String groupId, Home h) {
  final byName = {
    for (final s in h.scenesIn(groupId))
      s['metadata']['name'] as String: s['id'] as String,
  };
  final unmatched = <String>[];
  Object recall(String name) {
    final id = byName[name];
    if (id == null) unmatched.add(name);
    return {
      'recall': {'rid': id ?? '', 'rtype': 'scene'},
    };
  }

  final Object? value = switch (spec.kind) {
    EventKind.nothing => null,
    EventKind.allOff => {'action': 'all_off'},
    EventKind.dimUp => {'action': 'dim_up'},
    EventKind.dimDown => {'action': 'dim_down'},
    EventKind.oneScene => {
      'recall_single_extended': {
        'actions': [
          {'action': recall(spec.sceneName ?? '')},
        ],
        'with_off': {'enabled': spec.withOff},
      },
    },
    EventKind.timeScenes => {
      'time_based_extended': {
        'slots': [
          for (final s
              in [...spec.slots]..sort(
                (a, b) =>
                    (a.hour * 60 + a.minute).compareTo(b.hour * 60 + b.minute),
              ))
            {
              'actions': [
                {
                  'action': s.sceneName == null
                      ? 'last_on'
                      : recall(s.sceneName!),
                },
              ],
              'start_time': {'hour': s.hour, 'minute': s.minute},
            },
        ],
        'with_off': {'enabled': spec.withOff},
      },
    },
    EventKind.sceneCycle => {
      'scene_cycle_extended': {
        'slots': [
          for (final n in spec.cycle)
            [
              {'action': recall(n)},
            ],
        ],
        'with_off': {'enabled': spec.withOff},
      },
    },
  };
  return BuiltValue(value, unmatched);
}
