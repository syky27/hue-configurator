import 'scene_model.dart';

/// A scene's look without its lights: what a new scene starts from.
class SceneLook {
  const SceneLook({
    required this.name,
    required this.colors,
    required this.brightness,
    this.moving = false,
    this.speed = 0.5,
  });
  final String name;
  final List<XY> colors;

  /// 1..100
  final double brightness;
  final bool moving;

  /// 0..1
  final double speed;
}

/// A built-in gallery look. Colours are 0xRRGGBB; a speed means it moves.
class ScenePreset {
  const ScenePreset(this.name, this.rgb, this.brightness, {this.speed});
  final String name;
  final List<int> rgb;
  final double brightness;
  final double? speed;

  SceneLook get look => SceneLook(
    name: name,
    colors: [
      for (final c in rgb)
        rgbToXy(
          (c >> 16 & 0xFF) / 255,
          (c >> 8 & 0xFF) / 255,
          (c & 0xFF) / 255,
        ),
    ],
    brightness: brightness,
    moving: speed != null,
    speed: speed ?? 0.5,
  );
}

/// Our own looks (not the Hue app's gallery).
const scenePresets = <ScenePreset>[
  ScenePreset('Candlelight', [0xFF9A3C, 0xFFB25E, 0xE8742A], 35),
  ScenePreset('Warm evening', [0xFFB46B, 0xFF8A3D, 0xE0577A], 55),
  ScenePreset('Sunrise', [0xFFCF8A, 0xFF9E5E, 0xF0708A, 0x9C6BD6], 60),
  ScenePreset(
    'Ocean',
    [0x1E90C8, 0x2FC4C9, 0x2A5FD0, 0x7FD8E6],
    60,
    speed: 0.3,
  ),
  ScenePreset('Forest', [0x3FA34D, 0x9CCB4A, 0x2E7D5B, 0xD9C36A], 55),
  ScenePreset('Lavender', [0x9B7BE0, 0xC59BE8, 0xE7A6D5], 50),
  ScenePreset('Neon', [0xFF2BD6, 0x3A5BFF, 0x00E5FF, 0xB026FF], 80, speed: 0.6),
  ScenePreset('Movie night', [0x2A3BD9, 0x6A2FD0, 0xFF7A2E], 20),
  ScenePreset('Focus', [0xF4F7FF, 0xDDE8FF], 100),
  ScenePreset(
    'Fireplace',
    [0xFF5A1F, 0xFF8C2E, 0xFFB347, 0xD9361E],
    45,
    speed: 0.7,
  ),
  ScenePreset(
    'Northern sky',
    [0x36E0A0, 0x2AB5D9, 0x7A4BE0, 0x1A7F6A],
    50,
    speed: 0.25,
  ),
  ScenePreset('Citrus', [0xFFD23F, 0xFF9F1C, 0xA3E048], 80),
];

/// The look of an existing scene: its palette, or else the distinct colours
/// and whites of its lights that are on (at most 9, the bridge's limit).
SceneLook lookFromScene(Map<String, dynamic> scene) {
  final d = dynamicFromScene(scene);
  final on = settingsFromScene(scene).values.where((s) => s.on).toList();
  final colors = d.palette.isNotEmpty
      ? d.palette
      : {
          for (final s in on) ...[
            ?s.xy,
            ...?s.gradient,
            if (s.mirek != null)
              () {
                final (r, g, b) = mirekToRgb(s.mirek!);
                return rgbToXy(r, g, b);
              }(),
          ],
        }.toList();
  return SceneLook(
    name: scene['metadata']?['name'] as String? ?? '',
    colors: colors.take(9).toList(),
    brightness: on.isEmpty
        ? 100
        : on.map((s) => s.brightness).reduce((a, b) => a + b) / on.length,
    moving: d.on,
    speed: d.speed,
  );
}

/// `base`, or `base 2`, `base 3`… whichever is not taken yet.
String uniqueSceneName(String base, Iterable<String> taken) {
  final t = taken.toSet();
  if (!t.contains(base)) return base;
  var n = 2;
  while (t.contains('$base $n')) {
    n++;
  }
  return '$base $n';
}
