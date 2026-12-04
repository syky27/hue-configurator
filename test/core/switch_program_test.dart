import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:hue_setup/core/home/home.dart';
import 'package:hue_setup/core/programs/switch_program.dart';

import '../support/fixture.dart';

void main() {
  final h = Home(loadFixture());
  SwitchRow sw(String n) => h.switches().firstWhere((s) => s.name == n);
  String roomId(String n) => h.rooms().firstWhere((r) => r.name == n).id;

  test('dial button 1 summary is Time scenes · Living Kitchen', () {
    final c = columnsFor(sw('Dial Living Room'), h);
    expect(c.map((x) => x.label), [
      'Button 1',
      'Button 2',
      'Button 3',
      'Button 4',
      'Dial',
    ]);
    expect(c[0].press, 'Time scenes · Living Kitchen');
    expect(c[0].hold, 'Time scenes · Living Kitchen');
    expect(c[1].press, 'Dimmed · Kitchen');
    expect(c[1].hold, 'All off');
  });

  test('dial button 4 targets Whole home', () {
    expect(
      columnsFor(sw('Dial Living Room'), h)[3].press,
      'Scene cycle · Whole home',
    );
  });

  test('dial rotary summary', () {
    final d = columnsFor(sw('Dial Living Room'), h)[4];
    expect(d.press, 'Dim · Living Kitchen');
    expect(d.hold, 'At minimum: all off');
  });

  test('wall module columns follow its buttons', () {
    final c = columnsFor(sw('Hue wall switch module 11'), h);
    expect(c.map((x) => x.press), [
      'Time scenes · Balcony',
      'Time scenes · Balcony',
    ]);
  });

  test(
    'paste Hallway Entrance onto module 10 retargeted to Kids bedroom matches 5 of 5',
    () {
      final r = pasteProgram(
        source: sw('Hallway Entrance Switch'),
        target: sw('Hue wall switch module 10'),
        h: h,
        retargetGroupId: roomId('Kids bedroom'),
      );
      expect(r.incompatibleReason, isNull);
      expect(r.unmatchedScenes, isEmpty);
      expect(r.matchedScenes.length, 5);
      final json = jsonEncode(r.configuration);
      for (final s in h.scenesIn(roomId('Kids bedroom'))) {
        expect(json, contains(s['id']));
      }
      expect(json, isNot(contains(roomId('Hallway'))));
    },
  );

  test('paste remaps button ids and device', () {
    final target = sw('Hue wall switch module 10');
    final r = pasteProgram(
      source: sw('Hallway Entrance Switch'),
      target: target,
      h: h,
    );
    expect(r.configuration['device']['rid'], target.deviceId);
    expect((r.configuration['buttons'] as Map).keys, [target.buttonIds[1]]);
    expect(r.createsProgram, isFalse);
  });

  test('paste onto dual rocker is incompatible', () {
    final r = pasteProgram(
      source: sw('Hallway Entrance Switch'),
      target: sw('Hue wall switch module 11'),
      h: h,
    );
    expect(r.incompatibleReason, contains('dual rocker'));
  });

  test('paste onto a different model is incompatible', () {
    final r = pasteProgram(
      source: sw('Dial Living Room'),
      target: sw('Hue wall switch module 10'),
      h: h,
    );
    expect(r.incompatibleReason, isNotNull);
  });

  test('paste onto switch without program creates new instance', () {
    final rs = loadFixture();
    final target = findNamed(rs, 'device', 'Hue wall switch module 12');
    rs.removeWhere(
      (r) =>
          r['type'] == 'behavior_instance' &&
          r['configuration']['device']?['rid'] == target['id'],
    );
    final h2 = Home(rs);
    final r = pasteProgram(
      source: h2.switches().firstWhere(
        (s) => s.name == 'Hallway Entrance Switch',
      ),
      target: h2.switches().firstWhere(
        (s) => s.name == 'Hue wall switch module 12',
      ),
      h: h2,
    );
    expect(r.createsProgram, isTrue);
    expect(r.configuration['model_id'], isNotNull);
  });

  test('unknown action is preserved on copy', () {
    final rs = loadFixture();
    final src = findNamed(rs, 'device', 'Hallway Entrance Switch');
    final prog = rs.firstWhere(
      (r) =>
          r['type'] == 'behavior_instance' &&
          r['configuration']['device']?['rid'] == src['id'],
    );
    (prog['configuration']['buttons'] as Map).values.first['on_long_press'] = {
      'future_thing': {'x': 1},
    };
    final h2 = Home(rs);
    final r = pasteProgram(
      source: h2.switches().firstWhere(
        (s) => s.name == 'Hallway Entrance Switch',
      ),
      target: h2.switches().firstWhere(
        (s) => s.name == 'Hue wall switch module 10',
      ),
      h: h2,
    );
    expect((r.configuration['buttons'] as Map).values.first['on_long_press'], {
      'future_thing': {'x': 1},
    });
    final col = columnsFor(
      h2.switches().firstWhere((s) => s.name == 'Hallway Entrance Switch'),
      h2,
    ).first;
    expect(col.hold, 'Set in the Hue app');
    expect(col.editable, isFalse);
  });

  test('unmatched scenes are reported and overrides resolve them', () {
    // Hallway has Motion scenes; pasting the hallway motion-free program into the balcony
    final rs = loadFixture();
    final h2 = Home(rs);
    final r = pasteProgram(
      source: sw('Hallway Entrance Switch'),
      target: sw('Hue wall switch module 10'),
      h: h2,
      retargetGroupId: roomId('Balcony'),
    );
    final balconyNames = h2
        .scenesIn(roomId('Balcony'))
        .map((s) => s['metadata']['name'])
        .toSet();
    final expected = [
      'Energize',
      'Concentrate',
      'Read',
      'Relax',
      'Nightlight',
    ].where((n) => !balconyNames.contains(n));
    expect(r.unmatchedScenes.map(h2.nameOf).toSet(), expected.toSet());
    if (r.unmatchedScenes.isNotEmpty) {
      final any = h2.scenesIn(roomId('Balcony')).first['id'] as String;
      final fixed = pasteProgram(
        source: sw('Hallway Entrance Switch'),
        target: sw('Hue wall switch module 10'),
        h: h2,
        retargetGroupId: roomId('Balcony'),
        sceneOverrides: {for (final u in r.unmatchedScenes) u: any},
      );
      expect(fixed.unmatchedScenes, isEmpty);
    }
  });

  test('setEvent replaces only that event', () {
    final s = sw('Dial Living Room');
    final prog = h.byId(s.programId!)!;
    final b2 = s.buttonIds[2]!;
    final c = setEvent(prog['configuration'], b2, 'on_long_press', {
      'action': 'do_nothing',
    });
    expect(c['buttons'][b2]['on_long_press'], {'action': 'do_nothing'});
    expect(
      c['buttons'][b2]['on_short_release'],
      prog['configuration']['buttons'][b2]['on_short_release'],
    );
    expect(prog['configuration']['buttons'][b2]['on_long_press'], {
      'action': 'all_off',
    });
  });

  test('accessories script id is found', () {
    expect(
      h.byId(accessoriesScriptId(h)!)!['metadata']['name'],
      'Hue Accessories',
    );
  });

  test('an action the editor cannot read is shown but not editable', () {
    final rs = loadFixture();
    final src = findNamed(rs, 'device', 'Hallway Entrance Switch');
    final prog = rs.firstWhere(
      (r) =>
          r['type'] == 'behavior_instance' &&
          r['configuration']['device']?['rid'] == src['id'],
    );
    final scene = Home(rs)
        .scenesIn(Home(rs).rooms().firstWhere((r) => r.name == 'Hallway').id)
        .first;
    (prog['configuration']['buttons'] as Map).values.first['on_short_release'] =
        {
          'recall_single': [
            {
              'action': {
                'recall': {'rid': scene['id'], 'rtype': 'scene'},
              },
            },
          ],
        };
    final h2 = Home(rs);
    final col = columnsFor(
      h2.switches().firstWhere((s) => s.name == 'Hallway Entrance Switch'),
      h2,
    ).first;
    expect(col.press, contains(scene['metadata']['name']));
    expect(col.editable, isFalse);
  });

  test('paste between switch models the app cannot edit is refused', () {
    final rs = loadFixture();
    for (final d in rs.where(
      (r) =>
          r['type'] == 'device' &&
          (r['metadata']['name'] as String).startsWith(
            'Hue wall switch module',
          ),
    )) {
      d['product_data']['product_name'] = 'Hue tap switch';
    }
    final h2 = Home(rs);
    final r = pasteProgram(
      source: h2.switches().firstWhere(
        (s) => s.name == 'Hue wall switch module 10',
      ),
      target: h2.switches().firstWhere(
        (s) => s.name == 'Hue wall switch module 12',
      ),
      h: h2,
    );
    expect(r.incompatibleReason, contains('edit in the Hue app'));
  });

  test('paste uses the target device model id', () {
    final rs = loadFixture();
    findNamed(
      rs,
      'device',
      'Hue wall switch module 10',
    )['product_data']['model_id'] = 'RDM001';
    final h2 = Home(rs);
    final r = pasteProgram(
      source: h2.switches().firstWhere(
        (s) => s.name == 'Hallway Entrance Switch',
      ),
      target: h2.switches().firstWhere(
        (s) => s.name == 'Hue wall switch module 10',
      ),
      h: h2,
    );
    expect(r.configuration['model_id'], 'RDM001');
  });

  test(
    'setting the dial of a switch without a program writes it under rotaries',
    () {
      final d = sw('Dial Living Room');
      final c = setEvent(emptyConfiguration(d, h), d.rotaryId!, 'on_dim_on', {
        'recall_single': [],
      }, rotary: true);
      expect((c['rotaries'] as Map).keys, [d.rotaryId]);
      expect(c['buttons'] as Map, isEmpty);
    },
  );

  test('no internal marker reaches the configuration', () {
    final rs = loadFixture();
    final src = findNamed(rs, 'device', 'Hallway Entrance Switch');
    final prog = rs.firstWhere(
      (r) =>
          r['type'] == 'behavior_instance' &&
          r['configuration']['device']?['rid'] == src['id'],
    );
    (prog['configuration']['buttons'] as Map).values.first['on_short_release'] =
        {'action': 'all_off'};
    final h2 = Home(rs);
    final r = pasteProgram(
      source: h2.switches().firstWhere(
        (s) => s.name == 'Hallway Entrance Switch',
      ),
      target: h2.switches().firstWhere(
        (s) => s.name == 'Hue wall switch module 10',
      ),
      h: h2,
      retargetGroupId: roomId('Kids bedroom'),
    );
    expect(jsonEncode(r.configuration), isNot(contains('_retarget')));
  });

  test('moving a button to another room rematches the other event scenes', () {
    final d = sw('Dial Living Room');
    final b1 = d.buttonIds[1]!;
    final cfg = h.byId(d.programId!)!['configuration'] as Map;
    // press moves from Living Kitchen to Kids bedroom; hold keeps time scenes that must follow
    final moved = rematchOtherEvents(
      cfg,
      b1,
      'on_short_release',
      roomId('Kids bedroom'),
      h,
    );
    expect(moved.unmatched, isEmpty);
    final hold = jsonEncode(
      moved.configuration['buttons'][b1]['on_long_press'],
    );
    for (final s in h.scenesIn(roomId('Kids bedroom'))) {
      if (hold.contains(s['id'])) return;
    }
    fail('hold scenes were not moved to Kids bedroom');
  });

  test('pasting one button leaves the other buttons and the dial alone', () {
    final src = sw('Dial Living Room'), dst = sw('Dial Switch Kitchen');
    Map<String, dynamic> cfg(SwitchRow x) =>
        h.byId(x.programId!)!['configuration'] as Map<String, dynamic>;
    final full = pasteProgram(
      source: src,
      target: dst,
      h: h,
      retargetGroupId: dst.roomId,
    );
    final one = pasteProgram(
      source: src,
      target: dst,
      h: h,
      retargetGroupId: dst.roomId,
      onlyResource: src.buttonIds[1],
    );
    expect(one.incompatibleReason, isNull);
    final b1 = dst.buttonIds[1]!;
    final buttons = one.configuration['buttons'] as Map;
    expect(buttons[b1], full.configuration['buttons'][b1]);
    for (final c in [2, 3, 4]) {
      final id = dst.buttonIds[c]!;
      expect(buttons[id], cfg(dst)['buttons'][id], reason: 'button $c');
    }
    expect(one.configuration['rotaries'], cfg(dst)['rotaries']);
    expect(one.configuration['device']['rid'], dst.deviceId);
  });

  test("pasting one button only maps that button's scenes", () {
    final src = sw('Dial Living Room'), dst = sw('Dial Switch Kitchen');
    final one = pasteProgram(
      source: src,
      target: dst,
      h: h,
      retargetGroupId: dst.roomId,
      onlyResource: src.buttonIds[1],
    );
    final b1 = jsonEncode(
      (h.byId(src.programId!)!['configuration']
          as Map)['buttons'][src.buttonIds[1]],
    );
    for (final id in [...one.matchedScenes.keys, ...one.unmatchedScenes]) {
      expect(b1, contains(id));
    }
  });
}
