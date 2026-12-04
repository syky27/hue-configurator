import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hue_setup/ui/app_state.dart';
import 'package:hue_setup/ui/switches/try_panel.dart';

import '../support/app.dart';
import '../support/fixture.dart';
import '../support/switch_models.dart';

void main() {
  String dev(AppState s, String n) =>
      s.home.switches().firstWhere((x) => x.name == n).deviceId;

  Future<AppState> openTry(
    WidgetTester t,
    String name, {
    List<Map<String, dynamic>>? resources,
    bool writes = true,
  }) async {
    final s = await pumpApp(t, section: Section.switches, resources: resources);
    if (writes) await t.runAsync(() => s.bridge.enableWrites());
    final b = find.byKey(ValueKey('try-${dev(s, name)}'));
    await t.ensureVisible(b);
    await t.tap(b);
    await t.pumpAndSettle();
    return s;
  }

  Future<void> confirmFirstTry(WidgetTester t) async {
    if (find.text('Try on the real lights?').evaluate().isNotEmpty) {
      await t.tap(find.widgetWithText(FilledButton, 'Try'));
      await t.pumpAndSettle();
    }
  }

  testWidgets('a dial offers every button and the dial', (t) async {
    await openTry(t, 'Dial Living Room');
    expect(find.text('Try Dial Living Room'), findsOneWidget);
    for (final c in [1, 2, 3, 4]) {
      expect(
        find.descendant(
          of: find.byType(TryPanel),
          matching: find.text('BUTTON $c'),
        ),
        findsOneWidget,
      );
    }
    expect(find.text('Press'), findsNWidgets(4));
    expect(find.text('Hold'), findsNWidgets(4));
    await t.scrollUntilVisible(
      find.text('Turn to minimum'),
      200,
      scrollable: find.descendant(
        of: find.byType(TryPanel),
        matching: find.byType(Scrollable),
      ),
    );
    for (final x in ['Turn left', 'Turn right', 'Turn to minimum']) {
      expect(find.text(x), findsOneWidget);
    }
    expect(find.textContaining('Recalls '), findsWidgets);
  });

  testWidgets('a rocker can be flipped and has no hold', (t) async {
    await openTry(t, 'Hue wall switch module 10');
    expect(find.text('Flip'), findsOneWidget);
    expect(find.text('Hold'), findsNothing);
  });

  testWidgets('while read-only nothing is sent', (t) async {
    await openTry(t, 'Dial Living Room', writes: false);
    expect(find.textContaining('Allow changes'), findsWidgets);
    await t.tap(find.text('Press').first);
    await t.pumpAndSettle();
    expect(lastFake.writes, isEmpty);
  });

  testWidgets('press asks once, then recalls on the bridge', (t) async {
    await openTry(t, 'Dial Living Room');
    await t.tap(find.text('Press').first);
    await t.pumpAndSettle();
    expect(find.text('Try on the real lights?'), findsOneWidget);
    await confirmFirstTry(t);
    await t.runAsync(() => Future<void>.delayed(Duration.zero));
    await t.pump();
    final w = lastFake.writes.single;
    expect((w.method, w.type), ('PUT', 'scene'));
    expect(w.body, {
      'recall': {'action': 'active'},
    });
    await t.tap(find.text('Press').first);
    await t.pumpAndSettle();
    expect(find.text('Try on the real lights?'), findsNothing);
  });

  testWidgets('holding a dimming button keeps dimming until let go', (t) async {
    const name = 'Hue wall switch module 10';
    final rs = withSwitchMode(loadFixture(), name, 'switch_single_pushbutton');
    final d = findNamed(rs, 'device', name)['id'];
    final p = rs.firstWhere(
      (x) =>
          x['type'] == 'behavior_instance' &&
          x['configuration']['device']?['rid'] == d,
    );
    (p['configuration']['buttons'] as Map).values.first['on_repeat'] = {
      'action': 'dim_up',
    };
    await openTry(t, name, resources: rs);
    // confirm once with a press first
    await t.tap(find.text('Press'));
    await t.pumpAndSettle();
    await confirmFirstTry(t);
    lastFake.writes.clear();
    final g = await t.startGesture(t.getCenter(find.text('Hold')));
    await t.pump(const Duration(milliseconds: 500));
    expect(lastFake.writes, isEmpty, reason: 'not a hold yet');
    await t.pump(const Duration(milliseconds: 400)); // 0.9 s: hold starts
    await t.pump(const Duration(milliseconds: 800)); // repeat
    await t.pump(const Duration(milliseconds: 800)); // repeat
    await g.up();
    await t.pump(const Duration(milliseconds: 2000));
    final dims = lastFake.writes
        .where((w) => w.body?['dimming_delta']?['action'] == 'up')
        .length;
    expect(dims, 3);
  });
}
