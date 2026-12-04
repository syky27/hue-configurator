import 'package:flutter/material.dart';

import '../../core/changes/change_set.dart';
import '../../core/home/home.dart';
import '../app_state.dart';
import '../common/widgets.dart';
import '../theme.dart';

enum _Filter { connection, battery, updates, factory }

class DevicesScreen extends StatefulWidget {
  const DevicesScreen({super.key, required this.state});
  final AppState state;
  @override
  State<DevicesScreen> createState() => _DevicesScreenState();
}

class _DevicesScreenState extends State<DevicesScreen> {
  _Filter? _filter;
  bool _problemsFirst = true;
  String _query = '';
  String? _selected;
  Future<Map<String, dynamic>>? _sw;
  AppState get s => widget.state;

  static const _updateLabels = {
    'update_pending': 'Downloading',
    'ready_to_install': 'Ready',
    'installing': 'Installing',
    'update_available': 'Available',
    'install_failed': 'Failed',
  };

  bool _connIssue(DeviceRow d) =>
      d.connection != null && d.connection != 'connected';

  List<DeviceRow> _rows(Home h) {
    var rows = h.devices().where(
      (d) => switch (_filter) {
        _Filter.connection => _connIssue(d),
        _Filter.battery => d.battery != null,
        _Filter.updates => d.hasUpdate,
        _Filter.factory => d.factoryName,
        null => true,
      },
    );
    final q = _query.toLowerCase();
    if (q.isNotEmpty) {
      rows = rows.where(
        (d) => '${d.name} ${d.model} ${d.roomName ?? ''}'
            .toLowerCase()
            .contains(q),
      );
    }
    final list = rows.toList();
    if (_problemsFirst) {
      int rank(DeviceRow d) => d.hasProblem
          ? 0
          : d.hasUpdate
          ? 1
          : d.battery != null
          ? 2
          : 3;
      list.sort((a, b) => rank(a).compareTo(rank(b)));
    }
    return list;
  }

  @override
  Widget build(BuildContext context) {
    final h = s.preview;
    final all = h.devices();
    final rows = _rows(h);
    final sel = all.where((d) => d.id == _selected).firstOrNull;
    Widget chip(String label, _Filter? f, {bool toggleSort = false}) {
      final on = toggleSort ? _problemsFirst : _filter == f;
      return FilterChip(
        label: Text(label),
        selected: on,
        showCheckmark: false,
        selectedColor: C.dark,
        labelStyle: TextStyle(color: on ? Colors.white : C.ink),
        onSelected: (_) => setState(
          () => toggleSort
              ? _problemsFirst = !_problemsFirst
              : _filter = on ? null : f,
        ),
      );
    }

    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Expanded(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(28, 20, 28, 20),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    chip('Problems first', null, toggleSort: true),
                    chip(
                      'Connection issues · ${all.where(_connIssue).length}',
                      _Filter.connection,
                    ),
                    chip(
                      'Battery · ${all.where((d) => d.battery != null).length}',
                      _Filter.battery,
                    ),
                    chip(
                      'Updates · ${all.where((d) => d.hasUpdate).length}',
                      _Filter.updates,
                    ),
                    chip(
                      'Factory names · ${all.where((d) => d.factoryName).length}',
                      _Filter.factory,
                    ),
                    SizedBox(
                      width: 280,
                      child: TextField(
                        decoration: const InputDecoration(
                          prefixIcon: Icon(Icons.search, size: 18),
                          hintText: 'Search name, model or room',
                        ),
                        onChanged: (v) => setState(() => _query = v),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 14),
                Expanded(child: Panel(child: _table(rows))),
              ],
            ),
          ),
        ),
        if (sel != null || _filter == _Filter.updates)
          Container(
            width: 360,
            margin: const EdgeInsets.fromLTRB(0, 20, 28, 20),
            child: SidePanel(
              child: sel != null ? _details(sel, h) : _updates(all),
            ),
          ),
      ],
    );
  }

  Widget _table(List<DeviceRow> rows) {
    const w = [null, 170.0, 130.0, 90.0, 130.0, 190.0];
    Widget cell(int i, Widget c) =>
        w[i] == null ? Expanded(child: c) : SizedBox(width: w[i], child: c);
    return Column(
      children: [
        SizedBox(
          height: 40,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 14),
            child: Row(
              children: [
                cell(0, const HeadCell('Name')),
                cell(1, const HeadCell('Type')),
                cell(2, const HeadCell('Room')),
                cell(3, const HeadCell('Battery')),
                cell(4, const HeadCell('Connection')),
                cell(5, const HeadCell('Firmware')),
              ],
            ),
          ),
        ),
        Expanded(
          child: ListView.builder(
            key: const ValueKey('device-rows'),
            itemCount: rows.length,
            itemBuilder: (_, i) {
              final d = rows[i];
              final issue = _connIssue(d);
              final on = d.id == _selected;
              return Material(
                color: on
                    ? C.selected
                    : issue
                    ? C.warnBg
                    : Colors.transparent,
                child: InkWell(
                  onTap: () => setState(() => _selected = on ? null : d.id),
                  child: Container(
                    height: 44,
                    padding: const EdgeInsets.symmetric(horizontal: 14),
                    decoration: const BoxDecoration(
                      border: Border(top: BorderSide(color: C.rowBorder)),
                    ),
                    child: Row(
                      children: [
                        cell(
                          0,
                          Text(
                            d.name,
                            key: const ValueKey('device-name'),
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(fontWeight: FontWeight.w500),
                          ),
                        ),
                        cell(
                          1,
                          Text(
                            modelLabel(d.model),
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(color: C.secondary),
                          ),
                        ),
                        cell(
                          2,
                          Text(
                            d.roomName ?? '—',
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                        cell(
                          3,
                          Text(
                            d.battery == null ? '—' : '${d.battery} %',
                            style: TextStyle(
                              color: (d.battery ?? 100) <= 20 ? C.issue : C.ink,
                            ),
                          ),
                        ),
                        cell(
                          4,
                          Align(
                            alignment: Alignment.centerLeft,
                            child: d.connection == null
                                ? const Text('—')
                                : issue
                                ? const Pill(
                                    'Can’t reach',
                                    fg: C.issue,
                                    bg: C.issueBg,
                                  )
                                : const Text(
                                    'Connected',
                                    style: TextStyle(color: C.ok),
                                  ),
                          ),
                        ),
                        cell(
                          5,
                          Text(
                            d.hasUpdate
                                ? '${d.firmware} → ${_updateLabels[d.updateState] ?? d.updateState}'
                                : d.firmware,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(color: C.secondary),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              );
            },
          ),
        ),
      ],
    );
  }

  Widget _details(DeviceRow d, Home h) {
    final issue = _connIssue(d);
    final lowBattery = (d.battery ?? 100) <= 20;
    final isLight = h.lights().any((l) => l.deviceId == d.id);
    return ListView(
      padding: const EdgeInsets.all(20),
      children: [
        Row(
          children: [
            Expanded(
              child: Text(
                issue
                    ? 'CONNECTION ISSUE'
                    : lowBattery
                    ? 'LOW BATTERY'
                    : 'OK',
                style: TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w600,
                  letterSpacing: .5,
                  color: issue || lowBattery ? C.issue : C.ok,
                ),
              ),
            ),
            IconButton(
              tooltip: 'Close',
              icon: const Icon(Icons.close),
              onPressed: () => setState(() => _selected = null),
            ),
          ],
        ),
        Text(d.name, style: Theme.of(context).textTheme.titleMedium),
        const SizedBox(height: 4),
        Text(
          [
            modelLabel(d.model),
            if (d.roomName != null) d.roomName!,
            'firmware ${d.firmware}',
          ].join(' · '),
          style: const TextStyle(color: C.secondary),
        ),
        const SizedBox(height: 14),
        if (issue)
          const Text(
            'The bridge can’t reach this device. Most often it’s switched off at a regular wall switch, '
            'or too far from the nearest mains-powered Hue light.',
            style: TextStyle(height: 1.5),
          ),
        if (lowBattery) Text('Battery at ${d.battery} %. Replace it soon.'),
        if (d.hasUpdate)
          Text(
            'Firmware update: ${(_updateLabels[d.updateState] ?? d.updateState!).toLowerCase()}. '
            'Install it from the Updates list.',
          ),
        const SizedBox(height: 14),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            OutlinedButton(
              onPressed: () => _rename(d, h),
              child: const Text('Rename'),
            ),
            if (isLight)
              OutlinedButton(
                onPressed: () {
                  s.focusDeviceId = d.id;
                  s.section = Section.lights;
                },
                child: const Text('Show in Lights'),
              ),
          ],
        ),
        if (!d.isBridge) ...[
          const Divider(height: 32, color: C.rowBorder),
          Align(
            alignment: Alignment.centerLeft,
            child: OutlinedButton(
              style: OutlinedButton.styleFrom(
                foregroundColor: C.issue,
                side: const BorderSide(color: Color(0xFFE7B9A0)),
              ),
              onPressed: () => _remove(d),
              child: const Text('Remove from bridge…'),
            ),
          ),
          const SizedBox(height: 8),
          const Text(
            'Can’t be undone. You would have to pair it again with the Hue app.',
            style: TextStyle(fontSize: 12, color: C.secondary),
          ),
        ],
      ],
    );
  }

  /// Firmware updates go straight to the bridge, not through pending
  /// changes or undo: they can't be undone.
  Widget _updates(List<DeviceRow> all) {
    final ready = all.where((d) => d.updateState == 'ready_to_install').length;
    final bridge = all.where((d) => d.isBridge).firstOrNull;
    final b = s.bridge;
    final canWrite = b.writesEnabled && !b.devMode;
    _sw ??= b.softwareUpdate();
    return ListView(
      padding: const EdgeInsets.all(20),
      children: [
        const Text(
          'INSTALL UPDATES',
          style: TextStyle(
            fontSize: 12,
            fontWeight: FontWeight.w600,
            letterSpacing: .5,
            color: C.secondary,
          ),
        ),
        const SizedBox(height: 4),
        Text(
          '$ready ready to install',
          style: Theme.of(context).textTheme.titleMedium,
        ),
        const SizedBox(height: 10),
        const Text(
          'Each light goes dark for about a minute while it restarts. They update one at a time, not all at once.',
          style: TextStyle(height: 1.5),
        ),
        const SizedBox(height: 14),
        Container(
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(
            color: C.warnBg,
            border: Border.all(color: C.warnBorder),
            borderRadius: BorderRadius.circular(8),
          ),
          child: const Text(
            'Updates can’t be undone. A light that loses power mid-update finishes when it comes back. '
            'They go to the bridge straight away, not to pending changes or undo.',
            style: TextStyle(height: 1.5),
          ),
        ),
        const SizedBox(height: 14),
        Align(
          alignment: Alignment.centerLeft,
          child: FilledButton(
            onPressed: canWrite && ready > 0 ? () => _install(ready) : null,
            child: Text(
              'Install all $ready ready update${ready == 1 ? '' : 's'} now',
            ),
          ),
        ),
        FutureBuilder<Map<String, dynamic>>(
          future: _sw,
          builder: (_, snap) {
            final auto = snap.data?['autoinstall'] as Map?;
            if (auto == null) return const SizedBox();
            final at = '${auto['updatetime'] ?? ''}'.replaceFirst('T', '');
            return SwitchListTile(
              key: const ValueKey('auto-install'),
              contentPadding: EdgeInsets.zero,
              value: auto['on'] == true,
              title: const Text(
                'Let the bridge install updates automatically at night (3:00)',
              ),
              subtitle: auto['on'] == true && at != '03:00:00'
                  ? Text('Now on, at ${at.substring(0, 5)}')
                  : null,
              onChanged: canWrite ? _autoInstall : null,
            );
          },
        ),
        if (!b.writesEnabled)
          const Text(
            'Allow changes first (top right).',
            style: TextStyle(fontSize: 12, color: C.secondary),
          )
        else if (b.devMode)
          const Text(
            'Firmware updates are off in dev mode.',
            style: TextStyle(fontSize: 12, color: C.secondary),
          ),
        if (bridge != null) ...[
          const Divider(height: 32, color: C.rowBorder),
          Text(
            'Bridge ${bridge.firmware}',
            style: const TextStyle(fontWeight: FontWeight.w600),
          ),
          FutureBuilder<Map<String, dynamic>>(
            future: _sw,
            builder: (_, snap) {
              final st = snap.data?['bridge']?['state'] as String?;
              return Text(switch (st) {
                null => '',
                'noupdates' => 'Up to date.',
                'transferring' => 'Downloading an update.',
                'installing' => 'Installing an update.',
                _ =>
                  'Update ready. Installs after the devices. The bridge is offline for about 5 minutes; lights and switches keep working.',
              }, style: const TextStyle(fontSize: 12, color: C.secondary));
            },
          ),
        ],
      ],
    );
  }

  Future<void> _install(int n) async {
    final ok = await confirm(
      context,
      title: 'Install $n update${n == 1 ? '' : 's'} now?',
      body:
          'Updates can’t be undone. Each light goes dark for about a minute while it restarts; '
          'they update one at a time. The bridge installs every update that is ready. '
          'This is not a pending change and Undo can’t take it back.',
      action: 'Install now',
      danger: true,
    );
    if (!ok || !mounted) return;
    try {
      await s.bridge.installUpdates();
      if (mounted) toast(context, 'The bridge is installing $n updates.');
    } catch (e) {
      if (mounted) toast(context, '$e');
    }
    if (mounted) setState(() => _sw = null);
  }

  Future<void> _autoInstall(bool on) async {
    if (on &&
        !await confirm(
          context,
          title: 'Install updates at night?',
          body:
              'The bridge then installs updates by itself at 3:00. Updates can’t be undone, '
              'and each light goes dark for about a minute while it restarts.',
          action: 'Turn on',
        )) {
      return;
    }
    try {
      await s.bridge.setAutoInstall(on: on);
    } catch (e) {
      if (mounted) toast(context, '$e');
    }
    if (mounted) setState(() => _sw = null);
  }

  Future<void> _rename(DeviceRow d, Home h) async {
    final c = TextEditingController(text: d.name);
    final ok = await showDialog<bool>(
      context: context,
      builder: (x) => AlertDialog(
        title: const Text('Rename'),
        content: SizedBox(
          width: 380,
          child: TextField(
            key: const ValueKey('rename-field'),
            controller: c,
            autofocus: true,
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(x, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(x, true),
            child: const Text('Rename'),
          ),
        ],
      ),
    );
    final n = c.text.trim();
    if (ok == true && n.isNotEmpty && n != d.name) {
      s.addChange(
        RenameDevice(
          d.id,
          n,
          oldName: d.name,
          programId: h.programForDevice(d.id)?['id'] as String?,
        ),
      );
    }
  }

  Future<void> _remove(DeviceRow d) async {
    final ok = await confirm(
      context,
      title: 'Remove “${d.name}” from the bridge?',
      body:
          'Can’t be undone. You would have to pair it again with the Hue app, and switch programs or scenes that use it may stop working.',
      action: 'Remove',
      danger: true,
    );
    if (!ok || !mounted) return;
    if (!s.bridge.writesEnabled) {
      toast(context, 'Allow changes first (top right).');
      return;
    }
    try {
      await s.bridge.confirmedDelete('device', d.id);
      setState(() => _selected = null);
      await s.load();
    } catch (e) {
      if (mounted) toast(context, '$e');
    }
  }
}
