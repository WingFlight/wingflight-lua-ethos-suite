-- Live telemetry sources and the dashboard's sensor values (#2344).
--
-- Shared by the dashboard and the session's flight recording, so both read the same
-- values. read(state, name) takes any table with the session's field names.

if package.loaded["wfsuite.lib.live_sensors"] then
  return package.loaded["wfsuite.lib.live_sensors"]
end

local live_sensors = {}

local liveSourceCache = {}
local liveMissRetryAt = {}
local liveMissCount = {}

-- Same fix as lib/telemetry_sensors.lua's own MISS_RETRY_INITIAL/_MAX: a flat
-- 5s lockout from the first miss meant a box whose sensor simply hadn't
-- broadcast yet (common right after connect) stayed blank for up to 5s
-- rather than the fraction of a second it actually took to start
-- broadcasting. Exponential backoff keeps the same eventual 5s cap for a
-- sensor that's genuinely absent on this build, while resolving a merely-late
-- one much sooner.
local LIVE_MISS_RETRY_INITIAL = 0.5
local LIVE_MISS_RETRY_MAX = 5.0
local LIVE_MISS_RETRY_MULTIPLIER = 2

-- Each protocol's candidates, in the order they are tried, live in their own
-- file and are loaded on the first lookup on that protocol: a model uses one
-- protocol, and the other's list would only sit in the heap. false marks a
-- protocol with no list.
local CANDIDATE_DIR = "lib/live_sensor_candidates/"
local LIVE_SENSOR_CANDIDATES = {}

local function liveProtocol(state)
  local protocol = state and state.mspTransport
  if protocol == "sport" or protocol == "crsf" then return protocol end
  return nil
end

local function liveSensorSource(protocol, name)
  if not protocol or not name then return nil end

  local byProtocol = liveSourceCache[protocol]
  if not byProtocol then
    byProtocol = {}
    liveSourceCache[protocol] = byProtocol
  end

  local source = byProtocol[name]
  if source then return source end

  local misses = liveMissRetryAt[protocol]
  local now = os.clock()
  if misses and misses[name] and now < misses[name] then return nil end

  local byName = LIVE_SENSOR_CANDIDATES[protocol]
  if byName == nil then
    local chunk = (protocol == "sport" or protocol == "crsf") and loadfile(CANDIDATE_DIR .. protocol .. ".lua")
    byName = chunk and chunk() or false
    LIVE_SENSOR_CANDIDATES[protocol] = byName
  end
  local candidates = byName and byName[name]
  if not candidates then return nil end
  for i = 1, #candidates do
    source = system.getSource(candidates[i])
    if source then
      byProtocol[name] = source
      if misses then misses[name] = nil end
      local missCounts = liveMissCount[protocol]
      if missCounts then missCounts[name] = nil end
      return source
    end
  end

  if not misses then
    misses = {}
    liveMissRetryAt[protocol] = misses
  end
  local missCounts = liveMissCount[protocol]
  if not missCounts then
    missCounts = {}
    liveMissCount[protocol] = missCounts
  end
  local count = (missCounts[name] or 0) + 1
  missCounts[name] = count
  local interval = math.min(LIVE_MISS_RETRY_INITIAL * (LIVE_MISS_RETRY_MULTIPLIER ^ (count - 1)), LIVE_MISS_RETRY_MAX)
  misses[name] = now + interval
  return nil
end

local function liveSensorValue(protocol, name)
  local source = liveSensorSource(protocol, name)
  if not source then return nil end
  if source.state and source:state() == false then return nil end
  return source:value()
end

local function sensorValue(widget, name)
  if not widget then return nil end
  if widget.connected ~= true then return nil end
  local protocol = liveProtocol(widget)
  if name == "voltage" then return widget.voltage or liveSensorValue(protocol, name), "V" end
  if name == "cell_voltage" then
    local cells = widget.batteryConfig and tonumber(widget.batteryConfig.cellCount)
    local voltage = tonumber(widget.voltage) or tonumber(liveSensorValue(protocol, "voltage"))
    if cells and cells > 0 and voltage then return voltage / cells, "V" end
    return nil, "V"
  end
  if name == "consumption" or name == "smartconsumption" then return widget.consumption or liveSensorValue(protocol, "consumption"), "mAh" end
  if name == "current" then return widget.current or liveSensorValue(protocol, name), "A" end
  if name == "throttle_percent" then return widget.throttlePercent or liveSensorValue(protocol, name), "%" end
  if name == "rpm" then return widget.rpm or liveSensorValue(protocol, name), "rpm" end
  if name == "motor2speed" then return liveSensorValue(protocol, name), "rpm" end
  if name == "link" then return widget.linkQuality or liveSensorValue(protocol, name), "dB" end
  if name == "rssi" or name == "vfr" then return liveSensorValue(protocol, name), "%" end
  if name == "smartfuel" or name == "fuel" then return widget.fuelPercent or liveSensorValue(protocol, "smartfuel"), "%" end
  if name == "watts" then
    local voltage = tonumber(widget.voltage) or tonumber(liveSensorValue(protocol, "voltage"))
    local current = tonumber(widget.current) or tonumber(liveSensorValue(protocol, "current"))
    if voltage and current then return voltage * current, "W" end
    return nil, "W"
  end
  -- Derived, not measured: the current as a percentage of the speed controller's own limit (#2355).
  -- Nil where no limit is on file for the model, which a box draws as `--`.
  if name == "esc_load" then
    local limit = tonumber(widget.escCurrentLimit)
    local current = tonumber(widget.current) or tonumber(liveSensorValue(protocol, "current"))
    if limit and limit > 0 and current then return current / limit * 100, "%" end
    return nil, "%"
  end
  if name == "governor" then return widget.governorState end
  if name == "pid_profile" then return widget.pidProfile end
  if name == "rate_profile" then return widget.rateProfile end
  if name == "battery_profile" then return widget.batteryProfile end
  if name == "temp_mcu" then return widget.tempMcu or liveSensorValue(protocol, name), "°C" end
  if name == "temp_esc" then return widget.tempEsc or liveSensorValue(protocol, name), "°C" end
  if name == "bec_voltage" then return widget.becVoltage or liveSensorValue(protocol, name), "V" end
  if name == "altitude" then return liveSensorValue(protocol, name), "m" end
  if name == "armflags" then
    if widget.isArmed == true then return 1 end
    if widget.isArmed == false then return 0 end
  end
  if name == "armdisableflags" then return widget.armDisableFlags end
  return nil
end

live_sensors.source = liveSensorSource
live_sensors.value = liveSensorValue
live_sensors.read = sensorValue

-- Drops the resolved sources and the miss backoff.
function live_sensors.reset()
  for _, t in ipairs({liveSourceCache, liveMissRetryAt, liveMissCount}) do
    for key in pairs(t) do t[key] = nil end
  end
end

package.loaded["wfsuite.lib.live_sensors"] = live_sensors
return live_sensors
