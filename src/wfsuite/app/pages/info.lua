-- The Info page (ported from rotorflight-lua-ethos-suite#2898), opened by the
-- header's info button on every screen.
--
-- Two things on one page. The user level decides how much of the menu shows
-- (app/menu_data.lua's minLevel). Below it, the flight-controller link as the
-- session holds it, which is what the connection dialog showed before: the link
-- state, how far the handshake has got, the craft name, the firmware and the API
-- version. Latency and drop rates are not kept by the session, so they are not
-- shown.
--
-- The level is a setting like any other: it is saved with the page's Save (the
-- same wiring as Settings > General), and Back with an unsaved level asks first.
-- The save publishes settings.update, which app/tool.lua hands to
-- app/menu_container.lua; every menu screen is built anew when it opens, so the
-- screen Back returns to shows the saved level.

local requireModule = package.loaded["wfsuite.lib.require"] or assert(loadfile("lib/require.lua"))()
local bus = requireModule("lib/bus.lua")
local closeKey = requireModule("app/close_key.lua")
local header = requireModule("app/header.lua")
local settingsStore = requireModule("lib/settings_store.lua")
local settingsSave = requireModule("app/settings_save.lua")
local leaveConfirm = requireModule("app/leave_confirm.lua")

local PAGE_TITLE = "@i18n(app.modules.info.name)@"
local LINK_UP = "@i18n(app.connection_link_up)@"
local LINK_DOWN = "@i18n(app.connection_link_down)@"
local HANDSHAKE_FMT = "@i18n(app.connection_handshake_fmt)@"
local BTN_OK = "@i18n(app.btn_ok)@"
local BTN_CANCEL = "@i18n(app.btn_cancel)@"
local MSG_SAVE_TITLE = "@i18n(app.msg_save_settings)@"
local MSG_SAVE_BODY = "@i18n(app.msg_save_current_page)@"

-- Values are indexes into settingsStore.USER_LEVELS; Settings > General offers
-- the same list.
local LEVEL_CHOICES = {
  {"@i18n(app.modules.settings.user_level_beginner)@", 1},
  {"@i18n(app.modules.settings.user_level_intermediate)@", 2},
  {"@i18n(app.modules.settings.user_level_advanced)@", 3},
}

-- The handshake's steps, as the session records them (tasks/session.lua copyHandshake).
local HANDSHAKE_STEPS = {
  "apiVersion", "fcVariant", "mcuId", "craftName", "clockSynced",
  "batteryConfig", "smartfuelConfig", "rxMap",
}

local info = {}

-- How many of the handshake's steps the link has completed, and how many there are.
function info.handshakeProgress(session)
  local handshake = session and session.handshake
  local done = 0
  if type(handshake) == "table" then
    for _, step in ipairs(HANDSHAKE_STEPS) do
      if handshake[step] == true then done = done + 1 end
    end
  end
  return done, #HANDSHAKE_STEPS
end

local function text(value)
  if value == nil or value == "" then return "-" end
  return tostring(value)
end

local function apiVersionString(session)
  if session.apiVersion then return tostring(session.apiVersion) end
  if session.apiVersionMajor and session.apiVersionMinor then
    return string.format("%s.%s", session.apiVersionMajor, session.apiVersionMinor)
  end
  return nil
end

function info.open(opts)
  opts = opts or {}
  local disposed = false
  local headerHandle
  local sessionHandler = nil
  local settings = settingsStore.load()
  local original = settingsStore.clone(settings)

  local function isDirty()
    return not settingsStore.same(settings, original)
  end

  local function updateSaveEnabled()
    if headerHandle then headerHandle.setSaveEnabled(isDirty()) end
  end

  -- A saved level not yet published (see save()).
  local publishPending = false

  local function publishSaved()
    if not publishPending then return end
    publishPending = false
    if opts.setWakeupHandler then opts.setWakeupHandler(nil) end
    bus.publish("settings.update", settingsStore.clone(original))
  end

  -- Runs once on every way out of the page.
  local function dispose()
    if disposed then return false end
    publishSaved()
    disposed = true
    if sessionHandler then
      bus.unsubscribe("session.update", sessionHandler)
      sessionHandler = nil
    end
    settings = nil
    original = nil
    return true
  end

  local function leave()
    if not dispose() then return end
    if opts.setWakeupHandler then opts.setWakeupHandler(nil) end
    if opts.setCleanupHandler then opts.setCleanupHandler(nil) end
    if opts.onBack then opts.onBack() end
  end

  local function save(focusFn)
    if disposed then return end
    if not settingsStore.save(settings) then
      settingsSave.reportFailure(focusFn)
      return
    end
    original = settingsStore.clone(settings)
    -- The rest waits for the next wakeup. On a radio with no settings file yet --
    -- every radio updated to the user levels -- the first save, its clone and
    -- every settings.update subscriber in one button callback ran past Ethos's
    -- instruction limit in the simulator. A page just saved is not dirty, so
    -- Save goes dark without comparing the two copies again.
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

  -- Back with an unsaved level asks first: Save saves and keeps the page,
  -- Discard leaves it, Stay keeps it.
  local function goBack()
    if disposed then return end
    if isDirty() then
      form.openDialog(leaveConfirm.args({
        canSave = true,
        save = function() save(nil) end,
        discard = function() leave() end,
        focus = function()
          if headerHandle and headerHandle.focusSave then headerHandle.focusSave() end
        end,
      }))
      return
    end
    leave()
  end

  form.clear()
  headerHandle = header.build(PAGE_TITLE, {
    onBack = goBack,
    onSave = function() confirmSave(headerHandle and headerHandle.focusSave) end,
    -- This page is what the info button opens; pressed here, it would only
    -- close the page and open it again.
    info = false,
  })

  form.addChoiceField(form.addLine("@i18n(app.modules.settings.user_level)@"), nil, LEVEL_CHOICES,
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

  form.addLine("@i18n(app.connection_title)@")
  local function valueLine(label, initial)
    return form.addStaticText(form.addLine(label), nil, text(initial))
  end
  local fields = {
    link = valueLine("@i18n(app.connection_link)@", LINK_DOWN),
    handshake = valueLine("@i18n(app.connection_handshake)@", nil),
    craft = valueLine("@i18n(app.modules.diagnostics.craft_name)@", nil),
    firmware = valueLine("@i18n(app.connection_firmware)@", nil),
    api = valueLine("@i18n(app.modules.info.msp_version)@", nil),
  }

  -- The session is published again and again; a field is written only when
  -- what it shows has changed, and a text is formatted only then.
  local shown = {}
  local function write(key, value)
    local field = fields[key]
    if field and field.value then field:value(text(value)) end
  end
  local function show(key, value)
    if shown[key] == value then return end
    shown[key] = value
    write(key, value)
  end

  local lastDone = nil
  local lastApi, lastMajor, lastMinor = nil, nil, nil
  local apiShown = false

  local function update(session)
    if disposed then return end
    session = session or {}
    show("link", session.connected == true and LINK_UP or LINK_DOWN)
    local done, total = info.handshakeProgress(session)
    if done ~= lastDone then
      lastDone = done
      write("handshake", string.format(HANDSHAKE_FMT, done, total))
    end
    show("craft", session.craftName)
    show("firmware", session.rfVersion or session.fcVersion)
    if not apiShown or session.apiVersion ~= lastApi or session.apiVersionMajor ~= lastMajor
        or session.apiVersionMinor ~= lastMinor then
      apiShown = true
      lastApi, lastMajor, lastMinor = session.apiVersion, session.apiVersionMajor, session.apiVersionMinor
      write("api", apiVersionString(session))
    end
  end

  update(nil)
  -- session.update is retained: subscribing replays the latest session at once.
  sessionHandler = update
  bus.subscribe("session.update", sessionHandler)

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
    opts.setCleanupHandler(function() dispose() end)
  end
end

return info
