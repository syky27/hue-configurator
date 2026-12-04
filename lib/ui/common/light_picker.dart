import 'package:flutter/material.dart';

import '../../core/changes/change_set.dart';
import '../../core/home/home.dart';
import '../app_state.dart';
import '../theme.dart';

/// Asks which lights to add to a room or zone. For a room, each light shows
/// the room it would leave. Returns the picked lights, or null if cancelled.
Future<List<LightRow>?> pickLightsFor(
  BuildContext context,
  Home h,
  String groupId,
) async {
  final isZone = h.byId(groupId)?['type'] == 'zone';
  final candidates = h
      .lights()
      .where((l) => isZone ? !l.zoneIds.contains(groupId) : l.roomId != groupId)
      .toList();
  final picked = <String>{};
  var query = '';
  final ok = await showDialog<bool>(
    context: context,
    builder: (c) => StatefulBuilder(
      builder: (c, set) => AlertDialog(
        title: Text('Add lights to ${h.nameOf(groupId)}'),
        content: SizedBox(
          width: 460,
          height: 460,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                isZone
                    ? 'Lights stay in their room; a light can be in several zones.'
                    : 'A light can be in one room only, so it moves out of its current room.',
                style: const TextStyle(fontSize: 12, color: C.secondary),
              ),
              const SizedBox(height: 8),
              TextField(
                key: const ValueKey('picker-search'),
                autofocus: true,
                decoration: const InputDecoration(
                  prefixIcon: Icon(Icons.search, size: 18),
                  hintText: 'Search name or room',
                ),
                onChanged: (v) => set(() => query = v.toLowerCase()),
              ),
              const SizedBox(height: 8),
              Expanded(
                child: ListView(
                  children: [
                    for (final l in candidates.where(
                      (l) =>
                          query.isEmpty ||
                          '${l.name} ${l.roomId == null ? '' : h.nameOf(l.roomId!)}'
                              .toLowerCase()
                              .contains(query),
                    ))
                      CheckboxListTile(
                        dense: true,
                        contentPadding: EdgeInsets.zero,
                        value: picked.contains(l.lightId),
                        title: Text(l.name),
                        subtitle: Text(
                          l.roomId == null
                              ? 'in no room'
                              : isZone
                              ? 'in ${h.nameOf(l.roomId!)}'
                              : 'now in ${h.nameOf(l.roomId!)}',
                        ),
                        onChanged: (v) => set(
                          () => v == true
                              ? picked.add(l.lightId)
                              : picked.remove(l.lightId),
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
              'Add ${picked.length} light${picked.length == 1 ? '' : 's'}',
            ),
          ),
        ],
      ),
    ),
  );
  return ok == true
      ? candidates.where((l) => picked.contains(l.lightId)).toList()
      : null;
}

/// Adds the lights to the group as a pending change.
void addLightsToGroup(
  AppState s,
  Home h,
  String groupId,
  List<LightRow> lights,
) {
  if (lights.isEmpty) return;
  final label = lights.length == 1
      ? '“${lights.first.name}”'
      : '${lights.length} lights';
  if (h.byId(groupId)?['type'] == 'zone') {
    s.addChange(
      SetZoneMembership(
        [for (final l in lights) l.lightId],
        groupId,
        true,
        zoneName: h.nameOf(groupId),
      ),
    );
  } else {
    s.addChange(
      MoveToRoom(
        [for (final l in lights) l.deviceId],
        groupId,
        label: '$label to ${h.nameOf(groupId)}',
      ),
    );
  }
}
