-- Configuration -> Flight Tuning -> Tune Advisor page.
--
-- Turns the FC's in-flight statistics (lib/msp_tune_advisor.lua,
-- wingflight-firmware flight/tune_advisor.c) into concrete changes, one axis
-- at a time: what was measured in DAMPED, which setting to change (named by
-- the page it lives on), and why. The firmware only measures; the rules
-- below are the advice, kept here so they can change without a flash.
--
-- The statistics come from the saved flights, not from the FC:
-- tasks/tune_history.lua saves each flight on disarm and clears the FC, and
-- this page combines the last few flights flown on the current tune
-- (lib/tune_history.lua). The aircraft is the session's mcuId. The FC is
-- asked once, on open and on Reload, only to learn whether its firmware has
-- the tune advisor at all.
--
-- Rules, per axis, the first of the first two that applies and then the third:
-- - Wobble: the axis swings regularly while the stick is held still. The gain
--   is too high: P and D down by a fifth, never below half the pilot's own P.
-- - Stops: the model bounces back after a stop. Too little damping: P up by a
--   fifth, at most 50% above the pilot's own P (the value before this page's
--   own P changes, from changes.csv). When the gyro was at its limit in half
--   the stops or more, more P does nothing, so gyro authority goes up instead. P that
--   this page lowered for a wobble is not raised again: no gain fits both.
-- - Stick: the gyro damps the turn the stick asks for too, unless
--   damped_stick_rate tells it how fast the model turns. Where it takes a
--   tenth of the stick or more, that is set to half the turn measured, and to all
--   of it if the next flights still show a loss: set too high, the model feels
--   loose. It is in deg/s, which pilots are not asked to understand, so the
--   page shows no number.
-- - A change whose new value is outside the range the FC accepts is not
--   given at all: clamping would give a different change from the one the data
--   asks for. The reasons then say a setting is at its limit.
--
-- Clear (header Tool button) erases the saved flights and resets the FC's
-- statistics.
--
-- Apply (header Save button) writes the shown axis's changes to the FC. It
-- reads PID tuning and the base mode config, checks each read is complete and
-- that the FC still holds the tune the flights were flown on (the same
-- profiles, the advised settings, and the firmware's own hash of every setting
-- that acts on the axis), changes only the advised fields, writes, commits to
-- EEPROM and reads back to confirm.
-- Anything unexpected stops it before the write. The progress dialog names
-- each stage. The saved flights are kept: the next flight is on a new tune, so
-- tune_history.aggregate() starts again from it, and the firmware resets its
-- statistics when it arms on a changed tune. changes.csv beside the history
-- records each value replaced.
--
-- The header and Axis selector are form fields; everything below them is
-- painted (see open()), like app/pages/logs.lua's graph view. Narrow screens
-- (480 wide: X18, X10) cannot always fit every reason, so a Changes/Why
-- selector beside Axis switches to a view of the reasons alone.

local requireModule = package.loaded["wfsuite.lib.require"] or assert(loadfile("lib/require.lua"))()
local pageModules = requireModule("app/page_modules.lua")

-- Codec only this page uses (msp_status/msp_eeprom are shared); freed when
-- the page closes, as app/page_runtime.lua's unloadPackageKeys does. The other
-- modules the background task also uses are freed only if they were not
-- already loaded before this visit (app/setup_wizard_ui.lua's notLoaded()
-- pattern). tasks/tune_history.lua looks them up in package.loaded on each
-- use instead of keeping its own reference, so freeing them here while a
-- capture has used them does not leave a second copy behind.
local UNLOAD_PACKAGE_KEYS = {
  "wfsuite.lib.msp_pid_tuning",
}
for _, key in ipairs({
  "wfsuite.lib.msp_tune_advisor",
  "wfsuite.lib.tune_history",
  "wfsuite.lib.tune_history_reader",
  "wfsuite.lib.msp_base_mode_config",
}) do
  if package.loaded[key] == nil then UNLOAD_PACKAGE_KEYS[#UNLOAD_PACKAGE_KEYS + 1] = key end
end
local function unloadPageModules()
  pageModules.release(UNLOAD_PACKAGE_KEYS)
end

local bus = requireModule("lib/bus.lua")
local closeKey = requireModule("app/close_key.lua")
local header = requireModule("app/header.lua")
local tuneAdvisor = requireModule("lib/msp_tune_advisor.lua")
local tuneHistory = requireModule("lib/tune_history.lua")
local historyReader = requireModule("lib/tune_history_reader.lua")
local fieldLayout = requireModule("app/field_layout.lua")
local progressDialog = requireModule("app/progress_dialog.lua")
local pidTuning = requireModule("lib/msp_pid_tuning.lua")
local eeprom = requireModule("lib/msp_eeprom.lua")
local statusMsp = requireModule("lib/msp_status.lua")
local baseModeConfig = requireModule("lib/msp_base_mode_config.lua")

local PAGE_TITLE = "@i18n(app.modules.tune_advisor.name)@"
local BTN_OK = "@i18n(app.btn_ok)@"
local BTN_CANCEL = "@i18n(app.btn_cancel)@"

local T = {
  axis = "@i18n(app.modules.tune_advisor.axis)@",
  data = "@i18n(app.modules.tune_advisor.data)@",
  dataFlightsFmt = "@i18n(app.modules.tune_advisor.data_flights_fmt)@",
  noAircraft = "@i18n(app.modules.tune_advisor.no_aircraft)@",
  unsupported = "@i18n(app.modules.tune_advisor.unsupported)@",
  reading = "@i18n(app.modules.tune_advisor.reading)@",
  loading = "@i18n(app.msg_loading)@",
  notRead = "@i18n(app.modules.tune_advisor.not_read)@",
  otherProfileFmt = "@i18n(app.modules.tune_advisor.other_profile_fmt)@",
  otherPidFmt = "@i18n(app.modules.tune_advisor.other_pid_fmt)@",
  otherRateFmt = "@i18n(app.modules.tune_advisor.other_rate_fmt)@",
  clearPrompt = "@i18n(app.modules.tune_advisor.clear_prompt)@",
  stick = "@i18n(app.modules.tune_advisor.stick)@",
  stops = "@i18n(app.modules.tune_advisor.stops)@",
  wobble = "@i18n(app.modules.tune_advisor.wobble)@",
  changes = "@i18n(app.modules.tune_advisor.changes)@",
  changesShort = "@i18n(app.modules.tune_advisor.changes_short)@",
  moreWhy = "@i18n(app.modules.tune_advisor.more_why)@",
  why = "@i18n(app.modules.tune_advisor.why)@",

  moreFmt = "@i18n(app.modules.tune_advisor.resp_more_fmt)@",
  uneven = "@i18n(app.modules.tune_advisor.resp_uneven)@",
  stickLossFmt = "@i18n(app.modules.tune_advisor.stick_loss_fmt)@",
  wobbleNone = "@i18n(app.modules.tune_advisor.wobble_none)@",
  wobbleFmt = "@i18n(app.modules.tune_advisor.wobble_fmt)@",
  stopsMoreFmt = "@i18n(app.modules.tune_advisor.stops_more_fmt)@",
  stopsValueFmt = "@i18n(app.modules.tune_advisor.stops_value_fmt)@",

  actFlyRoll = "@i18n(app.modules.tune_advisor.act_fly_roll)@",
  actFlyPitch = "@i18n(app.modules.tune_advisor.act_fly_pitch)@",
  actFlyYaw = "@i18n(app.modules.tune_advisor.act_fly_yaw)@",
  actPFmt = "@i18n(app.modules.tune_advisor.act_p_fmt)@",
  actDFmt = "@i18n(app.modules.tune_advisor.act_d_fmt)@",
  actAuthorityFmt = "@i18n(app.modules.tune_advisor.act_authority_fmt)@",
  actStickFmt = "@i18n(app.modules.tune_advisor.act_stick_fmt)@",
  actNone = "@i18n(app.modules.tune_advisor.act_none)@",

  whyMore = "@i18n(app.modules.tune_advisor.why_more)@",
  whyUneven = "@i18n(app.modules.tune_advisor.why_uneven)@",
  whyWobbleFmt = "@i18n(app.modules.tune_advisor.why_wobble_fmt)@",
  whyWobbleHigh = "@i18n(app.modules.tune_advisor.why_wobble_high)@",
  whyPMinFmt = "@i18n(app.modules.tune_advisor.why_p_min_fmt)@",
  whyBrakeFmt = "@i18n(app.modules.tune_advisor.why_brake_fmt)@",
  whyCappedFmt = "@i18n(app.modules.tune_advisor.why_capped_fmt)@",
  whyLowered = "@i18n(app.modules.tune_advisor.why_lowered)@",
  whyStickFmt = "@i18n(app.modules.tune_advisor.why_stick_fmt)@",
  whyOk = "@i18n(app.modules.tune_advisor.why_ok)@",
  whyLimit = "@i18n(app.modules.tune_advisor.why_limit)@",
  whyPMaxFmt = "@i18n(app.modules.tune_advisor.why_p_max_fmt)@",
  whyAuthorityMaxFmt = "@i18n(app.modules.tune_advisor.why_authority_max_fmt)@",

  applyHint = "@i18n(app.modules.tune_advisor.apply_hint)@",
  applyPrompt = "@i18n(app.modules.tune_advisor.apply_prompt)@",
  applied = "@i18n(app.modules.tune_advisor.applied)@",
  stageRead = "@i18n(app.modules.tune_advisor.stage_read)@",
  stageWrite = "@i18n(app.modules.tune_advisor.stage_write)@",
  stageSave = "@i18n(app.modules.tune_advisor.stage_save)@",
  stageVerify = "@i18n(app.modules.tune_advisor.stage_verify)@",
  errRead = "@i18n(app.modules.tune_advisor.err_read)@",
  errChanged = "@i18n(app.modules.tune_advisor.err_changed)@",
  errArmed = "@i18n(app.modules.tune_advisor.err_armed)@",
  errWrite = "@i18n(app.modules.tune_advisor.err_write)@",
  errSave = "@i18n(app.modules.tune_advisor.err_save)@",
  errVerify = "@i18n(app.modules.tune_advisor.err_verify)@",
  errSwitched = "@i18n(app.modules.tune_advisor.err_switched)@",
}

-- {label, axis}: axis is the FC's 1-based axis (1 roll, 2 pitch, 3 yaw)
local AXES = {
  {"@i18n(app.modules.tune_advisor.roll)@", 1},
  {"@i18n(app.modules.tune_advisor.pitch)@", 2},
  {"@i18n(app.modules.tune_advisor.yaw)@", 3},
}
local AXIS_ROLL, AXIS_PITCH = 1, 2

-- Stick: the turn it gives and what the gyro takes of it
local TURN_MIN_COUNT = 1000     -- 10 s of flight with the stick out
local TURN_MIN_CORR = 0.85
local STICK_LOSS_BAD = 0.1
local STICK_RATE_SLACK = 0.85   -- set already, and within 15% of the turn: left alone
local STICK_RATE_STEP = 10      -- deg/s
local STICK_RATE_FIRST = 0.5    -- share of the turn set first

-- Stick releases
local STOPS_MIN = 10
local REBOUND_BAD = 0.12
local CAPPED_SHARE = 0.5

-- Wobble, in 100 Hz samples with the stick held still
local STEADY_MIN = 1000
local WOBBLE_BAD = 0.05
local HIGH_THROTTLE_RATIO = 2   -- wobble share at 60%+ throttle against the whole flight's

local STEP_UP = 1.2
local STEP_DOWN = 0.8
local AUTHORITY_STEP = 1.25
local RAISE_MAX = 1.5           -- P and gyro authority at most 50% above the pilot's own
local LOWER_MAX = 0.5           -- P at most 50% below

local MAX_ACTIONS = 3
local MAX_WHYS = 3

-- Apply: the FC messages holding the tune, read and written in this order
local SOURCES = {
  {key = "tuning", codec = pidTuning},
  -- Up to and with the stick rates (firmware with this page's statistics has them)
  {key = "base", codec = baseModeConfig, minBytes = 22},
}
local SOURCE_BY_KEY = {}
for _, source in ipairs(SOURCES) do SOURCE_BY_KEY[source.key] = source end
local AXIS_FIELDS = {"roll", "pitch", "yaw"}
-- The simulator's MSP fixtures do not change on a write, so a read-back
-- there cannot show the new values
local IS_SIM = system.getVersion().simulation == true
-- MSP_STATUS bytes up to current_control_rate_profile_index (lib/msp_status.lua)
local STATUS_MIN_BYTES = 26
-- Attempts per Apply write, as many as the MSP queue's own (1 + 5 retries)
local WRITE_ATTEMPTS = 6

-- Where a tune_history TUNE_KEYS value lives on the FC: source key, field name
local function fcField(key, axis)
  local name = AXIS_FIELDS[axis]
  if key == "authority" then return "base", name .. "_gyro_authority" end
  if key == "stickRate" then return "base", name .. "_stick_rate" end
  return "tuning", name .. "_" .. string.lower(key)
end

-- Whether value is one the FC accepts for that setting
local function inRange(key, axis, value)
  local src, field = fcField(key, axis)
  local meta = SOURCE_BY_KEY[src].codec.FIELD_META[field]
  return meta ~= nil and value >= meta.min and value <= meta.max
end

-- Bytes a reply must hold to carry every field: the codecs read a missing
-- byte as 0, so a short reply would decode to a plausible tune of zeros.
-- lib/msp_pid_tuning.lua's fields are all U16.
SOURCE_BY_KEY.tuning.minBytes = 2 * #pidTuning.FIELDS

local function round(v)
  return math.floor(v + 0.5)
end

-- The share of the steady flight spent in a wobble, the steady samples, and
-- whether it is mostly at high throttle
local function wobbleOf(a)
  local steady, wobble = 0, 0
  for i = 1, #a.wobBands do
    steady = steady + a.wobBands[i].steady
    wobble = wobble + a.wobBands[i].wobble
  end
  if steady == 0 then return 0, 0, false end
  local share, high = wobble / steady, a.wobBands[#a.wobBands]
  return share, steady, high.steady > 0 and high.steady < steady
    and high.wobble / high.steady >= HIGH_THROTTLE_RATIO * share
end

local function percentDone(count, needed)
  return string.format(T.moreFmt, math.floor(100 * count / needed))
end

-- Fills actions/whys/changes (cleared by the caller) for one axis; returns
-- the Stick, Stops and Wobble values. changes holds what Apply writes, one
-- {key, from, to, text} per setting action: key is a tune_history TUNE_KEYS
-- name, text the action line.
--
-- own is the pilot's own P and gyro authority on this axis
-- (tune_history.pilotValue()); own.lowered: this page lowered P to where it is.
--
-- At most one of the wobble and stop rules gives changes (P with D), and the
-- stick rule one more: they always fit in MAX_ACTIONS.
local function advise(a, axis, name, own, actions, whys, changes)
  local function act(s) if #actions < MAX_ACTIONS then actions[#actions + 1] = s end end
  local function why(s) if #whys < MAX_WHYS then whys[#whys + 1] = s end end
  local function change(text, key, from, to)
    act(text)
    changes[#changes + 1] = {key = key, from = from, to = to, text = text}
  end
  local limited = false
  local function atLimit()
    if not limited then limited = true; why(T.whyLimit) end
  end
  local function percentOff(value, from) return round(math.abs(value / from - 1) * 100) end

  -- Wobble: too much gain. First, as it is the one that can get worse in the air
  local share, steady, high = wobbleOf(a)
  local wobbling = false
  local wobble
  if steady < STEADY_MIN then
    wobble = percentDone(steady, STEADY_MIN)
  elseif share < WOBBLE_BAD then
    wobble = T.wobbleNone
  else
    wobbling = true
    wobble = string.format(T.wobbleFmt, round(share * 100), round(a.wobbleHz))
    why(string.format(T.whyWobbleFmt, round(a.wobbleHz)))
    local newP = math.min(round(a.P * STEP_DOWN), a.P - 1)
    local newD = math.min(round(a.D * STEP_DOWN), a.D - 1)
    if a.P > 0 and newP < own.P * LOWER_MAX then
      if a.P < own.P then why(string.format(T.whyPMinFmt, percentOff(a.P, own.P))) else atLimit() end
    else
      if newP >= 0 then change(string.format(T.actPFmt, name, a.P, newP), "P", a.P, newP) end
      if newD >= 0 then change(string.format(T.actDFmt, name, a.D, newD), "D", a.D, newD) end
      if high then why(T.whyWobbleHigh) end
    end
  end

  -- Stops: rebound after a release. Too little damping
  local stops
  if a.releases < STOPS_MIN then
    stops = string.format(T.stopsMoreFmt, a.releases, STOPS_MIN)
  else
    local rebound = round(a.meanRebound * 100)
    stops = string.format(T.stopsValueFmt, rebound)
    if a.meanRebound >= REBOUND_BAD and not wobbling then
      if a.cappedStops >= CAPPED_SHARE * a.releases then
        local new = math.max(round(a.authority * AUTHORITY_STEP), a.authority + 1)
        why(string.format(T.whyCappedFmt, rebound))
        if not inRange("authority", axis, new) then
          atLimit()
        elseif new > own.authority * RAISE_MAX then
          if a.authority > own.authority then
            why(string.format(T.whyAuthorityMaxFmt, percentOff(a.authority, own.authority)))
          else
            atLimit()
          end
        else
          change(string.format(T.actAuthorityFmt, name, a.authority, new), "authority", a.authority, new)
        end
      elseif own.lowered then
        why(string.format(T.whyBrakeFmt, rebound))
        why(T.whyLowered)
      else
        local newP = math.max(round(a.P * STEP_UP), a.P + 1)
        why(string.format(T.whyBrakeFmt, rebound))
        if not inRange("P", axis, newP) then
          atLimit()
        elseif newP > math.floor(own.P * RAISE_MAX) then
          -- Already raised as far as this page goes; a P of 0 or 1 gets no raise
          if a.P > own.P and own.P > 0 then
            why(string.format(T.whyPMaxFmt, percentOff(a.P, own.P)))
          else
            atLimit()
          end
        else
          change(string.format(T.actPFmt, name, a.P, newP), "P", a.P, newP)
        end
      end
    end
  end

  -- Stick: what the gyro takes of it in a turn
  local stick
  local uneven = false
  if a.turnCount < TURN_MIN_COUNT then
    stick = percentDone(a.turnCount, TURN_MIN_COUNT)
  else
    local loss = round(a.stickLoss * 100)
    stick = string.format(T.stickLossFmt, loss)
    if a.stickLoss >= STICK_LOSS_BAD then
      local turn = round(a.turnRate / STICK_RATE_STEP) * STICK_RATE_STEP
      local new = round(STICK_RATE_FIRST * turn / STICK_RATE_STEP) * STICK_RATE_STEP
      if a.stickRate >= STICK_RATE_SLACK * new then new = turn end
      if a.turnCorr < TURN_MIN_CORR then
        stick = T.uneven
        uneven = true
      elseif a.stickRate < STICK_RATE_SLACK * new and inRange("stickRate", axis, turn) then
        change(string.format(T.actStickFmt, name), "stickRate", a.stickRate, new)
        why(string.format(T.whyStickFmt, loss))
      end
    end
  end

  if #actions == 0 and #whys == 0 then
    if a.turnCount < TURN_MIN_COUNT or a.releases < STOPS_MIN or steady < STEADY_MIN then
      act(axis == AXIS_ROLL and T.actFlyRoll or axis == AXIS_PITCH and T.actFlyPitch or T.actFlyYaw)
      why(T.whyMore)
    else
      act(T.actNone)
      why(uneven and T.whyUneven or T.whyOk)
    end
  elseif #actions == 0 then
    act(T.actNone)
  end

  return stick, stops, wobble
end

-- Painted layout below the form (the header and Axis selector are form
-- fields). Form lines each take a full touch-target row, which left large
-- gaps around short text lines; painting packs the text at font height.
local PAD_X = 8
local VALUE_COL = 0.42          -- value column, fraction of the width
local SECTION_GAP = 0.6         -- extra space before a heading, in line heights
local COMPACT_WIDTH = 600       -- narrower screens show one section at a time
local LINE_PAD = 4              -- pixels between lines
local LINE_PAD_COMPACT = 2
local OVERFLOW_MARK = "..."

local SECTION_CHANGES, SECTION_WHY = 1, 2

local cachedColors, cachedDark = nil, nil

-- Theme colours, rebuilt only when the radio switches light/dark
local function colors()
  local isDark = lcd.darkMode()
  if cachedColors and cachedDark == isDark then return cachedColors end
  cachedDark = isDark
  cachedColors = {
    text = isDark and lcd.RGB(235, 235, 235) or lcd.RGB(20, 20, 20),
    muted = isDark and lcd.GREY(170) or lcd.GREY(90),
    accent = isDark and lcd.RGB(255, 170, 0) or lcd.RGB(200, 90, 0),
    rule = isDark and lcd.GREY(70) or lcd.GREY(200),
  }
  return cachedColors
end

local function isContinuationByte(b)
  return b ~= nil and b >= 0x80 and b < 0xC0
end

-- Bytes of the longest leading piece of word no wider than maxW, cut on a
-- UTF-8 character boundary; at least one character
local function fitBytes(word, maxW)
  for n = #word - 1, 1, -1 do
    if not isContinuationByte(word:byte(n + 1)) and lcd.getTextSize(word:sub(1, n)) <= maxW then
      return n
    end
  end
  local n = 1                     -- not even one character fits: take one anyway
  while isContinuationByte(word:byte(n + 1)) do n = n + 1 end
  return n
end

-- Word-wrap text into lines no wider than maxW (in the current lcd.font).
-- A word too wide for a line of its own (a long token in a translation) is
-- cut into pieces that fit: drawText does not clip.
local function wrapInto(out, text, maxW)
  local line = ""
  for word in text:gmatch("%S+") do
    local candidate = (line == "") and word or (line .. " " .. word)
    if lcd.getTextSize(candidate) <= maxW then
      line = candidate
    else
      if line ~= "" then out[#out + 1] = line end
      while lcd.getTextSize(word) > maxW do
        local n = fitBytes(word, maxW)
        if n >= #word then break end
        out[#out + 1] = word:sub(1, n)
        word = word:sub(n + 1)
      end
      line = word
    end
  end
  if line ~= "" then out[#out + 1] = line end
end

local function clearList(list)
  for i = #list, 1, -1 do list[i] = nil end
end

-- A setting the Apply record holds no row for
local NO_ROWS = {}

local function open(opts)
  opts = opts or {}
  local disposed = false
  local headerHandle = nil
  local probing = false
  local unsupported = false       -- the FC refused the command: until Reload
  -- tasks/tune_history.lua's capture: "reading" (a flight since the disarm
  -- not saved yet), "failed" (it gave up until the next disarm) or "idle"
  local capture = "idle"
  local toolEnabled = nil
  local mcuId = nil               -- the session's aircraft
  local flights = nil             -- the saved flights, nil until loaded
  local changeLog = nil           -- the Apply record by setting (reader.byKey), loaded with flights
  local loader = nil              -- lib/tune_history_reader.lua while it reads them
  local deferredLoad = false      -- a read asked for, or stopped, while the capture is reading
  local deferredProbe = false     -- a probe asked for while the capture is reading
  local selected = 1              -- index into AXES
  local section = SECTION_CHANGES -- compact screens only
  local actions, whys = {}, {}
  local compact = lcd.getWindowSize() < COMPACT_WIDTH
  local link = {connected = false, armed = false, pidProfile = nil, rateProfile = nil}

  -- What paint shows. layout (the wrapped lines) is rebuilt on the next
  -- paint after a change, never on a paint with nothing new. changes and
  -- tune (the tune the advice is for) are what Apply writes and checks.
  -- flownPid, flownRate: the profiles the newest flight names, nil when it does not
  -- name them. Apply holds the FC to these.
  local view = {data = "-", stick = "-", stops = "-", wobble = "-", actions = {}, whys = {}, layout = nil,
    axis = nil, changes = {}, tune = {}, hash = 0, flownPid = nil, flownRate = nil}

  -- Apply state. applying is set from the press until the wakeup handler
  -- takes applyResult (true, or the error text) set by the MSP callbacks;
  -- applyStage is the progress dialog message, also shown from wakeup.
  local applying = nil
  local applyDialog = nil
  local applyResult = nil
  local applyStage, shownStage = nil, nil
  local applied = {}              -- by axis: written since the flights were loaded
  local saveEnabled = nil

  -- MSP replies and bus events arrive in the background task, where
  -- lcd.invalidate() does not reach this page's window: flag it and
  -- invalidate from our own wakeup (as app/pages/curves.lua and logs.lua do).
  local needsPaint = false
  local function changed()
    view.layout = nil
    needsPaint = true
  end

  local function showOnly(text)
    view.data, view.stick, view.stops, view.wobble = text, "-", "-", "-"
    clearList(view.actions)
    clearList(view.whys)
    clearList(view.changes)
    changed()
  end

  -- The pilot's own value of one setting on this axis (tune_history.pilotValue()),
  -- following only that setting's rows of the Apply record
  local function ownValue(axis, key, value)
    local rows = changeLog and changeLog[axis .. "|" .. key] or NO_ROWS
    return tuneHistory.pilotValue(rows, axis, key, value)
  end

  -- The hint that the advice was flown on other profiles, naming only those the
  -- radio knows: a profile the flight and the telemetry both lack is not named
  local function otherProfileText(pid, rate)
    if pid and rate then return string.format(T.otherProfileFmt, pid, rate) end
    if pid then return string.format(T.otherPidFmt, pid) end
    return string.format(T.otherRateFmt, rate)
  end

  local function render()
    if disposed then return end
    if unsupported then showOnly(T.unsupported) return end
    if not mcuId then showOnly(T.noAircraft) return end
    -- The advice would change in a few seconds: show none until it does
    if capture == "reading" then showOnly(T.reading) return end
    if loader then showOnly(T.loading) return end
    if not flights then return end

    local axis = AXES[selected][2]
    local a, used, seconds = tuneHistory.aggregate(flights, axis)
    view.data = string.format(T.dataFlightsFmt, math.floor(seconds / 60), seconds % 60,
      used, tuneHistory.MAX_FLIGHTS)

    clearList(actions)
    clearList(whys)
    clearList(view.changes)
    view.flownPid, view.flownRate = nil, nil
    local own = {
      P = ownValue(axis, "P", a.P),
      authority = ownValue(axis, "authority", a.authority),
      lowered = tuneHistory.wasLowered(changeLog and changeLog[axis .. "|P"] or NO_ROWS, axis, "P", a.P),
    }
    view.stick, view.stops, view.wobble = advise(a, axis, AXES[selected][1], own, actions, whys, view.changes)
    view.axis = axis
    for _, k in ipairs(tuneHistory.TUNE_KEYS) do view.tune[k] = a[k] end
    view.hash = a.hash
    local newestFlight = flights[#flights]
    local newest = newestFlight and newestFlight.axes and newestFlight.axes[axis]
    clearList(view.actions)
    clearList(view.whys)
    if applied[axis] then
      -- The advice was for the tune just replaced: nothing to do but fly
      clearList(view.changes)
      view.actions[1] = T.applied
    else
      for i = 1, #actions do view.actions[i] = actions[i] end
      for i = 1, #whys do view.whys[i] = whys[i] end
      -- After the changes, so the compact Changes view never cuts it
      if #view.changes > 0 then
        -- A flight can be flown on one profile and landed on another (tasks/tune_history.lua).
        -- Save writes to the active profiles: not the ones this advice is for then
        local knownPid = newest and (newest.pidProfile or 0) > 0 and newest.pidProfile or nil
        local knownRate = newest and (newest.rateProfile or 0) > 0 and newest.rateProfile or nil
        view.flownPid, view.flownRate = knownPid, knownRate
        local flownPid = knownPid or link.pidProfile
        local flownRate = knownRate or link.rateProfile
        local otherPid = link.pidProfile ~= nil and link.pidProfile ~= flownPid
        local otherRate = link.rateProfile ~= nil and link.rateProfile ~= flownRate
        if not IS_SIM and (otherPid or otherRate) then
          clearList(view.changes)
          view.actions[#view.actions + 1] = otherProfileText(flownPid, flownRate)
        else
          view.actions[#view.actions + 1] = T.applyHint
        end
      end
    end
    if capture == "failed" then table.insert(view.actions, 1, T.notRead) end
    changed()
  end

  local function stopLoad()
    if loader then loader:close() end
    loader = nil
  end

  -- Starts reading the saved flights and the Apply record, or with
  -- changesOnly the record alone. Nothing is parsed here: the page's wakeup
  -- steps the reader and renders once it is done. load() also runs from bus
  -- handlers, inside the background task's tick, where parsing both files in
  -- one go passed Ethos' 20000-instruction limit (issue #322).
  local function load(changesOnly)
    stopLoad()
    if not changesOnly then
      flights = nil
      for k in pairs(applied) do applied[k] = nil end
    end
    changeLog = nil
    -- flights is still nil when this replaces a read that had not finished
    -- render() shows the capture until it ends, so a read started now would only
    -- hold the parsed files beside it: onCaptureState() starts it afterwards
    deferredLoad = mcuId ~= nil and capture == "reading"
    if mcuId and not deferredLoad then loader = historyReader.new(mcuId, flights == nil, true) end
    render()
  end

  -- Wakeup side of load()
  local function stepLoad()
    if not loader or not loader:step() then return end
    flights, changeLog = loader.flights or flights, loader.byKey
    loader = nil
    render()
  end

  -- reason true is the FC's MSP error reply: firmware without the command.
  -- refused is a layout this suite does not know: firmware that measured
  -- RATE. Any other reason is the link: the saved flights do not need it.
  local function onProbeData()
    probing = false
  end

  local function onProbeError(reason, refused)
    probing = false
    if disposed or (reason ~= true and not refused) then return end
    unsupported = true
    render()
  end

  local function probe()
    if disposed or probing or not mcuId then return end
    -- The capture paces its requests so telemetry keeps flowing, and a reply
    -- carries only the command number: ask once the capture has ended
    deferredProbe = capture == "reading"
    if deferredProbe then return end
    probing = true
    bus.publish("msp.request", tuneAdvisor.buildReadMessage(1, onProbeData, onProbeError))
  end

  local function onSession(snapshot)
    if disposed then return end
    local profileChanged = false
    if snapshot then
      link.connected = snapshot.connected == true
      link.armed = snapshot.isArmed == true
      profileChanged = link.pidProfile ~= snapshot.pidProfile or link.rateProfile ~= snapshot.rateProfile
      link.pidProfile, link.rateProfile = snapshot.pidProfile, snapshot.rateProfile
    end
    -- A link loss keeps the aircraft: its saved flights do not need the link
    local nextMcuId = snapshot and snapshot.mcuId or nil
    if nextMcuId == nil or nextMcuId == mcuId then
      -- Whether the advice can be saved depends on the active profiles
      if profileChanged then render() end
      return
    end
    mcuId = nextMcuId
    unsupported = false
    load()
    probe()
  end

  local function onSaved(savedMcuId)
    if disposed or savedMcuId ~= mcuId then return end
    load()
  end

  local function onCaptureState(nextState)
    if disposed or nextState == capture then return end
    capture = nextState
    if nextState == "reading" then
      -- Stop a read under way; it starts again when the capture ends
      if loader then
        stopLoad()
        deferredLoad = true
      end
      render()
      return
    end
    -- true keeps the flights and the applied marks when only the Apply record
    -- was wanted; a full load() has already dropped the flights, so they are read too
    if deferredLoad then load(true) else render() end
    if deferredProbe then probe() end
  end

  local function unsubscribe()
    bus.unsubscribe("session.update", onSession)
    bus.unsubscribe("tune_history.saved", onSaved)
    bus.unsubscribe("tune_history.state", onCaptureState)
  end

  local function clear()
    if disposed or not mcuId then return end
    tuneHistory.erase(mcuId)
    bus.publish("msp.request", tuneAdvisor.buildClearMessage(nil, nil))
    load()
  end

  -- Apply (header Save). Each step runs from the previous one's MSP reply;
  -- any failure ends it through finish(), and the wakeup handler reports.
  local function canApply()
    return not applying and not unsupported and mcuId ~= nil and link.connected
      and not link.armed and capture ~= "reading" and #view.changes > 0
  end

  local function finish(result)
    if disposed or not applying or applyResult ~= nil then return end
    applyResult = result
  end

  -- Reads every source into `into`; fails with errText on an error or a
  -- reply too short to hold every field
  local function readAll(index, into, errText, onDone)
    if disposed or not applying or applyResult ~= nil then return end
    local source = SOURCES[index]
    if not source then onDone() return end
    local msg = source.codec.buildReadMessage(function(data)
      into[source.key] = data
      readAll(index + 1, into, errText, onDone)
    end, function() finish(errText) end)
    local decode = msg.processReply
    msg.processReply = function(self, buf)
      if type(buf) ~= "table" or #buf < source.minBytes then finish(errText) return end
      decode(self, buf)
    end
    bus.publish("msp.request", msg)
  end

  -- The FC writes a PID or rate record into whichever profile is active when
  -- the write arrives, so the profiles are asked of the FC (MSP_STATUS: the
  -- telemetry value can lag or be absent) before the reads, before each write,
  -- before the EEPROM commit and after the read-back (rfsuite issue #2808).
  -- The first answer must be the profiles the advice was made on, where
  -- telemetry has shown them, and every later one the same as the first.
  -- failText ends the Apply when the FC does not answer, changedText when
  -- the profiles differ.
  local function checkProfiles(failText, changedText, onSame)
    if disposed or not applying or applyResult ~= nil then return end
    local msg = statusMsp.buildReadMessage(function(status)
      if disposed or not applying or applyResult ~= nil then return end
      local pid = status.current_pid_profile_index + 1
      local rate = status.current_control_rate_profile_index + 1
      if applying.fcPid == nil then
        -- The simulator's MSP_STATUS fixture is not its telemetry profile
        if not IS_SIM and ((applying.pidProfile ~= nil and pid ~= applying.pidProfile)
            or (applying.rateProfile ~= nil and rate ~= applying.rateProfile)) then
          finish(changedText)
          return
        end
        applying.fcPid, applying.fcRate = pid, rate
      elseif pid ~= applying.fcPid or rate ~= applying.fcRate then
        finish(changedText)
        return
      end
      onSame()
    end, function() finish(failText) end)
    local decode = msg.processReply
    msg.processReply = function(self, buf)
      if type(buf) ~= "table" or #buf < STATUS_MIN_BYTES then finish(failText) return end
      decode(self, buf)
    end
    bus.publish("msp.request", msg)
  end

  local function verify()
    if disposed or not applying then return end
    applyStage = T.stageVerify
    local readBack = {}
    readAll(1, readBack, T.errVerify, function()
      -- A read-back from another profile confirms nothing
      checkProfiles(T.errVerify, T.errVerify, function()
        if not IS_SIM then
          for _, c in ipairs(applying.changes) do
            local src, field = fcField(c.key, applying.axis)
            if readBack[src][field] ~= c.to then finish(T.errVerify) return end
          end
        end
        finish(true)
      end)
    end)
  end

  local function write()
    local data, axis = applying.data, applying.axis
    -- The FC must still hold the tune the advice was worked out for
    if link.armed then finish(T.errArmed) return end
    if link.pidProfile ~= applying.linkPid or link.rateProfile ~= applying.linkRate then
      finish(T.errChanged) return
    end
    for k, value in pairs(applying.tune) do
      local src, field = fcField(k, axis)
      if data[src][field] ~= value then finish(T.errChanged) return end
    end
    local dirty = {}
    for _, c in ipairs(applying.changes) do
      local src, field = fcField(c.key, axis)
      if data[src][field] ~= c.from or not inRange(c.key, axis, c.to) then finish(T.errChanged) return end
      data[src][field] = c.to
      dirty[src] = true
    end

    applyStage = T.stageWrite
    -- Until the first write is sent, a stop changes nothing
    local sent = false
    -- Each write leaves the queue once (maxRetries = 0) and is resent from
    -- here, after the profiles are checked again: the queue's own resend, up
    -- to seconds later, could reach a profile selected since the check.
    local function writeNext(index, attempt)
      if disposed or not applying then return end
      local source = SOURCES[index]
      if not source then
        -- Every write was acknowledged: the FC holds the changes from here on,
        -- whatever the commit and the read-back answer (rotorflight-lua-ethos-suite #2837)
        applying.allWritten = true
        checkProfiles(T.errWrite, T.errSwitched, function()
          applyStage = T.stageSave
          -- A failed commit is not a failed save: its answer can be lost
          -- after the FC stored the values, and an armed FC that refuses it
          -- marks the config dirty and stores it at the disarm.
          bus.publish("msp.request", eeprom.buildWriteMessage(verify, function()
            finish(T.errSave)
          end))
        end)
        return
      end
      if not dirty[source.key] then writeNext(index + 1, 1) return end
      checkProfiles(sent and T.errWrite or T.errRead, sent and T.errSwitched or T.errChanged, function()
        sent = true
        local msg = source.codec.buildWriteMessage(data[source.key],
          function() writeNext(index + 1, 1) end,
          function()
            if attempt < WRITE_ATTEMPTS then writeNext(index, attempt + 1) else finish(T.errWrite) end
          end)
        msg.maxRetries = 0
        bus.publish("msp.request", msg)
      end)
    end
    -- Every other setting that acts on the axis (throw, expo, master gain...) must be as flown
    -- too. The FC says so itself: with its statistics cleared after the capture it answers with
    -- the hash of the active tune.
    checkProfiles(T.errRead, T.errChanged, function()
      bus.publish("msp.request", tuneAdvisor.buildReadMessage(axis, function(reply)
        if disposed or not applying or applyResult ~= nil then return end
        if reply.axis ~= axis then finish(T.errRead) return end
        if not IS_SIM and reply.a.hash ~= applying.hash then finish(T.errChanged) return end
        writeNext(1, 1)
      end, function() finish(T.errRead) end))
    end)
  end

  local function apply()
    if disposed or not canApply() then return end
    local tune, changes = {}, {}
    for k, v in pairs(view.tune) do tune[k] = v end
    for i, c in ipairs(view.changes) do changes[i] = c end
    -- The FC must be on the profiles the newest flight names, whatever the telemetry
    -- says or lacks: the first MSP_STATUS check holds it to them. Profiles the flight
    -- does not name are the active ones, as before. linkPid and linkRate are the
    -- telemetry's, which must not change while the Apply runs.
    applying = {axis = view.axis, tune = tune, changes = changes, data = {},
      hash = view.hash,
      pidProfile = view.flownPid or link.pidProfile, rateProfile = view.flownRate or link.rateProfile,
      linkPid = link.pidProfile, linkRate = link.rateProfile}
    applyResult = nil
    applyStage, shownStage = T.stageRead, T.stageRead
    applyDialog = progressDialog.open({title = PAGE_TITLE, message = T.stageRead})
    checkProfiles(T.errRead, T.errChanged, function()
      readAll(1, applying.data, T.errRead, write)
    end)
  end

  local function confirmApply()
    if not canApply() then return end
    local lines = {}
    for i, c in ipairs(view.changes) do lines[i] = c.text end
    lines[#lines + 1] = ""
    lines[#lines + 1] = T.applyPrompt
    form.openDialog({
      title = PAGE_TITLE,
      message = table.concat(lines, "\n"),
      buttons = {
        {label = BTN_OK, action = function() apply(); return true end},
        {label = BTN_CANCEL, action = function() return true end},
      },
      wakeup = function() end,
      paint = function() end,
      options = TEXT_LEFT,
    })
  end

  local function closeApplyDialog()
    if not applyDialog then return end
    applyDialog:close(true)         -- now: the outcome dialog follows at once
    applyDialog = nil
  end

  -- Wakeup side of Apply: the dialog's stage text and the outcome
  local function updateApply()
    if applyDialog and shownStage ~= applyStage then
      shownStage = applyStage
      applyDialog:message(applyStage)
    end
    if applyResult == nil then return end
    local result, done = applyResult, applying
    applyResult, applying = nil, nil
    closeApplyDialog()
    if result == true or done.allWritten then
      -- Recorded once every write was acknowledged, also when the commit or the
      -- read-back then failed: the commit's answer can be lost after the FC stored
      -- the values, and an armed FC stores them at the disarm. Without the record
      -- the next advice took the advised values as the pilot's own
      -- (rotorflight-lua-ethos-suite #2837). A row the FC did not keep costs
      -- nothing: pilotValue() stops at a row that does not end at the current value.
      tuneHistory.logChanges(mcuId, done.axis, done.changes)
      if result == true then applied[done.axis] = true end
      -- The record is read again over the next wakeups, as on open
      load(true)
    end
    -- Give the form its focus back before the outcome dialog opens: Ethos drops
    -- it when the progress dialog closes (app/header.lua). Done after the
    -- dialog opens, it moved focus to the header behind the dialog, and on a
    -- radio without a touch screen (X14) its OK could then not be reached: the
    -- encoder moved the page's focus and Enter pressed Save under the dialog.
    if headerHandle then headerHandle.focusMenu() end
    form.openDialog({
      title = PAGE_TITLE,
      message = result == true and T.applied or result,
      buttons = {{label = BTN_OK, action = function() return true end}},
      wakeup = function() end,
      paint = function() end,
      options = TEXT_LEFT,
    })
  end

  local function confirmClear()
    form.openDialog({
      title = PAGE_TITLE,
      message = T.clearPrompt,
      buttons = {
        {label = BTN_OK, action = function() clear(); return true end},
        {label = BTN_CANCEL, action = function() return true end},
      },
      wakeup = function() end,
      paint = function() end,
    })
  end

  local function goBack()
    disposed = true
    unsubscribe()
    stopLoad()
    closeApplyDialog()
    if opts.setWakeupHandler then opts.setWakeupHandler(nil) end
    if opts.setPaintHandler then opts.setPaintHandler(nil) end
    if opts.setCleanupHandler then opts.setCleanupHandler(nil) end
    unloadPageModules()
    if opts.onBack then opts.onBack() end
  end

  local function buildLayout(w, showing)
    local layout = {}
    local valueX = math.floor(w * VALUE_COL)
    local indent = PAD_X * 2
    local wrapW = w - PAD_X - indent - PAD_X
    local wrapped = {}

    local function pair(label, value)
      layout[#layout + 1] = {kind = "pair", text = label, value = value, x = PAD_X, valueX = valueX}
    end
    -- The heading is left out on compact screens: the selector names the section
    local function section(title, items, kind, withHeading)
      if #items == 0 then return end
      layout[#layout + 1] = {kind = withHeading and "heading" or "rule", text = title, x = PAD_X}
      for _, s in ipairs(items) do
        clearList(wrapped)
        wrapInto(wrapped, s, wrapW)
        for _, line in ipairs(wrapped) do
          layout[#layout + 1] = {kind = kind, text = line, x = PAD_X + indent}
        end
      end
    end

    pair(T.data, view.data)
    pair(T.wobble, view.wobble)
    pair(T.stops, view.stops)
    pair(T.stick, view.stick)
    -- Compact screens: Changes shows the reasons too, as far as they fit
    -- (paint marks the rest with "..."); Why shows only the reasons, in full.
    if not compact or showing == SECTION_CHANGES then
      section(T.changes, view.actions, "action", true)
      section(T.why, view.whys, "why", true)
    else
      section(T.why, view.whys, "why", false)
    end
    return layout
  end

  local function paint()
    if disposed then return end
    local w, h = lcd.getWindowSize()
    lcd.font(FONT_S)
    if not view.layout then view.layout = buildLayout(w, section) end

    local c = colors()
    local _, textH = lcd.getTextSize("Ag")
    local lineH = textH + (compact and LINE_PAD_COMPACT or LINE_PAD)
    local y = form.height() + (compact and 3 or 6)

    for i, item in ipairs(view.layout) do
      if item.kind == "heading" or item.kind == "rule" then
        y = y + math.floor(lineH * SECTION_GAP)
        lcd.color(c.rule)
        lcd.drawLine(PAD_X, y - 3, w - PAD_X, y - 3)
      end
      -- Out of room: the last line that fits says so instead, rather than
      -- showing some reasons and silently dropping the rest. In the compact
      -- Changes view it points at the Why view, which shows them all.
      if y + lineH > h then break end
      if i < #view.layout and y + 2 * lineH > h then
        lcd.color(c.muted)
        lcd.drawText(item.x, y, (compact and section == SECTION_CHANGES) and T.moreWhy or OVERFLOW_MARK, LEFT)
        break
      end
      if item.kind == "rule" then
        -- divider only; the next item takes this y
      elseif item.kind == "pair" then
        lcd.color(c.muted)
        lcd.drawText(item.x, y, item.text, LEFT)
        lcd.color(c.text)
        lcd.drawText(item.valueX, y, item.value, LEFT)
      else
        lcd.color(item.kind == "heading" and c.accent or item.kind == "action" and c.text or c.muted)
        lcd.drawText(item.x, y, item.text, LEFT)
      end
      if item.kind ~= "rule" then y = y + lineH end
    end
  end

  form.clear()
  headerHandle = header.build(PAGE_TITLE, {
    onBack = goBack,
    onSave = confirmApply,
    onReload = function()
      unsupported = false         -- ask again, e.g. after a firmware update
      load()                      -- both wait while the capture is reading
      probe()
      if headerHandle then headerHandle.focusReload() end
    end,
    toolIcon = "app/gfx/nav/erase.png",
    onTool = confirmClear,
  })

  if opts.setEventHandler then
    opts.setEventHandler(function(category, value)
      if closeKey.shouldHandleClose(category, value) then
        goBack()
        return true
      end
      return false
    end)
  end
  if opts.setCleanupHandler then
    opts.setCleanupHandler(function()
      disposed = true
      unsubscribe()
      stopLoad()
      closeApplyDialog()
      applying = nil
      flights = nil
      changeLog = nil
      view.layout = nil
      unloadPageModules()
    end)
  end
  if opts.setWakeupHandler then
    opts.setWakeupHandler(function()
      stepLoad()
      updateApply()
      local canSave = canApply()
      if saveEnabled ~= canSave then
        saveEnabled = canSave
        headerHandle.setSaveEnabled(canSave)
      end
      -- Erasing mid-capture would race the flight being saved
      local canClear = capture ~= "reading"
      if toolEnabled ~= canClear then
        toolEnabled = canClear
        headerHandle.setToolEnabled(canClear)
      end
      if needsPaint then
        needsPaint = false
        if lcd.invalidate then lcd.invalidate() end
      end
    end)
  end
  if opts.setPaintHandler then opts.setPaintHandler(paint) end

  local function onAxis(value)
    for i, entry in ipairs(AXES) do
      if entry[2] == value then selected = i end
    end
    render()
  end

  local axisLine = form.addLine(T.axis)
  if compact then
    local slots = fieldLayout.tableSlots(axisLine, {1, 1}, 0.25)
    form.addChoiceField(axisLine, slots[1], AXES, function() return AXES[selected][2] end, onAxis)
    form.addChoiceField(axisLine, slots[2], {{T.changesShort, SECTION_CHANGES}, {T.why, SECTION_WHY}},
      function() return section end,
      function(value) section = value; changed() end)
  else
    form.addChoiceField(axisLine, nil, AXES, function() return AXES[selected][2] end, onAxis)
  end

  changed()
  -- Retained: this delivers the capture's current state now, before the
  -- session.update below can start a read or a probe during a capture
  bus.subscribe("tune_history.state", onCaptureState)
  -- session.update is retained: this delivers the current aircraft now
  bus.subscribe("session.update", onSession)
  bus.subscribe("tune_history.saved", onSaved)
  if not mcuId then render() end
end

return {open = open}
