import 'package:flutter_test/flutter_test.dart';
import 'package:hue_setup/core/home/home.dart';
import 'package:hue_setup/core/scenes/presets.dart';
import 'package:hue_setup/core/scenes/scene_model.dart';

import '../support/fixture.dart';

void main() {
  final h = Home(loadFixture());
  final kitchen = h.rooms().firstWhere((r) => r.name == 'Kitchen').id;
  Map<String, dynamic> kitchenScene(String name) =>
      h.scenesIn(kitchen).firstWhere((s) => s['metadata']['name'] == name);

  Map<String, dynamic> sceneWith(List<Map<String, dynamic>> actions) => {
    'metadata': {'name': 'Test'},
    'actions': [
      for (final (i, a) in actions.indexed)
        {
          'target': {'rid': 'l$i', 'rtype': 'light'},
          'action': a,
        },
    ],
  };

  test('every preset is valid', () {
    expect(scenePresets, hasLength(12));
    expect(scenePresets.map((p) => p.name).toSet(), hasLength(12));
    for (final p in scenePresets) {
      expect(p.rgb.length, inInclusiveRange(2, 5), reason: p.name);
      expect(p.rgb.every((c) => c >= 0 && c <= 0xFFFFFF), isTrue);
      expect(p.brightness, inInclusiveRange(1, 100), reason: p.name);
      if (p.speed != null) expect(p.speed, inInclusiveRange(0, 1));
    }
  });

  test('a preset look turns rgb into xy', () {
    final p = scenePresets.first;
    expect(p.look.name, p.name);
    expect(p.look.colors, hasLength(p.rgb.length));
    expect(p.look.brightness, p.brightness);
    for (final p in scenePresets) {
      expect(p.look.moving, p.speed != null, reason: p.name);
    }
  });

  test('a white-only scene gives warm whites', () {
    final relax = kitchenScene('Relax');
    final on = settingsFromScene(relax).values.where((s) => s.on).toList();
    final look = lookFromScene(relax);
    expect(look.colors, isNotEmpty);
    for (final c in look.colors) {
      final m = on.firstWhere((s) => s.mirek != null).mirek!;
      expect(xyToMirek(c.x, c.y), closeTo(m, 3));
    }
    expect(
      look.brightness,
      closeTo(
        on.map((s) => s.brightness).reduce((a, b) => a + b) / on.length,
        0.001,
      ),
    );
  });

  test('a scene with a palette uses the palette', () {
    final s = Map<String, dynamic>.of(kitchenScene('Relax'))
      ..['palette'] = {
        'color': [
          {
            'color': {
              'xy': {'x': 0.6, 'y': 0.3},
            },
          },
          {
            'color': {
              'xy': {'x': 0.2, 'y': 0.1},
            },
          },
        ],
      };
    expect(lookFromScene(s).colors, [(x: 0.6, y: 0.3), (x: 0.2, y: 0.1)]);
  });

  test('an all-off scene gives no colours', () {
    final s = sceneWith([
      {
        'on': {'on': false},
      },
      {
        'on': {'on': false},
      },
    ]);
    expect(lookFromScene(s).colors, isEmpty);
  });

  test('colours are distinct and capped at 9', () {
    final s = sceneWith([
      for (var l = 0; l < 4; l++)
        {
          'on': {'on': true},
          'gradient': {
            'points': [
              for (var p = 0; p < 5; p++)
                {
                  'color': {
                    'xy': {'x': 0.1 + l * 0.1, 'y': 0.1 + p * 0.05},
                  },
                },
            ],
          },
        },
    ]);
    final look = lookFromScene(s);
    expect(look.colors, hasLength(9));
    expect(look.colors.toSet(), hasLength(9));
    expect(look.colors.first, (x: 0.1, y: 0.1));
  });

  test('name and motion are copied', () {
    final s = kitchenScene('Relax');
    final d = dynamicFromScene(s);
    final look = lookFromScene(s);
    expect(look.name, 'Relax');
    expect((look.moving, look.speed), (d.on, d.speed));
  });

  test('unique names', () {
    expect(uniqueSceneName('Ocean', []), 'Ocean');
    expect(uniqueSceneName('Ocean', ['Ocean']), 'Ocean 2');
    expect(uniqueSceneName('Ocean', ['Ocean', 'Ocean 2']), 'Ocean 3');
  });
}
