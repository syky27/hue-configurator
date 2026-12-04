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
            find.widgetWithText(OutlinedButton, 'Try on all 16 lights'),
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

  testWidgets(
    'a scene used by switches cannot be deleted and says where it is used',
    (t) async {
      final s = await pumpApp(t, section: Section.scenes);
      await openGroup(t, 'Hallway');
      await t.tap(find.byKey(const ValueKey('delete-Energize')));
      await t.pumpAndSettle();
      expect(find.textContaining('Hallway Entrance Switch'), findsOneWidget);
      expect(find.widgetWithText(FilledButton, 'Delete'), findsNothing);
      await t.tap(find.text('OK'));
      await t.pumpAndSettle();
      expect(s.changes.pending, isEmpty);
    },
  );

  testWidgets('an unused scene can be deleted after confirming', (t) async {
    final s = await pumpApp(t, section: Section.scenes);
    await openGroup(t, 'Living room');
    final unused = s.home
        .scenesIn(s.home.rooms().firstWhere((r) => r.name == 'Living room').id)
        .firstWhere(
          (x) => s.home.sceneUsers(x['id'] as String).isEmpty,
        )['metadata']['name'];
    await t.tap(find.byKey(ValueKey('delete-$unused')));
    await t.pumpAndSettle();
    await t.tap(find.widgetWithText(FilledButton, 'Delete'));
    await t.pumpAndSettle();
    expect(s.changes.pending.single, isA<DeleteScene>());
  });

  testWidgets('the editor of an existing scene has a delete button', (t) async {
    await pumpApp(t, section: Section.scenes);
    await openGroup(t, 'Kitchen');
    await t.tap(find.widgetWithText(OutlinedButton, 'Edit').first);
    await t.pumpAndSettle();
    expect(find.widgetWithText(OutlinedButton, 'Delete scene'), findsOneWidget);
  });

  testWidgets('try on lights carries on past a light that fails and names it', (
    t,
  ) async {
    final s = await pumpApp(t, section: Section.scenes);
    await t.runAsync(() => s.bridge.enableWrites());
    await openGroup(t, 'Hallway');
    await t.tap(find.text('+ New scene'));
    await t.pumpAndSettle();
    lastFake.failAfter(0);
    await t.tap(find.widgetWithText(OutlinedButton, 'Try on all 5 lights'));
    await settleIo(t);
    expect(lastFake.writes.length, 4); // 5 lights, the first failed
    expect(find.textContaining('Shown on 4 of 5 lights'), findsOneWidget);
    expect(find.textContaining('Hue ambiance lamp 4'), findsWidgets);
  });

  testWidgets('try on lights only touches the ticked lights', (t) async {
    final s = await pumpApp(t, section: Section.scenes);
    await t.runAsync(() => s.bridge.enableWrites());
    await openGroup(t, 'Hallway');
    await t.tap(find.text('+ New scene'));
    await t.pumpAndSettle();
    final lamp = lightId(s, 'Hue color lamp 1');
    await t.tap(find.byKey(ValueKey('scene-check-$lamp')));
    await t.pump();
    await t.tap(find.widgetWithText(OutlinedButton, 'Try on 1 light'));
    await settleIo(t);
    expect(lastFake.writes.map((w) => w.id), [lamp]);
  });

  testWidgets('the scene editor can add a light to its zone and the scene', (
    t,
  ) async {
    final s = await pumpApp(t, section: Section.scenes);
    await openGroup(t, 'Strips');
    await t.tap(find.text('+ New scene'));
    await t.pumpAndSettle();
    await t.tap(find.text('+ Add lights…'));
    await t.pumpAndSettle();
    await t.enterText(find.byKey(const ValueKey('picker-search')), 'K1');
    await t.pump();
    await t.tap(find.widgetWithText(CheckboxListTile, 'K1'));
    await t.pump();
    await t.tap(find.widgetWithText(FilledButton, 'Add 1 light'));
    await t.pumpAndSettle();
    final k1 = lightId(s, 'K1');
    expect(find.byKey(ValueKey('scene-check-$k1')), findsOneWidget);
    await t.enterText(find.byKey(const ValueKey('scene-name')), 'With K1');
    await t.tap(find.text('Save scene'));
    await t.pumpAndSettle();
    expect(
      s.changes.pending.first,
      isA<SetZoneMembership>(),
    ); // zone first, then the scene
    final scene = s.changes.pending.last as WriteScene;
    expect(
      (scene.body['actions'] as List).map((a) => a['target']['rid']),
      contains(k1),
    );
  });
}
