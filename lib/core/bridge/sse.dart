import 'dart:convert';

/// Turns the bridge's `text/event-stream` text into resource change entries.
/// Each entry is one item of an event's `data` list, with `_event` set to the
/// event type (`update`, `add`, `delete`).
class SseParser {
  String _buf = '';

  List<Map<String, dynamic>> add(String chunk) {
    _buf += chunk.replaceAll('\r\n', '\n');
    final out = <Map<String, dynamic>>[];
    int end;
    while ((end = _buf.indexOf('\n\n')) >= 0) {
      final block = _buf.substring(0, end);
      _buf = _buf.substring(end + 2);
      final data = block
          .split('\n')
          .where((l) => l.startsWith('data:'))
          .map((l) => l.substring(5).trim())
          .join();
      if (data.isEmpty) continue;
      try {
        for (final ev in jsonDecode(data) as List) {
          for (final item in (ev['data'] as List? ?? const [])) {
            out.add({
              ...(item as Map).cast<String, dynamic>(),
              '_event': ev['type'],
            });
          }
        }
      } on FormatException {
        // shortcut: a malformed event is dropped; the next full reload repairs state
      }
    }
    return out;
  }
}
