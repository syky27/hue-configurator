# Missing features (design boards in `docs/superpowers/designs/missing-features/`)

Dark mode is out of scope. Each workstream below is built on its own branch from `feat/v1` and merged back.

## Rules for every workstream

- **Never touch the real bridge.** Work only against `FakeBridge` and `test/fixtures/home.json`. Don't run the app against the live bridge, don't run `tool/smoke_*`, and don't send any HTTP request to the owner's bridge. The owner is at home and lights must not change.
- Every write goes through `GuardedBridge` and, where possible, through a `ChangeSet` change, so it shows up in pending, is undoable and is covered by the snapshot.
- TDD: write the failing test first. `flutter test` and `flutter analyze` must be clean before every commit. Run `dart format` on files you touched.
- Match the existing UI code (`lib/ui/common/widgets.dart`, `theme.dart` `C.*` colours, Panel/SidePanel/Pill). The design board HTML and PNG show the target; follow its wording.
- Plain English in the UI. Say "Hue app only" where the local API can't do something.
- Where the CLIP v2 body for a feature is not proven by data in the fixture, put the body builder in `lib/core/**` with a doc comment saying `untested on a real bridge`, and add a test that pins the body.
- Commit messages must have no AI attribution lines. Don't push.

## Workstreams

1. **Settings**: several bridges, pair again, address change found by bridge ID, backups list, compare two backups or a file against now, export and import, restore selected.
2. **Rooms**: move switches and sensors between rooms, optionally pointing their programs at the new room. Delete a room or zone with a consequences dialog.
3. **Switch models**: dimmer switch and smart button programs, model filter chips, and choices for a missing scene when pasting.
4. **Scene extras**: dynamic palette with speed, and a gradient point editor.
5. **Motion sensors and firmware updates**: classic battery motion sensors, and a firmware update flow.
6. **Schedules**: wake up, go to sleep and timers, plus a read-only Coming home.
