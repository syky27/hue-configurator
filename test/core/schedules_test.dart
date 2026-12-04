import 'package:flutter_test/flutter_test.dart';
import 'package:hue_setup/core/bridge/fake_bridge.dart';
import 'package:hue_setup/core/changes/change_set.dart';
import 'package:hue_setup/core/changes/undo_history.dart';
import 'package:hue_setup/core/home/home.dart';
import 'package:hue_setup/core/safety/write_guard.dart';
import 'package:hue_setup/core/schedules/schedules.dart';

import '../support/fixture.dart';
import '../support/schedules.dart';

void main() {
  final h = Home(fixtureWithSchedules());
  String room(String n) => h.rooms().firstWhere((r) => r.name == n).id;
  Schedule named(String n) => schedulesOf(h).firstWhere((s) => s.name == n);

  test(
    'the real home has no schedules; switch and motion programs are not schedules',
    () {
      final real = Home(loadFixture());
      expect(real.ofType('behavior_instance'), hasLength(15));
      expect(schedulesOf(real), isEmpty);
    },
  );

  test('parses wake up', () {
    final s = named('Wake up');
    expect(s.kind, ScheduleKind.wakeUp);
    expect(s.enabled, isTrue);
    expect(s.days, weekdays.take(5).toSet());
    expect((s.hour, s.minute), (6, 45));
    expect(s.fadeSeconds, 1800);
    expect(s.roomIds, [room('PH Bedroom')]);
    expect(s.endBrightness, 100);
    expect(s.turnOffAfterSeconds, 3600);
    expect(whenText(s), 'Weekdays · 06:45');
    expect(whatText(s, h), 'PH Bedroom · fades in over 30 min');
  });

  test('parses go to sleep, timer and coming home', () {
    final sleep = named('Go to sleep');
    expect(sleep.kind, ScheduleKind.goToSleep);
    expect(whenText(sleep), 'Every day · 21:00');
    expect(whatText(sleep, h), 'Kids bedroom · fades out over 20 min');
    expect(sleep.endState, 'turn_off');

    final timer = named('Balcony timer');
    expect(timer.kind, ScheduleKind.timer);
    expect(timer.enabled, isFalse);
    expect(timer.durationSeconds, 7200); // {minutes: 120}
    expect(whatText(timer, h), 'Balcony off after 2 h');

    final home = named('Coming home');
    expect(home.editable, isFalse);
    expect(whatText(home, h), 'Hallway · after sunset');
  });

  test('wake up body round-trips the real dump shape', () {
    final s = named('Wake up');
    final body = scheduleBody(s, h);
    expect(body['type'], 'behavior_instance');
    expect(body['script_id'], s.scriptId);
    expect(body['metadata'], {'name': 'Wake up'});
    expect(body['configuration'], h.byId('sched-wake')!['configuration']);
  });

  test('wake up body pins the shape (untested on a real bridge)', () {
    final s = newSchedule(h, ScheduleKind.wakeUp)!.copyWith(
      roomIds: [room('Kitchen')],
      days: {'saturday', 'monday'},
      hour: 6,
      minute: 5,
      fadeSeconds: 600,
      endBrightness: 80,
      turnOffAfterSeconds: () => null,
    );
    expect(scheduleBody(s, h), {
      'type': 'behavior_instance',
      'script_id': scriptIdFor(h, ScheduleKind.wakeUp),
      'enabled': true,
      'metadata': {'name': 'Wake up'},
      'configuration': {
        'when': {
          'recurrence_days': ['monday', 'saturday'],
          'time_point': {
            'type': 'time',
            'time': {'hour': 6, 'minute': 5},
          },
        },
        'where': [
          {
            'group': {'rid': room('Kitchen'), 'rtype': 'room'},
          },
        ],
        'fade_in_duration': {'seconds': 600},
        'end_brightness': 80.0,
        'style': 'sunrise',
      },
    });
  });

  test('go to sleep body pins the shape (untested on a real bridge)', () {
    final s = newSchedule(
      h,
      ScheduleKind.goToSleep,
    )!.copyWith(roomIds: [room('Kids bedroom')], endState: 'nightlight');
    final c = scheduleBody(s, h)['configuration'];
    expect(c['fade_out_duration'], {'seconds': 1800});
    expect(c['end_state'], 'nightlight');
    expect(c['when']['time_point']['time'], {'hour': 22, 'minute': 0});
    expect(c['when']['recurrence_days'], weekdays);
    expect(c.containsKey('fade_in_duration'), isFalse);
    final once = scheduleBody(s.copyWith(days: {}), h)['configuration'];
    expect(once['when'].containsKey('recurrence_days'), isFalse);
  });

  test(
    'timer body: lights off as actions, or a scene (untested on a real bridge)',
    () {
      final balcony = room('Balcony');
      final s = newSchedule(
        h,
        ScheduleKind.timer,
      )!.copyWith(roomIds: [balcony], durationSeconds: 600);
      final c = scheduleBody(s, h)['configuration'];
      expect(c['duration'], {'seconds': 600});
      expect(c.containsKey('when'), isFalse);
      final what = (c['what'] as List).single;
      expect(what['group'], {'rid': balcony, 'rtype': 'room'});
      final lights = h.lightIdsIn(h.byId(balcony)!);
      expect(what['actions'], [
        for (final l in lights)
          {
            'target': {'rid': l, 'rtype': 'light'},
            'action': {
              'on': {'on': false},
            },
          },
      ]);

      final scene = h.scenesIn(balcony).first['id'] as String;
      final withScene = scheduleBody(s.copyWith(endSceneId: () => scene), h);
      expect((withScene['configuration']['what'] as List).single, {
        'group': {'rid': balcony, 'rtype': 'room'},
        'recall': {'rid': scene, 'rtype': 'scene'},
      });
    },
  );

  test('coming home cannot be built here', () {
    expect(() => scheduleBody(named('Coming home'), h), throwsStateError);
  });

  group('changes', () {
    late FakeBridge fake;
    late GuardedBridge b;
    late UndoLog undo;
    setUp(() async {
      fake = FakeBridge(fixtureWithSchedules());
      b = GuardedBridge(fake, takeSnapshot: () async {});
      await b.enableWrites();
      undo = UndoLog((await createTempDir()).path);
    });

    test('create posts the body, undo deletes it', () async {
      final s = newSchedule(
        h,
        ScheduleKind.timer,
      )!.copyWith(roomIds: [room('Balcony')]);
      final body = scheduleBody(s, h);
      final r =
          await (ChangeSet()..add(WriteSchedule(null, body, name: s.name)))
              .apply(b, h, undo);
      expect(r.ok, isTrue);
      expect(fake.writes.single.method, 'POST');
      expect(fake.writes.single.body, body);
      expect(await undo.undo(r.undoEntryId!, b), isEmpty);
      expect(fake.writes.last.method, 'DELETE');
    });

    test('edit puts all but type and script_id, undo puts it back', () async {
      final s = named('Wake up').copyWith(hour: 7, name: 'Morning');
      final r =
          await (ChangeSet()
                ..add(WriteSchedule(s.id, scheduleBody(s, h), name: s.name)))
              .apply(b, h, undo);
      expect(r.ok, isTrue);
      expect(fake.writes.single.body!.keys, [
        'enabled',
        'metadata',
        'configuration',
      ]);
      final live = await fake.get('behavior_instance', 'sched-wake');
      expect(live!['metadata']['name'], 'Morning');
      expect(live['configuration']['when']['time_point']['time']['hour'], 7);
      expect(await undo.undo(r.undoEntryId!, b), isEmpty);
      final back = await fake.get('behavior_instance', 'sched-wake');
      expect(back!['metadata']['name'], 'Wake up');
      expect(back['configuration']['when']['time_point']['time']['hour'], 6);
    });

    test('delete is a confirmed delete and undo recreates it', () async {
      final r =
          await (ChangeSet()
                ..add(DeleteSchedule('sched-sleep', name: 'Go to sleep')))
              .apply(b, h, undo);
      expect(r.ok, isTrue);
      expect(await fake.get('behavior_instance', 'sched-sleep'), isNull);
      expect(await undo.undo(r.undoEntryId!, b), isEmpty);
      final again = (await fake.getAll()).where(
        (x) =>
            x['type'] == 'behavior_instance' &&
            x['metadata']?['name'] == 'Go to sleep',
      );
      final was = h.byId('sched-sleep')!;
      expect(again.single['script_id'], was['script_id']);
      expect(again.single['enabled'], true);
      expect(again.single['configuration'], was['configuration']);
    });
  });

  group('next run', () {
    // 2026-12-03 is a Thursday
    DateTime at(int day, int h, int m) => DateTime(2026, 12, day, h, m);
    const sleep = Schedule(
      id: null,
      scriptId: 's',
      kind: ScheduleKind.goToSleep,
      name: 'Sleep',
      hour: 23,
      minute: 0,
    );

    test('wake up names the time the fade starts', () {
      final w = named('Wake up');
      expect(nextText(w, at(3, 22, 0)), 'Next: tomorrow 06:15 (starts fading)');
      expect(nextText(w, at(3, 5, 0)), 'Next: today 06:15 (starts fading)');
    });

    test('wake up skips days it is off', () {
      expect(
        nextText(named('Wake up'), at(4, 22, 0)),
        'Next: Mon 06:15 (starts fading)',
      );
    });

    test('wake up during the fade says so', () {
      expect(
        nextText(named('Wake up'), at(4, 6, 30)),
        'Fading in now · fully on at 06:45',
      );
    });

    test('a schedule with no days runs once, today or tomorrow', () {
      expect(nextText(sleep, at(4, 22, 0)), 'Next: today 23:00');
      expect(nextText(sleep, at(4, 23, 30)), 'Next: tomorrow 23:00');
    });

    test('off schedules and timers have no next run', () {
      expect(nextText(sleep.copyWith(enabled: false), at(4, 22, 0)), isNull);
      expect(
        nextText(
          const Schedule(
            id: null,
            scriptId: 's',
            kind: ScheduleKind.timer,
            name: 'T',
          ),
          at(4, 22, 0),
        ),
        isNull,
      );
    });
  });
}
