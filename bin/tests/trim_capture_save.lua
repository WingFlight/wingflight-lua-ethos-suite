-- Run from the repository root with Lua 5.3+: lua bin/tests/trim_capture_save.lua
-- Pins the Trim Capture page's MSP and its save result:
-- * lib/msp_trim_capture.lua against wingflight-firmware's MSP2_WING_TRIM_CAPTURE
--   (0x5F40) reply (payload version 2 appends the reason byte) and MSP2_WING_SET_TRIM_CAPTURE (0x5F41) actions 1 save, 2 clear;
-- * lib/trim_capture_save_wait.lua: "saved" only on CAPTURED with the ground-save
--   flag, "failed" when the capture ends without one or nothing answers in time,
--   "refused" on REFUSED (including an over-limit capture, reason TOO_FAR), and a
--   poll no sooner than POLL_INTERVAL.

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
local requireModule = package.loaded["wfsuite.lib.require"]
local codec = requireModule("lib/msp_trim_capture.lua")
local wait = requireModule("lib/trim_capture_save_wait.lua")
local S = codec.STATE

-- Codec
check("read is 0x5F40, set is 0x5F41", codec.COMMAND_READ == 0x5F40 and codec.COMMAND_SET == 0x5F41)
local save = codec.buildSaveMessage()
local clear = codec.buildClearMessage()
check("save sends action 1 as a write", save.command == 0x5F41 and save.isWrite and #save.payload == 1 and save.payload[1] == 1)
check("clear sends action 2 as a write", clear.command == 0x5F41 and clear.isWrite and clear.payload[1] == 2)

-- version 1, CAPTURED, flags 0x03, saved -40/+30/0, in use -50/+30/-1
local reply = {1, 2, 3, 0xD8, 0xFF, 0x1E, 0x00, 0x00, 0x00, 0xCE, 0xFF, 0x1E, 0x00, 0xFF, 0xFF}
local d = codec.decode(reply)
check("decodes state and both flags", d.version == 1 and d.state == S.CAPTURED and d.groundSave and d.flightActive)
check("decodes the saved trim as signed us", d.savedRoll == -40 and d.savedPitch == 30 and d.savedYaw == 0,
  string.format("%s %s %s", d.savedRoll, d.savedPitch, d.savedYaw))
check("decodes the trim in use", d.inUseRoll == -50 and d.inUsePitch == 30 and d.inUseYaw == -1)
d = codec.decode({1, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0})
check("flags clear decode as false", d.groundSave == false and d.flightActive == false)
check("version 1 has no reason", d.reason == nil)
d = codec.decode({2, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 2})
check("version 2 decodes the reason byte", d.reason == codec.REASON.TOO_FAR, d.reason)
d = codec.decode({2, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0})
check("a short version 2 reply has no reason", d.reason == nil)
check("reason values match trimCaptureReason_e",
  codec.REASON.NONE == 0 and codec.REASON.NOT_STILL == 1 and codec.REASON.SWITCH_RELEASED == 3
  and codec.REASON.ARMED == 4 and codec.REASON.NO_LINK == 7 and codec.REASON.CLI == 10
  and codec.REASON.CONFIGURATOR == 11 and codec.REASON.REVERSE == 12 and codec.REASON.MOVING == 13)

local got
codec.buildReadMessage(function(v) got = v end).processReply(nil, reply)
check("the read message decodes its reply", got and got.savedRoll == -40)
local sim = codec.decode(codec.buildReadMessage().simulatorResponse)
check("the simulator reply decodes", sim.version == 2 and sim.state == S.IDLE and sim.savedRoll == -12
  and sim.savedPitch == 8 and sim.reason == codec.REASON.NONE)

-- The page's reason text is indexed by the codec's REASON values
local page = assert(io.open(ROOT .. "app/pages/trim_capture.lua", "rb")):read("a")
for name, value in pairs(codec.REASON) do
  if value ~= codec.REASON.NONE then
    local key = name:lower()
    check("page reason " .. value .. " is " .. key,
      page:find("[" .. value .. "] = \"@i18n(app.modules.trim_capture.reason_" .. key .. ")@\"", 1, true) ~= nil)
  end
end

-- Save wait
local function run(states, step)
  step = step or 0.25
  local w = wait.new(0)
  local t = 0
  for _, s in ipairs(states) do
    local result
    if s == "error" then
      result = wait.onError(w, t)
    else
      result = wait.onRead(w, s, t)
    end
    if result ~= "wait" then return result, t end
    t = t + step
  end
  return "wait", t
end
local CAPTURING = {state = S.CAPTURING}
local IDLE = {state = S.IDLE}
local SAVED = {state = S.CAPTURED, groundSave = true}

check("capturing then saved", (run({IDLE, CAPTURING, CAPTURING, CAPTURING, CAPTURING, SAVED})) == "saved")
check("capturing then idle is failed", (run({CAPTURING, CAPTURING, IDLE})) == "failed")
check("refused", (run({{state = S.REFUSED}})) == "refused")
check("over-limit refused (TOO_FAR) is refused too",
  (run({{state = S.REFUSED, reason = codec.REASON.TOO_FAR}})) == "refused")
check("CAPTURED without the ground-save flag is not a save", (run({CAPTURING, {state = S.CAPTURED}})) == "failed")
check("idle at first keeps waiting for the capture to show", (run({IDLE, IDLE, IDLE})) == "wait")
local result, t = run({IDLE, IDLE, IDLE, IDLE, IDLE, IDLE, IDLE, IDLE})
check("idle and never capturing fails after NOT_SEEN_FAILED", result == "failed" and t >= wait.NOT_SEEN_FAILED, t)
local errors = {}
for i = 1, 40 do errors[i] = "error" end
result, t = run(errors)
check("failed reads end in failed at TIMEOUT", result == "failed" and t >= wait.TIMEOUT, t)
local caps = {}
for i = 1, 40 do caps[i] = CAPTURING end
result, t = run(caps)
check("a capture that never ends fails at TIMEOUT", result == "failed" and t >= wait.TIMEOUT, t)

local w = wait.new(10)
check("polls at once", wait.shouldPoll(w, 10))
wait.onRead(w, CAPTURING, 10)
check("then not before POLL_INTERVAL", not wait.shouldPoll(w, 10 + wait.POLL_INTERVAL / 2) and wait.shouldPoll(w, 10 + wait.POLL_INTERVAL))

print("")
if failures == 0 then
  print(string.format("all %d checks passed", checks))
else
  print(string.format("%d of %d checks failed", failures, checks))
  os.exit(1)
end
