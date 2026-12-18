import 'package:flutter/material.dart';

import '../../core/changes/change_set.dart';
import '../app_state.dart';
import '../theme.dart';
import 'undo_panel.dart';

/// Bottom bar listing changes that are not written yet.
class PendingBar extends StatelessWidget {
  const PendingBar({super.key, required this.state});
  final AppState state;

  @override
  Widget build(BuildContext context) {
    final p = state.changes.pending;
    if (p.isEmpty) return const SizedBox.shrink();
    final shown = p.take(2).map((c) => c.summary).join(' · ');
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 28, vertical: 12),
      decoration: const BoxDecoration(
        color: C.warnBg,
        border: Border(top: BorderSide(color: C.border)),
      ),
      child: Row(
        children: [
          Text(
            '${p.length} change${p.length == 1 ? '' : 's'} not applied yet',
            style: const TextStyle(fontWeight: FontWeight.w600),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Text(
              p.length > 2 ? '$shown · +${p.length - 2} more' : shown,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(color: C.secondary),
            ),
          ),
          OutlinedButton(
            onPressed: state.discardChanges,
            child: const Text('Discard'),
          ),
          const SizedBox(width: 8),
          FilledButton(
            onPressed: () => reviewAndApply(context, state),
            child: const Text('Review & apply'),
          ),
        ],
      ),
    );
  }
}

Future<void> reviewAndApply(BuildContext context, AppState state) async {
  final go = await showDialog<bool>(
    context: context,
    builder: (c) => StatefulBuilder(
      builder: (c, set) {
        final p = state.changes.pending;
        return AlertDialog(
          title: Text('Apply ${p.length} change${p.length == 1 ? '' : 's'}'),
          content: SizedBox(
            width: 520,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (!state.bridge.writesEnabled)
                  const Padding(
                    padding: EdgeInsets.only(bottom: 12),
                    child: Text(
                      'Changes are not allowed yet. Use “Allow changes” at the top first.',
                      style: TextStyle(color: C.issue),
                    ),
                  ),
                ConstrainedBox(
                  constraints: const BoxConstraints(maxHeight: 360),
                  child: ListView(
                    shrinkWrap: true,
                    children: [
                      for (var i = 0; i < p.length; i++)
                        ListTile(
                          dense: true,
                          contentPadding: EdgeInsets.zero,
                          title: Text(p[i].summary),
                          trailing: IconButton(
                            tooltip: 'Remove this change',
                            icon: const Icon(Icons.close, size: 18),
                            onPressed: () =>
                                set(() => state.changes.removeAt(i)),
                          ),
                        ),
                    ],
                  ),
                ),
                const SizedBox(height: 8),
                const Text(
                  'What these change is saved to undo history before anything is written.',
                  style: TextStyle(fontSize: 12, color: C.secondary),
                ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(c, false),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: p.isEmpty || !state.bridge.writesEnabled
                  ? null
                  : () => Navigator.pop(c, true),
              child: const Text('Apply'),
            ),
          ],
        );
      },
    ),
  );
  if (go != true || !context.mounted) return;
  final progress = ValueNotifier('Applying changes…');
  final navigator = Navigator.of(context, rootNavigator: true);
  final route = DialogRoute<void>(
    context: context,
    barrierDismissible: false,
    builder: (_) => PopScope(
      canPop: false,
      child: AlertDialog(
        title: const Text('Applying changes'),
        content: ValueListenableBuilder<String>(
          valueListenable: progress,
          builder: (_, message, _) => Text(message),
        ),
      ),
    ),
  );
  navigator.push(route);
  late final ApplyResult r;
  try {
    r = await state.applyChanges(
      onSwitchWait: (message) => progress.value = message,
    );
  } finally {
    if (route.isActive) navigator.removeRoute(route);
    await route.completed;
    progress.dispose();
  }
  if (!context.mounted) return;
  await showResult(context, state, r);
}

Future<void> showResult(BuildContext context, AppState state, ApplyResult r) =>
    showDialog<void>(
      context: context,
      builder: (c) => AlertDialog(
        title: Text(
          r.waitingReason != null
              ? 'Waiting for switch'
              : r.ok
              ? 'Changes applied'
              : (r.failed.isNotEmpty
                    ? 'Some changes failed'
                    : 'Nothing was written'),
        ),
        content: SizedBox(
          width: 480,
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (r.waitingReason != null) Text(r.waitingReason!),
                if (r.blockedReason != null) Text(r.blockedReason!),
                if (r.staleReason != null) Text(r.staleReason!),
                if (r.written.isNotEmpty) Text('${r.written.length} written.'),
                for (final f in r.failed)
                  Text(f, style: const TextStyle(color: C.issue)),
              ],
            ),
          ),
        ),
        actions: [
          if (r.staleReason != null)
            TextButton(
              onPressed: () async {
                Navigator.pop(c);
                await state.rebase();
              },
              child: const Text('Keep my changes on top'),
            ),
          if (r.undoEntryId != null && r.written.isNotEmpty)
            TextButton(
              onPressed: () async {
                Navigator.pop(c);
                await confirmAndUndo(context, state, r.undoEntryId!);
              },
              child: const Text('Undo'),
            ),
          FilledButton(
            onPressed: () => Navigator.pop(c),
            child: const Text('OK'),
          ),
        ],
      ),
    );
