import 'package:flutter/material.dart';

import '../../core/changes/undo_history.dart';
import '../app_state.dart';
import '../theme.dart';
import 'widgets.dart';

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
    if (!widget.state.bridge.writesEnabled) {
      toast(context, 'Allow changes first (top right).');
      return;
    }
    setState(() => _busy = e.id);
    final failures = await widget.state.undoEntry(e.id);
    if (!mounted) return;
    setState(() {
      _busy = null;
      _entries = widget.state.undo.list();
    });
    toast(
      context,
      failures.isEmpty
          ? 'Undone: ${e.summary}'
          : 'Undo partly failed: ${failures.join('; ')}',
    );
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
          return ListTile(
            contentPadding: EdgeInsets.zero,
            title: Text(
              e.summary,
              maxLines: 3,
              overflow: TextOverflow.ellipsis,
            ),
            subtitle: Text(
              '${t.year}-${two(t.month)}-${two(t.day)} ${two(t.hour)}:${two(t.minute)} · '
              '${e.before.length + e.created.length} item${e.before.length + e.created.length == 1 ? '' : 's'}',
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
