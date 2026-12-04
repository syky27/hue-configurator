import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:hue_setup/core/data_dir.dart';

import '../support/fixture.dart';

void main() {
  late Directory root;
  setUp(() async => root = await createTempDir());

  File f(String rel) => File('${root.path}/$rel');

  test('copies the old folder when the new one has no pairing yet', () async {
    f('old/bridges.json').createSync(recursive: true);
    f('old/bridges.json').writeAsStringSync('{"a":1}');
    f('old/bridges/b1/undo/1.json').createSync(recursive: true);
    f('new/some-cache').createSync(recursive: true);
    expect(await adoptOldData('${root.path}/new', '${root.path}/old'), isTrue);
    expect(f('new/bridges.json').readAsStringSync(), '{"a":1}');
    expect(f('new/bridges/b1/undo/1.json').existsSync(), isTrue);
    expect(f('old/bridges.json').existsSync(), isTrue, reason: 'old kept');
  });

  test('leaves a new folder that already has a pairing alone', () async {
    f('old/bridges.json').createSync(recursive: true);
    f('old/bridges.json').writeAsStringSync('old');
    f('new/bridges.json').createSync(recursive: true);
    f('new/bridges.json').writeAsStringSync('new');
    expect(await adoptOldData('${root.path}/new', '${root.path}/old'), isFalse);
    expect(f('new/bridges.json').readAsStringSync(), 'new');
  });

  test('does nothing without an old folder', () async {
    expect(await adoptOldData('${root.path}/new', '${root.path}/old'), isFalse);
  });
}
