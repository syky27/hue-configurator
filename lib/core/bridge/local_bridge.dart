import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:dart_hue/domain/repos/hue_http_repo.dart';
import 'package:dart_hue/domain/services/hue_http_client.dart';

import 'bridge.dart';
import 'bridge_config.dart';
import 'sse.dart';

/// Bridge errors that mean the request failed. "may not have effect" is the
/// bridge accepting a command for a light it cannot reach right now: a warning.
List<String> realErrors(Map<String, dynamic> res) => [
  // v2 answers {errors: [...]}, v1 [{error: {...}}] (we see the first item)
  for (final e in [...?res['errors'] as List?, ?res['error']])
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

  /// Firmware settings live only in the v1 API. Same TLS handling and
  /// timeout as the v2 calls (dart_hue's client), never the cloud.
  String get _v1Config => 'https://${config.ip}/api/${config.appKey}/config';

  @override
  Future<Map<String, dynamic>> softwareUpdate() async {
    final res = await _call(
      'GET config',
      () => HueHttpClient.get(
        url: _v1Config,
        applicationKey: config.appKey,
        token: null,
      ).timeout(HueHttpRepo.localTimeout),
    );
    return (res['swupdate2'] as Map?)?.cast<String, dynamic>() ?? {};
  }

  @override
  Future<void> putSoftwareUpdate(Map<String, dynamic> swupdate2) => _call(
    'PUT config swupdate2',
    () => HueHttpClient.put(
      url: _v1Config,
      applicationKey: config.appKey,
      token: null,
      body: jsonEncode({'swupdate2': swupdate2}),
    ).timeout(HueHttpRepo.localTimeout),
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
