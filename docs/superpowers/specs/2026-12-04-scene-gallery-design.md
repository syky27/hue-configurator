# Scene gallery: design

## Why

Hue Configurator is for anyone who installs it, not only the owner's home. Someone with a new bridge should get nice scenes without designing each one light by light. Someone whose rooms already have scenes should be able to reuse a look from one room in another.

## Goals

- "+ New scene" opens a picker with three tabs: **Gallery**, **From other rooms** and **Empty**.
- **Gallery** offers about 12 built-in looks of our own.
- **From other rooms** offers every scene in other rooms and zones, grouped by room.
- Picking a look opens the existing scene editor, already filled in for this room's lights. The user can change anything, then saves as usual. The save goes to pending, can be undone and is covered by the snapshot.
- **Empty** gives today's blank editor.

## Non-goals

- Philips' Hue gallery (its names, colours or pictures). The bridge doesn't have it, and copying it into an open-source app is risky.
- Attaching a picture to the scenes we create. In the Hue app they show as a plain tile.
- User-made presets, or importing and exporting presets.
- Changing an existing scene from the gallery. The gallery only starts new scenes.

## Anti-goals

- A preset that writes to the bridge directly. Everything goes through the editor and the normal save.
- Looks that are ugly on real lights. Palettes are judged by the owner in the app before release.

## Approaches considered

- **A. Built-in gallery only.** Works on a new bridge.
- **B. Start from an existing scene only.** Gives little on a new bridge.
- **C. Both, as tabs in one picker.** Chosen by the owner.

## How it works

### A preset

Each preset has:

- a name;
- 2–5 colours as hex values;
- one brightness;
- optionally, colour motion with a speed.

Presets live as a `const` list in `lib/core/scenes/presets.dart`. The list is data, not code.

### Gallery tab

- One tile per preset, showing its colours as a strip, its name, and `~` when it moves.
- Picking a tile spreads the colours over the room's lights with the existing `spreadPalette`:
  - lights that take colour get the colours in turn;
  - gradient lights get several colours along the strip;
  - white-only lights get the nearest white;
  - dimmable-only lights get the brightness only.
- The scene name is filled with the preset name, and the editor's palette and motion fields are set from the preset.

### From other rooms tab

- Lists the scenes of every other room or zone, grouped by room. Each tile shows its colours and name.
- Picking one copies a **look**, not the lights, because the rooms have different lights:
  - its colours (the scene's palette, or else the distinct colours in its actions);
  - its average brightness;
  - its motion and speed.
- These are spread over this room's lights the same way as a preset.
- The current room's own scenes are left out.

### Editor

`SceneEditor` gets one optional starting look (name, colours, brightness, motion, speed). When it is given, the editor uses it instead of the blank defaults. Nothing else in the editor or the save changes.

## Left to the builder

- The first draft of the 12 palettes. The owner judges them in the app against the fake bridge.
- What to do when the room already has a scene with the picked name. My call: fill in "Ocean 2".
- What the picker looks like, following `lib/ui/common/widgets.dart` and the colours in `theme.dart`.
- Tests:
  - the preset list is valid (hex parses; 2–5 colours; brightness 1–100);
  - extracting a look from a scene works with and without a palette;
  - the editor starts filled in from a look.
