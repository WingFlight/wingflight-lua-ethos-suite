-- Behaviour check for Issue #2493: the tune advisor codec refuses a reply it does not
-- understand, instead of decoding it into plausible numbers.
--
-- Run it:
--     lua5.4 bin/tune_advisor_payload/verify_tune_advisor_payload.lua
--
-- What it drives: the real src/wfsuite/lib/msp_tune_advisor.lua, through the message
-- its read builder returns, so the reply goes through processReply exactly as the
-- transport hands it over. The replies are the simulator's own 41-byte reply (payload
-- version 3), replies packed here with string.pack from the firmware's layout (msp.c,
-- MSP2_WING_TUNE_ADVISOR) so the codec is checked against the firmware's byte order and
-- not against itself, and variants of them.

local function scriptDir()
  local src = debug.getinfo(1, "S").source
  local path = src:sub(1, 1) == "@" and src:sub(2) or src
  local last = 0
  for i = 1, #path do
    local ch = path:sub(i, i)
    if ch == "/" or ch == string.char(92) then last = i end
  end
  if last == 0 then return "." end
  return path:sub(1, last - 1)
end

local ROOT = scriptDir() .. "/../.."
local SUITE = ROOT .. "/src/wfsuite"

local function resolvePath(name)
  local f = io.open(name, "r")
  if f then f:close() return name end
  return SUITE .. "/" .. name
end

local realLoadfile = loadfile
loadfile = function(path, mode, env)
  if type(path) == "string" then path = resolvePath(path) end
  if env ~= nil then return realLoadfile(path, mode, env)
  elseif mode ~= nil then return realLoadfile(path, mode)
  else return realLoadfile(path) end
end

local function requireModule(name)
  local key = "wfsuite." .. name:gsub("%.lua$", ""):gsub("/", ".")
  local cached = package.loaded[key]
  if cached ~= nil then return cached end
  local chunk, err = loadfile(resolvePath(name))
  if not chunk then error(err) end
  local ok, result = pcall(chunk)
  if not ok then error(result) end
  package.loaded[key] = (result == nil) and true or result
  return package.loaded[key]
end
package.loaded["wfsuite.lib.require"] = requireModule

local failures, checks = 0, 0
local function check(label, ok, detail)
  checks = checks + 1
  if ok then print(string.format("  ok    %s", label))
  else
    failures = failures + 1
    print(string.format("  FAIL  %s", label))
    if detail then print("        " .. tostring(detail)) end
  end
end

local tuneAdvisor = requireModule("lib/msp_tune_advisor.lua")

local function copy(buf)
  local out = {}
  for i = 1, #buf do out[i] = buf[i] end
  return out
end

-- Feeds one reply through the read message's processReply and records what happened.
local function deliver(buf)
  local got = {data = nil, reason = nil, refused = nil, errors = 0}
  local msg = tuneAdvisor.buildReadMessage(1,
  function(data) got.data = data end,
  function(reason, refused) got.errors = got.errors + 1; got.reason = reason; got.refused = refused end)
  msg.processReply(nil, buf)
  return got
end

-- The simulator reply for axis 1: the firmware's 41-byte layout, version 3.
local sim = tuneAdvisor.buildReadMessage(1, function() end, function() end).simulatorResponse

local function bytes(packed)
  local out = {}
  for i = 1, #packed do out[i] = packed:byte(i) end
  return out
end

local function near(x, y) return x ~= nil and math.abs(x - y) < 1e-9 end

-- The firmware's layout, field by field (msp.c, MSP2_WING_TUNE_ADVISOR)
local LAYOUT = "<" ..
  "B B H" ..          -- version, flags (bits 0-1 axis, bit 2 collecting), seconds
  "H H H B H" ..      -- tune hash, P, D, gyro authority, stick rate
  "H H b B B" ..      -- turnCount, turnRate, turnCorr x100, turnLagMs, stickLoss x100
  "H H H B B" ..      -- releases, bigRebounds, cappedStops, meanRebound x100, meanCounter x100
  "HH HH HH B"        -- steady and wobble samples by throttle, wobbleHz x10

print("the firmware's 41-byte reply, payload version 3")
do
  check("the layout is 41 bytes, within one CRSF frame", string.packsize(LAYOUT) == 41,
    "packsize " .. string.packsize(LAYOUT))
  check("the simulator reply is 41 bytes", #sim == 41, "length " .. #sim)
  local got = deliver(copy(sim))
  check("it decodes and reaches onData", got.data ~= nil and got.errors == 0,
    "errors " .. got.errors .. ", reason " .. tostring(got.reason))
  check("a reply that decodes is not a refusal", got.refused == nil,
    "refused " .. tostring(got.refused))
  check("the simulator's tune comes back", got.data ~= nil and got.data.axis == 1 and got.data.a.P == 105
    and got.data.a.D == 0 and got.data.a.authority == 40 and got.data.a.stickRate == 0)
end

print("a reply packed from the firmware's layout decodes field by field")
do
  local got = deliver(bytes(string.pack(LAYOUT,
    3, 1 + 4, 300,                             -- pitch (axis 1), collecting
    51234, 196, 25, 60, 420,
    1500, 385, -50, 90, 31,
    35, 18, 7, 15, 6,
    1210, 11, 2630, 22, 840, 333, 52)))
  local d = got.data
  local a = d and d.a or {}
  check("it decodes", d ~= nil, tostring(got.reason))
  check("flags and seconds", d ~= nil and d.axis == 2 and d.collecting == true and d.seconds == 300)
  check("the tune", a.hash == 51234 and a.P == 196 and a.D == 25 and a.authority == 60 and a.stickRate == 420)
  check("the turn", a.turnCount == 1500 and a.turnRate == 385 and near(a.turnCorr, -0.5) and a.turnLagMs == 90
    and near(a.stickLoss, 0.31), tostring(a.turnCorr))
  check("stops", a.releases == 35 and a.bigRebounds == 18 and a.cappedStops == 7 and near(a.meanRebound, 0.15)
    and near(a.meanCounter, 0.06))
  check("wobble", a.wobBands and a.wobBands[1].steady == 1210 and a.wobBands[1].wobble == 11
    and a.wobBands[2].steady == 2630 and a.wobBands[3].wobble == 333 and near(a.wobbleHz, 5.2))
end

-- Every refusal below must be marked as one. The history task reads that flag to tell a
-- deterministic answer from a lost link, and it is the flag that stops the five-second retry.
local function checkRefused(label, got)
  check(label .. ": it is marked refused", got.refused == true,
    "refused " .. tostring(got.refused))
end

print("payload version 2 (firmware that measured RATE) and one this suite does not know")
for _, version in ipairs({2, 4}) do
  local other = copy(sim)
  other[1] = version
  if version == 2 then for i = #other + 1, 48 do other[i] = 0 end end
  local got = deliver(other)
  check("onData is not called with a decoded record", got.data == nil,
    "decoded version " .. tostring(got.data and got.data.version))
  check("onError is called with the reason", got.errors == 1 and type(got.reason) == "string"
    and got.reason:find("version " .. version, 1, true) ~= nil,
    "errors " .. got.errors .. ", reason " .. tostring(got.reason))
  checkRefused("version " .. version, got)
end

print("a truncated reply (40 bytes)")
do
  local short = copy(sim)
  short[#short] = nil
  local got = deliver(short)
  check("onData is not called", got.data == nil,
    "decoded, with the missing bytes as zeros")
  check("onError is called with the reason", got.errors == 1 and type(got.reason) == "string",
    "errors " .. got.errors)
  checkRefused("truncated", got)
end

print("a longer reply (42 bytes)")
do
  local long = copy(sim)
  long[#long + 1] = 0
  local got = deliver(long)
  check("onData is not called", got.data == nil)
  check("onError is called with the reason", got.errors == 1 and type(got.reason) == "string",
    "errors " .. got.errors)
  checkRefused("longer", got)
end

print("what the statistics were measured on (axis 3)")
do
  local f = tuneAdvisor.decodeFlown({3, 3 + 4, 0x2C, 0x01, 2, 4})
  check("it decodes", f ~= nil and f.seconds == 300 and f.pidProfile == 2 and f.rateProfile == 4)
  check("an axis reply, another version, another axis and an empty reply are not it",
    tuneAdvisor.decodeFlown(sim) == nil and tuneAdvisor.decodeFlown({2, 3, 0, 0, 1, 1}) == nil
    and tuneAdvisor.decodeFlown({3, 2, 0, 0, 1, 1}) == nil and tuneAdvisor.decodeFlown({}) == nil)
  local data, reason
  local msg = tuneAdvisor.buildFlownMessage(function(d) data = d end, function(r) reason = r end)
  msg.processReply(msg, msg.simulatorResponse)
  check("the simulator's answer decodes, with roll's flight time", data ~= nil
    and data.seconds == tuneAdvisor.decode(copy(sim)).seconds and msg.payload[1] == 3)
  msg.processReply(msg, sim)
  check("another reply is an error, not an MSP error reply", type(reason) == "string", tostring(reason))
end

print(string.format("\n%d checks, %d failed", checks, failures))
os.exit(failures == 0 and 0 or 1)
