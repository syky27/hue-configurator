import 'dart:math';

typedef XY = ({double x, double y});

/// What one light can show, as the bridge reports it.
class LightCaps {
  const LightCaps({
    required this.color,
    required this.whiteRange,
    required this.minDim,
    required this.gradientPoints,
    this.gradientModes = const [],
  });

  final bool color;

  /// Colour temperature range in mirek (min = coolest), or null if none.
  final ({int min, int max})? whiteRange;
  final double minDim;
  final int gradientPoints;

  /// Gradient modes the light reports, e.g. interpolated_palette.
  final List<String> gradientModes;

  bool get white => whiteRange != null;

  static LightCaps of(Map<String, dynamic> light) {
    final ms = light['color_temperature']?['mirek_schema'] as Map?;
    return LightCaps(
      color: light['color'] != null,
      whiteRange: ms == null
          ? null
          : (min: ms['mirek_minimum'] as int, max: ms['mirek_maximum'] as int),
      minDim: ((light['dimming']?['min_dim_level'] ?? 0) as num).toDouble(),
      gradientPoints: light['color'] != null
          ? (light['gradient']?['points_capable'] as int? ?? 0)
          : 0,
      gradientModes: [
        ...?(light['gradient']?['mode_values'] as List?)?.cast<String>(),
      ],
    );
  }

  /// What a group of lights all support (for the picker).
  static LightCaps common(Iterable<LightCaps> caps) {
    final list = caps.toList();
    final ranges = list.map((c) => c.whiteRange);
    return LightCaps(
      color: list.isNotEmpty && list.every((c) => c.color),
      whiteRange: list.isEmpty || ranges.any((r) => r == null)
          ? null
          : (
              min: ranges.map((r) => r!.min).reduce(max),
              max: ranges.map((r) => r!.max).reduce(min),
            ),
      minDim: list.map((c) => c.minDim).fold(0, max),
      gradientPoints: list.isNotEmpty && list.every((c) => c.gradientPoints > 0)
          ? list.map((c) => c.gradientPoints).reduce(min)
          : 0,
    );
  }
}

/// What a scene wants one light to do, before it is fitted to the light.
class LightSetting {
  const LightSetting({
    required this.on,
    required this.brightness,
    this.xy,
    this.mirek,
    this.gradient,
    this.gradientMode,
  });
  final bool on;
  final double brightness;
  final XY? xy;
  final int? mirek;
  final List<XY>? gradient;
  final String? gradientMode;

  LightSetting copyWith({
    bool? on,
    double? brightness,
    XY? xy,
    int? mirek,
    List<XY>? gradient,
    String? gradientMode,
    bool white = false,
  }) => LightSetting(
    on: on ?? this.on,
    brightness: brightness ?? this.brightness,
    xy: white ? null : xy ?? this.xy,
    mirek: mirek ?? (xy != null || gradient != null ? null : this.mirek),
    gradient: white || xy != null ? null : gradient ?? this.gradient,
    gradientMode: white || xy != null
        ? null
        : gradientMode ?? this.gradientMode,
  );
}

/// Nearest colour temperature (mirek) of a colour, McCamy's formula.
int xyToMirek(double x, double y) {
  final n = (x - 0.3320) / (0.1858 - y);
  var cct = 449 * pow(n, 3) + 3525 * pow(n, 2) + 6823.3 * n + 5520.33;
  if (cct.isNaN || cct < 1000) cct = 1000;
  if (cct > 20000) cct = 20000;
  return (1e6 / cct).round();
}

/// The scene action for one light: only what the light supports, clamped to
/// its reported ranges. A colour for a white-only light becomes its nearest
/// warmth; a brightness-only light gets just on and brightness.
///
/// The `gradient: {points: [{color: {xy}}], mode}` part follows the CLIP v2
/// docs; a real bridge stored 3 points with `interpolated_palette` as sent
/// (2026-12-04). A scene must have an action for every light of its group.
Map<String, dynamic> actionFor(LightCaps caps, LightSetting s) {
  if (!s.on) {
    return {
      'on': {'on': false},
    };
  }
  final out = <String, dynamic>{
    'on': {'on': true},
    'dimming': {
      'brightness': max(s.brightness, caps.minDim).clamp(0, 100).toDouble(),
    },
  };
  int clampMirek(int m) => m.clamp(caps.whiteRange!.min, caps.whiteRange!.max);
  Map<String, dynamic> xyJson(XY c) => {'x': c.x, 'y': c.y};
  final xy = s.xy ?? s.gradient?.firstOrNull;
  if (s.gradient != null && caps.gradientPoints > 0) {
    out['gradient'] = {
      'points': [
        for (final p in s.gradient!.take(caps.gradientPoints))
          {
            'color': {'xy': xyJson(p)},
          },
      ],
      if (caps.gradientModes.contains(s.gradientMode)) 'mode': s.gradientMode,
    };
  } else if (xy != null) {
    if (caps.color) {
      out['color'] = {'xy': xyJson(xy)};
    } else if (caps.white) {
      out['color_temperature'] = {'mirek': clampMirek(xyToMirek(xy.x, xy.y))};
    }
  } else if (s.mirek != null && caps.white) {
    out['color_temperature'] = {'mirek': clampMirek(s.mirek!)};
  }
  return out;
}

/// Gives each light a palette colour in turn; gradient lights get the palette
/// across their points, white-only lights the nearest warmth, and
/// brightness-only lights just the brightness.
Map<String, LightSetting> spreadPalette(
  List<XY> palette,
  List<String> lightIds,
  Map<String, LightCaps> caps, {
  required double brightness,
}) {
  final out = <String, LightSetting>{};
  if (palette.isEmpty) return out;
  var i = 0, j = 0;
  for (final id in lightIds) {
    final c = caps[id]!;
    if (c.color && c.gradientPoints > 0) {
      out[id] = LightSetting(
        on: true,
        brightness: brightness,
        gradient: [
          for (var k = 0; k < c.gradientPoints; k++)
            palette[(i + k) % palette.length],
        ],
      );
      i++;
    } else if (c.color) {
      out[id] = LightSetting(
        on: true,
        brightness: brightness,
        xy: palette[i++ % palette.length],
      );
    } else if (c.white) {
      final p = palette[j++ % palette.length];
      out[id] = LightSetting(
        on: true,
        brightness: brightness,
        mirek: xyToMirek(p.x, p.y),
      );
    } else {
      out[id] = LightSetting(on: true, brightness: brightness);
    }
  }
  return out;
}

XY? _xy(Object? m) => m is Map && m['x'] != null
    ? (x: (m['x'] as num).toDouble(), y: (m['y'] as num).toDouble())
    : null;

/// The scene's light settings by light id.
Map<String, LightSetting> settingsFromScene(Map<String, dynamic> scene) => {
  for (final a in scene['actions'] as List? ?? const [])
    a['target']['rid'] as String: () {
      final x = a['action'] as Map;
      return LightSetting(
        on: x['on']?['on'] as bool? ?? true,
        brightness: ((x['dimming']?['brightness'] ?? 100) as num).toDouble(),
        xy: _xy(x['color']?['xy']),
        mirek: x['color_temperature']?['mirek'] as int?,
        gradient: (x['gradient']?['points'] as List?)
            ?.map((p) => _xy(p['color']?['xy'])!)
            .toList(),
        gradientMode: x['gradient']?['mode'] as String?,
      );
    }(),
};

/// Moving colours of a scene: its palette colours, speed (0..1) and whether
/// it starts moving by itself.
({List<XY> palette, double speed, bool on}) dynamicFromScene(
  Map<String, dynamic> scene,
) => (
  palette: [
    for (final c in scene['palette']?['color'] as List? ?? const [])
      ?_xy(c['color']?['xy']),
  ],
  speed: ((scene['speed'] ?? 0.5) as num).toDouble(),
  on: scene['auto_dynamic'] == true,
);

/// Scene body fields for moving colours. Off writes only `auto_dynamic:
/// false`, so a palette set in the Hue app stays. The palette shape matches
/// the fixture's scenes; a real bridge accepted `auto_dynamic: true` with a
/// 4-colour palette and speed (2026-12-04); seeing it move is untested.
Map<String, dynamic> dynamicBody({
  required bool on,
  required List<XY> palette,
  required double speed,
  required double brightness,
}) => !on || palette.isEmpty
    ? {'auto_dynamic': false}
    : {
        'palette': {
          'color': [
            // the bridge takes at most 9 palette colours
            for (final c in palette.take(9))
              {
                'color': {
                  'xy': {'x': c.x, 'y': c.y},
                },
                'dimming': {'brightness': brightness},
              },
          ],
          'dimming': [],
          'color_temperature': [],
          'effects': [],
        },
        'speed': speed.clamp(0, 1).toDouble(),
        'auto_dynamic': true,
      };

List<Map<String, dynamic>> sceneActions(
  Map<String, Map<String, dynamic>> actions,
) => [
  for (final e in actions.entries)
    {
      'target': {'rid': e.key, 'rtype': 'light'},
      'action': e.value,
    },
];

/// POST body for a new scene.
Map<String, dynamic> sceneBody({
  required String name,
  required String groupId,
  required String groupType,
  required Map<String, Map<String, dynamic>> actions,
}) => {
  'metadata': {'name': name},
  'group': {'rid': groupId, 'rtype': groupType},
  'actions': sceneActions(actions),
};

/// sRGB (0..1) to CIE xy, for the colour wheel.
XY rgbToXy(double r, double g, double b) {
  double lin(double c) =>
      c > 0.04045 ? pow((c + 0.055) / 1.055, 2.4).toDouble() : c / 12.92;
  final (lr, lg, lb) = (lin(r), lin(g), lin(b));
  final x = lr * 0.4124 + lg * 0.3576 + lb * 0.1805;
  final y = lr * 0.2126 + lg * 0.7152 + lb * 0.0722;
  final z = lr * 0.0193 + lg * 0.1192 + lb * 0.9505;
  final s = x + y + z;
  return s == 0 ? (x: 0.3127, y: 0.3290) : (x: x / s, y: y / s);
}

/// CIE xy to sRGB (0..1), full brightness, for swatches.
(double, double, double) xyToRgb(double x, double y) {
  final z = 1 - x - y;
  final yy = 1.0, xx = yy / y * x, zz = yy / y * z;
  var r = xx * 3.2406 - yy * 1.5372 - zz * 0.4986;
  var g = -xx * 0.9689 + yy * 1.8758 + zz * 0.0415;
  var b = xx * 0.0557 - yy * 0.2040 + zz * 1.0570;
  final m = [r, g, b, 1e-9].reduce(max);
  double gam(double c) =>
      c <= 0.0031308 ? 12.92 * c : 1.055 * pow(c, 1 / 2.4) - 0.055;
  r = gam(max(0, r / m));
  g = gam(max(0, g / m));
  b = gam(max(0, b / m));
  return (
    r.clamp(0, 1).toDouble(),
    g.clamp(0, 1).toDouble(),
    b.clamp(0, 1).toDouble(),
  );
}

/// Colour temperature (mirek) to the CIE xy on the white line (Kim et al.
/// cubic fit, valid 1667–25000 K).
XY mirekToXy(int mirek) {
  final t = (1e6 / mirek).clamp(1667, 25000).toDouble();
  final k = 1e3 / t;
  final x = t <= 4000
      ? -0.2661239 * k * k * k - 0.2343589 * k * k + 0.8776956 * k + 0.179910
      : -3.0258469 * k * k * k + 2.1070379 * k * k + 0.2226347 * k + 0.240390;
  final y = t <= 2222
      ? -1.1063814 * x * x * x -
            1.34811020 * x * x +
            2.18555832 * x -
            0.20219683
      : t <= 4000
      ? -0.9549476 * x * x * x -
            1.37418593 * x * x +
            2.09137015 * x -
            0.16748867
      : 3.0817580 * x * x * x -
            5.87338670 * x * x +
            3.75112997 * x -
            0.37001483;
  return (x: x, y: y);
}

/// Colour temperature (mirek) to sRGB (0..1), for swatches.
(double, double, double) mirekToRgb(int mirek) {
  final t = 1e6 / mirek / 100;
  final r = t <= 66 ? 255.0 : 329.7 * pow(t - 60, -0.1332);
  final g = t <= 66 ? 99.47 * log(t) - 161.1 : 288.1 * pow(t - 60, -0.0755);
  final b = t >= 66 ? 255.0 : (t <= 19 ? 0.0 : 138.5 * log(t - 10) - 305);
  double c(num v) => (v.clamp(0, 255) / 255).toDouble();
  return (c(r), c(g), c(b));
}
