import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hue_setup/core/changes/change_set.dart';

import '../support/app.dart';

void main() {
  testWidgets('undo panel lists entries and undoes one', (t) async {
    final s = await pumpApp(t);
    final d = s.home.devices().firstWhere((x) => x.name == 'K1');
    await t.runAsync(() async {
      await s.bridge.enableWrites();
      s.addChange(RenameDevice(d.id, 'Kitchen spot 1', oldName: 'K1'));
      await s.applyChanges();
    });
    await t.pump();
    expect(s.home.nameOf(d.id), 'Kitchen spot 1');

    await t.tap(find.text('Undo history'));
    await settleIo(t);
    expect(
      find.textContaining('Rename “K1” → “Kitchen spot 1”'),
      findsOneWidget,
    );
    await t.tap(find.widgetWithText(TextButton, 'Undo'));
    await settleIo(t);
    expect(find.textContaining('Put back device “K1”'), findsOneWidget);
    expect(
      s.home.nameOf(d.id),
      'Kitchen spot 1',
    ); // nothing written before confirming
    await t.tap(find.widgetWithText(FilledButton, 'Undo'));
    await settleIo(t);
    expect(s.home.nameOf(d.id), 'K1');
  });

  testWidgets('empty undo history says so', (t) async {
    await pumpApp(t);
    await t.tap(find.text('Undo history'));
    await settleIo(t);
    expect(find.textContaining('Nothing to undo'), findsOneWidget);
  });
}
