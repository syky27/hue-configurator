import 'package:flutter/material.dart';

import '../theme.dart';

class SectionLabel extends StatelessWidget {
  const SectionLabel(this.text, {super.key, this.padding = EdgeInsets.zero});
  final String text;
  final EdgeInsets padding;
  @override
  Widget build(BuildContext context) => Padding(
    padding: padding,
    child: Text(
      text.toUpperCase(),
      style: const TextStyle(
        fontSize: 12,
        fontWeight: FontWeight.w600,
        color: C.secondary,
        letterSpacing: .5,
      ),
    ),
  );
}

class Pill extends StatelessWidget {
  const Pill(
    this.text, {
    super.key,
    this.fg = C.ink,
    this.bg = C.subtle,
    this.icon,
  });
  final String text;
  final Color fg;
  final Color bg;
  final IconData? icon;
  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
    decoration: BoxDecoration(
      color: bg,
      borderRadius: BorderRadius.circular(8),
    ),
    child: Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        if (icon != null) ...[
          Icon(icon, size: 16, color: fg),
          const SizedBox(width: 6),
        ],
        Flexible(
          child: Text(
            text,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(color: fg, fontWeight: FontWeight.w500),
          ),
        ),
      ],
    ),
  );
}

/// White rounded box with the design's border.
class Panel extends StatelessWidget {
  const Panel({super.key, required this.child, this.padding = EdgeInsets.zero});
  final Widget child;
  final EdgeInsets padding;
  @override
  Widget build(BuildContext context) => Material(
    color: C.panel,
    clipBehavior: Clip.antiAlias,
    shape: RoundedRectangleBorder(
      side: const BorderSide(color: C.border),
      borderRadius: BorderRadius.circular(10),
    ),
    child: Padding(padding: padding, child: child),
  );
}

/// Table header cell text.
class HeadCell extends StatelessWidget {
  const HeadCell(this.text, {super.key});
  final String text;
  @override
  Widget build(BuildContext context) => Text(
    text.toUpperCase(),
    style: const TextStyle(
      fontSize: 12,
      fontWeight: FontWeight.w600,
      color: C.secondary,
      letterSpacing: .4,
    ),
  );
}

Future<bool> confirm(
  BuildContext context, {
  required String title,
  required String body,
  required String action,
  bool danger = false,
}) async {
  final r = await showDialog<bool>(
    context: context,
    builder: (c) => AlertDialog(
      title: Text(title),
      content: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 460),
        child: Text(body),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(c, false),
          child: const Text('Cancel'),
        ),
        FilledButton(
          style: danger
              ? FilledButton.styleFrom(backgroundColor: C.issue)
              : null,
          onPressed: () => Navigator.pop(c, true),
          child: Text(action),
        ),
      ],
    ),
  );
  return r ?? false;
}

void toast(BuildContext context, String text) =>
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(text), behavior: SnackBarBehavior.floating),
    );

/// Raised white panel on the right of a screen (editors, paste, details).
class SidePanel extends StatelessWidget {
  const SidePanel({super.key, required this.child});
  final Widget child;
  @override
  Widget build(BuildContext context) => Material(
    color: C.panel,
    elevation: 2,
    shadowColor: const Color(0x1A1B1B1A),
    clipBehavior: Clip.antiAlias,
    shape: RoundedRectangleBorder(
      side: const BorderSide(color: C.border),
      borderRadius: BorderRadius.circular(12),
    ),
    child: child,
  );
}

/// Sends one write per light, carrying on past lights that fail, then tells
/// the user in plain words how it went.
Future<void> writeToLights(
  BuildContext context,
  List<(String name, Future<void> Function() write)> lights, {
  required String verb,
}) async {
  final failed = <String>[];
  for (final (name, write) in lights) {
    try {
      await write();
    } catch (_) {
      failed.add(name);
    }
  }
  if (!context.mounted) return;
  final ok = lights.length - failed.length;
  toast(
    context,
    failed.isEmpty
        ? '$verb on ${lights.length} light${lights.length == 1 ? '' : 's'}.'
        : '$verb on $ok of ${lights.length} lights. Didn’t answer: ${failed.join(', ')} '
              '(switched off at the wall, or out of range?).',
  );
}
