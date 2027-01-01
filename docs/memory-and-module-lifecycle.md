# Memory & Module Lifecycle

Ethos radios are memory- and CPU-constrained embedded devices. This suite loads
Lua modules with `loadfile("path.lua")()` everywhere instead of `require()` —
which means every one of these rules exists because of a real, previously
measured problem, not a hypothetical one. This doc is the reference for why
each rule exists and how to apply it to new code.

## 1. Eager subsystem registration beats lazy proxies

Before assuming "load it lazily" is automatically the RAM-friendly choice,
know that this codebase already tried the opposite and measured it losing.
`main.lua`'s own header comment:

> All three subsystems register direct callbacks eagerly. This costs more
> startup RAM than lazy proxies, but avoids retained-RAM growth observed on
> device with the lazy callback layer.

The three top-level subsystems (`app/tool.lua`'s system tool,
`widgets/dashboard.lua`, `tasks/background.lua`'s background task) are all
`loadfile()`'d and `init()`'d unconditionally at boot, not behind a
deferred/proxy registration layer, specifically because on-device testing
showed the lazy version *grew* retained RAM over a session more than just
paying the eager cost once at startup does. Don't reintroduce a lazy
proxy/deferred-registration layer for these three subsystems without new
on-device evidence — this isn't a style choice, it's a reverted experiment.
This is also directly noted in `AGENTS.md` Section 11 (Wingflight Migration
Notes): the pre-rewrite `lib/features.lua` "Feature Flags" RAM system (a
toggle to skip registering widgets) was deliberately not ported for the
same reason.

This is a different (and larger-grained) concern than §2 below:
this section is about *whether to defer registering a whole subsystem at
all*; §2 is about the mechanics of what happens when the same file is
`loadfile()`'d more than once regardless.

**Scope of the rule:** it covers *registration* -- whether a subsystem's
callbacks are wired up eagerly or behind a proxy. It does not cover *when a
subsystem loads the UI subtree underneath it*. That narrower case is §10,
and deferring it is worth doing.

## 2. `loadfile()` has no `require()`-style caching

`require()` caches by module name: the second call to `require("foo")`
returns the same table the first call built. `loadfile("foo.lua")()` does
not — it re-parses and re-executes the file from scratch on every call,
producing a brand-new, independent set of tables and closures each time.

A page opened via `app/page_runtime.lua`-style navigation calls
`loadfile()` on every one of its dependencies **every time the page is
opened**, not once per app session. For a stateless codec module this is
pure waste; for a module with module-level tables or a bus subscription,
it is actively harmful (see §3 and §4).

## 3. When to self-cache a module

Self-cache via `package.loaded[...]` (mirroring `require()`'s own
behavior) when a module is:

- **Loaded repeatedly from a hot path** — a page/menu that gets opened and
  closed repeatedly during normal use — *and*
- Either **stateless but non-trivial to rebuild** (a codec with field
  tables, metadata, or a simulator fixture), **or** **has any load-time
  side effect** (see §4).

Do **not** bother self-caching a module that's only ever `loadfile()`'d
once by a long-lived subsystem (e.g. something `tasks/session.lua` or
`tasks/background.lua` loads once at task init) — there's nothing
repeated to cache against.

The idiom, verbatim, matching `lib/bus.lua`'s own (the pattern's origin
point in this codebase):

```lua
if package.loaded["wfsuite.lib.my_module"] then
  return package.loaded["wfsuite.lib.my_module"]
end

-- ... module body ...

package.loaded["wfsuite.lib.my_module"] = my_module
return my_module
```

Living examples: `lib/msp_pid_tuning.lua`, `lib/msp_reboot.lua`,
`lib/mspcodec.lua`, `lib/settings_store.lua`, `app/page_runtime.lua`,
`app/field_layout.lua`.

## 4. The subscription-leak trap

This is the sharpest reason to self-cache, and the easiest to miss: a
module that calls `bus.subscribe(...)` at load time (not inside a
function) registers a new handler *every single time it's loaded*. Without
caching, every page visit adds one more orphaned subscriber that is never
cleaned up, since nothing ever unsubscribes a handler it doesn't know
exists. Ten visits to the same page silently leaves ten copies of that
handler firing on every future bus event, forever.

Example: `lib/elrslink_task.lua` self-caches specifically because it
subscribes to `"session.update"` at load time. `lib/debug_log.lua`'s own
comment: "Self-cached so callers share one bus subscription and one small
settings snapshot."

If a module subscribes to the bus at load time, it **must** self-cache.
There is no other correct option short of never subscribing at load time
in the first place.

## 5. Subscribe/unsubscribe pairing on page close

Separately from §4 (which is about a module leaking a subscription every
time it's *loaded*), any page or widget that subscribes to the bus from
inside its own `open()`/`create()` must unsubscribe on its own
`close()`/`dispose()` — regardless of whether the module itself is
cached. The idiom used throughout:

```lua
local sessionHandler

-- on open/create:
sessionHandler = function(session) ... end
bus.subscribe("session.update", sessionHandler)

-- on close/dispose:
if sessionHandler then
  bus.unsubscribe("session.update", sessionHandler)
  sessionHandler = nil
end
```

Examples: `widgets/dashboard.lua`'s `close()`, `app/page_runtime.lua`'s
dispose path, and most `app/pages/*.lua` files that read live session
data (`diagnostics_elrs_link.lua`, `ports.lua`, `power_alerts.lua`,
`settings_dashboard_theme.lua`, `stats.lua`).

## 6. Explicit `package.loaded[key] = nil` teardown

Self-caching (§3) trades a rebuild cost for a table that now lives for
the rest of the app session. That's fine for small, cheap-to-hold
modules, but for anything sized enough to matter, pair it with explicit
un-caching on app/page close so it doesn't outlive the thing that needed
it:

```lua
for _, key in ipairs(unloadPackageKeys) do
  package.loaded[key] = nil
end
collectgarbage("collect")
```

Examples: `app/tool.lua`'s `close(state)` (app-wide teardown, whole
session package keys), `app/page_runtime.lua`'s per-page
`self.unloadPackageKeys` (see `app/pages/telemetry.lua` for a page that
sets this).

Pages do not clear the keys themselves: every page release goes through
`app/page_modules.lua`'s `release(keys)`. It keeps a key that
`lib/require.lua` marks shared, and a key whose holder in its `HELD_BY` table
is loaded, because dropping a codec that a loaded module still holds frees
nothing and makes the next visit parse a second copy.
`bin/page_modules/verify_page_modules.lua` checks `HELD_BY` against the sources.
A page with a list and an editor releases its modules when the list is left.

## 7. Clear caches in place, don't replace the table

When clearing a reusable cache/queue table, prefer wiping keys in place
over reassigning `t = {}`:

```lua
local function clearTable(t)
  for key in pairs(t) do t[key] = nil end
end
```

Reassigning creates a new table and allocates again on the next hot-path
tick; it also silently breaks anything holding a reference to the *old*
table (a real bug class, not just a style preference). `widgets/dashboard/context.lua`'s
`clearCaches(options)` uses exactly this `clearTable()` helper for its
image/theme/render caches, gated behind flags (`{renders=, theme=,
images=, liveSources=}`) so a theme switch only clears what actually
needs to change.

**A gated flag with no caller is an unmanaged cache, not a no-op.**
`clearCaches()` is a pure option-dispatch table, so an option nobody
requests fails silently: nothing errors, nothing is logged, and the whole
cache class simply stays resident. That is exactly what happened to the
`images` flag (ported from rotorflight/rotorflight-lua-ethos-suite#2414) --
the branch existed, and `widgets/dashboard.lua`'s `clearThemeCache()` only
ever passed `{theme = true}`, so every decoded dashboard bitmap survived
every theme switch, model change and widget close for the rest of the
session. When adding a flag here, the call site is part of the change; a
flag nothing requests is indistinguishable from a flag that does not work.

Four caches hold decoded bitmaps (or records pointing at them), and all
have a release path that `clearCaches({images = true})` drives:

| Cache | Held by | Released by |
| --- | --- | --- |
| `imageBitmapCache` (context.lua) | the context module, as `{bitmap, used}` records | `clearCaches({images = true})`, plus an LRU ceiling of `IMAGE_BITMAP_CACHE_MAX` (32) entries |
| `imageCache` (context.lua) | `drawImageInRect()`'s per-draw memo, `[fallback][path]` | its values are **weak** references to the records above, so an LRU eviction releases them too; also cleared by `images` |
| `_imgCache` (`objects/image/model.lua`) | the object module, keyed by craft name | a clearer registered via `utils.registerImageCacheClearer()`, run by the same `images` branch |
| `session.dialImageCache` (`objects/dial/image.lua`) | the session table, keyed by dial panel | `clearCaches({images = true})` |

In addition, `imagePathCache` (context.lua) caches resolved string paths and
negative probe results (`path or false`) so missing images are not repeatedly
probed against the filesystem; it is cleared by the same `images` branch.

The LRU ceiling exists because the bitmap cache's key space is open-ended --
every distinct model photo, dial panel and per-box `image` parameter mints a
new key -- so clearing on lifecycle events alone still lets path churn within
one session accumulate. An evicted bitmap is not freed on the spot; the
handle simply becomes garbage once nothing references it, and the next
`loadImage()` re-decodes it.

`drawImageInRect()` keeps its own memo because it runs on paint. Upstream
dropped that memo and called `loadImage()` per draw, which re-normalises the
path (several `gsub` passes) every frame; here the memo stays, holds the LRU
record weakly so it cannot pin a bitmap, and re-stamps the record on a hit so
an image drawn every frame is never the one evicted. It is keyed in two
levels rather than by a `"path|fallback"` string because that concatenation
exceeds Lua's 40-byte short-string limit and so allocated a fresh string on
every draw.

`objects/image/model.lua` needs a registry rather than a lookup because the
engine `loadfile()`s object modules on demand and holds them in its own
`objectsByType` map, so a clearer has to be a closure the module registers
over its own local cache. The engine never evicts that map, so a given
object module registers exactly one clearer per session.

`bin/dashboard/verify_image_caches.lua` pins all of this against the
collector (weak references to stub bitmaps), including an end-to-end theme
reload over the real `settings.update` bus event.

**Not yet measured on hardware.** What is established here is the retention
path: the bitmaps were reachable from a live reference, and they no longer
are. How many kilobytes that is worth on a real radio is not established --
quantifying it needs a `live` vs `churn` split around
`collectgarbage("count")` (a `live` figure after a full collect measures
true retention, `churn` measures the sawtooth).

## 8. Closures survive `form.clear()` — pool them

Live testing showed Ethos retains some `form` callback/widget allocations
after `form.clear()`. Reusing the same callback objects across a rebuild
cannot fix retained widget objects, but does avoid *adding* fresh
retained closures on every repeat visit. `app/field_layout.lua` pools
field getter/setter closures by page+field shape for exactly this reason
— see its own header comment for the full reasoning.

### 8a. But do not shrink the pool on the way out

Ported from rotorflight/rotorflight-lua-ethos-suite#2416.

The natural next step after "the pool is a permanent table" is to drop each
entry when its page is released, on the reasoning that a slot whose
`dataRef` and `controlRef` are both nil is dead weight. **That is a
regression, not a saving**, and it is worth writing down because the
argument for it is very plausible.

The retained widget is what holds the closure alive. Evicting the pool
entry does not free the closure -- it only guarantees the *next* visit to
that page builds a fresh set, while the old widget keeps the old one. So
eviction converts a bounded, one-time pool into closure sets that grow
linearly with the number of page visits, which is the exact thing §8's
pooling exists to prevent.

> **From Ethos 26.2.2 on (rotorflight-lua-ethos-suite#3006):** Ethos releases form
> callbacks when a dialog or page closes, so the argument above does not hold
> there. `app/tool.lua` releases the field cache when the tool closes, and only
> then (`lib/ethos_version.lua`, `fieldCacheReleasable`). On 26.2.0 and 26.2.1
> the argument holds and the cache is kept.

Upstream measured this by replaying every page's real field inventory
(rotorflight's page set, not wingflight's) through `app/field_layout.lua`
on Lua 5.4, opening each page, building every field and releasing the
runtime:

| Full tours of the page set | Pooled (current) | Evict-on-release |
|---|---|---|
| 1 | 195 entries built | 195 built |
| 2 | 195 | 390 |
| 5 | 195 | 975 |
| 20 | 195 | 3900 |

The shape carries over even though wingflight's numbers differ: the pool is
*bounded by construction*, not merely slow to grow. It is keyed by field
shape, and every field shape in the app is a literal in some page's source,
so it saturates on the first tour and never grows again.

The real lever on this pool is therefore its **per-entry cost**, not its
size. Every entry is a slot table plus its key string plus two closures
(it was three -- the plain setter is now one shared function per field
kind). `field_layout.poolStats()` returns `(count, live)` so the pool's size
and its detached tail can be checked on a radio instead of estimated;
`bin/field_layout/verify_field_layout.lua` pins the pooling, the detach on
`releaseRuntime()`, and the two-closure shape.

## 9. A dead end: don't reach for `collectgarbage()` without new evidence

A prior version of the menu-rebuild path forced `collectgarbage("collect")`
on every menu-screen (re)build to fight observed RAM growth. A live A/B
log across the same 6-page navigation stretch showed **statistically
indistinguishable** growth with vs. without the forced collect
(+44.0/+39.2/... KB vs +55.6/+41.5/... KB). A full, forced
`collectgarbage("collect")` is a *complete* GC cycle — if it cannot
reclaim memory, that memory is genuinely still reachable from a live
reference, not garbage merely waiting to be swept.

Three files were checked and ruled out as the source: `lib/bus.lua`,
`tasks/msp/queue.lua`, `tasks/msp/common.lua`. The leading remaining
hypothesis — plausible given growth scales with field/button count — is
that Ethos's own `form` widget system itself pins something outside
Lua's GC reachability graph entirely, i.e. a platform trait, not
something fixable from script code. See `app/menu_container.lua`'s own
"DISPROVEN, DO NOT RE-ADD without new evidence" comment for the full
write-up.

**Before proposing `collectgarbage()` as a fix for RAM growth tied to
page/menu navigation, check whether it's this same already-ruled-out
case.** A targeted fix (self-caching, subscription cleanup, in-place
clearing) that actually reduces *live references* is the only kind of
fix that can work here.

### 9.1 Tuning the collector is a different lever from forcing it

§9 rules out `collectgarbage("collect")` as a *fix*, because a complete cycle
can only reclaim what is genuinely unreachable. **That ruling is untouched by
this subsection.** Configuring the incremental collector changes *when* a cycle
starts, not *what* is collectable: a cycle triggered at 120% of live instead of
200% reclaims exactly the same objects, sooner. Nothing here makes retained
memory collectable.

The pause exists because the two ends of the range are both bad. A cycle starts
once the heap has reached `live * pause / 100`, and the default is 200 — so with
400 KB live, the heap is allowed to reach roughly 1.2 MB before the collector
begins reclaiming at all. Ethos kills a script whose Lua heap passes its limit
(rotorflight-lua-ethos-suite#2295, *"Lua has used too much RAM, it has been Killed"*). A pause tuned for a
general-purpose host therefore begins its work after the point at which the radio
has already given up.

`main.lua` sets it to **120** in `init()`, before `background_task.init()`, and
prints what it applied:

    [boot] gc: pause=120% of live heap before a cycle starts (Lua default 200)

### 9.2 `collectgarbage("setpause")` is not a getter

This is the whole reason the applied value is printed rather than read back:

    collectgarbage("setpause", n)   -- sets the pause, RETURNS THE PREVIOUS one
    collectgarbage("setpause")     -- sets the pause to 0, returns the previous

Measured on Lua 5.3.6 and 5.4, and asserted by
`bin/gc_pause/verify_gc_pause.lua` rather than left to a comment, because
`main.lua` cites the behaviour. Pause 0 means "collect as constantly as
possible" — the exact opposite of the intent. So: the applied value is kept in a
local and printed, no file under `src/` may call either setter without an
explicit argument, and the call is `pcall`'d because a Lua without the mode
string would otherwise abort the boot. A guard that fails says so.

### 9.3 What the value is *not*

- **Not measured.** Nothing in this repository states Ethos's Lua heap limit, so
  there is no number to derive a pause from, and no on-device run measures what a
  lower pause costs the background task's instruction budget
  (`tasks/scheduler.lua`). It is one line to change and one line to revert, which
  is what makes it worth trying.
- **Not a fix for the allocation rate.** It moves the collector's onset earlier;
  it does not allocate less. The churn itself still has to be reduced (§12).
- **Not covering the boot burst.** The eager `loadfile()` chain at
  `main.lua:53/57/61` parses before `init()` runs, at the default pause. What it
  leaves behind is live code, which no pause setting makes smaller — so this is a
  creep measure, not a boot-peak measure.
- **`setstepmul` is deliberately untouched.** It is the second knob, it trades
  collector throughput against step size, and there is no measurement here of
  jitter it would fix.

### 9.4 How to decide it, without writing a line of code

The metric that matters is the **peak `lua=` in the `[bgtask mem]` log over a
30-minute flight** — and it is already logged, by `tasks/background.lua`. So the
measurement is a procedure, not a feature: run the same session twice, once with
the pause at the default and once at 120, and compare the peaks. The `[boot]` line
above records which of the two a given log came from.

A separate `live` figure, against which `churn` could be split, would need a
forced full collect — and the one place that could show it,
`app/pages/diagnostics_rfstatus.lua`, computes its memory text from a `wakeup`
handler. A forced collect there would be precisely the hot-path forced collect
this subsection is about. That is why there is no live/churn split in the
diagnostics page: the number it would add is not worth a full cycle on every
tick of that page.


## 10. Deferring a subsystem's UI subtree is not §1

`app/tool.lua` still registers eagerly at boot (§1), but everything the tool
only needs once it is open -- `app/navigation.lua`, `app/menu_container.lua`
(and through it `app/close_key.lua`, `app/header.lua`, `app/tile_grid.lua`),
`app/esc_protocol_guard.lua` (and its `lib/msp_esc_sensor_config.lua`
codec), and
`lib/memstats.lua` -- is loaded through `ensureX()` helpers from `create()`,
not at module scope. Only `lib/bus.lua` stays eager, because the tool's
`bus.subscribe()` calls have to be live from boot.

Two rules keep that deferral intact:

- **Nothing on the boot path may call an `ensureX()`.** `close()` nil-checks
  `memstats` and `nav` instead of ensuring them: if they are absent the tool
  was never opened, and ensuring them there would load the very modules the
  deferral exists to keep out.
- **A module the subtree loads must not be required at module scope by
  something that loads at boot.** `menu_container.lua` requires `memstats` at
  its call site for the same reason.

The same change in rotorflight-lua-ethos-suite (#2421) measured **−60.4 kB**
of resting Lua heap on an X18RS, connected with the tool closed. The saving
is in the **resting** state, not the peak: with the tool open the modules
are loaded either way, so a pilot who keeps the tool open gets nothing back.
Wingflight had already deferred most of this subtree before that port; the
port added the `close()` nil-checks and the `menu_container.lua` change.

The same deferral pattern now also covers:

- `app/menu_data.lua` holds `ROOT_ENTRIES` and `MENUS`, loaded on the first
  `create()` instead of at module scope in `app/tool.lua`. That keeps every
  menu entry table and its `lcd.loadMask()` tile icons off a session that never
  opens the tool; `tool.lua` still owns the guards and syncs the Developer
  tile's `developerModeEnabled` predicate into the data module, and releases
  the tables and their package cache entry again in `close()`.
- `tasks/session.lua` loads connect- and feature-only codecs (`msp_handshake`,
  `msp_battery`, `msp_flight_stats`, `msp_eeprom`, the dataflash codec,
  SmartFuel, `msp_rx_map`, etc.) through `ensureX()` helpers on first use.
- `tasks/tune_history.lua` defers `msp_tune_advisor.lua` and
  `tune_history.lua`, and `widgets/activelook.lua` defers
  `activelook_alerts.lua` until the widget is created.

Measured on the X20PRO_EU simulator with memory logs on: the `[bgtask mem]`
line after the staged boot load fell from about 1023.5 KB to about 965.4 KB,
and the connected resting heap from about 1045 KB to about 964–979 KB. As with
the tool subtree, the saving is boot/resting memory for sessions that do not
use every feature, not a reduction in peak once every feature has been opened.

Two harnesses pin it, both run in the PR workflow:

- `bin/tool_ui/verify_tool_ui_lazy.lua` -- none of the modules above are in
  `package.loaded` before `create()` (including after a `close()` with no
  `create()`), all are after, `close()` releases `app/menu_data.lua` again,
  and a second `create()` reloads only that once while reusing the cached UI
  modules.
- `bin/tool_ui/verify_no_extra_msp.lua` -- counts `msp.request` at
  `bus.publish` over three tool cycles through both guarded menus, with 100
  wakeups inside one. It answers every request as a live FC would; without
  that, a guard's `pending` flag hides a broken `attempted` latch and the
  harness cannot go red.

**A measurement trap from that work:** an A/B between two builds captured
under different radio state gives a spectacularly wrong number (−523.5 kB
upstream, of which 463.1 kB was Lua deleted off the card between runs). If
the numbers do not decompose, add a third measurement, and compare
`bmpRamAvail` between runs -- if it differs, the screen state differs and the
comparison is void.

### 10.1 A model switch runs the background task's `init` again

Ethos calls the `init` of a registered task at boot and again on every model
switch, in the same Lua state. Modules, bus subscriptions and caches are all
still there, so `init` must do its one-time work once: `taskInit()` in
`tasks/background.lua` runs `resumeAfterModelSwitch()` on later calls. Loading or
subscribing again there leaks a full set of handlers per switch (see §4).

The settings file is the other cost. Parsing and normalizing it takes about 40% of
the 20000 instructions Ethos allows one callback, more with every saved theme
section, and a connect asks for the settings several times. With a 250-line file a
model switch or a boot ended in `Max instructions count reached`. Therefore
`settings_store.load()` parses the file once and returns a copy, and the background
task reads it in slices with `settings_store.loadStep()`, at boot and after a save.
`bin/model_switch/verify_model_switch.lua` checks both.

### 10.2 Tile icons and page-owned codecs are released with their screen

`app/menu_data.lua` stores each tile's icon as a path, not an
`lcd.loadMask()` handle. `app/menu_container.lua` loads the masks for the
screen it is building (sharing one mask between entries that name the same
file) and lets them go with the next screen's `form.clear()`, so the previous
screen's bitmaps are collectable. Measured on the X20PRO simulator with memory
logs: returning from Flight Tuning used to leave its 12 icon bitmaps (58.8 kB
of bitmap arena) loaded for the rest of the tool session; now the arena
returns to the root screen's baseline. Across every menu the old shape
retained roughly 430 kB of tile bitmaps once all submenus had been visited.

The older hand-built pages (those not using `app/page_runtime.lua`'s
`unloadPackageKeys`) release their page-exclusive codecs from
`package.loaded` in `goBack()`/the cleanup handler the same way. A module
another subsystem already owns is left alone, matching
`app/setup_wizard_ui.lua`'s `notLoaded()` pattern. On the X20PRO simulator,
closing Tune Advisor reduced its post-close retained Lua heap from about
82 kB to 26 kB once its codecs (including the ones the background task loads
lazily) were unloaded.

### 10.3 A suite's task unloads itself when another suite's task runs

Ethos stops calling a task after a switch to a model where it is off, but what
the task loaded stays in the shared heap. After a switch between a Wingflight
model and a Rotorflight model, both tasks' modules were resident: in the X20RS
simulator with the pilot's scripts, Lua went from about 1.25 MB to 1.60 MB.

Each suite's task registers in a table every suite can see,
`package.loaded["ethos.suite.tasks"]`, under its own name (`rfsuite`,
`wfsuite`, `grsuite`), as `{tick, loaded, unload}`. It writes `tick` on every
wakeup and, every 2 s, calls `unload` on any other loaded entry whose `tick`
is more than 10 s old. No suite needs to know which others are installed.

To be able to unload, the task records what it loads. `lib/require.lua`
records each module key loaded while the task's `init` or `wakeup` runs, and
which module loaded it. `lib/bus.lua` records each subscription made then, with
the module that made it. Both check `coroutine.running()`, because Ethos can
run another script's callback in the middle of one. `unload()` then:

- refuses while the suite's app is open (`app.state`), and tries again on the next sweep;
- drops the MSP queue and its own three subscriptions;
- unsubscribes the recorded subscriptions, and clears from `package.loaded` the
  recorded modules, except a module also asked for from outside the task (by
  the app, or a widget) or loaded by one: that one is shared and stays, with
  its subscriptions;
- publishes `task.status {running = false}`.

`lib/bus.lua`, `lib/require.lua` and the settings store are loaded before the
task and are never cleared. On the next wakeup of the unloaded task, after a
switch back, it loads its modules again, as at boot.

In the X20RS simulator (Ethos 26.2.1) with the pilot's scripts, about 10 s after
a switch Lua went from 1.57 MB to 1.28 MB (Wingflight to Rotorflight, the same
as Rotorflight alone) and from 1.72 MB to 1.36 MB the other way, flat over six
switches. `bin/suite_tasks/verify_suite_task_unload.lua` checks staleness,
the app guard, that `package.loaded` and the bus handlers return to their
counts before the task loaded, that shared modules and their subscriptions
stay, and that at least 98% of the heap a reload took is freed (80% of the
first load's: the rest is room that load made in Lua's own string table and
hash parts). Each sweep costs about
80 instructions.

## 11. The C stack is a second budget, and it has exactly one unbounded term

Ported from rotorflight/rotorflight-lua-ethos-suite#2426.

The heap is the budget everyone watches. It is not the only one. Ethos runs
FreeRTOS, and a Lua script runs inside one of those tasks. In the reference Lua
VM every Lua-to-Lua call consumes one C stack level, so a call chain that
grows without bound does not raise a catchable Lua error -- it walks the stack
pointer down past the end of the task's stack array and into whatever the
linker placed below it. On the radio that is `ioMutex`, and the result is a
hardfault caught by the watchdog, not an exception.

That is why the two failure modes have to be kept apart. A heap exhaustion
says *"Lua has used too much RAM, it has been Killed"*. A stack overflow says
nothing at all until the radio resets. Any change that trades one for the other
-- or claims to fix an EM by reducing heap -- has to say which one it measured.

### 11.0 Where the two budgets physically live

From the Ethos linker script and the firmware author, on the X18RS:

| Region | Origin | Size | Holds |
|---|---|---|---|
| ITCMRAM | `0x00000000` | 64 K | **unused** |
| **DTCMRAM** | `0x20000000` | 128 K | **all variables and all stacks** |
| RAM_D1 | `0x24000000` | 512 K | the model allocator (used by the mixer) |
| RAM_D2 | `0x30000000` | 288 K | **the model backup, loaded in case of an EM** |
| RAM_D3 | `0x38000000` | 64 K | peripherals that need BDMA |
| **SDRAM** | `0xD0000000` | 8 MB | **everything else: the Lua heap and the bitmap arena** |

Two consequences that are easy to get wrong:

- **The stack and the Lua heap are in different memories.** The Main task's
  stack is a static array in DTCMRAM; the Lua heap is in SDRAM. Exhausting one
  cannot corrupt the other, and a heap reduction cannot buy stack headroom.
  `system.getMemoryUsage()`'s `mainStackAvailable` is derived as
  `4 * STACK_AVAILABLE_WORDS(mainStack, MAIN_STACK_SIZE)` -- a macro over that
  DTCMRAM array, not a heap figure and not a FreeRTOS call.
- **The Lua heap and the bitmap arena share one 8 MB region.** `luaRamAvailable`
  and `luaBitmapsRamAvailable` are two compile-time maxima carved out of the
  same SDRAM, not two separately reserved pools. They compete: a script that
  grows the Lua heap eats bitmap headroom, and the failure surfaces as a
  *bitmap* error. Treat them as one budget with two views.

An EM is a **designed, survivable recovery**, not a dead radio: the model lives
in RAM_D1 and its backup in RAM_D2, and the backup is loaded on EM. That is also
why a Main-stack overflow is survivable at all -- the corruption hits a mutex in
DTCMRAM, while the model and its backup sit in entirely different regions.

The layout inside DTCMRAM is what makes the failure sharp, though:

```
0x20000000  …  unknown .bss  …  0x20005c14
0x20005c14  audioStack   4 096 B
0x20006c14  audioTaskId       4 B
0x20006c18  ioMutex           4 B   <- first casualty of a downward overflow
0x20006c1c  mainStack    20 480 B   <- grows down, into the three above
0x2000BC1C  …  82 916 B of DTCMRAM above the stack  …
```

A FreeRTOS stack pointer starts at the top of its array and grows downward, so
an exhausted Main task reaches `ioMutex` first. **There is no guard region
between them -- that adjacency is link order, not design** -- and 27 676 B of
DTCMRAM lies below `mainStack`, all of it shared with the program's variables.
A full 20 KB overflow does not corrupt one mutex; it walks into everything the
firmware keeps in that 128 K.

### 11.1 The bound

`lib/bus.lua` is the only channel the system tool, the dashboard widget and the
background task use to talk to each other, and `publish()` invokes its
handlers **synchronously**, inside its own loop. A handler is allowed to
publish again -- two or three levels of that is ordinary. A handler that
publishes to a topic whose handler publishes back to the first one is not
ordinary, and nothing in the bus stopped it.

`MAX_PUBLISH_DEPTH` in `lib/bus.lua` stops it. The limit is deliberately far
above legitimate nesting and far below anything that could threaten a stack:
its job is to make the worst case **finite**, not to be the last level before an
overflow. The real budget is not known -- what
`system.getMemoryUsage().mainStackAvailable` counts is an open question, raised
with the Ethos firmware author in
[rotorflight/rotorflight-lua-ethos-suite#2420](https://github.com/rotorflight/rotorflight-lua-ethos-suite/issues/2420).

The guard **raises**, on purpose. The error unwinds exactly one level, into the
`pcall()` of the publish that invoked the offending handler, so the cycle is
cut, the existing handler-error branch above it reports it, and every
`publish()` still decrements on the way out. A silently dropped publish would
be indistinguishable from a bus that works.

`bus.maxPublishDepth()` publishes the deepest chain actually observed, so the
constant can be set from a measurement later instead of from a judgement.

### 11.2 The extremes, and why not an instantaneous reading

`lib/stack_probe.lua` keeps the **smallest** and **largest** value of
`system.getMemoryUsage().mainStackAvailable` seen since the task started. The
question the radio is being asked is how close it has *ever* come to the edge,
and an instantaneous reading cannot answer that -- it is one moment, and the
interesting moment is the worst one. The maximum sits beside it because a
single fixed call site has a fixed depth: a minimum of 0 next to a maximum of
9 000 says the Main task reached the edge; a maximum that also reads 0 says the
call site itself sits deep.

That still cannot say how deep the call site is, so there is a second channel:
`widgets/dashboard.lua` samples the same field at the top of `paint()`, at most
once a second, and `notePaint()` records it separately. Both channels appear on
the background task's `[bgtask mem]` line (`stackMin=… stackMax=… pubMax=…
paintNow=… paintMin=… paintMax=…`), which prints only with the developer
**memory logs** setting on. The paint sample is gated on the same setting, so
with it off `system.getMemoryUsage()` is never called from `paint()` and
`lib/stack_probe.lua` is never loaded.

It lives in its own small module rather than in `lib/memstats.lua` because
that module is loaded lazily, inside the tool's own lifecycle (see section 10),
and the callers here are the background task and the dashboard, which run from
boot. Routing it through `memstats` would mean loading `memstats` at boot --
permanently retained code for a module that does nothing in most sessions,
which is exactly the cost section 10 removed.

`note()` deliberately ignores a missing or non-numeric field instead of
coercing it. The print lines use `or 0`, and feeding that fallback into a
minimum would pin the reported figure at 0 for the rest of the session -- a
confident-looking number that means only "this firmware did not report the
field". `formatStackFields()` renders that case as `-` instead, and prints the
raw bytes rather than `%.1fKB`, because 0 B and 51 B both round to `0.0KB`.

`bin/stack/verify_stack_bounds.lua` drives the real bus through a handler
cycle and asserts it stops at the guard, not at the VM's own "stack
overflow", and pins the exact rendered fields.

### 11.3 What this does not tell you

Measuring the deepest *publish* nesting is not measuring C stack depth. It
bounds the one recursive term in this suite; it says nothing about the depth of
the dashboard's paint path, which is a plain nested call chain with no cycle
in it. Until the meaning of `mainStackAvailable` is answered, no number from
the Lua side can be converted into bytes of headroom.

## 12. Nothing on a wakeup path builds a table per call

The dashboard wakeup path runs several times a second and `session.update` is
published at up to 20 Hz, so a table rebuilt per call there is the sawtooth in
the `'[bgtask mem] lua='` log rather than a detail. Three allocations on those
paths were measured at 184 B, 136 B and about 1 kB per call (desktop Lua 5.4),
and all three were a lookup table, a result table or a closure rebuilt for
values the file already had at module level:

- a name-to-suffix table rebuilt inside `getSensorStats()`, while the
  `STAT_SUFFIXES` constant above it already held it -- and the two had
  drifted, so the rebuild read a different suffix for `rssi` than
  `recordSensorStat()` wrote (an rssi stat box showed link quality's min/max)
- a `compileTransform()` closure built, called on the next expression and thrown
  away, for the boxes that do not cache their config
- a copy of the subscriber list, made on every `publish()`

Two rules follow, and both are about what the file already demonstrates:

1. **A constant lookup table lives at module level, and in one place only.** Two
   copies of the same mapping will disagree, and the disagreement stays invisible
   until it returns the wrong number to a pilot.
2. **Reuse a result object per key, not one for everything.**
   `getSensorStats()` keeps one table per sensor name and overwrites its fields.
   A single shared table would be cheaper still, but a caller that reads two
   sensors before drawing would see the second one twice. The temperature path
   in the same function already cached its result this way.

For the publish copy, one pooled snapshot per nesting level replaces the
per-publish table, indexed by the `publishDepth` that section 11 already keeps --
so the pool cannot grow past `MAX_PUBLISH_DEPTH` entries and the guard and the
pool share one counter. Two details are load-bearing, and
`bin/allocation_churn/verify_allocation_churn.lua` pins both:

- **each slot is cleared (`snapshot[i] = nil`) as it is read.** Leaving
  handler references in the pooled snapshot would retain closures (and via
  their upvalues, closed `PageRuntime` instances or widget trees) across
  publishes. In PUC-Rio Lua, setting array entries to `nil` does not shrink
  the table's allocated array, so refilling `1..count` on the next publish
  still allocates nothing.
- **the semantics of the copy are preserved exactly.** A handler unsubscribed by
  another handler *during* a publish still gets its turn in that publish and
  none in the next. Tombstoning the slot in the live list instead looks like the
  obvious fix and is not this: it changes that behaviour, and its slots are never
  reclaimed, so the subscriber list only grows -- and page open/close is what
  unsubscribes here.

### 12.1 Measuring this without fooling yourself

`collectgarbage("count")` is the live heap **plus** whatever has not been
collected yet, so a difference between two readings is an allocation figure only
when no collection ran in between. Measured with the pause left alone, the numbers
come out non-monotonic (6 subscribers reported cheaper than 3) because the
collector ran mid-loop. So the harness pins the pause high, keeps a retained
ballast array so the "double the live heap" trigger is out of reach, and asserts
both directions on every run -- the current code under the bound and the removed
code over it. A bound that both sides meet proves nothing, which is why the
removed implementations are carried in the harness rather than only described.

The same trap applies to parse cost. `loadfile()` without running the chunk
measures the parser's transient allocations, not the prototype the radio keeps,
and parsing two revisions of a file in one process shares every interned string
between them, so a parse delta measured that way can fall while the source grows.

---

## 13. A tool open/close cycle retains nothing Lua-side (from rotorflight #2425)

Ported from `rotorflight-lua-ethos-suite` #2425, which reported ~30 kB of Lua
heap retained per tool open/close cycle on an X18RS — open the tool, drill into
the ESC menus, return, close — surviving a forced `collectgarbage("collect")`,
and identified that as the most plausible mechanism behind a "slowly creeping
up" heap across a flying day. A live reference holds it, the issue said, and the
live reference was not found.

`bin/tool_ui/verify_tool_lifecycle_retention.lua` drives that exact cycle
through the real `tool.lua`, `menu_container`, `page_runtime` and an ESC vendor
page, and after every cycle counts:

- the tables and strings actually **reachable from `_G` and `package.loaded`**
  — the sharp check, an exact integer;
- live bus subscribers, `wfsuite.*` entries in `package.loaded`, the
  `field_layout` pool size, the form-widget count, and the post-collect heap as
  a coarse backstop.

**The result is flat on every object count.** Across any number of cycles the
reachable table and string populations are constant to the object, the subscriber
and `package.loaded` populations do not move, and no closure set accumulates. So
the ~30 kB is **not reachable from Lua** — which is the same conclusion §9
already reached for the page-navigation case and §8 records as a trait of Ethos's
own `form` widget system: it retains widget/callback allocations past
`form.clear()` outside Lua's GC reachability graph, and no amount of dropping Lua
references can free a reference Lua does not hold.

Two things make the negative result usable rather than a shrug. First, the
harness is the regression guard: a module-level table that grows per screen
rebuild, or a page handler that stops unsubscribing, turns the flat-from-cycle-2
property red, and `--self-test` proves that by planting the §8 failure mode —
every form widget's options table retained per cycle — and requiring the census
checks to go red. Second, the byte count itself is deliberately *not* the check:
it stays within a small tolerance while the object population is held exactly
constant, because `collectgarbage("count")` is live bytes plus unsettled
allocator state. Count the objects, not the bytes.

### 13.1 Closing the tool releases what the open session loaded

Ported from `rotorflight-lua-ethos-suite` #2911. Until now `close()` released
only `app/menu_data.lua` and two ESC page keys; the rest of the app's UI subtree
(`wfsuite.app.*`) and the libraries the open session loaded stayed in
`package.loaded` until the script was reloaded.

`app/tool.lua` now runs the capture from `lib/require.lua` and `lib/bus.lua`
while the tool is open. `lib/require.lua` and `lib/bus.lua` accept more than one
capture: the background task's stays coroutine-scoped, and the tool adds an
all-coroutines entry for its whole open session. A coroutine-scoped capture for
the current coroutine takes priority over any all-coroutines entry, so a task
callback that Ethos paused while the tool opened keeps its own ownership when
it resumes. On `close()` the tool:

- runs the page cleanup handler first, while the capture is still on, so
  modules its cleanup loads stay eligible for release; it is called under
  `pcall`, and any error is re-raised only after the rest of teardown;
- clears navigation and the event/wakeup/paint handlers;
- turns the all-coroutines capture off before publishing
  `app.state {running=false}` or unsubscribing anything, so handlers reacting
  to the close cannot enter the closing capture and `unsubscribe()` cannot edit
  the capture list while it is being released;
- publishes `app.state {running=false}` under `pcall` (a failed publish is saved
  as the teardown error instead of skipping the release below) and unsubscribes
  the subscriptions made during the session, except a shared module's own
  subscription (the same
  `isShared()` rule as §10.3) and a kept module's subscription; a handler whose
  subscription is kept has its require/bus capture context detached
  (`bus.detachCapture`), because the session's lists are reused in place by the
  next open (`unloadTask()` does the same at the end of its unload);
- clears its local references (`nav`, `menuContainer`, the guards, `memstats`,
  the menu tables) before collecting;
- removes every `wfsuite.app.*` module except `wfsuite.app.tool` and
  `wfsuite.lib.esc_current_limit`, and `wfsuite.app.field_layout` from Ethos
  26.2.2 on (kept before that or when the version cannot be read), and every
  captured `lib.*` module the task or dashboard did not ask for
  (`lib/require.lua` marks those shared); a shared key keeps its bookkeeping
  (`shared`, `loadedOwner`, `loadedBy`) so a later task unload cannot drop it;
  `esc_current_limit` is kept because
  `pendingLimit` waits for the session's next `session.update` to carry the MCU
  ID, and unloading it with its subscription would lose that figure (#2355);
- collects, and leaves `field_layout`'s pool in place before Ethos 26.2.2.

`field_layout` is kept on Ethos before 26.2.2: its accessor pool is bounded by
field shape, and evicting it per close is exactly the §8a regression (fresh
closure sets per visit while retained Ethos widgets still hold the old ones).
From 26.2.2 on it is released when the tool closes (§8a). The
in-`close()` collect cannot free the modules until Ethos releases the form
callbacks it still holds for the tool being torn down, so the `app.close (end)`
line can read higher than the true post-close floor; a collect after the tool
has left the screen shows the released heap. Ethos also calls the tool's
`close()` on a model switch, so a switch gets the same cleanup.

Two rules follow from the session capture. Breaking either one leaves two live
copies of a stateful module, which `lib/require.lua` explains must never happen:

- **Clear every lazy local in `close()`.** A module that `app/tool.lua` loads on
  first use into one of its own locals must be set to `nil` in `close()` with
  the others. Otherwise `close()` drops it from `package.loaded` while the tool
  keeps it, and the next session runs on that old copy while every other caller
  loads a new one. `settingsStore` is one: `ensureSettingsStore()` loads it
  lazily, so when the suite's task is unloaded (§10.3) and no dashboard widget has
  loaded it, the open session is the first to load it.
- **A handler's work belongs to the subsystem that registered it.** A bus
  handler runs inside whichever callback published, but `lib/bus.lua` records
  the require and bus capture lists active when the handler subscribed and
  re-enters them while it runs. Those handler contexts are keyed by the running
  coroutine and protected around setup/handler/restore, so an Ethos pause inside
  a handler cannot hand that owner to another callback and an error cannot leave
  it stuck. Detaching a capture invalidates its context token, so a wrapper that
  saved an owner before teardown cannot restore the retired list afterwards.
  `publish()` runs its depth increment, max-depth update and handler
  loop under one `pcall`, restoring the depth and context afterwards. A task
  handler invoked by a tool page's publish
  therefore loads into the task's captured list, marks a tool-loaded module
  shared instead of letting `close()` take it away, and registers its own
  subscriptions with the task. Widget handlers (dashboard and ActiveLook)
  subscribe with the explicit `uncaptured = true` argument: they are outside
  every capture, so `close()` neither records nor unsubscribes them, and their
  loads are not attributed to the open tool. Creating the ActiveLook widget and
  the dashboard's wakeup priming run under `requireCapture.withoutCapture()` for
  the same reason; it suspends both the require and the bus capture context.
  A widget's `settings.update` handler does synchronous work before returning
  rather than only recording state for the next `wakeup()`: the dashboard
  handler clones the snapshot, clears toolbar rects, calls `loadModelDashboard()`
  (for a connected widget that loads the model preferences file and may save
  defaults or migrations) and requests a theme reload; the ActiveLook handler
  recomputes its settings and alert limits, reconfigures alerts and resets its
  runtime/display.

The measurements and the full-page-tour result are in the upstream PR and the
rotorflight section of this document; this suite carries the same shared
tool/page machinery under the `wfsuite.` namespace.

### 13.2 The dashboard is freed while the tool is open (#2973)

§13.1 is about what the tool itself leaves behind. The dashboard is the other
half of the scene in #2965: with a tool open it only paused, and its theme,
`engine.lua`, `context.lua` and the objects stayed loaded under the tool.

- **When.** `app/tool.lua` publishes `tool.opening` at the start of `create()`,
  before `captureAppOn()` and before `createSession()`. Every way into the tool
  goes through `create()`: the toolbar, the system menu and an Ethos tile. The
  dashboard's handler is subscribed `uncaptured`, and the event comes before the
  tool's capture is on, so nothing it does is attributed to the tool.
- **Order.** The handler first marks every open dashboard widget for a rebuild
  (`markForRebuild()`: not warm, splash on, prewarm reset), then frees
  (`releaseDashboardModules()`). If Ethos's instruction limit cuts the release
  short, the widget still rebuilds behind the splash. The handler costs about
  2,200 instructions; `create()` including it about 12,800 of 20,000 (desktop).
- **What is freed.** `clearThemeCache()`, the references to the context and the
  engine, and every `package.loaded` key that contains `widgets.dashboard.`,
  each followed by `require_capture.forget()` as in §13.1. The key is searched,
  not matched at its start: theme modules load through `SCRIPTS:/` paths, so
  their keys read `wfsuite.SCRIPTS:.wfsuite.widgets.dashboard.themes.<t>.common`.
  Dropping only the keys frees nothing (measured: 0.4 kB); the memory is held by
  the widget's own references, so both have to go.
- **Rebuild.** After the tool closes, `wakeup()` runs `warmDashboardStep()` one
  cold load per tick, in the order of `missingWarmStage()`: context, engine,
  theme, state. Until the first frame, `paint()` draws the splash from
  `widgets/dashboard/splash.lua`. That module and its logo bitmap are loaded
  only while the splash shows and are dropped after the first frame, when a
  tool opens and in `close()`.
- **State that must survive** lives on the widget, not in a module that is
  released: the last flight time and total flight time (`flightTimeLast`,
  `totalFlightLast`) were module-level values in `objects/time/flight.lua` and
  `total.lua`, which a release reset to zero.
- **Measured** (desktop Lua 5.4.6, `bin/heap_budget`): the tool over the
  dashboard 1248.1 to 977.2 kB.

---

## Quick reference

| Symptom | Likely cause | Fix |
|---|---|---|
| Lua RAM grows after a switch between a Rotorflight and a Wingflight or Gripora model | The task of the model before stays loaded until the other suite's task finds it stale | Wait 10 s, `[bgtask] unloaded` in the log; a module still kept is used outside the task (§10.3) |
| Considering deferring/proxying a top-level subsystem's registration to save startup RAM | Already tried and reverted -- measured worse retained-RAM growth | Don't, without new on-device evidence (§1) |
| A rarely opened page or tool pulls a big UI subtree in at boot | Modules required at module scope, retained for the session by the `requireModule` cache | Load at the point of use via `ensureX()`; nil-check, don't ensure, in `close()` (§10) |
| Radio resets or EMs with no "Lua has used too much RAM" message | C stack exhaustion, not heap -- e.g. a bus handler cycle | Check `stackMin`/`paintMin`/`pubMax` on the memory log line; `bus.publish` stops cycles at `MAX_PUBLISH_DEPTH` (§11) |
| An A/B between two builds gives an implausibly large delta | The runs had different radio state | Add a third measurement; compare `bmpRamAvail` first (§10) |
| RAM climbs on every visit to the same page | Module reloaded fresh via `loadfile()`, rebuilding module-level tables | Self-cache (§3) |
| RAM climbs *and* stale/duplicate event behavior appears over time | Module subscribes to the bus at load time, never cached | Self-cache (§3/§4) — non-negotiable |
| A page's own live-data callback keeps firing after leaving the page | Page subscribed in open(), never unsubscribed in close() | Pair subscribe/unsubscribe (§5) |
| A long-lived cache table keeps growing across the whole session | Cache never cleared, or cleared by reassignment while something else still holds the old table | Clear in place (§7) |
| A cache class grows across the whole session although a `clearCaches`-style option exists for it | The option is gated and no call site ever requests it -- a silent failure by construction | Request the option at the lifecycle call site, and bound the cache if its key space is open-ended (§7) |
| RAM grows on menu/page rebuild despite everything above being clean | Likely Ethos's own `form` widget retention (§9) | Don't force `collectgarbage()` — it won't help; this needs a different kind of fix (or may be a platform limit) |
| A tool open/close cycle seems to retain memory, and a forced collect cannot claw it back | Measured: no Lua object is retained; the ~30 kB is Ethos `form` retention, not a Lua reference | `bin/tool_ui/verify_tool_lifecycle_retention.lua` counts reachable objects — flat means it is the platform (§13) |
| Closing the tool leaves its UI modules, page runtime or codecs in `package.loaded` | The open session loaded them and nothing released them | `app/tool.lua` captures and unloads the session in `close()` (§13.1); `field_layout` stays for its shared pool before Ethos 26.2.2 (§8a) |
| A widget or task keeps a module that a later tool session loads again (two copies, split state) | The session capture counted it as the tool's: a widget subscription was recorded during the open tool, or a lazy `app/tool.lua` local was not cleared in `close()` | Register widget handlers with `bus.subscribe(..., true)` (uncaptured), and set every lazy tool local to `nil` in `close()` (§13.1) |
| The heap peaks past Ethos's limit before the collector starts reclaiming | The pause is 200, so a cycle only begins at twice the live heap (§9.1) | `main.lua` sets it to 120 and prints what it applied — judge it by the peak `lua=` (§9.4) |
| The collector is running flat out on a radio | `collectgarbage("setpause")` was called without a value, which sets the pause to **0** (§9.2) | Print the applied value; never read it back — the setter returns the previous one |
| Lowering the pause did not reduce memory use | It moves the collector's onset earlier; it does not allocate less (§9.3) | Reduce the churn itself (§12) — the two are complementary, not alternatives |
| `lua=` in the background log sawtooths while the dashboard is up | A table, result object or closure rebuilt per call on a wakeup or publish path | Module-level constant, per-key result object, pooled iteration copy (§12) |
| Heap grows *and* a stat box shows another sensor's numbers | Two copies of the same name-to-suffix mapping, disagreeing | One mapping, at module level (§12) |
| An allocation measurement comes out smaller than the code change should allow | The collector ran inside the measurement window | Pin the pause, add ballast, assert the removed code over the bound too (§12.1) |
