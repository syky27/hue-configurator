import 'package:flutter_test/flutter_test.dart';
import 'package:hue_setup/core/bridge/local_bridge.dart';

void main() {
  test(
    '"may not have effect" from an unreachable light is a warning, not an error',
    () {
      final res = {
        'errors': [
          {
            'description':
                'device (light) x has communication issues, command (.on.on) may not have effect',
          },
        ],
        'data': [],
      };
      expect(realErrors(res), isEmpty);
    },
  );

  test('other bridge errors are errors', () {
    final res = {
      'errors': [
        {'description': 'invalid value for color.xy'},
        {
          'description':
              'device (light) x has communication issues, command (.on.on) may not have effect',
        },
      ],
    };
    expect(realErrors(res), ['invalid value for color.xy']);
  });
}
