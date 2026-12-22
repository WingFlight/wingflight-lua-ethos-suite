---
title: "Inflight"
sidebar_label: "Inflight"
sidebar_position: 30
documentation_status: draft
source: app/pages/settings_activelook_inflight.lua
---

# Inflight

> Draft scaffold. Extracted labels may be incomplete or out of order. Behaviour,
> displayed units, defaults and save effects require source review.

TODO: Explain what this page controls and when a pilot would use it.

## Where to find it

*System* → *Settings* → *ActiveLook* → *Inflight*

Available without a flight controller connection; the background task must be running. Hidden below the *Intermediate* user level.

## Settings

| Setting | What it does |
| --- | --- |
| TODO | Inspect the page and its helpers; automatic extraction found no controls. |
| Fuel icon | Shows a 28x28 fuel indicator at the bottom left during Inflight. Off by default. Uses the existing Smart Fuel value directly, without adding the reserve back. IDs 02-06 represent the nearest 0/25/50/75/100% level. Hidden without a fuel reading and while an alert overlay is shown (see [Alerts](settings_activelook_alerts.md)). |

## Notes

TODO: Verify persistence, reboot behaviour, profile scope and any restrictions in
this page and its shared helpers. Codec defaults may be UI fallbacks rather than
firmware defaults; wire values may need scaling before display.

## Source

[Page implementation](../../../src/wfsuite/app/pages/settings_activelook_inflight.lua). Menu conditions come from `app/menu_data.lua`.

*Scaffolded against WFSuite Ethos 2.3.1; content awaiting review.*
