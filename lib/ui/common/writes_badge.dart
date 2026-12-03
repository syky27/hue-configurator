import 'package:flutter/material.dart';

import '../app_state.dart';
import '../theme.dart';
import 'widgets.dart';

/// "Read-only" with an Allow button, or "Changes allowed · snapshot saved".
class WritesBadge extends StatelessWidget {
  const WritesBadge({super.key, required this.state});
  final AppState state;

  @override
  Widget build(BuildContext context) {
    final b = state.bridge;
    if (!b.writesEnabled) {
      return Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          const Pill(
            'Read-only',
            icon: Icons.lock_outline,
            fg: C.secondary,
            bg: C.subtle,
          ),
          const SizedBox(width: 8),
          OutlinedButton(
            onPressed: () => _allow(context),
            child: const Text('Allow changes'),
          ),
        ],
      );
    }
    final t = b.snapshotAt;
    final hhmm = t == null
        ? ''
        : ' · snapshot saved ${t.hour.toString().padLeft(2, '0')}:${t.minute.toString().padLeft(2, '0')}';
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Pill(
          'Changes allowed$hhmm',
          icon: Icons.shield_outlined,
          fg: C.ok,
          bg: C.okBg,
        ),
        const SizedBox(width: 8),
        TextButton(
          onPressed: b.disableWrites,
          child: const Text('Stop changes'),
        ),
      ],
    );
  }

  Future<void> _allow(BuildContext context) async {
    final ok = await confirm(
      context,
      title: 'Allow changes?',
      body:
          'A snapshot of your whole bridge is saved first, so every change can be undone or restored later. '
          'Nothing is written until you click “Review & apply”.',
      action: 'Allow changes',
    );
    if (!ok) return;
    try {
      await state.bridge.enableWrites();
    } catch (e) {
      if (context.mounted) {
        toast(context, 'Could not save the snapshot, so changes stay off: $e');
      }
    }
  }
}
