import 'package:flutter/material.dart';

import '../../core/changes/undo_history.dart';
import '../app_state.dart';
import '../theme.dart';
import 'widgets.dart';

/// Shows what undoing entry `id` would write and writes it only after the
/// user confirms. Returns the failures, or null if nothing was written.
Future<List<String>?> confirmAndUndo(
  BuildContext context,
  AppState state,
  String id,
) async {
  if (!state.bridge.writesEnabled) {
    toast(context, 'Allow changes first (top right).');
    return null;
  }
  UndoPlan plan;
  try {
    plan = await state.undo.planUndo(id, state.bridge);
  } catch (e) {
    if (context.mounted) toast(context, 'Cannot read the bridge: $e');
    return null;
  }
  if (!context.mounted) return null;
  final go = await showDialog<bool>(
    context: context,
    builder: (c) => AlertDialog(
      title: const Text('Undo this change?'),
      content: SizedBox(
        width: 520,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (plan.steps.isEmpty) const Text('Nothing left to put back.'),
              for (final s in plan.steps) Text('• ${s.summary}'),
              if (plan.conflicts.isNotEmpty) ...[
                const SizedBox(height: 12),
                const Text(
                  'Changed again since then — undo will overwrite these:',
                  style: TextStyle(color: C.issue, fontWeight: FontWeight.w600),
                ),
                for (final x in plan.conflicts)
                  Text('• $x', style: const TextStyle(color: C.issue)),
              ],
              if (plan.warnings.isNotEmpty) ...[
                const SizedBox(height: 12),
                for (final w in plan.warnings)
                  Text('• $w', style: const TextStyle(color: C.secondary)),
              ],
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(c, false),
          child: const Text('Cancel'),
        ),
        FilledButton(
          onPressed: plan.steps.isEmpty ? null : () => Navigator.pop(c, true),
          child: const Text('Undo'),
        ),
      ],
    ),
  );
  if (go != true) return null;
  return state.applyUndo(id, plan);
}

/// Lists applied change sets, newest first, each with an Undo button.
Future<void> showUndoPanel(BuildContext context, AppState state) =>
    showDialog<void>(
      context: context,
      builder: (c) => AlertDialog(
        title: const Text('Undo history'),
        content: SizedBox(
          width: 560,
          height: 420,
          child: _UndoList(state: state),
        ),
        actions: [
          FilledButton(
            onPressed: () => Navigator.pop(c),
            child: const Text('Close'),
          ),
        ],
      ),
    );

class _UndoList extends StatefulWidget {
  const _UndoList({required this.state});
  final AppState state;
  @override
  State<_UndoList> createState() => _UndoListState();
}

class _UndoListState extends State<_UndoList> {
  late Future<List<UndoEntry>> _entries = widget.state.undo.list();
  String? _busy;

  Future<void> _undo(UndoEntry e) async {
    setState(() => _busy = e.id);
    try {
      final failures = await confirmAndUndo(context, widget.state, e.id);
      if (failures != null && mounted) {
        toast(
          context,
          failures.isEmpty
              ? 'Undone: ${e.summary}'
              : 'Undo partly failed: ${failures.join('; ')}',
        );
      }
    } finally {
      if (mounted) {
        setState(() {
          _busy = null;
          _entries = widget.state.undo.list();
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) => FutureBuilder<List<UndoEntry>>(
    future: _entries,
    builder: (_, snap) {
      if (!snap.hasData) {
        return const Center(child: CircularProgressIndicator());
      }
      final list = snap.data!;
      if (list.isEmpty) {
        return const Center(
          child: Text(
            'Nothing to undo yet.',
            style: TextStyle(color: C.secondary),
          ),
        );
      }
      return ListView.separated(
        itemCount: list.length,
        separatorBuilder: (_, _) =>
            const Divider(height: 1, color: C.rowBorder),
        itemBuilder: (_, i) {
          final e = list[i];
          final t = e.at;
          String two(int n) => n.toString().padLeft(2, '0');
          final n =
              e.written.map((w) => w.id).toSet().length + e.created.length;
          return ListTile(
            contentPadding: EdgeInsets.zero,
            title: Text(
              e.summary,
              maxLines: 3,
              overflow: TextOverflow.ellipsis,
            ),
            subtitle: Text(
              '${t.year}-${two(t.month)}-${two(t.day)} ${two(t.hour)}:${two(t.minute)} · $n item${n == 1 ? '' : 's'}',
            ),
            trailing: _busy == e.id
                ? const SizedBox(
                    width: 20,
                    height: 20,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                : TextButton(
                    onPressed: _busy == null ? () => _undo(e) : null,
                    child: const Text('Undo'),
                  ),
          );
        },
      );
    },
  );
}
