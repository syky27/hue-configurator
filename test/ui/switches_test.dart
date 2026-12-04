import 'dart:convert';

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hue_setup/core/changes/change_set.dart';
import 'package:hue_setup/ui/app_state.dart';

import '../support/app.dart';
import '../support/fixture.dart';
import '../support/switch_models.dart';

void main() {
  String dev(AppState s, String n) =>
      s.home.switches().firstWhere((x) => x.name == n).deviceId;

  testWidgets('shows 2 dials and 12 wall modules', (t) async {
    await pumpApp(t, section: Section.switches);
    expect(find.text('Tap dial switch · 2'), findsOneWidget);
    expect(find.text('Wall switch module · 12'), findsOneWidget);
    expect(find.text('Time scenes · Living Kitchen'), findsWidgets);
  });

  testWidgets('mismatch banner shows 4 and Fix names adds 4 renames', (
    t,
  ) async {
    final s = await pumpApp(t, section: Section.switches);
    expect(
      find.textContaining('4 programs have a different name'),
      findsOneWidget,
    );
    await t.tap(find.text('Fix names'));
    await t.pump();
    expect(s.changes.pending.length, 4);
    expect(s.changes.pending.first.summary, contains('Rename program'));
  });

  Future<AppState> openPaste(WidgetTester t, List<String> targets) async {
    final s = await pumpApp(t, section: Section.switches);
    await t.tap(
      find.byKey(ValueKey('copy-${dev(s, 'Hallway Entrance Switch')}')),
    );
    await t.pump();
    for (final n in targets) {
      await t.ensureVisible(find.byKey(ValueKey('check-${dev(s, n)}')));
      await t.tap(find.byKey(ValueKey('check-${dev(s, n)}')));
      await t.pump();
    }
    // back to the top, where the bar with Paste is
    await t.drag(
      find.byKey(ValueKey('check-${dev(s, targets.last)}')),
      const Offset(0, 2000),
    );
    await t.pump();
    await t.tap(find.text('Paste onto ${targets.length}'));
    await t.pumpAndSettle();
    return s;
  }

  testWidgets('paste panel lists 5 matched scenes for Kids bedroom', (t) async {
    await openPaste(t, [
      'Hue wall switch module 10',
      'Hue wall switch module 12',
    ]);
    expect(find.text('Paste onto 2 switches'), findsOneWidget);
    expect(
      find.textContaining('5 of 5 scenes found in Kids bedroom'),
      findsNWidgets(2),
    );
  });

  testWidgets('dual rocker is skipped in paste', (t) async {
    await openPaste(t, [
      'Hue wall switch module 10',
      'Hue wall switch module 11',
    ]);
    expect(
      find.textContaining('Skipped Hue wall switch module 11'),
      findsOneWidget,
    );
    expect(find.text('Apply to 1 switch'), findsOneWidget);
  });

  testWidgets('apply paste adds 2 WriteProgram changes', (t) async {
    final s = await openPaste(t, [
      'Hue wall switch module 10',
      'Hue wall switch module 12',
    ]);
    await t.tap(find.text('Apply to 2 switches'));
    await t.pumpAndSettle();
    expect(s.changes.pending.whereType<WriteProgram>().length, 2);
  });

  testWidgets('editing a cell adds a WriteProgram', (t) async {
    final s = await pumpApp(t, section: Section.switches);
    final id = dev(s, 'Hallway Kids Switch');
    await t.tap(find.byKey(ValueKey('cell-$id-0')));
    await t.pumpAndSettle();
    expect(find.text('Rocker 1 · Hallway Kids Switch'), findsOneWidget);
    await t.tap(find.widgetWithText(ChoiceChip, 'All off'));
    await t.pump();
    await t.tap(find.text('Save'));
    await t.pumpAndSettle();
    final w = s.changes.pending.single as WriteProgram;
    expect(jsonEncode(w.configuration), contains('all_off'));
  });

  testWidgets('bulk edit from a column header changes every selected switch', (
    t,
  ) async {
    final s = await pumpApp(t, section: Section.switches);
    await t.tap(find.byKey(ValueKey('check-${dev(s, 'Hallway Kids Switch')}')));
    await t.tap(
      find.byKey(ValueKey('check-${dev(s, 'Hallway Living Switch')}')),
    );
    await t.pump();
    await t.tap(find.byKey(const ValueKey('head-Hue wall switch module-0')));
    await t.pumpAndSettle();
    expect(find.text('Rocker 1 · 2 switches'), findsOneWidget);
    await t.tap(find.widgetWithText(ChoiceChip, 'All off'));
    await t.pump();
    await t.tap(find.text('Save'));
    await t.pumpAndSettle();
    expect(s.changes.pending.whereType<WriteProgram>().length, 2);
  });

  testWidgets('unknown action cell is not editable', (t) async {
    final rs = loadFixture();
    final d = findNamed(rs, 'device', 'Hallway Laundry Switch');
    final p = rs.firstWhere(
      (r) =>
          r['type'] == 'behavior_instance' &&
          r['configuration']['device']?['rid'] == d['id'],
    );
    (p['configuration']['buttons'] as Map).values.first['on_short_release'] = {
      'future_thing': {},
    };
    await pumpApp(t, section: Section.switches, resources: rs);
    expect(find.text('Set in the Hue app'), findsOneWidget);
    await t.tap(find.byKey(ValueKey('cell-${d['id']}-0')));
    await t.pumpAndSettle();
    expect(find.text('Rocker 1 · Hallway Laundry Switch'), findsNothing);
  });

  testWidgets('an unreadable Hold action cannot be overwritten by Save', (
    t,
  ) async {
    final rs = loadFixture();
    final d = findNamed(rs, 'device', 'Hallway Laundry Switch');
    final p = rs.firstWhere(
      (r) =>
          r['type'] == 'behavior_instance' &&
          r['configuration']['device']?['rid'] == d['id'],
    );
    (p['configuration']['buttons'] as Map).values.first['on_long_press'] = {
      'future_thing': {},
    };
    final s = await pumpApp(t, section: Section.switches, resources: rs);
    await t.tap(find.byKey(ValueKey('cell-${d['id']}-0')));
    await t.pumpAndSettle();
    expect(
      find.text('Rocker 1 · Hallway Laundry Switch'),
      findsNothing,
    ); // whole cell is read-only
    expect(s.changes.pending, isEmpty);
  });

  testWidgets('right-clicking a cell copies just that button', (t) async {
    final s = await pumpApp(t, section: Section.switches);
    final src = dev(s, 'Dial Living Room'), dst = dev(s, 'Dial Switch Kitchen');
    await t.tap(
      find.byKey(ValueKey('cell-$src-0')),
      buttons: kSecondaryMouseButton,
    );
    await t.pump();
    expect(
      find.textContaining('copied: Button 1 · Dial Living Room'),
      findsOneWidget,
    );
    await t.tap(find.byKey(ValueKey('check-$dst')));
    await t.pump();
    await t.tap(find.text('Paste onto 1'));
    await t.pumpAndSettle();
    expect(find.text('Paste “Button 1” onto 1 switch'), findsOneWidget);
    await t.tap(find.text('Apply to 1 switch'));
    await t.pumpAndSettle();
    final w = s.changes.pending.whereType<WriteProgram>().single;
    final row = s.home.switches().firstWhere((x) => x.deviceId == dst);
    final own = s.home.byId(row.programId!)!['configuration']['buttons'] as Map;
    final pasted = w.configuration['buttons'] as Map;
    for (final c in [2, 3, 4]) {
      final id = row.buttonIds[c]!;
      expect(jsonEncode(pasted[id]), jsonEncode(own[id]), reason: 'button $c');
    }
  });

  testWidgets('a rocker module offers no Hold', (t) async {
    final s = await pumpApp(t, section: Section.switches);
    final id = dev(s, 'Hue wall switch module 10');
    await t.tap(find.byKey(ValueKey('cell-$id-0')));
    await t.pumpAndSettle();
    expect(find.text('Rocker 1 · Hue wall switch module 10'), findsOneWidget);
    expect(find.widgetWithText(SegmentedButton<String>, 'Hold'), findsNothing);
    expect(find.widgetWithText(ChoiceChip, 'Brighter'), findsNothing);
  });

  testWidgets('a module can be switched to push button', (t) async {
    final s = await pumpApp(t, section: Section.switches);
    final id = dev(s, 'Hue wall switch module 10');
    await t.ensureVisible(find.byKey(ValueKey('mode-$id')));
    await t.tap(find.byKey(ValueKey('mode-$id')));
    await t.pumpAndSettle();
    await t.tap(find.text('Single push button').last);
    await t.pumpAndSettle();
    final c = s.changes.pending.single as UpdateResource;
    expect(c.type, 'switch_input_configuration');
    expect(c.body['switch_mode']['mode'], 'switch_single_pushbutton');
    expect(
      s.preview.switches().firstWhere((x) => x.deviceId == id).mode,
      'switch_single_pushbutton',
    );
  });

  testWidgets('a push button module dims while held', (t) async {
    final s = await pumpApp(
      t,
      section: Section.switches,
      resources: withSwitchMode(
        loadFixture(),
        'Hue wall switch module 10',
        'switch_single_pushbutton',
      ),
    );
    final id = dev(s, 'Hue wall switch module 10');
    await t.tap(find.byKey(ValueKey('cell-$id-0')));
    await t.pumpAndSettle();
    await t.tap(find.widgetWithText(SegmentedButton<String>, 'Hold'));
    await t.tap(find.text('Hold').last);
    await t.pumpAndSettle();
    await t.tap(find.widgetWithText(ChoiceChip, 'Brighter'));
    await t.pump();
    await t.tap(find.text('Save'));
    await t.pumpAndSettle();
    final w = s.changes.pending.whereType<WriteProgram>().single;
    final row = s.home.switches().firstWhere((x) => x.deviceId == id);
    final entry = (w.configuration['buttons'] as Map)[row.buttonIds[1]] as Map;
    expect(entry['on_repeat'], {'action': 'dim_up'});
    expect(entry['on_long_press'], isNull);
    expect(entry['on_short_release'], isNotNull);
  });
}
