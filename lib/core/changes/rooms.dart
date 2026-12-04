import '../home/home.dart';
import '../programs/switch_program.dart';
import 'change_set.dart';

Iterable<String> _rids(Object? v) sync* {
  if (v is Map) {
    if (v['rid'] is String) yield v['rid'] as String;
    for (final x in v.values) {
      yield* _rids(x);
    }
  } else if (v is List) {
    for (final x in v) {
      yield* _rids(x);
    }
  }
}

/// Switches whose programs aim actions at room or zone `groupId`.
List<SwitchRow> switchesControlling(Home h, String groupId) {
  final devices = {
    for (final b in h.ofType('behavior_instance'))
      if (b['configuration']?['device']?['rid'] case final String d)
        if (_rids(b['configuration']).contains(groupId)) d,
  };
  return h.switches().where((s) => devices.contains(s.deviceId)).toList();
}

/// `s`'s program with the actions aimed at `fromGroup` aimed at `toGroup`
/// instead, scenes matched by name there (a scene with no match is left
/// out). Null when this app cannot edit the switch's program.
WriteProgram? retargetProgram(
  Home h,
  SwitchRow s,
  String fromGroup,
  String toGroup,
) {
  final scriptId = accessoriesScriptId(h);
  if (s.programId == null || scriptId == null) return null;
  final r = pasteProgram(
    source: SwitchRow(
      deviceId: s.deviceId,
      name: s.name,
      model: s.model,
      mode: s.mode,
      programId: s.programId,
      programName: s.programName,
      buttonIds: s.buttonIds,
      rotaryId: s.rotaryId,
      roomId: fromGroup,
    ),
    target: s,
    h: h,
    retargetGroupId: toGroup,
  );
  if (r.incompatibleReason != null) return null;
  final left = r.unmatchedScenes.map(h.nameOf).toSet();
  return WriteProgram(
    s.programId,
    r.configuration,
    scriptId: scriptId,
    name: s.programName ?? s.name,
    summary:
        'Point “${s.name}” at ${h.nameOf(toGroup)}${left.isEmpty ? '' : ' (no ${left.join(', ')} there, left out)'}',
  );
}

/// What deleting a room or zone takes with it.
class DeleteImpact {
  DeleteImpact({
    required this.sceneIds,
    required this.lightDeviceIds,
    required this.switches,
    required this.otherPrograms,
    required this.motionAreaNames,
  });

  /// Scenes of the group; the bridge deletes them with it.
  final List<String> sceneIds;

  /// Devices with lights that would be left without a room (rooms only).
  final List<String> lightDeviceIds;

  /// Switches whose buttons control the group and would do nothing.
  final List<SwitchRow> switches;

  /// Names of other programs (schedules) that use the group.
  final List<String> otherPrograms;
  final List<String> motionAreaNames;

  String? get blockedReason => motionAreaNames.isEmpty
      ? null
      : '${motionAreaNames.join(', ')} uses this room. A room with a motion area cannot be deleted; remove the motion area in the Hue app first.';
}

DeleteImpact deleteImpact(Home h, String groupId) {
  final g = h.byId(groupId)!;
  final switches = switchesControlling(h, groupId);
  final switchPrograms = switches.map((s) => s.programId).toSet();
  final areas = h.motionAreas().where((a) => a.roomId == groupId).toList();
  final areaIds = areas.map((a) => a.id).toSet();
  return DeleteImpact(
    sceneIds: [for (final s in h.scenesIn(groupId)) s['id'] as String],
    lightDeviceIds: g['type'] == 'room'
        ? [
            for (final c in g['children'] as List? ?? const [])
              if (!h.otherDevicesIn(groupId).contains(c['rid']))
                c['rid'] as String,
          ]
        : const [],
    switches: switches,
    otherPrograms: [
      for (final b in h.ofType('behavior_instance'))
        if (!switchPrograms.contains(b['id']) &&
            !areaIds.contains(b['configuration']?['source']?['rid']) &&
            _rids(b['configuration']).contains(groupId))
          h.nameOf(b['id'] as String),
    ],
    motionAreaNames: areas.map((a) => a.name).toList(),
  );
}

/// The pending changes that delete `groupId`, in order: move its lights to
/// `moveLightsTo`, point its switches at `pointSwitchesAt` (null: leave
/// them doing nothing), then delete it with its scenes.
List<Change> deleteGroupChanges(
  Home h,
  String groupId, {
  String? moveLightsTo,
  String? pointSwitchesAt,
}) {
  final type = h.byId(groupId)!['type'] as String;
  final i = deleteImpact(h, groupId);
  return [
    if (moveLightsTo != null && i.lightDeviceIds.isNotEmpty)
      MoveToRoom(
        i.lightDeviceIds,
        moveLightsTo,
        label:
            '${i.lightDeviceIds.length} light${i.lightDeviceIds.length == 1 ? '' : 's'} of ${h.nameOf(groupId)}',
      ),
    if (pointSwitchesAt != null)
      for (final s in i.switches)
        ?retargetProgram(h, s, groupId, pointSwitchesAt),
    DeleteGroup(type, groupId, name: h.nameOf(groupId)),
  ];
}
