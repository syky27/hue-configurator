import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hue_setup/core/changes/change_set.dart';
import 'package:hue_setup/ui/app_state.dart';
import 'package:hue_setup/ui/common/widgets.dart';

import '../support/app.dart';
import '../support/switch_models.dart';

void main() {
  String dev(AppState s, String n) =>
      s.home.switches().firstWhere((x) => x.name == n).deviceId;

  /// Scrolls the side panel to `f` and taps it.
  Future<void> tapInPanel(WidgetTester t, Finder f) async {
    await t.scrollUntilVisible(
      f,
      200,
      scrollable: find
          .descendant(
            of: find.byType(SidePanel),
            matching: find.byType(Scrollable),
          )
          .first,
    );
    await t.tap(f);
    await t.pumpAndSettle();
  }

  Future<AppState> open(WidgetTester t) =>
      pumpApp(t, section: Section.switches, resources: withNewModels());

  testWidgets('model chips filter the table to one model', (t) async {
    await open(t);
    expect(find.text('All · 20'), findsOneWidget);
    expect(find.text('Dimmer · 4'), findsOneWidget);
    expect(find.text('Smart button · 2'), findsNWidgets(2)); // chip and table
    expect(find.text('Wall module · 12'), findsOneWidget);
    await t.tap(find.text('Dimmer · 4'));
    await t.pump();
    expect(find.text('Dimmer switch · 4'), findsOneWidget);
    expect(find.text('Wall switch module · 12'), findsNothing);
    expect(find.textContaining('untested on a real bridge'), findsOneWidget);
    expect(find.text('OFF / HUE'), findsOneWidget);
    await t.tap(find.text('Smart button · 2').first);
    await t.pump();
    expect(find.text('Smart button · 2'), findsNWidgets(2)); // chip and table
    expect(find.text('07:00 Energize'), findsOneWidget);
    expect(find.text('19:00 Relax · 23:00 Nightlight'), findsOneWidget);
  });

  testWidgets('a dimmer hold can be set to dim', (t) async {
    final s = await open(t);
    await t.tap(find.text('Dimmer · 4'));
    await t.pump();
    final id = dev(s, 'Kids dimmer');
    await t.tap(find.byKey(ValueKey('cell-$id-2')));
    await t.pumpAndSettle();
    expect(find.text('Dimmer · Kids dimmer'), findsOneWidget);
    await t.tap(find.text('Hold'));
    await t.pump();
    await t.tap(find.widgetWithText(ChoiceChip, 'All off'));
    await t.pump();
    await t.tap(find.text('Save'));
    await t.pumpAndSettle();
    final w = s.changes.pending.single as WriteProgram;
    final b3 =
        w.configuration['buttons'][s.home
            .switches()
            .firstWhere((x) => x.name == 'Kids dimmer')
            .buttonIds[3]];
    expect(b3['on_long_press'], {'action': 'all_off'});
    expect(b3.containsKey('on_repeat'), isFalse);
  });

  testWidgets('wall switches do not offer dimming actions', (t) async {
    final s = await open(t);
    await t.tap(find.text('Wall module · 12'));
    await t.pump();
    final cell = find.byKey(
      ValueKey('cell-${dev(s, 'Hallway Kids Switch')}-0'),
    );
    await t.ensureVisible(cell);
    await t.tap(cell);
    await t.pumpAndSettle();
    expect(find.widgetWithText(ChoiceChip, 'All off'), findsOneWidget);
    expect(find.widgetWithText(ChoiceChip, 'Brighter'), findsNothing);
  });

  Future<AppState> openPaste(WidgetTester t) async {
    final s = await open(t);
    await t.tap(find.text('Dimmer · 4'));
    await t.pump();
    await t.tap(find.byKey(ValueKey('copy-${dev(s, 'Kitchen dimmer')}')));
    await t.pump();
    for (final n in ['Kids dimmer', 'Living dimmer', 'Balcony dimmer']) {
      await t.tap(find.byKey(ValueKey('check-${dev(s, n)}')));
      await t.pump();
    }
    await t.tap(find.text('Paste onto 3'));
    await t.pumpAndSettle();
    return s;
  }

  testWidgets('missing scenes are skipped by default', (t) async {
    final s = await openPaste(t);
    expect(find.text('1 to decide'), findsNWidgets(3));
    expect(
      find.text('Kids bedroom has no scene called “Dimmed”.'),
      findsOneWidget,
    );
    expect(find.text('Skip it'), findsNWidgets(3));
    await tapInPanel(t, find.text('Apply to 3 switches'));
    await t.pumpAndSettle();
    expect(s.changes.pending.whereType<WriteProgram>().length, 3);
    expect(s.changes.pending.whereType<WriteScene>(), isEmpty);
  });

  testWidgets('create the missing scene adds it before the program', (t) async {
    final s = await openPaste(t);
    await t.tap(find.text('Create “Dimmed” in Kids bedroom, same colours'));
    await t.pump();
    await tapInPanel(t, find.text('Apply to 3 switches'));
    await t.pumpAndSettle();
    final p = s.changes.pending;
    final w = p.whereType<WriteScene>().single;
    expect(w.summary, 'New scene “Dimmed” in Kids bedroom');
    final kids = p.whereType<WriteProgram>().firstWhere(
      (c) => c.name == 'Kids dimmer',
    );
    expect(p.indexOf(w), lessThan(p.indexOf(kids)));
    expect(jsonEncode(kids.configuration), contains(w.ref));
  });

  testWidgets('the same choice for every switch creates every scene', (
    t,
  ) async {
    final s = await openPaste(t);
    await tapInPanel(t, find.text('Use the same choice for every switch'));
    await t.pump();
    await tapInPanel(
      t,
      find.text('Create “Read” in Living room, same colours'),
    );
    await t.pump();
    await tapInPanel(t, find.text('Apply to 3 switches'));
    await t.pumpAndSettle();
    expect(s.changes.pending.whereType<WriteScene>().length, 3);
  });

  testWidgets('use another scene from the room', (t) async {
    final s = await openPaste(t);
    await tapInPanel(t, find.byKey(ValueKey('use-${dev(s, 'Kids dimmer')}')));
    await t.tap(find.text('Relax').last);
    await t.pumpAndSettle();
    await tapInPanel(t, find.text('Apply to 3 switches'));
    await t.pumpAndSettle();
    final kids = s.changes.pending.whereType<WriteProgram>().firstWhere(
      (c) => c.name == 'Kids dimmer',
    );
    final relax = s.home
        .scenesIn(s.home.rooms().firstWhere((r) => r.name == 'Kids bedroom').id)
        .firstWhere((x) => x['metadata']['name'] == 'Relax')['id'];
    expect(jsonEncode(kids.configuration), contains(relax));
  });
}
