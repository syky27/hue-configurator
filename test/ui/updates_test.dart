import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hue_setup/ui/app_state.dart';

import '../support/app.dart';
import '../support/fixture.dart';

/// The fixture with updates waiting: two ready, one installing.
List<Map<String, dynamic>> withUpdates() {
  final rs = loadFixture();
  void set(String device, String state) {
    final id = findNamed(rs, 'device', device)['id'];
    rs.firstWhere(
      (r) => r['type'] == 'device_software_update' && r['owner']['rid'] == id,
    )['state'] = state;
  }

  set('Hue color lamp 1', 'ready_to_install');
  set('Hue wall switch module 10', 'ready_to_install');
  set('Hue ambiance lamp 1', 'installing');
  return rs;
}

void main() {
  Future<AppState> updatesApp(WidgetTester t) async {
    final s = await pumpApp(
      t,
      section: Section.devices,
      resources: withUpdates(),
    );
    await t.tap(find.text('Updates · 3'));
    await t.pumpAndSettle();
    return s;
  }

  FilledButton installButton(WidgetTester t) => t.widget<FilledButton>(
    find.widgetWithText(FilledButton, 'Install all 2 ready updates now'),
  );

  testWidgets('firmware column shows version → state', (t) async {
    await updatesApp(t);
    expect(find.textContaining('→ Ready'), findsNWidgets(2));
    expect(find.textContaining('→ Installing'), findsOneWidget);
  });

  testWidgets('install panel is read-only until Allow changes', (t) async {
    await updatesApp(t);
    expect(find.text('INSTALL UPDATES'), findsOneWidget);
    expect(find.textContaining('goes dark for about a minute'), findsOneWidget);
    expect(find.textContaining('Updates can’t be undone'), findsOneWidget);
    expect(installButton(t).onPressed, isNull);
    expect(find.text('Bridge 6.6.2071632000'), findsOneWidget);
  });

  testWidgets('install asks first, then writes once, outside pending', (
    t,
  ) async {
    final s = await updatesApp(t);
    await t.runAsync(() => s.bridge.enableWrites());
    await t.pump();
    await t.tap(find.text('Install all 2 ready updates now'));
    await t.pumpAndSettle();
    expect(find.textContaining('can’t be undone'), findsWidgets);
    await t.tap(find.text('Cancel'));
    await t.pumpAndSettle();
    expect(lastFake.writes, isEmpty);

    await t.tap(find.text('Install all 2 ready updates now'));
    await t.pumpAndSettle();
    await t.tap(find.widgetWithText(FilledButton, 'Install now'));
    await settleIo(t);
    expect(lastFake.writes.single.type, 'config');
    expect(lastFake.writes.single.body, {'install': true});
    expect(s.changes.pending, isEmpty);
  });

  testWidgets('night install is the bridge setting at 3:00', (t) async {
    final s = await updatesApp(t);
    await t.runAsync(() => s.bridge.enableWrites());
    await t.pump();
    await t.tap(find.byKey(const ValueKey('auto-install')));
    await t.pumpAndSettle();
    await t.tap(find.widgetWithText(FilledButton, 'Turn on'));
    await settleIo(t);
    expect(lastFake.writes.single.body, {
      'autoinstall': {'on': true, 'updatetime': 'T03:00:00'},
    });
    expect(
      t
          .widget<SwitchListTile>(find.byKey(const ValueKey('auto-install')))
          .value,
      isTrue,
    );
  });
}
