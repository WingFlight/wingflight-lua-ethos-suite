-- Read-only state for the Rates page: MODE_RANGES + MODE_RANGES_EXTRA,
-- plus the rateInUse() check that decides whether the RATE settings can be
-- flown.
--
-- Same rule as the Configurator's Rates tab: RATE is in use when the base
-- mode's rate_default is on, when the flight controller reports RATE as the
-- mode currently flown (base-mode status bit 0), or when the Modes tab has
-- a non-empty RATE range (box 66), directly or linked to another mode.
-- Otherwise the Rate row does nothing and the page hides it.
--
-- buildReadMessage() chains the two MSP commands the same way app/pages/
-- modes.lua reads them: MODE_RANGES first, then MODE_RANGES_EXTRA, handing
-- back {ranges = ..., extras = ...} only once both have arrived. It has no
-- buildWriteMessage, so app/page_runtime.lua's multi-source save skips it.

if package.loaded["wfsuite.lib.msp_mode_ranges"] then
  return package.loaded["wfsuite.lib.msp_mode_ranges"]
end

local requireModule = package.loaded["wfsuite.lib.require"] or assert(loadfile("lib/require.lua"))()
local bus = requireModule("lib/bus.lua")
local mspModes = requireModule("lib/msp_modes.lua")

local RATE_BOX_ID = 66

local msp_mode_ranges = {
  RATE_BOX_ID = RATE_BOX_ID,
}

function msp_mode_ranges.buildReadMessage(onData, onError)
  return mspModes.buildModeRangesReadMessage(function(ranges)
    bus.publish("msp.request", mspModes.buildModeRangesExtraReadMessage(function(extras)
      onData({ranges = ranges or {}, extras = extras or {}})
    end, onError))
  end, onError)
end

-- baseMode: the decoded MSP2_WING_BASE_MODE_CONFIG fields
-- (rate_default and status); modeState: what buildReadMessage() returned.
function msp_mode_ranges.rateInUse(baseMode, modeState)
  if not baseMode or baseMode.rate_default == nil then
    return true
  end
  if baseMode.rate_default == 1 then
    return true
  end
  if ((baseMode.status or 0) % 2) == 1 then
    return true
  end

  local ranges = modeState and modeState.ranges or {}
  local extras = modeState and modeState.extras or {}
  for index, entry in ipairs(ranges) do
    if entry.id == RATE_BOX_ID then
      local extra = extras[index]
      local linked = extra and extra.id == entry.id and (extra.linkedTo or 0) > 0
      local range = entry.range or {}
      if (range.start or 0) < (range["end"] or 0) or linked then
        return true
      end
    end
  end
  return false
end

package.loaded["wfsuite.lib.msp_mode_ranges"] = msp_mode_ranges
return msp_mode_ranges
