# Try a button (planned, not built)

## What and why

On Switches, a **Try** control on a button cell does what pressing (or holding)
that button would do right now, so the owner can check a program without
walking to the switch.

## Limits (say them in the UI)

- The bridge API cannot fake a button event, so the button's program on the
  bridge does not run. The app works out the action and performs it itself.
- A "Cycle through scenes" button does not move on to its next step, because the
  bridge keeps that position. Try shows the first step.
- The app decides "toggle" from the room's current state, not the bridge.
- It changes real lights: only with **Allow changes** on, after a confirmation
  the first time in a session, and it cannot be undone from undo history.

## How

1. Core, `lib/core/programs/try_button.dart`:
   `List<Op> tryOps(SwitchRow r, String resourceId, String event, Home h, DateTime now)`.
   Uses the existing decoding (`specFromValue`, `summarize` in
   `switch_program.dart`) and maps each action to light writes:
   - scenes by time of day: the slot whose start is the latest one not after `now` → `PUT scene {recall: {action: active}}`
   - one scene, or the first step of a cycle → the same recall
   - toggle / with_off: if any light in the target group is on → `PUT grouped_light {on: {on: false}}`, otherwise recall as above
   - all off → `PUT grouped_light {on: {on: false}}`
   - brighter / dimmer → `PUT grouped_light {dimming_delta: {action: up|down, brightness_delta: 20}}`
   - an action the app cannot read: no Try, and say "Set in the Hue app"
2. `GuardedBridge`: a `tryLights(List<Op>)` path that only allows `scene` recall
   and `grouped_light` puts, is blocked while writes are off, and is not
   recorded in undo (a light state, not a setting).
3. UI, `switches_screen.dart` / `cell_editor.dart`: a **Try** button in the cell
   editor (Press, and Hold when the switch can hold), and the line
   "Does what this button would do now; the switch's own program does not run."
4. Tests: one per action kind against `FakeBridge` and the fixture's dials
   (time slots at 06:59 vs 07:00, toggle with lights on vs off, cycle uses step 1,
   unreadable action offers no Try, nothing written while read-only).
5. Live check (needs the owner's go): Try on the Kitchen dial's Button 1 shows
   the scene for the current time.
