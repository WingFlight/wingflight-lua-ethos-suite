---
title: "MSP Exp."
sidebar_label: "MSP Exp."
sidebar_position: 20
documentation_status: draft
source: app/pages/developer_msp_exp.lua
---

# MSP Exp.

> Draft scaffold. Extracted labels may be incomplete or out of order. Behaviour,
> displayed units, defaults and save effects require source review.

TODO: Explain what this page controls and when a pilot would use it.

## Where to find it

*System* → *Tools* → *Developer* → *MSP Exp.*

Requires a running background task and a flight controller connection. Hidden until *System* → *Settings* → *Developer* mode is active.

## Settings

| Setting | What it does |
| --- | --- |
| TODO | Inspect the page and its helpers; automatic extraction found no controls. |

## Notes

- Leaving the page, or closing the tool, while its progress dialog is up closes
  the dialog without writing to a screen Ethos has already stopped updating --
  the header refocus it would otherwise do afterwards is skipped.
- When a detected byte count cannot be written to the radio's settings, a *Save failed*
  dialog is shown without reopening the page, keeping the detected count in memory so
  reloading or saving can retry (rotorflight-lua-ethos-suite Issue #2500).

TODO: Verify persistence, reboot behaviour, profile scope and any restrictions in
this page and its shared helpers. Codec defaults may be UI fallbacks rather than
firmware defaults; wire values may need scaling before display.

## Source

[Page implementation](../../../src/wfsuite/app/pages/developer_msp_exp.lua). Menu conditions come from `app/menu_data.lua`.

*Scaffolded against WFSuite Ethos 2.3.1; content awaiting review.*
