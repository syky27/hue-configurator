import 'package:flutter/material.dart';

import '../../core/changes/change_set.dart';
import '../../core/home/home.dart';
import '../../core/programs/event_spec.dart';
import '../../core/programs/switch_program.dart';
import '../app_state.dart';
import '../common/widgets.dart';
import '../theme.dart';

/// Side panel that edits one button (or the dial) of one or more switches.
/// With several switches, each keeps its own target room and scenes are
/// matched by name there.
class CellEditor extends StatefulWidget {
  const CellEditor({
    super.key,
    required this.state,
    required this.targets,
    required this.column,
    required this.label,
    required this.onDone,
  });
  final AppState state;
  final List<SwitchRow> targets;
  final int column;
  final String label;
  final VoidCallback onDone;
  @override
  State<CellEditor> createState() => _CellEditorState();
}

class _CellEditorState extends State<CellEditor> {
  late String _event = widget.label == 'Hold'
      ? 'on_long_press'
      : 'on_short_release';
  late EventSpec _spec;
  String? _group;
  late List<Slot> _slots;
  late List<String> _cycle;
  String? _scene;
  late bool _withOff;
  late EventKind _kind;

  bool get _dial => widget.label == 'Dial';
  bool get _bulk => widget.targets.length > 1;
  Home get h => widget.state.preview;

  /// The switch's column with this label (models differ in their columns).
  ButtonColumn? _col(SwitchRow t) =>
      columnsFor(t, h).where((c) => c.label == widget.label).firstOrNull;

  String? _resId(SwitchRow t) => _col(t)?.resourceId;

  /// The configuration a new edit builds on: pending new program, else the bridge's.
  (Map<String, dynamic>, WriteProgram?) _base(SwitchRow t) {
    for (final c in widget.state.changes.pending) {
      if (c is WriteProgram &&
          c.programId == null &&
          c.configuration['device']?['rid'] == t.deviceId) {
        return (c.configuration, c);
      }
    }
    final p = t.programId == null ? null : h.byId(t.programId!);
    return (
      p == null
          ? emptyConfiguration(t, h)
          : Map<String, dynamic>.from(p['configuration'] as Map),
      null,
    );
  }

  Map? _entry(SwitchRow t) {
    final (cfg, _) = _base(t);
    final id = _resId(t);
    return ((cfg[_dial ? 'rotaries' : 'buttons'] as Map?) ?? const {})[id]
        as Map?;
  }

  String? _currentGroup(SwitchRow t) {
    final where = _entry(t)?['where'] as List?;
    return (where?.firstOrNull?['group']?['rid'] as String?) ?? t.roomId;
  }

  @override
  void initState() {
    super.initState();
    _load();
  }

  /// The event uses an action this app cannot read; saving would lose it.
  bool _readOnly = false;

  void _load() {
    final t = widget.targets.first;
    final read = _dial
        ? EventSpec(EventKind.nothing)
        : specFromValue(
            _event == 'on_long_press'
                ? holdValue(_entry(t))
                : _entry(t)?[_event],
            h,
          );
    _readOnly = read == null;
    _spec = read ?? EventSpec(EventKind.nothing);
    _kind = _spec.kind;
    _slots = [..._spec.slots];
    _cycle = [..._spec.cycle];
    _scene = _spec.sceneName;
    _withOff = _spec.withOff;
    _group = _currentGroup(t) ?? h.rooms().firstOrNull?.id;
  }

  EventSpec get _edited => EventSpec(
    _kind,
    slots: _slots,
    sceneName: _scene,
    cycle: _cycle,
    withOff: _withOff,
  );

  List<String> _sceneNames() {
    final groups = _bulk
        ? widget.targets.map(_currentGroup).whereType<String>().toSet()
        : {_group}.whereType<String>();
    return {
      for (final g in groups)
        for (final s in h.scenesIn(g)) s['metadata']['name'] as String,
    }.toList()..sort();
  }

  List<(String, String)> _groupOptions() => [
    for (final r in h.rooms()) (r.id, r.name),
    for (final z in h.zones()) (z.id, '${z.name} (zone)'),
    for (final b in h.ofType('bridge_home')) (b['id'] as String, 'Whole home'),
  ];

  void _save() {
    final scriptId = accessoriesScriptId(h);
    if (scriptId == null) return;
    final skipped = <String>[];
    for (final t in widget.targets) {
      final res = _resId(t);
      final group = _bulk ? _currentGroup(t) : _group;
      if (res == null || group == null) {
        skipped.add('${t.name} (no target room)');
        continue;
      }
      final (cfg, pendingNew) = _base(t);
      final where = [
        {
          'group': {'rid': group, 'rtype': h.byId(group)?['type'] ?? 'room'},
        },
      ];
      Map<String, dynamic> next;
      if (_dial) {
        final e = _entry(t) ?? const {};
        next = setEvent(
          rotary: true,
          cfg,
          res,
          'on_dim_on',
          e['on_dim_on'] ??
              {
                'recall_single': [
                  {'action': 'last_on'},
                ],
              },
          where: where,
        );
        next = setEvent(
          rotary: true,
          next,
          res,
          'on_dim_off',
          e['on_dim_off'] ?? {'action': 'all_off'},
        );
      } else {
        if (_bulk) {
          final col = _col(t);
          if (col != null && !col.editable) {
            skipped.add('${t.name} (set in the Hue app)');
            continue;
          }
        }
        final built = buildValue(_edited, group, h);
        if (built.unmatched.isNotEmpty) {
          skipped.add(
            '${t.name} (${built.unmatched.join(', ')} not in ${h.nameOf(group)})',
          );
          continue;
        }
        next = setEvent(cfg, res, _event, built.value, where: where);
        if (group != _currentGroup(t)) {
          // press and hold share the button's target: move the other event's scenes too
          final moved = rematchOtherEvents(next, res, _event, group, h);
          if (moved.unmatched.isNotEmpty) {
            skipped.add(
              '${t.name} (the other action uses ${moved.unmatched.join(', ')}, not in ${h.nameOf(group)})',
            );
            continue;
          }
          next = moved.configuration;
        }
      }
      if (pendingNew != null) widget.state.changes.pending.remove(pendingNew);
      final what = _dial
          ? 'target ${h.nameOf(group)}'
          : eventKindLabels[_kind]!;
      widget.state.addChange(
        WriteProgram(
          t.programId,
          next,
          scriptId: scriptId,
          name: t.name,
          summary:
              '${widget.label}${_dial
                  ? ''
                  : _event == 'on_long_press'
                  ? ' hold'
                  : ' press'} of “${t.name}” → $what',
        ),
      );
    }
    if (skipped.isNotEmpty) toast(context, 'Skipped: ${skipped.join('; ')}');
    widget.onDone();
  }

  @override
  Widget build(BuildContext context) {
    final names = _sceneNames();
    final preview = _bulk || _dial || _group == null
        ? null
        : buildValue(_edited, _group!, h);
    final incomplete =
        !_dial &&
        ((_kind == EventKind.oneScene && _scene == null) ||
            (_kind == EventKind.timeScenes && _slots.isEmpty) ||
            (_kind == EventKind.sceneCycle && _cycle.isEmpty));
    final blocked =
        _readOnly ||
        incomplete ||
        (preview != null && preview.unmatched.isNotEmpty);
    final title =
        '${widget.label} · ${_bulk ? '${widget.targets.length} switches' : widget.targets.first.name}';

    return ListView(
      padding: const EdgeInsets.all(20),
      children: [
        Row(
          children: [
            Expanded(
              child: Text(
                title,
                style: Theme.of(context).textTheme.titleMedium,
              ),
            ),
            IconButton(
              tooltip: 'Close',
              onPressed: widget.onDone,
              icon: const Icon(Icons.close),
            ),
          ],
        ),
        const SizedBox(height: 12),
        if (!_dial) ...[
          SegmentedButton<String>(
            segments: const [
              ButtonSegment(value: 'on_short_release', label: Text('Press')),
              ButtonSegment(value: 'on_long_press', label: Text('Hold')),
            ],
            selected: {_event},
            onSelectionChanged: (v) => setState(() {
              _event = v.first;
              _load();
            }),
          ),
          const SizedBox(height: 16),
        ],
        const SectionLabel('Target'),
        const SizedBox(height: 6),
        if (_bulk)
          const Text(
            'Each switch keeps its own room; scenes are matched by name there.',
            style: TextStyle(color: C.secondary),
          )
        else
          DropdownButton<String>(
            style: dropStyle,
            isExpanded: true,
            value: _groupOptions().any((o) => o.$1 == _group) ? _group : null,
            items: [
              for (final (id, n) in _groupOptions())
                DropdownMenuItem(value: id, child: Text(n)),
            ],
            onChanged: (v) => setState(() => _group = v),
          ),
        if (_dial) ...[
          const SizedBox(height: 12),
          const Text(
            'Turning the dial dims this target; turning to the minimum turns it off.',
            style: TextStyle(color: C.secondary),
          ),
        ] else ...[
          const SizedBox(height: 16),
          const SectionLabel('Action'),
          const SizedBox(height: 6),
          Wrap(
            spacing: 6,
            runSpacing: 6,
            children: [
              for (final k in EventKind.values)
                if (!dimKinds.contains(k) ||
                    _kind == k ||
                    widget.targets.every(
                      (t) => switchModels[t.model]?.dims ?? false,
                    ))
                  ChoiceChip(
                    label: Text(eventKindLabels[k]!),
                    selected: _kind == k,
                    onSelected: (_) => setState(() => _kind = k),
                  ),
            ],
          ),
          const SizedBox(height: 12),
          ..._details(names),
          if (_kind != EventKind.allOff &&
              _kind != EventKind.nothing &&
              !dimKinds.contains(_kind))
            CheckboxListTile(
              contentPadding: EdgeInsets.zero,
              value: _withOff,
              onChanged: (v) => setState(() => _withOff = v ?? false),
              title: const Text('Press again to turn off'),
            ),
        ],
        if (blocked)
          Padding(
            padding: const EdgeInsets.only(top: 8),
            child: Text(
              _readOnly
                  ? 'This action is set up in a way only the Hue app can edit.'
                  : incomplete
                  ? 'Pick at least one scene or time.'
                  : 'Not in ${h.nameOf(_group!)}: ${preview!.unmatched.join(', ')}',
              style: const TextStyle(color: C.issue),
            ),
          ),
        const SizedBox(height: 16),
        Row(
          children: [
            OutlinedButton(
              onPressed: widget.onDone,
              child: const Text('Cancel'),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: FilledButton(
                onPressed: blocked ? null : _save,
                child: const Text('Save'),
              ),
            ),
          ],
        ),
      ],
    );
  }

  List<Widget> _details(List<String> names) {
    switch (_kind) {
      case EventKind.oneScene:
        return [
          DropdownButton<String>(
            style: dropStyle,
            isExpanded: true,
            hint: const Text('Pick a scene'),
            value: names.contains(_scene) ? _scene : null,
            items: [
              for (final n in names) DropdownMenuItem(value: n, child: Text(n)),
            ],
            onChanged: (v) => setState(() => _scene = v),
          ),
        ];
      case EventKind.sceneCycle:
        return [
          const Text(
            'Each press moves to the next scene, in the order you pick them.',
            style: TextStyle(color: C.secondary),
          ),
          const SizedBox(height: 6),
          Wrap(
            spacing: 6,
            runSpacing: 6,
            children: [
              for (final n in names)
                FilterChip(
                  label: Text(
                    _cycle.contains(n) ? '${_cycle.indexOf(n) + 1}. $n' : n,
                  ),
                  selected: _cycle.contains(n),
                  onSelected: (on) =>
                      setState(() => on ? _cycle.add(n) : _cycle.remove(n)),
                ),
            ],
          ),
        ];
      case EventKind.timeScenes:
        String two(int n) => n.toString().padLeft(2, '0');
        return [
          for (var i = 0; i < _slots.length; i++)
            Row(
              children: [
                TextButton(
                  onPressed: () async {
                    final t = await showTimePicker(
                      context: context,
                      initialTime: TimeOfDay(
                        hour: _slots[i].hour,
                        minute: _slots[i].minute,
                      ),
                    );
                    if (t != null) {
                      setState(
                        () => _slots[i] = Slot(
                          t.hour,
                          t.minute,
                          _slots[i].sceneName,
                        ),
                      );
                    }
                  },
                  child: Text(
                    '${two(_slots[i].hour)}:${two(_slots[i].minute)}',
                  ),
                ),
                Expanded(
                  child: DropdownButton<String?>(
                    style: dropStyle,
                    isExpanded: true,
                    value:
                        _slots[i].sceneName == null ||
                            names.contains(_slots[i].sceneName)
                        ? _slots[i].sceneName
                        : null,
                    items: [
                      const DropdownMenuItem<String?>(
                        value: null,
                        child: Text('Last state'),
                      ),
                      for (final n in names)
                        DropdownMenuItem<String?>(value: n, child: Text(n)),
                    ],
                    onChanged: (v) => setState(
                      () =>
                          _slots[i] = Slot(_slots[i].hour, _slots[i].minute, v),
                    ),
                  ),
                ),
                IconButton(
                  tooltip: 'Remove time',
                  icon: const Icon(Icons.close, size: 18),
                  onPressed: () => setState(() => _slots.removeAt(i)),
                ),
              ],
            ),
          Align(
            alignment: Alignment.centerLeft,
            child: TextButton(
              onPressed: () => setState(
                () => _slots.add(
                  Slot(
                    _slots.isEmpty ? 7 : (_slots.last.hour + 1) % 24,
                    0,
                    null,
                  ),
                ),
              ),
              child: const Text('+ Add time'),
            ),
          ),
        ];
      case EventKind.allOff:
      case EventKind.nothing:
      case EventKind.dimUp:
      case EventKind.dimDown:
        return const [];
    }
  }
}
