-- Mixer Rules page. Loaded on demand from Setup -> Mixer Rules.
--
-- Edits the MSP_MIXER_RULES / MSP_SET_MIXER_RULE command pair (cmd
-- 172/173, see lib/msp_mixer_rules.lua) -- the 32-slot rule table that
-- actually maps an input onto an output, distinct from both
-- app/pages/mixer_config.lua's MSP_MIXER_INPUT (per-axis Roll/Pitch/Yaw
-- gain scaling) and app/pages/curves.lua's MSP_MIXER_CURVES (the curve
-- *shapes* a rule's own Curve field can reference).
--
-- Two screens, mirroring app/pages/servos.lua's list->editor shape
-- (simpler than app/pages/curves.lua's three-screen category->slot->editor,
-- since there's only one pool here, not two):
--   open(): one-off whole-pool GET (own progress dialog, like
--     servos.lua's own top-level open()), then openList().
--   openList(): a full-width scrollable row per rule over the already-
--     fetched pool (every slot listed, matching Curves' own "list every
--     slot" convention -- no separate Add button; tapping an unused slot
--     IS how you add a rule), each row summarizing its rule
--     (operation/input/output, see summaryFor()) rather than a bare
--     "Rule N" tile -- tapping a row opens openEditor().
--   openEditor(): a PageRuntime-backed editor for one rule. Unlike a
--     curve, a rule has no point-array substructure -- lib/msp_mixer_rules.lua's
--     decoded shape is already flat scalar fields, so (unlike curves.lua's
--     own page-local flatten/unflatten) this page needs no extra glue
--     between the codec and app/field_layout.lua.
--
-- Move Up/Move Down/Delete Rule are exposed directly on configured list
-- rows, where the slot order is visible. Rule evaluation ORDER matters
-- (a Set rule establishes a base value; later Add/Mul rules for the same
-- output compound on it in array order -- see lib/msp_mixer_rules.lua's
-- header), so Move Up/Down swap this rule's data with the adjacent
-- slot's and write both back, mirroring wingflight-configurator's own
-- Mixer.swapRules; Delete clears this slot to lib/msp_mixer_rules.lua's
-- defaultRule() (oper=0, matching the firmware's own "unused" gate). All
-- three write directly (plus an EEPROM commit) rather than going through
-- the editor's pending-edit Save flow.
--
-- `condition` is exposed as a bare "None"/"Condition 1".."Condition 16"
-- index -- Logic Conditions (LOGIC_CONDITION_COUNT=16) has no port in
-- this suite at all (no name, no gating status), same treatment `curve`
-- slots got before app/pages/curves.lua existed. `weight`/`weightNeg` are
-- exposed raw (two plain signed fields) rather than reconstructed into
-- wingflight-configurator's derived Weight/Differential%/Reverse
-- presentation -- both raw fields are independently meaningful (gain
-- applied when input is positive vs. negative) without it, so this page
-- doesn't need to duplicate that conversion logic at all. That conversion
-- (src/tabs/mixer/util.js in that project) round-trips normal Reverse +
-- Differential rules correctly as of its 2026-08-10 fix, but stays
-- documented there as lossy for out-of-range/mismatched-sign values from
-- hand-editing via CLI -- another reason to keep this page on the raw
-- fields rather than inherit that edge case here too.

local requireModule = package.loaded["wfsuite.lib.require"] or assert(loadfile("lib/require.lua"))()
local pageModules = requireModule("app/page_modules.lua")
local bus = requireModule("lib/bus.lua")
local closeKey = requireModule("app/close_key.lua")
local fieldLayout = requireModule("app/field_layout.lua")
local header = requireModule("app/header.lua")
local pageRuntime = requireModule("app/page_runtime.lua")
local progressDialog = requireModule("app/progress_dialog.lua")
local curveSlotLabels = requireModule("app/curve_slot_labels.lua")
local eeprom = requireModule("lib/msp_eeprom.lua")
local mixerRules = requireModule("lib/msp_mixer_rules.lua")
local rxMapApi = requireModule("lib/msp_rx_map.lua")
local servoNamesApi = requireModule("lib/msp_servo_names.lua")

-- Loaded by this file at load time, so the page releases them when it is left, not
-- only after an editor was opened (app/page_modules.lua).
local PAGE_MODULE_KEYS = {
  "wfsuite.lib.msp_mixer_rules",
  "wfsuite.lib.msp_rx_map",
  "wfsuite.lib.msp_servo_names",
}

local function releasePageModules()
  pageModules.release(PAGE_MODULE_KEYS)
end

local PAGE_TITLE = "@i18n(app.modules.mixer_rules.name)@"
local MSG_LOADING_TITLE = "@i18n(app.msg_loading)@"
local MSG_LOADING_BODY = "@i18n(app.msg_loading_from_fbl)@"
local MSG_LOAD_ERROR = "@i18n(app.modules.ports.load_error_prefix)@"
local BTN_OK = "@i18n(app.btn_ok)@"
local BTN_CANCEL = "@i18n(app.btn_cancel)@"

-- oper: 0=None(unused)/1=Set/2=Add/3=Mul -- matches lib/msp_mixer_rules.lua's
-- own FIELD_META.oper range and wingflight-configurator's Mixer.js operNames.
local OPER_OPTIONS = {
  {"@i18n(app.modules.mixer_rules.oper_none)@", 0},
  {"@i18n(app.modules.mixer_rules.oper_set)@", 1},
  {"@i18n(app.modules.mixer_rules.oper_add)@", 2},
  {"@i18n(app.modules.mixer_rules.oper_mul)@", 3},
}

-- input: wire values 0-26 and 30-35, matching wingflight-configurator's
-- Mixer.js inputNames -- 0 None, 1-4 Stabilized R/P/Y/T, 5-8 RC Command
-- R/P/Y/T, 9-12 RC Channel R/P/Y/T, 13-26 CH #5-#18 and 30-35 CH #19-#24
-- (raw numbered channels beyond the named first four -- no AUX-style naming
-- so the list doesn't switch numbering schemes partway through). The
-- thrust-vector inputs (27-29) aren't offered here.
--
-- The 9-12 RC Channel Roll/Pitch/Yaw/Throttle "bypass" entries read that
-- logical axis's RC input *after* wingflight-firmware's rcmap indirection
-- (rx.c's readRxChannels(): rawChannel = rxConfig()->rcmap[axis]) -- so
-- "Roll" means whatever physical channel the pilot's radio has mapped to
-- it, never a fixed "Roll = CH1" (AETR vs TAER vs custom maps all differ;
-- see wingflight-configurator's src/js/Mixer.js inputLabel() for the same
-- resolution done there). lib/msp_rx_map.lua reports that mapping in the
-- same order (aileron=Roll, elevator=Pitch, rudder=Yaw, throttle=Throttle);
-- bypassLabel() below shows the pilot's actual channel when that data is
-- available, falling back to the plain function name otherwise.
local RCCH_BYPASS_ROLE_LABELS = {
  "@i18n(app.modules.mixer_rules.input_role_roll)@",
  "@i18n(app.modules.mixer_rules.input_role_pitch)@",
  "@i18n(app.modules.mixer_rules.input_role_yaw)@",
  "@i18n(app.modules.mixer_rules.input_role_throttle)@",
}
local RCCH_BYPASS_FALLBACK_LABELS = {
  "@i18n(app.modules.mixer_rules.input_rcch_roll)@",
  "@i18n(app.modules.mixer_rules.input_rcch_pitch)@",
  "@i18n(app.modules.mixer_rules.input_rcch_yaw)@",
  "@i18n(app.modules.mixer_rules.input_rcch_throttle)@",
}
local RCCH_BYPASS_RXMAP_FIELDS = {"aileron", "elevator", "rudder", "throttle"}

local function bypassChannel(roleIdx, rxMap)
  local channel = rxMap and rxMap[RCCH_BYPASS_RXMAP_FIELDS[roleIdx]]
  return type(channel) == "number" and (channel + 1) or nil
end

local function bypassLabel(roleIdx, rxMap)
  local channel = bypassChannel(roleIdx, rxMap)
  if channel then
    return string.format("@i18n(app.modules.mixer_rules.input_rcch_fmt)@", channel) ..
      " (" .. RCCH_BYPASS_ROLE_LABELS[roleIdx] .. ")"
  end
  return RCCH_BYPASS_FALLBACK_LABELS[roleIdx]
end

local function buildInputOptions(rxMap)
  local options = {
    {"@i18n(app.modules.mixer_rules.input_none)@", 0},
    {"@i18n(app.modules.mixer_rules.input_stab_roll)@", 1},
    {"@i18n(app.modules.mixer_rules.input_stab_pitch)@", 2},
    {"@i18n(app.modules.mixer_rules.input_stab_yaw)@", 3},
    {"@i18n(app.modules.mixer_rules.input_stab_throttle)@", 4},
    {"@i18n(app.modules.mixer_rules.input_rccmd_roll)@", 5},
    {"@i18n(app.modules.mixer_rules.input_rccmd_pitch)@", 6},
    {"@i18n(app.modules.mixer_rules.input_rccmd_yaw)@", 7},
    {"@i18n(app.modules.mixer_rules.input_rccmd_throttle)@", 8},
  }

  -- Combined bypass-Roll/Pitch/Yaw/Throttle (wire 9-12) + raw CH#5-18 (wire
  -- 13-26) run, sorted into ascending physical-channel order once rxMap
  -- resolves all four bypass channels -- otherwise the bypass group's fixed
  -- Roll/Pitch/Yaw/Throttle order can show e.g. "CH #2 (Roll)" ahead of
  -- "CH #1 (Throttle)", then jump straight to "CH #5" right after, which
  -- reads as out of order even though every value is correct. Falls back to
  -- wire-value order (bypass group by function, then CH#5-18) when rxMap
  -- hasn't resolved every bypass channel yet, since there's nothing to sort
  -- by then.
  local channelRun = {}
  for roleIdx = 1, 4 do
    channelRun[#channelRun + 1] = {
      label = bypassLabel(roleIdx, rxMap),
      value = 8 + roleIdx,
      channel = bypassChannel(roleIdx, rxMap),
    }
  end
  for ch = 5, 18 do
    channelRun[#channelRun + 1] = {
      label = string.format("@i18n(app.modules.mixer_rules.input_rcch_fmt)@", ch),
      value = 13 + (ch - 5),
      channel = ch,
    }
  end

  local sortable = true
  for _, entry in ipairs(channelRun) do
    if entry.channel == nil then sortable = false end
  end
  if sortable then
    table.sort(channelRun, function(a, b) return a.channel < b.channel end)
  end

  for _, entry in ipairs(channelRun) do
    options[#options + 1] = {entry.label, entry.value}
  end

  -- CH #19-#24 are wire 30-35, after the thrust-vector inputs (27-29), so
  -- existing input numbers didn't move (firmware pg/mixer.h).
  for ch = 19, 24 do
    options[#options + 1] = {
      string.format("@i18n(app.modules.mixer_rules.input_rcch_fmt)@", ch),
      30 + (ch - 19),
    }
  end

  return options
end

-- Rebuilt with the real rxMap once open() below fetches it; this default
-- (rxMap=nil, so bypassLabel() falls back to the plain function names) is
-- what summaryFor()/labelFor() see if either is ever called before that.
local INPUT_OPTIONS = buildInputOptions(nil)

-- output: 29 entries -- 0 None, 1-24 Servo 1-24 (the wire value is the
-- servo number), 27-30 Motor 1-4 (wire value minus 26). 25 and 26 are
-- reserved and never offered; 31-36 no longer exist (MSP API 22.16). A servo
-- is a servo: servo N is sent on PWM output N where the board has one and on
-- channel N of a bus output when one is set up, so there is one name for it.
-- Matches wingflight-configurator's Mixer.js outputOrder()/outputLabel() and
-- firmware flight/mixer.h.
--
-- A servo with a name (MSP2_WING_SERVO_NAMES, read by open() below) shows it:
-- "Servo 1 (L AIL)", as the Configurator does.
-- Inlined rather than taken from lib/servo_names.lua, which would load the
-- setup wizard's surface code onto this page for one line.
local function servoLabel(n, names)
  local label = string.format("@i18n(app.modules.mixer_rules.output_servo_fmt)@", n)
  local name = names and names[n - 1]
  if name and name ~= "" then return label .. " (" .. name .. ")" end
  return label
end

local function buildOutputOptions(names)
  local options = {
    {"@i18n(app.modules.mixer_rules.output_none)@", 0},
  }
  for n = 1, 24 do
    options[#options + 1] = {
      servoLabel(n, names),
      n,
    }
  end
  for n = 1, 4 do
    options[#options + 1] = {
      string.format("@i18n(app.modules.mixer_rules.output_motor_fmt)@", n),
      26 + n,
    }
  end
  return options
end

-- Rebuilt with the servo names once open() has read them.
local OUTPUT_OPTIONS = buildOutputOptions(nil)

-- condition: 0=always active, 1-16=Logic Condition N (bare index -- see
-- this file's own header for why).
local CONDITION_OPTIONS = {
  {"@i18n(app.modules.mixer_rules.condition_none)@", 0},
}
for n = 1, 16 do
  CONDITION_OPTIONS[#CONDITION_OPTIONS + 1] = {
    string.format("@i18n(app.modules.mixer_rules.condition_slot_fmt)@", n),
    n,
  }
end

-- curve: 0=None, 1-8 = the same Mixer-category 8-slot pool
-- app/pages/curves.lua edits -- shares the exact "Curve N" label
-- convention app/pages/master_gains.lua already uses for its own
-- gain-curve pickers.
local CURVE_OPTIONS = curveSlotLabels.optionsTable(8)

-- role: descriptive tag only (mixerRuleRole_e, pg/mixer.h) -- the
-- mixer evaluator never reads it. Lets a pilot (or this suite) recognize
-- "the" rule serving a known role, e.g. flap-to-elevator compensation,
-- regardless of which slot it lives in.
local ROLE_OPTIONS = {
  {"@i18n(app.modules.mixer_rules.role_none)@", 0},
  {"@i18n(app.modules.mixer_rules.role_flap_compensation)@", 1},
  {"@i18n(app.modules.mixer_rules.role_differential_thrust_yaw)@", 2},
}

local function ruleTitle(n)
  return string.format("@i18n(app.modules.mixer_rules.tile_rule_fmt)@", n)
end

local function cloneRule(rule)
  if not rule then return mixerRules.defaultRule() end
  return {
    oper = rule.oper or 0,
    input = rule.input or 0,
    output = rule.output or 0,
    offset = rule.offset or 0,
    weight = rule.weight or 0,
    weightNeg = rule.weightNeg or 0,
    speed = rule.speed or 0,
    curve = rule.curve or 0,
    condition = rule.condition or 0,
    role = rule.role or 0,
  }
end

-- Looks up the already-i18n-resolved display label for a wire value out
-- of one of the *_OPTIONS tables above -- "@i18n(KEY)" + "@" tags (split
-- here so this comment itself doesn't get matched and flagged unresolved
-- by the resolver -- see app/header.lua's own comment for the same
-- issue) are a build-time text substitution (see
-- .vscode/scripts/resolve_i18n_tags.py), so by the time this code
-- actually runs, option[1] is already plain display text, safe to read
-- back for a summary string.
local function labelFor(options, value)
  for _, opt in ipairs(options) do
    if opt[2] == value then return opt[1] end
  end
  return tostring(value)
end

-- One-line list-row summary: "N. Empty" for an unused slot, or
-- "N. <Operation>  <Input> -> <Output>" for a configured one -- lets the
-- list screen show enough to recognize a rule at a glance, matching
-- Ethos's own native list screens (e.g. the built-in Mixes page) rather
-- than a bare "Rule N" tile a pilot would have to open to identify.
local function summaryFor(index, rule)
  if mixerRules.isEmpty(rule) then
    return index .. ". @i18n(app.modules.mixer_rules.tile_empty)@"
  end
  return index .. ". " .. labelFor(OPER_OPTIONS, rule.oper) .. "  " ..
    labelFor(INPUT_OPTIONS, rule.input) .. " -> " .. labelFor(OUTPUT_OPTIONS, rule.output)
end

local openList

local function writeRule(index, rule)
  bus.publish("msp.request", mixerRules.buildWriteMessage(index, rule))
end

local function commitRuleActions()
  bus.publish("msp.request", eeprom.buildWriteMessage())
end

local function moveRule(opts, listState, index, delta)
  local other = index + delta
  if other < 0 or other > mixerRules.RULE_COUNT - 1 then return end

  local mine = listState.pool[index + 1]
  local theirs = listState.pool[other + 1]
  listState.pool[index + 1], listState.pool[other + 1] = theirs, mine
  listState.selected = other + 1
  writeRule(other, mine)
  writeRule(index, theirs)
  commitRuleActions()
  openList(opts, listState)
end

local function deleteRule(opts, listState, index)
  local cleared = mixerRules.defaultRule()
  listState.pool[index + 1] = cleared
  listState.selected = index + 1
  writeRule(index, cleared)
  commitRuleActions()
  openList(opts, listState)
end

local function confirmDeleteRule(opts, listState, index)
  form.openDialog({
    title = "@i18n(app.modules.mixer_rules.delete_rule)@",
    message = summaryFor(index + 1, listState.pool[index + 1]),
    buttons = {
      {label = BTN_OK, action = function()
        deleteRule(opts, listState, index)
        return true
      end},
      {label = BTN_CANCEL, action = function() return true end},
    },
    wakeup = function() end,
    paint = function() end,
    options = TEXT_LEFT,
  })
end

local function openEditor(opts, listState, index)
  local runtime
  runtime = pageRuntime.new({
    pageTitle = PAGE_TITLE .. " / " .. ruleTitle(index + 1),
    logTag = "mixer_rules_editor",
    -- Back returns to the list, inside the page (app/header.lua's info button).
    info = false,
    mspModule = mixerRules.forSlot(index),
    initialData = cloneRule(listState.pool[index + 1]),
    opts = {
      onBack = function() openList(opts, listState) end,
      setEventHandler = opts.setEventHandler,
      setWakeupHandler = opts.setWakeupHandler,
      setPaintHandler = opts.setPaintHandler,
      setCleanupHandler = opts.setCleanupHandler,
    },
    profileField = "none",
    beforeSave = function(rt)
      listState.pool[index + 1] = cloneRule(rt.data)
    end,
  })

  form.clear()
  runtime:buildChrome()

  fieldLayout.buildSingle(runtime, "@i18n(app.modules.mixer_rules.operation)@", {key = "oper", choices = OPER_OPTIONS})
  fieldLayout.buildSingle(runtime, "@i18n(app.modules.mixer_rules.input)@", {key = "input", choices = INPUT_OPTIONS})
  fieldLayout.buildSingle(runtime, "@i18n(app.modules.mixer_rules.output)@", {key = "output", choices = OUTPUT_OPTIONS})
  fieldLayout.buildSingle(runtime, "@i18n(app.modules.mixer_rules.offset)@", {key = "offset"})
  fieldLayout.buildSingle(runtime, "@i18n(app.modules.mixer_rules.weight)@", {key = "weight"})
  fieldLayout.buildSingle(runtime, "@i18n(app.modules.mixer_rules.weight_neg)@", {key = "weightNeg"})
  fieldLayout.buildSingle(runtime, "@i18n(app.modules.mixer_rules.speed)@", {key = "speed"})
  fieldLayout.buildSingle(runtime, "@i18n(app.modules.mixer_rules.curve)@", {key = "curve", choices = CURVE_OPTIONS})
  fieldLayout.buildSingle(runtime, "@i18n(app.modules.mixer_rules.condition)@", {key = "condition", choices = CONDITION_OPTIONS})
  fieldLayout.buildSingle(runtime, "@i18n(app.modules.mixer_rules.role)@", {key = "role", choices = ROLE_OPTIONS})

  runtime:loadInitial()
end

openList = function(opts, listState)
  local function leaveList()
    releasePageModules()
    if opts.onBack then opts.onBack() end
  end

  form.clear()
  local headerHandle = header.build(PAGE_TITLE, {onBack = leaveList})

  if opts.setEventHandler then
    opts.setEventHandler(function(category, value)
      if closeKey.shouldHandleClose(category, value) then
        leaveList()
        return true
      end
      return false
    end)
  end
  if opts.setWakeupHandler then opts.setWakeupHandler(nil) end
  if opts.setPaintHandler then opts.setPaintHandler(nil) end
  if opts.setCleanupHandler then opts.setCleanupHandler(nil) end

  -- One full-width row per rule, normal document flow (form.addLine() +
  -- form.getFieldSlots() for the row's own y/h) rather than a tile grid
  -- -- Ethos's own native list screens (e.g. the built-in Mixes page)
  -- scroll a plain stack of rows like this natively, and a full-width
  -- row has room for a real summary (see summaryFor()) instead of a bare
  -- "Rule N" tile label.
  --
  -- x/w come from lcd.getWindowSize() instead of the slot's own x/w --
  -- confirmed live: form.getFieldSlots(line, {0}) on a blank-titled line
  -- still reserves an implicit label-zone on the left (roughly half the
  -- screen), giving a single {0} flex slot only the remaining right
  -- portion, not the true full width. app/pages/alignment.lua's own
  -- control row already works around this exact gap the same way --
  -- trust the slot for y/h only, compute x/w by hand.
  --
  -- Left/right margins deliberately asymmetric: confirmed live, a
  -- scrollable page (this list, unlike any single-screen editor built so
  -- far) reserves a scrollbar gutter on the right (~12px) that
  -- lcd.getWindowSize() doesn't appear to already exclude -- rows sized
  -- off the raw window width ran under/into that gutter.
  local winW = ({lcd.getWindowSize()})[1]
  local rowLeftMargin = 4
  local rowRightMargin = 12
  local rowX, rowW = rowLeftMargin, winW - rowLeftMargin - rowRightMargin
  local buttonGap = 4
  local actionW = math.max(30, math.floor(winW * 0.07))
  local actionTotalW = (actionW * 3) + (buttonGap * 3)

  local buttons = {}
  for i = 1, mixerRules.RULE_COUNT do
    local rule = listState.pool[i]
    local active = not mixerRules.isEmpty(rule)
    local line = form.addLine("")
    local slot = form.getFieldSlots(line, {0})[1]
    local mainW = active and (rowW - actionTotalW) or rowW
    buttons[i] = form.addButton(line, {x = rowX, y = slot.y, w = mainW, h = slot.h}, {
      text = summaryFor(i, rule),
      options = FONT_S + LEFT,
      press = function()
        listState.selected = i
        openEditor(opts, listState, i - 1)
      end,
    })

    if active then
      local x = rowX + mainW + buttonGap
      form.addButton(line, {x = x, y = slot.y, w = actionW, h = slot.h}, {
        text = "Up",
        options = FONT_S + CENTERED,
        press = function() moveRule(opts, listState, i - 1, -1) end,
      })
      x = x + actionW + buttonGap
      form.addButton(line, {x = x, y = slot.y, w = actionW, h = slot.h}, {
        text = "Dn",
        options = FONT_S + CENTERED,
        press = function() moveRule(opts, listState, i - 1, 1) end,
      })
      x = x + actionW + buttonGap
      form.addButton(line, {x = x, y = slot.y, w = actionW, h = slot.h}, {
        text = "X",
        options = FONT_S + CENTERED,
        press = function() confirmDeleteRule(opts, listState, i - 1) end,
      })
    end
  end

  if buttons[listState.selected] then
    buttons[listState.selected]:focus()
  else
    headerHandle.focusMenu()
  end
end

local function open(opts)
  local disposed = false
  local pendingPool = nil
  local pendingError = nil
  -- Best-effort: an RX_MAP failure still resolves rxMapDone (with rxMap left
  -- nil) rather than blocking the page on it -- the pool is what this page
  -- actually edits, bypassLabel()'s plain-name fallback covers the rest.
  local rxMap = nil
  local rxMapDone = false
  -- Best-effort too: firmware without servo names refuses the read.
  local servoNames = nil
  local namesDone = false
  local dialog = nil

  local function closeDialog(force)
    if not dialog then return end
    local d = dialog
    dialog = nil
    pcall(function() d:value(100) end)
    pcall(function() d:close(force == true) end)
  end

  local function goBack()
    disposed = true
    closeDialog(true)
    releasePageModules()
    if opts.onBack then opts.onBack() end
  end

  form.clear()
  header.build(PAGE_TITLE, {onBack = goBack})
  form.addLine(MSG_LOADING_TITLE)
  dialog = progressDialog.open({
    title = MSG_LOADING_TITLE,
    message = MSG_LOADING_BODY,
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
    opts.setCleanupHandler(function()
      disposed = true
      closeDialog(true)
    end)
  end
  if opts.setWakeupHandler then
    opts.setWakeupHandler(function()
      if disposed then return end
      if pendingError then
        pendingError = nil
        closeDialog()
        form.clear()
        header.build(PAGE_TITLE, {onBack = goBack})
        form.addLine(MSG_LOAD_ERROR .. " " .. PAGE_TITLE)
        return
      end
      if pendingPool and rxMapDone and namesDone then
        INPUT_OPTIONS = buildInputOptions(rxMap)
        OUTPUT_OPTIONS = buildOutputOptions(servoNames)
        local listState = {pool = pendingPool, selected = 1}
        closeDialog()
        opts.setWakeupHandler(nil)
        openList(opts, listState)
      end
    end)
  end

  bus.publish("msp.request", mixerRules.buildReadPoolMessage(function(pool)
    if disposed then return end
    pendingPool = pool
  end, function()
    if disposed then return end
    pendingError = true
  end))

  bus.publish("msp.request", rxMapApi.buildReadMessage(function(data)
    if disposed then return end
    rxMap = data
    rxMapDone = true
  end, function()
    if disposed then return end
    rxMap = nil
    rxMapDone = true
  end))

  bus.publish("msp.request", servoNamesApi.buildReadMessage(function(names)
    if disposed then return end
    servoNames = names
    namesDone = true
  end, function()
    if disposed then return end
    servoNames = nil
    namesDone = true
  end))
end

return {open = open}
