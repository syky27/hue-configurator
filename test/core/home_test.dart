import 'package:flutter_test/flutter_test.dart';
import 'package:hue_setup/core/home/home.dart';

import '../support/fixture.dart';

void main() {
  final h = Home(loadFixture());
  GroupRow room(String n) => h.rooms().firstWhere((r) => r.name == n);

  test('Living room has 10 lights', () {
    final living = room('Living room');
    expect(living.lightCount, 10);
    expect(h.lights().where((l) => l.roomId == living.id).length, 10);
  });

  test('rooms light counts sum to 40', () {
    expect(h.rooms().fold<int>(0, (s, r) => s + r.lightCount), 40);
  });

  test('zones count lights', () {
    expect(
      h.zones().firstWhere((z) => z.name == 'Living Kitchen').lightCount,
      26,
    );
  });

  test('light rows carry zones and model', () {
    final spot = h.lights().firstWhere((l) => l.name == 'Hue Essential spot 1');
    expect(spot.zoneIds.map(h.nameOf), contains('Living Kitchen'));
    expect(spot.model, 'Hue Essential spot');
  });

  test('switches include 12 wall modules and 2 dials', () {
    final s = h.switches();
    expect(s.where((x) => x.model == 'Hue wall switch module').length, 12);
    expect(s.where((x) => x.model == 'Hue tap dial switch').length, 2);
    expect(s.every((x) => x.programId != null), isTrue);
  });

  test('module 11 is dual rocker with buttons 1 and 2', () {
    final m = h.switches().firstWhere(
      (x) => x.name == 'Hue wall switch module 11',
    );
    expect(m.mode, 'switch_dual_rocker');
    expect(m.buttonIds.keys.toSet(), {1, 2});
  });

  test('dial has 4 buttons and a rotary', () {
    final d = h.switches().firstWhere((x) => x.name == 'Dial Living Room');
    expect(d.buttonIds.length, 4);
    expect(d.rotaryId, isNotNull);
  });

  test('program name mismatches are 4', () {
    final names = h
        .switches()
        .where((s) => s.programNameMismatch)
        .map((s) => s.name)
        .toSet();
    expect(names, {
      'Hallway Kids Switch',
      'Master Bedroom Middle Switch',
      'Master Bedroom Bed Switch',
      'Hallway Master Bedroom Switch',
    });
  });

  test('Hue white lamp 1 has connectivity issue', () {
    final d = h.devices().firstWhere((d) => d.name == 'Hue white lamp 1');
    expect(d.connection, 'connectivity_issue');
    expect(d.hasProblem, isTrue);
    expect(h.devices().where((d) => d.hasProblem).length, 1);
  });

  test('factory names count is 19', () {
    expect(h.devices().where((d) => d.factoryName).length, 19);
  });

  test('switches report battery', () {
    expect(h.devices().where((d) => d.battery != null).length, 14);
  });

  test('hallway motion area has 4 sensor lights and sensitivity 2 of 4', () {
    final a = h.motionAreas().single;
    expect(a.name, 'Hallway MotionAware area');
    expect(h.nameOf(a.roomId), 'Hallway');
    expect(a.sensorLightNames.length, 4);
    expect((a.sensitivity, a.sensitivityMax), (2, 4));
    expect(a.algorithmModes, ['mimic_pir', 'mimic_radar']);
    expect(a.programId, isNotNull);
  });

  test('apply update event renames device', () {
    final id = h.devices().firstWhere((d) => d.name == 'K1').id;
    final h2 = h.apply([
      {
        'id': id,
        'type': 'device',
        'metadata': {'name': 'Kitchen spot 1'},
        '_event': 'update',
      },
    ]);
    expect(h2.nameOf(id), 'Kitchen spot 1');
    expect(h.nameOf(id), 'K1');
  });

  test('apply delete event removes resource', () {
    final id = h.switches().first.programId!;
    expect(
      h
          .apply([
            {'id': id, 'type': 'behavior_instance', '_event': 'delete'},
          ])
          .byId(id),
      isNull,
    );
  });

  test('scenesIn lists scenes of a room by name', () {
    expect(
      h
          .scenesIn(room('Kids bedroom').id)
          .map((s) => s['metadata']['name'])
          .toSet(),
      {'Concentrate', 'Energize', 'Nightlight', 'Read', 'Relax'},
    );
  });

  test('motion area exposes its sensor devices and all candidate lights', () {
    final a = h.motionAreas().single;
    expect(a.sensorDeviceIds.length, 4);
    expect(h.motionCandidates().length, 40);
    expect(a.sensorDeviceIds.every(h.motionCandidates().containsKey), isTrue);
  });

  test(
    'scene users lists the switch and motion programs that recall a scene',
    () {
      final hall = h.rooms().firstWhere((r) => r.name == 'Hallway').id;
      final energize =
          h
                  .scenesIn(hall)
                  .firstWhere((x) => x['metadata']['name'] == 'Energize')['id']
              as String;
      expect(h.sceneUsers(energize), contains('Hallway Entrance Switch'));
      final wake =
          h
                  .scenesIn(hall)
                  .firstWhere(
                    (x) => x['metadata']['name'] == 'Motion 06 Wake',
                  )['id']
              as String;
      expect(h.sceneUsers(wake), ['Hallway MotionAware area']);
      final living = h.rooms().firstWhere((r) => r.name == 'Living room').id;
      expect(
        h.scenesIn(living).any((x) => h.sceneUsers(x['id'] as String).isEmpty),
        isTrue,
      );
    },
  );
}
