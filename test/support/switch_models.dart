import 'fixture.dart';

/// Appends a made-up switch to `rs` (the owner has no dimmers or smart
/// buttons): a device in `room`, its buttons (control_id 1..`buttons`), and,
/// with `program`, a Hue Accessories program whose entries are keyed by
/// control_id and aimed at `room`. Returns the device id.
String addSwitch(
  List<Map<String, dynamic>> rs, {
  required String name,
  required String product,
  required String modelId,
  required int buttons,
  required String room,
  Map<int, Map<String, dynamic>>? program,
}) {
  final slug = name.toLowerCase().replaceAll(' ', '-');
  final dev = 'test-$slug';
  String btn(int c) => '$dev-button-$c';
  final roomRes = findNamed(rs, 'room', room);
  (roomRes['children'] as List).add({'rid': dev, 'rtype': 'device'});
  rs.add({
    'id': dev,
    'type': 'device',
    'product_data': {'model_id': modelId, 'product_name': product},
    'metadata': {'name': name, 'archetype': 'unknown_archetype'},
    'services': [
      for (var c = 1; c <= buttons; c++) {'rid': btn(c), 'rtype': 'button'},
    ],
  });
  for (var c = 1; c <= buttons; c++) {
    rs.add({
      'id': btn(c),
      'type': 'button',
      'owner': {'rid': dev, 'rtype': 'device'},
      'metadata': {'control_id': c},
    });
  }
  if (program != null) {
    final script = findNamed(rs, 'behavior_script', 'Hue Accessories');
    rs.add({
      'id': '$dev-program',
      'type': 'behavior_instance',
      'script_id': script['id'],
      'enabled': true,
      'metadata': {'name': name},
      'configuration': {
        'device': {'rid': dev, 'rtype': 'device'},
        'model_id': modelId,
        'buttons': {
          for (final e in program.entries)
            btn(e.key): {
              ...e.value,
              'where': [
                {
                  'group': {'rid': roomRes['id'], 'rtype': 'room'},
                },
              ],
            },
        },
      },
    });
  }
  return dev;
}

/// Scene id of `name` in `room`.
String sceneIn(List<Map<String, dynamic>> rs, String room, String name) {
  final roomId = findNamed(rs, 'room', room)['id'];
  return rs.firstWhere(
        (r) =>
            r['type'] == 'scene' &&
            r['group']['rid'] == roomId &&
            r['metadata']['name'] == name,
      )['id']
      as String;
}

Map<String, dynamic> recall(String sceneId) => {
  'action': {
    'recall': {'rid': sceneId, 'rtype': 'scene'},
  },
};

/// The owner's fixture plus four dimmers and two smart buttons.
/// Kitchen dimmer cycles Read → Dimmed. Kids bedroom has Read only,
/// Living room has Dimmed only, Balcony has Read only.
List<Map<String, dynamic>> withNewModels() {
  final rs = loadFixture();
  Map<int, Map<String, dynamic>> dimmer(Map<String, dynamic> first) => {
    1: {'on_short_release': first},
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
  };
  Map<String, dynamic> cycle(List<String> ids) => {
    'scene_cycle_extended': {
      'slots': [
        for (final id in ids) [recall(id)],
      ],
      'with_off': {'enabled': false},
    },
  };
  Map<String, dynamic> lastOn = {
    'time_based_extended': {
      'slots': [
        {
          'actions': [
            {'action': 'last_on'},
          ],
          'start_time': {'hour': 0, 'minute': 0},
        },
      ],
      'with_off': {'enabled': false},
    },
  };
  addSwitch(
    rs,
    name: 'Kitchen dimmer',
    product: 'Hue dimmer switch',
    modelId: 'RWL022',
    buttons: 4,
    room: 'Kitchen',
    program: dimmer(
      cycle([sceneIn(rs, 'Kitchen', 'Read'), sceneIn(rs, 'Kitchen', 'Dimmed')]),
    ),
  );
  for (final (n, room) in [
    ('Kids dimmer', 'Kids bedroom'),
    ('Living dimmer', 'Living room'),
    ('Balcony dimmer', 'Balcony'),
  ]) {
    addSwitch(
      rs,
      name: n,
      product: 'Hue dimmer switch',
      modelId: 'RWL021',
      buttons: 4,
      room: room,
      program: dimmer(lastOn),
    );
  }
  addSwitch(
    rs,
    name: 'Bedside button',
    product: 'Hue smart button',
    modelId: 'ROM001',
    buttons: 1,
    room: 'PH Bedroom',
    program: {
      1: {
        'on_short_release': {
          'time_based_extended': {
            'slots': [
              {
                'actions': [recall(sceneIn(rs, 'PH Bedroom', 'Energize'))],
                'start_time': {'hour': 7, 'minute': 0},
              },
              {
                'actions': [recall(sceneIn(rs, 'PH Bedroom', 'Relax'))],
                'start_time': {'hour': 19, 'minute': 0},
              },
              {
                'actions': [recall(sceneIn(rs, 'PH Bedroom', 'Nightlight'))],
                'start_time': {'hour': 23, 'minute': 0},
              },
            ],
            'with_off': {'enabled': true},
          },
        },
        'on_repeat': {'action': 'dim_up'},
      },
    },
  );
  addSwitch(
    rs,
    name: 'Hallway button',
    product: 'Hue smart button',
    modelId: 'RDM003',
    buttons: 1,
    room: 'Hallway',
  );
  return rs;
}

/// `rs` with the wall switch module `name` set to `mode` (e.g.
/// `switch_single_pushbutton`).
List<Map<String, dynamic>> withSwitchMode(
  List<Map<String, dynamic>> rs,
  String name,
  String mode,
) {
  final d = findNamed(rs, 'device', name);
  rs.firstWhere(
    (x) =>
        x['type'] == 'switch_input_configuration' &&
        x['owner']['rid'] == d['id'],
  )['switch_mode']['mode'] = mode;
  return rs;
}
