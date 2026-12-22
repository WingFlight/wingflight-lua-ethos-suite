---
title: "Developer"
sidebar_label: "Developer"
sidebar_position: 50
documentation_status: draft
source: app/pages/developer_settings.lua
---

# Developer

> Draft scaffold. Extracted labels may be incomplete or out of order. Behaviour,
> displayed units, defaults and save effects require source review.

TODO: Explain what this page controls and when a pilot would use it.

## Where to find it

*System* → *Settings* → *Developer*

Available without a flight controller connection; the background task must be running. Hidden below the *Advanced* user level.

## Settings

| Setting | What it does |
| --- | --- |
| Debug logs | TODO: explain behaviour, displayed units, range and conditions. |
| Log MSP data | TODO: explain behaviour, displayed units, range and conditions. |
| Memory logs | TODO: explain behaviour, displayed units, range and conditions. |
| Simulated API version | TODO: explain behaviour, displayed units, range and conditions. |

## Notes

- If the settings file cannot be written, a *Save failed* dialog is shown and the page
  stays unsaved, so *Save* remains available for a second attempt (rotorflight-lua-ethos-suite
  Issue #2500).

TODO: Verify persistence, reboot behaviour, profile scope and any restrictions in
this page and its shared helpers. Codec defaults may be UI fallbacks rather than
firmware defaults; wire values may need scaling before display.

## Source

[Page implementation](../../../src/wfsuite/app/pages/developer_settings.lua). Menu conditions come from `app/menu_data.lua`.

*Scaffolded against WFSuite Ethos 2.3.1; content awaiting review.*
