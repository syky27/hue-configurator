import 'package:flutter/material.dart';

import '../../core/changes/change_set.dart';
import '../../core/home/home.dart';
import '../../core/scenes/presets.dart';
import '../../core/scenes/scene_model.dart';
import '../app_state.dart';
import '../common/widgets.dart';
import '../theme.dart';
import 'color_picker.dart';
import 'scene_editor.dart';
import 'scene_picker.dart';

class ScenesScreen extends StatefulWidget {
  const ScenesScreen({super.key, required this.state});
  final AppState state;
  @override
  State<ScenesScreen> createState() => _ScenesScreenState();
}

class _ScenesScreenState extends State<ScenesScreen> {
  String? _group;
  bool _editing = false;
  bool _picking = false;
  SceneLook? _start;
  String? _sceneId;
  AppState get s => widget.state;

  List<(String, String)> _groups(Home h) => [
    for (final r in h.rooms()) (r.id, r.name),
    for (final z in h.zones()) (z.id, z.name),
    for (final b in h.ofType('bridge_home')) (b['id'] as String, 'Whole home'),
  ];

  @override
  Widget build(BuildContext context) {
    final h = s.preview;
    final groups = _groups(h);
    final g = _group ?? groups.firstOrNull?.$1;
    if (g == null) return const Center(child: Text('No rooms yet.'));
    if (_picking) {
      return ScenePicker(
        key: ValueKey('pick-$g'),
        state: s,
        groupId: g,
        onPick: (look) => setState(() {
          _picking = false;
          _start = look;
          _editing = true;
          _sceneId = null;
        }),
        onCancel: () => setState(() => _picking = false),
      );
    }
    if (_editing) {
      return SceneEditor(
        key: ValueKey('$g-$_sceneId'),
        state: s,
        groupId: g,
        sceneId: _sceneId,
        start: _start,
        onClose: () => setState(() {
          _editing = false;
          _start = null;
        }),
      );
    }
    final scenes = h.scenesIn(g)
      ..sort(
        (a, b) => (a['metadata']['name'] as String).compareTo(
          b['metadata']['name'] as String,
        ),
      );
    final lights = lightsOfGroup(h, g);
    final rooms = h.rooms().length;
    return Row(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Container(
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
              for (var i = 0; i < groups.length; i++) ...[
                if (i == rooms)
                  const SectionLabel(
                    'Zones',
                    padding: EdgeInsets.fromLTRB(10, 16, 10, 6),
                  ),
                _groupItem(groups[i], g, h),
              ],
            ],
          ),
        ),
        Expanded(
          child: ListView(
            padding: const EdgeInsets.fromLTRB(28, 20, 28, 20),
            children: [
              Row(
                children: [
                  Text(
                    h.nameOf(g),
                    style: Theme.of(context).textTheme.titleMedium,
                  ),
                  const SizedBox(width: 12),
                  Text(
                    '${scenes.length} scenes · ${lights.length} lights',
                    style: const TextStyle(color: C.secondary),
                  ),
                  const Spacer(),
                  FilledButton(
                    onPressed: lights.isEmpty
                        ? null
                        : () => setState(() => _picking = true),
                    child: const Text('+ New scene'),
                  ),
                ],
              ),
              const SizedBox(height: 16),
              LayoutBuilder(
                builder: (_, box) {
                  final cols = (box.maxWidth / 260).floor().clamp(1, 6);
                  final w = (box.maxWidth - (cols - 1) * 14) / cols;
                  return Wrap(
                    spacing: 14,
                    runSpacing: 14,
                    children: [
                      for (final sc in scenes)
                        SizedBox(width: w, child: _card(sc, g, h)),
                    ],
                  );
                },
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _groupItem((String, String) grp, String current, Home h) {
    final on = grp.$1 == current;
    return Material(
      color: on ? C.selected : Colors.transparent,
      borderRadius: BorderRadius.circular(8),
      child: InkWell(
        borderRadius: BorderRadius.circular(8),
        onTap: () => setState(() => _group = grp.$1),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 9),
          child: Row(
            children: [
              Expanded(
                child: Text(
                  grp.$2,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontWeight: on ? FontWeight.w600 : FontWeight.w400,
                  ),
                ),
              ),
              Text(
                '${h.scenesIn(grp.$1).length}',
                style: const TextStyle(color: C.secondary),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _card(Map<String, dynamic> sc, String g, Home h) {
    final settings = settingsFromScene(sc).values.toList();
    final cols = [for (final x in settings.take(8)) swatchOf(x)];
    final n = sc['metadata']['name'] as String;
    return Panel(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Container(
            height: 60,
            decoration: BoxDecoration(
              gradient: LinearGradient(
                colors: cols.length < 2
                    ? [...cols, ...cols, C.subtle].take(2).toList()
                    : cols,
              ),
            ),
          ),
          Padding(
            padding: const EdgeInsets.all(12),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(n, style: const TextStyle(fontWeight: FontWeight.w600)),
                Text(
                  '${settings.length} lights',
                  style: const TextStyle(fontSize: 12, color: C.secondary),
                ),
                const SizedBox(height: 8),
                Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  children: [
                    OutlinedButton(
                      onPressed: () => setState(() {
                        _editing = true;
                        _sceneId = sc['id'] as String;
                      }),
                      child: const Text('Edit'),
                    ),
                    // one colour has nothing to move between
                    if (dynamicFromScene(sc).palette.length > 1)
                      Tooltip(
                        message: s.bridge.writesEnabled
                            ? 'Show this scene with its colours moving'
                            : 'Needs “Allow changes”',
                        child: OutlinedButton(
                          key: ValueKey('play-$n'),
                          onPressed: s.bridge.writesEnabled
                              ? () => _play(sc)
                              : null,
                          child: const Text('Play colours'),
                        ),
                      ),
                    OutlinedButton(
                      key: ValueKey('copy-$n'),
                      onPressed: () => _copy(sc, g, h),
                      child: const Text('Copy to rooms…'),
                    ),
                    OutlinedButton(
                      key: ValueKey('delete-$n'),
                      style: OutlinedButton.styleFrom(foregroundColor: C.issue),
                      onPressed: () => confirmDeleteScene(context, s, sc),
                      child: const Text('Delete'),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  /// Recalls the scene with its palette moving; only lights change.
  Future<void> _play(Map<String, dynamic> sc) async {
    final n = sc['metadata']['name'] as String;
    try {
      await s.bridge.tryLights([
        Op('PUT', 'scene', sc['id'] as String, {
          'recall': {'action': 'dynamic_palette'},
        }),
      ]);
      if (mounted) toast(context, 'Playing “$n”.');
    } catch (e) {
      if (mounted) toast(context, 'Could not play “$n”: $e');
    }
  }

  Future<void> _copy(Map<String, dynamic> sc, String from, Home h) async {
    final name = sc['metadata']['name'] as String;
    final targets = _groups(h).where((x) => x.$1 != from).toList();
    final picked = <String>{};
    String? sameNamed(String gid) => h
        .scenesIn(gid)
        .where((x) => x['metadata']['name'] == name)
        .map((x) => x['id'] as String)
        .firstOrNull;
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => StatefulBuilder(
        builder: (c, set) => AlertDialog(
          title: Text('Copy “$name” to…'),
          content: SizedBox(
            width: 460,
            height: 420,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text(
                  'The colours are spread over each room’s lights. White-only lights get the nearest warmth, brightness-only lights just the brightness.',
                  style: TextStyle(
                    fontSize: 12,
                    color: C.secondary,
                    height: 1.4,
                  ),
                ),
                Expanded(
                  child: ListView(
                    children: [
                      for (final (id, label) in targets)
                        CheckboxListTile(
                          dense: true,
                          contentPadding: EdgeInsets.zero,
                          value: picked.contains(id),
                          title: Text(label),
                          subtitle: sameNamed(id) == null
                              ? null
                              : Text(
                                  'Already has “$name”: it will be replaced',
                                  style: const TextStyle(color: C.issue),
                                ),
                          onChanged: (v) => set(
                            () =>
                                v == true ? picked.add(id) : picked.remove(id),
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
              onPressed: picked.isEmpty ? null : () => Navigator.pop(c, true),
              child: Text(
                'Copy to ${picked.length} room${picked.length == 1 ? '' : 's'}',
              ),
            ),
          ],
        ),
      ),
    );
    if (ok != true) return;
    final src = settingsFromScene(sc).values.where((x) => x.on).toList();
    final palette =
        <XY>[
          for (final x in src) ...[if (x.xy != null) x.xy!, ...?x.gradient],
        ].fold<List<XY>>(
          [],
          (l, c) =>
              l.any((p) => (p.x - c.x).abs() < .01 && (p.y - c.y).abs() < .01)
              ? l
              : [...l, c],
        );
    final bri = src.isEmpty
        ? 100.0
        : src.map((x) => x.brightness).reduce((a, b) => a + b) / src.length;
    final mireks = src.map((x) => x.mirek).whereType<int>().toList();
    final mirek = mireks.isEmpty
        ? 370
        : (mireks.reduce((a, b) => a + b) / mireks.length).round();
    for (final gid in picked) {
      final ids = lightsOfGroup(h, gid);
      final caps = {for (final id in ids) id: LightCaps.of(h.byId(id)!)};
      final settings = palette.isNotEmpty
          ? spreadPalette(palette.take(6).toList(), ids, caps, brightness: bri)
          : {
              for (final id in ids)
                id: LightSetting(on: true, brightness: bri, mirek: mirek),
            };
      final actions = {
        for (final id in ids) id: actionFor(caps[id]!, settings[id]!),
      };
      final existing = sameNamed(gid);
      final g = h.byId(gid)!;
      s.addChange(
        WriteScene(
          existing,
          existing == null
              ? sceneBody(
                  name: name,
                  groupId: gid,
                  groupType: g['type'] as String,
                  actions: actions,
                )
              : {'actions': sceneActions(actions)},
          name: name,
          summary:
              '${existing == null ? 'Copy' : 'Replace'} scene “$name” in ${h.nameOf(gid)}',
        ),
      );
    }
  }
}
