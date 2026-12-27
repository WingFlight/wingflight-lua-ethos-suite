---
title: "Axis Feel"
sidebar_label: "Axis Feel"
sidebar_position: 31
documentation_status: reviewed
source: app/pages/axis_feel.lua
---

# Axis Feel

How freely each axis rotates in DAMPED, and when RATE stops holding against the stick. These are the
Configurator's *Axis feel* settings on its Profiles tab. *Gains*, the other page under *Flight Feel*,
sets how hard each axis pushes back.

This page used to be called *Base Mode*, when it also chose DAMPED or RATE as the mode flown with no
other mode switched on. That setting is gone: RATE is selected by the RATE switch on the Modes page.

## Where to find it

*Configuration* → *Flight Tuning* → *Flight Feel* → *Axis Feel*

Requires a running background task and a flight controller connection. The page uses
`MSP2_WING_BASE_MODE_CONFIG` / `MSP2_WING_SET_BASE_MODE_CONFIG`; firmware without that message
shows a load error and cannot save the page. Save is disabled while the model is armed, and the
firmware refuses the write then as well.

## Settings

| Setting | What it does |
| --- | --- |
| Gyro authority (Roll / Pitch / Yaw) | In DAMPED, caps how far the gyro may move the surfaces, as a percentage of full surface travel, 5-100 % (default 40). Lower lets the model rotate more freely with the gyro only damping; 100 leaves the damping uncapped. |
| DAMPED stick rate (Roll / Pitch / Yaw) | How fast the model turns on this axis at full stick in DAMPED, 0-2000 °/s (default 0, off: all rotation is damped). The gyro and the DAMPED lock leave a steady rotation with the stick alone up to this rate, less at part stick, and still damp gusts, faster rotation and rotation against the stick. It does not make the model turn at this rate. Read the steady rate at full stick from a log and start at about half of it: too high ignores gusts in the direction of the stick. |
| I-term stick limit (Roll / Pitch / Yaw) | In RATE, the stick deflection beyond which the I-term stops building, 0-100 % (default 0, off). It stops RATE winding up a hold against a large, deliberate stick input. |
| DAMPED lock: Strength | How strongly DAMPED pulls the model back to its held attitude when the sticks are centred, with a capped surface correction, 0-100 % (default 0, off: plain DAMPED). Higher locks in more. Adjustment function 126 (*DAMPED Lock*) changes it in flight. |

Set leak, relax and deadband in Configurator. Saving here preserves them. In continuous mode adjustment 126 spans from off to the saved strength without changing the profile, so at 0 it does nothing. On firmware 0.0.47 it uses the saved strength at centre and always reaches 100% at the top.

## Notes

- These settings belong to the active **PID profile**. The title shows the profile number, and the
  page reloads when the active PID profile changes. Save checks the active profile before writing.
- The DAMPED lock needs firmware that sends `MSP2_WING_BASE_MODE_CONFIG` payload version 5
  ([wingflight-firmware#324](https://github.com/WingFlight/wingflight-firmware/pull/324)). On older
  firmware the strength is greyed out and Save writes the older 9-byte payload.
- The DAMPED stick rate needs firmware newer than 0.0.47. On older firmware it is greyed out and Save
  leaves it out of the payload.
- The same MSP message carries the rate profile's throws, which are edited on [Rates](rates.md).
  Save writes them back unchanged. The flight controller clamps values and applies them at once, and
  Save commits them with `MSP_EEPROM_WRITE`.

## Source

[Page implementation](../../../src/wfsuite/app/pages/axis_feel.lua). Codec:
[`lib/msp_base_mode_config.lua`](../../../src/wfsuite/lib/msp_base_mode_config.lua). Menu conditions
come from `app/menu_data.lua`.
