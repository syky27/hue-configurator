// Renders each screen to tool/shots/*.png from the fixture, for visual checks:
//   flutter test tool/screenshots_test.dart --update-goldens
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hue_setup/ui/app_state.dart';
import 'package:hue_setup/ui/shell.dart';

import '../test/support/app.dart';

Future<void> _font(String family, String path) async {
  final bytes = File(path).readAsBytesSync();
  await (FontLoader(family)..addFont(Future.value(ByteData.view(bytes.buffer)))).load();
}

void main() {
  setUpAll(() async {
    await _font('Roboto', '/System/Library/Fonts/Supplemental/Arial.ttf');
    await _font('MaterialIcons', '${Platform.environment['FLUTTER_ROOT']}/bin/cache/artifacts/material_fonts/MaterialIcons-Regular.otf');
  });

  Future<void> shot(WidgetTester t, String name) async {
    await t.pumpAndSettle();
    await expectLater(find.byType(Shell), matchesGoldenFile('shots/$name.png'));
  }

  for (final s in Section.values) {
    testWidgets('screen ${s.name}', (t) async {
      await pumpApp(t, section: s);
      await shot(t, s.name);
    });
  }

  testWidgets('switches paste', (t) async {
    final s = await pumpApp(t, section: Section.switches);
    String dev(String n) => s.home.switches().firstWhere((x) => x.name == n).deviceId;
    await t.tap(find.byKey(ValueKey('copy-${dev('Hallway Entrance Switch')}')));
    await t.tap(find.byKey(ValueKey('check-${dev('Hue wall switch module 10')}')));
    await t.tap(find.byKey(ValueKey('check-${dev('Hue wall switch module 12')}')));
    await t.pump();
    await t.tap(find.text('Paste onto 2'));
    await shot(t, 'switches_paste');
  });

  testWidgets('switches editor', (t) async {
    final s = await pumpApp(t, section: Section.switches);
    final id = s.home.switches().firstWhere((x) => x.name == 'Hallway Entrance Switch').deviceId;
    await t.tap(find.byKey(ValueKey('cell-$id-0')));
    await shot(t, 'switches_editor');
  });

  testWidgets('lights selection', (t) async {
    final s = await pumpApp(t);
    await t.tap(find.widgetWithText(InkWell, 'Living room').first);
    await t.pump();
    for (final n in ['Hue Essential spot 7', 'Hue Essential spot 8', 'Hue Essential spot 9']) {
      await t.tap(find.byKey(ValueKey('check-${s.home.lights().firstWhere((l) => l.name == n).deviceId}')));
    }
    final id = s.home.lights().firstWhere((l) => l.name == 'Hue Essential spot 1').deviceId;
    await t.tap(find.byKey(ValueKey('name-$id')));
    await t.pump();
    await t.enterText(find.byKey(ValueKey('edit-$id')), 'Sofa spot left');
    await t.testTextInput.receiveAction(TextInputAction.done);
    await shot(t, 'lights_selection');
  });

  testWidgets('devices details', (t) async {
    await pumpApp(t, section: Section.devices);
    await t.tap(find.text('Hue white lamp 1'));
    await shot(t, 'devices_details');
  });

  testWidgets('scene editor', (t) async {
    final s = await pumpApp(t, section: Section.scenes);
    await t.tap(find.widgetWithText(InkWell, 'Hallway').first);
    await t.pump();
    await shot(t, 'scenes_list');
    await t.tap(find.text('+ New scene'));
    await t.pumpAndSettle();
    await t.enterText(find.byKey(const ValueKey('scene-name')), 'Evening glow');
    await t.tap(find.text('Spread over all'));
    await t.pump();
    for (final n in ['Hue ambiance lamp 1', 'Hue ambiance lamp 2']) {
      await t.tap(find.byKey(ValueKey('scene-check-${s.home.lights().firstWhere((l) => l.name == n).lightId}')));
    }
    await shot(t, 'scene_editor_white');
  });

  testWidgets('scene editor colour', (t) async {
    final s = await pumpApp(t, section: Section.scenes);
    await t.tap(find.widgetWithText(InkWell, 'Hallway').first);
    await t.pump();
    await t.tap(find.text('+ New scene'));
    await t.pumpAndSettle();
    await t.tap(find.byKey(ValueKey('scene-check-${s.home.lights().firstWhere((l) => l.name == 'Hue color lamp 1').lightId}')));
    await t.pump();
    final c = t.getCenter(find.byKey(const ValueKey('colour-wheel')));
    final g = await t.startGesture(c + const Offset(40, 50));
    await t.pump();
    await g.up();
    await shot(t, 'scene_editor_colour');
  });
}
