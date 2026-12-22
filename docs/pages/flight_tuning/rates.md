---
title: "Rates"
sidebar_label: "Rates"
sidebar_position: 20
documentation_status: reviewed
source: app/pages/rates.lua
---

# Rates

Sets the active rate profile's throws, rate and shared expo. Throw sets the stick travel in DAMPED
and MANUAL (and the feed-forward match in RATE); Rate % sets the full-stick rotation rate in RATE;
Expo is one cubic stick shaping per axis shared by the throw and the rate.

## Where to find it

*Configuration* → *Flight Tuning* → *Rates*

Requires a running background task and a flight controller connection. The page reads
`MSP_RC_TUNING` and `MSP2_WING_BASE_MODE_CONFIG` / `MSP2_WING_SET_BASE_MODE_CONFIG`, plus the
Modes ranges to see whether RATE is assigned. Save is disabled while the model is armed, and the
firmware refuses the base-mode write then as well.

## Settings

| Setting | What it does |
| --- | --- |
| Throw (Roll / Pitch / Yaw) | Full-stick surface travel in DAMPED and MANUAL, as a percentage of the PASSTHROUGH throw (10-100, defaults 41 / 33 / 30). RATE takes its feed-forward from the same throw. |
| Rate % (Roll / Pitch / Yaw) | Full-stick rotation rate in RATE, as a percentage of 500 °/s (1-200, defaults 50 / 40 / 30). 100 % = 500 °/s. The full-stick value in °/s is shown below it. The whole row is hidden when RATE is not in use. |
| Full stick | Read-only full-stick rate in °/s that the Rate % values give: Rate % × 5. |
| Expo (Roll / Pitch / Yaw) | Shared cubic stick expo in percent (0-100, default 30), used by both the throw and the rate. |

## Notes

- RATE is in use when `Rate default` is on, when the flight controller reports RATE as currently
  flown, or when the Modes page has a RATE range (box 66), directly or linked. Otherwise the Rate
  and Full stick rows are not shown.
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
[`lib/msp_rc_tuning.lua`](../../../src/wfsuite/lib/msp_rc_tuning.lua),
[`lib/msp_base_mode_config.lua`](../../../src/wfsuite/lib/msp_base_mode_config.lua) and
[`lib/msp_mode_ranges.lua`](../../../src/wfsuite/lib/msp_mode_ranges.lua). Menu conditions come
from `app/menu_data.lua`.
