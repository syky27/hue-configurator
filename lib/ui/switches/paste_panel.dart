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
    this.only,
  });
  final AppState state;
  final SwitchRow source;
  final List<SwitchRow> targets;

  /// Paste just this button (or the dial) of the source.
  final ({String id, String label})? only;
  final VoidCallback onDone;
  @override
  State<PastePanel> createState() => _PastePanelState();
}

/// What to do about scenes the target room does not have.
enum _Missing { skip, create, use }

class _PastePanelState extends State<PastePanel> {
  final _sameAsSource = <String, bool>{};
  final _missing = <String, _Missing>{};

  /// Scene picked for "Use" per target.
  final _use = <String, String>{};
  bool _sameChoice = false;

  PasteResult _result(SwitchRow t, Home h) {
    PasteResult paste({
      Map<String, String> overrides = const {},
      bool create = false,
    }) => pasteProgram(
      source: widget.source,
      target: t,
      h: h,
      retargetGroupId: (_sameAsSource[t.deviceId] ?? false) ? null : t.roomId,
      sceneOverrides: overrides,
      createMissing: create,
      onlyResource: widget.only?.id,
    );
    final r = paste();
    return switch (_missing[t.deviceId]) {
      _Missing.create => paste(create: true),
      _Missing.use => paste(
        overrides: {
          for (final u in r.missingScenes)
            u: _use[t.deviceId] ?? h.scenesIn(t.roomId!).first['id'] as String,
        },
      ),
      _ => r,
    };
  }

  void _choose(SwitchRow t, _Missing m) => setState(() {
    _missing[t.deviceId] = m;
    // a scene to use belongs to one room, so only skip and create are shared
    if (_sameChoice && m != _Missing.use) {
      for (final o in widget.targets) {
        _missing[o.deviceId] = m;
      }
    }
  });

  @override
  Widget build(BuildContext context) {
    final h = widget.state.preview;
    final src = widget.source;
    final results = {for (final t in widget.targets) t.deviceId: _result(t, h)};
    final ok = widget.targets
        .where((t) => results[t.deviceId]!.incompatibleReason == null)
        .toList();
    final ready = ok.isNotEmpty;
    final deciding = ok.where(
      (t) => results[t.deviceId]!.missingScenes.isNotEmpty,
    );
    final scriptId = accessoriesScriptId(h);
    final n = widget.targets.length;

    return ListView(
      padding: const EdgeInsets.all(20),
      children: [
        Text(
          '${widget.only == null ? 'Paste' : 'Paste “${widget.only!.label}”'} onto $n switch${n == 1 ? '' : 'es'}',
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
        if (deciding.isNotEmpty)
          CheckboxListTile(
            contentPadding: EdgeInsets.zero,
            controlAffinity: ListTileControlAffinity.leading,
            value: _sameChoice,
            onChanged: (v) {
              setState(() => _sameChoice = v ?? false);
              final first = _missing[deciding.first.deviceId];
              if (_sameChoice && first != null) _choose(deciding.first, first);
            },
            title: const Text('Use the same choice for every switch'),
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
                        final pending = widget.state.changes.pending;
                        for (final t in ok) {
                          for (final w in results[t.deviceId]!.newScenes) {
                            // two switches in one room share the new scene
                            if (!pending.any(
                              (c) => c is WriteScene && c.ref == w.ref,
                            )) {
                              widget.state.addChange(w);
                            }
                          }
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
    final found = r.matchedScenes.keys.where(
      (k) => !r.missingScenes.contains(k),
    );
    return Panel(
      padding: const EdgeInsets.all(12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  t.name,
                  style: const TextStyle(fontWeight: FontWeight.w600),
                ),
              ),
              r.missingScenes.isEmpty
                  ? const Pill('Ready', fg: C.ok, bg: C.okBg)
                  : const Pill('1 to decide', fg: C.issue, bg: C.issueBg),
            ],
          ),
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
              '${total - r.missingScenes.length} of $total scenes found in $room',
              style: TextStyle(
                color: r.missingScenes.isEmpty ? C.ok : C.issue,
                fontWeight: FontWeight.w500,
              ),
            ),
            if (found.isNotEmpty)
              Text(
                found.map(h.nameOf).join(' · '),
                style: const TextStyle(fontSize: 12, color: C.secondary),
              ),
            if (r.missingScenes.isNotEmpty) ..._choices(t, r, h, room),
          ],
        ],
      ),
    );
  }

  List<Widget> _choices(SwitchRow t, PasteResult r, Home h, String room) {
    final names = r.missingScenes.map((u) => '“${h.nameOf(u)}”').toList();
    final roomScenes = h.scenesIn(t.roomId!);
    final pick = _missing[t.deviceId] ?? _Missing.skip;
    final n = names.length;
    return [
      const SizedBox(height: 6),
      Text(
        n == 1
            ? '$room has no scene called ${names.single}.'
            : '$room has none of ${names.join(', ')}.',
      ),
      RadioGroup<_Missing>(
        groupValue: pick,
        onChanged: (v) => _choose(t, v!),
        child: Column(
          children: [
            RadioListTile<_Missing>(
              dense: true,
              contentPadding: EdgeInsets.zero,
              value: _Missing.skip,
              title: Text(
                r.skipEmptiesButton
                    ? 'Leave the button empty (no scene)'
                    : 'Skip ${n == 1 ? 'it' : 'them'}',
              ),
            ),
            RadioListTile<_Missing>(
              dense: true,
              contentPadding: EdgeInsets.zero,
              value: _Missing.create,
              title: Text(
                n == 1
                    ? 'Create ${names.single} in $room, same colours'
                    : 'Create ${n == 2 ? 'both' : 'all $n'} scenes in $room, same colours',
              ),
            ),
            if (n == 1 && roomScenes.isNotEmpty)
              RadioListTile<_Missing>(
                dense: true,
                contentPadding: EdgeInsets.zero,
                value: _Missing.use,
                title: Row(
                  children: [
                    const Text('Use '),
                    Expanded(
                      child: DropdownButton<String>(
                        key: ValueKey('use-${t.deviceId}'),
                        style: dropStyle,
                        isExpanded: true,
                        value:
                            _use[t.deviceId] ??
                            roomScenes.first['id'] as String,
                        items: [
                          for (final s in roomScenes)
                            DropdownMenuItem(
                              value: s['id'] as String,
                              child: Text(s['metadata']['name'] as String),
                            ),
                        ],
                        onChanged: (v) {
                          _use[t.deviceId] = v!;
                          _choose(t, _Missing.use);
                        },
                      ),
                    ),
                  ],
                ),
              ),
          ],
        ),
      ),
    ];
  }
}
