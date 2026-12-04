import 'package:flutter_test/flutter_test.dart';
import 'package:hue_setup/core/changes/change_set.dart';
import 'package:hue_setup/core/home/home.dart';
import 'package:hue_setup/core/programs/try_switch.dart';

import '../support/fixture.dart';
import '../support/switch_models.dart';

void main() {
  SwitchRow sw(Home h, String n) => h.switches().firstWhere((s) => s.name == n);
  Map<String, dynamic> entry(Home h, SwitchRow r, String id) =>
      ((h.byId(r.programId!)!['configuration']['buttons'] ?? const {})[id] ??
              h.byId(r.programId!)!['configuration']['rotaries'][id])
          as Map<String, dynamic>;
  String groupOf(Map e) => e['where'][0]['group']['rid'] as String;
  String groupedLight(Home h, String group) =>
      (h.byId(group)!['services'] as List).firstWhere(
            (s) => s['rtype'] == 'grouped_light',
          )['rid']
          as String;

  /// The fixture with the grouped light of `group` switched on or off.
  Home withLights(String switchName, int control, {required bool on}) {
    final rs = loadFixture();
    final h = Home(rs);
    final r = sw(h, switchName);
    final gl = groupedLight(h, groupOf(entry(h, r, r.buttonIds[control]!)));
    rs.firstWhere((x) => x['id'] == gl)['on'] = {'on': on};
    return Home(rs);
  }

  String? recalled(TryResult t) =>
      t.ops.where((o) => o.type == 'scene').map((o) => o.id).singleOrNull;
  DateTime at(int h, int m) => DateTime(2026, 12, 4, h, m);

  final h = Home(loadFixture());
  final dial = sw(h, 'Dial Living Room');
  List slots(SwitchRow r, int c, Home h) =>
      entry(
            h,
            r,
            r.buttonIds[c]!,
          )['on_short_release']['time_based_extended']['slots']
          as List;
  String sceneOfSlot(Map s) => s['actions'][0]['action']['recall']['rid'];

  group('scenes by time of day', () {
    test('picks the slot that has started', () {
      final s = slots(dial, 1, h);
      final b1 = dial.buttonIds[1]!;
      expect(
        recalled(tryGesture(dial, b1, Gesture.press, h, at: at(7, 0))),
        sceneOfSlot(s[0]),
      );
      expect(
        recalled(tryGesture(dial, b1, Gesture.press, h, at: at(22, 30))),
        sceneOfSlot(s[3]),
      );
    });

    test('before the first slot it is still the last one of the day', () {
      final s = slots(dial, 1, h);
      final t = tryGesture(
        dial,
        dial.buttonIds[1]!,
        Gesture.press,
        h,
        at: at(6, 59),
      );
      expect(recalled(t), sceneOfSlot(s.last));
      expect(
        t.text,
        startsWith('Recalls ${h.nameOf(sceneOfSlot(s.last))} in '),
      );
      expect(t.canTry, isTrue);
    });

    test('with off: lights on turn off, lights off recall', () {
      const name = 'Hallway Entrance Switch';
      final on = withLights(name, 1, on: true);
      final r = sw(on, name);
      final t = tryGesture(
        r,
        r.buttonIds[1]!,
        Gesture.press,
        on,
        at: at(12, 0),
      );
      expect(t.ops.single.type, 'grouped_light');
      expect(t.ops.single.body, {
        'on': {'on': false},
      });
      expect(t.text, startsWith('Turns '));
      final off = withLights(name, 1, on: false);
      final t2 = tryGesture(
        sw(off, name),
        r.buttonIds[1]!,
        Gesture.press,
        off,
        at: at(12, 0),
      );
      expect(t2.ops.single.type, 'scene');
      expect(t2.ops.single.body, {
        'recall': {'action': 'active'},
      });
    });
  });

  test('a cycle walks its scenes and starts over', () {
    final b4 = dial.buttonIds[4]!;
    final cyc =
        entry(h, dial, b4)['on_short_release']['scene_cycle_extended']['slots']
            as List;
    final ids = [
      for (var i = 0; i < 6; i++)
        recalled(
          tryGesture(dial, b4, Gesture.press, h, at: at(12, 0), cycleStep: i),
        ),
    ];
    expect(ids, [
      for (final i in [0, 1, 2, 3, 4, 0]) cyc[i][0]['action']['recall']['rid'],
    ]);
  });

  test('hold runs the long-press action once', () {
    final b2 = dial.buttonIds[2]!;
    final t = tryGesture(dial, b2, Gesture.holdStart, h, at: at(12, 0));
    expect(t.canTry, isTrue);
    expect(t.ops, isNotEmpty);
    expect(
      tryGesture(dial, b2, Gesture.holdRepeat, h, at: at(12, 0)).ops,
      isEmpty,
      reason: 'a long press does not repeat',
    );
  });

  test('a dimming hold repeats', () {
    const name = 'Hue wall switch module 10';
    final rs = withSwitchMode(loadFixture(), name, 'switch_single_pushbutton');
    final r = sw(Home(rs), name);
    (rs.firstWhere(
          (x) => x['id'] == r.programId,
        )['configuration']['buttons'][r.buttonIds[1]]
        as Map)['on_repeat'] = {
      'action': 'dim_up',
    };
    final h2 = Home(rs);
    for (final g in [Gesture.holdStart, Gesture.holdRepeat]) {
      final t = tryGesture(r, r.buttonIds[1]!, g, h2, at: at(12, 0));
      expect(t.ops.single.type, 'grouped_light');
      expect(t.ops.single.body['dimming_delta']['action'], 'up');
      expect(t.text, startsWith('Brightens '));
    }
  });

  group('dial', () {
    final rot = dial.rotaryId!;
    test('turning right while off turns on, then brightens', () {
      final rs = loadFixture();
      final h0 = Home(rs);
      final gl = groupedLight(h0, groupOf(entry(h0, dial, rot)));
      rs.firstWhere((x) => x['id'] == gl)['on'] = {'on': false};
      final t = tryGesture(
        dial,
        rot,
        Gesture.turnRight,
        Home(rs),
        at: at(12, 0),
      );
      expect(t.ops.map((o) => o.body.keys.single), ['on', 'dimming_delta']);
      expect(t.ops.last.body['dimming_delta']['action'], 'up');
    });

    test('turning left dims; turning to the minimum runs its off action', () {
      expect(
        tryGesture(
          dial,
          rot,
          Gesture.turnLeft,
          h,
          at: at(12, 0),
        ).ops.single.body['dimming_delta']['action'],
        'down',
      );
      final t = tryGesture(dial, rot, Gesture.turnToMinimum, h, at: at(12, 0));
      expect(t.ops.single.body, {
        'on': {'on': false},
      });
    });
  });

  test('an unset event cannot be tried', () {
    final r = sw(h, 'Hue wall switch module 10');
    final t = tryGesture(
      r,
      r.buttonIds[1]!,
      Gesture.holdStart,
      h,
      at: at(12, 0),
    );
    expect((t.canTry, t.text), (false, 'Not set'));
    expect(t.ops, isEmpty);
  });

  test('an event the app cannot read cannot be tried', () {
    final rs = loadFixture();
    final h0 = Home(rs);
    final r = sw(h0, 'Hue wall switch module 10');
    (rs.firstWhere(
          (x) => x['id'] == r.programId,
        )['configuration']['buttons'][r.buttonIds[1]]
        as Map)['on_short_release'] = {
      'future_thing': {},
    };
    final t = tryGesture(
      r,
      r.buttonIds[1]!,
      Gesture.press,
      Home(rs),
      at: at(12, 0),
    );
    expect((t.canTry, t.text), (false, 'Set in the Hue app'));
  });

  test('ops are PUTs the guard accepts as light-only', () {
    final t = tryGesture(
      dial,
      dial.buttonIds[1]!,
      Gesture.press,
      h,
      at: at(7, 0),
    );
    expect(t.ops.every((o) => o.method == 'PUT'), isTrue);
    expect(t.ops, everyElement(isA<Op>()));
  });
}
