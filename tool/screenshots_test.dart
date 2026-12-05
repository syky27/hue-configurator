// README screenshots of the demo home (the test fixture, no bridge), in the
// macOS system font. On a Mac:
//   flutter test tool/screenshots_test.dart
// writes docs/screenshots/*.png.
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hue_setup/ui/app_state.dart';

import '../test/support/app.dart';

Future<void> _font(String family, String path) async {
  final bytes = File(path).readAsBytesSync();
  await (FontLoader(
    family,
  )..addFont(Future.value(ByteData.sublistView(bytes)))).load();
}

void main() {
  setUpAll(() async {
    WidgetsApp.debugAllowBannerOverride = false;
    const sf = '/System/Library/Fonts/SFNS.ttf';
    for (final f in [
      'CupertinoSystemText',
      'CupertinoSystemDisplay',
      '.AppleSystemUIFont',
    ]) {
      await _font(f, sf);
    }
    await _font(
      'MaterialIcons',
      '${Platform.environment['FLUTTER_ROOT']}/bin/cache/artifacts/material_fonts/MaterialIcons-Regular.otf',
    );
  });

  /// Opens `section` at 1440×900 points (2×), runs `then`, saves `name`.png.
  Future<void> shot(
    WidgetTester t,
    String name,
    Section section, [
    Future<void> Function(AppState s)? then,
  ]) async {
    debugDefaultTargetPlatformOverride = TargetPlatform.macOS;
    try {
      final s = await pumpApp(t, section: section);
      t.view.physicalSize = const Size(2880, 1800);
      t.view.devicePixelRatio = 2;
      await settleIo(t);
      if (then != null) {
        await then(s);
        await settleIo(t);
      }
      await t.runAsync(() async {
        final img = await captureImage(
          find.byType(MaterialApp).evaluate().single,
        );
        final png = await img.toByteData(format: ui.ImageByteFormat.png);
        File('docs/screenshots/$name.png')
          ..createSync(recursive: true)
          ..writeAsBytesSync(png!.buffer.asUint8List());
      });
    } finally {
      debugDefaultTargetPlatformOverride = null;
    }
  }

  // shortcut: no Motion/Switches-editor shots: DropdownButton's `style`
  // drops the theme font, so its text renders as test-font blocks here
  // (fine in the real app); add them if dropdowns get the theme font.
  for (final s in [Section.lights, Section.devices]) {
    testWidgets(s.name, (t) => shot(t, s.name, s));
  }

  Future<void> newScene(WidgetTester t) async {
    await t.tap(find.widgetWithText(InkWell, 'Living room').first);
    await t.pump();
    await t.tap(find.text('+ New scene'));
    await t.pumpAndSettle();
  }

  testWidgets(
    'scene gallery',
    (t) => shot(t, 'scene_gallery', Section.scenes, (_) => newScene(t)),
  );

  testWidgets(
    'scene editor',
    (t) => shot(t, 'scene_editor', Section.scenes, (_) async {
      await newScene(t);
      await t.tap(find.byKey(const ValueKey('preset-Sunrise')));
      await t.pumpAndSettle();
    }),
  );

  testWidgets(
    'try a switch',
    (t) => shot(t, 'switch_try', Section.switches, (s) async {
      await t.runAsync(() => s.bridge.enableWrites());
      final id = s.home
          .switches()
          .firstWhere((x) => x.name == 'Dial Living Room')
          .deviceId;
      await t.tap(find.byKey(ValueKey('try-$id')));
      await t.pumpAndSettle();
    }),
  );
}
