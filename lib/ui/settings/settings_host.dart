import 'package:flutter/foundation.dart';

import '../../core/home/home.dart';
import '../pairing/pairing_store.dart';

/// A bridge found on the local network: its address and the id it announces.
typedef Discovered = ({String ip, String id});

/// What Settings needs from the app around it: the saved bridges, where this
/// bridge's backups live, and the network and file actions. Every one is a
/// function so tests never touch the network or open dialogs.
class SettingsHost extends ChangeNotifier {
  SettingsHost({
    required this.store,
    required this.dir,
    required this.inUseUid,
    required this.discover,
    required this.pairOnce,
    required this.probe,
    required this.use,
    this.saveFile,
    this.openFile,
  });

  final PairingStore store;

  /// This bridge's folder: `snapshots/` and `undo/`.
  final String dir;
  String get snapshotDir => '$dir/snapshots';

  /// The saved bridge the app is running against; null in demo mode or with
  /// `--bridge-config`.
  final String? inUseUid;

  /// Local (mDNS) discovery only.
  final Future<List<Discovered>> Function() discover;

  /// One pairing attempt: the new key, or null while the link button has not
  /// been pressed.
  final Future<String?> Function(String ip) pairOnce;

  /// Whether the bridge answers with its saved key.
  final Future<bool> Function(SavedBridge b) probe;

  /// Restarts the app against `b` (null: no bridge left, pair one).
  final Future<void> Function(SavedBridge? b) use;

  /// Asks where to save a file; null if cancelled.
  final Future<String?> Function(String suggestedName)? saveFile;

  /// Asks for a file to open; null if cancelled.
  final Future<String?> Function()? openFile;

  Future<void> save() async {
    await store.save();
    notifyListeners();
  }

  /// Remembers the bridge id, model and time of a working connection.
  Future<void> learn(Home h) async {
    final b = store.bridges.where((x) => x.uid == inUseUid).firstOrNull;
    if (b == null) return;
    final br = h.ofType('bridge').firstOrNull;
    final dev = h.byId(br?['owner']?['rid'] as String? ?? '');
    b.bridgeId = br?['bridge_id'] as String? ?? b.bridgeId;
    b.model = dev?['product_data']?['product_name'] as String? ?? b.model;
    b.lastSeen = DateTime.now();
    await save();
  }
}

/// Whether an announced id is this bridge's. mDNS may give a shorter id.
bool sameBridgeId(String? saved, String found) {
  if (saved == null || found.isEmpty) return false;
  final a = saved.toLowerCase(), b = found.toLowerCase();
  return a == b || a.endsWith(b);
}

/// Asks for a key every 2 seconds for up to 30 seconds (the link button's
/// window). Stops early when `cancelled` returns true.
Future<String?> pollPair(
  Future<String?> Function(String ip) pairOnce,
  String ip, {
  bool Function()? cancelled,
}) async {
  for (var i = 0; i < 15; i++) {
    if (cancelled?.call() ?? false) return null;
    final key = await pairOnce(ip).catchError((_) => null);
    if (key != null) return key;
    await Future<void>.delayed(const Duration(seconds: 2));
  }
  return null;
}
