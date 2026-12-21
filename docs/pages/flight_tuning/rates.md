---
title: "Rates"
sidebar_label: "Rates"
sidebar_position: 20
documentation_status: draft
source: app/pages/rates.lua
---

# Rates

> Draft scaffold. Extracted labels may be incomplete or out of order. Behaviour,
> displayed units, defaults and save effects require source review.

TODO: Explain what this page controls and when a pilot would use it.

## Where to find it

*Configuration* → *Flight Tuning* → *Rates*

Requires a running background task and a flight controller connection.

## Settings

| Setting | What it does |
| --- | --- |
| Rate % (Roll / Pitch / Yaw) | Full-stick rate as a percentage of 500 °/s (1-200, defaults 50 / 40 / 30). 100 % = 500 °/s. |
| Expo (Roll / Pitch / Yaw) | Shared cubic stick expo in percent (0-100, default 30), used by both the RATE curve and the throws. |

## Notes

- Save writes into the rate profile that is active when the write arrives. So Save first asks the flight
  controller which rate profile is active, and stops with nothing sent if it is not the one the page read
  (for example a switch the telemetry has not shown yet); the page then reads the active profile again.
  A write whose answer is lost is sent again only after the same check. The check narrows the window but
  cannot close it: a switch in the moment between the answer and the write still reaches the write.
  Without a rate profile telemetry sensor the page does not know which profile it read, so Save takes the one
  the flight controller names before writing, and a switch made between reading and Save is not caught.
- The range of each field is set by the firmware, not by the page: Rate % is 1-200 and
  Expo is 0-100 (`src/main/fc/rc_rates.h`). A value saved outside the range is cut to the
  limit at the next boot.

TODO: Verify persistence, reboot behaviour, profile scope and any restrictions in
this page and its shared helpers. Codec defaults may be UI fallbacks rather than
firmware defaults; wire values may need scaling before display.

## Source

[Page implementation](../../../src/wfsuite/app/pages/rates.lua). Menu conditions come from `app/menu_data.lua`.

*Scaffolded against WFSuite Ethos 2.3.1; content awaiting review.*
