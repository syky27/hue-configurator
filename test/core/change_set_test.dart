import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:hue_setup/core/bridge/fake_bridge.dart';
import 'package:hue_setup/core/changes/change_set.dart';
import 'package:hue_setup/core/changes/undo_history.dart';
import 'package:hue_setup/core/home/home.dart';
import 'package:hue_setup/core/programs/switch_program.dart';
import 'package:hue_setup/core/safety/restore.dart';
import 'package:hue_setup/core/safety/write_guard.dart';

import '../support/fixture.dart';

void main() {
  late FakeBridge fake;
  late GuardedBridge b;
  late Home h;
  late UndoLog undo;
  late Directory dir;

  setUp(() async {
    fake = FakeBridge(loadFixture());
    b = GuardedBridge(fake, takeSnapshot: () async {});
    await b.enableWrites();
    h = Home(await fake.getAll());
    dir = await createTempDir();
    undo = UndoLog(dir.path);
  });

  SwitchRow sw(String n) => h.switches().firstWhere((s) => s.name == n);
  GroupRow room(String n) => h.rooms().firstWhere((r) => r.name == n);

  test(
    'a pending module pauses the batch and resumes without a duplicate PUT',
    () async {
      final rows = h
          .switches()
          .where((r) => r.mode == 'switch_single_rocker')
          .take(2)
          .toList();
      const mode = 'switch_single_pushbutton';
      final first = setSwitchMode(rows.first, mode, h)!;
      final second = setSwitchMode(rows.last, mode, h)!;
      fake = _PendingModuleBridge(loadFixture(), first.id);
      b = GuardedBridge(fake, takeSnapshot: () async {});
      await b.enableWrites();
      final changes = ChangeSet()
        ..add(first)
        ..add(second);
      final messages = <String>[];
      final paused = await changes.apply(
        b,
        h,
        undo,
        onSwitchWait: messages.add,
        switchTimeout: Duration.zero,
      );
      expect(paused.failed, isEmpty);
      expect(paused.waitingReason, contains(rows.first.name));
      expect(messages.single, contains(rows.first.name));
      expect(changes.pending, [first, second]);
      expect(fake.writes.map((w) => w.id), [first.id]);
      (fake as _PendingModuleBridge).confirmed = true;
      final result = await changes.apply(b, h, undo);
      expect(result.ok, isTrue);
      expect(changes.pending, isEmpty);
      expect(fake.writes.map((w) => w.id), [first.id, second.id]);
    },
  );

  test(
    'bulk apply continues automatically after the first module confirms',
    () async {
      final rows = h
          .switches()
          .where((r) => r.mode == 'switch_single_rocker')
          .take(2)
          .toList();
      const mode = 'switch_single_pushbutton';
      final first = setSwitchMode(rows.first, mode, h)!;
      final second = setSwitchMode(rows.last, mode, h)!;
      final bridge = _PendingModuleBridge(loadFixture(), first.id);
      b = GuardedBridge(bridge, takeSnapshot: () async {});
      await b.enableWrites();
      final changes = ChangeSet()
        ..add(first)
        ..add(second);
      var prompted = false;
      final result = await changes.apply(
        b,
        h,
        undo,
        onSwitchWait: (message) {
          expect(message, contains(rows.first.name));
          expect(bridge.writes.map((w) => w.id), [first.id]);
          prompted = true;
          bridge.confirmed = true;
        },
      );
      expect(prompted, isTrue);
      expect(result.ok, isTrue);
      expect(bridge.writes.map((w) => w.id), [first.id, second.id]);
    },
  );

  test(
    'power-on reports individual failures and restores custom settings',
    () async {
      const custom = {
        'preset': 'custom',
        'on': {
          'mode': 'on',
          'on': {'on': false},
        },
        'dimming': {
          'mode': 'dimming',
          'dimming': {'brightness': 42},
        },
        'color': {
          'mode': 'color_temperature',
          'color_temperature': {'mirek': 350},
        },
      };
      final lights = h.lights().take(2).toList();
      for (final l in lights) {
        await fake.put('light', l.lightId, {
          'powerup': {...custom, 'configured': true},
        });
      }
      h = Home(await fake.getAll());
      final changes = ChangeSet();
      for (final l in lights) {
        changes.add(SetPowerOn(l.lightId, l.name, 'powerfail'));
      }
      fake.failAfter(0);
      final result = await changes.apply(b, h, undo);
      expect(result.failed.single, contains(lights.first.name));
      expect(result.written.single, contains(lights.last.name));
      expect(fake.writes.last.body, {
        'powerup': {'preset': 'powerfail'},
      });
      expect(await undo.undo(result.undoEntryId!, b), isEmpty);
      expect(fake.writes.last.body, {'powerup': custom});
    },
  );

  test('rename writes device and program names', () async {
    final s = sw('Hallway Kids Switch');
    final cs = ChangeSet()
      ..add(
        RenameDevice(s.deviceId, 'Hallway Kids Switch', programId: s.programId),
      );
    final r = await cs.apply(b, h, undo);
    expect(r.failed, isEmpty);
    expect(
      (await fake.get('behavior_instance', s.programId!))!['metadata']['name'],
      'Hallway Kids Switch',
    );
    expect(cs.pending, isEmpty);
  });

  test('move writes source and target room children', () async {
    final lamp = h.lights().firstWhere((l) => l.name == 'Hue white lamp 1');
    final cs = ChangeSet()
      ..add(MoveToRoom([lamp.deviceId], room('Kitchen').id));
    await cs.apply(b, h, undo);
    final kitchen = await fake.get('room', room('Kitchen').id);
    final living = await fake.get('room', room('Living room').id);
    expect(
      (kitchen!['children'] as List).map((c) => c['rid']),
      contains(lamp.deviceId),
    );
    expect(
      (living!['children'] as List).map((c) => c['rid']),
      isNot(contains(lamp.deviceId)),
    );
    expect(fake.writes.first.id, room('Living room').id); // losing room first
  });

  test('two moves in one set build on each other', () async {
    final a = h.lights().firstWhere((l) => l.name == 'Hue Essential spot 1');
    final c = h.lights().firstWhere((l) => l.name == 'Hue Essential spot 2');
    final cs = ChangeSet()
      ..add(MoveToRoom([a.deviceId], room('Kitchen').id))
      ..add(MoveToRoom([c.deviceId], room('Kitchen').id));
    await cs.apply(b, h, undo);
    final kids =
        (await fake.get('room', room('Kitchen').id))!['children'] as List;
    expect(kids.map((x) => x['rid']), containsAll([a.deviceId, c.deviceId]));
  });

  test(
    'apply records undo before writing and undo restores renamed device',
    () async {
      final d = h.devices().firstWhere((d) => d.name == 'K1');
      final r = await (ChangeSet()..add(RenameDevice(d.id, 'Kitchen spot 1')))
          .apply(b, h, undo);
      expect((await undo.list()).single.summary, contains('Kitchen spot 1'));
      expect(await undo.undo(r.undoEntryId!, b), isEmpty);
      expect((await fake.get('device', d.id))!['metadata']['name'], 'K1');
    },
  );

  test('undo of a create deletes', () async {
    final rs = loadFixture();
    final target = findNamed(rs, 'device', 'Hue wall switch module 12');
    rs.removeWhere(
      (r) =>
          r['type'] == 'behavior_instance' &&
          r['configuration']['device']?['rid'] == target['id'],
    );
    fake = FakeBridge(rs);
    b = GuardedBridge(fake, takeSnapshot: () async {});
    await b.enableWrites();
    h = Home(rs);
    final paste = pasteProgram(
      source: sw('Hallway Entrance Switch'),
      target: sw('Hue wall switch module 12'),
      h: h,
    );
    final r =
        await (ChangeSet()..add(
              WriteProgram(
                null,
                paste.configuration,
                scriptId: accessoriesScriptId(h)!,
                name: 'Hue wall switch module 12',
              ),
            ))
            .apply(b, h, undo);
    final created = (await fake.getAll())
        .where((x) => x['type'] == 'behavior_instance')
        .length;
    expect(created, 15);
    await undo.undo(r.undoEntryId!, b);
    expect(
      (await fake.getAll())
          .where((x) => x['type'] == 'behavior_instance')
          .length,
      14,
    );
  });

  test('partial failure reports written and failed ops', () async {
    final k1 = h.devices().firstWhere((d) => d.name == 'K1').id;
    final k2 = h.devices().firstWhere((d) => d.name == 'K2').id;
    final k3 = h.devices().firstWhere((d) => d.name == 'K3').id;
    fake.failAfter(1);
    final r =
        await (ChangeSet()
              ..add(RenameDevice(k1, 'a'))
              ..add(RenameDevice(k2, 'b'))
              ..add(RenameDevice(k3, 'c')))
            .apply(b, h, undo);
    expect(r.written.length, 1);
    expect(r.failed.length, 2);
    expect(r.undoEntryId, isNotNull);
  });

  test('stale resource blocks apply', () async {
    final d = h.devices().firstWhere((d) => d.name == 'K1');
    await fake.put('device', d.id, {
      'metadata': {'name': 'Renamed in Hue app'},
    });
    fake.writes.clear();
    final cs = ChangeSet()..add(RenameDevice(d.id, 'Kitchen spot 1'));
    final r = await cs.apply(b, h, undo);
    expect(r.staleReason, contains('K1'));
    expect(fake.writes, isEmpty);
    expect(cs.pending.length, 1);
  });

  test('apply refused while writes disabled', () async {
    b.disableWrites();
    final cs = ChangeSet()..add(RenameDevice(h.devices().first.id, 'x'));
    final r = await cs.apply(b, h, undo);
    expect(r.blockedReason, isNotNull);
    expect(fake.writes, isEmpty);
    expect(cs.pending.length, 1);
  });

  test('zone membership adds lights', () async {
    final zone = h.zones().firstWhere((z) => z.name == 'Strips');
    final lamp = h.lights().firstWhere((l) => l.name == 'Hue white lamp 1');
    await (ChangeSet()..add(SetZoneMembership([lamp.lightId], zone.id, true)))
        .apply(b, h, undo);
    final z = await fake.get('zone', zone.id);
    expect(
      (z!['children'] as List).map((c) => c['rid']),
      contains(lamp.lightId),
    );
  });

  test('a fully undone entry leaves the history', () async {
    final d = h.devices().firstWhere((d) => d.name == 'K1');
    final r = await (ChangeSet()..add(RenameDevice(d.id, 'Kitchen spot 1')))
        .apply(b, h, undo);
    await undo.undo(r.undoEntryId!, b);
    expect(await undo.list(), isEmpty);
  });

  test(
    'undo of a sensitivity change writes only sensitivity, not on-off',
    () async {
      final conv = h.ofType('convenience_area_motion').single;
      final r =
          await (ChangeSet()..add(
                UpdateResource('convenience_area_motion', conv['id'], {
                  'sensitivity': {'sensitivity': 3},
                }, 'sens'),
              ))
              .apply(b, h, undo);
      // a schedule switches the area off afterwards
      await fake.put('convenience_area_motion', conv['id'], {'enabled': false});
      final plan = await undo.planUndo(r.undoEntryId!, b);
      final step = plan.steps.single as PutStep;
      expect(step.body, {
        'sensitivity': {'sensitivity': 2},
      });
      expect(plan.conflicts, isEmpty);
      await undo.applyUndo(r.undoEntryId!, plan, b);
      final live = await fake.get('convenience_area_motion', conv['id']);
      expect(live!['enabled'], isFalse);
      expect(live['sensitivity']['sensitivity'], 2);
    },
  );

  test(
    'undo reports a conflict when the resource changed after apply',
    () async {
      final a = h.lights().firstWhere((l) => l.name == 'Hue Essential spot 1');
      final c = h.lights().firstWhere((l) => l.name == 'Hue Essential spot 2');
      final r1 =
          await (ChangeSet()..add(MoveToRoom([a.deviceId], room('Kitchen').id)))
              .apply(b, h, undo);
      final h2 = Home(await fake.getAll());
      await (ChangeSet()..add(MoveToRoom([c.deviceId], room('Kitchen').id)))
          .apply(b, h2, undo);
      final plan = await undo.planUndo(r1.undoEntryId!, b);
      expect(plan.conflicts.join(), contains('Kitchen'));
    },
  );

  test('undo skips a resource that is gone and warns', () async {
    final d = h.devices().firstWhere((d) => d.name == 'K1');
    final r = await (ChangeSet()..add(RenameDevice(d.id, 'Kitchen spot 1')))
        .apply(b, h, undo);
    fake = FakeBridge(
      (await fake.getAll()).where((x) => x['id'] != d.id).toList(),
    );
    final plan = await undo.planUndo(r.undoEntryId!, fake);
    expect(plan.steps, isEmpty);
    expect(plan.warnings.single, contains('no longer on the bridge'));
  });

  test(
    'unreachable bridge during the check gives a clear reason and writes nothing',
    () async {
      final d = h.devices().firstWhere((d) => d.name == 'K1');
      fake.offline = true;
      final r = await (ChangeSet()..add(RenameDevice(d.id, 'x'))).apply(
        b,
        h,
        undo,
      );
      expect(r.blockedReason, contains('Cannot read the bridge'));
      fake.offline = false;
      expect(fake.writes, isEmpty);
    },
  );

  test(
    'a timed-out write is reported as maybe written and kept for undo',
    () async {
      final d = h.devices().firstWhere((d) => d.name == 'K1');
      fake.timeoutAfter(0);
      final r = await (ChangeSet()..add(RenameDevice(d.id, 'Kitchen spot 1')))
          .apply(b, h, undo);
      expect(r.failed.single, contains('may have been written'));
      final plan = await undo.planUndo(r.undoEntryId!, b);
      expect((plan.steps.single as PutStep).body['metadata']['name'], 'K1');
    },
  );

  test(
    'a timed-out new program is still recorded so undo can delete it',
    () async {
      final rs = loadFixture();
      final target = findNamed(rs, 'device', 'Hue wall switch module 12');
      rs.removeWhere(
        (r) =>
            r['type'] == 'behavior_instance' &&
            r['configuration']['device']?['rid'] == target['id'],
      );
      fake = FakeBridge(rs);
      b = GuardedBridge(fake, takeSnapshot: () async {});
      await b.enableWrites();
      h = Home(rs);
      final paste = pasteProgram(
        source: sw('Hallway Entrance Switch'),
        target: sw('Hue wall switch module 12'),
        h: h,
      );
      fake.timeoutAfter(0);
      final r =
          await (ChangeSet()..add(
                WriteProgram(
                  null,
                  paste.configuration,
                  scriptId: accessoriesScriptId(h)!,
                  name: 'm12',
                ),
              ))
              .apply(b, h, undo);
      expect(r.failed.single, contains('may have been written'));
      final plan = await undo.planUndo(r.undoEntryId!, b);
      expect(plan.steps.single, isA<DeleteStep>());
    },
  );

  test(
    'a new program is refused when the switch already got one on the bridge',
    () async {
      final s = sw('Hue wall switch module 12');
      final r =
          await (ChangeSet()..add(
                WriteProgram(
                  null,
                  {
                    'device': {'rid': s.deviceId, 'rtype': 'device'},
                  },
                  scriptId: accessoriesScriptId(h)!,
                  name: 'x',
                ),
              ))
              .apply(b, h, undo);
      expect(r.staleReason, contains('already has a program'));
      expect(fake.writes, isEmpty);
    },
  );

  test('a change is listed once when one of its writes fails', () async {
    final s = sw('Hallway Kids Switch');
    fake.failAfter(1); // device rename succeeds, program rename fails
    final r =
        await (ChangeSet()..add(
              RenameDevice(s.deviceId, 'Kids hall', programId: s.programId),
            ))
            .apply(b, h, undo);
    expect(r.written, isEmpty);
    expect(r.failed.length, 1);
  });

  test('a new scene is created and undo deletes it', () async {
    final kitchen = room('Kitchen');
    final light = h.lights().firstWhere((l) => l.name == 'K1').lightId;
    final body = {
      'metadata': {'name': 'Evening glow'},
      'group': {'rid': kitchen.id, 'rtype': 'room'},
      'actions': [
        {
          'target': {'rid': light, 'rtype': 'light'},
          'action': {
            'on': {'on': true},
          },
        },
      ],
    };
    final r =
        await (ChangeSet()..add(WriteScene(null, body, name: 'Evening glow')))
            .apply(b, h, undo);
    expect(r.ok, isTrue);
    final created = (await fake.getAll()).where(
      (x) => x['type'] == 'scene' && x['metadata']?['name'] == 'Evening glow',
    );
    expect(created.length, 1);
    expect(await undo.undo(r.undoEntryId!, b), isEmpty);
    expect(
      (await fake.getAll()).where(
        (x) => x['metadata']?['name'] == 'Evening glow',
      ),
      isEmpty,
    );
  });

  test('editing a scene writes its actions and undo puts them back', () async {
    final scene = h
        .ofType('scene')
        .firstWhere(
          (s) =>
              s['metadata']['name'] == 'Relax' &&
              h.nameOf(s['group']['rid']) == 'Kitchen',
        );
    final newActions = [
      for (final a in scene['actions'] as List)
        {
          'target': a['target'],
          'action': {
            'on': {'on': false},
          },
        },
    ];
    final r =
        await (ChangeSet()..add(
              WriteScene(scene['id'], {'actions': newActions}, name: 'Relax'),
            ))
            .apply(b, h, undo);
    expect(
      ((await fake.get('scene', scene['id']))!['actions'] as List)
          .first['action'],
      {
        'on': {'on': false},
      },
    );
    await undo.undo(r.undoEntryId!, b);
    expect(
      (await fake.get('scene', scene['id']))!['actions'],
      scene['actions'],
    );
  });

  test('deleting a scene removes it and undo recreates it', () async {
    final living = room('Living room').id;
    final sc = h
        .scenesIn(living)
        .firstWhere((x) => h.sceneUsers(x['id'] as String).isEmpty);
    final r =
        await (ChangeSet()
              ..add(DeleteScene(sc['id'], name: sc['metadata']['name'])))
            .apply(b, h, undo);
    expect(r.ok, isTrue);
    expect(await fake.get('scene', sc['id']), isNull);
    expect(await undo.undo(r.undoEntryId!, b), isEmpty);
    final back = (await fake.getAll()).where(
      (x) =>
          x['type'] == 'scene' &&
          x['metadata']?['name'] == sc['metadata']['name'] &&
          x['group']['rid'] == living,
    );
    final kept = (sc['actions'] as List)
        .where((a) => h.byId(a['target']['rid'] as String) != null)
        .toList();
    expect(back.single['actions'], kept);
  });
}

class _PendingModuleBridge extends FakeBridge {
  _PendingModuleBridge(super.resources, this.module);
  final String module;
  bool confirmed = false;

  @override
  Future<Map<String, dynamic>?> get(String type, String id) async {
    final data = await super.get(type, id);
    if (!confirmed && id == module && writes.any((w) => w.id == module)) {
      data!['switch_mode']['status'] = 'changing';
    }
    return data;
  }
}
