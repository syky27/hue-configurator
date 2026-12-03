import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:hue_setup/core/bridge/bridge.dart';
import 'package:hue_setup/core/home/home.dart';
import 'package:hue_setup/core/programs/motion_program.dart';

import '../support/fixture.dart';

void main() {
  final h = Home(loadFixture());
  final hall = h.motionAreas().single;
  Map<String, dynamic> cfg() => h.byId(hall.programId!)!['configuration'];

  test('hallway has 7 slots', () {
    final s = slotsFor(hall, h);
    expect(s.map((x) => x.start), [
      '06:00',
      '07:00',
      '09:00',
      '17:00',
      '20:00',
      '22:00',
      '23:30',
    ]);
    expect(s.first.onMotion, 'Motion 06 Wake');
  });

  test('23:30 slot does nothing', () {
    final last = slotsFor(hall, h).last;
    expect(last.onMotion, 'Do nothing');
    expect(last.sceneId, isNull);
  });

  test('no-motion timeout is 3 minutes then all off', () {
    final s = slotsFor(hall, h)[3];
    expect(s.noMotionAfter, const Duration(minutes: 3));
    expect(s.afterAction, 'All off');
  });

  test('setSlot changes scene of 17:00 slot only', () {
    final relax =
        h
                .scenesIn(hall.roomId)
                .firstWhere((s) => s['metadata']['name'] == 'Relax')['id']
            as String;
    final c = setSlot(cfg(), 3, sceneId: relax);
    final slots = (c['motion']['when']['timeslots'] as List);
    expect(jsonEncode(slots[3]), contains(relax));
    expect(
      jsonEncode(slots[2]),
      jsonEncode(cfg()['motion']['when']['timeslots'][2]),
    );
  });

  test('setSlot can switch to do nothing and change timeout', () {
    final c = setSlot(
      cfg(),
      0,
      doNothing: true,
      after: const Duration(minutes: 5),
    );
    final s = c['motion']['when']['timeslots'][0];
    expect(s['on_motion']['recall_single'].first['action'], 'do_nothing');
    expect(s['on_no_motion']['after'], {'minutes': 5});
  });

  test('addSlot inserts in time order and removeSlot removes', () {
    final added = addSlot(cfg(), hour: 12, minute: 0);
    final starts = slotsFor(
      hall,
      h,
      configuration: added,
    ).map((x) => x.start).toList();
    expect(starts.indexOf('12:00'), 3);
    expect(slotsFor(hall, h, configuration: removeSlot(added, 3)).length, 7);
  });

  test('copy to an area in Kids bedroom reports 6 unmatched Motion scenes', () {
    final rs = loadFixture();
    final kids = findNamed(rs, 'room', 'Kids bedroom');
    final area = jsonCopy(
      rs.firstWhere((r) => r['type'] == 'motion_area_configuration'),
    );
    final conv = jsonCopy(
      rs.firstWhere((r) => r['type'] == 'convenience_area_motion'),
    );
    area['id'] = 'kids-area';
    area['name'] = 'Kids area';
    area['group'] = {'rid': kids['id'], 'rtype': 'room'};
    conv['id'] = 'kids-conv';
    area['services'] = [
      {'rid': 'kids-conv', 'rtype': 'convenience_area_motion'},
    ];
    rs
      ..add(area)
      ..add(conv);
    final h2 = Home(rs);
    final to = h2.motionAreas().firstWhere((a) => a.id == 'kids-area');
    final r = copyMotionProgram(
      from: h2.motionAreas().firstWhere((a) => a.id != 'kids-area'),
      to: to,
      h: h2,
    );
    expect(r.unmatchedScenes.length, 6);
    expect(r.createsProgram, isTrue);
    expect(r.configuration['source']['rid'], 'kids-area');
    expect(r.configuration['motion']['motion_service']['rid'], 'kids-conv');
    expect(
      jsonEncode(r.configuration['motion']['where']),
      contains(kids['id']),
    );
  });

  test('convenienceBody sets sensitivity and style', () {
    expect(convenienceBody(sensitivity: 3), {
      'sensitivity': {'sensitivity': 3},
    });
    expect(convenienceBody(algorithmMode: 'mimic_radar'), {
      'algorithm_mode': 'mimic_radar',
    });
  });
}
