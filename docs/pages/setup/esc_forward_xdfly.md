---
title: "XDFLY"
sidebar_label: "XDFLY"
sidebar_position: 80
documentation_status: draft
source: app/pages/esc_forward_xdfly.lua
---

# XDFLY

> Draft scaffold. Extracted labels may be incomplete or out of order. Behaviour,
> displayed units, defaults and save effects require source review.

TODO: Explain what this page controls and when a pilot would use it.

## Where to find it

*Configuration* → *Setup* → *ESC & Motors* → *ESC Prog.* → *XDFLY*

Requires a running background task and a flight controller connection. Lit only while the flight controller reports this ESC telemetry protocol (Protocol ID: 12). If that read fails, it is retried every 5 seconds. Hidden below the *Advanced* user level.

## Settings

| Setting | What it does |
| --- | --- |
| TODO | Inspect the page and its helpers; automatic extraction found no controls. |

## Notes

- Every read is checked against this vendor's signature, Reload included: a reply that is
  not this vendor's (or that carries no signature at all) is refused, the editor is not
  loaded and the page cannot be saved, so another vendor's block in the slot is never
  written back.

TODO: Verify persistence, reboot behaviour, profile scope and any restrictions in
this page and its shared helpers. Codec defaults may be UI fallbacks rather than
firmware defaults; wire values may need scaling before display.

Three of this ESC's words are stored one below the number shown here — *Governor
P-Gain*, *Governor I-Gain* and *Motor Poles* — and the page translates to and from
the ESC's own number. A value below that offset is now written as the offset
rather than as a negative number. It matters because **0xFFFF is what the ESC
answers a write it refused**: a negative word reaches the ESC as 0xFFFF, so the
save would come back looking like a refusal rather than like the value. The rows
cannot produce such a value today — their lowest selectable value is the offset
itself — so this is a guard on the wire format, not a change you can see on this
page. OMP and ZTW use the same block and get the same guard.

## Choosing the ESC

If the flight controller reports more than one ESC, this page lists them and you
pick the one to program. The list has one entry per ESC that is actually there.

With a single ESC there is nothing to choose, so the list is skipped and the page
goes straight to that ESC.

If the flight controller does not say how many ESCs there are, all four entries are
listed and only *ESC 1* can be opened. The page does not guess.

## Source

[Page implementation](../../../src/wfsuite/app/pages/esc_forward_xdfly.lua). Menu conditions come from `app/menu_data.lua`.

*Scaffolded against WFSuite Ethos 2.3.1; content awaiting review.*
