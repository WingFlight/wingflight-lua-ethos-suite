-- Run from the repository root with Lua 5.3+: lua bin/tests/trim_capture_announce.lua
-- Drives the real tasks/audio_events.lua and lib/system_status.lua with a
-- mocked bus, settings and Ethos audio calls; never plays a sound. Pins the
-- Trim Capture callouts from the FC's capture state (System Status bits
-- 22-23): "Trim captured" on CAPTURED; when a capture in progress ends
-- without one, "Trim not captured" if it started armed (in flight) and "Trim
-- not saved" if it started disarmed (a ground save), as AegisV2 says them; "Trim capture unavailable" when the FC refuses a
-- switch request (REFUSED, e.g. armed on the ground, in a leveling or GPS
-- mode, or the trimmed position more than 30% from centre with bit 30),
-- "Trim saved" for a ground save (CAPTURED with bit 29), each once per change,
-- and nothing when the setting is off.

local ROOT = "src/wfsuite/"

local failures, checks = 0, 0
local function check(label, ok, detail)
  checks = checks + 1
  if ok then
    print("  ok    " .. label)
  else
    failures = failures + 1
    print("  FAIL  " .. label)
    if detail then print("        " .. tostring(detail)) end
  end
end

local cache = {}
package.loaded["wfsuite.lib.require"] = function(path)
  if cache[path] == nil then
    local result = assert(loadfile(ROOT .. path))()
    cache[path] = result == nil and true or result
  end
  return cache[path]
end

local played = {}
system = {
  playFile = function(path) played[#played + 1] = path:match("([^/]+)%.wav$") or path end,
  playNumber = function() end,
  playHaptic = function() end,
}

local codec = package.loaded["wfsuite.lib.require"]("lib/system_status.lua")
local IDLE, CAPTURING = codec.TRIM_CAPTURE.IDLE, codec.TRIM_CAPTURE.CAPTURING
local CAPTURED, REFUSED = codec.TRIM_CAPTURE.CAPTURED, codec.TRIM_CAPTURE.REFUSED
local SAVED = CAPTURED + 2 ^ 7 -- CAPTURED with bit 29 (fed as state * 2^22)
local OVER_LIMIT = 2 ^ 8 -- bit 30, an over-limit refusal (fed as state * 2^22)
local function armed(state) return state + 2 ^ -22 end -- bit 0, armed

-- Feeds one trim capture state per tick; the first tick is the baseline and
-- announces nothing. Returns the callouts played.
local function run(states, enabled)
  local handlers = {}
  local bus = {subscribe = function(event, fn) handlers[event] = fn end}
  local events = {status_trim_capture = enabled ~= false}
  local settingsStore = {
    load = function() return {} end,
    read = function(getter) return getter({}) end,
    audioEvents = function() return events end,
    audioTimer = function() return {} end,
  }
  local audio = assert(loadfile(ROOT .. "tasks/audio_events.lua"))(bus, settingsStore)
  for i = #played, 1, -1 do played[i] = nil end
  for _, state in ipairs(states) do
    handlers["session.update"]({
      connected = true,
      systemStatus = codec.decodeStatus(state * 2 ^ 22),
    })
    audio.wakeup()
  end
  return table.concat(played, ",")
end

local said = run({IDLE, CAPTURING, CAPTURING, CAPTURED, CAPTURED, IDLE})
check("a capture says Trim captured once", said == "trimcaptured", said)

said = run({armed(IDLE), armed(CAPTURING), armed(IDLE)})
check("an in-flight capture that ends without a trim says Trim not captured", said == "trimnotcaptured", said)

said = run({IDLE, CAPTURING, IDLE})
check("a ground save that ends without a trim says Trim not saved", said == "trimnotsaved", said)

said = run({armed(IDLE), armed(CAPTURING), IDLE})
check("an in-flight capture ended by a disarm is still Trim not captured", said == "trimnotcaptured", said)

said = run({IDLE, CAPTURING, armed(IDLE)})
check("a ground save ended by arming is still Trim not saved", said == "trimnotsaved", said)

said = run({IDLE, REFUSED, REFUSED, REFUSED, IDLE})
check("a refused request says Trim capture unavailable once", said == "trimunavailable", said)

said = run({IDLE, REFUSED + OVER_LIMIT, REFUSED + OVER_LIMIT, IDLE})
check("an over-limit refusal says Trim capture unavailable once", said == "trimunavailable", said)

said = run({IDLE, CAPTURED, REFUSED})
check("a refused request right after a capture is still announced", said == "trimcaptured,trimunavailable", said)

said = run({IDLE, CAPTURING, SAVED, SAVED, IDLE})
check("a ground save says Trim saved once", said == "trimsaved", said)

said = run({IDLE, SAVED, IDLE, CAPTURING, CAPTURED})
check("a flight capture after a ground save says Trim captured", said == "trimsaved,trimcaptured", said)

said = run({REFUSED, REFUSED, IDLE})
check("a refusal already shown at the first update is not announced", said == "", said)

said = run({IDLE, REFUSED, IDLE, CAPTURING, CAPTURED}, false)
check("nothing is said with the Trim capture setting off", said == "", said)

print()
if failures == 0 then
  print(string.format("all %d checks passed", checks))
  os.exit(0)
end
print(string.format("%d of %d checks FAILED", failures, checks))
os.exit(1)
