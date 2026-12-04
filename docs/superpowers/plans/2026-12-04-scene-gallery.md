# Scene Gallery Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** "+ New scene" opens a picker with Gallery, From other rooms and Empty tabs. Picking a look opens the existing scene editor already filled in.

**Architecture:** A *look* is pure data: a name, colours, brightness and motion. Looks come from built-in presets or from another room's scene, and are built in `lib/core/scenes/presets.dart`. `SceneEditor` takes an optional starting look and spreads it with the existing `spreadPalette`. A new `ScenePicker` widget sits between "+ New scene" and the editor. Saving is unchanged.

**Tech Stack:** Flutter desktop (Dart), `flutter_test`, FakeBridge and the `test/fixtures/home.json` fixture.

**Spec:** `docs/superpowers/specs/2026-12-04-scene-gallery-design.md`

## Global Constraints

- Never touch the real bridge. Work only with `FakeBridge` and the fixture. Don't run `tool/smoke_*`.
- TDD. `flutter test` and `flutter analyze` must be clean before each commit. Run `dart format` on every file you touch.
- No Philips gallery names, colours or pictures. The presets are our own.
- The gallery never writes. Everything goes through the editor's normal save, so it is pending, undoable and in the snapshot.
- The UI follows `lib/ui/common/widgets.dart` and the `C.*` colours in `theme.dart`, in plain English. Dark mode is out of scope.
- Commit messages carry no AI attribution lines. Don't push.

## Review Focus

1. **A white-only scene from another room** (Relax, Read: `color_temperature` only) must still copy as warm or cool whites. Its look must not come out empty. Test in Task 1.
2. **A scene whose actions are all off, or have no colour at all**, gives a look with no colours. Its tile is left out of the picker rather than opening an editor with nothing set. Tests in Task 1 and Task 3.
3. **The picked name already exists in the room.** The name gets " 2", then " 3", and so on. Tests in Task 1 and Task 2.
4. **A room with only white or only dimmable lights.** Whites get the nearest warmth and dimmable lights get the brightness only, without crashing. Test in Task 2, using Hallway's white lamps.
5. **A scene with many colours** (gradients with 5 points on several lights). Keep the distinct colours, at most 9, in the order first seen. Test in Task 1.

---

### Task 1: Looks, presets and unique names (core)

**Files:**
- Create: `lib/core/scenes/presets.dart`
- Test: `test/core/presets_test.dart`

**Interfaces:**
- Consumes: from `scene_model.dart`: `XY`, `rgbToXy(double r, double g, double b)` (0..1 inputs), `mirekToRgb(int)`, `settingsFromScene`, `dynamicFromScene`.
- Produces:
  ```dart
  class SceneLook {
    const SceneLook({required this.name, required this.colors,
        required this.brightness, this.moving = false, this.speed = 0.5});
    final String name; final List<XY> colors; final double brightness; // 1..100
    final bool moving; final double speed; // 0..1
  }
  class ScenePreset {
    const ScenePreset(this.name, this.rgb, this.brightness, {this.speed});
    final String name; final List<int> rgb; // 0xRRGGBB
    final double brightness; final double? speed; // null = still
    SceneLook get look;
  }
  const List<ScenePreset> scenePresets;
  SceneLook lookFromScene(Map<String, dynamic> scene);
  String uniqueSceneName(String base, Iterable<String> taken);
  ```

- [ ] **Step 1: Write the failing tests**

`test/core/presets_test.dart`, using `Home(loadFixture())` like `scene_model_test.dart`:

- `every preset is valid`: there are 12 presets with unique names; each has 2–5 colours, each `rgb <= 0xFFFFFF`; brightness is in 1..100; speed is null or in 0..1.
- `a preset look turns rgb into xy`: `scenePresets.first.look.colors.length == scenePresets.first.rgb.length`, and `look.moving == (preset.speed != null)`.
- `a white-only scene gives warm whites`: the Kitchen scene named `Relax`, through `lookFromScene`, has non-empty `colors`, and `brightness` equals the average of its on actions' brightness.
- `a scene with a palette uses the palette`: take a fixture scene and replace its `palette.color` with two xy colours. `lookFromScene(...).colors` equals those two, in order.
- `an all-off scene gives no colours`: a scene whose every action is `{'on': {'on': false}}` gives `colors` that are empty.
- `colours are distinct and capped at 9`: a synthetic scene with 4 gradient lights of 5 distinct points each gives exactly 9 colours, the first being the first point of the first light.
- `name and motion are copied`: `name == scene['metadata']['name']`, and `moving` and `speed` come from `dynamicFromScene`.
- `unique names`: `uniqueSceneName('Ocean', [])` is `'Ocean'`; `uniqueSceneName('Ocean', ['Ocean'])` is `'Ocean 2'`; `uniqueSceneName('Ocean', ['Ocean', 'Ocean 2'])` is `'Ocean 3'`.

- [ ] **Step 2: Run them and confirm they fail**

Run: `flutter test test/core/presets_test.dart`
Expected: FAIL, because `presets.dart` doesn't exist.

- [ ] **Step 3: Implement `presets.dart`**

- `lookFromScene`:
  - Use `dynamicFromScene(scene).palette` if it isn't empty.
  - Otherwise walk the on actions of `settingsFromScene(scene)` in order and collect `xy`, every `gradient` point, and `mirek` (as xy through `mirekToRgb` then `rgbToXy`).
  - Drop exact duplicates and take 9.
  - Brightness is the mean of the on actions, or 100 when none are on.

The presets (exact values; the owner judges them in the app later):

| name | rgb | brightness | speed |
|---|---|---|---|
| Candlelight | FF9A3C FFB25E E8742A | 35 | — |
| Warm evening | FFB46B FF8A3D E0577A | 55 | — |
| Sunrise | FFCF8A FF9E5E F0708A 9C6BD6 | 60 | — |
| Ocean | 1E90C8 2FC4C9 2A5FD0 7FD8E6 | 60 | 0.3 |
| Forest | 3FA34D 9CCB4A 2E7D5B D9C36A | 55 | — |
| Lavender | 9B7BE0 C59BE8 E7A6D5 | 50 | — |
| Neon | FF2BD6 3A5BFF 00E5FF B026FF | 80 | 0.6 |
| Movie night | 2A3BD9 6A2FD0 FF7A2E | 20 | — |
| Focus | F4F7FF DDE8FF | 100 | — |
| Fireplace | FF5A1F FF8C2E FFB347 D9361E | 45 | 0.7 |
| Northern sky | 36E0A0 2AB5D9 7A4BE0 1A7F6A | 50 | 0.25 |
| Citrus | FFD23F FF9F1C A3E048 | 80 | — |

- [ ] **Step 4: Run the tests and confirm they pass**

Run: `flutter test test/core/presets_test.dart && flutter analyze`
Expected: all pass, and analyze reports no issues.

- [ ] **Step 5: Commit**

```bash
git add lib/core/scenes/presets.dart test/core/presets_test.dart
git commit -m "Add scene looks, gallery presets and unique scene names"
```

### Task 2: Editor starts from a look

**Files:**
- Modify: `lib/ui/scenes/scene_editor.dart` (constructor at lines 78–92, `initState` at about line 133)
- Test: `test/ui/scenes_test.dart`

**Interfaces:**
- Consumes: `SceneLook` and `uniqueSceneName` from Task 1; `spreadPalette` from `scene_model.dart`.
- Produces: `SceneEditor({..., SceneLook? start})`. It is only used when `sceneId == null`.

- [ ] **Step 1: Write the failing tests** (widget tests pumping `SceneEditor` directly under the app from `pumpApp`, or through the screen once Task 3 lands; pumping directly is fine here)

- `the editor starts from a look`:
  - Open Hallway with `start: scenePresets.firstWhere((p) => p.name == 'Ocean').look`.
  - The name field reads `Ocean`.
  - Every colour light in Hallway has the Ocean colours.
  - `Hue ambiance lamp 1` (white only) is on with brightness 60 and no colour.
  - The moving switch is on.
- `a look whose name is taken gets a number`:
  - Use a look named `Relax` in a room whose scenes include `Relax`.
  - The name field reads `Relax 2`.

- [ ] **Step 2: Run them and confirm they fail**

Run: `flutter test test/ui/scenes_test.dart`
Expected: FAIL, because there is no `start` parameter.

- [ ] **Step 3: Implement**

When `scene == null && widget.start != null`:

- `settings` starts from `spreadPalette(start.colors, ids, caps, brightness: start.brightness)`. Any light it leaves out falls back to today's default.
- `name.text = uniqueSceneName(start.name, names of h.scenesIn(widget.groupId))`.
- `palette = start.colors`.
- `moving = start.moving`, `speed = start.speed`, and `pickBri = start.brightness`.

- [ ] **Step 4: Run the tests and confirm they pass**

Run: `flutter test && flutter analyze`
Expected: all pass, and analyze reports no issues.

- [ ] **Step 5: Commit**

```bash
git add lib/ui/scenes/scene_editor.dart test/ui/scenes_test.dart
git commit -m "Let the scene editor start from a look"
```

### Task 3: Picker with Gallery, From other rooms and Empty

**Files:**
- Create: `lib/ui/scenes/scene_picker.dart`
- Modify: `lib/ui/scenes/scenes_screen.dart` (the `_editing` state at about line 20, the editor branch at about line 37, and the "+ New scene" button at about line 97)
- Test: `test/ui/scenes_test.dart`

**Interfaces:**
- Consumes: `scenePresets`, `lookFromScene` and `SceneLook` (Task 1); `SceneEditor.start` (Task 2); `swatchOfXy` from `color_picker.dart`; `Home.rooms()`, `zones()` and `scenesIn()`.
- Produces: `ScenePicker({required AppState state, required String groupId, required void Function(SceneLook? look) onPick, required VoidCallback onCancel})`. A `null` look means Empty.

- [ ] **Step 1: Write the failing tests**

- `new scene opens the gallery`:
  - Hallway, then `+ New scene`.
  - The texts `Gallery`, `From other rooms` and `Empty` are present.
  - There are 12 widgets with keys `preset-<name>`.
  - Tapping `preset-Ocean` opens the editor with the name `Ocean`.
- `copying a scene from another room`:
  - Hallway, then `+ New scene`, then `From other rooms`.
  - `Kitchen` is shown as a group heading.
  - Tapping `copy-<Kitchen Relax id>` opens the editor with the name `Relax` (or `Relax 2` if Hallway already has a Relax).
- `the room's own scenes aren't offered`: in the From other rooms tab, there is no `copy-<id>` for any scene in Hallway.
- `a scene with no colours isn't offered`:
  - Pump with `resources:` set to the fixture plus one all-off scene in Kitchen.
  - Its `copy-<id>` is absent.
- `Empty opens a blank editor`: tap `Empty`; the name field is empty, as today.
- Update the existing tests that tap `+ New scene` and expect the editor straight away: tap `Empty` after it.

- [ ] **Step 2: Run them and confirm they fail**

Run: `flutter test test/ui/scenes_test.dart`
Expected: the new tests FAIL.

- [ ] **Step 3: Implement `ScenePicker` and wire it in**

- The picker uses a `SegmentedButton<String>` for the three tabs.
- Each tile is about 180 wide and shows:
  - a strip of the look's colours (`swatchOfXy`);
  - the name;
  - `~` after the name when it moves.
- From other rooms lists every room and zone except `groupId`, each under its name, and only scenes whose `lookFromScene(...).colors` isn't empty. Groups with nothing to offer are skipped.
- Back or Cancel calls `onCancel`.
- In `ScenesScreen`:
  - "+ New scene" sets `_picking = true`.
  - `onPick` sets `_start = look`, `_picking = false`, `_editing = true` and `_sceneId = null`.
  - Pass `start: _start` to `SceneEditor`.
  - Clear `_start` when the editor closes.

- [ ] **Step 4: Run all checks**

Run: `dart format lib test && flutter analyze && flutter test`
Expected: everything passes, and analyze reports no issues.

- [ ] **Step 5: Commit**

```bash
git add lib/ui/scenes/scene_picker.dart lib/ui/scenes/scenes_screen.dart test/ui/scenes_test.dart
git commit -m "Add scene picker with gallery and copy from other rooms"
```

### Task 4: Build and hand over

- [ ] Run `flutter build macos --release` and expect `✓ Built`.
- [ ] Reopen the app so the owner can judge the 12 palettes. Writes stay off until they click "Allow changes".
