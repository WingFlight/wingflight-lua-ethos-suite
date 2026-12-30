---
title: "Tune Advisor"
sidebar_label: "Tune Advisor"
sidebar_position: 40
documentation_status: reviewed
source: app/pages/tune_advisor.lua
---

# Tune Advisor

While you fly in DAMPED, the flight controller measures how the gyro damps the model. Each time you disarm, the
radio saves that flight's measurements. This page combines your last flights and suggests changes for each axis.
Press *Save* to write them to the flight controller, then fly again and come back.

It looks at three things:

- **Wobble**: does the model swing by itself while you hold the stick still?
- **Stops**: does the model bounce back when you centre the stick?
- **Stick**: does the gyro work against your stick in a turn?

It gives no advice on the DAMPED lock.

> [!IMPORTANT]
> Keep the pack plugged in after landing until the radio says "Tune data saved", about 15 seconds after you disarm.
> Until then the measurements are only in the flight controller, and unplugging the pack loses them. The callout can
> be turned off under *Settings* → *Audio* → *Events* → *State callouts*.

## Collecting a useful flight

Fly in DAMPED. Roll or pitch, centre the stick, and let the model settle before the next one. Do at least ten of
those on each axis, then fly straight for a while without touching the stick. One flight may be enough; the page
says what is still missing.

Only armed, airborne flight in DAMPED counts. Time in ANGLE, ATT HOLD, TRAINER, the GPS modes, failsafe, MANUAL or
PASSTHROUGH and reversed flight is left out.

The page combines up to the last 5 flights flown with the same tune as the newest one. A flight on another PID or
rate profile, or from before a change to a setting that acts on that axis, is left out. Such settings are P, D,
gains, gyro filter, throws, expo, Gyro authority and the lock.

## Where to find it

*Configuration* → *Flight Tuning* → *Tune Advisor*

Requires a running background task. The page works from the flights saved for the connected model, and updates when
a flight is saved while it is open.

| Message | What it means |
| --- | --- |
| Loading... | The page is reading the saved flights. |
| Reading the last flight... | The radio is saving the flight you just flew. *Save* and the erase button wait for it. |
| Last flight not saved. Retry at the next disarm. | The radio could not read or save the last flight. The advice is from the flights before it. The flight controller keeps the measurements while it has power. |
| Connect to a model first | No model was connected since the page opened. |
| Needs newer firmware | The firmware has no Tune Advisor, or one that measured RATE mode. |
| Flown on PID 2, rates 1. Switch to them to save. | Other profiles are active than the flight was flown on. *Save* is greyed out until you switch back. |

## Settings

| Line | What it shows |
| --- | --- |
| Axis | Roll, Pitch or Yaw. Everything below is for the chosen axis. |
| Changes / Why | Only on 480-pixel-wide radios (X18, X18R, X10 and similar), beside Axis. *Changes* shows the suggested changes and as many reasons as fit; *Why* shows all the reasons. Larger radios show everything. |
| Flight data | Time flown in DAMPED in the flights combined, and how many of the last 5 that is, for example "1m 53s, 2/5 flights". |
| Wobble | How much of the time the model swings while the stick is held still, and how fast, for example "8% of the time, 5 Hz". Needs 10 seconds of steady flight. |
| Stops | How much the model bounces back after you centre the stick, as a share of the turn rate. Needs 10 stops. |
| Stick | How much of your stick the gyro takes away in turns. Needs 10 seconds of turning. "Too uneven to judge" is common in 3D flying. |
| Suggested changes | Each change is named by the page and setting to change, for example *PIDs > Roll > P: 105 -> 126*. |
| Why | The reason for each change. |
| Save button | Writes the suggested changes for the shown axis to the flight controller. Enabled only while connected, disarmed and with a change to make. |
| Tool button | Erases this model's saved flights, and the flight controller's current measurements, after asking to confirm. |

The suggestions follow these rules:

- **The model wobbles 5% of the time or more**: there is too much gain. P and D go down by a fifth. P never goes
  below half your own value; past that, look for slop in the linkages or flutter.
- **Stops bounce back 12% or more**: there is too little damping. P goes up by a fifth, to at most 50% above your
  own value. If the gyro was at its limit in half the stops or more, more P does nothing, and *Axis Feel > Gyro
  authority* goes up by a quarter instead, also to at most 50% above your own value.
- **A P that was lowered for a wobble is not raised again.** If stops still bounce back then, no gain cures both:
  check the mechanics.
- **The gyro takes 10% or more of your stick in turns**: *Save* tells the gyro how fast the model turns at full
  stick, so it no longer works against the turn you ask for. It sets half of what it measured first, and all of it if
  the next flights still show the gyro taking your stick. There is nothing to set by hand.
- **A change would go past a setting's limit**: the page does not suggest it and says so.

A wobble comes first: while there is one, the page gives no advice on the stops. *Your own value* is the last one
you set by hand.

## Applying the changes

*Save* lists the changes and asks you to confirm. It then:

1. Reads the current settings. A failed read stops here with nothing changed.
2. Checks that the flight controller still holds the tune and profiles these flights were flown with. If you changed
   anything that acts on the axis since, it stops with nothing changed: fly again on the current settings.
3. Writes only the settings that change.
4. Saves them so they survive a restart.
5. Reads them back to confirm.

If writing fails, or you switch profile while it writes, nothing is saved: restart the flight controller to undo any
part already sent. If the save or the read-back is not confirmed, the changes may already be stored: restart the
flight controller, then check *PIDs* and *Axis Feel*.

After a *Save*, the next flight is on the new tune, so the page starts again from it.

## Adjustment functions

- **Adjusting a tune setting during a flight starts the measurements again.** Only the part flown after the last
  change is saved. Leave these adjustments alone while collecting flights.
- **Switching profile during a flight keeps the flight.** The flight controller measures two profile pairs side by
  side, and the flight is saved under the pair with the most DAMPED flight.
- **A knob or slider adjustment overrides *Save*.** The setting goes back to what the knob says once it moves, and at
  every power-up while its range is enabled. Turn that adjustment off before you apply advice to its setting.

## Notes

- The flights are kept in `LOGS:/wfsuite/tune/<model>/history.csv` on the radio's SD card; only the last 5 are kept.
  `<model>` is the same flight controller ID that names the flight log folders.
- Each change written is added to `changes.csv` beside it (date, axis, setting, old value, new value), so you can
  see what the advisor changed and set it back by hand. The erase button leaves this file alone. Above 16 KiB it is
  shortened, and the full record is kept as `changes.csv.old`.
- Flights saved by a version that measured RATE mode are not shown, and are replaced at the next saved flight.
- If the radio could not clear the flight controller after saving a flight, the next reading holds both flights. The
  page recognises this and does not count the first one twice, except after a link loss or a radio restart.
- Built on flight controllers with more than 128 KB of flash.

## Source

[Page implementation](../../../src/wfsuite/app/pages/tune_advisor.lua). Menu conditions come from `app/menu_data.lua`.
Firmware side: `src/main/flight/tune_advisor.c` in wingflight-firmware. How it measures:
<https://doc.wingflight.org/contributing/tech/tune-advisor/>.

*Checked against WFSuite Ethos 2.3.1.*
