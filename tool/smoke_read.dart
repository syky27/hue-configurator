// Read-only check against the live bridge: GET only, prints resource counts.
// Usage: dart run tool/smoke_read.dart [bridge-config.json]
import 'dart:io';

import 'package:hue_setup/core/bridge/bridge_config.dart';
import 'package:hue_setup/core/bridge/local_bridge.dart';

Future<void> main(List<String> args) async {
  final path = args.isNotEmpty ? args[0] : '${Platform.environment['HOME']}/.config/hue-agentic/bridge.json';
  final all = await LocalBridge(BridgeConfig.fromFile(path)).getAll();
  final counts = <String, int>{};
  for (final r in all) {
    counts.update(r['type'] as String, (v) => v + 1, ifAbsent: () => 1);
  }
  stdout.writeln('${all.length} resources: $counts');
  exit(0);
}
