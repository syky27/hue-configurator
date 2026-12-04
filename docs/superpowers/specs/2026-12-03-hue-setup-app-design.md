# Hue setup app – design

Date: 2026-12-03 · Status: approved by Syky 2026-12-03 · Name: Hue Configurator (2026-12-04)

## Intent

An open-source Flutter desktop app for anyone with a Hue Bridge, built for **setting up** a Hue home, not for everyday light control.

The official mobile app makes setup slow tap-by-tap work. Syky's words: "configuring the dials is pain", "moving and renaming the lights", "there is nothing like copy to the other dial or make all switches configure at once".

The app wins when a 50-device home can be renamed, sorted into rooms and have its switches programmed in one sitting at a computer.

## Goals (v1)

1. **Switch and dial programming, in bulk.** See every switch's program in one table. Copy one switch's program onto one or many others. Edit several at once.
2. **Fast renaming and room moves.** Rename and move many lights and devices from one screen, without opening each one.
3. **A device health overview.** All devices in one list, with battery, connectivity and firmware state, so problems can be found and fixed.
4. **Motion areas (MotionAware), added 2026-12-03 at Syky's request.** Edit what happens on motion per time slot, the no-motion timeout, on/off, sensitivity and detection style; copy a motion program to another area. Creating areas and choosing sensor lights stay in the Hue app.

## Non-goals (v1)

- Everyday control (quick on/off, widgets, scene browsing for daily use). The official app and Home Assistant already cover this.
- Phone layouts. Flutter can build for phones later; v1 designs only for desktop.
- Web build. Browsers cannot reach the bridge (self-signed certificate, CORS).
- Creating MotionAware areas or changing which lights act as sensors (Hue app; it runs a guided setup). Classic Hue motion sensor (battery device) programs: none on Syky's bridge to record, so they stay read-only in v1.
- Entertainment areas, Sonos, Matter, geofencing, schedules and automations. (Scene editing was added on 2026-12-04, see Configure → Scenes.)
- Remote (cloud) access. Local network only.
- Adding new lights to the bridge (Zigbee pairing / touchlink). Use the official app for that.

## Anti-goals (a failure even if it works)

- **Breaking switches in someone's house.** A wrong bulk write could leave many switches dead at night. Every write must be previewed and undoable (see Safety).
- **Writing programs the official app cannot show or edit.** Users will keep the official app. Programs written by this app must be in the same format the official app writes.
- **Becoming another tap-heavy app.** If a common task needs one dialog per item, the design has failed.

## Constraints

- **Trademark.** Name: **Hue Configurator**, per Hue developer terms 8.1(xi)(B) ("Hue" + purely descriptive words, never one unitary word). No Hue/Philips/Signify logo or graphics anywhere (icon included). "works with Philips Hue" / "for Philips Hue" only in that exact wording. The app and README state it is not a Signify product (8.3(i)). Signify decides what counts as a unitary mark.
- **Native desktop only:** macOS, Windows, Linux.
- **Hosting:** the app is open source on GitHub under Syky's account `syky27`. Every push and pull request needs Syky's explicit go-ahead at the time.
- **Screen designs:** Claude Design canvas "Hue Setup App Screens" (private to Syky): https://claude.ai/artifact/CVdfBzc9kZZ4vURBL8zfBs
- **Bridge API:** Hue local API v2 (CLIP v2), including its live event stream. The old v1 API is being phased out.
- **Bridge credentials** stay on the user's machine (OS keychain or equivalent). Never logged or shown.
- **Home Assistant users:** renaming on the bridge can change names shown in Home Assistant (entity IDs stay). Mention this in the README; nothing to build.

## Approaches considered

- **A. Flutter desktop on [dart_hue](https://pub.dev/packages/dart_hue) 3.0.1 — chosen by Syky.** The package handles bridge discovery, pairing, typed resources and the event stream. It represents a switch program's settings as a raw map, so the switch table's logic is ours anyway. Least code. Risk: one maintainer. If it stalls, replace the client layer with direct HTTP; that layer must be thin enough for that.
  - **Finding (2026-12-03):** dart_hue's `HueHttpRepo` retries every request through the Philips cloud after a 1-second local timeout. That breaks "local network only". Decision (Syky): fork to [syky27/dart_hue](https://github.com/syky27/dart_hue) and add an opt-in local-only flag (default off, so existing users see no change) suitable for a pull request upstream. The app depends on the fork until the PR is merged. dart_hue has no live event stream; the app reads the bridge's event stream itself.
- **B. Flutter with our own bridge client.** Full control, no dependency, but weeks of plumbing (discovery, pairing, certificate handling, event stream) before the first screen.
- **C. Browser UI with a local helper process.** Solves browser access to the bridge but drops Flutter. Ruled out.

## What the bridge gives us (verified on Syky's bridge, sw 6.6.2071632000)

- 55 devices, 40 lights, 6 rooms, 3 zones, 50 scenes, 14 switch programs (12 wall switch modules, 2 tap dials).
- A **switch program** is a `behavior_instance` of the bridge script "Hue Accessories". Its `configuration` holds `device`, `model_id`, `buttons` (and `rotaries` for dials), keyed by the switch's own button/rotary resource IDs.
- Per button, events seen: `on_short_release`, `on_long_press`; per dial rotary: `on_dim_on`, `on_dim_off`. Action types seen: `time_based_extended` (scene by time of day), `recall_single_extended`, `scene_cycle_extended`, `recall_single`, and plain actions such as `all_off`. Each button has a `where` target: a room, a zone or the whole home.
- Programs reference scenes by ID, and **scenes belong to one room or zone**. The default scenes share names across rooms (Nightlight, Read, Concentrate, Energize, Relax: about 9 rooms each).
- The script's configuration schema is only a reference (`config.json#`); the bridge does not publish the full schema. The app must model the program structure itself.
- Each program has its own name, separate from the switch's device name, and these drift apart (for example, device "Hallway Kids Switch" has program "Hue wall switch module 7").
- Copying a tap-dial program to another dial by remapping button/rotary IDs was done on 2026-12-03. The bridge reports it `running` with no error. **Syky confirmed** the official app shows and edits the copy correctly, so the raw-copy-with-ID-remap format is the format the app writes.

## Screens

The left sidebar has two entries: **Configure** (default) and **Devices**. The top bar shows the bridge name and connection state.

### Configure → Rooms & lights

A two-pane layout. On the left, rooms and zones with their light counts. On the right, a table of the selected room's lights (or "All lights").

```
Rooms            | Name ✎            | Room ▾        | Zones        | Type
All lights (40)  | Kitchen spot 1    | Kitchen       | Downstairs   | White amb.
Kitchen (6)      | Kitchen spot 2    | Kitchen       | Downstairs   | White amb.
Living (8)       | Hue bulb 17       | (none)        |              | Colour
...              | ☑ ☑ multi-select → [Move to room ▾] [Add to zone ▾]
```

- **Inline rename:** click a name, type, Enter moves to the next row. Renaming a light renames its device.
- **Multi-select** (click, Shift-click, Cmd/Ctrl-click) and then "Move to room" or "Add to/remove from zone". Drag rows onto a room in the left pane does the same.
- **Identify:** a button on each row blinks the light.
- Create, rename and delete rooms and zones here.

### Configure → Switches

The core screen. One row per switch, one column per button event.

```
Switch               | Btn 1 press     | Btn 1 hold | Btn 2 press   | ... | Dial turn
Dial Living Room     | Time scenes ⓘ  | All off    | Scene cycle   |     | Dim Living
Dial Switch Kitchen  | Time scenes ⓘ  | All off    | Scene cycle   |     | Dim Kitchen
Hallway Kids Switch  | Toggle Kids    | –          |               |     |
☑ Wall module 10     | Toggle ?       | –          |               |     |
```

- Each cell shows a short summary of the action and its target room or zone. Clicking a cell opens an editor panel on the right for that one button event (action type, target, scenes, time slots).
- Rows are grouped by switch model. A wall switch module, a tap dial and a dimmer switch have different buttons, so their columns differ.
- **Editable models in v1 (Claude's call):** wall switch module and tap dial, the two models with recorded examples. Other models are listed read-only ("Edit in the Hue app"). A wall switch module's mode (single rocker, double rocker, push button) is shown but not changed in v1. Copy and paste requires the same model *and* the same mode.
- **Switches without a program (Claude's call):** pasting or bulk-editing onto a switch with no program creates a new `behavior_instance` of the "Hue Accessories" script. In that case undo means deleting it. A newly added switch is the most common reason to program one, so this stays in v1.
- **Copy and paste:** copy a row, select one or more rows of the same model, paste. Before writing, a dialog asks for the **target room or zone** of each pasted row: keep the same one as the source, or pick another. When the room changes, scenes are matched by name in the new room ("Relax" becomes the new room's "Relax"). Any that can't be matched are listed, and the paste can't be confirmed until they're resolved.
- **Unmatched scenes (Claude's call):** the user picks an existing scene in the target room or "no scene". The app never creates scenes (scene editing is a non-goal).
- **Bulk edit:** select several rows, click a column header, and set that event for all selected rows at once. **Target rule (Claude's call, same as paste):** each row keeps its current room or zone, and scenes are matched by name in that room. Unmatched scenes are resolved per row before confirming.
- Renaming a switch here renames both the device and its program, so the two names stay in sync. A "Fix names" action offers to sync existing mismatches.

### Configure → Motion

Left: the list of motion areas (Syky's bridge has one, "Hallway MotionAware area", 4 sensor lights). Right: the selected area.

- **Settings:** on/off, sensitivity 0–`sensitivity_max` (4 on Syky's bridge), detection style (`mimic_pir` "Like PIR" / `mimic_radar` "Like radar"). These live on the area's `convenience_area_motion` service.
- **Sensor lights:** shown read-only, with "Change in the Hue app".
- **When motion is detected:** a 24-hour band plus a table of time slots: start time, scene on motion (or "Do nothing"), no-motion timeout, action after timeout (e.g. all off). This is a `behavior_instance` of the "Hue Accessories" script with `configuration.source` = the motion area and `configuration.motion.when.timeslots[]`. Editing reuses the switch editor's scene and room pickers.
- **Copy to another area:** same rules as switch paste (scenes matched by name in the target room, unmatched resolved before confirming).
- Whether the bridge accepts writes to the area settings is **unverified**. The first live write is tested on this one area with a fresh snapshot and the restore tool ready; if the bridge refuses, the settings become read-only.

### Configure → Scenes (added 2026-12-04, Syky)

Design: canvas artboards "Configure · Scenes" and "Configure · Scene editor".

- **List:** rooms and zones on the left; the group's scenes as cards with a colour strip; Edit, Copy to rooms…, + New scene.
- **Editor:** name; palette bar with "Spread over all / selected"; a table of the group's lights (on, brightness, colour or white, 5 gradient points for strips); multi-select and a side panel to set the selected lights at once; Save scene adds a pending change.
- **Capabilities are binding (Syky):** each light reports what it can do (`color` with gamut, `color_temperature.mirek_schema`, `dimming.min_dim_level`, `gradient.points_capable`). A light is never sent a colour it can't show: no `color`/`gradient` to lights without colour, no `color_temperature` to lights without it, values clamped to the reported range. The picker shows only what every selected light supports: colour wheel + Kelvin when all have colour, Kelvin only when any is white-only (range = the overlap), brightness only when any has neither.
- **Spreading a palette:** colour lights get the palette colours in turn, gradient strips get the palette across their points, white-only lights get the nearest colour temperature, brightness-only lights keep only brightness.
- **Copy to rooms:** same name, palette re-spread over the target room's lights; asks before replacing a same-named scene.
- **Try on lights:** sends the edited states to the real lights; only with “Allow changes” and only on click.
- Writes: new scene = POST `scene`, edit = PUT `scene` `actions`/`metadata`. Undo of a new scene deletes it (confirmed delete).

### Devices

A table of every device on the bridge: name, type and model, room, battery (where present), connectivity, firmware version and pending update.

- Sortable and filterable. Default sort puts problems first: offline, low battery, update available.
- Row actions: identify (blink), rename, start firmware update, remove from bridge (with confirmation).
- No configuration here. Programs and rooms are edited under Configure.

### First run

1. Discover bridges on the local network (the package's discovery), or enter an IP address.
2. Ask the user to press the bridge's link button, then pair.
3. Store the key in the OS keychain.
4. Open Configure.

## Safety

- **Preview before every write.** Any change touching more than one resource, and every switch program change, shows a summary of what will change before anything is sent to the bridge.
- **Undo.** Before each write, the app saves the current JSON of every resource it will modify to a local history folder. Undo restores from that copy. Keep the history across restarts.
- **Irreversible actions (Claude's call):** these get a confirmation instead of undo, and the confirmation says they can't be undone: removing a device (it would need re-pairing), firmware updates, and deleting a room or zone (this deletes its scenes, and a recreated room gets a new ID). Deleting a room or zone that switch programs point to is allowed, but the confirmation lists every affected program first.
- **Partial failure.** If a bulk write fails part-way, show exactly which items changed and which did not, and offer to undo the changed ones.
- **Live state.** The app keeps its view in sync through the bridge event stream, so edits made in the official app at the same time appear without a refresh. If a resource changed on the bridge after the user started editing it, warn before overwriting.

## Protecting Syky's house during development

There is one bridge, and it runs Syky's home. Syky's requirement: the house stays as it is now and can be reverted easily. "I want no fucking at my house."

- **Baseline snapshot.** The full bridge state (all 438 resources) was saved read-only on 2026-12-03 to `~/.config/hue-agentic/backups/2026-12-03-baseline/all-resources.json`, outside the repo and private (mode 600). It is the restore point.
- **Restore tool first.** The first thing built is a restore command. It compares the live bridge with a snapshot and writes back every changed switch program, name, and room or zone membership. It also deletes programs, rooms and zones the app created. It shows the diff and asks before writing. It must be tested by restoring after a deliberate change to a test switch before any other write feature is used on the live bridge.
- **Read-only by default.** The app refuses to write unless writing is switched on explicitly. During development, an allow-list restricts writes to resources Syky has approved. The starting list is the switches still named "Hue wall switch module 10/11/12" and nothing else.
- **Dev against copies.** Unit and widget tests run against a fake bridge built from sanitised copies of the snapshot. No test touches the live bridge.
- **Fresh snapshot before each live session.** Every live write session starts with a new snapshot.
- **Never touched by development, even with writing on:** removing devices, firmware updates, deleting rooms, zones or scenes, and anything about Home Assistant.

## Architecture (fixed parts)

- Flutter desktop app; dart_hue for bridge access, behind one thin client layer of our own so the package can be replaced.
- The switch program model is our own code: it reads and writes the raw `configuration` map and knows the structure listed above. Unknown action types are shown read-only ("Set in the Hue app") and preserved on write, never dropped.
- Tests use JSON recorded from a real bridge (sanitised: no keys, no IP addresses) as fixtures, and cover at least: program copy with ID remapping, scene matching by name, and the undo snapshot round trip.

## Left to the builder

- State management, folder layout and widget structure.
- The exact cell summaries and the editor panel's controls for each action type.
- Visual styling (follow platform conventions; light and dark mode).
- How undo history is stored and pruned.
- Distribution (GitHub releases, signing) – a later step, not part of v1 planning.
