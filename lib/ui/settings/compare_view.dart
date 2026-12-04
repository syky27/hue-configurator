import 'package:flutter/material.dart';

import '../../core/safety/compare.dart';
import '../../core/safety/snapshot.dart';
import '../app_state.dart';
import '../common/widgets.dart';
import '../theme.dart';
import 'settings_screen.dart' show addRestoreChanges, exportSetup;

/// One side of a comparison: a backup, an imported file or the live bridge.
class Setup {
  Setup.now() : resources = null, label = 'Now (live bridge)', column = 'Now';
  Setup.backup(this.resources, this.label) : column = 'In backup';
  Setup.file(this.resources, String name)
    : label = 'File · $name',
      column = 'In file';

  /// Null for the live bridge.
  final List<Map<String, dynamic>>? resources;
  final String label;
  final String column;
}

class CompareArgs {
  CompareArgs(
    this.setups, {
    required this.from,
    required this.to,
    this.unmatchedLights = const [],
  });
  final List<Setup> setups;
  final int from;
  final int to;

  /// Lights an imported file names that this bridge does not have.
  final List<String> unmatchedLights;
}

const _groupNames = {
  DiffGroup.switches: 'Switches',
  DiffGroup.rooms: 'Rooms & zones',
  DiffGroup.scenes: 'Scenes',
  DiffGroup.motion: 'Motion',
};

/// Settings → Compare: the differences between two setups, and putting
/// ticked ones back on the bridge through the pending changes.
class CompareView extends StatefulWidget {
  const CompareView({
    super.key,
    required this.state,
    required this.args,
    required this.onBack,
    this.onImport,
  });
  final AppState state;
  final CompareArgs args;
  final VoidCallback onBack;
  final VoidCallback? onImport;

  @override
  State<CompareView> createState() => _CompareViewState();
}

class _CompareViewState extends State<CompareView> {
  late int _from = widget.args.from;
  late int _to = widget.args.to;
  DiffGroup? _filter;
  final _ticked = <String>{};
  bool _toggles = false;

  AppState get state => widget.state;
  List<Setup> get setups => widget.args.setups;
  List<Map<String, dynamic>> _res(int i) =>
      setups[i].resources ?? state.home.resources;

  static String _key(DiffRow r) =>
      '${r.group.name}|${r.what}|${r.setting}|${r.units.join(',')}';

  void _tick(List<DiffRow> rows, DiffRow r, bool on) {
    for (final x in rows) {
      if (x == r || x.units.any(r.units.contains)) {
        on ? _ticked.add(_key(x)) : _ticked.remove(_key(x));
      }
    }
  }

  bool get _canPutBack =>
      setups[_to].resources == null && setups[_from].resources != null;

  Future<void> _putBack(List<DiffRow> picked) async {
    final r = restoreSelected(_res(_from), state.home.resources, {
      for (final x in picked) ...x.units,
    }, includeToggles: _toggles);
    final n = picked.length;
    await addRestoreChanges(
      context,
      state,
      title: 'Put back $n setting${n == 1 ? '' : 's'}?',
      changes: r.changes,
      warnings: [
        ...r.warnings,
        if (widget.args.unmatchedLights.isNotEmpty)
          'Not on this bridge, skipped: ${widget.args.unmatchedLights.join(', ')}.',
      ],
    );
    if (mounted) setState(_ticked.clear);
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: state,
    builder: (context, _) {
      final all = compareSetups(_res(_from), _res(_to));
      final rows = _filter == null
          ? all
          : all.where((r) => r.group == _filter).toList();
      final picked = all.where((r) => _ticked.contains(_key(r))).toList();
      return Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(
            child: ListView(
              padding: const EdgeInsets.fromLTRB(28, 16, 28, 28),
              children: [
                Row(
                  children: [
                    TextButton.icon(
                      onPressed: widget.onBack,
                      icon: const Icon(Icons.arrow_back, size: 16),
                      label: const Text('Settings'),
                    ),
                    const SizedBox(width: 8),
                    const Text(
                      'Compare',
                      style: TextStyle(
                        fontSize: 20,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                Wrap(
                  crossAxisAlignment: WrapCrossAlignment.center,
                  spacing: 10,
                  runSpacing: 8,
                  children: [
                    const Text('From', style: TextStyle(color: C.secondary)),
                    _picker(_from, (i) => _from = i),
                    const Icon(Icons.arrow_forward, size: 16),
                    const Text('To', style: TextStyle(color: C.secondary)),
                    _picker(_to, (i) => _to = i),
                  ],
                ),
                const SizedBox(height: 14),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    _chip(null, 'All · ${all.length}'),
                    for (final g in DiffGroup.values)
                      _chip(
                        g,
                        '${g == DiffGroup.rooms ? 'Rooms' : _groupNames[g]} · ${all.where((r) => r.group == g).length}',
                      ),
                  ],
                ),
                if (widget.args.unmatchedLights.isNotEmpty) ...[
                  const SizedBox(height: 12),
                  Container(
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      color: C.warnBg,
                      borderRadius: BorderRadius.circular(8),
                      border: Border.all(color: C.warnBorder),
                    ),
                    child: Text(
                      'Lights in the file that this bridge doesn’t have are skipped: ${widget.args.unmatchedLights.join(', ')}.',
                    ),
                  ),
                ],
                const SizedBox(height: 14),
                Panel(child: _table(all, rows)),
                const SizedBox(height: 14),
                _bar(picked),
              ],
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(0, 16, 28, 16),
            child: SizedBox(width: 300, child: _side()),
          ),
        ],
      );
    },
  );

  Widget _picker(int value, void Function(int) set) => DropdownButton<int>(
    value: value,
    items: [
      for (var i = 0; i < setups.length; i++)
        DropdownMenuItem(value: i, child: Text(setups[i].label)),
    ],
    onChanged: (i) => setState(() {
      set(i!);
      _ticked.clear();
    }),
  );

  Widget _chip(DiffGroup? g, String label) {
    final on = _filter == g;
    return Material(
      color: on ? C.dark : C.panel,
      shape: StadiumBorder(side: BorderSide(color: on ? C.dark : C.control)),
      child: InkWell(
        customBorder: const StadiumBorder(),
        onTap: () => setState(() => _filter = g),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 7),
          child: Text(
            label,
            style: TextStyle(
              color: on ? Colors.white : C.ink,
              fontWeight: on ? FontWeight.w600 : FontWeight.w400,
            ),
          ),
        ),
      ),
    );
  }

  Widget _cells(
    Widget? check,
    Widget what,
    Widget setting,
    Widget from,
    Widget to, {
    Color? bg,
  }) => Container(
    color: bg,
    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
    child: Row(
      children: [
        SizedBox(width: 44, child: check),
        Expanded(flex: 3, child: what),
        Expanded(flex: 3, child: setting),
        Expanded(
          flex: 2,
          child: Align(alignment: Alignment.centerLeft, child: from),
        ),
        Expanded(flex: 3, child: to),
      ],
    ),
  );

  Widget _table(List<DiffRow> all, List<DiffRow> rows) {
    final restorable = rows.where((r) => r.units.isNotEmpty).toList();
    final allOn =
        restorable.isNotEmpty &&
        restorable.every((r) => _ticked.contains(_key(r)));
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _cells(
          Checkbox(
            value: allOn,
            onChanged: !_canPutBack || restorable.isEmpty
                ? null
                : (v) => setState(() {
                    for (final r in restorable) {
                      _tick(all, r, v!);
                    }
                  }),
          ),
          const HeadCell('What'),
          const HeadCell('Setting'),
          HeadCell(setups[_from].column),
          HeadCell(setups[_to].column),
        ),
        if (rows.isEmpty)
          const Padding(
            padding: EdgeInsets.all(16),
            child: Text(
              'No differences.',
              style: TextStyle(color: C.secondary),
            ),
          ),
        for (final g in DiffGroup.values)
          if (rows.any((r) => r.group == g)) ...[
            SectionLabel(
              _groupNames[g]!,
              padding: const EdgeInsets.fromLTRB(12, 14, 12, 6),
            ),
            for (final r in rows.where((r) => r.group == g)) _row(all, r),
          ],
      ],
    );
  }

  Widget _row(List<DiffRow> all, DiffRow r) {
    final on = _ticked.contains(_key(r));
    final to = switch (r.kind) {
      DiffKind.added => const Pill('Added', fg: C.ok, bg: C.okBg),
      DiffKind.deleted => const Pill('Deleted', fg: C.issue, bg: C.issueBg),
      DiffKind.changed => Text(r.to, overflow: TextOverflow.ellipsis),
    };
    return _cells(
      Tooltip(
        message: r.units.isEmpty ? 'Can’t be put back from here' : '',
        child: Checkbox(
          value: on,
          onChanged: !_canPutBack || r.units.isEmpty
              ? null
              : (v) => setState(() => _tick(all, r, v!)),
        ),
      ),
      Text(
        r.what,
        overflow: TextOverflow.ellipsis,
        style: const TextStyle(fontWeight: FontWeight.w500),
      ),
      Text(
        r.setting,
        overflow: TextOverflow.ellipsis,
        style: const TextStyle(color: C.secondary),
      ),
      Pill(r.from, bg: C.ground),
      Row(
        children: [
          const Text('→ '),
          Flexible(child: to),
        ],
      ),
      bg: on ? C.selected : null,
    );
  }

  Widget _bar(List<DiffRow> picked) {
    final n = picked.length;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
      decoration: BoxDecoration(
        color: C.dark,
        borderRadius: BorderRadius.circular(10),
      ),
      child: DefaultTextStyle(
        style: const TextStyle(color: Colors.white),
        child: !_canPutBack
            ? const Padding(
                padding: EdgeInsets.symmetric(vertical: 8),
                child: Text(
                  'To put settings back, compare a backup or file with Now.',
                ),
              )
            : Row(
                children: [
                  Text(
                    '$n selected',
                    style: const TextStyle(fontWeight: FontWeight.w700),
                  ),
                  const SizedBox(width: 12),
                  Checkbox(
                    value: _toggles,
                    side: const BorderSide(color: Colors.white),
                    onChanged: (v) => setState(() => _toggles = v!),
                  ),
                  const Flexible(
                    child: Text(
                      'Also switch programs and motion areas back on or off',
                    ),
                  ),
                  const Spacer(),
                  FilledButton(
                    onPressed: n == 0 ? null : () => _putBack(picked),
                    child: Text('Put back $n setting${n == 1 ? '' : 's'}…'),
                  ),
                ],
              ),
      ),
    );
  }

  Widget _side() {
    final host = state.host;
    Widget card(
      String title,
      String body,
      String small,
      String action,
      VoidCallback? onTap,
    ) => Panel(
      padding: const EdgeInsets.all(18),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(title, style: const TextStyle(fontWeight: FontWeight.w600)),
          const SizedBox(height: 8),
          Text(body),
          const SizedBox(height: 8),
          Text(small, style: const TextStyle(color: C.secondary, fontSize: 13)),
          const SizedBox(height: 12),
          OutlinedButton(onPressed: onTap, child: Text(action)),
        ],
      ),
    );
    return Column(
      children: [
        card(
          'Export your setup',
          'Saves one file: rooms, zones, scenes, switch programs and motion settings.',
          'Not in the file: the bridge key and serial numbers. Safe to share or keep in git.',
          'Export…',
          host?.saveFile == null
              ? null
              : () => exportSetup(
                  context,
                  host!,
                  Snapshot(
                    DateTime.now().toUtc(),
                    state.home.resources,
                    reason: 'Exported',
                  ),
                ),
        ),
        const SizedBox(height: 14),
        card(
          'Import a file',
          'Importing never writes anything by itself. It opens this comparison, and you tick what to put on the bridge.',
          'Lights are matched by name. Lights the file mentions that this bridge doesn’t have are listed and skipped.',
          'Choose file…',
          widget.onImport,
        ),
      ],
    );
  }
}
