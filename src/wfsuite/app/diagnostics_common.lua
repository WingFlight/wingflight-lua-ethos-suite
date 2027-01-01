-- Small helpers for read-only Diagnostics pages.

if package.loaded["wfsuite.app.diagnostics_common"] then
  return package.loaded["wfsuite.app.diagnostics_common"]
end

local requireModule = package.loaded["wfsuite.lib.require"] or assert(loadfile("lib/require.lua"))()
local pageModules = requireModule("app/page_modules.lua")
local bus = requireModule("lib/bus.lua")
local closeKey = requireModule("app/close_key.lua")
local header = requireModule("app/header.lua")

local diagnostics_common = {}

function diagnostics_common.text(value)
  if value == nil or value == "" then return "-" end
  return tostring(value)
end

function diagnostics_common.yesNo(value)
  if value == nil then return "-" end
  return value and "@i18n(app.modules.rfstatus.ok)@" or "@i18n(app.modules.rfstatus.error)@"
end

function diagnostics_common.formatBytes(bytes)
  bytes = tonumber(bytes or 0) or 0
  if bytes <= 0 then return "0 B" end
  if bytes < 1024 then return string.format("%d B", bytes) end
  local kb = bytes / 1024
  if kb < 1024 then return string.format("%.1f kB", kb) end
  local mb = kb / 1024
  if mb < 1024 then return string.format("%.1f MB", mb) end
  return string.format("%.2f GB", mb / 1024)
end

function diagnostics_common.addValueLine(label, initial)
  local line = form.addLine(label)
  return form.addStaticText(line, nil, diagnostics_common.text(initial))
end

function diagnostics_common.updateField(field, value)
  if field and field.value then
    field:value(diagnostics_common.text(value))
  end
end

function diagnostics_common.updateStatus(field, value)
  if not field then return end
  diagnostics_common.updateField(field, diagnostics_common.yesNo(value))
  diagnostics_common.setOkColor(field, value)
end

-- GREEN for ok, RED for not; nil leaves the colour alone.
function diagnostics_common.setOkColor(field, ok)
  if field and field.color and ok ~= nil then
    field:color(ok and GREEN or RED)
  end
end

-- Only GREEN and RED are used as colour globals anywhere in the suite, both
-- here; anything else would be a guess about the Ethos API.
function diagnostics_common.setFieldColor(field, color)
  if field and field.color then
    field:color(color)
  end
end

-- A line whose text spans the whole window rather than the narrow right-hand
-- value column addValueLine() writes into -- the construction
-- app/esc_error.lua uses for its reason lines. Returns the static text so the
-- caller can re-text it in place: this form API can't remove a line, and
-- rebuilding the page on every poll would flicker.
function diagnostics_common.addTextLine(text, indent)
  indent = indent or 0
  local line = form.addLine("")
  local slots = form.getFieldSlots(line, {0})
  local slot = (slots and slots[1]) or {}
  local width = nil
  if lcd and lcd.getWindowSize then
    width = lcd.getWindowSize()
  end
  width = width or slot.w or 0
  return form.addStaticText(line, {
    x = indent,
    y = slot.y or 0,
    w = math.max(width - indent, 0),
    h = slot.h or 0,
  }, text, LEFT)
end

-- releaseKeys (optional): package.loaded keys of the modules the page file loaded
-- for itself. They are released on Back and in the cleanup handler alike.
function diagnostics_common.openReadOnlyPage(opts, pageTitle, build, releaseKeys)
  opts = opts or {}
  local disposed = false
  local session = {}
  local sessionHandler = nil
  local topicHandlers = {}
  local headerHandle = nil
  local page = nil

  -- The page's own extra topics (page.topics), removed together with the
  -- session handler on every way out of the page.
  local function unsubscribeTopics()
    for i = 1, #topicHandlers do
      bus.unsubscribe(topicHandlers[i].topic, topicHandlers[i].handler)
    end
    topicHandlers = {}
  end

  local function goBack()
    disposed = true
    if sessionHandler then
      bus.unsubscribe("session.update", sessionHandler)
      sessionHandler = nil
    end
    unsubscribeTopics()
    if opts.setWakeupHandler then opts.setWakeupHandler(nil) end
    if opts.setCleanupHandler then opts.setCleanupHandler(nil) end
    pageModules.release(releaseKeys)
    if opts.onBack then opts.onBack() end
  end

  form.clear()
  headerHandle = header.build(pageTitle, {
    onBack = goBack,
    onReload = function()
      if page and page.onReload then
        page.onReload()
      elseif page and page.wakeup then
        page.wakeup()
      end
      if headerHandle then headerHandle.focusReload() end
    end,
  })

  if opts.setEventHandler then
    opts.setEventHandler(function(category, value)
      if closeKey.shouldHandleClose(category, value) then
        goBack()
        return true
      end
      return false
    end)
  end

  if opts.setCleanupHandler then
    opts.setCleanupHandler(function()
      disposed = true
      if sessionHandler then
        bus.unsubscribe("session.update", sessionHandler)
        sessionHandler = nil
      end
      unsubscribeTopics()
      pageModules.release(releaseKeys)
    end)
  end

  page = build({
    session = session,
    header = headerHandle,
    isDisposed = function() return disposed end,
  }) or {}

  -- A retained topic (task.status, for one) replays its last value right here,
  -- so the page's fields must already exist; build() has returned by now.
  for topic, handler in pairs(page.topics or {}) do
    local wrapped = function(payload)
      if disposed then return end
      handler(payload)
    end
    bus.subscribe(topic, wrapped)
    topicHandlers[#topicHandlers + 1] = {topic = topic, handler = wrapped}
  end

  sessionHandler = bus.subscribe("session.update", function(snapshot)
    if disposed then return end
    for k in pairs(session) do session[k] = nil end
    for k, v in pairs(snapshot or {}) do session[k] = v end
    if page.onSession then page.onSession(session) end
  end)

  if opts.setWakeupHandler and page.wakeup then
    opts.setWakeupHandler(function()
      if disposed then return end
      page.wakeup()
    end)
  end
end

package.loaded["wfsuite.app.diagnostics_common"] = diagnostics_common
return diagnostics_common
