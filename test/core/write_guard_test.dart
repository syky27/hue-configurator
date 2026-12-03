import 'package:flutter_test/flutter_test.dart';
import 'package:hue_setup/core/bridge/fake_bridge.dart';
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
}
