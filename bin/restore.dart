// Puts the bridge back to a snapshot. Dry run unless --apply.
// Usage: dart run bin/restore.dart --snapshot <file> [--bridge-config <file>] [--apply] [--yes]
import 'dart:io';

import 'package:hue_setup/core/safety/restore_cli.dart';

Future<void> main(List<String> argv) async => exit(await runRestore(argv));
