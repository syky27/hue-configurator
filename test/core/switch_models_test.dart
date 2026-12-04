import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:hue_setup/core/bridge/fake_bridge.dart';
import 'package:hue_setup/core/changes/change_set.dart';
import 'package:hue_setup/core/changes/undo_history.dart';
import 'package:hue_setup/core/home/home.dart';
import 'package:hue_setup/core/programs/event_spec.dart';
import 'package:hue_setup/core/programs/scene_match.dart';
import 'package:hue_setup/core/programs/switch_program.dart';
import 'package:hue_setup/core/safety/write_guard.dart';

import '../support/fixture.dart';
import '../support/switch_models.dart';

void main() {
  final rs = withNewModels();
  final h = Home(rs);
  SwitchRow sw(String n) => h.switches().firstWhere((s) => s.name == n);
  String roomId(String n) => h.rooms().firstWhere((r) => r.name == n).id;

  test('dimmer and smart button are editable and marked untested', () {
    expect(
      editableModels,
      containsAll(['Hue dimmer switch', 'Hue smart button']),
    );
    expect(switchModels['Hue dimmer switch']!.tested, isFalse);
    expect(switchModels['Hue smart button']!.tested, isFalse);
    expect(switchModels['Hue wall switch module']!.tested, isTrue);
  });

  test('dimmer columns follow its four buttons', () {
    final c = columnsFor(sw('Kitchen dimmer'), h);
    expect(c.map((x) => x.label), ['On', 'Brighter', 'Dimmer', 'Off / Hue']);
    expect(c.map((x) => x.resourceId), [
      for (var i = 1; i <= 4; i++) sw('Kitchen dimmer').buttonIds[i],
    ]);
    expect(c[0].press, 'Scene cycle · Kitchen');
    expect(c[1].press, 'Brighter');
    expect(c[1].hold, 'Brighter');
    expect(c[2].press, 'Dimmer');
    expect(c[3].press, 'All off');
    expect(c.every((x) => x.editable), isTrue);
  });

  test('smart button has Press, Hold and Time of day columns', () {
    final c = columnsFor(sw('Bedside button'), h);
    expect(c.map((x) => x.label), ['Press', 'Hold', 'Time of day']);
    expect(c[0].press, 'On / off · PH Bedroom');
    expect(c[1].press, 'Brighter');
    expect(c[2].press, '07:00 Energize');
    expect(c[2].hold, '19:00 Relax · 23:00 Nightlight');
    expect(c[2].holdPrefix, '');
    expect(c.every((x) => x.editable), isTrue);
  });

  test('dim actions read and build', () {
    expect(specFromValue({'action': 'dim_up'}, h)!.kind, EventKind.dimUp);
    expect(specFromValue({'action': 'dim_down'}, h)!.kind, EventKind.dimDown);
    expect(
      buildValue(EventSpec(EventKind.dimDown), roomId('Kitchen'), h).value,
      {'action': 'dim_down'},
    );
  });

  test('a dimming hold goes to on_repeat, anything else to on_long_press', () {
    final s = sw('Kitchen dimmer');
    final cfg = h.byId(s.programId!)!['configuration'] as Map;
    final b2 = s.buttonIds[2]!;
    final off = setEvent(cfg, b2, 'on_long_press', {'action': 'all_off'});
    expect(off['buttons'][b2]['on_long_press'], {'action': 'all_off'});
    expect(off['buttons'][b2].containsKey('on_repeat'), isFalse);
    final dim = setEvent(off, b2, 'on_long_press', {'action': 'dim_down'});
    expect(dim['buttons'][b2]['on_repeat'], {'action': 'dim_down'});
    expect(dim['buttons'][b2].containsKey('on_long_press'), isFalse);
  });

  test('a new dimmer program starts from the usual defaults', () {
    final rs2 = withNewModels();
    addSwitch(
      rs2,
      name: 'New dimmer',
      product: 'Hue dimmer switch',
      modelId: 'RWL020',
      buttons: 4,
      room: 'Balcony',
    );
    final h2 = Home(rs2);
    final s = h2.switches().firstWhere((x) => x.name == 'New dimmer');
    final b = emptyConfiguration(s, h2)['buttons'] as Map;
    expect(b[s.buttonIds[2]]['on_repeat'], {'action': 'dim_up'});
    expect(b[s.buttonIds[3]]['on_repeat'], {'action': 'dim_down'});
    expect(b[s.buttonIds[4]]['on_short_release'], {'action': 'all_off'});
    expect(
      b[s.buttonIds[1]]['where'][0]['group']['rid'],
      h2.rooms().firstWhere((r) => r.name == 'Balcony').id,
    );
    final smart = h2.switches().firstWhere((x) => x.name == 'Hallway button');
    final sb = emptyConfiguration(smart, h2)['buttons'] as Map;
    expect(
      sb[smart
          .buttonIds[1]]['on_short_release']['time_based_extended']['with_off'],
      {'enabled': true},
    );
    expect(sb[smart.buttonIds[1]]['on_repeat'], {'action': 'dim_up'});
  });

  test('paste between a dimmer and a smart button is refused', () {
    final r = pasteProgram(
      source: sw('Kitchen dimmer'),
      target: sw('Bedside button'),
      h: h,
    );
    expect(r.incompatibleReason, isNotNull);
  });

  group('missing scenes when pasting', () {
    PasteResult paste(
      String target, {
      bool create = false,
      Map<String, String> overrides = const {},
    }) => pasteProgram(
      source: sw('Kitchen dimmer'),
      target: sw(target),
      h: h,
      retargetGroupId: sw(target).roomId,
      createMissing: create,
      sceneOverrides: overrides,
    );
    String b1(String n) => sw(n).buttonIds[1]!;

    test('all scenes found: nothing to decide', () {
      final r = pasteProgram(
        source: sw('Kitchen dimmer'),
        target: sw('Kids dimmer'),
        h: h,
      );
      expect(r.missingScenes, isEmpty);
    });

    test('skip drops the missing scene from the cycle', () {
      final r = paste('Kids dimmer');
      expect(r.missingScenes.map(h.nameOf), ['Dimmed']);
      expect(r.skipEmptiesButton, isFalse);
      final slots =
          r.configuration['buttons'][b1(
                'Kids dimmer',
              )]['on_short_release']['scene_cycle_extended']['slots']
              as List;
      expect(slots.length, 1);
      expect(jsonEncode(slots), contains(sceneIn(rs, 'Kids bedroom', 'Read')));
      expect(r.newScenes, isEmpty);
    });

    test('a button whose only scene is missing is left empty', () {
      final rs2 = loadFixture();
      addSwitch(
        rs2,
        name: 'Src',
        product: 'Hue dimmer switch',
        modelId: 'RWL022',
        buttons: 4,
        room: 'Living room',
        program: {
          1: {
            'on_short_release': {
              'recall_single_extended': {
                'actions': [recall(sceneIn(rs2, 'Living room', 'Dimmed'))],
                'with_off': {'enabled': false},
              },
            },
          },
          4: {
            'on_short_release': {'action': 'all_off'},
          },
        },
      );
      addSwitch(
        rs2,
        name: 'Dst',
        product: 'Hue dimmer switch',
        modelId: 'RWL022',
        buttons: 4,
        room: 'Balcony',
      );
      final h2 = Home(rs2);
      final dst = h2.switches().firstWhere((s) => s.name == 'Dst');
      final r = pasteProgram(
        source: h2.switches().firstWhere((s) => s.name == 'Src'),
        target: dst,
        h: h2,
        retargetGroupId: dst.roomId,
      );
      expect(r.skipEmptiesButton, isTrue);
      final buttons = r.configuration['buttons'] as Map;
      expect(buttons.containsKey(dst.buttonIds[1]), isFalse);
      expect(buttons[dst.buttonIds[4]]['on_short_release'], {
        'action': 'all_off',
      });
    });

    test('use another scene maps the missing one to it', () {
      final relax = sceneIn(rs, 'Kids bedroom', 'Relax');
      final dimmed = sceneIn(rs, 'Kitchen', 'Dimmed');
      final r = paste('Kids dimmer', overrides: {dimmed: relax});
      expect(r.missingScenes, [dimmed]);
      expect(r.unmatchedScenes, isEmpty);
      final json = jsonEncode(r.configuration);
      expect(json, contains(relax));
      expect(json, isNot(contains(dimmed)));
    });

    test('create adds a scene with the same colours on the room lights', () {
      final r = paste('Kids dimmer', create: true);
      expect(r.newScenes.length, 1);
      final w = r.newScenes.single;
      expect(w.sceneId, isNull);
      expect(w.name, 'Dimmed');
      expect(w.body['metadata'], {'name': 'Dimmed'});
      expect(w.body['group'], {'rid': roomId('Kids bedroom'), 'rtype': 'room'});
      final kidsLights = h.lightIdsIn(h.byId(roomId('Kids bedroom'))!);
      final targets = [
        for (final a in w.body['actions'] as List) a['target']['rid'],
      ];
      expect(targets.toSet(), kidsLights.toSet());
      final src = h.byId(sceneIn(rs, 'Kitchen', 'Dimmed'))!;
      final srcBri = (src['actions'] as List)
          .map((a) => a['action']['dimming']?['brightness'])
          .toSet();
      for (final a in w.body['actions'] as List) {
        expect(srcBri, contains(a['action']['dimming']?['brightness']));
      }
      final cycle = jsonEncode(
        r.configuration['buttons'][b1('Kids dimmer')]['on_short_release'],
      );
      expect(cycle, contains(w.ref));
      expect(w.ref, startsWith(pendingRefPrefix));
    });

    test('two targets in one room share the created scene ref', () {
      expect(
        paste('Kids dimmer', create: true).newScenes.single.ref,
        newSceneRef(sceneIn(rs, 'Kitchen', 'Dimmed'), roomId('Kids bedroom')),
      );
    });
  });

  test('copySceneBody gives every light of the group an action', () {
    final body = copySceneBody(
      sceneIn(rs, 'Kitchen', 'Read'),
      roomId('Balcony'),
      h,
    );
    expect(
      (body['actions'] as List).length,
      h.lightIdsIn(h.byId(roomId('Balcony'))!).length,
    );
  });

  test(
    'applying a created scene then the program uses the new scene id',
    () async {
      final fake = FakeBridge(withNewModels());
      final b = GuardedBridge(fake, takeSnapshot: () async {});
      await b.enableWrites();
      final h2 = Home(await fake.getAll());
      final target = h2.switches().firstWhere((s) => s.name == 'Kids dimmer');
      final r = pasteProgram(
        source: h2.switches().firstWhere((s) => s.name == 'Kitchen dimmer'),
        target: target,
        h: h2,
        retargetGroupId: target.roomId,
        createMissing: true,
      );
      final cs = ChangeSet()
        ..add(r.newScenes.single)
        ..add(
          WriteProgram(
            target.programId,
            r.configuration,
            scriptId: accessoriesScriptId(h2)!,
            name: target.name,
          ),
        );
      final dir = await createTempDir();
      final res = await cs.apply(b, h2, UndoLog(dir.path));
      expect(res.ok, isTrue, reason: '${res.failed} ${res.blockedReason}');
      final all = await fake.getAll();
      final created = all.firstWhere(
        (x) =>
            x['type'] == 'scene' &&
            x['metadata']['name'] == 'Dimmed' &&
            x['group']['rid'] == target.roomId,
      );
      final prog = all.firstWhere((x) => x['id'] == target.programId);
      final json = jsonEncode(prog['configuration']);
      expect(json, contains(created['id']));
      expect(json, isNot(contains(pendingRefPrefix)));
    },
  );

  test(
    'a program needing a scene that is no longer pending is blocked',
    () async {
      final fake = FakeBridge(withNewModels());
      final b = GuardedBridge(fake, takeSnapshot: () async {});
      await b.enableWrites();
      final h2 = Home(await fake.getAll());
      final target = h2.switches().firstWhere((s) => s.name == 'Kids dimmer');
      final r = pasteProgram(
        source: h2.switches().firstWhere((s) => s.name == 'Kitchen dimmer'),
        target: target,
        h: h2,
        retargetGroupId: target.roomId,
        createMissing: true,
      );
      final cs = ChangeSet()
        ..add(
          WriteProgram(
            target.programId,
            r.configuration,
            scriptId: accessoriesScriptId(h2)!,
            name: target.name,
          ),
        );
      final dir = await createTempDir();
      final res = await cs.apply(b, h2, UndoLog(dir.path));
      expect(res.blockedReason, isNotNull);
      expect(fake.writes, isEmpty);
    },
  );
}
