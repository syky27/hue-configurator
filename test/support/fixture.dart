import 'dart:convert';
import 'dart:io';

/// Resources of Syky's bridge (sanitised), as a fresh deep copy.
List<Map<String, dynamic>> loadFixture() {
  final raw = jsonDecode(File('test/fixtures/home.json').readAsStringSync());
  return (raw['data'] as List).cast<Map<String, dynamic>>();
}

Map<String, dynamic> findNamed(
  List<Map<String, dynamic>> rs,
  String type,
  String name,
) => rs.firstWhere(
  (r) => r['type'] == type && (r['metadata']?['name'] ?? r['name']) == name,
);

Future<Directory> createTempDir() => Directory.systemTemp.createTemp('hue');
