import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hue_setup/core/changes/change_set.dart';
import 'package:hue_setup/ui/app_state.dart';

import '../support/app.dart';
import '../support/schedules.dart';

void main() {
  Future<AppState> open(WidgetTester t) =>
      pumpApp(t, section: Section.schedules, resources: fixtureWithSchedules());

  testWidgets('the real home shows the empty state', (t) async {
    await pumpApp(t, section: Section.schedules);
    expect(find.textContaining('No schedules yet'), findsOneWidget);
    expect(find.text('+ New schedule'), findsOneWidget);
  });

  testWidgets('lists schedules with a count in the nav', (t) async {
    await open(t);
    expect(find.text('Weekdays · 06:45'), findsOneWidget);
    expect(find.text('PH Bedroom · fades in over 30 min'), findsOneWidget);
    expect(find.text('Every day · 21:00'), findsOneWidget);
    expect(find.text('Balcony off after 2 h'), findsOneWidget);
    // Coming home is read-only and explains why
    expect(find.text('Hue app only'), findsOneWidget);
    expect(
      find.textContaining('phone’s location', skipOffstage: false),
      findsOneWidget,
    );
    final navItem = find.ancestor(
      of: find.text('Schedules').first,
      matching: find.byType(InkWell),
    );
    expect(
      find.descendant(of: navItem.first, matching: find.text('4')),
      findsOneWidget,
    );
  });

  testWidgets('toggle adds an enabled update', (t) async {
    final s = await open(t);
    await t.tap(find.byKey(const ValueKey('enabled-sched-timer')));
    await t.pump();
    final c = s.changes.pending.single as UpdateResource;
    expect(c.type, 'behavior_instance');
    expect(c.id, 'sched-timer');
    expect(c.body, {'enabled': true});
  });

  testWidgets('edit a wake up and add it to pending', (t) async {
    final s = await open(t);
    await t.tap(find.byKey(const ValueKey('schedule-sched-wake')));
    await t.pumpAndSettle();
    expect(find.text('Lights fully on at'), findsOneWidget);
    await t.tap(find.byKey(const ValueKey('day-saturday')));
    await t.tap(find.text('10 min'));
    await t.tap(find.widgetWithText(FilterChip, 'Kitchen'));
    await t.pump();
    await t.tap(find.byKey(const ValueKey('then')));
    await t.pumpAndSettle();
    await t.tap(find.text('Stay on').last);
    await t.pumpAndSettle();
    await t.tap(find.text('Add to pending'));
    await t.pump();
    final w = s.changes.pending.single as WriteSchedule;
    expect(w.id, 'sched-wake');
    final c = w.body['configuration'];
    expect(c['when']['recurrence_days'], contains('saturday'));
    expect(c['fade_in_duration'], {'seconds': 600});
    expect((c['where'] as List), hasLength(2));
    expect(c.containsKey('turn_lights_off_after'), isFalse);
    expect(c['style'], 'sunrise'); // kept from the bridge
  });

  testWidgets('new timer asks the kind and needs a room', (t) async {
    final s = await open(t);
    await t.tap(find.text('+ New schedule'));
    await t.pumpAndSettle();
    await t.tap(find.widgetWithText(SimpleDialogOption, 'Timer'));
    await t.pumpAndSettle();
    expect(find.text('New · not saved'), findsOneWidget);
    await t.tap(find.text('Add to pending'));
    await t.pump();
    expect(s.changes.pending, isEmpty);
    expect(find.text('Pick at least one room.'), findsOneWidget);
    await t.enterText(
      find.byKey(const ValueKey('name-null-ScheduleKind.timer')),
      'Kitchen timer',
    );
    await t.tap(find.widgetWithText(FilterChip, 'Kitchen'));
    await t.pump();
    await t.tap(find.byKey(const ValueKey('duration')));
    await t.pumpAndSettle();
    await t.tap(find.text('10 min').last);
    await t.pumpAndSettle();
    await t.tap(find.text('Add to pending'));
    await t.pump();
    final w = s.changes.pending.single as WriteSchedule;
    expect(w.id, isNull);
    expect(w.summary, 'New schedule “Kitchen timer”');
    expect(w.body['configuration']['duration'], {'seconds': 600});
    expect(w.body['metadata'], {'name': 'Kitchen timer'});
  });

  testWidgets('delete asks first, then adds a delete', (t) async {
    final s = await open(t);
    await t.tap(find.byKey(const ValueKey('schedule-sched-sleep')));
    await t.pumpAndSettle();
    await t.tap(find.widgetWithText(OutlinedButton, 'Delete'));
    await t.pumpAndSettle();
    expect(find.text('Delete “Go to sleep”?'), findsOneWidget);
    await t.tap(find.widgetWithText(TextButton, 'Cancel'));
    await t.pumpAndSettle();
    expect(s.changes.pending, isEmpty);
    await t.tap(find.widgetWithText(OutlinedButton, 'Delete'));
    await t.pumpAndSettle();
    await t.tap(find.widgetWithText(FilledButton, 'Delete'));
    await t.pumpAndSettle();
    final d = s.changes.pending.single as DeleteSchedule;
    expect(d.id, 'sched-sleep');
  });

  testWidgets('coming home opens read-only', (t) async {
    await open(t);
    await t.tap(find.byKey(const ValueKey('schedule-sched-home')));
    await t.pumpAndSettle();
    expect(find.text('Add to pending'), findsNothing);
    expect(find.text('Hue app only'), findsNWidgets(2));
  });

  testWidgets('the wake up editor says when it runs next', (t) async {
    await open(t);
    await t.tap(find.byKey(const ValueKey('schedule-sched-wake')));
    await t.pumpAndSettle();
    final line = t.widget<Text>(find.byKey(const ValueKey('next-run'))).data!;
    expect(
      line.endsWith('(starts fading)') || line.startsWith('Fading in now'),
      isTrue,
      reason: line,
    );
  });
}
