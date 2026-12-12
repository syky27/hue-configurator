import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hue_setup/core/changes/change_set.dart';

import '../support/app.dart';
import '../support/fixture.dart';

void main() {
  Future<void> openRoom(WidgetTester t, String name) async {
    await t.tap(find.widgetWithText(InkWell, name).first);
    await t.pump();
  }

  String idOf(s, String name) =>
      s.home.lights().firstWhere((l) => l.name == name).deviceId;

  testWidgets('power-on bulk selection can exclude a light and a room', (
    t,
  ) async {
    final s = await pumpApp(t);
    await openRoom(t, 'Living room');
    await t.tap(find.text('Power-on behaviour…'));
    await t.pumpAndSettle();
    expect(find.textContaining('switching mains power'), findsOneWidget);
    final dialog = find.byType(AlertDialog);
    final excluded = find.descendant(
      of: dialog,
      matching: find.widgetWithText(CheckboxListTile, 'Hue Essential spot 1'),
    );
    await t.ensureVisible(excluded);
    await t.tap(excluded);
    await t.tap(find.byType(DropdownButton<String>));
    await t.pumpAndSettle();
    await t.tap(find.text('Power loss recovery').last);
    await t.pumpAndSettle();
    final queue = find.widgetWithText(FilledButton, 'Queue 9 changes');
    await t.tap(queue);
    await t.pumpAndSettle();
    final changes = s.changes.pending.cast<SetPowerOn>();
    expect(changes, isNotEmpty);
    final living = s.home.rooms().firstWhere(
      (room) => room.name == 'Living room',
    );
    final allowed = s.home
        .lights()
        .where(
          (light) =>
              light.roomId == living.id && light.name != 'Hue Essential spot 1',
        )
        .map((light) => light.lightId);
    expect(changes.map((change) => change.id), everyElement(isIn(allowed)));
    expect(lastFake.writes, isEmpty);
  });

  testWidgets('select all toggles across rooms and skips unavailable lights', (
    t,
  ) async {
    final resources = loadFixture();
    final unavailable = resources.firstWhere((r) => r['type'] == 'light');
    unavailable.remove('powerup');
    final s = await pumpApp(t, resources: resources);
    await t.tap(find.text('Power-on behaviour…'));
    await t.pumpAndSettle();
    final all = find.widgetWithText(CheckboxListTile, 'Select all lights');
    bool? selection() => t.widget<CheckboxListTile>(all).value;
    Future<void> toggle(Finder tile) async {
      await t.tap(tile);
      await t.pumpAndSettle();
    }

    expect(selection(), false);
    await toggle(all);
    expect(selection(), true);
    await toggle(all);
    expect(selection(), false);
    final room = find.widgetWithText(CheckboxListTile, 'Living room');
    await t.scrollUntilVisible(
      room,
      250,
      scrollable: find.descendant(
        of: find.byType(AlertDialog),
        matching: find.byType(Scrollable),
      ),
    );
    await toggle(room);
    expect(selection(), isNull);
    await toggle(all);
    expect(selection(), true);
    await toggle(find.byType(DropdownButton<String>));
    await toggle(find.text('Power loss recovery').last);
    final expected = s.home
        .lights()
        .where((light) {
          final power = s.home.byId(light.lightId)?['powerup'];
          return power is Map &&
              power['configured'] == true &&
              power['preset'] == 'safety';
        })
        .map((light) => light.lightId)
        .toSet();
    expect(expected.length, greaterThan(10));
    await toggle(find.text('Queue ${expected.length} changes'));
    expect(
      s.changes.pending.cast<SetPowerOn>().map((change) => change.id),
      unorderedEquals(expected),
    );
    expect(lastFake.writes, isEmpty);
  });

  testWidgets('bulk power-on shows an empty state without eligible lights', (
    t,
  ) async {
    final resources = loadFixture();
    for (final resource in resources) {
      resource.remove('powerup');
    }
    await pumpApp(t, resources: resources);
    await t.tap(find.text('Power-on behaviour…'));
    await t.pumpAndSettle();
    expect(
      find.text('No lights available for power-on editing.'),
      findsOneWidget,
    );
    final all = find.widgetWithText(CheckboxListTile, 'Select all lights');
    expect(t.widget<CheckboxListTile>(all).onChanged, isNull);
    expect(
      t
          .widget<FilledButton>(
            find.widgetWithText(FilledButton, 'Queue 0 changes'),
          )
          .onPressed,
      isNull,
    );
  });

  testWidgets('single light shows its reported mode and queues a change', (
    t,
  ) async {
    final s = await pumpApp(t);
    await openRoom(t, 'Living room');
    final button = find.byTooltip('Power-on: Safety').first;
    await t.tap(button);
    await t.pumpAndSettle();
    expect(find.text('Safety'), findsOneWidget);
    await t.tap(find.byType(DropdownButton<String>));
    await t.pumpAndSettle();
    await t.tap(find.text('Power loss recovery').last);
    await t.pumpAndSettle();
    await t.tap(find.text('Queue 1 change'));
    await t.pumpAndSettle();
    expect(s.changes.pending.single, isA<SetPowerOn>());
    expect(lastFake.writes, isEmpty);
  });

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
