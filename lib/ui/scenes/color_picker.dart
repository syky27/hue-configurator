import 'dart:math';

import 'package:flutter/material.dart';

import '../../core/scenes/scene_model.dart';

/// Swatch colour for a light setting.
Color swatchOf(LightSetting s) {
  if (!s.on) return const Color(0xFF3F3E3A);
  final c = s.xy ?? s.gradient?.firstOrNull;
  final (r, g, b) = c != null
      ? xyToRgb(c.x, c.y)
      : s.mirek != null
      ? mirekToRgb(s.mirek!)
      : (1.0, 0.95, 0.85);
  return Color.from(alpha: 1, red: r, green: g, blue: b);
}

Color swatchOfXy(XY c) {
  final (r, g, b) = xyToRgb(c.x, c.y);
  return Color.from(alpha: 1, red: r, green: g, blue: b);
}

/// "#RRGGBB" for a colour.
String hexOf(Color c) =>
    '#${[c.r, c.g, c.b].map((v) => (v * 255).round().clamp(0, 255).toRadixString(16).padLeft(2, '0')).join().toUpperCase()}';

/// Parses "#RRGGBB" or "RRGGBB"; null if it isn't one.
Color? parseHex(String text) {
  final t = text.trim().replaceFirst('#', '');
  if (!RegExp(r'^[0-9a-fA-F]{6}$').hasMatch(t)) return null;
  return Color(0xFF000000 | int.parse(t, radix: 16));
}

/// Hue/saturation wheel. Shows `value` with a marker and reports each picked
/// colour while dragging.
class ColorWheel extends StatelessWidget {
  const ColorWheel({
    super.key,
    required this.value,
    required this.onChanged,
    this.size = 200,
  });
  final Color? value;
  final ValueChanged<Color> onChanged;
  final double size;

  void _pick(Offset p) {
    final r = size / 2;
    var d = p - Offset(r, r);
    if (d.distance > r) d = d / d.distance * r;
    final hue = (atan2(d.dy, d.dx) * 180 / pi + 360) % 360;
    var sat = d.distance / r;
    if (sat > 0.94) sat = 1; // easy to hit fully saturated colours at the rim
    onChanged(HSVColor.fromAHSV(1, hue, sat, 1).toColor());
  }

  Offset? get _marker {
    if (value == null) return null;
    final hsv = HSVColor.fromColor(value!);
    final r = size / 2, a = hsv.hue * pi / 180;
    return Offset(
      r + cos(a) * hsv.saturation * r,
      r + sin(a) * hsv.saturation * r,
    );
  }

  @override
  // Center: a parent that stretches (a dialog) must not resize the wheel,
  // or what is drawn and what is picked stop matching
  Widget build(BuildContext context) => Center(
    child: Semantics(
      label: 'Colour wheel',
      child: GestureDetector(
        onPanDown: (d) => _pick(d.localPosition),
        onPanStart: (d) => _pick(d.localPosition),
        onPanUpdate: (d) => _pick(d.localPosition),
        child: SizedBox.square(
          dimension: size,
          child: CustomPaint(painter: _WheelPainter(_marker)),
        ),
      ),
    ),
  );
}

class _WheelPainter extends CustomPainter {
  _WheelPainter(this.marker);
  final Offset? marker;

  @override
  void paint(Canvas canvas, Size size) {
    final r = size.width / 2, c = Offset(r, r);
    final rect = Rect.fromCircle(center: c, radius: r);
    canvas.drawCircle(
      c,
      r,
      Paint()
        ..shader = SweepGradient(
          colors: [
            for (var h = 0; h <= 360; h += 60)
              HSVColor.fromAHSV(1, h % 360 * 1.0, 1, 1).toColor(),
          ],
        ).createShader(rect),
    );
    canvas.drawCircle(
      c,
      r,
      Paint()
        ..shader = const RadialGradient(
          colors: [Colors.white, Color(0x00FFFFFF)],
        ).createShader(rect),
    );
    if (marker != null) {
      canvas.drawCircle(marker!, 9, Paint()..color = Colors.white);
      canvas.drawCircle(
        marker!,
        9,
        Paint()
          ..style = PaintingStyle.stroke
          ..color = const Color(0xFF1B1B1A),
      );
    }
  }

  @override
  bool shouldRepaint(_WheelPainter old) => old.marker != marker;
}
