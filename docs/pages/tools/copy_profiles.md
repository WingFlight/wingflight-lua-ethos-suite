---
title: "Copy Profiles"
sidebar_label: "Copy Profiles"
sidebar_position: 10
documentation_status: draft
source: app/pages/copy_profiles.lua
---

# Copy Profiles

> Draft scaffold. Extracted labels may be incomplete or out of order. Behaviour,
> displayed units, defaults and save effects require source review.

TODO: Explain what this page controls and when a pilot would use it.

## Where to find it

*System* → *Tools* → *Copy Profiles*

Requires a running background task and a flight controller connection. Hidden below the *Intermediate* user level.

## Settings

| Setting | What it does |
| --- | --- |
| Profile Type | TODO: explain behaviour, displayed units, range and conditions. |
| Source Profile | TODO: explain behaviour, displayed units, range and conditions. |
| Dest. Profile | TODO: explain behaviour, displayed units, range and conditions. |

## Notes

- The Source and Dest. Profile lists offer the profiles the flight controller has for the chosen type: PID
  profiles or rate profiles. Save stays off until the flight controller has reported its counts, and while source
  and destination are the same profile. If the counts cannot be read, the page says so; Reload asks again.

TODO: Verify persistence, reboot behaviour, profile scope and any restrictions in
this page and its shared helpers. Codec defaults may be UI fallbacks rather than
firmware defaults; wire values may need scaling before display.

## Source

[Page implementation](../../../src/wfsuite/app/pages/copy_profiles.lua). Menu conditions come from `app/menu_data.lua`.

*Scaffolded against WFSuite Ethos 2.3.1; content awaiting review.*
