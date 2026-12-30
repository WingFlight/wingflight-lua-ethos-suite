---
title: "Rates"
sidebar_label: "Rates"
sidebar_position: 20
documentation_status: reviewed
source: app/pages/rates.lua
---

# Rates

Sets the active rate profile's throws, rate and shared expo. Throw sets the stick travel in DAMPED
and MANUAL (and the feed-forward match in RATE); Rate sets the full-stick rotation rate used by
RATE, ANGLE and the thrust vector loop; Expo is one cubic stick shaping per axis shared by the throw and the rate.

## Where to find it

*Configuration* → *Flight Tuning* → *Rates*

Requires a running background task and a flight controller connection. The page reads
`MSP_RC_TUNING` and `MSP2_WING_BASE_MODE_CONFIG` / `MSP2_WING_SET_BASE_MODE_CONFIG`. Save is disabled while the model is armed, and the
firmware refuses the base-mode write then as well.

## Settings

| Setting | What it does |
| --- | --- |
| Throw (Roll / Pitch / Yaw) | Full-stick surface travel in DAMPED and MANUAL, as a percentage of the PASSTHROUGH throw (10-100, defaults 41 / 33 / 30). RATE takes its feed-forward from the same throw. |
| Rate °/s (Roll / Pitch / Yaw) | Full-stick rotation rate (5-1000 °/s in steps of 5, defaults 250 / 200 / 150). It is what the stick commands in RATE and from a thrust vector gimbal, and the fastest ANGLE rolls or pitches the model. Stored as Rate %, where 100 % = 500 °/s. |
| Expo (Roll / Pitch / Yaw) | Shared cubic stick expo in percent (0-100, default 30), used by both the throw and the rate. |

## Notes

- The Rate row is always shown. Without RATE it has no effect on the surfaces in DAMPED and MANUAL,
  but ANGLE and the thrust vector loop still use it.
- Save writes into the rate profile that is active when the write arrives. So Save first asks the flight
  controller which rate profile is active, and stops with nothing sent if it is not the one the page read
  (for example a switch the telemetry has not shown yet); the page then reads the active profile again.
  A write whose answer is lost is sent again only after the same check. The check narrows the window but
  cannot close it: a switch in the moment between the answer and the write still reaches the write.
  Without a rate profile telemetry sensor the page does not know which profile it read, so Save takes the one
  the flight controller names before writing, and a switch made between reading and Save is not caught.
- Save writes all 10 base-mode settings back; the base-mode global and the PID profile's gyro
  authority and I-term stick limit are unchanged here and are edited on [Axis Feel](axis_feel.md).
- The range of each field is set by the firmware, not by the page: Throw is 10-100, Rate % is
  1-200 and Expo is 0-100 (`src/main/fc/rc_rates.h`). A value saved outside the range is cut to the
  limit at the next boot.

## Source

[Page implementation](../../../src/wfsuite/app/pages/rates.lua). Codecs:
[`lib/msp_rc_tuning.lua`](../../../src/wfsuite/lib/msp_rc_tuning.lua) and
[`lib/msp_base_mode_config.lua`](../../../src/wfsuite/lib/msp_base_mode_config.lua). Menu conditions come
from `app/menu_data.lua`.
