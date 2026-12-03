// Read-only: listens to the bridge event stream for N seconds and prints what arrives.
import 'dart:async';
import 'dart:io';

import 'package:hue_setup/core/bridge/bridge_config.dart';
import 'package:hue_setup/core/bridge/local_bridge.dart';

Future<void> main(List<String> args) async {
  final secs = int.tryParse(args.firstOrNull ?? '') ?? 10;
  final b = LocalBridge(BridgeConfig.fromFile('${Platform.environment['HOME']}/.config/hue-agentic/bridge.json'));
  var n = 0;
  final sub = b.events().listen((items) {
    n += items.length;
    stdout.writeln(items.map((e) => '${e['_event']} ${e['type']}').join(', '));
  });
  await Future<void>.delayed(Duration(seconds: secs));
  await sub.cancel();
  stdout.writeln('$n changes in $secs s');
  exit(0);
}
