# NppSnippets in-app probe — run record

Ran 2026-12-25 by the orchestrator: **RESULT: ALL PASS (20/20)** in
`/tmp/claude-502/cs-probe/sn-probe.log` (first run 18/19 — the one FAIL was
a frozen-expectation typo: the Templates library has 9 snippets, not 8).

## Setup

1. App fully quit; live plugins dir holds only `Config`.
2. `cmake --install build` (dylib + `resources/Template.sqlite` + icon pair).
3. Probe: `probe/SnProbe.dylib` → `plugins/SnProbe/SnProbe.dylib`
   (compile line in SnProbe.mm header).
4. Fresh first-run state: remove `plugins/Config/NppSnippets.sqlite` and
   `plugins/Config/NppSnippets.ini`; clear `/tmp/claude-502/cs-probe/sn-*`.
5. Launch with a KEEPER tab: `open -a "Nextpad++" <keeper>`; wait ~15 s for
   `sn-probe-done`.

## What it proves

- First use copies resources/Template.sqlite → Config/NppSnippets.sqlite;
  panel auto-shows at NPPN_READY (ini `Show` default).
- HTML buffer: combo lists 11 libraries, template LangLastUsed(8) selects
  "HTML Tags", 59 snippets listed; list follows the editor background color.
- Filter "Anchor" → exactly the 2 matching rows; clearing restores 59.
- Insert "Anchor - Text" around the selection: `<a href="#">hello</a>`,
  selection restored to [12..17], whole insert is ONE undo action.
- Templates → "HTML" (NewDocument=1, lang 8): lands in a fresh buffer with
  the doctype content and GETCURRENTLANGTYPE == 8 (1.1.5 host).
- Plugins ▸ (plugin) ▸ Snippets toggles the panel hidden.

## Cleanup (done)

Removed `plugins/SnProbe/`, seeded/created Config files, `/tmp` fixtures;
plugin parked in `plugins-parked-20261225/`.

## Manual checks for the visual pass

Context menus (right-click list = snippet menu incl. Add from
selection/clipboard, move up/down on a non-alphabetic library; right-click
library popup = library menu), the five dialogs (Edit Snippet with
Replace-selection label swap + language combo, Edit Library, Edit Languages
checkbox list, Import/Export via open/save panels, Options incl. DB path
browse), About box, dark theme.
