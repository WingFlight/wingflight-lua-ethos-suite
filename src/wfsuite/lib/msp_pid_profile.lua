-- Schema + message-builders for the MSP_PID_PROFILE / MSP_SET_PID_PROFILE
-- command pair (cmd 94 read / 95 write).
--
-- Stateless: every function takes/returns plain tables, nothing is cached
-- here. Used by app/pages/pid_controller.lua to build request messages for
-- lib/bus.lua's "msp.request" topic (handled by tasks/background.lua's MSP
-- queue) -- this module never talks to tasks/msp/* directly itself.
--
-- Field order/types verified against wingflight-firmware's actual wire
-- serializer (src/main/msp/msp.c, MSP_PID_PROFILE/MSP_SET_PID_PROFILE
-- cases), which is NOT the same layout as stock rotorflight-firmware.
-- Wingflight MSP API 22.3 dropped the always-zero heli-only placeholder
-- bytes (error decay, error_rotation, yaw stop/precomp/collective FF,
-- cyclic cross-coupling, yaw inertia precomp) from this message, so none
-- of them are here: every FIELDS entry is a live field.
--   * the two `error_decay_time/limit_cyclic` fields the rotorflight-based
--     guess used are live fields, just renamed: wingflight-firmware's
--     struct calls them `iterm_decay_time`/`iterm_decay_limit` (no more
--     "cyclic" -- that was heli terminology).
--   * `offset_limit_0`/`offset_limit_1` ("HSI offset limit") do not exist
--     on wingflight-firmware's wire at all -- a rotorflight-only pair that
--     was wrongly inserted between `trainer_angle_limit` and
--     `atthold_gain`, corrupting every field after it. Removed.
--   * wingflight-firmware's struct also carries fields the rotorflight-
--     based guess never knew about, present here now at their correct
--     wire position: `atthold_gain`/`atthold_deadband` (right after the
--     trainer fields), `fw_tpa_gain`/`fw_tpa_curve`
--     (right after `bterm_cutoff_*`), `master_gain_0/1/2`
--     (U16 each), `autohover_gain`/`autohover_max_angle`/
--     `autohover_max_rate` (U16), `cross_axis_relax_strength/level/
--     cutoff/pitch_strength`, `gain_curve_0/1/2`, and a trailing
--     `atthold_max_rate` (U16). Matches this project's own last-known-good
--     schema (tasks/scheduler/msp/api/PID_PROFILE.lua as it stood at the
--     pre-rewrite HEAD) field-for-field, including field names and
--     min/max/default values -- that schema was itself already verified
--     against wingflight-firmware, so it is the authoritative source here,
--     not a fresh derivation.
--   * `autohover_roll_deadband` (U8) was appended after `atthold_max_rate`
--     by wingflight-firmware's PG_PID_PROFILE v9->v10 (see pg/pid.c): Auto
--     Hover previously left roll as a bare pass-through the whole time
--     (torque roll and other disturbances went uncorrected even with the
--     stick centered); now it holds roll once the stick is inside this
--     deadband, same track/freeze idea atthold_deadband already used.
--     Unconditionally in FIELDS like everything else here (see this file's
--     no-version-branching floor above) -- talking to firmware older than
--     v10 isn't a case this codec handles.
--   * `autohover_throttle_assist_gain`/`_max` (U8) and
--     `_trigger_ms` (U16) were appended after `autohover_roll_deadband` by
--     wingflight-firmware's PG_PID_PROFILE v10->v11 (see pg/pid.c): an
--     optional, opt-in nudge (0 gain = disabled/default) that adds throttle,
--     capped hard at `_max` percent and ramped in over `_trigger_ms`, only
--     while Auto Hover's pitch correction stays pinned at max_rate. Same
--     no-version-branching treatment as every other field in this file.
--   * API 22.11 removed Auto Hover. Its 9 bytes keep their wire position
--     as `reserved_0`..`reserved_8` (the FC sends zeros and ignores them);
--     the codec round-trips whatever it read, like every other field.
--   * API 22.12 removed Horizon. Its level-strength byte (after
--     `angle_level_limit`) keeps its position as `reserved_7`, handled the
--     same way.
--
-- Unlike lib/msp_pid_tuning.lua's MSP_PID_TUNING (all U16), this command
-- mixes U8 and U16 fields -- FIELDS entries are {name, wireType} pairs, not
-- bare names; see decode()/encode() below for the dispatch.
--
-- MSP API 22.4 is required (see lib/msp_api_version.lua). The four axis
-- limits are always read/written. Shared limits remain part of the wire
-- format: current firmware still uses them when an axis limit is zero.
--
-- MSP API 22.10 appends GPS speed attenuation (SPA_FIELDS) after the axis
-- limits: fw_spa_gain/fw_spa_curve mirror fw_tpa_gain/fw_tpa_curve with GPS
-- speed in place of throttle, and fw_spa_speed_max (km/h) is the speed at
-- the curve's right edge. The firmware keeps them in their own per-profile
-- storage, but they travel in this message. Minimum API is 22.10, so they
-- are always read/written like everything else here.
--
-- MSP API 22.13 appends angle_level_damping (LEVEL_FIELDS) after the SPA
-- fields: percent of the measured roll/pitch rate taken off the ANGLE
-- leveling command. The minimum API is past 22.13, so it is always read/written.
--
-- Snap relax (SNAP_FIELDS) follows angle_level_damping: roll/pitch feedback
-- relaxed against a fast roll + pitch + yaw stick input (pop top, pinwheel,
-- snap). Strength and stick threshold in percent, entry window and fade-out
-- in ms. Always read/written; the reply is 71 bytes with it.
--
-- Prop-hang relax (HANG_FIELDS) follows snap relax: roll I held back in a
-- prop hang so the prop torque can roll the airframe. Strength in percent,
-- angle from vertical in degrees, fade-out in ms. Optional: read only when
-- the reply carries it (75 bytes), and written back only if it was read, so
-- firmware without it keeps working. `has_prop_hang` records which.
--
-- Adaptive Attitude Lock (AAL_FIELDS) follows prop-hang relax:
-- 11 bytes, read only when the reply carries them (86 bytes) after the
-- prop-hang block, and written back only if they were read, so firmware
-- without AAL keeps working. The firmware's SET handler only takes them when
-- all 11 are present. aal_gain_0/1/2 are deg/s per degree of error x10,
-- aal_relax_time is x10 ms. `has_aal` records whether they were read.

-- Self-caches via package.loaded (same mechanism lib/bus.lua uses) --
-- multiple pages share this codec and each reloads fresh via loadfile() on
-- every open, so without caching this was rebuilt on every navigation
-- too. See lib/msp_pid_tuning.lua's own comment for the full reasoning
-- (added after a live memory investigation, see AGENTS.md's "Memory
-- stats printing" section).
if package.loaded["wfsuite.lib.msp_pid_profile"] then
  return package.loaded["wfsuite.lib.msp_pid_profile"]
end

local requireModule = package.loaded["wfsuite.lib.require"] or assert(loadfile("lib/require.lua"))()
local mspcodec = requireModule("lib/mspcodec.lua")

local READ_COMMAND = 94
local WRITE_COMMAND = 95

local FIELDS = {
  {"pid_mode", "U8"},
  {"iterm_decay_time_0", "U8"}, {"iterm_decay_time_1", "U8"}, {"iterm_decay_time_2", "U8"}, -- roll, pitch, yaw
  {"iterm_decay_limit", "U8"},
  {"error_limit_0", "U8"}, {"error_limit_1", "U8"}, {"error_limit_2", "U8"}, -- roll, pitch, yaw
  {"gyro_cutoff_0", "U8"}, {"gyro_cutoff_1", "U8"}, {"gyro_cutoff_2", "U8"},
  {"dterm_cutoff_0", "U8"}, {"dterm_cutoff_1", "U8"}, {"dterm_cutoff_2", "U8"},
  {"iterm_relax_level_0", "U8"}, {"iterm_relax_level_1", "U8"}, {"iterm_relax_level_2", "U8"}, -- roll, pitch, yaw (API 22.8)
  {"bounceback_0", "U8"}, {"bounceback_1", "U8"}, {"bounceback_2", "U8"}, -- I-term Relax score 1-10 (API 22.9)
  {"angle_level_strength", "U8"},
  {"angle_level_limit", "U8"},
  {"reserved_7", "U8"}, -- was Horizon level strength (API 22.12)
  {"trainer_gain", "U8"},
  {"trainer_angle_limit", "U8"},
  {"atthold_gain", "U8"},
  {"atthold_deadband", "U8"},
  {"bterm_cutoff_0", "U8"}, {"bterm_cutoff_1", "U8"}, {"bterm_cutoff_2", "U8"},
  {"fw_tpa_gain", "U8"},
  {"fw_tpa_curve", "U8"},
  {"master_gain_0", "U16"}, {"master_gain_1", "U16"}, {"master_gain_2", "U16"}, -- roll, pitch, yaw
  {"reserved_0", "U8"}, {"reserved_1", "U8"}, {"reserved_2", "U16"}, -- was Auto Hover gain/max angle/max rate
  {"cross_axis_relax_strength", "U8"},
  {"cross_axis_relax_level", "U8"},
  {"cross_axis_relax_cutoff", "U8"},
  {"cross_axis_relax_pitch_strength", "U8"},
  {"gain_curve_0", "U8"}, {"gain_curve_1", "U8"}, {"gain_curve_2", "U8"}, -- roll, pitch, yaw
  {"atthold_max_rate", "U16"},
  {"reserved_3", "U8"}, -- was Auto Hover roll deadband
  {"reserved_4", "U8"}, {"reserved_5", "U8"}, {"reserved_6", "U16"}, -- was Auto Hover throttle assist
}

-- API 22.10 GPS speed attenuation, after the axis limits on the wire.
local SPA_FIELDS = {
  {"fw_spa_gain", "U8"},
  {"fw_spa_curve", "U8"},
  {"fw_spa_speed_max", "U16"},
}

-- API 22.13 ANGLE mode damping, after the SPA fields on the wire.
local LEVEL_FIELDS = {
  {"angle_level_damping", "U8"},
}

-- Snap relax, after the level damping byte on the wire.
local SNAP_FIELDS = {
  {"snap_relax_strength", "U8"},
  {"snap_relax_threshold", "U8"},
  {"snap_relax_window", "U16"},
  {"snap_relax_hold", "U16"},
}

-- Prop-hang relax, after snap relax on the wire. Optional, see above.
local HANG_FIELDS = {
  {"prop_hang_strength", "U8"},
  {"prop_hang_angle", "U8"},
  {"prop_hang_fade", "U16"},
}

-- Adaptive Attitude Lock, after prop-hang relax on the wire.
-- Optional, see above.
local AAL_FIELDS = {
  {"aal_gain_0", "U8"}, {"aal_gain_1", "U8"}, {"aal_gain_2", "U8"}, -- roll, pitch, yaw
  {"aal_deadband", "U8"},
  {"aal_authority_min", "U8"},
  {"aal_max_error", "U8"},
  {"aal_relax_time", "U8"},
  {"aal_capture_time", "U16"},
  {"aal_max_rate", "U16"},
}

-- API 22.4 axis limits: raw zero inherits the corresponding legacy shared limit.
local AXIS_LIMITS = {
  {"angle_roll_limit", "angle_level_limit", 90},
  {"angle_pitch_limit", "angle_level_limit", 75},
  {"trainer_roll_limit", "trainer_angle_limit", 90},
  {"trainer_pitch_limit", "trainer_angle_limit", 75},
}

-- Fixture reply used automatically when running in the Ethos simulator
-- (see tasks/msp/queue.lua) -- one entry per FIELDS entry, in order (U16
-- fields as two little-endian bytes), using each field's firmware default.
-- Matches this project's own last-known-good SIM_RESPONSE byte-for-byte.
local SIMULATOR_RESPONSE = {
  1,    -- pid_mode
  60, 60, 60,   -- iterm_decay_time_0/1/2 (0.60s, decimals=2)
  35,   -- iterm_decay_limit
  45, 45, 60,   -- error_limit_0/1/2 (roll, pitch, yaw)
  50, 50, 100,  -- gyro_cutoff_0/1/2
  15, 15, 20,   -- dterm_cutoff_0/1/2
  22, 22, 22,   -- iterm_relax_level_0/1/2
  5, 5, 5,      -- bounceback_0/1/2
  40,   -- angle_level_strength
  55,   -- angle_level_limit
  0,    -- reserved_7 (was Horizon)
  75,   -- trainer_gain
  20,   -- trainer_angle_limit
  40,   -- atthold_gain
  5,    -- atthold_deadband
  15, 15, 20,   -- bterm_cutoff_0/1/2
  100,  -- fw_tpa_gain
  0,    -- fw_tpa_curve
  100, 0, 100, 0, 100, 0, -- master_gain_0/1/2 (U16 LE: 100 -> 100, 0)
  0, 0, 0, 0, -- reserved_0..2 (was Auto Hover)
  0,    -- cross_axis_relax_strength
  100,  -- cross_axis_relax_level
  10,   -- cross_axis_relax_cutoff
  0,    -- cross_axis_relax_pitch_strength
  0, 0, 0, -- gain_curve_0/1/2
  44, 1, -- atthold_max_rate (U16 LE: 300 = 0x012C -> 44, 1)
  0, 0, 0, 0, 0, -- reserved_3..6 (was Auto Hover)
  0, 0, 0, 0, -- angle roll/pitch, trainer roll/pitch: inherit shared limits
  100,  -- fw_spa_gain
  0,    -- fw_spa_curve (off)
  150, 0, -- fw_spa_speed_max (U16 LE: 150 km/h)
  25,   -- angle_level_damping
  100,  -- snap_relax_strength
  60,   -- snap_relax_threshold
  144, 1, -- snap_relax_window (U16 LE: 400 ms)
  94, 1, -- snap_relax_hold (U16 LE: 350 = 0x015E -> 94, 1)
  100,  -- prop_hang_strength
  20,   -- prop_hang_angle
  244, 1, -- prop_hang_fade (U16 LE: 500 = 0x01F4 -> 244, 1)
  40, 40, 40, -- aal_gain_0/1/2 (4.0, decimals=1)
  5,    -- aal_deadband
  0,    -- aal_authority_min
  30,   -- aal_max_error
  20,   -- aal_relax_time (0.20 s, decimals=2)
  44, 1, -- aal_capture_time (U16 LE: 300 ms)
  44, 1, -- aal_max_rate (U16 LE: 300 deg/s)
}

-- Per-field {min, max, default, decimals, suffix}, sourced from this
-- project's own last-known-good tasks/scheduler/msp/api/PID_PROFILE.lua
-- FIELD_SPEC (field, type, min, max, default, unit, decimals, scale, ...).
-- `default` here is in the same *raw wire* domain as `min`/`max` (matching
-- how this rebuild's own app/field_layout.lua already treats decimals --
-- e.g. iterm_decay_time_0 displays as "0.60s" but its actual field range/
-- value is 1-100 with decimals=2), not the display-scaled value the
-- original schema's own `default` column shows for that field.
--
-- Only fields an app/pages/*.lua page actually builds a widget for need an
-- entry to matter, but every field with a real (non-bare, non-choice,
-- non-bare) min/max/default is included, so a future page (e.g. Auto
-- Hover, Cross Axis Relax, Master Gain adjusters) can reuse this without a
-- second research pass. `pid_mode` (a choice/table
-- field, never takes a plain `:default()`) is deliberately absent.
local FIELD_META = {
  angle_roll_limit = {min = 10, max = 90, default = 55, suffix = "°"},
  angle_pitch_limit = {min = 10, max = 75, default = 55, suffix = "°"},
  trainer_roll_limit = {min = 10, max = 90, default = 20, suffix = "°"},
  trainer_pitch_limit = {min = 10, max = 75, default = 20, suffix = "°"},
  iterm_decay_time_0 = {min = 1, max = 100, default = 60, decimals = 2, suffix = "s"},
  iterm_decay_time_1 = {min = 1, max = 100, default = 60, decimals = 2, suffix = "s"},
  iterm_decay_time_2 = {min = 1, max = 100, default = 60, decimals = 2, suffix = "s"},
  iterm_decay_limit = {min = 0, max = 250, default = 35, suffix = "°/s"},
  error_limit_0 = {min = 0, max = 180, default = 45, suffix = "°"},
  error_limit_1 = {min = 0, max = 180, default = 45, suffix = "°"},
  error_limit_2 = {min = 0, max = 180, default = 60, suffix = "°"},
  gyro_cutoff_0 = {min = 0, max = 250, default = 50},
  gyro_cutoff_1 = {min = 0, max = 250, default = 50},
  gyro_cutoff_2 = {min = 0, max = 250, default = 100},
  dterm_cutoff_0 = {min = 0, max = 250, default = 15},
  dterm_cutoff_1 = {min = 0, max = 250, default = 15},
  dterm_cutoff_2 = {min = 0, max = 250, default = 20},
  iterm_relax_level_0 = {min = 10, max = 250, default = 22, suffix = "°/s"},
  iterm_relax_level_1 = {min = 10, max = 250, default = 22, suffix = "°/s"},
  iterm_relax_level_2 = {min = 10, max = 250, default = 22, suffix = "°/s"},
  bounceback_0 = {min = 1, max = 10, default = 5},
  bounceback_1 = {min = 1, max = 10, default = 5},
  bounceback_2 = {min = 1, max = 10, default = 5},
  angle_level_strength = {min = 0, max = 200, default = 40},
  angle_level_damping = {min = 0, max = 100, default = 25, suffix = "%"},
  snap_relax_strength = {min = 0, max = 100, default = 100, suffix = "%"},
  snap_relax_threshold = {min = 20, max = 100, default = 60, suffix = "%"},
  snap_relax_window = {min = 0, max = 1000, default = 400, suffix = "ms"},
  snap_relax_hold = {min = 0, max = 1000, default = 350, suffix = "ms"},
  prop_hang_strength = {min = 0, max = 100, default = 100, suffix = "%"},
  prop_hang_angle = {min = 5, max = 45, default = 20, suffix = "°"},
  prop_hang_fade = {min = 0, max = 2000, default = 500, suffix = "ms"},
  aal_gain_0 = {min = 0, max = 250, default = 40, decimals = 1},
  aal_gain_1 = {min = 0, max = 250, default = 40, decimals = 1},
  aal_gain_2 = {min = 0, max = 250, default = 40, decimals = 1},
  aal_deadband = {min = 0, max = 100, default = 5, suffix = "%"},
  aal_authority_min = {min = 0, max = 100, default = 0, suffix = "%"},
  aal_max_error = {min = 5, max = 80, default = 30, suffix = "°"},
  aal_relax_time = {min = 1, max = 250, default = 20, decimals = 2, suffix = "s"},
  aal_capture_time = {min = 0, max = 2000, default = 300, suffix = "ms"},
  aal_max_rate = {min = 10, max = 1800, default = 300, suffix = "°/s"},
  trainer_gain = {min = 25, max = 255, default = 75},
  atthold_gain = {min = 0, max = 250, default = 40},
  atthold_deadband = {min = 0, max = 100, default = 5, suffix = "%"},
  bterm_cutoff_0 = {min = 0, max = 250, default = 15},
  bterm_cutoff_1 = {min = 0, max = 250, default = 15},
  bterm_cutoff_2 = {min = 0, max = 250, default = 20},
  fw_tpa_gain = {min = 25, max = 200, default = 100, suffix = "%"},
  fw_tpa_curve = {min = 0, max = 8, default = 0},
  fw_spa_gain = {min = 25, max = 200, default = 100, suffix = "%"},
  fw_spa_curve = {min = 0, max = 8, default = 0},
  fw_spa_speed_max = {min = 10, max = 600, default = 150, suffix = "km/h"},
  master_gain_0 = {min = 0, max = 300, default = 100, suffix = "%"},
  master_gain_1 = {min = 0, max = 300, default = 100, suffix = "%"},
  master_gain_2 = {min = 0, max = 300, default = 100, suffix = "%"},
  cross_axis_relax_strength = {min = 0, max = 100, default = 0, suffix = "%"},
  cross_axis_relax_level = {min = 10, max = 250, default = 100},
  cross_axis_relax_cutoff = {min = 1, max = 100, default = 10, suffix = "Hz"},
  cross_axis_relax_pitch_strength = {min = 0, max = 100, default = 0, suffix = "%"},
  gain_curve_0 = {min = 0, max = 8, default = 0},
  gain_curve_1 = {min = 0, max = 8, default = 0},
  gain_curve_2 = {min = 0, max = 8, default = 0},
  atthold_max_rate = {min = 0, max = 1800, default = 300, suffix = "°/s"},
}

local msp_pid_profile = {
  READ_COMMAND = READ_COMMAND,
  WRITE_COMMAND = WRITE_COMMAND,
  FIELDS = FIELDS,
  FIELD_META = FIELD_META,
}

function msp_pid_profile.decode(buf)
  -- Always start from byte 1, even if `buf` is a reused/shared table (e.g.
  -- the simulator fixture above) that a previous decode() left an
  -- `.offset` on.
  buf.offset = 1
  local data = {}
  for i = 1, #FIELDS do
    local name, wireType = FIELDS[i][1], FIELDS[i][2]
    if wireType == "U16" then
      data[name] = mspcodec.readU16(buf)
    else
      data[name] = mspcodec.readU8(buf)
    end
  end
  data.axis_limits_raw = {}
  data.axis_limits_initial = {}
  for i = 1, #AXIS_LIMITS do
    local spec = AXIS_LIMITS[i]
    local raw = mspcodec.readU8(buf)
    local value = raw == 0 and data[spec[2]] or math.max(10, math.min(spec[3], raw))
    data[spec[1]] = value
    data.axis_limits_raw[i] = raw
    data.axis_limits_initial[i] = value
  end
  for i = 1, #SPA_FIELDS do
    local name, wireType = SPA_FIELDS[i][1], SPA_FIELDS[i][2]
    if wireType == "U16" then
      data[name] = mspcodec.readU16(buf)
    else
      data[name] = mspcodec.readU8(buf)
    end
  end
  for i = 1, #LEVEL_FIELDS do
    data[LEVEL_FIELDS[i][1]] = mspcodec.readU8(buf)
  end
  for i = 1, #SNAP_FIELDS do
    local name, wireType = SNAP_FIELDS[i][1], SNAP_FIELDS[i][2]
    if wireType == "U16" then
      data[name] = mspcodec.readU16(buf)
    else
      data[name] = mspcodec.readU8(buf)
    end
  end
  data.has_prop_hang = #buf - buf.offset + 1 >= 4
  if data.has_prop_hang then
    for i = 1, #HANG_FIELDS do
      local name, wireType = HANG_FIELDS[i][1], HANG_FIELDS[i][2]
      if wireType == "U16" then
        data[name] = mspcodec.readU16(buf)
      else
        data[name] = mspcodec.readU8(buf)
      end
    end
  end
  data.has_aal = data.has_prop_hang and #buf - buf.offset + 1 >= 11
  if data.has_aal then
    for i = 1, #AAL_FIELDS do
      local name, wireType = AAL_FIELDS[i][1], AAL_FIELDS[i][2]
      if wireType == "U16" then
        data[name] = mspcodec.readU16(buf)
      else
        data[name] = mspcodec.readU8(buf)
      end
    end
  end
  return data
end

function msp_pid_profile.encode(data)
  local payload = {}
  for i = 1, #FIELDS do
    local name, wireType = FIELDS[i][1], FIELDS[i][2]
    if wireType == "U16" then
      mspcodec.writeU16(payload, data[name] or 0)
    else
      mspcodec.writeU8(payload, data[name] or 0)
    end
  end
  for i = 1, #AXIS_LIMITS do
    local value = data[AXIS_LIMITS[i][1]]
    if value == data.axis_limits_initial[i] then value = data.axis_limits_raw[i] end
    mspcodec.writeU8(payload, value)
  end
  for i = 1, #SPA_FIELDS do
    local name, wireType = SPA_FIELDS[i][1], SPA_FIELDS[i][2]
    if wireType == "U16" then
      mspcodec.writeU16(payload, data[name] or 0)
    else
      mspcodec.writeU8(payload, data[name] or 0)
    end
  end
  for i = 1, #LEVEL_FIELDS do
    mspcodec.writeU8(payload, data[LEVEL_FIELDS[i][1]] or 0)
  end
  for i = 1, #SNAP_FIELDS do
    local name, wireType = SNAP_FIELDS[i][1], SNAP_FIELDS[i][2]
    if wireType == "U16" then
      mspcodec.writeU16(payload, data[name] or 0)
    else
      mspcodec.writeU8(payload, data[name] or 0)
    end
  end
  if data.has_prop_hang then
    for i = 1, #HANG_FIELDS do
      local name, wireType = HANG_FIELDS[i][1], HANG_FIELDS[i][2]
      if wireType == "U16" then
        mspcodec.writeU16(payload, data[name] or 0)
      else
        mspcodec.writeU8(payload, data[name] or 0)
      end
    end
  end
  if data.has_prop_hang and data.has_aal then
    for i = 1, #AAL_FIELDS do
      local name, wireType = AAL_FIELDS[i][1], AAL_FIELDS[i][2]
      if wireType == "U16" then
        mspcodec.writeU16(payload, data[name] or 0)
      else
        mspcodec.writeU8(payload, data[name] or 0)
      end
    end
  end
  return payload
end

-- Builds a ready-to-publish message for lib/bus.lua's "msp.request" topic.
-- `onData(data)` is called with the decoded field table once the reply
-- arrives; `onError(reason)` (optional) on failure.
function msp_pid_profile.buildReadMessage(onData, onError)
  return {
    command = READ_COMMAND,
    processReply = function(_, buf)
      if #buf < 71 then
        if onError then onError("MSP PID profile requires firmware with snap relax") end
        return
      end
      onData(msp_pid_profile.decode(buf))
    end,
    errorHandler = onError,
    simulatorResponse = SIMULATOR_RESPONSE,
  }
end

-- Builds a ready-to-publish write message. `onWritten()` (optional) is
-- called once the FC acknowledges the write; `onError(reason)` on failure.
-- `data` should be a full field table (everything in FIELDS, not just the
-- ones app/pages/pid_controller.lua exposes as editable widgets) -- see
-- that file's loadData()/performSave() for how the fields it doesn't
-- display are still round-tripped unchanged.
function msp_pid_profile.buildWriteMessage(data, onWritten, onError)
  return {
    command = WRITE_COMMAND,
    payload = msp_pid_profile.encode(data),
    isWrite = true,
    processReply = function()
      if onWritten then onWritten() end
    end,
    errorHandler = onError,
    simulatorResponse = {},
  }
end

package.loaded["wfsuite.lib.msp_pid_profile"] = msp_pid_profile
return msp_pid_profile
