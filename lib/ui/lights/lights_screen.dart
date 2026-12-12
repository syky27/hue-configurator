import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../core/changes/change_set.dart';
import '../../core/home/home.dart';
import '../../core/home/power_on.dart';
import '../app_state.dart';
import '../common/light_picker.dart';
import '../common/widgets.dart';
import '../theme.dart';
import 'power_on_dialog.dart';
import 'rooms.dart';

class LightsScreen extends StatefulWidget {
  const LightsScreen({super.key, required this.state});
  final AppState state;
  @override
  State<LightsScreen> createState() => _LightsScreenState();
}

class _LightsScreenState extends State<LightsScreen> {
  String? _group; // null = all lights
  final _selected = <String>{};
  int? _anchor;
  String? _editing;
  final _edit = TextEditingController();

  AppState get s => widget.state;

  @override
  void initState() {
    super.initState();
    final focus = s.focusDeviceId;
    if (focus != null) {
      _group = s.home.roomOfDevice(focus);
      _selected.add(focus);
      s.focusDeviceId = null;
    }
  }

  List<LightRow> _rows(Home h) {
    final all = h.lights();
    if (_group == null) return all;
    final g = h.byId(_group!);
    if (g == null) return all;
    return g['type'] == 'zone'
        ? all.where((l) => l.zoneIds.contains(_group)).toList()
        : all.where((l) => l.roomId == _group).toList();
  }

  void _toggle(List<LightRow> rows, int i, bool on) {
    setState(() {
      if (HardwareKeyboard.instance.isShiftPressed && _anchor != null) {
        final (a, b) = _anchor! < i ? (_anchor!, i) : (i, _anchor!);
        for (var k = a; k <= b; k++) {
          _selected.add(rows[k].deviceId);
        }
      } else if (on) {
        _selected.add(rows[i].deviceId);
      } else {
        _selected.remove(rows[i].deviceId);
      }
      _anchor = i;
    });
  }

  void _startEdit(LightRow l) => setState(() {
    _editing = l.deviceId;
    _edit.text = l.name;
    _edit.selection = TextSelection(baseOffset: 0, extentOffset: l.name.length);
  });

  void _commit(List<LightRow> rows, LightRow l, {bool next = true}) {
    final name = _edit.text.trim();
    if (name.isNotEmpty && name != l.name) {
      s.addChange(RenameDevice(l.deviceId, name, oldName: l.name));
    }
    final i = rows.indexWhere((r) => r.deviceId == l.deviceId);
    if (next && i >= 0 && i + 1 < rows.length) {
      _startEdit(rows[i + 1]);
    } else {
      setState(() => _editing = null);
    }
  }

  Future<void> _powerOn(List<LightRow> selected, {LightRow? single}) async {
    final changes = await pickPowerOn(
      context,
      s.home,
      s.preview,
      selected,
      single: single,
    );
    if (!mounted || changes == null) return;
    changes.forEach(s.addChange);
  }

  Future<void> _blink(LightRow l) async {
    try {
      await s.bridge.put('light', l.lightId, {
        'identify': {'action': 'identify'},
      });
    } catch (e) {
      if (mounted) toast(context, '$e');
    }
  }

  Future<void> _renameInSequence(List<LightRow> picked) async {
    final base = TextEditingController(),
        start = TextEditingController(text: '1');
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: const Text('Rename in sequence'),
        content: SizedBox(
          width: 380,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextField(
                key: const ValueKey('seq-base'),
                controller: base,
                autofocus: true,
                decoration: const InputDecoration(
                  labelText: 'Name, e.g. Kitchen spot',
                ),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: start,
                keyboardType: TextInputType.number,
                decoration: const InputDecoration(labelText: 'Start at'),
              ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(c, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(c, true),
            child: Text('Rename ${picked.length}'),
          ),
        ],
      ),
    );
    if (ok != true || base.text.trim().isEmpty) return;
    var n = int.tryParse(start.text) ?? 1;
    for (final l in picked) {
      s.addChange(
        RenameDevice(l.deviceId, '${base.text.trim()} ${n++}', oldName: l.name),
      );
    }
  }

  Future<void> _newGroup() async {
    final name = TextEditingController();
    var type = 'room';
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => StatefulBuilder(
        builder: (c, set) => AlertDialog(
          title: const Text('New room or zone'),
          content: SizedBox(
            width: 380,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                SegmentedButton<String>(
                  segments: const [
                    ButtonSegment(value: 'room', label: Text('Room')),
                    ButtonSegment(value: 'zone', label: Text('Zone')),
                  ],
                  selected: {type},
                  onSelectionChanged: (v) => set(() => type = v.first),
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: name,
                  autofocus: true,
                  decoration: const InputDecoration(labelText: 'Name'),
                ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(c, false),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(c, true),
              child: const Text('Add'),
            ),
          ],
        ),
      ),
    );
    if (ok == true && name.text.trim().isNotEmpty) {
      s.addChange(CreateGroup(type, name.text.trim()));
    }
  }

  Future<void> _deleteGroup(Home h, String id) async {
    final cs = await askDeleteGroup(context, h, id);
    if (cs == null) return;
    cs.forEach(s.addChange);
    if (_group == id) setState(() => _group = null);
  }

  Future<void> _renameGroup(Home h, String id) async {
    final g = h.byId(id)!;
    final old = h.nameOf(id);
    final name = TextEditingController(text: old);
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: Text('Rename ${g['type']}'),
        content: SizedBox(
          width: 380,
          child: TextField(controller: name, autofocus: true),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(c, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(c, true),
            child: const Text('Rename'),
          ),
        ],
      ),
    );
    final n = name.text.trim();
    if (ok == true && n.isNotEmpty && n != old) {
      s.addChange(
        UpdateResource(g['type'] as String, id, {
          'metadata': {'name': n},
        }, 'Rename ${g['type']} “$old” → “$n”'),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final h = s.preview;
    final rows = _rows(h);
    final picked = rows.where((l) => _selected.contains(l.deviceId)).toList();
    final factory = rows
        .where(
          (l) =>
              RegExp('^${RegExp.escape(l.model)}( \\d+)?\$').hasMatch(l.name),
        )
        .length;
    final groupName = _group == null ? 'All lights' : h.nameOf(_group!);
    final isZone = _group != null && h.byId(_group!)?['type'] == 'zone';

    return Row(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _groupsPane(h),
        Expanded(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(28, 20, 28, 12),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  crossAxisAlignment: CrossAxisAlignment.center,
                  children: [
                    Text(
                      groupName,
                      style: Theme.of(context).textTheme.titleMedium,
                    ),
                    if (_group != null)
                      IconButton(
                        tooltip: 'Rename',
                        icon: const Icon(
                          Icons.edit_outlined,
                          size: 18,
                          color: C.secondary,
                        ),
                        onPressed: () => _renameGroup(h, _group!),
                      ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        '${rows.length} light${rows.length == 1 ? '' : 's'}${factory == 0
                            ? ''
                            : factory == rows.length
                            ? ' · all still have factory names'
                            : ' · $factory still have factory names'}',
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(color: C.secondary),
                      ),
                    ),
                    if (_group != null &&
                        h.byId(_group!)?['type'] != 'bridge_home')
                      OutlinedButton(
                        onPressed: () async {
                          final add = await pickLightsFor(context, h, _group!);
                          if (add != null) addLightsToGroup(s, h, _group!, add);
                        },
                        child: const Text('+ Add lights…'),
                      ),
                    if (h.byId(_group ?? '')?['type'] case final String t
                        when t == 'room' || t == 'zone') ...[
                      const SizedBox(width: 8),
                      OutlinedButton(
                        style: OutlinedButton.styleFrom(
                          foregroundColor: C.issue,
                        ),
                        onPressed: () => _deleteGroup(h, _group!),
                        child: Text('Delete $t…'),
                      ),
                    ],
                  ],
                ),
                const SizedBox(height: 12),
                Align(
                  alignment: Alignment.centerLeft,
                  child: OutlinedButton(
                    onPressed: () => _powerOn(
                      picked.isNotEmpty ? picked : (_group == null ? [] : rows),
                    ),
                    child: const Text('Power-on behaviour…'),
                  ),
                ),
                const SizedBox(height: 8),
                if (picked.isNotEmpty) ...[
                  _bulkBar(h, picked, isZone),
                  const SizedBox(height: 12),
                ],
                Expanded(child: Panel(child: _table(h, rows))),
                if (_group != null && !isZone)
                  RoomDevices(state: s, roomId: _group!),
                const SizedBox(height: 8),
                const Text(
                  'Click a name to rename · Enter saves and moves to the next row · Shift-click selects a range',
                  style: TextStyle(fontSize: 12, color: C.secondary),
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }

  Widget _groupsPane(Home h) {
    Widget item(String? id, String name, int count) {
      final on = _group == id;
      return Material(
        color: on ? C.selected : Colors.transparent,
        borderRadius: BorderRadius.circular(8),
        child: InkWell(
          borderRadius: BorderRadius.circular(8),
          onTap: () => setState(() {
            _group = id;
            _selected.clear();
            _editing = null;
          }),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 9),
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    name,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontWeight: on ? FontWeight.w600 : FontWeight.w400,
                    ),
                  ),
                ),
                Text('$count', style: const TextStyle(color: C.secondary)),
                if (id != null)
                  PopupMenuButton<String>(
                    key: ValueKey('group-menu-$id'),
                    tooltip: 'More',
                    padding: EdgeInsets.zero,
                    iconSize: 18,
                    icon: const Icon(Icons.more_horiz, color: C.secondary),
                    onSelected: (v) => v == 'rename'
                        ? _renameGroup(h, id)
                        : _deleteGroup(h, id),
                    itemBuilder: (_) => [
                      const PopupMenuItem(
                        value: 'rename',
                        child: Text('Rename…'),
                      ),
                      PopupMenuItem(
                        value: 'delete',
                        child: Text(
                          'Delete ${h.byId(id)?['type'] ?? 'room'}…',
                          style: const TextStyle(color: C.issue),
                        ),
                      ),
                    ],
                  ),
              ],
            ),
          ),
        ),
      );
    }

    return Container(
      width: 248,
      decoration: const BoxDecoration(
        color: C.pane,
        border: Border(right: BorderSide(color: C.border)),
      ),
      child: ListView(
        padding: const EdgeInsets.fromLTRB(12, 18, 12, 18),
        children: [
          const SectionLabel(
            'Rooms',
            padding: EdgeInsets.fromLTRB(10, 0, 10, 6),
          ),
          item(null, 'All lights', h.lights().length),
          for (final r in h.rooms()) item(r.id, r.name, r.lightCount),
          const SectionLabel(
            'Zones',
            padding: EdgeInsets.fromLTRB(10, 16, 10, 6),
          ),
          for (final z in h.zones()) item(z.id, z.name, z.lightCount),
          const SizedBox(height: 12),
          OutlinedButton(
            onPressed: _newGroup,
            child: const Text('+ New room or zone'),
          ),
        ],
      ),
    );
  }

  Widget _bulkBar(Home h, List<LightRow> picked, bool isZone) {
    final style = TextButton.styleFrom(
      foregroundColor: Colors.white,
      backgroundColor: C.darkButton,
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(6)),
    );
    Widget menu(
      String label,
      List<GroupRow> groups,
      void Function(GroupRow) pick,
    ) => PopupMenuButton<GroupRow>(
      tooltip: label,
      onSelected: pick,
      itemBuilder: (_) => [
        for (final g in groups) PopupMenuItem(value: g, child: Text(g.name)),
      ],
      child: IgnorePointer(
        child: TextButton.icon(
          style: style,
          onPressed: () {},
          iconAlignment: IconAlignment.end,
          icon: const Icon(Icons.arrow_drop_down, size: 18),
          label: Text(label),
        ),
      ),
    );
    final ids = picked.map((l) => l.deviceId).toList();
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      decoration: BoxDecoration(
        color: C.dark,
        borderRadius: BorderRadius.circular(10),
      ),
      child: Wrap(
        spacing: 8,
        runSpacing: 8,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          Text(
            '${picked.length} selected',
            style: const TextStyle(
              color: Colors.white,
              fontWeight: FontWeight.w600,
            ),
          ),
          const SizedBox(width: 4),
          menu('Move to room', h.rooms(), (g) {
            s.addChange(
              MoveToRoom(
                ids,
                g.id,
                label: picked.length == 1
                    ? '“${picked.first.name}”'
                    : '${picked.length} lights',
              ),
            );
            setState(_selected.clear);
          }),
          menu('Add to zone', h.zones(), (g) {
            s.addChange(
              SetZoneMembership(
                picked.map((l) => l.lightId).toList(),
                g.id,
                true,
                zoneName: g.name,
              ),
            );
            setState(_selected.clear);
          }),
          if (isZone)
            TextButton(
              style: style,
              onPressed: () {
                s.addChange(
                  SetZoneMembership(
                    picked.map((l) => l.lightId).toList(),
                    _group!,
                    false,
                    zoneName: h.nameOf(_group!),
                  ),
                );
                setState(_selected.clear);
              },
              child: const Text('Remove from zone'),
            ),
          TextButton(
            style: style,
            onPressed: () => _renameInSequence(picked),
            child: const Text('Rename in sequence…'),
          ),
          TextButton(
            onPressed: () => setState(_selected.clear),
            child: const Text('Clear', style: TextStyle(color: C.control)),
          ),
        ],
      ),
    );
  }

  Widget _table(Home h, List<LightRow> rows) {
    const widths = [48.0, null, 160.0, 200.0, 180.0, 96.0];
    Widget cell(int i, Widget child) => widths[i] == null
        ? Expanded(child: child)
        : SizedBox(width: widths[i], child: child);
    final writes = s.bridge.writesEnabled;
    return Column(
      children: [
        Container(
          height: 40,
          padding: const EdgeInsets.symmetric(horizontal: 4),
          child: Row(
            children: [
              cell(
                0,
                Checkbox(
                  value:
                      rows.isNotEmpty &&
                      rows.every((l) => _selected.contains(l.deviceId)),
                  onChanged: (v) => setState(
                    () => v == true
                        ? _selected.addAll(rows.map((l) => l.deviceId))
                        : _selected.clear(),
                  ),
                ),
              ),
              cell(1, const HeadCell('Name')),
              cell(2, const HeadCell('Room')),
              cell(3, const HeadCell('Zones')),
              cell(4, const HeadCell('Model')),
              cell(5, const SizedBox()),
            ],
          ),
        ),
        Expanded(
          child: ListView.builder(
            key: const ValueKey('light-rows'),
            itemCount: rows.length,
            itemBuilder: (_, i) {
              final l = rows[i];
              final sel = _selected.contains(l.deviceId);
              return Container(
                height: 46,
                padding: const EdgeInsets.symmetric(horizontal: 4),
                decoration: BoxDecoration(
                  color: sel ? C.selected : null,
                  border: const Border(top: BorderSide(color: C.rowBorder)),
                ),
                child: Row(
                  children: [
                    cell(
                      0,
                      Checkbox(
                        key: ValueKey('check-${l.deviceId}'),
                        value: sel,
                        onChanged: (v) => _toggle(rows, i, v ?? false),
                      ),
                    ),
                    cell(
                      1,
                      _editing == l.deviceId
                          ? Padding(
                              padding: const EdgeInsets.only(right: 16),
                              child: Focus(
                                onKeyEvent: (_, e) {
                                  if (e is KeyDownEvent &&
                                      e.logicalKey ==
                                          LogicalKeyboardKey.escape) {
                                    setState(() => _editing = null);
                                    return KeyEventResult.handled;
                                  }
                                  return KeyEventResult.ignored;
                                },
                                child: TextField(
                                  key: ValueKey('edit-${l.deviceId}'),
                                  controller: _edit,
                                  autofocus: true,
                                  decoration: const InputDecoration(
                                    focusedBorder: OutlineInputBorder(
                                      borderSide: BorderSide(
                                        color: C.accent,
                                        width: 2,
                                      ),
                                    ),
                                  ),
                                  onSubmitted: (_) => _commit(rows, l),
                                  onTapOutside: (_) =>
                                      _commit(rows, l, next: false),
                                ),
                              ),
                            )
                          : Align(
                              alignment: Alignment.centerLeft,
                              child: InkWell(
                                key: ValueKey('name-${l.deviceId}'),
                                borderRadius: BorderRadius.circular(6),
                                onTap: () => _startEdit(l),
                                child: Padding(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 8,
                                    vertical: 6,
                                  ),
                                  child: Text(
                                    l.name,
                                    overflow: TextOverflow.ellipsis,
                                  ),
                                ),
                              ),
                            ),
                    ),
                    cell(
                      2,
                      Text(
                        l.roomId == null ? '—' : h.nameOf(l.roomId!),
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                    cell(
                      3,
                      Text(
                        l.zoneIds.map(h.nameOf).join(', '),
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(color: C.secondary),
                      ),
                    ),
                    cell(
                      4,
                      Text(
                        modelLabel(l.model),
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(color: C.secondary),
                      ),
                    ),
                    cell(
                      5,
                      Row(
                        children: [
                          IconButton(
                            tooltip:
                                'Power-on: ${powerOnStatus(s.home.byId(l.lightId)?['powerup'])}',
                            icon: const Icon(
                              Icons.power_settings_new,
                              size: 18,
                            ),
                            onPressed: () => _powerOn([l], single: l),
                          ),
                          IconButton(
                            key: ValueKey('blink-${l.deviceId}'),
                            tooltip: writes
                                ? 'Blink this light'
                                : 'Blink needs “Allow changes”',
                            icon: const Icon(
                              Icons.lightbulb_outline,
                              size: 18,
                              color: C.secondary,
                            ),
                            onPressed: writes ? () => _blink(l) : null,
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              );
            },
          ),
        ),
      ],
    );
  }
}
