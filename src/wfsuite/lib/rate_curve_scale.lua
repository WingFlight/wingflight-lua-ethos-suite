-- Display scaling for MSP_RC_TUNING's two per-axis stick-shaping fields:
-- rcRates_N (Rate %) and rcExpo_N (Expo). Used only by app/pages/rates.lua;
-- lib/msp_rc_tuning.lua itself stays raw-values-only like every other codec
-- (see its own header comment).
--
-- wingflight-firmware hardcodes a single rate-curve formula --
-- applyWingflightRates() in src/main/fc/rc_rates.c. rcRates_N is Rate %:
-- 100 % = 500 deg/s at full stick (rcRate = rcRates[axis] * 5). The page
-- shows and edits full-stick deg/s, so the display scaling is raw * 5
-- (divisor 500); the wire byte is still the percentage. rcExpo_N is the one
-- cubic expo (0-100 %), shared by the rate curve and the throws
-- (applyThrowExpo() in flight/setpoint.c); the raw wire byte is the displayed
-- percentage.
--
-- The relationship: given a raw wire byte and the divisor below, the true
-- human-friendly value is `raw * divisor / 100` (raw * 5 for Rate, raw
-- itself for Expo). Ethos's own number-field widget works in an integer
-- domain, showing that integer divided by 10^decimals for the final render.

if package.loaded["wfsuite.lib.rate_curve_scale"] then
  return package.loaded["wfsuite.lib.rate_curve_scale"]
end

-- "main" = roll/pitch/yaw (axes 1-3, always share one scale). Both roles
-- are shown directly as percent (divisor 100, 0 decimals).
local SCALE = {
  rcRate = {main = 500},
  expo = {main = 100},
}

local DECIMALS = {
  rcRate = {main = 0},
  expo = {main = 0},
}

-- The largest raw byte the firmware keeps per role (issue #2350, ported from
-- rotorflight-lua-ethos-suite). wingflight-firmware has one limit per field in
-- src/main/fc/rc_rates.h (CONTROL_RATE_CONFIG_RC_RATES_MAX, _RC_EXPO_MAX).
-- validateAndFixRatesSettings() in src/main/config/config.c clamps each stored
-- value to it at load time. Roles map to the MSP fields: rcRate -> rcRates_N,
-- expo -> rcExpo_N. MSP_SET_RC_TUNING itself does not clamp, so a value above
-- the limit is only cut at the next boot.
local RAW_LIMITS = {
  rcRate = 200,
  expo = 100,
}

-- Rate is 1..200 % on the wire (5..1000 deg/s at full stick); expo is
-- 0..100 %.
local RAW_MIN = {
  rcRate = 1,
  expo = 0,
}

-- Default raw wire bytes per axis (1 = roll, 2 = pitch, 3 = yaw), matching
-- pg/rates.c: rcRates 50/40/30 and rcExpo 30.
local DEFAULT_RAW = {
  rcRate = {50, 40, 30},
  expo = {30, 30, 30},
}

local rate_curve_scale = {}

-- role: "rcRate" | "expo". axisClass: "main".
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

-- role: "rcRate" | "expo". axis: 1 (roll) | 2 (pitch) | 3 (yaw).
-- Same displayInt domain as toDisplayInt() above, so callers can pass
-- this straight to a number field's field:default().
function rate_curve_scale.defaultDisplayInt(role, axis, axisClass)
  return rate_curve_scale.toDisplayInt(DEFAULT_RAW[role][axis], role, axisClass)
end

package.loaded["wfsuite.lib.rate_curve_scale"] = rate_curve_scale
return rate_curve_scale
