import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../core/changes/change_set.dart';
import '../../core/home/home.dart';
import '../../core/programs/switch_program.dart';
import '../app_state.dart';
import '../common/widgets.dart';
import '../theme.dart';
import 'cell_editor.dart';
import 'paste_panel.dart';
import 'try_panel.dart';

class SwitchesScreen extends StatefulWidget {
  const SwitchesScreen({super.key, required this.state});
  final AppState state;
  @override
  State<SwitchesScreen> createState() => _SwitchesScreenState();
}

class _SwitchesScreenState extends State<SwitchesScreen> {
  final _selected = <String>{};
  String? _copied;

  /// When only one button (or the dial) was copied: its resource id and label.
  ({String id, String label})? _copiedOne;
  Widget? _panel;

  /// Model shown, from the filter chips; null shows all.
  String? _model;
  AppState get s => widget.state;

  List<String> _labels(String model, List<SwitchRow> rows, Home h) {
    if (switchModels[model] case final m?) return m.columns;
    final labels = <String>[];
    for (final r in rows) {
      for (final c in columnsFor(r, h)) {
        if (!labels.contains(c.label)) labels.add(c.label);
      }
    }
    return labels;
  }

  void _copy(SwitchRow r, {({String id, String label})? one}) => setState(() {
    _copied = r.deviceId;
    _copiedOne = one;
    _selected.remove(r.deviceId);
  });

  void _paste(Home h) {
    final src = h.switches().where((x) => x.deviceId == _copied).firstOrNull;
    if (src == null) return;
    final targets = h
        .switches()
        .where((x) => _selected.contains(x.deviceId) && x.deviceId != _copied)
        .toList();
    if (targets.isEmpty) return;
    setState(
      () => _panel = PastePanel(
        key: UniqueKey(),
        state: s,
        source: src,
        targets: targets,
        only: _copiedOne,
        onDone: () => setState(() {
          _panel = null;
          _selected.clear();
        }),
      ),
    );
  }

  void _edit(List<SwitchRow> targets, int col, String label) => setState(
    () => _panel = CellEditor(
      key: UniqueKey(),
      state: s,
      targets: targets,
      column: col,
      label: label,
      onDone: () => setState(() => _panel = null),
    ),
  );

  @override
  Widget build(BuildContext context) {
    final h = s.preview;
    final all = h.switches();
    final byModel = <String, List<SwitchRow>>{};
    for (final r in all) {
      (byModel[r.model] ??= []).add(r);
    }
    final models = byModel.keys.toList()
      ..sort(
        (a, b) => (editableModels.contains(b) ? 1 : 0).compareTo(
          editableModels.contains(a) ? 1 : 0,
        ),
      );
    final mism = all.where((x) => x.programNameMismatch).toList();
    final ctrl = defaultTargetPlatform == TargetPlatform.macOS
        ? LogicalKeyboardKey.meta
        : LogicalKeyboardKey.control;
    void copySelected() {
      if (_selected.length == 1) {
        _copy(all.firstWhere((x) => x.deviceId == _selected.first));
      }
    }

    return CallbackShortcuts(
      bindings: {
        LogicalKeySet(ctrl, LogicalKeyboardKey.keyC): copySelected,
        LogicalKeySet(ctrl, LogicalKeyboardKey.keyV): () => _paste(h),
      },
      child: Focus(
        autofocus: true,
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(
              child: ListView(
                padding: const EdgeInsets.fromLTRB(28, 20, 28, 20),
                children: [
                  if (mism.isNotEmpty) _banner(mism),
                  if (_selected.isNotEmpty || _copied != null) _bulkBar(h, all),
                  _chips(models, byModel, all.length),
                  for (final m in models)
                    if (_model == null || _model == m)
                      ..._group(m, byModel[m]!, h),
                  const SizedBox(height: 8),
                  const Text(
                    'Each model has its own columns. You can copy only between switches of the same model.\n'
                    'Click a cell to edit that button · copy a row, select others and paste · select rows and click a column header to set it for all of them',
                    style: TextStyle(fontSize: 12, color: C.secondary),
                  ),
                ],
              ),
            ),
            if (_panel != null)
              Container(
                width: 400,
                margin: const EdgeInsets.fromLTRB(0, 20, 28, 20),
                child: SidePanel(child: _panel!),
              ),
          ],
        ),
      ),
    );
  }

  Widget _chips(
    List<String> models,
    Map<String, List<SwitchRow>> byModel,
    int total,
  ) {
    Widget chip(String? model, String text) => Padding(
      padding: const EdgeInsets.only(right: 8),
      child: ChoiceChip(
        key: ValueKey('chip-${model ?? 'all'}'),
        label: Text(text),
        selected: _model == model,
        onSelected: (_) => setState(() => _model = model),
      ),
    );
    return Padding(
      padding: const EdgeInsets.only(bottom: 14),
      child: Wrap(
        runSpacing: 8,
        children: [
          chip(null, 'All · $total'),
          for (final m in models)
            chip(
              m,
              '${switchModels[m]?.chip ?? modelLabel(m)} · ${byModel[m]!.length}',
            ),
        ],
      ),
    );
  }

  Widget _banner(List<SwitchRow> mism) => Container(
    margin: const EdgeInsets.only(bottom: 14),
    padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
    decoration: BoxDecoration(
      color: C.warnBg,
      borderRadius: BorderRadius.circular(10),
      border: Border.all(color: C.warnBorder),
    ),
    child: Row(
      children: [
        Expanded(
          child: Text(
            '${mism.length} program${mism.length == 1 ? ' has' : 's have'} a different name from their switch '
            '(e.g. “${mism.first.programName}” on ${mism.first.name}).',
          ),
        ),
        OutlinedButton(
          onPressed: () {
            for (final m in mism) {
              s.addChange(
                UpdateResource(
                  'behavior_instance',
                  m.programId!,
                  {
                    'metadata': {'name': m.name},
                  },
                  'Rename program “${m.programName}” → “${m.name}”',
                ),
              );
            }
          },
          child: const Text('Fix names'),
        ),
      ],
    ),
  );

  Widget _bulkBar(Home h, List<SwitchRow> all) {
    final style = TextButton.styleFrom(
      foregroundColor: Colors.white,
      backgroundColor: C.darkButton,
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(6)),
    );
    final targets = _selected.where((d) => d != _copied).length;
    final src = _copied == null
        ? null
        : all.where((x) => x.deviceId == _copied).firstOrNull;
    return Container(
      margin: const EdgeInsets.only(bottom: 14),
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      decoration: BoxDecoration(
        color: C.dark,
        borderRadius: BorderRadius.circular(10),
      ),
      child: Wrap(
        spacing: 8,
        runSpacing: 8,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          Text(
            [
              if (_selected.isNotEmpty) '${_selected.length} selected',
              if (src != null)
                'copied: ${_copiedOne == null ? '' : '${_copiedOne!.label} · '}${src.name}',
            ].join(' · '),
            style: const TextStyle(
              color: Colors.white,
              fontWeight: FontWeight.w600,
            ),
          ),
          if (_selected.length == 1)
            TextButton(
              style: style,
              onPressed: () =>
                  _copy(all.firstWhere((x) => x.deviceId == _selected.first)),
              child: const Text('Copy'),
            ),
          if (src != null && targets > 0)
            TextButton(
              style: style,
              onPressed: () => _paste(h),
              child: Text('Paste onto $targets'),
            ),
          TextButton(
            onPressed: () => setState(() {
              _selected.clear();
              _copied = null;
              _copiedOne = null;
            }),
            child: const Text('Clear', style: TextStyle(color: C.control)),
          ),
        ],
      ),
    );
  }

  List<Widget> _group(String model, List<SwitchRow> rows, Home h) {
    final editable = editableModels.contains(model);
    final labels = _labels(model, rows, h);
    final wall = model == 'Hue wall switch module';
    final selectedHere = rows
        .where((r) => _selected.contains(r.deviceId))
        .toList();

    Widget head(int i) {
      final text = HeadCell(wall ? '${labels[i]} · press' : labels[i]);
      if (!editable) return text;
      return InkWell(
        key: ValueKey('head-$model-$i'),
        onTap: selectedHere.isEmpty
            ? null
            : () => _edit(selectedHere, i, labels[i]),
        child: Tooltip(
          message: selectedHere.isEmpty
              ? 'Select switches to set this for all of them'
              : 'Set for ${selectedHere.length} selected',
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 4),
            child: text,
          ),
        ),
      );
    }

    return [
      Padding(
        padding: const EdgeInsets.only(top: 6, bottom: 8),
        child: Row(
          children: [
            Text(
              '${modelLabel(model)} · ${rows.length}',
              style: Theme.of(context).textTheme.titleSmall,
            ),
            if (!editable)
              const Text(
                '   read-only · edit in the Hue app',
                style: TextStyle(color: C.secondary),
              )
            else if (!switchModels[model]!.tested)
              const Text(
                '   untested on a real bridge',
                style: TextStyle(color: C.secondary),
              ),
          ],
        ),
      ),
      Panel(
        child: Column(
          children: [
            SizedBox(
              height: 40,
              child: Row(
                children: [
                  const SizedBox(width: 48),
                  const SizedBox(width: 230, child: HeadCell('Switch')),
                  if (wall) const SizedBox(width: 120, child: HeadCell('Mode')),
                  for (var i = 0; i < labels.length; i++)
                    Expanded(child: head(i)),
                  const SizedBox(width: 88),
                ],
              ),
            ),
            for (final r in rows) _row(r, labels, h, editable, wall),
          ],
        ),
      ),
      const SizedBox(height: 18),
    ];
  }

  Widget _row(
    SwitchRow r,
    List<String> labels,
    Home h,
    bool editable,
    bool wall,
  ) {
    final cols = {for (final c in columnsFor(r, h)) c.label: c};
    final sel = _selected.contains(r.deviceId);
    final copied = _copied == r.deviceId;
    return Container(
      decoration: BoxDecoration(
        color: sel ? C.selected : null,
        border: copied
            ? Border.all(color: C.ink, width: 2)
            : const Border(top: BorderSide(color: C.rowBorder)),
      ),
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(
        children: [
          SizedBox(
            width: 48,
            child: Checkbox(
              key: ValueKey('check-${r.deviceId}'),
              value: sel,
              onChanged: (v) => setState(
                () => v == true
                    ? _selected.add(r.deviceId)
                    : _selected.remove(r.deviceId),
              ),
            ),
          ),
          SizedBox(
            width: 230,
            child: Row(
              children: [
                Flexible(
                  child: Text(
                    r.name,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(fontWeight: FontWeight.w500),
                  ),
                ),
                if (copied)
                  Container(
                    margin: const EdgeInsets.only(left: 8),
                    padding: const EdgeInsets.symmetric(
                      horizontal: 6,
                      vertical: 2,
                    ),
                    decoration: BoxDecoration(
                      color: C.dark,
                      borderRadius: BorderRadius.circular(4),
                    ),
                    child: const Text(
                      'Copied',
                      style: TextStyle(
                        color: Colors.white,
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
              ],
            ),
          ),
          if (wall) SizedBox(width: 120, child: _modeMenu(r)),
          for (var i = 0; i < labels.length; i++)
            Expanded(
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 2),
                child: _cell(r, cols[labels[i]], i, labels[i], editable),
              ),
            ),
          SizedBox(
            width: 40,
            child: IconButton(
              key: ValueKey('try-${r.deviceId}'),
              tooltip: 'Try this switch',
              icon: const Icon(
                Icons.touch_app_outlined,
                size: 18,
                color: C.secondary,
              ),
              onPressed: r.programId == null
                  ? null
                  : () => setState(
                      () => _panel = TryPanel(
                        key: UniqueKey(),
                        state: s,
                        deviceId: r.deviceId,
                        onDone: () => setState(() => _panel = null),
                      ),
                    ),
            ),
          ),
          SizedBox(
            width: 48,
            child: IconButton(
              key: ValueKey('copy-${r.deviceId}'),
              tooltip: 'Copy this program',
              icon: const Icon(
                Icons.copy_outlined,
                size: 18,
                color: C.secondary,
              ),
              onPressed:
                  r.programId == null || !editableModels.contains(r.model)
                  ? null
                  : () => _copy(r),
            ),
          ),
        ],
      ),
    );
  }

  /// What is wired to a wall switch module; changing it is a pending change.
  Widget _modeMenu(SwitchRow r) {
    final h = s.preview;
    final st = switchModeStatus(r, h);
    final waiting = st != null && st != 'set';
    return PopupMenuButton<String>(
      key: ValueKey('mode-${r.deviceId}'),
      tooltip: waiting
          ? 'The module picks up its new mode the next time it is pressed'
          : 'What is wired to the module',
      onSelected: (m) {
        final c = setSwitchMode(r, m, h);
        if (c == null) return;
        s.addChange(c);
        if (m.contains('dual') != (r.mode?.contains('dual') ?? false)) {
          toast(
            context,
            'The number of buttons changes once this is applied; set up the new button then.',
          );
        }
      },
      itemBuilder: (_) => [
        for (final m in switchModesOf(r, h))
          PopupMenuItem(
            value: m,
            child: Text(
              '${modeLabel(m)[0].toUpperCase()}${modeLabel(m).substring(1)}',
            ),
          ),
      ],
      child: Text(
        '${_mode(r.mode)}${waiting ? ' (waiting)' : ''} ▾',
        style: const TextStyle(color: C.secondary),
      ),
    );
  }

  String _mode(String? m) => switch (m) {
    'switch_single_rocker' => 'Single rocker',
    'switch_dual_rocker' => 'Dual rocker',
    'switch_single_pushbutton' => 'Single push',
    'switch_dual_pushbutton' => 'Dual push',
    _ => '—',
  };

  Widget _cell(
    SwitchRow r,
    ButtonColumn? c,
    int i,
    String label,
    bool editable,
  ) {
    if (c == null) return const Text('—', style: TextStyle(color: C.secondary));
    final canEdit = editable && c.editable;
    return Tooltip(
      message: [
        c.press ?? 'Not set',
        if (c.hold != null) '${c.holdPrefix}${c.hold}',
        if (canEdit && r.programId != null) 'Right-click to copy this button',
      ].join('\n'),
      waitDuration: const Duration(milliseconds: 500),
      child: Material(
        color: C.subtle,
        borderRadius: BorderRadius.circular(6),
        child: InkWell(
          key: ValueKey('cell-${r.deviceId}-$i'),
          borderRadius: BorderRadius.circular(6),
          onTap: canEdit ? () => _edit([r], i, label) : null,
          onSecondaryTap: canEdit && r.programId != null
              ? () => _copy(r, one: (id: c.resourceId, label: label))
              : null,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  c.press ?? 'Not set',
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: c.press == null ? C.secondary : C.ink,
                  ),
                ),
                if (c.hold != null)
                  Text(
                    '${c.holdPrefix}${c.hold}',
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(fontSize: 12, color: C.secondary),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
