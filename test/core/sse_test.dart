import 'package:flutter_test/flutter_test.dart';
import 'package:hue_setup/core/bridge/sse.dart';

const _two =
    ': hi\n\n'
    'id: 1:0\n'
    'data: [{"creationtime":"x","data":[{"id":"a","type":"light","on":{"on":true}}],"id":"e1","type":"update"},'
    '{"creationtime":"x","data":[{"id":"b","type":"device"}],"id":"e2","type":"delete"}]\n\n';

void main() {
  test('parses two events in one chunk and tags them', () {
    final out = SseParser().add(_two);
    expect(out.map((e) => e['id']), ['a', 'b']);
    expect(out.first['_event'], 'update');
    expect(out.last['_event'], 'delete');
  });

  test('buffers partial lines across chunks', () {
    final p = SseParser();
    expect(p.add(_two.substring(0, 40)), isEmpty);
    expect(p.add(_two.substring(40)).length, 2);
  });

  test('ignores comments and malformed data', () {
    expect(SseParser().add(': ping\n\ndata: not json\n\n'), isEmpty);
  });
}
