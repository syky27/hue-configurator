import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hue_setup/core/changes/change_set.dart';
import 'package:hue_setup/ui/app_state.dart';

import '../support/app.dart';

void main() {
  testWidgets('shows hallway area with 7 slots and sensor lights', (t) async {
    await pumpApp(t, section: Section.motion);
    expect(find.text('Hallway MotionAware area'), findsWidgets);
    expect(
      find.byWidgetPredicate(
        (w) =>
            w.key is ValueKey &&
            '${(w.key as ValueKey).value}'.startsWith('slot-row-'),
      ),
      findsNWidgets(7),
    );
    expect(find.text('Hue color lamp 1'), findsOneWidget);
    expect(find.text('Motion 17 Evening'), findsOneWidget);
  });

  testWidgets('sensitivity change adds a convenience_area_motion update', (
    t,
  ) async {
    final s = await pumpApp(t, section: Section.motion);
    final slider = t.widget<Slider>(find.byKey(const ValueKey('sensitivity')));
    slider.onChanged!(3);
    slider.onChangeEnd!(3);
    await t.pump();
    final c = s.changes.pending.single as UpdateResource;
    expect(c.type, 'convenience_area_motion');
    expect(c.body, {
      'sensitivity': {'sensitivity': 3},
    });
    expect(find.text('Sensitivity · 3 of 4'.toUpperCase()), findsOneWidget);
  });

  testWidgets('slot scene change adds WriteProgram', (t) async {
    final s = await pumpApp(t, section: Section.motion);
    await t.tap(find.byKey(const ValueKey('slot-scene-3')));
    await t.pumpAndSettle();
    await t.tap(find.text('Relax').last);
    await t.pumpAndSettle();
    final w = s.changes.pending.single as WriteProgram;
    final relax = s.home
        .scenesIn(s.home.motionAreas().single.roomId)
        .firstWhere((x) => x['metadata']['name'] == 'Relax')['id'];
    expect(
      jsonEncode(w.configuration['motion']['when']['timeslots'][3]),
      contains(relax),
    );
    expect(find.text('Relax'), findsWidgets);
  });

  testWidgets('motion on-off is a change on the area', (t) async {
    final s = await pumpApp(t, section: Section.motion);
    await t.tap(find.byKey(const ValueKey('area-enabled')));
    await t.pump();
    final c = s.changes.pending.single as UpdateResource;
    expect(c.type, 'motion_area_configuration');
    expect(c.body.keys, ['enabled']);
  });

  testWidgets('changing sensor lights adds a participants update', (t) async {
    final s = await pumpApp(t, section: Section.motion);
    await t.tap(find.text('Change sensor lights…'));
    await t.pumpAndSettle();
    await t.tap(find.widgetWithText(CheckboxListTile, 'Hue ambiance lamp 1'));
    await t.pump(); // swap: untick one, then the fifth becomes tickable
    await t.tap(find.widgetWithText(CheckboxListTile, 'Hue ambiance lamp 2'));
    await t.pump();
    await t.tap(find.widgetWithText(FilledButton, 'Use 4 lights'));
    await t.pumpAndSettle();
    final c = s.changes.pending.single as UpdateResource;
    expect(c.type, 'motion_area_configuration');
    expect((c.body['participants'] as List).length, 4);
  });

  testWidgets('a fifth sensor light cannot be ticked', (t) async {
    // The bridge refuses more than 4: "Invalid rfsensing area configuration participants".
    await pumpApp(t, section: Section.motion);
    await t.tap(find.text('Change sensor lights…'));
    await t.pumpAndSettle();
    final fifth = t.widget<CheckboxListTile>(
      find.widgetWithText(CheckboxListTile, 'Hue ambiance lamp 2'),
    );
    expect(fifth.value, isFalse);
    expect(fifth.onChanged, isNull);
    expect(find.textContaining('at most 4'), findsWidgets);
  });

  testWidgets('blink sensor lights needs Allow changes', (t) async {
    await pumpApp(t, section: Section.motion);
    final b = t.widget<OutlinedButton>(
      find.widgetWithText(OutlinedButton, 'Blink sensor lights'),
    );
    expect(b.onPressed, isNull);
  });

  testWidgets('clicking a sensor light blinks just that light', (t) async {
    final s = await pumpApp(t, section: Section.motion);
    await t.runAsync(() => s.bridge.enableWrites());
    await t.pump();
    await t.tap(find.widgetWithText(ActionChip, 'Hue color lamp 1'));
    await settleIo(t);
    final lamp = s.home
        .lights()
        .firstWhere((l) => l.name == 'Hue color lamp 1')
        .lightId;
    expect(lastFake.writes.single.id, lamp);
    expect(lastFake.writes.single.body, {
      'identify': {'action': 'identify'},
    });
  });

  testWidgets('sensor light chips do nothing while read-only', (t) async {
    await pumpApp(t, section: Section.motion);
    expect(
      t
          .widget<ActionChip>(
            find.widgetWithText(ActionChip, 'Hue color lamp 1'),
          )
          .onPressed,
      isNull,
    );
  });

  testWidgets('fewer than 3 sensor lights is refused', (t) async {
    await pumpApp(t, section: Section.motion);
    await t.tap(find.text('Change sensor lights…'));
    await t.pumpAndSettle();
    await t.tap(find.widgetWithText(CheckboxListTile, 'Hue ambiance lamp 1'));
    await t.tap(find.widgetWithText(CheckboxListTile, 'Hue ambiance lamp 3'));
    await t.pump();
    expect(find.textContaining('at least 3'), findsWidgets);
    final b = find.ancestor(
      of: find.textContaining('Use 2 lights'),
      matching: find.byType(FilledButton),
    );
    expect(t.widget<FilledButton>(b).onPressed, isNull);
  });
}
