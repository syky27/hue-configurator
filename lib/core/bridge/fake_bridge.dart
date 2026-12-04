import 'dart:async';
import 'dart:math';

import 'bridge.dart';

typedef WriteRecord = ({
  String method,
  String type,
  String id,
  Map<String, dynamic>? body,
});

/// In-memory bridge for tests and the `--fake` demo mode. Writes change only
/// this copy and are announced on [events] like the real event stream.
class FakeBridge implements Bridge {
  FakeBridge(List<Map<String, dynamic>> resources)
    : _rs = {for (final r in resources) r['id'] as String: jsonCopy(r)};

  final Map<String, Map<String, dynamic>> _rs;
  final List<WriteRecord> writes = [];
  final _events = StreamController<List<Map<String, dynamic>>>.broadcast();
  int? _failIn;
  int? _timeoutIn;

  /// Every call throws, like an unreachable bridge.
  bool offline = false;

  /// The write after `n` successful ones is applied but then reports a
  /// timeout, like a slow real bridge.
  void timeoutAfter(int n) => _timeoutIn = n;

  void _reachable() {
    if (offline) throw BridgeError('cannot reach bridge (fake offline)');
  }

  /// Throws a timeout after the write if [timeoutAfter] says so.
  void _maybeTimeout() {
    if (_timeoutIn == null) return;
    if (_timeoutIn == 0) {
      _timeoutIn = null;
      throw BridgeError('bridge did not answer in time (fake)');
    }
    _timeoutIn = _timeoutIn! - 1;
  }

  /// The write after `n` successful ones throws [BridgeError].
  void failAfter(int n) => _failIn = n;

  void _write(
    String method,
    String type,
    String id,
    Map<String, dynamic>? body,
  ) {
    if (_failIn != null) {
      if (_failIn == 0) {
        _failIn = null;
        throw BridgeError('fake failure on $method $type/$id');
      }
      _failIn = _failIn! - 1;
    }
    writes.add((
      method: method,
      type: type,
      id: id,
      body: body == null ? null : jsonCopy(body),
    ));
  }

  @override
  Future<List<Map<String, dynamic>>> getAll() async {
    _reachable();
    return _rs.values.map(jsonCopy).toList();
  }

  @override
  Future<Map<String, dynamic>?> get(String type, String id) async {
    _reachable();
    final r = _rs[id];
    return r != null && r['type'] == type ? jsonCopy(r) : null;
  }

  @override
  Future<void> put(String type, String id, Map<String, dynamic> body) async {
    final r = _rs[id];
    if (r == null || r['type'] != type) {
      throw BridgeError('$type/$id not found');
    }
    _write('PUT', type, id, body);
    deepMerge(r, body);
    _events.add([
      {...jsonCopy(body), 'id': id, 'type': type, '_event': 'update'},
    ]);
    _maybeTimeout();
  }

  @override
  Future<String> post(String type, Map<String, dynamic> body) async {
    final id = _uuid();
    _write('POST', type, id, body);
    _rs[id] = {...jsonCopy(body), 'id': id, 'type': type};
    _events.add([
      {...jsonCopy(_rs[id]!), '_event': 'add'},
    ]);
    _maybeTimeout();
    return id;
  }

  @override
  Future<void> delete(String type, String id) async {
    if (_rs[id]?['type'] != type) throw BridgeError('$type/$id not found');
    _write('DELETE', type, id, null);
    _rs.remove(id);
    _events.add([
      {'id': id, 'type': type, '_event': 'delete'},
    ]);
  }

  @override
  Stream<List<Map<String, dynamic>>> events() => _events.stream;

  /// The v1 `swupdate2` config; writes are recorded as `config/swupdate2`.
  final Map<String, dynamic> swupdate2 = {
    'state': 'noupdates',
    'autoinstall': {'on': false, 'updatetime': 'T14:00:00'},
    'bridge': {'state': 'noupdates'},
  };

  @override
  Future<Map<String, dynamic>> softwareUpdate() async {
    _reachable();
    return jsonCopy(swupdate2);
  }

  @override
  Future<void> putSoftwareUpdate(Map<String, dynamic> body) async {
    _reachable();
    _write('PUT', 'config', 'swupdate2', body);
    deepMerge(swupdate2, jsonCopy(body));
  }

  static final _rnd = Random();
  static String _uuid() {
    String h(int n) =>
        List.generate(n, (_) => _rnd.nextInt(16).toRadixString(16)).join();
    return '${h(8)}-${h(4)}-4${h(3)}-a${h(3)}-${h(12)}';
  }
}
