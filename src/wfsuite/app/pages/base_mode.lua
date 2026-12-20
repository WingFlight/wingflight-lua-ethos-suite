-- Base Mode page. Loaded on demand from Flight Tuning -> Base Mode.
--
-- Edits the base-mode globals (rate_default, flap_channel, flap_retracted,
-- flap_threshold) and the current PID profile's gyro_authority and
-- iterm_stick_limit from MSP2_WING_BASE_MODE_CONFIG /
-- MSP2_WING_SET_BASE_MODE_CONFIG (0x5F3E / 0x5F3F, see
-- lib/msp_base_mode_config.lua). The reply also carries the current rate
-- profile's throws; the codec reads and writes all 16 settings unchanged, so
-- saving here leaves them as they were.
--
-- profileField = "pidProfile": gyro_authority and iterm_stick_limit belong to
-- the PID profile, so the page reloads when the active PID profile changes.
-- The base-mode globals are not profile-scoped; the rate profile's throws are
-- on the Throws page.

local requireModule = package.loaded["wfsuite.lib.require"] or assert(loadfile("lib/require.lua"))()
local pageRuntime = requireModule("app/page_runtime.lua")
local fieldLayout = requireModule("app/field_layout.lua")
local baseModeConfig = requireModule("lib/msp_base_mode_config.lua")

local PAGE_TITLE = "@i18n(app.modules.base_mode.name)@"

local OFF_ON = {
  {"@i18n(app.modules.base_mode.off)@", 0},
  {"@i18n(app.modules.base_mode.on)@", 1},
}

local FLAP_CHOICES = {
  {"@i18n(app.modules.base_mode.flap_auto)@", baseModeConfig.FLAP_CHANNEL_AUTO},
}
for channel = 1, 24 do
  FLAP_CHOICES[#FLAP_CHOICES + 1] = {
    string.format("@i18n(app.modules.base_mode.channel_fmt)@", channel),
    channel,
  }
end
FLAP_CHOICES[#FLAP_CHOICES + 1] = {
  "@i18n(app.modules.base_mode.flap_none)@",
  baseModeConfig.FLAP_CHANNEL_NONE,
}

local AXIS_COLUMNS = {
  {title = "@i18n(app.modules.rates.roll)@", axis = "roll"},
  {title = "@i18n(app.modules.rates.pitch)@", axis = "pitch"},
  {title = "@i18n(app.modules.rates.yaw)@", axis = "yaw"},
}

local function open(opts)
  local runtime = pageRuntime.new({
    pageTitle = PAGE_TITLE,
    logTag = "basemode",
    mspModule = baseModeConfig,
    isMspPage = true,
    opts = opts,
    profileField = "pidProfile",
    unloadPackageKeys = {"wfsuite.lib.msp_base_mode_config"},
    validateRead = baseModeConfig.validReply,
  })

  form.clear()
  runtime:buildChrome()
  local dataRef = runtime.dataRef
  local controlRef = runtime.controlRef

  fieldLayout.buildSingle(runtime, "@i18n(app.modules.base_mode.rate_default)@", {
    key = "rate_default",
    choices = OFF_ON,
  })

  local flapLine = form.addLine("@i18n(app.modules.base_mode.flap_channel)@")
  local flapField = form.addChoiceField(flapLine, nil, FLAP_CHOICES,
    function()
      local raw = dataRef.data.flap_channel
      if raw == baseModeConfig.FLAP_CHANNEL_NONE then return raw end
      if raw and raw >= 0 and raw <= 24 then return raw end
      return baseModeConfig.FLAP_CHANNEL_AUTO
    end,
    function(value)
      dataRef.data.flap_channel = value
      local rt = controlRef.runtime
      if rt then rt:refreshDirty() end
    end)
  runtime:registerField("flap_channel", flapField)

  fieldLayout.buildSingle(runtime, "@i18n(app.modules.base_mode.flap_retracted)@", {key = "flap_retracted"})
  fieldLayout.buildSingle(runtime, "@i18n(app.modules.base_mode.flap_threshold)@", {key = "flap_threshold"})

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

  runtime:loadInitial()
end

return {open = open}
