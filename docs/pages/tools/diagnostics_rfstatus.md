---
title: "Status"
sidebar_label: "Status"
sidebar_position: 10
documentation_status: draft
source: app/pages/diagnostics_rfstatus.lua
---

# Status

> Draft scaffold. Extracted labels may be incomplete or out of order. Behaviour,
> displayed units, defaults and save effects require source review.

TODO: Explain what this page controls and when a pilot would use it.

## Where to find it

*System* → *Tools* → *Diagnostics* → *Status*

Open without a flight controller: memory, the RF module and MSP sensor state are shown from the radio, and the connection and API lines read "ERROR" (or "-") and "-". Read-only while the model is armed. The API line reads OK only on a live link whose MSP API version is supported. Hidden below the *Intermediate* user level.

## Settings

| Setting | What it does |
| --- | --- |
| TODO | Inspect the page and its helpers; automatic extraction found no controls. |

## Notes

TODO: Verify persistence, reboot behaviour, profile scope and any restrictions in
this page and its shared helpers. Codec defaults may be UI fallbacks rather than
firmware defaults; wire values may need scaling before display.

## Source

[Page implementation](../../../src/wfsuite/app/pages/diagnostics_rfstatus.lua). Menu conditions come from `app/menu_data.lua`.

*Scaffolded against WFSuite Ethos 2.3.1; content awaiting review.*
