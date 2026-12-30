-- Flying-style starting points for the Setup Wizard's Flying style step,
-- applied to roll, pitch and yaw: stick expo (percent) and I-term relax
-- (score 1-10 and level).
--
-- After wingflight-configurator src/tabs/setup_wizard/styles.js, on the wire
-- values lib/msp_rc_tuning.lua and lib/msp_pid_profile.lua decode. The stored
-- full-stick rates (rcRates_n) are left as they are: DAMPED and MANUAL do not
-- use them. There is no XA style here: it differed from 3D by its rates only.
-- n is 1/2/3 for roll/pitch/yaw in the rate codec and 0/1/2 in the PID
-- profile codec.

if package.loaded["wfsuite.lib.setup_wizard_styles"] then
  return package.loaded["wfsuite.lib.setup_wizard_styles"]
end

local M = {}

M.STYLES = {
  {key = "trainer", expo = 20, relax = 3, relaxLevel = 30},
  {key = "sport", expo = 30, relax = 5, relaxLevel = 22},
  {key = "3d", expo = 60, relax = 7, relaxLevel = 15},
}

M.AXES = {"roll", "pitch", "yaw"}
local RATE_N = {roll = 1, pitch = 2, yaw = 3}
local PID_N = {roll = 0, pitch = 1, yaw = 2}

function M.expoOf(rcTuning, axis)
  return rcTuning["rcExpo_" .. RATE_N[axis]] or 0
end

function M.relaxOf(pidProfile, axis)
  return pidProfile["bounceback_" .. PID_N[axis]]
end

function M.relaxLevelOf(pidProfile, axis)
  return pidProfile["iterm_relax_level_" .. PID_N[axis]]
end

function M.matchingStyle(rcTuning, pidProfile)
  for _, style in ipairs(M.STYLES) do
    local all = true
    for _, a in ipairs(M.AXES) do
      if M.expoOf(rcTuning, a) ~= style.expo
          or M.relaxOf(pidProfile, a) ~= style.relax or M.relaxLevelOf(pidProfile, a) ~= style.relaxLevel then
        all = false
        break
      end
    end
    if all then return style end
  end
  return nil
end

function M.applyStyle(style, rcTuning, pidProfile)
  for _, axis in ipairs(M.AXES) do
    rcTuning["rcExpo_" .. RATE_N[axis]] = style.expo
    pidProfile["bounceback_" .. PID_N[axis]] = style.relax
    pidProfile["iterm_relax_level_" .. PID_N[axis]] = style.relaxLevel
  end
end

package.loaded["wfsuite.lib.setup_wizard_styles"] = M
return M
