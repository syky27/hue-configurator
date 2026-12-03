// Usage: dart run tool/make_fixture.dart <snapshot.json> <out.json>
// Copies a bridge snapshot for tests: MAC addresses and the bridge id removed.
import 'dart:convert';
import 'dart:io';

void main(List<String> args) {
  final raw = jsonDecode(File(args[0]).readAsStringSync()) as Map<String, dynamic>;
  final data = (raw['data'] ?? raw['resources']) as List;
  var n = 0;
  Object? scrub(Object? v) {
    if (v is Map) {
      return {
        for (final e in v.entries)
          if (e.key != 'bridge_id')
            e.key: e.key == 'mac_address'
                ? '00:00:00:00:00:${(n++ % 256).toRadixString(16).padLeft(2, '0')}'
                : scrub(e.value),
      };
    }
    if (v is List) return v.map(scrub).toList();
    return v;
  }

  File(args[1]).writeAsStringSync(const JsonEncoder.withIndent(' ').convert({'errors': [], 'data': scrub(data)}));
  stdout.writeln('${data.length} resources written to ${args[1]}');
}
