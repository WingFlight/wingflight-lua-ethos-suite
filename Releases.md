# 0.0.48

Use with the 0.0.48 firmware (MSP API 22.17, unchanged).
Reduce memory use: after an install or update the suite compiles itself while disarmed, with a banner on the dashboard, and then asks for a restart. The full saving applies after that restart. The dashboard is also unloaded while the tool is open.
Load ActiveLook, audio switches, alerts and telemetry logging only when they are used, and add a Telemetry logging switch to Settings > General (on by default).
Remove RATE mode and the stick rates in deg/s: every model flies DAMPED, and Rates shows Throw and Expo. The stored rates are kept.
Remove the XA flying style from the Setup Wizard; it differed from 3D only in its rates.
Rebuild the Tune Advisor for DAMPED: it advises on P, D, gyro authority and how the gyro follows the stick. It needs the 0.0.48 firmware and does not use flights saved in RATE. Not flight tested yet, so treat its advice with care.
Fix the Tune Advisor reading saved flights while a new one is still being read off the flight controller.
Add a DAMPED lock knob to the Setup Wizard's Gain step: off fully down, 50% centered, 100% fully up. Axis Feel shows the strength in force and the knob's channel.
Say why Trim Capture refused a trim when the model was moving or the trim was over the limit.
Remove the servo balance curves from the Curves page. Mixer and gain curves stay.
Fix a deleted or replaced dashboard widget still running in the background, and Lua errors when Ethos calls the dashboard without its widget.

# 0.0.47

Use with the 0.0.47 firmware (MSP API 22.17); older firmware is refused. Before you update a model, read https://doc.wingflight.org/getting-started/upgrading-to-damped/.
Add user levels: Beginner, Intermediate and Advanced decide how much of the menu shows. The suite starts on Beginner after this update, so set your level on the new Info page (the header's info button) or in Settings > General if pages seem to be missing.
Add the DAMPED base mode and the RATE switch, replacing TRADITIONAL, on the Modes page, Setup Wizard, dashboard and flight mode callouts.
Change Flight Feel to a menu of two pages: Gains, and Axis Feel with gyro authority, I-term stick limit and DAMPED lock strength.
Change Rates to show Throw, Rate in deg/s and one shared Expo together for the active rate profile, and hide the Rate row when RATE is not assigned on Modes; Shape is removed.
Replace servo trim and Auto Trim with Trim Capture, with a page that saves or clears the trim from the radio, says why a capture failed, and callouts for a trim captured, saved, not captured, not saved or unavailable.
Change the F gain range to 0 to 200%, raise the master gain limit to 300%, give new Setup Wizard gain knobs a range of 0 to 180% (90% at center), and include the throws and PID axis settings in the Tune Advisor flight identity.
Show flight controller alerts as system toasts on any screen on Ethos 26.2 and later; older versions keep the dashboard banner.
Let the five dashboard toolbar slots be configured.
Reduce memory use: menus, pages and tile images load only when needed, the background task leaves less garbage, and it unloads when another suite's task runs.
Skip the loading progress dialog before Ethos 26.2.2, where each one leaked memory.
Fix the Tune Advisor page failing to draw with no saved flights, and the first save of General settings hitting the Ethos instruction limit.
Remove the governor state callout, which could never play, and use Wingflight's own package key instead of Rotorflight's.

# 0.0.46

Use with the 0.0.46 firmware (MSP API 22.16, unchanged); the 0.0.43 to 0.0.45 firmware works too, with the Tune Advisor saving a flight under the active profiles.
Change the Tune Advisor to save a flight under the PID and rate profiles it was flown on, so landing on another profile no longer files it under that one. Save and Apply stay off while other profiles are active, and the page names the ones to switch to.

Add a "Tune data saved" callout once a flight's Tune Advisor data is on the radio, so you know when the pack can come out (Settings > Audio > Events > State callouts, on by default).
Add an XA flying style to the Setup Wizard, as in the Configurator.
Fix the suite hitting the Ethos instruction limit after a model switch, and a flight still open at a model switch carrying over to the next model.
Fix the Tune Advisor page hitting the Ethos instruction limit when opened with saved flights; it shows "Loading..." until they are read.
Fix "Save failed" showing after the flight controller had acknowledged the save.

# 0.0.45

Use with the 0.0.45 firmware (MSP API 22.16, unchanged); the 0.0.43 and 0.0.44 firmware works too.
Add an ELRS link card to the Setup Wizard's Receiver step with a CRSF / ELRS receiver: it compares the FC's link rate and telemetry ratio with the transmitter module's, and copies one side to the other or sets new values on both.
Add stick center detection to the Setup Wizard's Receiver step: Center averages the centered sticks and sets rc_center.
Set the Motor Stop PWM default to 980us, as in the 0.0.45 firmware.
Fix Main power lost being announced only after Low voltage and Battery empty when the flight pack is unplugged.
Fix the Tune Advisor losing an Apply's changes when the commit's answer was lost, and report a failed EEPROM save as not confirmed rather than undone.
Fix SmartFuel's radio-side estimate no longer falling when a drop rate is 0.
Fix dashboard governor state colours outside English and THR OFF in every language, and translate the arc maximum prefix and the ELRS Telemetry summary rows.

# 0.0.44

Use with the 0.0.44 firmware (MSP API 22.16, unchanged); the 0.0.43 firmware works too. On the 0.0.44 firmware the Setup Wizard's gyro check moves the surfaces much further when the model is tilted.
Add ActiveLook alerts: Smart Fuel, ESC temperature, RF link and ESC status (errors and warnings), each with a priority, duration and repeats, set on a new Alerts page under the ActiveLook settings, with an inflight fuel icon. "Warning Duration" is now "Display duration".
Add an option to register the ActiveLook widget with the ETHOS Glasses menu (ETHOS 26.2.0 and later).
Change saving a PID or rate profile page to ask the flight controller for the active profile before each write: a save stops, unsent, when the profile was switched after the page was read, instead of writing into the other profile.
Change the Tune Advisor's Apply the same way: a profile switch before the first write changes nothing, and a switch between writes stops before the next write and the save.
Change the Tune Advisor to keep F, and the RC Rate an F step moves, within 60% to 167% of the pilot's own values, as P already was.
Change the Tune Advisor to combine flights only when they were flown on the same PID and rate profile. A tune history saved before this update is not read, and is replaced at the next saved flight.
Change the Tune Advisor's changes.csv to start afresh once it passes 16 KiB, keeping what the advice needs; the old file is kept as changes.csv.old.
Change Copy Profiles to offer only the profiles the board has, and to keep Save off until they are read.
Fix the Tune Advisor saving one axis's statistics as another's when a late reply arrived.
Fix the Tune Advisor retrying a history save that cannot succeed every 5 s: it tries three times per disarm, then shows the flight as not saved.
Fix the Tune Advisor's outcome dialog being unreachable on radios without a touch screen (X14).
Fix the dashboard stopping with "Max instructions count reached" on first boot.
Fix the ActiveLook setup hint naming the Rotorflight widget.

# 0.0.43

Use with the 0.0.43 firmware (MSP API 22.16); the 0.0.42 firmware works too, without servo names and F.Bus wiring detection.
Add servo names: shown on the Servos tiles and set in the servo editor, shown on Mixer Rules outputs, and given by the Setup Wizard's Airframe step to the servos its mix assigns. Firmware without names shows numbers as before.
Add a Servo bus step to the Setup Wizard for F.Bus and SBUS output, with Detect wiring on the 0.0.43 firmware.
Add an ESC telemetry step to the Setup Wizard; only the receiver port and protocol are left to the Configurator.
Add PWM ESC calibration and a spin test per motor to the Setup Wizard's Motor step.
Add user dashboard themes: a theme folder in SCRIPTS:/wfsuite.user/dashboard/ is listed after the shipped themes.
Change the menu tiles to one larger font on every radio; a title too wide for its tile is cut with "...".
Fix the Tune Advisor counting a flight twice when the clear after its save did not reach the flight controller before the next flight.
Fix Discard and restart handling in the Setup Wizard's Servo bus, ESC telemetry and Motor steps when a step is closed and opened again.

# 0.0.42

Use with the 0.0.42 firmware (MSP API 22.16), which is now required; older firmware is refused.
Rework the servo pages for the firmware's 24 servos: one Servos page replaces the PWM and Bus pages, the clone option and the per-servo rate are gone, and mixer rule outputs are Servo 1 to 24 and Motor 1 to 4. The PWM rate is set in the setup wizard or the Configurator.
Change the setup wizard to cover every servo in use, with no narrow-band (760us) handling. Its Throws and Travel check steps measure against the travel the output can really use at the current center, with the saved trim counted, and show a side with no travel as clipping.
Change the SRXL2 motor 2 channel choices to Off and 2 to 32, following the firmware.
Add a GPS CAN'T NAVIGATE banner when RTH, LOITER or GPS rescue is set up on a GPS that the firmware does not navigate on (NMEA, FBUS or CRSF).
Fix labels losing part of their last character in some languages on the dashboard and the menu tiles.

# 0.0.41

Use with the 0.0.41 firmware (MSP API 22.15); the 0.0.38 to 0.0.40 firmware work too, without the SRXL2 ESC page.
Add an SRXL2 ESC page under ESC & Motors with the telemetry poll interval and the motor 2 channel for dual-motor Smart ESCs. It shows only with SRXL2 ESC telemetry, needs the 0.0.41 firmware, and cannot be saved while armed.

# 0.0.40

Use with the 0.0.40 firmware (MSP API 22.15); the 0.0.38 and 0.0.39 firmware work too.
Use the compact MSP-over-telemetry framing on firmware that has it (0.0.39 and later): one frame fewer on most messages, and short reads about 13% faster over FBUS. 0.0.38 boards fall back to the standard framing. The 0.0.39 suite was meant to include this and did not.
Fix a page waiting out its retry, or failing, when a late reply to an earlier request arrives, and keep a reply that is already arriving when a lost frame would trigger a resend.

# 0.0.39

Use with the 0.0.39 firmware (MSP API 22.15).
Show both backup receivers on the Rx Backup diagnostics page: protocol and link per backup, which source is active, and each channel as backup 1 / backup 2. The Ports page adds Receiver: Backup 2 and lists the functions grouped like the Configurator (Receiver, Telemetry, ESC, Bus).
Announce out-of-trim axes from the flight controller: "Trim nose up", "Trim left" and so on with a TRIM banner, and "Trim OK" once every axis is in trim. Switch it under Settings > Audio > Events > FC status.
Tune Advisor: read the 0.0.39 firmware's packed reply (older firmware still works); wait for the last flight to be read before showing advice, with "Reading the last flight..." and a "Last flight not read" line if it fails; never advise past a setting's limit, keep F and RC Rate together, cut full-stick RC Rate one step at a time, and raise P at most 50% above your own setting.
Pace the tune history capture after a disarm so telemetry sensors keep flowing, and never save two flights as one.
Resend an MSP request on a lost frame straight away instead of after 0.8 s of silence, and keep a frame Ethos refuses to queue for the next tick: large pages such as the mixer rules load much faster on a lossy link.
Default motor PWM to 50 Hz, matching the firmware.
Fix the Setup Wizard's servo limits captions failing the i18n check.

# 0.0.38

Use with the 0.0.38 firmware (MSP API 22.15).
Remove the GPS switch from the Configuration page: GPS runs when the GPS source matches its port. Saving keeps the old feature bit, so older firmware keeps its GPS setting.
Setup Wizard: offer PWM, DShot150 and DShot300 on the Motor step, with every other protocol in an Other drop-down. Choosing DShot150 turns bidirectional DShot off, since it has no RPM telemetry.
Move the dashboard's armed warning switch to Settings > General > Display. If you had switched it off in the widget's properties, switch it off again there.

# 0.0.37

Use with the 0.0.37 firmware (MSP API 22.14). Flashing keeps your settings, except the Thrust Vector profiles, which reset to the new defaults.
Remove the Thrust Vectoring switch from the Configuration page, and match the TV Hold gain default of 45 to the firmware.
Show the backup RX FBUS and F.Port2 settings as FBUS, matching the firmware's speed detection.

Add the Setup Wizard (Tools), the Configurator's wizard on the radio. It asks one thing per screen, with 3D pictures of the model, through Sensors and level, Receiver, Airframe, Servo type, Motor, Center, Direction, Binding limits, Throws, Travel check, Gyro direction, Trim and gain, Mode switches, Flying style and Finish. ESC telemetry is not in it yet. Discard puts back everything it changed.
Draw the Configurator's plane in the Alignment page's 3D preview.
Add an info button to every page's header that shows the flight-controller link: its state, the handshake progress, and the craft name, firmware and API version.
Give each page's Tool button an icon for what it does, and keep the header buttons in the same place on menu screens.
Ask Save, Discard or Stay when Back is pressed with unsaved changes.
Name the profile type, the source and the destination it overwrites in the Copy Profiles confirmation.
Add a repeat limit and a vibrate switch to the voltage, RX voltage and ESC temperature alerts, and a vibrate switch to the telemetry lost alert.
Add an ESC status line to the dashboard (escstatus), coloured by health, for APD, Graupner, Hobbywing V5, Kontronik, OpenYGE and Scorpion ESCs.
Add ESC load to the dashboard, as a percentage of the ESC's current limit. AM32, Scorpion and YGE ESCs report their limit when their ESC page is opened; for the others, set it in Setup > Power > Preferences.
Keep the flight phase and the flight minimum, maximum and average values while the dashboard is closed. Add Armed and Offline phases: arming on the ground keeps the preflight layout, and a link lost after a flight keeps the summary frozen.
Take the motor RPM and current minimums only while the motor is under power, so they no longer read the spool-up.
Reset the ActiveLook minimum and maximum values when a new flight starts.
Tag the CRSF sensors that native mode keeps on (Altitude, Attitude, Flight mode) on the Telemetry page.
Offer CRSF sensors on the Ports page only on firmware that has them, and show a port's only rate as text.
Keep the AM32 30° timing advance: it showed as 22.5° and could not be chosen.
Report a refused save on the Power alerts and Stats pages, and keep the page unsaved.
Draw the dashboard's Wingflight logo sharply at every tile size, fix the light logo, and hide the seams in gauge arcs.
Line the menu tile grid up with the header buttons.
Drop settings that an older release left in the settings file.

# 0.0.36

Use with the 0.0.36 firmware (MSP API 22.14). Flashing keeps your settings, except the Thrust Vector profiles, which reset to the new defaults.
Match the Thrust Vector defaults to the 0.0.36 firmware.
Show a red Armed bar across the top of the dashboard while armed; it can be switched off in the widget settings.
Grey out the dashboard's Erase and Battery tiles while armed, and refuse those writes while armed.
Report a refused save on every page, including Select Profile, local settings and model preferences, and keep the page unsaved for another try.
Add an Edit Battery choice to the Battery page, so another profile's capacity and cells can be edited without making it active.
Read the serial ports back after a save on the Ports page.
List only the PWM outputs on the servo PWM page when an SBUS or FBUS port is set up, and stop saving past them.
Keep the servo override off until the page has read its values, and keep the Tool button disabled until a page has loaded.
Keep the armed state across a disconnect, so saves and reboots stay blocked until the model is seen disarmed.
Fix the Blackbox erase wait ending before the flash is erased, on the dashboard and the Blackbox page, and show No dataflash for a board without it.
Keep the Smart Fuel sensor alive through a disarm and while the estimate settles.
Stop state announcements (arming, profile, battery, governor) cutting each other off, and announce telemetry lost after a drop right after arming.
Name adjustment functions 76 to 82 and add the missing words to the English sound pack.
Fix the backup RX status being read one byte off.
Fix the Telemetry page accepting a sensor switch that the save then refused.
Show loading dots instead of a stale value when a bar or watts sensor drops out before or during flight.
Read flight log CSV columns by their header name.
Refuse a Tune Advisor reply in an unknown layout, and never clear a refused flight from the FC.
Open Diagnostics Status and Info without a flight controller, and show the background task heartbeat on Info.

# 0.0.35

Use with the 0.0.35 firmware (MSP API 22.14). Flashing keeps your settings.
Add a Motor Override page (Setup > ESC & Motors) to spin a motor from the radio for a direction check or ESC calibration. It is refused while armed and the motor stops within a second if the link drops.
Apply the Tune Advisor's suggested changes with Save, after a confirmation. Nothing is written unless the model is disarmed and the FC still holds the tune the flights were flown on.
Add the KSE4 and KSE5 dashboard themes.
Show MAIN POWER LOST in the dashboard footer, and announce a main pack that goes while the receiver stays powered.
Announce telemetry lost and recovered, only when the model was armed as the link went.
Hold the low-voltage alert for a set time (default 2 s) so a punch-out sag no longer triggers it, and optionally speak the pack or average cell voltage.
Speak in-flight adjustments once they settle, so a burst of trim clicks announces the final value.
Split Settings > Audio > Events into one page per category, with a new Link page.
Drop the battery picker down from the top as a grid, and dim the dashboard behind overlays.
Draw the header buttons as icons, and fit every page title and string on the X18.
Remember each controller's name and list the known models offline.
Widen the port label column on the Ports page.
Limit each rate field to the firmware's maximum.
Wait for the flight controller to finish the accelerometer calibration before saving it.
Raise the Reboot required and Blackbox full alerts on models with only the System Config sensor.
Log a sensor that is not sending as an empty field in the flight CSV, not as 0.
Fix the dashboard sometimes staying on loading dots after boot, keep the background task running after a page or MSP error, and cut CPU and memory spikes on the dashboard.

# 0.0.34

Use with the 0.0.34 firmware (MSP API 22.14). Flashing keeps your settings.
Rename the mixer's per-axis Gain column to Throw, matching the Configurator's Axis Throw.
Hold the page with a Restarting dialog while a save reboots the flight controller, and re-read it once the board is back.
Show a short banner instead of a blocking dialog when a save is refused because the model is armed.
Wait for the flight controller's API version to be confirmed before the other connection reads, so an unanswered request no longer stalls the pages behind it.
Say "cells" after the cell count in the battery profile announcement.
Remove the Bluejay LED row, which no ESC reply could enable.
Fix Scorpion ESC saves sending a 76-byte parameter block instead of the 84 bytes the ESC reports.
Fix the ESC forward-programming summary line being cut off on smaller screens.

# 0.0.33

Use with the 0.0.33 firmware (MSP API 22.14). Flashing keeps your settings.
Let go of servos held for centring on the PWM and bus servo pages if the radio or link goes away (0.0.33 firmware).
Announce "Setup" while a setup tool holds the model, instead of the modes it forces, and pause flight-mode callouts until it ends. The SETUP ACTIVE alert replaces TEST OVERRIDE ACTIVE.
Announce the raw-stick mode as "Passthrough" and GYRO OFF as "Manual", matching the firmware.

Save the Tune Advisor statistics to the radio on each disarm, and base the Tune Advisor page on the last 5 flights flown on the current tune. Clear also erases the saved flights.
Add a slide-down info panel to the dashboard (slide down, or the toolbar's Info tile): link, flight mode, arming and its reasons, profiles, BEC voltage, blackbox and battery, plus GPS fix and satellites when the model has a GPS.
Sort the Setup and Flight Tuning tiles under group labels. Flight Tuning's Advanced pages move into an Advanced group on the Flight Tuning screen, and the advanced rates page is renamed Rate Response.
Show the ESC serial number on the YGE and Scorpion pages. Scorpion no longer shows a meaningless FW number.
Remove BRUSHED from the Throttle Protocol list.

Fix ESC forward-programming saves changing settings the pilot did not touch: Bluejay and AM32 write back the ESC's own bytes, and a short FlyRotor or YGE parameter block is refused instead of being written with zeros.
Fix Hobbywing V5 OPTO models reading and writing every setting from item 5 one byte off, and Startup Time showing 0-21 instead of 4-25 s.
Fix the info panel's blackbox usage going negative once the log passed about 21 MB.
Fix choosing a battery pack on the dashboard activating a different pack on the flight controller, and SmartFuel and the pack announcement using another pack's capacity and cell settings.

# 0.0.32

Use with the 0.0.32 firmware (MSP API 22.13). The firmware update resets every PID, thrust-vector and rate profile to defaults, so note your tune and rates before flashing.
Add a Tune Advisor page under Configuration > Flight Tuning: pick Roll, Pitch or Yaw to see how the model follows the sticks and its bounce-back after a stop, with up to three suggested changes named by page and setting, and why. The Tool button clears the statistics. Older firmware shows "Needs newer firmware".
Reset P, I and F to the new firmware defaults on the PID and thrust vector PID pages: roll and pitch P 105, I 45; yaw P 190, I 45; F 65.

Fix SmartFuel's Save button disabling itself a second after a value was edited.

# 0.0.31

Use with the 0.0.31 firmware (MSP API 22.13). The firmware update resets every PID and thrust-vector profile to defaults, so note your tune before flashing.
Add Prop-Hang Relax (strength, angle, fade-out) to PID Controller.
Limit master gain to 0-200% on Master Gains, Thrust Vector Master Gains and Adjustments (was 25-1000%). 0% turns the stabilizer off on that axis.
Reset P and I to the new firmware defaults on the PID and thrust vector PID pages: roll and pitch P 150, I 75; yaw P 310, I 75.
Set the snap relax hold default to 350 ms, and say that snap relax covers yaw.
Match the firmware's GPS nav defaults: bearing gain 120, throttle 65%.
Show the YGE Motor Timing setting correctly, and let YGE models with an HV BEC set BEC Voltage up to 12.0 V.
Show only the ESCs the model has on 4-way forward programming, and skip the ESC picker when there is only one.

Fix the Tool button's dialogs (for example accelerometer calibration) failing on Cancel or close.
Stop Ethos aborting the dashboard, the background task or the Ports page with "Max instructions count reached".
Close the root menu with one press of the physical Back key.

# 0.0.30

Require MSP API 22.13 (0.0.30 firmware). The firmware update resets every PID and thrust-vector profile to defaults, so note your tune before flashing.
Add Snap Relax (strength, threshold, window, fade-out) to PID Controller, and Damping to Angle Mode.
Rename PASSTHROUGH and MANUAL to SETUP and GYRO OFF on the Modes page and in the flight mode announcements.
Remove Auto Hover and Horizon, matching the firmware.
Set the F and B defaults to 75 and 35, matching the firmware.
Add an arm-without-GPS-fix switch to GPS Navigation.

Fix large pages such as Mixer Rules failing to load after a lost telemetry frame: a request is no longer resent while the FC is still replying.
Fix every page hanging until the script was reloaded after an MSP request died part-way through sending.
Fix a profile switch during a page load saving the previous profile's values into the new one.
Name the GPS heading sensor GPS Course; sensors already named GPS Heading are renamed.
Retry a failed ESC or servo bus check instead of greying out those tiles until the menu is reopened.
Keep flight-log rows when the log file cannot be written, instead of dropping them.
Cut memory churn and forced garbage collection on the dashboard and MSP paths, so Ethos is less likely to stop the suite for using too much RAM.

# 0.0.29

Require MSP API 22.10 (0.0.29 firmware). The firmware update resets every PID and thrust-vector profile to defaults, so note your tune before flashing.
Rename Master Gains to Flight Feel (main and Thrust Vector) and move it up to Flight Tuning, with per-axis Gain, Decay and Relax columns (Master Gain, I-term Decay, I-term Relax). Decay is in 0.01 s steps (0.01-1.00 s); Relax is a 1-10 score (higher = less bounce-back). The Relax Type selector is gone because relax is always on, and the main-loop relax level is shown on PID Controller. Adjustment functions 114-125 use the same names.
Add Gain Curves pages: Flight Tuning > Advanced > Gain Curves (Roll, Pitch, Yaw, Throttle, Speed) and Thrust Vector > Gain Curves (Roll, Pitch, Yaw, the new thrust-vector curves).
Add GPS speed attenuation (SPA): a Speed row on Flight Feel, and the Speed curve and Speed Range (km/h) on Gain Curves.
Set the F gain minimum to 50 and the F reset value to 100 (yaw was 0), matching the firmware. Fix the I-term decay limit maximum to 250 deg/s.

Keep one flight as one record and one log across a telemetry drop of up to 30 s while armed, instead of splitting it and counting it twice.
Stop SmartFuel announcing low fuel from the first reading after connecting or while no battery is detected, and say "Battery" instead of "Fuel" for electric models.
Save settings and log headers through a temporary file, so a power loss during a save can't truncate them.
Keep telemetry sensor slots the Telemetry page has no switch for (GPS, ESC2, temperature, FBUS, native CRSF) when saving, instead of clearing them.
Show FBL Status arming-disable reasons on their own full-width rows so none are cut off.
Ignore a SYSTEM_CONFIG reading with no data yet, which announced "Profile 0".
Resume the connection handshake after disarming when arming interrupted it, and keep a page whose read failed disabled with a "Loading failed" notice until it is reloaded.
Ask for confirmation before ELRS link sync applies packet rate and telemetry ratio changes, and refuse it while armed or on a module that isn't ExpressLRS.
Fix ESC temperature gauges ignoring the temperature unit setting, long status text overflowing dashboard tiles, and AERC preflight arc font sizes. Widen the compact tile grids so UTF-8 labels fit.
Ship around 100 translations per language that never reached the radio, and fix raw @i18n(...)@ text where keys were missing.
Deploy installs its own Python dependencies and no longer needs hidapi.dll or brew hidapi.

# 0.0.28

Read FC status (armed, GPS fix, LOITER/RTH blocked, profile numbers) from the 0.0.28 firmware's SYSTEM_STATUS (120) and SYSTEM_CONFIG (121) telemetry sensors, which replace the removed arming flags, profile and GPS fix sensors. Requires 0.0.28 firmware with both sensors selected.
IMPORTANT: updating the firmware keeps the model's saved telemetry sensor selection. After flashing, press Default on the Telemetry page and save, or run this in the CLI and save:
set telemetry_sensors = 3,4,5,6,15,43,50,52,58,59,60,89,91,99,120,121
Match the Telemetry page's Default selection to the firmware default above. It adds flight mode (89), which the flight-mode callouts need, and drops the unused governor sensor (93).
Add FC status alerts to the dashboard footer (red for critical, amber for warnings, "(+N)" when several are active): backup RX in control, failsafe, battery critical, gyro overflow, backup RX no signal, RTH/Loiter unavailable, GPS not responding, ACC not calibrated, test override active, reboot required, Blackbox full.
Add FC status callouts under Settings > Audio Events > FC status: backup receiver active/restored, backup receiver lost/OK, gyro overflow, GPS not responding, Blackbox full, trim captured/saved/cancelled, and an optional control limit callout (off by default). The GPS fix and TV profile callouts now default on.
Create named S.Port sensors for Debug 0-7 (0x52F0-0x52F7) and GPS Sats (0x0860).

Support 24 RC channels and 24 bus servos (MSP API 22.5): mixer inputs CH #19-#24, bus servos 19-24 at mixer outputs 31-36, 24 failsafe channels, and up to 24 backup RX channels on the diagnostics page. The Bus Servos page lists as many servos as the configured bus output drives. Requires MSP API 22.5 (0.0.28 firmware).

# 0.0.27

Split Radio Config's shared Cyclic deadband into separate Roll and Pitch deadbands, alongside Yaw. Requires matching firmware (MSP_RC_CONFIG layout change).
Hide FrSky Hub, MAVLink and LTM from the Ports page, which the firmware no longer compiles in. A port still set to one keeps showing its name.

Announce "GPS Loiter Unavailable" / "GPS RTH Unavailable" when a GPS mode switch is on but the mode can't fly (disarmed, no fix or home), using the new 0.0.27 firmware telemetry bit.
Add a "Traditional" flight-mode callout, and stop re-announcing the unchanged mode at takeoff and landing.

# 0.0.26

Add Nav Throttle, Altitude Damp and Turn Coord. to the GPS Navigation page, matching the reworked 0.0.26 firmware GPS Loiter/RTH; firmware without them keeps working and ignores them.

Add a Failsafe Stage 2 page (procedure, delay/off delay/throttle low delay/throttle/recovery delay, test switch mode) and a GPS Navigation tuning page (RTH altitude, loiter radius/direction, min satellites, max bank/pitch angle, bearing/altitude gain), both requiring MSP API 22.4 firmware. Failsafe is now a submenu grouping Channel Fallback and Stage 2, each with dedicated icons.
Add a GPS fix telemetry sensor and an audio callout ("GPS fix acquired/lost", off by default pending generated audio), including on first connect if a fix is already present.
Remove the GPS RESCUE box name; relabel the RESC arming-disable flag to GPS RTH, matching the firmware/Configurator retirement of the redundant GPS RESCUE switch.

Announce battery profile cell count alongside capacity when the battery profile audio event fires.

Rename Governor Headspeed to Governor RPM (adjustment id 80).
Fix broken RPM sensor labels: the sensor catalog referenced telemetry.sensor_motor1speed/sensor_motor2speed keys that didn't exist in any locale, rendering blank; renamed from Headspeed/Tailspeed to match the firmware's Motor 1/2 RPM rename.

Split Thrust Vector into PIDs, Master Gains, PID Controller, PID Bandwidth and Attitude / Heading Hold tools. Each follows the selected TV profile and preserves the other tools' settings when saving.

Rename the Autolevel group to Flight Modes and split it into separate Trainer, Angle, Horizon, Auto Hover and Attitude Hold tools. Horizon includes the shared Angle limits; each tool preserves other modes' settings when saving.

Require MSP API 22.04 or newer and use 22.04 in the simulator. Update the firmware snapshot alongside the suite.

Add independent bank/pitch limits for Trainer and Angle in Autolevel with MSP API 22.4 firmware. Remove the legacy shared Max fields and older-firmware compatibility branches; show only bank and pitch limits. TRAINER is already available under Controls -> Modes.

# 0.0.25

Target MSP API 22.3: drop the heli placeholder bytes and raise the minimum supported API version.
Add per-profile battery cell count and cell voltages.
Add the CRSF Sensors serial port function and fix a stale RX_INPUT_BACKUP id.
Allow negative flap compensation and diff thrust yaw adjustments.
Show SmartFuel Sag Gain in volts instead of percent.

# 0.0.24

Add per-servo balance curves to the Curves page (new Servo category).

# 0.0.23

Add AUTOHOVER throttle assist fields to the Autolevel page.
Unify RC channel naming to CH #N in the Mixer Rules, Adjustments, and Modes pages, and resolve the Roll/Pitch/Yaw/Throttle bypass inputs to the pilot's actual mapped channel instead of a fixed order.

# 0.0.22

Add rule role tags and compensation gains to the Mixer Rules and Adjustments pages.
Add the TRADITIONAL flight mode name and an audio callout for it.
Surface the new BACKUP_RX arming disable flag; fix a stale bit-25 label.
Add an Auto Hover roll deadband field to the Autolevel page.
Hide the servo geometry correction field on PWM/bus servo pages.

# 0.0.21

Version bump for release alignment; no suite-relevant changes this cycle.

# 0.0.20

Version bump for release alignment; no suite-relevant changes this cycle.

# 0.0.19

Version bump for release alignment; no suite-relevant changes this cycle.

# 0.0.18

Add Thrust Vector profile support.
Generalize the backup RX display from SBUS-only into a provider-selectable input, recognizing FBUS, FPort, FPort2, Jeti EX Bus, and CRSF.

# 0.0.17

Add Thrust Vector page and Attitude Hold support.
Add Serial Rx (Backup, SBUS) port option and diagnostics page.
Restore dashboard power type preference.

# 0.0.16

Version bump for release alignment; no suite-relevant changes this cycle.

# 0.0.15

Add support for Spektrum SRXL2 ESC.

# 0.0.14

Clarify ARM_WIGGLE configuration label.
Make adjustment range loading reliable.
Add thrust vector adjustment functions.
Fix mixer setup and add configuration feature toggles.
Fix dirty state tracking for servo edits.

# 0.0.13

Fix dashboard boxes flashing empty on cold-start repaint.
Fix dashboard stuck on postflight after rearm (throttle detection).
Fix broken armed-save dialog missing i18n keys.
Fix dashboard widgets starving for updates on the post-wake render pass.

# 0.0.12

Align GPS Loiter/RTH flight modes with firmware.
Reduce boot/dashboard startup overhead via lazy module loading, load memoization, and reduced loadfile duplication.
Fix dashboard telemetry refresh on link loss and invalid MSP version overlay handling.
Fix alignment orientation and retry S.Port telemetry sensor setup.
Persist disabled model dashboard theme; update i18n and deploy script retry handling.

# 0.0.11

Improve dashboard startup, wakeup, theme reload, and low-resolution layout stability under Ethos instruction and paint budgets.
Fix CRSF/ELRS telemetry updates, RSSI/VFR header display, unsupported MSP API handling, and repeated reboot resend behavior.
Add Settings > General, integration name sync, copy-profile tools, and model/altitude audio callouts.
Improve save-dirty tracking, confirmation dialogs, battery/smartfuel profile handling, and translations.
Fall back to the transmitter model name when the MSP craft name is unset.

# 0.0.10

Rename headspeed/tailspeed RPM naming to rpm/motor2speed, matching firmware's motor1/motor2 rename.
Force crsf_telemetry_mode to CUSTOM when saving custom telemetry sensors, so the FC actually transmits the picked sensors.
Show a disarm notice instead of a save error when EEPROM_WRITE is armed-blocked.
Force dashboard widget title off via registerWidget to avoid a duplicate title bar.

# 0.0.9

Rebuild the suite on rotorflight-lua-ethos-suite's latest base, realigned to wingflight-firmware.
Add Mixer Rules and Curves (Mixer/Gain curve shape) editors.
Add ELRS link probe/sync tool to Diagnostics.
Fix dashboard voltage/telemetry sensor mis-detection, MSP/S.Port sensor dropouts, and high CPU with no telemetry link.
Fix save-write dialog silently closing on failure.
Reset dashboard to preflight when reconnecting to a different aircraft.

# 0.0.8

Version bump for release alignment; no suite-relevant changes this cycle.

# 0.0.7

Version bump for release alignment; no suite-relevant changes this cycle.

# 0.0.6

Add throttle range governor support.
Add ready-to-arm surface wiggle support.
Add ATTHOLD mode support.
Add auto-trim flight mode sensor bit.
Add feature flags to reduce RAM usage.
Fix missing translations in the Auto Level module.

# 0.0.5

Version bump for release alignment; no suite-relevant changes this cycle.

# 0.0.4

Add distinct manual and passthrough modes.
Add cross-axis relax controls.
Add auto-hover flight mode support.
Remove atthold mode.
Update mixer configuration support.
Refresh translations.

# 0.0.3

ESC Programing
Improve telemetry conditions
IdleUP governor

# 0.0.2

Board Alignment
Remove collective from channel maps
Add in ability to set master gains on RPY via lua
Added in support for flight modes sensor
Ensure flight mode sensor is enabled by default

# 0.0.1

First snapshot release of the Wingflight Lua Suite for FrSky Ethos.

Wingflight is a fork of Rotorflight, refocused exclusively on fixed-wing 3D
and aerobatic aircraft. This is the first release under the Wingflight name,
starting a fresh release history independent of Rotorflight.

This version is intended to be used for beta-testing only. It may contain
incomplete features or stability issues and is not recommended for end-user
use.
