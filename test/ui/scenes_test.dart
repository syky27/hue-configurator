import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hue_setup/core/changes/change_set.dart';
import 'package:hue_setup/core/scenes/presets.dart';
import 'package:hue_setup/core/scenes/scene_model.dart';
import 'package:hue_setup/ui/app_state.dart';
import 'package:hue_setup/ui/scenes/scene_editor.dart';
import 'package:hue_setup/ui/theme.dart';

import '../support/app.dart';
import '../support/fixture.dart';

void main() {
  Future<void> openGroup(WidgetTester t, String name) async {
    await t.tap(find.widgetWithText(InkWell, name).first);
    await t.pump();
  }

  Future<void> newEmptyScene(WidgetTester t) async {
    await t.tap(find.text('+ New scene'));
    await t.pumpAndSettle();
    await t.tap(find.text('Empty'));
    await t.pumpAndSettle();
  }

  String nameField(WidgetTester t) => t
      .widget<TextField>(find.byKey(const ValueKey('scene-name')))
      .controller!
      .text;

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
    await newEmptyScene(t);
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
    await newEmptyScene(t);
    await t.tap(
      find.byKey(ValueKey('scene-check-${lightId(s, 'Hue color lamp 1')}')),
    );
    await t.pump();
    expect(find.byKey(const ValueKey('colour-wheel')), findsOneWidget);
  });

  testWidgets('saving a new scene adds a pending change', (t) async {
    final s = await pumpApp(t, section: Section.scenes);
    await openGroup(t, 'Kitchen');
    await newEmptyScene(t);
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
    await newEmptyScene(t);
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
    await newEmptyScene(t);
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
    await newEmptyScene(t);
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
    await newEmptyScene(t);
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
    await newEmptyScene(t);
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

  Map<String, dynamic> actionOf(WriteScene c, String rid) =>
      (c.body['actions'] as List).firstWhere(
            (x) => x['target']['rid'] == rid,
          )['action']
          as Map<String, dynamic>;

  testWidgets('moving colours save the palette, speed and auto_dynamic', (
    t,
  ) async {
    final s = await pumpApp(t, section: Section.scenes);
    await openGroup(t, 'Hallway');
    await newEmptyScene(t);
    expect(find.textContaining('Moves on'), findsNothing);
    await t.tap(find.byKey(const ValueKey('colours-move')));
    await t.pump();
    // one colour lamp; the four ambiance lamps stay still
    expect(find.textContaining('Moves on 1 of 5 lights'), findsOneWidget);
    expect(find.textContaining('stays still'), findsNWidgets(4));
    await t.enterText(find.byKey(const ValueKey('scene-name')), 'Drift');
    await t.tap(find.text('Save scene'));
    await t.pumpAndSettle();
    final c = s.changes.pending.single as WriteScene;
    expect(c.body['auto_dynamic'], isTrue);
    expect(c.body['speed'], 0.5);
    expect((c.body['palette']['color'] as List).length, 4);
  });

  testWidgets('a scene without moving colours saves auto_dynamic false', (
    t,
  ) async {
    final s = await pumpApp(t, section: Section.scenes);
    await openGroup(t, 'Hallway');
    await newEmptyScene(t);
    await t.enterText(find.byKey(const ValueKey('scene-name')), 'Still');
    await t.tap(find.text('Save scene'));
    await t.pumpAndSettle();
    final c = s.changes.pending.single as WriteScene;
    expect(c.body['auto_dynamic'], isFalse);
    expect(c.body.containsKey('palette'), isFalse);
  });

  testWidgets('a palette colour goes to the ticked lights', (t) async {
    final s = await pumpApp(t, section: Section.scenes);
    await openGroup(t, 'Hallway');
    await newEmptyScene(t);
    // nothing ticked: it says what to do
    await t.tap(find.byKey(const ValueKey('palette-0')));
    await t.pump();
    expect(
      find.textContaining('Tick lights in the table first'),
      findsOneWidget,
    );
    final lamp = lightId(s, 'Hue color lamp 1');
    // clicking a light's colour ticks just that light
    await t.tap(find.byKey(ValueKey('scene-colour-$lamp')));
    await t.pump();
    expect(find.text('1 light selected'), findsOneWidget);
    await t.tap(find.byKey(const ValueKey('palette-0')));
    await t.pump();
    await t.enterText(find.byKey(const ValueKey('scene-name')), 'Orange');
    await t.tap(find.text('Save scene'));
    await t.pumpAndSettle();
    final c = s.changes.pending.single as WriteScene;
    final a = (c.body['actions'] as List).firstWhere(
      (x) => x['target']['rid'] == lamp,
    );
    final want = rgbToXy(1, 0x8A / 255, 0x3D / 255); // first default colour
    expect(a['action']['color']['xy']['x'], closeTo(want.x, 0.001));
    expect(a['action']['color']['xy']['y'], closeTo(want.y, 0.001));
  });

  testWidgets('the palette adds and removes colours', (t) async {
    await pumpApp(t, section: Section.scenes);
    await openGroup(t, 'Hallway');
    await newEmptyScene(t);
    int count() => find
        .byWidgetPredicate(
          (w) =>
              w.key is ValueKey<String> &&
              RegExp(
                r'^palette-\d+$',
              ).hasMatch((w.key as ValueKey<String>).value),
        )
        .evaluate()
        .length;
    expect(count(), 4);
    await t.tap(find.byKey(const ValueKey('palette-remove-0')));
    await t.pump();
    expect(count(), 3);
    await t.tap(find.byKey(const ValueKey('palette-add')));
    await t.pumpAndSettle();
    final wheel = find.byKey(const ValueKey('palette-wheel'));
    // the dialog must not stretch the wheel past the size it picks on
    final paint = find.descendant(
      of: wheel,
      matching: find.byType(CustomPaint),
    );
    expect(t.getSize(paint), const Size(200, 200));
    await t.tapAt(t.getCenter(wheel) + const Offset(95, 0)); // red
    await t.pump();
    await t.tap(find.widgetWithText(FilledButton, 'Add'));
    await t.pumpAndSettle();
    expect(count(), 4);
  });

  testWidgets('play colours recalls a moving scene once it is applied', (
    t,
  ) async {
    final s = await pumpApp(t, section: Section.scenes);
    await t.runAsync(() => s.bridge.enableWrites());
    await openGroup(t, 'Hallway');
    await newEmptyScene(t);
    await t.tap(find.byKey(const ValueKey('colours-move')));
    await t.enterText(find.byKey(const ValueKey('scene-name')), 'Drift');
    await t.tap(find.text('Save scene'));
    await t.pumpAndSettle();
    final play = find.byKey(const ValueKey('play-Drift'));
    expect(play, findsNothing); // a new scene shows once it is applied
    await t.runAsync(() => s.applyChanges());
    await settleIo(t);
    await t.tap(play);
    await settleIo(t);
    final w = lastFake.writes.last;
    expect((w.method, w.type), ('PUT', 'scene'));
    expect(w.body, {
      'recall': {'action': 'dynamic_palette'},
    });
  });

  testWidgets(
    'an existing moving gradient scene reads back and saves the same',
    (t) async {
      final rs = loadFixture();
      final balcony = findNamed(rs, 'room', 'Balcony')['id'];
      final strip = rs.firstWhere(
        (r) =>
            r['type'] == 'light' &&
            r['gradient']?['mode'] == 'random_pixelated',
      )['id'];
      Map<String, dynamic> xy(double x, double y) => {
        'color': {
          'xy': {'x': x, 'y': y},
        },
      };
      for (final sc in rs.where(
        (r) => r['type'] == 'scene' && r['group']['rid'] == balcony,
      )) {
        sc['auto_dynamic'] = true;
        sc['speed'] = 0.8;
        sc['palette'] = {
          'color': [
            {
              ...xy(0.6, 0.3),
              'dimming': {'brightness': 50.0},
            },
            {
              ...xy(0.2, 0.1),
              'dimming': {'brightness': 50.0},
            },
          ],
          'dimming': [],
          'color_temperature': [],
          'effects': [],
        };
        for (final a in sc['actions'] as List) {
          if (a['target']['rid'] == strip) {
            a['action'] = {
              'on': {'on': true},
              'dimming': {'brightness': 60.0},
              'gradient': {
                'points': [xy(0.6, 0.3), xy(0.2, 0.1), xy(0.3, 0.6)],
                'mode': 'interpolated_palette_mirrored',
              },
            };
          }
        }
      }
      final s = await pumpApp(t, section: Section.scenes, resources: rs);
      await openGroup(t, 'Balcony');
      await t.tap(find.widgetWithText(OutlinedButton, 'Edit').first);
      await t.pumpAndSettle();
      expect(find.textContaining('Tick a gradient light'), findsOneWidget);
      await t.tap(find.byKey(ValueKey('scene-check-$strip')));
      await t.pump();
      expect(
        t.widget<Switch>(find.byKey(const ValueKey('colours-move'))).value,
        isTrue,
      );
      expect(find.text('Dynamic'), findsOneWidget);
      expect(find.byKey(const ValueKey('grad-point-2')), findsOneWidget);
      expect(find.byKey(const ValueKey('grad-point-3')), findsNothing);
      final seg = t.widget<SegmentedButton<String>>(
        find.byKey(const ValueKey('gradient-mode')),
      );
      expect(seg.selected, {'interpolated_palette_mirrored'});
      await t.tap(find.text('Save scene'));
      await t.pumpAndSettle();
      final c = s.changes.pending.single as WriteScene;
      expect(c.body['speed'], 0.8);
      expect((c.body['palette']['color'] as List).length, 2);
      final g = actionOf(c, strip)['gradient'];
      expect(g['mode'], 'interpolated_palette_mirrored');
      expect((g['points'] as List).map((p) => p['color']['xy']['x']), [
        0.6,
        0.2,
        0.3,
      ]);
    },
  );

  testWidgets('the gradient card fills, reverses, reorders and picks a mode', (
    t,
  ) async {
    final s = await pumpApp(t, section: Section.scenes);
    await openGroup(t, 'Balcony');
    await newEmptyScene(t);
    final strip = lightId(s, 'Balcony Strip');
    await t.tap(find.byKey(ValueKey('scene-check-$strip')));
    await t.pump();
    expect(find.textContaining('up to 5 colour points'), findsOneWidget);
    final seg = t.widget<SegmentedButton<String>>(
      find.byKey(const ValueKey('gradient-mode')),
    );
    expect(seg.segments.map((x) => x.value), [
      'interpolated_palette',
      'interpolated_palette_mirrored',
      'random_pixelated',
      'segmented_palette',
    ]);
    await t.tap(find.text('Fill from palette'));
    await t.pump();
    expect(find.byKey(const ValueKey('grad-point-3')), findsOneWidget);
    await t.tap(find.text('Scattered'));
    await t.pump();
    await t.enterText(find.byKey(const ValueKey('scene-name')), 'Strip');
    await t.tap(find.text('Save scene'));
    await t.pumpAndSettle();
    var g = actionOf(s.changes.pending.single as WriteScene, strip)['gradient'];
    expect(g['mode'], 'random_pixelated');
    final filled = [for (final p in g['points'] as List) p['color']['xy']];
    expect(filled.length, 4);

    // reopen a fresh editor: reverse, then drag the first point to the end
    s.changes.discard();
    await t.pump();
    await newEmptyScene(t);
    await t.tap(find.byKey(ValueKey('scene-check-$strip')));
    await t.pump();
    await t.tap(find.text('Fill from palette'));
    await t.pump();
    await t.tap(find.text('Reverse'));
    await t.pump();
    await t.drag(
      find.byKey(const ValueKey('grad-point-0')),
      const Offset(2000, 0),
    );
    await t.pump();
    await t.enterText(find.byKey(const ValueKey('scene-name')), 'Strip 2');
    await t.tap(find.text('Save scene'));
    await t.pumpAndSettle();
    g = actionOf(s.changes.pending.single as WriteScene, strip)['gradient'];
    final got = [for (final p in g['points'] as List) p['color']['xy']];
    // reversed: 3 2 1 0; first dragged to the end: 2 1 0 3
    expect(got, [filled[2], filled[1], filled[0], filled[3]]);
  });

  testWidgets('a typed hex colour changes the selected gradient point', (
    t,
  ) async {
    final s = await pumpApp(t, section: Section.scenes);
    await openGroup(t, 'Balcony');
    await newEmptyScene(t);
    await t.tap(
      find.byKey(ValueKey('scene-check-${lightId(s, 'Balcony Strip')}')),
    );
    await t.pump();
    await t.tap(find.byKey(const ValueKey('grad-point-1')));
    await t.pump();
    expect(find.text('Point 2'), findsOneWidget);
    await t.enterText(find.byKey(const ValueKey('grad-hex')), '#FF0000');
    await t.pump();
    await t.enterText(find.byKey(const ValueKey('scene-name')), 'Red point');
    await t.tap(find.text('Save scene'));
    await t.pumpAndSettle();
    final g = actionOf(
      s.changes.pending.single as WriteScene,
      lightId(s, 'Balcony Strip'),
    )['gradient'];
    expect(g['points'][1]['color']['xy']['x'], closeTo(0.64, 0.01));
  });

  Future<AppState> pumpEditor(
    WidgetTester t,
    String room,
    SceneLook look,
  ) async {
    final s = await pumpApp(t, section: Section.scenes);
    final g = s.home.rooms().firstWhere((r) => r.name == room).id;
    await t.pumpWidget(
      MaterialApp(
        theme: appTheme(),
        home: Scaffold(
          body: SceneEditor(state: s, groupId: g, start: look, onClose: () {}),
        ),
      ),
    );
    await t.pump();
    return s;
  }

  Map<String, Map> savedActions(AppState s) => {
    for (final a in (s.changes.pending.single as WriteScene).body['actions'])
      a['target']['rid'] as String: a['action'] as Map,
  };

  testWidgets('the editor starts from a look', (t) async {
    final ocean = scenePresets.firstWhere((p) => p.name == 'Ocean').look;
    final s = await pumpEditor(t, 'Living room', ocean);
    expect(
      t
          .widget<TextField>(find.byKey(const ValueKey('scene-name')))
          .controller!
          .text,
      'Ocean',
    );
    expect(
      t.widget<Switch>(find.byKey(const ValueKey('colours-move'))).value,
      isTrue,
    );
    await t.tap(find.text('Save scene'));
    await t.pump();
    final body = (s.changes.pending.single as WriteScene).body;
    expect(body['auto_dynamic'], isTrue);
    final actions = savedActions(s);
    final colours = {
      for (final a in actions.values)
        if (a['color'] != null)
          (x: a['color']['xy']['x'] as num, y: a['color']['xy']['y'] as num),
    };
    expect(colours, isNotEmpty);
    for (final c in colours) {
      expect(
        ocean.colors.any(
          (o) => (o.x - c.x).abs() < 0.001 && (o.y - c.y).abs() < 0.001,
        ),
        isTrue,
      );
    }
    for (final a in actions.values) {
      expect(a['on']['on'], isTrue);
      expect(a['dimming']['brightness'], closeTo(60, 0.5));
    }
  });

  testWidgets('a white-only room gets whites from a look', (t) async {
    final ocean = scenePresets.firstWhere((p) => p.name == 'Ocean').look;
    final s = await pumpEditor(t, 'Hallway', ocean);
    await t.tap(find.text('Save scene'));
    await t.pump();
    final amb = savedActions(s)[lightId(s, 'Hue ambiance lamp 1')]!;
    expect(amb['color'], isNull);
    expect(amb['color_temperature']['mirek'], isA<int>());
    expect(amb['dimming']['brightness'], closeTo(60, 0.5));
  });

  testWidgets('a look whose name is taken gets a number', (t) async {
    const relax = SceneLook(
      name: 'Relax',
      colors: [(x: 0.5, y: 0.4)],
      brightness: 50,
    );
    await pumpEditor(t, 'Hallway', relax);
    expect(
      t
          .widget<TextField>(find.byKey(const ValueKey('scene-name')))
          .controller!
          .text,
      'Relax 2',
    );
  });

  testWidgets('new scene opens the gallery', (t) async {
    await pumpApp(t, section: Section.scenes);
    await openGroup(t, 'Hallway');
    await t.tap(find.text('+ New scene'));
    await t.pumpAndSettle();
    for (final x in ['Gallery', 'From other rooms', 'Empty']) {
      expect(find.text(x), findsOneWidget);
    }
    for (final p in scenePresets) {
      expect(find.byKey(ValueKey('preset-${p.name}')), findsOneWidget);
    }
    await t.tap(find.byKey(const ValueKey('preset-Ocean')));
    await t.pumpAndSettle();
    expect(nameField(t), 'Ocean');
  });

  testWidgets('gallery tiles show their colours', (t) async {
    await pumpApp(t, section: Section.scenes);
    await openGroup(t, 'Hallway');
    await t.tap(find.text('+ New scene'));
    await t.pumpAndSettle();
    final strips = find.descendant(
      of: find.byKey(const ValueKey('preset-Ocean')),
      matching: find.byType(ColoredBox),
    );
    expect(strips, findsWidgets);
    for (final e in strips.evaluate()) {
      expect(e.size!.height, greaterThan(0));
    }
  });

  Future<AppState> openFromOtherRooms(
    WidgetTester t, {
    List<Map<String, dynamic>>? resources,
  }) async {
    final s = await pumpApp(t, section: Section.scenes, resources: resources);
    await openGroup(t, 'Hallway');
    await t.tap(find.text('+ New scene'));
    await t.pumpAndSettle();
    await t.tap(find.text('From other rooms'));
    await t.pumpAndSettle();
    return s;
  }

  String roomId(AppState s, String name) =>
      s.home.rooms().firstWhere((r) => r.name == name).id;

  testWidgets('copying a scene from another room', (t) async {
    final s = await openFromOtherRooms(t);
    final relax = s.home
        .scenesIn(roomId(s, 'Kitchen'))
        .firstWhere((x) => x['metadata']['name'] == 'Relax');
    expect(find.text('KITCHEN'), findsOneWidget);
    final tile = find.byKey(ValueKey('from-${relax['id']}'));
    await t.ensureVisible(tile);
    await t.tap(tile);
    await t.pumpAndSettle();
    // Hallway already has a Relax
    expect(nameField(t), 'Relax 2');
  });

  testWidgets("the room's own scenes aren't offered", (t) async {
    final s = await openFromOtherRooms(t);
    for (final x in s.home.scenesIn(roomId(s, 'Hallway'))) {
      expect(find.byKey(ValueKey('from-${x['id']}')), findsNothing);
    }
  });

  testWidgets("a scene with no colours isn't offered", (t) async {
    final rs = loadFixture();
    final kitchen = findNamed(rs, 'room', 'Kitchen');
    final light = rs.firstWhere((r) => r['type'] == 'light')['id'];
    rs.add({
      'id': 'all-off-scene',
      'type': 'scene',
      'metadata': {'name': 'All off'},
      'group': {'rid': kitchen['id'], 'rtype': 'room'},
      'actions': [
        {
          'target': {'rid': light, 'rtype': 'light'},
          'action': {
            'on': {'on': false},
          },
        },
      ],
    });
    await openFromOtherRooms(t, resources: rs);
    expect(find.byKey(const ValueKey('from-all-off-scene')), findsNothing);
    expect(find.text('All off'), findsNothing);
  });

  testWidgets('Empty opens a blank editor', (t) async {
    await pumpApp(t, section: Section.scenes);
    await openGroup(t, 'Hallway');
    await newEmptyScene(t);
    expect(nameField(t), '');
  });

  testWidgets('a moving look stays still in a room where nothing can move', (
    t,
  ) async {
    final ocean = scenePresets.firstWhere((p) => p.name == 'Ocean').look;
    final s = await pumpEditor(t, 'PH Bedroom', ocean);
    expect(
      t.widget<Switch>(find.byKey(const ValueKey('colours-move'))).value,
      isFalse,
    );
    await t.tap(find.text('Save scene'));
    await t.pump();
    final body = (s.changes.pending.single as WriteScene).body;
    expect(body['auto_dynamic'], isFalse);
    for (final a in savedActions(s).values) {
      expect(a['color'], isNull);
      expect(a['color_temperature']['mirek'], isA<int>());
    }
  });

  testWidgets('from other rooms says so when there is nothing to copy', (
    t,
  ) async {
    final rs = loadFixture();
    final hallway = findNamed(rs, 'room', 'Hallway')['id'];
    rs.removeWhere((r) => r['type'] == 'scene' && r['group']['rid'] != hallway);
    await openFromOtherRooms(t, resources: rs);
    expect(find.text('No scenes in other rooms to copy yet.'), findsOneWidget);
  });
}
