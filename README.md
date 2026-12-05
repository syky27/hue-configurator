# Hue Configurator

A desktop setup tool that works with Philips Hue.

An open-source desktop app (macOS, Windows, Linux) for **setting up** a Philips Hue home quickly from a computer.

![Switches: every switch program in one table, with the Try panel open on a tap dial](docs/screenshots/switch_try.png)

- **Lights & rooms:** rename lights inline or many in sequence, move lights, switches and sensors between rooms, create, rename and delete rooms and zones.
- **Scenes:** start from a built-in gallery or copy a scene's look from another room, then edit colours, whites, gradients and moving colours.
- **Switches:** every switch, tap dial, dimmer and smart button program in one table. Copy a whole program or one button and paste it onto other switches; rooms and scenes are matched for you. Set wall switch modules to rocker or push button, and dim while a push button is held. **Try** a switch from the app: press, hold, flip or turn it, as if it were any time of day.
- **Motion:** MotionAware areas and battery motion sensors: sensitivity, darkness threshold, and what happens on motion by time of day. Copy a motion program to another sensor.
- **Schedules:** wake up, go to sleep and timers.
- **Devices:** connection, battery and firmware state, problems first, and firmware updates.
- **Settings:** several bridges, backups, compare two backups or a backup with now, restore what you pick.

## Screenshots

| | |
|---|---|
| ![Lights & rooms: all lights with their rooms and zones](docs/screenshots/lights.png) | ![Scenes: the gallery of looks for a new scene](docs/screenshots/scene_gallery.png) |
| **Lights & rooms:** rename inline, move lights between rooms and zones. | **Scenes:** start a new scene from a look in the gallery. |
| ![Scene editor: a palette spread over the room's lights](docs/screenshots/scene_editor.png) | ![Devices: connection, battery and firmware state](docs/screenshots/devices.png) |
| **Scene editor:** palette, moving colours, per-light colour and brightness. | **Devices:** problems first, firmware updates. |

Works with Philips Hue. Hue Configurator is made by its contributors; it is not a Signify app, product or service and is not affiliated with or endorsed by Signify. Philips Hue is a trademark of Signify.

## Safety

- **Local only.** The app talks only to your bridge on your network, never the Philips cloud.
- **Read-only by default.** Nothing is written until you click **Allow changes**, which first saves a snapshot of your whole bridge.
- **Preview, then apply.** Edits collect as pending changes; **Review & apply** writes them.
- **Undo.** Before every write, what it changes is saved to undo history (kept across restarts).
- **Stale check.** If something was changed in the Hue app since you edited it, nothing is written.
- Removing a device can't be undone and always asks first.

If you use Home Assistant: renaming on the bridge can change names shown in Home Assistant; entity IDs stay the same.

## Install (macOS)

```sh
brew tap syky27/hue-configurator https://github.com/syky27/hue-configurator
brew trust syky27/hue-configurator
brew install --cask hue-configurator
```

`brew trust` is needed once: Homebrew refuses to load casks from a tap you have not trusted ("Refusing to load cask … from untrusted tap").

Or download the signed `.dmg` from [Releases](https://github.com/syky27/hue-configurator/releases). Upgrade with `brew upgrade --cask hue-configurator`.

## Run from source

```sh
flutter run -d macos              # pair with your bridge (press its link button)
flutter run -d macos --dart-entrypoint-args=--fake   # demo home, no bridge needed
```

Flags: `--fake` (demo data), `--bridge-config <file>` (JSON with `ip` and `username`/`appKey`).

## Snapshot and restore from the command line

```sh
dart run bin/snapshot.dart --bridge-config bridge.json --out backups/
dart run bin/restore.dart --snapshot backups/<file>.json --bridge-config bridge.json          # dry run
dart run bin/restore.dart --snapshot backups/<file>.json --bridge-config bridge.json --apply  # asks first
```

Restore puts back names, rooms, zones, switch and motion programs and motion settings. By default it does not switch programs or motion areas on or off (`--include-toggles`), does not delete anything created after the snapshot (`--delete-new`), and it never touches light state.

## Develop

```sh
flutter test
flutter analyze
flutter test tool/screenshots_test.dart   # macOS: renders docs/screenshots/ from the demo home
```

The bridge layer uses [dart_hue](https://pub.dev/packages/dart_hue) with its local-only mode (a fork until the change is merged upstream).

## License

MIT
