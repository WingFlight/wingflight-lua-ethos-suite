-- Setup Wizard step: Gain and lock. Opened by app/pages/setup_wizard.lua.
--
-- The radio's copy of wingflight-configurator's StepTrimGain.svelte: a knob
-- for the stabilizer gain. Each control is found by moving it: the AUX
-- channel that clearly moves most from where it was when Detect was pressed
-- (lib/setup_wizard_controls.lua movedChannel(), on the live MSP_RC
-- channels). The adjustment ranges (gainRange()) are written as soon as they
-- are found, so the knob works on the bench straight away.
--
--   gainQ     one knob, one per axis, or none
--   listen    "turn the knob" / "turn the roll gain knob"
--   lockQ     the DAMPED lock knob, or none (firmware with the lock only)
--   done      what is set up
--
-- The lock knob's center is the strength saved in the current PID profile
-- (lib/msp_base_mode_config.lua), so finding the knob saves that too, and
-- removing it turns the lock off.
--
-- The configurator shows Ethos screenshots of the radio setup; here the
-- steps are text.

local requireModule = package.loaded["wfsuite.lib.require"] or assert(loadfile("lib/require.lua"))()
local bus = requireModule("lib/bus.lua")
local ui = requireModule("app/setup_wizard_ui.lua")
local art = requireModule("app/setup_wizard_art.lua")
-- Freed when the step closes (app/setup_wizard_ui.lua's notLoaded()).
local OWNED = ui.notLoaded({"wfsuite.lib.setup_wizard_controls", "wfsuite.lib.msp_adjustments",
  "wfsuite.lib.msp_modes", "wfsuite.lib.msp_base_mode_config"})
local controls = requireModule("lib/setup_wizard_controls.lua")
local adjustments = requireModule("lib/msp_adjustments.lua")
local modes = requireModule("lib/msp_modes.lua")
local baseMode = requireModule("lib/msp_base_mode_config.lua")

local T = {
  title = "@i18n(app.modules.setup_wizard.tg_title)@",
  intro = "@i18n(app.modules.setup_wizard.tg_intro)@",
  turnKnob = "@i18n(app.modules.setup_wizard.tg_turn_knob)@",
  turnAxisKnob = "@i18n(app.modules.setup_wizard.tg_turn_axis_knob_fmt)@",
  gainQ = "@i18n(app.modules.setup_wizard.tg_gain_q)@",
  gainSingle = "@i18n(app.modules.setup_wizard.tg_gain_single)@",
  gainSeparate = "@i18n(app.modules.setup_wizard.tg_gain_separate)@",
  gainNone = "@i18n(app.modules.setup_wizard.tg_gain_none)@",
  gainCentre = "@i18n(app.modules.setup_wizard.tg_gain_centre)@",
  full = "@i18n(app.modules.setup_wizard.tg_full)@",
  timedOut = "@i18n(app.modules.setup_wizard.tg_timed_out)@",
  found = "@i18n(app.modules.setup_wizard.tg_found_fmt)@",
  doneTitle = "@i18n(app.modules.setup_wizard.tg_done_title)@",
  gainRow = "@i18n(app.modules.setup_wizard.tg_row_gain)@",
  lockTitle = "@i18n(app.modules.setup_wizard.tg_lock_title)@",
  lockQ = "@i18n(app.modules.setup_wizard.tg_lock_q)@",
  lockKnob = "@i18n(app.modules.setup_wizard.tg_lock_knob)@",
  lockNone = "@i18n(app.modules.setup_wizard.tg_lock_none)@",
  lockFixed = "@i18n(app.modules.setup_wizard.tg_lock_fixed_fmt)@",
  lockBlocked = "@i18n(app.modules.setup_wizard.tg_lock_blocked_fmt)@",
  auxFmt = "@i18n(app.modules.setup_wizard.tg_aux_fmt)@",
  start = "@i18n(app.modules.setup_wizard.btn_start)@",
  next = "@i18n(app.modules.setup_wizard.btn_next)@",
  detect = "@i18n(app.modules.setup_wizard.tg_detect)@",
  again = "@i18n(app.modules.setup_wizard.btn_again)@",
}

local AXIS_NAMES = {
  roll = "@i18n(app.modules.setup_wizard.axis_roll)@",
  pitch = "@i18n(app.modules.setup_wizard.axis_pitch)@",
  yaw = "@i18n(app.modules.setup_wizard.axis_yaw)@",
}

local AUX_OFFSET = 4          -- AUX1 is the fifth channel
local LISTEN_SECONDS = 15
-- A knob moves its channel a long way.
local MOVE_US = 250

local function new(wiz)
  local self = {liveRc = "rc"}
  local scr = ui.new(wiz)

  local ranges = nil
  local modeRanges = {}
  local base = nil              -- base mode config, nil without the DAMPED lock
  local screen = "intro"
  local note = nil
  local listening = nil         -- {axis =, start =, peaks =, untilAt =, queue =, after =}

  wiz.fetch({
    adj = function(ok, err) return adjustments.buildReadMessage(ok, err) end,
    modes = function(ok, err) return modes.buildModeRangesReadMessage(ok, err) end,
    base = function(ok, err) return baseMode.buildReadMessage(ok, err) end,
  }, function(results)
    ranges = results.adj and results.adj.ranges or {}
    modeRanges = results.modes or {}
    -- Without the mode ranges a taken channel can't be told from a free one.
    if results.modes and baseMode.validReply(results.base) and results.base.has_lock then base = results.base end
    wiz.rebuild()
  end)

  local function go(name, n)
    screen, note = name, n
    wiz.rebuild()
  end

  local function auxValues()
    local out = {}
    for i = AUX_OFFSET + 1, #wiz.rc do out[#out + 1] = wiz.rc[i] end
    return out
  end

  local function writeRange(range)
    local index = controls.slotFor(ranges, range.adjFunction)
    if index < 0 then
      note = T.full
      return false
    end
    wiz.change("adj_" .. index, ranges[index] or adjustments.defaultRange(), function(o)
      bus.publish("msp.request", adjustments.buildWriteMessage(index, o))
    end)
    ranges[index] = range
    bus.publish("msp.request", adjustments.buildWriteMessage(index, range))
    return true
  end

  local function removeFunction(adjFunction)
    for i = 1, #ranges do
      if ranges[i] and ranges[i].adjFunction == adjFunction then
        local off = controls.resetToOff(ranges[i])
        wiz.change("adj_" .. i, ranges[i], function(o)
          bus.publish("msp.request", adjustments.buildWriteMessage(i, o))
        end)
        ranges[i] = off
        bus.publish("msp.request", adjustments.buildWriteMessage(i, off))
      end
    end
  end

  local function writeLockStrength(strength)
    if base.damped_lock_strength == strength then return end
    wiz.change("base_mode", base, function(o)
      bus.publish("msp.request", baseMode.buildWriteMessage(o))
    end)
    local changed = {}
    for k, v in pairs(base) do changed[k] = v end
    changed.damped_lock_strength = strength
    base = changed
    bus.publish("msp.request", baseMode.buildWriteMessage(base))
  end

  -- The lock knob on AUX channel `aux`. Returns false and why when it can't go
  -- there.
  local function assignLock(aux)
    if controls.lockBlocker(ranges, modeRanges, aux) then
      return false, string.format(T.lockBlocked, aux + 1)
    end
    if controls.slotFor(ranges, controls.DAMPED_LOCK) < 0 then return false, T.full end
    writeLockStrength(controls.lockCentreFor(ranges, base.damped_lock_strength))
    return writeRange(controls.lockRange(aux))
  end

  local function removeLock()
    if controls.channelOf(ranges, controls.DAMPED_LOCK) == nil then return end
    writeLockStrength(0)
    removeFunction(controls.DAMPED_LOCK)
  end

  -- The screen after the gain question.
  local function afterGain() return base and "lockQ" or "done" end

  local function removeAll(functions)
    for _, axis in ipairs(controls.AXES) do removeFunction(functions[axis]) end
  end

  -- queue: the detections to run in turn, {axis =} each (nil: all axes at once).
  local function listen(queue, after)
    local first = table.remove(queue, 1)
    local start = auxValues()
    local peaks = {}
    for i = 1, #start do peaks[i] = 0 end
    listening = {axis = first.axis, start = start, peaks = peaks,
      untilAt = os.clock() + LISTEN_SECONDS, queue = queue, after = after}
    go("listen")
  end

  local function onDetected(aux)
    local l = listening
    local ok = true
    if l.axis == "lock" then
      local why
      ok, why = assignLock(aux)
      listening = nil
      if ok then go("done", string.format(T.found, aux + 1)) else go("lockQ", why) end
      return
    elseif l.axis then
      ok = writeRange(controls.gainRange(l.axis, aux))
    else
      for _, axis in ipairs(controls.AXES) do ok = writeRange(controls.gainRange(axis, aux)) and ok end
    end
    listening = nil
    if ok and #l.queue > 0 then
      listen(l.queue, l.after)
    else
      -- The lock question gets no "found": it would read as the lock's.
      local found = l.after == "done" and string.format(T.found, aux + 1) or nil
      if ok then go(l.after, found) else go(l.after, T.full) end
    end
  end

  local function prompt(l)
    if l.axis and l.axis ~= "lock" then return string.format(T.turnAxisKnob, AXIS_NAMES[l.axis]) end
    return T.turnKnob
  end

  local function describeGain()
    local mode = controls.gainMode(ranges)
    if mode == "single" then
      return T.gainSingle .. ", " .. string.format(T.auxFmt, controls.channelOf(ranges, controls.MASTER_GAIN.roll) + 1)
    elseif mode == "separate" then
      return T.gainSeparate
    end
    return T.gainNone
  end

  local function describeLock()
    local aux = controls.channelOf(ranges, controls.DAMPED_LOCK)
    if aux ~= nil then
      if controls.lockBlocker(ranges, modeRanges, aux) then
        return string.format(T.lockBlocked, aux + 1), true
      end
      return string.format(T.auxFmt, aux + 1)
    end
    if base.damped_lock_strength > 0 then return string.format(T.lockFixed, base.damped_lock_strength) end
    return T.lockNone
  end

  function self.build()
    scr:begin()
    if not ranges then
      scr:text(T.title, "@i18n(app.msg_loading)@")
      return nil
    end

    if screen == "intro" then
      scr:text(T.title, T.intro)
      scr:picture(art.layout(wiz.surfaces(), nil))
      return scr:row(nil, {{text = T.start, primary = true, press = function() go("gainQ") end}})

    elseif screen == "gainQ" then
      local mode = controls.gainMode(ranges)
      scr:text(T.title, T.gainQ .. " " .. T.gainCentre, note)
      -- The grid first: the encoder visits fields in the order they are made.
      local focus = scr:grid({
        {text = T.gainSingle, primary = mode == "single", press = function()
          listen({{axis = nil}}, afterGain())
        end},
        {text = T.gainSeparate, primary = mode == "separate", press = function()
          listen({{axis = "roll"}, {axis = "pitch"}, {axis = "yaw"}}, afterGain())
        end},
        {text = T.gainNone, primary = mode == "none", press = function()
          removeAll(controls.MASTER_GAIN)
          go(afterGain())
        end},
      }, 1)
      -- Next keeps the gain knob as it is set up now.
      local forward = scr:row(function() go("intro") end, nil, {text = T.next, press = function() go(afterGain()) end})
      return focus or forward

    elseif screen == "lockQ" then
      local assigned = controls.channelOf(ranges, controls.DAMPED_LOCK) ~= nil
      scr:text(T.lockTitle, T.lockQ, note)
      local focus = scr:grid({
        {text = T.lockKnob, primary = assigned, press = function() listen({{axis = "lock"}}, "done") end},
        {text = T.lockNone, primary = not assigned, press = function()
          removeLock()
          go("done")
        end},
      }, 1)
      -- Next keeps the lock knob as it is set up now.
      local forward = scr:row(function() go("gainQ") end, nil, {text = T.next, press = function() go("done") end})
      return focus or forward

    elseif screen == "listen" then
      local isLock = listening.axis == "lock"
      scr:text(isLock and T.lockTitle or T.title, prompt(listening))
      -- Back cancels the listening.
      return scr:row(function()
        listening = nil
        go(isLock and "lockQ" or "gainQ")
      end, nil, false)
    end

    scr:text(T.doneTitle, nil, note)
    local rows = {{T.gainRow, describeGain()}}
    if base then
      local text, warn = describeLock()
      rows[2] = {T.lockTitle, text, warn}
    end
    scr:rows(rows)
    return scr:row(function() go(base and "lockQ" or "gainQ") end)
  end

  function self.paint() scr:paint() end

  function self.wakeup(now)
    local l = listening
    if not l or screen ~= "listen" then return end
    if now > l.untilAt then
      listening = nil
      go(l.axis == "lock" and "lockQ" or "gainQ", T.timedOut)
      return
    end
    local values = auxValues()
    for i = 1, #values do
      if l.start[i] == nil then l.start[i], l.peaks[i] = values[i], 0 end
      local move = math.abs(values[i] - l.start[i])
      if move > (l.peaks[i] or 0) then l.peaks[i] = move end
    end
    local aux = controls.movedChannel(l.peaks, {}, MOVE_US)
    if aux >= 0 then onDetected(aux) end
  end

  function self.released() scr:refresh() end

  return self
end

return {new = new, owned = OWNED}
