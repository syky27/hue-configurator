import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:hue_setup/core/bridge/bridge.dart';
import 'package:hue_setup/core/bridge/fake_bridge.dart';
import 'package:hue_setup/core/safety/restore.dart';

import '../support/fixture.dart';

void main() {
  late List<Map<String, dynamic>> target;
  late List<Map<String, dynamic>> live;
  setUp(() {
    target = loadFixture();
    live = loadFixture();
  });

  Map<String, dynamic> programOf(
    List<Map<String, dynamic>> rs,
    String deviceName,
  ) {
    final dev = findNamed(rs, 'device', deviceName);
    return rs.firstWhere(
      (r) =>
          r['type'] == 'behavior_instance' &&
          r['configuration']['device']?['rid'] == dev['id'],
    );
  }

  test('identical homes give empty plan', () {
    final p = planRestore(target, live);
    expect(p.steps, isEmpty);
    expect(p.warnings, isEmpty);
  });

  test('renamed device gives one put', () {
    final d = findNamed(live, 'device', 'Hue wall switch module 10');
    d['metadata']['name'] = 'Kids door';
    final p = planRestore(target, live);
    final s = p.steps.single as PutStep;
    expect(s.type, 'device');
    expect(s.id, d['id']);
    expect(s.body['metadata']['name'], 'Hue wall switch module 10');
  });

  test('changed program config gives put with full configuration', () {
    final prog = programOf(live, 'Hue wall switch module 10');
    (prog['configuration']['buttons'] as Map).values.first['on_short_release'] =
        {'action': 'all_off'};
    final s = planRestore(target, live).steps.single as PutStep;
    expect(s.type, 'behavior_instance');
    expect(
      s.body['configuration'],
      programOf(target, 'Hue wall switch module 10')['configuration'],
    );
  });

  test('program created after the snapshot is deleted only with deleteNew', () {
    final copy = jsonCopy(programOf(live, 'Hue wall switch module 10'));
    copy['id'] = 'new-program';
    live.add(copy);
    expect(planRestore(target, live).steps, isEmpty);
    final s =
        planRestore(target, live, deleteNew: true).steps.single as DeleteStep;
    expect((s.type, s.id), ('behavior_instance', 'new-program'));
  });

  test('deleted program is recreated by post', () {
    final prog = programOf(target, 'Hue wall switch module 10');
    live.removeWhere((r) => r['id'] == prog['id']);
    final s = planRestore(target, live).steps.single as PostStep;
    expect(s.type, 'behavior_instance');
    expect(s.body['script_id'], prog['script_id']);
    expect(s.body['configuration'], prog['configuration']);
  });

  test('light moved between rooms puts losing room first', () {
    final living = findNamed(live, 'room', 'Living room');
    final kitchen = findNamed(live, 'room', 'Kitchen');
    final child = (living['children'] as List).removeAt(0);
    (kitchen['children'] as List).add(child);
    final steps = planRestore(target, live).steps.cast<PutStep>();
    expect(steps.map((s) => s.id), [kitchen['id'], living['id']]);
  });

  test('motion sensitivity change gives put on convenience_area_motion', () {
    final c = live.firstWhere((r) => r['type'] == 'convenience_area_motion');
    c['sensitivity']['sensitivity'] = 4;
    final s = planRestore(target, live).steps.single as PutStep;
    expect(s.type, 'convenience_area_motion');
    expect(s.body['sensitivity'], {'sensitivity': 2});
  });

  test('light on-off and motion reports are ignored', () {
    live.firstWhere((r) => r['type'] == 'light')['on'] = {'on': true};
    live.firstWhere((r) => r['type'] == 'convenience_area_motion')['motion'] = {
      'motion': true,
    };
    expect(planRestore(target, live).steps, isEmpty);
  });

  test('steps referencing missing resources are skipped with warning', () {
    final prog = programOf(live, 'Hue wall switch module 10');
    prog['configuration']['model_id'] = 'changed';
    // a scene the original program recalls was deleted in the Hue app meanwhile
    final orig = jsonEncode(programOf(target, 'Hue wall switch module 10'));
    final scene = live.firstWhere(
      (r) => r['type'] == 'scene' && orig.contains(r['id'] as String),
    );
    live.remove(scene);
    final p = planRestore(target, live);
    expect(
      p.steps.whereType<PutStep>().where((s) => s.id == prog['id']),
      isEmpty,
    );
    expect(p.warnings.single, contains(scene['id']));
  });

  test('onlyIds limits the plan', () {
    findNamed(live, 'device', 'Hue wall switch module 10')['metadata']['name'] =
        'a';
    final other = findNamed(live, 'device', 'Hue wall switch module 11');
    other['metadata']['name'] = 'b';
    final p = planRestore(target, live, onlyIds: {other['id']});
    expect((p.steps.single as PutStep).id, other['id']);
  });

  test('applyRestore continues after a failed step and reports it', () async {
    findNamed(live, 'device', 'Hue wall switch module 10')['metadata']['name'] =
        'a';
    findNamed(live, 'device', 'Hue wall switch module 11')['metadata']['name'] =
        'b';
    final b = FakeBridge(live)..failAfter(0);
    final failures = await applyRestore(planRestore(target, live), b);
    expect(failures.length, 1);
    expect(b.writes.length, 1);
  });

  test('applying the plan makes the plan empty', () async {
    findNamed(live, 'device', 'Hue wall switch module 10')['metadata']['name'] =
        'a';
    programOf(live, 'Hue wall switch module 12')['enabled'] = false;
    final b = FakeBridge(live);
    expect(await applyRestore(planRestore(target, live), b), isEmpty);
    expect(planRestore(target, await b.getAll()).steps, isEmpty);
  });

  test('motion area on-off is not restored by default', () {
    live.firstWhere(
      (r) => r['type'] == 'motion_area_configuration',
    )['enabled'] = false;
    live.firstWhere((r) => r['type'] == 'convenience_area_motion')['enabled'] =
        false;
    expect(planRestore(target, live).steps, isEmpty);
  });

  test('motion area on-off is restored when asked (undo)', () {
    final m = live.firstWhere((r) => r['type'] == 'motion_area_configuration')
      ..['enabled'] = false;
    final s =
        planRestore(target, live, includeToggles: true).steps.single as PutStep;
    expect((s.id, s.body['enabled']), (m['id'], true));
  });

  test('a room added in the Hue app is not deleted by default', () {
    live.add({
      'id': 'office',
      'type': 'room',
      'metadata': {'name': 'Office', 'archetype': 'office'},
      'children': [],
    });
    expect(planRestore(target, live).steps, isEmpty);
  });

  test('program on-off is not restored by default', () {
    programOf(live, 'Hue wall switch module 10')['enabled'] = false;
    expect(planRestore(target, live).steps, isEmpty);
    expect(planRestore(target, live, includeToggles: true).steps.length, 1);
  });

  test('programs of other scripts are ignored', () {
    final p = programOf(live, 'Hue wall switch module 10');
    p['script_id'] = 'some-other-script';
    p['configuration'] = {'x': 1};
    final t = programOf(target, 'Hue wall switch module 10');
    t['script_id'] = 'some-other-script';
    expect(planRestore(target, live).steps, isEmpty);
  });

  test('room with a removed device restores the rest and warns', () {
    final living = findNamed(live, 'room', 'Living room');
    final kitchen = findNamed(live, 'room', 'Kitchen');
    final moved = (living['children'] as List).removeAt(0);
    (kitchen['children'] as List).add(moved);
    final gone = (living['children'] as List).first['rid'];
    live.removeWhere((r) => r['id'] == gone);
    final p = planRestore(target, live);
    final put = p.steps.whereType<PutStep>().firstWhere(
      (s) => s.id == living['id'],
    );
    final kids = (put.body['children'] as List).map((c) => c['rid']);
    expect(kids, contains(moved['rid']));
    expect(kids, isNot(contains(gone)));
    expect(
      p.warnings.where((w) => w.contains('restored the other members')).single,
      contains(gone),
    );
  });

  test('motion sensor lights are restored without their status', () {
    final m = live.firstWhere((r) => r['type'] == 'motion_area_configuration');
    (m['participants'] as List).removeLast();
    final s = planRestore(target, live).steps.single as PutStep;
    expect((s.body['participants'] as List).length, 4);
    expect((s.body['participants'] as List).first.keys, ['resource']);
  });

  test('motion sensor health changes are ignored', () {
    final m = live.firstWhere((r) => r['type'] == 'motion_area_configuration');
    (m['participants'] as List).first['status'] = {'health': 'unhealthy'};
    expect(planRestore(target, live).steps, isEmpty);
  });
}
