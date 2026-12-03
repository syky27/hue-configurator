import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hue_setup/core/changes/change_set.dart';
import 'package:hue_setup/ui/app_state.dart';

import '../support/app.dart';

void main() {
  List<String> rowNames(WidgetTester t) => t
      .widgetList<Text>(
        find.descendant(
          of: find.byKey(const ValueKey('device-rows')),
          matching: find.byKey(const ValueKey('device-name')),
        ),
      )
      .map((x) => x.data!)
      .toList();

  testWidgets('unreachable lamp is first', (t) async {
    await pumpApp(t, section: Section.devices);
    expect(rowNames(t).first, 'Hue white lamp 1');
    expect(find.text('Can’t reach'), findsOneWidget);
  });

  testWidgets('filter chips show counts and filter', (t) async {
    await pumpApp(t, section: Section.devices);
    expect(find.text('Battery · 14'), findsOneWidget);
    expect(find.text('Factory names · 19'), findsOneWidget);
    await t.tap(find.text('Connection issues · 1'));
    await t.pump();
    expect(rowNames(t), ['Hue white lamp 1']);
  });

  testWidgets('remove asks for confirmation with cannot-be-undone text', (
    t,
  ) async {
    await pumpApp(t, section: Section.devices);
    await t.tap(find.text('Hue white lamp 1'));
    await t.pump();
    await t.tap(find.text('Remove from bridge…'));
    await t.pumpAndSettle();
    expect(find.textContaining('Can’t be undone'), findsWidgets);
    await t.tap(find.text('Cancel'));
    await t.pumpAndSettle();
  });

  testWidgets('rename from the details panel adds a change', (t) async {
    final s = await pumpApp(t, section: Section.devices);
    await t.tap(find.text('Hue wall switch module 10'));
    await t.pump();
    await t.tap(find.text('Rename'));
    await t.pumpAndSettle();
    await t.enterText(find.byKey(const ValueKey('rename-field')), 'Kids door');
    await t.tap(find.widgetWithText(FilledButton, 'Rename'));
    await t.pumpAndSettle();
    final c = s.changes.pending.single as RenameDevice;
    expect(c.newName, 'Kids door');
    expect(c.programId, isNotNull); // switch program renamed with it
  });

  testWidgets('show in lights jumps to the light', (t) async {
    final s = await pumpApp(t, section: Section.devices);
    await t.tap(find.text('Hue white lamp 1'));
    await t.pump();
    await t.tap(find.text('Show in Lights'));
    await t.pump();
    expect(s.section, Section.lights);
  });
}
