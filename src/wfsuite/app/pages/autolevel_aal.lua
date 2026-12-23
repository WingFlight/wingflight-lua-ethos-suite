-- Flight Tuning -> Advanced -> Flight Modes -> Adaptive Att Lock.
-- Adaptive Attitude Lock (BOX permanent id 67). Its fields are optional on the
-- wire (see lib/msp_pid_profile.lua), so they stay disabled on firmware that
-- doesn't send them.
local autolevel = assert(loadfile("app/pages/autolevel.lua"))()

local AAL_KEYS = {
  "aal_gain_0", "aal_gain_1", "aal_gain_2", "aal_deadband", "aal_authority_min",
  "aal_max_error", "aal_relax_time", "aal_capture_time", "aal_max_rate",
}

local function buildFields(runtime, fieldLayout)
  fieldLayout.buildGroup(runtime, "@i18n(app.modules.autolevel.gain)@", {
    {title = "@i18n(app.modules.pid_controller.roll)@", spec = {key = "aal_gain_0"}},
    {title = "@i18n(app.modules.pid_controller.pitch)@", spec = {key = "aal_gain_1"}},
    {title = "@i18n(app.modules.pid_controller.yaw)@", spec = {key = "aal_gain_2"}},
  })
  fieldLayout.buildGroup(runtime, "", {
    {title = "@i18n(app.modules.autolevel.deadband)@", spec = {key = "aal_deadband"}},
    {title = "@i18n(app.modules.autolevel.aal_authority)@", spec = {key = "aal_authority_min"}},
  })
  fieldLayout.buildGroup(runtime, "", {
    {title = "@i18n(app.modules.autolevel.aal_max_error)@", spec = {key = "aal_max_error"}},
    {title = "@i18n(app.modules.autolevel.rate)@", spec = {key = "aal_max_rate"}},
  })
  fieldLayout.buildGroup(runtime, "", {
    {title = "@i18n(app.modules.autolevel.aal_capture)@", spec = {key = "aal_capture_time"}},
    {title = "@i18n(app.modules.autolevel.aal_relax)@", spec = {key = "aal_relax_time"}},
  })
end

local function onLoaded(runtime)
  if runtime.data.has_aal then return end
  for _, key in ipairs(AAL_KEYS) do
    local field = runtime.fields[key]
    if field then field:enable(false) end
  end
end

local function open(opts)
  autolevel.open(opts, "@i18n(app.modules.autolevel.aal)@", buildFields, onLoaded)
end

return {open = open}
