import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:hue_setup/core/bridge/bridge_config.dart';
import 'package:hue_setup/core/safety/snapshot.dart';
import 'package:hue_setup/ui/pairing/pairing_store.dart';

import '../support/fixture.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('snapshot reasons', () {
    test(
      'saved reason round trips; old app files mean "Allow changes"',
      () async {
        final dir = await createTempDir();
        await Snapshot(
          DateTime.utc(2026, 12, 3),
          loadFixture(),
          reason: Snapshot.madeByYou('before dial cleanup'),
        ).save('${dir.path}/a.json');
        File('${dir.path}/old.json').writeAsStringSync(
          jsonEncode({'takenAt': '2026-12-01T10:00:00Z', 'resources': []}),
        );
        final list = await Snapshot.listIn(dir.path);
        expect(list.map((x) => x.$2.reason), [
          'Made by you · “before dial cleanup”',
          'Before “Allow changes”',
        ]);
      },
    );

    test('export leaves out MAC addresses and the bridge id', () {
      final rs = [
        {
          'id': 'z',
          'type': 'zigbee_connectivity',
          'mac_address': '00:17:88:01:0b:aa:bb:cc',
        },
        {'id': 'b', 'type': 'bridge', 'bridge_id': 'ecb5fafffe0a1b2c'},
      ];
      final out = Snapshot(DateTime.utc(2026), rs).exportJson();
      expect(out, isNot(contains('00:17:88')));
      expect(out, isNot(contains('ecb5')));
      expect(jsonDecode(out)['resources'], hasLength(2));
    });
  });

  group('PairingStore', () {
    test(
      'moves an older single bridge and its folders into the list',
      () async {
        final dir = await createTempDir();
        File(
          '${dir.path}/bridge.json',
        ).writeAsStringSync(jsonEncode({'ip': '192.168.1.20', 'appKey': 'k1'}));
        Directory('${dir.path}/snapshots').createSync();
        File('${dir.path}/snapshots/x.json').writeAsStringSync('{}');
        Directory('${dir.path}/undo').createSync();

        final s = PairingStore(dir.path);
        await s.load();
        final b = s.bridges.single;
        expect((b.ip, b.appKey, s.current), ('192.168.1.20', 'k1', b.uid));
        expect(File('${s.dirFor(b)}/snapshots/x.json').existsSync(), isTrue);
        expect(Directory('${s.dirFor(b)}/undo').existsSync(), isTrue);
        expect(File('${dir.path}/bridge.json').existsSync(), isFalse);

        final again = PairingStore(dir.path);
        await again.load();
        expect(again.bridges.single.uid, b.uid);
        expect(again.current, b.uid);
      },
    );

    test('adds, renames and forgets bridges', () async {
      final dir = await createTempDir();
      final s = PairingStore(dir.path);
      await s.load();
      expect(s.bridges, isEmpty);
      final home = await s.add(const BridgeConfig(ip: '10.0.0.2', appKey: 'a'));
      final cottage = await s.add(
        const BridgeConfig(ip: '10.0.0.3', appKey: 'b'),
      );
      expect(s.current, cottage.uid);
      home.name = 'Home';
      await s.save();
      await s.forget(cottage);
      final back = PairingStore(dir.path);
      await back.load();
      expect(back.bridges.map((b) => b.name), ['Home']);
      expect(back.current, home.uid);
      expect(
        File('${dir.path}/bridges.json').readAsStringSync(),
        isNot(contains('"b"')),
      );
    });
  });
}
