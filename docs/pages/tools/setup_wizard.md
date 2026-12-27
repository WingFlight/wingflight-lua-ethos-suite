---
title: "Setup Wizard"
sidebar_label: "Setup Wizard"
sidebar_position: 90
documentation_status: reviewed
source: app/pages/setup_wizard.lua
---

# Setup Wizard

> **Remove the propeller and secure the model.** The wizard moves the control
> surfaces itself, and the Motor step spins the motor and, for a PWM ESC
> calibration, runs it at full throttle. It puts the flight
> controller in its setup state, which blocks arming while the wizard is open.

Sets a model up from the radio, step by step, at the field and without a
computer. It is the radio's copy of the Configurator's Setup Wizard: the same
questions and the same rules, as a guided sequence for a radio screen. Each
screen asks one thing, with a picture or a live value and one or two big
buttons.

The pictures show the model in 3D, built from its airframe type and the
surfaces in its mix (a regular airplane, V-tail, flying wing, delta or
rudder-elevator model, with flaps when it has them), seen from behind as you
stand behind it. A check lights the surfaces it moves in orange, swings them the
way they should go and draws an arrow for each; a step that works on one surface
at a time lights that kind of surface. On a screen with a picture the picture is
on the left and the words on the right. Where there is room, mostly on the bigger
radios, the text is larger. A choice such as the servo type or motor protocol is
a list: each option has its own button with what it means beside it, and the
current one is lit. The Receiver step draws both sticks, laid out for the radio's
stick mode, with the corner to go to marked; on a small screen it shows only the
bars.

## Where to find it

*System* → *Tools* → *Setup Wizard*

Requires a running background task and a flight controller connection. The
flight controller firmware must support MSP API 22.17 or newer, as the whole
suite does; it refuses older firmware when it connects.

The wizard works on every servo in use, up to 24, whether it is on a PWM output,
a bus channel (SBUS, F.Bus) or both.

## Moving around

The title shows the step number and name. An amber notice line appears under it
only when something stops the wizard moving the surfaces (see below), including
**Switch MANUAL mode off** and **Switch PASSTHROUGH mode off**.

- Every screen has one row of buttons along the bottom, always in the same
  order. **Back** (‹) is a small button at the left end: the screen before, or
  the step before from a step's first screen (step 1 has none). The screen's
  own buttons (**Start**, the ± steps, answers) are in the middle, set apart
  from the two ends. The way forward is at the right end: **Next** (›), which
  becomes **Save and continue** once something has changed (it writes the
  changes to EEPROM and opens the next step), **Save and restart** where the
  change needs a restart, and **Save and finish** on the last step. **Next** on
  a step's first screen leaves that step as it is. On a screen that asks a
  question, the answers are the way forward.
- The **checklist** button in the header opens the list of all 17 steps; tap one to go
  to it. Back from the list returns to the step.
- **Save** in the header writes the changes at any time.
- **Save and restart** (steps whose settings apply after a restart) shows a
  *Restarting...* dialog while the flight controller restarts. Its bar fills
  and its message counts down the seconds left (at most 20). The dialog closes
  as soon as the flight controller is back, and the wizard reloads on the same step.
- The wizard reopens on the step it was on, for the rest of the radio session.
- A step whose change still needs a restart (Servo bus, Motor, ESC telemetry) keeps offering
  **Save and restart** until the wizard has restarted the flight controller, also after you
  leave the step or the wizard and come back. Until then it does not check the motor or the wiring.
- A step that works on the control surfaces, on a model with none mixed yet, offers
  **Set up the airframe** instead.

## The steps

| Step | What happens |
| --- | --- |
| 1. Sensors and level | Calibrate the accelerometer (hold the model level and still), find the board orientation automatically (flat, Start, lift the tail 20°: a picture of the plane shows the lift), check it on a live 3D plane that must follow the model as you tilt it, and set level automatically (hold the flying attitude). Board orientation applies after a restart: the step ends with **Save and restart**, and the wizard reopens on this step when the flight controller is back. |
| 2. Receiver | Checks the sticks: put both in the bottom-left corner and every bar should go left. **Bars are wrong** finds the channel order by moving throttle, roll, pitch and yaw in turn, and writes the RX map. A reversed bar is fixed on the radio. **Center** sets the stick center (normally 1500 µs; some radios, ELRS among them, send 1520 µs): center the roll, pitch and yaw trims and remove any subtrim, center the sticks and let go, then press **Detect**. It averages the three sticks for 1.5 seconds and writes the result. If one stick reads differently from the others, it names that axis (its trim is off) and changes nothing; it also refuses if a stick moved or the result is outside 1400–1600 µs. While the sticks rest near center, the check screen warns when they don't match the stick center. With a CRSF / ELRS receiver, **Next** on the check screen opens the **ELRS link** card: a table of the flight controller's CRSF link rate and telemetry ratio beside the ExpressLRS transmitter module's, with one result (*Match*, *Differ*, or `--` while a side is not read yet; a module ratio of *Race* or *Off* is shown by its name and never as a match; both sides are read fresh each time the card opens, and the flight controller again before **Copy to module**). **Copy to module** sets the module's packet rate and telemetry ratio to the flight controller's; **Copy to FC** sets the flight controller's to the module's and saves them (greyed out while the module's ratio is *Off* or *Race*). **Other values** chooses a packet rate and a telemetry ratio from the module's own lists (a ratio of 1:n or Std, not Off or Race; with the module's ratio on *Race* or *Off*, the ratio list shows the first one the flight controller can take, and Set on both sets it too, so a new rate alone never leaves the module on Race; with no such ratio, Set on both is greyed out); **Set on both** writes them to the module first, one at a time, and reads each back, and only then does the flight controller take the module's values and save them. A value the module does not take stops there and leaves the flight controller unchanged; if the radio link drops after a write, it waits up to 15 seconds for it to come back, and stops then even if the link returns at that moment. Every change asks first (the radio link may drop for a moment), and the wizard's unsaved changes are saved just before the flight controller is written (in Set on both, only after the module has taken every value; never for Copy to module), since the flight controller's side is saved straight away. If a flight controller save failed, the next change that finds its values already in place saves them again, while the card stays open and the flight controller connected. Leaving the card stops an unfinished Set on both. Receiver port and protocol setup stays in the Configurator, because the radio talks to the flight controller through the receiver. |
| 3. Servo bus | Optional, for servos on an F.Bus or SBUS line plugged into a serial port, which gives the model more servos than the board has servo pins for. Servo 1 is channel 1 on the bus, servo 2 is channel 2, and so on. Choose **None** or a free port; on boards with a connector labelled S.BUS that port is where the selection starts. Then choose **F.Bus** or **SBUS** and how many channels the bus carries. A port or protocol change applies after a restart (**Save and restart**), and the wizard reopens on this step. For F.Bus it then shows how many servos and sensors answer on the bus: only devices that have answered in the last couple of seconds count, so one that was unplugged drops out, and the count appears a few seconds after the screen opens (F.Bus uses a port's TX pin, and an S.BUS connector is the RX pin, which the wizard selects by itself). If none answers, press **Detect wiring** with the bus powered: the flight controller tries each pin of the port and both signal polarities until a device answers, which takes a few seconds; **Stop** ends it early. A wiring found this way is in use at once and needs no restart: the way forward becomes **Save and continue**, and Discard puts the old wiring back. If the bus answers on the wiring already set there is nothing to save. If nothing answers on any wiring, check the bus has power and is plugged into that port. The flight controller refuses the test while armed and on boards with an F.Bus mux. On firmware without wiring detection the button becomes **Use the other pin**, which moves F.Bus to the port's other pin and needs **Save and restart**. Firmware that cannot change the pin over MSP says so. SBUS is one-way, so it is checked in the later steps, where each servo is moved. |
| 4. Airframe | Shows the model type and its servos. **Change** asks the type (regular, flying wing, V-tail, delta, rudder-elevator), then only the questions that type needs (ailerons, tail, rudder, flaps, flaps following the ailerons, motors, differential thrust), with a picture of the result, then **Apply** writes the whole mix and the model type, and names the servos it assigns after their surface (`L AIL`/`R AIL`, `ELEV`, `RUDDER`, `L FLAP`/`R FLAP`, `L ELEVON`, `L VTAIL`, ...), as the Configurator does. A name the wizard gave to a servo the new mix no longer uses is cleared; a name you typed there is kept. Leaving without saving puts the names back. Custom mixes stay in Mixer Rules; applying a type also replaces thrust vectoring rules (set them up again in the Configurator). |
| 5. Servo type | Analog (50 Hz) or digital (333 Hz). It sets the one PWM update rate of every PWM servo output, the same setting as **PWM update rate** on the Configurator's Servos tab, and changes no servo's centre, limits or scale. A rate set to something else from the CLI is shown as it is. Digital is for digital servos only: check that your servos support it. Narrow-band (760 µs) servos are not supported. Applies after a restart (**Save and restart**). |
| 6. Motor | Standard PWM, DShot150 or DShot300, or any other protocol from the **Other** drop-down (No motor, DShot600, OneShot, ProShot, ...), which shows the protocol set when it is one of those. DShot600 is not offered as a quick pick: on long ESC or servo leads it picks up noise, so choose it only if you know your wiring suits it. DShot150 has no bidirectional DShot RPM telemetry: choosing it in the wizard also turns bidirectional DShot off (an ESC that doesn't answer it may not arm), and while it is set the step notes that motor RPM needs DShot300 or an RPM or ESC telemetry source. A change applies after a restart (**Save and restart**). **Check motor**, offered once the protocol in use is the one set: confirm the propeller is off. With Standard PWM the ESC calibration comes next, because a PWM ESC has to learn where full and zero throttle are; **Next** skips it for an ESC that is already calibrated. To calibrate: unplug the flight battery from the ESC and press **Battery unplugged**, then **Set full throttle**, which puts full throttle on every motor output and keeps it there. The output takes a few seconds to get there, so **Set zero throttle** stays off for 5 seconds; then the screen says to plug the battery in. When the ESC has beeped to confirm full throttle, press **Set zero throttle**: the output drops to zero and the ESC beeps again. If the radio stalls for more than a second while the output is rising, the wait starts again; once the screen has said to plug the battery in, a stall stops the calibration instead. **Cancel**, Back, the step list, Save, leaving the step, arming and a lost link all drop the output to zero. DShot has no range to learn, so it has no calibration. Then the spin check: **Spin** runs one motor at 5, 10 or 20 % for 3 seconds and stops by itself, and **Stop** ends it early. On a model with more than one motor a **Motor 1** button picks which one runs, so you can see which motor is which. |
| 7. ESC telemetry | Optional, for an ESC with a telemetry wire plugged into a serial port. Choose **Not used** or the ESC's telemetry protocol from the drop-down, then the port the wire is on: only free ports can be chosen, and the one in use now is lit. A change applies after a restart (**Save and restart**), and the wizard reopens on this step, on the wiring screen. There, power the ESC and press **Detect wiring**: the flight controller tries each way the wire can be connected until the ESC answers, which also proves the telemetry works. If the ESC answers on a different wiring than the one set, the wizard writes it and asks for **Save and restart** again. If nothing answers, check that the ESC is powered, and the wire, port and protocol. The last screen asks whether the battery voltage, and the current and mAh used, come from the ESC; turning one off puts back the source it had. **Not used** turns ESC telemetry off, frees its port and takes the battery meters off the ESC. FrSky F.BUS and SRXL2 telemetry don't use an ESC telemetry port, so they are not offered; when one of them is set the step says so and changes nothing. With the Castle Link motor protocol the telemetry is read on the throttle wire and needs no port: the step says so and changes nothing. A model with no motor has nothing to set up here. Cell count, capacity, the RPM sensor, bidirectional DShot and motor pole counts stay on their own pages. |
| 8. Center | Every surface is held at its centre. One screen per surface: −10/−1/+1/+10 µs until it is neutral. **Identify** rocks only the selected servo gently either side of center for 3 seconds, then centers it again; adjusting or leaving stops it early. More than 100 µs from the normal centre, 1500 µs, is flagged: move the horn instead. |
| 9. Direction | The wizard moves each axis itself and asks **Like this** / **Not like this** against a picture of the model seen from behind. See below. |
| 10. Binding limits | One screen per side of each surface (servo 1 Min, servo 1 Max, servo 2 Min, ...), counted together ("3 of 8"). The intro pictures the method on three servo dials: step until it binds, back off one step, **Set**. On each screen the servo is held by a probe that ignores the stored limits, and a dial shows its horn: the side being found is lit, the stored range is the thick part of the arc, and the stored limit for this side is ticked. Step it with −50/−10/+10/+50 µs; **Set** saves this side only, so it is enabled once the servo is on that side of center, and moves to the next screen. **Next** skips the side and keeps its old limit; **Back** returns to the screen before. A flap's limits are its end points: setting one also sets the flap travel so the flap channel's end lands on it. |
| 11. Throws | The wizard switches PASSTHROUGH on, so your sticks move the surfaces directly. For each axis: hold full stick, measure, and step the axis Throw (−5/−1/+1/+5 %). **Fine-tune** adjusts one surface in one stick direction (that servo's scale on that side), for differential. A surface that reaches its binding limit before full stick is flagged. |
| 12. Travel check | A row per surface: its reach with full stick on every axis at once, as a percentage of its limit on each side, and a live gauge. On the gauge the bar is the full-stick reach (red past a limit), the marks are the binding limits, the dot is where the servo is now, and a thin mark stays at the furthest it has gone on each side, so trying the stick corners shows what each surface does. Above 100 % it reaches its limit before full stick. The reach, the limit marks and the dot are measured from the servo's center. PASSTHROUGH stays on so the sticks move the surfaces; without the link, or armed, the screen says PASSTHROUGH is off. |
| 13. Gyro direction | The wizard switches ANGLE on. For each axis, move the model as the screen says; the surfaces should push back the way the arrows show. If one doesn't, the board orientation is wrong: run the Sensors step again (the step list). Don't reverse servos for this. |
| 14. Gain and lock | Gain: one knob, one per axis, or none; turn the knob end to end to find it (0–180 %, centre 90 %). Then, on firmware with the DAMPED lock, a **Lock knob** or none: fully down is off, fully up is the strength saved in the current PID profile. Finding a new knob saves 50 % there (firmware 0.0.47 differs: centre is the saved strength and fully up always 100 %), and **No lock knob** removes the knob and sets it to 0. A channel that also switches a mode or a profile is refused, because the firmware ignores the lock knob there; Mode switches refuses the lock knob's channel for the same reason. |
| 15. Mode switches | One screen per mode the flight controller offers (ARM, MANUAL, RATE, TRIM CAPTURE, ATT HOLD, TRAINER, PASSTHROUGH): **Assign** / **Change**, then flick the switch to its on position; **Remove** clears it. Only ARM is required. The RATE and TRIM CAPTURE screens follow one another and explain that they are used together: capture the radio trim in MANUAL or DAMPED so RATE applies it as a surface offset. |
| 16. Flying style | Trainer, Sport, 3D or XA: rates (°/s at full stick, expo) and I-term relax for roll, pitch and yaw, on the current rate and PID profiles. |
| 17. Finish | What the model has (type, surfaces, ESC protocol, throws, style, ARM switch), then the checks before the first flight, and **Save and finish**. |

## Direction

The picture is the model **seen from behind**, as you see it standing behind it,
drawn from the mix: wing, flaps, tailplane or V-tail, and fin. The surfaces the
check moves are highlighted, with arrows for the way they should go. The wizard
flicks the checked axis between centre and the test movement (25 %, or 35, 50 or
15 % with **Move**), one axis at a time: *Flaps down*, *Pitch up*, *Roll right*,
*Yaw right* — only the ones the mix uses.

**Not like this** with more than one surface asks **All of them** or **Only some**.
*Only some* wiggles each servo in turn and asks whether it moved the wrong way
(focus starts on **No**). Then, as in the Configurator:

- one surface wrong on its own axis: its servo is reversed;
- every surface wrong: the axis is inverted (its Axis Throw negated); the flap
  channel has no axis to invert, so each flap servo is reversed;
- a wrong surface that also works another axis (an elevon on the roll check) is
  left alone and the screen says to change its mix in Mixer Rules.

After a fix the same check runs again. The last screen lists what changed.

## How it stays safe

**Everything the wizard holds lapses on its own.** The setup state, ANGLE or
PASSTHROUGH when a step switches them on, mixer and servo overrides, and the
Binding-limits probe are all sent with a timeout and re-sent by the suite's
override keepalive (`lib/override_keepalive.lua`): a 10 s timeout, refreshed every
3 s. A radio that is switched off, or a link that drops, lets the flight
controller drop them within 10 s. The motor spin and the ESC calibration re-send
four times a second against the firmware's own one-second deadline. The spin
stops after 3 seconds; the calibration holds full throttle until **Set zero throttle**
or **Cancel**, and anything that takes you off its screen stops it.

**An armed model is never moved.** The setup state blocks arming while the wizard
is open; the flight controller ignores overrides while armed and refuses the setup
state. If the model is armed, or the setup state is refused, the wizard lets
everything go, greys out the buttons that move things, and the notice says why.

**PASSTHROUGH and MANUAL are flagged** when you switch them on yourself, since they
put the sticks straight on the surfaces.

**Every way out lets go.** Back, the close key, a step change and closing the tool
all release everything the wizard holds. On opening, it also clears overrides left
on by other pages.

## Saving

Changes go to the flight controller as you make them, so the surfaces move straight
away. They are lost at the next power cycle until you save them. Leaving the wizard
with unsaved changes asks whether to **Save** them or **Discard** them; Discard
writes back what was there before every change since the last save. Closing the
tool cannot ask, so it leaves them on the flight controller, unsaved, as other pages
do.

## Source

[Page implementation](../../../src/wfsuite/app/pages/setup_wizard.lua) and one
`app/pages/setup_wizard_<step>.lua` per step. The screens are built by
[app/setup_wizard_ui.lua](../../../src/wfsuite/app/setup_wizard_ui.lua) and the
pictures drawn by [app/setup_wizard_art.lua](../../../src/wfsuite/app/setup_wizard_art.lua).
The rules are ports of the Configurator's: `lib/setup_wizard_surfaces.lua`
(`surfaces.js`), `lib/setup_wizard_controls.lua` (`receiver.js`, `modeRanges.js`,
`trimGain.js`), `lib/setup_wizard_styles.lua` (`styles.js`), `lib/setup_wizard_bus.lua` (`busOutput.js`) and
`lib/setup_wizard_mix.lua` (`Mixer.buildWizardRules()`). Menu conditions come from
`app/menu_data.lua`.

*Documented against WFSuite Ethos 2.3.1.*
