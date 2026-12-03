# Hue Setup App v1 Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** A Flutter desktop app that lets a Hue Bridge owner rename and move lights in bulk, program switches/dials and motion areas with copy-paste, and see device health, with every write previewed, guarded and undoable.

**Architecture:** Pure-Dart core (`lib/core/**`, no Flutter imports) holds the bridge client, safety net (snapshot, restore, write guard, undo) and the domain logic. It is usable from CLI tools in `bin/` and from the Flutter UI in `lib/ui/**`. The bridge is reached only on the local network through the dart_hue fork with `localOnly` on; every write goes through `GuardedBridge`.

**Tech Stack:** Flutter 3.44 (macOS, Windows, Linux desktop), Dart 3, dart_hue (fork `syky27/dart_hue`, branch `feat/local-only`, path dependency `../dart_hue` until the PR lands), `flutter_secure_storage`, `path_provider`, `package:test` / `flutter_test`. State: plain `ChangeNotifier`, no state package.

**Spec:** `docs/superpowers/specs/2026-12-03-hue-setup-app-design.md`. Screens: https://claude.ai/artifact/CVdfBzc9kZZ4vURBL8zfBs

## Global Constraints

- **No writes to Syky's live bridge (172.16.68.144) without his explicit go-ahead in the conversation.** GET and the event stream only. Write features are tested against `FakeBridge`. Tasks 7 and 18 have live steps that are gated on this.
- App starts read-only; writes need the user to switch them on; switching on takes a snapshot first.
- Local network only: `HueHttpRepo.localOnly = true` before any request; bridge discovery uses `BridgeDiscoveryMethod.mdns` plus manual IP, never the Philips endpoint.
- Never log or display the application key. CLI tools read it from `--bridge-config` (default `~/.config/hue-agentic/bridge.json`); the app stores it with `flutter_secure_storage`.
- Hard-denied in dev mode, confirm-only in the app: DELETE device, DELETE room/zone/scene, firmware update.
- Unknown switch-program action types are shown read-only and preserved byte-for-byte on write.
- No "Philips Hue" or Hue logo in name/icon; app name placeholder `[App name]`, Dart package `hue_setup` (provisional).
- Look: colours and layout from the Claude Design canvas (ground `#F6F5F2`, sidebar `#EDEBE6`, ink `#1B1B1A`, secondary `#5F5E5A`, accent `#B45309`, selected `#FDF0E1`, ok `#1F5E36` on `#E6F2EA`, issue `#8A3A08` on `#FBE3D2`), Inter body / Space Grotesk headings (bundled or system fallback).
- Git: branches only, never commit to `main`/`master`; no `git push` and no PRs without Syky's go-ahead.

## Review Focus

1. Bridge stops answering mid bulk write → the change set reports which items were written and which not, offers undo of the written ones, never falls back to cloud (Task 11 test `partial failure reports written and failed ops`).
2. The official app edits a program while the user is editing it here → warn before overwriting (Task 11 test `stale resource blocks apply`).
3. Paste onto a switch with no program → creates one; undo deletes it (Task 9 test `paste onto switch without program creates new instance`, Task 11 test `undo of a create deletes`).
4. A switch model or action type the app does not know (dimmer switch, smart button, a future action) → read-only, preserved on write (Task 9 test `unknown action is preserved on copy`).
5. Restore when the home changed in the Hue app meanwhile (a device removed, a scene deleted) → restore skips steps that reference missing resources with a warning instead of aborting (Task 5 test `steps referencing missing resources are skipped with warning`).

---

## Phase 0 — dart_hue fork

### Task 1: `localOnly` flag in the fork

**Files (in `/Users/syky/Work/dart_hue`, branch `feat/local-only`):**
- Modify: `lib/domain/repos/hue_http_repo.dart` (get/post/put/delete)
- Test: `test/domain/repos/hue_http_repo_test.dart`
- Modify: `CHANGELOG.md`, `README.md` (one paragraph)

**Interfaces:**
- Produces: `static bool HueHttpRepo.localOnly = false;` `static Duration HueHttpRepo.localTimeout = const Duration(seconds: 1);` `@visibleForTesting static Future<T> HueHttpRepo.withFallback<T>({required Future<T> Function() local, required Future<T> Function() remote})`.

- [ ] **Step 1: Failing tests**

```dart
test('falls back to remote when local is slow and localOnly is false', ...)
  // localOnly=false, localTimeout=50ms, local completes after 200ms, remote returns 'remote' → result 'remote'
test('never calls remote when localOnly is true', ...)
  // localOnly=true, localTimeout=50ms, local never completes → throws TimeoutException; remoteCalls == 0
test('returns local result when local answers in time', ...)
```
- [ ] **Step 2:** `dart test test/domain/repos/hue_http_repo_test.dart` → FAIL (no `withFallback`).
- [ ] **Step 3:** Implement `withFallback`; route the four request methods through it. With `localOnly` the local future gets `.timeout(localTimeout)` and no `onTimeout` remote call. Defaults keep today's behaviour.
- [ ] **Step 4:** `dart test` → all PASS; `dart analyze` → no new issues.
- [ ] **Step 5:** Commit on `feat/local-only`. Pushing to `syky27/dart_hue` and opening the upstream PR waits for Syky.

---

## Phase 1 — Foundation and safety net

### Task 2: Project scaffold, fixtures, FakeBridge

**Files:**
- Create: Flutter app in `/Users/syky/Work/hue-setup-app` (`flutter create --project-name hue_setup --org io.github.syky27 --platforms macos,windows,linux .`), branch `feat/v1`.
- Create: `lib/core/bridge/bridge.dart`, `lib/core/bridge/fake_bridge.dart`, `tool/make_fixture.dart`, `test/fixtures/home.json`, `test/core/fake_bridge_test.dart`.
- Modify: `pubspec.yaml` (deps: `dart_hue: {path: ../dart_hue}`, `flutter_secure_storage`, `path_provider`, `args`), macOS entitlements (network client).

**Interfaces:**
- Produces:
  - `abstract class Bridge { Future<List<Map<String, dynamic>>> getAll(); Future<Map<String, dynamic>?> get(String type, String id); Future<void> put(String type, String id, Map<String, dynamic> body); Future<String> post(String type, Map<String, dynamic> body); Future<void> delete(String type, String id); Stream<List<Map<String, dynamic>>> events(); }`
  - `class BridgeError implements Exception { final String message; }`
  - `class FakeBridge implements Bridge { FakeBridge(List<Map<String, dynamic>> resources); List<WriteRecord> writes; Exception? failAfter(int n); }` with `record WriteRecord(String method, String type, String id, Map<String, dynamic>? body)`. `put` deep-merges the body into the stored resource, `post` adds a resource with a new UUID, `delete` removes it; `failAfter` makes the n-th next write throw `BridgeError`.
  - `Future<List<Map<String, dynamic>>> loadFixture()` in `test/support/fixture.dart`.

- [ ] **Step 1:** `tool/make_fixture.dart <snapshot> <out>`: copy the snapshot, replace every `mac_address` with `00:00:00:00:00:NN`, drop `bridge.bridge_id`; keep names. Generate `test/fixtures/home.json` from the baseline.
- [ ] **Step 2: Failing tests** `fake bridge loads fixture` (55 `device`, 40 `light`, 15 `behavior_instance`, 6 `room`, 3 `zone`), `put deep-merges and records`, `post adds and returns id`, `failAfter throws on nth write`.
- [ ] **Step 3:** Implement `Bridge`, `FakeBridge`.
- [ ] **Step 4:** `flutter test test/core` → PASS. `flutter analyze` clean.
- [ ] **Step 5:** Commit.

### Task 3: LocalBridge (dart_hue, local only) and event stream

**Files:** Create `lib/core/bridge/local_bridge.dart`, `lib/core/bridge/sse.dart`, `lib/core/bridge/bridge_config.dart`; Test `test/core/sse_test.dart`.

**Interfaces:**
- Produces: `class LocalBridge implements Bridge { LocalBridge({required String ip, required String appKey}); }` (sets `HueHttpRepo.localOnly = true`, `localTimeout = 10 s` in the constructor; throws `BridgeError` when the response has non-empty `errors`). `events()` opens `https://<ip>/eventstream/clip/v2` with header `hue-application-key`, `Accept: text/event-stream`, using the same certificate rule as dart_hue's `HueHttpClient`, and reconnects after 5 s on drop.
- `List<Map<String, dynamic>> parseSse(String chunk)` → flattened `data[]` entries of every event in the chunk (each entry keeps its `type` field: `update`/`add`/`delete` copied from the outer event as `_event`).
- `class BridgeConfig { final String ip; final String appKey; static BridgeConfig fromFile(String path); }`

- [ ] **Step 1: Failing tests** `parseSse handles two events in one chunk`, `parseSse ignores comments and partial lines`, `parseSse tags entries with event type`.
- [ ] **Step 2:** Implement.
- [ ] **Step 3:** Tests PASS.
- [ ] **Step 4: Live read-only smoke:** `dart run tool/smoke_read.dart` → prints resource counts from the live bridge (438 ± changes), no write calls exist in that file.
- [ ] **Step 5:** Commit.

### Task 4: Snapshots and the `snapshot` CLI

**Files:** Create `lib/core/safety/snapshot.dart`, `bin/snapshot.dart`; Test `test/core/snapshot_test.dart`.

**Interfaces:**
- Produces: `class Snapshot { final DateTime takenAt; final List<Map<String, dynamic>> resources; Map<String, dynamic>? find(String type, String id); Future<void> save(String path); static Future<Snapshot> load(String path); static Future<Snapshot> take(Bridge b); }`. `load` accepts both the app's format (`{takenAt, resources}`) and a raw bridge response (`{errors, data}`), so the 2026-12-03 baseline loads.

- [ ] **Step 1: Failing tests** `save and load round trip`, `loads raw bridge response format`, `take reads every resource from bridge`.
- [ ] **Step 2:** Implement; `bin/snapshot.dart --bridge-config <path> --out <dir>` writes `<dir>/<timestamp>.json` with mode 600.
- [ ] **Step 3:** Tests PASS; run the CLI read-only against the live bridge into `~/.config/hue-agentic/backups/`.
- [ ] **Step 4:** Commit.

### Task 5: Restore planner

**Files:** Create `lib/core/safety/restore.dart`; Test `test/core/restore_test.dart`.

**Interfaces:**
- Produces: `sealed class RestoreStep { String get summary; }` with `PutStep(type, id, body)`, `PostStep(type, body)`, `DeleteStep(type, id)`; `class RestorePlan { final List<RestoreStep> steps; final List<String> warnings; }`; `RestorePlan planRestore(List<Map<String, dynamic>> target, List<Map<String, dynamic>> live, {Set<String>? onlyIds})`; `Future<List<String>> applyRestore(RestorePlan p, Bridge b)` (returns failures, continues past them).
- Restorable fields: `device.metadata.name`; `behavior_instance.{enabled, configuration, metadata.name}`; `room`/`zone` `.{metadata, children}`; `motion_area_configuration.{enabled, name}`; `convenience_area_motion`/`security_area_motion` `.{enabled, sensitivity.sensitivity, algorithm_mode}`. Everything else (light state, motion reports, battery) is ignored.
- Created-by-app resources (live `behavior_instance`, `room`, `zone` not in target) → `DeleteStep`. Missing `behavior_instance` → `PostStep` with `script_id`, `enabled`, `configuration`, `metadata`. Missing room/zone/device → warning only. Room/zone updates: those whose `children` lose members first.

- [ ] **Step 1: Failing tests** `identical homes give empty plan`, `renamed device gives one put`, `changed program config gives put with full configuration`, `program created by app is deleted`, `deleted program is recreated by post`, `light moved between rooms puts losing room first`, `motion sensitivity change gives put on convenience_area_motion`, `light on-off and motion reports are ignored`, `steps referencing missing resources are skipped with warning`, `onlyIds limits the plan`, `applyRestore continues after a failed step and reports it`. Use the fixture plus edited copies.
- [ ] **Step 2:** Implement.
- [ ] **Step 3:** Tests PASS.
- [ ] **Step 4:** Commit.

### Task 6: Write guard

**Files:** Create `lib/core/safety/write_guard.dart`; Test `test/core/write_guard_test.dart`.

**Interfaces:**
- Produces: `class WriteBlocked implements Exception { final String reason; }`; `class GuardedBridge implements Bridge { GuardedBridge(Bridge inner, {required Future<void> Function() takeSnapshot, Set<String>? allowList}); bool get writesEnabled; Future<void> enableWrites(); void disableWrites(); }`. `allowList` entries are `"<type>/<id>"`; `null` = no allow-list (app mode). Hard-denied: `delete device`, `delete room|zone|scene`, any write to `device_software_update`, unless constructed with `allowDangerous: true` (app passes it only after the user confirms).
- [ ] **Step 1: Failing tests** `writes blocked until enabled`, `enableWrites takes a snapshot first`, `allow-list blocks other resources`, `deleting a device is hard-denied`, `reads pass through while disabled`.
- [ ] **Step 2:** Implement. **Step 3:** PASS. **Step 4:** Commit.

### Task 7: `restore` CLI

**Files:** Create `bin/restore.dart`; Test `test/core/restore_cli_test.dart` (runs the CLI's `run()` against `FakeBridge`).

- `restore --snapshot <file> [--bridge-config <file>] [--apply] [--yes]`: prints the plan; `--apply` asks `Apply N changes? [y/N]` unless `--yes`; writes only via `applyRestore`; prints failures; exit code 1 if any failed.
- [ ] **Step 1: Failing tests** `dry run prints plan and writes nothing`, `apply restores fake bridge to snapshot` (after renaming a device and editing a program in the fake, `planRestore` afterwards is empty).
- [ ] **Step 2:** Implement. **Step 3:** PASS. **Step 4:** Commit.
- [ ] **Step 5 (GATED, live, needs Syky's go-ahead):** fresh snapshot; rename "Hue wall switch module 10" via `GuardedBridge` with allow-list `device/<its id>`; run `restore --apply`; confirm name restored. A rename turns no light on.

---

## Phase 2 — Domain

### Task 8: Home model

**Files:** Create `lib/core/home/home.dart`; Test `test/core/home_test.dart`.

**Interfaces:**
- Produces: `class Home { Home(List<Map<String, dynamic>> resources); Map<String, dynamic>? byId(String id); List<Map<String, dynamic>> ofType(String type); String nameOf(String id); List<LightRow> lights(); List<GroupRow> rooms(); List<GroupRow> zones(); List<SwitchRow> switches(); List<MotionArea> motionAreas(); List<DeviceRow> devices(); List<Map<String, dynamic>> scenesIn(String groupId); Home apply(List<Map<String, dynamic>> events); }`
- Rows (all immutable): `LightRow(deviceId, lightId, name, roomId?, zoneIds, model)`, `GroupRow(id, type, name, deviceIds, lightCount)`, `SwitchRow(deviceId, name, model, mode?, programId?, programName?, buttonIds by control_id, rotaryId?)`, `MotionArea(id, name, roomId, enabled, health, sensorLightNames, convenienceId, sensitivity, sensitivityMax, algorithmMode, algorithmModes, programId?)`, `DeviceRow(id, name, model, roomName?, battery?, connection, firmware, updateState, factoryName)`.
- `factoryName` = name matches `^<product_name>( \d+)?$`.
- [ ] **Step 1: Failing tests** `Living room has 10 lights`, `rooms light counts sum to 40`, `switches include 12 wall modules and 2 dials`, `module 11 is dual rocker`, `program name mismatches are 4` (Hallway Kids, Master Bedroom Middle, Master Bedroom Bed, Hallway Master Bedroom), `Hue white lamp 1 has connectivity issue`, `factory names count is 19`, `hallway motion area has 4 sensor lights and sensitivity 2 of 4`, `apply update event renames device`, `apply delete event removes resource`.
- [ ] **Step 2:** Implement. **Step 3:** PASS. **Step 4:** Commit.

### Task 9: Switch programs

**Files:** Create `lib/core/programs/switch_program.dart`, `lib/core/programs/scene_match.dart`; Test `test/core/switch_program_test.dart`.

**Interfaces:**
- Produces: `class ButtonCell { String event; String summary; String? targetName; bool editable; }`; `List<ButtonCell> cellsFor(SwitchRow s, Home h)` (events in order `on_short_release`, `on_long_press`, rotary `on_dim_on`); summaries: `time_based_extended` → `Time scenes · <target>`, `recall_single_extended`/`recall_single` → `<scene> · <target>`, `scene_cycle_extended` → `Scene cycle · <target>`, action `all_off` → `All off`, bridge_home target → `Whole home`, unknown → `Set in the Hue app` with `editable: false`.
- `class SceneMatch { Map<String, String> mapped; List<String> unmatchedNames; }`; `SceneMatch matchScenes(Iterable<String> sceneIds, String targetGroupId, Home h)` by exact name.
- `class PasteResult { Map<String, dynamic> configuration; List<String> unmatchedScenes; String? incompatibleReason; bool createsProgram; }`; `PasteResult pasteProgram({required SwitchRow source, required SwitchRow target, required Home h, String? retargetGroupId, Map<String, String> sceneOverrides = const {}})`: same model and mode required; remaps button/rotary ids by `control_id`; replaces `device`; when `retargetGroupId` set, rewrites `where` groups equal to the source's room and maps scenes.
- `Map<String, dynamic> setEvent(Map<String, dynamic> configuration, String buttonId, String event, Map<String, dynamic> value)` for the cell editor and bulk edit.
- [ ] **Step 1: Failing tests** `dial button 1 summary is Time scenes · Living Kitchen`, `dial button 4 targets Whole home`, `paste Hallway Entrance onto module 10 retargeted to Kids bedroom matches 5 of 5`, `paste remaps button ids and device`, `paste onto dual rocker is incompatible`, `paste onto switch without program creates new instance`, `unknown action is preserved on copy`, `scene override resolves unmatched`, `setEvent replaces only that event`.
- [ ] **Step 2:** Implement. **Step 3:** PASS. **Step 4:** Commit.

### Task 10: Motion programs

**Files:** Create `lib/core/programs/motion_program.dart`; Test `test/core/motion_program_test.dart`.

**Interfaces:**
- Produces: `class MotionSlot { String start; String onMotion; Duration noMotionAfter; String afterAction; }`; `List<MotionSlot> slotsFor(MotionArea a, Home h)`; `Map<String, dynamic> setSlot(Map<String, dynamic> configuration, int index, {String? sceneId, bool? doNothing, Duration? after})`; `Map<String, dynamic> addSlot(...)`, `removeSlot(...)`; `PasteResult copyMotionProgram({required MotionArea from, required MotionArea to, required Home h, Map<String, String> sceneOverrides})`; `Map<String, dynamic> settingsBody({bool? enabled, int? sensitivity, String? algorithmMode})` (body for `convenience_area_motion`).
- [ ] **Step 1: Failing tests** `hallway has 7 slots`, `23:30 slot does nothing`, `no-motion timeout is 3 minutes then all off`, `setSlot changes scene of 17:00 slot only`, `copy to an area in Kids bedroom reports 6 unmatched Motion scenes`, `settingsBody sensitivity 3`.
- [ ] **Step 2:** Implement. **Step 3:** PASS. **Step 4:** Commit.

### Task 11: Change sets, apply, undo history

**Files:** Create `lib/core/changes/change_set.dart`, `lib/core/changes/undo_history.dart`; Test `test/core/change_set_test.dart`.

**Interfaces:**
- Produces: `sealed class Change { String summary; }` — `RenameDevice(deviceId, newName, {String? programId})` (also renames the program), `MoveToRoom(deviceIds, roomId)`, `SetZoneMembership(lightIds, zoneId, bool member)`, `WriteProgram(programId?, configuration, {scriptId, name})`, `UpdateMotionSettings(convenienceId, body)`, `CreateGroup(type, name)`, `RenameGroup(...)`; `class ChangeSet extends ChangeNotifier { List<Change> pending; void add(Change c); void discard(); Future<ApplyResult> apply(GuardedBridge b, Home h, UndoHistory u); }`; `class ApplyResult { List<String> written; List<String> failed; String? undoEntryId; String? staleReason; }`; `class UndoHistory { UndoHistory(String dir); Future<String> record(List<Map<String, dynamic>> before, String summary); Future<List<UndoEntry>> list(); Future<List<String>> undo(String id, Bridge b); }` (undo = `planRestore(entry.before, live, onlyIds)` + `applyRestore`; created resources stored as `{"_created": "<type>/<id>"}` so undo deletes them).
- Stale check: `apply` compares each target's live JSON with the `Home` it was edited from; any difference in restorable fields → `staleReason`, nothing written.
- [ ] **Step 1: Failing tests** `rename writes device and program names`, `move writes target room children`, `apply records undo before writing`, `undo restores renamed device`, `undo of a create deletes`, `partial failure reports written and failed ops`, `stale resource blocks apply`, `apply refused while writes disabled`.
- [ ] **Step 2:** Implement. **Step 3:** PASS. **Step 4:** Commit.

---

## Phase 3 — UI (matches the canvas)

### Task 12: App shell, theme, state, pairing

**Files:** Create `lib/main.dart`, `lib/ui/app_state.dart`, `lib/ui/theme.dart`, `lib/ui/shell.dart`, `lib/ui/pairing/pairing_screen.dart`, `lib/ui/common/{pending_bar.dart,writes_badge.dart,section_label.dart}`; Test `test/ui/shell_test.dart`, `test/ui/pairing_test.dart`.

**Interfaces:**
- Produces: `class AppState extends ChangeNotifier { AppState({required GuardedBridge bridge, required UndoHistory undo}); Home home; ChangeSet changes; Future<void> load(); void listen(); }` (event stream updates `home`). `main()` reads `--fake` (loads the fixture into `FakeBridge`, for demos) else the paired bridge from secure storage; no bridge → `PairingScreen` (mDNS discovery + manual IP + link-button wait via `BridgeDiscoveryRepo.firstContact`).
- Sidebar: CONFIGURE — Lights & rooms (40), Switches (14), Motion (1); HARDWARE — Devices (issue badge); footer bridge state. Header badge: "Read-only" / "Changes allowed · snapshot saved HH:MM" with a switch that calls `enableWrites()` after a confirm dialog.
- [ ] **Step 1: Failing widget tests** `sidebar shows counts from home`, `read-only badge until writes enabled`, `enabling writes asks for confirmation`, `pairing screen shows manual IP field`.
- [ ] **Step 2:** Implement. **Step 3:** PASS. **Step 4:** `flutter build macos` succeeds. **Step 5:** Commit.

### Task 13: Lights & rooms screen

**Files:** Create `lib/ui/lights/lights_screen.dart`; Test `test/ui/lights_test.dart`.

- Rooms/zones pane with counts; table of the selected group (Name, Room, Zones, Model, Blink). Inline rename (click name → text field, Enter saves and moves to next row) adds `RenameDevice`. Checkbox multi-select (Shift-click ranges) → dark bulk bar: Move to room ▾, Add to zone ▾, Rename in sequence… (base name + start number → one `RenameDevice` each), Clear. Pending bar: count + summaries, Discard, Review & apply (dialog listing changes → `apply`). Blink is disabled while writes are off.
- [ ] **Step 1: Failing widget tests** `living room lists 10 lights`, `inline rename adds pending change`, `move selected lights adds MoveToRoom`, `rename in sequence names Kitchen spot 1..3`, `apply shows result summary`.
- [ ] **Step 2:** Implement. **Step 3:** PASS. **Step 4:** Commit.

### Task 14: Switches screen

**Files:** Create `lib/ui/switches/{switches_screen.dart,cell_editor.dart,paste_panel.dart}`; Test `test/ui/switches_test.dart`.

- Tables grouped by model (Tap dial: Button 1–4 + Dial; Wall switch module: Mode, Rocker 1, Rocker 2; other models read-only). Name mismatch banner + "Fix names" (adds `RenameDevice` with program rename for each). Copy (row menu / ⌘C), select targets, Paste (⌘V) → paste panel: target room per switch (switch's room / same as source), scene list with found / pick replacement, skipped incompatible switches, "Apply to N switches" → `WriteProgram` per target. Cell click → editor panel: action type (time scenes, single scene, scene cycle, all off), target group, scenes and times. Header click with rows selected → bulk set (same target rule: each row keeps its group).
- [ ] **Step 1: Failing widget tests** `shows 2 dials and 12 wall modules`, `mismatch banner shows 4`, `paste panel lists 5 matched scenes for Kids bedroom`, `dual rocker is skipped in paste`, `apply paste adds 2 WriteProgram changes`, `unknown action cell is not editable`.
- [ ] **Step 2:** Implement. **Step 3:** PASS. **Step 4:** Commit.

### Task 15: Motion screen

**Files:** Create `lib/ui/motion/motion_screen.dart`; Test `test/ui/motion_test.dart`.

- Area list; settings cards (on/off, sensitivity slider 0..max, detection style); sensor-light chips (read-only, "Change in the Hue app"); 24-hour band; slot table with scene picker, timeout, after-action; add/remove slot; Copy to another area (paste panel reused, unmatched scenes listed). Changes become `UpdateMotionSettings` / `WriteProgram`.
- [ ] **Step 1: Failing widget tests** `shows hallway area with 7 slots`, `sensitivity change adds UpdateMotionSettings`, `slot scene change adds WriteProgram`.
- [ ] **Step 2:** Implement. **Step 3:** PASS. **Step 4:** Commit.

### Task 16: Devices screen

**Files:** Create `lib/ui/devices/devices_screen.dart`; Test `test/ui/devices_test.dart`.

- Sortable table, problems first; chips: Problems first, Connection issues, Battery, Updates, Factory names; search; side panel for selection with tip text for connection issues, Rename, Show in Lights, "Remove from bridge…" (confirm dialog: "Can't be undone. You would have to pair the light again with the Hue app.").
- [ ] **Step 1: Failing widget tests** `unreachable lamp is first`, `battery chip shows 14`, `factory names chip shows 19`, `remove asks for confirmation with cannot-be-undone text`.
- [ ] **Step 2:** Implement. **Step 3:** PASS. **Step 4:** Commit.

### Task 17: Undo history panel and README

**Files:** Create `lib/ui/common/undo_panel.dart`, `README.md`, `LICENSE` (MIT); Test `test/ui/undo_panel_test.dart`.

- Undo history dialog from the header: entries newest first with summary and time, Undo button per entry → result summary. README: what it is, "works with Philips Hue" wording only, local-only, read-only by default, Home Assistant rename note, `--fake` demo mode, restore CLI usage.
- [ ] **Step 1: Failing widget test** `undo panel lists entries and undoes one`.
- [ ] **Step 2:** Implement. **Step 3:** PASS; full `flutter test` PASS; `flutter analyze` clean; `flutter build macos --release` succeeds. **Step 4:** Commit.

### Task 18: Live check (read-only now; writes GATED)

- [ ] **Step 1 (allowed):** run the app against the live bridge, read-only. Check every screen against the canvas and real data; the event stream updates names when changed in the Hue app.
- [ ] **Step 2 (GATED on Syky):** fresh snapshot; allow-list modules 10/11/12 and the hallway motion area; rename, paste, motion sensitivity; undo each; final `restore` dry run shows an empty plan.
- [ ] **Step 3 (GATED on Syky):** push `feat/local-only` to `syky27/dart_hue` and open the upstream PR; create `syky27/<app>` on GitHub and push `feat/v1`.
