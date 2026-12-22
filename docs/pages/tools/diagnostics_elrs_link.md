---
title: "ELRS Telemetry"
sidebar_label: "ELRS Telemetry"
sidebar_position: 20
documentation_status: draft
source: app/pages/diagnostics_elrs_link.lua
---

# ELRS Telemetry

> Draft scaffold. Extracted labels may be incomplete or out of order. Behaviour,
> displayed units, defaults and save effects require source review.

TODO: Explain what this page controls and when a pilot would use it.

## Where to find it

*System* → *Tools* → *Diagnostics* → *ELRS Telemetry*

Requires a running background task and a flight controller connection. Hidden below the *Intermediate* user level.

## Settings

| Setting | What it does |
| --- | --- |
| TODO | Inspect the page and its helpers; automatic extraction found no controls. |

## Notes

- The *Wingflight* row shows the flight controller's telemetry mode, link rate and ratio, for example
  "custom, 500 Hz  1:4". The *ELRS Module* row shows the module's packet rate and telemetry ratio
  as the module names them, for example "D250(-104dBm)  Std (effective 1:128)"; the effective ratio
  is added when the module's label is not already 1:N. Both rows are in the installed language,
  apart from the module's own labels (rotorflight-lua-ethos-suite #2844).

TODO: Verify persistence, reboot behaviour, profile scope and any restrictions in
this page and its shared helpers. Codec defaults may be UI fallbacks rather than
firmware defaults; wire values may need scaling before display.

## Source

[Page implementation](../../../src/wfsuite/app/pages/diagnostics_elrs_link.lua). Menu conditions come from `app/menu_data.lua`.

*Scaffolded against WFSuite Ethos 2.3.1; content awaiting review.*
