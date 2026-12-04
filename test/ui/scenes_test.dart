import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hue_setup/core/changes/change_set.dart';
import 'package:hue_setup/ui/app_state.dart';

import '../support/app.dart';

void main() {
  Future<void> openGroup(WidgetTester t, String name) async {
    await t.tap(find.widgetWithText(InkWell, name).first);
    await t.pump();
  }

  String lightId(AppState s, String name) =>
      s.home.lights().firstWhere((l) => l.name == name).lightId;

  testWidgets('scenes screen lists the scenes of a room', (t) async {
    await pumpApp(t, section: Section.scenes);
    await openGroup(t, 'Kitchen');
    for (final n in [
      'Relax',
      'Read',
      'Energize',
      'Concentrate',
      'Dimmed',
      'Nightlight',
    ]) {
      expect(find.text(n), findsOneWidget);
    }
  });

  testWidgets('a white-only selection offers only the Kelvin scale', (t) async {
    final s = await pumpApp(t, section: Section.scenes);
    await openGroup(t, 'Hallway');
    await t.tap(find.text('+ New scene'));
    await t.pumpAndSettle();
    await t.tap(
      find.byKey(ValueKey('scene-check-${lightId(s, 'Hue ambiance lamp 1')}')),
    );
    await t.pump();
    final seg = t.widget<SegmentedButton<String>>(
      find.byType(SegmentedButton<String>),
    );
    expect(
      seg.segments.firstWhere((x) => x.value == 'colour').enabled,
      isFalse,
    );
    expect(seg.selected, {'white'});
    expect(find.textContaining('white only'), findsWidgets);
    expect(find.byKey(const ValueKey('kelvin')), findsOneWidget);
  });

  testWidgets('a colour selection offers the colour wheel', (t) async {
    final s = await pumpApp(t, section: Section.scenes);
    await openGroup(t, 'Hallway');
    await t.tap(find.text('+ New scene'));
    await t.pumpAndSettle();
    await t.tap(
      find.byKey(ValueKey('scene-check-${lightId(s, 'Hue color lamp 1')}')),
    );
    await t.pump();
    expect(find.byKey(const ValueKey('colour-wheel')), findsOneWidget);
  });

  testWidgets('saving a new scene adds a pending change', (t) async {
    final s = await pumpApp(t, section: Section.scenes);
    await openGroup(t, 'Kitchen');
    await t.tap(find.text('+ New scene'));
    await t.pumpAndSettle();
    await t.enterText(find.byKey(const ValueKey('scene-name')), 'Evening glow');
    await t.tap(find.text('Spread over all'));
    await t.pump();
    await t.tap(find.text('Save scene'));
    await t.pumpAndSettle();
    final c = s.changes.pending.single as WriteScene;
    expect(c.sceneId, isNull);
    expect((c.body['actions'] as List).length, 16);
  });

  testWidgets('try on lights is disabled while read-only', (t) async {
    await pumpApp(t, section: Section.scenes);
    await openGroup(t, 'Kitchen');
    await t.tap(find.text('+ New scene'));
    await t.pumpAndSettle();
    expect(
      t
          .widget<OutlinedButton>(
            find.widgetWithText(OutlinedButton, 'Try on lights'),
          )
          .onPressed,
      isNull,
    );
  });

  testWidgets('copy to rooms adds one scene per picked room', (t) async {
    final s = await pumpApp(t, section: Section.scenes);
    await openGroup(t, 'Kitchen');
    await t.tap(find.byKey(const ValueKey('copy-Relax')));
    await t.pumpAndSettle();
    await t.tap(find.widgetWithText(CheckboxListTile, 'Balcony'));
    await t.pump();
    await t.tap(find.widgetWithText(FilledButton, 'Copy to 1 room'));
    await t.pumpAndSettle();
    // Balcony already has a "Relax": it is replaced (PUT), not duplicated
    final c = s.changes.pending.single as WriteScene;
    expect(c.sceneId, isNotNull);
  });

  Future<AppState> openColourPicker(WidgetTester t) async {
    final s = await pumpApp(t, section: Section.scenes);
    await openGroup(t, 'Hallway');
    await t.tap(find.text('+ New scene'));
    await t.pumpAndSettle();
    await t.tap(
      find.byKey(ValueKey('scene-check-${lightId(s, 'Hue color lamp 1')}')),
    );
    await t.pump();
    return s;
  }

  testWidgets('dragging on the wheel updates the hex field live', (t) async {
    await openColourPicker(t);
    final wheel = find.byKey(const ValueKey('colour-wheel'));
    final centre = t.getCenter(wheel);
    final g = await t.startGesture(
      centre + const Offset(95, 0),
    ); // right edge = red
    await t.pump();
    expect(
      t
          .widget<TextField>(find.byKey(const ValueKey('hex-field')))
          .controller!
          .text,
      '#FF0000',
    );
    await g.moveTo(centre + const Offset(-95, 0)); // left edge = cyan
    await t.pump();
    expect(
      t
          .widget<TextField>(find.byKey(const ValueKey('hex-field')))
          .controller!
          .text,
      '#00FFFF',
    );
    await g.up();
  });

  testWidgets('typing a hex colour applies it to the selected light', (
    t,
  ) async {
    final s = await openColourPicker(t);
    await t.enterText(find.byKey(const ValueKey('hex-field')), '#FF0000');
    await t.testTextInput.receiveAction(TextInputAction.done);
    await t.pump();
    await t.tap(find.text('Apply to 1 light'));
    await t.pump();
    await t.enterText(find.byKey(const ValueKey('scene-name')), 'Red');
    await t.tap(find.text('Save scene'));
    await t.pumpAndSettle();
    final c = s.changes.pending.single as WriteScene;
    final a = (c.body['actions'] as List).firstWhere(
      (x) => x['target']['rid'] == lightId(s, 'Hue color lamp 1'),
    );
    expect(a['action']['color']['xy']['x'], closeTo(0.64, 0.01));
    expect(a['action']['color']['xy']['y'], closeTo(0.33, 0.01));
  });

  testWidgets('an invalid hex colour is refused with a message', (t) async {
    await openColourPicker(t);
    await t.enterText(find.byKey(const ValueKey('hex-field')), '#12G');
    await t.testTextInput.receiveAction(TextInputAction.done);
    await t.pump();
    expect(find.text('Use #RRGGBB, e.g. #FF8A3D'), findsOneWidget);
  });
}
