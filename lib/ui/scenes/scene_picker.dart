import 'package:flutter/material.dart';

import '../../core/home/home.dart';
import '../../core/scenes/presets.dart';
import '../app_state.dart';
import '../common/widgets.dart';
import '../theme.dart';
import 'color_picker.dart';

/// What a new scene starts from: a gallery look, another room's scene, or
/// nothing (`onPick(null)`).
class ScenePicker extends StatefulWidget {
  const ScenePicker({
    super.key,
    required this.state,
    required this.groupId,
    required this.onPick,
    required this.onCancel,
  });
  final AppState state;
  final String groupId;
  final void Function(SceneLook? look) onPick;
  final VoidCallback onCancel;
  @override
  State<ScenePicker> createState() => _ScenePickerState();
}

class _ScenePickerState extends State<ScenePicker> {
  String tab = 'gallery';

  Widget _tile(Key key, SceneLook look, {String? sub}) => SizedBox(
    width: 180,
    child: Panel(
      child: InkWell(
        key: key,
        onTap: () => widget.onPick(look),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            SizedBox(
              height: 44,
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  for (final c in look.colors)
                    Expanded(child: ColoredBox(color: swatchOfXy(c))),
                ],
              ),
            ),
            Padding(
              padding: const EdgeInsets.all(10),
              child: Text(
                look.moving ? '${look.name}  ~' : look.name,
                style: const TextStyle(fontWeight: FontWeight.w600),
              ),
            ),
            if (sub != null)
              Padding(
                padding: const EdgeInsets.fromLTRB(10, 0, 10, 10),
                child: Text(
                  sub,
                  style: const TextStyle(fontSize: 12, color: C.secondary),
                ),
              ),
          ],
        ),
      ),
    ),
  );

  Widget _grid(List<Widget> tiles) =>
      Wrap(spacing: 14, runSpacing: 14, children: tiles);

  List<Widget> _fromOtherRooms(Home h) => [
    for (final g in [...h.rooms(), ...h.zones()])
      if (g.id != widget.groupId)
        if ([
              for (final sc in h.scenesIn(g.id))
                if (lookFromScene(sc).colors.isNotEmpty) sc,
            ]
            case final scenes when scenes.isNotEmpty) ...[
          SectionLabel(g.name, padding: const EdgeInsets.fromLTRB(0, 16, 0, 8)),
          _grid([
            for (final sc in scenes)
              _tile(ValueKey('from-${sc['id']}'), lookFromScene(sc)),
          ]),
        ],
  ];

  @override
  Widget build(BuildContext context) {
    final h = widget.state.preview;
    return ListView(
      padding: const EdgeInsets.fromLTRB(28, 20, 28, 20),
      children: [
        Row(
          children: [
            Text(
              'New scene for ${h.nameOf(widget.groupId)}',
              style: Theme.of(context).textTheme.titleMedium,
            ),
            const Spacer(),
            TextButton(onPressed: widget.onCancel, child: const Text('Cancel')),
          ],
        ),
        const SizedBox(height: 12),
        Align(
          alignment: Alignment.centerLeft,
          child: SegmentedButton<String>(
            segments: const [
              ButtonSegment(value: 'gallery', label: Text('Gallery')),
              ButtonSegment(value: 'rooms', label: Text('From other rooms')),
              ButtonSegment(value: 'empty', label: Text('Empty')),
            ],
            selected: {tab},
            showSelectedIcon: false,
            onSelectionChanged: (v) => v.first == 'empty'
                ? widget.onPick(null)
                : setState(() => tab = v.first),
          ),
        ),
        const SizedBox(height: 8),
        Text(
          tab == 'gallery'
              ? 'Pick a look. Its colours are spread over this room’s lights, and you can change anything before saving. ~ means the colours move.'
              : 'Copies the colours, brightness and motion of a scene in another room onto this room’s lights.',
          style: const TextStyle(fontSize: 12, color: C.secondary, height: 1.4),
        ),
        const SizedBox(height: 16),
        if (tab == 'gallery')
          _grid([
            for (final p in scenePresets)
              _tile(ValueKey('preset-${p.name}'), p.look),
          ])
        else if (_fromOtherRooms(h) case final rooms when rooms.isNotEmpty)
          ...rooms
        else
          const Text(
            'No scenes in other rooms to copy yet.',
            style: TextStyle(color: C.secondary),
          ),
      ],
    );
  }
}
