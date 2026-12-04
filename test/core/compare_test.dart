import 'package:flutter_test/flutter_test.dart';
import 'package:hue_setup/core/bridge/bridge.dart';
import 'package:hue_setup/core/bridge/fake_bridge.dart';
import 'package:hue_setup/core/changes/change_set.dart';
import 'package:hue_setup/core/changes/undo_history.dart';
import 'package:hue_setup/core/home/home.dart';
import 'package:hue_setup/core/safety/compare.dart';
import 'package:hue_setup/core/safety/write_guard.dart';

import '../support/fixture.dart';

void main() {
  late List<Map<String, dynamic>> backup;
  late List<Map<String, dynamic>> now;
  setUp(() {
    backup = loadFixture();
    now = loadFixture();
  });

  Map<String, dynamic> conv(List<Map<String, dynamic>> rs) =>
      rs.firstWhere((r) => r['type'] == 'convenience_area_motion');

  Map<String, dynamic> programOf(List<Map<String, dynamic>> rs, String dev) {
    final d = findNamed(rs, 'device', dev);
    return rs.firstWhere(
      (r) =>
          r['type'] == 'behavior_instance' &&
          r['configuration']['device']?['rid'] == d['id'],
    );
  }

  void moveDevice(List<Map<String, dynamic>> rs, String dev, String to) {
    final d = findNamed(rs, 'device', dev)['id'];
    for (final r in rs.where((r) => r['type'] == 'room')) {
      (r['children'] as List).removeWhere((c) => c['rid'] == d);
    }
    (findNamed(rs, 'room', to)['children'] as List).add({
      'rid': d,
      'rtype': 'device',
    });
  }

  test('identical setups have no differences', () {
    expect(compareSetups(backup, now), isEmpty);
  });

  test('sensitivity change is one motion row', () {
    conv(now)['sensitivity']['sensitivity'] = 3;
    final r = compareSetups(backup, now).single;
    expect(r.group, DiffGroup.motion);
    expect(r.what, 'Hallway MotionAware area');
    expect((r.setting, r.from, r.to), ('Sensitivity', '2', '3'));
    expect(r.units, {'${conv(now)['id']}/sensitivity'});
  });

  test('on/off of a motion area is not a difference', () {
    conv(now)['enabled'] = false;
    expect(compareSetups(backup, now), isEmpty);
  });

  test('a device moved between rooms is one row naming both rooms', () {
    moveDevice(now, 'Hue ambiance lamp 5', 'Balcony');
    final r = compareSetups(backup, now).single;
    expect(r.group, DiffGroup.rooms);
    expect(
      (r.what, r.setting, r.from, r.to),
      ('Hue ambiance lamp 5', 'Room', 'Kids bedroom', 'Balcony'),
    );
    expect(r.units, hasLength(2));
  });

  test('switch button event change names the button and scenes', () {
    final cfg = programOf(now, 'Hue wall switch module 10')['configuration'];
    (cfg['buttons'] as Map).values.first['on_short_release'] = {
      'action': 'all_off',
    };
    final r = compareSetups(backup, now).single;
    expect(r.group, DiffGroup.switches);
    expect(r.what, 'Hue wall switch module 10');
    expect(r.setting, 'Button 1 · press');
    expect(r.to, isNot(r.from));
  });

  test('deleted and added scenes', () {
    final gone = findNamed(now, 'scene', 'Nightlight');
    now.remove(gone);
    now.add({
      ...Map<String, dynamic>.from(gone),
      'id': 'new-scene',
      'metadata': {'name': 'Evening glow'},
    });
    final rows = compareSetups(backup, now);
    expect(rows.map((r) => (r.what, r.kind)), [
      ('Evening glow · Balcony', DiffKind.added),
      ('Nightlight · Balcony', DiffKind.deleted),
    ]);
    expect(rows.every((r) => r.group == DiffGroup.scenes), isTrue);
    expect(rows.first.units, {'new-scene/-'});
    expect(rows.last.from, '2 lights');
  });

  group('restoreSelected', () {
    test('writes only the ticked field', () {
      conv(now)['sensitivity']['sensitivity'] = 3;
      findNamed(now, 'device', 'Hue ambiance lamp 5')['metadata']['name'] = 'X';
      final id = conv(now)['id'];
      final r = restoreSelected(backup, now, {'$id/sensitivity'});
      final w = r.changes.single as RestoreWrite;
      expect(
        (w.op.method, w.op.type, w.op.id),
        ('PUT', 'convenience_area_motion', id),
      );
      expect(w.op.body, {
        'sensitivity': {'sensitivity': 2},
      });
    });

    test('includeToggles also puts back on/off', () {
      conv(now)['sensitivity']['sensitivity'] = 3;
      conv(now)['enabled'] = false;
      final id = conv(now)['id'];
      final w =
          restoreSelected(backup, now, {
                '$id/sensitivity',
              }, includeToggles: true).changes.single
              as RestoreWrite;
      expect(w.op.body['enabled'], isTrue);
    });

    test('scenes: deleted is recreated, added is deleted', () {
      final gone = findNamed(now, 'scene', 'Nightlight');
      now.remove(gone);
      now.add({...jsonCopy(gone), 'id': 'new-scene'});
      final r = restoreSelected(backup, now, {
        '${gone['id']}/+',
        'new-scene/-',
      });
      final ops = r.changes.map((c) => (c as RestoreWrite).op).toList();
      expect(ops.map((o) => (o.method, o.type)), [
        ('POST', 'scene'),
        ('DELETE', 'scene'),
      ]);
      // pins the create body (untested on a real bridge)
      expect(ops.first.body.keys.toSet(), {
        'metadata',
        'group',
        'actions',
        'palette',
        'speed',
        'auto_dynamic',
      });
    });

    test('applies through the change set with undo', () async {
      moveDevice(now, 'Hue ambiance lamp 5', 'Balcony');
      conv(now)['sensitivity']['sensitivity'] = 3;
      final fake = FakeBridge(now);
      final guard = GuardedBridge(fake, takeSnapshot: () async {});
      await guard.enableWrites();
      final row = compareSetups(
        backup,
        now,
      ).firstWhere((r) => r.setting == 'Room');
      final cs = ChangeSet();
      restoreSelected(backup, now, row.units).changes.forEach(cs.add);
      final dir = await createTempDir();
      final res = await cs.apply(guard, Home(now), UndoLog(dir.path));
      expect(res.ok, isTrue, reason: '${res.failed} ${res.staleReason}');
      expect(res.undoEntryId, isNotNull);
      final after = await fake.getAll();
      final left = compareSetups(backup, after);
      expect(left.single.setting, 'Sensitivity'); // not ticked, not written
    });
  });

  test('matchByName maps ids by name and lists unknown lights', () {
    final file = loadFixture();
    final dev = findNamed(file, 'device', 'Hue ambiance lamp 5');
    final light = file.firstWhere(
      (r) => r['type'] == 'light' && r['owner']['rid'] == dev['id'],
    );
    final oldDev = dev['id'] as String, oldLight = light['id'] as String;
    // the same lamp on another bridge has other ids
    final rename = {oldDev: 'other-dev', oldLight: 'other-light'};
    final foreign = file;
    for (final r in foreign) {
      if (rename[r['id']] case final n?) r['id'] = n;
    }
    foreign.add({
      'id': 'ghost',
      'type': 'light',
      'metadata': {'name': 'Garage lamp'},
    });
    final m = matchByName(foreign, now);
    expect(m.unmatchedLights, ['Garage lamp']);
    final ids = m.resources.map((r) => r['id']).toSet();
    expect(ids, containsAll([oldDev, oldLight]));
    expect(ids, isNot(contains('other-dev')));
  });
}
