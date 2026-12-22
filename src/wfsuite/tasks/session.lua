-- Minimal connection + battery-state tracking, owned by the background
-- task. Loaded by tasks/background.lua, which passes it the *same* mspQueue
-- instance it created (never a second loadfile()'d copy -- see the note in
-- tasks/msp/queue.lua about why that breaks), plus the active transport
-- protocol name ("sport"|"crsf") for lib/telemetry_sensors.lua and the
-- transport instance itself (for tasks/elrs_sensors.lua's custom-telemetry
-- frame pop on CRSF -- also never loadfile'd a second time; this file is
-- its sole owner, same as lib/frsky_sensors.lua's FrskySensors instance).
--
-- bus/settingsStore/debugLog below are likewise the instances
-- tasks/background.lua already loaded for itself, passed in as the three
-- args to this chunk (loadfile("tasks/session.lua")(bus, settingsStore,
-- debugLog)) rather than loadfile()'d again here. All three self-cache via
-- package.loaded, so a second loadfile() wouldn't have been a correctness
-- bug -- but loadfile() pays real disk-open/compile cost every call
-- regardless of that cache, and on device that cost is the dominant
-- contributor to background.lua's eager-load time (see main.lua's boot
-- timing), not any one file's parse cost.
--
-- Owns a private `session` table -- nothing outside tasks/ ever gets a
-- reference to it. Other subsystems learn about connection/battery changes
-- only by subscribing to lib/bus.lua's "session.update" topic, which
-- carries a fresh snapshot copy each time, never the live table.
--
-- Deliberately slimmer than the original suite's connection handling: no
-- telemetry-sensor-discovery/link-watchdog layer, no task-manifest runner.
-- "Connected" follows Ethos's native TELEMETRY_ACTIVE flag. On the rising
-- edge, a small handshake (lib/msp_handshake.lua) fetches FC version, MCU
-- UID, craft name, syncs the FC's clock, and reads battery/smartfuel config
-- -- the MSP-calling subset of the original suite's onconnect/postconnect
-- task manifests. There is no idle MSP heartbeat.

local bus, settingsStore, debugLog = ...
local requireModule = package.loaded["wfsuite.lib.require"] or assert(loadfile("lib/require.lua"))()
local mspApiVersion = requireModule("lib/msp_api_version.lua")
local batteryProfileIndex = requireModule("lib/battery_profile_index.lua")
local flightTimer = requireModule("tasks/flight_timer.lua")
-- Flight phase and extremes, driven here every tick so they are kept with the
-- dashboard closed (#2344). The dashboard only reads the result.
local flightRecord = requireModule("lib/flight_stats.lua").new()
-- The sensor values the dashboard shows, read here for the extremes (#2344).
local liveSensors = requireModule("lib/live_sensors.lua")
local systemStatusCodec = requireModule("lib/system_status.lua")
local mainPower = requireModule("lib/main_power.lua")
-- The latch lives with the session, not in the audio task, so the dashboard and the
-- audio alert read one flag from one place (Rotorflight Ethos suite #2358).
local mainPowerLatch = mainPower.newLatch()

-- Connect- and feature-only modules, loaded on first use instead of at boot
-- (docs/memory-and-module-lifecycle.md section 10): a session that never
-- connects does not pay their parse/runtime heap on the boot floor, and the
-- first use memoises them through lib/require.lua as before.
local handshake = nil
local mspBattery = nil
local dataflashSummary = nil
local modelPreferences = nil
local flightStats = nil
local eeprom = nil
local smartfuelReserve = nil
local SmartFuel = nil
local DiySensor = nil
local telemetryConfig = nil
local rxMapApi = nil

local function ensureHandshake()
  if not handshake then handshake = requireModule("lib/msp_handshake.lua") end
  return handshake
end

local function ensureMspBattery()
  if not mspBattery then mspBattery = requireModule("lib/msp_battery.lua") end
  return mspBattery
end

local function ensureDataflashSummary()
  if not dataflashSummary then dataflashSummary = requireModule("lib/msp_dataflash_summary.lua") end
  return dataflashSummary
end

local function ensureModelPreferences()
  if not modelPreferences then modelPreferences = requireModule("lib/model_preferences.lua") end
  return modelPreferences
end

local function ensureFlightStats()
  if not flightStats then flightStats = requireModule("lib/msp_flight_stats.lua") end
  return flightStats
end

local function ensureEeprom()
  if not eeprom then eeprom = requireModule("lib/msp_eeprom.lua") end
  return eeprom
end

local function ensureSmartfuelReserve()
  if not smartfuelReserve then smartfuelReserve = requireModule("lib/smartfuel_reserve.lua") end
  return smartfuelReserve
end

local function ensureSmartFuel()
  if not SmartFuel then SmartFuel = requireModule("lib/smartfuel_calc.lua") end
  return SmartFuel
end

local function ensureDiySensor()
  if not DiySensor then DiySensor = requireModule("lib/diy_sensor.lua") end
  return DiySensor
end

local function ensureTelemetryConfig()
  if not telemetryConfig then telemetryConfig = requireModule("lib/msp_telemetry_config.lua") end
  return telemetryConfig
end

local function ensureRxMapApi()
  if not rxMapApi then rxMapApi = requireModule("lib/msp_rx_map.lua") end
  return rxMapApi
end

local TELEMETRY_VALUE_INTERVAL = 0.5
local PROFILE_INTERVAL = 0.5
local ADJUSTMENT_INTERVAL = 0.2
local ELRS_SENSOR_INTERVAL = 0.18
local TELEMETRY_CONFIG_RETRY_INTERVAL = 5
local FRSKY_PROVISION_RETRY_INTERVAL = 2
local BLACKBOX_INTERVAL = 20
local SENSOR_CHECKS_ENABLED = true

-- Computed once at load, matching tasks/background.lua's own gate for
-- tasks/sim_sensors.lua. The Ethos simulator has no real Rx RSSI source, so
-- tasks/msp/transport_select.lua always resolves protocol == "sport" there
-- -- used below to keep runHandshake() from also provisioning real S.Port
-- sensors (lib/frsky_sensors.lua) on top of the ones tasks/sim_sensors.lua
-- already creates at their own appIds, and to pick the "sim" candidates in
-- lib/telemetry_sensors.lua's lookups instead of "sport"'s real appIds.
local isSim = system.getVersion().simulation == true

-- Ethos's own native telemetry-link-active flag (the original suite aliases
-- this same source as `tlm`). Driven by the RF
-- link's own quality tracking, so connection edges are detected from this
-- signal rather than a constant MSP heartbeat.
local tlm = system.getSource({category = CATEGORY_SYSTEM_EVENT, member = TELEMETRY_ACTIVE})

local session = {
  connected = false,
  voltage = nil,
  fcVersion = nil,
  rfVersion = nil,
  apiVersionMajor = nil,
  apiVersionMinor = nil,
  -- true/false once lib/msp_api_version.lua's read completes; nil while
  -- still unknown (never reads as "unsupported" -- see its own isSupported()).
  apiVersionSupported = nil,
  -- true while the flight pack is gone and the receiver runs on backup power.
  -- Evaluated in updateMainPower(); the audio alert and the dashboard both read it.
  mainPowerLost = false,
  -- true while the pack voltage falls the way an unplugged pack does, before that is
  -- confirmed as mainPowerLost (Rotorflight Ethos suite #2840). The audio task holds back the battery warnings.
  mainPowerFalling = false,
  mcuId = nil,
  craftName = nil,
  clockSynced = false,
  batteryConfig = nil, -- {batteryCapacity, cellCount, vbatMinCell, vbatMaxCell, vbatFullCell, vbatWarningCell, consumptionWarningPercentage}
  consumption = nil,
  current = nil,
  throttlePercent = nil,
  rpm = nil,
  linkQuality = nil,
  linkQualityIsPercent = false,
  tempEsc = nil,
  -- The speed controller's status word and signature, as published by telemetry (issue #2354).
  escStatusWord = nil,
  escSignature = nil,
  tempMcu = nil,
  becVoltage = nil,
  smartfuelMode = nil, -- 0 = FC not computing it (run the local fallback), 1/2/3 = mirror the FC's own value
  smartfuelVoltageFallPerSecond = nil,
  smartfuelChargeDropPerSecond = nil,
  fuelPercent = nil,
  governorMode = nil, -- always nil: MSP_GOVERNOR_CONFIG (heli engine-RPM governor mode) no longer
                       -- exists on wingflight-firmware's wire at all; every consumer (dashboard,
                       -- ActiveLook, audio_events.lua's announceGovernor()) already treats nil the
                       -- same as "unknown/inactive", so this is left declared but never populated
                       -- rather than threading a removal through every reader.
  governorState = nil, -- live telemetry sensor value ("governor"), unrelated to the config command
                        -- above -- still fetched in wakeup(), see below.
  flightModeFlags = nil, -- live telemetry sensor value ("flight_mode"), a bitmask -- see
                          -- tasks/audio_events.lua's announceFlightMode() for the bit->mode mapping.
  -- Decoded "system_status" / "system_config" sensors (lib/system_status.lua).
  -- The fields below them (gpsFixType, navBlocked, isArmed, the profile
  -- numbers) are unpacked from these for existing readers.
  systemStatus = nil,
  systemConfig = nil,
  gpsFixType = nil, -- 0 = no fix, 1 = fix, 2 = fix + home captured -- see
                     -- tasks/audio_events.lua's announceGpsFix().
  navBlocked = nil, -- lib/system_status.lua NAV_BLOCKED: LOITER/RTH switched on but can't fly
  gpsSats = nil, -- "GPS Sats" telemetry sensor; nil until the FC broadcasts it
  mspTransport = nil,
  telemetrySlots = nil, -- 40-entry S.Port sensor-slot array, see lib/msp_telemetry_config.lua
  pidProfile = nil,
  rateProfile = nil,
  tvProfile = nil,
  batteryProfile = nil,
  adjFunction = nil,
  adjValue = nil,
  timerLive = 0,
  timerSession = 0,
  timerFlightCounted = false,
  flightResumable = false,
  timerTarget = 300,
  smartfuelModelType = 0,
  modelPreferences = nil,
  modelPreferencesFile = nil,
  modelPreferencesMcuId = nil,
  modelStats = nil,
  bblFlags = nil,
  bblSize = nil,
  bblUsed = nil,
  -- Arm state, the ARMED bit of the FC's "system_status" telemetry sensor.
  -- Nil (sensor not broadcasting yet) leaves isArmed at its last known value
  -- rather than guessing. Writes that must not happen while the aircraft could
  -- be armed (the page save gate, the reboot after a save, the flight-stats sync)
  -- are gated in app/page_runtime.lua and in syncStatsWithFc(). Reads keep the
  -- strict `== true` test. See lib/msp_reboot.lua for the firmware's own gate.
  isArmed = nil,
  -- Latch for "the model was seen armed and no fresh answer has said disarmed
  -- since" (#2548). isArmed goes nil on every disconnect, so a reconnect that
  -- has not yet read the arm flags looks like "not armed". Writes gate on
  -- armedOrUnconfirmed() instead. Set only by updateSystemStatus(), never cleared
  -- by a disconnect; an FC that never reports arm flags never sets it.
  armedUnconfirmed = false,
  -- Why-can't-arm bitmask, read from the FC's own "armdisableflags"
  -- telemetry sensor -- see widgets/dashboard/context.lua's
  -- armingDisableFlagsToString() for how the dashboard's governor/armflags
  -- objects turn this into a human-readable reason list.
  armDisableFlags = nil,
  -- Physical RX channel index for each logical control (MSP_RX_MAP, cmd
  -- 64), read once per connect same as the rest of runHandshake(). Lets
  -- lib/flight_stats.lua resolve the radio's own throttle channel via
  -- system.getSource({category = CATEGORY_CHANNEL, member =
  -- rxMap.throttle}) -- a local, instant signal, not FC telemetry -- see
  -- lib/msp_rx_map.lua's header for why this matters.
  rxMap = nil,
  handshake = {
    apiVersion = false,
    fcVariant = false,
    mcuId = false,
    craftName = false,
    clockSynced = false,
    batteryConfig = false,
    smartfuelConfig = false,
    rxMap = false,
  },
}

local localSmartFuel = nil
local function ensureLocalSmartFuel()
  if not localSmartFuel then
    localSmartFuel = ensureSmartFuel().new()
  end
  return localSmartFuel
end

-- Pushed unconditionally whenever updateFuel() runs, regardless of
-- smartfuelMode -- mirrors the original suite's smart.lua, which
-- creates/updates this sensor unconditionally too (see updateFuel()'s
-- comment for why the mode-gated version was wrong). If something else
-- already broadcasts natively at this appId, lib/diy_sensor.lua's own
-- existing-sensor check means this reuses it rather than duplicating it.
local SMARTFUEL_APP_ID = 0x5FE1
local smartfuelSensor = nil
local function ensureSmartfuelSensor()
  if not smartfuelSensor then
    smartfuelSensor = ensureDiySensor().new(SMARTFUEL_APP_ID, "Smart Fuel", UNIT_PERCENT, -1, 100)
  end
  return smartfuelSensor
end

-- Only acted on for the S.Port protocol -- see runHandshake() below. On
-- CRSF, tasks/elrs_sensors.lua's own (differently-shaped, reactive rather
-- than config-provisioned) mechanism handles custom-sensor creation
-- instead -- see wakeup() below. Both lib/frsky_sensors.lua and
-- tasks/elrs_sensors.lua are loadfile()'d lazily, on first actual need,
-- rather than unconditionally here -- only one of the two protocols is
-- ever active per session, so this is ~20KB of parsing neither Ethos nor
-- the FC needed to pay for on that session's other protocol (same
-- lazy-load-per-protocol reasoning as lib/telemetry_sensors.lua's own
-- candidate-file split). Kept around once loaded, not reloaded per
-- connection, in case tasks/background.lua's checkTransportChange() picks
-- a different protocol later in the same run.
local frskySensors = nil
local elrsSensors = nil

local function ensureFrskySensors()
  if not frskySensors then
    local FrskySensors = requireModule("lib/frsky_sensors.lua")
    frskySensors = FrskySensors.new()
  end
  return frskySensors
end

local function ensureElrsSensors()
  if not elrsSensors then
    elrsSensors = requireModule("tasks/elrs_sensors.lua")
  end
  return elrsSensors
end

local telemetrySensors = nil

-- Mirrors widgets/dashboard.lua's own "app.state" subscription (see its
-- appRunning comment there): true while app/tool.lua's full-screen
-- page/menu system owns the display, false back at the plain dashboard.
-- Used below to skip the recurring blackbox-summary poll while a page
-- (e.g. the alignment page) is actively contending for the same
-- single-in-flight mspQueue -- see updateBlackboxSummary()'s own comment.
local appRunning = false
bus.subscribe("app.state", function(state) appRunning = state and state.running == true end)

local lastBeepAt = 0
local nextScheduledAt = {}
local statsReadInFlight = false
local statsWriteInFlight = false
local blackboxReadInFlight = false
local telemetryConfigReadInFlight = false
local pendingStatsSync = false
local pendingStatsSyncAt = nil
-- The Ethos model's own name, as it was before settings.general.syncname
-- last overwrote it with the FC's craft name -- captured once per connect
-- (see the craft-name handshake below) and restored on disconnect, same
-- round-trip as master's own postconnect/craftname.lua + lib/utils.lua.
local originalModelName = nil

local function resetScheduler()
  for key in pairs(nextScheduledAt) do
    nextScheduledAt[key] = nil
  end
end

local function shouldRunScheduled(key, interval, now)
  local nextAt = nextScheduledAt[key]
  if nextAt and now < nextAt then
    return false
  end

  nextScheduledAt[key] = now + interval
  return true
end

-- The copies flush() publishes are kept and handed out again while their
-- source still holds the same values: a flush runs a few times a second, and
-- these change only at connect, on a save or on a profile switch. Subscribers
-- read them and keep none for writing, so sharing one between publishes is
-- safe; a changed source gets a new copy, never an edited one.
local BATTERY_FIELDS = {
  "batteryCapacity", "cellCount", "vbatMinCell", "vbatMaxCell", "vbatFullCell",
  "vbatWarningCell", "consumptionWarningPercentage",
}
local lastBatteryCopy = nil

local function sameBatteryConfig(copy, config)
  for i = 1, #BATTERY_FIELDS do
    local key = BATTERY_FIELDS[i]
    if copy[key] ~= config[key] then return false end
  end
  local profiles, copied = config.profiles, copy.profiles
  if type(profiles) ~= "table" then return copied == nil end
  if copied == nil then return false end
  for i = 0, 5 do
    if copied[i] ~= profiles[i] then return false end
  end
  return true
end

local function copyBatteryConfig(config)
  if type(config) ~= "table" then return nil end
  if lastBatteryCopy and sameBatteryConfig(lastBatteryCopy, config) then return lastBatteryCopy end
  local profiles = nil
  if type(config.profiles) == "table" then
    profiles = {}
    for i = 0, 5 do
      profiles[i] = config.profiles[i]
    end
  end
  lastBatteryCopy = {
    batteryCapacity = config.batteryCapacity,
    cellCount = config.cellCount,
    vbatMinCell = config.vbatMinCell,
    vbatMaxCell = config.vbatMaxCell,
    vbatFullCell = config.vbatFullCell,
    vbatWarningCell = config.vbatWarningCell,
    consumptionWarningPercentage = config.consumptionWarningPercentage,
    profiles = profiles,
  }
  return lastBatteryCopy
end

local function batteryProfileCapacity(config, profile)
  if type(config) ~= "table" then return nil end
  local capacity = tonumber(config.batteryCapacity)
  -- session.batteryProfile is the internal 0-based index (config.profiles is
  -- profiles[0]..profiles[5]): validate, never re-base. See
  -- lib/battery_profile_index.lua.
  local active = batteryProfileIndex.index0(profile)
  local profiles = config.profiles
  if active ~= nil and type(profiles) == "table" then
    local profileCapacity = tonumber(profiles[active])
    if profileCapacity and profileCapacity > 0 then
      capacity = profileCapacity
    end
  end
  return capacity
end

-- Firmware with per-profile cell settings (rotorflight-firmware #508)
-- reports cell count / cell voltages for all six battery profiles, while
-- the legacy fields in the BATTERY_CONFIG reply only describe whichever
-- profile was active at read time. Every consumer of
-- session.batteryConfig (SmartFuel, voltage alerts, dashboard, ActiveLook)
-- reads the legacy-named fields, so overwrite them in place with the active
-- profile's values -- on read, and again whenever the active profile
-- changes. No-op on older firmware (profileCells == nil).
local function applyActiveProfileCells(config, profile)
  if type(config) ~= "table" or type(config.profileCells) ~= "table" then return false end
  local active = batteryProfileIndex.index0(profile)
  local cells = active ~= nil and config.profileCells[active] or nil
  if not cells then return false end
  if config.cellCount == cells.cellCount
    and config.vbatMinCell == cells.vbatMinCell
    and config.vbatMaxCell == cells.vbatMaxCell
    and config.vbatFullCell == cells.vbatFullCell
    and config.vbatWarningCell == cells.vbatWarningCell then
    return false
  end
  config.cellCount = cells.cellCount
  config.vbatMinCell = cells.vbatMinCell
  config.vbatMaxCell = cells.vbatMaxCell
  config.vbatFullCell = cells.vbatFullCell
  config.vbatWarningCell = cells.vbatWarningCell
  return true
end

local lastStatsCopy = nil

local function copyStats(stats)
  if type(stats) ~= "table" then return nil end
  local copy = lastStatsCopy
  if copy and copy.flightcount == stats.flightcount
      and copy.lastflighttime == stats.lastflighttime
      and copy.totalflighttime == stats.totalflighttime then
    return copy
  end
  lastStatsCopy = {
    flightcount = stats.flightcount,
    lastflighttime = stats.lastflighttime,
    totalflighttime = stats.totalflighttime,
  }
  return lastStatsCopy
end

local function newHandshakeState()
  return {
    apiVersion = false,
    fcVariant = false,
    mcuId = false,
    craftName = false,
    clockSynced = false,
    batteryConfig = false,
    smartfuelConfig = false,
    rxMap = false,
  }
end

local HANDSHAKE_FIELDS = {
  "apiVersion", "fcVariant", "mcuId", "craftName", "clockSynced",
  "batteryConfig", "smartfuelConfig", "rxMap",
}
local lastHandshakeCopy = nil

-- systemStatus and systemConfig are replaced on every decode, never edited, so
-- the copy of the same decoded table is the same copy.
local lastStatusSource, lastStatusCopy = nil, nil
local lastConfigSource, lastConfigCopy = nil, nil

local function copyStatus(decoded)
  if decoded ~= lastStatusSource then
    lastStatusSource = decoded
    lastStatusCopy = systemStatusCodec.copy(decoded)
  end
  return lastStatusCopy
end

local function copyConfig(decoded)
  if decoded ~= lastConfigSource then
    lastConfigSource = decoded
    lastConfigCopy = systemStatusCodec.copy(decoded)
  end
  return lastConfigCopy
end

local function copyHandshake(h)
  if type(h) ~= "table" then return nil end
  local copy = lastHandshakeCopy
  if copy then
    local same = true
    for i = 1, #HANDSHAKE_FIELDS do
      local key = HANDSHAKE_FIELDS[i]
      if copy[key] ~= (h[key] == true) then same = false; break end
    end
    if same then return copy end
  end
  lastHandshakeCopy = {
    apiVersion = h.apiVersion == true,
    fcVariant = h.fcVariant == true,
    mcuId = h.mcuId == true,
    craftName = h.craftName == true,
    clockSynced = h.clockSynced == true,
    batteryConfig = h.batteryConfig == true,
    smartfuelConfig = h.smartfuelConfig == true,
    rxMap = h.rxMap == true,
  }
  return lastHandshakeCopy
end

local handshakeInFlight = newHandshakeState()

local function isHandshakeComplete()
  local h = session.handshake
  if not h then return false end
  return h.apiVersion == true
    and h.fcVariant == true
    and h.mcuId == true
    and h.craftName == true
    and h.clockSynced == true
    and h.batteryConfig == true
    and h.smartfuelConfig == true
    and h.rxMap == true
end

-- Every session-state mutator below calls publish() when its own field
-- changes, rather than hitting the bus directly. Telemetry-driven fields
-- (voltage, current, rpm, link quality, profiles, arm flags, ...) can flip
-- several times within the same wakeup() tick -- updateProfiles() alone can
-- change five fields in one call, and updateGovernor()/updateFlightMode()
-- run in that same scheduled block too -- and each change used to trigger
-- its own full ~30-field table rebuild + bus dispatch. publish() now just
-- marks `dirty`; wakeup() flushes at most once per tick (see its own end),
-- which collapses N publishes-per-tick into 1 without changing what
-- subscribers see -- they only ever read the latest snapshot, never an
-- intermediate one. This is the source of the Lua-heap sawtooth visible in
-- the "[bgtask mem] lua=" background log.
local dirty = false

local function publish()
  dirty = true
end

local function flush()
  bus.publish("session.update", {
    connected = session.connected,
    voltage = session.voltage,
    fcVersion = session.fcVersion,
    rfVersion = session.rfVersion,
    apiVersionMajor = session.apiVersionMajor,
    apiVersionMinor = session.apiVersionMinor,
    apiVersionSupported = session.apiVersionSupported,
    mainPowerLost = session.mainPowerLost,
    mainPowerFalling = session.mainPowerFalling,
    mcuId = session.mcuId,
    craftName = session.craftName,
    batteryConfig = copyBatteryConfig(session.batteryConfig),
    consumption = session.consumption,
    current = session.current,
    throttlePercent = session.throttlePercent,
    rpm = session.rpm,
    linkQuality = session.linkQuality,
    linkQualityIsPercent = session.linkQualityIsPercent,
    tempEsc = session.tempEsc,
    escStatusWord = session.escStatusWord,
    escSignature = session.escSignature,
    tempMcu = session.tempMcu,
    becVoltage = session.becVoltage,
    fuelPercent = session.fuelPercent,
    governorMode = session.governorMode,
    governorState = session.governorState,
    flightModeFlags = session.flightModeFlags,
    systemStatus = copyStatus(session.systemStatus),
    systemConfig = copyConfig(session.systemConfig),
    gpsFixType = session.gpsFixType,
    navBlocked = session.navBlocked,
    gpsSats = session.gpsSats,
    mspTransport = session.mspTransport,
    pidProfile = session.pidProfile,
    rateProfile = session.rateProfile,
    tvProfile = session.tvProfile,
    batteryProfile = session.batteryProfile,
    adjFunction = session.adjFunction,
    adjValue = session.adjValue,
    timerLive = session.timerLive,
    timerSession = session.timerSession,
    timerFlightCounted = session.timerFlightCounted,
    -- tasks/logging.lua holds its file open across a short link loss while
    -- this is true (see tasks/flight_timer.lua).
    flightResumable = session.flightResumable,
    timerTarget = session.timerTarget,
    smartfuelModelType = session.smartfuelModelType,
    -- The speed controller's current limit in amps, or nil where none is on file (#2355).
    escCurrentLimit = session.escCurrentLimit,
    modelStats = copyStats(session.modelStats),
    bblFlags = session.bblFlags,
    bblSize = session.bblSize,
    bblUsed = session.bblUsed,
    isArmed = session.isArmed,
    armedUnconfirmed = session.armedUnconfirmed,
    armDisableFlags = session.armDisableFlags,
    rxMap = session.rxMap,
    flight = flightRecord,
    flightState = session.flightState,
    handshake = copyHandshake(session.handshake),
  })
end

local function updateModelSnapshots()
  if session.modelPreferences then
    session.modelStats = ensureModelPreferences().stats(session.modelPreferences)
    session.timerTarget = ensureModelPreferences().timerTarget(session.modelPreferences)
    session.smartfuelModelType = ensureModelPreferences().smartfuelModelType(session.modelPreferences)
    session.escCurrentLimit = ensureModelPreferences().escCurrentLimit(session.modelPreferences)
  else
    session.modelStats = nil
    session.timerTarget = 300
    session.smartfuelModelType = 0
    session.escCurrentLimit = nil
  end
end

local function saveModelPreferences()
  if session.modelPreferences and session.modelPreferencesFile then
    -- A refused write is silent everywhere else (no page is open to report it),
    -- so it is logged here: the next start would otherwise come up with the old
    -- model preferences and no trace of why (#2500).
    if not ensureModelPreferences().save(session.modelPreferencesFile, session.modelPreferences) then
      print("[session] model preferences write refused: " .. tostring(session.modelPreferencesFile))
    end
  end
  updateModelSnapshots()
  publish()
end

local function loadModelPreferences()
  if not session.mcuId then return false end
  if session.modelPreferences and session.modelPreferencesMcuId == session.mcuId then return true end
  session.modelPreferences, session.modelPreferencesFile = ensureModelPreferences().load(session.mcuId)
  session.modelPreferencesMcuId = session.mcuId
  updateModelSnapshots()
  publish()
  return true
end

-- Keep what the FC calls itself next to its preferences (lib/known_models.lua lists it with
-- no link up). The UID and the name arrive in separate replies, in either order, so both
-- callbacks come here and the second one finds both halves; a name that has not changed
-- writes nothing.
local function recordCraftName()
  if not (session.modelPreferences and session.modelPreferencesFile and session.craftName) then return end
  local prefs, changed = ensureModelPreferences().setCraftName(session.modelPreferences, session.craftName)
  if changed then
    session.modelPreferences = prefs
    saveModelPreferences()
  end
end

local function scheduleStatsSync(delay)
  pendingStatsSync = true
  pendingStatsSyncAt = os.clock() + (delay or 1)
end

local function localStatsForRemote()
  local stats = session.modelStats or ensureModelPreferences().stats(session.modelPreferences)
  return {
    flightcount = tonumber(stats and stats.flightcount) or 0,
    totalflighttime = tonumber(stats and stats.totalflighttime) or 0,
  }
end

local function mergeRemoteStats(remote)
  local localStats = localStatsForRemote()
  local remoteCount = tonumber(remote and remote.flightcount) or 0
  local remoteTime = tonumber(remote and remote.totalflighttime) or 0
  local localCount = tonumber(localStats.flightcount) or 0
  local localTime = tonumber(localStats.totalflighttime) or 0

  if remoteCount > localCount or remoteTime > localTime then
    session.modelPreferences = ensureModelPreferences().setStats(session.modelPreferences, {
      flightcount = math.max(remoteCount, localCount),
      totalflighttime = math.max(remoteTime, localTime),
      lastflighttime = session.modelStats and session.modelStats.lastflighttime or 0,
    })
    saveModelPreferences()
    return "updated_local"
  end

  if localCount > remoteCount or localTime > remoteTime then
    return "write_remote"
  end

  return "same"
end

local function writeRemoteStats(mspQueue, remote)
  if statsWriteInFlight then return end
  local localStats = localStatsForRemote()
  local merged = ensureFlightStats().clone(remote)
  merged.flightcount = localStats.flightcount
  merged.totalflighttime = localStats.totalflighttime
  statsWriteInFlight = true
  mspQueue:add(ensureFlightStats().buildWriteMessage(merged, function()
    statsWriteInFlight = false
    mspQueue:add(ensureEeprom().buildWriteMessage())
  end, function(reason)
    statsWriteInFlight = false
    print("[session] FLIGHT_STATS write failed: " .. tostring(reason))
  end))
end

-- #2548: a nil isArmed means "not known yet", not "disarmed". After a disconnect
-- it is nil until the arm flags are read again, so a write gated on
-- `isArmed == true` alone would pass in that window. An armed model stays
-- unconfirmed until a fresh answer says disarmed. An FC that never reports arm
-- flags keeps armedUnconfirmed false and stays usable.
local function armedOrUnconfirmed()
  if session.isArmed == true then return true end
  return session.isArmed == nil and session.armedUnconfirmed == true
end

local function syncStatsWithFc(mspQueue)
  if not mspQueue or statsReadInFlight or statsWriteInFlight then return end
  if session.connected ~= true or armedOrUnconfirmed() then return end
  if not loadModelPreferences() then return end

  statsReadInFlight = true
  mspQueue:add(ensureFlightStats().buildReadMessage(function(remote)
    statsReadInFlight = false
    local action = mergeRemoteStats(remote)
    if action == "write_remote" then
      writeRemoteStats(mspQueue, remote)
    end
  end, function(reason)
    statsReadInFlight = false
    print("[session] FLIGHT_STATS read failed: " .. tostring(reason))
  end))
end

local function updateBlackboxSummary(mspQueue)
  if not mspQueue or blackboxReadInFlight then return end
  if session.connected ~= true or session.isArmed == true then return end

  blackboxReadInFlight = true
  mspQueue:add(ensureDataflashSummary().buildReadMessage(function(summary)
    blackboxReadInFlight = false
    session.bblFlags = summary.flags
    session.bblSize = summary.total
    session.bblUsed = summary.used
    publish()
  end, function(reason)
    blackboxReadInFlight = false
    print("[session] DATAFLASH_SUMMARY read failed: " .. tostring(reason))
  end))
end

-- Matches wfsuite.utils.playConnectBeep() in the original suite: play
-- audio/beep.wav (the same asset, copied from that project), debounced to
-- at most once every 2 seconds. There is no equivalent disconnect chime
-- at this layer in the original either, so setConnected(false) stays
-- silent.
--
-- Deliberately NOT called from setConnected() itself (raw telemetry-link
-- up, before the handshake has even started) -- see runHandshake()'s own
-- API_VERSION read below, which is where this actually gets called. A
-- link can come up against any MSP-speaking firmware, including ones this
-- suite can't talk to (wrong family, or the right family but too old --
-- see lib/msp_api_version.lua's classifyUnsupported() and
-- widgets/dashboard.lua's error overlay for that case); a "connected!"
-- chime that fires on the raw link rather than a confirmed-compatible one
-- is misleading in exactly that case, self-caught testing against a
-- Rotorflight FC with a wfsuite build.
local function playConnectBeep()
  local now = os.clock()
  if (now - lastBeepAt) < 2.0 then return end
  lastBeepAt = now
  system.playFile("audio/beep.wav")
end

local function provisionFrskySensors(protocol)
  if protocol ~= "sport" or isSim or not session.telemetrySlots then return true end
  return ensureFrskySensors():provision(session.telemetrySlots)
end

local function requestTelemetryConfig(mspQueue, protocol)
  if not mspQueue or telemetryConfigReadInFlight or session.telemetrySlots or session.isArmed == true then return end

  telemetryConfigReadInFlight = true
  local queued = mspQueue:add(ensureTelemetryConfig().buildReadMessage(function(slots)
    telemetryConfigReadInFlight = false
    session.telemetrySlots = slots
    local assigned = 0
    for i = 1, #slots do
      if slots[i] and slots[i] ~= 0 then assigned = assigned + 1 end
    end
    debugLog.print("[session] TELEMETRY_CONFIG read ok: " .. assigned .. "/" .. #slots .. " slots assigned")
    -- Skipped in the simulator: tasks/sim_sensors.lua already creates its
    -- own pid_profile/rate_profile/battery_profile/etc. sensors at their
    -- own appIds, and there's no real S.Port wire here for these
    -- placeholders to ever receive a value on -- provisioning them too
    -- just left duplicate "PID Profile"/"Rate Profile"/"Battery Profile"
    -- sensors sitting alongside the sim ones.
    provisionFrskySensors(protocol)
    publish()
  end, function(reason)
    telemetryConfigReadInFlight = false
    debugLog.print("[session] TELEMETRY_CONFIG read failed: " .. tostring(reason))
  end))

  if queued == false then
    telemetryConfigReadInFlight = false
  end
end

-- Handshake queries establish FC version, MCU UID, craft name, battery config,
-- and capabilities. Each read is guarded by session.handshake status flags and
-- in-flight tracking. If arming drops pending requests from the queue (via
-- mspQueue:clear()), their error handlers receive reason == "cleared", leaving
-- the element uncompleted so it can be resumed upon disarm.
local function runHandshake(mspQueue, protocol)
  if not mspQueue or session.connected ~= true or session.isArmed == true then
    return
  end

  if not session.handshake.apiVersion and not handshakeInFlight.apiVersion then
    local simResponse = nil
    if isSim then
      local mode = settingsStore.read(settingsStore.simulatedApiVersionMode)
      simResponse = mspApiVersion.simResponseForVersion(mode)
    end
    handshakeInFlight.apiVersion = true
    local queued = mspQueue:add(mspApiVersion.buildReadMessage(function(data)
      handshakeInFlight.apiVersion = false
      session.handshake.apiVersion = true
      session.apiVersionMajor = data.major
      session.apiVersionMinor = data.minor
      session.apiVersionSupported = mspApiVersion.isSupported(data.major, data.minor)
      -- Link behaviour that depends on the firmware (tasks/msp/queue.lua's
      -- setFirmwareApi()). Harness doubles of the queue need not have it.
      if mspQueue.setFirmwareApi then mspQueue:setFirmwareApi(data.major, data.minor) end
      if session.apiVersionSupported == true then
        playConnectBeep()
      end
      publish()
      -- Phased handshake (issue #2362, ported from rotorflight-lua-ethos-suite):
      -- the identity/config reads below are held back until this verdict is a
      -- verified "yes" (see the gate a few lines down). Now that API_VERSION has
      -- answered, resume the handshake in the same turn rather than waiting for
      -- wakeup()'s own 2s retry tick. On an incompatible FC this call lands on
      -- the gate and sends nothing further.
      runHandshake(mspQueue, protocol)
    end, function(reason)
      handshakeInFlight.apiVersion = false
      if reason ~= "cleared" then
        debugLog.print("[session] API_VERSION read failed: " .. tostring(reason))
      end
    end, simResponse))
    if queued == false then
      handshakeInFlight.apiVersion = false
    end
  end

  -- Phased handshake (issue #2362, ported from rotorflight-lua-ethos-suite).
  -- Every read below is a post-connect read that only makes sense once the FC
  -- has proven it speaks this suite's own MSP dialect. `session.apiVersionSupported`
  -- is nil until MSP_API_VERSION has been answered, and false when the answer was
  -- an incompatible family, or this family with a minor below the floor -- see
  -- lib/msp_api_version.lua's isSupported(). This function used to queue the whole
  -- identity/config burst unconditionally, in one call: on an incompatible FC that
  -- put FC_VERSION, UID, NAME, the RTC sync and the battery/smartfuel/rx-map reads
  -- on the wire ahead of any verdict, and because the queue is single-in-flight,
  -- one unanswerable request at its head starves every page read behind it for
  -- seconds. API_VERSION above is the one request allowed to run unverified; it is
  -- cheap, and its own success callback resumes this function the moment the
  -- verdict is in. Nothing below is queued until the verdict is a verified "yes".
  if session.apiVersionSupported ~= true then
    return
  end

  if not session.handshake.fcVariant and not handshakeInFlight.fcVariant then
    handshakeInFlight.fcVariant = true
    local queued = mspQueue:add(ensureHandshake().buildFcVersionReadMessage(function(data)
      handshakeInFlight.fcVariant = false
      session.handshake.fcVariant = true
      session.fcVersion = data.fcVersion
      session.rfVersion = data.rfVersion
      publish()
    end, function(reason)
      handshakeInFlight.fcVariant = false
      if reason ~= "cleared" then
        debugLog.print("[session] FC_VERSION read failed: " .. tostring(reason))
      end
    end))
    if queued == false then
      handshakeInFlight.fcVariant = false
    end
  end

  if not session.handshake.mcuId and not handshakeInFlight.mcuId then
    handshakeInFlight.mcuId = true
    local queued = mspQueue:add(ensureHandshake().buildUidReadMessage(function(mcuId)
      handshakeInFlight.mcuId = false
      session.handshake.mcuId = true
      session.mcuId = mcuId
      loadModelPreferences()
      recordCraftName()
      scheduleStatsSync(0)
      publish()
    end, function(reason)
      handshakeInFlight.mcuId = false
      if reason ~= "cleared" then
        debugLog.print("[session] UID read failed: " .. tostring(reason))
      end
    end))
    if queued == false then
      handshakeInFlight.mcuId = false
    end
  end

  if not session.handshake.craftName and not handshakeInFlight.craftName then
    handshakeInFlight.craftName = true
    local queued = mspQueue:add(ensureHandshake().buildNameReadMessage(function(name)
      handshakeInFlight.craftName = false
      session.handshake.craftName = true
      session.craftName = name
      recordCraftName()
      if settingsStore.read(settingsStore.syncNameEnabled) and model and model.name
        and session.craftName and session.craftName ~= "" then
        if not originalModelName then
          local ok, current = pcall(model.name)
          if ok then originalModelName = current end
        end
        pcall(model.name, session.craftName)
      end
      publish()
    end, function(reason)
      handshakeInFlight.craftName = false
      if reason ~= "cleared" then
        debugLog.print("[session] NAME read failed: " .. tostring(reason))
      end
    end))
    if queued == false then
      handshakeInFlight.craftName = false
    end
  end

  if not session.handshake.clockSynced and not handshakeInFlight.clockSynced then
    handshakeInFlight.clockSynced = true
    local queued = mspQueue:add(ensureHandshake().buildRtcSyncMessage(function()
      handshakeInFlight.clockSynced = false
      session.handshake.clockSynced = true
      session.clockSynced = true
      publish()
    end, function(reason)
      handshakeInFlight.clockSynced = false
      if reason == "cleared" or reason == "queue_full" then return end
      session.handshake.clockSynced = true
      debugLog.print("[session] RTC sync failed: " .. tostring(reason))
      publish()
    end))
    if queued == false then
      handshakeInFlight.clockSynced = false
    end
  end

  if not session.handshake.batteryConfig and not handshakeInFlight.batteryConfig then
    handshakeInFlight.batteryConfig = true
    local queued = mspQueue:add(ensureMspBattery().buildBatteryConfigReadMessage(function(data)
      handshakeInFlight.batteryConfig = false
      session.handshake.batteryConfig = true
      applyActiveProfileCells(data, session.batteryProfile)
      session.batteryConfig = data
      publish()
    end, function(reason)
      handshakeInFlight.batteryConfig = false
      if reason ~= "cleared" then
        debugLog.print("[session] BATTERY_CONFIG read failed: " .. tostring(reason))
      end
    end))
    if queued == false then
      handshakeInFlight.batteryConfig = false
    end
  end

  if not session.handshake.smartfuelConfig and not handshakeInFlight.smartfuelConfig then
    handshakeInFlight.smartfuelConfig = true
    local queued = mspQueue:add(ensureMspBattery().buildSmartfuelConfigReadMessage(function(data)
      handshakeInFlight.smartfuelConfig = false
      session.handshake.smartfuelConfig = true
      session.smartfuelMode = data.mode
      session.smartfuelVoltageFallPerSecond = data.voltageFallPerSecond
      session.smartfuelChargeDropPerSecond = data.chargeDropPerSecond
      debugLog.print("[session] SMARTFUEL_CONFIG read ok: mode=" .. tostring(data.mode))
      publish()
    end, function(reason)
      handshakeInFlight.smartfuelConfig = false
      if reason == "cleared" or reason == "queue_full" then return end
      -- Unsupported/timed-out SmartFuel reads use the local estimator.
      -- Cancellation or queue pressure must leave the read retryable instead.
      session.handshake.smartfuelConfig = true
      session.smartfuelMode = 0
      debugLog.print("[session] SMARTFUEL_CONFIG read failed; falling back to local smartfuel (mode=0)")
      publish()
    end))
    if queued == false then
      handshakeInFlight.smartfuelConfig = false
    end
  end

  if not session.handshake.rxMap and not handshakeInFlight.rxMap then
    handshakeInFlight.rxMap = true
    local queued = mspQueue:add(ensureRxMapApi().buildReadMessage(function(data)
      handshakeInFlight.rxMap = false
      session.handshake.rxMap = true
      session.rxMap = data
      publish()
    end, function(reason)
      handshakeInFlight.rxMap = false
      if reason ~= "cleared" then
        debugLog.print("[session] RX_MAP read failed: " .. tostring(reason))
      end
    end))
    if queued == false then
      handshakeInFlight.rxMap = false
    end
  end

  -- Fetched regardless of protocol (cheap, and tasks/elrs_sensors.lua wants
  -- the same slot data for its own SID-relevance filtering on CRSF) -- retry
  -- in wakeup() if the first read exhausts the queue's own per-message tries.
  requestTelemetryConfig(mspQueue, protocol)
end

-- The system_config reading last decoded. Each decode is a new table, so a
-- reading that has not changed (the usual case, every tick) is not decoded
-- again, whether it was taken or rejected. Cleared with session.systemConfig.
local lastConfigReading

-- Set once system_status has reported a healthy GPS this connection; see
-- updateSystemStatus().
local gpsSeenHealthy = false

-- Which aircraft this is: its UID, name and the per-model preferences/stats
-- loaded for it. Cleared on disconnect, except while a flight is held open
-- across a short link loss (tasks/flight_timer.lua) -- the flight's stats
-- must still land on this aircraft when it closes; updateFlightTimer()
-- clears it once nothing is held any more.
local function clearAircraftIdentity()
  -- Restore whatever the Ethos model name was before syncname (see the
  -- craft-name handshake above) last overwrote it -- must run before
  -- session.craftName is wiped, since it's this connect's own captured
  -- originalModelName that's being restored, not a fresh read.
  if originalModelName and model and model.name then
    pcall(model.name, originalModelName)
  end
  originalModelName = nil
  session.mcuId = nil
  session.craftName = nil
  session.modelPreferences = nil
  session.modelPreferencesFile = nil
  session.modelPreferencesMcuId = nil
  session.modelStats = nil
end

local function setConnected(value, mspQueue, protocol)
  if session.connected == value then return end
  session.connected = value
  resetScheduler()

  if value then
    debugLog.print("[session] connected (protocol=" .. tostring(protocol) .. ")")
    -- wakeup reads arm state before starting the handshake.
  else
    debugLog.print("[session] disconnected")
    -- Cancel old callbacks before resetting fields for the next connection.
    if mspQueue then
      mspQueue:clear()
      -- The next board may be older: nothing firmware-dependent until its API
      -- version has been read again.
      if mspQueue.setFirmwareApi then mspQueue:setFirmwareApi(nil, nil) end
    end
    for key in pairs(session.handshake) do
      session.handshake[key] = false
      handshakeInFlight[key] = false
    end
    local holdingFlight = flightTimer.inProgress()
    if holdingFlight then
      -- Same aircraft for the flight being held: keep its UID so the
      -- handshake doesn't re-read it.
      if session.mcuId then session.handshake.mcuId = true end
    else
      clearAircraftIdentity()
    end
    -- Forget everything the handshake fetched so it re-runs in full on the
    -- next connect (a stale FC version/UID/battery config from a previous
    -- session -- or a different aircraft entirely -- must not survive a
    -- disconnect).
    session.fcVersion = nil
    session.rfVersion = nil
    session.apiVersionMajor = nil
    session.apiVersionMinor = nil
    session.apiVersionSupported = nil
    session.clockSynced = false
    session.batteryConfig = nil
    session.consumption = nil
    session.current = nil
    session.throttlePercent = nil
    session.rpm = nil
    session.linkQuality = nil
    session.linkQualityIsPercent = false
    session.tempEsc = nil
    session.escStatusWord = nil
    session.escSignature = nil
    session.tempMcu = nil
    session.becVoltage = nil
    session.mainPowerLost = false
    session.mainPowerFalling = false
    mainPower.resetLatch(mainPowerLatch)
    session.smartfuelMode = nil
    session.smartfuelVoltageFallPerSecond = nil
    session.smartfuelChargeDropPerSecond = nil
    session.fuelPercent = nil
    session.governorMode = nil
    session.governorState = nil
    session.rxMap = nil
    session.flightModeFlags = nil
    session.systemStatus = nil
    session.systemConfig = nil
    lastConfigReading = nil
    session.gpsFixType = nil
    session.navBlocked = nil
    session.gpsSats = nil
    gpsSeenHealthy = false
    session.telemetrySlots = nil
    session.pidProfile = nil
    session.rateProfile = nil
    session.tvProfile = nil
    session.batteryProfile = nil
    session.adjFunction = nil
    session.adjValue = nil
    session.timerTarget = 300
    session.smartfuelModelType = 0
    session.bblFlags = nil
    session.bblSize = nil
    session.bblUsed = nil
    statsReadInFlight = false
    statsWriteInFlight = false
    blackboxReadInFlight = false
    telemetryConfigReadInFlight = false
    pendingStatsSync = false
    pendingStatsSyncAt = nil
    -- The flight timer is deliberately NOT reset here. Everything above is
    -- per-link state, because a reconnect may be a different aircraft; a
    -- flight in progress is not. Wiping it split one flight into two records
    -- on a brief in-flight link drop, and past the count threshold counted
    -- the same flight twice. tasks/flight_timer.lua holds the flight across
    -- a short gap and closes it on disarm or once the gap outlasts its grace
    -- window. The publish() below only marks the session dirty; the snapshot
    -- is flushed at the end of wakeup(), after updateFlightTimer() has frozen
    -- the flight, so tasks/logging.lua never sees a disconnect without
    -- flightResumable.
    session.flightResumable = holdingFlight
    session.isArmed = nil
    session.armDisableFlags = nil
    ensureLocalSmartFuel():reset()
    ensureSmartfuelSensor():reset()
    if telemetrySensors then telemetrySensors.reset() end
    if frskySensors then frskySensors:reset() end
    if elrsSensors then elrsSensors.reset() end
  end

  publish()
end

-- Main power lost (Rotorflight Ethos suite #2358): evaluated on every telemetry tick, after the voltage, current
-- and BEC readings of that tick, so the latch sees each reading (the latch itself is
-- declared with the requires, above setConnected()). Every tick and not only on a voltage
-- change since Rotorflight Ethos suite #2840: the unplug pattern is about time as well as voltage, and a reading
-- that stops changing is what ends a fall that is only a sag.
local function updateMainPower(now)
  local config = session.batteryConfig
  local armed = session.isArmed
  if armed ~= true and armed ~= false then armed = nil end
  local lost, falling = mainPower.evaluate(
    tonumber(session.voltage), tonumber(session.becVoltage), mainPowerLatch,
    tonumber(config and config.cellCount), tonumber(session.current), now, armed)
  if lost ~= session.mainPowerLost or falling ~= session.mainPowerFalling then
    session.mainPowerLost = lost
    session.mainPowerFalling = falling
    publish()
  end
end

local function updateVoltage(protocol)
  if not telemetrySensors then return end
  local value = telemetrySensors.getValue(protocol, "voltage")
  if value ~= session.voltage then
    session.voltage = value
    publish()
  end
end

local function updateRfStatusTelemetry(protocol)
  if not telemetrySensors then return end

  local changed = false

  local current = telemetrySensors.getValue(protocol, "current")
  if current ~= session.current then
    session.current = current
    changed = true
  end

  local consumption = telemetrySensors.getValue(protocol, "consumption")
  if consumption ~= session.consumption then
    session.consumption = consumption
    changed = true
  end

  local throttlePercent = telemetrySensors.getValue(protocol, "throttle_percent")
  if throttlePercent ~= session.throttlePercent then
    session.throttlePercent = throttlePercent
    changed = true
  end

  local rpm = telemetrySensors.getValue(protocol, "rpm")
  if rpm ~= session.rpm then
    session.rpm = rpm
    changed = true
  end

  local linkQuality = telemetrySensors.getValue(protocol, "link")
  local linkSource = telemetrySensors.getSource and telemetrySensors.getSource(protocol, "link")
  local linkPercent = linkSource and linkSource.unit and linkSource:unit() == UNIT_PERCENT or false
  if linkPercent ~= session.linkQualityIsPercent then
    session.linkQualityIsPercent = linkPercent
    changed = true
  end
  if linkQuality ~= session.linkQuality then
    session.linkQuality = linkQuality
    changed = true
  end

  if changed then publish() end
end

-- PID/rate/battery/TV profile numbers, unpacked from the FC's "system_config"
-- telemetry sensor (lib/system_status.lua) -- not an MSP poll. Published so
-- app/pages/pids.lua (or any future page) can react to a profile switch
-- without touching tasks/ directly. A missing reading keeps the last known
-- values rather than blanking them, same as lib/telemetry_sensors.lua's own
-- miss-retry cache.
--
-- The firmware packs every profile as its index + 1 (wingflight-firmware
-- telemetry/status.c telemetrySystemConfig()), so a live FC never sends a
-- profile field of 0, nor above the profile count of 6. A 0 comes from a
-- sensor Ethos has discovered but that carries no data yet: decoded, it
-- would be announced as "Profile 0" and select battery profile index 0, and
-- clear every sensor-present flag. Such a reading counts as missing.
-- Ported from rotorflight-lua-ethos-suite PR #2402.
local function validProfile(value)
  return value >= 1 and value <= 6
end

local function validConfig(config)
  return validProfile(config.pidProfile)
    and validProfile(config.rateProfile)
    and validProfile(config.batteryProfile)
    and validProfile(config.tvProfile)
end

local function updateProfiles(protocol)
  if not telemetrySensors then return end
  local reading = telemetrySensors.getValue(protocol, "system_config")
  local config
  if reading ~= lastConfigReading then
    lastConfigReading = reading
    config = systemStatusCodec.decodeConfig(reading)
  end
  if config and not validConfig(config) then config = nil end
  if config and (session.systemConfig == nil or config.raw ~= session.systemConfig.raw) then
    session.systemConfig = config
    session.pidProfile = config.pidProfile
    session.rateProfile = config.rateProfile
    session.tvProfile = config.tvProfile

    -- The only 1-based battery profile value in the suite: the FC packs it as
    -- getCurrentBatteryProfileIndex() + 1. Converted here, once, so
    -- session.batteryProfile is 0-based everywhere else.
    local batteryProfile = batteryProfileIndex.fromTelemetrySensor(config.batteryProfile)
    if batteryProfile ~= session.batteryProfile then
      session.batteryProfile = batteryProfile
      if applyActiveProfileCells(session.batteryConfig, batteryProfile) then ensureLocalSmartFuel():reset() end
    end
    publish()
  end

  local armDisableFlags = telemetrySensors.getValue(protocol, "armdisableflags")
  if armDisableFlags ~= nil and armDisableFlags ~= session.armDisableFlags then
    session.armDisableFlags = armDisableFlags
    publish()
  end
end

-- Callers pass the 0-based index they just wrote via MSP 176
-- (widgets/dashboard.lua's writeBatteryProfile()), so validate, never re-base.
local function setBatteryProfile(value)
  local batteryProfile = batteryProfileIndex.index0(value)
  if batteryProfile == nil then return end
  if batteryProfile == session.batteryProfile then return end
  session.batteryProfile = batteryProfile
  if applyActiveProfileCells(session.batteryConfig, batteryProfile) then ensureLocalSmartFuel():reset() end
  publish()
end

local function updateAdjustment(protocol)
  if not telemetrySensors then return end
  local adjFunction = telemetrySensors.getValue(protocol, "adj_f")
  if adjFunction ~= session.adjFunction then
    session.adjFunction = adjFunction
    publish()
  end

  local adjValue = telemetrySensors.getValue(protocol, "adj_v")
  if adjValue ~= session.adjValue then
    session.adjValue = adjValue
    publish()
  end
end

local function updateEscTemp(protocol)
  if not telemetrySensors then return end
  local value = telemetrySensors.getValue(protocol, "temp_esc")
  if value ~= session.tempEsc then
    session.tempEsc = value
    publish()
  end
end

local function updateEscStatus(protocol)
  if not telemetrySensors then return end
  if not session.connected then return end
  local word = telemetrySensors.getValue(protocol, "esc_status")
  local signature = telemetrySensors.getValue(protocol, "esc_model")
  if word ~= session.escStatusWord or signature ~= session.escSignature then
    session.escStatusWord = word
    session.escSignature = signature
    publish()
  end
end

local function updateMcuTemp(protocol)
  if not telemetrySensors then return end
  if protocol == "crsf" then return end

  local value = telemetrySensors.getValue(protocol, "temp_mcu")
  if value ~= session.tempMcu then
    session.tempMcu = value
    publish()
  end
end

local function updateBecVoltage(protocol)
  if not telemetrySensors then return end
  local value = telemetrySensors.getValue(protocol, "bec_voltage")
  if value ~= session.becVoltage then
    session.becVoltage = value
    publish()
  end
end

local function updateGovernor(protocol)
  if not telemetrySensors then return end
  local governorState = telemetrySensors.getValue(protocol, "governor")
  if governorState ~= session.governorState then
    session.governorState = governorState
    publish()
  end
end

local function updateFlightMode(protocol)
  if not telemetrySensors then return end
  local flightModeFlags = telemetrySensors.getValue(protocol, "flight_mode")
  if flightModeFlags ~= session.flightModeFlags then
    session.flightModeFlags = flightModeFlags
    publish()
  end
end

-- Satellite count for the dashboard's info panel. Read on the profile
-- cadence: it changes slowly, and a model without GPS only costs the miss
-- backoff in lib/telemetry_sensors.lua.
local function updateGpsSats(protocol)
  if not telemetrySensors then return end
  local sats = telemetrySensors.getValue(protocol, "gps_sats")
  if sats ~= nil then sats = math.floor(sats) end
  if sats ~= session.gpsSats then
    session.gpsSats = sats
    publish()
  end
end

-- Live state from the FC's "system_status" telemetry sensor
-- (lib/system_status.lua). isArmed, gpsFixType and navBlocked are unpacked
-- for existing readers. A missing reading keeps the last known state rather
-- than guessing -- notably isArmed, which app/pages/configuration.lua's save
-- flow relies on to never send MSP_REBOOT while the aircraft could be armed.
--
-- gpsCommsLost is added here: the FC clears "GPS present" along with "GPS
-- healthy" when the module stops talking, so the loss can only be seen as
-- "was healthy earlier this connection, isn't now" (lib/system_alerts.lua).
local function updateSystemStatus(protocol, mspQueue)
  if not telemetrySensors then return end
  local raw = telemetrySensors.getValue(protocol, "system_status")
  -- This now runs each tick: decode only changed readings, without allocating
  -- status/logic tables while the sensor value stays the same.
  if raw == nil then return end
  if session.systemStatus and raw == session.systemStatus.raw then return end
  local status = systemStatusCodec.decodeStatus(raw)
  if status == nil then return end
  if session.systemStatus ~= nil and status.raw == session.systemStatus.raw then return end

  if status.gpsHealthy then gpsSeenHealthy = true end
  status.gpsCommsLost = gpsSeenHealthy and not status.gpsHealthy

  session.systemStatus = status
  local wasArmed = session.isArmed
  session.isArmed = status.armed
  -- Latch (#2548): a fresh armed answer sets it, a fresh disarmed answer clears
  -- it, and nil leaves it alone -- that nil is the post-disconnect window.
  if session.isArmed == true then
    session.armedUnconfirmed = true
  elseif session.isArmed == false then
    session.armedUnconfirmed = false
  end
  if session.isArmed ~= wasArmed then
    if session.isArmed == true then
      if mspQueue then mspQueue:clear() end
    elseif wasArmed == true then
      -- Retry missing elements immediately; in-flight reads remain deduplicated.
      if session.apiVersionSupported ~= false then runHandshake(mspQueue, session.mspTransport) end
    end
  end
  session.gpsFixType = status.gpsFix
  session.navBlocked = status.navBlocked
  publish()
end

local function updateFlightTimer(now)
  local changed, snapshot, event = flightTimer.update(session.connected, session.isArmed, now)
  -- Checked every tick, not only on change: the grace window can run out
  -- while the link stays down, and tasks/logging.lua has to learn that the
  -- flight can no longer be resumed.
  local resumable = flightTimer.resumable(now)
  if changed or resumable ~= session.flightResumable then
    session.flightResumable = resumable
    session.timerLive = snapshot.timerLive
    session.timerSession = snapshot.timerSession
    session.timerFlightCounted = snapshot.timerFlightCounted
    publish()
  end

  if event and loadModelPreferences() then
    local stats = ensureModelPreferences().stats(session.modelPreferences)
    if event.flightCounted then
      stats.flightcount = (tonumber(stats.flightcount) or 0) + 1
      session.modelPreferences = ensureModelPreferences().setStats(session.modelPreferences, stats)
      saveModelPreferences()
    end
    if event.finishedSegment and event.finishedSegment > 0 then
      stats = ensureModelPreferences().stats(session.modelPreferences)
      stats.lastflighttime = event.session or event.finishedSegment
      stats.totalflighttime = (tonumber(stats.totalflighttime) or 0) + event.finishedSegment
      session.modelPreferences = ensureModelPreferences().setStats(session.modelPreferences, stats)
      saveModelPreferences()
      scheduleStatsSync(1)
    end
  end

  -- A held flight kept the aircraft identity through the disconnect so its
  -- stats could land above; once nothing is held, drop it as setConnected()
  -- would have.
  if not session.connected and session.mcuId ~= nil and not flightTimer.inProgress(now) then
    clearAircraftIdentity()
    publish()
  end
end

local function onModelStatsUpdate(payload)
  if type(payload) ~= "table" or type(payload.stats) ~= "table" then return end
  if not session.mcuId or payload.mcuId ~= session.mcuId then return end
  loadModelPreferences()
  session.modelPreferences = ensureModelPreferences().setStats(session.modelPreferences, payload.stats)
  saveModelPreferences()
  scheduleStatsSync(0)
end

bus.subscribe("model.stats.update", onModelStatsUpdate)

local function onModelTimerUpdate(payload)
  if type(payload) ~= "table" then return end
  if not session.mcuId or payload.mcuId ~= session.mcuId then return end
  loadModelPreferences()
  session.modelPreferences = ensureModelPreferences().setTimerTarget(session.modelPreferences, payload.flighttime)
  saveModelPreferences()
end

bus.subscribe("model.timer.update", onModelTimerUpdate)

local function onModelSmartfuelTypeUpdate(payload)
  if type(payload) ~= "table" then return end
  if not session.mcuId or payload.mcuId ~= session.mcuId then return end
  loadModelPreferences()
  session.modelPreferences = ensureModelPreferences().setSmartfuelModelType(session.modelPreferences, payload.smartfuelModelType)
  saveModelPreferences()
  updateModelSnapshots()
  publish()
end

bus.subscribe("model.smartfuel_type.update", onModelSmartfuelTypeUpdate)

-- A manufacturer page that has read its ESC's limit, or the Preferences row, hands the figure
-- here. Only a changed figure is written: a page reads the limit on every visit (#2355).
local function onModelEscCurrentLimitUpdate(payload)
  if type(payload) ~= "table" then return end
  if not session.mcuId or payload.mcuId ~= session.mcuId then return end
  loadModelPreferences()
  local updated = ensureModelPreferences().setEscCurrentLimit(session.modelPreferences, payload.amps)
  if ensureModelPreferences().escCurrentLimit(updated) == session.escCurrentLimit then return end
  session.modelPreferences = updated
  saveModelPreferences()
  updateModelSnapshots()
  publish()
end

bus.subscribe("model.esc_current_limit.update", onModelEscCurrentLimitUpdate)

-- Setup > Power > Battery / SmartFuel each write straight to the FC (see
-- app/pages/power_battery.lua and app/pages/power_smartfuel.lua's own
-- onSaved hooks), but session.batteryConfig/smartfuelMode were only ever
-- fetched once, at connect (see runHandshake() above) and never re-polled
-- -- without this, SmartFuel (and anything else reading session.batteryConfig,
-- e.g. the dashboard) kept computing off the pre-edit values for the rest
-- of the connection.
local function onBatteryConfigSaved()
  if not session.connected then return end
  bus.publish("msp.request", ensureMspBattery().buildBatteryConfigReadMessage(function(data)
    applyActiveProfileCells(data, session.batteryProfile)
    session.batteryConfig = data
    session.handshake.batteryConfig = true
    -- The local estimator's chargeLevel/initialChargeLevel were seeded
    -- against the *old* min/full cell voltage, and update()'s own clamp
    -- only ever lets fuel fall, never rise -- without a reset, a saved
    -- change here could never be reflected upward for the rest of this
    -- connection.
    ensureLocalSmartFuel():reset()
    publish()
  end, function()
    session.handshake.batteryConfig = false
    publish()
  end))
end
bus.subscribe("battery.config.saved", onBatteryConfigSaved)

local function onSmartfuelConfigSaved()
  if not session.connected then return end
  bus.publish("msp.request", ensureMspBattery().buildSmartfuelConfigReadMessage(function(data)
    session.handshake.smartfuelConfig = true
    session.smartfuelMode = data.mode
    session.smartfuelVoltageFallPerSecond = data.voltageFallPerSecond
    session.smartfuelChargeDropPerSecond = data.chargeDropPerSecond
    ensureLocalSmartFuel():reset()
    publish()
  end, function(reason)
    if reason == "cleared" or reason == "queue_full" then
      session.handshake.smartfuelConfig = false
      publish()
      return
    end
    session.handshake.smartfuelConfig = true
    session.smartfuelMode = 0
    ensureLocalSmartFuel():reset()
    publish()
  end))
end
bus.subscribe("smartfuel.config.saved", onSmartfuelConfigSaved)

local function onCraftNameSaved(name)
  if not session.connected then return end
  if type(name) ~= "string" or name == "" then return end
  session.craftName = name
  recordCraftName()
  if settingsStore.read(settingsStore.syncNameEnabled) and model and model.name
    and session.craftName and session.craftName ~= "" then
    if not originalModelName then
      local ok, current = pcall(model.name)
      if ok then originalModelName = current end
    end
    pcall(model.name, session.craftName)
  end
  publish()
end
bus.subscribe("craft.name.saved", onCraftNameSaved)

-- If the FC computes smartfuel itself (smartfuelMode > 0), just mirror its
-- broadcast sensor. Otherwise run the local sigmoid/slew estimator
-- (lib/smartfuel_calc.lua) against live voltage/consumption telemetry.
-- Either way the result gets the same "reserve" remap
-- (lib/smartfuel_reserve.lua) so 0% means "at the FC's configured warning
-- threshold", not "at absolute-empty".
--
-- Self-caught bug: the "Smart Fuel" DIY sensor used to only get pushed to
-- in the mode == 0 (local-calc) branch, on the assumption that mode > 0
-- meant a native sensor already existed for anyone else to read. That's
-- not how the original suite's own tasks/scheduler/sensors/smart.lua
-- works: it calls createOrUpdateSensor() for its "Smart Fuel" sensor
-- unconditionally every wakeup, regardless of mode -- mode only selects
-- which *input* feeds the value (mirror the FC's raw broadcast, or run
-- the local estimator), never whether the app's own labelled sensor gets
-- created. Matched that here: ensureSmartfuelSensor():set() now always runs, so
-- "Smart Fuel" shows up as a real sensor either way (mirroring
-- lib/diy_sensor.lua's own existing-sensor check means this is a no-op
-- write rather than a duplicate if something else also broadcasts at the
-- same appId).
-- The local estimator's inputs, refilled every 0.5 s: SmartFuel:update() reads
-- them and keeps none.
local fuelInputs = {}

local function updateFuel(protocol)
  if not telemetrySensors then return end
  if session.smartfuelMode == nil or not session.batteryConfig then
    return
  end

  local bc = session.batteryConfig
  local percent
  -- Set by the local estimator when a nil answer is only a re-settling, not missing data.
  local settling

  if session.smartfuelMode > 0 then
    local raw = telemetrySensors.getValue(protocol, "smartfuel")
    if raw then
      percent = ensureSmartfuelReserve().applyPercent(raw, bc.consumptionWarningPercentage)
    end
  else
    local inputs = fuelInputs
    inputs.voltage = telemetrySensors.getValue(protocol, "voltage")
    inputs.consumption = telemetrySensors.getValue(protocol, "consumption")
    inputs.cellCount = bc.cellCount
    inputs.minV = bc.vbatMinCell
    inputs.fullV = bc.vbatFullCell
    inputs.packCapacity = batteryProfileCapacity(bc, session.batteryProfile)
    inputs.voltageFallPerSecond = session.smartfuelVoltageFallPerSecond
    inputs.chargeDropPerSecond = session.smartfuelChargeDropPerSecond
    inputs.warningPercent = bc.consumptionWarningPercentage
    inputs.isArmed = session.isArmed
    percent, settling = ensureLocalSmartFuel():update(inputs)
  end

  -- A nil while the estimator re-settles (after disarm the pack voltage rises as the
  -- load goes away, and the estimate starts again) is not "no data". Writing it would
  -- reset the Ethos sensor, which then shows as lost. Keep the last value, and keep
  -- re-sending it, because settling can outlast the 4 s Ethos allows between values.
  -- A real loss (no voltage, no config, a new battery config) still clears the sensor.
  if percent == nil and settling then
    ensureSmartfuelSensor():refresh()
  else
    ensureSmartfuelSensor():set(percent, session.connected)
    if percent ~= session.fuelPercent then
      if session.fuelPercent == nil and percent ~= nil then
        debugLog.print("[session] fuelPercent now available: " .. tostring(percent) .. "% (mode=" .. tostring(session.smartfuelMode) .. ")")
      end
      session.fuelPercent = percent
      publish()
    end
  end
end

-- Set by onModelSwitch(), cleared by the wakeup that acts on it.
local modelSwitched = false

-- Ethos switched to another model while this module stayed loaded. The next
-- wakeup takes the link as down for one tick, so everything known about the old
-- aircraft goes through the normal disconnect even when the new model's link is
-- already up by then.
local function onModelSwitch()
  modelSwitched = true
  -- The name belongs to the model that was left: restoring it on that
  -- disconnect would rename the model that is active now.
  originalModelName = nil
  tlm = system.getSource({category = CATEGORY_SYSTEM_EVENT, member = TELEMETRY_ACTIVE})
end

local function wakeup(mspQueue, protocol, transport, simSensors)
  local now = os.clock()
  local telemetryActive = tlm and tlm:state()

  -- Ethos's own TELEMETRY_ACTIVE flag can flap in the simulator -- override
  -- it with the sensor editor's "Telemetry State" switch instead whenever
  -- one is available (tasks/background.lua only ever passes simSensors
  -- when isSim), matching that original suite's own tasks/tasks.lua
  -- comment calling out exactly this flapping.
  if isSim and simSensors then
    telemetryActive = simSensors.telemetryState()
  end

  if modelSwitched then
    modelSwitched = false
    telemetryActive = false
    -- A flight still open belongs to the aircraft that was left. End it as a
    -- disarm would, while that aircraft's identity is known: the disconnect
    -- below would otherwise hold both for the next link to resume, and that
    -- link is another aircraft.
    if flightTimer.inProgress(now) then
      session.connected = true
      session.isArmed = false
      updateFlightTimer(now)
    end
    session.armedUnconfirmed = false
    publish()
  end

  if protocol ~= session.mspTransport then
    session.mspTransport = protocol
    publish()
  end

  if telemetryActive ~= session.connected then
    setConnected(telemetryActive == true, mspQueue, protocol)
  end

  -- Only affects which lib/telemetry_sensors.lua candidate table these
  -- lookups resolve against -- real transport-format gates below (the
  -- protocol == "crsf" check around ELRS custom-telemetry frame popping)
  -- keep using the real `protocol`, since that describes actual wire
  -- behaviour, not sensor-value lookup.
  local sensorProtocol = isSim and "sim" or protocol

  if session.connected then updateSystemStatus(sensorProtocol, mspQueue) end
  if session.connected and session.isArmed ~= true and session.apiVersionSupported ~= false
      and not isHandshakeComplete() and shouldRunScheduled("handshake_retry", 2.0, now) then
    runHandshake(mspQueue, protocol)
  end

  -- apiVersionSupported ~= false (not runHandshake()'s one-time reads,
  -- which must still run in order to determine this in the first place --
  -- only this block, everything below that re-issues MSP requests on
  -- every interval for as long as connected) -- so nil (still unread,
  -- give it a chance) and true (confirmed compatible) both proceed as
  -- before, but a confirmed-incompatible FC (wrong family, or the right
  -- family but too old -- see lib/msp_api_version.lua's
  -- classifyUnsupported()) stops here. Self-caught live: talking to a
  -- Wingflight FC with an rfsuite build left the radio visibly sluggish --
  -- every one of these MSP reads/re-reads (telemetry/profiles/governor/
  -- adjustment/blackbox, telemetry_config retried every
  -- TELEMETRY_CONFIG_RETRY_INTERVAL for as long as session.telemetrySlots
  -- stays nil, frsky provision retried similarly) was failing or timing
  -- out against firmware that can never answer them, and mspQueue retries
  -- each one internally before giving up -- constant, pointless churn.
  -- session.connected itself stays true throughout (still a real
  -- telemetry link -- see setConnected()), and apiVersionSupported resets
  -- to nil on disconnect (setConnected(false) below), so this
  -- automatically "starts over" and gives the next connection a fresh
  -- chance the moment there's a genuine link-loss/reconnect, not just a
  -- one-way latch.
  if SENSOR_CHECKS_ENABLED and session.apiVersionSupported ~= false then
    if shouldRunScheduled("telemetry", TELEMETRY_VALUE_INTERVAL, now) then
      updateVoltage(sensorProtocol)
      updateRfStatusTelemetry(sensorProtocol)
      updateEscTemp(sensorProtocol)
      updateEscStatus(sensorProtocol)
      updateMcuTemp(sensorProtocol)
      updateBecVoltage(sensorProtocol)
      updateMainPower(now)
      updateFuel(sensorProtocol)
    end

    if shouldRunScheduled("profiles", PROFILE_INTERVAL, now) then
      updateProfiles(sensorProtocol)
      updateGovernor(sensorProtocol)
      updateFlightMode(sensorProtocol)
      updateGpsSats(sensorProtocol)
    end

    if shouldRunScheduled("adjustment", ADJUSTMENT_INTERVAL, now) then
      updateAdjustment(sensorProtocol)
    end

    if shouldRunScheduled("blackbox", BLACKBOX_INTERVAL, now) then
      updateBlackboxSummary(mspQueue)
    end

    if session.connected and session.isArmed ~= true and not session.telemetrySlots
        and shouldRunScheduled("telemetry_config", TELEMETRY_CONFIG_RETRY_INTERVAL, now) then
      requestTelemetryConfig(mspQueue, protocol)
    end

    if session.connected and session.telemetrySlots and protocol == "sport" and not isSim
        and shouldRunScheduled("frsky_provision", FRSKY_PROVISION_RETRY_INTERVAL, now) then
      provisionFrskySensors(protocol)
    end

    if protocol == "crsf" and session.connected and shouldRunScheduled("elrs", ELRS_SENSOR_INTERVAL, now) then
      -- A capped drain (see tasks/elrs_sensors.lua's MAX_FRAMES_PER_WAKEUP)
      -- left frames queued: run again next tick rather than in 0.18s.
      if ensureElrsSensors().wakeup(transport, session.telemetrySlots) then
        nextScheduledAt.elrs = nil
      end
    end
  end

  updateFlightTimer(now)
  local flightPhase = flightRecord:update(session, liveSensors.read, now)
  if flightPhase ~= session.flightState then
    session.flightState = flightPhase
    publish()
  end

  if pendingStatsSync and pendingStatsSyncAt and now >= pendingStatsSyncAt then
    pendingStatsSync = false
    pendingStatsSyncAt = nil
    syncStatsWithFc(mspQueue)
  end

  -- Single flush point for every publish() this tick coalesced (including
  -- ones queued by mspQueue callbacks that fired during this same
  -- background-task tick, before scheduler:wakeup() reached this task --
  -- see tasks/background.lua's taskWakeup(): processQueue() always runs
  -- first). Session runs at a 0.05s scheduler interval, so anything marked
  -- dirty outside this tick (e.g. from a "battery.config.saved" handler
  -- firing off the app's own event, not this task's) is still picked up
  -- within ~50ms on the next tick.
  if dirty then
    dirty = false
    flush()
  end
end

local function setTelemetrySensors(instance)
  telemetrySensors = instance
end

return {
  wakeup = wakeup,
  onModelSwitch = onModelSwitch,
  setTelemetrySensors = setTelemetrySensors,
  setBatteryProfile = setBatteryProfile,
  isHandshakeComplete = isHandshakeComplete,
}
