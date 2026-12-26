import 'package:flutter/material.dart';
import '../../core/safety/restore.dart';
import '../../core/schedules/schedules.dart';
import '../../core/bridge/bridge.dart';
import '../../core/changes/change_set.dart';
import '../app_state.dart';
import '../common/widgets.dart';

class AllDayEditor extends StatefulWidget {
  const AllDayEditor({
    super.key,
    required this.resource,
    required this.state,
    required this.close,
  });
  final Map<String, dynamic> resource;
  final AppState state;
  final VoidCallback close;
  @override
  State<AllDayEditor> createState() => _AllDayEditorState();
}

class _AllDayEditorState extends State<AllDayEditor> {
  late final List weeks = jsonCopy(widget.resource['week_timeslots']);
  late final int originalFade =
      widget.resource['transition_duration'] as int? ?? 0;
  late int fade = originalFade;
  Future<void> changeTime(Map slot, List slots) async {
    final t = slot['start_time']['time'];
    final picked = await showTimePicker(
      context: context,
      initialTime: TimeOfDay(hour: t['hour'], minute: t['minute']),
    );
    if (!mounted || picked == null) return;
    if (slots.any(
      (other) =>
          other != slot &&
          other['start_time']['time']?['hour'] == picked.hour &&
          other['start_time']['time']?['minute'] == picked.minute,
    )) {
      toast(context, 'Choose a different start time for each scene.');
      return;
    }
    setState(() {
      t['hour'] = picked.hour;
      t['minute'] = picked.minute;
      t['second'] = 0;
      if (slots.every((s) => s['start_time']['kind'] == 'time')) {
        int minute(Map s) =>
            s['start_time']['time']['hour'] * 60 +
            s['start_time']['time']['minute'];
        slots.sort((a, b) => minute(a).compareTo(minute(b)));
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final r = widget.resource;
    final home = widget.state.preview;
    final scenes = home.scenesIn(r['group']['rid']);
    final fades = {
      0,
      60000,
      300000,
      600000,
      900000,
      1800000,
      originalFade,
    }.toList()..sort();
    final body = <String, dynamic>{
      if (!jsonEquals(weeks, r['week_timeslots'])) 'week_timeslots': weeks,
      if (fade != originalFade) 'transition_duration': fade,
    };
    return Panel(
      padding: const EdgeInsets.all(20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            r['metadata']['name'],
            style: Theme.of(context).textTheme.titleLarge,
          ),
          Text(home.nameOf(r['group']['rid'])),
          for (final week in weeks) ...[
            const SizedBox(height: 16),
            Wrap(
              spacing: 4,
              children: [
                for (final day in weekdays)
                  FilterChip(
                    label: Text(day.substring(0, 3)),
                    selected: week['recurrence'].contains(day),
                    onSelected:
                        weeks.any(
                              (other) =>
                                  other != week &&
                                  other['recurrence'].contains(day),
                            ) ||
                            (week['recurrence'].length == 1 &&
                                week['recurrence'].contains(day))
                        ? null
                        : (selected) => setState(() {
                            week['recurrence'] = [
                              for (final d in weekdays)
                                if (d == day
                                    ? selected
                                    : week['recurrence'].contains(d))
                                  d,
                            ];
                          }),
                  ),
              ],
            ),
            for (final slot in week['timeslots'])
              Row(
                children: [
                  TextButton(
                    onPressed: slot['start_time']['kind'] == 'time'
                        ? () => changeTime(slot, week['timeslots'])
                        : null,
                    child: Text(
                      slot['start_time']['kind'] == 'time'
                          ? TimeOfDay(
                              hour: slot['start_time']['time']['hour'],
                              minute: slot['start_time']['time']['minute'],
                            ).format(context)
                          : slot['start_time']['kind'],
                    ),
                  ),
                  Expanded(
                    child: DropdownButton<String>(
                      isExpanded: true,
                      value: slot['target']['rid'],
                      items: [
                        if (!scenes.any(
                          (s) => s['id'] == slot['target']['rid'],
                        ))
                          DropdownMenuItem(
                            value: slot['target']['rid'] as String,
                            child: const Text('Unavailable scene'),
                          ),
                        for (final s in scenes)
                          DropdownMenuItem(
                            value: s['id'] as String,
                            child: Text(s['metadata']['name']),
                          ),
                      ],
                      onChanged: (id) {
                        if (id != null) {
                          setState(
                            () =>
                                slot['target'] = {'rid': id, 'rtype': 'scene'},
                          );
                        }
                      },
                    ),
                  ),
                ],
              ),
          ],
          const SizedBox(height: 16),
          const Text('Transition duration'),
          DropdownButton<int>(
            value: fade,
            items: [
              for (final v in fades)
                DropdownMenuItem(
                  value: v,
                  child: Text(
                    v == 0
                        ? 'Instant'
                        : v % 60000 == 0
                        ? '${v ~/ 60000} min'
                        : '${v / 1000} s',
                  ),
                ),
            ],
            onChanged: (v) {
              if (v != null) setState(() => fade = v);
            },
          ),
          Wrap(
            spacing: 8,
            children: [
              TextButton(onPressed: widget.close, child: const Text('Cancel')),
              FilledButton(
                onPressed: body.isEmpty
                    ? null
                    : () {
                        widget.state.addChange(
                          UpdateResource(
                            'smart_scene',
                            r['id'],
                            body,
                            'Edit all-day scene “${r['metadata']['name']}” in ${home.nameOf(r['group']['rid'])}',
                          ),
                        );
                        widget.close();
                      },
                child: const Text('Add to pending'),
              ),
            ],
          ),
        ],
      ),
    );
  }
}
