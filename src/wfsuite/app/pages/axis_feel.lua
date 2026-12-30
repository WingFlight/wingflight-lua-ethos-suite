-- Axis Feel page. Loaded on demand from Flight Tuning -> Flight Feel ->
-- Axis Feel (the Configurator's "Axis feel" section of its Profiles tab).
-- It used to be the Base Mode page; the codec and the MSP command keep the
-- base-mode name.
--
-- Edits the current PID profile's gyro_authority and iterm_stick_limit from
-- MSP2_WING_BASE_MODE_CONFIG / MSP2_WING_SET_BASE_MODE_CONFIG (0x5F3E /
-- 0x5F3F, see lib/msp_base_mode_config.lua). The reply also carries the
-- current rate profile's throws; the codec reads and writes all settings
-- unchanged, so saving here leaves the throws as they were.
--
-- profileField = "pidProfile": gyro_authority and iterm_stick_limit belong to
-- the PID profile, so the page reloads when the active PID profile changes.
-- The rate profile's throws are on the Rates page.
--
-- DAMPED lock (payload version 5, same PID profile): strength 0 is plain
-- DAMPED. Firmware that replies version 4 has no lock, so its strength stays
-- disabled and the codec writes the 9-byte payload.
--
-- "Lock in force" below it is the strength the flight controller is using and
-- the channel of the knob that sets it. A knob (adjustment 126) replaces the
-- saved strength, so the saved one alone can be misleading.
--
-- The DAMPED stick rate in the same message is not shown: it is in deg/s, which
-- pilots are not asked to set. The Tune Advisor measures and writes it. The
-- codec writes it back as read.

local requireModule = package.loaded["wfsuite.lib.require"] or assert(loadfile("lib/require.lua"))()
local pageRuntime = requireModule("app/page_runtime.lua")
local fieldLayout = requireModule("app/field_layout.lua")
local baseModeConfig = requireModule("lib/msp_base_mode_config.lua")
local lockLive = requireModule("lib/msp_lock_live.lua")
local adjustments = requireModule("lib/msp_adjustments.lua")
local bus = requireModule("lib/bus.lua")

local PAGE_TITLE = "@i18n(app.modules.master_gains.name)@ / @i18n(app.modules.axis_feel.name)@"

local AXIS_COLUMNS = {
  {title = "@i18n(app.modules.rates.roll)@", axis = "roll"},
  {title = "@i18n(app.modules.rates.pitch)@", axis = "pitch"},
  {title = "@i18n(app.modules.rates.yaw)@", axis = "yaw"},
}

local DAMPED_LOCK_ADJUSTMENT = 126
local LIVE_PERIOD = 2         -- seconds between reads
local LIVE_TIMEOUT = 5        -- a read with no answer by then is given up
local LIVE_MAX_ERRORS = 3     -- in a row: the firmware does not send it

local function open(opts)
  local runtime
  local liveField, liveStrength, knobChannel
  local readAt, reading, errors = 0, false, 0

  local function showLive()
    if liveStrength == nil then
      liveField:value("-")
    elseif knobChannel then
      liveField:value(string.format("%d%% (@i18n(app.modules.base_mode.channel_fmt)@)", liveStrength, knobChannel))
    else
      liveField:value(string.format("%d%%", liveStrength))
    end
  end

  local function setLive(strength)
    if runtime.disposed then return end
    reading = false
    errors = strength and 0 or errors + 1
    if strength ~= liveStrength then
      liveStrength = strength
      showLive()
    end
  end

  local function setKnob(channel)
    if runtime.disposed then return end
    knobChannel = channel
    showLive()
  end

  local function readKnob()
    bus.publish("msp.request", lockLive.buildFindSlotMessage(DAMPED_LOCK_ADJUSTMENT, function(slot)
      if runtime.disposed then return end
      if not slot then return setKnob(nil) end
      bus.publish("msp.request", adjustments.buildReadSlotMessage(slot, function(range)
        -- Channel 0 in the slot is AUX1, CH 5
        setKnob(range.adjFunction == DAMPED_LOCK_ADJUSTMENT and range.adjChannel + 5 or nil)
      end))
    end))
  end

  local function liveFailed() setLive(nil) end

  local function pollLive()
    if not runtime.loaded or runtime.activeDialog or runtime.busy then return end
    if not runtime.data.has_lock or errors >= LIVE_MAX_ERRORS then return end
    local now = os.clock()
    if now - readAt < (reading and LIVE_TIMEOUT or LIVE_PERIOD) then return end
    readAt = now
    reading = true
    bus.publish("msp.request", lockLive.buildReadMessage(setLive, liveFailed))
  end

  runtime = pageRuntime.new({
    pageTitle = PAGE_TITLE,
    logTag = "axisfeel",
    mspModule = baseModeConfig,
    isMspPage = true,
    opts = opts,
    profileField = "pidProfile",
    unloadPackageKeys = {
      "wfsuite.lib.msp_base_mode_config",
      "wfsuite.lib.msp_lock_live",
      "wfsuite.lib.msp_adjustments",
    },
    onWakeup = pollLive,
    validateRead = baseModeConfig.validReply,
    onLoaded = function()
      local field = runtime.fields.damped_lock_strength
      if field then field:enable(runtime.data.has_lock == true) end
      if runtime.data.has_lock then
        readAt, reading, errors = 0, false, 0
        readKnob()
      end
    end,
  })

  form.clear()
  runtime:buildChrome()

  local gyroColumns = {}
  for i, column in ipairs(AXIS_COLUMNS) do
    gyroColumns[i] = {title = column.title, spec = {key = column.axis .. "_gyro_authority"}}
  end
  fieldLayout.buildGroup(runtime, "@i18n(app.modules.base_mode.gyro_authority)@", gyroColumns)

  local itermColumns = {}
  for i, column in ipairs(AXIS_COLUMNS) do
    itermColumns[i] = {title = column.title, spec = {key = column.axis .. "_iterm_stick_limit"}}
  end
  fieldLayout.buildGroup(runtime, "@i18n(app.modules.base_mode.iterm_stick_limit)@", itermColumns)

  fieldLayout.buildGroup(runtime, "@i18n(app.modules.base_mode.damped_lock)@", {
    {title = "@i18n(app.modules.pid_controller.strength)@ (@i18n(app.modules.profile_select.pid_profile)@)", spec = {key = "damped_lock_strength"}},
  })

  liveField = form.addStaticText(form.addLine("@i18n(app.modules.base_mode.lock_in_force)@"), nil, "-")

  runtime:loadInitial()
end

return {open = open}
