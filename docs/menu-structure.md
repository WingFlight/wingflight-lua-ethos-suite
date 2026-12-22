# Menu structure

The menu source of truth is [`app/menu_data.lua`](../src/wfsuite/app/menu_data.lua),
loaded lazily by `app/tool.lua` on first open.
`ROOT_ENTRIES` defines the root tiles and `MENUS` defines named submenus.
The [page index](pages/README.md) lists all reachable leaf pages and their conditions;
each page document contains its full breadcrumb.

A leaf entry has `title`, `icon` and `script="app/pages/<page>.lua"`.
A submenu entry uses `menuId="<MENUS key>"` instead of `script`.
Edit these Lua tables directly. Link directly to a page when a submenu would
contain only one entry. `bin/menu/` is obsolete tooling for the removed
`app/modules/manifest.lua` architecture and must not be used for this menu.

`app/menu_container.lua` loads pages and applies navigation guards. A running
background task is required; entries marked `offline = true` may be opened without
an FC connection. The ESC protocol guards add feature-specific checks.
`visibleWhen` controls visibility, including developer tools. `minLevel` (2
Intermediate, 3 Advanced) hides an entry below the pilot's user level, chosen on the
Info page and in Settings > General; an entry without it shows at Beginner. A
submenu whose entries all need a level carries that level itself. Do not assume every
page is locked while armed: verify each page and its shared runtime separately.

After adding, moving or removing a page, run the documentation scaffold/index tools
and review breadcrumbs in existing documents. Scaffolding preserves authored text;
it does not silently rewrite an existing page after a menu move.
