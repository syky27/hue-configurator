/// One Hue bridge, spoken to in raw CLIP v2 JSON maps.
abstract class Bridge {
  Future<List<Map<String, dynamic>>> getAll();
  Future<Map<String, dynamic>?> get(String type, String id);
  Future<void> put(String type, String id, Map<String, dynamic> body);

  /// Creates a resource and returns its id.
  Future<String> post(String type, Map<String, dynamic> body);
  Future<void> delete(String type, String id);

  /// Bridge events, each list holding the `data` entries of one event with
  /// `_event` set to `update`, `add` or `delete`.
  Stream<List<Map<String, dynamic>>> events();

  /// The bridge's firmware update settings: `swupdate2` of the v1
  /// `/api/<key>/config` (`state`, `autoinstall`, `bridge`).
  Future<Map<String, dynamic>> softwareUpdate();

  /// Writes `swupdate2` of the v1 config. Firmware updates can't be undone:
  /// only [GuardedBridge.installUpdates] and [GuardedBridge.setAutoInstall]
  /// call this.
  Future<void> putSoftwareUpdate(Map<String, dynamic> swupdate2);
}

class BridgeError implements Exception {
  BridgeError(this.message);
  final String message;
  @override
  String toString() => 'BridgeError: $message';
}

/// Deep copy of a JSON value.
T jsonCopy<T>(T v) {
  if (v is Map) {
    return {for (final e in v.entries) e.key as String: jsonCopy(e.value)} as T;
  }
  if (v is List) return v.map(jsonCopy).toList() as T;
  return v;
}

/// Merges `patch` into `target` the way the bridge applies a PUT: maps merge,
/// everything else (lists included) replaces.
void deepMerge(Map<String, dynamic> target, Map<String, dynamic> patch) {
  for (final e in patch.entries) {
    final cur = target[e.key];
    if (cur is Map<String, dynamic> && e.value is Map<String, dynamic>) {
      deepMerge(cur, e.value as Map<String, dynamic>);
    } else {
      target[e.key] = jsonCopy(e.value);
    }
  }
}
