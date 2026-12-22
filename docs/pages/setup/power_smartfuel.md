---
title: "SmartFuel"
sidebar_label: "SmartFuel"
sidebar_position: 40
documentation_status: draft
source: app/pages/power_smartfuel.lua
---

# SmartFuel

> Draft scaffold. Extracted labels may be incomplete or out of order. Behaviour,
> displayed units, defaults and save effects require source review.

TODO: Explain what this page controls and when a pilot would use it.

## Where to find it

*Configuration* → *Setup* → *Power* → *SmartFuel*

Requires a running background task and a flight controller connection. Hidden below the *Intermediate* user level.

## Settings

| Setting | What it does |
| --- | --- |
| Power Type | Auto, Electric or Nitro, stored on the transmitter per model. Picks the word in front of the SmartFuel percentage and low-fuel announcements: Electric says "Battery" and "Battery empty", Nitro says "Fuel" and "Low fuel". Auto counts the model as electric when the flight controller's battery config has a cell count or a pack capacity set, and as nitro when it has neither or none has been read yet. The dashboard uses the same rule. |
| Smart Fuel | TODO: explain behaviour, displayed units, range and conditions. |
| Voltage Drop Rate | TODO: explain behaviour, displayed units, range and conditions. |
| Charge Drop Rate | TODO: explain behaviour, displayed units, range and conditions. |
| Sag Gain | TODO: explain behaviour, displayed units, range and conditions. |

## Notes

- The model type is the one setting on this page that lives in the model's INI file; the tuning values go to the flight controller. If that file cannot be written, the save itself still goes through (the flight controller has the new model type) and a *Save failed* dialog follows once the saving dialog is closed, keeping the page dirty so the pilot can retry saving the preference (rotorflight-lua-ethos-suite Issue #2500).
- The *Smart Fuel* telemetry sensor in Ethos is sent at least every 2 seconds, also while the model is disarmed. After a disarm, while the estimate restarts, it holds its last value instead of showing as lost, and dashboard widgets retain their reading.
- A *Voltage Drop Rate* or *Charge Drop Rate* of 0 sets no limit: the estimate follows the voltage or the charge level as fast as it falls, on the radio's own estimate as on the flight controller.

TODO: Verify persistence, reboot behaviour, profile scope and any restrictions in
this page and its shared helpers. Codec defaults may be UI fallbacks rather than
firmware defaults; wire values may need scaling before display.

## Source

[Page implementation](../../../src/wfsuite/app/pages/power_smartfuel.lua). Menu conditions come from `app/menu_data.lua`.

*Scaffolded against WFSuite Ethos 2.3.1; content awaiting review.*
