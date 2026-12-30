-- Run from the repository root with Lua 5.3+: lua bin/tests/tune_advisor_apply.lua
-- Drives the real app/pages/tune_advisor.lua Apply (header Save) against a
-- mocked FC that answers MSP_PID_TUNING and MSP2_WING_BASE_MODE_CONFIG with
-- the real codecs. Pins what reaches the FC: only the advised fields
-- change, and nothing is written unless every read is complete, the FC still
-- holds the tune the flights were flown on, and the model is disarmed; a
-- failed write never reaches EEPROM; advice that would leave a setting's
-- range is not offered; and the advice rules for the wobble, the stops and
-- the stick, with their bounds around the pilot's own values. Also pins
-- that each stage is shown, and that the active profiles are asked of the FC
-- (MSP_STATUS) before the reads, before each write, before the EEPROM commit
-- and after the read-back, so a profile switch part way stops it
-- (rfsuite issue #2808).
-- i18n tags are left unresolved: messages are matched by their key.

local ROOT = "src/wfsuite/"

local failures, checks = 0, 0
local function check(label, ok, detail)
  checks = checks + 1
  if ok then
    print("  ok    " .. label)
  else
    failures = failures + 1
    print("  FAIL  " .. label)
    if detail then print("        " .. tostring(detail)) end
  end
end

-- Ethos stand-ins: only what the page touches
system = {getVersion = function() return {simulation = false} end}
FONT_S, LEFT, TEXT_LEFT, CENTERED = 0, 0, 0, 0
lcd = setmetatable({
  getWindowSize = function() return 800, 480 end,
  darkMode = function() return false end,
  getTextSize = function(t) return #t * 6, 12 end,
}, {__index = function() return function() end end})

local dialogs = {}
local uiOrder = {}   -- "close" (progress) / "dialog" / "focus", in call order
local progress = nil
local field = setmetatable({}, {__index = function() return function() end end})
form = {
  clear = function() end,
  height = function() return 60 end,
  addLine = function() return field end,
  addChoiceField = function() return field end,
  getFieldSlots = function() return {{x = 0, y = 0, w = 100, h = 30}} end,
  openDialog = function(d) dialogs[#dialogs + 1] = d; uiOrder[#uiOrder + 1] = "dialog" end,
  openProgressDialog = function(o)
    progress = {msgs = {o.message}, closed = false}
    return {
      value = function() end,
      closeAllowed = function() end,
      message = function(_, m) progress.msgs[#progress.msgs + 1] = m end,
      close = function() progress.closed = true; uiOrder[#uiOrder + 1] = "close" end,
    }
  end,
}

local queue, subs = {}, {}
local saveEnabled, toolEnabled, onSave = nil, nil, nil
local logged = {}
local cache = {
  ["lib/bus.lua"] = {
    publish = function(topic, msg) if topic == "msp.request" then queue[#queue + 1] = msg end end,
    subscribe = function(topic, h) subs[topic] = h end,
    unsubscribe = function() end,
  },
  ["app/header.lua"] = {build = function(_, o)
    onSave = o.onSave
    return {setSaveEnabled = function(e) saveEnabled = e end,
      setToolEnabled = function(e) toolEnabled = e end,
      focusMenu = function() uiOrder[#uiOrder + 1] = "focus" end,
      focusReload = function() end}
  end},
}
package.loaded["wfsuite.lib.require"] = function(path)
  if cache[path] == nil then
    local result = assert(loadfile(ROOT .. path))()
    cache[path] = result == nil and true or result
  end
  return cache[path]
end
local requireModule = package.loaded["wfsuite.lib.require"]

local tuneAdvisor = requireModule("lib/msp_tune_advisor.lua")
local tuneHistory = requireModule("lib/tune_history.lua")
local baseModeConfig = requireModule("lib/msp_base_mode_config.lua")
local BASE_CONFIG = baseModeConfig.READ_COMMAND
local BASE_WRITE = baseModeConfig.WRITE_COMMAND
local codecs = {
  [112] = requireModule("lib/msp_pid_tuning.lua"),
  [BASE_CONFIG] = baseModeConfig,
}
local WRITE_TO_READ = {[202] = 112, [BASE_WRITE] = BASE_CONFIG}
-- The base mode config's reply has a version and a status byte its write lacks
local function replyOf(cmd, payload)
  local buf = {}
  for i, b in ipairs(payload) do buf[i] = b end
  if cmd == BASE_CONFIG then
    table.insert(buf, 10, 0)
    table.insert(buf, 1, baseModeConfig.PAYLOAD_VERSION)
  end
  return buf
end
local EEPROM = 250
local STATUS = 101
local statusMsp = requireModule("lib/msp_status.lua")
local fcHash = nil                -- the tune hash the FC answers with; nil: as flown

-- The saved flights: one flight from the advisor's simulator fixture, whose
-- tune is the other codecs' fixtures. Roll: P 105 -> 126, stick rate 0 -> 160, half the 310 it turns.
local flightRoll = nil            -- fields overriding the fixture's roll axis when set
local function fixtureFlights()
  local axes = {}
  for axis = 1, 3 do
    local m = tuneAdvisor.buildReadMessage(axis, function(d) axes[axis] = d.a end)
    local buf = {}
    for i, b in ipairs(m.simulatorResponse) do buf[i] = b end
    m.processReply(nil, buf)
    if flightRoll and axis == 1 then
      for k, v in pairs(flightRoll) do axes[axis][k] = v end
    end
  end
  return {{date = "d", seconds = 147, axes = axes}}
end
tuneHistory.read = function() return fixtureFlights() end
tuneHistory.logChanges = function(_, axis, changes) logged[#logged + 1] = {axis = axis, changes = changes} end
local changeLog = {}              -- what changes.csv holds: {axis, key, from, to} rows
tuneHistory.readChanges = function() return changeLog end
-- The page reads both files through lib/tune_history_reader.lua, a step per
-- wakeup; the fixtures above are handed over grouped by setting, as the real
-- reader does. readerSteps is how many steps a read takes.
local readerSteps = 1
local realReader = assert(loadfile(ROOT .. "lib/tune_history_reader.lua"))()
cache["lib/tune_history_reader.lua"] = {new = function(mcuId, history, changes)
  local rows = changes and tuneHistory.readChanges(mcuId) or nil
  local left = readerSteps
  return {
    flights = history and tuneHistory.read(mcuId) or nil,
    changes = rows,
    byKey = rows and realReader.group(rows) or nil,
    step = function()
      left = left - 1
      return left <= 0
    end,
    close = function() end,
  }
end}

-- The FC: each codec's simulator fixture, decoded
local fc
local function resetFc()
  fc = {}
  for cmd, codec in pairs(codecs) do
    local m = codec.buildReadMessage(function() end)
    local buf = {}
    for i, b in ipairs(m.simulatorResponse) do buf[i] = b end
    fc[cmd] = codec.decode(buf)
  end
end

local wakeup
-- Profiles are 1-based, as tasks/session.lua publishes them
local session = {mcuId = "abc", connected = true, isArmed = false, pidProfile = 1, rateProfile = 1}

-- The FC's active profiles (1-based); nil follows the session. MSP_STATUS
-- answers them 0-based.
local fcProfile = {pid = nil, rate = nil}
local function statusReply()
  local buf = {}
  for i, b in ipairs(statusMsp.buildReadMessage(function() end).simulatorResponse) do buf[i] = b end
  buf[24] = (fcProfile.pid or session.pidProfile) - 1    -- current_pid_profile_index
  buf[26] = (fcProfile.rate or session.rateProfile) - 1  -- current_control_rate_profile_index
  return buf
end

local paintFn = nil
local function openPage()
  local page = assert(loadfile(ROOT .. "app/pages/tune_advisor.lua"))()
  page.open({
    setWakeupHandler = function(f) wakeup = f end,
    setPaintHandler = function(f) paintFn = f end,
    setCleanupHandler = function() end,
    setEventHandler = function() end,
    onBack = function() end,
  })
  subs["session.update"](session)
end

-- Answers one queued request per wakeup, as the radio would. reply(msg) may
-- return "error", or a byte table to send instead.
local function pump(reply)
  local sent = {}
  wakeup()
  while #queue > 0 do
    local m = table.remove(queue, 1)
    sent[#sent + 1] = m.command
    local custom = reply and reply(m)
    if custom == "error" then
      m.errorHandler("timeout")
    elseif type(custom) == "table" then
      m.processReply(nil, custom)
    elseif WRITE_TO_READ[m.command] then
      local r = WRITE_TO_READ[m.command]
      fc[r] = codecs[r].decode(replyOf(r, m.payload))
      m.processReply(nil, {})
    elseif codecs[m.command] then
      m.processReply(nil, replyOf(m.command, codecs[m.command].encode(fc[m.command])))
    elseif m.command == STATUS then
      m.processReply(nil, statusReply())
    elseif m.command == tuneAdvisor.READ_COMMAND then
      local buf = {}
      for i, b in ipairs(m.simulatorResponse) do buf[i] = b end
      if fcHash then buf[5], buf[6] = fcHash % 256, fcHash // 256 end
      m.processReply(nil, buf)
    else
      m.processReply(nil, {})
    end
    wakeup()
  end
  return sent
end

local function has(list, value)
  for _, v in ipairs(list) do if v == value then return true end end
  return false
end

local function lastMessage()
  return dialogs[#dialogs] and dialogs[#dialogs].message or ""
end

local function applyNow(reply)
  local before = #dialogs
  onSave()
  local confirm = dialogs[#dialogs]
  if #dialogs == before then return nil, "no confirm dialog" end
  confirm.buttons[1].action()
  return pump(reply), confirm
end

-- Snapshot of every field, to tell what a run changed
local function snapshot()
  local copy = {}
  for cmd, data in pairs(fc) do
    copy[cmd] = {}
    for k, v in pairs(data) do if type(v) == "number" then copy[cmd][k] = v end end
  end
  return copy
end

local function changedFields(before)
  local out = {}
  for cmd, data in pairs(before) do
    for k, v in pairs(data) do
      if fc[cmd][k] ~= v then out[#out + 1] = k end
    end
  end
  table.sort(out)
  return table.concat(out, ",")
end

print("Apply writes only the advised fields")
do
  resetFc()
  openPage()
  pump()
  check("Save is enabled with changes to make", saveEnabled == true)
  local before = snapshot()
  local sent, confirm = applyNow()
  local lines = 0
  for _ in confirm.message:gmatch("[^\n]+") do lines = lines + 1 end
  check("the confirm dialog lists both changes and asks", lines == 3
    and confirm.message:find("tune_advisor.apply_prompt", 1, true) ~= nil, confirm.message)
  check("roll P and stick rate reach the FC", fc[112].roll_p == 126 and fc[BASE_CONFIG].roll_stick_rate == 160,
    "P " .. tostring(fc[112].roll_p) .. ", stick rate " .. tostring(fc[BASE_CONFIG].roll_stick_rate))
  check("no other field changes", changedFields(before) == "roll_p,roll_stick_rate", changedFields(before))
  check("both messages are written", has(sent, 202) and has(sent, BASE_WRITE), table.concat(sent, ","))
  check("the write is committed, then read back", has(sent, EEPROM) and sent[#sent - 1] == BASE_CONFIG,
    table.concat(sent, ","))
  check("the profiles are asked before the reads, each write, the commit and after the read-back",
    table.concat(sent, ",") == table.concat({101, 112, BASE_CONFIG, 101, tuneAdvisor.READ_COMMAND,
      101, 202, 101, BASE_WRITE, 101, 250, 112, BASE_CONFIG, 101}, ","), table.concat(sent, ","))
  local stages = table.concat(progress.msgs, ",")
  check("each stage is shown", stages:find("stage_read", 1, true) and stages:find("stage_write", 1, true)
    and stages:find("stage_save", 1, true) and stages:find("stage_verify", 1, true), stages)
  check("the progress dialog closes", progress.closed)
  check("success is reported", lastMessage():find("tune_advisor.applied", 1, true) ~= nil, lastMessage())
  check("the change is logged with its old value", #logged == 1 and logged[1].axis == 1
    and logged[1].changes[1].from == 105 and logged[1].changes[1].to == 126)
  check("Save is disabled once applied", saveEnabled == false)
end

print("A tune changed since the flights is never overwritten")
do
  openPage()                      -- the same flights, but the FC holds P 126 now
  pump()
  local before = snapshot()
  local sent = applyNow()
  check("nothing is written", changedFields(before) == "" and not has(sent, 202) and not has(sent, EEPROM),
    table.concat(sent, ","))
  check("the pilot is told why", lastMessage():find("tune_advisor.err_changed", 1, true) ~= nil, lastMessage())
end

print("Another setting of that axis changed since the flights stops Apply")
do
  resetFc()
  fcHash = 7                      -- a throw, say: not a setting the page writes
  openPage()
  pump()
  local before = snapshot()
  local sent = applyNow()
  fcHash = nil
  check("nothing is written", not has(sent, 202) and not has(sent, EEPROM) and changedFields(before) == "",
    table.concat(sent, ","))
  check("the pilot is told why", lastMessage():find("tune_advisor.err_changed", 1, true) ~= nil, lastMessage())
end

print("A profile switch during the reads stops it")
do
  resetFc()
  openPage()
  pump()
  local before = snapshot()
  local sent = applyNow(function(m)
    if m.command == BASE_CONFIG then
      session.pidProfile = 2
      subs["session.update"](session)
    end
  end)
  session.pidProfile = 1
  subs["session.update"](session)
  check("nothing is written", changedFields(before) == "" and not has(sent, EEPROM), table.concat(sent, ","))
  check("reported as changed settings", lastMessage():find("tune_advisor.err_changed", 1, true) ~= nil)
end

print("Flown on one profile, landed on another: nothing to save there")
do
  local OTHER, HINT = "tune_advisor.other_profile_fmt", "tune_advisor.apply_hint"
  local function shown()
    local out, real = {}, lcd.drawText
    lcd.drawText = function(_, _, text) out[#out + 1] = tostring(text) end
    paintFn()
    lcd.drawText = real
    return table.concat(out, "\n")
  end
  local function activate(pid, rate)
    session.pidProfile, session.rateProfile = pid, rate
    subs["session.update"](session)
    pump()
  end
  resetFc()
  flightRoll = {pidProfile = 2, rateProfile = 1}
  session.pidProfile = 2
  openPage()
  pump()
  check("(control) the flown profile active: Save is on", saveEnabled == true
    and shown():find(OTHER, 1, true) == nil and shown():find(HINT, 1, true) ~= nil, shown())
  activate(1, 1)
  check("another PID profile active: Save is off and the page names the one to switch to", saveEnabled == false
    and shown():find(OTHER, 1, true) ~= nil and shown():find(HINT, 1, true) == nil, shown())
  activate(2, 2)
  check("another rate profile active: the same", saveEnabled == false and shown():find(OTHER, 1, true) ~= nil)
  activate(2, 1)
  check("switched back: Save is on again", saveEnabled == true and shown():find(OTHER, 1, true) == nil)

  -- A profile missing from the telemetry, and the flight naming PID 2 and rates 2:
  -- Save stays on, so Apply must hold the FC to the flight's profiles, not take
  -- whichever is active (rotorflight-lua-ethos-suite pull request #2860)
  flightRoll = {pidProfile = 2, rateProfile = 2}
  for _, missing in ipairs({"pid", "rate"}) do
    resetFc()
    session.pidProfile = missing ~= "pid" and 2 or nil
    session.rateProfile = missing ~= "rate" and 2 or nil
    fcProfile.pid = missing == "pid" and 1 or 2
    fcProfile.rate = missing == "rate" and 1 or 2
    openPage()
    pump()
    local before = snapshot()
    local sent = applyNow()
    check(missing .. " profile missing from the telemetry, the FC on another: nothing is written",
      sent ~= nil and changedFields(before) == "" and not has(sent, 202) and not has(sent, EEPROM),
      sent and table.concat(sent, ",") or "no Apply")
    check(missing .. " profile: reported as changed settings",
      lastMessage():find("tune_advisor.err_changed", 1, true) ~= nil, lastMessage())
  end
  resetFc()
  session.pidProfile, session.rateProfile = nil, nil
  fcProfile.pid, fcProfile.rate = 2, 2
  openPage()
  pump()
  local sent = applyNow()
  check("(control) the FC on the flown profiles: the Apply is committed",
    sent ~= nil and has(sent, EEPROM), sent and table.concat(sent, ",") or "no Apply")
  fcProfile.pid, fcProfile.rate = nil, nil
  resetFc()

  -- A profile neither the flight nor the telemetry knows is not named
  local OTHER_PID, OTHER_RATE = "tune_advisor.other_pid_fmt", "tune_advisor.other_rate_fmt"
  flightRoll = {pidProfile = 0, rateProfile = 2}
  session.pidProfile, session.rateProfile = nil, 1
  openPage()
  pump()
  check("PID profile unknown, another rate profile active: only the rate profile is named", saveEnabled == false
    and shown():find(OTHER_RATE, 1, true) ~= nil and shown():find(OTHER, 1, true) == nil, shown())
  flightRoll = {pidProfile = 2, rateProfile = 0}
  session.pidProfile, session.rateProfile = 1, nil
  openPage()
  pump()
  check("rate profile unknown, another PID profile active: only the PID profile is named", saveEnabled == false
    and shown():find(OTHER_PID, 1, true) ~= nil and shown():find(OTHER, 1, true) == nil, shown())
  flightRoll = nil
  activate(1, 1)
end

print("A failed or short read writes nothing")
do
  resetFc()
  openPage()
  pump()
  local before = snapshot()
  local sent = applyNow(function(m) if m.command == BASE_CONFIG then return "error" end end)
  check("a read error writes nothing", changedFields(before) == "" and not has(sent, 202), table.concat(sent, ","))
  check("a read error is reported", lastMessage():find("tune_advisor.err_read", 1, true) ~= nil, lastMessage())

  -- the codecs read a missing byte as 0: a short reply must not pass as a tune of zeros
  sent = applyNow(function(m) if m.command == 112 then return {105, 0, 45} end end)
  check("a short read writes nothing", changedFields(before) == "" and not has(sent, 202), table.concat(sent, ","))
  check("a short read is reported as a failed read", lastMessage():find("tune_advisor.err_read", 1, true) ~= nil,
    lastMessage())
end

-- Issue #2808: the FC writes into whichever profile is active when each write
-- arrives, so a switch between two writes must stop the rest
local function switchOn(command)
  return function(m)
    if m.command == command then fcProfile.pid = 2 end
  end
end

print("A profile switch between two writes stops before the next one")
do
  resetFc()
  openPage()
  pump()
  logged = {}
  local sent = applyNow(switchOn(202))
  fcProfile.pid = nil
  check("the next write and the commit are not sent", has(sent, 202) and not has(sent, BASE_WRITE)
    and not has(sent, EEPROM), table.concat(sent, ","))
  check("the pilot is told the profile changed while writing",
    lastMessage():find("tune_advisor.err_switched", 1, true) ~= nil, lastMessage())
  check("nothing is logged", #logged == 0)
end

print("A profile switch after the last write is never committed")
do
  resetFc()
  openPage()
  pump()
  local sent = applyNow(switchOn(BASE_WRITE))
  fcProfile.pid = nil
  check("no EEPROM commit", has(sent, BASE_WRITE) and not has(sent, EEPROM), table.concat(sent, ","))
  check("reported as a switch while writing", lastMessage():find("tune_advisor.err_switched", 1, true) ~= nil,
    lastMessage())
end

print("A rate profile switch between two writes stops it too")
do
  resetFc()
  openPage()
  pump()
  local sent = applyNow(function(m) if m.command == 202 then fcProfile.rate = 2 end end)
  fcProfile.rate = nil
  check("the base mode config is not written to the other profile", not has(sent, BASE_WRITE) and not has(sent, EEPROM),
    table.concat(sent, ","))
end

print("A switch the telemetry has not shown yet writes nothing")
do
  resetFc()
  openPage()
  pump()
  local before = snapshot()
  fcProfile.pid = 2
  local sent = applyNow()
  fcProfile.pid = nil
  check("nothing is read or written", changedFields(before) == "" and not has(sent, 112)
    and not has(sent, EEPROM), table.concat(sent, ","))
  check("reported as changed settings", lastMessage():find("tune_advisor.err_changed", 1, true) ~= nil,
    lastMessage())
end

print("A profile switch during the reads, before telemetry shows it, writes nothing")
do
  resetFc()
  openPage()
  pump()
  local before = snapshot()
  local sent = applyNow(switchOn(BASE_CONFIG))
  fcProfile.pid = nil
  check("nothing is written", changedFields(before) == "" and not has(sent, 202) and not has(sent, EEPROM),
    table.concat(sent, ","))
  check("reported as changed settings", lastMessage():find("tune_advisor.err_changed", 1, true) ~= nil,
    lastMessage())
end

print("A status request that fails or is short writes nothing")
do
  resetFc()
  openPage()
  pump()
  local before = snapshot()
  local sent = applyNow(function(m) if m.command == STATUS then return "error" end end)
  check("a failed status writes nothing", changedFields(before) == "" and not has(sent, 202), table.concat(sent, ","))
  check("reported as a failed read", lastMessage():find("tune_advisor.err_read", 1, true) ~= nil, lastMessage())
  sent = applyNow(function(m) if m.command == STATUS then return {1, 2, 3} end end)
  check("a short status writes nothing", changedFields(before) == "" and not has(sent, 202), table.concat(sent, ","))
end

print("A profile switch during the read-back is not reported as confirmed")
do
  resetFc()
  openPage()
  pump()
  logged = {}
  local sent = applyNow(switchOn(EEPROM))
  fcProfile.pid = nil
  check("the commit was sent", has(sent, EEPROM), table.concat(sent, ","))
  check("reported as unconfirmed", lastMessage():find("tune_advisor.err_verify", 1, true) ~= nil, lastMessage())
end

-- The FC applies a write whose reply is then lost
local function applyWrite(m)
  local r = WRITE_TO_READ[m.command]
  fc[r] = codecs[r].decode(replyOf(r, m.payload))
end

print("Each write leaves the queue once, and is resent after the profiles are checked again")
do
  resetFc()
  openPage()
  pump()
  local retries = {}
  local lost = false
  local sent = applyNow(function(m)
    if WRITE_TO_READ[m.command] then retries[#retries + 1] = m.maxRetries end
    if m.command == 202 and not lost then
      lost = true
      applyWrite(m)
      return "error"
    end
  end)
  local queueRetries = true
  for _, r in ipairs(retries) do if r ~= 0 then queueRetries = false end end
  check("the queue does not resend a write", #retries > 0 and queueRetries, #retries .. " writes")
  check("a lost reply is resent after a status check", table.concat(sent, ","):find("202,101,202,101," .. BASE_WRITE, 1, true)
    ~= nil, table.concat(sent, ","))
  check("the Apply completes", lastMessage():find("tune_advisor.applied", 1, true) ~= nil, lastMessage())
end

print("A lost write reply followed by a profile switch does not reach the new profile")
do
  resetFc()
  openPage()
  pump()
  local writes = 0
  local sent = applyNow(function(m)
    if m.command == 202 then
      writes = writes + 1
      applyWrite(m)
      fcProfile.pid = 2
      return "error"
    end
  end)
  fcProfile.pid = nil
  check("the write is not resent, and nothing else is written", writes == 1 and not has(sent, BASE_WRITE)
    and not has(sent, EEPROM), table.concat(sent, ","))
  check("reported as a switch while writing", lastMessage():find("tune_advisor.err_switched", 1, true) ~= nil,
    lastMessage())
end

print("A write that keeps failing ends the Apply")
do
  resetFc()
  openPage()
  pump()
  local writes = 0
  local sent = applyNow(function(m) if m.command == BASE_WRITE then writes = writes + 1 return "error" end end)
  check("tried a bounded number of times", writes == 6 and not has(sent, EEPROM), writes .. " attempts")
  check("reported as a failed write", lastMessage():find("tune_advisor.err_write", 1, true) ~= nil, lastMessage())
end

print("Save waits while the flights are read again after a save")
do
  resetFc()
  openPage()
  pump()
  check("Save is enabled before the save", saveEnabled == true)
  readerSteps = 3
  subs["tune_history.saved"](session.mcuId)
  readerSteps = 1
  wakeup()
  check("Save is off while the flights are read again", saveEnabled == false)
  wakeup()
  wakeup()
  check("Save comes back once the flights are read", saveEnabled == true)
end

print("A capture during the Apply record read keeps the advice marked applied")
do
  local function screen()
    local shown = {}
    lcd.drawText = function(_, _, text) shown[#shown + 1] = tostring(text) end
    paintFn()
    lcd.drawText = nil
    return table.concat(shown, "\n")
  end
  resetFc()
  openPage()
  pump()
  logged = {}
  readerSteps = 3
  applyNow()
  check("(setup) the Apply's record read is still open", saveEnabled == false)
  subs["tune_history.state"]("reading")
  wakeup()
  check("the capture stops the read while it is reading", toolEnabled == false)
  readerSteps = 1
  subs["tune_history.state"]("idle")
  wakeup()
  check("the advice is still marked applied once the capture ends",
    screen():find("tune_advisor.applied)@", 1, true) ~= nil, screen())
  check("Save stays off after the capture", saveEnabled == false)
end

print("A flight saved during an Apply is still read when the Apply ends first")
do
  resetFc()
  openPage()
  pump()
  applyNow(function(m)
    if m.command ~= EEPROM then return nil end
    readerSteps = 1000            -- this read is still open when the Apply ends
    subs["tune_history.saved"](session.mcuId)
    readerSteps = 1
    return "error"                -- not confirmed: the advice stays available
  end)
  wakeup()
  wakeup()
  check("the flights are read, and the advice is back", saveEnabled == true)
end

print("A failed write is never committed")
do
  resetFc()
  openPage()
  pump()
  local sent = applyNow(function(m) if m.command == BASE_WRITE then return "error" end end)
  check("no EEPROM commit after a failed write", not has(sent, EEPROM), table.concat(sent, ","))
  check("the failed write is reported", lastMessage():find("tune_advisor.err_write", 1, true) ~= nil, lastMessage())
end

print("A read-back that differs is reported")
do
  resetFc()
  openPage()
  pump()
  local reads = 0
  applyNow(function(m)
    if m.command == 112 then
      reads = reads + 1
      if reads == 2 then return codecs[112].encode(fc[112]) end
    end
    if m.command == 202 then
      m.processReply(nil, {})     -- the FC acks but keeps its value
      return {}
    end
  end)
  check("reported as unconfirmed", lastMessage():find("tune_advisor.err_verify", 1, true) ~= nil, lastMessage())
end

print("Armed or offline, Save is unavailable")
do
  resetFc()
  openPage()
  pump()
  session.isArmed = true
  subs["session.update"](session)
  pump()
  check("disabled while armed", saveEnabled == false)
  session.isArmed, session.connected = false, false
  subs["session.update"](session)
  pump()
  check("disabled while the link is down", saveEnabled == false)
  session.connected = true
end

-- tasks/tune_history.lua reads the last flight for about 10 s after a disarm.
-- Advice and the erase button wait for it.
print("While the last flight is being read, Save and erase wait")
do
  resetFc()
  openPage()
  subs["tune_history.state"]("reading")
  pump()
  check("Save is disabled while reading", saveEnabled == false)
  check("erase is disabled while reading", toolEnabled == false)
  subs["tune_history.state"]("idle")
  pump()
  check("Save comes back once the flight is in", saveEnabled == true)
  check("erase comes back once the flight is in", toolEnabled == true)
  subs["tune_history.state"]("failed")
  pump()
  check("a failed read leaves Save available on the saved flights", saveEnabled == true)
end

-- Opens the page on `roll` (fields overriding a roll flight with nothing to change) with the FC
-- on the same tune, and returns what it shows. The keys of the texts are matched.
local QUIET = {turnCount = 2000, turnRate = 300, turnCorr = 0.95, stickLoss = 0.02, releases = 20,
  bigRebounds = 0, cappedStops = 0, meanRebound = 0.05, wobbleHz = 0,
  wobBands = {{steady = 1000, wobble = 0}, {steady = 1000, wobble = 0}, {steady = 1000, wobble = 0}}}
local function advice(roll, log)
  flightRoll = {}
  for k, v in pairs(QUIET) do flightRoll[k] = v end
  for k, v in pairs(roll) do flightRoll[k] = v end
  changeLog = log or {}
  resetFc()
  fc[112].roll_p = flightRoll.P or fc[112].roll_p
  fc[112].roll_d = flightRoll.D or fc[112].roll_d
  fc[BASE_CONFIG].roll_gyro_authority = flightRoll.authority or fc[BASE_CONFIG].roll_gyro_authority
  fc[BASE_CONFIG].roll_stick_rate = flightRoll.stickRate or fc[BASE_CONFIG].roll_stick_rate
  openPage()
  pump()
  local out, real = {}, lcd.drawText
  lcd.drawText = function(_, _, text) out[#out + 1] = tostring(text) end
  paintFn()
  lcd.drawText = real
  local text = table.concat(out, "\n")
  return function(key) return text:find("tune_advisor." .. key .. ")@", 1, true) ~= nil end, text
end
-- Saves the advice and returns the fields it changed
local function save()
  local before = snapshot()
  applyNow()
  return changedFields(before)
end
local function wobbling(low, mid, high)
  return {{steady = 1000, wobble = low}, {steady = 1000, wobble = mid}, {steady = 1000, wobble = high}}
end

print("Nothing to change, or not enough to tell")
do
  local shows, text = advice({})
  check("a good flight: no change", saveEnabled == false and shows("act_none") and shows("why_ok")
    and shows("wobble_none"), text)
  shows, text = advice({releases = 3})
  check("too few stops: fly more", saveEnabled == false and shows("act_fly_roll") and shows("why_more")
    and not shows("why_ok"), text)
  shows, text = advice({releases = 3, stickLoss = 0.3})
  check("a finding is shown though other data is short", saveEnabled == true and not shows("act_fly_roll"), text)
end

print("Wobble: less gain, before anything else")
do
  local bouncy = {wobBands = wobbling(100, 100, 100), wobbleHz = 5, D = 20, meanRebound = 0.3}
  local shows, text = advice(bouncy)
  check("a wobble is named, with nothing more for the stops", shows("wobble_fmt") and shows("why_wobble_fmt")
    and not shows("why_brake_fmt") and not shows("why_wobble_high"), text)
  local fields = save()
  check("P and D come down by a fifth, nothing else", fields == "roll_d,roll_p" and fc[112].roll_p == 84
    and fc[112].roll_d == 16, fields)
  shows, text = advice({wobBands = wobbling(0, 0, 400), wobbleHz = 5})
  check("mostly at high throttle: said so", shows("why_wobble_high"), text)
  check("D 0 is left alone", save() == "roll_p")
  shows, text = advice({wobBands = wobbling(20, 20, 20), wobbleHz = 5})
  check("a rare wobble is no reason to change", saveEnabled == false and shows("wobble_none"), text)
  shows, text = advice({wobBands = wobbling(100, 100, 100), wobbleHz = 5, P = 60},
    {{axis = 1, key = "P", from = 105, to = 84}, {axis = 1, key = "P", from = 84, to = 60}})
  check("P is not lowered past half the pilot's own", saveEnabled == false and shows("why_p_min_fmt"), text)
end

print("Stops: more damping")
do
  local bouncy = {meanRebound = 0.2}
  local shows, text = advice(bouncy)
  check("a bounce asks for more P", shows("act_p_fmt") and shows("why_brake_fmt"), text)
  check("P 105 -> 126", save() == "roll_p" and fc[112].roll_p == 126, tostring(fc[112].roll_p))

  shows, text = advice(bouncy, {{axis = 1, key = "P", from = 75, to = 90},
    {axis = 2, key = "P", from = 75, to = 90}, {axis = 1, key = "P", from = 90, to = 105}})
  check("no more P past 1.5x the pilot's own", saveEnabled == false and shows("why_p_max_fmt"), text)
  advice(bouncy, {{axis = 1, key = "P", from = 75, to = 90}})
  check("a P set by hand starts again from that P", saveEnabled == true)

  shows, text = advice(bouncy, {{axis = 1, key = "P", from = 131, to = 105}})
  check("P lowered for a wobble is not raised again", saveEnabled == false and shows("why_lowered"), text)
  shows, text = advice({meanRebound = 0.2, P = 900})
  check("no P past the FC's limit", saveEnabled == false and shows("why_limit"), text)

  local capped = {meanRebound = 0.2, cappedStops = 10}
  shows, text = advice(capped)
  check("the gyro at its limit: gyro authority, not P", shows("act_authority_fmt") and shows("why_capped_fmt")
    and not shows("act_p_fmt"), text)
  check("authority 40 -> 50", save() == "roll_gyro_authority" and fc[BASE_CONFIG].roll_gyro_authority == 50)
  shows, text = advice({meanRebound = 0.2, cappedStops = 10, authority = 60}, {{axis = 1, key = "authority", from = 48, to = 60}})
  check("no more authority past 1.5x the pilot's own", saveEnabled == false and shows("why_authority_max_fmt"), text)
  shows, text = advice({meanRebound = 0.2, cappedStops = 10, authority = 90})
  check("no authority past 100%", saveEnabled == false and shows("why_limit"), text)
end

print("Stick: the gyro is told how fast the model turns")
do
  local shows, text = advice({stickLoss = 0.3, turnRate = 304})
  check("the gyro taking stick is named", shows("act_stick_fmt") and shows("why_stick_fmt"), text)
  check("half the turn measured first", save() == "roll_stick_rate"
    and fc[BASE_CONFIG].roll_stick_rate == 150, tostring(fc[BASE_CONFIG].roll_stick_rate))
  advice({stickLoss = 0.2, turnRate = 304, stickRate = 150})
  check("still taking stick: all of it", save() == "roll_stick_rate"
    and fc[BASE_CONFIG].roll_stick_rate == 300, tostring(fc[BASE_CONFIG].roll_stick_rate))
  advice({stickLoss = 0.05, turnRate = 304, stickRate = 150})
  check("half is enough: left alone", saveEnabled == false)
  shows, text = advice({stickLoss = 0.3, turnRate = 304, turnCorr = 0.6})
  check("too uneven to judge: no change", saveEnabled == false and shows("resp_uneven") and shows("why_uneven"), text)
  advice({stickLoss = 0.12, turnRate = 304, stickRate = 280})
  check("set already, close to the turn: left alone", saveEnabled == false)
  advice({stickLoss = 0.2, turnRate = 304, stickRate = 200})
  check("the model turns faster than it is set to: raised", saveEnabled == true)
  advice({stickLoss = 0.2, turnRate = 2500})
  check("nothing past the FC's limit", saveEnabled == false)
end
flightRoll, changeLog = nil, {}

print("pilotValue follows only an unbroken chain of Apply changes")
do
  local log = {{axis = 1, key = "P", from = 40, to = 48}, {axis = 1, key = "D", from = 100, to = 80},
    {axis = 1, key = "P", from = 48, to = 58}}
  check("follows the chain back", tuneHistory.pilotValue(log, 1, "P", 58) == 40)
  check("a different current value is the pilot's", tuneHistory.pilotValue(log, 1, "P", 65) == 65)
  check("another axis is not followed", tuneHistory.pilotValue(log, 2, "P", 58) == 58)
  check("no record: the current value", tuneHistory.pilotValue({}, 1, "P", 58) == 58)
end

-- A form focus call made while a dialog is open moves focus to the page
-- behind it: on a radio without a touch screen (X14) the dialog's buttons
-- can then not be reached, and Enter presses Save under it.
do
  local behind, before = 0, 0
  for i = 3, #uiOrder do
    local a, b, c = uiOrder[i - 2], uiOrder[i - 1], uiOrder[i]
    if a == "close" and b == "dialog" and c == "focus" then behind = behind + 1 end
    if a == "close" and b == "focus" and c == "dialog" then before = before + 1 end
  end
  check("the outcome dialog opens after the page is refocused, not before", behind == 0 and before > 0,
    behind .. " refocused behind the dialog, " .. before .. " before it")
end
print()
print(string.format("%d checks, %d failed", checks, failures))
os.exit(failures == 0 and 0 or 1)
