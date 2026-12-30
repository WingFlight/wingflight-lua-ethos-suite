-- The DAMPED lock strength in force and the knob that sets it, read only.
--
-- MSP2_WING_EFFECTIVE_PID_GAINS (0x5F06) carries the strength in use, before
-- the firmware's quarter strength on the ground, as the last byte of payload
-- version 4: 134 bytes. The gains before it are not decoded.
-- MSP_GET_ADJUSTMENT_FUNCTION_IDS (167) is one function id per adjustment
-- slot, to find the lock knob's slot without reading all of them.
--
-- Verified against wingflight-firmware's src/main/msp/msp.c.

if package.loaded["wfsuite.lib.msp_lock_live"] then
  return package.loaded["wfsuite.lib.msp_lock_live"]
end

local READ_COMMAND = 0x5F06
local FUNCTION_IDS_COMMAND = 167
local MIN_VERSION = 4
local STRENGTH_BYTE = 134

local SIMULATOR_RESPONSE = {MIN_VERSION}
for i = 2, STRENGTH_BYTE do SIMULATOR_RESPONSE[i] = 0 end
SIMULATOR_RESPONSE[STRENGTH_BYTE] = 40

local msp_lock_live = {
  READ_COMMAND = READ_COMMAND,
  FUNCTION_IDS_COMMAND = FUNCTION_IDS_COMMAND,
}

-- Percent, or nil when the firmware does not send it.
function msp_lock_live.decode(buf)
  if (buf[1] or 0) < MIN_VERSION then return nil end
  return buf[STRENGTH_BYTE]
end

function msp_lock_live.buildReadMessage(onData, onError)
  return {
    command = READ_COMMAND,
    processReply = function(_, buf) onData(msp_lock_live.decode(buf)) end,
    errorHandler = onError,
    simulatorResponse = SIMULATOR_RESPONSE,
  }
end

-- onData(slot): the first slot (from 1) with this adjustment function, or nil.
function msp_lock_live.buildFindSlotMessage(adjFunction, onData, onError)
  return {
    command = FUNCTION_IDS_COMMAND,
    processReply = function(_, buf)
      for i = 1, #buf do
        if buf[i] == adjFunction then return onData(i) end
      end
      onData(nil)
    end,
    errorHandler = onError,
    simulatorResponse = {0},
  }
end

package.loaded["wfsuite.lib.msp_lock_live"] = msp_lock_live
return msp_lock_live
