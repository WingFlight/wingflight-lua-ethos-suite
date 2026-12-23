-- Menu tree for the system tool: the root tile list and every submenu.
--
-- Data only. app/tool.lua loads this file on the first create(), not at boot:
-- building every menu entry is kept off the boot floor for a session that
-- never opens the tool (docs/memory-and-module-lifecycle.md section 10).
--
-- `icon` is the mask's path, not an lcd.loadMask() handle: app/menu_container.lua
-- loads the masks for the screen actually shown and lets the previous
-- screen's masks go with its form.clear(). Preloading a handle per entry here
-- (as this file used to) left every browsed menu's tile bitmaps in the shared
-- bitmap arena until the tool closed -- ~430 KB across the whole menu tree,
-- and a second copy for each repeated path on one screen.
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
-- ROOT_ENTRIES is the root screen: "Configuration" (Flight Tuning, Setup)
-- then "System" (Tools, Logs, Settings). Logs opens app/pages/logs.lua
-- directly; logs_menu below is an empty placeholder kept for the menu
-- parsers and harnesses. Every other root tile opens a submenu in MENUS
-- whose entries point at real pages; Developer in tools_menu is shown only
-- while developer mode is enabled.
-- Tile titles reuse the exact same i18n tag each page uses for its own
-- PAGE_TITLE (e.g. app/pages/pids.lua) rather than a separate literal --
-- i18n tags resolve via build-time text substitution (see
-- .vscode/scripts/resolve_i18n_tags.py), so every occurrence of the same
-- tag always resolves identically; two different literals for "the same
-- name" could silently drift out of sync with each other.
-- Filled in by app/tool.lua's syncDeveloperMode(): the Developer tile's
-- visibleWhen reads this table because a separate module cannot see
-- tool.lua's own local.
local ROOT_ENTRIES = {
  {title = "@i18n(app.menu_section_flight_tuning)@", icon = "app/gfx/flight_tuning.png", menuId = "flight_tuning_menu", group = "@i18n(app.header_configuration)@"},
  {title = "@i18n(app.modules.hardware_setup.name)@", icon = "app/gfx/hardware.png", menuId = "setup_menu", group = "@i18n(app.header_configuration)@"},
  {title = "@i18n(app.menu_section_tools)@", icon = "app/gfx/tools.png", menuId = "tools_menu", group = "@i18n(app.header_system)@", offline = true},
  {title = "@i18n(app.modules.logs.name)@", icon = "app/gfx/logs.png", script = "app/pages/logs.lua", group = "@i18n(app.header_system)@", offline = true},
  {title = "@i18n(app.modules.settings.name)@", icon = "app/gfx/settings.png", menuId = "settings_menu", group = "@i18n(app.header_system)@", offline = true},
}

-- {menuId -> {title=, entries={...}}} -- see app/menu_container.lua's
-- menuId handling.
-- `minLevel` is the lowest user level that shows the entry (ported from
-- rotorflight-lua-ethos-suite#2898): 2 Intermediate, 3 Advanced, as indexes
-- into lib/settings_store.lua's USER_LEVELS. An entry without it shows on every
-- level, Beginner included. A submenu whose entries all need a higher level
-- carries that level itself, so no level opens an empty screen.
-- app/menu_container.lua reads it.
--
-- Beginner is what a pilot needs to set up and fly a plane: the setup wizard,
-- the board/radio/mixer/servo/power basics, modes and failsafe, Rates, Flight
-- Feel, Trim Capture and the Tune Advisor. Intermediate adds the PIDs, the
-- sensor, GPS, port and telemetry pages, ESC & Motors, the governor and the less
-- used settings. Advanced adds the controller internals (Flight Tuning's
-- Advanced group, autolevel and thrust vectoring), mixer rules and curves,
-- beepers, motor override, SRXL2 and the ESC programming tools.
local MENUS = {
  -- Setup is one screen of tiles sorted under group labels, the same way
  -- ROOT_ENTRIES groups the root menu (see app/menu_container.lua). The
  -- first group's label becomes the screen header in place of "Setup".
  setup_menu = {
    title = "@i18n(app.modules.hardware_setup.name)@",
    entries = {
      {title = "@i18n(app.modules.configuration.name)@", icon = "app/gfx/configuration.png", script = "app/pages/configuration.lua", group = "@i18n(app.menu_section_board_radio)@"},
      {title = "@i18n(app.modules.ports.name)@", icon = "app/gfx/ports.png", script = "app/pages/ports.lua", group = "@i18n(app.menu_section_board_radio)@", minLevel = 2},
      {title = "@i18n(app.modules.radio_config.name)@", icon = "app/gfx/radio_config.png", script = "app/pages/radio_config.lua", group = "@i18n(app.menu_section_board_radio)@"},
      {title = "@i18n(app.modules.telemetry.name)@", icon = "app/gfx/telemetry.png", script = "app/pages/telemetry.lua", group = "@i18n(app.menu_section_board_radio)@", minLevel = 2},
      {title = "@i18n(app.menu_section_controls)@", icon = "app/gfx/controls.png", menuId = "controls_menu", group = "@i18n(app.menu_section_board_radio)@"},
      {title = "@i18n(app.modules.accelerometer.name)@", icon = "app/gfx/accelerometer.png", script = "app/pages/accelerometer.lua", group = "@i18n(app.menu_section_sensors_gps)@", minLevel = 2},
      {title = "@i18n(app.modules.alignment.name)@", icon = "app/gfx/alignment.png", script = "app/pages/alignment.lua", group = "@i18n(app.menu_section_sensors_gps)@", minLevel = 2},
      {title = "@i18n(app.modules.gps_nav_config.name)@", icon = "app/gfx/gps_nav_config.png", script = "app/pages/gps_nav_config.lua", group = "@i18n(app.menu_section_sensors_gps)@", minLevel = 2},
      {title = "@i18n(app.modules.mixer.name)@", icon = "app/gfx/mixer_config.png", script = "app/pages/mixer_config.lua", group = "@i18n(app.menu_section_mixer_servos)@"},
      -- The actual mixer rule table (MSP_MIXER_RULES/MSP_SET_MIXER_RULE)
      -- -- distinct from Mixer above (MSP_MIXER_INPUT, per-axis gain
      -- scaling only). Sits right before Curves since a rule's own Curve
      -- field references that page's Mixer-category pool.
      {title = "@i18n(app.modules.mixer_rules.name)@", icon = "app/gfx/mixer_rules.png", script = "app/pages/mixer_rules.lua", group = "@i18n(app.menu_section_mixer_servos)@", minLevel = 3},
      -- Covers both the Mixer and Gain curve pools (MSP_MIXER_CURVES /
      -- MSP_GAIN_CURVES) -- sits beside Mixer rather than under Advanced
      -- since it's shape-editing for a mixer-adjacent concept, not a PID
      -- tuning field itself (PID Controller only picks WHICH slot is
      -- assigned; this is where the slot's shape gets edited).
      {title = "@i18n(app.modules.curves.name)@", icon = "app/gfx/curves.png", script = "app/pages/curves.lua", group = "@i18n(app.menu_section_mixer_servos)@", minLevel = 3},
      -- Every servo in use, on a PWM output, a bus channel or both, and the
      -- one PWM update rate (MSP API 22.16: a servo is a servo).
      {title = "@i18n(app.modules.servos.name)@", icon = "app/gfx/servos.png", script = "app/pages/servos.lua", group = "@i18n(app.menu_section_mixer_servos)@"},
      {title = "@i18n(app.modules.power.name)@", icon = "app/gfx/power.png", menuId = "power_menu", group = "@i18n(app.menu_section_power_motors)@"},
      {title = "@i18n(app.modules.esc_motors.name)@", icon = "app/gfx/esc_motors.png", menuId = "esc_motors_menu", group = "@i18n(app.menu_section_power_motors)@", minLevel = 2},
      {title = "@i18n(app.modules.governor.name)@", icon = "app/gfx/governor.png", script = "app/pages/governor.lua", group = "@i18n(app.menu_section_power_motors)@", minLevel = 2},
    },
  },
  controls_menu = {
    title = "@i18n(app.menu_section_controls)@",
    entries = {
      {title = "@i18n(app.modules.modes.name)@", icon = "app/gfx/modes.png", script = "app/pages/modes.lua"},
      {title = "@i18n(app.modules.adjustments.name)@", icon = "app/gfx/adjustments.png", script = "app/pages/adjustments.lua", minLevel = 2},
      {title = "@i18n(app.modules.failsafe.name)@", icon = "app/gfx/failsafe.png", menuId = "failsafe_menu"},
      {title = "@i18n(app.modules.beepers.name)@", icon = "app/gfx/beepers.png", menuId = "beepers_menu", minLevel = 3},
      {title = "@i18n(app.modules.blackbox.name)@", icon = "app/gfx/blackbox.png", menuId = "blackbox_menu"},
      {title = "@i18n(app.modules.stats.name)@", icon = "app/gfx/stats.png", script = "app/pages/stats.lua", minLevel = 2},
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
      {title = "@i18n(app.modules.failsafe.menu_channel_fallback)@", icon = "app/gfx/failsafe_channel_fallback.png", script = "app/pages/failsafe.lua"},
      {title = "@i18n(app.modules.failsafe_procedure.name)@", icon = "app/gfx/failsafe_procedure.png", script = "app/pages/failsafe_procedure.lua"},
    },
  },
  beepers_menu = {
    title = "@i18n(app.modules.beepers.name)@",
    entries = {
      {title = "@i18n(app.modules.beepers.menu_configuration)@", icon = "app/gfx/beepers_configuration.png", script = "app/pages/beepers_configuration.lua"},
      {title = "@i18n(app.modules.beepers.menu_dshot)@", icon = "app/gfx/beepers_dshot.png", script = "app/pages/beepers_dshot.lua"},
    },
  },
  blackbox_menu = {
    title = "@i18n(app.modules.blackbox.name)@",
    entries = {
      {title = "@i18n(app.modules.blackbox.menu_configuration)@", icon = "app/gfx/blackbox_configuration.png", script = "app/pages/blackbox_configuration.lua"},
      {title = "@i18n(app.modules.blackbox.menu_logging)@", icon = "app/gfx/blackbox_logging.png", script = "app/pages/blackbox_logging.lua"},
      {title = "@i18n(app.modules.blackbox.menu_status)@", icon = "app/gfx/blackbox_status.png", script = "app/pages/blackbox_status.lua"},
    },
  },
  power_menu = {
    title = "@i18n(app.modules.power.name)@",
    entries = {
      {title = "@i18n(app.modules.power.battery_name)@", icon = "app/gfx/power_battery.png", script = "app/pages/power_battery.lua"},
      {title = "@i18n(app.modules.power.alert_name)@", icon = "app/gfx/power.png", script = "app/pages/power_alerts.lua"},
      {title = "@i18n(app.modules.power.source_name)@", icon = "app/gfx/power_source.png", script = "app/pages/power_source.lua"},
      {title = "@i18n(app.modules.power.smartfuel_name)@", icon = "app/gfx/power_smartfuel.png", script = "app/pages/power_smartfuel.lua", minLevel = 2},
      {title = "@i18n(app.modules.power.preferences_name)@", icon = "app/gfx/power.png", script = "app/pages/power_preferences.lua", minLevel = 2},
    },
  },
  esc_motors_menu = {
    title = "@i18n(app.modules.esc_motors.name)@",
    entries = {
      {title = "@i18n(app.modules.esc_motors.motor_override)@", icon = "app/gfx/esc_motors_motor_override.png", script = "app/pages/motor_override.lua", minLevel = 3},
      {title = "@i18n(app.modules.esc_motors.throttle)@", icon = "app/gfx/esc_motors_throttle.png", script = "app/pages/esc_motors_throttle.lua"},
      {title = "@i18n(app.modules.esc_motors.telemetry)@", icon = "app/gfx/esc_motors_telemetry.png", script = "app/pages/esc_motors_telemetry.lua"},
      -- Lit only on SRXL2 ESC telemetry (14): the firmware forces that protocol
      -- whenever a serial port carries the SRXL2 ESC function, which is when
      -- these settings mean anything.
      {title = "@i18n(app.modules.esc_motors.srxl2)@", icon = "app/gfx/esc_motors_telemetry.png", script = "app/pages/esc_motors_srxl2.lua", escProtocolId = 14, minLevel = 3},
      {title = "@i18n(app.modules.esc_motors.rpm)@", icon = "app/gfx/esc_motors_rpm.png", script = "app/pages/esc_motors_rpm.lua"},
      {title = "@i18n(app.modules.esc_tools.name)@", icon = "app/gfx/esc_tools.png", menuId = "esc_forward_menu", minLevel = 3},
    },
  },
  esc_forward_menu = {
    title = "@i18n(app.modules.esc_tools.name)@",
    entries = {
      {title = "@i18n(app.modules.esc_tools.mfg.hw5.name)@", icon = "app/gfx/esc_mfg_hw5.png", script = "app/pages/esc_forward_hw5.lua", escProtocolId = 3},
      {title = "@i18n(app.modules.esc_tools.mfg.am32.name)@", icon = "app/gfx/esc_mfg_am32.png", script = "app/pages/esc_forward_am32.lua", escProtocolId = 1},
      {title = "@i18n(app.modules.esc_tools.mfg.blheli_s.name)@", icon = "app/gfx/esc_mfg_blheli_s.png", script = "app/pages/esc_forward_blheli_s.lua", escProtocolId = 1},
      {title = "@i18n(app.modules.esc_tools.mfg.bluejay.name)@", icon = "app/gfx/esc_mfg_bluejay.png", script = "app/pages/esc_forward_bluejay.lua", escProtocolId = 1},
      {title = "@i18n(app.modules.esc_tools.mfg.flrtr.name)@", icon = "app/gfx/esc_mfg_flyrotor.png", script = "app/pages/esc_forward_flyrotor.lua", escProtocolId = 10},
      {title = "@i18n(app.modules.esc_tools.mfg.omp.name)@", icon = "app/gfx/esc_mfg_omp.png", script = "app/pages/esc_forward_omp.lua", escProtocolId = 6},
      {title = "@i18n(app.modules.esc_tools.mfg.scorp.name)@", icon = "app/gfx/esc_mfg_scorpion.png", script = "app/pages/esc_forward_scorpion.lua", escProtocolId = 4},
      {title = "@i18n(app.modules.esc_tools.mfg.xdfly.name)@", icon = "app/gfx/esc_mfg_xdfly.png", script = "app/pages/esc_forward_xdfly.lua", escProtocolId = 12},
      {title = "@i18n(app.modules.esc_tools.mfg.yge.name)@", icon = "app/gfx/esc_mfg_yge.png", script = "app/pages/esc_forward_yge.lua", escProtocolId = 9},
      {title = "@i18n(app.modules.esc_tools.mfg.ztw.name)@", icon = "app/gfx/esc_mfg_ztw.png", script = "app/pages/esc_forward_ztw.lua", escProtocolId = 7},
    },
  },
  tools_menu = {
    title = "@i18n(app.menu_section_tools)@",
    entries = {
      -- Guided setup of a whole model, step by step (app/pages/setup_wizard.lua).
      {title = "@i18n(app.modules.setup_wizard.name)@", icon = "app/gfx/setup_wizard.png", script = "app/pages/setup_wizard.lua"},
      {title = "@i18n(app.modules.copyprofiles.name)@", icon = "app/gfx/copy_profiles.png", script = "app/pages/copy_profiles.lua", minLevel = 2},
      {title = "@i18n(app.modules.profile_select.name)@", icon = "app/gfx/profile_select.png", script = "app/pages/profile_select.lua"},
      {title = "@i18n(app.modules.diagnostics.name)@", icon = "app/gfx/diagnostics.png", menuId = "diagnostics_menu", offline = true, minLevel = 2},
      {title = "@i18n(app.modules.settings.txt_developer)@", icon = "app/gfx/developer.png", menuId = "developer_menu", visibleWhen = function() return menu_data.developerModeEnabled == true end},
    },
  },
  diagnostics_menu = {
    title = "@i18n(app.modules.diagnostics.name)@",
    entries = {
      {title = "@i18n(app.modules.rfstatus.name)@", icon = "app/gfx/diagnostics_rfstatus.png", script = "app/pages/diagnostics_rfstatus.lua", offline = true},
      {title = "@i18n(app.modules.elrs_telemetry.name)@", icon = "app/gfx/diagnostics_elrs_link.png", script = "app/pages/diagnostics_elrs_link.lua"},
      {title = "@i18n(app.modules.fblstatus.name)@", icon = "app/gfx/diagnostics_fblstatus.png", script = "app/pages/diagnostics_fblstatus.lua"},
      {title = "@i18n(app.modules.rx_input_backup_status.name)@", icon = "app/gfx/diagnostics_rx_input_backup.png", script = "app/pages/diagnostics_rx_input_backup.lua"},
      {title = "@i18n(app.modules.info.name)@", icon = "app/gfx/diagnostics_info.png", script = "app/pages/diagnostics_info.lua", offline = true},
    },
  },
  logs_menu = {title = "@i18n(app.modules.logs.name)@", entries = {}},
  settings_menu = {
    title = "@i18n(app.modules.settings.name)@",
    entries = {
      {title = "@i18n(app.modules.settings.txt_general)@", icon = "app/gfx/settings.png", script = "app/pages/settings_general.lua", offline = true},
      {title = "@i18n(app.modules.settings.dashboard)@", icon = "app/gfx/settings_dashboard.png", menuId = "settings_dashboard_menu", offline = true},
      {title = "ActiveLook", icon = "app/gfx/settings_activelook.png", menuId = "settings_activelook_menu", offline = true, minLevel = 2},
      {title = "@i18n(app.modules.settings.audio)@", icon = "app/gfx/settings_audio.png", menuId = "settings_audio_menu", offline = true, minLevel = 2},
      {title = "@i18n(app.modules.settings.txt_developer)@", icon = "app/gfx/developer.png", script = "app/pages/developer_settings.lua", offline = true, minLevel = 3},
    },
  },
  settings_dashboard_menu = {
    title = "@i18n(app.modules.settings.name)@ / @i18n(app.modules.settings.dashboard)@",
    entries = {
      {title = "@i18n(app.modules.settings.dashboard_theme)@", icon = "app/gfx/settings_dashboard_theme.png", script = "app/pages/settings_dashboard_theme.lua", offline = true},
      {title = "@i18n(app.modules.settings.dashboard_settings)@", icon = "app/gfx/settings_dashboard_settings.png", script = "app/pages/settings_dashboard_settings.lua", offline = true},
      {title = "@i18n(app.modules.settings.dashboard_toolbar)@", icon = "app/gfx/settings_dashboard.png", script = "app/pages/settings_dashboard_toolbar.lua", offline = true},
    },
  },
  settings_activelook_menu = {
    title = "@i18n(app.modules.settings.name)@ / ActiveLook",
    entries = {
      {title = "@i18n(app.modules.settings.activelook_settings)@", icon = "app/gfx/settings_activelook_settings.png", script = "app/pages/settings_activelook_settings.lua", offline = true},
      {title = "@i18n(app.modules.settings.activelook_preflight)@", icon = "app/gfx/settings_activelook_preflight.png", script = "app/pages/settings_activelook_preflight.lua", offline = true},
      {title = "@i18n(app.modules.settings.activelook_inflight)@", icon = "app/gfx/settings_activelook_inflight.png", script = "app/pages/settings_activelook_inflight.lua", offline = true},
      {title = "@i18n(app.modules.settings.activelook_postflight)@", icon = "app/gfx/settings_activelook_postflight.png", script = "app/pages/settings_activelook_postflight.lua", offline = true},
      {title = "@i18n(app.modules.settings.activelook_alerts)@", icon = "app/gfx/settings_audio_events.png", script = "app/pages/settings_activelook_alerts.lua", offline = true},
    },
  },
  settings_audio_menu = {
    title = "@i18n(app.modules.settings.name)@ / @i18n(app.modules.settings.audio)@",
    entries = {
      {title = "@i18n(app.modules.settings.txt_audio_events)@", icon = "app/gfx/settings_audio_events.png", menuId = "settings_audio_events_menu", offline = true},
      {title = "@i18n(app.modules.settings.txt_audio_switches)@", icon = "app/gfx/settings_audio_switches.png", script = "app/pages/settings_audio_switches.lua", offline = true},
      {title = "@i18n(app.modules.settings.txt_audio_timer)@", icon = "app/gfx/settings_audio_timer.png", script = "app/pages/settings_audio_timer.lua", offline = true},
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
      {title = "@i18n(app.modules.settings.voltage)@", icon = "app/gfx/power_battery.png", script = "app/pages/settings_audio_events_voltage.lua", offline = true},
      {title = "@i18n(app.modules.settings.esc_temperature)@", icon = "app/gfx/esc_motors.png", script = "app/pages/settings_audio_events_esc.lua", offline = true},
      {title = "@i18n(app.modules.settings.fuel)@", icon = "app/gfx/power_smartfuel.png", script = "app/pages/settings_audio_events_fuel.lua", offline = true},
      {title = "@i18n(app.modules.settings.audio_event_state)@", icon = "app/gfx/governor.png", script = "app/pages/settings_audio_events_state.lua", offline = true},
      {title = "@i18n(app.modules.settings.status_alerts)@", icon = "app/gfx/diagnostics_info.png", script = "app/pages/settings_audio_events_status.lua", offline = true},
      {title = "@i18n(app.modules.settings.link)@", icon = "app/gfx/diagnostics_elrs_link.png", script = "app/pages/settings_audio_events_link.lua", offline = true},
      {title = "@i18n(app.modules.settings.model_announcement)@", icon = "app/gfx/beepers.png", script = "app/pages/settings_audio_events_announcement.lua", offline = true},
    },
  },
  developer_menu = {
    title = "@i18n(app.modules.settings.txt_developer)@",
    entries = {
      {title = "@i18n(app.modules.msp_speed.name)@", icon = "app/gfx/developer_msp_speed.png", script = "app/pages/developer_msp_speed.lua"},
      {title = "@i18n(app.modules.msp_exp.name)@", icon = "app/gfx/developer_msp_exp.png", script = "app/pages/developer_msp_exp.lua"},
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
      {title = "@i18n(app.modules.pids.name)@", icon = "app/gfx/pids.png", script = "app/pages/pids.lua", group = "@i18n(app.menu_section_flight_tuning)@", minLevel = 2},
      -- Per rate profile throw, rate and shared expo from MSP_RC_TUNING and
      -- MSP2_WING_BASE_MODE_CONFIG.
      {title = "@i18n(app.modules.rates.name)@", icon = "app/gfx/rates.png", script = "app/pages/rates.lua", group = "@i18n(app.menu_section_flight_tuning)@"},
      -- Flight Feel is where pilots start tuning, so it sits beside PIDs and
      -- Rates rather than under Advanced: Gains (Master Gain, I-term Decay,
      -- I-term Relax) and Axis Feel (gyro authority, I-term stick limit), the
      -- Configurator's Flight Feel and Axis feel sections of its Profiles tab.
      {title = "@i18n(app.modules.master_gains.name)@", icon = "app/gfx/master_gains.png", menuId = "flight_feel_menu", group = "@i18n(app.menu_section_flight_tuning)@"},
      -- Saved Trim Capture trim; its Tool button saves the trim on the ground
      -- without the TRIM CAPTURE switch, or clears it.
      {title = "@i18n(app.modules.trim_capture.name)@", icon = "app/gfx/autolevel.png", script = "app/pages/trim_capture.lua", group = "@i18n(app.menu_section_flight_tuning)@"},
      -- Reads what the FC measured in flight and suggests changes to the pages above.
      {title = "@i18n(app.modules.tune_advisor.name)@", icon = "app/gfx/tune_advisor.png", script = "app/pages/tune_advisor.lua", group = "@i18n(app.menu_section_flight_tuning)@"},
      -- Advanced used to be a submenu of its own; it is now a group on this
      -- screen so every tuning page is one tap from Flight Tuning.
      {title = "@i18n(app.modules.filters.name)@", icon = "app/gfx/filters.png", script = "app/pages/filters.lua", group = "@i18n(app.menu_section_advanced)@", minLevel = 3},
      {title = "@i18n(app.modules.pid_controller.name)@", icon = "app/gfx/pid_controller.png", script = "app/pages/pid_controller.lua", group = "@i18n(app.menu_section_advanced)@", minLevel = 3},
      {title = "@i18n(app.modules.pid_bandwidth.name)@", icon = "app/gfx/pid_bandwidth.png", script = "app/pages/pid_bandwidth.lua", group = "@i18n(app.menu_section_advanced)@", minLevel = 3},
      -- Gain curve assignment, split off Flight Feel as an advanced shaping
      -- tool (see app/pages/gain_curves.lua).
      {title = "@i18n(app.modules.gain_curves.name)@", icon = "app/gfx/curves.png", script = "app/pages/gain_curves.lua", group = "@i18n(app.menu_section_advanced)@", minLevel = 3},
      {title = "@i18n(app.modules.rates_advanced.name)@", icon = "app/gfx/rates_advanced.png", script = "app/pages/rates_advanced.lua", group = "@i18n(app.menu_section_advanced)@", minLevel = 3},
      {title = "@i18n(app.modules.autolevel.name)@", icon = "app/gfx/autolevel.png", menuId = "autolevel_menu", group = "@i18n(app.menu_section_advanced)@", minLevel = 3},
      -- Thrust Vector is always available in the firmware; its output is
      -- switched on in flight by the THRUST VECTOR mode.
      {title = "@i18n(app.modules.thrust_vector.name)@", icon = "app/gfx/thrust_vector.png", menuId = "thrust_vector_menu", group = "@i18n(app.menu_section_advanced)@", minLevel = 3},
    },
  },
  flight_feel_menu = {
    title = "@i18n(app.modules.master_gains.name)@",
    entries = {
      {title = "@i18n(app.modules.master_gains.gains)@", icon = "app/gfx/master_gains.png", script = "app/pages/master_gains.lua"},
      {title = "@i18n(app.modules.axis_feel.name)@", icon = "app/gfx/pid_controller.png", script = "app/pages/axis_feel.lua"},
    },
  },
  thrust_vector_menu = {
    title = "@i18n(app.modules.thrust_vector.name)@",
    entries = {
      {title = "@i18n(app.modules.pids.name)@", icon = "app/gfx/pids.png", script = "app/pages/thrust_vector_pids.lua"},
      {title = "@i18n(app.modules.master_gains.name)@", icon = "app/gfx/master_gains.png", script = "app/pages/thrust_vector_master_gains.lua"},
      {title = "@i18n(app.modules.gain_curves.name)@", icon = "app/gfx/curves.png", script = "app/pages/thrust_vector_gain_curves.lua"},
      {title = "@i18n(app.modules.pid_controller.name)@", icon = "app/gfx/pid_controller.png", script = "app/pages/thrust_vector_pid_controller.lua"},
      {title = "@i18n(app.modules.pid_bandwidth.name)@", icon = "app/gfx/pid_bandwidth.png", script = "app/pages/thrust_vector_pid_bandwidth.lua"},
      {title = "@i18n(app.modules.thrust_vector.hold)@", icon = "app/gfx/autolevel_attitude_hold.png", script = "app/pages/thrust_vector_hold.lua"},
    },
  },
  autolevel_menu = {
    title = "@i18n(app.modules.autolevel.name)@",
    entries = {
      {title = "@i18n(app.modules.autolevel.acro_trainer)@", icon = "app/gfx/autolevel_trainer.png", script = "app/pages/autolevel_trainer.lua"},
      {title = "@i18n(app.modules.autolevel.angle_mode)@", icon = "app/gfx/autolevel_angle.png", script = "app/pages/autolevel_angle.lua"},
      {title = "@i18n(app.modules.autolevel.att_hold)@", icon = "app/gfx/autolevel_attitude_hold.png", script = "app/pages/autolevel_attitude_hold.lua"},
      {title = "@i18n(app.modules.autolevel.aal_tile)@", icon = "app/gfx/autolevel_attitude_hold.png", script = "app/pages/autolevel_aal.lua"},
    },
  },
}

menu_data.ROOT_ENTRIES = ROOT_ENTRIES
menu_data.MENUS = MENUS

package.loaded["wfsuite.app.menu_data"] = menu_data
return menu_data
