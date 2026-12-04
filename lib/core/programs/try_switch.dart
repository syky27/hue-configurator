import '../changes/change_set.dart';
import '../home/home.dart';

/// What someone can do with a switch. A hold starts with [holdStart] after
/// the switch's repeat interval and, for a dimming hold, goes on with
/// [holdRepeat] until it is let go.
enum Gesture {
  press,
  holdStart,
  holdRepeat,
  turnRight,
  turnLeft,
  turnToMinimum,
}

/// Brightness change per dial step and per dimming repeat, in %.
const dialStep = 10.0;
const holdStep = 20.0;

class TryResult {
  const TryResult(this.ops, this.text, {this.canTry = true});
  const TryResult.no(this.text) : ops = const [], canTry = false;

  /// Light writes for [GuardedBridge.tryLights]: scene recalls and
  /// grouped_light puts only.
  final List<Op> ops;

  /// What it does, e.g. "Recalls Evening in Living Kitchen".
  final String text;
  final bool canTry;
}

/// What doing `g` on the button (or dial) `resourceId` of `r` would do at
/// `at`, worked out from its program. The bridge cannot be sent a fake button
/// event, so the app performs the action itself. `cycleStep` is how many
/// times a scene cycle was already pressed in this try session.
TryResult tryGesture(
  SwitchRow r,
  String resourceId,
  Gesture g,
  Home h, {
  required DateTime at,
  int cycleStep = 0,
}) {
  final cfg = r.programId == null
      ? null
      : h.byId(r.programId!)?['configuration'] as Map?;
  final entry =
      ((cfg?['buttons'] as Map?)?[resourceId] ??
              (cfg?['rotaries'] as Map?)?[resourceId])
          as Map?;
  if (entry == null) return const TryResult.no('Not set');
  final group =
      (entry['where'] as List?)?.firstOrNull?['group']?['rid'] as String?;
  final gl = group == null ? null : _groupedLight(h, group);
  if (group == null || gl == null) return const TryResult.no('No room set');
  final room = h.nameOf(group);
  final lightsOn = h.byId(gl)?['on']?['on'] == true;

  final on = Op('PUT', 'grouped_light', gl, {
    'on': {'on': true},
  });
  final off = Op('PUT', 'grouped_light', gl, {
    'on': {'on': false},
  });
  Op dim(String dir, double by) => Op('PUT', 'grouped_light', gl, {
    'dimming_delta': {'action': dir, 'brightness_delta': by},
  });
  TryResult turnOff() => TryResult([off], 'Turns $room off');
  TryResult lastOn() => TryResult([on], 'Turns $room on as it was');

  /// One action of a slot, cycle step or recall list.
  TryResult? act(Object? a) {
    if (a == 'last_on') return lastOn();
    if (a == 'all_off') return turnOff();
    final recall = a is Map ? a['recall'] : null;
    final scene = recall is Map ? recall['rid'] : null;
    if (scene is String) {
      return TryResult([
        Op('PUT', 'scene', scene, {
          'recall': {'action': 'active'},
        }),
      ], 'Recalls ${h.nameOf(scene)} in $room');
    }
    return null;
  }

  TryResult? firstOf(Object? actions) =>
      act((actions as List?)?.firstOrNull?['action']);

  TryResult run(Object? value, {required double step}) {
    if (value == null) return const TryResult.no('Not set');
    if (value is! Map || value.length != 1) {
      return const TryResult.no('Set in the Hue app');
    }
    final kind = value.keys.first;
    final v = value[kind];
    final withOff = v is Map && v['with_off']?['enabled'] == true;
    final TryResult? out = switch (kind) {
      'action' => switch (v) {
        'all_off' => turnOff(),
        'dim_up' => TryResult([dim('up', step)], 'Brightens $room'),
        'dim_down' => TryResult([dim('down', step)], 'Dims $room'),
        'do_nothing' => const TryResult.no('Does nothing'),
        _ => null,
      },
      _ when withOff && lightsOn => turnOff(),
      'time_based_extended' => firstOf(
        _slotAt(v['slots'] as List? ?? const [], at)?['actions'],
      ),
      'recall_single_extended' => firstOf(v['actions']),
      'recall_single' => firstOf(v),
      'scene_cycle_extended' => () {
        final slots = v['slots'] as List? ?? const [];
        return slots.isEmpty ? null : firstOf(slots[cycleStep % slots.length]);
      }(),
      _ => null,
    };
    return out ?? const TryResult.no('Set in the Hue app');
  }

  switch (g) {
    case Gesture.press:
      return run(entry['on_short_release'], step: holdStep);
    case Gesture.holdStart:
      return run(entry['on_long_press'] ?? entry['on_repeat'], step: holdStep);
    case Gesture.holdRepeat:
      final rep = entry['on_repeat'];
      return rep == null
          ? const TryResult.no('Does not repeat')
          : run(rep, step: holdStep);
    case Gesture.turnRight:
      final up = dim('up', dialStep);
      if (lightsOn) return TryResult([up], 'Brightens $room');
      final first = run(entry['on_dim_on'], step: dialStep);
      return first.canTry
          ? TryResult([...first.ops, up], '${first.text}, then brightens')
          : TryResult([on, up], 'Turns $room on and brightens');
    case Gesture.turnLeft:
      return TryResult([dim('down', dialStep)], 'Dims $room');
    case Gesture.turnToMinimum:
      return run(entry['on_dim_off'], step: dialStep);
  }
}

String? _groupedLight(Home h, String group) =>
    (h.byId(group)?['services'] as List?)
            ?.where((s) => s['rtype'] == 'grouped_light')
            .firstOrNull?['rid']
        as String?;

/// The slot whose start is the latest one not after `at`; before the first
/// slot of the day it is still the last one of the day before.
Map? _slotAt(List slots, DateTime at) {
  if (slots.isEmpty) return null;
  int start(Object? s) {
    final t = (s as Map)['start_time'] as Map? ?? const {};
    return (t['hour'] as int? ?? 0) * 60 + (t['minute'] as int? ?? 0);
  }

  final sorted = [...slots]..sort((a, b) => start(a).compareTo(start(b)));
  final now = at.hour * 60 + at.minute;
  return (sorted.lastWhere((s) => start(s) <= now, orElse: () => sorted.last)
      as Map);
}
