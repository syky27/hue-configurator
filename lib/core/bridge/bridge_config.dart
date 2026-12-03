import 'dart:convert';
import 'dart:io';

/// Where the bridge is and the application key paired with it.
class BridgeConfig {
  const BridgeConfig({required this.ip, required this.appKey});
  final String ip;
  final String appKey;

  static BridgeConfig fromJson(Map<String, dynamic> j) => BridgeConfig(
    ip: j['ip'] as String,
    appKey: (j['appKey'] ?? j['key'] ?? j['username']) as String,
  );

  static BridgeConfig fromFile(String path) => fromJson(
    jsonDecode(File(path).readAsStringSync()) as Map<String, dynamic>,
  );

  Map<String, dynamic> toJson() => {'ip': ip, 'appKey': appKey};

  @override
  String toString() => 'BridgeConfig($ip)';
}
