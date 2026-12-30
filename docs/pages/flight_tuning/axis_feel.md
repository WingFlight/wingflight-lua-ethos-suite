---
title: "Axis Feel"
sidebar_label: "Axis Feel"
sidebar_position: 31
documentation_status: reviewed
source: app/pages/axis_feel.lua
---

# Axis Feel

How freely each axis rotates in DAMPED. These are the
Configurator's *Axis feel* settings on its Profiles tab. *Gains*, the other page under *Flight Feel*,
sets how hard each axis pushes back.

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
| I-term stick limit (Roll / Pitch / Yaw) | The stick deflection beyond which the I-term stops building, 0-100 % (default 0, off). It has no effect in DAMPED or ANGLE. |
| DAMPED lock: Strength | How strongly DAMPED pulls the model back to its held attitude when the sticks are centred, with a capped surface correction, 0-100 % (default 0, off: plain DAMPED). Higher locks in more. Adjustment function 126 (*DAMPED Lock*) changes it in flight. |
| Lock in force | Read only. The strength the flight controller is using now, and the channel of the lock knob if there is one, for example *40% (CH 8)*. It is the strength before the reduction to a quarter that applies until flight is detected. Older firmware shows "-". |

Set leak, relax and deadband in Configurator. Saving here preserves them.

A knob mapped to adjustment 126 sets the strength directly: fully down is off, centre is 50% and fully up is 100%. It replaces the saved strength in every PID profile, even when that is 0, and does not change it. The saved strength applies when no knob is mapped, when the knob's channel also has a mode switch, a profile selector or a second lock knob on it, and until the channel is first received. On firmware 0.0.47 the knob uses the saved strength at centre and always reaches 100% at the top.

## Notes

- These settings belong to the active **PID profile**. The title shows the profile number, and the
  page reloads when the active PID profile changes. Save checks the active profile before writing.
- The DAMPED lock needs firmware that sends `MSP2_WING_BASE_MODE_CONFIG` payload version 5
  ([wingflight-firmware#324](https://github.com/WingFlight/wingflight-firmware/pull/324)). On older
  firmware the strength is greyed out and Save writes the older 9-byte payload.
- The PID profile also holds how fast the model turns at full stick (`damped_stick_rate`), which this page
  does not show. The [Tune Advisor](tune_advisor.md) measures and sets it, and Save here writes it back unchanged.
- The same MSP message carries the rate profile's throws, which are edited on [Rates](rates.md).
  Save writes them back unchanged. The flight controller clamps values and applies them at once, and
  Save commits them with `MSP_EEPROM_WRITE`.
- *Lock in force* is read every 2 seconds from `MSP2_WING_EFFECTIVE_PID_GAINS`, payload version 4. The knob's
  channel is read when the page loads.

## Source

[Page implementation](../../../src/wfsuite/app/pages/axis_feel.lua). Codec:
[`lib/msp_base_mode_config.lua`](../../../src/wfsuite/lib/msp_base_mode_config.lua). Menu conditions
come from `app/menu_data.lua`.
