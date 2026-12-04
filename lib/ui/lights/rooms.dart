import 'dart:convert';

import 'package:flutter/material.dart';

import '../../core/changes/change_set.dart';
import '../../core/changes/rooms.dart';
import '../../core/home/home.dart';
import '../app_state.dart';
import '../common/widgets.dart';
import '../theme.dart';

/// Names of the rooms and zones a device's program aims at.
List<String> _controls(Home h, String deviceId) {
  final p = h.programForDevice(deviceId);
  if (p == null) return const [];
  final cfg = jsonEncode(p['configuration']);
  return [
    for (final g in [...h.rooms(), ...h.zones()])
      if (cfg.contains(g.id)) g.name,
  ];
}

/// A room's switches and sensors, each with "Move to room…".
class RoomDevices extends StatefulWidget {
  const RoomDevices({super.key, required this.state, required this.roomId});
  final AppState state;
  final String roomId;
  @override
  State<RoomDevices> createState() => _RoomDevicesState();
}

class _RoomDevicesState extends State<RoomDevices> {
  bool _retarget = true;

  void _move(Home h, String deviceId, GroupRow to) {
    final s = widget.state;
    s.addChange(
      MoveToRoom([deviceId], to.id, label: '“${h.nameOf(deviceId)}”'),
    );
    final sw = switchesControlling(
      h,
      widget.roomId,
    ).where((x) => x.deviceId == deviceId).firstOrNull;
    if (_retarget && sw != null) {
      final c = retargetProgram(h, sw, widget.roomId, to.id);
      if (c != null) s.addChange(c);
    }
  }

  @override
  Widget build(BuildContext context) {
    final h = widget.state.preview;
    final ids = h.otherDevicesIn(widget.roomId);
    if (ids.isEmpty) return const SizedBox();
    final room = h.nameOf(widget.roomId);
    final controlling = switchesControlling(
      h,
      widget.roomId,
    ).any((s) => ids.contains(s.deviceId));
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const SizedBox(height: 12),
        Panel(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              SectionLabel(
                'Switches & sensors · ${ids.length}',
                padding: const EdgeInsets.fromLTRB(14, 12, 14, 8),
              ),
              for (final id in ids) _row(h, id),
            ],
          ),
        ),
        if (controlling) ...[
          const SizedBox(height: 12),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
            decoration: BoxDecoration(
              color: C.warnBg,
              border: Border.all(color: C.warnBorder),
              borderRadius: BorderRadius.circular(10),
            ),
            child: Row(
              children: [
                Expanded(
                  child: Text.rich(
                    _retarget
                        ? const TextSpan(
                            text:
                                'Moving a switch also points its buttons at the new room. Scenes are matched by name there.',
                          )
                        : TextSpan(
                            text:
                                'Moving a switch only changes where it’s listed. Its buttons still control ',
                            children: [
                              TextSpan(
                                text: room,
                                style: const TextStyle(
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                              const TextSpan(text: '.'),
                            ],
                          ),
                  ),
                ),
                Checkbox(
                  key: const ValueKey('retarget-switch'),
                  value: _retarget,
                  onChanged: (v) => setState(() => _retarget = v ?? false),
                ),
                const Text('Also point its buttons at the new room'),
              ],
            ),
          ),
        ],
      ],
    );
  }

  Widget _row(Home h, String id) {
    final model = h.byId(id)?['product_data']?['product_name'] as String? ?? '';
    final controls = _controls(h, id);
    return Container(
      height: 46,
      padding: const EdgeInsets.symmetric(horizontal: 14),
      decoration: const BoxDecoration(
        border: Border(top: BorderSide(color: C.rowBorder)),
      ),
      child: Row(
        children: [
          Expanded(child: Text(h.nameOf(id), overflow: TextOverflow.ellipsis)),
          Expanded(
            child: Text(
              [
                modelLabel(model),
                if (controls.isNotEmpty) 'controls ${controls.join(', ')}',
              ].join(' · '),
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(color: C.secondary),
            ),
          ),
          PopupMenuButton<GroupRow>(
            key: ValueKey('move-$id'),
            tooltip: 'Move to room',
            onSelected: (g) => _move(h, id, g),
            itemBuilder: (_) => [
              for (final g in h.rooms())
                if (g.id != widget.roomId)
                  PopupMenuItem(value: g, child: Text(g.name)),
            ],
            child: IgnorePointer(
              child: OutlinedButton(
                onPressed: () {},
                child: const Text('Move to room…'),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// Asks what to do with what deleting room or zone `groupId` affects, and
/// returns the changes for it (null: cancelled).
Future<List<Change>?> askDeleteGroup(
  BuildContext context,
  Home h,
  String groupId,
) {
  final type = h.byId(groupId)!['type'] as String;
  final name = h.nameOf(groupId);
  final i = deleteImpact(h, groupId);
  final rooms = h.rooms().where((r) => r.id != groupId).toList();
  final groups = [...rooms, ...h.zones().where((z) => z.id != groupId)];
  String? lightsTo = rooms.firstOrNull?.id;
  String? switchesTo = rooms.firstOrNull?.id;
  final typed = TextEditingController();
  String plural(int n, String w, [String? ws]) =>
      '$n ${n == 1 ? w : ws ?? '${w}s'}';
  String list(Iterable<String> xs) {
    final l = xs.toList();
    return l.length < 2
        ? l.join()
        : '${l.take(l.length - 1).join(', ')} and ${l.last}';
  }

  const bold = TextStyle(fontWeight: FontWeight.w600);
  Widget item(String head, String text, [Widget? choice]) => Padding(
    padding: const EdgeInsets.only(bottom: 14),
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SizedBox(width: 90, child: Text(head, style: bold)),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [Text(text), ?choice],
          ),
        ),
      ],
    ),
  );
  Widget pick(
    String label,
    String? value,
    List<DropdownMenuItem<String?>> items,
    void Function(String?) set,
  ) => Wrap(
    spacing: 8,
    crossAxisAlignment: WrapCrossAlignment.center,
    children: [
      Text(label),
      DropdownButton<String?>(
        value: value,
        style: dropStyle,
        items: items,
        onChanged: set,
      ),
    ],
  );

  return showDialog<List<Change>>(
    context: context,
    builder: (c) => StatefulBuilder(
      builder: (c, set) {
        final blocked = i.blockedReason;
        final scenes = i.sceneIds.length;
        final ok = blocked == null && typed.text.trim() == name;
        return AlertDialog(
          title: Text('Delete $type “$name”?'),
          content: SizedBox(
            width: 560,
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  if (blocked != null) item('Motion area', blocked),
                  if (scenes > 0)
                    item(
                      plural(scenes, 'scene'),
                      'The bridge deletes this $type’s scenes with it: ${list(i.sceneIds.map(h.nameOf))}.',
                    ),
                  if (i.lightDeviceIds.isNotEmpty)
                    item(
                      plural(i.lightDeviceIds.length, 'light'),
                      '${list(i.lightDeviceIds.map(h.nameOf))} need a room.',
                      pick('Move them to', lightsTo, [
                        for (final r in rooms)
                          DropdownMenuItem(value: r.id, child: Text(r.name)),
                      ], (v) => set(() => lightsTo = v)),
                    ),
                  if (i.switches.isNotEmpty)
                    item(
                      plural(i.switches.length, 'switch', 'switches'),
                      '${list(i.switches.map((s) => s.name))} ${i.switches.length == 1 ? 'controls' : 'control'} this $type and would do nothing.',
                      pick(
                        i.switches.length == 1
                            ? 'Point it at'
                            : 'Point them at',
                        switchesTo,
                        [
                          for (final g in groups)
                            DropdownMenuItem(value: g.id, child: Text(g.name)),
                          const DropdownMenuItem(
                            value: null,
                            child: Text('Leave it doing nothing'),
                          ),
                        ],
                        (v) => set(() => switchesTo = v),
                      ),
                    ),
                  if (i.otherPrograms.isNotEmpty)
                    item(
                      plural(i.otherPrograms.length, 'schedule'),
                      '${list(i.otherPrograms)} ${i.otherPrograms.length == 1 ? 'uses' : 'use'} this $type and would do nothing.',
                    ),
                  Text(
                    'A backup is taken first. Undo brings the $type and its scenes back, but with new IDs, so Hue app widgets and Home Assistant entities that used them need linking again.',
                    style: const TextStyle(color: C.secondary),
                  ),
                  const SizedBox(height: 14),
                  TextField(
                    key: const ValueKey('delete-confirm'),
                    controller: typed,
                    autofocus: true,
                    decoration: InputDecoration(
                      labelText: 'Type $name to confirm',
                    ),
                    onChanged: (_) => set(() {}),
                  ),
                ],
              ),
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(c),
              child: const Text('Cancel'),
            ),
            FilledButton(
              style: FilledButton.styleFrom(backgroundColor: C.issue),
              onPressed: ok
                  ? () => Navigator.pop(
                      c,
                      deleteGroupChanges(
                        h,
                        groupId,
                        moveLightsTo: lightsTo,
                        pointSwitchesAt: switchesTo,
                      ),
                    )
                  : null,
              child: Text(
                scenes == 0
                    ? 'Delete $type'
                    : 'Delete $type and ${plural(scenes, 'scene')}',
              ),
            ),
          ],
        );
      },
    ),
  );
}
