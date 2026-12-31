-- Settings -> General.

local requireModule = package.loaded["wfsuite.lib.require"] or assert(loadfile("lib/require.lua"))()
local bus = requireModule("lib/bus.lua")
local closeKey = requireModule("app/close_key.lua")
local header = requireModule("app/header.lua")
local settingsStore = requireModule("lib/settings_store.lua")
local settingsSave = requireModule("app/settings_save.lua")
local leaveConfirm = requireModule("app/leave_confirm.lua")

local PAGE_TITLE = "@i18n(app.modules.settings.name)@ / @i18n(app.modules.settings.txt_general)@"

-- Values are indexes into settingsStore.USER_LEVELS; app/pages/info.lua offers
-- the same list.
local USER_LEVEL_CHOICES = {
  {"@i18n(app.modules.settings.user_level_beginner)@", 1},
  {"@i18n(app.modules.settings.user_level_intermediate)@", 2},
  {"@i18n(app.modules.settings.user_level_advanced)@", 3},
}

local TXBATT_CHOICES = {
  {"@i18n(app.modules.settings.tx_battery_default)@", 0},
  {"@i18n(app.modules.settings.tx_battery_text)@", 1},
  {"@i18n(app.modules.settings.tx_battery_digital)@", 2},
}

local TEMPERATURE_UNIT_CHOICES = {
  {"Celsius", 0},
  {"Fahrenheit", 1},
}

local BTN_OK = "@i18n(app.btn_ok)@"
local BTN_CANCEL = "@i18n(app.btn_cancel)@"
local MSG_SAVE_TITLE = "@i18n(app.msg_save_settings)@"
local MSG_SAVE_BODY = "@i18n(app.msg_save_current_page)@"

local function open(opts)
  opts = opts or {}
  local disposed = false
  local headerHandle
  local settings = settingsStore.load()
  local original = settingsStore.clone(settings)

  local function isDirty()
    return not settingsStore.same(settings, original)
  end

  local function updateSaveEnabled()
    if headerHandle then headerHandle.setSaveEnabled(isDirty()) end
  end

  -- Settings saved but not yet published (see save()).
  local publishPending = false

  local function publishSaved()
    if not publishPending then return end
    publishPending = false
    if opts.setWakeupHandler then opts.setWakeupHandler(nil) end
    bus.publish("settings.update", settingsStore.clone(original))
  end

  local function leave()
    if disposed then return end
    publishSaved()
    disposed = true
    if opts.setWakeupHandler then opts.setWakeupHandler(nil) end
    if opts.setCleanupHandler then opts.setCleanupHandler(nil) end
    settings = nil
    original = nil
    if opts.onBack then opts.onBack() end
  end

  local function save(focusFn)
    if disposed then return end
    if not settingsStore.save(settings) then
      settingsSave.reportFailure(focusFn)
      return
    end
    original = settingsStore.clone(settings)
    -- The rest waits for the next wakeup: on a radio with no settings file yet,
    -- the first save, its clone and every settings.update subscriber in one
    -- button callback ran past Ethos's instruction limit in the simulator. A page
    -- just saved is not dirty, so Save goes dark without comparing again.
    publishPending = true
    if opts.setWakeupHandler then
      opts.setWakeupHandler(publishSaved)
    else
      publishSaved()
    end
    if headerHandle then headerHandle.setSaveEnabled(false) end
    if focusFn then focusFn() end
  end

  local function confirmSave(focusFn)
    if not isDirty() then
      if focusFn then focusFn() end
      return
    end
    form.openDialog({
      title = MSG_SAVE_TITLE,
      message = MSG_SAVE_BODY,
      buttons = {
        {label = BTN_OK, action = function() save(focusFn); return true end},
        {label = BTN_CANCEL, action = function() if focusFn then focusFn() end; return true end},
      },
      wakeup = function() end,
      paint = function() end,
      options = TEXT_LEFT,
    })
  end

  form.clear()
  -- Back with unsaved changes asks first (issue #2504): Save saves and keeps the page,
  -- Discard leaves it, Stay keeps it.
  local function goBack()
    if disposed then return end
    if isDirty() then
      form.openDialog(leaveConfirm.args({
        canSave = true,
        save = function() save(nil) end,
        discard = function() leave() end,
        focus = function()
          if headerHandle and headerHandle.focusSave then
            headerHandle.focusSave()
          end
        end,
      }))
      return
    end
    leave()
  end

  headerHandle = header.build(PAGE_TITLE, {
    onBack = goBack,
    onSave = function() confirmSave(headerHandle and headerHandle.focusSave) end,
  })

  settings.general = settings.general or {}

  -- How much of the menu shows (app/menu_data.lua's minLevel). Saved with the
  -- page, like every other field; the menu follows on settings.update.
  form.addChoiceField(form.addLine("@i18n(app.modules.settings.user_level)@"), nil, USER_LEVEL_CHOICES,
    function()
      return settingsStore.userLevelRank(settings)
    end,
    function(value)
      value = tonumber(value)
      local name = value and settingsStore.USER_LEVELS[value]
      if not settings or not name then return end
      settings.general = settings.general or {}
      settings.general.user_level = name
      updateSaveEnabled()
    end)

  local displayPanel = form.addExpansionPanel("@i18n(app.modules.settings.dashboard_display_panel)@")
  displayPanel:open(true)

  form.addChoiceField(displayPanel:addLine("@i18n(app.modules.settings.tx_battery_options)@"), nil, TXBATT_CHOICES,
    function()
      return settings and settings.general and settings.general.txbatt_type or 0
    end,
    function(value)
      if not settings then return end
      settings.general = settings.general or {}
      settings.general.txbatt_type = tonumber(value) or 0
      updateSaveEnabled()
    end)

  form.addChoiceField(displayPanel:addLine("@i18n(app.modules.settings.temperature_unit)@"), nil, TEMPERATURE_UNIT_CHOICES,
    function()
      return settings and settings.general and settings.general.temperature_unit or 0
    end,
    function(value)
      if not settings then return end
      settings.general = settings.general or {}
      settings.general.temperature_unit = tonumber(value) or 0
      updateSaveEnabled()
    end)

  -- Red "Armed" bar on the dashboard while armed (#2352). Default on.
  form.addBooleanField(displayPanel:addLine("@i18n(app.modules.settings.armed_warning)@"), nil,
    function()
      return settings and settings.general and settings.general.armed_warning ~= false
    end,
    function(value)
      if not settings then return end
      settings.general = settings.general or {}
      settings.general.armed_warning = value == true
      updateSaveEnabled()
    end)

  local developmentPanel = form.addExpansionPanel("@i18n(app.modules.settings.txt_developer)@")
  developmentPanel:open(false)

  settings.developer = settings.developer or {}

  form.addBooleanField(developmentPanel:addLine("@i18n(app.modules.settings.developer_mode)@"), nil,
    function()
      return settings and settings.developer and settings.developer.developer_mode == true
    end,
    function(value)
      if not settings then return end
      settings.developer = settings.developer or {}
      settings.developer.developer_mode = value == true
      updateSaveEnabled()
    end)

  local safetyPanel = form.addExpansionPanel("@i18n(app.modules.settings.panel_safety_prompts)@")
  safetyPanel:open(false)

  form.addBooleanField(safetyPanel:addLine("@i18n(app.modules.settings.txt_save_confirm)@"), nil,
    function()
      return settings and settings.general and settings.general.save_confirm ~= false
    end,
    function(value)
      if not settings then return end
      settings.general = settings.general or {}
      settings.general.save_confirm = value == true
      updateSaveEnabled()
    end)

  form.addBooleanField(safetyPanel:addLine("@i18n(app.modules.settings.txt_reload_confirm)@"), nil,
    function()
      return settings and settings.general and settings.general.reload_confirm ~= false
    end,
    function(value)
      if not settings then return end
      settings.general = settings.general or {}
      settings.general.reload_confirm = value == true
      updateSaveEnabled()
    end)

  local integrationPanel = form.addExpansionPanel("@i18n(app.modules.settings.panel_integration)@")
  integrationPanel:open(false)

  -- On by default: the telemetry log (CSV, LOGS:/wfsuite/telemetry) is written unless the pilot
  -- switches it off (#2976). Not Tools > Flight Log, which has its own switch.
  form.addBooleanField(integrationPanel:addLine("@i18n(app.modules.settings.txt_telemetry_logging)@"), nil,
    function()
      return settings and settings.general and settings.general.telemetry_logging ~= false
    end,
    function(value)
      if not settings then return end
      settings.general = settings.general or {}
      settings.general.telemetry_logging = value == true
      updateSaveEnabled()
    end)

  form.addBooleanField(integrationPanel:addLine("@i18n(app.modules.settings.txt_syncname)@"), nil,
    function()
      return settings and settings.general and settings.general.syncname == true
    end,
    function(value)
      if not settings then return end
      settings.general = settings.general or {}
      settings.general.syncname = value == true
      updateSaveEnabled()
    end)

  form.addBooleanField(integrationPanel:addLine("@i18n(app.modules.settings.txt_show_battery_profile_connect)@"), nil,
    function()
      return settings and settings.general and settings.general.battery_profile_startup ~= false
    end,
    function(value)
      if not settings then return end
      settings.general = settings.general or {}
      settings.general.battery_profile_startup = value == true
      updateSaveEnabled()
    end)

  updateSaveEnabled()

  if opts.setEventHandler then
    opts.setEventHandler(function(category, value)
      if closeKey.shouldHandleClose(category, value) then
        goBack()
        return true
      end
      return false
    end)
  end
  if opts.setWakeupHandler then opts.setWakeupHandler(nil) end
  if opts.setCleanupHandler then
    opts.setCleanupHandler(function()
      if not disposed then publishSaved() end
      disposed = true
      settings = nil
      original = nil
    end)
  end
end

return {open = open}
