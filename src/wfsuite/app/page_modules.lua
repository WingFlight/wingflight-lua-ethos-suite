-- Lets go of the modules a page loaded for itself when the page closes.
-- Port of rotorflight-lua-ethos-suite#3007.
--
-- Every page release goes through release(): app/page_runtime.lua's
-- unloadPackageKeys, the UNLOAD_PACKAGE_KEYS lists of the pages that keep their own
-- state, the setup wizard (app/setup_wizard_ui.lua's unload()) and the read-only
-- diagnostics pages (app/diagnostics_common.lua). lib/require.lua memoises in
-- package.loaded, so a key left there holds its parse heap until the tool closes.
--
-- A key is not dropped while another owner still holds the module:
--   * lib/require.lua marks it shared: the background task or the dashboard asked
--     for it too.
--   * A module in HELD_BY below is loaded. Such a holder stays loaded across page
--     visits and keeps the codec in an upvalue. Dropping the key would not free it:
--     the next visit parses a second copy beside the held one.
-- bin/page_modules/verify_page_modules.lua derives HELD_BY from the sources and fails
-- when an entry is missing or stale.

if package.loaded["wfsuite.app.page_modules"] then
  return package.loaded["wfsuite.app.page_modules"]
end

local HELD_BY = {
  -- Installed by app/tool.lua when the tool opens.
  ["wfsuite.lib.msp_esc_sensor_config"] = "wfsuite.app.esc_protocol_guard",
  -- Page controllers that cache themselves for the rest of the session.
  ["wfsuite.lib.msp_feature_config"] = "wfsuite.app.pages.blackbox_edit_page",
  ["wfsuite.lib.msp_sdcard_summary"] = "wfsuite.app.pages.blackbox_edit_page",
  ["wfsuite.lib.msp_motor_config"] = "wfsuite.app.pages.esc_forward_4way",
  -- No page release list names it today: the tool releases it on close, from
  -- Ethos 26.2.2 on (app/tool.lua, lib/ethos_version.lua), and clears the holder
  -- in the same pass. The entry covers a page list that names it later.
  ["wfsuite.app.field_layout"] = "wfsuite.app.pages.esc_forward_vendor",
  -- Kept by app/pages/diagnostics_elrs_link.lua.
  ["wfsuite.lib.msp_telemetry_config"] = "wfsuite.lib.elrslink_task",
}

local page_modules = {}

function page_modules.held(key)
  local capture = package.loaded["wfsuite.lib.require_capture"]
  if capture and capture.isShared and capture.isShared(key) then return true end
  local holder = HELD_BY[key]
  return holder ~= nil and package.loaded[holder] ~= nil
end

function page_modules.release(keys)
  if not keys then return end
  for i = 1, #keys do
    local key = keys[i]
    if not page_modules.held(key) then package.loaded[key] = nil end
  end
end

page_modules.HELD_BY = HELD_BY

package.loaded["wfsuite.app.page_modules"] = page_modules
return page_modules
