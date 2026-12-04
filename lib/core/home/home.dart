import 'dart:convert';
import 'dart:math' show ln10, log, pow;

import '../bridge/bridge.dart';

class LightRow {
  const LightRow(
    this.deviceId,
    this.lightId,
    this.name,
    this.roomId,
    this.zoneIds,
    this.model,
  );
  final String deviceId;
  final String lightId;
  final String name;
  final String? roomId;
  final List<String> zoneIds;
  final String model;
}

class GroupRow {
  const GroupRow(
    this.id,
    this.type,
    this.name,
    this.deviceIds,
    this.lightCount,
  );
  final String id;
  final String type; // room | zone
  final String name;
  final List<String> deviceIds;
  final int lightCount;
}

class SwitchRow {
  const SwitchRow({
    required this.deviceId,
    required this.name,
    required this.model,
    required this.mode,
    required this.programId,
    required this.programName,
    required this.buttonIds,
    required this.rotaryId,
    required this.roomId,
  });
  final String deviceId;
  final String name;
  final String model;
  final String? mode;
  final String? programId;
  final String? programName;

  /// Button resource id by its `control_id` (1-based).
  final Map<int, String> buttonIds;
  final String? rotaryId;
  final String? roomId;

  bool get programNameMismatch => programName != null && programName != name;
}

class MotionArea {
  const MotionArea({
    required this.id,
    required this.name,
    required this.roomId,
    required this.enabled,
    required this.health,
    required this.sensorLightNames,
    required this.sensorDeviceIds,
    required this.convenienceId,
    required this.sensitivity,
    required this.sensitivityMax,
    required this.algorithmMode,
    required this.algorithmModes,
    required this.programId,
  });
  final String id;
  final String name;
  final String roomId;
  final bool enabled;
  final String health;
  final List<String> sensorLightNames;

  /// Devices whose lights act as this area's motion sensors.
  final List<String> sensorDeviceIds;
  final String? convenienceId;
  final int sensitivity;
  final int sensitivityMax;
  final String? algorithmMode;
  final List<String> algorithmModes;
  final String? programId;
}

/// A classic battery motion sensor (SML001/SML002/SML003): a device with a
/// `motion` service.
class MotionSensor {
  const MotionSensor({
    required this.id,
    required this.name,
    required this.model,
    required this.motionId,
    required this.enabled,
    required this.sensitivity,
    required this.sensitivityMax,
    required this.lastMotion,
    required this.lux,
    required this.temperature,
    required this.battery,
    required this.programId,
    required this.roomId,
    required this.darkThreshold,
  });
  final String id; // device id
  final String name;
  final String model;
  final String motionId;
  final bool enabled;
  final int? sensitivity;
  final int? sensitivityMax;
  final DateTime? lastMotion;
  final double? lux;
  final double? temperature;
  final int? battery;
  final String? programId;

  /// The room its program lights, else the room the device is in.
  final String? roomId;

  /// Light level (10000·log10(lux)+1) below which motion acts.
  final int? darkThreshold;
}

/// Lux from a Hue light level (10000·log10(lux)+1).
double luxOf(int lightLevel) => pow(10, (lightLevel - 1) / 10000).toDouble();
int lightLevelOf(double lux) => (10000 * log(lux) / ln10 + 1).round();

class DeviceRow {
  const DeviceRow({
    required this.id,
    required this.name,
    required this.model,
    required this.roomName,
    required this.battery,
    required this.connection,
    required this.firmware,
    required this.updateState,
    required this.factoryName,
    required this.isBridge,
  });
  final String id;
  final String name;
  final String model;
  final String? roomName;
  final int? battery;
  final String? connection;
  final String firmware;
  final String? updateState;
  final bool factoryName;
  final bool isBridge;

  bool get hasProblem =>
      (connection != null && connection != 'connected') ||
      (battery != null && battery! <= 20);
  bool get hasUpdate => updateState != null && updateState != 'no_update';
}

/// Read-only view of the whole bridge, built from raw resources.
class Home {
  Home(List<Map<String, dynamic>> resources)
    : _byId = {for (final r in resources) r['id'] as String: r} {
    for (final r in resources) {
      (_byType[r['type'] as String] ??= []).add(r);
      final owner = r['owner']?['rid'];
      if (owner is String) (_byOwner[owner] ??= []).add(r);
    }
  }

  final Map<String, Map<String, dynamic>> _byId;
  final Map<String, List<Map<String, dynamic>>> _byType = {};
  final Map<String, List<Map<String, dynamic>>> _byOwner = {};

  List<Map<String, dynamic>> get resources => _byId.values.toList();
  Map<String, dynamic>? byId(String id) => _byId[id];
  List<Map<String, dynamic>> ofType(String type) => _byType[type] ?? const [];

  Map<String, dynamic>? _owned(String ownerId, String type) {
    for (final r in _byOwner[ownerId] ?? const <Map<String, dynamic>>[]) {
      if (r['type'] == type) return r;
    }
    return null;
  }

  String nameOf(String id) {
    final r = _byId[id];
    if (r == null) return '(missing)';
    if (r['type'] == 'bridge_home') return 'Whole home';
    if (r['type'] == 'light' && r['owner'] != null) {
      return nameOf(r['owner']['rid'] as String);
    }
    return (r['metadata']?['name'] ?? r['name'] ?? r['type']) as String;
  }

  Iterable<String> _childIds(Map<String, dynamic> g) =>
      (g['children'] as List? ?? const []).map((c) => c['rid'] as String);

  String? roomOfDevice(String deviceId) {
    for (final r in ofType('room')) {
      if (_childIds(r).contains(deviceId)) return r['id'] as String;
    }
    return null;
  }

  /// Light service ids in a room (children are devices) or zone (children are lights).
  List<String> lightIdsIn(Map<String, dynamic> g) => [
    for (final c in g['children'] as List? ?? const [])
      if (c['rtype'] == 'light')
        c['rid'] as String
      else if (c['rtype'] == 'device')
        ...((_byOwner[c['rid']] ?? const [])
            .where((r) => r['type'] == 'light')
            .map((r) => r['id'] as String)),
  ];

  List<LightRow> lights() {
    final zonesOf = <String, List<String>>{};
    for (final z in ofType('zone')) {
      for (final l in lightIdsIn(z)) {
        (zonesOf[l] ??= []).add(z['id'] as String);
      }
    }
    return [
      for (final l in ofType('light'))
        if (_byId[l['owner']['rid']] case final dev?)
          LightRow(
            dev['id'] as String,
            l['id'] as String,
            nameOf(dev['id'] as String),
            roomOfDevice(dev['id'] as String),
            zonesOf[l['id']] ?? const [],
            dev['product_data']?['product_name'] as String? ?? '',
          ),
    ]..sort((a, b) => _natural(a.name, b.name));
  }

  List<GroupRow> _groups(String type) => [
    for (final g in ofType(type))
      GroupRow(
        g['id'] as String,
        type,
        nameOf(g['id'] as String),
        _childIds(g).toList(),
        lightIdsIn(g).length,
      ),
  ];
  List<GroupRow> rooms() => _groups('room');
  List<GroupRow> zones() => _groups('zone');

  /// Device ids in a room that have no light (switches, sensors).
  List<String> otherDevicesIn(String roomId) => [
    for (final d in _childIds(_byId[roomId] ?? const {}))
      if (_owned(d, 'light') == null && _byId[d]?['type'] == 'device') d,
  ];

  List<Map<String, dynamic>> scenesIn(String groupId) =>
      ofType('scene').where((s) => s['group']?['rid'] == groupId).toList();

  Map<String, dynamic>? programForDevice(String deviceId) {
    for (final b in ofType('behavior_instance')) {
      if (b['configuration']?['device']?['rid'] == deviceId) return b;
    }
    return null;
  }

  List<SwitchRow> switches() {
    final out = <SwitchRow>[];
    for (final d in ofType('device')) {
      final id = d['id'] as String;
      final buttons = {
        for (final b in (_byOwner[id] ?? const <Map<String, dynamic>>[]).where(
          (r) => r['type'] == 'button',
        ))
          (b['metadata']?['control_id'] as int? ?? 0): b['id'] as String,
      };
      if (buttons.isEmpty) continue;
      final prog = programForDevice(id);
      out.add(
        SwitchRow(
          deviceId: id,
          name: nameOf(id),
          model: d['product_data']?['product_name'] as String? ?? '',
          mode:
              _owned(id, 'switch_input_configuration')?['switch_mode']?['mode']
                  as String?,
          programId: prog?['id'] as String?,
          programName: prog?['metadata']?['name'] as String?,
          buttonIds: buttons,
          rotaryId: _owned(id, 'relative_rotary')?['id'] as String?,
          roomId: roomOfDevice(id),
        ),
      );
    }
    return out..sort((a, b) => _natural(a.name, b.name));
  }

  List<MotionArea> motionAreas() => [
    for (final a in ofType('motion_area_configuration'))
      () {
        final conv = (a['services'] as List? ?? const [])
            .map((s) => _byId[s['rid']])
            .firstWhere(
              (s) => s?['type'] == 'convenience_area_motion',
              orElse: () => null,
            );
        Map<String, dynamic>? prog;
        for (final b in ofType('behavior_instance')) {
          if (b['configuration']?['source']?['rid'] == a['id']) prog = b;
        }
        return MotionArea(
          id: a['id'] as String,
          name: a['name'] as String? ?? 'Motion area',
          roomId: a['group']?['rid'] as String? ?? '',
          enabled: a['enabled'] as bool? ?? false,
          health: a['health'] as String? ?? 'unknown',
          sensorLightNames: [
            for (final p in a['participants'] as List? ?? const [])
              if (_byId[p['resource']['rid']]?['owner']?['rid']
                  case final String dev)
                nameOf(dev),
          ],
          sensorDeviceIds: [
            for (final p in a['participants'] as List? ?? const [])
              if (_byId[p['resource']['rid']]?['owner']?['rid']
                  case final String dev)
                dev,
          ],
          convenienceId: conv?['id'] as String?,
          sensitivity: conv?['sensitivity']?['sensitivity'] as int? ?? 0,
          sensitivityMax: conv?['sensitivity']?['sensitivity_max'] as int? ?? 4,
          algorithmMode: conv?['algorithm_mode'] as String?,
          algorithmModes: (conv?['algorithm_mode_values'] as List? ?? const [])
              .cast<String>(),
          programId: prog?['id'] as String?,
        );
      }(),
  ];

  List<MotionSensor> motionSensors() => [
    for (final d in ofType('device'))
      if (_owned(d['id'] as String, 'motion') case final m?)
        () {
          final id = d['id'] as String;
          Map<String, dynamic>? prog;
          for (final b in ofType('behavior_instance')) {
            if (b['configuration']?['source']?['rid'] == id) prog = b;
          }
          final cfg = prog?['configuration'];
          final level =
              _owned(
                    id,
                    'light_level',
                  )?['light']?['light_level_report']?['light_level']
                  as int?;
          final changed = m['motion']?['motion_report']?['changed'] as String?;
          return MotionSensor(
            id: id,
            name: nameOf(id),
            model: d['product_data']?['product_name'] as String? ?? '',
            motionId: m['id'] as String,
            enabled: m['enabled'] as bool? ?? true,
            sensitivity: m['sensitivity']?['sensitivity'] as int?,
            sensitivityMax: m['sensitivity']?['sensitivity_max'] as int?,
            lastMotion: changed == null ? null : DateTime.tryParse(changed),
            lux: level == null ? null : luxOf(level),
            temperature:
                (_owned(
                          id,
                          'temperature',
                        )?['temperature']?['temperature_report']?['temperature']
                        as num?)
                    ?.toDouble(),
            battery:
                _owned(id, 'device_power')?['power_state']?['battery_level']
                    as int?,
            programId: prog?['id'] as String?,
            roomId:
                (cfg?['where'] as List?)?.firstOrNull?['group']?['rid']
                    as String? ??
                roomOfDevice(id),
            darkThreshold:
                cfg?['settings']?['daylight_sensitivity']?['dark_threshold']
                    as int?,
          );
        }(),
  ]..sort((a, b) => _natural(a.name, b.name));

  /// Lights that can act as motion sensors: device id → motion_area_candidate id.
  Map<String, String> motionCandidates() => {
    for (final c in ofType('motion_area_candidate'))
      if (c['owner']?['rid'] case final String dev) dev: c['id'] as String,
  };

  /// Names of the switches and motion areas whose programs recall `sceneId`.
  List<String> sceneUsers(String sceneId) => [
    for (final b in ofType('behavior_instance'))
      if (jsonEncode(b['configuration']).contains(sceneId))
        nameOf(
          (b['configuration']?['device']?['rid'] ??
                  b['configuration']?['source']?['rid'] ??
                  b['id'])
              as String,
        ),
  ];

  List<DeviceRow> devices() => [
    for (final d in ofType('device'))
      () {
        final id = d['id'] as String;
        final model = d['product_data']?['product_name'] as String? ?? '';
        final name = nameOf(id);
        final room = roomOfDevice(id);
        final isBridge = (_byOwner[id] ?? const []).any(
          (r) => r['type'] == 'bridge',
        );
        return DeviceRow(
          id: id,
          name: name,
          model: model,
          roomName: room == null ? null : nameOf(room),
          battery:
              _owned(id, 'device_power')?['power_state']?['battery_level']
                  as int?,
          connection: _owned(id, 'zigbee_connectivity')?['status'] as String?,
          firmware: d['product_data']?['software_version'] as String? ?? '',
          updateState:
              _owned(id, 'device_software_update')?['state'] as String?,
          factoryName:
              !isBridge &&
              RegExp('^${RegExp.escape(model)}( \\d+)?\$').hasMatch(name),
          isBridge: isBridge,
        );
      }(),
  ]..sort((a, b) => _natural(a.name, b.name));

  /// A new Home with bridge events applied (update merges, add inserts, delete removes).
  Home apply(List<Map<String, dynamic>> events) {
    final rs = {for (final e in _byId.entries) e.key: jsonCopy(e.value)};
    for (final e in events) {
      final id = e['id'] as String;
      final body = Map<String, dynamic>.of(e)..remove('_event');
      switch (e['_event']) {
        case 'delete':
          rs.remove(id);
        case 'add':
          rs[id] = body;
        default:
          if (rs[id] != null) deepMerge(rs[id]!, body);
      }
    }
    return Home(rs.values.toList());
  }
}

/// "spot 2" before "spot 10".
int _natural(String a, String b) {
  final re = RegExp(r'(\d+)|(\D+)');
  final x = re.allMatches(a.toLowerCase()).toList(),
      y = re.allMatches(b.toLowerCase()).toList();
  for (var i = 0; i < x.length && i < y.length; i++) {
    final p = x[i].group(0)!, q = y[i].group(0)!;
    final c = (x[i].group(1) != null && y[i].group(1) != null)
        ? int.parse(p).compareTo(int.parse(q))
        : p.compareTo(q);
    if (c != 0) return c;
  }
  return x.length.compareTo(y.length);
}
