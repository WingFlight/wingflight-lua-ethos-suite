-- Behaviour check for MSP2_WING_BASE_MODE_CONFIG /
-- MSP2_WING_SET_BASE_MODE_CONFIG (0x5F3E / 0x5F3F), the Rates and Base Mode
-- pages, and the DAMPED/RATE flight-mode naming.
--
-- Run it:
--     lua5.4 bin/base_mode_config/verify_base_mode_config.lua
--
-- The wire sizes and order are transcribed from wingflight-firmware's
-- src/main/msp/msp.c: the read reply is U8 payload version 4,
-- U8 x3 stick_throw, U8 x3 gyro_authority, U8 x3 iterm_stick_limit,
-- U8 status flags = 11 bytes. The write is the same settings without version
-- or status = 9 bytes. The pages reject any other length or version so
-- saving cannot write a decoded wrong layout back to the FC.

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
local modeRanges = requireModule("lib/msp_mode_ranges.lua")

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
check("PAYLOAD_VERSION is 5", codec.PAYLOAD_VERSION == 5, codec.PAYLOAD_VERSION)
check("V4_PAYLOAD_VERSION is 4", codec.V4_PAYLOAD_VERSION == 4, codec.V4_PAYLOAD_VERSION)
check("LEGACY_PAYLOAD_VERSION is 3", codec.LEGACY_PAYLOAD_VERSION == 3, codec.LEGACY_PAYLOAD_VERSION)
check("VALID_REPLY_BYTES is 15", codec.VALID_REPLY_BYTES == 15, codec.VALID_REPLY_BYTES)
check("V4_VALID_REPLY_BYTES is 11", codec.V4_VALID_REPLY_BYTES == 11, codec.V4_VALID_REPLY_BYTES)
check("LEGACY_VALID_REPLY_BYTES is 12", codec.LEGACY_VALID_REPLY_BYTES == 12, codec.LEGACY_VALID_REPLY_BYTES)
check("9 writable fields", #codec.FIELDS == 9, #codec.FIELDS)
check("4 DAMPED lock fields", #codec.LOCK_FIELDS == 4, #codec.LOCK_FIELDS)

local sim = codec.buildReadMessage(function() end, function() end).simulatorResponse
check("simulatorResponse is 22 bytes", #sim == 22, #sim)
check("simulatorResponse carries payload version 5", sim[1] == 5, sim[1])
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

-- version 4, throws 60/50/40, gyro 50/55/60,
-- iterm 10/20/30, status 0x03.
local REPLY = {
  4,
  60, 50, 40,
  50, 55, 60,
  10, 20, 30,
  0x03,
}
check("fixture is 11 bytes", #REPLY == 11, #REPLY)

local data = codec.decode(copy(REPLY))
check("decodes version", data.version == 4, data.version)
check("decodes roll/pitch/yaw throw",
  data.roll_throw == 60 and data.pitch_throw == 50 and data.yaw_throw == 40)
check("decodes roll/pitch/yaw gyro_authority",
  data.roll_gyro_authority == 50 and data.pitch_gyro_authority == 55 and data.yaw_gyro_authority == 60)
check("decodes roll/pitch/yaw iterm_stick_limit",
  data.roll_iterm_stick_limit == 10 and data.pitch_iterm_stick_limit == 20 and data.yaw_iterm_stick_limit == 30)
check("decodes status flags", data.status == 0x03, data.status)
check("validReply accepts the fixture", codec.validReply(data) == true)

local payload = codec.encode(data)
check("encode gives exactly 9 bytes", #payload == 9, #payload)
local same = #payload == 9
for i = 1, 9 do same = same and payload[i] == REPLY[i + 1] end
check("encode is the reply without version or status", same,
  table.concat(payload, ","))
check("empty encode still gives 9 bytes", #codec.encode({}) == 9, #codec.encode({}))

-- Version 5 appends the DAMPED lock (strength, leak, deadband, relax) after
-- the status, and the write appends the same 4 bytes after the 9 settings.
local V5_REPLY = copy(REPLY)
V5_REPLY[1] = 5
V5_REPLY[12], V5_REPLY[13], V5_REPLY[14], V5_REPLY[15] = 40, 30, 5, 20
local v5Data = codec.decode(copy(V5_REPLY))
check("version 5 reply is accepted", codec.validReply(v5Data) == true)
check("version 5 reply carries the DAMPED lock", v5Data.has_lock == true
  and v5Data.damped_lock_strength == 40 and v5Data.damped_lock_leak_time == 30
  and v5Data.damped_lock_deadband == 5 and v5Data.damped_lock_relax_time == 20)
check("version 5 keeps the status byte before the lock", v5Data.status == 0x03, v5Data.status)
local v5Payload = codec.encode(v5Data)
local v5Same = #v5Payload == 13
for i = 1, 9 do v5Same = v5Same and v5Payload[i] == REPLY[i + 1] end
for i = 10, 13 do v5Same = v5Same and v5Payload[i] == V5_REPLY[i + 2] end
check("version 5 encode gives the 9 settings then the 4 lock bytes (13)", v5Same,
  table.concat(v5Payload, ","))
-- Newer firmware adds the per-axis rate mode as a 16th byte, still version 5.
local RATE_MODE_REPLY = copy(V5_REPLY)
RATE_MODE_REPLY[16] = 5
local rateModeData = codec.decode(copy(RATE_MODE_REPLY))
check("a version 5 reply with more bytes is accepted", codec.validReply(rateModeData) == true
  and rateModeData.damped_lock_relax_time == 20)
check("its write stays 13 bytes, which keeps the rate mode", #codec.encode(rateModeData) == 13)
-- Newer still: damped_stick_rate, U16 x3 after the rate mode.
local STICK_RATE_REPLY = copy(RATE_MODE_REPLY)
for _, byte in ipairs({0x20, 0x03, 0x04, 0x01, 0, 0}) do STICK_RATE_REPLY[#STICK_RATE_REPLY + 1] = byte end
local stickRateData = codec.decode(copy(STICK_RATE_REPLY))
check("a 22-byte reply carries the stick rates", codec.validReply(stickRateData) == true
  and stickRateData.has_stick_rate == true and stickRateData.roll_stick_rate == 800
  and stickRateData.pitch_stick_rate == 260 and stickRateData.yaw_stick_rate == 0)
local stickRatePayload = codec.encode(stickRateData)
local stickRateSame = #stickRatePayload == 20
for i = 1, 20 do stickRateSame = stickRateSame and stickRatePayload[i] == STICK_RATE_REPLY[i <= 9 and i + 1 or i + 2] end
check("its write is 20 bytes and keeps the rate mode", stickRateSame, table.concat(stickRatePayload, ","))
check("older replies have no stick rate",
  not rateModeData.has_stick_rate and not v5Data.has_stick_rate and not data.has_stick_rate)
check("version 4 reply has no DAMPED lock", data.has_lock == false)
local shortV5 = {}
for i = 1, 14 do shortV5[i] = V5_REPLY[i] end
check("validReply refuses a 14-byte version 5 reply", codec.validReply(codec.decode(shortV5)) == false)
check("configKeys ignores the DAMPED lock",
  select(2, codec.configKeys(v5Data)) == select(2, codec.configKeys(data)))

-- ---------------------------------------------------------------------------
print("case 3: short and wrong-version replies are refused")

local short = {}
for i = 1, 10 do short[i] = REPLY[i] end
local shortData = codec.decode(copy(short))
check("10-byte reply is marked incomplete", shortData.complete == false)
check("validReply refuses a 10-byte reply", codec.validReply(shortData) == false)

local wrongVersion = copy(REPLY)
wrongVersion[1] = 2
check("validReply refuses payload version 2", codec.validReply(codec.decode(wrongVersion)) == false)
check("validReply refuses nil", codec.validReply(nil) == false)

-- Payload version 3 (firmware built before rate_default was removed) is
-- still accepted: the legacy byte is ignored and saving forces DAMPED.
local LEGACY_REPLY = {
  3,
  1,              -- legacy rate_default, ignored
  60, 50, 40,
  50, 55, 60,
  10, 20, 30,
  0x03,
}
check("legacy fixture is 12 bytes", #LEGACY_REPLY == 12, #LEGACY_REPLY)
local legacyData = codec.decode(copy(LEGACY_REPLY))
check("legacy reply is accepted", codec.validReply(legacyData) == true)
check("legacy reply carries the same settings",
  legacyData.roll_throw == 60 and legacyData.pitch_throw == 50 and legacyData.yaw_throw == 40
  and legacyData.roll_gyro_authority == 50 and legacyData.yaw_iterm_stick_limit == 30
  and legacyData.status == 0x03)
local legacyPayload = codec.encode(legacyData)
check("legacy encode gives exactly 10 bytes with rate_default forced off",
  #legacyPayload == 10 and legacyPayload[1] == 0,
  table.concat(legacyPayload, ","))
local legacySame = #legacyPayload == 10
for i = 1, 9 do legacySame = legacySame and legacyPayload[i + 1] == REPLY[i + 1] end
check("legacy encode carries the same 9 settings", legacySame)

local shortLegacy = {}
for i = 1, 11 do shortLegacy[i] = LEGACY_REPLY[i] end
local shortLegacyData = codec.decode(copy(shortLegacy))
check("11-byte legacy reply is marked incomplete", shortLegacyData.complete == false)
check("validReply refuses an 11-byte legacy reply", codec.validReply(shortLegacyData) == false)

-- ---------------------------------------------------------------------------
print("case 4: pages, menu rows and field ranges")

local ratesPage = readFile(SUITE .. "/app/pages/rates.lua")
local baseModePage = readFile(SUITE .. "/app/pages/axis_feel.lua")
local menuData = readFile(SUITE .. "/app/menu_data.lua")

check("Rates page uses the base-mode, rc-tuning and mode-range codecs",
  contains(ratesPage, "lib/msp_base_mode_config.lua")
  and contains(ratesPage, "lib/msp_rc_tuning.lua")
  and contains(ratesPage, "lib/msp_mode_ranges.lua"))
check("Rates page is rate-profile scoped",
  contains(ratesPage, 'profileField = "rateProfile"'))
check("Rates page validates the base-mode reply",
  contains(ratesPage, "validate = baseModeConfig.validReply"))
check("Rates page is armed-gated", contains(ratesPage, "isMspPage = true"))
check("Axis Feel page uses the base-mode codec",
  contains(baseModePage, "lib/msp_base_mode_config.lua"))
check("Axis Feel page is PID-profile scoped",
  contains(baseModePage, 'profileField = "pidProfile"'))
check("Axis Feel page validates the reply", contains(baseModePage, "validateRead = baseModeConfig.validReply"))
check("Axis Feel page is armed-gated", contains(baseModePage, "isMspPage = true"))

for _, key in ipairs({
  "roll_throw", "pitch_throw", "yaw_throw",
}) do
  local suffix = key:gsub("^roll_", ""):gsub("^pitch_", ""):gsub("^yaw_", "")
  check("Rates page builds " .. key, contains(ratesPage, '"_' .. suffix .. '"'))
end
check("Rates page has no throw_expo row", not contains(ratesPage, "throw_expo"))
check("Rates page edits Rate in deg/s through rate_curve_scale",
  contains(ratesPage, "rateCurveScale.toDisplayInt")
  and contains(ratesPage, "rateCurveScale.fromDisplayInt"))
check("Rates page has no separate read-only full-stick row",
  not contains(ratesPage, "full_stick_fmt"))
check("Rates page hides the Rate row when RATE is not in use",
  contains(ratesPage, "rateInUse") and contains(ratesPage, "modeRanges.rateInUse"))
check("Axis Feel page has no rate_default row",
  not contains(baseModePage, '"rate_default"'))
check("Axis Feel page exposes gyro_authority per axis",
  contains(baseModePage, '"_gyro_authority"') and contains(baseModePage, "gyroColumns"))
check("Axis Feel page exposes the stick rate per axis",
  contains(baseModePage, '"_stick_rate"') and contains(baseModePage, "stickRateColumns"))
check("Axis Feel page exposes iterm_stick_limit per axis",
  contains(baseModePage, '"_iterm_stick_limit"') and contains(baseModePage, "itermColumns"))
for _, axis in ipairs({"roll", "pitch", "yaw"}) do
  check("Axis Feel page has an " .. axis .. " column",
    contains(baseModePage, 'axis = "' .. axis .. '"'))
end

local ratesRow = menuData and menuData:match("[^\n]*app/pages/rates%.lua[^\n]*")
local baseRow = menuData and menuData:match("[^\n]*app/pages/axis_feel%.lua[^\n]*")
local throwsRow = menuData and menuData:match("[^\n]*app/pages/throws%.lua[^\n]*")
check("Rates menu row present", ratesRow ~= nil)
check("Axis Feel menu row present", baseRow ~= nil)
check("Throws page and menu row are gone", throwsRow == nil
  and readFile(SUITE .. "/app/pages/throws.lua") == nil)
for label, row in pairs({rates = ratesRow, axis_feel = baseRow}) do
  if row then
    local icon = row:match('icon%s*=%s*"([^"]+)"')
    check(label .. " menu icon exists", icon ~= nil and readFile(SUITE .. "/" .. icon) ~= nil, icon)
  end
end

-- Same rateInUse rule as the Configurator's Rates tab.
check("rateInUse false when DAMPED is default and RATE has no range",
  modeRanges.rateInUse({status = 0}, {ranges = {}, extras = {}}) == false)
check("rateInUse true when RATE is currently flown (status bit 0)",
  modeRanges.rateInUse({status = 1}, nil) == true)
local activeRate = {
  ranges = {{id = 66, auxChannelIndex = 2, range = {start = 1700, ["end"] = 2100}}},
  extras = {{id = 66, modeLogic = 0, linkedTo = 0}},
}
local emptyRate = {
  ranges = {{id = 66, auxChannelIndex = 2, range = {start = 900, ["end"] = 900}}},
  extras = {{id = 66, modeLogic = 0, linkedTo = 0}},
}
local linkedRate = {
  ranges = {{id = 66, auxChannelIndex = 2, range = {start = 900, ["end"] = 900}}},
  extras = {{id = 66, modeLogic = 0, linkedTo = 12}},
}
local wrongLink = {
  ranges = {{id = 66, auxChannelIndex = 2, range = {start = 900, ["end"] = 900}}},
  extras = {{id = 1, modeLogic = 0, linkedTo = 12}},
}
check("rateInUse true with a configured RATE range",
  modeRanges.rateInUse({status = 0}, activeRate) == true)
check("rateInUse false for an empty RATE range",
  modeRanges.rateInUse({status = 0}, emptyRate) == false)
check("rateInUse true for a linked RATE range",
  modeRanges.rateInUse({status = 0}, linkedRate) == true)
check("rateInUse ignores a link whose extra id does not match",
  modeRanges.rateInUse({status = 0}, wrongLink) == false)
check("rateInUse true when base mode is unavailable",
  modeRanges.rateInUse(nil, nil) == true)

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
check("English locale has Base Mode and Rates sections",
  contains(enI18n, '"base_mode"') and contains(enI18n, '"rates"'))
check("English locale has no removed rate_default label",
  not contains(enI18n, '"rate_default"'))
check("English Rate row label is in deg/s",
  contains(enI18n, '"english": "Rate °/s (RATE)"'))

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
  throwKey == 617150, throwKey)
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
