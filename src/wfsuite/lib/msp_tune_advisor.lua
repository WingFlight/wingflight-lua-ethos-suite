-- Schema + message-builders for wingflight-firmware's tune advisor
-- statistics: MSP2_WING_TUNE_ADVISOR (cmd 0x5F18, read) and
-- MSP2_WING_TUNE_ADVISOR_CLEAR (cmd 0x5F19, write, empty payload). An FC
-- without them answers with an error, which the page reports as "needs
-- newer firmware".
--
-- One axis per request: the request payload is U8 axis (0 roll, 1 pitch,
-- 2 yaw). The reply is 41 bytes, within one CRSF frame.
--
-- Wire layout verified against wingflight-firmware's own serializer
-- (src/main/msp/msp.c, MSP2_WING_TUNE_ADVISOR case), payload version 3:
--   U8 version, U8 flags (bits 0-1 axis, bit 2 collecting), U16 seconds of
--   DAMPED flight, then:
--     U16 hash of every setting that acts on this axis, U16 P, U16 D,
--     U8 gyro_authority %, U16 damped_stick_rate deg/s (the tune measured)
--     U16 turnCount, U16 turnRate (deg/s at full stick), S8 turnCorr x100,
--     U8 turnLagMs, U8 stickLoss x100
--     U16 releases, U16 bigRebounds, U16 cappedStops, U8 meanRebound x100,
--     U8 meanCounter x100
--     3 x {U16 steady, U16 wobble} samples (100 Hz) by throttle <30%,
--     30-60%, 60%+, U8 wobbleHz x10
-- Scaled values are decoded to plain numbers here; the firmware saturates
-- each at its byte's range. Counts saturate at 65535.
--
-- Versions 1 and 2 (firmware up to 0.0.47) measured RATE, which is removed:
-- they are refused like any other layout this suite does not know.
-- See src/main/flight/tune_advisor.c for what each value measures.
--
-- Self-caches via package.loaded (same mechanism lib/bus.lua uses).
if package.loaded["wfsuite.lib.msp_tune_advisor"] then
  return package.loaded["wfsuite.lib.msp_tune_advisor"]
end

local requireModule = package.loaded["wfsuite.lib.require"] or assert(loadfile("lib/require.lua"))()
local mspcodec = requireModule("lib/mspcodec.lua")

local READ_COMMAND = 0x5F18
local CLEAR_COMMAND = 0x5F19
local AXIS_COUNT = 3
local BAND_COUNT = 3

local msp_tune_advisor = {
  READ_COMMAND = READ_COMMAND,
  CLEAR_COMMAND = CLEAR_COMMAND,
  AXIS_COUNT = AXIS_COUNT,
}

-- Simulator fixture, one reply per axis: roll with a bounce after stops and a
-- gyro that takes stick, pitch with a wobble at high throttle, yaw with too
-- little data. The tune is the other fixtures' (lib/msp_pid_tuning.lua,
-- lib/msp_base_mode_config.lua), so the Tune Advisor's Apply finds the FC
-- still on the tune that was flown.
local SIM_AXES = {
  {hash = 4660, p = 105, d = 0, authority = 40, stickRate = 0,
   turn = {2491, 312, 0.97, 90}, loss = 0.31, rel = {35, 18, 0, 0.15, 0.06},
   wob = {{1210, 0}, {2630, 0}, {840, 0}}, hz = 0},
  {hash = 4661, p = 105, d = 0, authority = 40, stickRate = 0,
   turn = {1172, 190, 0.78, 70}, loss = 0.24, rel = {14, 2, 0, 0.09, 0.05},
   wob = {{1100, 0}, {2400, 60}, {900, 420}}, hz = 5.2},
  {hash = 4662, p = 190, d = 0, authority = 40, stickRate = 0,
   turn = {404, 60, 0.84, 250}, loss = 0.18, rel = {0, 0, 0, 0, 0},
   wob = {{1300, 0}, {2900, 0}, {950, 0}}, hz = 0},
}

local PAYLOAD_VERSION = 3
local REPLY_LENGTH = 41
local FLOWN_LENGTH = 6
local FRACTION_SCALE = 100   -- turnCorr (S8), stickLoss, meanRebound, meanCounter
local HZ_SCALE = 10          -- wobbleHz

local function scaled(v, scale, lo, hi)
  local n = math.floor(v * scale + 0.5)
  if n < lo then return lo end
  if n > hi then return hi end
  return n
end

local function buildSimulatorResponse(axis)
  local buf = {}
  local a = SIM_AXES[axis]
  local function u8(v, scale) mspcodec.writeU8(buf, scaled(v, scale, 0, 255)) end
  local function u16(v) mspcodec.writeU16(buf, v) end
  mspcodec.writeU8(buf, PAYLOAD_VERSION)
  mspcodec.writeU8(buf, axis - 1)    -- not collecting
  u16(147)
  u16(a.hash)
  u16(a.p)
  u16(a.d)
  mspcodec.writeU8(buf, a.authority)
  u16(a.stickRate)
  u16(a.turn[1])
  u16(a.turn[2])
  mspcodec.writeS8(buf, scaled(a.turn[3], FRACTION_SCALE, -128, 127))
  mspcodec.writeU8(buf, a.turn[4])
  u8(a.loss, FRACTION_SCALE)
  for i = 1, 3 do u16(a.rel[i]) end
  u8(a.rel[4], FRACTION_SCALE)
  u8(a.rel[5], FRACTION_SCALE)
  for i = 1, BAND_COUNT do u16(a.wob[i][1]); u16(a.wob[i][2]) end
  u8(a.hz, HZ_SCALE)
  return buf
end

local function readScaled(buf, scale)
  return (mspcodec.readU8(buf) or 0) / scale
end

local function readU16(buf) return mspcodec.readU16(buf) or 0 end

local function decodeAxis(buf)
  local version = mspcodec.readU8(buf)
  local flags = mspcodec.readU8(buf) or 0
  local data = {
    version = version,
    collecting = (flags // 4) % 2 == 1,
    seconds = readU16(buf),
    axis = flags % 4 + 1,
  }
  local a = {}
  a.hash = readU16(buf)
  a.P = readU16(buf)
  a.D = readU16(buf)
  a.authority = mspcodec.readU8(buf) or 0
  a.stickRate = readU16(buf)
  a.turnCount = readU16(buf)
  a.turnRate = readU16(buf)
  a.turnCorr = (mspcodec.readS8(buf) or 0) / FRACTION_SCALE
  a.turnLagMs = mspcodec.readU8(buf) or 0
  a.stickLoss = readScaled(buf, FRACTION_SCALE)
  a.releases = readU16(buf)
  a.bigRebounds = readU16(buf)
  a.cappedStops = readU16(buf)
  a.meanRebound = readScaled(buf, FRACTION_SCALE)
  a.meanCounter = readScaled(buf, FRACTION_SCALE)
  a.wobBands = {}
  for i = 1, BAND_COUNT do
    a.wobBands[i] = {steady = readU16(buf), wobble = readU16(buf)}
  end
  a.wobbleHz = readScaled(buf, HZ_SCALE)
  data.a = a
  return data
end

-- Asked for axis 3, the FC says what the statistics were measured on instead
-- (buildFlownMessage): 6 bytes, U8 version, U8 flags (axis bits 3), U16
-- seconds, U8 PID profile, U8 rate profile (from 1). It keeps a flight through
-- a profile switch, so these need not be the active ones.
--
-- Returns {seconds, pidProfile, rateProfile}, or nil when the reply is not
-- that one (a late axis reply, another layout).
function msp_tune_advisor.decodeFlown(buf)
  if type(buf) ~= "table" or #buf ~= FLOWN_LENGTH or buf[1] ~= PAYLOAD_VERSION or buf[2] % 4 ~= AXIS_COUNT then
    return nil
  end
  return {seconds = buf[3] + buf[4] * 256, pidProfile = buf[5], rateProfile = buf[6]}
end

local SIM_FLOWN = {PAYLOAD_VERSION, AXIS_COUNT, 147, 0, 1, 1}

-- onError(true): the firmware cannot tell
function msp_tune_advisor.buildFlownMessage(onData, onError)
  return {
    command = READ_COMMAND,
    payload = {AXIS_COUNT},
    processReply = function(_, buf)
      local data = msp_tune_advisor.decodeFlown(buf)
      if data then onData(data) else onError("not the profiles flown") end
    end,
    errorHandler = onError,
    maxRetries = 2,
    simulatorResponse = SIM_FLOWN,
  }
end

-- Returns {version, collecting, seconds, axis (1-3), a = {per-axis fields}},
-- or nil, a reason, and true when the reply was REFUSED rather than lost.
-- A reply of another version or length is
-- refused, not decoded: a reworded record would otherwise come out as
-- plausible numbers, and tune_history saves them.
--
-- The third value is what separates the two reasons a caller can do nothing about differently.
-- `true` from the transport means the firmware has no tune advisor at all; a refusal means it has
-- one and answered, in a layout this suite does not know. Both are deterministic -- asking again
-- cannot change either -- so a caller retries neither. The reason text stays a string, so a log
-- line and a pilot-facing message can name what came back.
function msp_tune_advisor.decode(buf)
  if buf[1] ~= PAYLOAD_VERSION then
    return nil, "tune advisor payload version " .. tostring(buf[1]) .. ", expected " .. PAYLOAD_VERSION, true
  end
  if #buf ~= REPLY_LENGTH then
    return nil, "tune advisor reply is " .. #buf .. " bytes, expected " .. REPLY_LENGTH, true
  end

  buf.offset = 1
  return decodeAxis(buf)
end

local simulatorResponses = {}

-- axis: 1 roll, 2 pitch, 3 yaw
function msp_tune_advisor.buildReadMessage(axis, onData, onError)
  simulatorResponses[axis] = simulatorResponses[axis] or buildSimulatorResponse(axis)
  return {
    command = READ_COMMAND,
    payload = {axis - 1},
    processReply = function(_, buf)
      local data, reason, refused = msp_tune_advisor.decode(buf)
      if not data then
        -- A late answer to buildFlownMessage is not another layout: asked again
        if msp_tune_advisor.decodeFlown(buf) then refused = nil end
        -- `errorHandler` below answers an MSP error reply with `reason` alone, so a caller
        -- that tests the third value sees nil there and can still tell the two apart.
        if onError then onError(reason, refused) end
        return
      end
      onData(data)
    end,
    errorHandler = onError,
    -- Three sends, not the queue's six: the queue holds every other request
    -- while this one is out, and a long reply over S.Port or FBUS is the
    -- one most often lost. tasks/tune_history.lua asks again later anyway.
    maxRetries = 2,
    simulatorResponse = simulatorResponses[axis],
  }
end

function msp_tune_advisor.buildClearMessage(onDone, onError)
  return {
    command = CLEAR_COMMAND,
    payload = {},
    isWrite = true,
    processReply = function()
      if onDone then onDone() end
    end,
    errorHandler = onError,
    simulatorResponse = {},
  }
end

package.loaded["wfsuite.lib.msp_tune_advisor"] = msp_tune_advisor
return msp_tune_advisor
