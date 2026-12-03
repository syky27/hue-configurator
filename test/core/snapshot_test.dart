import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:hue_setup/core/bridge/fake_bridge.dart';
import 'package:hue_setup/core/safety/snapshot.dart';

import '../support/fixture.dart';

void main() {
  final dir = Directory.systemTemp.createTempSync('snap');

  test('save and load round trip', () async {
    final s = Snapshot(DateTime.utc(2026, 12, 3, 14, 2), loadFixture());
    await s.save('${dir.path}/a.json');
    final back = await Snapshot.load('${dir.path}/a.json');
    expect(back.takenAt, s.takenAt);
    expect(back.resources.length, 438);
  });

  test('saved file is private to the user', () async {
    final s = Snapshot(DateTime.now(), loadFixture());
    await s.save('${dir.path}/p.json');
    final mode = File('${dir.path}/p.json').statSync().mode & 0x1ff;
    expect(mode, 0x180); // 0600
  });

  test('loads raw bridge response format', () async {
    File(
      '${dir.path}/raw.json',
    ).writeAsStringSync(jsonEncode({'errors': [], 'data': loadFixture()}));
    final s = await Snapshot.load('${dir.path}/raw.json');
    expect(s.resources.length, 438);
  });

  test('take reads every resource from bridge', () async {
    final s = await Snapshot.take(FakeBridge(loadFixture()));
    expect(s.resources.length, 438);
    expect(
      s.find(
        'device',
        s.resources.firstWhere((r) => r['type'] == 'device')['id'],
      ),
      isNotNull,
    );
  });
}
