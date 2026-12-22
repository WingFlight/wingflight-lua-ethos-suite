---
title: "PIDs"
sidebar_label: "PIDs"
sidebar_position: 10
documentation_status: draft
source: app/pages/pids.lua
---

# PIDs

> Draft scaffold. Extracted labels may be incomplete or out of order. Behaviour,
> displayed units, defaults and save effects require source review.

TODO: Explain what this page controls and when a pilot would use it.

## Where to find it

*Configuration* → *Flight Tuning* → *PIDs*

Requires a running background task and a flight controller connection. Hidden below the *Intermediate* user level.

## Settings

| Setting | What it does |
| --- | --- |
| TODO | Inspect the page and its helpers; automatic extraction found no controls. |

## Notes

- F is the feed-forward match percent, 0–200 % (default 65); P, I, D and B are 0–1000. The firmware clamps F to 0–200.
- Save writes into the PID profile that is active when the write arrives. So Save first asks the flight
  controller which PID profile is active, and stops with nothing sent if it is not the one the page read
  (for example a switch the telemetry has not shown yet); the page then reads the active profile again.
  A write whose answer is lost is sent again only after the same check. The check narrows the window but
  cannot close it: a switch in the moment between the answer and the write still reaches the write.
  Without a PID profile telemetry sensor the page does not know which profile it read, so Save takes the one
  the flight controller names before writing, and a switch made between reading and Save is not caught.

TODO: Verify persistence, reboot behaviour, profile scope and any restrictions in
this page and its shared helpers. Codec defaults may be UI fallbacks rather than
firmware defaults; wire values may need scaling before display.

## Source

[Page implementation](../../../src/wfsuite/app/pages/pids.lua). Menu conditions come from `app/menu_data.lua`.

*Scaffolded against WFSuite Ethos 2.3.1; content awaiting review.*
