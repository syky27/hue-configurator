import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hue_setup/core/bridge/fake_bridge.dart';
import 'package:hue_setup/core/changes/undo_history.dart';
import 'package:hue_setup/core/safety/write_guard.dart';
import 'package:hue_setup/ui/app_state.dart';
import 'package:hue_setup/ui/shell.dart';
import 'package:hue_setup/ui/theme.dart';

import 'fixture.dart';

/// App state on a fake bridge loaded with the fixture.
Future<(AppState, FakeBridge)> fakeApp({
  List<Map<String, dynamic>>? resources,
}) async {
  final fake = FakeBridge(resources ?? loadFixture());
  final dir = await createTempDir();
  final s = AppState(
    bridge: GuardedBridge(fake, takeSnapshot: () async {}),
    undo: UndoLog('${dir.path}/undo'),
  );
  await s.load();
  return (s, fake);
}

/// The fake bridge behind the last [pumpApp].
late FakeBridge lastFake;

Future<AppState> pumpApp(
  WidgetTester t, {
  Section section = Section.lights,
  List<Map<String, dynamic>>? resources,
}) async {
  t.view.physicalSize = const Size(1600, 1100);
  t.view.devicePixelRatio = 1;
  addTearDown(t.view.reset);
  final (s, fake) =
      await t.runAsync(() => fakeApp(resources: resources))
          as (AppState, FakeBridge);
  lastFake = fake;
  s.section = section;
  await t.pumpWidget(
    MaterialApp(
      theme: appTheme(),
      home: Shell(state: s),
    ),
  );
  await t.pump();
  return s;
}

/// Lets real file IO (undo log, snapshots) finish between frames.
Future<void> settleIo(WidgetTester t) async {
  // pump with time instead of pumpAndSettle: spinners never settle
  for (var i = 0; i < 25; i++) {
    await t.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 30)),
    );
    await t.pump(const Duration(milliseconds: 100));
  }
}
