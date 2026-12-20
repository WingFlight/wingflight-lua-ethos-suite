-- Menu tree for the system tool: the root tile list and every submenu.
--
-- Data only. app/tool.lua loads this file on the first create(), not at boot:
-- the tables call lcd.loadMask() once per tile icon and build every menu entry,
-- which is kept off the boot floor for a session that never opens the tool
-- (docs/memory-and-module-lifecycle.md section 10).
--
-- Parsers read these tables from this file (bin/sim/test_pages.py,
-- bin/docs/generate_menu_docs.py, bin/i18n/check-fit.py and several harnesses);
-- keep ROOT_ENTRIES and MENUS spelled as before.

if package.loaded["wfsuite.app.menu_data"] then
  return package.loaded["wfsuite.app.menu_data"]
end

-- Filled in by app/tool.lua's ensureMenus()/updateDeveloperMode(): the
-- Developer tile's visibleWhen used to read tool.lua's own local directly,
-- which a separate module cannot see.
local menu_data = {developerModeEnabled = false}

-- This tool's top-level tile list, and the submenu tree it opens into.
-- Both mirror the real menu tree in rotorflight-lua-ethos-suite's own
-- app/modules/manifest.lua -- reviewed directly rather than re-derived,
-- so pages land in the same place a pilot already familiar with that
-- suite would expect, without reusing any of that project's actual
-- module code. `group` renders as a section label above its tile row
-- (see app/menu_container.lua) -- matching that suite's own section
-- labels ("Configuration", "System").
--
-- **Root screen is "Configuration", not a flat tile list** -- corrected
-- after a live screenshot of the original's own actual root showed two
-- section groups: "Configuration" (Flight Tuning, Setup) and "System"
-- (Tools, Logs, Settings, Developer), not PIDs/Rates/Governor/Advanced
-- sitting directly at the top level the way an earlier version of this
-- rebuild had them (before the manifest was reviewed this closely).
-- ROOT_ENTRIES now has all 6 of the original's own root tiles, matching
-- its section grouping/order exactly -- "Flight Tuning" is one of two
-- with a real destination (MENUS.flight_tuning_menu, which holds what
-- used to be ROOT_ENTRIES itself: PIDs/Rates/Governor/Advanced,
-- unchanged relative order); "Setup" is the other, now that
-- MENUS.setup_menu has its own first real entry (Configuration -- see
-- app/pages/configuration.lua). The remaining 4 (Tools, Logs, Settings,
-- Developer) are **scaffolded, not built**: each opens an empty tile
-- screen (just the header + Back, via its own zero-entry MENUS.*_menu
-- below) rather than a dead/crashing tile or a placeholder page file,
-- since none of those modules exist in this rebuild yet -- add real
-- entries to the matching *_menu table below as each one actually gets
-- built, same structure-only convention as everywhere else in this
-- file. (The original's own Logs/Developer tiles are single leaf pages,
-- not submenus -- using an empty submenu placeholder for those two as
-- well, rather than a dummy page file, keeps every still-scaffolded tile
-- uniform until there's real content behind it. Setup's own remaining 10
-- entries -- Radio Config, Telemetry, Accelerometer, Alignment, Ports,
-- Mixer, Servos, Controls, Power, ESC & Motors, Governor -- are
-- similarly still unbuilt; MENUS.setup_menu just isn't *entirely* empty
-- any more.)
-- Tile titles reuse the exact same i18n tag each page uses for its own
-- PAGE_TITLE (e.g. app/pages/pids.lua) rather than a separate literal --
-- i18n tags resolve via build-time text substitution (see
-- .vscode/scripts/resolve_i18n_tags.py), so every occurrence of the same
-- tag always resolves identically; two different literals for "the same
-- name" could silently drift out of sync with each other.
local ROOT_ENTRIES = {
  {title = "@i18n(app.menu_section_flight_tuning)@", icon = lcd.loadMask("app/gfx/flight_tuning.png"), menuId = "flight_tuning_menu", group = "@i18n(app.header_configuration)@"},
  {title = "@i18n(app.modules.hardware_setup.name)@", icon = lcd.loadMask("app/gfx/hardware.png"), menuId = "setup_menu", group = "@i18n(app.header_configuration)@"},
  {title = "@i18n(app.menu_section_tools)@", icon = lcd.loadMask("app/gfx/tools.png"), menuId = "tools_menu", group = "@i18n(app.header_system)@", offline = true},
  {title = "@i18n(app.modules.logs.name)@", icon = lcd.loadMask("app/gfx/logs.png"), script = "app/pages/logs.lua", group = "@i18n(app.header_system)@", offline = true},
  {title = "@i18n(app.modules.settings.name)@", icon = lcd.loadMask("app/gfx/settings.png"), menuId = "settings_menu", group = "@i18n(app.header_system)@", offline = true},
}

-- {menuId -> {title=, entries={...}}} -- see app/menu_container.lua's
-- menuId handling.
local MENUS = {
  -- Setup is one screen of tiles sorted under group labels, the same way
  -- ROOT_ENTRIES groups the root menu (see app/menu_container.lua). The
  -- first group's label becomes the screen header in place of "Setup".
  setup_menu = {
    title = "@i18n(app.modules.hardware_setup.name)@",
    entries = {
      {title = "@i18n(app.modules.configuration.name)@", icon = lcd.loadMask("app/gfx/configuration.png"), script = "app/pages/configuration.lua", group = "@i18n(app.menu_section_board_radio)@"},
      {title = "@i18n(app.modules.ports.name)@", icon = lcd.loadMask("app/gfx/ports.png"), script = "app/pages/ports.lua", group = "@i18n(app.menu_section_board_radio)@"},
      {title = "@i18n(app.modules.radio_config.name)@", icon = lcd.loadMask("app/gfx/radio_config.png"), script = "app/pages/radio_config.lua", group = "@i18n(app.menu_section_board_radio)@"},
      {title = "@i18n(app.modules.telemetry.name)@", icon = lcd.loadMask("app/gfx/telemetry.png"), script = "app/pages/telemetry.lua", group = "@i18n(app.menu_section_board_radio)@"},
      {title = "@i18n(app.menu_section_controls)@", icon = lcd.loadMask("app/gfx/controls.png"), menuId = "controls_menu", group = "@i18n(app.menu_section_board_radio)@"},
      {title = "@i18n(app.modules.accelerometer.name)@", icon = lcd.loadMask("app/gfx/accelerometer.png"), script = "app/pages/accelerometer.lua", group = "@i18n(app.menu_section_sensors_gps)@"},
      {title = "@i18n(app.modules.alignment.name)@", icon = lcd.loadMask("app/gfx/alignment.png"), script = "app/pages/alignment.lua", group = "@i18n(app.menu_section_sensors_gps)@"},
      {title = "@i18n(app.modules.gps_nav_config.name)@", icon = lcd.loadMask("app/gfx/gps_nav_config.png"), script = "app/pages/gps_nav_config.lua", group = "@i18n(app.menu_section_sensors_gps)@"},
      {title = "@i18n(app.modules.mixer.name)@", icon = lcd.loadMask("app/gfx/mixer_config.png"), script = "app/pages/mixer_config.lua", group = "@i18n(app.menu_section_mixer_servos)@"},
      -- The actual mixer rule table (MSP_MIXER_RULES/MSP_SET_MIXER_RULE)
      -- -- distinct from Mixer above (MSP_MIXER_INPUT, per-axis gain
      -- scaling only). Sits right before Curves since a rule's own Curve
      -- field references that page's Mixer-category pool.
      {title = "@i18n(app.modules.mixer_rules.name)@", icon = lcd.loadMask("app/gfx/mixer_rules.png"), script = "app/pages/mixer_rules.lua", group = "@i18n(app.menu_section_mixer_servos)@"},
      -- Covers both the Mixer and Gain curve pools (MSP_MIXER_CURVES /
      -- MSP_GAIN_CURVES) -- sits beside Mixer rather than under Advanced
      -- since it's shape-editing for a mixer-adjacent concept, not a PID
      -- tuning field itself (PID Controller only picks WHICH slot is
      -- assigned; this is where the slot's shape gets edited).
      {title = "@i18n(app.modules.curves.name)@", icon = lcd.loadMask("app/gfx/curves.png"), script = "app/pages/curves.lua", group = "@i18n(app.menu_section_mixer_servos)@"},
      -- Every servo in use, on a PWM output, a bus channel or both, and the
      -- one PWM update rate (MSP API 22.16: a servo is a servo).
      {title = "@i18n(app.modules.servos.name)@", icon = lcd.loadMask("app/gfx/servos.png"), script = "app/pages/servos.lua", group = "@i18n(app.menu_section_mixer_servos)@"},
      {title = "@i18n(app.modules.power.name)@", icon = lcd.loadMask("app/gfx/power.png"), menuId = "power_menu", group = "@i18n(app.menu_section_power_motors)@"},
      {title = "@i18n(app.modules.esc_motors.name)@", icon = lcd.loadMask("app/gfx/esc_motors.png"), menuId = "esc_motors_menu", group = "@i18n(app.menu_section_power_motors)@"},
      {title = "@i18n(app.modules.governor.name)@", icon = lcd.loadMask("app/gfx/governor.png"), script = "app/pages/governor.lua", group = "@i18n(app.menu_section_power_motors)@"},
    },
  },
  controls_menu = {
    title = "@i18n(app.menu_section_controls)@",
    entries = {
      {title = "@i18n(app.modules.modes.name)@", icon = lcd.loadMask("app/gfx/modes.png"), script = "app/pages/modes.lua"},
      {title = "@i18n(app.modules.adjustments.name)@", icon = lcd.loadMask("app/gfx/adjustments.png"), script = "app/pages/adjustments.lua"},
      {title = "@i18n(app.modules.failsafe.name)@", icon = lcd.loadMask("app/gfx/failsafe.png"), menuId = "failsafe_menu"},
      {title = "@i18n(app.modules.beepers.name)@", icon = lcd.loadMask("app/gfx/beepers.png"), menuId = "beepers_menu"},
      {title = "@i18n(app.modules.blackbox.name)@", icon = lcd.loadMask("app/gfx/blackbox.png"), menuId = "blackbox_menu"},
      {title = "@i18n(app.modules.stats.name)@", icon = lcd.loadMask("app/gfx/stats.png"), script = "app/pages/stats.lua"},
    },
  },
  -- Two independent MSP round-trips (MSP_RXFAIL_CONFIG's per-channel indexed
  -- writes vs. MSP_FAILSAFE_CONFIG's single flat-record write) -- kept as two
  -- pages behind one submenu rather than merged into one page with expansion
  -- panels, same reasoning as beepers_menu/blackbox_menu below (each sub-page
  -- keeps its own independent load/save/dirty state, no cross-MSP-flow save
  -- button to coordinate).
  failsafe_menu = {
    title = "@i18n(app.modules.failsafe.name)@",
    entries = {
      {title = "@i18n(app.modules.failsafe.menu_channel_fallback)@", icon = lcd.loadMask("app/gfx/failsafe_channel_fallback.png"), script = "app/pages/failsafe.lua"},
      {title = "@i18n(app.modules.failsafe_procedure.name)@", icon = lcd.loadMask("app/gfx/failsafe_procedure.png"), script = "app/pages/failsafe_procedure.lua"},
    },
  },
  beepers_menu = {
    title = "@i18n(app.modules.beepers.name)@",
    entries = {
      {title = "@i18n(app.modules.beepers.menu_configuration)@", icon = lcd.loadMask("app/gfx/beepers_configuration.png"), script = "app/pages/beepers_configuration.lua"},
      {title = "@i18n(app.modules.beepers.menu_dshot)@", icon = lcd.loadMask("app/gfx/beepers_dshot.png"), script = "app/pages/beepers_dshot.lua"},
    },
  },
  blackbox_menu = {
    title = "@i18n(app.modules.blackbox.name)@",
    entries = {
      {title = "@i18n(app.modules.blackbox.menu_configuration)@", icon = lcd.loadMask("app/gfx/blackbox_configuration.png"), script = "app/pages/blackbox_configuration.lua"},
      {title = "@i18n(app.modules.blackbox.menu_logging)@", icon = lcd.loadMask("app/gfx/blackbox_logging.png"), script = "app/pages/blackbox_logging.lua"},
      {title = "@i18n(app.modules.blackbox.menu_status)@", icon = lcd.loadMask("app/gfx/blackbox_status.png"), script = "app/pages/blackbox_status.lua"},
    },
  },
  power_menu = {
    title = "@i18n(app.modules.power.name)@",
    entries = {
      {title = "@i18n(app.modules.power.battery_name)@", icon = lcd.loadMask("app/gfx/power_battery.png"), script = "app/pages/power_battery.lua"},
      {title = "@i18n(app.modules.power.alert_name)@", icon = lcd.loadMask("app/gfx/power.png"), script = "app/pages/power_alerts.lua"},
      {title = "@i18n(app.modules.power.source_name)@", icon = lcd.loadMask("app/gfx/power_source.png"), script = "app/pages/power_source.lua"},
      {title = "@i18n(app.modules.power.smartfuel_name)@", icon = lcd.loadMask("app/gfx/power_smartfuel.png"), script = "app/pages/power_smartfuel.lua"},
      {title = "@i18n(app.modules.power.preferences_name)@", icon = lcd.loadMask("app/gfx/power.png"), script = "app/pages/power_preferences.lua"},
    },
  },
  esc_motors_menu = {
    title = "@i18n(app.modules.esc_motors.name)@",
    entries = {
      {title = "@i18n(app.modules.esc_motors.motor_override)@", icon = lcd.loadMask("app/gfx/esc_motors_motor_override.png"), script = "app/pages/motor_override.lua"},
      {title = "@i18n(app.modules.esc_motors.throttle)@", icon = lcd.loadMask("app/gfx/esc_motors_throttle.png"), script = "app/pages/esc_motors_throttle.lua"},
      {title = "@i18n(app.modules.esc_motors.telemetry)@", icon = lcd.loadMask("app/gfx/esc_motors_telemetry.png"), script = "app/pages/esc_motors_telemetry.lua"},
      -- Lit only on SRXL2 ESC telemetry (14): the firmware forces that protocol
      -- whenever a serial port carries the SRXL2 ESC function, which is when
      -- these settings mean anything.
      {title = "@i18n(app.modules.esc_motors.srxl2)@", icon = lcd.loadMask("app/gfx/esc_motors_telemetry.png"), script = "app/pages/esc_motors_srxl2.lua", escProtocolId = 14},
      {title = "@i18n(app.modules.esc_motors.rpm)@", icon = lcd.loadMask("app/gfx/esc_motors_rpm.png"), script = "app/pages/esc_motors_rpm.lua"},
      {title = "@i18n(app.modules.esc_tools.name)@", icon = lcd.loadMask("app/gfx/esc_tools.png"), menuId = "esc_forward_menu"},
    },
  },
  esc_forward_menu = {
    title = "@i18n(app.modules.esc_tools.name)@",
    entries = {
      {title = "@i18n(app.modules.esc_tools.mfg.hw5.name)@", icon = lcd.loadMask("app/gfx/esc_mfg_hw5.png"), script = "app/pages/esc_forward_hw5.lua", escProtocolId = 3},
      {title = "@i18n(app.modules.esc_tools.mfg.am32.name)@", icon = lcd.loadMask("app/gfx/esc_mfg_am32.png"), script = "app/pages/esc_forward_am32.lua", escProtocolId = 1},
      {title = "@i18n(app.modules.esc_tools.mfg.blheli_s.name)@", icon = lcd.loadMask("app/gfx/esc_mfg_blheli_s.png"), script = "app/pages/esc_forward_blheli_s.lua", escProtocolId = 1},
      {title = "@i18n(app.modules.esc_tools.mfg.bluejay.name)@", icon = lcd.loadMask("app/gfx/esc_mfg_bluejay.png"), script = "app/pages/esc_forward_bluejay.lua", escProtocolId = 1},
      {title = "@i18n(app.modules.esc_tools.mfg.flrtr.name)@", icon = lcd.loadMask("app/gfx/esc_mfg_flyrotor.png"), script = "app/pages/esc_forward_flyrotor.lua", escProtocolId = 10},
      {title = "@i18n(app.modules.esc_tools.mfg.omp.name)@", icon = lcd.loadMask("app/gfx/esc_mfg_omp.png"), script = "app/pages/esc_forward_omp.lua", escProtocolId = 6},
      {title = "@i18n(app.modules.esc_tools.mfg.scorp.name)@", icon = lcd.loadMask("app/gfx/esc_mfg_scorpion.png"), script = "app/pages/esc_forward_scorpion.lua", escProtocolId = 4},
      {title = "@i18n(app.modules.esc_tools.mfg.xdfly.name)@", icon = lcd.loadMask("app/gfx/esc_mfg_xdfly.png"), script = "app/pages/esc_forward_xdfly.lua", escProtocolId = 12},
      {title = "@i18n(app.modules.esc_tools.mfg.yge.name)@", icon = lcd.loadMask("app/gfx/esc_mfg_yge.png"), script = "app/pages/esc_forward_yge.lua", escProtocolId = 9},
      {title = "@i18n(app.modules.esc_tools.mfg.ztw.name)@", icon = lcd.loadMask("app/gfx/esc_mfg_ztw.png"), script = "app/pages/esc_forward_ztw.lua", escProtocolId = 7},
    },
  },
  tools_menu = {
    title = "@i18n(app.menu_section_tools)@",
    entries = {
      -- Guided setup of a whole model, step by step (app/pages/setup_wizard.lua).
      {title = "@i18n(app.modules.setup_wizard.name)@", icon = lcd.loadMask("app/gfx/setup_wizard.png"), script = "app/pages/setup_wizard.lua"},
      {title = "@i18n(app.modules.copyprofiles.name)@", icon = lcd.loadMask("app/gfx/copy_profiles.png"), script = "app/pages/copy_profiles.lua"},
      {title = "@i18n(app.modules.profile_select.name)@", icon = lcd.loadMask("app/gfx/profile_select.png"), script = "app/pages/profile_select.lua"},
      {title = "@i18n(app.modules.diagnostics.name)@", icon = lcd.loadMask("app/gfx/diagnostics.png"), menuId = "diagnostics_menu", offline = true},
      {title = "@i18n(app.modules.settings.txt_developer)@", icon = lcd.loadMask("app/gfx/developer.png"), menuId = "developer_menu", visibleWhen = function() return menu_data.developerModeEnabled == true end},
    },
  },
  diagnostics_menu = {
    title = "@i18n(app.modules.diagnostics.name)@",
    entries = {
      {title = "@i18n(app.modules.rfstatus.name)@", icon = lcd.loadMask("app/gfx/diagnostics_rfstatus.png"), script = "app/pages/diagnostics_rfstatus.lua", offline = true},
      {title = "@i18n(app.modules.elrs_telemetry.name)@", icon = lcd.loadMask("app/gfx/diagnostics_elrs_link.png"), script = "app/pages/diagnostics_elrs_link.lua"},
      {title = "@i18n(app.modules.fblstatus.name)@", icon = lcd.loadMask("app/gfx/diagnostics_fblstatus.png"), script = "app/pages/diagnostics_fblstatus.lua"},
      {title = "@i18n(app.modules.rx_input_backup_status.name)@", icon = lcd.loadMask("app/gfx/diagnostics_rx_input_backup.png"), script = "app/pages/diagnostics_rx_input_backup.lua"},
      {title = "@i18n(app.modules.info.name)@", icon = lcd.loadMask("app/gfx/diagnostics_info.png"), script = "app/pages/diagnostics_info.lua", offline = true},
    },
  },
  logs_menu = {title = "@i18n(app.modules.logs.name)@", entries = {}},
  settings_menu = {
    title = "@i18n(app.modules.settings.name)@",
    entries = {
      {title = "@i18n(app.modules.settings.txt_general)@", icon = lcd.loadMask("app/gfx/settings.png"), script = "app/pages/settings_general.lua", offline = true},
      {title = "@i18n(app.modules.settings.dashboard)@", icon = lcd.loadMask("app/gfx/settings_dashboard.png"), menuId = "settings_dashboard_menu", offline = true},
      {title = "ActiveLook", icon = lcd.loadMask("app/gfx/settings_activelook.png"), menuId = "settings_activelook_menu", offline = true},
      {title = "@i18n(app.modules.settings.audio)@", icon = lcd.loadMask("app/gfx/settings_audio.png"), menuId = "settings_audio_menu", offline = true},
      {title = "@i18n(app.modules.settings.txt_developer)@", icon = lcd.loadMask("app/gfx/developer.png"), script = "app/pages/developer_settings.lua", offline = true},
    },
  },
  settings_dashboard_menu = {
    title = "@i18n(app.modules.settings.name)@ / @i18n(app.modules.settings.dashboard)@",
    entries = {
      {title = "@i18n(app.modules.settings.dashboard_theme)@", icon = lcd.loadMask("app/gfx/settings_dashboard_theme.png"), script = "app/pages/settings_dashboard_theme.lua", offline = true},
      {title = "@i18n(app.modules.settings.dashboard_settings)@", icon = lcd.loadMask("app/gfx/settings_dashboard_settings.png"), script = "app/pages/settings_dashboard_settings.lua", offline = true},
    },
  },
  settings_activelook_menu = {
    title = "@i18n(app.modules.settings.name)@ / ActiveLook",
    entries = {
      {title = "@i18n(app.modules.settings.activelook_settings)@", icon = lcd.loadMask("app/gfx/settings_activelook_settings.png"), script = "app/pages/settings_activelook_settings.lua", offline = true},
      {title = "@i18n(app.modules.settings.activelook_preflight)@", icon = lcd.loadMask("app/gfx/settings_activelook_preflight.png"), script = "app/pages/settings_activelook_preflight.lua", offline = true},
      {title = "@i18n(app.modules.settings.activelook_inflight)@", icon = lcd.loadMask("app/gfx/settings_activelook_inflight.png"), script = "app/pages/settings_activelook_inflight.lua", offline = true},
      {title = "@i18n(app.modules.settings.activelook_postflight)@", icon = lcd.loadMask("app/gfx/settings_activelook_postflight.png"), script = "app/pages/settings_activelook_postflight.lua", offline = true},
      {title = "@i18n(app.modules.settings.activelook_alerts)@", icon = lcd.loadMask("app/gfx/settings_audio_events.png"), script = "app/pages/settings_activelook_alerts.lua", offline = true},
    },
  },
  settings_audio_menu = {
    title = "@i18n(app.modules.settings.name)@ / @i18n(app.modules.settings.audio)@",
    entries = {
      {title = "@i18n(app.modules.settings.txt_audio_events)@", icon = lcd.loadMask("app/gfx/settings_audio_events.png"), menuId = "settings_audio_events_menu", offline = true},
      {title = "@i18n(app.modules.settings.txt_audio_switches)@", icon = lcd.loadMask("app/gfx/settings_audio_switches.png"), script = "app/pages/settings_audio_switches.lua", offline = true},
      {title = "@i18n(app.modules.settings.txt_audio_timer)@", icon = lcd.loadMask("app/gfx/settings_audio_timer.png"), script = "app/pages/settings_audio_timer.lua", offline = true},
    },
  },
  -- Ported from rotorflight-lua-ethos-suite PR #2508 (issue #2308). This was one
  -- page, settings_audio_events.lua, holding every settings.events key as a run of
  -- expansion panels; on a 480x320 radio that meant scrolling past every unrelated
  -- event to change one, and it built every widget for every event at once. It is
  -- a menu of category pages now, each of which builds only its own fields on open.
  -- The Link entry is issue #2311's telemetry lost/recovered pair. A Link tile
  -- used to be offered by nothing on purpose: settings.events had no link key
  -- and tasks/audio_events.lua answered a down link by clearing its alert state
  -- and returning -- it announced nothing about the link, so there was nothing
  -- for a toggle to switch. That is no longer true, and the announcement is
  -- gated on the model having been armed when the link went, which is what
  -- keeps a bench power-down silent.
  --
  -- Every entry carries offline = true: the whole subtree is local settings with
  -- no MSP read, which is why it was reachable without a flight controller before
  -- and must stay reachable now.
  settings_audio_events_menu = {
    title = "@i18n(app.modules.settings.name)@ / @i18n(app.modules.settings.audio)@ / @i18n(app.modules.settings.txt_audio_events)@",
    entries = {
      {title = "@i18n(app.modules.settings.voltage)@", icon = lcd.loadMask("app/gfx/power_battery.png"), script = "app/pages/settings_audio_events_voltage.lua", offline = true},
      {title = "@i18n(app.modules.settings.esc_temperature)@", icon = lcd.loadMask("app/gfx/esc_motors.png"), script = "app/pages/settings_audio_events_esc.lua", offline = true},
      {title = "@i18n(app.modules.settings.fuel)@", icon = lcd.loadMask("app/gfx/power_smartfuel.png"), script = "app/pages/settings_audio_events_fuel.lua", offline = true},
      {title = "@i18n(app.modules.settings.audio_event_state)@", icon = lcd.loadMask("app/gfx/governor.png"), script = "app/pages/settings_audio_events_state.lua", offline = true},
      {title = "@i18n(app.modules.settings.status_alerts)@", icon = lcd.loadMask("app/gfx/diagnostics_info.png"), script = "app/pages/settings_audio_events_status.lua", offline = true},
      {title = "@i18n(app.modules.settings.link)@", icon = lcd.loadMask("app/gfx/diagnostics_elrs_link.png"), script = "app/pages/settings_audio_events_link.lua", offline = true},
      {title = "@i18n(app.modules.settings.model_announcement)@", icon = lcd.loadMask("app/gfx/beepers.png"), script = "app/pages/settings_audio_events_announcement.lua", offline = true},
    },
  },
  developer_menu = {
    title = "@i18n(app.modules.settings.txt_developer)@",
    entries = {
      {title = "@i18n(app.modules.msp_speed.name)@", icon = lcd.loadMask("app/gfx/developer_msp_speed.png"), script = "app/pages/developer_msp_speed.lua"},
      {title = "@i18n(app.modules.msp_exp.name)@", icon = lcd.loadMask("app/gfx/developer_msp_exp.png"), script = "app/pages/developer_msp_exp.lua"},
    },
  },
  -- Matches the original's own `flight_tuning_menu` manifest entry, minus
  -- Governor -- wingflight-firmware has no MSP_GOVERNOR_CONFIG any more
  -- (heli engine-RPM governor; see lib/msp_pid_profile.lua's header for
  -- the wider wingflight-vs-rotorflight wire-format divergence this
  -- surfaced). Wingflight's own Throttle Range Governor is a different
  -- concept entirely and gets its own entry once ported. This used to be
  -- ROOT_ENTRIES itself, flattened onto the tool's true root -- see that
  -- variable's own comment above for why it moved one level deeper. Its
  -- entries carry `group` labels; the first ("Flight Tuning") becomes the
  -- screen header.
  flight_tuning_menu = {
    title = "@i18n(app.menu_section_flight_tuning)@",
    entries = {
      {title = "@i18n(app.modules.pids.name)@", icon = lcd.loadMask("app/gfx/pids.png"), script = "app/pages/pids.lua", group = "@i18n(app.menu_section_flight_tuning)@"},
      {title = "@i18n(app.modules.rates.name)@", icon = lcd.loadMask("app/gfx/rates.png"), script = "app/pages/rates.lua", group = "@i18n(app.menu_section_flight_tuning)@"},
      -- Flight Feel (Master Gain, I-term Decay, I-term Relax) is where pilots start
      -- tuning, so it sits beside PIDs and Rates rather than under Advanced
      -- (see app/pages/master_gains.lua's own header).
      {title = "@i18n(app.modules.master_gains.name)@", icon = lcd.loadMask("app/gfx/master_gains.png"), script = "app/pages/master_gains.lua", group = "@i18n(app.menu_section_flight_tuning)@"},
      -- Reads what the FC measured in flight and suggests changes to the pages above.
      {title = "@i18n(app.modules.tune_advisor.name)@", icon = lcd.loadMask("app/gfx/tune_advisor.png"), script = "app/pages/tune_advisor.lua", group = "@i18n(app.menu_section_flight_tuning)@"},
      -- Advanced used to be a submenu of its own; it is now a group on this
      -- screen so every tuning page is one tap from Flight Tuning.
      {title = "@i18n(app.modules.filters.name)@", icon = lcd.loadMask("app/gfx/filters.png"), script = "app/pages/filters.lua", group = "@i18n(app.menu_section_advanced)@"},
      {title = "@i18n(app.modules.pid_controller.name)@", icon = lcd.loadMask("app/gfx/pid_controller.png"), script = "app/pages/pid_controller.lua", group = "@i18n(app.menu_section_advanced)@"},
      {title = "@i18n(app.modules.pid_bandwidth.name)@", icon = lcd.loadMask("app/gfx/pid_bandwidth.png"), script = "app/pages/pid_bandwidth.lua", group = "@i18n(app.menu_section_advanced)@"},
      -- Gain curve assignment, split off Flight Feel as an advanced shaping
      -- tool (see app/pages/gain_curves.lua).
      {title = "@i18n(app.modules.gain_curves.name)@", icon = lcd.loadMask("app/gfx/curves.png"), script = "app/pages/gain_curves.lua", group = "@i18n(app.menu_section_advanced)@"},
      {title = "@i18n(app.modules.rates_advanced.name)@", icon = lcd.loadMask("app/gfx/rates_advanced.png"), script = "app/pages/rates_advanced.lua", group = "@i18n(app.menu_section_advanced)@"},
      {title = "@i18n(app.modules.autolevel.name)@", icon = lcd.loadMask("app/gfx/autolevel.png"), menuId = "autolevel_menu", group = "@i18n(app.menu_section_advanced)@"},
      -- Thrust Vector is always available in the firmware; its output is
      -- switched on in flight by the THRUST VECTOR mode.
      {title = "@i18n(app.modules.thrust_vector.name)@", icon = lcd.loadMask("app/gfx/thrust_vector.png"), menuId = "thrust_vector_menu", group = "@i18n(app.menu_section_advanced)@"},
    },
  },
  thrust_vector_menu = {
    title = "@i18n(app.modules.thrust_vector.name)@",
    entries = {
      {title = "@i18n(app.modules.pids.name)@", icon = lcd.loadMask("app/gfx/pids.png"), script = "app/pages/thrust_vector_pids.lua"},
      {title = "@i18n(app.modules.master_gains.name)@", icon = lcd.loadMask("app/gfx/master_gains.png"), script = "app/pages/thrust_vector_master_gains.lua"},
      {title = "@i18n(app.modules.gain_curves.name)@", icon = lcd.loadMask("app/gfx/curves.png"), script = "app/pages/thrust_vector_gain_curves.lua"},
      {title = "@i18n(app.modules.pid_controller.name)@", icon = lcd.loadMask("app/gfx/pid_controller.png"), script = "app/pages/thrust_vector_pid_controller.lua"},
      {title = "@i18n(app.modules.pid_bandwidth.name)@", icon = lcd.loadMask("app/gfx/pid_bandwidth.png"), script = "app/pages/thrust_vector_pid_bandwidth.lua"},
      {title = "@i18n(app.modules.thrust_vector.hold)@", icon = lcd.loadMask("app/gfx/autolevel_attitude_hold.png"), script = "app/pages/thrust_vector_hold.lua"},
    },
  },
  autolevel_menu = {
    title = "@i18n(app.modules.autolevel.name)@",
    entries = {
      {title = "@i18n(app.modules.autolevel.acro_trainer)@", icon = lcd.loadMask("app/gfx/autolevel_trainer.png"), script = "app/pages/autolevel_trainer.lua"},
      {title = "@i18n(app.modules.autolevel.angle_mode)@", icon = lcd.loadMask("app/gfx/autolevel_angle.png"), script = "app/pages/autolevel_angle.lua"},
      {title = "@i18n(app.modules.autolevel.att_hold)@", icon = lcd.loadMask("app/gfx/autolevel_attitude_hold.png"), script = "app/pages/autolevel_attitude_hold.lua"},
    },
  },
}

menu_data.ROOT_ENTRIES = ROOT_ENTRIES
menu_data.MENUS = MENUS

package.loaded["wfsuite.app.menu_data"] = menu_data
return menu_data
