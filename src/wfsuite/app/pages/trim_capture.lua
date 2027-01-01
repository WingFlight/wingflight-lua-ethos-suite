-- Flight Tuning -> Trim Capture page.
--
-- Shows the Trim Capture trim the flight controller saved on the ground and
-- which trim is in use, from MSP2_WING_TRIM_CAPTURE (lib/msp_trim_capture.lua).
-- The Tool button does the ground save without the TRIM CAPTURE switch, or
-- clears the saved trim (MSP2_WING_SET_TRIM_CAPTURE). A save is a capture like
-- the switch's: the page waits for its result (lib/trim_capture_save_wait.lua)
-- and only then reports it, in AegisV2's words ("Trim saved", "Trim not
-- saved", "Trim capture unavailable") with the flight controller's reason on a
-- second line (firmware with payload version 2). Polls only while a save runs;
-- reads once on open and on Reload otherwise.

local requireModule = package.loaded["wfsuite.lib.require"] or assert(loadfile("lib/require.lua"))()
local pageModules = requireModule("app/page_modules.lua")
local bus = requireModule("lib/bus.lua")
local closeKey = requireModule("app/close_key.lua")
local header = requireModule("app/header.lua")
local progressDialog = requireModule("app/progress_dialog.lua")
local trimCapture = requireModule("lib/msp_trim_capture.lua")
local saveWait = requireModule("lib/trim_capture_save_wait.lua")

local UNLOAD_PACKAGE_KEYS = {
  "wfsuite.lib.msp_trim_capture",
  "wfsuite.lib.trim_capture_save_wait",
}

local PAGE_TITLE = "@i18n(app.modules.trim_capture.name)@"
local BTN_OK = "@i18n(app.btn_ok)@"
local BTN_CANCEL = "@i18n(app.btn_cancel)@"
local BTN_SAVE = "@i18n(app.modules.trim_capture.btn_save)@"
local BTN_CLEAR = "@i18n(app.modules.trim_capture.btn_clear)@"
local US_FMT = "%+d us"
local NO_VALUE = "-"

-- Without a reason (version 1 firmware) the longer messages say what to check.
local SAVE_RESULT_MESSAGE = {
  saved = "@i18n(app.modules.trim_capture.msg_saved)@",
  failed = "@i18n(app.modules.trim_capture.msg_not_saved)@",
  refused = "@i18n(app.modules.trim_capture.msg_unavailable)@",
}
local SAVE_RESULT_TITLE = {
  failed = "@i18n(app.modules.trim_capture.title_not_saved)@",
  refused = "@i18n(app.modules.trim_capture.title_unavailable)@",
}
-- Indexed by lib/msp_trim_capture.lua's REASON values.
local REASON_TEXT = {
  [1] = "@i18n(app.modules.trim_capture.reason_not_still)@",
  [2] = "@i18n(app.modules.trim_capture.reason_too_far)@",
  [3] = "@i18n(app.modules.trim_capture.reason_switch_released)@",
  [4] = "@i18n(app.modules.trim_capture.reason_armed)@",
  [5] = "@i18n(app.modules.trim_capture.reason_disarmed)@",
  [6] = "@i18n(app.modules.trim_capture.reason_not_airborne)@",
  [7] = "@i18n(app.modules.trim_capture.reason_no_link)@",
  [8] = "@i18n(app.modules.trim_capture.reason_failsafe)@",
  [9] = "@i18n(app.modules.trim_capture.reason_mode)@",
  [10] = "@i18n(app.modules.trim_capture.reason_cli)@",
  [11] = "@i18n(app.modules.trim_capture.reason_configurator)@",
  [12] = "@i18n(app.modules.trim_capture.reason_reverse)@",
  [13] = "@i18n(app.modules.trim_capture.reason_moving)@",
}

local function resultMessage(result, reason)
  local reasonText = reason and REASON_TEXT[reason]
  local title = SAVE_RESULT_TITLE[result]
  if reasonText and title then return title .. "\n" .. reasonText end
  return SAVE_RESULT_MESSAGE[result] or SAVE_RESULT_MESSAGE.failed
end

local function open(opts)
  opts = opts or {}
  local disposed = false
  local headerHandle = nil
  local fields = {}
  local shown = {}
  local data = nil
  local readPending = false
  local unsupported = false
  local dialog = nil
  local waiting = nil
  local waitingFocus = nil
  -- Set when a save was refused: the next read gives the reason.
  local refusalPending = false

  local function unloadPageModules()
    pageModules.release(UNLOAD_PACKAGE_KEYS)
  end

  local function usText(value)
    if value == nil then return NO_VALUE end
    return string.format(US_FMT, value)
  end

  local function inUseText()
    if not data then return NO_VALUE end
    if data.flightActive then return "@i18n(app.modules.trim_capture.src_flight)@" end
    if (data.savedRoll or 0) ~= 0 or (data.savedPitch or 0) ~= 0 or (data.savedYaw or 0) ~= 0 then
      return "@i18n(app.modules.trim_capture.src_saved)@"
    end
    return "@i18n(app.modules.trim_capture.src_none)@"
  end

  -- Only writes a field whose text changed.
  local function setField(key, text)
    local field = fields[key]
    if field and field.value and shown[key] ~= text then
      shown[key] = text
      field:value(text)
    end
  end

  local function updateFields()
    if disposed then return end
    if unsupported then
      setField("roll", NO_VALUE)
      setField("pitch", NO_VALUE)
      setField("yaw", NO_VALUE)
      setField("inUse", "@i18n(app.modules.trim_capture.not_supported)@")
    else
      setField("roll", usText(data and data.savedRoll))
      setField("pitch", usText(data and data.savedPitch))
      setField("yaw", usText(data and data.savedYaw))
      setField("inUse", inUseText())
    end
    if headerHandle then
      headerHandle.setReloadEnabled(not readPending and not waiting)
      if headerHandle.setToolEnabled then
        headerHandle.setToolEnabled(data ~= nil and not unsupported and not waiting)
      end
    end
  end

  local function closeDialog(focusFn)
    if not dialog then return end
    dialog:value(100)
    dialog:close()
    dialog = nil
    if focusFn then
      focusFn()
    elseif headerHandle then
      headerHandle.focusMenu()
    end
  end

  local function showMessage(message)
    form.openDialog({
      title = PAGE_TITLE,
      message = message,
      buttons = {{label = BTN_OK, action = function() return true end}},
      wakeup = function() end,
      paint = function() end,
      options = TEXT_LEFT,
    })
  end

  local function finishSave(result, reason)
    local focusFn = waitingFocus
    waiting = nil
    waitingFocus = nil
    if disposed then return end
    closeDialog(focusFn)
    updateFields()
    showMessage(resultMessage(result, reason))
  end

  local function read()
    if disposed or readPending then return end
    readPending = true
    updateFields()
    bus.publish("msp.request", trimCapture.buildReadMessage(function(reply)
      readPending = false
      if disposed then return end
      data = reply
      unsupported = false
      if refusalPending then
        refusalPending = false
        showMessage(resultMessage("refused", reply.reason))
      end
      if waiting then
        local result = saveWait.onRead(waiting, reply, os.clock())
        if result ~= "wait" then finishSave(result, reply.reason) return end
      end
      updateFields()
    end, function()
      readPending = false
      if disposed then return end
      if refusalPending then
        refusalPending = false
        showMessage(resultMessage("refused"))
      end
      if waiting then
        local result = saveWait.onError(waiting, os.clock())
        if result ~= "wait" then finishSave(result) return end
      elseif not data then
        -- Firmware without MSP2_WING_TRIM_CAPTURE answers with an error.
        unsupported = true
      end
      updateFields()
    end))
  end

  local function save(focusFn)
    if disposed or waiting then return end
    dialog = progressDialog.open({title = PAGE_TITLE, message = "@i18n(app.modules.trim_capture.msg_saving)@"})
    bus.publish("msp.request", trimCapture.buildSaveMessage(function()
      if disposed then return end
      -- Started, not finished: wait for the capture's result.
      waiting = saveWait.new(os.clock())
      waitingFocus = focusFn
      updateFields()
    end, function()
      if disposed then return end
      closeDialog(focusFn)
      -- Refused: read the state for the reason, then say it.
      refusalPending = true
      read()
    end))
  end

  local function clear(focusFn)
    if disposed or waiting then return end
    bus.publish("msp.request", trimCapture.buildClearMessage(function()
      if disposed then return end
      if focusFn then focusFn() end
      read()
      showMessage("@i18n(app.modules.trim_capture.msg_cleared)@")
    end, function()
      if disposed then return end
      if focusFn then focusFn() end
      showMessage("@i18n(app.modules.trim_capture.msg_disarm)@")
    end))
  end

  local function confirmClear(focusFn)
    form.openDialog({
      title = PAGE_TITLE,
      message = "@i18n(app.modules.trim_capture.msg_clear_confirm)@",
      buttons = {
        {label = BTN_OK, action = function() clear(focusFn); return true end},
        {label = BTN_CANCEL, action = function() if focusFn then focusFn() end; return true end},
      },
      wakeup = function() end,
      paint = function() end,
      options = TEXT_LEFT,
    })
  end

  local function openToolDialog(focusFn)
    if disposed or waiting or unsupported or not data then return end
    form.openDialog({
      title = PAGE_TITLE,
      message = "@i18n(app.modules.trim_capture.msg_tool)@",
      buttons = {
        {label = BTN_SAVE, action = function() save(focusFn); return true end},
        {label = BTN_CLEAR, action = function() confirmClear(focusFn); return true end},
        {label = BTN_CANCEL, action = function() if focusFn then focusFn() end; return true end},
      },
      wakeup = function() end,
      paint = function() end,
      options = TEXT_LEFT,
    })
  end

  local function dispose()
    disposed = true
    refusalPending = false
    waiting = nil
    waitingFocus = nil
    closeDialog()
    unloadPageModules()
  end

  local function goBack()
    if opts.setWakeupHandler then opts.setWakeupHandler(nil) end
    if opts.setCleanupHandler then opts.setCleanupHandler(nil) end
    dispose()
    if opts.onBack then opts.onBack() end
  end

  form.clear()
  headerHandle = header.build(PAGE_TITLE, {
    onBack = goBack,
    onReload = function()
      read()
      if headerHandle then headerHandle.focusReload() end
    end,
    toolIcon = "app/gfx/nav/calibrate.png",
    onTool = function() openToolDialog(headerHandle and headerHandle.focusTool) end,
  })

  if opts.setEventHandler then
    opts.setEventHandler(function(category, value)
      if closeKey.shouldHandleClose(category, value) then
        goBack()
        return true
      end
      return false
    end)
  end
  if opts.setCleanupHandler then
    opts.setCleanupHandler(dispose)
  end
  if opts.setWakeupHandler then
    opts.setWakeupHandler(function()
      -- Polls only while a save runs.
      if waiting and not readPending and saveWait.shouldPoll(waiting, os.clock()) then
        read()
      end
    end)
  end

  local line = form.addLine("@i18n(app.modules.trim_capture.saved_roll)@")
  fields.roll = form.addStaticText(line, nil, NO_VALUE)
  line = form.addLine("@i18n(app.modules.trim_capture.saved_pitch)@")
  fields.pitch = form.addStaticText(line, nil, NO_VALUE)
  line = form.addLine("@i18n(app.modules.trim_capture.saved_yaw)@")
  fields.yaw = form.addStaticText(line, nil, NO_VALUE)
  line = form.addLine("@i18n(app.modules.trim_capture.in_use)@")
  fields.inUse = form.addStaticText(line, nil, NO_VALUE)
  updateFields()
  read()
end

return {open = open}
