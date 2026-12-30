-- Run from the repository root with Lua 5.4: lua5.4 bin/tests/lock_in_force.lua
--
-- Drives the real app/pages/axis_feel.lua and app/page_runtime.lua with a
-- stubbed form and flight controller, and pins what its "Lock in force" row
-- shows: the live strength and the lock knob's channel, not the saved
-- strength; no channel without a knob; and "-" on firmware that does not send
-- it, which is then no longer asked.

local ROOT = "src/wfsuite/"
local failures, checks = 0, 0
local function check(label, got, want)
  checks = checks + 1
  if got == want then
    print("  ok    " .. label)
  else
    failures = failures + 1
    print(string.format("  FAIL  %s: got %s, want %s", label, tostring(got), tostring(want)))
  end
end

local clock = 100
os.clock = function() return clock end

local liveText
local widget = setmetatable({}, {__index = function() return function() end end})
local function live(text)
  liveText = text
  return setmetatable({value = function(_, v) liveText = v end}, {__index = widget})
end
local noop = setmetatable({}, {__index = function() return function() return 0, 0 end end})
system = setmetatable({getVersion = function() return {simulation = false} end}, {__index = noop})
lcd = setmetatable({getWindowSize = function() return 800, 480 end}, {__index = noop})
form = setmetatable({
  addLine = function(label) return label end,
  -- Only the row under test is a static text on a line of its own
  addStaticText = function(line, _, text)
    if type(line) == "string" and line:find("lock_in_force", 1, true) then return live(text) end
    return widget
  end,
  getFieldSlots = function(_, hints)
    local slots = {}
    for i = 1, #hints do slots[i] = {x = 0, y = 0, w = 10, h = 10} end
    return slots
  end,
  addNumberField = function() return widget end,
  openProgressDialog = function() return widget end,
  openDialog = function() return widget end,
}, {__index = noop})

local cache = {["app/header.lua"] = {build = function() return widget end}}
package.loaded["wfsuite.lib.require"] = function(path)
  if cache[path] == nil then cache[path] = assert(loadfile(ROOT .. path))() or true end
  return cache[path]
end
local requireModule = package.loaded["wfsuite.lib.require"]
local bus = requireModule("lib/bus.lua")
local LOCK = requireModule("lib/setup_wizard_controls.lua").DAMPED_LOCK

-- The flight controller
local fc, asked
local function gains(version, strength)
  local reply = {version}
  for i = 2, version >= 4 and 134 or 133 do reply[i] = 0 end
  if version >= 4 then reply[134] = strength end
  return reply
end
bus.subscribe("msp.request", function(m)
  asked[m.command] = (asked[m.command] or 0) + 1
  local reply
  if m.command == 0x5F3E then
    reply = {5, 41, 33, 30, 40, 40, 40, 0, 0, 0, 0, fc.saved, 30, 5, 20, 0, 0, 0, 0, 0, 0, 0}
  elseif m.command == 0x5F06 then
    reply = fc.version and gains(fc.version, fc.strength)
  elseif m.command == 167 then
    reply = {0, 85, fc.knob and LOCK or 0, 0}
  elseif m.command == 156 then
    check("the knob's own slot is read", m.payload[1], 2)
    reply = {LOCK, 255, 0, 0, fc.knob, 151, 105, 0, 0, 0, 0, 100, 0, 0}
  end
  if not reply then return m.errorHandler and m.errorHandler("error") end
  m.processReply(m, reply)
end)

local wakeup
local function openPage(config)
  fc, asked, liveText = config, {}, nil
  requireModule("app/pages/axis_feel.lua").open({
    setWakeupHandler = function(f) wakeup = f end,
    setEventHandler = function() end,
    setPaintHandler = function() end,
    setCleanupHandler = function() end,
    onBack = function() end,
  })
end
local function run(seconds)
  for _ = 1, seconds * 10 do
    clock = clock + 0.1
    if wakeup then wakeup() end
  end
end

openPage({saved = 0, version = 4, strength = 40, knob = 3})
run(3)
check("a knob over a saved 0 shows its strength and channel", liveText,
  "40% (@i18n(app.modules.base_mode.channel_fmt)@)")
fc.strength = 75
run(3)
check("it follows the knob", liveText, "75% (@i18n(app.modules.base_mode.channel_fmt)@)")
local before = asked[0x5F06]
run(10)
check("one read every 2 seconds", asked[0x5F06] - before >= 4 and asked[0x5F06] - before <= 5, true)

openPage({saved = 5, version = 4, strength = 5})
run(3)
check("without a knob, the strength alone", liveText, "5%")
check("without a knob, no slot is read", asked[156], nil)

openPage({saved = 5, version = 3})
run(20)
check("payload version 3 shows a dash", liveText, "-")
check("and is not asked again after 3 replies", asked[0x5F06], 3)

openPage({saved = 5})
run(20)
check("firmware without the message shows a dash", liveText, "-")
check("and is not asked again after 3 errors", asked[0x5F06], 3)

print("")
if failures > 0 then
  print(string.format("%d of %d checks failed", failures, checks))
  os.exit(1)
end
print(string.format("all %d checks passed", checks))
