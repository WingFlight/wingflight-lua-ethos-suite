-- Display scaling for MSP_RC_TUNING's per-axis rcExpo_N (Expo), the one cubic
-- expo (0-100 %) of the throws (applyThrowExpo() in flight/setpoint.c). Used
-- only by app/pages/rates.lua; lib/msp_rc_tuning.lua itself stays
-- raw-values-only like every other codec (see its own header comment). The
-- same message's rcRates_N is not shown on any page, so it has no scaling here.
--
-- The relationship: given a raw wire byte and the divisor below, the true
-- human-friendly value is `raw * divisor / 100` (raw
-- itself for Expo). Ethos's own number-field widget works in an integer
-- domain, showing that integer divided by 10^decimals for the final render.

if package.loaded["wfsuite.lib.rate_curve_scale"] then
  return package.loaded["wfsuite.lib.rate_curve_scale"]
end

-- "main" = roll/pitch/yaw (axes 1-3, always share one scale). Expo
-- is shown directly as percent (divisor 100, 0 decimals).
local SCALE = {
  expo = {main = 100},
}

local DECIMALS = {
  expo = {main = 0},
}

-- The largest raw byte the firmware keeps per role (issue #2350, ported from
-- rotorflight-lua-ethos-suite). wingflight-firmware has one limit per field in
-- src/main/fc/rc_rates.h (CONTROL_RATE_CONFIG_RC_EXPO_MAX).
-- validateAndFixRatesSettings() in src/main/config/config.c clamps each stored
-- value to it at load time. Roles map to the MSP fields:
-- expo -> rcExpo_N. MSP_SET_RC_TUNING itself does not clamp, so a value above
-- the limit is only cut at the next boot.
local RAW_LIMITS = {
  expo = 100,
}

-- Expo is 0..100 %.
local RAW_MIN = {
  expo = 0,
}

-- Default raw wire bytes per axis (1 = roll, 2 = pitch, 3 = yaw), matching
-- pg/rates.c.
local DEFAULT_RAW = {
  expo = {30, 30, 30},
}

local rate_curve_scale = {}

-- role: "expo". axisClass: "main".
local function scaleFor(role, axisClass)
  return SCALE[role][axisClass]
end
rate_curve_scale.scaleFor = scaleFor

local function decimalsFor(role, axisClass)
  return DECIMALS[role][axisClass]
end
rate_curve_scale.decimalsFor = decimalsFor

-- Raw wire byte -> the integer Ethos's own number-field widget should
-- get()/be constructed with (still subject to the widget's own
-- field:decimals(n) call for final cosmetic display -- see decimalsFor()
-- above). displayInt = raw * divisor/100 (the true friendly value) *
-- 10^decimals.
function rate_curve_scale.toDisplayInt(raw, role, axisClass)
  local divisor = scaleFor(role, axisClass)
  local scale = 10 ^ decimalsFor(role, axisClass)
  return math.floor((raw or 0) * divisor / 100 * scale + 0.5)
end

-- The widget's edited integer (already in the same displayInt domain
-- toDisplayInt() produces) -> the raw wire byte to store/send. Clamped to
-- the firmware's range so mspcodec.writeU8() never silently wraps via
-- `value % 256`.
function rate_curve_scale.fromDisplayInt(displayInt, role, axisClass)
  local divisor = scaleFor(role, axisClass)
  local scale = 10 ^ decimalsFor(role, axisClass)
  local raw = math.floor((displayInt or 0) / scale * 100 / divisor + 0.5)
  if raw < RAW_MIN[role] then return RAW_MIN[role] end
  if raw > RAW_LIMITS[role] then return RAW_LIMITS[role] end
  return raw
end

-- The largest raw byte the firmware accepts for a role (see RAW_LIMITS above).
function rate_curve_scale.rawMaxFor(role)
  return RAW_LIMITS[role]
end

-- Display-domain bounds AND decimals for a field's widget. Min/max are the
-- firmware limits converted with the same divisor the live conversion uses,
-- so they can never drift out of sync with it.
function rate_curve_scale.displayBounds(role, axisClass)
  return rate_curve_scale.toDisplayInt(RAW_MIN[role], role, axisClass),
    rate_curve_scale.toDisplayInt(RAW_LIMITS[role], role, axisClass),
    decimalsFor(role, axisClass)
end

function rate_curve_scale.displayStep(role, axisClass)
  local step = rate_curve_scale.toDisplayInt(1, role, axisClass)
  return step > 0 and step or 1
end

-- role: "expo". axis: 1 (roll) | 2 (pitch) | 3 (yaw).
-- Same displayInt domain as toDisplayInt() above, so callers can pass
-- this straight to a number field's field:default().
function rate_curve_scale.defaultDisplayInt(role, axis, axisClass)
  return rate_curve_scale.toDisplayInt(DEFAULT_RAW[role][axis], role, axisClass)
end

package.loaded["wfsuite.lib.rate_curve_scale"] = rate_curve_scale
return rate_curve_scale
