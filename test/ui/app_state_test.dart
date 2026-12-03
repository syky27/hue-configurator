import 'package:flutter_test/flutter_test.dart';
import 'package:hue_setup/core/changes/change_set.dart';

import '../support/app.dart';

void main() {
  test(
    'after a stale warning the user can keep their changes on top of the new state',
    () async {
      final (s, fake) = await fakeApp();
      await s.bridge.enableWrites();
      final k1 = s.home.devices().firstWhere((d) => d.name == 'K1').id;
      final k2 = s.home.devices().firstWhere((d) => d.name == 'K2').id;
      s.addChange(RenameDevice(k2, 'Kitchen spot 2'));
      await fake.put('device', k1, {
        'metadata': {'name': 'Renamed in Hue app'},
      });
      s.addChange(RenameDevice(k1, 'Kitchen spot 1'));
      expect((await s.applyChanges()).staleReason, isNotNull);
      expect(s.changes.pending.length, 2);
      await s.rebase();
      final r = await s.applyChanges();
      expect(r.ok, isTrue);
      expect(s.home.nameOf(k1), 'Kitchen spot 1');
    },
  );

  test(
    'a second new program for the same switch replaces the first pending one',
    () async {
      final (s, _) = await fakeApp();
      final cfg = {
        'device': {'rid': 'dev-x', 'rtype': 'device'},
      };
      s.addChange(WriteProgram(null, cfg, scriptId: 'x', name: 'a'));
      s.addChange(WriteProgram(null, cfg, scriptId: 'x', name: 'b'));
      expect(s.changes.pending.single.summary, contains('b'));
    },
  );
}
