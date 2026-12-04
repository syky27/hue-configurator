# Try a switch (planned, not built)

## What and why

On Switches, a **Try** panel for one switch lets the owner do everything they
could do with the real switch: press, hold, hold to dim, turn the dial, flip a
rocker, and press a cycle button again and again. The app does what each would
do right now, so a program can be checked without walking to the switch.

## Every gesture, per switch type

| Switch | Gestures in the Try panel | Program events used |
|---|---|---|
| Tap dial | Buttons 1–4: **Press**, **Hold**. Dial: **Turn right / Turn left** (one step per click; drag for more), **Turn to minimum** | `on_short_release`, `on_long_press`; dial `on_dim_on`, dimming, `on_dim_off` |
| Dimmer switch | On, Brighter, Dimmer, Off/Hue: **Press**, **Hold** (Brighter/Dimmer: keeps dimming while the mouse is held) | `on_short_release`, `on_long_press` / `on_repeat` |
| Smart button | **Press**, **Hold** (keeps dimming while held when set to dim) | `on_short_release`, `on_long_press` / `on_repeat` |
| Wall module, rocker | **Flip** each rocker (a flip is a press) | `on_short_release` |
| Wall module, push button | **Press**, **Hold** (keeps dimming while held when set to dim) | `on_short_release`, `on_long_press` / `on_repeat` |

Holding works like the real switch: mouse down on **Hold** starts it; a
long-press action fires once after 0.8 s; a dim action repeats every 0.8 s until
mouse up (the bridge's `repeat_interval`, 800 ms in the fixture).

**Pretend time:** a time field (default: now) so "Scenes by time of day" can be
tried for any slot, e.g. what Button 1 does at 22:30.

## What each action does

- Scenes by time of day: the slot whose start is the latest one not after the
  (pretend) time → `PUT scene {recall: {action: active}}`; with `with_off` and
  lights on → off instead.
- One scene → recall it.
- Cycle through scenes: the panel keeps its own step counter, so pressing again
  walks through the cycle (starting at step 1 each time the panel opens).
- Toggle / last on (`recall_single: last_on`): lights on → off; off →
  `PUT grouped_light {on: {on: true}}` (the bridge restores the last state).
- All off → `PUT grouped_light {on: {on: false}}`.
- Brighter / Dimmer, and turning the dial → `PUT grouped_light {dimming_delta: {action: up|down, brightness_delta: N}}`
  (dial: N per step; hold: N per repeat). Turning right while off runs
  `on_dim_on` first; turning to minimum runs `on_dim_off`.
- An event the app cannot read: its gesture is disabled with "Set in the Hue app".
- An event with nothing set: its gesture is disabled with "Not set".

## Limits (say them in the panel)

- The bridge API cannot fake a button event, so the switch's own program does
  not run; the app works out the action and performs it.
- The bridge's own cycle position does not move; the panel counts its own steps.
- "On or off right now" is read from the app's live view of the lights.
- It changes real lights: only with **Allow changes** on, after a confirmation
  the first time in a session, and it is not in undo history (a light state,
  not a setting).

## How

1. Core, `lib/core/programs/try_switch.dart`:
   - `enum Gesture { press, holdStart, holdRepeat, holdEnd, turnRight, turnLeft, turnToMinimum }`
   - `List<Op> tryOps(SwitchRow r, String resourceId, Gesture g, Home h, {required DateTime at, int cycleStep = 0})`
     using the existing decoding in `switch_program.dart` (`specFromValue`,
     `holdValue`, the target group from `where`).
2. `GuardedBridge.tryLights(List<Op>)`: allows only `scene` recall and
   `grouped_light` puts, blocked while writes are off, not recorded in undo.
3. UI: a **Try…** button per switch row opens a side panel drawn like the
   switch (buttons and dial for its model), with the gestures above, the
   pretend-time field and a line under each gesture saying what it will do
   ("Recalls Evening in Living Kitchen").
4. Tests (FakeBridge + fixture): one per action kind and gesture: time slots at
   06:59 vs 07:00 and a pretend 22:30; with_off with lights on vs off; cycle steps
   1→2→3→1; hold once vs repeat (3 repeats → 3 dim ops); dial right while off
   runs `on_dim_on` then dims; turn to minimum runs `on_dim_off`; rocker flip;
   unreadable and unset events are disabled; nothing written while read-only.
5. Live check (needs the owner's go): Kitchen dial: press, hold and turn.
