-- Behaviour check: an error in the page after the flight controller has acknowledged the EEPROM
-- write is not reported as a failed save, and an answered dialog is let go of.
--
-- Run it (from the repository root):
--     lua5.4 bin/save_acked_error/verify_save_acked_error.lua
--     lua5.4 bin/save_acked_error/verify_save_acked_error.lua --self-test
--
-- It drives the real src/wfsuite/app/page_runtime.lua under stubs. The bus acknowledges or refuses
-- each message the save publishes and, as tasks/msp/queue.lua does, reports an error raised in the
-- reply callback to the message's errorHandler as "callback_error".
--
-- --self-test puts the old reply callback back and requires check 1 to go red.

local function scriptDir()
  local src = debug.getinfo(1, "S").source
  local path = src:sub(1, 1) == "@" and src:sub(2) or src
  return (path:match("^(.*)[/\\][^/\\]*$")) or "."
end
local ROOT = scriptDir() .. "/../.."
local SUITE = (ROOT .. "/src/wfsuite"):gsub("\\", "/")

local SELF_TEST = false
for _, a in ipairs(arg or {}) do if a == "--self-test" then SELF_TEST = true end end

local failures, checks = 0, 0
local function check(label, ok, detail)
  checks = checks + 1
  if not ok then
    failures = failures + 1
    print("FAIL  " .. label .. (detail and ("  -- " .. detail) or ""))
  end
end


_G.model = { get = function() return 0 end, name = function() return "stub" end }
_G.system = { getVersion = function() return { simulation = false, radio = { name = "stub" } } end }
_G.radio = { getActiveProfileId = function() return 1 end, getProfileId = function() return 1 end }

local function widgetStub()
  return { focus = function() end, enable = function() end, value = function() end,
    setValue = function() end, setText = function() end, getValue = function() return 0 end,
    show = function() end, hide = function() end }
end
local dialogs = {}
_G.form = {
  addButton = widgetStub, addTextButton = widgetStub, addStaticText = widgetStub,
  addLine = function() return 1 end, clear = function() end, height = function() return 320 end,
  getFieldSlots = function(_, hints)
    local n = type(hints) == "table" and #hints or 6
    local slots = {}
    for i = 1, n do slots[i] = { x = (i - 1) * 80, y = 0, w = 80, h = 30 } end
    return slots
  end,
  openDialog = function(args) dialogs[#dialogs + 1] = args; return { close = function() end } end,
  openProgressDialog = function() return { close = function() end, value = function() end } end,
}
_G.TIME_LEFT, _G.TEXT_LEFT, _G.LEFT, _G.CENTERED, _G.RIGHT, _G.TOP_LEFT = 1, 2, 3, 4, 5, 6
_G.FONT_XS, _G.FONT_S, _G.FONT_M, _G.FONT_L, _G.FONT_XL = 10, 20, 30, 40, 50
_G.EVT_CLOSE, _G.EVT_KEY, _G.EVT_EXIT_BREAK, _G.EVT_KEY_DOWN_BREAK = 1, 2, 3, 4
_G.KEY_ENTER_LONG, _G.KEY_RTN_BREAK, _G.KEY_EXIT_BREAK, _G.KEY_ENTER_BREAK = 5, 6, 7, 8

-- The bus: each message is acknowledged or refused according to the scenario.
local scenario = {}
local published = {}
package.loaded["wfsuite.lib.bus"] = {
  subscribe = function() end, unsubscribe = function() end,
  publish = function(topic, msg)
    if topic ~= "msp.request" or type(msg) ~= "table" then return end
    published[#published + 1] = msg.kind
    if msg.kind == "source" then
      if scenario.refuseKey == msg.key then msg.onError("refused") else msg.onWritten() end
    elseif msg.kind == "eeprom" then
      if scenario.beforeEepromReply then scenario.beforeEepromReply() end
      if scenario.eepromRefused then
        msg.onError("refused")
      else
        -- As tasks/msp/queue.lua _deliver(): an error in the callback is reported to onError.
        local ok = pcall(msg.onWritten)
        if not ok then msg.onError("callback_error") end
      end
    elseif msg.kind == "reboot" then
      msg.onWritten()
    end
  end,
}
package.loaded["wfsuite.lib.memstats"] = { print = function() end }
package.loaded["wfsuite.lib.debug_log"] = {
  print = function() end, format = function() end, msp = function() end,
  enabled = function() return false end, mspEnabled = function() return false end,
}
package.loaded["wfsuite.lib.settings_store"] = {
  saveConfirmEnabled = function() return false end, reloadConfirmEnabled = function() return false end,
  load = function() return {} end, save = function() end, DEFAULTS = {},
}
package.loaded["wfsuite.lib.msp_eeprom"] = {
  buildWriteMessage = function(onWritten, onError) return {kind = "eeprom", onWritten = onWritten, onError = onError} end,
}
package.loaded["wfsuite.lib.msp_reboot"] = {
  buildWriteMessage = function(onWritten, onError) return {kind = "reboot", onWritten = onWritten, onError = onError} end,
}
package.loaded["wfsuite.app.header"] = {
  build = function()
    return { setTitle = function() end, setSaveEnabled = function() end, setReloadEnabled = function() end,
      setToolEnabled = function() end, focusMenu = function() end, focusSave = function() end,
      focusReload = function() end, focusTool = function() end }
  end,
}

-- The runtime loads its helpers by suite-relative paths (lib/require.lua, ...): resolve them here.
local realLoadfile = loadfile
loadfile = function(path, ...)
  if type(path) == "string" and (path:match("^lib/") or path:match("^app/")) then
    path = SUITE .. "/" .. path
  end
  return realLoadfile(path, ...)
end

local PageRuntime = dofile(SUITE .. "/app/page_runtime.lua")

-- A source for the page: `written` says whether its codec builds a write.
local function sourceFor(key, written)
  return {
    key = key,
    mspModule = written and {
      buildReadMessage = function() return {} end,
      buildWriteMessage = function(_, onWritten, onError)
        return {kind = "source", key = key, onWritten = onWritten, onError = onError}
      end,
    } or {
      buildReadMessage = function() return {} end,
    },
  }
end

-- A fresh runtime with the given sources (in order).
local function newRuntime(sources)
  local wakeup
  local opts = {
    setEventHandler = function() end,
    setWakeupHandler = function(fn) wakeup = fn end,
    setPaintHandler = function() end,
    setCleanupHandler = function() end,
    onBack = function() end,
  }
  local rt = PageRuntime.new({
    pageTitle = "Harness", logTag = "harness", profileField = "none",
    mspModule = {buildReadMessage = function() return {} end},
    sources = sources,
    opts = opts,
  })
  rt:buildChrome()    -- registers the wakeup handler the runtime drives the dialogs from
  rt.busy = false     -- buildChrome() starts a load; the save starts from a loaded, idle page
  rt.dirty = true     -- a save needs unsaved changes (canSave)
  rt.loaded = true
  rt.data = {mixer = {value = 1}, yaw = {value = 2}}
  return rt, function() return wakeup end
end

local function lastDialog()
  return dialogs[#dialogs]
end

-- Runs one save and lets the wakeup open the dialog.
local function saveAndShow(sources)
  dialogs = {}
  published = {}
  local rt, getWakeup = newRuntime(sources)
  rt:performSave(function() end)
  -- The save's own dialog closes through a queued UI action, so a few wakeups run the rest.
  local wake = getWakeup()
  for _ = 1, 5 do
    if wake then wake() end
  end
  return rt, lastDialog()
end

local src = assert(io.open(SUITE .. "/app/page_runtime.lua", "rb")):read("a")
src = src:gsub("\r\n", "\n")

if SELF_TEST then
  -- The page's own work back inside the reply callback, its error taken for a refused write.
  local mutated, n = src:gsub("        stored = true\n        onAllWritten%(%)\n", "        commitSave()\n")
  if n ~= 1 then
    print("FAIL  self-test: the reply callback was not found once; update this harness")
    os.exit(1)
  end
  package.loaded["wfsuite.app.page_runtime"] = nil
  PageRuntime = assert(load(mutated, "@page_runtime.lua", "t"))()
end

-- 1. The FC acknowledged the EEPROM write, and the page's own work after it raised (out of memory,
-- the instruction limit): the values are stored, so no "Save failed", and the page is usable again.
scenario = {}
dialogs, published = {}, {}
local rt1, getWakeup1 = newRuntime({sourceFor("mixer", true)})
rt1.onSaved = function() error("not enough memory") end
rt1:performSave(function() end)
for _ = 1, 5 do getWakeup1()() end
check("1a. an error after the acknowledged EEPROM write shows no failure", lastDialog() == nil,
  "message=" .. tostring(lastDialog() and lastDialog().message))
check("1b. ... and the page is not left busy", rt1.busy == false and rt1.activeDialog == nil)

-- 2. An answered dialog is let go of, so saves on a page that stays open do not add up.
local rt2 = newRuntime({sourceFor("mixer", true)})
local ran = 0
for _ = 1, 3 do
  local args = {buttons = {{label = "OK", action = function() ran = ran + 1; return true end}}}
  rt2:openMessageDialog(args)
  args.buttons[1].action()
  args.buttons[1].action()
end
check("2a. each answered dialog ran its action once", ran == 3, "ran=" .. ran)
check("2b. ... and none is kept", #rt2.messageDialogs == 0, "kept=" .. #rt2.messageDialogs)

-- 3. A refused EEPROM write is still a failure, and a good save still ends the save.
scenario = {eepromRefused = true}
local _, d3 = saveAndShow({sourceFor("mixer", true)})
check("3a. a refused EEPROM write still opens the failure dialog", d3 ~= nil)
scenario = {}
local rt3, d3b = saveAndShow({sourceFor("mixer", true)})
check("3b. a good save opens no dialog and leaves the page clean and idle",
  d3b == nil and rt3.dirty == false and rt3.busy == false and rt3.activeDialog == nil)

-- 4. A page closed while the EEPROM write was on its way still owes the restart.
scenario = {}
dialogs, published = {}, {}
local rt4 = newRuntime({sourceFor("mixer", true)})
rt4.rebootAfterSave = true
scenario.beforeEepromReply = function() rt4.disposed = true end
rt4:performSave(function() end)
check("4. a page closed mid-save still restarts the flight controller",
  published[#published] == "reboot", table.concat(published, ","))

-- 5. A page that restarts the FC after a save owes that restart whatever else happens.
local function rebootCount()
  local count = 0
  for _, kind in ipairs(published) do if kind == "reboot" then count = count + 1 end end
  return count
end
scenario = {}
dialogs, published = {}, {}
local rt5a, getWakeup5a = newRuntime({sourceFor("mixer", true)})
rt5a.rebootAfterSave = true
rt5a.onSaved = function() error("not enough memory") end
rt5a:performSave(function() end)
for _ = 1, 5 do getWakeup5a()() end
check("5a. an error in the page's own work still restarts the FC, once", rebootCount() == 1, rebootCount())

published = {}
local rt5b = newRuntime({sourceFor("mixer", true)})
rt5b.rebootAfterSave = true
local savedWith
rt5b.onSaved = function(rt) savedWith = rt.data.mixer.value end
rt5b:performSave(function() end)
rt5b:dispose()
check("5b. a page closed between the acknowledgement and its next wakeup still restarts the FC",
  rebootCount() == 1, rebootCount())
check("5c. ... and its onSaved ran with the saved data", savedWith == 1, savedWith)

if SELF_TEST then
  if failures > 0 then
    print("OK  self-test: with the old reply callback the checks go red (" .. failures .. " failed checks)")
    os.exit(0)
  end
  print("FAIL  mutant passed the checks: the old reply callback")
  os.exit(1)
end

if failures == 0 then
  print("OK  save acknowledged: a later error is not a failed save (" .. checks .. " checks)")
  os.exit(0)
end
os.exit(1)
