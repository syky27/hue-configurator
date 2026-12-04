import 'package:hue_setup/core/programs/motion_program.dart';

import 'fixture.dart';

/// Appends a made-up classic motion sensor to `rs` (the owner has none): a
/// device in `room` with `motion`, `light_level`, `temperature` and
/// `device_power` services, and, with `slots`, a "Motion Sensor" program in
/// `room` whose time slots recall the named scenes. Shaped like the public
/// bridge dumps quoted in motion_program.dart. Returns the device id.
String addMotionSensor(
  List<Map<String, dynamic>> rs, {
  required String name,
  required String room,
  String product = 'Hue motion sensor',
  String modelId = 'SML001',
  int battery = 78,
  double temperature = 21.4,
  int lightLevel = 15315, // 34 lux
  bool enabled = true,
  int sensitivity = 2,
  int sensitivityMax = 2,
  String changed = '2026-12-04T10:00:00.000Z',
  int darkThreshold = 17783, // 60 lux
  Map<String, String>? slots, // HH:MM → scene name
}) {
  final dev = 'test-${name.toLowerCase().replaceAll(' ', '-')}';
  String svc(String t) => '$dev-$t';
  final owner = {'rid': dev, 'rtype': 'device'};
  final roomRes = findNamed(rs, 'room', room);
  (roomRes['children'] as List).add({'rid': dev, 'rtype': 'device'});
  rs.addAll([
    {
      'id': dev,
      'type': 'device',
      'product_data': {
        'model_id': modelId,
        'product_name': product,
        'software_version': '1.1.27575',
      },
      'metadata': {'name': name, 'archetype': 'unknown_archetype'},
      'services': [
        for (final t in [
          'motion',
          'light_level',
          'temperature',
          'device_power',
          'device_software_update',
        ])
          {'rid': svc(t), 'rtype': t},
      ],
    },
    {
      'id': svc('motion'),
      'type': 'motion',
      'owner': owner,
      'enabled': enabled,
      'motion': {
        'motion': false,
        'motion_valid': true,
        'motion_report': {'changed': changed, 'motion': false},
      },
      'sensitivity': {
        'status': 'set',
        'sensitivity': sensitivity,
        'sensitivity_max': sensitivityMax,
      },
    },
    {
      'id': svc('light_level'),
      'type': 'light_level',
      'owner': owner,
      'enabled': true,
      'light': {
        'light_level': lightLevel,
        'light_level_valid': true,
        'light_level_report': {'changed': changed, 'light_level': lightLevel},
      },
    },
    {
      'id': svc('temperature'),
      'type': 'temperature',
      'owner': owner,
      'enabled': true,
      'temperature': {
        'temperature': temperature,
        'temperature_valid': true,
        'temperature_report': {'changed': changed, 'temperature': temperature},
      },
    },
    {
      'id': svc('device_power'),
      'type': 'device_power',
      'owner': owner,
      'power_state': {'battery_level': battery, 'battery_state': 'normal'},
    },
    {
      'id': svc('device_software_update'),
      'type': 'device_software_update',
      'owner': owner,
      'state': 'no_update',
      'problems': [],
    },
  ]);
  if (slots != null) {
    rs.add({
      'id': '$dev-program',
      'type': 'behavior_instance',
      'script_id': motionSensorScriptId,
      'enabled': true,
      'metadata': {'name': name},
      'configuration': {
        'source': owner,
        'where': [
          {
            'group': {'rid': roomRes['id'], 'rtype': 'room'},
          },
        ],
        'settings': {
          'daylight_sensitivity': {
            'dark_threshold': darkThreshold,
            'offset': 7000,
          },
        },
        'when': {
          'timeslots': [
            for (final e in slots.entries)
              {
                'start_time': {
                  'time': {
                    'hour': int.parse(e.key.substring(0, 2)),
                    'minute': int.parse(e.key.substring(3)),
                  },
                  'type': 'time',
                },
                'on_motion': {
                  'recall_single': [
                    {
                      'action': {
                        'recall': {
                          'rid': rs.firstWhere(
                            (s) =>
                                s['type'] == 'scene' &&
                                s['group']['rid'] == roomRes['id'] &&
                                s['metadata']['name'] == e.value,
                          )['id'],
                          'rtype': 'scene',
                        },
                      },
                    },
                  ],
                },
                'on_no_motion': {
                  'after': {'minutes': 5},
                  'recall_single': [
                    {'action': 'all_off'},
                  ],
                },
              },
          ],
        },
      },
    });
  }
  return dev;
}

/// The fixture plus three sensors like the design board: Hallway (with a
/// program), Bathroom (low battery, in Kitchen since the fixture has no
/// bathroom) and Outdoor (Balcony, no program).
List<Map<String, dynamic>> fixtureWithSensors() {
  final rs = loadFixture();
  addMotionSensor(
    rs,
    name: 'Hallway sensor',
    room: 'Hallway',
    slots: {'07:00': 'Energize', '19:00': 'Relax', '23:00': 'Nightlight'},
  );
  addMotionSensor(
    rs,
    name: 'Bathroom sensor',
    room: 'Kitchen',
    battery: 12,
    temperature: 23.0,
    slots: {'07:00': 'Energize', '23:00': 'Nightlight'},
  );
  addMotionSensor(
    rs,
    name: 'Outdoor sensor',
    room: 'Balcony',
    product: 'Hue outdoor sensor',
    modelId: 'SML002',
    battery: 64,
    temperature: 4.5,
  );
  return rs;
}
