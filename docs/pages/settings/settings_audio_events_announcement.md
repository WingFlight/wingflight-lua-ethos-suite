---
title: "Model callout"
sidebar_label: "Model callout"
sidebar_position: 60
documentation_status: reviewed
source: app/pages/settings_audio_events_announcement.lua
---

# Model callout

Plays a custom model greeting WAV file on connection.

## Where to find it

*System* → *Settings* → *Audio* → *Events* → *Model callout*

Available without a flight controller connection; the background task must be running. Hidden below the *Intermediate* user level.

## Settings

| Setting | What it does |
| --- | --- |
| *Model callout* | When enabled, plays `SD:/audio/<model_name>.wav` once per connect if recorded on the SD card. |

## Notes

- Changes are saved to the radio's settings store, not to the flight controller.
- Looks for the WAV file using spaces and underscores interchangeably.

## Source

[Page implementation](../../../src/wfsuite/app/pages/settings_audio_events_announcement.lua). Menu conditions come from `app/menu_data.lua`.
