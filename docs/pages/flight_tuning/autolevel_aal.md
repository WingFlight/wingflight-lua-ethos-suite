---
title: "Adaptive Att Lock"
sidebar_label: "Adaptive Att Lock"
sidebar_position: 40
documentation_status: reviewed
source: app/pages/autolevel_aal.lua
---

# Adaptive Att Lock

Sets up Adaptive Attitude Lock (AAL), a flight mode (*ADAPTIVE ATT LOCK* on
the Modes page). With the sticks near centre the model
is held at its attitude by a bounded spring; while the pilot commands movement
the spring softens and the held attitude follows the model, so the sticks feel
direct and the model locks in when they are released.

## Where to find it

*Configuration* → *Flight Tuning* → *Flight Modes* → *Att Lock*

Requires a running background task and a flight controller connection. The
values belong to the current PID profile. Hidden below the *Advanced* user level.
The fields are greyed out on firmware that does not send the AAL settings.

## Settings

| Setting | What it does |
| --- | --- |
| Gain (R / P / Y) | Spring strength per axis (`aal_gain_0/1/2`, 0–25.0, default 4.0): degrees per second of correction per degree of attitude error. |
| Deadband | Stick deflection treated as centred (`aal_deadband`, 0–100 %, default 5). |
| Min authority | Share of the spring kept at full stick (`aal_authority_min`, 0–100 %, default 0). |
| Max error | Largest attitude error the lock keeps (`aal_max_error`, 5–80°, default 30). |
| Rate | Largest correction rate (`aal_max_rate`, 10–1800 °/s, default 300). |
| Capture | Time over which the new attitude is captured after the stick returns to centre (`aal_capture_time`, 0–2000 ms, default 300). |
| Relax | How quickly the held attitude relaxes towards the model while the stick is moved (`aal_relax_time`, 0.01–2.50 s, default 0.20). |

## Notes

While the mode is active, the flight-mode text sensor reports *AAL*. The numeric *Flight Mode* telemetry
sensor has no bit for AAL, so the dashboard's mode row and the flight-mode
callout cannot name it.

## Source

[Page implementation](../../../src/wfsuite/app/pages/autolevel_aal.lua). Menu conditions come from `app/menu_data.lua`.

*Checked against WFSuite Ethos 2.3.1.*
