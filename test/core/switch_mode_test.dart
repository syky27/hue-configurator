import 'package:flutter_test/flutter_test.dart';
import 'package:hue_setup/core/changes/change_set.dart';
import 'package:hue_setup/core/home/home.dart';
import 'package:hue_setup/core/programs/switch_program.dart';

import '../support/fixture.dart';
import '../support/switch_models.dart';

void main() {
  final h = Home(loadFixture());
  SwitchRow sw(Home h, String n) => h.switches().firstWhere((s) => s.name == n);

  test('a rocker module can neither hold nor dim', () {
    final r = sw(h, 'Hue wall switch module 10');
    expect((canHold(r), canDim(r)), (false, false));
  });

  test('a push button module can hold and dim', () {
    final p = Home(
      withSwitchMode(
        loadFixture(),
        'Hue wall switch module 10',
        'switch_single_pushbutton',
      ),
    );
    final r = sw(p, 'Hue wall switch module 10');
    expect(r.mode, 'switch_single_pushbutton');
    expect((canHold(r), canDim(r)), (true, true));
  });

  test('a tap dial holds but its buttons do not dim', () {
    final r = sw(h, 'Dial Living Room');
    expect((canHold(r), canDim(r)), (true, false));
  });

  test('a module offers the four modes the bridge lists', () {
    expect(switchModesOf(sw(h, 'Hue wall switch module 10'), h), [
      'switch_single_rocker',
      'switch_single_pushbutton',
      'switch_dual_rocker',
      'switch_dual_pushbutton',
    ]);
    expect(switchModesOf(sw(h, 'Dial Living Room'), h), isEmpty);
  });

  test('setting a mode writes the switch input configuration', () {
    final r = sw(h, 'Hue wall switch module 10');
    final c = setSwitchMode(r, 'switch_single_pushbutton', h)!;
    final cfg = h
        .ofType('switch_input_configuration')
        .firstWhere((x) => x['owner']['rid'] == r.deviceId);
    expect(c, isA<UpdateResource>());
    expect((c.type, c.id), ('switch_input_configuration', cfg['id']));
    expect(c.body, {
      'switch_mode': {'mode': 'switch_single_pushbutton'},
    });
    expect(c.summary, 'Set “Hue wall switch module 10” to single push button');
  });

  test('setting the same mode changes nothing', () {
    final r = sw(h, 'Hue wall switch module 10');
    expect(setSwitchMode(r, 'switch_single_rocker', h), isNull);
  });

  test('the preview shows the new mode', () {
    final r = sw(h, 'Hue wall switch module 10');
    final c = setSwitchMode(r, 'switch_single_pushbutton', h)!;
    final p = h.apply([
      for (final op in c.ops(h)) {'id': op.id, 'type': op.type, ...op.body},
    ]);
    expect(sw(p, 'Hue wall switch module 10').mode, 'switch_single_pushbutton');
  });

  test('a mode the bridge has not set yet reports its status', () {
    final rs = loadFixture();
    final d = findNamed(rs, 'device', 'Hue wall switch module 10');
    rs.firstWhere(
      (x) =>
          x['type'] == 'switch_input_configuration' &&
          x['owner']['rid'] == d['id'],
    )['switch_mode']['status'] = 'changing';
    final p = Home(rs);
    expect(switchModeStatus(sw(p, 'Hue wall switch module 10'), p), 'changing');
    expect(switchModeStatus(sw(h, 'Hue wall switch module 10'), h), 'set');
  });
}
