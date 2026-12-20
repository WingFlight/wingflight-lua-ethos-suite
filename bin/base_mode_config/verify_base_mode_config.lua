-- Behaviour check for MSP2_WING_BASE_MODE_CONFIG /
-- MSP2_WING_SET_BASE_MODE_CONFIG (0x5F3E / 0x5F3F), the Throws and Base Mode
-- pages, and the DAMPED/RATE flight-mode naming.
--
-- Run it:
--     lua5.4 bin/base_mode_config/verify_base_mode_config.lua
--
-- The wire sizes and order are transcribed from wingflight-firmware's
-- src/main/msp/msp.c (wingflight-firmware PR #311): the read reply is U8
-- payload version 1, rate_default, flap_channel, S8 flap_retracted,
-- flap_threshold, U8 x3 stick_throw, U8 x3 throw_expo, U8 x3 gyro_authority,
-- U8 x3 iterm_stick_limit, U8 status flags, S8 flap_position = 19 bytes.
-- The write is the same settings without version, status and flap position =
-- 16 bytes. The pages reject any other length or version so saving cannot
-- write a decoded wrong layout back to the FC.

local function scriptDir()
  local src = debug.getinfo(1, "S").source
  local path = src:sub(1, 1) == "@" and src:sub(2) or src
  return (path:match("^(.*)[/\\][^/\\]*$")) or "."
end

local ROOT = scriptDir() .. "/../.."
local SUITE = ROOT .. "/src/wfsuite"

local failures, checks = 0, 0
local function check(label, ok, detail)
  checks = checks + 1
  if ok then
    print(string.format("  ok    %s", label))
  else
    failures = failures + 1
    print(string.format("  FAIL  %s", label))
    if detail ~= nil then print("        " .. tostring(detail)) end
  end
end

package.loaded["wfsuite.lib.require"] = function(name)
  local key = "wfsuite." .. name:gsub("%.lua$", ""):gsub("/", ".")
  local cached = package.loaded[key]
  if cached ~= nil then return cached end
  local chunk, err = loadfile(SUITE .. "/" .. name)
  if not chunk then error(err) end
  local ok, result = pcall(chunk)
  if not ok then error(result) end
  package.loaded[key] = (result == nil) and true or result
  return package.loaded[key]
end

local requireModule = package.loaded["wfsuite.lib.require"]
local codec = requireModule("lib/msp_base_mode_config.lua")
local pidTuning = requireModule("lib/msp_pid_tuning.lua")

local function readFile(path)
  local f = io.open(path, "rb")
  if not f then return nil end
  local text = f:read("a")
  f:close()
  return text
end

local function contains(text, needle)
  return text ~= nil and text:find(needle, 1, true) ~= nil
end

local function copy(t)
  local out = {}
  for i = 1, #t do out[i] = t[i] end
  return out
end

-- ---------------------------------------------------------------------------
print("case 1: commands, lengths and payload version match the firmware handler")

check("read is MSP2_WING_BASE_MODE_CONFIG (0x5F3E)", codec.READ_COMMAND == 0x5F3E, codec.READ_COMMAND)
check("write is MSP2_WING_SET_BASE_MODE_CONFIG (0x5F3F)", codec.WRITE_COMMAND == 0x5F3F, codec.WRITE_COMMAND)
check("PAYLOAD_VERSION is 1", codec.PAYLOAD_VERSION == 1, codec.PAYLOAD_VERSION)
check("VALID_REPLY_BYTES is 19", codec.VALID_REPLY_BYTES == 19, codec.VALID_REPLY_BYTES)
check("16 writable fields", #codec.FIELDS == 16, #codec.FIELDS)

local sim = codec.buildReadMessage(function() end, function() end).simulatorResponse
check("simulatorResponse is 19 bytes", #sim == 19, #sim)
check("simulatorResponse carries payload version 1", sim[1] == 1, sim[1])
local simData = codec.decode(copy(sim))
check("simulatorResponse passes validReply", codec.validReply(simData) == true)
check("simulatorResponse carries the 41/33/30 throw defaults",
  simData.roll_throw == 41 and simData.pitch_throw == 33 and simData.yaw_throw == 30,
  string.format("%d/%d/%d", simData.roll_throw, simData.pitch_throw, simData.yaw_throw))
check("field meta carries the 41/33/30 throw defaults",
  codec.FIELD_META.roll_throw.default == 41 and codec.FIELD_META.pitch_throw.default == 33
  and codec.FIELD_META.yaw_throw.default == 30)

-- ---------------------------------------------------------------------------
print("case 2: decode and encode are the firmware's byte order")

-- version 1, rate_default 1, flap_channel 6, flap_retracted -100,
-- flap_threshold 12, throws 60/50/40, expo 25/35/45, gyro 50/55/60,
-- iterm 10/20/30, status 0x1F, flap_position -100.
local REPLY = {
  1, 1, 6, 156, 12,
  60, 50, 40,
  25, 35, 45,
  50, 55, 60,
  10, 20, 30,
  0x1F, 156,
}
check("fixture is 19 bytes", #REPLY == 19, #REPLY)

local data = codec.decode(copy(REPLY))
check("decodes version", data.version == 1, data.version)
check("decodes rate_default", data.rate_default == 1, data.rate_default)
check("decodes flap_channel", data.flap_channel == 6, data.flap_channel)
check("decodes signed flap_retracted", data.flap_retracted == -100, data.flap_retracted)
check("decodes flap_threshold", data.flap_threshold == 12, data.flap_threshold)
check("decodes roll/pitch/yaw throw",
  data.roll_throw == 60 and data.pitch_throw == 50 and data.yaw_throw == 40)
check("decodes roll/pitch/yaw throw_expo",
  data.roll_throw_expo == 25 and data.pitch_throw_expo == 35 and data.yaw_throw_expo == 45)
check("decodes roll/pitch/yaw gyro_authority",
  data.roll_gyro_authority == 50 and data.pitch_gyro_authority == 55 and data.yaw_gyro_authority == 60)
check("decodes roll/pitch/yaw iterm_stick_limit",
  data.roll_iterm_stick_limit == 10 and data.pitch_iterm_stick_limit == 20 and data.yaw_iterm_stick_limit == 30)
check("decodes status flags", data.status == 0x1F, data.status)
check("decodes signed flap_position", data.flap_position == -100, data.flap_position)
check("validReply accepts the fixture", codec.validReply(data) == true)

local payload = codec.encode(data)
check("encode gives exactly 16 bytes", #payload == 16, #payload)
local same = #payload == 16
for i = 1, 16 do same = same and payload[i] == REPLY[i + 1] end
check("encode is the reply without version, status and flap position", same,
  table.concat(payload, ","))
check("empty encode still gives 16 bytes", #codec.encode({}) == 16, #codec.encode({}))

local neg = codec.encode({flap_retracted = -100, flap_threshold = 10})
check("signed flap_retracted writes 156", neg[3] == 156, neg[3])

-- ---------------------------------------------------------------------------
print("case 3: short and wrong-version replies are refused")

local short = {}
for i = 1, 18 do short[i] = REPLY[i] end
local shortData = codec.decode(copy(short))
check("18-byte reply is marked incomplete", shortData.complete == false)
check("validReply refuses an 18-byte reply", codec.validReply(shortData) == false)

local wrongVersion = copy(REPLY)
wrongVersion[1] = 2
check("validReply refuses payload version 2", codec.validReply(codec.decode(wrongVersion)) == false)
check("validReply refuses nil", codec.validReply(nil) == false)

-- ---------------------------------------------------------------------------
print("case 4: pages, menu rows and field ranges")

local throwsPage = readFile(SUITE .. "/app/pages/throws.lua")
local baseModePage = readFile(SUITE .. "/app/pages/base_mode.lua")
local menuData = readFile(SUITE .. "/app/menu_data.lua")

check("Throws page uses the base-mode codec",
  contains(throwsPage, "lib/msp_base_mode_config.lua"))
check("Throws page is rate-profile scoped",
  contains(throwsPage, 'profileField = "rateProfile"'))
check("Throws page validates the reply", contains(throwsPage, "validateRead = baseModeConfig.validReply"))
check("Throws page is armed-gated", contains(throwsPage, "isMspPage = true"))
check("Base Mode page uses the base-mode codec",
  contains(baseModePage, "lib/msp_base_mode_config.lua"))
check("Base Mode page is PID-profile scoped",
  contains(baseModePage, 'profileField = "pidProfile"'))
check("Base Mode page validates the reply", contains(baseModePage, "validateRead = baseModeConfig.validReply"))
check("Base Mode page is armed-gated", contains(baseModePage, "isMspPage = true"))

for _, key in ipairs({
  "roll_throw", "pitch_throw", "yaw_throw",
  "roll_throw_expo", "pitch_throw_expo", "yaw_throw_expo",
}) do
  local suffix = key:gsub("^roll_", ""):gsub("^pitch_", ""):gsub("^yaw_", "")
  check("Throws page builds " .. key, contains(throwsPage, 'suffix = "' .. suffix .. '"'))
end
for _, key in ipairs({"rate_default", "flap_channel", "flap_retracted", "flap_threshold"}) do
  check("Base Mode page exposes " .. key, contains(baseModePage, '"' .. key .. '"'))
end
check("Base Mode page exposes gyro_authority per axis",
  contains(baseModePage, '"_gyro_authority"') and contains(baseModePage, "gyroColumns"))
check("Base Mode page exposes iterm_stick_limit per axis",
  contains(baseModePage, '"_iterm_stick_limit"') and contains(baseModePage, "itermColumns"))
for _, axis in ipairs({"roll", "pitch", "yaw"}) do
  check("Base Mode page has an " .. axis .. " column",
    contains(baseModePage, 'axis = "' .. axis .. '"'))
end

local throwsRow = menuData and menuData:match("[^\n]*app/pages/throws%.lua[^\n]*")
local baseRow = menuData and menuData:match("[^\n]*app/pages/base_mode%.lua[^\n]*")
check("Throws menu row present", throwsRow ~= nil)
check("Base Mode menu row present", baseRow ~= nil)
for label, row in pairs({throws = throwsRow, base_mode = baseRow}) do
  if row then
    local icon = row:match('lcd%.loadMask%("([^"]+)"%)')
    check(label .. " menu icon exists", icon ~= nil and readFile(SUITE .. "/" .. icon) ~= nil, icon)
  end
end

check("F gain field meta is 0-200, default 65",
  pidTuning.FIELD_META.roll_f.min == 0 and pidTuning.FIELD_META.roll_f.max == 200
  and pidTuning.FIELD_META.roll_f.default == 65
  and pidTuning.FIELD_META.pitch_f.max == 200 and pidTuning.FIELD_META.yaw_f.max == 200)

-- ---------------------------------------------------------------------------
print("case 5: DAMPED/RATE modes, callouts and dashboard")

local modesPage = readFile(SUITE .. "/app/pages/modes.lua")
check("Modes has fallback name RATE for box 66", contains(modesPage, '[66] = "RATE"'))
check("Modes no longer lists TRADITIONAL at box 65", not contains(modesPage, '[65]'))

local setupModes = readFile(SUITE .. "/app/pages/setup_wizard_modes.lua")
check("Setup Wizard offers RATE (box 66)",
  contains(setupModes, 'id = 66, names = {"RATE"}'))

local audio = readFile(SUITE .. "/tasks/audio_events.lua")
check("Audio announces RATE on bit 15", contains(audio, '{bit = 15, file = "rate.wav"}'))
check("Audio falls back to DAMPED", contains(audio, 'return "damped.wav"'))
check("Audio has no TRADITIONAL special case",
  not contains(audio, "TRADITIONAL_MODE_BIT") and not contains(audio, 'playFlightMode("traditional.wav")'))

local dashboard = readFile(SUITE .. "/widgets/dashboard.lua")
check("Dashboard names RATE on bit 15",
  contains(dashboard, '{bit = 15, name = "@i18n(widgets.dashboard.mode_rate)@"}'))
check("Dashboard falls back to DAMPED",
  contains(dashboard, "@i18n(widgets.dashboard.mode_damped)@"))

local enI18n = readFile(ROOT .. "/bin/i18n/json/en.json")
check("English locale has Damped/Rate mode names",
  contains(enI18n, '"mode_damped"') and contains(enI18n, '"mode_rate"'))
check("English locale has Throws and Base Mode sections",
  contains(enI18n, '"throws"') and contains(enI18n, '"base_mode"'))

for _, variant in ipairs({"default", "us", "gb"}) do
  check("English " .. variant .. " pack has rate.wav",
    readFile(ROOT .. "/src/wfsuite/audio/en/" .. variant .. "/events/mode/rate.wav") ~= nil)
  check("English " .. variant .. " pack has damped.wav",
    readFile(ROOT .. "/src/wfsuite/audio/en/" .. variant .. "/events/mode/damped.wav") ~= nil)
end
local enSounds = readFile(ROOT .. "/bin/sound-generator/json/en.json")
check("Sound manifest declares rate.wav and damped.wav",
  contains(enSounds, "events/mode/rate.wav") and contains(enSounds, "events/mode/damped.wav"))

-- ---------------------------------------------------------------------------
print("case 6: configKeys encodes the firmware's tune identity inputs")

local throwKey, axisKey = codec.configKeys(data)
check("configKeys returns the base-101 throw config key",
  throwKey == 635850520755, throwKey)
check("configKeys returns the base-101 axis config key",
  axisKey == 531290269225, axisKey)

local function keysWith(field, value)
  local d = {}
  for k, v in pairs(data) do d[k] = v end
  d[field] = value
  return codec.configKeys(d)
end

local sameThrow, sameAxis = codec.configKeys(codec.decode(copy(REPLY)))
check("identical replies give identical keys",
  sameThrow == throwKey and sameAxis == axisKey,
  string.format("%s/%s vs %s/%s", tostring(sameThrow), tostring(sameAxis),
    tostring(throwKey), tostring(axisKey)))

for _, field in ipairs({
  "roll_throw", "pitch_throw", "yaw_throw",
  "roll_throw_expo", "pitch_throw_expo", "yaw_throw_expo",
}) do
  local changedThrow, changedAxis = keysWith(field, data[field] + 1)
  check("changing " .. field .. " changes only the throw key",
    changedThrow ~= throwKey and changedAxis == axisKey,
    string.format("%s/%s", tostring(changedThrow), tostring(changedAxis)))
end

for _, field in ipairs({
  "roll_gyro_authority", "pitch_gyro_authority", "yaw_gyro_authority",
  "roll_iterm_stick_limit", "pitch_iterm_stick_limit", "yaw_iterm_stick_limit",
}) do
  local changedThrow, changedAxis = keysWith(field, data[field] + 1)
  check("changing " .. field .. " changes only the axis key",
    changedThrow == throwKey and changedAxis ~= axisKey,
    string.format("%s/%s", tostring(changedThrow), tostring(changedAxis)))
end

local shortThrow, shortAxis = codec.configKeys(shortData)
check("configKeys returns nil for an incomplete reply",
  shortThrow == nil and shortAxis == nil,
  string.format("%s/%s", tostring(shortThrow), tostring(shortAxis)))
local versionThrow, versionAxis = codec.configKeys(codec.decode(copy(wrongVersion)))
check("configKeys returns nil for a wrong payload version",
  versionThrow == nil and versionAxis == nil,
  string.format("%s/%s", tostring(versionThrow), tostring(versionAxis)))
local nilThrow, nilAxis = codec.configKeys(nil)
check("configKeys returns nil for a nil reply",
  nilThrow == nil and nilAxis == nil,
  string.format("%s/%s", tostring(nilThrow), tostring(nilAxis)))

-- ---------------------------------------------------------------------------
print("")
if failures == 0 then
  print(string.format("all %d checks passed", checks))
  os.exit(0)
else
  print(string.format("%d of %d checks FAILED", failures, checks))
  os.exit(1)
end
