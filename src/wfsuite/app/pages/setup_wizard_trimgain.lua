-- Setup Wizard step: Gain. Opened by app/pages/setup_wizard.lua.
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
--   done      what is set up
--
-- The configurator shows Ethos screenshots of the radio setup; here the
-- steps are text.

local requireModule = package.loaded["wfsuite.lib.require"] or assert(loadfile("lib/require.lua"))()
local bus = requireModule("lib/bus.lua")
local ui = requireModule("app/setup_wizard_ui.lua")
local art = requireModule("app/setup_wizard_art.lua")
-- Freed when the step closes (app/setup_wizard_ui.lua's notLoaded()).
local OWNED = ui.notLoaded({"wfsuite.lib.setup_wizard_controls", "wfsuite.lib.msp_adjustments"})
local controls = requireModule("lib/setup_wizard_controls.lua")
local adjustments = requireModule("lib/msp_adjustments.lua")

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
  local screen = "intro"
  local note = nil
  local listening = nil         -- {axis =, start =, peaks =, untilAt =, queue =, after =}

  wiz.fetch({adj = function(ok, err) return adjustments.buildReadMessage(ok, err) end}, function(results)
    ranges = results.adj and results.adj.ranges or {}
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
    if l.axis then
      ok = writeRange(controls.gainRange(l.axis, aux))
    else
      for _, axis in ipairs(controls.AXES) do ok = writeRange(controls.gainRange(axis, aux)) and ok end
    end
    listening = nil
    if ok and #l.queue > 0 then
      listen(l.queue, l.after)
    else
      go(l.after, ok and string.format(T.found, aux + 1) or T.full)
    end
  end

  local function prompt(l)
    if l.axis then return string.format(T.turnAxisKnob, AXIS_NAMES[l.axis]) end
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
          listen({{axis = nil}}, "done")
        end},
        {text = T.gainSeparate, primary = mode == "separate", press = function()
          listen({{axis = "roll"}, {axis = "pitch"}, {axis = "yaw"}}, "done")
        end},
        {text = T.gainNone, primary = mode == "none", press = function()
          removeAll(controls.MASTER_GAIN)
          go("done")
        end},
      }, 1)
      -- Next keeps the gain knob as it is set up now.
      local forward = scr:row(function() go("intro") end, nil, {text = T.next, press = function() go("done") end})
      return focus or forward

    elseif screen == "listen" then
      scr:text(T.title, prompt(listening))
      -- Back cancels the listening.
      return scr:row(function()
        listening = nil
        go("gainQ")
      end, nil, false)
    end

    scr:text(T.doneTitle, nil, note)
    scr:rows({{T.gainRow, describeGain()}})
    return scr:row(function() go("gainQ") end)
  end

  function self.paint() scr:paint() end

  function self.wakeup(now)
    local l = listening
    if not l or screen ~= "listen" then return end
    if now > l.untilAt then
      listening = nil
      go("gainQ", T.timedOut)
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
