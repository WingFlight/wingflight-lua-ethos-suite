-- Setup Wizard step: Receiver (check only). Opened by app/pages/setup_wizard.lua.
--
-- The configurator's StepReceiver.svelte also sets up the receiver port and
-- protocol. The radio talks to the flight controller through the receiver,
-- so that part stays in the Configurator: if this page is open, the link
-- already works. What is left is the channel order and direction check:
--
--   check   four live bars (roll, pitch, yaw, throttle, read as the
--           configurator does: the raw receiver channel the RX map points at,
--           scaled by rc_center and rc_deflection). Both sticks bottom-left,
--           and every bar should go left. "Bars are wrong" offers Detect.
--   detect  move throttle, roll, pitch and yaw in turn; the channel that
--           clearly moves is that function's (lib/setup_wizard_controls.lua
--           movedChannel()), and the map is written (MSP_SET_RX_MAP).
--   centre  stick centre (rc_center): with trims and sticks centred, Detect
--           averages roll, pitch and yaw for 1.5 s
--           (lib/setup_wizard_controls.lua centreFromSamples()) and writes
--           rc_center (MSP_SET_RC_CONFIG). Radios don't all send 1500 us
--           centred (some ELRS setups send 1520). While the sticks rest near
--           centre, a hint shows when they don't match rc_center.
--
-- A reversed bar is fixed on the radio, not here, as the configurator says.
--
--   elrs    only with a CRSF / ELRS receiver: after the check, the FC's link
--           rate and telemetry ratio beside the transmitter module's, in a
--           table with one result. "Copy to module" and "Copy to FC" make one
--           side take the other's values; Other values (elrs_set) chooses a
--           rate and a ratio, and Set on both writes them to the module one at
--           a time, reads each back, and only then lets the FC take the
--           module's values. A value the module does not take stops there and
--           leaves the FC alone. Every change asks first (elrs_confirm). The
--           protocol work is lib/elrslink_task.lua's, the same as Diagnostics >
--           ELRS Telemetry: it writes and saves the FC's side itself, so unsaved
--           wizard changes are saved first.

local requireModule = package.loaded["wfsuite.lib.require"] or assert(loadfile("lib/require.lua"))()
local bus = requireModule("lib/bus.lua")
local ui = requireModule("app/setup_wizard_ui.lua")
-- Freed when the step closes (app/setup_wizard_ui.lua's notLoaded()).
local OWNED = ui.notLoaded({"wfsuite.lib.setup_wizard_controls", "wfsuite.lib.msp_rx_map", "wfsuite.lib.msp_rc_config",
  "wfsuite.lib.msp_rx_config", "wfsuite.lib.msp_feature_config"})
local controls = requireModule("lib/setup_wizard_controls.lua")
local rxMap = requireModule("lib/msp_rx_map.lua")
local rcConfig = requireModule("lib/msp_rc_config.lua")
local rxConfigCodec = requireModule("lib/msp_rx_config.lua")
local featureCodec = requireModule("lib/msp_feature_config.lua")

-- The firmware's SERIALRX_CRSF provider (rx/rx.h, CRSF and ExpressLRS), and the
-- serial receiver feature bit that makes it the receiver in use.
local SERIALRX_CRSF = 9
local FEATURE_SERIAL_RX = 3
local NEXT = "@i18n(app.modules.setup_wizard.btn_next)@"

local T = {
  title = "@i18n(app.modules.setup_wizard.rx_title)@",
  check = "@i18n(app.modules.setup_wizard.rx_check)@",
  order = "@i18n(app.modules.setup_wizard.rx_order_fmt)@",
  reversed = "@i18n(app.modules.setup_wizard.rx_reversed)@",
  detectTitle = "@i18n(app.modules.setup_wizard.rx_detect_title)@",
  wrong = "@i18n(app.modules.setup_wizard.rx_wrong)@",
  restart = "@i18n(app.modules.setup_wizard.rx_restart)@",
  centreBtn = "@i18n(app.modules.setup_wizard.rx_centre_btn)@",
  centreTitle = "@i18n(app.modules.setup_wizard.rx_centre_title)@",
  centreText = "@i18n(app.modules.setup_wizard.rx_centre_text)@",
  centreFmt = "@i18n(app.modules.setup_wizard.rx_centre_fmt)@",
  centreDetect = "@i18n(app.modules.setup_wizard.rx_centre_detect)@",
  centreSampling = "@i18n(app.modules.setup_wizard.rx_centre_sampling)@",
  centreHintFmt = "@i18n(app.modules.setup_wizard.rx_centre_hint_fmt)@",
  centreSetFmt = "@i18n(app.modules.setup_wizard.rx_centre_set_fmt)@",
  centreSameFmt = "@i18n(app.modules.setup_wizard.rx_centre_same_fmt)@",
  centreNoSignal = "@i18n(app.modules.setup_wizard.rx_centre_nosignal)@",
  centreMoving = "@i18n(app.modules.setup_wizard.rx_centre_moving)@",
  centreTrimFmt = "@i18n(app.modules.setup_wizard.rx_centre_trim_fmt)@",
  centreRangeFmt = "@i18n(app.modules.setup_wizard.rx_centre_range_fmt)@",
  centreWriteFailed = "@i18n(app.msg_save_failed_title)@",
  elrsTitle = "@i18n(app.modules.setup_wizard.rx_elrs_title)@",
  elrsText = "@i18n(app.modules.setup_wizard.rx_elrs_text)@",
  elrsFc = "@i18n(app.modules.setup_wizard.rx_elrs_fc)@",
  elrsModule = "@i18n(app.modules.setup_wizard.rx_elrs_module)@",
  elrsRate = "@i18n(app.modules.setup_wizard.rx_elrs_rate)@",
  elrsRatio = "@i18n(app.modules.setup_wizard.rx_elrs_ratio)@",
  elrsMatch = "@i18n(app.modules.setup_wizard.rx_elrs_match)@",
  elrsDiffer = "@i18n(app.modules.setup_wizard.rx_elrs_differ)@",
  elrsUseFc = "@i18n(app.modules.setup_wizard.rx_elrs_use_fc)@",
  elrsUseModule = "@i18n(app.modules.setup_wizard.rx_elrs_use_module)@",
  elrsOther = "@i18n(app.modules.setup_wizard.rx_elrs_other)@",
  elrsSetBoth = "@i18n(app.modules.setup_wizard.rx_elrs_set_both)@",
  elrsSetText = "@i18n(app.modules.setup_wizard.rx_elrs_set_text)@",
  elrsRateHelp = "@i18n(app.modules.setup_wizard.rx_elrs_rate_help)@",
  elrsRatioHelp = "@i18n(app.modules.setup_wizard.rx_elrs_ratio_help)@",
  elrsConfirmFc = "@i18n(app.modules.setup_wizard.rx_elrs_confirm_fc)@",
  elrsConfirmModule = "@i18n(app.modules.setup_wizard.rx_elrs_confirm_module)@",
  elrsConfirmBoth = "@i18n(app.modules.setup_wizard.rx_elrs_confirm_both_fmt)@",
  elrsConfirmNote = "@i18n(app.modules.setup_wizard.rx_elrs_confirm_note)@",
  elrsBothDone = "@i18n(app.modules.setup_wizard.rx_elrs_both_done)@",
  elrsBothFailed = "@i18n(app.modules.setup_wizard.rx_elrs_both_failed)@",
  elrsBothFcFailed = "@i18n(app.modules.setup_wizard.rx_elrs_both_fc_failed)@",
}

-- Stick centre sampling: one sample every SAMPLE_SECONDS; the live hint
-- looks at the last LIVE_SAMPLES (1 s), Detect at DETECT_SAMPLES (1.5 s).
local SAMPLE_SECONDS = 0.1
local LIVE_SAMPLES = 10
local DETECT_SAMPLES = 15
-- Detect needs at least this many new RC replies in its window: the
-- samples are taken from the last reply, so with the link down they would
-- all be the same cached reading, and look perfectly still.
local DETECT_MIN_READS = 3

local FUNCTIONS = {
  {name = "@i18n(app.modules.setup_wizard.axis_roll)@",
    move = "@i18n(app.modules.setup_wizard.rx_move_roll)@"},
  {name = "@i18n(app.modules.setup_wizard.axis_pitch)@",
    move = "@i18n(app.modules.setup_wizard.rx_move_pitch)@"},
  {name = "@i18n(app.modules.setup_wizard.axis_yaw)@",
    move = "@i18n(app.modules.setup_wizard.rx_move_yaw)@"},
  {name = "@i18n(app.modules.setup_wizard.axis_throttle)@",
    move = "@i18n(app.modules.setup_wizard.rx_move_throttle)@"},
}

-- The order the configurator asks for them in: throttle, then roll, pitch, yaw.
local DETECT_ORDER = {4, 1, 2, 3}

-- Which function each stick's axes carry, by the radio's stick mode
-- (system.getStickMode(), 1..4): {left stick, right stick}, each {x =, y =}
-- as FUNCTIONS indices (1 roll, 2 pitch, 3 yaw, 4 throttle).
local STICKS = {
  {{x = 3, y = 2}, {x = 1, y = 4}},   -- mode 1: rudder/elevator, aileron/throttle
  {{x = 3, y = 4}, {x = 1, y = 2}},   -- mode 2: rudder/throttle, aileron/elevator
  {{x = 1, y = 2}, {x = 3, y = 4}},   -- mode 3: aileron/elevator, rudder/throttle
  {{x = 1, y = 4}, {x = 3, y = 2}},   -- mode 4: aileron/throttle, rudder/elevator
}

-- A stick this far out (of 1) counts as in the corner.
local TARGET = 0.85
-- Room the bars need, in text lines.
local BARS_LINES = 6

local function new(wiz)
  local self = {liveRc = "raw"}
  local scr = ui.new(wiz)

  local screen = "check"
  local map = nil
  local centre, span = 1500, 500
  local found, baseline, peaks = {}, {}, {}
  -- The whole RC config as read, so writing rc_center keeps the rest.
  local rc = nil

  -- Stick centre: {roll, pitch, yaw} samples, reused in place. The live
  -- hint fills them as a ring (liveIndex, liveCount); Detect from the
  -- start (sampleCount).
  local samples = {}
  for i = 1, DETECT_SAMPLES do samples[i] = {0, 0, 0} end
  local liveIndex, liveCount, nextSampleAt = 0, 0, 0
  local sampling, sampleCount, sampleReads = false, 0, 0
  local hint = nil
  local resultStatus, resultCentre, resultAxis, resultApplied = nil, nil, nil, false
  -- The receiver protocol as the FC uses it: CRSF / ELRS gets the ELRS link card.
  local crsfReceiver = false

  wiz.fetch({
    map = function(ok, err) return rxMap.buildReadMessage(ok, err) end,
    rc = function(ok, err) return rcConfig.buildReadMessage(ok, err) end,
    rx = function(ok, err) return rxConfigCodec.buildReadMessage(ok, err) end,
    feature = function(ok, err) return featureCodec.buildReadMessage(ok, err) end,
  }, function(results)
    map = results.map and rxMap.toList(results.map) or {0, 1, 2, 3, 4, 5, 6, 7}
    crsfReceiver = results.rx ~= nil and results.feature ~= nil
      and tonumber(results.rx.serialrx_provider) == SERIALRX_CRSF
      and featureCodec.getBit(results.feature.enabledFeatures, FEATURE_SERIAL_RX)
    if results.rc then
      rc = results.rc
      centre = results.rc.rc_center or centre
      span = results.rc.rc_deflection or span
    end
    wiz.rebuild()
  end)

  -- -1..1 for function i (1 = roll ... 4 = throttle), or nil when unknown.
  local function reading(i)
    local raw = map and wiz.rcRaw[(map[i] or 0) + 1]
    if not raw or raw <= 0 then return nil end
    local f = (raw - centre) / span
    if f < -1 then f = -1 elseif f > 1 then f = 1 end
    return f
  end

  local function startDetect()
    found = {}
    screen = "detect"
    for i = 1, #wiz.rcRaw do baseline[i] = wiz.rcRaw[i]; peaks[i] = 0 end
    for i = #wiz.rcRaw + 1, #baseline do baseline[i], peaks[i] = nil, nil end
    wiz.rebuild()
  end

  local function writeMap(newMap)
    wiz.change("rx_map", map, function(o)
      bus.publish("msp.request", rxMap.buildWriteMessage(o))
    end)
    map = newMap
    bus.publish("msp.request", rxMap.buildWriteMessage(map))
  end

  -- A failed write puts the old centre back, so the page does not take the
  -- new one as applied, and a later Detect tries again.
  local function writeCentre(newCentre)
    wiz.change("rc_config", rc, function(o)
      bus.publish("msp.request", rcConfig.buildWriteMessage(o))
    end)
    local old = centre
    rc.rc_center = newCentre
    centre = newCentre
    bus.publish("msp.request", rcConfig.buildWriteMessage(rc, nil, function()
      if centre ~= newCentre then return end
      rc.rc_center = old
      centre = old
      resultStatus, resultApplied = "writeFailed", false
      wiz.rebuild()
    end))
  end

  local function openCentre()
    screen = "centre"
    resultStatus = nil
    wiz.rebuild()
  end

  local function startCentre()
    sampling, sampleCount, sampleReads = true, 0, wiz.rcReads
    resultStatus, hint = nil, nil
    wiz.rebuild()
  end

  local function finishCentre()
    sampling = false
    local status, c, axis = "noSignal", nil, nil
    if wiz.rcReads - sampleReads >= DETECT_MIN_READS then
      status, c, axis = controls.centreFromSamples(samples, sampleCount)
    end
    resultStatus, resultCentre, resultAxis, resultApplied = status, c, axis, false
    if status == "ok" and controls.centreIsOff(c, centre) then
      writeCentre(c)
      resultApplied = true
    end
    -- The hint starts again from fresh readings.
    liveIndex, liveCount = 0, 0
    wiz.rebuild()
  end

  -- One sample of roll, pitch and yaw as the receiver sends them.
  local function sampleTick()
    local slot
    if sampling then
      sampleCount = sampleCount + 1
      slot = samples[sampleCount]
    else
      liveIndex = liveIndex % LIVE_SAMPLES + 1
      if liveCount < LIVE_SAMPLES then liveCount = liveCount + 1 end
      slot = samples[liveIndex]
    end
    local raw = wiz.rcRaw
    for a = 1, 3 do slot[a] = raw[(map[a] or 0) + 1] or 0 end
    if sampling then
      if sampleCount >= DETECT_SAMPLES then finishCentre() end
      return
    end
    if liveCount < LIVE_SAMPLES then return end
    local h = controls.suggestedCentre(samples, liveCount, centre)
    if h ~= hint then
      hint = h
      wiz.rebuild()
    end
  end

  -- The centre screen's status line.
  local function centreStatus()
    if sampling then return T.centreSampling end
    if hint then return string.format(T.centreHintFmt, hint, centre) end
    if resultStatus == "ok" then
      return string.format(resultApplied and T.centreSetFmt or T.centreSameFmt, resultCentre)
    elseif resultStatus == "noSignal" then
      return T.centreNoSignal
    elseif resultStatus == "moving" then
      return T.centreMoving
    elseif resultStatus == "trim" then
      return string.format(T.centreTrimFmt, FUNCTIONS[resultAxis + 1].name)
    elseif resultStatus == "range" then
      return string.format(T.centreRangeFmt, resultCentre, controls.CENTRE_MIN, controls.CENTRE_MAX)
    elseif resultStatus == "writeFailed" then
      return T.centreWriteFailed
    end
    return nil
  end

  -- One bar per function, the target (full left) marked at its left end.
  local function drawBars(x, y, w, h, colors)
    lcd.font(FONT_S)
    local _, th = lcd.getTextSize("Ag")
    local rowH = math.min(math.floor(h / 4), th + 14)
    local labelW = 0
    for i = 1, 4 do labelW = math.max(labelW, (lcd.getTextSize(FUNCTIONS[i].name))) end
    labelW = labelW + 10
    for i = 1, 4 do
      local ry = y + (i - 1) * rowH
      local f = reading(i)
      local there = f and f <= -TARGET
      lcd.color(there and colors.active or colors.text)
      lcd.drawText(x, ry + math.floor((rowH - th) / 2), FUNCTIONS[i].name, LEFT)
      ui.gauge(x + labelW, ry + 3, w - labelW - 4, rowH - 6, f and (f + 1) / 2 or nil, colors, 0, (1 - TARGET) / 2)
    end
  end

  -- The two sticks as the radio's stick mode has them, each a square with
  -- the target corner (bottom left) marked and a dot where the stick is.
  local mode = (system and system.getStickMode and system.getStickMode()) or 2
  local sticks = STICKS[mode] or STICKS[2]
  local stickNames = {
    FUNCTIONS[sticks[1].x].name .. " / " .. FUNCTIONS[sticks[1].y].name,
    FUNCTIONS[sticks[2].x].name .. " / " .. FUNCTIONS[sticks[2].y].name,
  }
  local function drawSticks(x, y, w, h, colors)
    lcd.font(FONT_XS)
    local _, lh = lcd.getTextSize("Ag")
    local gap = math.max(8, math.floor(w * 0.06))
    local s = math.min(math.floor((w - gap) / 2) - 4, h - lh - 6)
    if s < 30 then return end
    local x0 = x + math.floor((w - (2 * s + gap)) / 2)
    local y0 = y + math.floor((h - s - lh - 4) / 2)
    local r = math.max(3, math.floor(s * 0.07))
    for k = 1, 2 do
      local gx = x0 + (k - 1) * (s + gap)
      local cx, cy = gx + math.floor(s / 2), y0 + math.floor(s / 2)
      lcd.color(colors.surface)
      lcd.drawRectangle(gx, y0, s, s)
      lcd.drawLine(cx, y0 + 4, cx, y0 + s - 4)
      lcd.drawLine(gx + 4, cy, gx + s - 4, cy)
      -- The corner to go to.
      local z = math.floor(s * (1 - TARGET) / 2) + r
      lcd.color(colors.active)
      lcd.drawRectangle(gx + 1, y0 + s - z - 1, z, z)
      local fx, fy = reading(sticks[k].x), reading(sticks[k].y)
      if fx and fy then
        local px = cx + math.floor(fx * (s / 2 - r - 2))
        local py = cy - math.floor(fy * (s / 2 - r - 2))
        lcd.color((fx <= -TARGET and fy <= -TARGET) and colors.active or colors.text)
        lcd.drawLine(cx, cy, px, py)
        lcd.drawFilledCircle(px, py, r)
      end
      lcd.color(colors.muted)
      lcd.drawText(gx + math.floor(s / 2), y0 + s + 4, stickNames[k], CENTERED)
    end
  end

  -- ELRS link (a CRSF receiver only) -----------------------------------------

  -- lib/elrslink_task.lua, loaded when the card first opens: not freed with the
  -- step, as it caches itself and holds a session subscription (as on
  -- Diagnostics > ELRS Telemetry).
  local elrsTask = nil
  local function elrs()
    if not elrsTask then elrsTask = requireModule("lib/elrslink_task.lua") end
    return elrsTask
  end
  local function isElrsScreen(name) return name == "elrs" or name == "elrs_set" or name == "elrs_confirm" end

  local elrsAction = nil       -- what elrs_confirm asks for: "useFc", "useModule" or "both"
  local elrsNotice = nil       -- the card's own result line; nil shows the task's status
  local elrsDraft = {}         -- "rate" / "ratio" -> the option index (0-based) chosen
  local elrsPlan = nil         -- Set on both: {steps =, at =, started =, readBack =}
  local elrsPlanSteps = {}     -- the plan's steps, reused
  local elrsRewalk = false     -- read both sides again once the running task ends
  -- The table, as drawn: strings made at build, paint only draws them.
  local elrsCells = {"--", "--", "--", "--"}   -- FC rate, module rate, FC ratio, module ratio
  local elrsResult, elrsResultGood = "--", nil
  -- What the card last showed, for the change check in wakeup.
  local seenStatus, seenRunning, seenFc, seenLink, seenRate, seenRatio = nil, nil, nil, nil, nil, nil

  local function goScreen(name)
    if isElrsScreen(screen) and not isElrsScreen(name) then
      -- Leaving the card: nothing of it carries on (an unfinished Set on both ends here).
      if elrsTask then elrsTask.reset() end
      elrsPlan, elrsRewalk, elrsNotice = nil, false, nil
      for k in pairs(elrsDraft) do elrsDraft[k] = nil end
    elseif name == "elrs" and not isElrsScreen(screen) then
      -- Entering it: both sides are read.
      elrsNotice, elrsRewalk = nil, true
    end
    screen = name
    wiz.rebuild()
  end

  local function elrsFcValues()
    local fc = elrs().getFcSummary()
    if not fc or not fc.linkRate or not fc.linkRatio then return nil end
    return fc.linkRate, fc.linkRatio
  end
  local function elrsModuleValues()
    local link = elrs().getLinkSummary()
    if not link or not link.packetRate then return nil end
    return link.packetRate, link.telemetryRatio, link.telemetryRatioLabel, link.telemetryRatioKind
  end

  -- The table's strings and the one result: unknown ("--") while a side is missing, never a match.
  local function elrsTable()
    local fcRate, fcRatio = elrsFcValues()
    local mRate, mRatio, mRatioLabel, mKind = elrsModuleValues()
    -- Race sends telemetry only disarmed (Off armed): shown by its name, and never a match.
    local race = mKind == "race"
    elrsCells[1] = fcRate and string.format("%d Hz", fcRate) or "--"
    elrsCells[2] = mRate and string.format("%d Hz", mRate) or "--"
    elrsCells[3] = fcRatio and string.format("1:%d", fcRatio) or "--"
    elrsCells[4] = (mRatio and not race) and string.format("1:%d", mRatio) or (mRate and mRatioLabel) or "--"
    if fcRate and mRate and (mRatio or mRatioLabel) then
      local same = not race and mRatio ~= nil and fcRate == mRate and fcRatio == mRatio
      elrsResult, elrsResultGood = same and T.elrsMatch or T.elrsDiffer, same
    else
      elrsResult, elrsResultGood = "--", nil
    end
  end

  -- paint: the two sides as columns, the rate and the ratio as rows, the result under them.
  local function drawElrs(x, y, w, h, colors)
    lcd.font(FONT_S)
    local _, th = lcd.getTextSize("Ag")
    local rowH = math.max(th + 4, math.min(th + 10, math.floor(h / 5)))
    if h < rowH * 4 then return end
    local labelW = math.floor(w * 0.34)
    local colW = math.floor((w - labelW) / 2)
    lcd.color(colors.muted)
    lcd.drawText(x + labelW, y, T.elrsFc, LEFT)
    lcd.drawText(x + labelW + colW, y, T.elrsModule, LEFT)
    lcd.drawFilledRectangle(x, y + rowH - 2, w, 1)
    lcd.color(colors.text)
    local ry = y + rowH
    lcd.drawText(x, ry, T.elrsRate, LEFT)
    lcd.drawText(x + labelW, ry, elrsCells[1], LEFT)
    lcd.drawText(x + labelW + colW, ry, elrsCells[2], LEFT)
    ry = ry + rowH
    lcd.drawText(x, ry, T.elrsRatio, LEFT)
    lcd.drawText(x + labelW, ry, elrsCells[3], LEFT)
    lcd.drawText(x + labelW + colW, ry, elrsCells[4], LEFT)
    ry = ry + rowH
    lcd.color(colors.muted)
    lcd.drawFilledRectangle(x, ry - 2, w, 1)
    lcd.color((elrsResultGood == true and colors.good) or (elrsResultGood == false and colors.bad) or colors.muted)
    lcd.drawText(x + labelW, ry, elrsResult, LEFT)
  end

  -- Changes need a linked, disarmed FC, and no task or Set on both running.
  local function elrsWritable()
    return wiz.canMove() and not wiz.armed() and elrsPlan == nil and not elrs().isRunning()
  end

  local function elrsStopPlan(notice)
    elrsPlan, elrsNotice = nil, notice
    wiz.rebuild()
  end

  -- How long Set on both waits for the link (a rate change can drop it for a moment) or for the
  -- wizard's save before it gives up, seconds.
  local PLAN_HOLD = 15
  -- True while the plan may still wait: it tries again on the next wakeup.
  local function elrsHold(plan)
    local now = os.clock()
    if not plan.holdUntil then plan.holdUntil = now + PLAN_HOLD end
    return now < plan.holdUntil
  end
  -- A wait that has run out: the step is not started again, even with the link back just after.
  local function elrsExpired(plan)
    return plan.holdUntil ~= nil and os.clock() >= plan.holdUntil
  end

  -- One step of Set on both, from wakeup once the task is idle: the module's options one at a
  -- time, each read back by a probe; then the wizard's own unsaved changes are saved (the task
  -- saves the FC's EEPROM, which would store them too), and the FC takes the module's values.
  -- A step that cannot start for want of the link, or a read-back that finds no field, waits
  -- for it (PLAN_HOLD); a value the module reads back different stops the plan at once.
  local function elrsRunPlan()
    local task = elrs()
    local plan = elrsPlan
    local step = plan.steps[plan.at]
    if not step then
      for k in pairs(elrsDraft) do elrsDraft[k] = nil end
      return elrsStopPlan(T.elrsBothDone)
    end
    if wiz.armed() then return elrsStopPlan(nil) end
    if not plan.started then
      if elrsExpired(plan) then return elrsStopPlan(step.kind == "fc" and T.elrsBothFcFailed or nil) end
      local ok
      if step.kind == "fc" then
        -- Only now, with every module value taken: a refusal leaves the wizard's changes unsaved.
        if wiz.hasPending() then
          if not plan.saveAsked then
            plan.saveAsked = true
            wiz.saveThen(function() end)
          end
          if not elrsHold(plan) then return elrsStopPlan(T.elrsBothFcFailed) end
          return
        end
        ok = task.start(task.MODE_ELRS_TO_FC)
      else
        ok = task.start(task.MODE_SELECT_OPTION, step.kind, step.index)
      end
      if not ok then
        -- Not started: no link yet (wait for it), or armed (the task's status says why).
        if not task.statusIs("unavailableArmed") and elrsHold(plan) then return end
        return elrsStopPlan(nil)
      end
      plan.started, plan.readBack = true, false
      return
    end
    if step.kind == "fc" then
      if task.statusIs("fcUpdated") or task.statusIs("fcMatchesElrs") then
        plan.at, plan.started, plan.holdUntil = plan.at + 1, false, nil
        return
      end
      -- The FC's config could not be read (the link): try again while it may wait.
      if task.statusIs("fcConfigNotReady") and elrsHold(plan) then
        plan.started = false
        return
      end
      return elrsStopPlan(T.elrsBothFcFailed)
    end
    if not plan.readBack then
      -- A write cut short by a lost link is sent again; otherwise the module is read again.
      if task.statusIs("requiresActiveLink") then
        plan.started = false
        if elrsHold(plan) then return end
        return elrsStopPlan(T.elrsBothFailed)
      end
      if elrsExpired(plan) then return elrsStopPlan(T.elrsBothFailed) end
      if task.start(task.MODE_PROBE) then
        plan.readBack = true
        return
      end
      if not task.statusIs("unavailableArmed") and elrsHold(plan) then return end
      return elrsStopPlan(T.elrsBothFailed)
    end
    -- The step's own field only: a rate step never takes the ratio's index for its read-back.
    local field
    if step.kind == "rate" then field = task.getRateField() else field = task.getRatioField() end
    if not field then
      -- Not read (the module did not answer): read it again while the plan may wait.
      plan.readBack = false
      if elrsHold(plan) then return end
      return elrsStopPlan(T.elrsBothFailed)
    end
    if field.selectedIndex ~= step.index then
      -- The module did not take it: stop here, the FC is left alone.
      return elrsStopPlan(T.elrsBothFailed)
    end
    plan.at, plan.started, plan.holdUntil = plan.at + 1, false, nil
  end

  local function elrsStartAction(action)
    local task = elrs()
    elrsNotice = nil
    if action == "useFc" then
      -- From the FC's values as they are now, not a copy read earlier; the module's options are
      -- written without a read back: read both sides after.
      task.forgetFcConfig()
      task.start(task.MODE_FC_TO_ELRS)
      elrsRewalk = true
    elseif action == "useModule" then
      task.start(task.MODE_ELRS_TO_FC)
    else
      for k in pairs(elrsPlanSteps) do elrsPlanSteps[k] = nil end
      if elrsDraft.rate then elrsPlanSteps[#elrsPlanSteps + 1] = {kind = "rate", index = elrsDraft.rate} end
      if elrsDraft.ratio then elrsPlanSteps[#elrsPlanSteps + 1] = {kind = "ratio", index = elrsDraft.ratio} end
      elrsPlanSteps[#elrsPlanSteps + 1] = {kind = "fc"}
      elrsPlan = {steps = elrsPlanSteps, at = 1, started = false, readBack = false, holdUntil = nil}
    end
    goScreen("elrs")
  end

  -- The confirmed action. The task saves the FC's side itself, which would store the wizard's
  -- unsaved changes too: they are saved before the FC is written (Copy to FC first thing; Set on
  -- both once the module has taken its values). The module alone saves nothing.
  local function elrsConfirmed()
    if not elrsWritable() then return end
    local action = elrsAction
    if action == "useModule" and wiz.hasPending() then
      wiz.saveThen(function() elrsStartAction(action) end)
    else
      elrsStartAction(action)
    end
  end

  local function elrsAsk(action)
    if not elrsWritable() then return end
    elrsAction = action
    goScreen("elrs_confirm")
  end

  local function elrsField(kind)
    local task = elrs()
    if kind == "rate" then return task.getRateField() end
    return task.getRatioField()
  end

  -- A field's options as a drop-down's list ({{name, index}, ...}), only those the FC can take:
  -- a packet rate with a number, a ratio of 1:n or Std (not Off or Race). Without the module's
  -- sensitivity, "(-105dBm)": the name fits the drop-down.
  local function elrsChoices(kind)
    local task = elrs()
    local field = elrsField(kind)
    local list = {}
    if not field or not field.options then return list end
    local rate = elrsModuleValues()
    for i, label in ipairs(field.options) do
      local usable
      if kind == "rate" then
        usable = task.packetRateOf(label) ~= nil
      else
        usable = label ~= "" and task.ratioOf(label, rate) ~= nil
      end
      if usable then list[#list + 1] = {(label:gsub("%s*%b()", "")), i - 1} end
    end
    return list
  end

  local function elrsChoiceSpec(kind, help)
    local values = elrsChoices(kind)
    if #values == 0 then return {text = "--", help = help, disabled = true, press = function() end} end
    -- The module's own ratio not in the list (Race, Off): the first one the FC can take is shown,
    -- and is what Set on both sets. A new rate alone would otherwise save the FC with Race's
    -- disarmed ratio while the module stays on Race.
    if kind == "ratio" and not elrsDraft.ratio then
      local field = elrsField(kind)
      local own, listed = field and field.selectedIndex, false
      for i = 1, #values do
        if values[i][2] == own then listed = true break end
      end
      if not listed then elrsDraft.ratio = values[1][2] end
    end
    return {values = values, help = help, disabled = not elrsWritable(),
      get = function()
        if elrsDraft[kind] then return elrsDraft[kind] end
        local field = elrsField(kind)
        return field and field.selectedIndex or values[1][2]
      end,
      set = function(v)
        local field = elrsField(kind)
        -- The module's own value is no change: only a different one is written.
        elrsDraft[kind] = (field and field.selectedIndex ~= v) and v or nil
        wiz.rebuild()
      end}
  end

  -- The label of a chosen option, or the module's own, for the question.
  local function elrsChosenLabel(kind)
    local field = elrsField(kind)
    if not field or not field.options then return "--" end
    local index = elrsDraft[kind] or field.selectedIndex
    local label = field.options[(index or -1) + 1]
    return label and (label:gsub("%s*%b()", "")) or "--"
  end

  local function elrsStatusLine()
    if elrsNotice then return elrsNotice end
    return elrs().getStatus()
  end

  local function elrsWakeup()
    local task = elrs()
    if task.isRunning() then
      task.wakeup()
    elseif elrsPlan then
      elrsRunPlan()
    elseif elrsRewalk then
      -- Both sides read fresh: the FC's values may have changed since an earlier visit.
      elrsRewalk = false
      task.forgetFcConfig()
      task.start(task.MODE_PROBE)
    end
    -- Rebuilt only when something shown changed (a read replaces the task's tables).
    local status, running = task.getStatus(), task.isRunning()
    local fc, link, rate, ratio = task.getFcSummary(), task.getLinkSummary(), task.getRateField(), task.getRatioField()
    if status ~= seenStatus or running ~= seenRunning or fc ~= seenFc or link ~= seenLink
        or rate ~= seenRate or ratio ~= seenRatio then
      seenStatus, seenRunning, seenFc, seenLink = status, running, fc, link
      seenRate, seenRatio = rate, ratio
      wiz.rebuild()
    end
  end

  local function buildElrs()
    -- Not a CRSF receiver any more: the card is not there.
    if not crsfReceiver then
      goScreen("check")
      return nil
    end
    elrsTable()
    local writable = elrsWritable()
    if screen == "elrs" then
      -- Each way needs the side it copies from read first (the module's lists for the FC's values).
      local fcKnown = elrsFcValues() ~= nil and elrs().getRateField() ~= nil
      local mRate, mRatio, _, mKind = elrsModuleValues()
      local moduleKnown = mRate ~= nil and mRatio ~= nil and mKind ~= "race"
      scr:text(T.elrsTitle, T.elrsText, elrsStatusLine())
      scr:draw(drawElrs, nil, true)
      return scr:row(function() goScreen("check") end, {
        {text = T.elrsUseFc, small = true, weight = 1.25, disabled = not writable or not fcKnown,
          press = function() elrsAsk("useFc") end},
        {text = T.elrsUseModule, small = true, disabled = not writable or not moduleKnown,
          press = function() elrsAsk("useModule") end},
        {text = T.elrsOther, small = true, disabled = not writable or not elrs().getRateField(),
          press = function() goScreen("elrs_set") end},
      })
    end
    if screen == "elrs_set" then
      scr:text(T.elrsSetBoth, T.elrsSetText, elrsStatusLine())
      local focus = scr:choices({
        elrsChoiceSpec("rate", T.elrsRateHelp),
        elrsChoiceSpec("ratio", T.elrsRatioHelp),
      })
      -- Without a ratio chosen the module keeps its own, which the FC must be able to take.
      local ratioField = elrs().getRatioField()
      local ratioOk = elrsDraft.ratio ~= nil
        or (ratioField ~= nil and elrs().ratioOf(ratioField.selectedLabel or "", elrsModuleValues()) ~= nil)
      local rowField = scr:row(function() goScreen("elrs") end, {
        {text = T.elrsSetBoth, primary = true,
          disabled = not writable or (not elrsDraft.rate and not elrsDraft.ratio) or not ratioOk,
          press = function() elrsAsk("both") end},
      }, false)
      return focus or rowField
    end
    -- elrs_confirm: the question, and the action named by what it does.
    local question, answer
    if elrsAction == "useFc" then
      question, answer = T.elrsConfirmFc, T.elrsUseFc
    elseif elrsAction == "useModule" then
      question, answer = T.elrsConfirmModule, T.elrsUseModule
    else
      question = string.format(T.elrsConfirmBoth, elrsChosenLabel("rate"), elrsChosenLabel("ratio"))
      answer = T.elrsSetBoth
    end
    scr:text(T.elrsTitle, question, T.elrsConfirmNote)
    scr:draw(drawElrs, nil, true)
    return scr:row(function() goScreen(elrsAction == "both" and "elrs_set" or "elrs") end,
      {{text = answer, primary = true, disabled = not writable, press = elrsConfirmed}}, false)
  end

  function self.build()
    scr:begin()
    if not map then
      scr:text(T.title, "@i18n(app.msg_loading)@")
      return nil
    end
    if screen == "check" then
      local accent = T.reversed
      if hint then accent = string.format(T.centreHintFmt, hint, centre) end
      scr:text(T.title, T.check .. " " .. string.format(T.order, controls.orderLabel(map)), accent)
      scr:draw(drawSticks, nil, true)
      scr:live(drawBars, BARS_LINES)
      -- Next when the bars follow the sticks; Detect when they don't.
      -- Center needs the RC config to write back.
      return scr:row(nil, {
        {text = T.wrong, press = startDetect},
        {text = T.centreBtn, press = openCentre, disabled = rc == nil},
      }, crsfReceiver and {text = NEXT, press = function() goScreen("elrs") end} or nil)
    end
    if isElrsScreen(screen) then return buildElrs() end
    if screen == "centre" then
      scr:text(T.centreTitle, T.centreText .. " " .. string.format(T.centreFmt, centre), centreStatus())
      scr:live(drawBars, BARS_LINES)
      -- Back to the check; Next goes on from here too.
      return scr:row(function() sampling = false; screen = "check"; wiz.rebuild() end,
        {{text = T.centreDetect, primary = true, press = startCentre}})
    end
    local fn = FUNCTIONS[DETECT_ORDER[#found + 1]]
    scr:text(T.detectTitle, fn.move)
    scr:draw(drawSticks, nil, true)
    scr:live(drawBars, BARS_LINES)
    -- Back cancels; the order is written once every stick has moved.
    return scr:row(function() screen = "check"; wiz.rebuild() end,
      {{text = T.restart, primary = true, press = startDetect}}, false)
  end

  function self.paint() scr:paint() end

  local lastShown = {}

  function self.wakeup()
    if isElrsScreen(screen) then
      elrsWakeup()
      return
    end
    if map and screen ~= "detect" then
      local now = os.clock()
      if now >= nextSampleAt then
        nextSampleAt = now + SAMPLE_SECONDS
        sampleTick()
      end
    end
    if screen == "detect" then
      local raw = wiz.rcRaw
      for i = 1, #raw do
        if baseline[i] == nil then baseline[i], peaks[i] = raw[i], 0 end
        local move = math.abs(raw[i] - baseline[i])
        if move > (peaks[i] or 0) then peaks[i] = move end
      end
      local channel = controls.movedChannel(peaks, found)
      if channel >= 0 then
        found[#found + 1] = channel
        -- The next stick starts from where everything is now.
        for i = 1, #raw do baseline[i], peaks[i] = raw[i], 0 end
        if #found == #DETECT_ORDER then
          local byFunction = {}
          for k, fnIndex in ipairs(DETECT_ORDER) do byFunction[fnIndex] = found[k] end
          writeMap(controls.mapFromDetected(byFunction, #map))
          screen = "check"
        end
        wiz.rebuild()
        return
      end
    end
    -- Redraw the bars when a reading moves.
    for i = 1, 4 do
      local f = reading(i)
      if f ~= lastShown[i] then
        lastShown[i] = f
        wiz.invalidate()
      end
    end
  end

  function self.released() scr:refresh() end

  -- An ELRS task or Set on both does not outlive the step.
  function self.leave()
    if elrsTask then elrsTask.reset() end
    elrsPlan, elrsRewalk = nil, false
  end

  return self
end

return {new = new, owned = OWNED}
