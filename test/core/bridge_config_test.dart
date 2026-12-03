import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:hue_setup/core/bridge/bridge_config.dart';

void main() {
  test('reads ip and key from json file, accepting username as key name', () {
    final f = File('${Directory.systemTemp.createTempSync().path}/b.json')
      ..writeAsStringSync('{"ip":"10.0.0.2","username":"k"}');
    final c = BridgeConfig.fromFile(f.path);
    expect(c.ip, '10.0.0.2');
    expect(c.appKey, 'k');
    expect(c.toString(), isNot(contains('k"')));
  });
}
