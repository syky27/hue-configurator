import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hue_setup/core/bridge/fake_bridge.dart';
import 'package:hue_setup/core/changes/undo_history.dart';
import 'package:hue_setup/core/safety/snapshot.dart';
import 'package:hue_setup/core/safety/write_guard.dart';
import 'package:hue_setup/ui/app_state.dart';
import 'package:hue_setup/ui/pairing/pairing_store.dart';
import 'package:hue_setup/ui/settings/settings_host.dart';
import 'package:hue_setup/ui/shell.dart';
import 'package:hue_setup/ui/theme.dart';

import '../support/app.dart' show settleIo;
import '../support/fixture.dart';

/// Records what Settings asked the app to do; never touches the network.
class FakeHost {
  final used = <String?>[];
  final paired = <String>[];
  String? openPath;
  String? savePath;
  List<Discovered> found = const [];
  final reachable = <String, bool>{};
  final keys = <String?>[];
}

late FakeHost calls;
late FakeBridge fake;
late String dataDir;

Future<(AppState, SettingsHost)> _pump(
  WidgetTester t, {
  List<Snapshot> backups = const [],
  void Function(FakeHost)? network,
}) async {
  t.view.physicalSize = const Size(1600, 1100);
  t.view.devicePixelRatio = 1;
  addTearDown(t.view.reset);
  calls = FakeHost();
  network?.call(calls);
  final (s, h) =
      await t.runAsync(() async {
            dataDir = (await createTempDir()).path;
            final store = PairingStore(dataDir);
            store.bridges = [
              SavedBridge(
                uid: 'home',
                ip: '192.168.1.20',
                appKey: 'old-key',
                bridgeId: 'ecb5fafffe0aa1f2',
                name: 'Home',
                model: 'Hue Bridge Pro',
              ),
              SavedBridge(
                uid: 'cottage',
                ip: '192.168.1.31',
                appKey: 'cottage-key',
                bridgeId: 'ecb5fafffe0bb3c4',
                name: 'Cottage',
                lastSeen: DateTime.now().subtract(const Duration(days: 3)),
              ),
            ];
            store.current = 'home';
            final host = SettingsHost(
              store: store,
              dir: store.dirFor(store.bridges.first),
              inUseUid: 'home',
              discover: () async => calls.found,
              pairOnce: (ip) async {
                calls.paired.add(ip);
                return calls.keys.isEmpty ? null : calls.keys.removeAt(0);
              },
              probe: (b) async => calls.reachable[b.uid] ?? true,
              use: (b) async => calls.used.add(b?.uid),
              saveFile: (_) async => calls.savePath,
              openFile: () async => calls.openPath,
            );
            for (final b in backups) {
              await b.save(
                '${host.snapshotDir}/${Snapshot.fileNameFor(b.takenAt)}',
              );
            }
            fake = FakeBridge(loadFixture());
            final s = AppState(
              bridge: GuardedBridge(fake, takeSnapshot: () async {}),
              undo: UndoLog('${host.dir}/undo'),
              host: host,
            );
            await s.load();
            return (s, host);
          })
          as (AppState, SettingsHost);
  s.section = Section.settings;
  await t.pumpWidget(
    MaterialApp(
      theme: appTheme(),
      home: Shell(state: s),
    ),
  );
  await settleIo(t);
  return (s, h);
}

Snapshot _backup(
  DateTime at,
  String reason, [
  void Function(List<Map<String, dynamic>>)? edit,
]) {
  final rs = loadFixture();
  edit?.call(rs);
  return Snapshot(at.toUtc(), rs, reason: reason);
}

void main() {
  testWidgets('lists bridges and backups', (t) async {
    await _pump(
      t,
      backups: [
        _backup(DateTime(2026, 12, 3, 21, 50), Snapshot.firstConnection),
        _backup(
          DateTime(2026, 12, 3, 22, 5),
          Snapshot.madeByYou('before dial cleanup'),
        ),
      ],
    );
    expect(find.text('Home'), findsWidgets);
    expect(find.text('In use'), findsOneWidget);
    expect(
      find.text('Hue Bridge Pro · 192.168.1.20 · ID ecb5…a1f2'),
      findsOneWidget,
    );
    expect(find.textContaining('Connected · live updates'), findsOneWidget);
    expect(find.text('Cottage'), findsOneWidget);
    expect(find.text('+ Add another bridge'), findsOneWidget);
    expect(find.text('3 Dec 22:05'), findsOneWidget);
    expect(find.text('Made by you · “before dial cleanup”'), findsOneWidget);
    expect(find.text('First connection'), findsOneWidget);
    expect(
      find.text('Rooms, zones, scenes, 14 switches, 1 motion'),
      findsNWidgets(2),
    );
    expect(
      find.text(
        'Backups hold your setup, not the current light colours or which lights are on.',
      ),
      findsOneWidget,
    );
    // the nav footer switches to the other bridge
    await t.tap(find.byTooltip('Switch bridge'));
    await t.pumpAndSettle();
    await t.tap(find.text('Cottage').last);
    await t.pumpAndSettle();
    expect(calls.used, ['cottage']);
    await t.tap(find.text('Use this bridge'));
    await t.pump();
    expect(calls.used, ['cottage', 'cottage']);
  });

  testWidgets('a bridge at a new address is found by its id', (t) async {
    final (_, h) = await _pump(
      t,
      network: (c) {
        c.reachable['cottage'] = false;
        c.found = [(ip: '192.168.1.47', id: 'ecb5fafffe0bb3c4')];
      },
    );
    expect(find.textContaining('Not at its old address.'), findsOneWidget);
    expect(find.textContaining('192.168.1.47'), findsWidgets);
    expect(
      find.textContaining('last seen at 192.168.1.31 · 3 days ago'),
      findsOneWidget,
    );
    await t.tap(find.text('Use 192.168.1.47'));
    await settleIo(t);
    expect(h.store.bridges[1].ip, '192.168.1.47');
    expect(find.textContaining('Not at its old address.'), findsNothing);
  });

  testWidgets('pair again keeps the old key until a new one arrives', (
    t,
  ) async {
    final (_, h) = await _pump(t);
    await t.tap(find.text('Pair again…').first);
    await t.pump();
    expect(find.text('PAIR AGAIN'), findsOneWidget);
    expect(find.text('0:30'), findsOneWidget);
    await t.pump(const Duration(seconds: 3));
    expect(find.text('0:27'), findsOneWidget);
    expect(h.store.bridges.first.appKey, 'old-key');
    expect(calls.paired, hasLength(2)); // every 2 seconds
    calls.keys.add('new-key');
    await t.pump(const Duration(seconds: 2));
    await settleIo(t);
    expect(h.store.bridges.first.appKey, 'new-key');
    expect(find.text('PAIR AGAIN'), findsNothing);
    expect(calls.used, ['home']); // reloads against the bridge in use
  });

  testWidgets('cancel pair again changes nothing', (t) async {
    final (_, h) = await _pump(t);
    await t.tap(find.text('Pair again…').last);
    await t.pump(const Duration(seconds: 1));
    await t.tap(find.text('Cancel'));
    await t.pump(const Duration(seconds: 5));
    expect(find.text('PAIR AGAIN'), findsNothing);
    expect(h.store.bridges[1].appKey, 'cottage-key');
    final tries = calls.paired.length;
    await t.pump(const Duration(seconds: 10));
    expect(calls.paired.length, tries);
  });

  testWidgets('forget asks first and removes the key', (t) async {
    final (_, h) = await _pump(t);
    await t.tap(find.text('Forget…').last);
    await t.pumpAndSettle();
    expect(find.text('Forget “Cottage”?'), findsOneWidget);
    await t.tap(find.widgetWithText(FilledButton, 'Forget'));
    await settleIo(t);
    expect(h.store.bridges.map((b) => b.name), ['Home']);
    expect(
      File('$dataDir/bridges.json').readAsStringSync(),
      isNot(contains('cottage-key')),
    );
  });

  testWidgets('back up now adds a backup made by you', (t) async {
    await _pump(t);
    expect(find.textContaining('No backups yet'), findsOneWidget);
    await t.tap(find.text('Back up now'));
    await t.pumpAndSettle();
    await t.enterText(find.byType(TextField), 'before dial cleanup');
    await t.tap(find.widgetWithText(FilledButton, 'Back up'));
    await settleIo(t);
    expect(find.text('Made by you · “before dial cleanup”'), findsOneWidget);
  });

  testWidgets('compare a backup with now and put ticked settings back', (
    t,
  ) async {
    final s = (await _pump(
      t,
      backups: [_backup(DateTime(2026, 12, 3, 9, 12), Snapshot.beforeAllow)],
    )).$1;
    // since the backup: sensitivity 2 → 3 and a lamp moved room
    await t.runAsync(() async {
      await s.bridge.enableWrites();
      final conv = s.home.ofType('convenience_area_motion').first;
      await s.bridge.put('convenience_area_motion', conv['id'], {
        'sensitivity': {'sensitivity': 3},
      });
      final d = s.home.devices().firstWhere(
        (x) => x.name == 'Hue ambiance lamp 5',
      );
      final balcony = s.home.rooms().firstWhere((r) => r.name == 'Balcony');
      final kids = s.home.rooms().firstWhere((r) => r.name == 'Kids bedroom');
      await s.bridge.put('room', kids.id, {
        'children': [
          for (final c in s.home.byId(kids.id)!['children'] as List)
            if (c['rid'] != d.id) c,
        ],
      });
      await s.bridge.put('room', balcony.id, {
        'children': [
          ...s.home.byId(balcony.id)!['children'] as List,
          {'rid': d.id, 'rtype': 'device'},
        ],
      });
      await s.load();
    });
    await t.pump();
    await t.tap(find.byType(Checkbox).at(0));
    await t.pump();
    await t.tap(find.text('Compare with now'));
    await settleIo(t);
    expect(find.text('Compare'), findsOneWidget);
    expect(find.text('All · 2'), findsOneWidget);
    expect(find.text('Motion · 1'), findsOneWidget);
    expect(find.text('Sensitivity'), findsOneWidget);
    expect(find.text('Hue ambiance lamp 5'), findsOneWidget);

    // tick the sensitivity row only
    final row = find.ancestor(
      of: find.text('Sensitivity'),
      matching: find.byType(Row),
    );
    await t.tap(
      find.descendant(of: row.first, matching: find.byType(Checkbox)),
    );
    await t.pump();
    expect(find.text('1 selected'), findsOneWidget);
    await t.tap(find.text('Put back 1 setting…'));
    await t.pumpAndSettle();
    expect(find.textContaining('convenience_area_motion'), findsOneWidget);
    await t.tap(find.text('Add 1 change'));
    await t.pumpAndSettle();
    expect(s.changes.pending, hasLength(1));

    await t.runAsync(() async {
      final r = await s.applyChanges();
      expect(r.ok, isTrue, reason: '${r.failed} ${r.staleReason}');
    });
    final conv = s.home.ofType('convenience_area_motion').first;
    expect(conv['sensitivity']['sensitivity'], 2);
    final d = s.home.devices().firstWhere(
      (x) => x.name == 'Hue ambiance lamp 5',
    );
    expect(s.home.nameOf(s.home.roomOfDevice(d.id)!), 'Balcony'); // not ticked
  });

  testWidgets('compare two backups is read-only, with group chips', (t) async {
    await _pump(
      t,
      backups: [
        _backup(DateTime(2026, 12, 3, 9, 12), Snapshot.beforeAllow),
        _backup(DateTime(2026, 12, 3, 21, 0), Snapshot.beforeAllow, (rs) {
          findNamed(rs, 'scene', 'Nightlight')['metadata']['name'] = 'Night';
        }),
      ],
    );
    expect(
      t
          .widget<FilledButton>(
            find.widgetWithText(FilledButton, 'Compare 2 selected'),
          )
          .onPressed,
      isNull,
    );
    await t.tap(find.byType(Checkbox).at(0));
    await t.tap(find.byType(Checkbox).at(1));
    await t.pump();
    await t.tap(find.text('Compare 2 selected'));
    await settleIo(t);
    expect(find.text('Scenes · 1'), findsOneWidget);
    expect(find.text('Switches · 0'), findsOneWidget);
    expect(find.text('Name'), findsOneWidget);
    expect(
      find.textContaining('compare a backup or file with Now'),
      findsOneWidget,
    );
    await t.tap(find.text('Switches · 0'));
    await t.pump();
    expect(find.text('No differences.'), findsOneWidget);
    await t.tap(find.text('Settings').last);
    await t.pump();
    expect(find.text('Back up now'), findsOneWidget);
  });

  testWidgets('import opens compare against now and lists unknown lights', (
    t,
  ) async {
    final s = (await _pump(t)).$1;
    final path = '$dataDir/other.json';
    await t.runAsync(() async {
      final rs = loadFixture();
      findNamed(rs, 'device', 'Hue wall switch module 10')['metadata']['name'] =
          'Kids door';
      rs.add({
        'id': 'ghost',
        'type': 'light',
        'metadata': {'name': 'Garage lamp'},
      });
      await File(path).writeAsString(jsonEncode({'errors': [], 'data': rs}));
    });
    calls.openPath = path;
    await t.tap(find.text('Import from file…'));
    await settleIo(t);
    expect(find.text('File · other.json'), findsOneWidget);
    expect(find.text('Now (live bridge)'), findsOneWidget);
    expect(find.textContaining('Garage lamp'), findsOneWidget);
    expect(find.text('Kids door'), findsOneWidget); // in file
    expect(s.changes.pending, isEmpty); // never writes by itself
  });

  testWidgets('export writes the setup without keys or serials', (t) async {
    await _pump(
      t,
      backups: [_backup(DateTime(2026, 12, 3, 9, 12), Snapshot.beforeAllow)],
    );
    calls.savePath = '$dataDir/export.json';
    await t.tap(find.text('Export…'));
    await settleIo(t);
    final text = File(calls.savePath!).readAsStringSync();
    expect(text, isNot(contains('old-key')));
    expect(text, isNot(contains('mac_address')));
    expect(jsonDecode(text)['resources'], hasLength(438));
  });
}
