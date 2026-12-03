import 'dart:convert';
import 'dart:io';

import 'package:dart_hue/domain/repos/bridge_discovery_repo.dart';
import 'package:dart_hue/domain/repos/hue_http_repo.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:path_provider/path_provider.dart';

import 'core/bridge/bridge.dart';
import 'core/bridge/bridge_config.dart';
import 'core/bridge/fake_bridge.dart';
import 'core/bridge/local_bridge.dart';
import 'core/changes/undo_history.dart';
import 'core/safety/snapshot.dart';
import 'core/safety/write_guard.dart';
import 'ui/app_state.dart';
import 'ui/pairing/pairing_screen.dart';
import 'ui/pairing/pairing_store.dart';
import 'ui/shell.dart';
import 'ui/theme.dart';

/// Flags: `--fake` runs on a built-in demo home (no bridge);
/// `--bridge-config <file>` uses a key file instead of the saved pairing.
Future<void> main(List<String> args) async {
  WidgetsFlutterBinding.ensureInitialized();
  HueHttpRepo.localOnly = true;
  HueHttpRepo.localTimeout = const Duration(seconds: 10);
  final data = (await getApplicationSupportDirectory()).path;
  runApp(HueSetupApp(args: args, dataDir: data));
}

class HueSetupApp extends StatefulWidget {
  const HueSetupApp({super.key, required this.args, required this.dataDir});
  final List<String> args;
  final String dataDir;
  @override
  State<HueSetupApp> createState() => _HueSetupAppState();
}

class _HueSetupAppState extends State<HueSetupApp> {
  AppState? _app;
  bool _needsPairing = false;
  late final _store = PairingStore(widget.dataDir);

  String? get _keyFileHint {
    final home =
        Platform.environment['HOME'] ?? Platform.environment['USERPROFILE'];
    final p = '$home/.config/hue-agentic/bridge.json';
    return home != null && File(p).existsSync() ? p : null;
  }

  @override
  void initState() {
    super.initState();
    _boot();
  }

  Future<void> _boot() async {
    final a = widget.args;
    if (a.contains('--fake')) {
      final raw = jsonDecode(
        await rootBundle.loadString('test/fixtures/home.json'),
      );
      _start(
        FakeBridge((raw['data'] as List).cast<Map<String, dynamic>>()),
        'Demo bridge',
      );
      return;
    }
    final i = a.indexOf('--bridge-config');
    final cfg = i >= 0 && i + 1 < a.length
        ? BridgeConfig.fromFile(a[i + 1])
        : await _store.load();
    if (cfg == null) {
      setState(() => _needsPairing = true);
    } else {
      _start(LocalBridge(cfg), 'Hue Bridge');
    }
  }

  void _start(Bridge inner, String label) {
    final guard = GuardedBridge(
      inner,
      takeSnapshot: () async {
        final s = await Snapshot.take(inner);
        await s.save(
          '${widget.dataDir}/snapshots/${Snapshot.fileNameFor(s.takenAt)}',
        );
      },
    );
    final app = AppState(
      bridge: guard,
      undo: UndoLog('${widget.dataDir}/undo'),
      bridgeLabel: label,
    );
    setState(() {
      _app = app;
      _needsPairing = false;
    });
    app.load().then((_) => app.listen());
  }

  Future<void> _paired(BridgeConfig c) async {
    await _store.save(c);
    _start(LocalBridge(c), 'Hue Bridge');
  }

  static Future<List<String>> _discover() async {
    final found = await BridgeDiscoveryRepo.discoverBridges(
      method: BridgeDiscoveryMethod.mdns,
    );
    return [for (final b in found) b.ipAddress];
  }

  static Future<String?> _pair(String ip) async {
    final bridge = await BridgeDiscoveryRepo.firstContact(bridgeIpAddr: ip);
    return bridge?.applicationKey;
  }

  @override
  Widget build(BuildContext context) => MaterialApp(
    title: appName,
    debugShowCheckedModeBanner: false,
    theme: appTheme(),
    home: _app != null
        ? Shell(state: _app!)
        : _needsPairing
        ? PairingScreen(
            onPaired: _paired,
            discover: _discover,
            pair: _pair,
            keyFileHint: _keyFileHint,
            loadKeyFile: BridgeConfig.fromFile,
          )
        : const Scaffold(body: Center(child: CircularProgressIndicator())),
  );
}
