import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hue_setup/core/changes/change_set.dart';
import 'package:hue_setup/core/programs/motion_program.dart';
import 'package:hue_setup/ui/app_state.dart';
import 'package:hue_setup/ui/common/widgets.dart';

import '../support/app.dart';
import '../support/motion_sensors.dart';

void main() {
  Future<AppState> sensorsApp(WidgetTester t) async {
    final s = await pumpApp(
      t,
      section: Section.motion,
      resources: fixtureWithSensors(),
    );
    await t.tap(find.text('Motion sensors · 3'));
    await t.pump();
    return s;
  }

  testWidgets('without sensors there is no toggle and areas show', (t) async {
    await pumpApp(t, section: Section.motion);
    expect(find.byKey(const ValueKey('motion-kind')), findsNothing);
    expect(find.text('Hallway MotionAware area'), findsWidgets);
    expect(find.textContaining('set up in the Hue app'), findsOneWidget);
  });

  testWidgets('toggle shows counts and switches to sensor cards', (t) async {
    await pumpApp(t, section: Section.motion, resources: fixtureWithSensors());
    expect(find.text('Motion areas · 1'), findsOneWidget);
    expect(find.text('Hallway MotionAware area'), findsWidgets);
    await t.tap(find.text('Motion sensors · 3'));
    await t.pump();
    expect(find.text('Hallway sensor'), findsWidgets);
    expect(find.text('Hue outdoor sensor'), findsOneWidget);
    expect(find.text('Battery 78 %'), findsOneWidget);
    expect(find.text('21.4 °C'), findsOneWidget);
    expect(find.textContaining('motion '), findsWidgets);
    expect(find.text('Hue app only'), findsOneWidget);
  });

  testWidgets('battery under 20 % is a warning pill', (t) async {
    await sensorsApp(t);
    expect(find.widgetWithText(Pill, 'Battery 12 %'), findsOneWidget);
  });

  testWidgets('enabled switch writes the motion resource', (t) async {
    final s = await sensorsApp(t);
    await t.tap(
      find.byKey(const ValueKey('sensor-enabled-test-outdoor-sensor')),
    );
    await t.pump();
    final c = s.changes.pending.single as UpdateResource;
    expect(c.type, 'motion');
    expect(c.id, 'test-outdoor-sensor-motion');
    expect(c.body, {'enabled': false});
  });

  testWidgets('sensitivity is a segmented control on the motion resource', (
    t,
  ) async {
    final s = await sensorsApp(t);
    // Bathroom sorts first, so it is the one shown
    await t.tap(find.byKey(const ValueKey('sensor-card-test-hallway-sensor')));
    await t.pump();
    await t.tap(find.text('Medium'));
    await t.pump();
    final c = s.changes.pending.single as UpdateResource;
    expect(c.type, 'motion');
    expect(c.id, 'test-hallway-sensor-motion');
    expect(c.body, {
      'sensitivity': {'sensitivity': 1},
    });
  });

  testWidgets('darkness and slots are written to the sensor program', (
    t,
  ) async {
    final s = await sensorsApp(t);
    await t.tap(find.byKey(const ValueKey('sensor-card-test-hallway-sensor')));
    await t.pump();
    expect(find.text('60 lux'), findsOneWidget);
    expect(
      find.textContaining(
        'darker than 60 lux, so motion would turn the lights on',
      ),
      findsOneWidget,
    );
    final slider = t.widget<Slider>(
      find.byKey(const ValueKey('dark-threshold')),
    );
    slider.onChanged!(slider.max);
    slider.onChangeEnd!(slider.max);
    await t.pump();
    final w = s.changes.pending.single as WriteProgram;
    expect(w.programId, 'test-hallway-sensor-program');
    expect(w.scriptId, motionSensorScriptId);
    expect(
      w.configuration['settings']['daylight_sensitivity']['dark_threshold'],
      anyLightLevel,
    );
    expect(find.text('any light'), findsOneWidget);

    await t.tap(find.byKey(const ValueKey('slot-scene-1')));
    await t.pumpAndSettle();
    await t.tap(find.text('Read').last);
    await t.pumpAndSettle();
    final w2 = s.changes.pending.last as WriteProgram;
    final read = s.home
        .scenesIn(s.home.motionSensors()[1].roomId!)
        .firstWhere((x) => x['metadata']['name'] == 'Read')['id'];
    expect(
      jsonEncode(w2.configuration['when']['timeslots'][1]),
      contains(read),
    );
  });

  testWidgets('a sensor without a program says so', (t) async {
    await sensorsApp(t);
    await t.tap(find.byKey(const ValueKey('sensor-card-test-outdoor-sensor')));
    await t.pump();
    expect(find.textContaining('no motion program yet'), findsOneWidget);
    expect(find.byKey(const ValueKey('dark-threshold')), findsNothing);
  });

  testWidgets('copy settings to another sensor creates its program', (t) async {
    final s = await sensorsApp(t);
    await t.tap(find.byKey(const ValueKey('sensor-card-test-hallway-sensor')));
    await t.pump();
    await t.tap(find.text('Copy settings to…'));
    await t.pumpAndSettle();
    await t.tap(find.textContaining('Outdoor sensor ('));
    await t.pumpAndSettle();
    expect(find.text('3 of 3 scenes found in Balcony'), findsOneWidget);
    await t.tap(find.widgetWithText(FilledButton, 'Copy'));
    await t.pumpAndSettle();
    final w = s.changes.pending.whereType<WriteProgram>().single;
    expect(w.programId, isNull);
    expect(w.scriptId, motionSensorScriptId);
    expect(w.configuration['source']['rid'], 'test-outdoor-sensor');
  });

  testWidgets('blink lights needs Allow changes, then blinks the room', (
    t,
  ) async {
    final s = await sensorsApp(t);
    await t.tap(find.byKey(const ValueKey('sensor-card-test-hallway-sensor')));
    await t.pump();
    final b = find.widgetWithText(OutlinedButton, 'Blink lights');
    expect(t.widget<OutlinedButton>(b).onPressed, isNull);
    await t.runAsync(() => s.bridge.enableWrites());
    await t.pump();
    await t.tap(b);
    await settleIo(t);
    final hall = s.home.byId(s.home.motionSensors()[1].roomId!)!;
    expect(
      lastFake.writes.map((w) => w.id).toSet(),
      s.home.lightIdsIn(hall).toSet(),
    );
    expect(lastFake.writes.first.body, {
      'identify': {'action': 'identify'},
    });
  });
}
