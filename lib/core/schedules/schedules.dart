import '../bridge/bridge.dart';
import '../home/home.dart';

/// Schedules: `behavior_instance`s of the built-in automation scripts.
///
/// The scripts only name their schema (`$ref: basic_wake_up_config.json#`),
/// so the configuration shapes below come from public sources. A real bridge
/// accepted a new wake up and a new timer (switched off) as built here and
/// read back the same (2026-12-04); running them is untested. It reports
/// `status: running` even for a schedule that is switched off.
///
/// Wake up ("Basic wake up routine"), seen in a real bridge dump
/// (github.com/hendriksen-mark/diyhue_test_files, resource.json):
/// `{when: {time_point: {type: 'time', time: {hour, minute}},
///   recurrence_days: ['monday', …]}, where: [{group: {rid, rtype}}],
///   style: 'sunrise'|'basic', fade_in_duration: {seconds},
///   turn_lights_off_after: {seconds}, end_brightness: 1–100}`.
/// `end_brightness` and `turn_lights_off_after` are optional; their names
/// come from the schema extracted from the Hue app
/// (github.com/jplot/koti, hue-sdk/schema/behaviors.json) and
/// github.com/bora-yarkin/hue-plus (bridge/payloads.py).
///
/// Go to sleep ("Go to sleep routines", "Native Go To Sleep"), real dump
/// (diyhue_test_files, v2api.json): `{when, where, fade_out_duration:
/// {seconds}, end_state: 'turn_off'|'nightlight'|'minimum_brightness',
/// style?: 'sunset'|'basic'}`. The `end_state` values are from the app schema.
///
/// Timers ("Timers"), code only (app schema, hue-plus), no real dump seen:
/// `{duration: {seconds}, where, what: [{group, recall?: {rid, rtype:
/// 'scene'}, actions?: […]}]}`. There is no `end_state`; `what` says what
/// happens when the timer ends. "Lights off" is sent as per-light `actions`
/// with `on: false`, the shape hue-plus uses for the Schedule script: a guess
/// for timers. A timer is started with `PUT {trigger: {start: …}}` (hue-plus
/// actions.py), not built here.
///
/// Coming home: `{what, where, when_constrained: {type: 'always'|'nighttime'|
/// 'between'}}`, real dump in openHAB's test resources
/// (openhab-addons, org.openhab.binding.hue, behavior_instance.json).
/// Leaving home and "Schedule" (`when_extended`) are shown read-only.

enum ScheduleKind { wakeUp, goToSleep, timer, comingHome, leavingHome, other }

/// Script names on the bridge (`behavior_script.metadata.name`) per kind.
const _scriptNames = {
  'Basic wake up routine': ScheduleKind.wakeUp,
  'Go to sleep routines': ScheduleKind.goToSleep,
  'Native Go To Sleep': ScheduleKind.goToSleep,
  'Timers': ScheduleKind.timer,
  'Coming home': ScheduleKind.comingHome,
  'Leaving home': ScheduleKind.leavingHome,
  'Schedule': ScheduleKind.other,
};

/// The script new schedules of `k` use (the first matching name above).
String? scriptIdFor(Home h, ScheduleKind k) {
  for (final name in _scriptNames.keys.where((n) => _scriptNames[n] == k)) {
    for (final s in h.ofType('behavior_script')) {
      if (s['metadata']?['name'] == name) return s['id'] as String;
    }
  }
  return null;
}

const weekdays = [
  'monday',
  'tuesday',
  'wednesday',
  'thursday',
  'friday',
  'saturday',
  'sunday',
];

class Schedule {
  const Schedule({
    required this.id,
    required this.scriptId,
    required this.kind,
    required this.name,
    this.enabled = true,
    this.days = const {},
    this.hour = 7,
    this.minute = 0,
    this.fadeSeconds = 1800,
    this.roomIds = const [],
    this.endBrightness = 100,
    this.turnOffAfterSeconds,
    this.durationSeconds = 1800,
    this.endState = 'turn_off',
    this.endSceneId,
    this.configuration = const {},
  });

  /// null for a schedule not on the bridge yet.
  final String? id;
  final String scriptId;
  final ScheduleKind kind;
  final String name;
  final bool enabled;
  final Set<String> days;
  final int hour;
  final int minute;
  final int fadeSeconds;
  final List<String> roomIds;
  final double endBrightness;

  /// Wake up only; null means the lights stay on.
  final int? turnOffAfterSeconds;
  final int durationSeconds;

  /// Go to sleep: `turn_off`, `nightlight` or `minimum_brightness`.
  final String endState;

  /// Timer: scene recalled when it ends; null turns the lights off.
  final String? endSceneId;

  /// The configuration as read, so fields this app doesn't know survive a save.
  final Map<String, dynamic> configuration;

  bool get editable =>
      kind == ScheduleKind.wakeUp ||
      kind == ScheduleKind.goToSleep ||
      kind == ScheduleKind.timer;

  Schedule copyWith({
    String? name,
    bool? enabled,
    Set<String>? days,
    int? hour,
    int? minute,
    int? fadeSeconds,
    List<String>? roomIds,
    double? endBrightness,
    int? Function()? turnOffAfterSeconds,
    int? durationSeconds,
    String? endState,
    String? Function()? endSceneId,
  }) => Schedule(
    id: id,
    scriptId: scriptId,
    kind: kind,
    name: name ?? this.name,
    enabled: enabled ?? this.enabled,
    days: days ?? this.days,
    hour: hour ?? this.hour,
    minute: minute ?? this.minute,
    fadeSeconds: fadeSeconds ?? this.fadeSeconds,
    roomIds: roomIds ?? this.roomIds,
    endBrightness: endBrightness ?? this.endBrightness,
    turnOffAfterSeconds: turnOffAfterSeconds == null
        ? this.turnOffAfterSeconds
        : turnOffAfterSeconds(),
    durationSeconds: durationSeconds ?? this.durationSeconds,
    endState: endState ?? this.endState,
    endSceneId: endSceneId == null ? this.endSceneId : endSceneId(),
    configuration: configuration,
  );
}

/// Seconds of a TimeSpan (`{hours?, minutes?, seconds?}`).
int? _secs(Object? d) => d is Map
    ? (d['hours'] as int? ?? 0) * 3600 +
          (d['minutes'] as int? ?? 0) * 60 +
          (d['seconds'] as int? ?? 0)
    : null;

/// The wake up, go to sleep, timer and coming / leaving home schedules.
/// Switch and motion programs ("Hue Accessories" etc.) are not included.
List<Schedule> schedulesOf(Home h) {
  final kindOf = {
    for (final s in h.ofType('behavior_script'))
      s['id'] as String: ?_scriptNames[s['metadata']?['name']],
  };
  final out = <Schedule>[
    for (final b in h.ofType('behavior_instance'))
      if (kindOf[b['script_id']] case final k?) parseSchedule(b, k),
  ];
  return out..sort(
    (a, b) => a.kind != b.kind
        ? a.kind.index.compareTo(b.kind.index)
        : a.name.compareTo(b.name),
  );
}

Schedule parseSchedule(Map<String, dynamic> b, ScheduleKind k) {
  final c = Map<String, dynamic>.from(b['configuration'] as Map? ?? const {});
  final time = c['when']?['time_point']?['time'] as Map?;
  return Schedule(
    id: b['id'] as String,
    scriptId: b['script_id'] as String,
    kind: k,
    name: b['metadata']?['name'] as String? ?? 'Schedule',
    enabled: b['enabled'] as bool? ?? false,
    days: {
      for (final d in c['when']?['recurrence_days'] as List? ?? const [])
        d as String,
    },
    hour: time?['hour'] as int? ?? 7,
    minute: time?['minute'] as int? ?? 0,
    fadeSeconds:
        _secs(c['fade_in_duration']) ?? _secs(c['fade_out_duration']) ?? 1800,
    roomIds: [
      for (final w in c['where'] as List? ?? const [])
        if (w['group']?['rid'] case final String id) id,
    ],
    endBrightness: (c['end_brightness'] as num? ?? 100).toDouble(),
    turnOffAfterSeconds: _secs(c['turn_lights_off_after']),
    durationSeconds: _secs(c['duration']) ?? 1800,
    endState: c['end_state'] as String? ?? 'turn_off',
    endSceneId: [
      for (final w in c['what'] as List? ?? const [])
        if (w['recall']?['rid'] case final String id) id,
    ].firstOrNull,
    configuration: c,
  );
}

/// A new schedule of kind `k` with the Hue app's defaults, or null when the
/// bridge has no script for it.
Schedule? newSchedule(Home h, ScheduleKind k) {
  final sid = scriptIdFor(h, k);
  if (sid == null) return null;
  return Schedule(
    id: null,
    scriptId: sid,
    kind: k,
    name: kindLabel(k),
    days: k == ScheduleKind.wakeUp
        ? weekdays.take(5).toSet()
        : weekdays.toSet(),
    hour: k == ScheduleKind.goToSleep ? 22 : 7,
    turnOffAfterSeconds: k == ScheduleKind.wakeUp ? 3600 : null,
  );
}

/// POST body for `s` (accepted by a real bridge for wake up and timer).
Map<String, dynamic> scheduleBody(Schedule s, Home h) {
  final c = jsonCopy(s.configuration);
  final where = [
    for (final id in s.roomIds)
      {
        'group': {'rid': id, 'rtype': h.byId(id)?['type'] ?? 'room'},
      },
  ];
  final when = <String, dynamic>{
    // keeps fields this app doesn't edit (randomization)
    ...?(c['when'] as Map<String, dynamic>?),
    'recurrence_days': [
      for (final d in weekdays)
        if (s.days.contains(d)) d,
    ],
    'time_point': {
      'type': 'time',
      'time': {'hour': s.hour, 'minute': s.minute},
    },
  };
  // no days means once; the bridge refuses an empty list (hue-plus)
  if (s.days.isEmpty) when.remove('recurrence_days');
  switch (s.kind) {
    case ScheduleKind.wakeUp:
      c
        ..['when'] = when
        ..['where'] = where
        ..['fade_in_duration'] = {'seconds': s.fadeSeconds}
        ..['end_brightness'] = s.endBrightness
        ..putIfAbsent('style', () => 'sunrise');
      if (s.turnOffAfterSeconds == null) {
        c.remove('turn_lights_off_after');
      } else {
        c['turn_lights_off_after'] = {'seconds': s.turnOffAfterSeconds};
      }
    case ScheduleKind.goToSleep:
      c
        ..['when'] = when
        ..['where'] = where
        ..['fade_out_duration'] = {'seconds': s.fadeSeconds}
        ..['end_state'] = s.endState;
    case ScheduleKind.timer:
      c
        ..['where'] = where
        ..['duration'] = {'seconds': s.durationSeconds}
        ..['what'] = [
          for (final w in where)
            s.endSceneId != null &&
                    h.byId(s.endSceneId!)?['group']?['rid'] ==
                        w['group']!['rid']
                ? {
                    ...w,
                    'recall': {'rid': s.endSceneId, 'rtype': 'scene'},
                  }
                : {
                    ...w,
                    'actions': [
                      for (final l in h.lightIdsIn(
                        h.byId(w['group']!['rid']! as String) ?? const {},
                      ))
                        {
                          'target': {'rid': l, 'rtype': 'light'},
                          'action': {
                            'on': {'on': false},
                          },
                        },
                    ],
                  },
        ];
    default:
      throw StateError('${s.kind} schedules are set up in the Hue app');
  }
  return {
    'type': 'behavior_instance',
    'script_id': s.scriptId,
    'enabled': s.enabled,
    'metadata': {'name': s.name},
    'configuration': c,
  };
}

String kindLabel(ScheduleKind k) => switch (k) {
  ScheduleKind.wakeUp => 'Wake up',
  ScheduleKind.goToSleep => 'Go to sleep',
  ScheduleKind.timer => 'Timer',
  ScheduleKind.comingHome => 'Coming home',
  ScheduleKind.leavingHome => 'Leaving home',
  ScheduleKind.other => 'Schedule',
};

/// 1800 → "30 min", 7200 → "2 h", 5400 → "1 h 30 min".
String durationText(int seconds) {
  final h = seconds ~/ 3600, m = (seconds % 3600) ~/ 60;
  if (h == 0) return '$m min';
  return m == 0 ? '$h h' : '$h h $m min';
}

String daysText(Set<String> days) {
  if (days.length == 7) return 'Every day';
  if (days.isEmpty) return 'Once';
  final set = days.toSet();
  if (set.containsAll(weekdays.take(5)) && days.length == 5) return 'Weekdays';
  if (set.containsAll(weekdays.skip(5)) && days.length == 2) return 'Weekends';
  return [
    for (final d in weekdays)
      if (days.contains(d)) '${d[0].toUpperCase()}${d.substring(1, 3)}',
  ].join(', ');
}

String _two(int n) => n.toString().padLeft(2, '0');
String timeText(int hour, int minute) => '${_two(hour)}:${_two(minute)}';

/// First line of a schedule card.
String whenText(Schedule s) => switch (s.kind) {
  ScheduleKind.wakeUp || ScheduleKind.goToSleep =>
    '${daysText(s.days)} · ${timeText(s.hour, s.minute)}',
  ScheduleKind.timer => 'Started from the Hue app or a switch',
  ScheduleKind.comingHome => 'When the first phone arrives',
  ScheduleKind.leavingHome => 'When the last phone leaves',
  ScheduleKind.other => 'Set up in the Hue app',
};

/// Second line of a schedule card.
String whatText(Schedule s, Home h) {
  final rooms = s.roomIds.isEmpty
      ? 'No rooms'
      : s.roomIds.map(h.nameOf).join(', ');
  return switch (s.kind) {
    ScheduleKind.wakeUp =>
      '$rooms · fades in over ${durationText(s.fadeSeconds)}',
    ScheduleKind.goToSleep =>
      '$rooms · fades out over ${durationText(s.fadeSeconds)}',
    ScheduleKind.timer => '$rooms off after ${durationText(s.durationSeconds)}',
    ScheduleKind.comingHome =>
      s.configuration['when_constrained']?['type'] == 'nighttime'
          ? '$rooms · after sunset'
          : rooms,
    _ => rooms,
  };
}

/// When a wake up or go to sleep runs next, after `now`, as one line; null
/// for other kinds and for schedules that are off. Wake up names the time the
/// fade starts.
String? nextText(Schedule s, DateTime now) {
  final wake = s.kind == ScheduleKind.wakeUp;
  if (!s.enabled || !(wake || s.kind == ScheduleKind.goToSleep)) return null;
  final lead = Duration(seconds: wake ? s.fadeSeconds : 0);
  for (var d = 0; d <= 7; d++) {
    final at = DateTime(now.year, now.month, now.day + d, s.hour, s.minute);
    if (!at.isAfter(now)) continue;
    if (s.days.isNotEmpty && !s.days.contains(weekdays[at.weekday - 1])) {
      continue;
    }
    final start = at.subtract(lead);
    if (!start.isAfter(now)) {
      return 'Fading in now · fully on at ${timeText(s.hour, s.minute)}';
    }
    DateTime day(DateTime x) => DateTime(x.year, x.month, x.day);
    final ahead = (day(start).difference(day(now)).inHours / 24).round();
    final when = switch (ahead) {
      0 => 'today',
      1 => 'tomorrow',
      _ => () {
        final n = weekdays[start.weekday - 1];
        return '${n[0].toUpperCase()}${n.substring(1, 3)}';
      }(),
    };
    return 'Next: $when ${timeText(start.hour, start.minute)}'
        '${wake ? ' (starts fading)' : ''}';
  }
  return null;
}
