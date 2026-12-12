import 'package:flutter/material.dart';

import '../../core/changes/change_set.dart';
import '../../core/home/home.dart';
import '../../core/home/power_on.dart';

Future<List<SetPowerOn>?> pickPowerOn(
  BuildContext context,
  Home reported,
  Home layout,
  List<LightRow> initiallySelected, {
  LightRow? single,
}) {
  final lights = single == null ? layout.lights() : [single];
  final byRoom = <String?, List<LightRow>>{};
  Object? settings(LightRow light) => reported.byId(light.lightId)?['powerup'];
  final editable = {
    for (final l in lights)
      if (restorablePowerOn(settings(l)) != null) l.lightId,
  };
  final selected = {
    for (final l in initiallySelected)
      if (editable.contains(l.lightId)) l.lightId,
  };
  final selectedRooms = initiallySelected.map((l) => l.roomId).toSet();
  for (final light in [
    ...lights.where((l) => selectedRooms.contains(l.roomId)),
    ...lights.where((l) => !selectedRooms.contains(l.roomId)),
  ]) {
    (byRoom[light.roomId] ??= []).add(light);
  }

  String? preset;
  return showDialog<List<SetPowerOn>>(
    context: context,
    builder: (context) => StatefulBuilder(
      builder: (context, update) {
        final changes = [
          for (final l in lights)
            if (preset != null &&
                selected.contains(l.lightId) &&
                (layout.byId(l.lightId)?['powerup'] as Map?)?['preset'] !=
                    preset)
              SetPowerOn(l.lightId, l.name, preset!),
        ];
        return AlertDialog(
          title: Text(single == null ? 'Power-on behaviour' : single.name),
          content: SizedBox(
            width: 540,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                const Text(
                  'Safety turns the light on when mains power returns. '
                  'Power loss recovery restores the previous state. If the light '
                  'was off, switching mains power back on at the wall can leave it dark.',
                ),
                const SizedBox(height: 12),
                DropdownButton<String>(
                  isExpanded: true,
                  hint: const Text('Choose a power-on mode'),
                  value: preset,
                  items: [
                    for (final mode in ['safety', 'powerfail'])
                      DropdownMenuItem(
                        value: mode,
                        child: Text(powerOnLabels[mode]!),
                      ),
                  ],
                  onChanged: editable.isEmpty
                      ? null
                      : (value) => update(() => preset = value),
                ),
                if (single == null) ...[
                  CheckboxListTile(
                    title: const Text('Select all lights'),
                    tristate: true,
                    value: _selection(editable, selected),
                    onChanged: editable.isEmpty
                        ? null
                        : (_) => update(() {
                            if (selected.length == editable.length) {
                              selected.clear();
                            } else {
                              selected.addAll(editable);
                            }
                          }),
                  ),
                  if (editable.isEmpty)
                    const Text('No lights available for power-on editing.'),
                ],
                Flexible(
                  child: ListView(
                    shrinkWrap: true,
                    children: [
                      for (final MapEntry(key: room, value: members)
                          in byRoom.entries) ...[
                        if (single == null)
                          CheckboxListTile(
                            title: Text(
                              room == null ? 'No room' : layout.nameOf(room),
                            ),
                            tristate: true,
                            value: _selection(
                              members
                                  .map((l) => l.lightId)
                                  .where(editable.contains),
                              selected,
                            ),
                            onChanged:
                                !members.any(
                                  (l) => editable.contains(l.lightId),
                                )
                                ? null
                                : (_) => update(() {
                                    final ids = members
                                        .map((l) => l.lightId)
                                        .where(editable.contains);
                                    if (ids.every(selected.contains)) {
                                      selected.removeAll(ids);
                                    } else {
                                      selected.addAll(ids);
                                    }
                                  }),
                          ),
                        for (final l in members)
                          if (single != null)
                            ListTile(
                              title: Text(powerOnStatus(settings(l))),
                              subtitle: editable.contains(l.lightId)
                                  ? null
                                  : const Text(
                                      'The previous setting cannot be restored.',
                                    ),
                            )
                          else
                            Padding(
                              padding: const EdgeInsets.only(left: 20),
                              child: CheckboxListTile(
                                dense: true,
                                title: Text(l.name),
                                subtitle: Text(
                                  editable.contains(l.lightId)
                                      ? powerOnStatus(settings(l))
                                      : '${powerOnStatus(settings(l))} · unavailable for editing',
                                ),
                                value: selected.contains(l.lightId),
                                onChanged: !editable.contains(l.lightId)
                                    ? null
                                    : (value) => update(() {
                                        if (value == true) {
                                          selected.add(l.lightId);
                                        } else {
                                          selected.remove(l.lightId);
                                        }
                                      }),
                              ),
                            ),
                      ],
                    ],
                  ),
                ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: changes.isEmpty
                  ? null
                  : () => Navigator.pop(context, changes),
              child: Text(
                'Queue ${changes.length} change${changes.length == 1 ? '' : 's'}',
              ),
            ),
          ],
        );
      },
    ),
  );
}

bool? _selection(Iterable<String> ids, Set<String> selected) {
  if (!ids.any(selected.contains)) return false;
  return ids.every(selected.contains) ? true : null;
}
