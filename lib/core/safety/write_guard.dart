import '../bridge/bridge.dart';

class WriteBlocked implements Exception {
  WriteBlocked(this.reason);
  final String reason;
  @override
  String toString() => 'Write blocked: $reason';
}

/// Every write the app makes passes through here. Writes are off until
/// [enableWrites], which takes a snapshot first. With an allow-list (dev
/// mode) only those `type/id` resources can be written.
class GuardedBridge implements Bridge {
  GuardedBridge(this._inner, {required this.takeSnapshot, this.allowList});

  final Bridge _inner;
  final Future<void> Function() takeSnapshot;
  final Set<String>? allowList;
  bool _enabled = false;
  DateTime? snapshotAt;

  /// Called when [writesEnabled] changes.
  void Function()? onChange;

  bool get writesEnabled => _enabled;
  bool get devMode => allowList != null;

  Future<void> enableWrites() async {
    await takeSnapshot();
    snapshotAt = DateTime.now();
    _enabled = true;
    onChange?.call();
  }

  void disableWrites() {
    _enabled = false;
    onChange?.call();
  }

  static const _neverDelete = {'device', 'room', 'zone', 'scene'};

  void _check(String method, String type, String id) {
    if (!_enabled) throw WriteBlocked('changes are not allowed (read-only)');
    if (type == 'device_software_update') {
      throw WriteBlocked('firmware updates are not started from here');
    }
    if (method == 'DELETE' && _neverDelete.contains(type)) {
      throw WriteBlocked('deleting a $type needs a confirmed delete');
    }
    if (allowList != null && !allowList!.contains('$type/$id')) {
      throw WriteBlocked('$type/$id is not on the allow-list');
    }
  }

  @override
  Future<List<Map<String, dynamic>>> getAll() => _inner.getAll();
  @override
  Future<Map<String, dynamic>?> get(String type, String id) =>
      _inner.get(type, id);
  @override
  Stream<List<Map<String, dynamic>>> events() => _inner.events();

  @override
  Future<void> put(String type, String id, Map<String, dynamic> body) async {
    _check('PUT', type, id);
    await _inner.put(type, id, body);
  }

  @override
  Future<String> post(String type, Map<String, dynamic> body) async {
    _check('POST', type, '*');
    return _inner.post(type, body);
  }

  @override
  Future<void> delete(String type, String id) async {
    _check('DELETE', type, id);
    await _inner.delete(type, id);
  }

  /// A delete the user confirmed in a dialog. Never allowed in dev mode.
  Future<void> confirmedDelete(String type, String id) async {
    if (!_enabled) throw WriteBlocked('changes are not allowed (read-only)');
    if (allowList != null) {
      throw WriteBlocked('deleting is disabled in dev mode');
    }
    await _inner.delete(type, id);
  }
}
