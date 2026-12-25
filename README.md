# NppSnippets for Nextpad++ (macOS)

Code snippets plugin: a docked panel with per-language snippet libraries
stored in a SQLite database. Double-click (or press Return on) a snippet to
insert it at the caret; snippets can wrap the current selection
(before/after parts), replace it, or open a new document with a chosen
language. Libraries are created, edited, imported and exported from the
panel's context menus.

macOS port of [NppSnippets](https://www.fesevur.com/nppsnippets) by
Frank Fesevur. License: GPL-2.0 (see LICENSE.md).
macOS Port Author: Andrew Letov.

## Layout

- `src/Snippets.*`, `src/Library.*`, `src/SnippetsDB.*`, `src/Options.*` —
  vendored engine, verbatim from upstream, compiled behind
  `src/compat/windows.h` (WCHAR = wchar_t, UTF-8 conversions, INI profile
  emulation).
- `src/SqliteDB.cpp` — vendored with the UTF-16 SQLite entry points swapped
  for the UTF-8 ones at the boundary (macOS wchar_t is UTF-32).
- `src/DlgConsole.mm` — the docked panel (NSPopUpButton library combo,
  filter field, snippet NSTableView, right-click context menus).
- `src/SnippetsDialogs.mm` — Edit Snippet / Edit Library / Edit Languages /
  Import Library / Options / About as programmatic AppKit modal panels.
- `resources/Template.sqlite` — upstream starter database, copied to
  `plugins/Config/NppSnippets.sqlite` on first use.

## Behavior notes (vs. Windows)

- The language of a "new document" snippet is applied through
  NPPM_SETCURRENTLANGTYPE (host 1.1.5+); on earlier hosts the new document
  keeps the default language.
- The Edit Languages list skips language ids this host has no name for.
- The Options dialog's restart note fires on a change of the toolbar-icon
  checkbox (upstream compares the indent checkbox — an evident slip).
- The panel's show state is restored from the plugin's own `Show` ini key
  at startup, exactly like Windows (no host panel-restore metadata, which
  would double-toggle against it).

## Build

```sh
cmake -B build -DCMAKE_BUILD_TYPE=Release
cmake --build build -j8
cmake --install build
```
