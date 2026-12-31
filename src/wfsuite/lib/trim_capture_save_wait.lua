-- Waits for the flight controller to finish a Trim Capture ground save that
-- MSP2_WING_SET_TRIM_CAPTURE action 1 starts (lib/msp_trim_capture.lua), so
-- the Trim Capture page can say whether the trim was saved.
--
-- The acknowledgement only means the capture started: wingflight-firmware's
-- flight/trim_capture.c then needs the stick channels still for 1.0 s and
-- gives up 5.0 s after the start. Its state (MSP2_WING_TRIM_CAPTURE) goes
-- CAPTURING, then CAPTURED with the ground-save flag for 3 s on success.
-- Otherwise it goes back to IDLE when a stick moved or the model was still
-- rotating, or REFUSED when armed, without a link, in failsafe, with the CLI
-- open, or when the trimmed position is more than 30% of stick travel from
-- centre.
--
-- No clock of its own: the caller passes `now` (os.clock()) in every call, so
-- the harness can drive it.
--
--   "wait"     keep the dialog open and poll again
--   "saved"    the trim was written to EEPROM
--   "failed"   the capture ended without a trim, or no answer in time
--   "refused"  the flight controller would not run it

if package.loaded["wfsuite.lib.trim_capture_save_wait"] then
  return package.loaded["wfsuite.lib.trim_capture_save_wait"]
end

local IDLE, CAPTURING, CAPTURED, REFUSED = 0, 1, 2, 3

local M = {
  POLL_INTERVAL = 0.25,
  -- The capture takes at least 1.0 s, so a poll sees CAPTURING. IDLE without
  -- it this long after the start means the capture ended between two polls.
  NOT_SEEN_FAILED = 1.5,
  TIMEOUT = 8.0,
}

function M.new(now)
  return {startedAt = now, nextPollAt = now, seenCapturing = false}
end

function M.shouldPoll(state, now)
  return now >= state.nextPollAt
end

local function waitOrTimeout(state, now)
  state.nextPollAt = now + M.POLL_INTERVAL
  if now - state.startedAt >= M.TIMEOUT then return "failed" end
  return "wait"
end

-- Called with one decoded MSP2_WING_TRIM_CAPTURE reply.
function M.onRead(state, data, now)
  local value = data and data.state
  if value == CAPTURED then
    -- Disarmed, only a ground save can be reported; anything else is not ours.
    return data.groundSave and "saved" or "failed"
  end
  if value == REFUSED then return "refused" end
  if value == CAPTURING then
    state.seenCapturing = true
    return waitOrTimeout(state, now)
  end
  if value == IDLE then
    if state.seenCapturing or now - state.startedAt >= M.NOT_SEEN_FAILED then
      return "failed"
    end
  end
  return waitOrTimeout(state, now)
end

-- A read that failed answers nothing: keep polling until the timeout.
function M.onError(state, now)
  return waitOrTimeout(state, now)
end

package.loaded["wfsuite.lib.trim_capture_save_wait"] = M
return M
