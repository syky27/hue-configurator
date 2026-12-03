import '../bridge/bridge.dart';
import '../home/home.dart';
import 'scene_match.dart';
import 'switch_program.dart' show PasteResult;

class MotionSlot {
  const MotionSlot(
    this.start,
    this.onMotion,
    this.sceneId,
    this.noMotionAfter,
    this.afterAction,
  );
  final String start; // HH:MM
  final String onMotion; // scene name or "Do nothing"
  final String? sceneId;
  final Duration? noMotionAfter;
  final String afterAction;
}

List _slots(Map cfg) =>
    (cfg['motion']?['when']?['timeslots'] as List?) ?? const [];

String _hhmm(Map slot) {
  final t = slot['start_time']?['time'] ?? const {};
  String two(Object? n) => (n as int? ?? 0).toString().padLeft(2, '0');
  return '${two(t['hour'])}:${two(t['minute'])}';
}

List<MotionSlot> slotsFor(MotionArea a, Home h, {Map? configuration}) {
  final cfg =
      configuration ??
      (a.programId == null
          ? null
          : (h.byId(a.programId!)?['configuration'] as Map?));
  if (cfg == null) return const [];
  return [
    for (final s in _slots(cfg))
      () {
        final first = ((s['on_motion']?['recall_single'] as List?) ?? const [])
            .firstOrNull?['action'];
        final sceneId = first is Map
            ? (first['recall']?['rid'] as String?)
            : null;
        final after = s['on_no_motion']?['after'] as Map?;
        final then =
            ((s['on_no_motion']?['recall_single'] as List?) ?? const [])
                .firstOrNull?['action'];
        return MotionSlot(
          _hhmm(s),
          sceneId != null
              ? h.nameOf(sceneId)
              : (first == 'do_nothing' ? 'Do nothing' : '${first ?? '—'}'),
          sceneId,
          after == null
              ? null
              : Duration(
                  hours: after['hours'] as int? ?? 0,
                  minutes: after['minutes'] as int? ?? 0,
                  seconds: after['seconds'] as int? ?? 0,
                ),
          then == 'all_off'
              ? 'All off'
              : (then is Map && then['recall'] != null
                    ? h.nameOf(then['recall']['rid'])
                    : '${then ?? '—'}'),
        );
      }(),
  ];
}

Map<String, dynamic> _withSlots(Map cfg, List slots) {
  final c = jsonCopy(Map<String, dynamic>.from(cfg));
  slots.sort((a, b) => _hhmm(a).compareTo(_hhmm(b)));
  c['motion']['when']['timeslots'] = slots;
  return c;
}

Map<String, dynamic> _after(Duration d) =>
    d.inSeconds % 60 != 0 ? {'seconds': d.inSeconds} : {'minutes': d.inMinutes};

Map<String, dynamic> setSlot(
  Map cfg,
  int index, {
  String? sceneId,
  bool? doNothing,
  Duration? after,
}) {
  final slots = jsonCopy(_slots(cfg));
  final s = slots[index] as Map;
  if (sceneId != null) {
    s['on_motion'] = {
      'recall_single': [
        {
          'action': {
            'recall': {'rid': sceneId, 'rtype': 'scene'},
          },
        },
      ],
    };
  } else if (doNothing == true) {
    s['on_motion'] = {
      'recall_single': [
        {'action': 'do_nothing'},
      ],
    };
  }
  if (after != null) {
    (s['on_no_motion'] ??= {
      'recall_single': [
        {'action': 'all_off'},
      ],
    })['after'] = _after(
      after,
    );
  }
  return _withSlots(cfg, slots);
}

Map<String, dynamic> addSlot(
  Map cfg, {
  required int hour,
  required int minute,
  String? sceneId,
}) {
  final slots = jsonCopy(_slots(cfg));
  final template = slots.isNotEmpty
      ? jsonCopy(slots.last) as Map
      : <String, dynamic>{};
  template['start_time'] = {
    'time': {'hour': hour, 'minute': minute},
    'type': 'time',
  };
  template['on_motion'] = {
    'recall_single': [
      sceneId == null
          ? {'action': 'do_nothing'}
          : {
              'action': {
                'recall': {'rid': sceneId, 'rtype': 'scene'},
              },
            },
    ],
  };
  template['on_no_motion'] ??= {
    'after': {'minutes': 3},
    'recall_single': [
      {'action': 'all_off'},
    ],
  };
  return _withSlots(cfg, [...slots, template]);
}

Map<String, dynamic> removeSlot(Map cfg, int index) =>
    _withSlots(cfg, jsonCopy(_slots(cfg))..removeAt(index));

/// Body for a `convenience_area_motion` PUT.
Map<String, dynamic> convenienceBody({
  int? sensitivity,
  String? algorithmMode,
}) => {
  if (sensitivity != null) 'sensitivity': {'sensitivity': sensitivity},
  'algorithm_mode': ?algorithmMode,
};

/// `from`'s motion program rewritten for area `to`: its room, its motion
/// service, and scenes matched by name in its room.
PasteResult copyMotionProgram({
  required MotionArea from,
  required MotionArea to,
  required Home h,
  Map<String, String> sceneOverrides = const {},
}) {
  final src = from.programId == null
      ? null
      : (h.byId(from.programId!)?['configuration'] as Map?);
  if (src == null) {
    return PasteResult(
      configuration: const {},
      incompatibleReason: '${from.name} has no motion program',
    );
  }
  if (to.convenienceId == null) {
    return PasteResult(
      configuration: const {},
      incompatibleReason: '${to.name} has no motion service',
    );
  }
  final cfg = jsonCopy(Map<String, dynamic>.from(src));
  cfg['source'] = {'rid': to.id, 'rtype': 'motion_area_configuration'};
  cfg['motion']['motion_service'] = {
    'rid': to.convenienceId,
    'rtype': 'convenience_area_motion',
  };
  cfg['motion']['where'] = [
    {
      'group': {'rid': to.roomId, 'rtype': 'room'},
    },
  ];
  var match = SceneMatch(const {}, const []);
  if (to.roomId != from.roomId) {
    match = matchScenes(
      sceneIdsIn(cfg),
      to.roomId,
      h,
      overrides: sceneOverrides,
    );
    cfg['motion'] = replaceScenes(cfg['motion'], match.mapped);
  }
  return PasteResult(
    configuration: cfg,
    unmatchedScenes: match.unmatched,
    matchedScenes: match.mapped,
    createsProgram: to.programId == null,
  );
}
