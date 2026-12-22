---
title: "State callouts"
sidebar_label: "State callouts"
sidebar_position: 40
documentation_status: reviewed
source: app/pages/settings_audio_events_state.lua
---

# State callouts

Callouts triggered when a discrete state or mode changes on the model or transmitter.

## Where to find it

*System* → *Settings* → *Audio* → *Events* → *State callouts*

Available without a flight controller connection; the background task must be running. Hidden below the *Intermediate* user level.

## Settings

| Setting | What it does |
| --- | --- |
| *Arming flags* | Calls out reasons why the model cannot arm when arming is attempted. |
| *Governor state* | Calls out governor status transitions. |
| *Flight mode* | Calls out flight mode switches (Failsafe, Passthrough, Manual, Att Hold, Angle, Trainer, Rate, Damped, etc.). |
| *GPS fix* | Calls out when GPS lock is acquired or lost. |
| *PID profile* | Calls out changes to the active PID profile index. |
| *Rate profile* | Calls out changes to the active Rate profile index. |
| *Thrust vector profile* | Calls out changes to the active Thrust Vectoring profile index. |
| *Battery profile* | Announces the selected battery profile (capacity and cell count). |
| *Adjustment function* | Calls out the name of the in-flight adjustment function being changed, followed by its value. |
| *Adjustment value* | Calls out the value an in-flight adjustment has settled on. |
| *Tune data saved* | Says "Tune data saved" once a flight's Tune Advisor measurements are saved on the radio, about 15 seconds after you disarm. On by default. |

## Notes

- Changes are saved to the radio's settings store, not to the flight controller.
- These events are triggered on transition edges rather than periodically.
- **Adjustments** are called out once the value has stopped changing for about a third of a second. A burst of adjustment clicks therefore says one number, the one the model ended up with, rather than each step. Nothing is said while the value is still moving. A change that settles while the previous callout is still playing is called out after it.
- **Several changes at once** are spoken one after another, not on top of each other. The arming, PID profile, rate profile, thrust vector profile, battery profile and governor callouts each wait until the previous one has finished. A change that has to wait is spoken then, once, and is not dropped.
- **Tune data saved** tells you the pack can come out. Until the radio has saved the flight, the [Tune Advisor](../flight_tuning/tune_advisor.md) measurements are only in the flight controller, and unplugging the pack loses them. Nothing is said for a flight that is not saved, for example one the flight controller measured nothing on, or on firmware without the Tune Advisor. It waits for any callout the disarm set off to finish first.

## Source

[Page implementation](../../../src/wfsuite/app/pages/settings_audio_events_state.lua). Menu conditions come from `app/menu_data.lua`.
