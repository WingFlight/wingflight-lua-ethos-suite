-- Behaviour check for lib/system_alerts.lua with only one of the two packed
-- status words present.
--
-- Run it:
--     lua5.4 bin/system_status/verify_system_alerts.lua
--     lua5.4 bin/system_status/verify_system_alerts.lua --self-test
--
-- System Status and System Config are separate telemetry sensors, and a pilot
-- may select only one. Reboot required and Blackbox full come from System
-- Config alone, yet topBanner() and isActive() returned "nothing active"
-- whenever System Status was missing, so those alerts never showed on a model
-- sending only System Config. Every rule is now evaluated against whichever
-- words are present, with an empty table standing in for the missing one; that
-- is only safe while no rule reads true against an empty table, which this
-- check also pins.
--
-- Ported from rotorflight-lua-ethos-suite PR #2488's review.
--
-- --self-test loads a copy of system_alerts.lua with topBanner() gated on
-- System Status again and requires the config-only check to go red.

local function scriptDir()
  local src = debug.getinfo(1, "S").source
  local path = src:sub(1, 1) == "@" and src:sub(2) or src
  return (path:match("^(.*)[/\\][^/\\]*$")) or "."
end

local ROOT = scriptDir() .. "/../.."
local SRC = ROOT .. "/src/wfsuite"
local ALERTS_PATH = SRC .. "/lib/system_alerts.lua"

local SELF_TEST = arg and arg[1] == "--self-test"

local failures = 0
local checks = 0

local function check(label, ok, detail)
  checks = checks + 1
  if ok then
    print(string.format("  ok    %s", label))
  else
    failures = failures + 1
    print(string.format("  FAIL  %s", label))
    if detail then print("        " .. tostring(detail)) end
  end
end

local function readFile(path)
  local f = assert(io.open(path, "rb"))
  local data = f:read("*a")
  f:close()
  return data
end

local function mutate(source, old, new)
  local first = source:find(old, 1, true)
  assert(first, "self-test mutation not found: " .. old)
  assert(not source:find(old, first + 1, true), "self-test mutation not unique: " .. old)
  return source:sub(1, first - 1) .. new .. source:sub(first + #old)
end

local function loadAlerts(source)
  package.loaded["wfsuite.lib.system_status"] = nil
  package.loaded["wfsuite.lib.system_alerts"] = nil
  package.loaded["wfsuite.lib.require"] = function(name)
    local path = SRC .. "/" .. name
    return assert(loadfile(path))()
  end
  return assert(load(source or readFile(ALERTS_PATH), "@" .. ALERTS_PATH))()
end

local function findRule(alerts, id)
  for _, rule in ipairs(alerts.RULES) do
    if rule.id == id then return rule end
  end
  return nil
end

-- The central measurement, reused by --self-test.
local function configOnlyBanner(source)
  local alerts = loadAlerts(source)
  local rule, count = alerts.topBanner(nil, { rebootRequired = true })
  return rule and rule.id, count
end

local function run()
  local alerts = loadAlerts()

  local id, count = configOnlyBanner()
  check("System Config alone raises the reboot-required banner",
    id == "reboot_required" and count == 1, "top=" .. tostring(id) .. " count=" .. tostring(count))

  local blackbox = findRule(alerts, "blackbox_full")
  check("System Config alone drives the Blackbox full callout",
    blackbox ~= nil and alerts.isActive(blackbox, nil, { blackboxFull = true }) == true)

  local gyro = findRule(alerts, "gyro_overflow")
  check("System Status alone still drives its own rules",
    gyro ~= nil and alerts.isActive(gyro, { gyroOverflow = true }, nil) == true)

  local rule, n = alerts.topBanner(nil, nil)
  check("no words means no banner", rule == nil and n == 0)

  -- The empty table that stands in for a missing word must never make a rule
  -- fire on its own (a `not s.flag` predicate would).
  local fired = {}
  for _, r in ipairs(alerts.RULES) do
    if r.active({}, {}) == true then fired[#fired + 1] = r.id end
  end
  check("no rule is active against two empty words", #fired == 0, table.concat(fired, ","))

  rule = alerts.topBanner({}, { rebootRequired = true })
  check("with both words present the config rule still shows",
    rule ~= nil and rule.id == "reboot_required")

  -- Bits 23-28 are spare (were the removed out-of-trim monitor axes), so
  -- values there never raise a banner. The trim capture state decodes from
  -- System Status bits 22-23.
  local codec = assert(loadfile(SRC .. "/lib/system_status.lua"))()
  rule = alerts.topBanner(nil, codec.decodeConfig((1 << 23) | (2 << 25) | (1 << 27)))
  check("spare config bits 24-28 raise no banner", rule == nil or rule.id:find("^trim_") == nil)
  local status = codec.decodeStatus(1 << 22)
  check("trim capture state decodes as capturing", status.trimCapture == codec.TRIM_CAPTURE.CAPTURING)
  status = codec.decodeStatus(2 << 22)
  check("trim capture state decodes as captured", status.trimCapture == codec.TRIM_CAPTURE.CAPTURED)
  status = codec.decodeStatus(3 << 22)
  check("trim capture state decodes as refused", status.trimCapture == codec.TRIM_CAPTURE.REFUSED)
  check("a refused capture leaves bit 24 alone", codec.decodeStatus(3 << 22).blackboxLogging ~= true)
  status = codec.decodeStatus((2 << 22) | (1 << 29))
  check("a ground save decodes as captured and saved",
    status.trimCapture == codec.TRIM_CAPTURE.CAPTURED and status.trimSaved == true)
  status = codec.decodeStatus(2 << 22)
  check("a flight capture is not saved or over limit",
    status.trimSaved == false and status.trimOverLimit == false)
  status = codec.decodeStatus((3 << 22) | (1 << 30))
  check("an over-limit refusal decodes as refused and over limit",
    status.trimCapture == codec.TRIM_CAPTURE.REFUSED and status.trimOverLimit == true)
  check("the trim capture bits leave blackbox logging and the logic conditions alone",
    status.blackboxLogging == false and status.logic[4] == false)

  -- GPS can't navigate: System Config bit 29, banner only.
  rule = alerts.topBanner(nil, codec.decodeConfig(1 << 29))
  check("config bit 29 raises the GPS nav banner",
    rule ~= nil and rule.id == "gps_nav_unsupported" and rule.level == alerts.LEVEL.WARNING
      and rule.enterSound == nil)
  rule = alerts.topBanner(nil, codec.decodeConfig(1 << 28))
  check("bit 28 alone is not the GPS nav banner",
    rule == nil or rule.id ~= "gps_nav_unsupported")
end

local function selfTest()
  local statusOnly = mutate(readFile(ALERTS_PATH),
    "if status == nil and config == nil then return nil, 0 end",
    "if status == nil then return nil, 0 end")
  local id = configOnlyBanner(statusOnly)
  check("self-test: gating topBanner() on System Status hides the config-only banner",
    id == nil, "top=" .. tostring(id))
end

if SELF_TEST then
  print("system alerts self-test")
  selfTest()
else
  print("system alerts with one packed word")
  run()
end

print(string.format("%d/%d checks passed", checks - failures, checks))
if failures > 0 then os.exit(1) end
