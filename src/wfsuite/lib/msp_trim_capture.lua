-- Codec/message-builders for wingflight-firmware's Trim Capture ground save:
-- MSP2_WING_TRIM_CAPTURE (read, 0x5F40) and MSP2_WING_SET_TRIM_CAPTURE
-- (0x5F41).
--
-- Wire shape verified against wingflight-firmware src/main/msp/msp.c and
-- msp_protocol.h. Read reply: U8 payload version (2), U8 state
-- (trimCaptureState_e: 0 idle, 1 capturing, 2 captured, 3 refused), U8 flags
-- (bit 0 the CAPTURED shown is a ground save, bit 1 an in-flight capture is in
-- use instead of the saved trim), S16 x3 saved trim, S16 x3 trim in use now
-- (us from rc_center, roll/pitch/yaw), then from payload version 2 U8 reason
-- the last request was refused or ended without a trim (trimCaptureReason_e,
-- REASON below; nil from version 1 firmware). A capture whose trimmed position
-- is more than 30% of stick travel from centre is refused (REFUSED, reason
-- TOO_FAR; System Status bit 30) and the previous trim is kept. Set: U8
-- action, 1 starts a ground save (sticks still for 1 s, result in the read
-- above), 2 clears the saved trim. Both reply with an MSP error while armed;
-- a save also without receiver signal, in failsafe, with the CLI open or while
-- a capture runs.

if package.loaded["wfsuite.lib.msp_trim_capture"] then
  return package.loaded["wfsuite.lib.msp_trim_capture"]
end

local requireModule = package.loaded["wfsuite.lib.require"] or assert(loadfile("lib/require.lua"))()
local mspcodec = requireModule("lib/mspcodec.lua")

local COMMAND_READ = 0x5F40
local COMMAND_SET = 0x5F41
local ACTION_SAVE = 1
local ACTION_CLEAR = 2

local STATE = {
  IDLE = 0,
  CAPTURING = 1,
  CAPTURED = 2,
  REFUSED = 3,
}

-- wingflight-firmware flight/trim_capture.h trimCaptureReason_e.
local REASON = {
  NONE = 0,
  NOT_STILL = 1,
  TOO_FAR = 2,
  SWITCH_RELEASED = 3,
  ARMED = 4,
  DISARMED = 5,
  NOT_AIRBORNE = 6,
  NO_LINK = 7,
  FAILSAFE = 8,
  MODE = 9,
  CLI = 10,
  CONFIGURATOR = 11,
  REVERSE = 12,
  MOVING = 13,
}

-- Saved trim -12/+8/0 us, in use, nothing being reported.
local SIMULATOR_RESPONSE_READ = {
  2, STATE.IDLE, 0,
  0xF4, 0xFF, 0x08, 0x00, 0x00, 0x00,
  0xF4, 0xFF, 0x08, 0x00, 0x00, 0x00,
  REASON.NONE,
}

local msp_trim_capture = {
  COMMAND_READ = COMMAND_READ,
  COMMAND_SET = COMMAND_SET,
  ACTION_SAVE = ACTION_SAVE,
  ACTION_CLEAR = ACTION_CLEAR,
  STATE = STATE,
  REASON = REASON,
}

function msp_trim_capture.decode(buf)
  buf.offset = 1
  local data = {
    version = mspcodec.readU8(buf),
    state = mspcodec.readU8(buf),
  }
  local flags = mspcodec.readU8(buf) or 0
  data.groundSave = flags % 2 == 1
  data.flightActive = math.floor(flags / 2) % 2 == 1
  data.savedRoll = mspcodec.readS16(buf)
  data.savedPitch = mspcodec.readS16(buf)
  data.savedYaw = mspcodec.readS16(buf)
  data.inUseRoll = mspcodec.readS16(buf)
  data.inUsePitch = mspcodec.readS16(buf)
  data.inUseYaw = mspcodec.readS16(buf)
  if data.version >= 2 and #buf >= 16 then
    data.reason = mspcodec.readU8(buf)
  end
  return data
end

function msp_trim_capture.buildReadMessage(onData, onError)
  return {
    command = COMMAND_READ,
    processReply = function(_, buf)
      if onData then onData(msp_trim_capture.decode(buf)) end
    end,
    errorHandler = onError,
    simulatorResponse = SIMULATOR_RESPONSE_READ,
  }
end

local function buildActionMessage(action, onDone, onError)
  return {
    command = COMMAND_SET,
    payload = {action},
    isWrite = true,
    processReply = function()
      if onDone then onDone() end
    end,
    errorHandler = onError,
    simulatorResponse = {},
  }
end

function msp_trim_capture.buildSaveMessage(onDone, onError)
  return buildActionMessage(ACTION_SAVE, onDone, onError)
end

function msp_trim_capture.buildClearMessage(onDone, onError)
  return buildActionMessage(ACTION_CLEAR, onDone, onError)
end

package.loaded["wfsuite.lib.msp_trim_capture"] = msp_trim_capture
return msp_trim_capture
