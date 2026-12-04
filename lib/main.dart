import 'dart:convert';
import 'dart:io';

import 'package:dart_hue/domain/repos/bridge_discovery_repo.dart';
import 'package:dart_hue/domain/repos/hue_http_repo.dart';
import 'package:file_selector/file_selector.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:path_provider/path_provider.dart';

import 'core/bridge/bridge.dart';
import 'core/bridge/bridge_config.dart';
import 'core/bridge/fake_bridge.dart';
import 'core/bridge/local_bridge.dart';
import 'core/data_dir.dart';
import 'core/changes/undo_history.dart';
import 'core/safety/snapshot.dart';
import 'core/safety/write_guard.dart';
import 'ui/app_state.dart';
import 'ui/pairing/pairing_screen.dart';
import 'ui/pairing/pairing_store.dart';
import 'ui/settings/settings_host.dart';
import 'ui/shell.dart';
import 'ui/theme.dart';

/// Flags: `--fake` runs on a built-in demo home (no bridge);
/// `--bridge-config <file>` uses a key file instead of the saved pairing.
Future<void> main(List<String> args) async {
  WidgetsFlutterBinding.ensureInitialized();
  HueHttpRepo.localOnly = true;
  HueHttpRepo.localTimeout = const Duration(seconds: 10);
  final data = (await getApplicationSupportDirectory()).path;
  // the app id was io.github.syky27.* before 1.0; keep the pairing and backups
  if (Platform.isMacOS || Platform.isLinux) {
    await adoptOldData(
      data,
      '${File(data).parent.path}/${Platform.isMacOS ? 'io.github.syky27.hueSetup' : 'io.github.syky27.hue_setup'}',
    );
  }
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
    await _store.load();
    if (a.contains('--fake')) {
      final raw = jsonDecode(
        await rootBundle.loadString('test/fixtures/home.json'),
      );
      _start(
        FakeBridge((raw['data'] as List).cast<Map<String, dynamic>>()),
        'Demo bridge',
        dir: '${widget.dataDir}/bridges/demo',
      );
      return;
    }
    final i = a.indexOf('--bridge-config');
    if (i >= 0 && i + 1 < a.length) {
      final cfg = BridgeConfig.fromFile(a[i + 1]);
      final saved = _store.bridges.where((b) => b.ip == cfg.ip).firstOrNull;
      _start(
        LocalBridge(cfg),
        saved?.name ?? 'Hue Bridge',
        dir: saved == null ? widget.dataDir : _store.dirFor(saved),
        uid: saved?.uid,
      );
      return;
    }
    await _use(_store.inUse);
  }

  /// Runs the app against `b`, or shows pairing when there is none.
  Future<void> _use(SavedBridge? b) async {
    if (b == null) {
      final old = _app;
      setState(() {
        _app = null;
        _needsPairing = true;
      });
      old?.dispose();
      return;
    }
    _store.current = b.uid;
    await _store.save();
    _start(LocalBridge(b.config), b.name, dir: _store.dirFor(b), uid: b.uid);
  }

  /// `dir` holds this bridge's backups and undo history.
  void _start(Bridge inner, String label, {required String dir, String? uid}) {
    final snapshots = '$dir/snapshots';
    final guard = GuardedBridge(
      inner,
      takeSnapshot: () async {
        final s = await Snapshot.take(inner);
        await s.save('$snapshots/${Snapshot.fileNameFor(s.takenAt)}');
      },
    );
    final host = SettingsHost(
      store: _store,
      dir: dir,
      inUseUid: uid,
      discover: _discoverIds,
      pairOnce: _pairOnce,
      probe: _probe,
      use: _use,
      saveFile: _saveFile,
      openFile: _openFile,
    );
    final app = AppState(
      bridge: guard,
      undo: UndoLog('$dir/undo'),
      bridgeLabel: label,
      host: host,
    );
    final old = _app;
    setState(() {
      _app = app;
      _needsPairing = false;
    });
    // after the frame, so the old screens have let go of it
    WidgetsBinding.instance.addPostFrameCallback((_) => old?.dispose());
    app.load().then((_) async {
      app.listen();
      if (app.error != null) return;
      await host.learn(app.home);
      if ((await Snapshot.listIn(snapshots)).isEmpty) {
        final s = await Snapshot.take(inner, reason: Snapshot.firstConnection);
        await s.save('$snapshots/${Snapshot.fileNameFor(s.takenAt)}');
      }
    });
  }

  Future<void> _paired(BridgeConfig c) async {
    await _use(await _store.add(c));
  }

  /// mDNS only: the default discovery method asks discovery.meethue.com,
  /// and this app never talks to the internet.
  static Future<List<Discovered>> _discoverIds() async {
    final found = await BridgeDiscoveryRepo.discoverBridges(
      method: BridgeDiscoveryMethod.mdns,
    );
    return [
      for (final b in found) (ip: b.ipAddress, id: b.rawIdFromMdns ?? ''),
    ];
  }

  static Future<List<String>> _discover() async => [
    for (final d in await _discoverIds()) d.ip,
  ];

  /// One try (about a second); null while the link button isn't pressed.
  static Future<String?> _pairOnce(String ip) async {
    final bridge = await BridgeDiscoveryRepo.firstContact(
      bridgeIpAddr: ip,
      controller: DiscoveryTimeoutController(timeoutSeconds: 1),
    );
    return bridge?.applicationKey;
  }

  static Future<bool> _probe(SavedBridge b) async {
    try {
      await LocalBridge(b.config).getAll().timeout(const Duration(seconds: 5));
      return true;
    } catch (_) {
      return false;
    }
  }

  static const _json = XTypeGroup(label: 'JSON', extensions: ['json']);

  static Future<String?> _saveFile(String name) async => (await getSaveLocation(
    suggestedName: name,
    acceptedTypeGroups: const [_json],
  ))?.path;

  static Future<String?> _openFile() async =>
      (await openFile(acceptedTypeGroups: const [_json]))?.path;

  @override
  Widget build(BuildContext context) => MaterialApp(
    title: appName,
    debugShowCheckedModeBanner: false,
    theme: appTheme(),
    home: _app != null
        ? Shell(key: ObjectKey(_app), state: _app!)
        : _needsPairing
        ? PairingScreen(
            onPaired: _paired,
            discover: _discover,
            pair: (ip) => pollPair(_pairOnce, ip),
            keyFileHint: _keyFileHint,
            loadKeyFile: BridgeConfig.fromFile,
          )
        : const Scaffold(body: Center(child: CircularProgressIndicator())),
  );
}
