---
title: "Throws"
sidebar_label: "Throws"
sidebar_position: 25
documentation_status: reviewed
source: app/pages/throws.lua
---

# Throws

Sets the stick throw and expo for the active rate profile. In DAMPED (the default base mode) the
stick moves the control surface by the throw, and expo shapes the response around centre. In RATE
the same throw sets the feed-forward match, so the two modes keep the same stick feel.

## Where to find it

*Configuration* → *Flight Tuning* → *Throws*

Requires a running background task and a flight controller connection. The page uses
`MSP2_WING_BASE_MODE_CONFIG` / `MSP2_WING_SET_BASE_MODE_CONFIG`; firmware without that message
shows a load error and cannot save the page. Save is disabled while the model is armed, and the
firmware refuses the write then as well.

## Settings

| Setting | What it does |
| --- | --- |
| Throw (Roll / Pitch / Yaw) | Stick throw in percent (10-100, defaults 41 / 33 / 30). The firmware clamps values to this range. |
| Expo (Roll / Pitch / Yaw) | Stick expo in percent (0-100, default 30): 0 is linear and higher softens the centre. |

## Notes

- The values belong to the active **rate profile**. The title shows `Throws #<profile>`, and the page
  reloads when the active rate profile changes. Save checks the active profile before writing, as the
  other profile-scoped pages do.
- Save writes all 16 base-mode settings back; the base-mode globals and the PID profile's axis
  settings are unchanged here and are edited on [Base Mode](base_mode.md).
- The flight controller applies the values immediately and Save commits them with `MSP_EEPROM_WRITE`.

## Source

[Page implementation](../../../src/wfsuite/app/pages/throws.lua). Codec:
[`lib/msp_base_mode_config.lua`](../../../src/wfsuite/lib/msp_base_mode_config.lua). Menu conditions
come from `app/menu_data.lua`.
