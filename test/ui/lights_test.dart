import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hue_setup/core/changes/change_set.dart';

import '../support/app.dart';

void main() {
  Future<void> openRoom(WidgetTester t, String name) async {
    await t.tap(find.widgetWithText(InkWell, name).first);
    await t.pump();
  }

  String idOf(s, String name) =>
      s.home.lights().firstWhere((l) => l.name == name).deviceId;

  testWidgets('living room lists 10 lights', (t) async {
    await pumpApp(t);
    await openRoom(t, 'Living room');
    expect(
      find.byKey(const ValueKey('light-rows')).evaluate().isNotEmpty,
      isTrue,
    );
    expect(find.textContaining('Hue Essential spot'), findsNWidgets(9));
    expect(find.text('Hue white lamp 1'), findsOneWidget);
  });

  testWidgets('inline rename adds pending change', (t) async {
    final s = await pumpApp(t);
    await openRoom(t, 'Living room');
    final id = idOf(s, 'Hue Essential spot 1');
    await t.tap(find.byKey(ValueKey('name-$id')));
    await t.pump();
    await t.enterText(find.byKey(ValueKey('edit-$id')), 'Sofa spot left');
    await t.testTextInput.receiveAction(TextInputAction.done);
    await t.pump();
    expect(s.changes.pending.single, isA<RenameDevice>());
    expect(s.changes.pending.single.summary, contains('Sofa spot left'));
    expect(find.text('Sofa spot left'), findsOneWidget);
    expect(find.textContaining('1 change not applied'), findsOneWidget);
  });

  testWidgets('move selected lights adds MoveToRoom', (t) async {
    final s = await pumpApp(t);
    await openRoom(t, 'Living room');
    await t.tap(
      find.byKey(ValueKey('check-${idOf(s, 'Hue Essential spot 7')}')),
    );
    await t.tap(
      find.byKey(ValueKey('check-${idOf(s, 'Hue Essential spot 8')}')),
    );
    await t.pump();
    expect(find.text('2 selected'), findsOneWidget);
    await t.tap(find.text('Move to room'));
    await t.pumpAndSettle();
    await t.tap(find.text('Kitchen').last);
    await t.pumpAndSettle();
    final c = s.changes.pending.single as MoveToRoom;
    expect(c.deviceIds.length, 2);
    expect(s.home.nameOf(c.roomId), 'Kitchen');
  });

  testWidgets('rename in sequence names Kitchen spot 1..3', (t) async {
    final s = await pumpApp(t);
    await openRoom(t, 'Living room');
    for (final n in [
      'Hue Essential spot 1',
      'Hue Essential spot 2',
      'Hue Essential spot 3',
    ]) {
      await t.tap(find.byKey(ValueKey('check-${idOf(s, n)}')));
    }
    await t.pump();
    await t.tap(find.text('Rename in sequence…'));
    await t.pumpAndSettle();
    await t.enterText(find.byKey(const ValueKey('seq-base')), 'Kitchen spot');
    await t.tap(find.text('Rename 3'));
    await t.pumpAndSettle();
    expect(s.changes.pending.map((c) => (c as RenameDevice).newName), [
      'Kitchen spot 1',
      'Kitchen spot 2',
      'Kitchen spot 3',
    ]);
  });

  testWidgets('apply shows result summary', (t) async {
    final s = await pumpApp(t);
    await t.runAsync(() => s.bridge.enableWrites());
    await openRoom(t, 'Living room');
    final id = idOf(s, 'Hue Essential spot 1');
    await t.tap(find.byKey(ValueKey('name-$id')));
    await t.pump();
    await t.enterText(find.byKey(ValueKey('edit-$id')), 'Sofa spot left');
    await t.testTextInput.receiveAction(TextInputAction.done);
    await t.pump();
    await t.tap(find.text('Review & apply'));
    await t.pumpAndSettle();
    await t.tap(find.widgetWithText(FilledButton, 'Apply'));
    await settleIo(t);
    expect(find.text('Changes applied'), findsOneWidget);
    expect(s.home.nameOf(id), 'Sofa spot left');
  });

  testWidgets('blink is disabled while read-only', (t) async {
    final s = await pumpApp(t);
    await openRoom(t, 'Living room');
    final b = t.widget<IconButton>(
      find.byKey(ValueKey('blink-${idOf(s, 'Hue white lamp 1')}')),
    );
    expect(b.onPressed, isNull);
  });

  testWidgets('a zone can get lights added from its own view', (t) async {
    final s = await pumpApp(t);
    await openRoom(t, 'Strips');
    await t.tap(find.text('+ Add lights…'));
    await t.pumpAndSettle();
    await t.enterText(find.byKey(const ValueKey('picker-search')), 'K1');
    await t.pump();
    await t.tap(find.widgetWithText(CheckboxListTile, 'K1'));
    await t.pump();
    await t.tap(find.widgetWithText(FilledButton, 'Add 1 light'));
    await t.pumpAndSettle();
    final c = s.changes.pending.single as SetZoneMembership;
    expect(c.member, isTrue);
    expect(c.lightIds, [
      s.home.lights().firstWhere((l) => l.name == 'K1').lightId,
    ]);
  });

  testWidgets('adding a light to a room moves it and says from where', (
    t,
  ) async {
    final s = await pumpApp(t);
    await openRoom(t, 'Balcony');
    await t.tap(find.text('+ Add lights…'));
    await t.pumpAndSettle();
    await t.enterText(find.byKey(const ValueKey('picker-search')), 'K1');
    await t.pump();
    expect(find.textContaining('now in Kitchen'), findsWidgets);
    await t.tap(find.widgetWithText(CheckboxListTile, 'K1'));
    await t.pump();
    await t.tap(find.widgetWithText(FilledButton, 'Add 1 light'));
    await t.pumpAndSettle();
    expect(s.changes.pending.single, isA<MoveToRoom>());
  });
}
