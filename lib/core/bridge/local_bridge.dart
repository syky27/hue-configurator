import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:dart_hue/domain/repos/hue_http_repo.dart';

import 'bridge.dart';
import 'bridge_config.dart';
import 'sse.dart';

/// Bridge errors that mean the request failed. "may not have effect" is the
/// bridge accepting a command for a light it cannot reach right now: a warning.
List<String> realErrors(Map<String, dynamic> res) => [
  for (final e in res['errors'] as List? ?? const [])
    if (!'${e['description']}'.contains('may not have effect'))
      '${e['description']}',
];

/// The real bridge on the local network. Never uses the Philips cloud.
class LocalBridge implements Bridge {
  LocalBridge(this.config) {
    HueHttpRepo.localOnly = true;
    HueHttpRepo.localTimeout = const Duration(seconds: 10);
  }

  final BridgeConfig config;

  Map<String, dynamic> _check(Map<String, dynamic>? res, String what) {
    if (res == null) throw BridgeError('no answer from bridge for $what');
    final errors = realErrors(res);
    if (errors.isNotEmpty) throw BridgeError('$what: ${errors.join('; ')}');
    return res;
  }

  Future<Map<String, dynamic>> _call(
    String what,
    Future<Map<String, dynamic>?> Function() f,
  ) async {
    try {
      return _check(await f(), what);
    } on TimeoutException {
      throw BridgeError('bridge did not answer in time ($what)');
    } on SocketException catch (e) {
      throw BridgeError('cannot reach bridge ($what): ${e.message}');
    }
  }

  @override
  Future<List<Map<String, dynamic>>> getAll() async {
    final res = await _call(
      'GET all',
      () => HueHttpRepo.get(
        bridgeIpAddr: config.ip,
        applicationKey: config.appKey,
        resourceType: null,
        token: null,
      ),
    );
    return (res['data'] as List).cast<Map<String, dynamic>>();
  }

  @override
  Future<Map<String, dynamic>?> get(String type, String id) async {
    final res = await _call(
      'GET $type/$id',
      () => HueHttpRepo.get(
        bridgeIpAddr: config.ip,
        applicationKey: config.appKey,
        resourceType: null,
        pathToResource: '$type/$id',
        token: null,
      ),
    );
    final data = (res['data'] as List);
    return data.isEmpty ? null : (data.first as Map).cast<String, dynamic>();
  }

  @override
  Future<void> put(String type, String id, Map<String, dynamic> body) => _call(
    'PUT $type/$id',
    () => HueHttpRepo.put(
      bridgeIpAddr: config.ip,
      applicationKey: config.appKey,
      resourceType: null,
      pathToResource: '$type/$id',
      body: jsonEncode(body),
      token: null,
    ),
  );

  @override
  Future<String> post(String type, Map<String, dynamic> body) async {
    final res = await _call(
      'POST $type',
      () => HueHttpRepo.post(
        bridgeIpAddr: config.ip,
        applicationKey: config.appKey,
        resourceType: null,
        pathToResource: type,
        body: jsonEncode(body),
        token: null,
      ),
    );
    return (res['data'] as List).first['rid'] as String;
  }

  @override
  Future<void> delete(String type, String id) => _call(
    'DELETE $type/$id',
    () => HueHttpRepo.delete(
      bridgeIpAddr: config.ip,
      applicationKey: config.appKey,
      resourceType: null,
      pathToResource: '$type/$id',
      token: null,
    ),
  );

  /// The bridge's live event stream; reconnects 5 s after a drop.
  @override
  Stream<List<Map<String, dynamic>>> events() async* {
    final client = HttpClient()
      ..badCertificateCallback = (cert, host, port) =>
          host == config.ip &&
          (cert.issuer.contains('Philips Hue') ||
              cert.issuer.contains('root-bridge'));
    while (true) {
      try {
        final req = await client.getUrl(
          Uri.parse('https://${config.ip}/eventstream/clip/v2'),
        );
        req.headers
          ..set('hue-application-key', config.appKey)
          ..set('Accept', 'text/event-stream');
        final res = await req.close();
        final parser = SseParser();
        await for (final chunk in res.transform(utf8.decoder)) {
          final items = parser.add(chunk);
          if (items.isNotEmpty) yield items;
        }
      } catch (_) {
        // dropped or unreachable: retry below
      }
      await Future<void>.delayed(const Duration(seconds: 5));
    }
  }
}
