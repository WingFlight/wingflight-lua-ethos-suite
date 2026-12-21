---
title: "Base Mode"
sidebar_label: "Base Mode"
sidebar_position: 35
documentation_status: reviewed
source: app/pages/base_mode.lua
---

# Base Mode

Configures how the aircraft flies with no MANUAL, PASSTHROUGH or leveling mode active: DAMPED or
RATE, the flap interlock that limits RATE to retracted flaps, and the per-axis damping of the active
PID profile.

## Where to find it

*Configuration* → *Flight Tuning* → *Base Mode*

Requires a running background task and a flight controller connection. The page uses
`MSP2_WING_BASE_MODE_CONFIG` / `MSP2_WING_SET_BASE_MODE_CONFIG`; firmware without that message
shows a load error and cannot save the page. Save is disabled while the model is armed, and the
firmware refuses the write then as well.

## Settings

| Setting | What it does |
| --- | --- |
| Rate default | Off (default): RATE when the RATE switch is on. On: RATE unless the RATE switch is on. |
| Flap channel | Auto (the input of the flap compensation mixer rule), CH 1 to CH 24, or None. None turns the flap interlock off. |
| Flap retracted | Flap channel position with the flaps up, -100 to 100 % (default -100). |
| Flap threshold | How far the flap channel must move from the retracted position to count as deployed, 1-100 % (default 10). |
| Gyro authority (Roll / Pitch / Yaw) | Cap on the gyro-only damping in DAMPED, 5-100 % (default 40). |
| I-term stick limit (Roll / Pitch / Yaw) | Stick deflection beyond which the I-term is limited, 0-100 % (default 0). |

## Notes

- While the flaps are deployed, RATE is blocked and the flight controller flies DAMPED.
- `flap_channel`, `flap_retracted` and `flap_threshold` are global settings; they do not change with a
  profile.
- `Gyro authority` and `I-term stick limit` belong to the active **PID profile**. The title shows
  `Base Mode #<profile>`, and the page reloads when the active PID profile changes. Save checks the
  active profile before writing.
- Save writes all 16 base-mode settings back; the rate profile's throws are edited on
  [Throws](throws.md). The flight controller clamps values and applies the axis settings immediately,
  and Save commits them with `MSP_EEPROM_WRITE`.

## Source

[Page implementation](../../../src/wfsuite/app/pages/base_mode.lua). Codec:
[`lib/msp_base_mode_config.lua`](../../../src/wfsuite/lib/msp_base_mode_config.lua). Menu conditions
come from `app/menu_data.lua`.
