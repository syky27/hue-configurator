import 'package:flutter/material.dart';

import '../../core/changes/change_set.dart';
import '../../core/home/home.dart';
import '../../core/programs/motion_program.dart';
import '../../core/programs/switch_program.dart'
    show PasteResult, accessoriesScriptId;
import '../app_state.dart';
import '../common/widgets.dart';
import '../theme.dart';

typedef _Write = void Function(Map<String, dynamic> cfg, String what);

class MotionScreen extends StatefulWidget {
  const MotionScreen({super.key, required this.state});
  final AppState state;
  @override
  State<MotionScreen> createState() => _MotionScreenState();
}

class _MotionScreenState extends State<MotionScreen> {
  String? _areaId;
  String? _sensorId;
  bool? _showSensors;
  double? _dragSensitivity;
  double? _dragDark;
  AppState get s => widget.state;

  static const _bandColors = [
    Color(0xFFF3C98B),
    Color(0xFFF6D9A8),
    Color(0xFFFBEBCF),
    Color(0xFFE9A866),
    Color(0xFFC9783A),
    Color(0xFF8A4A22),
    Color(0xFF3F3E3A),
    Color(0xFF5F5E5A),
  ];

  void _writeProgram(
    MotionArea a,
    Home h,
    Map<String, dynamic> cfg,
    String what,
  ) {
    final sid = accessoriesScriptId(h);
    if (sid == null || a.programId == null) return;
    s.addChange(
      WriteProgram(
        a.programId,
        cfg,
        scriptId: sid,
        name: a.name,
        summary: '${a.name}: $what',
      ),
    );
  }

  Map<String, dynamic> _cfg(MotionArea a, Home h) =>
      Map<String, dynamic>.from(h.byId(a.programId!)!['configuration'] as Map);

  @override
  Widget build(BuildContext context) {
    final h = s.preview;
    final areas = h.motionAreas();
    final sensors = h.motionSensors();
    if (sensors.isEmpty) return _areas(h, areas);
    final showSensors = _showSensors ?? areas.isEmpty;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Container(
          padding: const EdgeInsets.fromLTRB(28, 12, 28, 12),
          decoration: const BoxDecoration(
            border: Border(bottom: BorderSide(color: C.border)),
          ),
          alignment: Alignment.centerRight,
          child: SegmentedButton<bool>(
            key: const ValueKey('motion-kind'),
            showSelectedIcon: false,
            segments: [
              ButtonSegment(
                value: false,
                label: Text('Motion areas · ${areas.length}'),
              ),
              ButtonSegment(
                value: true,
                label: Text('Motion sensors · ${sensors.length}'),
              ),
            ],
            selected: {showSensors},
            onSelectionChanged: (v) => setState(() => _showSensors = v.first),
          ),
        ),
        Expanded(child: showSensors ? _sensors(h, sensors) : _areas(h, areas)),
      ],
    );
  }

  Widget _areas(Home h, List<MotionArea> areas) {
    if (areas.isEmpty) {
      return const Center(
        child: Text(
          'No motion areas on this bridge. Set one up in the Hue app; it then shows here.',
          style: TextStyle(color: C.secondary),
        ),
      );
    }
    final a = areas.firstWhere(
      (x) => x.id == _areaId,
      orElse: () => areas.first,
    );
    return Row(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Container(
          width: 260,
          decoration: const BoxDecoration(
            color: C.pane,
            border: Border(right: BorderSide(color: C.border)),
          ),
          child: ListView(
            padding: const EdgeInsets.fromLTRB(12, 18, 12, 18),
            children: [
              const SectionLabel(
                'Areas',
                padding: EdgeInsets.fromLTRB(10, 0, 10, 6),
              ),
              for (final x in areas)
                Material(
                  color: x.id == a.id ? C.selected : Colors.transparent,
                  borderRadius: BorderRadius.circular(8),
                  child: InkWell(
                    borderRadius: BorderRadius.circular(8),
                    onTap: () => setState(() => _areaId = x.id),
                    child: Padding(
                      padding: const EdgeInsets.all(10),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            x.name,
                            style: const TextStyle(fontWeight: FontWeight.w600),
                          ),
                          Text(
                            '${h.nameOf(x.roomId)} · ${x.sensorLightNames.length} lights · ${x.health.replaceAll('_', ' ')}',
                            style: const TextStyle(
                              fontSize: 12,
                              color: C.secondary,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              const Padding(
                padding: EdgeInsets.fromLTRB(10, 14, 10, 0),
                child: Text(
                  'New motion areas are set up in the Hue app, because it walks you through choosing and testing the sensor lights.',
                  style: TextStyle(
                    fontSize: 12,
                    color: C.secondary,
                    height: 1.5,
                  ),
                ),
              ),
            ],
          ),
        ),
        Expanded(child: _detail(a, areas, h)),
      ],
    );
  }

  Widget _detail(MotionArea a, List<MotionArea> areas, Home h) {
    final scenes = h.scenesIn(a.roomId);
    final sens = _dragSensitivity ?? a.sensitivity.toDouble();
    final healthy = a.health == 'healthy';
    Widget card(Widget child) => Expanded(
      child: Panel(padding: const EdgeInsets.all(14), child: child),
    );

    return ListView(
      padding: const EdgeInsets.fromLTRB(28, 20, 28, 20),
      children: [
        Wrap(
          spacing: 12,
          runSpacing: 8,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            Text(a.name, style: Theme.of(context).textTheme.titleMedium),
            Pill(
              modelLabel(a.health.replaceAll('_', ' ')),
              fg: healthy ? C.ok : C.issue,
              bg: healthy ? C.okBg : C.issueBg,
            ),
            OutlinedButton(
              onPressed: areas.length < 2 || a.programId == null
                  ? null
                  : () => _copyTo(a, areas, h),
              child: Text(
                areas.length < 2
                    ? 'Copy to another area (none yet)'
                    : 'Copy to another area…',
              ),
            ),
          ],
        ),
        const SizedBox(height: 16),
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            card(
              Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const SectionLabel('Motion detection'),
                  const SizedBox(height: 6),
                  Row(
                    children: [
                      Switch(
                        key: const ValueKey('area-enabled'),
                        value: a.enabled,
                        onChanged: (v) => s.addChange(
                          UpdateResource(
                            'motion_area_configuration',
                            a.id,
                            {'enabled': v},
                            'Turn ${v ? 'on' : 'off'} motion area “${a.name}”',
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Text(a.enabled ? 'On' : 'Off'),
                    ],
                  ),
                ],
              ),
            ),
            const SizedBox(width: 14),
            card(
              Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  SectionLabel(
                    'Sensitivity · ${sens.round()} of ${a.sensitivityMax}',
                  ),
                  Slider(
                    key: const ValueKey('sensitivity'),
                    value: sens.clamp(0, a.sensitivityMax.toDouble()),
                    max: a.sensitivityMax.toDouble(),
                    divisions: a.sensitivityMax,
                    onChanged: a.convenienceId == null
                        ? null
                        : (v) => setState(() => _dragSensitivity = v),
                    onChangeEnd: (v) {
                      setState(() => _dragSensitivity = null);
                      if (v.round() != a.sensitivity) {
                        s.addChange(
                          UpdateResource(
                            'convenience_area_motion',
                            a.convenienceId!,
                            convenienceBody(sensitivity: v.round()),
                            'Sensitivity of “${a.name}” → ${v.round()}',
                          ),
                        );
                      }
                    },
                  ),
                ],
              ),
            ),
            const SizedBox(width: 14),
            card(
              Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const SectionLabel('Detection style'),
                  const SizedBox(height: 8),
                  if (a.algorithmModes.isEmpty)
                    const Text('—')
                  else
                    SegmentedButton<String>(
                      segments: [
                        for (final m in a.algorithmModes)
                          ButtonSegment(
                            value: m,
                            label: Text(
                              m == 'mimic_pir'
                                  ? 'Like PIR'
                                  : m == 'mimic_radar'
                                  ? 'Like radar'
                                  : m,
                            ),
                          ),
                      ],
                      selected: {a.algorithmMode ?? a.algorithmModes.first},
                      onSelectionChanged: (v) => s.addChange(
                        UpdateResource(
                          'convenience_area_motion',
                          a.convenienceId!,
                          convenienceBody(algorithmMode: v.first),
                          'Detection style of “${a.name}” → ${v.first}',
                        ),
                      ),
                    ),
                  const SizedBox(height: 8),
                  Text(
                    (a.algorithmMode ?? '') == 'mimic_radar'
                        ? 'Like radar: also notices small movements (sitting, typing), so lights stay on while someone is in the room. More false triggers (pets, next room). Good for rooms people stay in.'
                        : 'Like PIR: reacts to clear movement, like someone walking through. Fewer false triggers, but lights can go off if you sit still. Good for hallways and stairs.',
                    style: const TextStyle(
                      fontSize: 12,
                      color: C.secondary,
                      height: 1.4,
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
        const SizedBox(height: 18),
        const SectionLabel('Lights used as sensors'),
        const SizedBox(height: 8),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            for (final l in h.lights().where(
              (l) => a.sensorDeviceIds.contains(l.deviceId),
            ))
              ActionChip(
                avatar: const Icon(Icons.lightbulb_outline, size: 16),
                label: Text(l.name),
                backgroundColor: C.panel,
                tooltip: s.bridge.writesEnabled
                    ? 'Blink ${l.name}'
                    : 'Blink needs “Allow changes”',
                onPressed: s.bridge.writesEnabled
                    ? () => writeToLights(context, [
                        (
                          l.name,
                          () => s.bridge.put('light', l.lightId, {
                            'identify': {'action': 'identify'},
                          }),
                        ),
                      ], verb: 'Blinking')
                    : null,
              ),
            OutlinedButton(
              onPressed: () => _changeSensors(a, h),
              child: const Text('Change sensor lights…'),
            ),
            Tooltip(
              message: s.bridge.writesEnabled
                  ? 'Make each sensor light blink'
                  : 'Blink needs “Allow changes”',
              child: OutlinedButton(
                onPressed: s.bridge.writesEnabled ? () => _blink(a, h) : null,
                child: const Text('Blink sensor lights'),
              ),
            ),
          ],
        ),
        const SizedBox(height: 22),
        Text(
          'When motion is detected in ${h.nameOf(a.roomId)}',
          style: Theme.of(context).textTheme.titleSmall,
        ),
        const SizedBox(height: 10),
        if (a.programId == null)
          const Text(
            'This area has no motion program yet. Set one up in the Hue app or copy one here from another area.',
            style: TextStyle(color: C.secondary),
          )
        else
          ..._program(
            _cfg(a, h),
            scenes,
            h,
            (cfg, what) => _writeProgram(a, h, cfg, what),
          ),
      ],
    );
  }

  /// The time slot table of a motion program, area or sensor alike.
  List<Widget> _program(
    Map<String, dynamic> cfg,
    List<Map<String, dynamic>> scenes,
    Home h,
    _Write write,
  ) {
    final slots = slotsOf(cfg, h);
    return [
      _band(slots),
      const SizedBox(height: 10),
      Panel(
        child: Column(
          children: [
            const SizedBox(
              height: 40,
              child: Row(
                children: [
                  SizedBox(width: 14),
                  SizedBox(width: 90, child: HeadCell('From')),
                  Expanded(child: HeadCell('On motion')),
                  SizedBox(width: 150, child: HeadCell('No motion for')),
                  SizedBox(width: 120, child: HeadCell('Then')),
                  SizedBox(width: 48),
                ],
              ),
            ),
            for (var i = 0; i < slots.length; i++)
              _slotRow(cfg, h, slots, i, scenes, write),
          ],
        ),
      ),
      const SizedBox(height: 10),
      Align(
        alignment: Alignment.centerLeft,
        child: OutlinedButton(
          onPressed: () async {
            final t = await showTimePicker(
              context: context,
              initialTime: const TimeOfDay(hour: 12, minute: 0),
            );
            if (t != null) {
              write(
                addSlot(cfg, hour: t.hour, minute: t.minute),
                'add time slot',
              );
            }
          },
          child: const Text('+ Add time slot'),
        ),
      ),
    ];
  }

  Widget _band(List<MotionSlot> slots) {
    int mins(String hhmm) =>
        int.parse(hhmm.substring(0, 2)) * 60 + int.parse(hhmm.substring(3));
    final starts = slots.map((x) => mins(x.start)).toList();
    return ClipRRect(
      borderRadius: BorderRadius.circular(7),
      child: SizedBox(
        height: 14,
        child: Row(
          children: [
            if (starts.isNotEmpty && starts.first > 0)
              Expanded(
                flex: starts.first,
                child: Container(color: _bandColors[6]),
              ),
            for (var i = 0; i < starts.length; i++)
              Expanded(
                flex:
                    ((i + 1 < starts.length ? starts[i + 1] : 1440) - starts[i])
                        .clamp(1, 1440),
                child: Tooltip(
                  message: '${slots[i].start} ${slots[i].onMotion}',
                  child: Container(color: _bandColors[i % _bandColors.length]),
                ),
              ),
          ],
        ),
      ),
    );
  }

  Widget _slotRow(
    Map<String, dynamic> cfg,
    Home h,
    List<MotionSlot> slots,
    int i,
    List<Map<String, dynamic>> scenes,
    _Write write,
  ) {
    final x = slots[i];
    const timeouts = [1, 2, 3, 5, 10, 15, 30, 60];
    final after = x.noMotionAfter?.inMinutes;
    return Container(
      key: ValueKey('slot-row-$i'),
      decoration: const BoxDecoration(
        border: Border(top: BorderSide(color: C.rowBorder)),
      ),
      padding: const EdgeInsets.symmetric(vertical: 2),
      child: Row(
        children: [
          const SizedBox(width: 14),
          SizedBox(
            width: 90,
            child: Text(
              x.start,
              style: const TextStyle(fontWeight: FontWeight.w500),
            ),
          ),
          Expanded(
            child: Align(
              alignment: Alignment.centerLeft,
              child: DropdownButton<String>(
                style: dropStyle,
                key: ValueKey('slot-scene-$i'),
                value: x.sceneId ?? '',
                underline: const SizedBox(),
                items: [
                  const DropdownMenuItem(value: '', child: Text('Do nothing')),
                  for (final sc in scenes)
                    DropdownMenuItem(
                      value: sc['id'] as String,
                      child: Text(sc['metadata']['name'] as String),
                    ),
                ],
                onChanged: (v) {
                  if (v == null || v == (x.sceneId ?? '')) return;
                  write(
                    v.isEmpty
                        ? setSlot(cfg, i, doNothing: true)
                        : setSlot(cfg, i, sceneId: v),
                    '${x.start} → ${v.isEmpty ? 'do nothing' : h.nameOf(v)}',
                  );
                },
              ),
            ),
          ),
          SizedBox(
            width: 150,
            child: DropdownButton<int>(
              style: dropStyle,
              value: timeouts.contains(after) ? after : null,
              hint: Text(after == null ? '—' : '$after min'),
              underline: const SizedBox(),
              items: [
                for (final m in timeouts)
                  DropdownMenuItem(value: m, child: Text('$m min')),
              ],
              onChanged: (m) {
                if (m != null && m != after) {
                  write(
                    setSlot(cfg, i, after: Duration(minutes: m)),
                    '${x.start} no motion for $m min',
                  );
                }
              },
            ),
          ),
          SizedBox(
            width: 120,
            child: Text(
              x.afterAction,
              style: const TextStyle(color: C.secondary),
            ),
          ),
          SizedBox(
            width: 48,
            child: IconButton(
              tooltip: 'Remove this time slot',
              icon: const Icon(Icons.close, size: 18, color: C.secondary),
              onPressed: slots.length < 2
                  ? null
                  : () => write(removeSlot(cfg, i), 'remove ${x.start} slot'),
            ),
          ),
        ],
      ),
    );
  }

  Future<void> _blink(MotionArea a, Home h) => writeToLights(context, [
    for (final l in h.lights().where(
      (l) => a.sensorDeviceIds.contains(l.deviceId),
    ))
      (
        l.name,
        () => s.bridge.put('light', l.lightId, {
          'identify': {'action': 'identify'},
        }),
      ),
  ], verb: 'Blinking');

  Future<void> _changeSensors(MotionArea a, Home h) async {
    final candidates = h.motionCandidates();
    final picked = {...a.sensorDeviceIds};
    final lights =
        h.lights().where((l) => candidates.containsKey(l.deviceId)).toList()
          // lights in the area's room first
          ..sort(
            (x, y) => (x.roomId == a.roomId ? 0 : 1).compareTo(
              y.roomId == a.roomId ? 0 : 1,
            ),
          );
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => StatefulBuilder(
        builder: (c, set) => AlertDialog(
          title: Text('Sensor lights of “${a.name}”'),
          content: SizedBox(
            width: 460,
            height: 460,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text(
                  'Pick 3 or 4 lights spread around the area. They must stay powered (not switched off at a wall switch) to sense motion.',
                  style: TextStyle(
                    fontSize: 12,
                    color: C.secondary,
                    height: 1.4,
                  ),
                ),
                const SizedBox(height: 8),
                Text(
                  picked.length < 3
                      ? '${picked.length} picked: Philips needs at least 3 lights per motion area.'
                      : picked.length == 4
                      ? '4 picked: a motion area can use at most 4. Untick one to pick another.'
                      : '3 picked: good. You can add 1 more (at most 4, spaced 1–7 m apart).',
                  style: TextStyle(
                    fontSize: 12,
                    color: picked.length < 3 ? C.issue : C.secondary,
                  ),
                ),
                const SizedBox(height: 8),
                Expanded(
                  child: ListView(
                    children: [
                      for (final l in lights)
                        CheckboxListTile(
                          dense: true,
                          contentPadding: EdgeInsets.zero,
                          value: picked.contains(l.deviceId),
                          title: Text(l.name),
                          subtitle: Text(
                            l.roomId == null ? '—' : h.nameOf(l.roomId!),
                          ),
                          // The bridge refuses more than 4 sensor lights per area.
                          onChanged:
                              !picked.contains(l.deviceId) && picked.length >= 4
                              ? null
                              : (v) => set(
                                  () => v == true
                                      ? picked.add(l.deviceId)
                                      : picked.remove(l.deviceId),
                                ),
                        ),
                    ],
                  ),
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
              onPressed: picked.length < 3
                  ? null
                  : () => Navigator.pop(c, true),
              child: Text(
                'Use ${picked.length} light${picked.length == 1 ? '' : 's'}',
              ),
            ),
          ],
        ),
      ),
    );
    if (ok != true ||
        (picked.length == a.sensorDeviceIds.length &&
            picked.containsAll(a.sensorDeviceIds))) {
      return;
    }
    s.addChange(
      UpdateResource(
        'motion_area_configuration',
        a.id,
        {
          'participants': [
            for (final d in picked)
              {
                'resource': {
                  'rid': candidates[d],
                  'rtype': 'motion_area_candidate',
                },
              },
          ],
        },
        'Sensor lights of “${a.name}” → ${picked.length} lights',
      ),
    );
  }

  Future<void> _copyTo(MotionArea from, List<MotionArea> areas, Home h) async {
    final to = await showDialog<MotionArea>(
      context: context,
      builder: (c) => SimpleDialog(
        title: const Text('Copy to which area?'),
        children: [
          for (final x in areas.where((x) => x.id != from.id))
            SimpleDialogOption(
              onPressed: () => Navigator.pop(c, x),
              child: Text('${x.name} (${h.nameOf(x.roomId)})'),
            ),
        ],
      ),
    );
    if (to == null || !mounted) return;
    final r = await _confirmCopy(
      'Copy “${from.name}” to “${to.name}”',
      to.roomId,
      h,
      (o) => copyMotionProgram(from: from, to: to, h: h, sceneOverrides: o),
    );
    final sid = accessoriesScriptId(h);
    if (r == null || sid == null) return;
    s.addChange(
      WriteProgram(
        to.programId,
        r.configuration,
        scriptId: sid,
        name: to.name,
        summary: 'Copy motion program “${from.name}” → “${to.name}”',
      ),
    );
  }

  /// Shows what a copy into `roomId` finds, lets the user pick scenes for
  /// the missing ones, and returns the copy once confirmed.
  Future<PasteResult?> _confirmCopy(
    String title,
    String roomId,
    Home h,
    PasteResult Function(Map<String, String> overrides) build,
  ) async {
    final overrides = <String, String>{};
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => StatefulBuilder(
        builder: (c, set) {
          final r = build(overrides);
          return AlertDialog(
            title: Text(title),
            content: SizedBox(
              width: 460,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  if (r.incompatibleReason != null) Text(r.incompatibleReason!),
                  Text(
                    '${r.matchedScenes.length} of ${r.matchedScenes.length + r.unmatchedScenes.length} scenes found in ${h.nameOf(roomId)}',
                  ),
                  for (final u in r.unmatchedScenes)
                    Row(
                      children: [
                        Expanded(
                          child: Text(
                            '“${h.nameOf(u)}” not found',
                            style: const TextStyle(color: C.issue),
                          ),
                        ),
                        DropdownButton<String>(
                          style: dropStyle,
                          hint: const Text('Pick a scene'),
                          value: overrides[u],
                          items: [
                            for (final sc in h.scenesIn(roomId))
                              DropdownMenuItem(
                                value: sc['id'] as String,
                                child: Text(sc['metadata']['name'] as String),
                              ),
                          ],
                          onChanged: (v) => set(() => overrides[u] = v!),
                        ),
                      ],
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
                onPressed:
                    r.incompatibleReason == null && r.unmatchedScenes.isEmpty
                    ? () => Navigator.pop(c, true)
                    : null,
                child: const Text('Copy'),
              ),
            ],
          );
        },
      ),
    );
    return ok == true ? build(overrides) : null;
  }

  // ---- classic motion sensors ----

  /// Light level at the right end of the darkness slider (1000 lux);
  /// dragging there means "any light level".
  static const _darkMax = 30001.0;

  static String _ago(DateTime? t) {
    if (t == null) return '—';
    final d = DateTime.now().difference(t);
    if (d.inMinutes < 1) return 'just now';
    if (d.inHours < 1) return '${d.inMinutes} min ago';
    if (d.inDays < 1) return '${d.inHours} h ago';
    return '${d.inDays} d ago';
  }

  static String _sensLabel(int v, int max) =>
      max == 2 ? const ['Low', 'Medium', 'High'][v] : '$v';

  void _writeSensor(MotionSensor x, Map<String, dynamic> cfg, String what) =>
      s.addChange(
        WriteProgram(
          x.programId,
          cfg,
          scriptId: motionSensorScriptId,
          name: x.name,
          summary: '${x.name}: $what',
        ),
      );

  Widget _sensors(Home h, List<MotionSensor> sensors) {
    final x = sensors.firstWhere(
      (x) => x.id == _sensorId,
      orElse: () => sensors.first,
    );
    return Row(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Container(
          width: 260,
          decoration: const BoxDecoration(
            color: C.pane,
            border: Border(right: BorderSide(color: C.border)),
          ),
          child: ListView(
            padding: const EdgeInsets.all(14),
            children: [for (final y in sensors) _sensorCard(y, y.id == x.id)],
          ),
        ),
        Expanded(child: _sensorDetail(x, sensors, h)),
      ],
    );
  }

  Widget _sensorCard(MotionSensor x, bool selected) {
    final low = (x.battery ?? 100) < 20;
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Material(
        color: C.panel,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(10),
          side: BorderSide(
            color: selected ? C.accent : C.border,
            width: selected ? 2 : 1,
          ),
        ),
        child: InkWell(
          key: ValueKey('sensor-card-${x.id}'),
          borderRadius: BorderRadius.circular(10),
          onTap: () => setState(() => _sensorId = x.id),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(14, 8, 8, 12),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        x.name,
                        style: const TextStyle(fontWeight: FontWeight.w600),
                      ),
                    ),
                    Switch(
                      key: ValueKey('sensor-enabled-${x.id}'),
                      value: x.enabled,
                      onChanged: (v) => s.addChange(
                        UpdateResource(
                          'motion',
                          x.motionId,
                          {'enabled': v},
                          'Turn ${v ? 'on' : 'off'} motion sensor “${x.name}”',
                        ),
                      ),
                    ),
                  ],
                ),
                Text(x.model, style: const TextStyle(color: C.secondary)),
                const SizedBox(height: 4),
                Wrap(
                  spacing: 10,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    if (x.battery != null)
                      low
                          ? Pill(
                              'Battery ${x.battery} %',
                              fg: C.issue,
                              bg: C.issueBg,
                            )
                          : Text(
                              'Battery ${x.battery} %',
                              style: const TextStyle(color: C.secondary),
                            ),
                    if (x.temperature != null)
                      Text('${x.temperature!.toStringAsFixed(1)} °C'),
                  ],
                ),
                const SizedBox(height: 6),
                Text(
                  'motion ${_ago(x.lastMotion)}',
                  style: const TextStyle(fontSize: 12, color: C.secondary),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _sensorDetail(MotionSensor x, List<MotionSensor> sensors, Home h) {
    final cfg = x.programId == null
        ? null
        : Map<String, dynamic>.from(
            h.byId(x.programId!)!['configuration'] as Map,
          );
    final room = x.roomId;
    Widget label(String t) => SizedBox(
      width: 160,
      child: Text(t, style: const TextStyle(fontWeight: FontWeight.w500)),
    );
    return ListView(
      padding: const EdgeInsets.fromLTRB(28, 20, 28, 20),
      children: [
        Panel(
          padding: const EdgeInsets.all(18),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Wrap(
                spacing: 12,
                runSpacing: 8,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  Text(x.name, style: Theme.of(context).textTheme.titleMedium),
                  if (room != null)
                    Text(
                      'turns on ${h.nameOf(room)}',
                      style: const TextStyle(color: C.secondary),
                    ),
                  OutlinedButton(
                    onPressed: cfg == null || sensors.length < 2
                        ? null
                        : () => _copySensor(x, sensors, h),
                    child: const Text('Copy settings to…'),
                  ),
                  Tooltip(
                    message: s.bridge.writesEnabled
                        ? 'Make the lights it turns on blink'
                        : 'Blink needs “Allow changes”',
                    child: OutlinedButton(
                      onPressed: s.bridge.writesEnabled && room != null
                          ? () => _blinkRoom(room, h)
                          : null,
                      child: const Text('Blink lights'),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 16),
              Row(
                children: [
                  label('Sensitivity'),
                  if (x.sensitivity == null || x.sensitivityMax == null)
                    const Text('—')
                  else
                    SegmentedButton<int>(
                      key: const ValueKey('sensor-sensitivity'),
                      showSelectedIcon: false,
                      segments: [
                        for (var i = 0; i <= x.sensitivityMax!; i++)
                          ButtonSegment(
                            value: i,
                            label: Text(_sensLabel(i, x.sensitivityMax!)),
                          ),
                      ],
                      selected: {x.sensitivity!},
                      onSelectionChanged: (v) => s.addChange(
                        UpdateResource(
                          'motion',
                          x.motionId,
                          {
                            'sensitivity': {'sensitivity': v.first},
                          },
                          'Sensitivity of “${x.name}” → ${_sensLabel(v.first, x.sensitivityMax!)}',
                        ),
                      ),
                    ),
                ],
              ),
              if (cfg != null) ...[
                const SizedBox(height: 14),
                _darkness(x, cfg, label),
              ],
              const SizedBox(height: 18),
              const SectionLabel('What motion does'),
              const SizedBox(height: 8),
              if (cfg == null)
                const Text(
                  'This sensor has no motion program yet. Set one up in the Hue app or copy one here from another sensor.',
                  style: TextStyle(color: C.secondary),
                )
              else
                ..._program(
                  cfg,
                  room == null ? const [] : h.scenesIn(room),
                  h,
                  (c, what) => _writeSensor(x, c, what),
                ),
            ],
          ),
        ),
        const SizedBox(height: 14),
        const Panel(
          padding: EdgeInsets.all(16),
          child: Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Want a new motion area?',
                      style: TextStyle(fontWeight: FontWeight.w600),
                    ),
                    SizedBox(height: 4),
                    Text(
                      'Making a MotionAware area needs the Hue app: you walk the room while it calibrates. It appears here by itself afterwards.',
                      style: TextStyle(color: C.secondary, height: 1.5),
                    ),
                  ],
                ),
              ),
              SizedBox(width: 12),
              Pill('Hue app only'),
            ],
          ),
        ),
      ],
    );
  }

  /// "Only when darker than": the program's `dark_threshold` on a lux scale.
  Widget _darkness(
    MotionSensor x,
    Map<String, dynamic> cfg,
    Widget Function(String) label,
  ) {
    final saved = (x.darkThreshold ?? anyLightLevel).toDouble();
    final v = (_dragDark ?? saved).clamp(1.0, _darkMax);
    final any = v >= _darkMax;
    final limit = any ? 'any light' : '${luxOf(v.round()).round()} lux';
    final now = x.lux?.round();
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.only(top: 14),
          child: label('Only when darker than'),
        ),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Slider(
                      key: const ValueKey('dark-threshold'),
                      value: v,
                      min: 1,
                      max: _darkMax,
                      divisions: 60,
                      onChanged: (d) => setState(() => _dragDark = d),
                      onChangeEnd: (d) {
                        setState(() => _dragDark = null);
                        final t = d >= _darkMax ? anyLightLevel : d.round();
                        if (t != x.darkThreshold) {
                          _writeSensor(
                            x,
                            setDarkThreshold(cfg, t),
                            t == anyLightLevel
                                ? 'at any light level'
                                : 'only when darker than ${luxOf(t).round()} lux',
                          );
                        }
                      },
                    ),
                  ),
                  SizedBox(width: 80, child: Text(limit)),
                ],
              ),
              Text(
                [
                  if (now != null) 'Now $now lux.',
                  if (any)
                    'Motion turns the lights on at any light level.'
                  else if (now != null)
                    now < luxOf(v.round())
                        ? 'Right now it’s darker than $limit, so motion would turn the lights on.'
                        : 'Right now it’s brighter than $limit, so motion would not turn the lights on.',
                ].join(' '),
                style: const TextStyle(fontSize: 12, color: C.secondary),
              ),
            ],
          ),
        ),
      ],
    );
  }

  Future<void> _blinkRoom(String roomId, Home h) => writeToLights(context, [
    for (final id in h.lightIdsIn(h.byId(roomId)!))
      (
        h.nameOf(id),
        () => s.bridge.put('light', id, {
          'identify': {'action': 'identify'},
        }),
      ),
  ], verb: 'Blinking');

  Future<void> _copySensor(
    MotionSensor from,
    List<MotionSensor> sensors,
    Home h,
  ) async {
    final to = await showDialog<MotionSensor>(
      context: context,
      builder: (c) => SimpleDialog(
        title: const Text('Copy settings to which sensor?'),
        children: [
          for (final x in sensors.where((x) => x.id != from.id))
            SimpleDialogOption(
              onPressed: () => Navigator.pop(c, x),
              child: Text(
                x.roomId == null
                    ? x.name
                    : '${x.name} (${h.nameOf(x.roomId!)})',
              ),
            ),
        ],
      ),
    );
    if (to == null || !mounted) return;
    final r = await _confirmCopy(
      'Copy “${from.name}” to “${to.name}”',
      to.roomId ?? from.roomId ?? '',
      h,
      (o) => copySensorProgram(from: from, to: to, h: h, sceneOverrides: o),
    );
    if (r == null) return;
    s.addChange(
      WriteProgram(
        to.programId,
        r.configuration,
        scriptId: motionSensorScriptId,
        name: to.name,
        summary: 'Copy motion settings “${from.name}” → “${to.name}”',
      ),
    );
    final sens = from.sensitivity;
    if (sens != null &&
        sens != to.sensitivity &&
        sens <= (to.sensitivityMax ?? -1)) {
      s.addChange(
        UpdateResource(
          'motion',
          to.motionId,
          {
            'sensitivity': {'sensitivity': sens},
          },
          'Sensitivity of “${to.name}” → ${_sensLabel(sens, to.sensitivityMax!)}',
        ),
      );
    }
  }
}
