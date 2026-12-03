import 'dart:io';

import 'package:args/args.dart';

import '../bridge/bridge.dart';
import '../bridge/bridge_config.dart';
import '../bridge/local_bridge.dart';
import 'restore.dart';
import 'snapshot.dart';

/// `restore --snapshot <file> [--bridge-config <file>] [--apply] [--yes]`.
/// Without `--apply` it only prints what would change. Returns the exit code.
Future<int> runRestore(
  List<String> argv, {
  Bridge? bridge,
  StringSink? out,
  String? Function()? readLine,
}) async {
  final o = out ?? stdout;
  final home = Platform.environment['HOME'] ?? '.';
  final a =
      (ArgParser()
            ..addOption('snapshot', mandatory: true)
            ..addOption(
              'bridge-config',
              defaultsTo: '$home/.config/hue-agentic/bridge.json',
            )
            ..addFlag('apply', negatable: false)
            ..addFlag('yes', negatable: false)
            ..addFlag(
              'delete-new',
              negatable: false,
              help:
                  'Also delete programs, rooms and zones created after the snapshot',
            )
            ..addFlag(
              'include-toggles',
              negatable: false,
              help: 'Also restore on/off of programs and motion areas',
            ))
          .parse(argv);
  final b =
      bridge ??
      LocalBridge(BridgeConfig.fromFile(a['bridge-config'] as String));
  final snap = await Snapshot.load(a['snapshot'] as String);
  final plan = planRestore(
    snap.resources,
    await b.getAll(),
    deleteNew: a['delete-new'] as bool,
    includeToggles: a['include-toggles'] as bool,
  );
  final n = plan.steps.length;
  o.writeln(
    'Snapshot from ${snap.takenAt.toLocal()}: $n change${n == 1 ? '' : 's'} to restore.',
  );
  for (final s in plan.steps) {
    o.writeln('  - ${s.summary}');
  }
  for (final w in plan.warnings) {
    o.writeln('  ! $w');
  }
  if (!(a['apply'] as bool) || n == 0) return 0;
  if (!(a['yes'] as bool)) {
    o.write('Apply $n change${n == 1 ? '' : 's'}? [y/N] ');
    final answer = (readLine ?? stdin.readLineSync)()?.trim().toLowerCase();
    if (answer != 'y' && answer != 'yes') {
      o.writeln('Nothing written.');
      return 0;
    }
  }
  final failures = await applyRestore(plan, b);
  for (final f in failures) {
    o.writeln('  FAILED: $f');
  }
  o.writeln('${n - failures.length} of $n written.');
  return failures.isEmpty ? 0 : 1;
}
