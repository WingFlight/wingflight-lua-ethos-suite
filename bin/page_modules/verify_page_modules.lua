-- Behaviour and drift check for app/page_modules.lua, the release every page uses
-- when it is left (rotorflight-lua-ethos-suite#2975).
--
-- Run it:
--     lua5.4 bin/page_modules/verify_page_modules.lua
--
-- What it checks, and why:
--   1. HELD_BY against the sources. A module that stays loaded across page visits
--      (it is loaded through requireModule and no page releases it) and requires a
--      codec at file level holds that codec in an upvalue. If a page releases the
--      codec's key, the next visit parses a second copy beside the held one. Every
--      such pair must be in HELD_BY, and every HELD_BY entry must still be such a
--      pair. A lazy holder (a require inside a function) is not visible here; lib/require.lua marks those shared
--      at run time, and check 2 covers that path.
--   2. release(): drops a plain key, keeps a key lib/require.lua marks shared, and
--      keeps a HELD_BY key while its holder is loaded.
--   3. Leaving a page before its editor opened releases what the page file loaded:
--      servos and mixer_rules (Back while loading), curves (Back from the category
--      menu), diagnostics_info and diagnostics_rx_input_backup (Back, and the
--      cleanup handler).

local function scriptDir()
  local src = debug.getinfo(1, "S").source
  local path = src:sub(1, 1) == "@" and src:sub(2) or src
  local last = 0
  for i = 1, #path do
    local ch = path:sub(i, i)
    if ch == "/" or ch == string.char(92) then last = i end
  end
  if last == 0 then return "." end
  return path:sub(1, last - 1)
end

local ROOT = scriptDir() .. "/../.."
local SUITE = ROOT .. "/src/wfsuite"

local failures, checks = 0, 0
local function check(label, ok, detail)
  checks = checks + 1
  if ok then print(string.format("  ok    %s", label))
  else
    failures = failures + 1
    print(string.format("  FAIL  %s", label))
    if detail then print("        " .. tostring(detail)) end
  end
end

local function readFile(rel)
  local f = io.open(SUITE .. "/" .. rel, "rb")
  if not f then return nil end
  local s = f:read("a")
  f:close()
  return s
end

local function keyOf(path)
  return "wfsuite." .. path:gsub("%.lua$", ""):gsub("/", ".")
end

-- ---------------------------------------------------------------------------
-- 1. HELD_BY against the sources
-- ---------------------------------------------------------------------------

local function listSources()
  local isWindows = package.config:sub(1, 1) == "\\"
  local cmd
  if isWindows then
    cmd = 'cd /d "' .. SUITE:gsub("/", "\\") .. '" && dir /s /b /a-d *.lua'
  else
    cmd = 'cd "' .. SUITE .. '" && find app lib tasks widgets -name "*.lua"'
  end
  local files = {}
  local p = assert(io.popen(cmd))
  for line in p:lines() do
    line = line:gsub("\r$", ""):gsub("\\", "/")
    local rel = line:match("/src/wfsuite/(.+)$") or line
    if rel:match("^app/") or rel:match("^lib/") or rel:match("^tasks/") or rel:match("^widgets/") then
      files[#files + 1] = rel
    end
  end
  p:close()
  table.sort(files)
  return files
end

-- Files that hold a page's release lists: the pages, and the shared code that
-- releases on their behalf.
local function isReleaseSite(rel)
  return rel:match("^app/pages/") ~= nil
    or rel == "app/page_runtime.lua"
    or rel == "app/setup_wizard_ui.lua"
    or rel == "app/diagnostics_common.lua"
end

local function derivePairs()
  local files = listSources()
  local src = {}
  for _, rel in ipairs(files) do src[rel] = readFile(rel) end

  -- app/tool.lua's KEEP_APP_MODULES: never released by anyone.
  local keep = {}
  local block = (src["app/tool.lua"] or ""):match("local KEEP_APP_MODULES = (%b{})") or ""
  for key in block:gmatch('%["(wfsuite%.[%w_.]+)"%]') do keep[key] = true end

  -- Every key a release site names, other than the file's own key (its
  -- self-cache guard).
  local named = {}
  for _, rel in ipairs(files) do
    if isReleaseSite(rel) then
      local own = keyOf(rel)
      for key in src[rel]:gmatch('"(wfsuite%.[%w_.]+)"') do
        if key ~= own then named[key] = true end
      end
    end
  end

  -- Modules loaded through requireModule stay in package.loaded.
  local cached = {}
  for _, rel in ipairs(files) do
    for path in src[rel]:gmatch('requireModule%("([^"]+)"%)') do cached[path] = true end
  end

  local pairsFound = {}
  for _, rel in ipairs(files) do
    local holder = keyOf(rel)
    if cached[rel] and not named[holder] then
      for path in src[rel]:gmatch('\nlocal [%w_]+ = requireModule%("([^"]+)"%)') do
        local key = keyOf(path)
        if named[key] and not keep[key] and key ~= "wfsuite.lib.require" then
          pairsFound[#pairsFound + 1] = {key = key, holder = holder}
        end
      end
    end
  end
  return pairsFound, src
end

package.loaded["wfsuite.lib.require_capture"] = nil
local pageModules = assert(loadfile(SUITE .. "/app/page_modules.lua"))()
local HELD_BY = pageModules.HELD_BY

print("HELD_BY against the sources")
local found, src = derivePairs()
check("the derivation finds a known holder (blackbox_edit_page -> msp_feature_config)",
  (function()
    for _, p in ipairs(found) do
      if p.key == "wfsuite.lib.msp_feature_config" and p.holder == "wfsuite.app.pages.blackbox_edit_page" then return true end
    end
    return false
  end)())

local holdersOf = {}
for _, p in ipairs(found) do
  holdersOf[p.key] = holdersOf[p.key] or {}
  holdersOf[p.key][#holdersOf[p.key] + 1] = p.holder
end
for key, holders in pairs(holdersOf) do
  check(key .. " is in HELD_BY with its holder",
    #holders == 1 and HELD_BY[key] == holders[1],
    "held by " .. table.concat(holders, ", ") .. "; HELD_BY says " .. tostring(HELD_BY[key]))
end
for key, holder in pairs(HELD_BY) do
  local rel = holder:gsub("^wfsuite%.", ""):gsub("%.", "/") .. ".lua"
  local path = key:gsub("^wfsuite%.", ""):gsub("%.", "/") .. ".lua"
  local text = src[rel] or ""
  local escaped = path:gsub("[%.%-]", "%%%0")
  check("HELD_BY " .. key .. ": " .. holder .. " still requires it at file level",
    text:match('\nlocal [%w_]+ = requireModule%("' .. escaped .. '"%)') ~= nil,
    rel .. " does not require " .. path .. " at file level")
end

-- ---------------------------------------------------------------------------
-- 2. release()
-- ---------------------------------------------------------------------------

print("release()")
local sharedKeys = {}
package.loaded["wfsuite.lib.require_capture"] = {isShared = function(key) return sharedKeys[key] == true end}

package.loaded["wfsuite.lib.test_plain"] = {}
package.loaded["wfsuite.lib.test_shared"] = {}
sharedKeys["wfsuite.lib.test_shared"] = true
local heldKey = "wfsuite.lib.msp_feature_config"
local holderKey = HELD_BY[heldKey]
package.loaded[heldKey] = {}
package.loaded[holderKey] = {}

pageModules.release({"wfsuite.lib.test_plain", "wfsuite.lib.test_shared", heldKey})
check("a plain key is released", package.loaded["wfsuite.lib.test_plain"] == nil)
check("a key lib/require.lua marks shared is kept", package.loaded["wfsuite.lib.test_shared"] ~= nil)
check("a HELD_BY key is kept while its holder is loaded", package.loaded[heldKey] ~= nil)
package.loaded[holderKey] = nil
pageModules.release({heldKey})
check("a HELD_BY key is released once its holder is gone", package.loaded[heldKey] == nil)
-- field_layout is held by esc_forward_vendor (rotorflight-lua-ethos-suite#3006). No release list names it today: tool close releases it
-- from Ethos 26.2.2 on (app/tool.lua). If a page list ever names it, the holder keeps it, as for any key here.
local layoutKey = "wfsuite.app.field_layout"
local layoutHolder = HELD_BY[layoutKey]
package.loaded[layoutKey] = {}
package.loaded[layoutHolder] = {}
pageModules.release({layoutKey})
check("field_layout is kept while esc_forward_vendor holds it", package.loaded[layoutKey] ~= nil)
package.loaded[layoutHolder] = nil
pageModules.release({layoutKey})
check("field_layout is released once esc_forward_vendor is gone", package.loaded[layoutKey] == nil)
pageModules.release(nil)
check("release(nil) does nothing", true)
package.loaded["wfsuite.lib.test_shared"] = nil
package.loaded["wfsuite.lib.require_capture"] = nil

-- ---------------------------------------------------------------------------
-- 3. Leaving a page before its editor opened
-- ---------------------------------------------------------------------------

local function anything()
  return setmetatable({}, {
    __index = function() return anything() end,
    -- Five results: app/tile_grid.lua's metrics() gives that many.
    __call = function() return anything(), anything(), anything(), anything(), anything() end,
    __add = function() return 0 end,
    __sub = function() return 0 end,
    __mul = function() return 0 end,
    __div = function() return 0 end,
    __concat = function() return "" end,
    __lt = function() return false end,
    __le = function() return false end,
  })
end

local realLoadfile = loadfile
loadfile = function(path, mode, env)
  if type(path) == "string" then
    local f = io.open(path, "r")
    if f then f:close() else path = SUITE .. "/" .. path end
  end
  if env ~= nil then return realLoadfile(path, mode, env)
  elseif mode ~= nil then return realLoadfile(path, mode)
  else return realLoadfile(path) end
end

local function requireModule(name)
  local key = keyOf(name)
  local cached = package.loaded[key]
  if cached ~= nil then return cached end
  local chunk = assert(loadfile(name))
  local result = chunk()
  package.loaded[key] = (result == nil) and true or result
  return package.loaded[key]
end
package.loaded["wfsuite.lib.require"] = requireModule
package.loaded["wfsuite.app.page_modules"] = pageModules

lcd = anything()
system = anything()
form = anything()

local lastHeader = nil
local function installStubs(pageKeys)
  for _, key in ipairs(pageKeys) do package.loaded[key] = anything() end
  package.loaded["wfsuite.lib.bus"] = anything()
  package.loaded["wfsuite.app.header"] = {build = function(_, opts) lastHeader = opts; return anything() end}
  package.loaded["wfsuite.app.close_key"] = {shouldHandleClose = function() return false end}
  for _, key in ipairs({
    "wfsuite.app.field_layout", "wfsuite.app.page_runtime", "wfsuite.app.tile_grid",
    "wfsuite.app.progress_dialog", "wfsuite.lib.msp_eeprom", "wfsuite.lib.msp_status",
    "wfsuite.lib.build_info", "wfsuite.lib.memstats", "wfsuite.lib.debug_log",
  }) do
    package.loaded[key] = anything()
  end
  package.loaded["wfsuite.app.diagnostics_common"] = nil
end

local function stillLoaded(keys)
  local names = {}
  for _, key in ipairs(keys) do
    if package.loaded[key] ~= nil then names[#names + 1] = key end
  end
  return names
end

-- Opens a page with stubs for everything else, then leaves it through `leave`.
local function openAndLeave(label, script, keys, leave)
  print(label)
  installStubs(keys)
  lastHeader = nil
  local cleanup = nil
  local page = assert(loadfile(script))()
  local ok, err = pcall(page.open, {
    onBack = function() end,
    setEventHandler = function() end,
    setWakeupHandler = function() end,
    setPaintHandler = function() end,
    setCleanupHandler = function(fn) cleanup = fn end,
  })
  check("the page opens", ok, err)
  check("every page module is loaded before the leave", #stillLoaded(keys) == #keys)
  local how = leave(lastHeader, cleanup)
  check(how .. " releases every module the page file loaded",
    #stillLoaded(keys) == 0,
    "still loaded: " .. table.concat(stillLoaded(keys), ", "))
end

local function viaBack(header)
  if header and header.onBack then header.onBack() end
  return "Back"
end

local function viaCleanup(_, cleanup)
  if cleanup then cleanup() end
  return "the cleanup handler"
end

openAndLeave("servos: Back while the list loads", "app/pages/servos.lua", {
  "wfsuite.lib.msp_servo_center",
  "wfsuite.lib.msp_servo_config",
  "wfsuite.lib.msp_servo_names",
  "wfsuite.lib.msp_servo_override",
}, viaBack)

openAndLeave("mixer_rules: Back while the rules load", "app/pages/mixer_rules.lua", {
  "wfsuite.lib.msp_mixer_rules",
  "wfsuite.lib.msp_rx_map",
  "wfsuite.lib.msp_servo_names",
}, viaBack)

openAndLeave("curves: Back from the category menu", "app/pages/curves.lua", {
  "wfsuite.lib.msp_mixer_curves",
  "wfsuite.lib.msp_gain_curves",
  "wfsuite.lib.curve_points",
  "wfsuite.app.curves_visual",
}, viaBack)

openAndLeave("diagnostics_info: Back", "app/pages/diagnostics_info.lua", {
  "wfsuite.lib.bgtask_status",
}, viaBack)

openAndLeave("diagnostics_info: tool closed", "app/pages/diagnostics_info.lua", {
  "wfsuite.lib.bgtask_status",
}, viaCleanup)

openAndLeave("diagnostics_rx_input_backup: Back", "app/pages/diagnostics_rx_input_backup.lua", {
  "wfsuite.lib.msp_rx_input_backup_status",
}, viaBack)

openAndLeave("diagnostics_rx_input_backup: tool closed", "app/pages/diagnostics_rx_input_backup.lua", {
  "wfsuite.lib.msp_rx_input_backup_status",
}, viaCleanup)

print(string.format("\n%d checks, %d failed", checks, failures))
os.exit(failures == 0 and 0 or 1)
