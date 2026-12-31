---
title: "General"
sidebar_label: "General"
sidebar_position: 10
documentation_status: draft
source: app/pages/settings_general.lua
---

# General

> Draft scaffold. Extracted labels may be incomplete or out of order. Behaviour,
> displayed units, defaults and save effects require source review.

TODO: Explain what this page controls and when a pilot would use it.

## Where to find it

*System* → *Settings* → *General*

Available without a flight controller connection; the background task must be running.

## Settings

| Setting | What it does |
| --- | --- |
| *User level* | How much of the menu shows: *Beginner*, *Intermediate* or *Advanced*. Takes effect with *Save*, together with the other changes on this page. The same choice is on the [Info page](../info.md). |
| *Display* → *Tx Battery Options* | How the dashboard shows the radio's own battery. |
| *Display* → *Temperature Unit* | Celsius or Fahrenheit for temperatures on the dashboard. |
| *Display* → *Dashboard armed warning* | While the model is armed, the dashboard shows a red bar across the top with an "Armed" label. On by default. |
| *Developer* → *Developer mode* | Shows the developer tools. |
| *Safety Prompts* → *Save confirm* / *Reload confirm* | Ask before a page saves to or reloads from the flight controller. |
| *Integration* → *Telemetry logging* | Writes a CSV log of the telemetry of each flight to the SD card (`LOGS:/wfsuite/telemetry/`). This is not *Tools* → *Flight Log*, which has a switch of its own. On by default. Switched off when the radio starts, the suite does not load the logging task at all; switched off while it runs, logging stops at once and the task stays loaded until the radio is restarted. |
| *Integration* → *Sync model name* | Sets the Ethos model name to the flight controller's craft name. |
| *Integration* → *Battery profile on connect* | Offers the battery profile chooser on connect when more than one profile is set up. |

## Notes

- The suite starts on *Beginner* until a level is saved: on a new install, and after an update
  from a version without user levels too. A pilot who wants every page back chooses *Advanced*
  and saves (ported from rotorflight-lua-ethos-suite#2898).
- The user level only hides menu tiles. The dashboard toolbar's shortcuts still open their page
  at every level.
- If the settings file cannot be written, a *Save failed* dialog is shown and the page
  stays unsaved, so *Save* remains available for a second attempt (rotorflight-lua-ethos-suite
  Issue #2500).

TODO: Verify persistence, reboot behaviour, profile scope and any restrictions in
this page and its shared helpers. Codec defaults may be UI fallbacks rather than
firmware defaults; wire values may need scaling before display.

## Source

[Page implementation](../../../src/wfsuite/app/pages/settings_general.lua). Menu conditions come from `app/menu_data.lua`.

*Scaffolded against WFSuite Ethos 2.3.1; content awaiting review.*
