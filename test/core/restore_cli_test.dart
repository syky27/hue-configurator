import 'package:flutter_test/flutter_test.dart';
import 'package:hue_setup/core/bridge/fake_bridge.dart';
import 'package:hue_setup/core/safety/restore.dart';
import 'package:hue_setup/core/safety/restore_cli.dart';
import 'package:hue_setup/core/safety/snapshot.dart';

import '../support/fixture.dart';

void main() {
  late String snapPath;
  late FakeBridge fake;
  setUpAll(() async {
    snapPath = '${(await createTempDir()).path}/s.json';
    await Snapshot(DateTime.now(), loadFixture()).save(snapPath);
  });
  setUp(() {
    final live = loadFixture();
    findNamed(live, 'device', 'Hue wall switch module 10')['metadata']['name'] =
        'Changed';
    fake = FakeBridge(live);
  });

  test('dry run prints plan and writes nothing', () async {
    final out = StringBuffer();
    final code = await runRestore(
      ['--snapshot', snapPath],
      bridge: fake,
      out: out,
      readLine: () => 'y',
    );
    expect(code, 0);
    expect(out.toString(), contains('1 change'));
    expect(out.toString(), contains('Hue wall switch module 10'));
    expect(fake.writes, isEmpty);
  });

  test('apply asks and does nothing on no', () async {
    final out = StringBuffer();
    await runRestore(
      ['--snapshot', snapPath, '--apply'],
      bridge: fake,
      out: out,
      readLine: () => 'n',
    );
    expect(fake.writes, isEmpty);
    expect(out.toString(), contains('Apply 1 change? [y/N]'));
  });

  test('apply restores fake bridge to snapshot', () async {
    final code = await runRestore(
      ['--snapshot', snapPath, '--apply'],
      bridge: fake,
      out: StringBuffer(),
      readLine: () => 'y',
    );
    expect(code, 0);
    expect(planRestore(loadFixture(), await fake.getAll()).steps, isEmpty);
  });

  test('failed step gives exit code 1', () async {
    fake.failAfter(0);
    final code = await runRestore(
      ['--snapshot', snapPath, '--apply', '--yes'],
      bridge: fake,
      out: StringBuffer(),
    );
    expect(code, 1);
  });

  test('rooms added since the snapshot are kept unless --delete-new', () async {
    final live = loadFixture()
      ..add({
        'id': 'office',
        'type': 'room',
        'metadata': {'name': 'Office'},
        'children': [],
      });
    final b = FakeBridge(live);
    final out = StringBuffer();
    await runRestore(['--snapshot', snapPath], bridge: b, out: out);
    expect(out.toString(), contains('0 changes'));
    final out2 = StringBuffer();
    await runRestore(
      ['--snapshot', snapPath, '--delete-new'],
      bridge: b,
      out: out2,
    );
    expect(out2.toString(), contains('Delete room'));
  });
}
