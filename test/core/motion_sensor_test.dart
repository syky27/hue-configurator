import 'package:flutter_test/flutter_test.dart';
import 'package:hue_setup/core/bridge/bridge.dart';
import 'package:hue_setup/core/home/home.dart';
import 'package:hue_setup/core/programs/motion_program.dart';
import 'package:hue_setup/core/programs/scene_match.dart';

import '../support/fixture.dart';
import '../support/motion_sensors.dart';

void main() {
  final h = Home(fixtureWithSensors());
  MotionSensor named(String n) =>
      h.motionSensors().firstWhere((x) => x.name == n);

  test('the owner has no classic sensors', () {
    expect(Home(loadFixture()).motionSensors(), isEmpty);
  });

  test('sensors are read from their services', () {
    expect(h.motionSensors().map((x) => x.name), [
      'Bathroom sensor',
      'Hallway sensor',
      'Outdoor sensor',
    ]);
    final hall = named('Hallway sensor');
    expect(hall.model, 'Hue motion sensor');
    expect(hall.battery, 78);
    expect(hall.temperature, 21.4);
    expect(hall.enabled, isTrue);
    expect(hall.sensitivity, 2);
    expect(hall.sensitivityMax, 2);
    expect(hall.motionId, 'test-hallway-sensor-motion');
    expect(hall.lastMotion, DateTime.utc(2026, 12, 4, 10));
    expect(hall.lux!.round(), 34);
    expect(hall.programId, 'test-hallway-sensor-program');
    expect(hall.roomId, findNamed(h.resources, 'room', 'Hallway')['id']);
    expect(hall.darkThreshold, 17783);
    expect(named('Outdoor sensor').programId, isNull);
    expect(
      named('Outdoor sensor').roomId,
      findNamed(h.resources, 'room', 'Balcony')['id'],
    );
  });

  test('lux and light level convert both ways', () {
    expect(luxOf(1), 1);
    expect(luxOf(10001), closeTo(10, 1e-9));
    expect(lightLevelOf(60), 17783);
    expect(luxOf(lightLevelOf(34)).round(), 34);
  });

  test('sensor slots are read from the top-level when', () {
    final s = slotsOf(
      h.byId(named('Hallway sensor').programId!)!['configuration'],
      h,
    );
    expect(s.map((x) => '${x.start} ${x.onMotion}'), [
      '07:00 Energize',
      '19:00 Relax',
      '23:00 Nightlight',
    ]);
    expect(s.first.noMotionAfter, const Duration(minutes: 5));
    expect(s.first.afterAction, 'All off');
  });

  test('slot edits keep the sensor shape', () {
    final cfg = h.byId(named('Hallway sensor').programId!)!['configuration'];
    final added = addSlot(cfg, hour: 12, minute: 0);
    expect((added['when']['timeslots'] as List).length, 4);
    expect(added.containsKey('motion'), isFalse);
    final removed = removeSlot(cfg, 0);
    expect((removed['when']['timeslots'] as List).length, 2);
    final after = setSlot(cfg, 1, after: const Duration(minutes: 10));
    expect(after['when']['timeslots'][1]['on_no_motion']['after'], {
      'minutes': 10,
    });
  });

  test('dark threshold body', () {
    final cfg = h.byId(named('Hallway sensor').programId!)!['configuration'];
    final c = setDarkThreshold(cfg, 12000);
    expect(c['settings']['daylight_sensitivity'], {
      'dark_threshold': 12000,
      'offset': 7000,
    });
    expect(cfg['settings']['daylight_sensitivity']['dark_threshold'], 17783);
  });

  test('copy to a sensor in another room matches scenes by name', () {
    final r = copySensorProgram(
      from: named('Hallway sensor'),
      to: named('Bathroom sensor'),
      h: h,
    );
    final cfg = r.configuration;
    final kitchen = findNamed(h.resources, 'room', 'Kitchen')['id'];
    expect(cfg['source'], {'rid': 'test-bathroom-sensor', 'rtype': 'device'});
    expect(cfg['where'][0]['group']['rid'], kitchen);
    expect(r.unmatchedScenes, isEmpty);
    for (final id in sceneIdsIn(cfg)) {
      expect(h.byId(id)!['group']['rid'], kitchen);
    }
    expect(r.createsProgram, isFalse);
    // the source program is untouched
    expect(
      jsonCopy(
        h.byId('test-hallway-sensor-program')!,
      )['configuration']['source']['rid'],
      'test-hallway-sensor',
    );
  });

  test('copy to a sensor without a program creates one in its room', () {
    final r = copySensorProgram(
      from: named('Hallway sensor'),
      to: named('Outdoor sensor'),
      h: h,
    );
    expect(r.createsProgram, isTrue);
    expect(
      r.configuration['where'][0]['group']['rid'],
      findNamed(h.resources, 'room', 'Balcony')['id'],
    );
  });

  test('copy from a sensor without a program is refused', () {
    final r = copySensorProgram(
      from: named('Outdoor sensor'),
      to: named('Hallway sensor'),
      h: h,
    );
    expect(r.incompatibleReason, contains('no motion program'));
  });
}
