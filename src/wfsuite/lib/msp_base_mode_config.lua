-- Schema + message-builders for MSP2_WING_BASE_MODE_CONFIG /
-- MSP2_WING_SET_BASE_MODE_CONFIG (cmd 0x5F3E read / 0x5F3F write).
--
-- The read reply is payload version 5 followed by the base-mode settings:
-- the current rate profile's stick_throw for roll/pitch/yaw, the current PID
-- profile's gyro_authority and iterm_stick_limit for roll/pitch/yaw, the
-- read-only status flags, then the current PID profile's DAMPED lock
-- (LOCK_FIELDS: strength %, 0 = off; leak_time 0.1 s; deadband %;
-- relax_time 10 ms) -- 15 bytes in all. The throws share the axis expo from
-- MSP_RC_TUNING.
--
-- Newer firmware, still version 5, adds the per-axis rate mode (U8 bits; 0,
-- and ignored on a write, since RATE was removed) and,
-- newer still, damped_stick_rate for roll/pitch/yaw (U16, deg/s, 0 = off) of
-- the PID profile: 22 bytes, `has_stick_rate` true. The write then takes 20
-- bytes, so the rate mode is kept as read and sent back with them.
--
-- Version 4 firmware has no DAMPED lock: 11 bytes, `has_lock` false.
--
-- Firmware built before payload version 4 replies version 3, which still
-- carries the removed rate_default byte after the version -- 12 bytes in
-- all. It is decoded for compatibility and written back as 0 (DAMPED), so
-- saving a legacy board migrates it to DAMPED.
--
-- The write is the same settings without the version byte or status in the
-- same order: exactly 13 bytes for version 5 firmware, 9 for version 4
-- (no DAMPED lock), or 10 with the legacy rate_default byte for version 3
-- firmware. The lock bytes are only sent when the reply was version 5. The firmware clamps values and applies them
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
local PAYLOAD_VERSION = 5
local V4_PAYLOAD_VERSION = 4
local LEGACY_PAYLOAD_VERSION = 3
local VALID_REPLY_BYTES = 15
local STICK_RATE_REPLY_BYTES = 22
local V4_VALID_REPLY_BYTES = 11
local LEGACY_VALID_REPLY_BYTES = 12

-- {name, wireType}, in exact wire order for the 9-byte write.
local FIELDS = {
  {"roll_throw", "U8"}, {"pitch_throw", "U8"}, {"yaw_throw", "U8"},
  {"roll_gyro_authority", "U8"}, {"pitch_gyro_authority", "U8"}, {"yaw_gyro_authority", "U8"},
  {"roll_iterm_stick_limit", "U8"}, {"pitch_iterm_stick_limit", "U8"}, {"yaw_iterm_stick_limit", "U8"},
}

-- DAMPED lock (version 5), after the status byte on the read and after the
-- 9 FIELDS on the write.
local LOCK_FIELDS = {
  "damped_lock_strength", "damped_lock_leak_time", "damped_lock_deadband", "damped_lock_relax_time",
}

local STICK_RATE_FIELDS = {"roll_stick_rate", "pitch_stick_rate", "yaw_stick_rate"}

-- Firmware reset defaults (pg/pid.c, pg/rates.c).
local SIMULATOR_RESPONSE = {
  5,      -- payload version
  41, 33, 30,     -- roll/pitch/yaw throw
  40, 40, 40,     -- roll/pitch/yaw gyro_authority
  0, 0, 0,        -- roll/pitch/yaw iterm_stick_limit
  0,      -- status flags
  0,      -- damped_lock_strength (off)
  30,     -- damped_lock_leak_time (3.0 s)
  5,      -- damped_lock_deadband
  20,     -- damped_lock_relax_time (0.20 s)
  0,      -- rate mode (unused since RATE was removed)
  0, 0, 0, 0, 0, 0, -- roll/pitch/yaw damped_stick_rate (off)
}

-- Per-field {min, max, default, suffix}, used by field_layout for the
-- numeric fields on the Rates and Axis Feel pages.
local FIELD_META = {
  roll_throw = {min = 10, max = 100, default = 41, suffix = "%"},
  pitch_throw = {min = 10, max = 100, default = 33, suffix = "%"},
  yaw_throw = {min = 10, max = 100, default = 30, suffix = "%"},

  roll_gyro_authority = {min = 5, max = 100, default = 40, suffix = "%"},
  pitch_gyro_authority = {min = 5, max = 100, default = 40, suffix = "%"},
  yaw_gyro_authority = {min = 5, max = 100, default = 40, suffix = "%"},
  roll_iterm_stick_limit = {min = 0, max = 100, default = 0, suffix = "%"},
  pitch_iterm_stick_limit = {min = 0, max = 100, default = 0, suffix = "%"},
  yaw_iterm_stick_limit = {min = 0, max = 100, default = 0, suffix = "%"},

  roll_stick_rate = {min = 0, max = 2000, default = 0, suffix = "°/s"},
  pitch_stick_rate = {min = 0, max = 2000, default = 0, suffix = "°/s"},
  yaw_stick_rate = {min = 0, max = 2000, default = 0, suffix = "°/s"},

  damped_lock_strength = {min = 0, max = 100, default = 0, suffix = "%"},
  damped_lock_leak_time = {min = 5, max = 250, default = 30, decimals = 1, suffix = "s"},
  damped_lock_deadband = {min = 0, max = 100, default = 5, suffix = "%"},
  damped_lock_relax_time = {min = 1, max = 250, default = 20, decimals = 2, suffix = "s"},
}

local msp_base_mode_config = {
  READ_COMMAND = READ_COMMAND,
  WRITE_COMMAND = WRITE_COMMAND,
  PAYLOAD_VERSION = PAYLOAD_VERSION,
  V4_PAYLOAD_VERSION = V4_PAYLOAD_VERSION,
  LEGACY_PAYLOAD_VERSION = LEGACY_PAYLOAD_VERSION,
  VALID_REPLY_BYTES = VALID_REPLY_BYTES,
  V4_VALID_REPLY_BYTES = V4_VALID_REPLY_BYTES,
  LEGACY_VALID_REPLY_BYTES = LEGACY_VALID_REPLY_BYTES,
  FIELDS = FIELDS,
  LOCK_FIELDS = LOCK_FIELDS,
  STICK_RATE_FIELDS = STICK_RATE_FIELDS,
  FIELD_META = FIELD_META,
}

function msp_base_mode_config.validReply(data)
  return data ~= nil and data.complete == true and
    (data.version == PAYLOAD_VERSION or data.version == V4_PAYLOAD_VERSION
      or data.version == LEGACY_PAYLOAD_VERSION)
end

function msp_base_mode_config.decode(buf)
  buf.offset = 1
  local version = mspcodec.readU8(buf)
  local data = {version = version, rate_default = 0}
  if version == LEGACY_PAYLOAD_VERSION then
    data.rate_default = mspcodec.readU8(buf)
    data.complete = #buf >= LEGACY_VALID_REPLY_BYTES
  elseif version == V4_PAYLOAD_VERSION then
    data.complete = #buf >= V4_VALID_REPLY_BYTES
  else
    data.complete = #buf >= VALID_REPLY_BYTES
  end
  for i = 1, #FIELDS do
    local name, wireType = FIELDS[i][1], FIELDS[i][2]
    if wireType == "S8" then
      data[name] = mspcodec.readS8(buf)
    else
      data[name] = mspcodec.readU8(buf)
    end
  end
  data.status = mspcodec.readU8(buf)
  data.has_lock = version == PAYLOAD_VERSION
  if data.has_lock then
    for i = 1, #LOCK_FIELDS do
      data[LOCK_FIELDS[i]] = mspcodec.readU8(buf)
    end
  end
  data.has_stick_rate = data.has_lock and #buf >= STICK_RATE_REPLY_BYTES
  if data.has_stick_rate then
    data.rate_mode = mspcodec.readU8(buf)
    for i = 1, #STICK_RATE_FIELDS do
      data[STICK_RATE_FIELDS[i]] = mspcodec.readU16(buf)
    end
  end
  return data
end

-- The firmware hashes throwConfig_t and pidAxisConfig_t into its tune identity,
-- so changing either restarts its statistics. Encode those settings into two
-- integers (base 101) so the radio can compare saved flights. Returns nil when
-- the reply is not a complete version 3, 4 or 5. The DAMPED lock is not part
-- of the firmware's tune identity, so it is left out.
function msp_base_mode_config.configKeys(data)
  if not msp_base_mode_config.validReply(data) then return nil, nil end
  local function code(values)
    local v = 0
    for i = 1, #values do v = v * 101 + (values[i] or 0) end
    return v
  end
  return code({data.roll_throw, data.pitch_throw, data.yaw_throw}),
    code({data.roll_gyro_authority, data.pitch_gyro_authority, data.yaw_gyro_authority,
      data.roll_iterm_stick_limit, data.pitch_iterm_stick_limit, data.yaw_iterm_stick_limit})
end

function msp_base_mode_config.encode(data)
  local payload = {}
  if data.version == LEGACY_PAYLOAD_VERSION then
    mspcodec.writeU8(payload, 0) -- legacy rate_default: force DAMPED
  end
  for i = 1, #FIELDS do
    local name, wireType = FIELDS[i][1], FIELDS[i][2]
    local value = data[name] or 0
    if wireType == "S8" then
      mspcodec.writeS8(payload, value)
    else
      mspcodec.writeU8(payload, value)
    end
  end
  if data.version == PAYLOAD_VERSION then
    for i = 1, #LOCK_FIELDS do
      mspcodec.writeU8(payload, data[LOCK_FIELDS[i]] or 0)
    end
    if data.has_stick_rate then
      mspcodec.writeU8(payload, data.rate_mode)
      for i = 1, #STICK_RATE_FIELDS do
        mspcodec.writeU16(payload, data[STICK_RATE_FIELDS[i]] or 0)
      end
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
