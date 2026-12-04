import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hue_setup/core/changes/change_set.dart';

import '../support/app.dart';

void main() {
  Future<void> openRoom(WidgetTester t, String name) async {
    await t.tap(find.widgetWithText(InkWell, name).first);
    await t.pump();
  }

  String switchId(s, String name) =>
      s.home.switches().firstWhere((x) => x.name == name).deviceId;

  testWidgets('a room lists its switches and sensors', (t) async {
    await pumpApp(t);
    await openRoom(t, 'Balcony');
    expect(find.text('SWITCHES & SENSORS · 1'), findsOneWidget);
    expect(find.text('Hue wall switch module 11'), findsOneWidget);
    expect(find.text('Wall switch module · controls Balcony'), findsOneWidget);
  });

  testWidgets('moving a switch also points its buttons at the new room', (
    t,
  ) async {
    final s = await pumpApp(t);
    await openRoom(t, 'Balcony');
    final id = switchId(s, 'Hue wall switch module 11');
    await t.tap(find.byKey(ValueKey('move-$id')));
    await t.pumpAndSettle();
    await t.tap(find.text('Kids bedroom').last);
    await t.pumpAndSettle();
    final move = s.changes.pending.first as MoveToRoom;
    expect(move.deviceIds, [id]);
    expect(s.home.nameOf(move.roomId), 'Kids bedroom');
    final prog = s.changes.pending.last as WriteProgram;
    expect(prog.summary, contains('Kids bedroom'));
    expect(s.changes.pending.length, 2);
  });

  testWidgets('unticked: the switch moves but its buttons stay', (t) async {
    final s = await pumpApp(t);
    await openRoom(t, 'Balcony');
    await t.tap(find.byKey(const ValueKey('retarget-switch')));
    await t.pump();
    expect(
      find.textContaining('Its buttons still control Balcony'),
      findsOneWidget,
    );
    await t.tap(
      find.byKey(ValueKey('move-${switchId(s, 'Hue wall switch module 11')}')),
    );
    await t.pumpAndSettle();
    await t.tap(find.text('Kitchen').last);
    await t.pumpAndSettle();
    expect(s.changes.pending.single, isA<MoveToRoom>());
  });

  testWidgets('delete a room lists what goes with it', (t) async {
    final s = await pumpApp(t);
    await openRoom(t, 'Balcony');
    await t.tap(find.text('Delete room…'));
    await t.pumpAndSettle();
    expect(find.text('Delete room “Balcony”?'), findsOneWidget);
    expect(find.textContaining('scenes with it'), findsOneWidget);
    expect(find.textContaining('need a room'), findsOneWidget);
    expect(find.textContaining('would do nothing'), findsOneWidget);
    expect(find.textContaining('A backup is taken first'), findsOneWidget);
    final button = find.widgetWithText(
      FilledButton,
      'Delete room and 5 scenes',
    );
    expect(t.widget<FilledButton>(button).onPressed, isNull);
    await t.enterText(find.byKey(const ValueKey('delete-confirm')), 'Balcony');
    await t.pump();
    await t.tap(button);
    await t.pumpAndSettle();
    expect(s.changes.pending.map((c) => c.runtimeType), [
      MoveToRoom,
      WriteProgram,
      DeleteGroup,
    ]);
  });

  testWidgets('a zone is deleted without moving lights', (t) async {
    final s = await pumpApp(t);
    await openRoom(t, 'Strips');
    await t.tap(find.text('Delete zone…'));
    await t.pumpAndSettle();
    expect(find.textContaining('need a room'), findsNothing);
    await t.enterText(find.byKey(const ValueKey('delete-confirm')), 'Strips');
    await t.pump();
    await t.tap(find.text('Delete zone and 5 scenes'));
    await t.pumpAndSettle();
    expect(s.changes.pending.single, isA<DeleteGroup>());
  });

  testWidgets('a room with a motion area cannot be deleted', (t) async {
    final s = await pumpApp(t);
    await openRoom(t, 'Hallway');
    await t.tap(find.text('Delete room…'));
    await t.pumpAndSettle();
    expect(find.textContaining('Hallway MotionAware area'), findsOneWidget);
    await t.enterText(find.byKey(const ValueKey('delete-confirm')), 'Hallway');
    await t.pump();
    final button = find.widgetWithText(
      FilledButton,
      'Delete room and 11 scenes',
    );
    expect(t.widget<FilledButton>(button).onPressed, isNull);
    expect(s.changes.pending, isEmpty);
  });

  String roomId(s, String name) =>
      s.home.rooms().firstWhere((r) => r.name == name).id as String;

  testWidgets('the ••• menu renames a room from the list', (t) async {
    final s = await pumpApp(t);
    await t.tap(find.byKey(ValueKey('group-menu-${roomId(s, 'Balcony')}')));
    await t.pumpAndSettle();
    await t.tap(find.text('Rename…'));
    await t.pumpAndSettle();
    await t.enterText(find.byType(TextField).last, 'Terrace');
    await t.tap(find.widgetWithText(FilledButton, 'Rename'));
    await t.pumpAndSettle();
    final c = s.changes.pending.single as UpdateResource;
    expect(c.summary, 'Rename room “Balcony” → “Terrace”');
  });

  testWidgets('the ••• menu deletes a room from the list', (t) async {
    final s = await pumpApp(t);
    await t.tap(find.byKey(ValueKey('group-menu-${roomId(s, 'Balcony')}')));
    await t.pumpAndSettle();
    await t.tap(find.text('Delete room…'));
    await t.pumpAndSettle();
    expect(find.text('Delete room “Balcony”?'), findsOneWidget);
  });
}
