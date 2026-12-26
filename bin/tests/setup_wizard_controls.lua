-- Run from the repository root with Lua 5.4: lua5.4 bin/tests/setup_wizard_controls.lua
-- lib/setup_wizard_controls.lua and lib/setup_wizard_styles.lua are ports of
-- the configurator's src/tabs/setup_wizard/receiver.js, modeRanges.js,
-- trimGain.js and styles.js. These are the configurator's own cases, from
-- scripts/tests/setup-wizard-receiver.test.mjs, setup-wizard-trim-gain.test.mjs
-- and the style and mode-range cases of setup-wizard-surfaces.test.mjs, with
-- the same inputs and expected values. Lists are 1-based here; the channel
-- numbers in them are the same 0-based ones.

local ROOT = "src/wfsuite/"

local failures, checks = 0, 0
local function check(label, ok, detail)
  checks = checks + 1
  if ok then
    print("  ok    " .. label)
  else
    failures = failures + 1
    print("  FAIL  " .. label)
    if detail then print("        " .. tostring(detail)) end
  end
end

local C = assert(loadfile(ROOT .. "lib/setup_wizard_controls.lua"))()
local St = assert(loadfile(ROOT .. "lib/setup_wizard_styles.lua"))()
local function list(t) return table.concat(t, ",") end
local function range(r) return r.start .. "-" .. r["end"] end

-- receiver.js
check("orderLabel AETR", C.orderLabel({0, 1, 3, 2, 4, 5, 6, 7}) == "AETR1234")
check("orderLabel TAER", C.orderLabel({1, 2, 3, 0, 4, 5, 6, 7}) == "TAER1234")
check("mapFromDetected: TEAR on 0-3", list(C.mapFromDetected({2, 1, 3, 0}, 8)) == "2,1,3,0,4,5,6,7")
check("mapFromDetected: sticks on 4-7, aux fills 0-3", list(C.mapFromDetected({4, 5, 6, 7}, 8)) == "4,5,6,7,0,1,2,3")
check("orderLabel of a detected map", C.orderLabel(C.mapFromDetected({2, 1, 3, 0}, 8)) == "TEAR1234")
check("movedChannel: nothing moved", C.movedChannel({0, 0, 0, 0}) == -1)
check("movedChannel: not far enough yet", C.movedChannel({0, 200, 0, 0}) == -1)
check("movedChannel: a clear winner", C.movedChannel({10, 450, 20, 0}) == 1)
check("movedChannel: two together is not clear", C.movedChannel({400, 450, 0, 0}) == -1)
check("movedChannel ignores channels found", C.movedChannel({500, 30, 420, 0}, {0}) == 2)
check("movedChannel: only the found one moved", C.movedChannel({500, 0, 0, 0}, {0}) == -1)
do
  local s, c, a = C.centreFromSamples({{1519, 1520, 1521}, {1520, 1521, 1520}, {1521, 1519, 1520}})
  check("centreFromSamples: 1520 us centre", s == "ok" and c == 1520, s .. " " .. tostring(c))
  check("centreIsOff 1520 vs 1500", C.centreIsOff(1520, 1500))
  check("centreIsOff 1502 vs 1500 is not", not C.centreIsOff(1502, 1500))
  check("centreFromSamples: no samples", C.centreFromSamples({}) == "noSignal")
  check("centreFromSamples: a channel reads 0", C.centreFromSamples({{1500, 0, 1500}}) == "noSignal")
  check("centreFromSamples: a stick moved", C.centreFromSamples({{1500, 1500, 1500}, {1530, 1500, 1500}}) == "moving")
  s, c, a = C.centreFromSamples({{1520, 1540, 1520}})
  check("centreFromSamples: pitch trim off", s == "trim" and c == 1527 and a == 1, s .. " " .. tostring(c) .. " " .. tostring(a))
  check("centreFromSamples: within CENTRE_AGREE_US is fine", C.centreFromSamples({{1518, 1522, 1520}}) == "ok")
  s, c = C.centreFromSamples({{1700, 1700, 1700}})
  check("centreFromSamples: outside the range", s == "range" and c == 1700)
  check("centreFromSamples: only the first n samples", C.centreFromSamples({{1520, 1520, 1520}, {1600, 1500, 1500}}, 1) == "ok")
  check("suggestedCentre: 1520", C.suggestedCentre({{1520, 1520, 1521}}, 1, 1500) == 1520)
  check("suggestedCentre: already right", C.suggestedCentre({{1501, 1500, 1500}}, 1, 1500) == nil)
  check("suggestedCentre: sticks held elsewhere", C.suggestedCentre({{1590, 1590, 1590}}, 1, 1500) == nil)
  check("suggestedCentre: trim off", C.suggestedCentre({{1520, 1540, 1520}}, 1, 1500) == nil)
end

-- modeRanges.js
check("2-position switch, low to high", range(C.rangeForSwitch(1000, 2000)) == "1500-2100")
check("2-position switch, high to low", range(C.rangeForSwitch(2000, 1000)) == "900-1500")
check("3-position: low to middle", range(C.rangeForSwitch(1000, 1500)) == "1250-1750")
check("3-position: middle to high", range(C.rangeForSwitch(1500, 2000)) == "1750-2100")
check("988-2012 endpoints reach the end stops", range(C.rangeForSwitch(988, 2012)) == "1500-2100")

-- trimGain.js: gain only
local function off() return {adjFunction = 0, adjChannel = 0, adjRange1 = {start = 1500, ["end"] = 1500}} end
do
  local g = C.gainRange("pitch", 2)
  check("gain knob: 0-180%, 90% centred", g.adjFunction == 84 and C.mappedValue(g, 1500) == 90
    and C.mappedValue(g, 975) == 0 and C.mappedValue(g, 2025) == 180 and C.mappedValue(g, 2100) == 180)
end
do
  local ranges = {C.gainRange("roll", 1), off(), C.gainRange("yaw", 3), off()}
  check("slotFor reuses the function's own slot", C.slotFor(ranges, 85) == 1 and C.slotFor(ranges, 86) == 3)
  check("slotFor takes the first free one", C.slotFor(ranges, 84) == 2)
  check("slotFor: no room", C.slotFor({C.gainRange("roll", 1)}, 89) == -1)
end
check("gainMode none", C.gainMode({off(), off()}) == "none")
check("gainMode single", C.gainMode({C.gainRange("roll", 2), C.gainRange("pitch", 2), C.gainRange("yaw", 2)}) == "single")
check("gainMode separate", C.gainMode({C.gainRange("roll", 2), C.gainRange("pitch", 3), C.gainRange("yaw", 4)}) == "separate")
do
  local r = C.resetToOff(C.gainRange("roll", 4))
  check("resetToOff clears the function and keeps the channel", r.adjFunction == 0 and r.adjMax == 100
    and r.adjChannel == 4)
end

-- trimGain.js: the DAMPED lock knob
do
  local lock = C.lockRange(3)
  check("lock knob: function 126, mapped", lock.adjFunction == 126 and lock.adjStep == 0 and lock.adjChannel == 3)
  check("a new lock knob centers on 50%", C.lockCentreFor({off()}, 0) == 50 and C.lockCentreFor({off()}, 30) == 50)
  check("a moved lock knob keeps its center", C.lockCentreFor({C.lockRange(2)}, 30) == 30
    and C.lockCentreFor({C.lockRange(2)}, 0) == 50)
  local arm = {id = 0, auxChannelIndex = 1, range = {start = 1500, ["end"] = 2100}}
  local empty = {id = 0, auxChannelIndex = 2, range = {start = 900, ["end"] = 900}}
  local ranges = {C.gainRange("roll", 2), {adjFunction = 2, adjChannel = 3}}
  check("lockBlocker: a mode on the channel", C.lockBlocker(ranges, {arm, empty}, 1) == arm)
  check("lockBlocker: shared with gain is fine", C.lockBlocker(ranges, {arm, empty}, 2) == nil)
  check("lockBlocker: a profile switch", C.lockBlocker(ranges, {arm, empty}, 3) == "profile")
end

-- styles.js, on the wire values (rate deg/s / 5, expo percent)
do
  local rc, pid = {}, {}
  for n = 1, 3 do rc["rcRates_" .. n] = 50; rc["rcExpo_" .. n] = 0 end
  check("no style matches 250/0", St.matchingStyle(rc, pid) == nil)
  local threeD = St.STYLES[3]
  St.applyStyle(threeD, rc, pid)
  check("3D: roll 500 deg/s", St.rateOf(rc, "roll") == 500 and rc.rcRates_1 == 100)
  check("3D: yaw expo 60%", St.expoOf(rc, "yaw") == 60)
  check("3D: relax 7 on pitch, level 15 on yaw", pid.bounceback_1 == 7 and pid.iterm_relax_level_2 == 15)
  check("3D is recognised afterwards", St.matchingStyle(rc, pid) == threeD)
  rc.rcRates_3 = 70
  check("an edited rate is no longer a preset", St.matchingStyle(rc, pid) == nil)
end

-- XA: full stick asks for full surface throw at the default F (65)
do
  local xa = St.STYLES[4]
  check("XA is the fourth style", xa.key == "xa")
  local full = true
  for _, a in ipairs(St.AXES) do
    if 65 * 0.000025 * xa.rate[a] < 1 or xa.rate[a] > 1000 then full = false end
  end
  check("XA: full throw on every axis, within rc_rate 200", full)
  local rc, pid = {}, {}
  St.applyStyle(xa, rc, pid)
  check("XA: roll 800 deg/s, yaw 625", rc.rcRates_1 == 160 and rc.rcRates_3 == 125)
  check("XA is recognised afterwards", St.matchingStyle(rc, pid) == xa)
end

print(string.format("%d checks, %d failed", checks, failures))
os.exit(failures == 0 and 0 or 1)
