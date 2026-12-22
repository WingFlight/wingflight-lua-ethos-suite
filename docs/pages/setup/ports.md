---
title: "Ports"
sidebar_label: "Ports"
sidebar_position: 60
documentation_status: draft
source: app/pages/ports.lua
---

# Ports

> Draft scaffold. Extracted labels may be incomplete or out of order. Behaviour,
> displayed units, defaults and save effects require source review.

TODO: Explain what this page controls and when a pilot would use it.

## Where to find it

*Configuration* → *Setup* → *Ports*

Requires a running background task and a flight controller connection. Hidden below the *Intermediate* user level.

## Settings

| Setting | What it does |
| --- | --- |
| Load error: | TODO: explain behaviour, displayed units, range and conditions. |
| Loading serial ports... | TODO: explain behaviour, displayed units, range and conditions. |
| Save error: | TODO: explain behaviour, displayed units, range and conditions. |
| Saved; written to flash on disarm | Shown after saving while armed: the port settings were sent, but the flight controller refuses the EEPROM write while armed and commits them when you disarm. Not an error. |
| No serial ports reported by FC. | TODO: explain behaviour, displayed units, range and conditions. |

## Port functions

Each port's function dropdown lists the same functions as the Configurator's
Ports tab, in the same groups and with the same "Group: Item" labels:

| Group | Functions |
| --- | --- |
| Core | Disabled, MSP, GPS, Blackbox |
| Receivers, in failover order | Receiver: Primary, Receiver: Backup 1, Receiver: Backup 2 |
| Telemetry to the radio | Telemetry: SmartPort, Telemetry: iBus, Telemetry: HoTT (FrSky, MAVLink and LTM only show on a port already set to them) |
| ESC links | ESC: Telemetry, ESC: SRXL2 |
| Buses the flight controller hosts | Bus: S.BUS Output, Bus: F.BUS Master, Bus: S.PORT Master, Bus: CRSF Sensors |

A function that another port already holds is greyed out. *Receiver: Backup 2*
(the second backup receiver, PR #277) needs MSP API 22.15 or later;
*Bus: CRSF Sensors* needs 22.10 or later. The backup receivers take over when
the primary receiver's signal is lost, backup 1 first; see the *Rx Backup*
diagnostics page.

## Notes

- A *Save* or *Reload* confirmation that is still on screen when you leave the
  page (Back, or closing the tool) is closed with the page, rather than staying
  up over the next screen with an OK button that no longer does anything.
- Building the list of functions each port can take no longer runs over Ethos's
  per-callback instruction limit ("Max instructions count reached"). It
  checked every function against every other port one bit at a time, which
  measured ~32,000 instructions with four serial ports and ~324,000 with
  twelve, all in the one wakeup that draws the page; it now costs ~3,400 and
  ~12,000. The choices offered are unchanged. Measured off-device with
  `bin/perf/measure_app_instructions.lua`.
- Changes are written to the flight controller EEPROM upon Save. Afterwards the page reads the
  ports back, so the rows show what the flight controller holds, not what was sent
  (Issue #2497 in rotorflight-lua-ethos-suite). Two consequences of that read-back:
  the reboot now waits for the answer, and a board that answers with no ports leaves
  the rows as they were sent. If the board stays silent the MSP queue retries five
  times at 0.8 s before the page gives up and reboots anyway, so the save dialog can
  stay up for about four seconds longer than before on a bad link.

TODO: Verify persistence, reboot behaviour, profile scope and any restrictions in
this page and its shared helpers. Codec defaults may be UI fallbacks rather than
firmware defaults; wire values may need scaling before display.

## Source

[Page implementation](../../../src/wfsuite/app/pages/ports.lua). Menu conditions come from `app/menu_data.lua`.

*Scaffolded against WFSuite Ethos 2.3.1; content awaiting review.*
