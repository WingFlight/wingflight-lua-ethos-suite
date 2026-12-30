---
title: "Toolbar"
sidebar_label: "Toolbar"
sidebar_position: 30
documentation_status: reviewed
source: app/pages/settings_dashboard_toolbar.lua
---

# Toolbar

Choose what each of the five [dashboard toolbar](../../dashboard/controls.md) tiles opens.

![Five default toolbar positions on the X20PRO](../../dashboard/screenshots/toolbar-settings.png)

## Where to find it

*System* → *Settings* → *Dashboard* → *Toolbar*

You can edit the layout without a controller connection while the background task is running.

## Settings

Positions run from left to right. By default they open Reset, Erase, Battery profile, Info and Main menu (Setup). You can repeat an action or replace it with a shortcut to PIDs, Rates, Tune Advisor, Governor, Modes, Adjustments, Battery settings or Blackbox status.

Choose **Save** and confirm to keep the layout on the radio. Back with unsaved edits offers Save, Discard and Stay. An unrecognised choice falls back to that position's default.

## Notes

Swipe up on the dashboard or hold PAGE with the widget focused. Page shortcuts require a connected controller and Ethos support for opening system tools. They are disabled while armed. Back from a shortcut returns to the main menu.

## Source

[Page implementation](../../../src/wfsuite/app/pages/settings_dashboard_toolbar.lua).
