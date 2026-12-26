# Changelog

## [Unreleased]

### Added

- Schedules lists existing all-day scenes by room or zone. Edit their weekdays, scene selections, clock times and fade duration before applying changes.

## [1.2.1] - 2026-12-18

### Fixed

- Bulk switch setup waits for each wall module to confirm its mode before updating the next one. If a module takes time to respond, the app shows which switch to press and keeps the remaining changes queued for retry.

## [1.2.0] - 2026-12-12

### Added
- Lights & rooms: review the reported power-on mode and queue Safety or Power loss recovery for individual lights, selected rooms, or all eligible lights at once.

## [1.1.0] - 2026-12-06

### Added
- Scenes: **Play colours** on a scene card shows the scene with its colours moving.
- Scenes: a + button on the palette adds a colour.

### Changed
- Scenes: clicking a palette colour gives it to the ticked lights; the small × removes it (clicking used to remove it).
- Scenes: clicking a light's colour in the table selects just that light, so its colour can be set on the right.

### Fixed
- Scenes: the colour wheel in the Add a colour dialog now picks the colour you click.

## [1.0.0] - 2026-12-05

### Added
- Lights & rooms: rename lights inline or many in sequence, and move lights, switches and sensors between rooms and zones.
- Lights & rooms: create, rename and delete rooms and zones from the ••• menu; deleting shows what goes with the room first.
- Scenes: start a new scene from a gallery of 12 looks or copy the look of a scene in another room, then edit colours, whites, gradients and moving colours.
- Switches: all switch, tap dial, dimmer and smart button programs in one table; copy a whole program or right-click to copy one button, and paste it onto other switches with rooms and scenes matched.
- Switches: set a wall switch module to rocker or push button; a push button can dim while held.
- Switches: Try a switch without walking to it: press, hold (including dimming while held), flip a rocker or turn the dial, optionally as if it were another time of day; the app does what the real switch would do.
- Motion: MotionAware areas and battery motion sensors, with sensitivity, darkness threshold and what happens on motion by time of day.
- Schedules: wake up, go to sleep and timers, with when each runs next.
- Devices: connection, battery and firmware state, and firmware updates.
- Settings: several bridges, backups, compare two backups or a backup with now, and restore what you pick.
- Every change waits in Pending until you apply it, can be undone, and nothing is written before you click Allow changes.
- Install on macOS with Homebrew or the signed download; Windows installer and Linux AppImage.
