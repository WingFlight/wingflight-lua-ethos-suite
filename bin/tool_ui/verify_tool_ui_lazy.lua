-- Behaviour check for the load timing of the tool's UI subtree.
-- Ported from rotorflight-lua-ethos-suite#2421.
--
-- Run it from anywhere:
--     lua5.4 bin/tool_ui/verify_tool_ui_lazy.lua
--
-- What it drives, and why:
--   * The real src/wfsuite/app/tool.lua under an Ethos stub environment. The
--     point is not to test the tool -- it is to establish WHICH modules appear
--     in package.loaded, and WHEN.
--   * Module paths resolve against src/wfsuite, because that is what the suite
--     itself does: on the radio the working directory is the script's own
--     folder, so tool.lua's loadfile("lib/require.lua") is relative to it.
--
-- Four cases, each against a false expectation:
--   1. After init() (create() has not run) NONE of the tool's UI subtree
--      modules are in package.loaded.
--   2. After create() they are ALL there.
--   3. close() loads nothing that was not there before, still logs
--      app.close (start)/(end), and releases the UI subtree again (app/tool.lua's
--      close unloads the modules the open session loaded).
--   4. A second create() loads each of them once again (and no more than once).
--
-- Plus one case the port adds: close() without any create() -- Ethos owns
-- that call, and it must not pull the deferred modules in on its own.
--
-- Against a tool.lua with the requireModule() calls back at module scope,
-- case 1 goes RED. Against the pre-unload close() case 3's released checks go
-- RED, and case 4's reload checks go RED.

local function scriptDir()
  local src = debug.getinfo(1, "S").source
  local path = src:sub(1, 1) == "@" and src:sub(2) or src
  return (path:match("^(.*)[/\\][^/\\]*$")) or "."
end

local SUITE = (scriptDir() .. "/../../src/wfsuite"):gsub("\\", "/")
local SUITE_PREFIX = SUITE .. "/"

local checks, failures = 0, 0

-- The real print, held in a local BEFORE _G.print is silenced below -- the
-- suite prints throughout, and a harness that calls the global print after
-- that silences itself as well.
local out = print

local function check(label, ok, detail)
  checks = checks + 1
  if ok then
    out(string.format("  ok    %s", label))
  else
    failures = failures + 1
    out(string.format("  FAIL  %s", label))
    if detail then out("        " .. tostring(detail)) end
  end
end

-- ── Ethos stubs ─────────────────────────────────────────────────────────────
-- Every relative .lua path is resolved against src/wfsuite and recorded, so
-- the checks can count loadfile() calls per module as well as package.loaded.
local loadOrder = {}
local realLoadfile = loadfile
_G.loadfile = function(path, ...)
  if type(path) == "string" and path:match("%.lua$") then
    local absolute = (path:sub(1, 1) == "/" or path:match("^%a:")) and path or (SUITE_PREFIX .. path)
    loadOrder[#loadOrder + 1] = absolute
    return realLoadfile(absolute, ...)
  end
  return realLoadfile(path, ...)
end

local registeredTool = nil
_G.system = {
  getVersion = function() return { simulation = false, radio = { name = "stub" } } end,
  registerSystemTool = function(tool) registeredTool = tool return tool end,
  getMemoryUsage = function() return {} end,
  formatBytes = function(n) return tostring(n) end,
}

-- loadMask is the expensive call on the radio (the bitmap arena). Here it
-- only counts, so no result hinges on it.
local maskCalls = 0
_G.lcd = {
  loadMask = function(p) maskCalls = maskCalls + 1; return { path = p } end,
  loadImage = function(p) return { path = p } end,
  getWindowSize = function() return 480, 320 end,
  getTextSize = function(t) return #tostring(t) * 7, 12 end,
  drawRectangle = function() end,
  drawText = function() end,
  drawBitmap = function() end,
  setColor = function() end,
  font = function() end,
  color = function() end,
  RGB = function() return 0 end,
}
_G.model = { get = function() return 0 end, name = function() return "stub" end }
_G.print = function() end

local function fieldStub(slot)
  return {
    slot = slot,
    focus = function() end,
    enable = function() end,
    value = function() end,
    setText = function() end,
    setEnabled = function() end,
    setValue = function() end,
    getValue = function() return nil end,
    show = function() end,
    hide = function() end,
    isShown = function() return true end,
    isEnabled = function() return true end,
  }
end

_G.form = {
  addButton = function(_, slot) return fieldStub(slot) end,
  addLine = function() return 1 end,
  addStaticText = function(_, rect) return fieldStub(rect) end,
  addTextButton = function(_, slot) return fieldStub(slot) end,
  clear = function() end,
  getFieldSlots = function(_, hints)
    local n = type(hints) == "table" and #hints or 6
    local w = 480 / math.max(n, 1)
    local slots = {}
    for i = 1, n do slots[i] = { x = (i - 1) * w, y = 0, w = w, h = 30 } end
    return slots
  end,
  height = function() return 320 end,
  openProgressDialog = function() return { close = function() end } end,
  openDialog = function() return { close = function() end } end,
}

-- Ethos platform constants, used as values (header.lua adds font and
-- alignment together, so they have to be numbers).
_G.TEXT_LEFT, _G.LEFT, _G.CENTERED, _G.RIGHT = 1, 2, 4, 8
_G.FONT_XS, _G.FONT_S, _G.FONT_STD, _G.FONT_L, _G.FONT_XL = 16, 32, 64, 128, 256
_G.EVT_CLOSE, _G.EVT_KEY = 0x01, 0x02
_G.KEY_RTN_BREAK, _G.KEY_EXIT_BREAK, _G.KEY_ENTER_LONG = 0x06, 0x07, 0x05

-- ── Under test ──────────────────────────────────────────────────────────────
local UNDER_TEST = {
  "app/menu_data.lua",
  "app/menu_container.lua",
  "app/navigation.lua",
  "app/header.lua",
  "app/tile_grid.lua",
  "app/close_key.lua",
  "app/esc_protocol_guard.lua",
  "lib/memstats.lua",
  "lib/msp_esc_sensor_config.lua",
}

local function countUnder(name)
  local target = SUITE_PREFIX .. name
  local n = 0
  for _, path in ipairs(loadOrder) do
    if path == target then n = n + 1 end
  end
  return n
end

-- lib/require.lua caches under "wfsuite." .. path without .lua
local function moduleLoaded(name)
  local key = "wfsuite." .. name:gsub("%.lua$", ""):gsub("/", ".")
  return package.loaded[key] ~= nil
end

local function snapshot()
  local counts = {}
  for _, name in ipairs(UNDER_TEST) do counts[name] = countUnder(name) end
  return counts
end

out("loading app/tool.lua ...")
local tool = dofile(SUITE_PREFIX .. "app/tool.lua")
local handle = tool.init()
check("init() returns a handle", handle ~= nil)

out("")
out("case 1: after init(), before create() -- nothing may be loaded")
for _, name in ipairs(UNDER_TEST) do
  check(string.format("%-34s not loaded", name),
    not moduleLoaded(name) and countUnder(name) == 0,
    string.format("loaded=%s, loadfile calls=%d",
      tostring(moduleLoaded(name)), countUnder(name)))
end

out("")
out("case 1b: close() before any create() loads nothing")
registeredTool.close()
for _, name in ipairs(UNDER_TEST) do
  check(string.format("%-34s still not loaded", name),
    not moduleLoaded(name) and countUnder(name) == 0,
    string.format("loaded=%s, loadfile calls=%d",
      tostring(moduleLoaded(name)), countUnder(name)))
end

out("")
out("case 2: after create() -- the tool's UI subtree must be complete")
-- Wingflight's tool.lua loads the settings store lazily (ensureSettingsStore),
-- so load it here, through the same cache, to count its reads.
local settingsStore = package.loaded["wfsuite.lib.settings_store"]
  or package.loaded["wfsuite.lib.require"]("lib/settings_store.lua")
local originalLoad, settingsLoads = settingsStore.load, 0
settingsStore.load = function()
  settingsLoads = settingsLoads + 1
  return originalLoad()
end
registeredTool.create()
check("first open loads settings only once", settingsLoads == 1)
local requireModule = package.loaded["wfsuite.lib.require"]
local escLimitKey = "wfsuite.lib.esc_current_limit"
local escLimit = requireModule("lib/esc_current_limit.lua")
for _, name in ipairs(UNDER_TEST) do
  check(string.format("%-34s loaded", name), moduleLoaded(name),
    "still not loaded after create()")
end

out("")
out("case 3: close() loads nothing further, releases the UI subtree and logs memstats")
local before = snapshot()

local memstatsPrints = {}
local memstatsMod = package.loaded["wfsuite.lib.memstats"]
local origMemstatsPrint = memstatsMod and memstatsMod.print
if memstatsMod then
  memstatsMod.print = function(tag)
    memstatsPrints[#memstatsPrints + 1] = tag
    return origMemstatsPrint(tag)
  end
end

registeredTool.close()
check("close diagnostics do not reload settings", settingsLoads == 1)

if memstatsMod then memstatsMod.print = origMemstatsPrint end

for _, name in ipairs(UNDER_TEST) do
  check(string.format("%-34s unchanged", name), countUnder(name) == before[name],
    string.format("newly loaded: %d", countUnder(name) - before[name]))
  check(string.format("%-34s released", name), not moduleLoaded(name))
end
check("close() released menu_data", not moduleLoaded("app/menu_data.lua"))
check("close() keeps lib/esc_current_limit.lua loaded", package.loaded[escLimitKey] == escLimit)
check("close() logged app.close (start)", memstatsPrints[1] == "app.close (start)",
  string.format("got %s", tostring(memstatsPrints[1])))
check("close() logged app.close (end)", memstatsPrints[2] == "app.close (end)",
  string.format("got %s", tostring(memstatsPrints[2])))

out("")
out("case 3b: the kept esc_current_limit still receives session updates")
do
  local sharedBus = package.loaded["wfsuite.lib.bus"]
  local delivered = 0
  local limitHandler = function(payload)
    if type(payload) == "table" and payload.mcuId == "ESC1" and payload.amps == 42 then
      delivered = delivered + 1
    end
  end
  sharedBus.subscribe("model.esc_current_limit.update", limitHandler)
  sharedBus.publish("session.update", {connected = true})
  local remembered = escLimit.remember(42)
  sharedBus.publish("session.update", {connected = true, mcuId = "ESC1"})
  sharedBus.unsubscribe("model.esc_current_limit.update", limitHandler)
  check("the pending limit is still handed over after close", remembered == true and delivered == 1,
    string.format("remembered=%s delivered=%d", tostring(remembered), delivered))
end

out("")
out("case 4: a second create() loads the released UI modules once again")
before = snapshot()
registeredTool.create()
check("second open refreshes settings exactly once", settingsLoads == 2)
for _, name in ipairs(UNDER_TEST) do
  check(string.format("%-34s reloaded once", name), countUnder(name) == before[name] + 1,
    string.format("loaded %d times", countUnder(name) - before[name]))
  check(string.format("%-34s loaded", name), moduleLoaded(name))
end

local diagnosticLines = 0
_G.print = function() diagnosticLines = diagnosticLines + 1 end
local bus = package.loaded["wfsuite.lib.bus"]
local memstatsMod2 = package.loaded["wfsuite.lib.memstats"]
bus.publish("settings.update", {developer = {memory_logs = true}})
memstatsMod2.print("enabled")
check("saved memory logging enable takes effect", diagnosticLines == 1)
bus.publish("settings.update", {developer = {memory_logs = false}})
memstatsMod2.print("disabled")
check("saved memory logging disable takes effect", diagnosticLines == 1)
check("diagnostic updates need no file read", settingsLoads == 2)
settingsStore.load = originalLoad
registeredTool.close()

out("")
out("case 5: a failed create() turns the session capture off again")
local savedLoadfile = _G.loadfile
_G.loadfile = function(path, ...)
  if type(path) == "string" and path:match("app/menu_data%.lua$") then
    error("forced create failure", 0)
  end
  return savedLoadfile(path, ...)
end
local createOk = pcall(registeredTool.create)
_G.loadfile = savedLoadfile
check("create() reports the failure", not createOk)
local strayKey = "wfsuite.lib.table_clone"
package.loaded[strayKey] = nil
local stray = requireModule("lib/table_clone.lua")
registeredTool.create()
registeredTool.close()
check("a failed create() leaves no session capture behind", package.loaded[strayKey] == stray)

out("")
out("case 6: a failed running-state publish cleans up create()")
do
  local bus = package.loaded["wfsuite.lib.bus"]
  local realPublish = bus.publish
  bus.publish = function(topic, payload)
    if topic == "app.state" and type(payload) == "table" and payload.running == true then
      error("forced app.state publish failure", 0)
    end
    return realPublish(topic, payload)
  end
  local createOk = pcall(registeredTool.create)
  bus.publish = realPublish
  check("create() reports the running-state publish failure", not createOk)
  local replayRunning = nil
  local function replay(state) replayRunning = state and state.running end
  bus.subscribe("app.state", replay, true)
  bus.unsubscribe("app.state", replay)
  check("a failed running-state publish leaves app.state not running", replayRunning ~= true,
    string.format("replay running=%s", tostring(replayRunning)))
  local strayKey = "wfsuite.lib.table_clone"
  package.loaded[strayKey] = nil
  local stray = requireModule("lib/table_clone.lua")
  registeredTool.create()
  registeredTool.close()
  check("a failed running-state publish leaves no session capture behind",
    package.loaded[strayKey] == stray)

  -- Late failure: realPublish stores running=true before the raise, so the
  -- failure path itself must clear it and run close cleanup.
  bus.publish = function(topic, payload)
    local result = realPublish(topic, payload)
    if topic == "app.state" and type(payload) == "table" and payload.running == true then
      error("forced late app.state publish failure", 0)
    end
    return result
  end
  local lateOk = pcall(registeredTool.create)
  bus.publish = realPublish
  check("create() reports a late running-state publish failure", not lateOk)
  replayRunning = nil
  bus.subscribe("app.state", replay, true)
  bus.unsubscribe("app.state", replay)
  check("a late running-state publish failure leaves app.state not running",
    replayRunning == false, string.format("replay running=%s", tostring(replayRunning)))
  check("a late running-state publish failure runs close cleanup",
    not moduleLoaded("app/menu_container.lua"))
  local lateStrayKey = "wfsuite.lib.table_clone"
  package.loaded[lateStrayKey] = nil
  local lateStray = requireModule("lib/table_clone.lua")
  registeredTool.create()
  registeredTool.close()
  check("a late running-state publish failure leaves no session capture behind",
    package.loaded[lateStrayKey] == lateStray)
end

out("")
out("case 7: a page cleanup error does not skip close() teardown")
do
  local menuContainer = assert(package.loaded["wfsuite.app.menu_container"]
    or requireModule("app/menu_container.lua"), "menu_container missing")
  local realOpenRoot = menuContainer.openRoot
  menuContainer.openRoot = function(nav, rootEntries, setEvent, setWakeup, setPaint, setCleanup, ...)
    return realOpenRoot(nav, rootEntries, setEvent, setWakeup, setPaint, function()
      setCleanup(function() error("forced cleanup failure", 0) end)
    end, ...)
  end
  registeredTool.create()
  local closeOk = pcall(registeredTool.close)
  menuContainer.openRoot = realOpenRoot
  check("close() reports the cleanup failure", not closeOk)
  local strayKey = "wfsuite.lib.table_clone"
  package.loaded[strayKey] = nil
  local stray = requireModule("lib/table_clone.lua")
  registeredTool.create()
  registeredTool.close()
  check("a failed page cleanup leaves no session capture behind",
    package.loaded[strayKey] == stray)
end

out("")
out("case 8: a failed stopped-state publish does not skip close() teardown")
do
  local bus = package.loaded["wfsuite.lib.bus"]
  local realPublish = bus.publish
  registeredTool.create()
  bus.publish = function(topic, payload)
    if topic == "app.state" and type(payload) == "table" and payload.running == false then
      error("forced stopped-state publish failure", 0)
    end
    return realPublish(topic, payload)
  end
  local closeOk = pcall(registeredTool.close)
  bus.publish = realPublish
  check("close() reports the stopped-state publish failure", not closeOk)
  check("a failed stopped-state publish still releases the session",
    not moduleLoaded("app/menu_container.lua"))
  local strayKey = "wfsuite.lib.table_clone"
  package.loaded[strayKey] = nil
  local stray = requireModule("lib/table_clone.lua")
  registeredTool.create()
  registeredTool.close()
  check("a failed stopped-state publish leaves no session capture behind",
    package.loaded[strayKey] == stray)

  -- A stopped-state publish that fails once is retried after teardown, and
  -- close() succeeds once the retry delivers running=false.
  registeredTool.create()
  local attempts = 0
  bus.publish = function(topic, payload)
    if topic == "app.state" and type(payload) == "table" and payload.running == false then
      attempts = attempts + 1
      if attempts == 1 then error("forced first stopped-state publish failure", 0) end
    end
    return realPublish(topic, payload)
  end
  local retryCloseOk = pcall(registeredTool.close)
  bus.publish = realPublish
  local replayRunning = nil
  local function replay(state) replayRunning = state and state.running end
  bus.subscribe("app.state", replay, true)
  bus.unsubscribe("app.state", replay)
  check("a stopped-state publish failure is retried once after teardown",
    retryCloseOk and attempts == 2 and replayRunning == false
      and not moduleLoaded("app/menu_container.lua"),
    string.format("ok=%s attempts=%d running=%s",
      tostring(retryCloseOk), attempts, tostring(replayRunning)))
end

out("")
out("case 9: a shared module keeps its bookkeeping after close()")
do
  local requireCapture = assert(package.loaded["wfsuite.lib.require_capture"], "require capture missing")
  registeredTool.create()
  local key = "wfsuite.lib.memstats"
  local shared = assert(package.loaded[key], "memstats not loaded by create()")
  local otherKeys = {}
  requireCapture.set(otherKeys)
  requireModule("lib/memstats.lua")
  requireCapture.set(nil)
  check("the probe marked the module shared", requireCapture.isShared(key))
  registeredTool.close()
  check("a shared module survives close()", package.loaded[key] == shared)
  check("a shared module keeps its shared bookkeeping after close()", requireCapture.isShared(key))
end

out("")
out(string.rep("-", 60))
out(string.format("checks: %d   failures: %d", checks, failures))
out("lcd.loadMask calls: " .. maskCalls)
if failures > 0 then
  out("")
  out("FAILED")
  os.exit(1)
end
out("ALL CHECKS PASSED")
