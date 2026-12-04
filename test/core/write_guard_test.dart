import 'package:flutter_test/flutter_test.dart';
import 'package:hue_setup/core/bridge/fake_bridge.dart';
import 'package:hue_setup/core/changes/change_set.dart';
import 'package:hue_setup/core/safety/write_guard.dart';

import '../support/fixture.dart';

void main() {
  late FakeBridge fake;
  late String devId;
  late int snapshots;
  setUp(() {
    final rs = loadFixture();
    devId = findNamed(rs, 'device', 'Hue wall switch module 10')['id'];
    fake = FakeBridge(rs);
    snapshots = 0;
  });
  GuardedBridge guard({Set<String>? allow}) => GuardedBridge(
    fake,
    takeSnapshot: () async => snapshots++,
    allowList: allow,
  );

  test('writes blocked until enabled', () async {
    final g = guard();
    expect(g.writesEnabled, isFalse);
    await expectLater(
      g.put('device', devId, {
        'metadata': {'name': 'x'},
      }),
      throwsA(isA<WriteBlocked>()),
    );
    expect(fake.writes, isEmpty);
  });

  test('enableWrites takes a snapshot first', () async {
    final g = guard();
    await g.enableWrites();
    expect(snapshots, 1);
    await g.put('device', devId, {
      'metadata': {'name': 'x'},
    });
    expect(fake.writes.length, 1);
  });

  test('failed snapshot keeps writes disabled', () async {
    final g = GuardedBridge(
      fake,
      takeSnapshot: () async => throw Exception('disk full'),
    );
    await expectLater(g.enableWrites(), throwsException);
    expect(g.writesEnabled, isFalse);
  });

  test('allow-list blocks other resources', () async {
    final g = guard(allow: {'device/$devId'});
    await g.enableWrites();
    await g.put('device', devId, {
      'metadata': {'name': 'x'},
    });
    final other = (await fake.getAll()).firstWhere(
      (r) => r['type'] == 'device' && r['id'] != devId,
    )['id'];
    await expectLater(
      g.put('device', other, {
        'metadata': {'name': 'y'},
      }),
      throwsA(isA<WriteBlocked>()),
    );
  });

  test('deleting a device, room, zone or scene is hard-denied', () async {
    final g = guard();
    await g.enableWrites();
    for (final t in ['device', 'room', 'zone', 'scene']) {
      await expectLater(g.delete(t, 'any'), throwsA(isA<WriteBlocked>()));
    }
    await expectLater(
      g.put('device_software_update', 'any', {}),
      throwsA(isA<WriteBlocked>()),
    );
  });

  test(
    'confirmedDelete works in app mode but not with an allow-list',
    () async {
      final g = guard();
      await g.enableWrites();
      await g.confirmedDelete('device', devId);
      expect(await fake.get('device', devId), isNull);
      final dev = guard(allow: {'device/x'});
      await dev.enableWrites();
      await expectLater(
        dev.confirmedDelete('device', 'x'),
        throwsA(isA<WriteBlocked>()),
      );
    },
  );

  test('reads pass through while disabled', () async {
    expect((await guard().getAll()).length, 438);
  });

  group('firmware updates', () {
    test('plain writes to device_software_update stay blocked', () async {
      final g = guard();
      await g.enableWrites();
      await expectLater(
        g.put('device_software_update', 'any', {
          'install': {'install_state': 'install'},
        }),
        throwsA(isA<WriteBlocked>()),
      );
      await expectLater(
        g.post('device_software_update', {}),
        throwsA(isA<WriteBlocked>()),
      );
      await expectLater(
        g.putSoftwareUpdate({'install': true}),
        throwsA(isA<WriteBlocked>()),
      );
      expect(fake.writes, isEmpty);
    });

    test('install and auto-install need writes on', () async {
      final g = guard();
      await expectLater(g.installUpdates(), throwsA(isA<WriteBlocked>()));
      await expectLater(
        g.setAutoInstall(on: true),
        throwsA(isA<WriteBlocked>()),
      );
      expect(fake.writes, isEmpty);
    });

    test('never in dev mode', () async {
      final g = guard(allow: {'config/swupdate2'});
      await g.enableWrites();
      await expectLater(g.installUpdates(), throwsA(isA<WriteBlocked>()));
      await expectLater(
        g.setAutoInstall(on: true),
        throwsA(isA<WriteBlocked>()),
      );
      expect(fake.writes, isEmpty);
    });

    test('install all ready updates is one v1 swupdate2 write', () async {
      final g = guard();
      await g.enableWrites();
      await g.installUpdates();
      expect(fake.writes.single.type, 'config');
      expect(fake.writes.single.id, 'swupdate2');
      expect(fake.writes.single.body, {'install': true});
    });

    test('auto-install at night at 3:00', () async {
      final g = guard();
      await g.enableWrites();
      await g.setAutoInstall(on: true);
      expect(fake.writes.single.body, {
        'autoinstall': {'on': true, 'updatetime': 'T03:00:00'},
      });
      expect((await g.softwareUpdate())['autoinstall'], {
        'on': true,
        'updatetime': 'T03:00:00',
      });
    });

    test('turning auto-install off keeps the bridge\'s install time', () async {
      final g = guard();
      await g.enableWrites();
      await g.setAutoInstall(on: false);
      expect(fake.writes.single.body, {
        'autoinstall': {'on': false},
      });
    });

    test('reading the update settings needs no writes', () async {
      expect((await guard().softwareUpdate())['state'], 'noupdates');
    });
  });

  group('try lights', () {
    late String scene, gl;
    setUp(() async {
      final rs = await fake.getAll();
      scene = rs.firstWhere((r) => r['type'] == 'scene')['id'] as String;
      gl = rs.firstWhere((r) => r['type'] == 'grouped_light')['id'] as String;
    });
    Op recall() => Op('PUT', 'scene', scene, {
      'recall': {'action': 'active'},
    });

    test('blocked while read-only', () async {
      await expectLater(
        guard().tryLights([recall()]),
        throwsA(isA<WriteBlocked>()),
      );
      expect(fake.writes, isEmpty);
    });

    test('recalls a scene and switches or dims a room', () async {
      final g = guard();
      await g.enableWrites();
      await g.tryLights([
        recall(),
        Op('PUT', 'grouped_light', gl, {
          'on': {'on': false},
        }),
        Op('PUT', 'grouped_light', gl, {
          'dimming_delta': {'action': 'up', 'brightness_delta': 10},
        }),
      ]);
      expect(fake.writes.map((w) => w.type), [
        'scene',
        'grouped_light',
        'grouped_light',
      ]);
    });

    test('refuses anything but a recall or a light switch', () async {
      final g = guard();
      await g.enableWrites();
      for (final op in [
        Op('PUT', 'scene', scene, {
          'metadata': {'name': 'x'},
        }),
        Op('PUT', 'device', devId, {
          'metadata': {'name': 'x'},
        }),
        Op('POST', 'scene', null, {'recall': {}}),
        Op('PUT', 'grouped_light', gl, {
          'color': {'xy': {}},
        }),
      ]) {
        await expectLater(g.tryLights([op]), throwsA(isA<WriteBlocked>()));
      }
      expect(fake.writes, isEmpty);
    });
  });
}
