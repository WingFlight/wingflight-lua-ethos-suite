---
title: Pages
sidebar_label: Pages
---

# Configuration pages

Reference documentation for each configuration and settings page reachable
within the WFSuite Ethos system tool.

**Coverage:** 93 reachable pages in navigation hierarchy. Drafts require review.

The *Conditions* column names what hides, greys out or locks a page; the sentences
and structure follow [_template.md](../_template.md).

Pages are filled in as changes reach them: a pull request that changes a page brings
that page's file with it, or says on a line of its own why it needs no documentation
change. The `Documentation rule` job in `.github/workflows/pr.yml` fails when neither
is there. The rule is in [.agents/rules/documentation.md](../../.agents/rules/documentation.md).

## Configuration → Flight Tuning

| Page | File | Conditions | Status |
| --- | --- | --- | --- |
| PIDs | [flight_tuning/pids.md](flight_tuning/pids.md) | Requires a running background task and a flight controller connection. Hidden below the *Intermediate* user level. | draft |
| Rates | [flight_tuning/rates.md](flight_tuning/rates.md) | Requires a running background task and a flight controller connection. | reviewed |
| Gains | [flight_tuning/master_gains.md](flight_tuning/master_gains.md) | Requires a running background task and a flight controller connection. | reviewed |
| Axis Feel | [flight_tuning/axis_feel.md](flight_tuning/axis_feel.md) | Requires a running background task and a flight controller connection. | reviewed |
| Trim Capture | [flight_tuning/trim_capture.md](flight_tuning/trim_capture.md) | Requires a running background task and a flight controller connection. | reviewed |
| Tune Advisor | [flight_tuning/tune_advisor.md](flight_tuning/tune_advisor.md) | Requires a running background task and a flight controller connection. | reviewed |
| Filters | [flight_tuning/filters.md](flight_tuning/filters.md) | Requires a running background task and a flight controller connection. Hidden below the *Advanced* user level. | draft |
| PID Controller | [flight_tuning/pid_controller.md](flight_tuning/pid_controller.md) | Requires a running background task and a flight controller connection. Hidden below the *Advanced* user level. | draft |
| PID Bandwidth | [flight_tuning/pid_bandwidth.md](flight_tuning/pid_bandwidth.md) | Requires a running background task and a flight controller connection. Hidden below the *Advanced* user level. | draft |
| Gain Curves | [flight_tuning/gain_curves.md](flight_tuning/gain_curves.md) | Requires a running background task and a flight controller connection. Hidden below the *Advanced* user level. | draft |
| Rate Response | [flight_tuning/rates_advanced.md](flight_tuning/rates_advanced.md) | Requires a running background task and a flight controller connection. Hidden below the *Advanced* user level. | draft |
| Acro Trainer | [flight_tuning/autolevel_trainer.md](flight_tuning/autolevel_trainer.md) | Requires a running background task and a flight controller connection. Hidden below the *Advanced* user level. | draft |
| Angle Mode | [flight_tuning/autolevel_angle.md](flight_tuning/autolevel_angle.md) | Requires a running background task and a flight controller connection. Hidden below the *Advanced* user level. | reviewed |
| Att Hold | [flight_tuning/autolevel_attitude_hold.md](flight_tuning/autolevel_attitude_hold.md) | Requires a running background task and a flight controller connection. Hidden below the *Advanced* user level. | draft |
| Att Lock | [flight_tuning/autolevel_aal.md](flight_tuning/autolevel_aal.md) | Requires a running background task and a flight controller connection. Hidden below the *Advanced* user level. | reviewed |
| PIDs | [flight_tuning/thrust_vector_pids.md](flight_tuning/thrust_vector_pids.md) | Requires a running background task and a flight controller connection. Hidden below the *Advanced* user level. | draft |
| Flight Feel | [flight_tuning/thrust_vector_master_gains.md](flight_tuning/thrust_vector_master_gains.md) | Requires a running background task and a flight controller connection. Hidden below the *Advanced* user level. | draft |
| Gain Curves | [flight_tuning/thrust_vector_gain_curves.md](flight_tuning/thrust_vector_gain_curves.md) | Requires a running background task and a flight controller connection. Hidden below the *Advanced* user level. | draft |
| PID Controller | [flight_tuning/thrust_vector_pid_controller.md](flight_tuning/thrust_vector_pid_controller.md) | Requires a running background task and a flight controller connection. Hidden below the *Advanced* user level. | draft |
| PID Bandwidth | [flight_tuning/thrust_vector_pid_bandwidth.md](flight_tuning/thrust_vector_pid_bandwidth.md) | Requires a running background task and a flight controller connection. Hidden below the *Advanced* user level. | draft |
| Att/Hdg Hold | [flight_tuning/thrust_vector_hold.md](flight_tuning/thrust_vector_hold.md) | Requires a running background task and a flight controller connection. Hidden below the *Advanced* user level. | draft |

## Configuration → Setup

| Page | File | Conditions | Status |
| --- | --- | --- | --- |
| Configuration | [setup/configuration.md](setup/configuration.md) | Requires a running background task and a flight controller connection. | draft |
| Ports | [setup/ports.md](setup/ports.md) | Requires a running background task and a flight controller connection. Hidden below the *Intermediate* user level. | draft |
| Radio Config | [setup/radio_config.md](setup/radio_config.md) | Requires a running background task and a flight controller connection. | draft |
| Telemetry | [setup/telemetry.md](setup/telemetry.md) | Requires a running background task and a flight controller connection. Hidden below the *Intermediate* user level. | draft |
| Modes | [setup/modes.md](setup/modes.md) | Requires a running background task and a flight controller connection. | draft |
| Adjustments | [setup/adjustments.md](setup/adjustments.md) | Requires a running background task and a flight controller connection. Hidden below the *Intermediate* user level. | draft |
| Ch. Fallback | [setup/failsafe.md](setup/failsafe.md) | Requires a running background task and a flight controller connection. | draft |
| Stage 2 | [setup/failsafe_procedure.md](setup/failsafe_procedure.md) | Requires a running background task and a flight controller connection. | reviewed |
| Configuration | [setup/beepers_configuration.md](setup/beepers_configuration.md) | Requires a running background task and a flight controller connection. Hidden below the *Advanced* user level. | draft |
| ESC Beacon | [setup/beepers_dshot.md](setup/beepers_dshot.md) | Requires a running background task and a flight controller connection. Hidden below the *Advanced* user level. | draft |
| Configuration | [setup/blackbox_configuration.md](setup/blackbox_configuration.md) | Requires a running background task and a flight controller connection. | draft |
| Logging | [setup/blackbox_logging.md](setup/blackbox_logging.md) | Requires a running background task and a flight controller connection. | draft |
| Status | [setup/blackbox_status.md](setup/blackbox_status.md) | Requires a running background task and a flight controller connection. | draft |
| Stats | [setup/stats.md](setup/stats.md) | Requires a running background task and a flight controller connection. Hidden below the *Intermediate* user level. | draft |
| Accelerometer | [setup/accelerometer.md](setup/accelerometer.md) | Requires a running background task and a flight controller connection. Hidden below the *Intermediate* user level. | draft |
| Alignment | [setup/alignment.md](setup/alignment.md) | Requires a running background task and a flight controller connection. Hidden below the *Intermediate* user level. | draft |
| GPS Navigation | [setup/gps_nav_config.md](setup/gps_nav_config.md) | Requires a running background task and a flight controller connection. Hidden below the *Intermediate* user level. | reviewed |
| Mixer | [setup/mixer_config.md](setup/mixer_config.md) | Requires a running background task and a flight controller connection. | reviewed |
| Mixer Rules | [setup/mixer_rules.md](setup/mixer_rules.md) | Requires a running background task and a flight controller connection. Hidden below the *Advanced* user level. | reviewed |
| Curves | [setup/curves.md](setup/curves.md) | Requires a running background task and a flight controller connection. Hidden below the *Advanced* user level. | reviewed |
| Servos | [setup/servos.md](setup/servos.md) | Requires a running background task and a flight controller connection. | reviewed |
| Battery | [setup/power_battery.md](setup/power_battery.md) | Requires a running background task and a flight controller connection. | draft |
| Alerts | [setup/power_alerts.md](setup/power_alerts.md) | Requires a running background task and a flight controller connection. | draft |
| Sources | [setup/power_source.md](setup/power_source.md) | Requires a running background task and a flight controller connection. | draft |
| SmartFuel | [setup/power_smartfuel.md](setup/power_smartfuel.md) | Requires a running background task and a flight controller connection. Hidden below the *Intermediate* user level. | draft |
| Preferences | [setup/power_preferences.md](setup/power_preferences.md) | Requires a running background task and a flight controller connection. Hidden below the *Intermediate* user level. | reviewed |
| Motor Override | [setup/motor_override.md](setup/motor_override.md) | Requires a running background task and a flight controller connection. Hidden below the *Advanced* user level. | reviewed |
| Throttle | [setup/esc_motors_throttle.md](setup/esc_motors_throttle.md) | Requires a running background task and a flight controller connection. Hidden below the *Intermediate* user level. | draft |
| Telemetry | [setup/esc_motors_telemetry.md](setup/esc_motors_telemetry.md) | Requires a running background task and a flight controller connection. Hidden below the *Intermediate* user level. | draft |
| SRXL2 ESC | [setup/esc_motors_srxl2.md](setup/esc_motors_srxl2.md) | Requires a running background task and a flight controller connection. Lit only while the flight controller reports this ESC telemetry protocol (Protocol ID: 14). If that read fails, it is retried every 5 seconds. Hidden below the *Advanced* user level. | reviewed |
| RPM | [setup/esc_motors_rpm.md](setup/esc_motors_rpm.md) | Requires a running background task and a flight controller connection. Hidden below the *Intermediate* user level. | draft |
| Hobbywing V5 | [setup/esc_forward_hw5.md](setup/esc_forward_hw5.md) | Requires a running background task and a flight controller connection. Lit only while the flight controller reports this ESC telemetry protocol (Protocol ID: 3). If that read fails, it is retried every 5 seconds. Hidden below the *Advanced* user level. | reviewed |
| AM32 | [setup/esc_forward_am32.md](setup/esc_forward_am32.md) | Requires a running background task and a flight controller connection. Lit only while the flight controller reports this ESC telemetry protocol (Protocol ID: 1). If that read fails, it is retried every 5 seconds. Hidden below the *Advanced* user level. | draft |
| BLHeli_S | [setup/esc_forward_blheli_s.md](setup/esc_forward_blheli_s.md) | Requires a running background task and a flight controller connection. Lit only while the flight controller reports this ESC telemetry protocol (Protocol ID: 1). If that read fails, it is retried every 5 seconds. Hidden below the *Advanced* user level. | draft |
| Bluejay | [setup/esc_forward_bluejay.md](setup/esc_forward_bluejay.md) | Requires a running background task and a flight controller connection. Lit only while the flight controller reports this ESC telemetry protocol (Protocol ID: 1). If that read fails, it is retried every 5 seconds. Hidden below the *Advanced* user level. | draft |
| FLYROTOR | [setup/esc_forward_flyrotor.md](setup/esc_forward_flyrotor.md) | Requires a running background task and a flight controller connection. Lit only while the flight controller reports this ESC telemetry protocol (Protocol ID: 10). If that read fails, it is retried every 5 seconds. Hidden below the *Advanced* user level. | draft |
| OMP | [setup/esc_forward_omp.md](setup/esc_forward_omp.md) | Requires a running background task and a flight controller connection. Lit only while the flight controller reports this ESC telemetry protocol (Protocol ID: 6). If that read fails, it is retried every 5 seconds. Hidden below the *Advanced* user level. | draft |
| Scorpion | [setup/esc_forward_scorpion.md](setup/esc_forward_scorpion.md) | Requires a running background task and a flight controller connection. Lit only while the flight controller reports this ESC telemetry protocol (Protocol ID: 4). If that read fails, it is retried every 5 seconds. Hidden below the *Advanced* user level. | draft |
| XDFLY | [setup/esc_forward_xdfly.md](setup/esc_forward_xdfly.md) | Requires a running background task and a flight controller connection. Lit only while the flight controller reports this ESC telemetry protocol (Protocol ID: 12). If that read fails, it is retried every 5 seconds. Hidden below the *Advanced* user level. | draft |
| YGE | [setup/esc_forward_yge.md](setup/esc_forward_yge.md) | Requires a running background task and a flight controller connection. Lit only while the flight controller reports this ESC telemetry protocol (Protocol ID: 9). If that read fails, it is retried every 5 seconds. Hidden below the *Advanced* user level. | draft |
| ZTW | [setup/esc_forward_ztw.md](setup/esc_forward_ztw.md) | Requires a running background task and a flight controller connection. Lit only while the flight controller reports this ESC telemetry protocol (Protocol ID: 7). If that read fails, it is retried every 5 seconds. Hidden below the *Advanced* user level. | draft |
| Governor | [setup/governor.md](setup/governor.md) | Requires a running background task and a flight controller connection. Hidden below the *Intermediate* user level. | reviewed |

## System → Tools

| Page | File | Conditions | Status |
| --- | --- | --- | --- |
| Setup Wizard | [tools/setup_wizard.md](tools/setup_wizard.md) | Requires a running background task and a flight controller connection. | reviewed |
| Copy Profiles | [tools/copy_profiles.md](tools/copy_profiles.md) | Requires a running background task and a flight controller connection. Hidden below the *Intermediate* user level. | draft |
| Select Profile | [tools/profile_select.md](tools/profile_select.md) | Requires a running background task and a flight controller connection. | draft |
| Status | [tools/diagnostics_rfstatus.md](tools/diagnostics_rfstatus.md) | Available without a flight controller connection; the background task must be running. Hidden below the *Intermediate* user level. | draft |
| ELRS Telemetry | [tools/diagnostics_elrs_link.md](tools/diagnostics_elrs_link.md) | Requires a running background task and a flight controller connection. Hidden below the *Intermediate* user level. | draft |
| FBL Status | [tools/diagnostics_fblstatus.md](tools/diagnostics_fblstatus.md) | Requires a running background task and a flight controller connection. Hidden below the *Intermediate* user level. | draft |
| Rx Backup | [tools/diagnostics_rx_input_backup.md](tools/diagnostics_rx_input_backup.md) | Requires a running background task and a flight controller connection. Hidden below the *Intermediate* user level. | reviewed |
| Info | [tools/diagnostics_info.md](tools/diagnostics_info.md) | Available without a flight controller connection; the background task must be running. Hidden below the *Intermediate* user level. | draft |
| MSP Speed | [tools/developer_msp_speed.md](tools/developer_msp_speed.md) | Requires a running background task and a flight controller connection. Hidden until *System* → *Settings* → *Developer* mode is active. | draft |
| MSP Exp. | [tools/developer_msp_exp.md](tools/developer_msp_exp.md) | Requires a running background task and a flight controller connection. Hidden until *System* → *Settings* → *Developer* mode is active. | draft |

## System → Logs

| Page | File | Conditions | Status |
| --- | --- | --- | --- |
| Logs | [logs.md](logs.md) | Available without a flight controller connection; the background task must be running. | draft |

## System → Settings

| Page | File | Conditions | Status |
| --- | --- | --- | --- |
| General | [settings/settings_general.md](settings/settings_general.md) | Available without a flight controller connection; the background task must be running. | draft |
| Themes | [settings/settings_dashboard_theme.md](settings/settings_dashboard_theme.md) | Available without a flight controller connection; the background task must be running. | draft |
| Settings | [settings/settings_dashboard_settings.md](settings/settings_dashboard_settings.md) | Available without a flight controller connection; the background task must be running. | draft |
| Toolbar | [settings/settings_dashboard_toolbar.md](settings/settings_dashboard_toolbar.md) | Available without a flight controller connection; the background task must be running. | reviewed |
| Settings | [settings/settings_activelook_settings.md](settings/settings_activelook_settings.md) | Available without a flight controller connection; the background task must be running. Hidden below the *Intermediate* user level. | draft |
| Preflight | [settings/settings_activelook_preflight.md](settings/settings_activelook_preflight.md) | Available without a flight controller connection; the background task must be running. Hidden below the *Intermediate* user level. | draft |
| Inflight | [settings/settings_activelook_inflight.md](settings/settings_activelook_inflight.md) | Available without a flight controller connection; the background task must be running. Hidden below the *Intermediate* user level. | draft |
| Postflight | [settings/settings_activelook_postflight.md](settings/settings_activelook_postflight.md) | Available without a flight controller connection; the background task must be running. Hidden below the *Intermediate* user level. | draft |
| Alerts | [settings/settings_activelook_alerts.md](settings/settings_activelook_alerts.md) | Available without a flight controller connection; the background task must be running. Hidden below the *Intermediate* user level. | reviewed |
| Voltage | [settings/settings_audio_events_voltage.md](settings/settings_audio_events_voltage.md) | Available without a flight controller connection; the background task must be running. Hidden below the *Intermediate* user level. | reviewed |
| ESC temp | [settings/settings_audio_events_esc.md](settings/settings_audio_events_esc.md) | Available without a flight controller connection; the background task must be running. Hidden below the *Intermediate* user level. | reviewed |
| Fuel | [settings/settings_audio_events_fuel.md](settings/settings_audio_events_fuel.md) | Available without a flight controller connection; the background task must be running. Hidden below the *Intermediate* user level. | reviewed |
| State callouts | [settings/settings_audio_events_state.md](settings/settings_audio_events_state.md) | Available without a flight controller connection; the background task must be running. Hidden below the *Intermediate* user level. | reviewed |
| FC status | [settings/settings_audio_events_status.md](settings/settings_audio_events_status.md) | Available without a flight controller connection; the background task must be running. Hidden below the *Intermediate* user level. | reviewed |
| Link | [settings/settings_audio_events_link.md](settings/settings_audio_events_link.md) | Available without a flight controller connection; the background task must be running. Hidden below the *Intermediate* user level. | reviewed |
| Model callout | [settings/settings_audio_events_announcement.md](settings/settings_audio_events_announcement.md) | Available without a flight controller connection; the background task must be running. Hidden below the *Intermediate* user level. | reviewed |
| Switches | [settings/settings_audio_switches.md](settings/settings_audio_switches.md) | Available without a flight controller connection; the background task must be running. Hidden below the *Intermediate* user level. | draft |
| Timer | [settings/settings_audio_timer.md](settings/settings_audio_timer.md) | Available without a flight controller connection; the background task must be running. Hidden below the *Intermediate* user level. | draft |
| Developer | [settings/developer_settings.md](settings/developer_settings.md) | Available without a flight controller connection; the background task must be running. Hidden below the *Advanced* user level. | draft |
