import 'package:flutter_test/flutter_test.dart';
import 'package:hue_setup/core/home/home.dart';
import 'package:hue_setup/core/scenes/scene_model.dart';

import '../support/fixture.dart';

void main() {
  final h = Home(loadFixture());
  Map<String, dynamic> lightOf(String deviceName) =>
      h.byId(h.lights().firstWhere((l) => l.name == deviceName).lightId)!;
  final ambiance = LightCaps.of(lightOf('Hue ambiance lamp 1'));
  final white = LightCaps.of(lightOf('Hue white lamp 1'));
  final spot = LightCaps.of(lightOf('K1'));
  final strip = LightCaps.of(lightOf('Stove Strip'));
  const pink = (x: 0.45, y: 0.25);

  test('capabilities come from the light resource', () {
    expect(
      (spot.color, spot.whiteRange != null, spot.gradientPoints),
      (true, true, 0),
    );
    expect((ambiance.color, ambiance.whiteRange != null), (false, true));
    expect((white.color, white.whiteRange), (false, null));
    expect(strip.gradientPoints, 5);
    expect(white.minDim, 5.0);
  });

  test('a white-only lamp never gets a colour; it gets the nearest warmth', () {
    final a = actionFor(
      ambiance,
      LightSetting(on: true, brightness: 60, xy: pink),
    );
    expect(a.containsKey('color'), isFalse);
    expect(a['color_temperature']['mirek'], isA<int>());
  });

  test('a brightness-only lamp gets only on and brightness', () {
    final a = actionFor(
      white,
      LightSetting(on: true, brightness: 60, xy: pink, mirek: 300),
    );
    expect(a.keys.toSet(), {'on', 'dimming'});
  });

  test('brightness and warmth are clamped to what the light reports', () {
    expect(actionFor(white, LightSetting(on: true, brightness: 1))['dimming'], {
      'brightness': 5.0,
    });
    final r = spot.whiteRange!;
    expect(
      actionFor(
        spot,
        LightSetting(on: true, brightness: 50, mirek: 1000),
      )['color_temperature']['mirek'],
      r.max,
    );
  });

  test('a colour light gets the colour and no warmth at the same time', () {
    final a = actionFor(
      spot,
      LightSetting(on: true, brightness: 50, xy: pink, mirek: 300),
    );
    expect(a['color']['xy'], {'x': 0.45, 'y': 0.25});
    expect(a.containsKey('color_temperature'), isFalse);
  });

  test('only gradient lights get gradient points', () {
    final g = [pink, pink, pink, pink, pink];
    expect(
      actionFor(
        strip,
        LightSetting(on: true, brightness: 50, gradient: g),
      )['gradient']['points'].length,
      5,
    );
    expect(
      actionFor(
        spot,
        LightSetting(on: true, brightness: 50, gradient: g),
      ).containsKey('gradient'),
      isFalse,
    );
  });

  test('off lights send only on false', () {
    expect(actionFor(spot, LightSetting(on: false, brightness: 50, xy: pink)), {
      'on': {'on': false},
    });
  });

  test('warm orange maps to a warm mirek, cool white to a cool one', () {
    expect(xyToMirek(0.5609, 0.4042), greaterThan(400));
    expect(xyToMirek(0.3127, 0.3290), lessThan(170));
  });

  test('spreading a palette respects each light', () {
    final ids = ['spot', 'amb', 'white', 'strip'];
    final caps = {
      'spot': spot,
      'amb': ambiance,
      'white': white,
      'strip': strip,
    };
    final out = spreadPalette(
      [pink, (x: 0.17, y: 0.7)],
      ids,
      caps,
      brightness: 70,
    );
    expect(out['spot']!.xy, pink);
    expect(out['amb']!.xy, isNull);
    expect(out['amb']!.mirek, isNotNull);
    expect(out['white']!.xy, isNull);
    expect(out['white']!.mirek, isNull);
    expect(out['strip']!.gradient!.length, 5);
  });

  test(
    'an existing scene reads back and rebuilds the same actions for its lights',
    () {
      final scene = h
          .ofType('scene')
          .firstWhere(
            (s) =>
                s['metadata']['name'] == 'Relax' &&
                h.nameOf(s['group']['rid']) == 'Kitchen',
          );
      final settings = settingsFromScene(scene);
      expect(settings.length, (scene['actions'] as List).length);
      final first = (scene['actions'] as List).first;
      final lid = first['target']['rid'] as String;
      final rebuilt = actionFor(LightCaps.of(h.byId(lid)!), settings[lid]!);
      expect(rebuilt['on'], first['action']['on']);
    },
  );

  test('scene body for a new scene names the group and targets lights', () {
    final b = sceneBody(
      name: 'Evening glow',
      groupId: 'g1',
      groupType: 'room',
      actions: {
        'l1': {
          'on': {'on': true},
        },
      },
    );
    expect(b['metadata'], {'name': 'Evening glow'});
    expect(b['group'], {'rid': 'g1', 'rtype': 'room'});
    expect(b['actions'], [
      {
        'target': {'rid': 'l1', 'rtype': 'light'},
        'action': {
          'on': {'on': true},
        },
      },
    ]);
  });

  test(
    'the picker for a mixed selection offers only what all lights share',
    () {
      final c = LightCaps.common([spot, ambiance]);
      expect(c.color, isFalse);
      expect(c.whiteRange, isNotNull);
      expect(c.whiteRange!.max, spot.whiteRange!.max); // overlap of both ranges
      final w = LightCaps.common([spot, white]);
      expect((w.color, w.whiteRange), (false, null));
    },
  );
}
