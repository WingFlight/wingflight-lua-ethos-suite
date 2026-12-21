---
title: "Select Profile"
sidebar_label: "Select Profile"
sidebar_position: 20
documentation_status: draft
source: app/pages/profile_select.lua
---

# Select Profile

> Draft scaffold. Extracted labels may be incomplete or out of order. Behaviour,
> displayed units, defaults and save effects require source review.

TODO: Explain what this page controls and when a pilot would use it.

## Where to find it

*System* → *Tools* → *Select Profile*

Requires a running background task and a flight controller connection.

## Settings

| Setting | What it does |
| --- | --- |
| PID profile | TODO: explain behaviour, displayed units, range and conditions. |
| Rate Profile | TODO: explain behaviour, displayed units, range and conditions. |
| TV Profile | TODO: explain behaviour, displayed units, range and conditions. |

## Notes

- Save writes the rate, the PID and the Thrust Vector profile in that order. If the
  flight controller refuses one of the writes, a *Save failed* dialog is shown and the
  page stays unsaved, so *Save* remains available for a second attempt (rotorflight-lua-ethos-suite
  Issue #2498).

TODO: Verify persistence, reboot behaviour, profile scope and any restrictions in
this page and its shared helpers. Codec defaults may be UI fallbacks rather than
firmware defaults; wire values may need scaling before display.

## Source

[Page implementation](../../../src/wfsuite/app/pages/profile_select.lua). Menu conditions come from `app/menu_data.lua`.

*Scaffolded against WFSuite Ethos 2.3.1; content awaiting review.*
