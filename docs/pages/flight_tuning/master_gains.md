---
title: "Gains"
sidebar_label: "Gains"
sidebar_position: 30
documentation_status: reviewed
source: app/pages/master_gains.lua
---

# Gains

How hard each axis pushes back against a gust or bump, for how long, and how the stabilizer is
scaled with throttle and speed. These are the Configurator's *Flight Feel* settings on its Profiles
tab, and the usual place to start tuning. *Axis Feel*, the other page under *Flight Feel*, sets how
freely each axis rotates in DAMPED and when RATE stops holding.

## Where to find it

*Configuration* → *Flight Tuning* → *Flight Feel* → *Gains*

Requires a running background task and a flight controller connection. Save is disabled while the
model is armed.

## Settings

One row per axis, with *Gain*, *Decay* and *Relax* columns. Throttle and Speed have only a *Gain*.

| Setting | What it does |
| --- | --- |
| Gain (per axis) | Master gain, 0-300 % (default 100): scales that axis's P, I and D, so how hard it pushes back against a gust or bump. 0 % turns the stabilizer off on that axis; the sticks still move the surfaces. Also an in-flight adjustment function per axis, so a pot can turn it down to 0 %. |
| Decay (per axis) | How long that axis holds on to a correction after a gust or bump before letting it go (I-term decay time), in seconds (0.01-1.00, default 0.60). Longer feels more locked in; shorter feels freer and suits 3D flying. Gain sets how hard the axis pushes back, Decay for how long. Also an in-flight adjustment function per axis. |
| Relax (per axis) | I-term Relax, 1-10 (default 5): how strongly the axis stops a fast roll, loop or snap from bouncing back when you centre the stick. Higher = more relax, so less bounce-back; lower keeps more hold through long, sustained rolls and loops. Most airframes end up between 5 and 9; raise it a step at a time if the model bounces back. Also an in-flight adjustment function per axis. |
| Gain (Throttle) | Throttle attenuation, 25-200 % (default 100): scales Roll, Pitch and Yaw P, D, F and B with throttle, optionally shaped by a Throttle curve on *Gain Curves*. Prop wash makes the surfaces stronger as throttle rises, so lowering gain at high throttle keeps both the damping and the roll and pitch rate the same at any throttle. Throttle and Speed together never go below 25 %; MANUAL is not affected. |
| Gain (Speed) | GPS speed attenuation, 25-200 % (default 100): scales Roll, Pitch and Yaw P, D, F and B with GPS speed, on top of Throttle, so the model does not wobble or over-rotate in a fast dive with the throttle closed. Only active with a Speed curve assigned on *Gain Curves* and a GPS fix. GPS speed is not airspeed: wind shifts it. |

## Notes

- All settings belong to the active **PID profile**; the page reloads when it changes.
- The page shares `MSP_PID_PROFILE` with *PID Controller*: Save writes every field of the profile
  back, unchanged where this page has no control for it, and commits with `MSP_EEPROM_WRITE`.
- Gain curves are assigned on *Gain Curves* under *Advanced*.

## Source

[Page implementation](../../../src/wfsuite/app/pages/master_gains.lua). Codec:
[`lib/msp_pid_profile.lua`](../../../src/wfsuite/lib/msp_pid_profile.lua). Menu conditions come
from `app/menu_data.lua`.
