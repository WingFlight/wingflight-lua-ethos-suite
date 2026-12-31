-- The real background task pauses the bytecode pass while the model is armed (#2977).
--
-- Run from the repository root:
--     lua5.4 bin/luac_pass/verify_arming_gate.lua
--
-- verify_luac_pass.lua covers the pass with a state it is handed. This check runs the task itself
-- and publishes "session.update", so it fails when the task does not listen to that topic.

local function scriptDir()
  local src = debug.getinfo(1, "S").source
  local path = src:sub(1, 1) == "@" and src:sub(2) or src
  return (path:match("^(.*)[/\\][^/\\]*$")) or "."
end

local H = dofile(scriptDir() .. "/../perf/instruction_harness.lua")

local failures = 0
local function check(name, ok)
  io.stdout:write(string.format("%s  %s\n", ok and "ok  " or "FAIL", name))
  if not ok then failures = failures + 1 end
end

H.settings = {dashboard = {theme = "system/default", use_same_theme = true}}
H.useCrsf()
H.linkUp = false
assert(loadfile("main.lua"))().init()
local bus = package.loaded["wfsuite.lib.bus"]
local task = assert(H.registered.tasks[1], "background task did not register")

-- A pass that never ends and counts what it would have compiled, behind the task's own idle check.
local compiled = 0
package.loaded["wfsuite.lib.luac_precompile"] = {
  newListing = function() return {step = function() return true end} end,
  new = function(isIdle)
    return {
      step = function()
        if not isIdle() then return "waiting" end
        compiled = compiled + 1
        return "compiled"
      end,
      isDone = function() return false end,
      progress = function() return compiled, 1000 end,
      restartNeeded = function() return false end,
    }
  end,
}

-- What was compiled in five seconds, with this snapshot published before every wakeup.
local function run(snapshot)
  local before = compiled
  for _ = 1, 100 do
    H.advance(0.05)
    if snapshot then bus.publish("session.update", snapshot) end
    task.wakeup()
  end
  return compiled - before
end

run(nil) -- the start: boot delay and module loading
check("without a link the pass compiles", run(nil) > 0)
check("disarmed: the pass compiles", run({connected = true, isArmed = false}) > 0)
check("connected, armed state unknown: the pass waits", run({connected = true}) == 0)
check("armed: the pass waits", run({connected = true, isArmed = true}) == 0)
check("link lost after arming: the pass still waits", run({connected = false}) == 0)
check("disarmed again: the pass goes on", run({connected = true, isArmed = false}) > 0)

io.stdout:write(string.format("%d failed\n", failures))
os.exit(failures == 0 and 0 or 1)
