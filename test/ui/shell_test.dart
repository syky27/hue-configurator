import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hue_setup/ui/app_state.dart';

import '../support/app.dart';

void main() {
  testWidgets('sidebar shows counts from home', (t) async {
    await pumpApp(t);
    expect(find.text('Lights & rooms'), findsWidgets);
    expect(find.text('40'), findsWidgets);
    expect(find.text('14'), findsWidgets);
    expect(find.text('1 issue'), findsOneWidget);
  });

  testWidgets('read-only badge until writes enabled', (t) async {
    await pumpApp(t);
    expect(find.text('Read-only'), findsOneWidget);
    expect(find.text('Allow changes'), findsOneWidget);
  });

  testWidgets('enabling writes asks for confirmation', (t) async {
    final s = await pumpApp(t);
    await t.tap(find.text('Allow changes'));
    await t.pumpAndSettle();
    expect(
      find.textContaining('snapshot of your whole bridge'),
      findsOneWidget,
    );
    await t.tap(find.text('Cancel'));
    await t.pumpAndSettle();
    expect(s.bridge.writesEnabled, isFalse);
    await t.tap(find.text('Allow changes'));
    await t.pumpAndSettle();
    await t.runAsync(() async {
      await t.tap(find.widgetWithText(FilledButton, 'Allow changes'));
      await Future<void>.delayed(const Duration(milliseconds: 50));
    });
    await t.pumpAndSettle();
    expect(s.bridge.writesEnabled, isTrue);
    expect(find.textContaining('Changes allowed'), findsOneWidget);
  });

  testWidgets('sidebar switches section', (t) async {
    final s = await pumpApp(t);
    await t.tap(find.text('Devices').first);
    await t.pump();
    expect(s.section, Section.devices);
  });

  testWidgets('shows the app name and that it is not a Signify product', (t) async {
    await pumpApp(t);
    expect(find.text('Hue Configurator'), findsOneWidget);
    expect(find.textContaining('Not a Signify product'), findsOneWidget);
  });
}
