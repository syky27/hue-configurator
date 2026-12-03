import 'package:flutter_test/flutter_test.dart';
import 'package:hue_setup/core/home/home.dart';
import 'package:hue_setup/core/programs/event_spec.dart';

import '../support/fixture.dart';

void main() {
  final h = Home(loadFixture());
  String room(String n) => h.rooms().firstWhere((r) => r.name == n).id;
  Map cfgOf(String sw) {
    final s = h.switches().firstWhere((x) => x.name == sw);
    return h.byId(s.programId!)!['configuration'];
  }

  test('reads time scenes with names', () {
    final s = h.switches().firstWhere(
      (x) => x.name == 'Hallway Entrance Switch',
    );
    final e =
        (cfgOf('Hallway Entrance Switch')['buttons']
            as Map)[s.buttonIds[1]]['on_short_release'];
    final spec = specFromValue(e, h)!;
    expect(spec.kind, EventKind.timeScenes);
    expect(spec.slots.map((x) => '${x.hour}:${x.sceneName}'), [
      '7:Energize',
      '10:Concentrate',
      '17:Read',
      '20:Relax',
      '23:Nightlight',
    ]);
    expect(spec.withOff, isTrue);
  });

  test('reads all off, one scene and scene cycle', () {
    final d = h.switches().firstWhere((x) => x.name == 'Dial Living Room');
    final b = cfgOf('Dial Living Room')['buttons'] as Map;
    expect(
      specFromValue(b[d.buttonIds[2]]['on_long_press'], h)!.kind,
      EventKind.allOff,
    );
    final one = specFromValue(b[d.buttonIds[2]]['on_short_release'], h)!;
    expect((one.kind, one.sceneName), (EventKind.oneScene, 'Dimmed'));
    expect(
      specFromValue(b[d.buttonIds[4]]['on_short_release'], h)!.cycle.length,
      5,
    );
  });

  test('unknown action gives null', () {
    expect(specFromValue({'future_thing': {}}, h), isNull);
  });

  test('build resolves scene names in the target room', () {
    final spec = EventSpec(EventKind.oneScene, sceneName: 'Relax');
    final r = buildValue(spec, room('Kids bedroom'), h);
    final id = h
        .scenesIn(room('Kids bedroom'))
        .firstWhere((s) => s['metadata']['name'] == 'Relax')['id'];
    expect(r.unmatched, isEmpty);
    expect(r.value, {
      'recall_single_extended': {
        'actions': [
          {
            'action': {
              'recall': {'rid': id, 'rtype': 'scene'},
            },
          },
        ],
        'with_off': {'enabled': false},
      },
    });
  });

  test('build reports scene names missing in the room', () {
    final spec = EventSpec(
      EventKind.timeScenes,
      slots: [const Slot(6, 0, 'Motion 06 Wake'), const Slot(8, 0, null)],
    );
    final r = buildValue(spec, room('Kids bedroom'), h);
    expect(r.unmatched, ['Motion 06 Wake']);
  });

  test('time scenes round trip', () {
    final s = h.switches().firstWhere(
      (x) => x.name == 'Hallway Entrance Switch',
    );
    final e =
        (cfgOf('Hallway Entrance Switch')['buttons']
            as Map)[s.buttonIds[1]]['on_short_release'];
    expect(buildValue(specFromValue(e, h)!, room('Hallway'), h).value, e);
  });

  test('all off and nothing', () {
    expect(buildValue(EventSpec(EventKind.allOff), room('Hallway'), h).value, {
      'action': 'all_off',
    });
    expect(
      buildValue(EventSpec(EventKind.nothing), room('Hallway'), h).value,
      isNull,
    );
  });
}
