-- Rates and Throws page. Loaded on demand (plain loadfile) only when the
-- user opens Flight Tuning -> Rates -- see app/tool.lua.
--
-- Shows the current rate profile's Throw, Rate % and shared Expo together,
-- matching the Configurator's Rates tab:
--  - Throw (DAMPED, MANUAL): full-stick surface travel from
--    MSP2_WING_BASE_MODE_CONFIG (lib/msp_base_mode_config.lua).
--  - Rate % (RATE): full-stick rotation rate as a percentage of 500 deg/s,
--    from MSP_RC_TUNING (lib/msp_rc_tuning.lua). The full-stick deg/s it
--    gives is shown under each value (Rate % x 5). The whole row is left
--    out when RATE is not in use (see lib/msp_mode_ranges.lua's rateInUse:
--    rate_default on, RATE currently flown, or a RATE range on Modes).
--  - Expo: one cubic expo per axis shared by the throw and the rate.
--
-- No axis-4 (Collective) row and no rates_type/table-picker concept, and no
-- separate Throw Expo or Shape field: wingflight-firmware hardcodes a single
-- rate-curve formula (applyWingflightRates() in src/main/fc/rc_rates.c) and
-- the throws share the axis expo (applyThrowExpo() in flight/setpoint.c).
--
-- Multi-source page (app/page_runtime.lua's `sources`): baseMode and
-- rcTuning are both writable, modes is read-only. baseMode is listed first
-- because the firmware refuses its write while armed; Save checks that
-- before writing rcTuning too (isMspPage = true gates the whole save while
-- armed). The base-mode write carries rate_default, gyro authority and
-- I-term stick limit unchanged, the same round-trip the Throws/Base Mode
-- pages do. profileField = "rateProfile": both settings sets belong to the
-- active rate profile, so the title carries the rate profile suffix and a
-- rate-profile switch reloads the page.

local requireModule = package.loaded["wfsuite.lib.require"] or assert(loadfile("lib/require.lua"))()
local pageRuntime = requireModule("app/page_runtime.lua")
local fieldLayout = requireModule("app/field_layout.lua")
local rcTuning = requireModule("lib/msp_rc_tuning.lua")
local baseModeConfig = requireModule("lib/msp_base_mode_config.lua")
local modeRanges = requireModule("lib/msp_mode_ranges.lua")
local rateCurveScale = requireModule("lib/rate_curve_scale.lua")

local PAGE_TITLE = "@i18n(app.modules.rates.name)@"

local AXES = {
  {axis = 1, key = "roll", label = "@i18n(app.modules.rates.roll)@"},
  {axis = 2, key = "pitch", label = "@i18n(app.modules.rates.pitch)@"},
  {axis = 3, key = "yaw", label = "@i18n(app.modules.rates.yaw)@"},
}

local FULL_STICK_FMT = "@i18n(app.modules.rates.full_stick_fmt)@"
-- Rate % -> full-stick deg/s (100 % = 500 deg/s).
local DPS_PER_RATE_PERCENT = 5

local function rateKey(axis)
  return "rcRates_" .. axis.axis
end

local function expoKey(axis)
  return "rcExpo_" .. axis.axis
end

-- opts.onBack: called to return to the menu (the header's Menu button or
-- the physical Back key -- see app/page_runtime.lua's buildChrome()).
-- opts.setEventHandler/opts.setWakeupHandler/opts.setCleanupHandler: see
-- app/menu_container.lua and app/tool.lua for how Ethos's
-- event()/wakeup()/close() reach a page.
local function open(opts)
  local buildFields

  local runtime = pageRuntime.new({
    pageTitle = PAGE_TITLE,
    logTag = "rates",
    sources = {
      {key = "baseMode", mspModule = baseModeConfig, validate = baseModeConfig.validReply},
      {key = "rcTuning", mspModule = rcTuning},
      {key = "modes", mspModule = modeRanges},
    },
    opts = opts,
    -- "Rates #<profile>" title suffix + auto-reload-on-profile-switch,
    -- same mechanism app/pages/pids.lua gets from the default
    -- "pidProfile" -- this page's data is scoped by *rate* profile instead.
    profileField = "rateProfile",
    -- The base-mode write is refused while armed, so gate the whole page
    -- save the same way Base Mode does.
    isMspPage = true,
    unloadPackageKeys = {
      "wfsuite.lib.msp_rc_tuning",
      "wfsuite.lib.msp_base_mode_config",
      "wfsuite.lib.msp_mode_ranges",
      "wfsuite.lib.msp_modes",
    },
    onLoaded = function()
      if buildFields then buildFields() end
    end,
  })

  form.clear()
  runtime:buildChrome()
  -- Captured right after buildChrome(), not closing over `runtime` in the
  -- field closures -- see app/pages/pids.lua's comment on why dataRef/
  -- controlRef are the safe indirections (Ethos retains some form
  -- callbacks past this page's lifetime).
  local dataRef = runtime.dataRef
  local controlRef = runtime.controlRef
  local function markDirty()
    local rt = controlRef.runtime
    if rt then rt:markDirty() end
  end

  local fullStickFields = nil
  local function updateFullStick()
    if not fullStickFields then return end
    local tuning = dataRef.data.rcTuning or {}
    for i, axis in ipairs(AXES) do
      local field = fullStickFields[i]
      if field and field.value then
        local ratePercent = rateCurveScale.toDisplayInt(
          tuning[rateKey(axis)] or 0, "rcRate", "main")
        field:value(string.format(FULL_STICK_FMT, ratePercent * DPS_PER_RATE_PERCENT))
      end
    end
  end

  local fieldsBuilt = false
  buildFields = function()
    if fieldsBuilt then return end
    fieldsBuilt = true

    local baseMode = dataRef.data.baseMode or {}
    local rateInUse = modeRanges.rateInUse(baseMode, dataRef.data.modes)

    -- Column header row: Roll / Pitch / Yaw. A blank-but-non-empty label
    -- (" ", not "") reserves the row-label gutter so the slots line up with
    -- the rows below (same convention as app/pages/pids.lua).
    local headerLine = form.addLine(" ")
    local headerSlots = form.getFieldSlots(headerLine, {0, 0, 0})
    for i, axis in ipairs(AXES) do
      form.addStaticText(headerLine, headerSlots[i], axis.label, RIGHT)
    end

    -- Throw row (DAMPED/MANUAL; also the RATE feedforward match).
    local throwLine = form.addLine("@i18n(app.modules.rates.throw_modes)@")
    local throwSlots = form.getFieldSlots(throwLine, {0, 0, 0})
    for i, axis in ipairs(AXES) do
      fieldLayout.buildField(runtime, throwLine, throwSlots[i], {
        key = axis.key .. "_throw",
        source = "baseMode",
      })
    end

    fullStickFields = nil
    if rateInUse then
      -- Rate % row.
      local rateLine = form.addLine("@i18n(app.modules.rates.rate_modes)@")
      local rateSlots = form.getFieldSlots(rateLine, {0, 0, 0})
      local rateMin, rateMax, rateDecimals =
        rateCurveScale.displayBounds("rcRate", "main")
      for i, axis in ipairs(AXES) do
        local key = rateKey(axis)
        local field = form.addNumberField(rateLine, rateSlots[i], rateMin, rateMax,
          function()
            local tuning = dataRef.data.rcTuning
            return rateCurveScale.toDisplayInt(tuning and tuning[key] or 0, "rcRate", "main")
          end,
          function(value)
            markDirty()
            local tuning = dataRef.data.rcTuning
            if tuning then
              tuning[key] = rateCurveScale.fromDisplayInt(value, "rcRate", "main")
            end
            updateFullStick()
          end)
        field:decimals(rateDecimals)
        if field.step then
          field:step(rateCurveScale.displayStep("rcRate", "main"))
        end
        field:default(rateCurveScale.defaultDisplayInt("rcRate", axis.axis, "main"))
        runtime:registerField("rcTuning:" .. key, field)
      end

      -- Full-stick deg/s the Rate % values give, read-only under Rate.
      local fullStickLine = form.addLine("@i18n(app.modules.rates.full_stick)@")
      local fullStickSlots = form.getFieldSlots(fullStickLine, {0, 0, 0})
      fullStickFields = {}
      for i = 1, #AXES do
        fullStickFields[i] =
          form.addStaticText(fullStickLine, fullStickSlots[i], "--", RIGHT)
      end
    end

    -- Expo row (shared by the throw and the rate).
    local expoLabel = rateInUse and "@i18n(app.modules.rates.expo_modes_both)@"
      or "@i18n(app.modules.rates.expo_modes_throw)@"
    local expoLine = form.addLine(expoLabel)
    local expoSlots = form.getFieldSlots(expoLine, {0, 0, 0})
    local expoMin, expoMax, expoDecimals =
      rateCurveScale.displayBounds("expo", "main")
    for i, axis in ipairs(AXES) do
      local key = expoKey(axis)
      local field = form.addNumberField(expoLine, expoSlots[i], expoMin, expoMax,
        function()
          local tuning = dataRef.data.rcTuning
          return rateCurveScale.toDisplayInt(tuning and tuning[key] or 0, "expo", "main")
        end,
        function(value)
          markDirty()
          local tuning = dataRef.data.rcTuning
          if tuning then
            tuning[key] = rateCurveScale.fromDisplayInt(value, "expo", "main")
          end
        end)
      field:decimals(expoDecimals)
      if field.step then
        field:step(rateCurveScale.displayStep("expo", "main"))
      end
      field:default(rateCurveScale.defaultDisplayInt("expo", axis.axis, "main"))
      runtime:registerField("rcTuning:" .. key, field)
    end

    -- Fields built here were not in runtime.fields when loadData()'s own
    -- "enable every registered field" pass ran, so enable them now
    -- (same pattern as app/pages/configuration.lua).
    for _, field in pairs(runtime.fields) do
      field:enable(true)
    end
    updateFullStick()
  end

  runtime:loadInitial()
end

return {open = open}
