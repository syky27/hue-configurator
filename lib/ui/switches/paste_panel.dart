import 'package:flutter/material.dart';

import '../../core/changes/change_set.dart';
import '../../core/home/home.dart';
import '../../core/programs/switch_program.dart';
import '../app_state.dart';
import '../common/widgets.dart';
import '../theme.dart';

/// Side panel: paste one switch's program onto the selected switches.
class PastePanel extends StatefulWidget {
  const PastePanel({
    super.key,
    required this.state,
    required this.source,
    required this.targets,
    required this.onDone,
  });
  final AppState state;
  final SwitchRow source;
  final List<SwitchRow> targets;
  final VoidCallback onDone;
  @override
  State<PastePanel> createState() => _PastePanelState();
}

class _PastePanelState extends State<PastePanel> {
  final _sameAsSource = <String, bool>{};
  final _overrides = <String, Map<String, String>>{};

  PasteResult _result(SwitchRow t, Home h) => pasteProgram(
    source: widget.source,
    target: t,
    h: h,
    retargetGroupId: (_sameAsSource[t.deviceId] ?? false) ? null : t.roomId,
    sceneOverrides: _overrides[t.deviceId] ?? const {},
  );

  @override
  Widget build(BuildContext context) {
    final h = widget.state.preview;
    final src = widget.source;
    final results = {for (final t in widget.targets) t.deviceId: _result(t, h)};
    final ok = widget.targets
        .where((t) => results[t.deviceId]!.incompatibleReason == null)
        .toList();
    final ready =
        ok.isNotEmpty &&
        ok.every((t) => results[t.deviceId]!.unmatchedScenes.isEmpty);
    final scriptId = accessoriesScriptId(h);
    final n = widget.targets.length;

    return ListView(
      padding: const EdgeInsets.all(20),
      children: [
        Text(
          'Paste onto $n switch${n == 1 ? '' : 'es'}',
          style: Theme.of(context).textTheme.titleMedium,
        ),
        const SizedBox(height: 4),
        Text.rich(
          TextSpan(
            style: const TextStyle(color: C.secondary),
            children: [
              const TextSpan(text: 'From '),
              TextSpan(
                text: src.name,
                style: const TextStyle(
                  color: C.ink,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 16),
        const SectionLabel('Target room per switch'),
        const SizedBox(height: 8),
        for (final t in ok) ...[
          _target(t, results[t.deviceId]!, h),
          const SizedBox(height: 12),
        ],
        for (final t in widget.targets.where((t) => !ok.contains(t)))
          Container(
            margin: const EdgeInsets.only(bottom: 10),
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: C.ground,
              borderRadius: BorderRadius.circular(8),
            ),
            child: Text(
              'Skipped ${t.name}: ${results[t.deviceId]!.incompatibleReason}.',
            ),
          ),
        const SizedBox(height: 8),
        Row(
          children: [
            OutlinedButton(
              onPressed: widget.onDone,
              child: const Text('Cancel'),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: FilledButton(
                onPressed: !ready || scriptId == null
                    ? null
                    : () {
                        for (final t in ok) {
                          widget.state.addChange(
                            WriteProgram(
                              t.programId,
                              results[t.deviceId]!.configuration,
                              scriptId: scriptId,
                              name: t.name,
                              summary: 'Paste “${src.name}” onto “${t.name}”',
                            ),
                          );
                        }
                        widget.onDone();
                      },
                child: Text(
                  'Apply to ${ok.length} switch${ok.length == 1 ? '' : 'es'}',
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: 10),
        const Text(
          'Nothing is written until you click “Review & apply”. The current programs go to undo history first.',
          style: TextStyle(fontSize: 12, color: C.secondary),
        ),
      ],
    );
  }

  Widget _target(SwitchRow t, PasteResult r, Home h) {
    final same = _sameAsSource[t.deviceId] ?? false;
    final retarget =
        !same && t.roomId != widget.source.roomId && t.roomId != null;
    final room = t.roomId == null ? 'no room' : h.nameOf(t.roomId!);
    final total = r.matchedScenes.length + r.unmatchedScenes.length;
    return Panel(
      padding: const EdgeInsets.all(12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(t.name, style: const TextStyle(fontWeight: FontWeight.w600)),
          const SizedBox(height: 6),
          DropdownButton<bool>(
            style: dropStyle,
            isExpanded: true,
            value: same,
            items: [
              DropdownMenuItem(
                value: false,
                child: Text('Its own room ($room)'),
              ),
              DropdownMenuItem(
                value: true,
                child: Text(
                  'Same as source (${widget.source.roomId == null ? '—' : h.nameOf(widget.source.roomId!)})',
                ),
              ),
            ],
            onChanged: (v) =>
                setState(() => _sameAsSource[t.deviceId] = v ?? false),
          ),
          if (!retarget)
            const Text(
              'Same rooms and scenes as the source.',
              style: TextStyle(color: C.secondary),
            )
          else ...[
            Text(
              '${r.matchedScenes.length} of $total scenes found in $room',
              style: TextStyle(
                color: r.unmatchedScenes.isEmpty ? C.ok : C.issue,
                fontWeight: FontWeight.w500,
              ),
            ),
            if (r.matchedScenes.isNotEmpty)
              Text(
                r.matchedScenes.keys.map(h.nameOf).join(' · '),
                style: const TextStyle(fontSize: 12, color: C.secondary),
              ),
            for (final u in r.unmatchedScenes)
              Row(
                children: [
                  Expanded(
                    child: Text(
                      '“${h.nameOf(u)}” not in $room',
                      style: const TextStyle(color: C.issue),
                    ),
                  ),
                  DropdownButton<String>(
                    style: dropStyle,
                    hint: const Text('Pick a scene'),
                    value: _overrides[t.deviceId]?[u],
                    items: [
                      for (final s in h.scenesIn(t.roomId!))
                        DropdownMenuItem(
                          value: s['id'] as String,
                          child: Text(s['metadata']['name'] as String),
                        ),
                    ],
                    onChanged: (v) =>
                        setState(() => (_overrides[t.deviceId] ??= {})[u] = v!),
                  ),
                ],
              ),
          ],
        ],
      ),
    );
  }
}
