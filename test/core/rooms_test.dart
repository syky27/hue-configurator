import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:hue_setup/core/bridge/fake_bridge.dart';
import 'package:hue_setup/core/changes/change_set.dart';
import 'package:hue_setup/core/changes/rooms.dart';
import 'package:hue_setup/core/changes/undo_history.dart';
import 'package:hue_setup/core/home/home.dart';
import 'package:hue_setup/core/programs/scene_match.dart';
import 'package:hue_setup/core/safety/write_guard.dart';

import '../support/fixture.dart';

void main() {
  late FakeBridge fake;
  late GuardedBridge b;
  late Home h;
  late UndoLog undo;

  setUp(() async {
    fake = FakeBridge(loadFixture());
    b = GuardedBridge(fake, takeSnapshot: () async {});
    await b.enableWrites();
    h = Home(await fake.getAll());
    undo = UndoLog((await createTempDir()).path);
  });

  String group(String name) =>
      h.resources.firstWhere(
            (r) =>
                (r['type'] == 'room' || r['type'] == 'zone') &&
                r['metadata']['name'] == name,
          )['id']
          as String;
  SwitchRow sw(String n) => h.switches().firstWhere((s) => s.name == n);
  Set<String> groupsIn(Map cfg) => {
    for (final m in RegExp(
      r'"group":\{"rid":"([^"]+)"',
    ).allMatches(jsonEncode(cfg)))
      m[1]!,
  };

  test('devices in a room that are not lights', () {
    expect(h.otherDevicesIn(group('Balcony')).map(h.nameOf), [
      'Hue wall switch module 11',
    ]);
  });

  test('switches whose programs control a group', () {
    expect(switchesControlling(h, group('Balcony')).map((s) => s.name), [
      'Hue wall switch module 11',
    ]);
    expect(
      switchesControlling(h, group('Living Kitchen')).map((s) => s.name),
      unorderedEquals(['Dial Switch Kitchen', 'Dial Living Room']),
    );
  });

  test('retarget points buttons at the new room and matches scenes', () {
    final s = sw('Hue wall switch module 11');
    final kids = group('Kids bedroom');
    final c = retargetProgram(h, s, group('Balcony'), kids)!;
    expect(c.programId, s.programId);
    expect(groupsIn(c.configuration), {kids});
    final kidsScenes = h.scenesIn(kids).map((x) => x['id']).toSet();
    expect(sceneIdsIn(c.configuration).toSet().difference(kidsScenes), isEmpty);
    expect(c.summary, contains('Kids bedroom'));
  });

  test('delete impact of Balcony', () {
    final i = deleteImpact(h, group('Balcony'));
    expect(i.sceneIds.length, 5);
    expect(
      i.lightDeviceIds.map(h.nameOf),
      unorderedEquals(['Entrance outside', 'Balcony Strip']),
    );
    expect(i.switches.map((s) => s.name), ['Hue wall switch module 11']);
    expect(i.blockedReason, isNull);
  });

  test('a zone has no lights to move', () {
    final i = deleteImpact(h, group('Living Kitchen'));
    expect(i.lightDeviceIds, isEmpty);
    expect(i.sceneIds.length, 5);
    expect(i.switches.length, 2);
  });

  test('a room with a motion area cannot be deleted', () {
    final i = deleteImpact(h, group('Hallway'));
    expect(i.motionAreaNames, ['Hallway MotionAware area']);
    expect(i.blockedReason, contains('Hallway MotionAware area'));
  });

  test('DeleteGroup deletes the scenes, then the room', () {
    final balcony = group('Balcony');
    final ops = DeleteGroup('room', balcony, name: 'Balcony').ops(h);
    expect(ops.map((o) => '${o.method} ${o.type}'), [
      ...List.filled(5, 'DELETE scene'),
      'DELETE room',
    ]);
    expect(ops.last.id, balcony);
  });

  test('changes are ordered: move lights, retarget, delete', () {
    final cs = deleteGroupChanges(
      h,
      group('Balcony'),
      moveLightsTo: group('Living room'),
      pointSwitchesAt: group('Living room'),
    );
    expect(cs.map((c) => c.runtimeType), [
      MoveToRoom,
      WriteProgram,
      DeleteGroup,
    ]);
    final left = deleteGroupChanges(
      h,
      group('Balcony'),
      moveLightsTo: group('Kitchen'),
    );
    expect(left.map((c) => c.runtimeType), [MoveToRoom, DeleteGroup]);
  });

  test('delete a room, then undo brings it and its scenes back', () async {
    final balcony = group('Balcony'), living = group('Living room');
    final s = sw('Hue wall switch module 11');
    final scenes = {
      for (final x in h.scenesIn(balcony)) x['metadata']['name'] as String,
    };
    final cs = ChangeSet();
    deleteGroupChanges(
      h,
      balcony,
      moveLightsTo: living,
      pointSwitchesAt: living,
    ).forEach(cs.add);
    final r = await cs.apply(b, h, undo);
    expect(r.ok, isTrue, reason: '${r.failed} ${r.staleReason}');
    expect(await fake.get('room', balcony), isNull);
    final after = Home(await fake.getAll());
    expect(after.scenesIn(balcony), isEmpty);
    expect(after.roomOfDevice(s.deviceId), isNull);
    final lights = deleteImpact(h, balcony).lightDeviceIds;
    for (final l in lights) {
      expect(after.roomOfDevice(l), living);
    }
    expect(groupsIn(after.byId(s.programId!)!['configuration'] as Map), {
      living,
    });

    final plan = await undo.planUndo(r.undoEntryId!, b);
    expect(plan.warnings.join(' '), contains('new ID'));
    expect(await undo.applyUndo(r.undoEntryId!, plan, b), isEmpty);

    final back = Home(await fake.getAll());
    final room = back.rooms().singleWhere((g) => g.name == 'Balcony');
    expect(room.id, isNot(balcony));
    expect(room.deviceIds.toSet(), {...lights, s.deviceId});
    expect(
      back.scenesIn(room.id).map((x) => x['metadata']['name']).toSet(),
      scenes,
    );
    final cfg = back.byId(s.programId!)!['configuration'] as Map;
    expect(groupsIn(cfg), {room.id});
    final newScenes = back.scenesIn(room.id).map((x) => x['id']).toSet();
    expect(sceneIdsIn(cfg).toSet().difference(newScenes), isEmpty);
    expect(back.byId(living)!['children'], h.byId(living)!['children']);
  });

  test('undo keeps out devices that are in another room now', () async {
    final balcony = group('Balcony'), kitchen = group('Kitchen');
    final living = group('Living room');
    final cs = ChangeSet();
    deleteGroupChanges(h, balcony, moveLightsTo: kitchen).forEach(cs.add);
    final r = await cs.apply(b, h, undo);
    expect(r.ok, isTrue);
    // the switch left behind is put in the living room afterwards
    final s = sw('Hue wall switch module 11');
    await (ChangeSet()..add(MoveToRoom([s.deviceId], living))).apply(
      b,
      Home(await fake.getAll()),
      UndoLog((await createTempDir()).path),
    );
    expect(await undo.undo(r.undoEntryId!, b), isEmpty);
    final back = Home(await fake.getAll());
    final room = back.rooms().singleWhere((g) => g.name == 'Balcony');
    expect(room.deviceIds, isNot(contains(s.deviceId)));
    expect(back.roomOfDevice(s.deviceId), living);
    expect(room.lightCount, 2);
  });

  test('undo of a zone left with switches pointing at it warns', () async {
    final zone = group('Living Kitchen');
    final lights = h.lightIdsIn(h.byId(zone)!).toSet();
    final cs = ChangeSet();
    deleteGroupChanges(h, zone).forEach(cs.add);
    expect(cs.pending.single, isA<DeleteGroup>());
    final r = await cs.apply(b, h, undo);
    expect(r.ok, isTrue);
    final plan = await undo.planUndo(r.undoEntryId!, b);
    expect(plan.warnings.where((w) => w.contains('still points at')).length, 2);
    expect(await undo.applyUndo(r.undoEntryId!, plan, b), isEmpty);
    final back = Home(await fake.getAll());
    final z = back.zones().singleWhere((g) => g.name == 'Living Kitchen');
    expect(back.lightIdsIn(back.byId(z.id)!).toSet(), lights);
    expect(back.scenesIn(z.id).length, 5);
  });
}
