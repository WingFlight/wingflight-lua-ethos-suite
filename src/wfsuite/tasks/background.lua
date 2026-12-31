-- Wingflight background task.
--
-- Registered eagerly: a background task must be running from
-- the moment the script loads, so there is nothing to gain by deferring
-- system.registerTask() itself -- deferring a required-at-boot subsystem
-- just delays work that has to happen anyway. What IS deferred is this
-- file's own loadfile() chain (see "Staged loading" below): registration
-- happens on the very first tick either way, only the disk-IO-heavy part
-- moves off the frame that blocks the UI.
--
-- This subsystem owns the message bus lifecycle, the MSP transport/queue
-- lifecycle (tasks/msp/*), and connection/battery tracking (tasks/session.lua).
-- All of that is kept private: the system tool and dashboard widget may
-- only interact with MSP by publishing a message to the "msp.request"
-- topic on lib/bus.lua (see tasks/msp/queue.lua for the message shape and
-- lib/msp_pid_tuning.lua for an example of building one), and may only
-- learn about connection/battery state via the "session.update" topic (see
-- tasks/session.lua). This module never reads or writes anything
-- belonging to the system tool or the dashboard widget.
--
-- Staged loading: on device, this file's loadfile() chain -- bus/
-- settingsStore/session/etc, each its own disk-open+compile, not CPU work
-- -- measured ~1s+ (see main.lua's boot timing). Prior to this, everything
-- below loaded synchronously at module-load time, before init() was even
-- called, blocking whatever frame loadfile("tasks/background.lua")() ran
-- in for that whole ~1s straight -- a visible stutter on real hardware
-- even though the PC simulator's near-zero disk latency never showed it.
-- loadSteps below is that same chain (minus bus.lua -- see taskInit())
-- reordered into a plain list of closures; this file's own module-load
-- time is now near-instant (nothing but function definitions), and
-- system.registerTask() happens on the first tick same as before.
--
-- Two things pace how/when loadSteps actually runs, in the order they
-- were found necessary -- and one thing that was tried and reverted:
--
-- 1. BOOT_DEFER_S: taskWakeup() does nothing at all -- not even one step
--    -- until this many seconds have passed since taskInit(). Ethos's own
--    boot sequence (other widgets/tasks loading, initial screen paint) is
--    itself heavy disk/CPU competition during that same window, and this
--    file's loadfile() chain was fighting that contention rather than
--    waiting it out. Confirmed on device: tasks/session.lua's own load
--    (the single biggest step) dropped from ~1.0s while contending with
--    the boot storm to ~0.68s once deferred past it -- back to the same
--    number measured with no staging at all.
-- 2. Once past the defer window, taskWakeup() runs the remaining steps
--    back to back, and yields to the next tick only when a call has used
--    LOAD_INSTRUCTION_LIMIT percent of the instructions Ethos allows it
--    (it aborts the call at 100%). Nothing is split finer than that:
--    An earlier version DID split further, spending only up to a small
--    time budget per call and yielding the rest to later ticks, on the
--    theory that system.registerTask()'s wakeup() cadence might still be
--    frame-rate-like even post-defer. Measured on device: 12 steps whose
--    own costs summed to ~1.15s took 7.5s of *wall time* across 4 calls
--    to finish -- ~6.3s of that was pure idle time between calls, for no
--    smoothing benefit, because wakeup() cadence turned out to be sparse
--    (multi-second gaps) even in steady state, not just during the boot
--    storm. Budgeting per call only helps when ticks are frequent enough
--    that spreading work finely reduces the worst single block; here the
--    scarce resource was getting a tick at all, not CPU time once one
--    arrived, and tasks/session.lua's own single step (~0.68s) already
--    exceeded any reasonably small budget by itself regardless. Once the
--    defer has already bought contention-free disk access, there's
--    nothing left to spread the remaining ~1.1-1.2s across.
-- 3. bus.lua itself loads synchronously in taskInit(), before either of
--    the above -- see taskInit() for why: the "msp.request" subscription
--    it sets up needs to exist for the *entire* defer+load window, not
--    just once loadSteps starts.
--
-- taskInit() otherwise stays trivial: whether Ethos calls `init`
-- synchronously inside registerTask() or on a later tick isn't
-- documented, so nothing here can assume which -- only taskWakeup() is
-- unambiguously a per-tick callback. All the real first-time setup that
-- used to live in taskInit() now lives in runDeferredInit(), invoked from
-- taskWakeup() the tick loadSteps finishes.
--
-- Until loadSteps finishes, mspQueue/session/etc are all nil -- nothing
-- in taskWakeup() runs until then, and neither does publishTaskStatus(),
-- so "task.status" (which the app already treats as "background task is
-- ready" -- see lib/bus.lua's header on why that topic is retained) simply
-- fires later than before instead of firing against half-loaded state.
-- The one thing that starts before loadSteps finishes -- before the defer
-- window even starts, in fact -- is the "msp.request" subscription
-- (bus.lua, taskInit()): deliberately early, and buffered rather than
-- handled inline, so a request published while the defer/load window is
-- still in progress isn't silently dropped (lib/bus.lua doesn't retain/
-- replay "msp.request" the way it does "task.status"). See
-- pendingMspRequests below.

local bus, settingsStore, debugLog, mspCommon, mspTransportSelect, Scheduler,
      telemetrySensors, mspQueue, session, tuneHistory, audioEvents, statusToasts,
      scheduler, overrideKeepalive, taskWatchdog, watchdog

local requireModule = package.loaded["wfsuite.lib.require"] or assert(loadfile("lib/require.lua"))()

local TASK_STATUS_INTERVAL = 0.5
local MEMORY_LOG_INTERVAL = 5
-- The same 3 s the tool waits for a heartbeat (app/tool.lua's
-- TASK_STATUS_TIMEOUT): the pipeline is rebuilt at the moment the task would
-- otherwise start being reported as missing.
local WATCHDOG_STALL_SECONDS = 3
-- Cheap: a couple of model.getModule()/:enable() field reads, no loadfile
-- -- see checkTransportChange() below for why this can be polled instead
-- of driven off a specific model/module-change event.
local TRANSPORT_RECHECK_INTERVAL = 2

local protocol -- "sport"|"crsf", set at init and kept current by
                -- checkTransportChange() below; see tasks/msp/transport_select.lua
local moduleNumber -- RF module bay (0 = internal, 1 = external) the current "sport"
                    -- transport is bound to; kept alongside protocol since two
                    -- module bays can both report "sport" (see transport_select.lua)
local transport -- kept current alongside protocol; passed through so session.lua can drive
                 -- protocol-specific sensor work (e.g. tasks/elrs_sensors.lua's
                 -- custom-telemetry frame pop) without a second loadfile of it
local simSensors -- tasks/sim_sensors.lua, loadfile'd (see runDeferredInit below) only when
                  -- system.getVersion().simulation == true -- stays nil, and the
                  -- module itself is never parsed/loaded, on real hardware
local lastTaskStatusAt = nil
local lastMemoryLogAt = nil
local memoryLogsEnabled = false
-- Loaded at the call site, not here: see the note in lib/stack_probe.lua for
-- why it is not folded into lib/memstats.lua.
local stackProbe

-- Buffered here (see the header comment above) rather than handled inline,
-- because mspQueue/session -- which the real handler needs -- don't exist
-- yet when bus.subscribe("msp.request", ...) first runs. Drained by
-- runDeferredInit() once both do.
local pendingMspRequests = {}
local mspRequestsReady = false

local function handleMspRequest(message)
  if message and message.clearQueue then
    mspQueue:clear()
    if not message.command then return end
  end
  if message and message.sessionBatteryProfile ~= nil and type(session.setBatteryProfile) == "function" then
    local originalProcessReply = message.processReply
    local selectedProfile = message.sessionBatteryProfile
    message.processReply = function(msg, buf)
      session.setBatteryProfile(selectedProfile)
      if originalProcessReply then originalProcessReply(msg, buf) end
    end
  end
  mspQueue:add(message)
end

local function onMspRequestReceived(message)
  if mspRequestsReady then
    handleMspRequest(message)
  else
    pendingMspRequests[#pendingMspRequests + 1] = message
  end
end

-- The heartbeat, every 0.5 s: one table, refreshed in place. Its subscribers
-- copy its fields or read updatedAt, and a stopped task stops refreshing it.
-- An unload publishes a table of its own, so this one only ever says running.
local taskStatus = {running = true, protocol = nil, updatedAt = 0, revivals = 0}

local function publishTaskStatus(now)
  lastTaskStatusAt = now or os.clock()
  taskStatus.protocol = protocol
  taskStatus.updatedAt = lastTaskStatusAt
  taskStatus.revivals = watchdog.revivals
  bus.publish("task.status", taskStatus)
end

local function logMemoryUsage(now)
  if not memoryLogsEnabled then return end
  if lastMemoryLogAt and (now - lastMemoryLogAt) < MEMORY_LOG_INTERVAL then return end

  lastMemoryLogAt = now

  local mem = system.getMemoryUsage and system.getMemoryUsage() or {}
  -- Fed the RAW field, deliberately, not `or 0`: the minimum has to be able to
  -- say "never reported" separately from "reported zero". See
  -- lib/stack_probe.lua.
  stackProbe = stackProbe or requireModule("lib/stack_probe.lua")
  stackProbe.note(mem.mainStackAvailable)

  print(string.format(
    "[bgtask mem] lua=%.1fKB ramAvail=%.1fKB luaRamAvail=%.1fKB bmpRamAvail=%.1fKB stackAvail=%.1fKB %s %s",
    collectgarbage("count"),
    (mem.ramAvailable or 0) / 1024,
    (mem.luaRamAvailable or 0) / 1024,
    (mem.luaBitmapsRamAvailable or 0) / 1024,
    (mem.mainStackAvailable or 0) / 1024,
    stackProbe.formatStackFields(bus.maxPublishDepth and bus.maxPublishDepth() or 0),
    stackProbe.formatPaintFields()
  ))
end

-- Optional subtasks (#2976): modules that many pilots never need, loaded only once the settings
-- ask for them. settings.update only notes what a module needs (`pending`); runWakeup() loads it
-- with loadOptional(), one a tick, after the beat and only when the tick has room, for two
-- reasons. The update often comes from a page's Save, which is already close to its instruction
-- limit. And what the task loads while its capture is on is what unloadTask() lets go of again,
-- with the module's subscriptions. The rules, kept in one place for every such subtask:
--   * a request holds only the values the module reads, never the snapshot itself, so a load
--     that has to wait keeps no settings table alive (bin/settings_retention);
--   * every settings.update replaces the request, and drops it when the settings no longer ask;
--   * a failed load keeps the request, so a later tick tries again;
--   * the latest request is handed over, read after the load;
--   * unloadTask() drops the requests and the modules.
-- Once loaded, a module follows settings.update itself and stays loaded until the task unloads.
-- Each has setTelemetrySensors(), setSettings() and wakeup(protocol); `run` is its job.
-- Telemetry logging, the CSV log of each flight in LOGS:/wfsuite/telemetry: on by default.
-- `idle` is what the module is given when its request was taken back while it loaded (the pilot
-- saved the switch off): the settings that keep it off. A module given nil would take its own
-- default, which for logging is on.
local optionalLogging = {path = "tasks/logging.lua", job = "logging",
  idle = {general = {telemetry_logging = false}}}
-- Switch announcements: about 7 kB of Lua heap, and most pilots configure none.
local optionalSwitches = {path = "tasks/audio_switches.lua", job = "audio_switches", idle = {switches = {}}}
-- The order in which waiting modules load, one a tick.
local OPTIONAL = {optionalLogging, optionalSwitches}

local function onSettingsUpdate(snapshot)
  memoryLogsEnabled = settingsStore.memoryLogsEnabled(snapshot)
  if not optionalLogging.module then
    optionalLogging.pending = settingsStore.loggingEnabled(snapshot) and {general = {telemetry_logging = true,
      log_sample_interval = settingsStore.loggingSampleInterval(snapshot)}} or nil
  end
  if not optionalSwitches.module then
    optionalSwitches.pending = settingsStore.audioSwitchesConfigured(snapshot)
      and {switches = settingsStore.audioSwitches(snapshot)} or nil
  end
end

-- The active model's receiver protocol (S.Port <-> CRSF/ELRS) can change
-- without a model switch, when the pilot enables another RF module, and Ethos
-- calls this task's `init` only at boot and on a model switch.
--
-- Detect-and-hold: only ACTS when detect()'s answer actually differs from
-- the held `protocol` -- but still polls detect() itself every tick this
-- runs (via TRANSPORT_RECHECK_INTERVAL), rather than gating that polling
-- behind a separate model.path()/module-enable comparison. That gate was
-- tried and reverted: detect() can legitimately return a *transient*
-- "sport" fallback (external module enabled but its CRSF telemetry source
-- not populated yet -- see tasks/msp/transport_select.lua) while
-- model.path()/module-enable state itself never changes again, which would
-- leave protocol wrongly stuck for the rest of the session with a gate in
-- front of the retry. detect() itself now reads stable model-config values
-- (which RF module bay is *enabled*), not a telemetry source's mere
-- presence, so polling it plainly can't cause the flapping the RSSI-
-- presence version could.
local function checkTransportChange()
  local detected, detectedModule = mspTransportSelect.detect()
  if detected == protocol and detectedModule == moduleNumber then return end

  -- Drop whatever the old transport had in flight before swapping -- a
  -- half-sent MSPv2 chunk (or its expected reply) means nothing to the new
  -- transport. Queue:clear() drains it through the *old* transport (still
  -- set on mspCommon at this point) before setTransport() below replaces it.
  mspQueue:clear()
  protocol = detected
  moduleNumber = detectedModule
  transport = mspTransportSelect.load(protocol, moduleNumber)
  mspCommon.setTransport(transport)
  if telemetrySensors then telemetrySensors.reset() end
  print("[bgtask] transport changed: " .. tostring(protocol) .. " (module " .. tostring(moduleNumber) .. ")")
end

-- Everything taskInit() used to do synchronously, now deferred until
-- loadSteps (below) finishes -- see the header comment for why.
-- Printing an error must not be able to raise: an error object with a
-- __tostring metamethod that raises would turn a report into a second failure.
local function errorText(err)
  local ok, text = pcall(tostring, err)
  if ok and type(text) == "string" then return text end
  return "<error of type " .. type(err) .. ">"
end

-- The one registration path, shared by runDeferredInit() and by the revival
-- below.
-- The subtasks' callbacks, made once: registerSubtasks() runs again on every
-- model switch and watchdog revival. Each reads the module as it is then.
local function runSession() session.wakeup(mspQueue, protocol, transport, simSensors) end
local function runLogging() optionalLogging.module.wakeup(protocol) end
local function runTuneHistory() tuneHistory.wakeup() end
local function runAudioEvents() audioEvents.wakeup() end
local function runAudioSwitches() optionalSwitches.module.wakeup(protocol) end
optionalLogging.run, optionalSwitches.run = runLogging, runAudioSwitches
local function runStatusToasts()
  if statusToasts then statusToasts.wakeup() end
end
local function runSimSensors() simSensors.wakeup() end

-- Background bytecode pass (#2977): one source per step, and only while the model is known to be
-- disarmed. The session tells us through session.update.
local luacPass = nil
-- Facts that last until the radio restarts. They sit at the top of this chunk, which an unload does
-- not run again: unloadTask throws the task's state away, and a reloaded task must still know them
-- (CodeRabbit, #2987). There is no shared suite table (main.lua) to keep them in.
local BOOT_FACTS = {seenArmed = false, restartNeeded = false}
local function bootFacts()
  return BOOT_FACTS
end
local luacState = {isArmed = nil, connected = false, seenArmed = BOOT_FACTS.seenArmed}
local function luacIdle()
  return requireModule("lib/luac_pass.lua").idle(luacState)
end
local function onSessionForLuac(snapshot)
  if type(snapshot) ~= "table" then return end
  luacState.isArmed = snapshot.isArmed
  luacState.connected = snapshot.connected == true
  if snapshot.isArmed == true or snapshot.armedUnconfirmed == true then
    luacState.seenArmed = true
    bootFacts().seenArmed = true
  end
end
-- The pass reports to the dashboard over "luac.progress": after every compile, and every five
-- seconds while a restart is still needed, so a dashboard opened later gets the notice too.
local luacLastPublish = -math.huge
local function publishLuacProgress(result)
  local processed, total = luacPass.progress()
  -- A pass of this boot that compiled, or the sources loaded at boot: the notice holds until the
  -- radio restarts, also when this task was unloaded and a new pass finds the bytecode in place.
  if luacPass.restartNeeded() then bootFacts().restartNeeded = true end
  local state = {
    running = result == "compiled",
    processed = processed,
    total = total,
    restartNeeded = bootFacts().restartNeeded,
  }
  state.notice = requireModule("lib/luac_pass.lua").notice(state)
  luacLastPublish = os.clock()
  bus.publish("luac.progress", state)
end
-- Set while the last published state was "compiling": the pass then has to say when it pauses, or
-- the dashboard keeps the progress banner through the pause (CodeRabbit, #2987).
local luacShowingProgress = false
-- The source list is walked one directory per tick, so no callback exceeds the instruction limit.
local luacListing = nil
local function runLuacPass()
  if luacPass == nil then
    -- The listing reads the suite folder, so it waits for the same idle state as the pass.
    if not luacIdle() then return end
    local precompile = requireModule("lib/luac_precompile.lua")
    if luacListing == nil then luacListing = precompile.newListing() end
    if not luacListing.step() then return end
    luacPass = precompile.new(luacIdle, luacListing)
  end
  local result = nil
  if not luacPass.isDone() then result = luacPass.step() end
  local settled = result ~= nil and result ~= "compiled" and result ~= "done" and luacShowingProgress
  if result == "compiled" then luacShowingProgress = true end
  if settled or result == "done" then luacShowingProgress = false end
  if result == "compiled" or result == "done" or settled or (bootFacts().restartNeeded and os.clock() - luacLastPublish >= 5) then
    publishLuacProgress(result)
  end
end

local function registerSubtasks()
  scheduler:clear()
  scheduler:add("transport_recheck", TRANSPORT_RECHECK_INTERVAL, checkTransportChange)
  scheduler:add("session", 0.05, runSession)
  if optionalLogging.module then scheduler:add("logging", 0.25, runLogging) end
  -- Its waits are timed: "session.update" alone may not come again in time
  scheduler:add("tune_history", 0.5, runTuneHistory)
  scheduler:add("audio_events", 0.25, runAudioEvents)
  if optionalSwitches.module then scheduler:add("audio_switches", 0.25, runAudioSwitches) end
  if statusToasts then scheduler:add("status_toasts", 0.25, runStatusToasts) end
  scheduler:add("luac_pass", 0.25, runLuacPass)

  -- Only ever loadfile'd/scheduled here, behind this one check -- see
  -- tasks/sim_sensors.lua's own header for why it costs nothing otherwise.
  if system.getVersion().simulation == true then
    simSensors = simSensors or requireModule("tasks/sim_sensors.lua")
    scheduler:add("sim_sensors", simSensors.interval, runSimSensors)
  end
end

-- The tick stopped completing while the task is still being called (issue
-- #2363): the transport is kept, queue and scheduler are rebuilt on top of it.
-- No bus.subscribe here -- those belong to the task's lifetime, not to the
-- pipeline, and re-subscribing would make every revival a duplicate handler.
local function revivePipeline(now)
  watchdog:noteRevival()
  -- The replacement goes in FIRST: a cleared message's errorHandler may publish
  -- a new MSP request synchronously, and that request belongs to the queue that
  -- is still around afterwards -- otherwise it lands in the old one and is
  -- dropped with it, unanswered and without an error.
  local oldQueue = mspQueue
  mspQueue = requireModule("tasks/msp/queue.lua").new(mspCommon, debugLog)
  scheduler = Scheduler.new()
  registerSubtasks()
  -- Whoever is waiting has to be told: a page whose reply is dropped would
  -- otherwise wait for it forever.
  local cleared, clearErr = pcall(oldQueue.clear, oldQueue)
  if not cleared then
    print("[bgtask] old queue clear failed: " .. errorText(clearErr))
  end
  watchdog:beat()
  publishTaskStatus(now)
  print("[bgtask] pipeline rebuilt after a stalled tick (revival " ..
    watchdog.revivals .. ")")
end

local function runDeferredInit()
  transport, protocol, moduleNumber = mspTransportSelect.select()
  mspCommon.setTransport(transport)
  session.setTelemetrySensors(telemetrySensors)
  local initialSettings = settingsStore.load()
  audioEvents.setSettings(initialSettings)
  onSettingsUpdate(initialSettings)
  bus.subscribe("settings.update", onSettingsUpdate)

  mspRequestsReady = true
  for i = 1, #pendingMspRequests do
    handleMspRequest(pendingMspRequests[i])
  end
  pendingMspRequests = {}

  registerSubtasks()

  -- Published last, once mspQueue/msp.request/scheduler jobs are all
  -- actually live -- see the header comment on why other subsystems
  -- already treat this as the "background task is ready" signal.
  publishTaskStatus()
end

-- Run by taskWakeup() in as few calls as the instruction limit allows, once
-- past the boot-storm defer window -- see the header comment above. mspQueue/
-- session/audio_events are all handed the
-- bus/settingsStore/debugLog/mspCommon instances already loaded earlier
-- in this same list explicitly, rather than loadfile()'ing their own
-- copies -- see the note atop tasks/msp/queue.lua and tasks/session.lua
-- for why: loadfile() has no require()-style caching, so every redundant
-- loadfile() of the same small shared module was paying real disk-open/
-- compile cost on device even though the module itself self-caches via
-- package.loaded.
-- Only the plain, no-argument loadfile() calls below go through
-- requireModule() (lib/require.lua) -- session/audioEvents instead take this file's own already-loaded
-- bus/settingsStore/debugLog instances as chunk arguments
-- (`loadfile(path)(bus, settingsStore, ...)`), exactly the dependency-
-- injection this header comment already describes. requireModule() caches
-- by path alone, so routing a parameterized call through it would
-- silently return the *first* call's result on any later call with
-- different arguments -- left on plain loadfile() (each only ever called
-- once here regardless). logging and audio_switches are not in this list:
-- see `OPTIONAL` above.
local loadSteps = {
  function()
    settingsStore = requireModule("lib/settings_store.lua")
  end,
  function()
    debugLog = requireModule("lib/debug_log.lua")
  end,
  function()
    mspCommon = requireModule("tasks/msp/common.lua")
  end,
  function()
    mspTransportSelect = requireModule("tasks/msp/transport_select.lua")
  end,
  function()
    Scheduler = requireModule("tasks/scheduler.lua")
    scheduler = Scheduler.new()
  end,
  function()
    taskWatchdog = requireModule("lib/task_watchdog.lua")
    watchdog = taskWatchdog.new(WATCHDOG_STALL_SECONDS)
  end,
  function()
    telemetrySensors = requireModule("lib/telemetry_sensors.lua")
  end,
  function()
    mspQueue = requireModule("tasks/msp/queue.lua").new(mspCommon, debugLog)
  end,
  function()
    session = assert(loadfile("tasks/session.lua"))(bus, settingsStore, debugLog)
  end,
  function()
    -- Follows "session.update"; registerSubtasks() clocks its timed waits
    tuneHistory = assert(loadfile("tasks/tune_history.lua"))(bus)
  end,
  function()
    audioEvents = assert(loadfile("tasks/audio_events.lua"))(bus, settingsStore)
  end,
  -- FC alerts as system toasts, Ethos 26.2+ only: without system.toast the task has nothing
  -- to do, so its file is not loaded there (#2976). The test is lib/status_alert.lua's
  -- toastAvailable(), written out so that the check loads nothing either: that module is
  -- larger than the task, and the dashboard loads it itself when it draws the banner.
  function()
    if type(system) == "table" and type(system.toast) == "function" then
      statusToasts = requireModule("tasks/status_toasts.lua")
    end
  end,
}
local loadStepIndex = 1
local loadComplete = false

-- Optional Ethos 26.1.3+ instruction budget; older radios load in one go.
local getInstructionsUsage = system and system.getInstructionsUsage
local LOAD_INSTRUCTION_LIMIT = 50

-- Loads the first optional subtask that is asked for, if the tick has room (see `OPTIONAL`).
local function loadOptional()
  for i = 1, #OPTIONAL do
    local entry = OPTIONAL[i]
    if entry.pending then
      if getInstructionsUsage and getInstructionsUsage() >= LOAD_INSTRUCTION_LIMIT then return end
      -- Load first: a failed load keeps the request, so a later tick tries again.
      local ok, module = pcall(requireModule, entry.path)
      if not ok then
        if not entry.failed then
          entry.failed = true
          print("[bgtask] loading " .. entry.path .. " failed: " .. errorText(module))
        end
        return
      end
      entry.failed, entry.module = nil, module
      -- The latest request, read after the load: a Save made while it ran is not lost. Nothing
      -- pending means the settings no longer ask for the module, and it gets its idle settings.
      local request = entry.pending
      entry.pending = nil
      module.setTelemetrySensors(telemetrySensors)
      module.setSettings(request or entry.idle)
      scheduler:add(entry.job, 0.25, entry.run)
      return
    end
  end
end

-- Boot-storm defer: don't even attempt the first load step until
-- BOOT_DEFER_S has passed since this task's init(). The previous commit
-- found taskWakeup()'s own cadence unpredictably slow specifically during
-- the boot window -- Ethos is doing its own heavy disk/CPU work then too
-- (other widgets/tasks loading, initial screen paint), and this file's
-- loadfile() chain was competing with that rather than waiting it out.
-- Idling first, then loading once the radio has actually finished
-- booting, sidesteps that contention instead of trying to survive it.
-- Tested at both 2s and 5s on device: the same ~2/3 of boots still showed
-- tasks/session.lua's own load elevated (~1.0s vs. the clean ~0.68s) at
-- either value, with no improvement from the extra 3s wait -- pointing at
-- intermittent SD-card I/O latency (wear-leveling/GC/flash jitter) rather
-- than a fixed-duration boot storm this can wait out. Left at 2s since 5s
-- measured no benefit; not expected to fully eliminate the remaining
-- variance, but the delay itself isn't worth paying further for.
local BOOT_DEFER_S = 2.0
local bootDeferUntil

-- Ethos calls `init` again on every model switch, in the same Lua state: the
-- modules, their bus subscriptions and the settings are all still there. Doing
-- the first-time setup again would add a second handler for each subscription
-- and spend most of a callback's instruction limit, so only what belongs to the
-- model that was left is dropped here.
local function resumeAfterModelSwitch()
  -- Through the old transport, as in checkTransportChange().
  mspQueue:clear()
  transport, protocol, moduleNumber = mspTransportSelect.select()
  mspCommon.setTransport(transport)
  telemetrySensors.reset()
  session.onModelSwitch()
  -- Makes it look its switch sources up again. Nothing is read here: settings.ini is the radio's,
  -- not the model's, settings.update keeps the module's switches current, and a read while the
  -- store holds no copy (after a Save) would parse the whole file in this callback.
  if optionalSwitches.module then optionalSwitches.module.reset() end
  lastMemoryLogAt = nil
  -- A fresh window rather than a minimum from the previous model. Guarded: if
  -- no line was ever logged, the probe was never loaded.
  if stackProbe then stackProbe.reset() end
  -- A tick cut off by the switch is not a stall.
  watchdog:beat()
  registerSubtasks()
  publishTaskStatus()
end

local started = false -- the one-time part of taskInit() has run

-- Every suite's background task on the radio (Rotorflight, Wingflight,
-- Gripora...) has an entry in this one table, under its own name, and none of
-- them needs to know which others are installed. All Lua scripts share one
-- heap, and Ethos stops calling a task when the pilot switches to a model that
-- has it turned off, but what the task loaded stays: one switch between a
-- Rotorflight and a Wingflight model held both suites' tasks, about 330 KB
-- (X20RS simulator, Ethos 26.2.1). So each task stamps `tick` on every wakeup,
-- and a running task calls `unload` on any other whose tick has gone stale.
-- The entry's fields are the contract between suites: keep them as they are.
local SUITE_TASKS_KEY = "ethos.suite.tasks"
local SUITE_NAME = "wfsuite"
-- Well past any gap between two wakeups of a running task (the tool already
-- reports the task missing after 3 s): unloading a task that is still running
-- would only make it load again.
local STALE_SECONDS = 10
local SWEEP_INTERVAL = 2

local suiteTasks = package.loaded[SUITE_TASKS_KEY]
if type(suiteTasks) ~= "table" then
  suiteTasks = {}
  package.loaded[SUITE_TASKS_KEY] = suiteTasks
end
local suiteEntry = {tick = nil, loaded = false, unload = nil}
suiteTasks[SUITE_NAME] = suiteEntry
local lastSweepAt = nil

-- The modules (package.loaded keys) the task's callbacks loaded, and the
-- subscriptions made there (topic, handler, owning module), recorded by
-- lib/require.lua and lib/bus.lua while the task runs. A module another
-- subsystem loaded first is not in them.
local requireCapture = package.loaded["wfsuite.lib.require_capture"]
local capturedKeys = {}
local capturedSubscriptions = {}

-- bus is loaded before the capture starts (taskInit, taskWakeup), so that
-- what startTask() loads has its subscriptions recorded too.
local function captureOn()
  if requireCapture then requireCapture.set(capturedKeys) end
  if bus and bus.capture then bus.capture(capturedSubscriptions) end
end

local function captureOff()
  if requireCapture then requireCapture.set(nil) end
  if bus and bus.capture then bus.capture(nil) end
end

-- The tool's "app.state": while it is open its pages may be using modules
-- the task loaded, so the task is not unloaded then.
local appOpen = false
local function onAppState(state)
  appOpen = state ~= nil and state.running == true
  -- The bytecode pass waits while the tool is open (Motor Override, the setup wizard).
  luacState.toolOpen = appOpen
end

-- Deliberately kept to trivial, near-instant work -- see the header comment
-- on why: everything else real happens in taskWakeup(), the one callback here
-- unambiguously driven per-tick by Ethos.
local function startTask()
  started = true
  suiteEntry.loaded = true
  loadStepIndex = 1
  loadComplete = false
  bootDeferUntil = os.clock() + BOOT_DEFER_S

  -- bus.lua loads here, synchronously, rather than as a deferred/staged
  -- step below -- the "msp.request" subscription (and pendingMspRequests
  -- buffer) needs to exist for the ENTIRE defer+load window, not just once
  -- loadSteps itself starts running post-defer. Cheap, unlike the rest of
  -- this file's loadfile() chain, so doing it here doesn't reintroduce the
  -- blocking BOOT_DEFER_S is otherwise there to avoid.
  mspRequestsReady = false
  for i = #pendingMspRequests, 1, -1 do pendingMspRequests[i] = nil end
  bus = requireModule("lib/bus.lua")
  bus.subscribe("msp.request", onMspRequestReceived)
  bus.subscribe("app.state", onAppState)
  -- The bytecode pass must know when the model is armed.
  bus.subscribe("session.update", onSessionForLuac)
  -- Re-sends timed bench overrides (servo/mode) so they lapse on the FC if
  -- the radio goes away. Idle (one next() check) when nothing is held.
  overrideKeepalive = requireModule("lib/override_keepalive.lua")
end

-- Called by another suite's task once this one's tick is stale. Lets go of
-- everything the task loaded, and the next wakeup, if one comes, starts it
-- again from nothing. Returns false, and changes nothing, while the tool is
-- open (or without lib/require.lua's capture, which says what to let go of).
local function unloadTask()
  if appOpen or not requireCapture then return false end
  if mspQueue then pcall(mspQueue.clear, mspQueue) end
  luacPass = nil
  luacListing = nil
  for i = 1, #OPTIONAL do
    local entry = OPTIONAL[i]
    entry.module, entry.pending, entry.failed = nil, nil, nil
  end
  luacState = {isArmed = nil, connected = false, seenArmed = BOOT_FACTS.seenArmed}
  if bus then
    bus.unsubscribe("settings.update", onSettingsUpdate)
    bus.unsubscribe("msp.request", onMspRequestReceived)
    bus.unsubscribe("app.state", onAppState)
    bus.unsubscribe("session.update", onSessionForLuac)
    -- A module the tool or the dashboard asked for too stays, with its
    -- subscriptions; it is not loaded again, so nothing is added twice.
    for i = 1, #capturedSubscriptions, 3 do
      local owner = capturedSubscriptions[i + 2]
      if owner == false or not requireCapture.isShared(owner) then
        bus.unsubscribe(capturedSubscriptions[i], capturedSubscriptions[i + 1])
      end
    end
  end
  for i = #capturedSubscriptions, 1, -1 do capturedSubscriptions[i] = nil end
  for i = 1, #capturedKeys do
    local key = capturedKeys[i]
    if not requireCapture.isShared(key) then
      package.loaded[key] = nil
      requireCapture.forget(key)
    end
  end
  for i = #capturedKeys, 1, -1 do capturedKeys[i] = nil end
  -- A shared handler kept below must not keep pointing at these lists: the
  -- next start fills the same tables again.
  if bus and bus.detachCapture then bus.detachCapture(capturedSubscriptions, capturedKeys) end
  for i = #pendingMspRequests, 1, -1 do pendingMspRequests[i] = nil end
  debugLog, mspCommon, mspTransportSelect, Scheduler, telemetrySensors, mspQueue = nil, nil, nil, nil, nil, nil
  session, tuneHistory, audioEvents, statusToasts = nil, nil, nil, nil
  scheduler, overrideKeepalive, taskWatchdog, watchdog, simSensors, stackProbe = nil, nil, nil, nil, nil, nil
  transport, protocol, moduleNumber = nil, nil, nil
  lastTaskStatusAt, lastMemoryLogAt = nil, nil
  started, loadComplete, mspRequestsReady, appOpen = false, false, false, false
  loadStepIndex = 1
  suiteEntry.loaded = false
  -- Retained: what the tool and the dashboard see next must not say running.
  if bus then bus.publish("task.status", {running = false, updatedAt = os.clock()}) end
  print("[bgtask] unloaded: not called for " .. STALE_SECONDS .. " s, another suite's task is running")
  return true
end
suiteEntry.unload = unloadTask

-- Unloads the other suites' tasks that have stopped being called. No table is
-- built: pairs() over a handful of entries, every SWEEP_INTERVAL.
local function unloadStaleSuiteTasks(now)
  if lastSweepAt and (now - lastSweepAt) < SWEEP_INTERVAL then return end
  lastSweepAt = now
  for name, other in pairs(suiteTasks) do
    if other ~= suiteEntry and type(other) == "table" and other.loaded == true
        and type(other.tick) == "number" and (now - other.tick) > STALE_SECONDS
        and type(other.unload) == "function" then
      local ok, err = pcall(other.unload)
      if not ok then
        print("[bgtask] unloading " .. tostring(name) .. "'s task failed: " .. errorText(err))
      end
    end
  end
end

local function runInit()
  if started then
    -- Not complete: the first load is still under way and simply carries on.
    if loadComplete then resumeAfterModelSwitch() end
  else
    startTask()
  end
end

local function taskInit()
  bus = bus or requireModule("lib/bus.lua")
  captureOn()
  local ok, err = pcall(runInit)
  captureOff()
  if not ok then error(err, 0) end
end

local function runWakeup(now)
  -- Unloaded while Ethos still calls it: start again as after boot.
  if not started then startTask() end
  if not loadComplete then
    if now < bootDeferUntil then
      -- Still inside the boot-storm defer window -- do nothing at all,
      -- not even a step, until it passes.
      return
    end
    -- Past the defer window: see point 2 of the header comment.
    while loadStepIndex <= #loadSteps do
      loadSteps[loadStepIndex]()
      loadStepIndex = loadStepIndex + 1
      if getInstructionsUsage and getInstructionsUsage() >= LOAD_INSTRUCTION_LIMIT then return end
    end
    -- runDeferredInit() needs the settings; they are read a slice per tick.
    if not settingsStore.loadStep() then return end
    loadComplete = true
    runDeferredInit()
    return
  end

  if watchdog:due(now) then revivePipeline(now) end
  watchdog:start(now)
  -- Queue:wakeup() is processQueue() under pcall: an error from a page's reply
  -- callback or from the transport is printed and the message retired, instead
  -- of skipping scheduler:wakeup() below for this tick -- and for every tick, if
  -- it repeats (issue #2363). The scheduler guards each subtask the same way
  -- (tasks/scheduler.lua).
  mspQueue:wakeup()
  scheduler:wakeup()
  -- Only a tick that got this far ran its whole pipeline.
  watchdog:beat()
  overrideKeepalive.tick(now)
  -- An optional subtask the settings ask for loads in this tick if it has room left, after the
  -- beat, and its job runs from the next one.
  loadOptional()
  logMemoryUsage(now)
  if not lastTaskStatusAt or (now - lastTaskStatusAt) >= TASK_STATUS_INTERVAL then
    publishTaskStatus(now)
  end
  -- Reads settings.ini again after a page saved it; nothing to do otherwise.
  settingsStore.loadStep()
end

local function taskWakeup()
  local now = os.clock()
  suiteEntry.tick = now
  unloadStaleSuiteTasks(now)
  bus = bus or requireModule("lib/bus.lua")
  -- The capture must end with the call, also when it raises: left on, it would
  -- record what the tool and the dashboard load next as the task's.
  captureOn()
  local ok, err = pcall(runWakeup, now)
  captureOff()
  if not ok then error(err, 0) end
end

local function taskEvent()
end

local function init()
  system.registerTask({
    key = "wf2bg",
    name = "Wingflight [Background]",
    init = taskInit,
    wakeup = taskWakeup,
    event = taskEvent,
  })
end

return {init = init}
