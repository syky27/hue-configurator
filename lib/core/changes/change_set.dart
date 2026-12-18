import 'dart:convert';

import '../home/home.dart';
import '../home/power_on.dart';
import '../safety/restore.dart';
import '../safety/write_guard.dart';
import 'undo_history.dart';

/// One request to the bridge.
class Op {
  const Op(this.method, this.type, this.id, this.body, {this.ref});
  final String method; // PUT | POST
  final String type;
  final String? id;
  final Map<String, dynamic> body;

  /// For a POST: the placeholder id later bodies use for the new resource.
  final String? ref;
}

/// Start of a placeholder id ([Op.ref]) for a resource that a pending change
/// creates. Later writes get the real id once it exists.
const pendingRefPrefix = 'pending:';

Iterable<String> _refsIn(Map body) => RegExp(
  '"($pendingRefPrefix[^"]*)"',
).allMatches(jsonEncode(body)).map((m) => m[1]!);

Map<String, dynamic> _resolve(
  Map<String, dynamic> body,
  Map<String, String> ids,
) => ids.isEmpty
    ? body
    : jsonDecode(
            ids.entries.fold(
              jsonEncode(body),
              (s, e) => s.replaceAll('"${e.key}"', '"${e.value}"'),
            ),
          )
          as Map<String, dynamic>;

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

class SetPowerOn extends Change {
  SetPowerOn(this.id, this.name, this.preset)
    : assert(preset == 'safety' || preset == 'powerfail');

  final String id;
  final String name;
  final String preset;

  @override
  String get summary => '“$name” power-on → ${powerOnLabels[preset]}';

  @override
  List<Op> ops(Home h) => [
    Op('PUT', 'light', id, {
      'powerup': {'preset': preset},
    }),
  ];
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

/// Creates a scene (`sceneId` null) or replaces an existing scene's name and actions.
class WriteScene extends Change {
  WriteScene(
    this.sceneId,
    this.body, {
    required this.name,
    String? summary,
    this.ref,
  }) : customSummary = summary;
  final String? sceneId;
  final Map<String, dynamic> body;
  final String name;
  final String? customSummary;

  /// Placeholder id other pending changes use for the new scene.
  final String? ref;
  @override
  String get summary =>
      customSummary ??
      (sceneId == null ? 'New scene “$name”' : 'Scene “$name”');
  @override
  List<Op> ops(Home h) => [
    sceneId == null
        ? Op('POST', 'scene', null, body, ref: ref)
        : Op('PUT', 'scene', sceneId, body),
  ];
}

/// Deletes a scene. Undo recreates it (with a new id).
class DeleteScene extends Change {
  DeleteScene(this.sceneId, {required this.name});
  final String sceneId;
  final String name;
  @override
  String get summary => 'Delete scene “$name”';
  @override
  List<Op> ops(Home h) => [Op('DELETE', 'scene', sceneId, const {})];
}

/// Deletes a room or zone. The bridge deletes the group's scenes with it, so
/// they are deleted first, one by one, to record each for undo. Undo
/// recreates all of them (with new ids).
class DeleteGroup extends Change {
  DeleteGroup(this.type, this.groupId, {required this.name});
  final String type; // room | zone
  final String groupId;
  final String name;
  @override
  String get summary => 'Delete $type “$name” and its scenes';
  @override
  List<Op> ops(Home h) => [
    for (final s in h.scenesIn(groupId))
      Op('DELETE', 'scene', s['id'] as String, const {}),
    Op('DELETE', type, groupId, const {}),
  ];
}

/// Creates (`id` null) or rewrites a schedule (`behavior_instance`).
/// `body` is the full POST body; a PUT sends all of it but `type` and `script_id`.
class WriteSchedule extends Change {
  WriteSchedule(this.id, this.body, {required this.name});
  final String? id;
  final Map<String, dynamic> body;
  final String name;
  @override
  String get summary =>
      id == null ? 'New schedule “$name”' : 'Schedule “$name”';
  @override
  List<Op> ops(Home h) => [
    id == null
        ? Op('POST', 'behavior_instance', null, body)
        : Op('PUT', 'behavior_instance', id, {
            for (final e in body.entries)
              if (e.key != 'type' && e.key != 'script_id') e.key: e.value,
          }),
  ];
}

/// Deletes a schedule. Undo recreates it (with a new id).
class DeleteSchedule extends Change {
  DeleteSchedule(this.id, {required this.name});
  final String id;
  final String name;
  @override
  String get summary => 'Delete schedule “$name”';
  @override
  List<Op> ops(Home h) => [Op('DELETE', 'behavior_instance', id, const {})];
}

/// One write the restore planner worked out (a backup, a compare, an import).
class RestoreWrite extends Change {
  RestoreWrite(this.op, this.summary);
  final Op op;
  @override
  final String summary;
  @override
  List<Op> ops(Home h) => [op];
}

class ApplyResult {
  ApplyResult({
    this.written = const [],
    this.failed = const [],
    this.undoEntryId,
    this.staleReason,
    this.blockedReason,
    this.waitingReason,
  });
  final List<String> written;
  final List<String> failed;
  final String? undoEntryId;
  final String? staleReason;
  final String? blockedReason;
  final String? waitingReason;
  bool get ok =>
      waitingReason == null &&
      failed.isEmpty &&
      staleReason == null &&
      blockedReason == null;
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
  Future<ApplyResult> apply(
    GuardedBridge b,
    Home h,
    UndoLog undo, {
    void Function(String)? onSwitchWait,
    Duration switchTimeout = const Duration(seconds: 45),
  }) async {
    if (!b.writesEnabled) {
      return ApplyResult(
        blockedReason:
            'Changes are not allowed. Switch on “Allow changes” first.',
      );
    }
    final planned = plan(h);
    bool isMode(Op op) =>
        op.method == 'PUT' &&
        op.type == 'switch_input_configuration' &&
        op.body['switch_mode']?['mode'] is String;
    // Finish independent mode changes first so a pause leaves dependent
    // scene/program operations together, with their temporary IDs intact.
    final steps = [
      ...planned.where((step) => isMode(step.$2)),
      ...planned.where((step) => !isMode(step.$2)),
    ];
    final made = <String>{};
    for (final (c, o) in steps) {
      if (_refsIn(o.body).any((r) => !made.contains(r))) {
        return ApplyResult(
          blockedReason:
              '“${c.summary}” needs a new scene that is no longer pending, so nothing was written.',
        );
      }
      if (o.ref != null) made.add(o.ref!);
    }
    final created = <String, String>{};
    final targets = <String, String>{
      for (final (_, o) in steps)
        if (o.id != null) o.id!: o.type,
    };
    String? owner(Map body) =>
        (body['configuration']?['device']?['rid'] ??
                body['configuration']?['source']?['rid'])
            as String?;
    final powerOnIds = {
      for (final (c, _) in steps)
        if (c is SetPowerOn) c.id,
    };
    final unavailable = <String, String>{};
    final before = <Map<String, dynamic>>[];
    final knownIds = <String>{};
    String undoId;
    try {
      for (final e in targets.entries) {
        final live = await b.get(e.value, e.key);
        final seen = h.byId(e.key);
        if (powerOnIds.contains(e.key)) {
          if (live == null || restorablePowerOn(live['powerup']) == null) {
            unavailable[e.key] =
                'the bridge did not report a restorable power-on setting';
            continue;
          }
          if (!jsonEquals(live['powerup'], seen?['powerup'])) {
            return ApplyResult(
              staleReason:
                  'The power-on setting for “${h.nameOf(e.key)}” changed on the bridge.',
            );
          }
        }
        if (live == null || seen == null) {
          return ApplyResult(
            staleReason: '${h.nameOf(e.key)} is no longer on the bridge.',
          );
        }
        if (!jsonEquals(
          restorablePart(live, withToggles: true),
          restorablePart(seen, withToggles: true),
        )) {
          return ApplyResult(
            staleReason:
                '“${h.nameOf(e.key)}” was changed on the bridge (maybe in the Hue app) since you edited it.',
          );
        }
        before.add(live);
      }
      final posts = steps.where((x) => x.$2.method == 'POST').toList();
      if (posts.isNotEmpty) {
        final all = await b.getAll();
        knownIds.addAll(all.map((r) => r['id'] as String));
        for (final (_, o) in posts) {
          final who = owner(o.body);
          if (who != null &&
              all.any(
                (r) => r['type'] == 'behavior_instance' && owner(r) == who,
              )) {
            return ApplyResult(
              staleReason:
                  '“${h.nameOf(who)}” already has a program on the bridge now.',
            );
          }
        }
      }
      undoId = await undo.record(
        before,
        pending.map((c) => c.summary).join('; '),
      );
    } catch (e) {
      return ApplyResult(
        blockedReason: 'Cannot read the bridge, so nothing was written: $e',
      );
    }

    bool timedOut(Object e) => '$e'.contains('did not answer in time');
    final written = <String>[], failed = <String>[];
    ApplyResult pauseAt(Change current, {String? waitingReason}) {
      final completed = steps
          .takeWhile((step) => step.$1 != current)
          .map((step) => step.$1)
          .toSet();
      pending.removeWhere(completed.contains);
      onChange?.call();
      return ApplyResult(
        written: written,
        failed: failed,
        undoEntryId: undoId,
        waitingReason: waitingReason,
      );
    }

    var i = 0;
    while (i < steps.length) {
      final c = steps[i].$1;
      String? error;
      for (; i < steps.length && steps[i].$1 == c; i++) {
        final o = steps[i].$2;
        if (error != null) continue;
        final body = _resolve(o.body, created);
        var modePutInFlight = false;
        try {
          if (isMode(o)) {
            final desired = body['switch_mode']['mode'];
            final ownerId = h.byId(o.id!)?['owner']?['rid'] as String?;
            final name = ownerId == null ? c.summary : h.nameOf(ownerId);
            final deadline = Stopwatch()..start();
            var sent = false;
            while (true) {
              final live = await b.get(o.type, o.id!);
              final mode = live?['switch_mode'];
              if (mode?['status'] == 'set' && mode?['mode'] == desired) break;
              if (!sent && mode?['status'] == 'set') {
                modePutInFlight = true;
                await b.put(o.type, o.id!, body);
                modePutInFlight = false;
                sent = true;
                await undo.addWritten(undoId, o.type, o.id!, body);
                continue;
              }
              final prompt =
                  'Press and release “$name” to help it pick up its switch mode.';
              onSwitchWait?.call(prompt);
              if (deadline.elapsed >= switchTimeout) {
                return pauseAt(
                  c,
                  waitingReason:
                      'The bridge has not confirmed the switch mode. $prompt Then apply the queued changes again.',
                );
              }
              await Future<void>.delayed(const Duration(seconds: 1));
            }
          } else if (c is SetPowerOn && unavailable.containsKey(c.id)) {
            error = unavailable[c.id];
          } else if (o.method == 'DELETE') {
            await b.confirmedDelete(o.type, o.id!);
            await undo.addDeleted(undoId, o.type, o.id!);
          } else if (o.method == 'POST') {
            final id = await b.post(o.type, body);
            if (o.ref != null) created[o.ref!] = id;
            await undo.addCreated(undoId, o.type, id);
          } else {
            await b.put(o.type, o.id!, body);
            await undo.addWritten(undoId, o.type, o.id!, body);
          }
        } catch (e) {
          if (timedOut(e) && (!isMode(o) || modePutInFlight)) {
            error = 'may have been written (the bridge did not answer in time)';
            if (o.method == 'PUT') {
              await undo.addWritten(undoId, o.type, o.id!, body);
            } else {
              // look for the program the bridge may have created anyway
              try {
                for (final r in await b.getAll()) {
                  if (r['type'] == o.type &&
                      !knownIds.contains(r['id']) &&
                      owner(r) == owner(o.body)) {
                    await undo.addCreated(undoId, o.type, r['id'] as String);
                  }
                }
              } catch (_) {}
            }
          } else {
            error = '$e';
          }
        }
      }
      if (error == null) {
        written.add(c.summary);
      } else {
        failed.add('${c.summary}: $error');
        if (isMode(steps[i - 1].$2)) {
          return pauseAt(c);
        }
        if (c is SetPowerOn) continue;
        for (final c2 in steps.skip(i).map((x) => x.$1).toSet()) {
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
