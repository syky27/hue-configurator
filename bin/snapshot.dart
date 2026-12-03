// Saves the whole bridge state (read-only).
// Usage: dart run bin/snapshot.dart [--bridge-config <file>] [--out <dir>]
import 'dart:io';

import 'package:args/args.dart';
import 'package:hue_setup/core/bridge/bridge_config.dart';
import 'package:hue_setup/core/bridge/local_bridge.dart';
import 'package:hue_setup/core/safety/snapshot.dart';

Future<void> main(List<String> argv) async {
  final home = Platform.environment['HOME'] ?? '.';
  final a = (ArgParser()
        ..addOption('bridge-config', defaultsTo: '$home/.config/hue-agentic/bridge.json')
        ..addOption('out', defaultsTo: '$home/.config/hue-agentic/backups'))
      .parse(argv);
  final s = await Snapshot.take(LocalBridge(BridgeConfig.fromFile(a['bridge-config'])));
  final path = '${a['out']}/${Snapshot.fileNameFor(s.takenAt)}';
  await s.save(path);
  stdout.writeln('${s.resources.length} resources saved to $path');
  exit(0);
}
