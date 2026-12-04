import 'fixture.dart';

/// The fixture plus synthetic schedules (the real home has none), built in
/// memory; home.json is not changed.
List<Map<String, dynamic>> fixtureWithSchedules() {
  final rs = loadFixture();
  String script(String n) => findNamed(rs, 'behavior_script', n)['id'];
  String room(String n) => findNamed(rs, 'room', n)['id'];
  Map<String, dynamic> where(String n) => {
    'group': {'rid': room(n), 'rtype': 'room'},
  };
  return rs..addAll([
    {
      'id': 'sched-wake',
      'type': 'behavior_instance',
      'script_id': script('Basic wake up routine'),
      'enabled': true,
      'metadata': {'name': 'Wake up'},
      // shape of a real bridge dump
      'configuration': {
        'when': {
          'time_point': {
            'type': 'time',
            'time': {'hour': 6, 'minute': 45},
          },
          'recurrence_days': [
            'monday',
            'tuesday',
            'wednesday',
            'thursday',
            'friday',
          ],
        },
        'where': [where('PH Bedroom')],
        'style': 'sunrise',
        'fade_in_duration': {'seconds': 1800},
        'turn_lights_off_after': {'seconds': 3600},
        'end_brightness': 100.0,
      },
    },
    {
      'id': 'sched-sleep',
      'type': 'behavior_instance',
      'script_id': script('Go to sleep routines'),
      'enabled': true,
      'metadata': {'name': 'Go to sleep'},
      'configuration': {
        'end_state': 'turn_off',
        'fade_out_duration': {'seconds': 1200},
        'when': {
          'recurrence_days': [
            'sunday',
            'monday',
            'tuesday',
            'wednesday',
            'thursday',
            'friday',
            'saturday',
          ],
          'time_point': {
            'time': {'hour': 21, 'minute': 0},
            'type': 'time',
          },
        },
        'where': [where('Kids bedroom')],
      },
    },
    {
      'id': 'sched-timer',
      'type': 'behavior_instance',
      'script_id': script('Timers'),
      'enabled': false,
      'metadata': {'name': 'Balcony timer'},
      'configuration': {
        'duration': {'minutes': 120},
        'where': [where('Balcony')],
        'what': [where('Balcony')],
      },
    },
    {
      'id': 'sched-home',
      'type': 'behavior_instance',
      'script_id': script('Coming home'),
      'enabled': true,
      'metadata': {'name': 'Coming home'},
      'configuration': {
        'what': [where('Hallway')],
        'when_constrained': {'type': 'nighttime'},
        'where': [where('Hallway')],
      },
    },
  ]);
}
