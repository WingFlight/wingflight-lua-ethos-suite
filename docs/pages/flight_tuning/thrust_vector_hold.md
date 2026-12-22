---
title: "Att/Hdg Hold"
sidebar_label: "Att/Hdg Hold"
sidebar_position: 50
documentation_status: draft
source: app/pages/thrust_vector_hold.lua
---

# Att/Hdg Hold

> Draft scaffold. Extracted labels may be incomplete or out of order. Behaviour,
> displayed units, defaults and save effects require source review.

TODO: Explain what this page controls and when a pilot would use it.

## Where to find it

*Configuration* → *Flight Tuning* → *Thrust Vector* → *Att/Hdg Hold*

Requires a running background task and a flight controller connection. Hidden below the *Advanced* user level.

## Settings

| Setting | What it does |
| --- | --- |
| Att/Hdg Hold (Gain) | TODO: explain behaviour, displayed units, range and conditions. |
| Att/Hdg Hold (Deadband) | TODO: explain behaviour, displayed units, range and conditions. |
| Rate | TODO: explain behaviour, displayed units, range and conditions. |

## Notes

TODO: Verify persistence, reboot behaviour, profile scope and any restrictions in
this page and its shared helpers. Codec defaults may be UI fallbacks rather than
firmware defaults; wire values may need scaling before display.

## Source

[Page implementation](../../../src/wfsuite/app/pages/thrust_vector_hold.lua). Menu conditions come from `app/menu_data.lua`.

*Scaffolded against WFSuite Ethos 2.3.1; content awaiting review.*
