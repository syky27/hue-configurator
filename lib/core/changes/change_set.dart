import '../home/home.dart';
import '../safety/restore.dart';
import '../safety/write_guard.dart';
import 'undo_history.dart';

/// One request to the bridge.
class Op {
  const Op(this.method, this.type, this.id, this.body);
  final String method; // PUT | POST
  final String type;
  final String? id;
  final Map<String, dynamic> body;
}

sealed class Change {
  String get summary;

  /// The writes for this change, worked out against `h`.
  List<Op> ops(Home h);
}

class RenameDevice extends Change {
  RenameDevice(this.deviceId, this.newName, {this.programId, this.oldName});
  final String deviceId;
  final String newName;
  final String? programId;
  final String? oldName;
  @override
  String get summary =>
      'Rename ${oldName == null ? '' : '“$oldName” '}→ “$newName”';
  @override
  List<Op> ops(Home h) => [
    Op('PUT', 'device', deviceId, {
      'metadata': {'name': newName},
    }),
    if (programId != null)
      Op('PUT', 'behavior_instance', programId, {
        'metadata': {'name': newName},
      }),
  ];
}

List<Map<String, dynamic>> _children(Map<String, dynamic>? g) => [
  for (final c in g?['children'] as List? ?? const [])
    Map<String, dynamic>.from(c as Map),
];

class MoveToRoom extends Change {
  MoveToRoom(this.deviceIds, this.roomId, {this.label});
  final List<String> deviceIds;
  final String roomId;
  final String? label;
  @override
  String get summary =>
      'Move ${label ?? '${deviceIds.length} device${deviceIds.length == 1 ? '' : 's'}'} → room';
  @override
  List<Op> ops(Home h) {
    final moving = deviceIds.toSet();
    final out = <Op>[];
    for (final r in h.ofType('room')) {
      if (r['id'] == roomId) continue;
      final kids = _children(r);
      if (kids.any((c) => moving.contains(c['rid']))) {
        out.add(
          Op('PUT', 'room', r['id'] as String, {
            'children': kids.where((c) => !moving.contains(c['rid'])).toList(),
          }),
        );
      }
    }
    final target = _children(h.byId(roomId));
    final have = target.map((c) => c['rid']).toSet();
    out.add(
      Op('PUT', 'room', roomId, {
        'children': [
          ...target,
          for (final d in deviceIds)
            if (!have.contains(d)) {'rid': d, 'rtype': 'device'},
        ],
      }),
    );
    return out;
  }
}

class SetZoneMembership extends Change {
  SetZoneMembership(this.lightIds, this.zoneId, this.member, {this.zoneName});
  final List<String> lightIds;
  final String zoneId;
  final bool member;
  final String? zoneName;
  @override
  String get summary =>
      '${member ? 'Add' : 'Remove'} ${lightIds.length} light${lightIds.length == 1 ? '' : 's'} ${member ? 'to' : 'from'} ${zoneName ?? 'zone'}';
  @override
  List<Op> ops(Home h) {
    final kids = _children(h.byId(zoneId));
    final ids = lightIds.toSet();
    final have = kids.map((c) => c['rid']).toSet();
    return [
      Op('PUT', 'zone', zoneId, {
        'children': member
            ? [
                ...kids,
                for (final l in lightIds)
                  if (!have.contains(l)) {'rid': l, 'rtype': 'light'},
              ]
            : kids.where((c) => !ids.contains(c['rid'])).toList(),
      }),
    ];
  }
}

class WriteProgram extends Change {
  WriteProgram(
    this.programId,
    this.configuration, {
    required this.scriptId,
    required this.name,
    String? summary,
  }) : customSummary = summary;
  final String? programId;
  final Map<String, dynamic> configuration;
  final String scriptId;
  final String name;
  final String? customSummary;
  @override
  String get summary =>
      customSummary ??
      '${programId == null ? 'New program for' : 'Program of'} “$name”';
  @override
  List<Op> ops(Home h) => [
    programId != null
        ? Op('PUT', 'behavior_instance', programId, {
            'configuration': configuration,
          })
        : Op('POST', 'behavior_instance', null, {
            'script_id': scriptId,
            'enabled': true,
            'configuration': configuration,
            'metadata': {'name': name},
          }),
  ];
}

/// Any other single PUT (motion settings, renaming a room or zone).
class UpdateResource extends Change {
  UpdateResource(this.type, this.id, this.body, this.summary);
  final String type;
  final String id;
  final Map<String, dynamic> body;
  @override
  final String summary;
  @override
  List<Op> ops(Home h) => [Op('PUT', type, id, body)];
}

class CreateGroup extends Change {
  CreateGroup(this.type, this.name, {this.archetype = 'other'});
  final String type; // room | zone
  final String name;
  final String archetype;
  @override
  String get summary => 'New $type “$name”';
  @override
  List<Op> ops(Home h) => [
    Op('POST', type, null, {
      'metadata': {'name': name, 'archetype': archetype},
      'children': <Map<String, dynamic>>[],
    }),
  ];
}

class ApplyResult {
  ApplyResult({
    this.written = const [],
    this.failed = const [],
    this.undoEntryId,
    this.staleReason,
    this.blockedReason,
  });
  final List<String> written;
  final List<String> failed;
  final String? undoEntryId;
  final String? staleReason;
  final String? blockedReason;
  bool get ok => failed.isEmpty && staleReason == null && blockedReason == null;
}

/// Changes the user has made but not applied yet.
class ChangeSet {
  final List<Change> pending = [];
  void Function()? onChange;

  void add(Change c) {
    pending.add(c);
    onChange?.call();
  }

  void removeAt(int i) {
    pending.removeAt(i);
    onChange?.call();
  }

  void discard() {
    pending.clear();
    onChange?.call();
  }

  /// All ops in order; each change sees the effect of the ones before it.
  List<(Change, Op)> plan(Home h) {
    var working = h;
    final out = <(Change, Op)>[];
    for (final c in pending) {
      final ops = c.ops(working);
      out.addAll(ops.map((o) => (c, o)));
      working = working.apply([
        for (final o in ops)
          if (o.method == 'PUT')
            {...o.body, 'id': o.id, 'type': o.type, '_event': 'update'},
      ]);
    }
    return out;
  }

  /// Writes the pending changes. `h` is the home the user edited; if any
  /// target changed on the bridge since, nothing is written.
  Future<ApplyResult> apply(GuardedBridge b, Home h, UndoLog undo) async {
    if (!b.writesEnabled) {
      return ApplyResult(
        blockedReason:
            'Changes are not allowed. Switch on “Allow changes” first.',
      );
    }
    final steps = plan(h);
    final targets = <String, String>{
      for (final (_, o) in steps)
        if (o.id != null) o.id!: o.type,
    };
    final before = <Map<String, dynamic>>[];
    for (final e in targets.entries) {
      final live = await b.get(e.value, e.key);
      final seen = h.byId(e.key);
      if (live == null || seen == null) {
        return ApplyResult(
          staleReason: '${h.nameOf(e.key)} is no longer on the bridge.',
        );
      }
      if (!jsonEquals(
        restorablePart(live, withMotionToggles: true),
        restorablePart(seen, withMotionToggles: true),
      )) {
        return ApplyResult(
          staleReason:
              '“${h.nameOf(e.key)}” was changed on the bridge (maybe in the Hue app) since you edited it. Reload and try again.',
        );
      }
      before.add(live);
    }
    final undoId = await undo.record(
      before,
      pending.map((c) => c.summary).join('; '),
    );
    final written = <String>[], failed = <String>[];
    for (var i = 0; i < steps.length; i++) {
      final (c, o) = steps[i];
      try {
        if (o.method == 'POST') {
          final id = await b.post(o.type, o.body);
          await undo.addCreated(undoId, o.type, id);
        } else {
          await b.put(o.type, o.id!, o.body);
          await undo.addWritten(undoId, o.type, o.id!, o.body);
        }
        written.add(c.summary);
      } catch (e) {
        failed.add('${c.summary}: $e');
        for (final (c2, _) in steps.skip(i + 1)) {
          failed.add('${c2.summary}: not attempted');
        }
        break;
      }
    }
    pending.clear();
    onChange?.call();
    return ApplyResult(written: written, failed: failed, undoEntryId: undoId);
  }
}
