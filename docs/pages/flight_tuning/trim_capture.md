---
title: "Trim Capture"
sidebar_label: "Trim Capture"
sidebar_position: 50
documentation_status: reviewed
source: app/pages/trim_capture.lua
---

# Trim Capture

Trim Capture tells the flight controller where your trimmed stick centre is, so ANGLE, ATT HOLD and
the GPS modes don't read the radio trim as a stick command. In flight you capture it with the
TRIM CAPTURE switch; that capture is kept until the flight controller restarts. Saved on the ground,
the trim is kept and used from every power-up. This page shows the saved trim and does the ground
save from the radio, without the switch.
See [Trim Capture](https://doc.wingflight.org/flight-modes/trim-capture/) in the Wingflight
documentation for the whole procedure.

Leave the radio trims where they are after a save: the radio trim still trims the surfaces, and the
saved trim only tells the flight controller where that trimmed centre is.

## Where to find it

*Configuration* → *Flight Tuning* → *Trim Capture*

Requires a running background task and a flight controller connection. Firmware without the Trim
Capture ground save shows "Needs newer firmware".

## Settings

The values are read-only; the Tool button changes them.

| Setting | What it does |
| --- | --- |
| Saved roll | Saved roll trim, in µs from the stick centre (*Stick Center* on the Receiver tab), shown as `+0 us` when none is saved. |
| Saved pitch | Saved pitch trim, as above. |
| Saved yaw | Saved yaw trim, as above. |
| In use | Which trim the flight controller uses now: *Saved trim*, *In-flight capture* (a capture made with the switch since the last restart, which replaces the saved trim until the next restart) or *None*. |

## Tool button

The Tool button offers *Save* and *Clear*. Both need the model disarmed.

- **Save** does the ground save, as the TRIM CAPTURE switch does when disarmed. Leave the radio trims
  where they are, let go of the sticks and press *Save*: "Saving trim. Keep the sticks still." shows while
  the flight controller measures the sticks for one second. The page then says "Trim saved" and shows the
  new values, and the radio says "Trim saved" if the *Trim capture* callout is on. If the save fails it
  says "Trim not saved", and nothing changes; armed, without a receiver link, in failsafe, with the CLI
  open, or with the trimmed position more than 30 % of the stick travel from centre it says "Trim
  capture unavailable" and keeps the previous trim. Either way the flight controller's reason follows
  on a second line, for example "Sticks did not stay still.", "Model was still moving." or "Sticks too
  far from centre. Check the trims.", as in AegisV2. Firmware from before the reason shows one longer
  message instead. Unlike the switch, the save works with the Configurator connected.
- **Clear** asks first, then removes the saved trim and any in-flight capture. Stabilized modes then
  read any radio trim as a stick command again, until you capture or save again.

## Notes

- The saved trim is stored in the flight controller's settings (`trim_capture_roll`, `trim_capture_pitch`,
  `trim_capture_yaw`); it does not belong to a PID or rate profile. Save and Clear write it at once; the
  page has no *Save* button of its own.
- The page reads the flight controller when it opens and on *Reload*, and polls only while a save runs.

## Source

[Page implementation](../../../src/wfsuite/app/pages/trim_capture.lua). Codec:
[`lib/msp_trim_capture.lua`](../../../src/wfsuite/lib/msp_trim_capture.lua), save result:
[`lib/trim_capture_save_wait.lua`](../../../src/wfsuite/lib/trim_capture_save_wait.lua). Menu conditions
come from `app/menu_data.lua`.
