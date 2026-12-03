import 'package:flutter_test/flutter_test.dart';
import 'package:hue_setup/core/bridge/bridge.dart';
import 'package:hue_setup/core/bridge/fake_bridge.dart';

import '../support/fixture.dart';

void main() {
  test('fake bridge loads fixture', () async {
    final b = FakeBridge(loadFixture());
    final all = await b.getAll();
    int count(String t) => all.where((r) => r['type'] == t).length;
    expect(count('device'), 55);
    expect(count('light'), 40);
    expect(count('behavior_instance'), 15);
    expect(count('room'), 6);
    expect(count('zone'), 3);
  });

  test('put deep-merges and records', () async {
    final rs = loadFixture();
    final dev = findNamed(rs, 'device', 'Hue wall switch module 10');
    final b = FakeBridge(rs);
    await b.put('device', dev['id'], {
      'metadata': {'name': 'Kids door'},
    });
    final after = await b.get('device', dev['id']);
    expect(after!['metadata']['name'], 'Kids door');
    expect(after['metadata']['archetype'], dev['metadata']['archetype']);
    expect(b.writes.single.method, 'PUT');
    expect(b.writes.single.id, dev['id']);
  });

  test('post adds and returns id', () async {
    final b = FakeBridge(loadFixture());
    final id = await b.post('behavior_instance', {
      'enabled': true,
      'configuration': {},
    });
    expect(
      (await b.get('behavior_instance', id))!['type'],
      'behavior_instance',
    );
  });

  test('delete removes resource', () async {
    final rs = loadFixture();
    final id =
        rs.firstWhere((r) => r['type'] == 'behavior_instance')['id'] as String;
    final b = FakeBridge(rs);
    await b.delete('behavior_instance', id);
    expect(await b.get('behavior_instance', id), isNull);
  });

  test('failAfter throws on nth write', () async {
    final rs = loadFixture();
    final id = rs.firstWhere((r) => r['type'] == 'device')['id'] as String;
    final b = FakeBridge(rs)..failAfter(1);
    await b.put('device', id, {
      'metadata': {'name': 'a'},
    });
    expect(
      () => b.put('device', id, {
        'metadata': {'name': 'b'},
      }),
      throwsA(isA<BridgeError>()),
    );
  });

  test('getAll returns copies, not live state', () async {
    final b = FakeBridge(loadFixture());
    final all = await b.getAll();
    all.first['type'] = 'tampered';
    expect((await b.getAll()).first['type'], isNot('tampered'));
  });
}
