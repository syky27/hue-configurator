import 'package:flutter/material.dart';

import '../../core/changes/change_set.dart';
import '../../core/home/home.dart';
import '../../core/schedules/schedules.dart';
import '../app_state.dart';
import 'all_day_editor.dart';
import '../common/widgets.dart';
import '../theme.dart';

class SchedulesScreen extends StatefulWidget {
  const SchedulesScreen({super.key, required this.state});
  final AppState state;
  @override
  State<SchedulesScreen> createState() => _SchedulesScreenState();
}

class _SchedulesScreenState extends State<SchedulesScreen> {
  String? _selectedId;

  /// The schedule being edited (id null for a new one), or null.
  Schedule? _draft;
  AppState get s => widget.state;

  Future<void> _new(Home h) async {
    final k = await showDialog<ScheduleKind>(
      context: context,
      builder: (c) => SimpleDialog(
        title: const Text('New schedule'),
        children: [
          for (final k in [
            ScheduleKind.wakeUp,
            ScheduleKind.goToSleep,
            ScheduleKind.timer,
          ])
            SimpleDialogOption(
              onPressed: scriptIdFor(h, k) == null
                  ? null
                  : () => Navigator.pop(c, k),
              child: Text(kindLabel(k)),
            ),
        ],
      ),
    );
    if (k == null) return;
    setState(() {
      _selectedId = null;
      _draft = newSchedule(h, k);
    });
  }

  void _select(Schedule x) => setState(() {
    _selectedId = x.id;
    _draft = x.editable ? x : null;
  });

  void _close() => setState(() {
    _selectedId = null;
    _draft = null;
  });

  void _save(Home h) {
    final d = _draft!;
    if (d.name.trim().isEmpty) {
      toast(context, 'Give the schedule a name first.');
      return;
    }
    if (d.roomIds.isEmpty) {
      toast(context, 'Pick at least one room.');
      return;
    }
    final named = d.copyWith(name: d.name.trim());
    s.addChange(WriteSchedule(d.id, scheduleBody(named, h), name: named.name));
    toast(context, 'Added to pending changes.');
    _close();
  }

  Future<void> _delete(Schedule x) async {
    final ok = await confirm(
      context,
      title: 'Delete “${x.name}”?',
      body:
          'It is removed from the bridge when you apply. '
          'Undo can bring it back as a new schedule with the same settings.',
      action: 'Delete',
      danger: true,
    );
    if (!ok) return;
    s.addChange(DeleteSchedule(x.id!, name: x.name));
    _close();
  }

  @override
  Widget build(BuildContext context) {
    final h = s.preview;
    final list = schedulesOf(h);
    final allDay = h.ofType('smart_scene').toList();
    final smart = allDay.where((r) => r['id'] == _selectedId).firstOrNull;
    final selected = list.where((x) => x.id == _selectedId).firstOrNull;
    final locationOnly = list.any(
      (x) =>
          x.kind == ScheduleKind.comingHome ||
          x.kind == ScheduleKind.leavingHome,
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(28, 16, 28, 0),
          child: Align(
            alignment: Alignment.centerRight,
            child: FilledButton(
              onPressed: () => _new(h),
              child: const Text('+ New schedule'),
            ),
          ),
        ),
        Expanded(
          child: list.isEmpty && allDay.isEmpty && _draft == null
              ? const Center(
                  child: Text(
                    'No schedules yet. Add a wake up, go to sleep or timer with “+ New schedule”.',
                    style: TextStyle(color: C.secondary),
                  ),
                )
              : Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    SizedBox(
                      width: 300,
                      child: ListView(
                        padding: const EdgeInsets.fromLTRB(28, 16, 0, 20),
                        children: [
                          for (final x in list) ...[
                            _card(x, h, x.id == _selectedId),
                            const SizedBox(height: 10),
                          ],
                          for (final r in allDay)
                            ListTile(
                              selected: r['id'] == _selectedId,
                              title: Text(r['metadata']['name']),
                              subtitle: Text(
                                'All-day · ${h.nameOf(r['group']['rid'])}',
                              ),
                              onTap: () => setState(() {
                                _draft = null;
                                _selectedId = r['id'];
                              }),
                            ),
                          if (locationOnly)
                            const Text(
                              'Coming home uses your phone’s location, so it can only be set up in the Hue app.',
                              style: TextStyle(
                                fontSize: 13,
                                color: C.secondary,
                                height: 1.4,
                              ),
                            ),
                        ],
                      ),
                    ),
                    Expanded(
                      child: ListView(
                        padding: const EdgeInsets.fromLTRB(24, 16, 28, 20),
                        children: [
                          if (_draft != null)
                            _editor(_draft!, h)
                          else if (smart != null)
                            AllDayEditor(
                              key: ValueKey(smart['id']),
                              resource: smart,
                              state: s,
                              close: _close,
                            )
                          else if (selected != null)
                            _readOnly(selected, h),
                        ],
                      ),
                    ),
                  ],
                ),
        ),
      ],
    );
  }

  Widget _card(Schedule x, Home h, bool on) => Material(
    color: C.panel,
    shape: RoundedRectangleBorder(
      side: BorderSide(color: on ? C.accent : C.border, width: on ? 2 : 1),
      borderRadius: BorderRadius.circular(10),
    ),
    child: InkWell(
      key: ValueKey('schedule-${x.id}'),
      borderRadius: BorderRadius.circular(10),
      onTap: () => _select(x),
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    x.name,
                    style: const TextStyle(fontWeight: FontWeight.w600),
                  ),
                  Text(whenText(x)),
                  Text(
                    whatText(x, h),
                    style: const TextStyle(fontSize: 12, color: C.secondary),
                  ),
                ],
              ),
            ),
            const SizedBox(width: 8),
            if (x.editable)
              Switch(
                key: ValueKey('enabled-${x.id}'),
                value: x.enabled,
                onChanged: (v) => s.addChange(
                  UpdateResource(
                    'behavior_instance',
                    x.id!,
                    {'enabled': v},
                    'Turn ${v ? 'on' : 'off'} schedule “${x.name}”',
                  ),
                ),
              )
            else
              const Pill('Hue app only'),
          ],
        ),
      ),
    ),
  );

  Widget _readOnly(Schedule x, Home h) => Panel(
    padding: const EdgeInsets.all(20),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Text(x.name, style: Theme.of(context).textTheme.titleMedium),
            const SizedBox(width: 12),
            const Pill('Hue app only'),
          ],
        ),
        const SizedBox(height: 10),
        Text('${whenText(x)} · ${whatText(x, h)}'),
        const SizedBox(height: 10),
        Text(
          x.kind == ScheduleKind.comingHome ||
                  x.kind == ScheduleKind.leavingHome
              ? 'This uses your phone’s location, so it can only be changed in the Hue app.'
              : 'This kind of schedule can only be changed in the Hue app.',
          style: const TextStyle(color: C.secondary),
        ),
      ],
    ),
  );

  Widget _row(String label, Widget child) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 8),
    child: Row(
      children: [
        SizedBox(width: 150, child: Text(label)),
        Expanded(
          child: Align(alignment: Alignment.centerLeft, child: child),
        ),
      ],
    ),
  );

  void _set(Schedule d) => setState(() => _draft = d);

  Widget _editor(Schedule d, Home h) {
    final wake = d.kind == ScheduleKind.wakeUp;
    final timer = d.kind == ScheduleKind.timer;
    const fades = [600, 1200, 1800, 3600];
    const offAfter = [1800, 3600, 7200, 14400];
    const durations = [300, 600, 900, 1800, 3600, 7200, 10800];
    final room = d.roomIds.length == 1 ? d.roomIds.single : null;
    return Panel(
      padding: const EdgeInsets.all(20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.baseline,
            textBaseline: TextBaseline.alphabetic,
            children: [
              Text(
                kindLabel(d.kind),
                style: Theme.of(context).textTheme.titleMedium,
              ),
              const SizedBox(width: 12),
              Text(
                d.id == null ? 'New · not saved' : 'Editing',
                style: const TextStyle(color: C.secondary),
              ),
            ],
          ),
          const SizedBox(height: 8),
          _row(
            'Name',
            SizedBox(
              width: 280,
              child: TextFormField(
                key: ValueKey('name-${d.id}-${d.kind}'),
                initialValue: d.name,
                onChanged: (v) => _draft = _draft!.copyWith(name: v),
              ),
            ),
          ),
          if (!timer) ...[
            _row(
              wake ? 'Lights fully on at' : 'Starts at',
              Wrap(
                spacing: 6,
                runSpacing: 6,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  OutlinedButton.icon(
                    key: const ValueKey('time'),
                    onPressed: () async {
                      final t = await showTimePicker(
                        context: context,
                        initialTime: TimeOfDay(hour: d.hour, minute: d.minute),
                      );
                      if (t != null) {
                        _set(_draft!.copyWith(hour: t.hour, minute: t.minute));
                      }
                    },
                    icon: const Icon(Icons.schedule, size: 16),
                    label: Text(timeText(d.hour, d.minute)),
                  ),
                  const SizedBox(width: 6),
                  for (final day in weekdays) _day(d, day),
                ],
              ),
            ),
            if (nextText(d, DateTime.now()) case final next?)
              Padding(
                padding: const EdgeInsets.only(left: 150, bottom: 8),
                child: Text(
                  next,
                  key: const ValueKey('next-run'),
                  style: const TextStyle(fontSize: 12, color: C.secondary),
                ),
              ),
            _row(
              wake ? 'Fade in over' : 'Fade out over',
              SegmentedButton<int>(
                showSelectedIcon: false,
                segments: [
                  for (final f in {...fades, d.fadeSeconds}.toList()..sort())
                    ButtonSegment(value: f, label: Text(durationText(f))),
                ],
                selected: {d.fadeSeconds},
                onSelectionChanged: (v) =>
                    _set(_draft!.copyWith(fadeSeconds: v.first)),
              ),
            ),
          ],
          if (timer)
            _row(
              'Duration',
              DropdownButton<int>(
                key: const ValueKey('duration'),
                value: d.durationSeconds,
                style: dropStyle,
                items: [
                  for (final x in {
                    ...durations,
                    d.durationSeconds,
                  }.toList()..sort())
                    DropdownMenuItem(value: x, child: Text(durationText(x))),
                ],
                onChanged: (v) => _set(_draft!.copyWith(durationSeconds: v)),
              ),
            ),
          _row(
            'Rooms',
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (final r in h.rooms())
                  FilterChip(
                    label: Text(r.name),
                    selected: d.roomIds.contains(r.id),
                    onSelected: (v) => _set(
                      _draft!.copyWith(
                        roomIds: v
                            ? [...d.roomIds, r.id]
                            : d.roomIds.where((x) => x != r.id).toList(),
                      ),
                    ),
                  ),
              ],
            ),
          ),
          if (wake) ...[
            _row(
              'Ends at',
              SizedBox(
                width: 420,
                child: Row(
                  children: [
                    Expanded(
                      child: Slider(
                        key: const ValueKey('end-brightness'),
                        value: d.endBrightness.clamp(1, 100),
                        min: 1,
                        max: 100,
                        onChanged: (v) => _set(
                          _draft!.copyWith(endBrightness: v.roundToDouble()),
                        ),
                      ),
                    ),
                    Text('${d.endBrightness.round()} % brightness'),
                  ],
                ),
              ),
            ),
            _row(
              'Then',
              DropdownButton<int?>(
                key: const ValueKey('then'),
                value: d.turnOffAfterSeconds,
                style: dropStyle,
                items: [
                  for (final x in {
                    ...offAfter,
                    if (d.turnOffAfterSeconds != null) d.turnOffAfterSeconds!,
                  }.toList()..sort())
                    DropdownMenuItem(
                      value: x,
                      child: Text('Turn off after ${durationText(x)}'),
                    ),
                  const DropdownMenuItem(value: null, child: Text('Stay on')),
                ],
                onChanged: (v) =>
                    _set(_draft!.copyWith(turnOffAfterSeconds: () => v)),
              ),
            ),
          ],
          if (d.kind == ScheduleKind.goToSleep)
            _row(
              'Ends with',
              SegmentedButton<String>(
                showSelectedIcon: false,
                segments: const [
                  ButtonSegment(value: 'turn_off', label: Text('Lights off')),
                  ButtonSegment(
                    value: 'nightlight',
                    label: Text('Night light'),
                  ),
                  ButtonSegment(
                    value: 'minimum_brightness',
                    label: Text('Dimmest'),
                  ),
                ],
                selected: {d.endState},
                onSelectionChanged: (v) =>
                    _set(_draft!.copyWith(endState: v.first)),
              ),
            ),
          if (timer)
            _row(
              'When it ends',
              DropdownButton<String?>(
                key: const ValueKey('timer-end'),
                value:
                    room != null &&
                        h.scenesIn(room).any((x) => x['id'] == d.endSceneId)
                    ? d.endSceneId
                    : null,
                style: dropStyle,
                items: [
                  const DropdownMenuItem(
                    value: null,
                    child: Text('Turn the lights off'),
                  ),
                  if (room != null)
                    for (final sc in h.scenesIn(room))
                      DropdownMenuItem(
                        value: sc['id'] as String,
                        child: Text('Scene “${sc['metadata']['name']}”'),
                      ),
                ],
                onChanged: (v) => _set(_draft!.copyWith(endSceneId: () => v)),
              ),
            ),
          const Divider(height: 28),
          Row(
            children: [
              if (d.id != null)
                OutlinedButton(
                  style: OutlinedButton.styleFrom(foregroundColor: C.issue),
                  onPressed: () => _delete(d),
                  child: const Text('Delete'),
                ),
              const Spacer(),
              OutlinedButton(onPressed: _close, child: const Text('Cancel')),
              const SizedBox(width: 8),
              FilledButton(
                onPressed: () => _save(h),
                child: const Text('Add to pending'),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _day(Schedule d, String day) {
    final on = d.days.contains(day);
    return Material(
      color: on ? C.dark : C.panel,
      shape: CircleBorder(side: BorderSide(color: on ? C.dark : C.control)),
      child: InkWell(
        key: ValueKey('day-$day'),
        customBorder: const CircleBorder(),
        onTap: () => _set(
          _draft!.copyWith(
            days: on ? (d.days.toSet()..remove(day)) : {...d.days, day},
          ),
        ),
        child: SizedBox(
          width: 34,
          height: 34,
          child: Center(
            child: Text(
              day[0].toUpperCase(),
              style: TextStyle(
                color: on ? Colors.white : C.ink,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
        ),
      ),
    );
  }
}
