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

/// Hue/saturation wheel; reports the picked colour as CIE xy.
class ColorWheel extends StatefulWidget {
  const ColorWheel({super.key, required this.onChanged, this.size = 200});
  final ValueChanged<XY> onChanged;
  final double size;
  @override
  State<ColorWheel> createState() => _ColorWheelState();
}

class _ColorWheelState extends State<ColorWheel> {
  Offset? _marker;

  void _pick(Offset p) {
    final r = widget.size / 2;
    var d = p - Offset(r, r);
    if (d.distance > r) d = d / d.distance * r;
    final hue = (atan2(d.dy, d.dx) * 180 / pi + 360) % 360;
    final c = HSVColor.fromAHSV(1, hue, d.distance / r, 1).toColor();
    setState(() => _marker = d + Offset(r, r));
    widget.onChanged(rgbToXy(c.r, c.g, c.b));
  }

  @override
  Widget build(BuildContext context) => Semantics(
    label: 'Colour wheel',
    child: GestureDetector(
      onPanDown: (d) => _pick(d.localPosition),
      onPanUpdate: (d) => _pick(d.localPosition),
      child: CustomPaint(
        size: Size.square(widget.size),
        painter: _WheelPainter(_marker),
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
