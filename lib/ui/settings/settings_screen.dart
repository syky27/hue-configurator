import 'dart:async';
import 'dart:io';
import 'dart:math';

import 'package:flutter/material.dart';

import '../../core/bridge/bridge_config.dart';
import '../../core/changes/change_set.dart';
import '../../core/home/home.dart';
import '../../core/safety/compare.dart';
import '../../core/safety/restore.dart';
import '../../core/safety/snapshot.dart';
import '../app_state.dart';
import '../common/widgets.dart';
import '../pairing/pairing_screen.dart';
import '../pairing/pairing_store.dart';
import '../theme.dart';
import 'compare_view.dart';
import 'settings_host.dart';

/// Bridges (several, pair again, new address) and backups.
class SettingsScreen extends StatefulWidget {
  const SettingsScreen({super.key, required this.state});
  final AppState state;

  @override
  State<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends State<SettingsScreen> {
  AppState get state => widget.state;
  SettingsHost? get host => state.host;

  late Future<List<(String, Snapshot)>> _backups = _loadBackups();
  final _ticked = <String>{};
  final _reachable = <String, bool>{};
  final _movedTo = <String, String>{};
  SavedBridge? _pairing;
  CompareArgs? _compare;

  Future<List<(String, Snapshot)>> _loadBackups() async =>
      host == null ? const [] : Snapshot.listIn(host!.snapshotDir);

  @override
  void initState() {
    super.initState();
    _checkBridges();
  }

  /// Probes the other saved bridges; for any that does not answer, looks
  /// for its id on the local network.
  Future<void> _checkBridges() async {
    final h = host;
    if (h == null) return;
    for (final b in [...h.store.bridges]) {
      final ok = b.uid == h.inUseUid
          ? state.error == null
          : await h.probe(b).catchError((_) => false);
      if (!mounted) return;
      setState(() => _reachable[b.uid] = ok);
    }
    final lost = h.store.bridges
        .where((b) => _reachable[b.uid] == false && b.bridgeId != null)
        .toList();
    if (lost.isEmpty) return;
    List<Discovered> found;
    try {
      found = await h.discover();
    } catch (_) {
      return; // discovery is a convenience
    }
    if (!mounted) return;
    setState(() {
      for (final b in lost) {
        for (final d in found) {
          if (sameBridgeId(b.bridgeId, d.id) && d.ip != b.ip) {
            _movedTo[b.uid] = d.ip;
          }
        }
      }
    });
  }

  void _reloadBackups() {
    final f = _loadBackups();
    setState(() {
      _backups = f;
    });
  }

  @override
  Widget build(BuildContext context) {
    if (_compare != null) {
      return CompareView(
        key: ObjectKey(_compare),
        state: state,
        args: _compare!,
        onBack: () => setState(() => _compare = null),
        onImport: host?.openFile == null ? null : _import,
      );
    }
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Expanded(
          child: ListView(
            padding: const EdgeInsets.fromLTRB(28, 20, 28, 28),
            children: [
              if (host == null)
                const Text(
                  'Bridges and backups are not available in this mode.',
                  style: TextStyle(color: C.secondary),
                )
              else ...[
                _title('Bridges'),
                const SizedBox(height: 12),
                _bridges(),
                const SizedBox(height: 32),
                _backupsSection(),
              ],
            ],
          ),
        ),
        if (_pairing != null)
          Padding(
            padding: const EdgeInsets.fromLTRB(0, 20, 28, 20),
            child: SizedBox(
              width: 300,
              child: PairAgainPanel(
                key: ValueKey(_pairing!.uid),
                bridge: _pairing!,
                pairOnce: host!.pairOnce,
                onCancel: () => setState(() => _pairing = null),
                onPaired: _repaired,
              ),
            ),
          ),
      ],
    );
  }

  Widget _title(String t, [String? sub]) => Row(
    mainAxisSize: MainAxisSize.min,
    crossAxisAlignment: CrossAxisAlignment.baseline,
    textBaseline: TextBaseline.alphabetic,
    children: [
      Text(
        t,
        style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w600),
      ),
      if (sub != null) ...[
        const SizedBox(width: 10),
        Text(sub, style: const TextStyle(color: C.secondary)),
      ],
    ],
  );

  // ---- bridges ----

  Widget _bridges() => Wrap(
    spacing: 14,
    runSpacing: 14,
    children: [
      for (final b in host!.store.bridges)
        SizedBox(width: 420, child: _bridgeCard(b)),
      SizedBox(
        width: 854,
        child: Panel(
          child: InkWell(
            onTap: _addBridge,
            child: const Padding(
              padding: EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    '+ Add another bridge',
                    style: TextStyle(fontWeight: FontWeight.w600),
                  ),
                  SizedBox(height: 4),
                  Text(
                    'Searches your home network. Nothing is sent to the internet.',
                    style: TextStyle(color: C.secondary),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    ],
  );

  Widget _bridgeCard(SavedBridge b) {
    final inUse = b.uid == host!.inUseUid;
    final ok = _reachable[b.uid];
    final moved = _movedTo[b.uid];
    final id = b.bridgeId;
    final shortId = id == null
        ? null
        : id.length > 8
        ? '${id.substring(0, 4)}…${id.substring(id.length - 4)}'
        : id;
    final model = b.model ?? 'Hue Bridge';
    final line = ok == false
        ? '$model · last seen at ${b.ip}${b.lastSeen == null ? '' : ' · ${_ago(b.lastSeen!)}'}'
        : '$model · ${b.ip}${shortId == null ? '' : ' · ID $shortId'}';
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: C.panel,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(
          color: inUse ? C.accent : C.border,
          width: inUse ? 2 : 1,
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                width: 9,
                height: 9,
                decoration: BoxDecoration(
                  color: switch (ok) {
                    true => C.ok,
                    false => C.accent,
                    null => C.control,
                  },
                  shape: BoxShape.circle,
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  b.name,
                  style: const TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
              if (inUse) const Pill('In use'),
            ],
          ),
          const SizedBox(height: 8),
          Text(line, style: const TextStyle(color: C.secondary)),
          const SizedBox(height: 4),
          Text(switch (ok) {
            null => 'Checking…',
            false => 'Not reachable',
            true when inUse =>
              'Connected · live updates ${state.live ? 'on' : 'waiting'} · ${state.home.devices().length} devices',
            true => 'Reachable',
          }),
          if (moved != null) ...[
            const SizedBox(height: 10),
            Container(
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: C.warnBg,
                borderRadius: BorderRadius.circular(8),
                border: Border.all(color: C.warnBorder),
              ),
              child: Text.rich(
                TextSpan(
                  children: [
                    const TextSpan(
                      text: 'Not at its old address. ',
                      style: TextStyle(fontWeight: FontWeight.w600),
                    ),
                    const TextSpan(
                      text: 'A bridge with the same ID answers at ',
                    ),
                    TextSpan(
                      text: moved,
                      style: const TextStyle(fontWeight: FontWeight.w600),
                    ),
                    const TextSpan(
                      text: '. Your router probably gave it a new address.',
                    ),
                  ],
                ),
              ),
            ),
          ],
          const SizedBox(height: 12),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              if (moved != null)
                FilledButton(
                  onPressed: () => _useAddress(b, moved),
                  child: Text('Use $moved'),
                )
              else if (!inUse)
                FilledButton(
                  onPressed: () => host!.use(b),
                  child: const Text('Use this bridge'),
                ),
              OutlinedButton(
                onPressed: () => _rename(b),
                child: const Text('Rename'),
              ),
              OutlinedButton(
                onPressed: () => setState(() => _pairing = b),
                child: const Text('Pair again…'),
              ),
              OutlinedButton(
                onPressed: () => _forget(b),
                style: OutlinedButton.styleFrom(foregroundColor: C.accentText),
                child: const Text('Forget…'),
              ),
            ],
          ),
        ],
      ),
    );
  }

  static String _ago(DateTime t) {
    final d = DateTime.now().difference(t);
    if (d.inDays >= 1) return '${d.inDays} day${d.inDays == 1 ? '' : 's'} ago';
    if (d.inHours >= 1) return '${d.inHours} h ago';
    return 'just now';
  }

  Future<void> _useAddress(SavedBridge b, String ip) async {
    b.ip = ip;
    await host!.save();
    if (b.uid == host!.inUseUid) return host!.use(b);
    setState(() {
      _movedTo.remove(b.uid);
      _reachable.remove(b.uid);
    });
    await _checkBridges();
  }

  Future<String?> _ask(String title, String label, String action, String v) {
    final c = TextEditingController(text: v);
    return showDialog<String>(
      context: context,
      builder: (d) => AlertDialog(
        title: Text(title),
        content: SizedBox(
          width: 380,
          child: TextField(
            controller: c,
            autofocus: true,
            decoration: InputDecoration(labelText: label),
            onSubmitted: (v) => Navigator.pop(d, v),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(d),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(d, c.text),
            child: Text(action),
          ),
        ],
      ),
    );
  }

  Future<void> _rename(SavedBridge b) async {
    final name = await _ask(
      'Rename bridge',
      'Name (kept on this computer only)',
      'Rename',
      b.name,
    );
    if (name == null || name.trim().isEmpty) return;
    b.name = name.trim();
    await host!.save();
    if (mounted) setState(() {});
  }

  Future<void> _forget(SavedBridge b) async {
    final go = await confirm(
      context,
      title: 'Forget “${b.name}”?',
      body:
          'This computer forgets the bridge and its key. Nothing on the bridge changes, and its backups stay on this computer. To use it again, add it and press its link button.',
      action: 'Forget',
      danger: true,
    );
    if (!go) return;
    final h = host!;
    final wasInUse = b.uid == h.inUseUid;
    await h.store.forget(b);
    await h.save();
    if (wasInUse) return h.use(h.store.bridges.firstOrNull);
    if (mounted) setState(() {});
  }

  Future<void> _repaired(String key) async {
    final h = host!, b = _pairing!;
    // the new key works (the bridge just issued it), so the old one can go
    b.appKey = key;
    await h.save();
    if (!mounted) return;
    setState(() => _pairing = null);
    toast(context, 'Paired again with ${b.name}.');
    if (b.uid == h.inUseUid) await h.use(b);
  }

  Future<void> _addBridge() async {
    final h = host!;
    final config = await Navigator.of(context).push<BridgeConfig>(
      MaterialPageRoute(
        builder: (c) => Scaffold(
          appBar: AppBar(title: const Text('Add another bridge')),
          body: PairingScreen(
            onPaired: (cfg) => Navigator.pop(c, cfg),
            discover: () async => [for (final d in await h.discover()) d.ip],
            pair: (ip) => pollPair(h.pairOnce, ip),
          ),
        ),
      ),
    );
    if (config == null) return;
    final b = await h.store.add(config);
    await h.save();
    await h.use(b);
  }

  // ---- backups ----

  static String _when(DateTime t) {
    final l = t.toLocal(), n = DateTime.now();
    String two(int x) => x.toString().padLeft(2, '0');
    final hm = '${two(l.hour)}:${two(l.minute)}';
    if (l.year == n.year && l.month == n.month && l.day == n.day) {
      return 'Today $hm';
    }
    const m = 'Jan Feb Mar Apr May Jun Jul Aug Sep Oct Nov Dec';
    return '${l.day} ${m.split(' ')[l.month - 1]} $hm';
  }

  static String _contents(Snapshot s) {
    final h = Home(s.resources);
    return 'Rooms, zones, scenes, ${h.switches().length} switches, ${h.motionAreas().length} motion';
  }

  Widget _backupsSection() => FutureBuilder<List<(String, Snapshot)>>(
    future: _backups,
    builder: (context, snap) {
      final list = snap.data ?? const <(String, Snapshot)>[];
      final ticked = list.where((x) => _ticked.contains(x.$1)).toList();
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Wrap(
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.center,
            spacing: 12,
            runSpacing: 8,
            children: [
              _title(
                'Backups',
                'Kept on this computer · ${list.length} backup${list.length == 1 ? '' : 's'}',
              ),
              Wrap(
                spacing: 8,
                children: [
                  OutlinedButton(
                    onPressed: host!.openFile == null ? null : _import,
                    child: const Text('Import from file…'),
                  ),
                  OutlinedButton(
                    onPressed: _backUpNow,
                    child: const Text('Back up now'),
                  ),
                  FilledButton(
                    onPressed: ticked.isEmpty || ticked.length > 2
                        ? null
                        : () => _compareTicked(list, ticked),
                    child: Text(
                      ticked.length == 1
                          ? 'Compare with now'
                          : 'Compare 2 selected',
                    ),
                  ),
                ],
              ),
            ],
          ),
          const SizedBox(height: 12),
          Panel(
            child: Column(
              children: [
                _backupRow(
                  null,
                  const HeadCell('When'),
                  const HeadCell('Why'),
                  const HeadCell('What’s in it'),
                  null,
                ),
                if (snap.connectionState != ConnectionState.done)
                  const LinearProgressIndicator()
                else if (list.isEmpty)
                  const Padding(
                    padding: EdgeInsets.all(16),
                    child: Text(
                      'No backups yet. One is made each time you allow changes.',
                      style: TextStyle(color: C.secondary),
                    ),
                  ),
                for (final (path, s) in list)
                  _backupRow(
                    path,
                    Text(
                      _when(s.takenAt),
                      style: const TextStyle(fontWeight: FontWeight.w500),
                    ),
                    Text(s.reason),
                    Text(
                      _contents(s),
                      style: const TextStyle(color: C.secondary),
                    ),
                    s,
                  ),
              ],
            ),
          ),
          const SizedBox(height: 10),
          const Text(
            'Backups hold your setup, not the current light colours or which lights are on.',
            style: TextStyle(color: C.secondary, fontSize: 13),
          ),
        ],
      );
    },
  );

  Widget _backupRow(
    String? path,
    Widget when,
    Widget why,
    Widget what,
    Snapshot? s,
  ) => Container(
    color: path != null && _ticked.contains(path) ? C.selected : null,
    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
    child: Row(
      children: [
        SizedBox(
          width: 40,
          child: path == null
              ? null
              : Checkbox(
                  value: _ticked.contains(path),
                  onChanged: (v) => setState(
                    () => v! ? _ticked.add(path) : _ticked.remove(path),
                  ),
                ),
        ),
        SizedBox(width: 120, child: when),
        Expanded(flex: 2, child: why),
        const SizedBox(width: 12),
        Expanded(flex: 3, child: what),
        SizedBox(
          width: 290,
          child: s == null
              ? null
              : Row(
                  mainAxisAlignment: MainAxisAlignment.end,
                  children: [
                    OutlinedButton(
                      onPressed: () => _restore(s),
                      child: const Text('Restore…'),
                    ),
                    const SizedBox(width: 6),
                    OutlinedButton(
                      onPressed: host!.saveFile == null
                          ? null
                          : () => exportSetup(context, host!, s),
                      child: const Text('Export…'),
                    ),
                  ],
                ),
        ),
      ],
    ),
  );

  Future<void> _backUpNow() async {
    final note = await _ask(
      'Back up now',
      'Note (optional), e.g. before dial cleanup',
      'Back up',
      '',
    );
    if (note == null) return;
    try {
      final s = await Snapshot.take(
        state.bridge,
        reason: Snapshot.madeByYou(note),
      );
      await s.save('${host!.snapshotDir}/${Snapshot.fileNameFor(s.takenAt)}');
    } catch (e) {
      if (mounted) toast(context, 'Could not back up: $e');
      return;
    }
    _reloadBackups();
  }

  /// Restore with the planner's safe defaults: on/off and anything made
  /// since the backup are left alone.
  Future<void> _restore(Snapshot s) async {
    final plan = planRestore(s.resources, state.home.resources);
    await addRestoreChanges(
      context,
      state,
      title: 'Restore the backup from ${_when(s.takenAt)}?',
      changes: planChanges(plan),
      warnings: plan.warnings,
      note:
          'Programs, rooms and zones made since then are kept, and on/off of programs and motion areas stays as it is now. To pick settings one by one (scenes too), tick the backup and compare it with now.',
    );
  }

  List<Setup> _setups(List<(String, Snapshot)> list) => [
    Setup.now(),
    for (final (_, s) in list)
      Setup.backup(s.resources, '${_when(s.takenAt)} · ${s.reason}'),
  ];

  void _compareTicked(
    List<(String, Snapshot)> list,
    List<(String, Snapshot)> ticked,
  ) {
    // the list is newest first: compare the older one with the newer one (or now)
    int at((String, Snapshot) x) => list.indexOf(x) + 1;
    setState(
      () => _compare = CompareArgs(
        _setups(list),
        from: at(ticked.last),
        to: ticked.length == 2 ? at(ticked.first) : 0,
      ),
    );
  }

  Future<void> _import() async {
    final path = await host!.openFile!();
    if (path == null) return;
    Snapshot s;
    try {
      s = await Snapshot.load(path);
    } catch (e) {
      if (mounted) toast(context, 'Not a setup file: $e');
      return;
    }
    final m = matchByName(s.resources, state.home.resources);
    final list = await _backups;
    if (!mounted) return;
    final setups = _setups(list)
      ..insert(
        1,
        Setup.file(m.resources, path.split(Platform.pathSeparator).last),
      );
    setState(
      () => _compare = CompareArgs(
        setups,
        from: 1,
        to: 0,
        unmatchedLights: m.unmatchedLights,
      ),
    );
  }
}

/// Saves `s` as a setup file the user picks.
Future<void> exportSetup(
  BuildContext context,
  SettingsHost host,
  Snapshot s,
) async {
  final t = s.takenAt.toLocal();
  String two(int x) => x.toString().padLeft(2, '0');
  final path = await host.saveFile?.call(
    'hue-setup-${t.year}-${two(t.month)}-${two(t.day)}.json',
  );
  if (path == null) return;
  try {
    await File(path).writeAsString(s.exportJson());
    if (context.mounted) toast(context, 'Saved $path');
  } catch (e) {
    if (context.mounted) toast(context, 'Could not save: $e');
  }
}

/// Shows what a restore would write and adds it to the pending changes,
/// where it is applied (and can be undone) like any other change.
Future<void> addRestoreChanges(
  BuildContext context,
  AppState state, {
  required String title,
  required List<Change> changes,
  List<String> warnings = const [],
  String? note,
}) async {
  final n = changes.length;
  final go = await showDialog<bool>(
    context: context,
    builder: (c) => AlertDialog(
      title: Text(title),
      content: SizedBox(
        width: 520,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (changes.isEmpty)
                const Text('Nothing to put back: the bridge already matches.'),
              for (final ch in changes) Text('• ${ch.summary}'),
              if (warnings.isNotEmpty) ...[
                const SizedBox(height: 12),
                for (final w in warnings)
                  Text('• $w', style: const TextStyle(color: C.secondary)),
              ],
              if (note != null) ...[
                const SizedBox(height: 12),
                Text(note, style: const TextStyle(color: C.secondary)),
              ],
              const SizedBox(height: 12),
              const Text(
                'Nothing is written yet. These go to your pending changes, to review and apply.',
              ),
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(c, false),
          child: const Text('Cancel'),
        ),
        FilledButton(
          onPressed: changes.isEmpty ? null : () => Navigator.pop(c, true),
          child: Text('Add $n change${n == 1 ? '' : 's'}'),
        ),
      ],
    ),
  );
  if (go != true) return;
  changes.forEach(state.addChange);
  if (context.mounted) {
    toast(
      context,
      'Added $n change${n == 1 ? '' : 's'}. Review and apply them below.',
    );
  }
}

/// The side panel for pairing a saved bridge again: a 30-second ring while
/// the app asks the bridge for a key every 2 seconds.
class PairAgainPanel extends StatefulWidget {
  const PairAgainPanel({
    super.key,
    required this.bridge,
    required this.pairOnce,
    required this.onCancel,
    required this.onPaired,
  });
  final SavedBridge bridge;
  final Future<String?> Function(String ip) pairOnce;
  final VoidCallback onCancel;
  final void Function(String key) onPaired;

  @override
  State<PairAgainPanel> createState() => _PairAgainPanelState();
}

class _PairAgainPanelState extends State<PairAgainPanel> {
  static const _seconds = 30;
  int _left = _seconds;
  int _run = 0;
  bool _failed = false;
  Timer? _tick;

  @override
  void initState() {
    super.initState();
    _start();
  }

  void _start() {
    final run = ++_run;
    _left = _seconds;
    _failed = false;
    _tick?.cancel();
    _tick = Timer.periodic(const Duration(seconds: 1), (_) {
      if (mounted && _left > 0) setState(() => _left--);
    });
    pollPair(
      widget.pairOnce,
      widget.bridge.ip,
      cancelled: () => !mounted || run != _run,
    ).then((key) {
      if (!mounted || run != _run) return;
      _tick?.cancel();
      if (key != null) {
        widget.onPaired(key);
      } else {
        setState(() => _failed = true);
      }
    });
  }

  @override
  void dispose() {
    _run++;
    _tick?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final b = widget.bridge;
    Widget step(int n, String t) => Padding(
      padding: const EdgeInsets.only(bottom: 6),
      child: Text('$n. $t'),
    );
    return SidePanel(
      child: Padding(
        padding: const EdgeInsets.all(20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            const Text(
              'PAIR AGAIN',
              style: TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w700,
                color: C.accentText,
                letterSpacing: .5,
              ),
            ),
            const SizedBox(height: 4),
            Text(
              b.name,
              style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w600),
            ),
            Text(
              '${b.model ?? 'Hue Bridge'} · ${b.ip}',
              style: const TextStyle(color: C.secondary),
            ),
            const SizedBox(height: 20),
            Center(
              child: SizedBox(
                width: 124,
                height: 124,
                child: CustomPaint(
                  painter: _Ring(_left / _seconds),
                  child: Center(
                    child: Text(
                      '0:${_left.toString().padLeft(2, '0')}',
                      style: const TextStyle(
                        fontSize: 28,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                ),
              ),
            ),
            const SizedBox(height: 20),
            step(1, 'Go to the bridge.'),
            step(2, 'Press the round button on top.'),
            step(
              3,
              _failed
                  ? 'The button wasn’t pressed in time.'
                  : 'Waiting for the button…',
            ),
            const SizedBox(height: 10),
            const Text(
              'The old key stays until the new one works, so cancelling changes nothing.',
              style: TextStyle(color: C.secondary, fontSize: 13),
            ),
            const SizedBox(height: 14),
            Row(
              children: [
                OutlinedButton(
                  onPressed: () {
                    _run++;
                    _tick?.cancel();
                    widget.onCancel();
                  },
                  child: const Text('Cancel'),
                ),
                if (_failed) ...[
                  const SizedBox(width: 8),
                  FilledButton(
                    onPressed: () => setState(_start),
                    child: const Text('Try again'),
                  ),
                ],
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _Ring extends CustomPainter {
  _Ring(this.fraction);
  final double fraction;
  @override
  void paint(Canvas canvas, Size size) {
    final r = Rect.fromLTWH(5, 5, size.width - 10, size.height - 10);
    final p = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 8
      ..strokeCap = StrokeCap.round;
    canvas.drawArc(r, 0, 2 * pi, false, p..color = C.rowBorder);
    canvas.drawArc(r, -pi / 2, 2 * pi * fraction, false, p..color = C.accent);
  }

  @override
  bool shouldRepaint(_Ring old) => old.fraction != fraction;
}
