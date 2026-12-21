-- Schema + message-builders for MSP2_WING_BASE_MODE_CONFIG /
-- MSP2_WING_SET_BASE_MODE_CONFIG (cmd 0x5F3E read / 0x5F3F write).
--
-- The read reply is payload version 2 followed by the base-mode settings:
-- rate_default, the current rate profile's stick_throw and throw_expo for
-- roll/pitch/yaw, the current PID profile's gyro_authority and
-- iterm_stick_limit for roll/pitch/yaw, then read-only status flags --
-- 15 bytes in all.
--
-- The write is the same settings without the version byte or status in the
-- same order: exactly 13 bytes. The firmware clamps values and applies them
-- immediately. While armed the firmware refuses the write (MSP error).
--
-- Field order verified against wingflight-firmware's src/main/msp/msp.c
-- (MSP2_WING_BASE_MODE_CONFIG / MSP2_WING_SET_BASE_MODE_CONFIG).

if package.loaded["wfsuite.lib.msp_base_mode_config"] then
  return package.loaded["wfsuite.lib.msp_base_mode_config"]
end

local requireModule = package.loaded["wfsuite.lib.require"] or assert(loadfile("lib/require.lua"))()
local mspcodec = requireModule("lib/mspcodec.lua")

local READ_COMMAND = 0x5F3E
local WRITE_COMMAND = 0x5F3F
local PAYLOAD_VERSION = 2
local VALID_REPLY_BYTES = 15

-- {name, wireType}, in exact wire order for the 13-byte write.
local FIELDS = {
  {"rate_default", "U8"},
  {"roll_throw", "U8"}, {"pitch_throw", "U8"}, {"yaw_throw", "U8"},
  {"roll_throw_expo", "U8"}, {"pitch_throw_expo", "U8"}, {"yaw_throw_expo", "U8"},
  {"roll_gyro_authority", "U8"}, {"pitch_gyro_authority", "U8"}, {"yaw_gyro_authority", "U8"},
  {"roll_iterm_stick_limit", "U8"}, {"pitch_iterm_stick_limit", "U8"}, {"yaw_iterm_stick_limit", "U8"},
}

-- Firmware reset defaults (pg/base_mode.c, pg/pid.c, pg/rates.c).
local SIMULATOR_RESPONSE = {
  2,      -- payload version
  0,      -- rate_default (DAMPED by default)
  41, 33, 30,     -- roll/pitch/yaw throw
  30, 30, 30,     -- roll/pitch/yaw throw_expo
  40, 40, 40,     -- roll/pitch/yaw gyro_authority
  0, 0, 0,        -- roll/pitch/yaw iterm_stick_limit
  0,      -- status flags
}

-- Per-field {min, max, default, suffix}, used by field_layout for the
-- numeric fields on the Throws and Base Mode pages.
local FIELD_META = {
  rate_default = {min = 0, max = 1, default = 0},

  roll_throw = {min = 10, max = 100, default = 41, suffix = "%"},
  pitch_throw = {min = 10, max = 100, default = 33, suffix = "%"},
  yaw_throw = {min = 10, max = 100, default = 30, suffix = "%"},
  roll_throw_expo = {min = 0, max = 100, default = 30, suffix = "%"},
  pitch_throw_expo = {min = 0, max = 100, default = 30, suffix = "%"},
  yaw_throw_expo = {min = 0, max = 100, default = 30, suffix = "%"},

  roll_gyro_authority = {min = 5, max = 100, default = 40, suffix = "%"},
  pitch_gyro_authority = {min = 5, max = 100, default = 40, suffix = "%"},
  yaw_gyro_authority = {min = 5, max = 100, default = 40, suffix = "%"},
  roll_iterm_stick_limit = {min = 0, max = 100, default = 0, suffix = "%"},
  pitch_iterm_stick_limit = {min = 0, max = 100, default = 0, suffix = "%"},
  yaw_iterm_stick_limit = {min = 0, max = 100, default = 0, suffix = "%"},
}

local msp_base_mode_config = {
  READ_COMMAND = READ_COMMAND,
  WRITE_COMMAND = WRITE_COMMAND,
  PAYLOAD_VERSION = PAYLOAD_VERSION,
  VALID_REPLY_BYTES = VALID_REPLY_BYTES,
  FIELDS = FIELDS,
  FIELD_META = FIELD_META,
}

function msp_base_mode_config.validReply(data)
  return data ~= nil and data.version == PAYLOAD_VERSION and data.complete == true
end

function msp_base_mode_config.decode(buf)
  buf.offset = 1
  local data = {version = mspcodec.readU8(buf)}
  for i = 1, #FIELDS do
    local name, wireType = FIELDS[i][1], FIELDS[i][2]
    if wireType == "S8" then
      data[name] = mspcodec.readS8(buf)
    else
      data[name] = mspcodec.readU8(buf)
    end
  end
  data.status = mspcodec.readU8(buf)
  data.complete = #buf >= VALID_REPLY_BYTES
  return data
end

-- The firmware hashes throwConfig_t and pidAxisConfig_t into its tune identity,
-- so changing either restarts its statistics. Encode those settings into two
-- integers (base 101) so the radio can compare saved flights. Returns nil when
-- the reply is not a complete version 2.
function msp_base_mode_config.configKeys(data)
  if not msp_base_mode_config.validReply(data) then return nil, nil end
  local function code(values)
    local v = 0
    for i = 1, #values do v = v * 101 + (values[i] or 0) end
    return v
  end
  return code({data.roll_throw, data.pitch_throw, data.yaw_throw,
    data.roll_throw_expo, data.pitch_throw_expo, data.yaw_throw_expo}),
    code({data.roll_gyro_authority, data.pitch_gyro_authority, data.yaw_gyro_authority,
      data.roll_iterm_stick_limit, data.pitch_iterm_stick_limit, data.yaw_iterm_stick_limit})
end

function msp_base_mode_config.encode(data)
  local payload = {}
  for i = 1, #FIELDS do
    local name, wireType = FIELDS[i][1], FIELDS[i][2]
    local value = data[name] or 0
    if wireType == "S8" then
      mspcodec.writeS8(payload, value)
    else
      mspcodec.writeU8(payload, value)
    end
  end
  return payload
end

function msp_base_mode_config.buildReadMessage(onData, onError)
  return {
    command = READ_COMMAND,
    processReply = function(_, buf)
      onData(msp_base_mode_config.decode(buf))
    end,
    errorHandler = onError,
    simulatorResponse = SIMULATOR_RESPONSE,
  }
end

function msp_base_mode_config.buildWriteMessage(data, onWritten, onError)
  return {
    command = WRITE_COMMAND,
    payload = msp_base_mode_config.encode(data),
    isWrite = true,
    processReply = function()
      if onWritten then onWritten() end
    end,
    errorHandler = onError,
    simulatorResponse = {},
  }
end

package.loaded["wfsuite.lib.msp_base_mode_config"] = msp_base_mode_config
return msp_base_mode_config
