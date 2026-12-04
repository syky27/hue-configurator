import 'dart:math';

import 'package:flutter/material.dart';

import '../../core/scenes/scene_model.dart';
import '../theme.dart';
import 'color_picker.dart';

const gradientModeLabels = {
  'interpolated_palette': 'Blend',
  'interpolated_palette_mirrored': 'Blend, mirrored',
  'random_pixelated': 'Scattered',
  'segmented_palette': 'Segments',
};

/// Horizontal bar of gradient colours, for the table and the strip.
BoxDecoration gradientBar(List<XY> points, {double radius = 6}) =>
    BoxDecoration(
      borderRadius: BorderRadius.circular(radius),
      border: Border.all(color: C.control),
      gradient: LinearGradient(
        colors: [
          for (final p in points.length == 1 ? [...points, ...points] : points)
            swatchOfXy(p),
        ],
      ),
    );

/// Points and mode of one gradient light. Points are evenly spread on the
/// light; dragging one moves it to another place in the order.
class GradientEditor extends StatefulWidget {
  const GradientEditor({
    super.key,
    required this.name,
    required this.caps,
    required this.points,
    required this.mode,
    required this.palette,
    required this.onChanged,
  });
  final String name;
  final LightCaps caps;
  final List<XY> points;
  final String? mode;
  final List<XY> palette;
  final void Function(List<XY> points, String? mode) onChanged;

  @override
  State<GradientEditor> createState() => _GradientEditorState();
}

class _GradientEditorState extends State<GradientEditor> {
  int sel = 0;
  int? dragging;
  double dragX = 0;
  final hex = TextEditingController();

  List<XY> get points => widget.points;
  List<String> get modes => [
    for (final m in widget.caps.gradientModes)
      if (gradientModeLabels.containsKey(m)) m,
  ];
  String? get mode =>
      widget.mode ??
      (modes.contains('interpolated_palette')
          ? 'interpolated_palette'
          : modes.firstOrNull);

  @override
  void initState() {
    super.initState();
    _select(0);
  }

  @override
  void dispose() {
    hex.dispose();
    super.dispose();
  }

  void _select(int i) {
    sel = i.clamp(0, points.length - 1);
    hex.text = hexOf(swatchOfXy(points[sel]));
  }

  void _set(List<XY> p, {String? m, int? select}) {
    widget.onChanged(p, m ?? mode);
    setState(() {
      sel = (select ?? sel).clamp(0, p.length - 1);
      hex.text = hexOf(swatchOfXy(p[sel]));
    });
  }

  void _setColor(Color c, {bool fromField = false}) {
    final p = [...points]..[sel] = rgbToXy(c.r, c.g, c.b);
    widget.onChanged(p, mode);
    if (!fromField) setState(() => hex.text = hexOf(c));
  }

  @override
  Widget build(BuildContext context) {
    final cap = widget.caps.gradientPoints;
    final n = points.length;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Wrap(
          spacing: 10,
          runSpacing: 8,
          crossAxisAlignment: WrapCrossAlignment.center,
          alignment: WrapAlignment.spaceBetween,
          children: [
            Text.rich(
              TextSpan(
                children: [
                  TextSpan(
                    text: widget.name,
                    style: const TextStyle(
                      fontWeight: FontWeight.w600,
                      fontSize: 15,
                    ),
                  ),
                  TextSpan(
                    text: '   Gradient strip · up to $cap colour points',
                    style: const TextStyle(color: C.secondary),
                  ),
                ],
              ),
            ),
            if (modes.isNotEmpty)
              SegmentedButton<String>(
                key: const ValueKey('gradient-mode'),
                showSelectedIcon: false,
                segments: [
                  for (final m in modes)
                    ButtonSegment(
                      value: m,
                      label: Text(gradientModeLabels[m]!),
                    ),
                ],
                selected: {mode!},
                onSelectionChanged: (v) => _set(points, m: v.first),
              ),
          ],
        ),
        const SizedBox(height: 14),
        LayoutBuilder(
          builder: (context, box) {
            const r = 12.0;
            final w = box.maxWidth;
            double slot(int i) =>
                n == 1 ? w / 2 : r + i * (w - 2 * r) / (n - 1);
            return SizedBox(
              height: 2 * r + 4,
              child: Stack(
                children: [
                  Positioned(
                    left: 0,
                    right: 0,
                    top: 2,
                    height: 2 * r,
                    child: DecoratedBox(
                      decoration: gradientBar(points, radius: r),
                    ),
                  ),
                  for (var i = 0; i < n; i++)
                    Positioned(
                      left: (dragging == i ? dragX : slot(i)) - r,
                      top: 2,
                      child: GestureDetector(
                        key: ValueKey('grad-point-$i'),
                        onTap: () => setState(() => _select(i)),
                        onHorizontalDragStart: (_) => setState(() {
                          _select(i);
                          dragging = i;
                          dragX = slot(i);
                        }),
                        onHorizontalDragUpdate: (d) => setState(
                          () => dragX = (dragX + d.delta.dx).clamp(r, w - r),
                        ),
                        onHorizontalDragEnd: (_) {
                          final to = n == 1
                              ? 0
                              : ((dragX - r) / (w - 2 * r) * (n - 1))
                                    .round()
                                    .clamp(0, n - 1);
                          dragging = null;
                          final p = [...points];
                          p.insert(to, p.removeAt(i));
                          _set(p, select: to);
                        },
                        child: Container(
                          width: 2 * r,
                          height: 2 * r,
                          decoration: BoxDecoration(
                            shape: BoxShape.circle,
                            color: swatchOfXy(points[i]),
                            border: Border.all(
                              color: i == sel ? C.ink : Colors.white,
                              width: i == sel ? 3 : 2,
                            ),
                          ),
                        ),
                      ),
                    ),
                ],
              ),
            );
          },
        ),
        const SizedBox(height: 14),
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            ColorWheel(
              key: const ValueKey('grad-wheel'),
              size: 120,
              value: swatchOfXy(points[sel]),
              onChanged: _setColor,
            ),
            const SizedBox(width: 16),
            Expanded(
              child: Wrap(
                spacing: 8,
                runSpacing: 8,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  Text('Point ${sel + 1}'),
                  SizedBox(
                    width: 120,
                    child: TextField(
                      key: const ValueKey('grad-hex'),
                      controller: hex,
                      decoration: const InputDecoration(labelText: 'Hex'),
                      onChanged: (v) {
                        final c = parseHex(v);
                        if (c != null) _setColor(c, fromField: true);
                      },
                    ),
                  ),
                  OutlinedButton(
                    onPressed: widget.palette.isEmpty
                        ? null
                        : () => _set([
                            for (
                              var k = 0;
                              k < min(cap, max(2, widget.palette.length));
                              k++
                            )
                              widget.palette[k % widget.palette.length],
                          ]),
                    child: const Text('Fill from palette'),
                  ),
                  OutlinedButton(
                    onPressed: () =>
                        _set(points.reversed.toList(), select: n - 1 - sel),
                    child: const Text('Reverse'),
                  ),
                  OutlinedButton(
                    onPressed: n < cap
                        ? () => _set([...points, points[sel]], select: n)
                        : null,
                    child: const Text('+ Point'),
                  ),
                  OutlinedButton(
                    onPressed: n > 2
                        ? () => _set([...points]..removeAt(sel))
                        : null,
                    child: const Text('Remove point'),
                  ),
                ],
              ),
            ),
          ],
        ),
        const SizedBox(height: 6),
        const Text(
          'Drag points along the strip · click one to change its colour',
          style: TextStyle(fontSize: 12, color: C.secondary),
        ),
      ],
    );
  }
}
