---
title: "Tune Advisor"
sidebar_label: "Tune Advisor"
sidebar_position: 40
documentation_status: reviewed
source: app/pages/tune_advisor.lua
---

# Tune Advisor

While you fly in RATE mode, the flight controller measures how the model answers the sticks. DAMPED does
not collect data. Each time you
disarm, the radio saves that flight's measurements, starting 5 seconds after the disarm and taking about 15
seconds, with pauses so telemetry sensors keep updating meanwhile. Once the flight is saved the radio says "Tune
data saved": until then the measurements are only in the flight controller, and unplugging the pack loses them. The
callout can be turned off under *Settings* → *Audio* → *Events* → *State callouts*. If the link drops the reading three times, the
radio tries again at the next disarm; the flight controller keeps the measurements until then. The same applies
when the history file cannot be written (for example a full or locked SD card): the radio tries three times, about
5 seconds apart, then waits for the next disarm, and does not clear the flight controller. This page combines your last flights and suggests one change
at a time for each axis. Press *Save* to write the suggested changes for the shown axis to the flight controller,
or make them yourself on *PIDs*, *Rates* or *Flight Feel*. Then fly again and come back.

The flight controller counts only armed, airborne RATE flight. Time in DAMPED, ANGLE, ATT HOLD, TRAINER, the GPS modes,
failsafe, MANUAL or PASSTHROUGH is left out. The page combines up to the last 5 flights flown with the same tune
as the newest one: a flight before a change to P, F, B, Relax or Rate % on that axis, or to the throws of its rate
profile or the Gyro authority or I-term stick limit of its PID profile, is left out, because the advice is worked
out against the tune you fly now. A flight on another PID or rate profile is left out too, even with the same
values on that axis, and flights are only combined when the radio knew both profiles. A flight that ended on
another profile than it was flown on has no reliable throws and axis settings to compare, so it is not combined
with older flights.

You can fly on one PID or rate profile and land on another when the firmware keeps a flight through a profile
switch. The flight controller then measures two profile pairs side by side and tells the radio which one the numbers
belong to: the one with the most rate flight since you armed. The flight is saved under those profiles. While other
profiles are active than the newest flight's, the suggestions end with "Flown on PID 2, rates 1. Switch to them to
save." and *Save* is greyed out. When the radio knows only one of the two, only that one is named, for example
"Flown on rates 2. Switch to them to save." On older firmware such a flight is lost or cut short (see *Adjustment functions*):
stay on the profiles you flew until the flight is saved.

> [!NOTE] After an update
> The flight history file gains columns for the throw and PID axis configuration, besides the PID and rate profile.
> The page does not read a history with old columns, so its flights are not shown after the update. The file is
> replaced at the next saved flight. Flights saved before the update are not kept. A useful set is about ten
> seconds of rolls and pitch inputs
with the stick centred after each one, which one flight may or may not give.

## Where to find it

*Configuration* → *Flight Tuning* → *Tune Advisor*

Requires a running background task. The page works from the flights saved for the connected model, and
updates when a flight is saved while it is open, about 15 seconds after you disarm. When the page opens,
after a flight is saved and after *Save*, it reads the saved flights and the record of applied changes over a
moment, and shows "Loading..." in place of the advice until it is done. After a disarm it shows "Reading
the last flight..." in place of the advice, with *Save* and the erase button greyed out. Opening the page or
pressing *Reload* meanwhile waits for that to finish before the saved flights are read and the firmware is asked
about. With another model connected before that flight is saved, the page shows the connected model's own flights;
the waiting flight is saved when its model is connected again. If the radio could not
read or save the flight, the advice from the saved flights comes back with "Last flight not saved. Retry at the
next disarm." above it until you arm again. Without a model connected since the page opened it shows "Connect to
a model first"; once known, the model stays on screen through a link loss. On opening (and on Reload) the page
asks the flight controller once whether its firmware has the Tune Advisor: firmware from before it shows "Needs
newer firmware".

## Settings

| Line | What it shows |
| --- | --- |
| Axis | Roll, Pitch or Yaw. Everything below is for the chosen axis. On a wing the rudder response is often too uneven to judge. |
| Changes / Why | Only on 480-pixel-wide radios (X18, X18R, X10 and similar), beside Axis. *Changes* shows the suggested changes and as many reasons as fit, ending in "More under Why" when some are left out; *Why* shows all the reasons. Larger radios show everything. |
| Flight data | Minutes and seconds of rate flight in the flights combined, and how many of the last 5 that is, for example "1m 53s, 2/5 flights". |
| Response | How fast the model turns compared with the rate the stick asks for, for example "53% faster than asked". "Needs more flying" shows how much data is still needed; "Too uneven to judge" is common on pitch in 3D flying. |
| Stops | How much the model bounces back after you centre the stick, as a share of the turn rate. Needs 10 stops. |
| Suggested changes | Up to three changes, each named by the page and setting to change and in the units that page shows, for example *PIDs > Roll > F: 100 -> 80* and *Rates > Roll > Rate %: 50 -> 63*. When there is something to change, a last line says *Save* writes them. After they are written, this shows "Changes saved to the flight controller" until the next flight is saved. |
| Why | The reason for each change, and a fact worth knowing when there is room (for example how much faster the model turns at high throttle). |
| Save button | Writes the suggested changes for the shown axis to the flight controller. Enabled only while connected, disarmed and with a change to make. See *Applying the changes* below. |
| Tool button | Erases this model's saved flights, and the flight controller's current measurements, after asking to confirm. |

The suggestions follow these rules:

- **Turns faster or slower than asked** (more than 15% off): change F and Rate % by the same amount in
  opposite directions. The stick moves the surfaces as far as before, but now asks for the rate the model
  really flies. One step changes F by at most 20%. F and Rate % stay between 60% and 167% of your own values, which
  allows two steps either way; your own value is the last one you set by hand, worked out from `changes.csv` as for
  P. Past that the page gives no F step and the reasons say how far F or Rate % already is: set them on *PIDs* or
  *Rates* to go further. A step back toward your own value is always given.
- **Full stick asks for more roll rate than the model reaches** (roll only), with the surfaces at their limit: lower Rate %
  toward what the model reaches, by at most 20% per step, or add surface throw.
- **Stops bounce back 12% or more**: if the I-term pushes back, raise *Flight Feel > Relax* by one. If F does not
  match yet, fix F first. Otherwise the controller is barely braking the stop: raise P by 20% (or add B). The
  page raises P to at most 50% above your own P, which allows two steps. Your own P is the last one you set by
  hand: the page works it out from `changes.csv` (see below), and setting P by hand starts the count again. If stops
  still bounce back after that, the reasons say "P is already ...% above your setting. Check the mechanics."
  More P will not fix it.
- **A change would go past a setting's limit** (F below 0 or above 200, P above 1000, Rate % above 200): the
  page does not suggest it, or any change that goes with it (F is never suggested without its Rate %). Instead,
  the reasons say "The change needed goes past a setting's limit." Look for the cause outside the tune, for
  example surface throw or linkages.

## Applying the changes

*Save* first lists the changes and asks you to confirm. It then shows each step as it runs:

1. **Reading current settings**: reads PIDs, Flight Feel and Rates from the flight controller. A failed or short
   read stops here and nothing is changed.
2. It checks that the flight controller still holds the tune these flights were flown with: the same PID and rate
   profile, the same P, F, B, Relax and Rate % on that axis, and, when the history recorded them, the same throws
   and Gyro authority and I-term stick limit. If anything differs (you changed it by hand, switched profile, or
   already applied this advice), it stops and nothing is changed: fly again on the current settings. It also stops
   if a new value is out of range or the model is armed.
3. **Writing changes**: writes only the settings that change; every other setting is written back as it was read.
4. **Saving to flight controller**: commits them so they survive a restart.
5. **Checking saved settings**: reads them back and confirms the new values.

The flight controller writes each setting into the profile that is active when it arrives. So *Save* asks it which
PID and rate profile are active before reading, before each write, before saving and after reading back. If you
switch profile after a write has been sent but before saving, it stops before the next write and nothing is saved:
restart the flight controller to undo the part already sent, then press *Save* again on the profile you flew. If you
switch profile while it reads back, the changes are already saved and a restart does not undo them: it reports that
the read-back did not confirm the change, so check the values on *PIDs*, *Rates* and *Flight Feel*.

If writing fails, nothing is saved and restarting the flight controller undoes any part already sent. If every
change was written but saving is not confirmed, the changes are active and may already be stored: the answer to the
save can be lost after the flight controller stored them, and a flight controller armed at that moment refuses the
save but stores the changes when it disarms. Restart it, then check the values on *PIDs*, *Rates* and *Flight Feel*.
If the read-back does not confirm the change, check the same values.

The saved flights are kept. The next flight is on the new tune, so the page starts again from it and leaves the
older flights out. Each change written is added to `changes.csv` beside the flight history (date, axis, setting,
old value, new value), so you can always see what the advisor changed and set it back by hand. *Clear*
does not erase it. A change is added once the flight controller has acknowledged every write, also when the save
to its EEPROM or the read-back after it then fails: the save's answer can be lost after the values were stored, and
an armed flight controller stores them at the disarm. If the values were not kept, the row does not end at the
value the flight controller holds, and the advisor stops following the record there, so your own value is still
the one on the flight controller.

Once an Apply leaves `changes.csv` above 16 KiB, it is started afresh: it keeps one row per setting, the advisor's newest run of its own changes from the value it started at to the value it ended at, which is all the page needs to work out your own P. The full record before that is kept beside it as `changes.csv.old` until the next time.

## Adjustment functions

In-flight adjustments (*Setup* → *Controls* → *Adjustments*) can change settings the advisor compares (P, F, Rate %
and Relax per axis) and can switch the PID and rate profile. *Save* never switches a profile: it is available only
while the PID and rate profile of the newest flight are active (when the radio knows them), and stops if they change
while it reads and writes. The firmware applies an adjustment
straight away and saves it when you disarm.

- **A profile switch during a flight keeps the flight** on firmware that tells the radio which profiles were flown
  (see the top of this page). It keeps two profile pairs; a third one replaces the pair with the least data. What the
  next points say about a profile switch is for firmware without that.
- **Adjusting during a flight starts the measurements again.** On firmware that has wingflight-firmware pull
  request #270, a PID or rate profile switch during a flight, or a change to a P, I, D, F, B or O gain, a master
  gain, Relax, the PID mode, a rate or an expo, makes the flight controller drop what it has measured and start again on the new
  tune. That holds for an adjustment and for a write from the radio or the configurator alike. The flight is then
  saved with only the part flown after the last change: a change shortly before landing leaves too little, or
  nothing, to save. A flight the radio has not read yet is dropped with it. Leave these adjustments alone while
  collecting flights for the advisor.
- **On older firmware, adjusting during a flight mixes two tunes.** On a development build without that pull
  request the flight controller checks the tune only when you arm, so a flight where you adjusted one of these
  settings (or switched profile) is measured partly on the old value and saved as if flown on the value you ended
  on. If you did use one, press *Clear* and fly again.
- **Adjusting between flights is fine for what the advisor compares.** A switch (stepped) adjustment is saved at
  disarm, so the next flight is on a new tune. After a change to P, F, B, Rate % or Relax the advisor starts again
  from it on that axis, as it does after *Save*. Changing throws or the Gyro authority or I-term stick limit on the
  *Rates* or *Flight Feel* → *Axis Feel* pages also starts a new set of flights, and *Save* stops if they were changed after the
  newest flight. An I or D gain, a master gain and Expo are not among
  what it compares: after a change to one of them, the flights from before can stay combined with the next ones, and
  one the flight controller still holds can instead be left out (see *Notes*). Press *Clear* after such a change if
  the advice should rest on the new tune only.
- **A knob or slider (continuous) adjustment overrides Apply.** It sets the value from the knob's position: once the
  knob moves, and at every power-up while its range is enabled, the value goes back to what the knob says. A value
  written by *Save* then lasts only until that happens. Before applying advice to a setting, remove its continuous
  adjustment or turn it off, or leave the knob where it gives the new value.
- Before its first write, *Save* checks the profiles, the compared settings of the shown axis, the throws and PID
  axis settings of the newest flight when recorded, and each change's
  starting value, so an adjustment to one of those made since the flights stops it with nothing changed, as long
  as the value still differs when *Save* reads it; an adjustment on another axis, or one set back, does not. An
  adjustment to an I or D gain, a master gain or Expo does not stop it either.
  It asks the flight controller which profiles are active and stops with nothing changed unless they are the ones
  the newest flight was saved under, even when the telemetry does not report them.
  It checks the profiles before each write: a switch before the first write stops it with nothing changed, and a
  switch between two writes stops it with nothing saved (see *Applying the changes*).

## Notes

- The flight controller only measures. The suggestions are worked out on the radio from those measurements,
  so they can be improved without a firmware update.
- Each time you disarm, the background task reads all three axes from the flight controller, saves them as
  one flight, then clears the flight controller so the next flight is measured on its own. This happens
  whether or not this page is open. The flights are kept in `LOGS:/wfsuite/tune/<model>/history.csv` on the
  radio's SD card, one row per axis, newest last; only the last 5 flights are kept. `<model>` is the same
  flight controller ID that names the flight log folders, and a `logs.ini` beside the history holds the model
  name.
- A flight without rate flight is not saved. A disarm while the link is down is saved once the radio
  reconnects, provided the flight controller has not been powered off in between.
- If the flight controller answers in a layout this suite does not know, the flight is not saved and the
  reason is written to the log. The flight stays on the flight controller, and the next disarm asks again
  once.
- Combining flights adds up the counts and averages each measurement weighted by how much data it came from.
  The flight controller weights its own figures slightly differently, so the combined response is a close
  estimate rather than exact; the stop figures combine exactly.
- Sometimes the clear does not happen before the next flight: you arm again within a few seconds of the save,
  or the clear fails three times on a poor link. The flight controller then keeps the saved flight and adds the
  next one to it, so the next reading holds both. The radio notices this when, since that save, no clear was
  answered and the link did not drop, and the new reading is on the same PID and rate profile and the same
  tune, with more seconds and no count smaller. It saves the reading with a line naming the flight it holds,
  and the page leaves that older flight out instead of counting it twice. Nothing saved is removed. The radio
  cannot tell in three cases:
  - After a link loss or a radio restart. A fresh pack restarts the flight controller, and the radio cannot
    tell that apart from the same flight continuing. The reading is then saved beside the earlier flight
    unmarked, and both count.
  - A change the reading does not carry. The tune the radio compares is what the flight controller reports: P, F,
    B, Relax and Rate %, plus the rate profile's throws and the PID profile's Gyro authority and I-term stick
    limit. A change that makes the flight controller start its measurements again but is not among
    these (an I, D or O gain, a master gain, the PID mode, Expo) erases the earlier flight from
    it too. It needs no change back: made between flights it restarts the measurements when you arm, and made
    during a flight it does so on firmware with #270. On that firmware a value the reading does carry, or the
    profile, changed during the flight and set back does the same. A longer next reading on the same profiles and
    tune, with no count smaller on any axis, can then be taken as holding the earlier flight, and the page leaves
    the earlier flight out of the advice; it stays saved. If the reading has exactly the earlier flight's seconds,
    it is taken as nothing new flown and is not saved, and the clear that follows can then erase it from the
    flight controller.
  - A clear the flight controller did but whose answer was lost.

  In the last two cases one real flight can be left out of the advice.
- In `history.csv` a flight whose reading holds an earlier saved flight is followed by a line
  `contains,<date>,<flight seconds>` naming that flight. An older version of the suite skips that line and
  counts both flights.
- Built on flight controllers with more than 128 KB of flash.

## Source

[Page implementation](../../../src/wfsuite/app/pages/tune_advisor.lua). Menu conditions come from `app/menu_data.lua`.
Firmware side: `src/main/flight/tune_advisor.c` in wingflight-firmware.

*Checked against WFSuite Ethos 2.3.1.*
