-- Throws page. Loaded on demand from Flight Tuning -> Throws.
--
-- Edits the current rate profile's stick_throw fields of
-- MSP2_WING_BASE_MODE_CONFIG / MSP2_WING_SET_BASE_MODE_CONFIG (0x5F3E /
-- 0x5F3F, see lib/msp_base_mode_config.lua). The reply also carries the
-- base-mode settings and the current PID profile's axis settings; the
-- codec reads and writes all settings unchanged, so saving here leaves them
-- as they were. The throws share the axis expo from MSP_RC_TUNING.
--
-- profileField = "rateProfile": stick_throw belongs to the rate profile,
-- so the page shows the rate profile suffix and reloads when the active
-- rate profile changes.

local requireModule = package.loaded["wfsuite.lib.require"] or assert(loadfile("lib/require.lua"))()
local pageRuntime = requireModule("app/page_runtime.lua")
local fieldLayout = requireModule("app/field_layout.lua")
local baseModeConfig = requireModule("lib/msp_base_mode_config.lua")

local PAGE_TITLE = "@i18n(app.modules.throws.name)@"

local COLUMNS = {
  {title = "@i18n(app.modules.rates.roll)@", axis = "roll"},
  {title = "@i18n(app.modules.rates.pitch)@", axis = "pitch"},
  {title = "@i18n(app.modules.rates.yaw)@", axis = "yaw"},
}
local ROWS = {
  {label = "@i18n(app.modules.throws.throw)@", suffix = "throw"},
}

local function open(opts)
  local runtime = pageRuntime.new({
    pageTitle = PAGE_TITLE,
    logTag = "throws",
    mspModule = baseModeConfig,
    isMspPage = true,
    opts = opts,
    profileField = "rateProfile",
    unloadPackageKeys = {"wfsuite.lib.msp_base_mode_config"},
    validateRead = baseModeConfig.validReply,
  })

  form.clear()
  runtime:buildChrome()

  local headerLine = form.addLine(" ")
  local headerSlots = form.getFieldSlots(headerLine, {0, 0, 0})
  for i, column in ipairs(COLUMNS) do
    form.addStaticText(headerLine, headerSlots[i], column.title, RIGHT)
  end

  for _, row in ipairs(ROWS) do
    local line = form.addLine(row.label)
    local slots = form.getFieldSlots(line, {0, 0, 0})
    for i, column in ipairs(COLUMNS) do
      fieldLayout.buildField(runtime, line, slots[i], {key = column.axis .. "_" .. row.suffix})
    end
  end

  runtime:loadInitial()
end

return {open = open}
