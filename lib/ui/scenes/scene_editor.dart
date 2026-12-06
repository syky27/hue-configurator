import 'package:flutter/material.dart';

import '../../core/changes/change_set.dart';
import '../../core/home/home.dart';
import '../../core/scenes/presets.dart';
import '../../core/scenes/scene_model.dart';
import '../app_state.dart';
import '../common/light_picker.dart';
import '../common/widgets.dart';
import '../theme.dart';
import 'color_picker.dart';
import 'gradient_editor.dart';

/// Light ids of a room, zone or the whole home.
List<String> lightsOfGroup(Home h, String groupId) {
  final g = h.byId(groupId);
  if (g == null) return const [];
  if (g['type'] == 'bridge_home') {
    return [for (final l in h.ofType('light')) l['id'] as String];
  }
  return h.lightIdsIn(g);
}

String kindOf(LightCaps c) => c.gradientPoints > 0
    ? 'Gradient'
    : c.color
    ? 'Colour'
    : c.white
    ? 'White only'
    : 'Brightness only';

/// Asks before deleting a scene; refuses when switches or motion use it.
/// Returns true when the delete was added to the pending changes.
Future<bool> confirmDeleteScene(
  BuildContext context,
  AppState state,
  Map<String, dynamic> scene,
) async {
  final h = state.preview;
  final name = scene['metadata']['name'] as String;
  final users = h.sceneUsers(scene['id'] as String);
  if (users.isNotEmpty) {
    await showDialog<void>(
      context: context,
      builder: (c) => AlertDialog(
        title: Text('“$name” is in use'),
        content: SizedBox(
          width: 440,
          child: Text(
            'It is used by: ${users.toSet().join(', ')}.\n\n'
            'Deleting it would leave those buttons or motion slots doing nothing. '
            'Change them first, then delete the scene.',
          ),
        ),
        actions: [
          FilledButton(
            onPressed: () => Navigator.pop(c),
            child: const Text('OK'),
          ),
        ],
      ),
    );
    return false;
  }
  final ok = await confirm(
    context,
    title: 'Delete scene “$name”?',
    body:
        'It is removed from ${h.nameOf(scene['group']['rid'] as String)} when you apply. '
        'Undo can bring it back as a new scene with the same lights and colours.',
    action: 'Delete',
    danger: true,
  );
  if (ok) state.addChange(DeleteScene(scene['id'] as String, name: name));
  return ok;
}

/// Creates a scene (sceneId null) or edits one, for the lights of one group.
class SceneEditor extends StatefulWidget {
  const SceneEditor({
    super.key,
    required this.state,
    required this.groupId,
    this.sceneId,
    required this.onClose,
    this.start,
  });
  final AppState state;
  final String groupId;
  final String? sceneId;

  /// The look a new scene starts from (gallery or another room's scene).
  final SceneLook? start;
  final VoidCallback onClose;
  @override
  State<SceneEditor> createState() => _SceneEditorState();
}

class _SceneEditorState extends State<SceneEditor> {
  late final Home h = widget.state.preview;
  late final List<String> ids = lightsOfGroup(h, widget.groupId);
  late final Map<String, LightCaps> caps = {
    for (final id in ids) id: LightCaps.of(h.byId(id)!),
  };
  late final Map<String, LightSetting> settings;
  late final TextEditingController name;
  final selected = <String>{};
  late List<XY> palette = [
    for (final c in const [
      Color(0xFFFF8A3D),
      Color(0xFFE0577A),
      Color(0xFF8E5BD6),
      Color(0xFFFFB46B),
    ])
      rgbToXy(c.r, c.g, c.b),
  ];
  String tab = 'colour';
  bool moving = false;
  double speed = 0.5;
  Color? pickColor;
  final hex = TextEditingController();
  String? hexError;
  XY? get pickXy => pickColor == null
      ? null
      : rgbToXy(pickColor!.r, pickColor!.g, pickColor!.b);

  void _setColor(Color c, {bool fromField = false}) => setState(() {
    pickColor = c;
    hexError = null;
    if (!fromField) hex.text = hexOf(c);
  });
  int? pickMirek;
  double pickBri = 70;

  Map<String, dynamic>? get scene =>
      widget.sceneId == null ? null : h.byId(widget.sceneId!);

  @override
  void initState() {
    super.initState();
    final existing = scene == null
        ? <String, LightSetting>{}
        : settingsFromScene(scene!);
    settings = {
      for (final id in ids)
        id:
            existing[id] ??
            (scene != null
                ? const LightSetting(on: false, brightness: 100)
                : LightSetting(
                    on: true,
                    brightness: 100,
                    mirek: caps[id]!.white ? 370 : null,
                  )),
    };
    name = TextEditingController(
      text: scene?['metadata']?['name'] as String? ?? '',
    );
    final start = scene == null ? widget.start : null;
    if (start != null) {
      settings.addAll(
        spreadPalette(start.colors, ids, caps, brightness: start.brightness),
      );
      name.text = uniqueSceneName(start.name, [
        for (final x in h.scenesIn(widget.groupId))
          x['metadata']['name'] as String,
      ]);
      if (start.colors.isNotEmpty) palette = start.colors;
      // only colour lights can move; don't switch motion on for none
      moving = start.moving && _movers.isNotEmpty;
      speed = start.speed;
      pickBri = start.brightness;
    }
    if (scene != null) {
      final d = dynamicFromScene(scene!);
      moving = d.on;
      speed = d.speed;
      if (d.palette.isNotEmpty) palette = d.palette;
    }
  }

  /// Lights whose colour moves with the palette; the others stay still.
  List<String> get _movers => [
    for (final id in ids)
      if (caps[id]!.color && settings[id]!.on) id,
  ];

  void _spread(Iterable<String> target) {
    final out = spreadPalette(
      palette,
      target.toList(),
      caps,
      brightness: pickBri,
    );
    setState(() => settings.addAll(out));
  }

  /// Gives the ticked lights a palette colour (white-only lights get the
  /// nearest warmth when the scene is written).
  void _give(XY c) {
    if (selected.isEmpty) {
      toast(
        context,
        'Tick lights in the table first, then click a palette colour to give it to them.',
      );
      return;
    }
    setState(() {
      for (final id in selected) {
        settings[id] = settings[id]!.copyWith(on: true, xy: c);
      }
    });
  }

  Future<void> _addColour() async {
    Color? c = pickColor;
    final ok = await showDialog<bool>(
      context: context,
      builder: (d) => StatefulBuilder(
        builder: (d, set) => AlertDialog(
          title: const Text('Add a colour to the palette'),
          content: ColorWheel(
            key: const ValueKey('palette-wheel'),
            value: c,
            onChanged: (v) => set(() => c = v),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(d, false),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: c == null ? null : () => Navigator.pop(d, true),
              child: const Text('Add'),
            ),
          ],
        ),
      ),
    );
    final picked = c;
    if (ok == true && picked != null && mounted) {
      setState(() => palette.add(rgbToXy(picked.r, picked.g, picked.b)));
    }
  }

  void _apply() {
    setState(() {
      for (final id in selected) {
        final s = settings[id]!;
        settings[id] = tab == 'colour' && pickXy != null
            ? s.copyWith(on: true, brightness: pickBri, xy: pickXy)
            : tab == 'white' && pickMirek != null
            ? s.copyWith(
                on: true,
                brightness: pickBri,
                mirek: pickMirek,
                white: true,
              )
            : s.copyWith(on: true, brightness: pickBri);
      }
    });
  }

  Map<String, Map<String, dynamic>> _actions() {
    final out = {for (final id in ids) id: actionFor(caps[id]!, settings[id]!)};
    // lights that left the group keep their action unchanged
    for (final a in scene?['actions'] as List? ?? const []) {
      final rid = a['target']['rid'] as String;
      if (!out.containsKey(rid)) {
        out[rid] = Map<String, dynamic>.from(a['action'] as Map);
      }
    }
    return out;
  }

  /// Ticked lights, or all of them when none is ticked.
  List<String> get _tryTargets =>
      selected.isEmpty ? ids : ids.where(selected.contains).toList();

  String get _tryLabel => selected.isEmpty
      ? 'Try on all ${ids.length} light${ids.length == 1 ? '' : 's'}'
      : 'Try on ${selected.length} light${selected.length == 1 ? '' : 's'}';

  Future<void> _tryOn() => writeToLights(context, [
    for (final id in _tryTargets)
      (
        h.nameOf(id),
        () => widget.state.bridge.put(
          'light',
          id,
          actionFor(caps[id]!, settings[id]!),
        ),
      ),
  ], verb: 'Shown');

  void _save() {
    final n = name.text.trim();
    if (n.isEmpty) {
      toast(context, 'Give the scene a name first.');
      return;
    }
    final g = h.byId(widget.groupId)!;
    final actions = _actions();
    final movers = _movers;
    final dyn = dynamicBody(
      on: moving,
      palette: palette,
      speed: speed,
      brightness: movers.isEmpty
          ? 100
          : movers
                    .map((id) => settings[id]!.brightness)
                    .reduce((a, b) => a + b) /
                movers.length,
    );
    widget.state.addChange(
      WriteScene(
        widget.sceneId,
        widget.sceneId == null
            ? {
                ...sceneBody(
                  name: n,
                  groupId: widget.groupId,
                  groupType: g['type'] as String,
                  actions: actions,
                ),
                ...dyn,
              }
            : {
                'metadata': {'name': n},
                'actions': sceneActions(actions),
                ...dyn,
              },
        name: n,
        summary: widget.sceneId == null
            ? 'New scene “$n” in ${h.nameOf(widget.groupId)}'
            : 'Scene “$n” in ${h.nameOf(widget.groupId)}',
      ),
    );
    widget.onClose();
  }

  @override
  Widget build(BuildContext context) {
    final writes = widget.state.bridge.writesEnabled;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 28, vertical: 12),
          decoration: const BoxDecoration(
            color: C.panel,
            border: Border(bottom: BorderSide(color: C.border)),
          ),
          child: Row(
            children: [
              TextButton(
                onPressed: widget.onClose,
                child: Text('← ${h.nameOf(widget.groupId)}'),
              ),
              const SizedBox(width: 8),
              ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 280, minWidth: 160),
                child: IntrinsicWidth(
                  stepWidth: 280,
                  child: TextField(
                    key: const ValueKey('scene-name'),
                    controller: name,
                    decoration: const InputDecoration(hintText: 'Scene name'),
                    style: const TextStyle(
                      fontSize: 18,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 12),
              Text(
                widget.sceneId == null ? 'New · not saved' : 'Editing',
                style: const TextStyle(color: C.secondary),
              ),
              if (moving) ...[const SizedBox(width: 8), const Pill('Dynamic')],
              const SizedBox(width: 12),
              Expanded(
                child: Wrap(
                  alignment: WrapAlignment.end,
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    Tooltip(
                      message: writes
                          ? (selected.isEmpty
                                ? 'Show this scene on all lights of the room now'
                                : 'Show it on the ticked lights only; the others are not touched')
                          : 'Needs “Allow changes”',
                      child: OutlinedButton(
                        onPressed: writes ? _tryOn : null,
                        child: Text(_tryLabel),
                      ),
                    ),
                    if (scene != null)
                      OutlinedButton(
                        style: OutlinedButton.styleFrom(
                          foregroundColor: C.issue,
                        ),
                        onPressed: () async {
                          if (await confirmDeleteScene(
                            context,
                            widget.state,
                            scene!,
                          )) {
                            widget.onClose();
                          }
                        },
                        child: const Text('Delete scene'),
                      ),
                    OutlinedButton(
                      onPressed: widget.onClose,
                      child: const Text('Cancel'),
                    ),
                    FilledButton(
                      onPressed: _save,
                      child: const Text('Save scene'),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
        Expanded(
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: ListView(
                  padding: const EdgeInsets.fromLTRB(28, 18, 20, 18),
                  children: [
                    _paletteBar(),
                    const SizedBox(height: 14),
                    ..._gradientCards(),
                    Panel(
                      child: Column(
                        children: [_head(), for (final id in ids) _row(id)],
                      ),
                    ),
                    const SizedBox(height: 8),
                    const Text(
                      'Tick lights, then click a palette colour or set one on the right · click a light’s colour to set just that light · “Try on” uses the ticked lights (all if none) · each light only gets what it can show',
                      style: TextStyle(fontSize: 12, color: C.secondary),
                    ),
                  ],
                ),
              ),
              Container(
                width: 340,
                margin: const EdgeInsets.fromLTRB(0, 18, 28, 18),
                child: SidePanel(child: _picker()),
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _paletteBar() => Panel(
    padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [_paletteRow(), const Divider(height: 20), _movingRow()],
    ),
  );

  Widget _movingRow() {
    final movers = _movers.length;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Switch(
              key: const ValueKey('colours-move'),
              value: moving,
              onChanged: palette.isEmpty && !moving
                  ? null
                  : (v) => setState(() => moving = v),
            ),
            const SizedBox(width: 10),
            const Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Colours move',
                  style: TextStyle(fontWeight: FontWeight.w600),
                ),
                Text(
                  'Each light drifts slowly through the palette',
                  style: TextStyle(fontSize: 12, color: C.secondary),
                ),
              ],
            ),
            const SizedBox(width: 20),
            const Text('Slow', style: TextStyle(color: C.secondary)),
            Expanded(
              child: Slider(
                key: const ValueKey('speed'),
                value: speed,
                onChanged: moving ? (v) => setState(() => speed = v) : null,
              ),
            ),
            const Text('Fast', style: TextStyle(color: C.secondary)),
          ],
        ),
        if (moving)
          Padding(
            padding: const EdgeInsets.only(top: 6),
            child: Text(
              '${movers == ids.length ? 'Moves on all ${ids.length} lights.' : 'Moves on $movers of ${ids.length} lights. Lights that can’t change colour, and lights that are off, stay still.'} '
              '“Try on” shows still colours. To see them move, save the scene, apply the changes, then press “Play colours” on its card.',
              style: const TextStyle(fontSize: 12, color: C.secondary),
            ),
          ),
      ],
    );
  }

  /// A gradient card for each ticked gradient light; a hint when none is
  /// ticked, so several strips don't push the table off screen.
  List<Widget> _gradientCards() {
    final all = [
      for (final id in ids)
        if (caps[id]!.gradientPoints > 0) id,
    ];
    final ticked = all.where(selected.contains).toList();
    const warm = (x: 0.4578, y: 0.4101);
    return [
      if (ticked.isEmpty && all.isNotEmpty)
        Padding(
          padding: const EdgeInsets.only(bottom: 14),
          child: Text(
            'Tick a gradient light (${all.map(h.nameOf).join(', ')}) to set its colour points.',
            style: const TextStyle(fontSize: 12, color: C.secondary),
          ),
        ),
      for (final id in ticked)
        Padding(
          padding: const EdgeInsets.only(bottom: 14),
          child: Panel(
            padding: const EdgeInsets.all(16),
            child: GradientEditor(
              key: ValueKey('gradient-$id'),
              name: h.nameOf(id),
              caps: caps[id]!,
              points:
                  settings[id]!.gradient ??
                  List.filled(2, settings[id]!.xy ?? warm),
              mode: settings[id]!.gradientMode,
              palette: palette,
              onChanged: (p, m) => setState(
                () => settings[id] = settings[id]!.copyWith(
                  on: true,
                  gradient: p,
                  gradientMode: m,
                ),
              ),
            ),
          ),
        ),
    ];
  }

  Widget _paletteRow() => Wrap(
    spacing: 8,
    runSpacing: 8,
    crossAxisAlignment: WrapCrossAlignment.center,
    children: [
      const SectionLabel('Palette'),
      for (var i = 0; i < palette.length; i++)
        Stack(
          clipBehavior: Clip.none,
          children: [
            Tooltip(
              message: selected.isEmpty
                  ? 'Tick lights, then click a colour to give it to them'
                  : 'Give this colour to the ${selected.length} ticked light${selected.length == 1 ? '' : 's'}',
              child: InkWell(
                key: ValueKey('palette-$i'),
                customBorder: const CircleBorder(),
                onTap: () => _give(palette[i]),
                child: CircleAvatar(
                  radius: 15,
                  backgroundColor: swatchOfXy(palette[i]),
                ),
              ),
            ),
            Positioned(
              right: -7,
              top: -7,
              child: Tooltip(
                message: 'Remove from palette',
                child: InkWell(
                  key: ValueKey('palette-remove-$i'),
                  customBorder: const CircleBorder(),
                  onTap: () => setState(() => palette.removeAt(i)),
                  child: Container(
                    width: 18,
                    height: 18,
                    decoration: BoxDecoration(
                      color: C.panel,
                      shape: BoxShape.circle,
                      border: Border.all(color: C.control),
                    ),
                    child: const Icon(Icons.close, size: 12),
                  ),
                ),
              ),
            ),
          ],
        ),
      Tooltip(
        message: 'Add a colour to the palette',
        child: InkWell(
          key: const ValueKey('palette-add'),
          customBorder: const CircleBorder(),
          onTap: _addColour,
          child: const CircleAvatar(
            radius: 15,
            backgroundColor: C.subtle,
            child: Icon(Icons.add, size: 18),
          ),
        ),
      ),
      const SizedBox(width: 12),
      OutlinedButton(
        onPressed: palette.isEmpty ? null : () => _spread(ids),
        child: const Text('Spread over all'),
      ),
      OutlinedButton(
        onPressed: palette.isEmpty || selected.isEmpty
            ? null
            : () => _spread(ids.where(selected.contains)),
        child: Text('Spread over ${selected.length} selected'),
      ),
      if (h.byId(widget.groupId)?['type'] != 'bridge_home')
        OutlinedButton(
          onPressed: _addLights,
          child: const Text('+ Add lights…'),
        ),
    ],
  );

  /// Adds lights to this room or zone (as a pending change) and to the scene.
  Future<void> _addLights() async {
    final picked = await pickLightsFor(
      context,
      widget.state.preview,
      widget.groupId,
    );
    if (picked == null || !mounted) return;
    addLightsToGroup(
      widget.state,
      widget.state.preview,
      widget.groupId,
      picked,
    );
    setState(() {
      for (final l in picked) {
        if (ids.contains(l.lightId)) continue;
        ids.add(l.lightId);
        caps[l.lightId] = LightCaps.of(h.byId(l.lightId)!);
        settings[l.lightId] = LightSetting(
          on: true,
          brightness: 100,
          mirek: caps[l.lightId]!.white ? 370 : null,
        );
      }
    });
  }

  Widget _head() => SizedBox(
    height: 40,
    child: Row(
      children: [
        SizedBox(
          width: 48,
          child: Checkbox(
            value: selected.length == ids.length && ids.isNotEmpty,
            onChanged: (v) => setState(
              () => v == true ? selected.addAll(ids) : selected.clear(),
            ),
          ),
        ),
        const Expanded(child: HeadCell('Light')),
        const SizedBox(width: 130, child: HeadCell('Kind')),
        const SizedBox(width: 60, child: HeadCell('On')),
        const SizedBox(width: 220, child: HeadCell('Brightness')),
        const SizedBox(width: 150, child: HeadCell('Colour')),
      ],
    ),
  );

  Widget _row(String id) {
    final s = settings[id]!, c = caps[id]!;
    final sel = selected.contains(id);
    Widget box(Color col, double w) => Container(
      width: w,
      height: 24,
      margin: const EdgeInsets.only(right: 4),
      decoration: BoxDecoration(
        color: col,
        borderRadius: BorderRadius.circular(6),
        border: Border.all(color: C.control),
      ),
    );
    return Container(
      decoration: BoxDecoration(
        color: sel ? C.selected : null,
        border: const Border(top: BorderSide(color: C.rowBorder)),
      ),
      child: Row(
        children: [
          SizedBox(
            width: 48,
            child: Checkbox(
              key: ValueKey('scene-check-$id'),
              value: sel,
              onChanged: (v) => setState(
                () => v == true ? selected.add(id) : selected.remove(id),
              ),
            ),
          ),
          Expanded(
            child: Text(
              h.nameOf(id),
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(fontWeight: FontWeight.w500),
            ),
          ),
          SizedBox(
            width: 130,
            child: Text(kindOf(c), style: const TextStyle(color: C.secondary)),
          ),
          SizedBox(
            width: 60,
            child: Switch(
              value: s.on,
              onChanged: (v) =>
                  setState(() => settings[id] = s.copyWith(on: v)),
            ),
          ),
          SizedBox(
            width: 220,
            child: Row(
              children: [
                Expanded(
                  child: Slider(
                    value: s.brightness.clamp(1, 100),
                    min: 1,
                    max: 100,
                    onChanged: s.on
                        ? (v) => setState(
                            () => settings[id] = s.copyWith(brightness: v),
                          )
                        : null,
                  ),
                ),
                SizedBox(width: 44, child: Text('${s.brightness.round()} %')),
              ],
            ),
          ),
          SizedBox(
            width: 150,
            child: Row(
              children: [
                if (s.on && s.gradient != null && c.gradientPoints > 0)
                  Container(
                    width: 110,
                    height: 14,
                    decoration: gradientBar(s.gradient!),
                  )
                else
                  Tooltip(
                    message: 'Set this light’s colour',
                    child: InkWell(
                      key: ValueKey('scene-colour-$id'),
                      onTap: () => setState(
                        () => selected
                          ..clear()
                          ..add(id),
                      ),
                      child: box(swatchOf(s), 44),
                    ),
                  ),
                if (moving && !c.color)
                  const Flexible(
                    child: Text(
                      'stays still',
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(fontSize: 12, color: C.secondary),
                    ),
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _picker() {
    if (selected.isEmpty) {
      return const Padding(
        padding: EdgeInsets.all(20),
        child: Text(
          'Tick lights in the table (or click a light’s colour) to set their colour, warmth or brightness here. With lights ticked, clicking a palette colour gives it to them.',
          style: TextStyle(color: C.secondary, height: 1.5),
        ),
      );
    }
    final common = LightCaps.common(selected.map((id) => caps[id]!));
    if (tab == 'colour' && !common.color) tab = 'white';
    final whiteOnly = selected.where((id) => !caps[id]!.color).length;
    final range = common.whiteRange;
    final kMin = range == null ? 2000.0 : (1e6 / range.max).roundToDouble();
    final kMax = range == null ? 6500.0 : (1e6 / range.min).roundToDouble();
    final k = (pickMirek == null ? 2700.0 : 1e6 / pickMirek!).clamp(kMin, kMax);
    return ListView(
      padding: const EdgeInsets.all(18),
      children: [
        Text(
          '${selected.length} light${selected.length == 1 ? '' : 's'} selected',
          style: Theme.of(context).textTheme.titleMedium,
        ),
        const SizedBox(height: 12),
        if (common.color || common.white)
          SegmentedButton<String>(
            segments: [
              ButtonSegment(
                value: 'colour',
                label: const Text('Colour'),
                enabled: common.color,
              ),
              ButtonSegment(
                value: 'white',
                label: const Text('White'),
                enabled: common.white,
              ),
            ],
            selected: {tab},
            onSelectionChanged: (v) => setState(() => tab = v.first),
          ),
        if (!common.color)
          Padding(
            padding: const EdgeInsets.only(top: 8),
            child: Text(
              common.white
                  ? '$whiteOnly of the selected lights are white only, so only warmth can be set.'
                  : 'Some selected lights have brightness only.',
              style: const TextStyle(fontSize: 12, color: C.secondary),
            ),
          ),
        const SizedBox(height: 14),
        if (tab == 'colour' && common.color) ...[
          Center(
            child: ColorWheel(
              key: const ValueKey('colour-wheel'),
              value: pickColor,
              onChanged: _setColor,
            ),
          ),
          const SizedBox(height: 12),
          Row(
            children: [
              Container(
                width: 36,
                height: 36,
                decoration: BoxDecoration(
                  color: pickColor ?? C.subtle,
                  borderRadius: BorderRadius.circular(8),
                  border: Border.all(color: C.control),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: TextField(
                  key: const ValueKey('hex-field'),
                  controller: hex,
                  decoration: InputDecoration(
                    labelText: 'Hex colour',
                    hintText: '#FF8A3D',
                    errorText: hexError,
                  ),
                  // live: a complete hex moves the wheel marker as you type
                  onChanged: (v) {
                    final c = parseHex(v);
                    if (c != null) _setColor(c, fromField: true);
                  },
                  onSubmitted: (v) {
                    final c = parseHex(v);
                    if (c == null) {
                      setState(() => hexError = 'Use #RRGGBB, e.g. #FF8A3D');
                    } else {
                      _setColor(c);
                    }
                  },
                ),
              ),
            ],
          ),
          Align(
            alignment: Alignment.centerLeft,
            child: TextButton(
              onPressed: pickXy == null
                  ? null
                  : () => setState(() => palette.add(pickXy!)),
              child: const Text('+ Add to palette'),
            ),
          ),
        ] else if (common.white) ...[
          SectionLabel('Warmth · ${k.round()} K'),
          Slider(
            key: const ValueKey('kelvin'),
            value: k,
            min: kMin,
            max: kMax,
            onChanged: (v) => setState(() => pickMirek = (1e6 / v).round()),
          ),
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text(
                '${kMin.round()} K warm',
                style: const TextStyle(fontSize: 12, color: C.secondary),
              ),
              Text(
                '${kMax.round()} K cool',
                style: const TextStyle(fontSize: 12, color: C.secondary),
              ),
            ],
          ),
        ],
        const SizedBox(height: 12),
        SectionLabel('Brightness · ${pickBri.round()} %'),
        Slider(
          value: pickBri,
          min: 1,
          max: 100,
          onChanged: (v) => setState(() => pickBri = v),
        ),
        const SizedBox(height: 8),
        FilledButton(
          onPressed: _apply,
          child: Text(
            'Apply to ${selected.length} light${selected.length == 1 ? '' : 's'}',
          ),
        ),
      ],
    );
  }
}
