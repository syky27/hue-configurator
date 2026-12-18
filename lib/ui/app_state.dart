import 'dart:async';

import 'package:flutter/foundation.dart';

import '../core/changes/change_set.dart';
import '../core/changes/undo_history.dart';
import '../core/home/home.dart';
import '../core/safety/write_guard.dart';
import 'settings/settings_host.dart';

enum Section { lights, switches, motion, scenes, schedules, devices, settings }

/// Everything the screens share: the bridge, the current home, pending
/// changes and undo history.
class AppState extends ChangeNotifier {
  AppState({
    required this.bridge,
    required this.undo,
    this.bridgeLabel = 'Hue Bridge',
    this.host,
  }) {
    bridge.onChange = notifyListeners;
    changes.onChange = notifyListeners;
  }

  final GuardedBridge bridge;
  final UndoLog undo;
  final String bridgeLabel;

  /// Saved bridges, backups and file dialogs for Settings; null in tests
  /// that don't need them.
  final SettingsHost? host;
  final changes = ChangeSet();
  Home home = Home(const []);

  /// The owner agreed this session that trying a switch changes real lights.
  bool tryConfirmed = false;
  bool loading = true;
  String? error;
  bool live = false;
  Home? _editedFrom;
  StreamSubscription<List<Map<String, dynamic>>>? _sub;

  Section _section = Section.lights;
  Section get section => _section;
  set section(Section s) {
    _section = s;
    notifyListeners();
  }

  /// Device to highlight when switching to the Lights screen ("Show in Lights").
  String? focusDeviceId;

  Future<void> load() async {
    try {
      home = Home(await bridge.getAll());
      error = null;
    } catch (e) {
      error = '$e';
    }
    loading = false;
    notifyListeners();
  }

  void listen() {
    _sub ??= bridge.events().listen((items) {
      home = home.apply(items);
      live = true;
      notifyListeners();
    });
  }

  /// Adds a pending change. The home as it was when the first change was
  /// made is kept, so apply can tell if the bridge changed meanwhile.
  void addChange(Change c) {
    if (changes.pending.isEmpty) _editedFrom = home;
    if (c is WriteProgram && c.programId == null) {
      // only one new program per switch or motion area
      String? owner(Map cfg) =>
          (cfg['device']?['rid'] ?? cfg['source']?['rid']) as String?;
      final who = owner(c.configuration);
      changes.pending.removeWhere(
        (p) =>
            p is WriteProgram &&
            p.programId == null &&
            owner(p.configuration) == who,
      );
    }
    changes.add(c);
  }

  /// Keeps the pending changes but checks them against the bridge as it is
  /// now (after a "changed since you edited it" warning).
  Future<void> rebase() async {
    await load();
    _editedFrom = home;
  }

  void discardChanges() {
    changes.discard();
    _editedFrom = null;
  }

  /// Home with pending changes applied, for showing them before they are written.
  Home get preview {
    var h = home;
    for (final (_, o) in changes.plan(home)) {
      if (o.method == 'PUT') {
        h = h.apply([
          {...o.body, 'id': o.id, 'type': o.type, '_event': 'update'},
        ]);
      } else if (o.ref != null) {
        // a pending new scene, so programs that use it show its name
        h = h.apply([
          {...o.body, 'id': o.ref, 'type': o.type, '_event': 'add'},
        ]);
      }
    }
    return h;
  }

  Future<ApplyResult> applyChanges({
    void Function(String)? onSwitchWait,
  }) async {
    final r = await changes.apply(
      bridge,
      _editedFrom ?? home,
      undo,
      onSwitchWait: onSwitchWait,
    );
    if (changes.pending.isEmpty) _editedFrom = null;
    await load();
    return r;
  }

  Future<List<String>> applyUndo(String id, UndoPlan plan) async {
    final f = await undo.applyUndo(id, plan, bridge);
    await load();
    return f;
  }

  @override
  void dispose() {
    _sub?.cancel();
    super.dispose();
  }
}
