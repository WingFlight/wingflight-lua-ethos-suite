-- Axis Feel page. Loaded on demand from Flight Tuning -> Flight Feel ->
-- Axis Feel (the Configurator's "Axis feel" section of its Profiles tab).
-- It used to be the Base Mode page, when it also chose DAMPED or RATE as
-- the base mode (rate_default, since removed from the firmware); the
-- codec and the MSP command keep the base-mode name.
--
-- Edits the current PID profile's gyro_authority and iterm_stick_limit from
-- MSP2_WING_BASE_MODE_CONFIG / MSP2_WING_SET_BASE_MODE_CONFIG (0x5F3E /
-- 0x5F3F, see lib/msp_base_mode_config.lua). The reply also carries the
-- current rate profile's throws; the codec reads and writes all settings
-- unchanged, so saving here leaves the throws as they were.
--
-- profileField = "pidProfile": gyro_authority and iterm_stick_limit belong to
-- the PID profile, so the page reloads when the active PID profile changes.
-- The rate profile's throws are on the Rates page. RATE itself is selected by
-- the RATE switch on the Modes page.
--
-- DAMPED lock (payload version 5, same PID profile): strength 0 is plain
-- DAMPED. Firmware that replies version 4 has no lock, so its strength stays
-- disabled and the codec writes the 9-byte payload.
--
-- DAMPED stick rate (same PID profile): how fast the model turns at full stick,
-- 0 = off. Disabled on firmware whose reply does not carry it.

local requireModule = package.loaded["wfsuite.lib.require"] or assert(loadfile("lib/require.lua"))()
local pageRuntime = requireModule("app/page_runtime.lua")
local fieldLayout = requireModule("app/field_layout.lua")
local baseModeConfig = requireModule("lib/msp_base_mode_config.lua")

local PAGE_TITLE = "@i18n(app.modules.master_gains.name)@ / @i18n(app.modules.axis_feel.name)@"

local AXIS_COLUMNS = {
  {title = "@i18n(app.modules.rates.roll)@", axis = "roll"},
  {title = "@i18n(app.modules.rates.pitch)@", axis = "pitch"},
  {title = "@i18n(app.modules.rates.yaw)@", axis = "yaw"},
}

local function open(opts)
  local runtime
  runtime = pageRuntime.new({
    pageTitle = PAGE_TITLE,
    logTag = "axisfeel",
    mspModule = baseModeConfig,
    isMspPage = true,
    opts = opts,
    profileField = "pidProfile",
    unloadPackageKeys = {"wfsuite.lib.msp_base_mode_config"},
    validateRead = baseModeConfig.validReply,
    onLoaded = function()
      local field = runtime.fields.damped_lock_strength
      if field then field:enable(runtime.data.has_lock == true) end
      for _, key in ipairs(baseModeConfig.STICK_RATE_FIELDS) do
        field = runtime.fields[key]
        if field then field:enable(runtime.data.has_stick_rate == true) end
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

  local stickRateColumns = {}
  for i, column in ipairs(AXIS_COLUMNS) do
    stickRateColumns[i] = {title = column.title, spec = {key = column.axis .. "_stick_rate"}}
  end
  fieldLayout.buildGroup(runtime, "@i18n(app.modules.base_mode.stick_rate)@", stickRateColumns)

  local itermColumns = {}
  for i, column in ipairs(AXIS_COLUMNS) do
    itermColumns[i] = {title = column.title, spec = {key = column.axis .. "_iterm_stick_limit"}}
  end
  fieldLayout.buildGroup(runtime, "@i18n(app.modules.base_mode.iterm_stick_limit)@", itermColumns)

  fieldLayout.buildGroup(runtime, "@i18n(app.modules.base_mode.damped_lock)@", {
    {title = "@i18n(app.modules.pid_controller.strength)@ (@i18n(app.modules.profile_select.pid_profile)@)", spec = {key = "damped_lock_strength"}},
  })

  runtime:loadInitial()
end

return {open = open}
