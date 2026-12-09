# CLAUDE.md

This file provides guidance to Claude Code (claude.ai/code) when working with code in this repository.

@AGENTS.md

`AGENTS.md` (imported above) is the canonical workspace guide: scope, Forever load gate, git workflow, encoding, shared pitfalls and patterns. Each addon also has its own `<Addon>/AGENTS.md` with addon-specific rules and "Do not" lists. Claude Code does not load those automatically, so **read the addon's `AGENTS.md` before editing that addon**. When a rule changes, update `AGENTS.md`, not this file.

## Commands

No build step: WoW loads the `.lua`/`.toc` files directly. Testing in-game means `/reload` in the WoW Forever client.

Offline tests (plain Lua; CI uses `lua5.4`), run from the repo root:

```bash
lua tests/toast_logic_test.lua   # PandiaQuestMarkers/ToastLogic.lua
lua tests/quest_logic_test.lua   # PandiaQuestMarkers/QuestLogic.lua
lua tests/custom_npcs_test.lua   # PandiaQuestMarkers/CustomLogic.lua
lua tests/quest_links_test.lua   # PandiaQuestLinks/LinkLogic.lua
lua tests/chat_history_test.lua  # PandiaChat/HistoryCodec.lua
lua tests/lava_logic_test.lua    # PandiaLavaJump/LavaLogic.lua
lua tests/plate_slots_test.lua   # PandiaPlateSlots.lua nameplate slot layout
lua tests/smoke_test.lua -v      # all addons against tests/wow_mock.lua
python3 tools/lint.py            # needs: pip install lupa
```

Each test file is a standalone script with a `check(name, got, want)` helper. It prints `ok` or `N failed` and exits 1 on failure. There is no runner and no per-test selection: run the file. Tests `dofile` the module relative to the script path and stub WoW globals such as `issecretvalue` themselves.

`tools/lint.py` is the CI linter (compile, accidental globals, use-before-declare locals, shared files identical, encoding). `.luacheckrc` is there for editors; CI does not run luacheck.

## Repo layout that is easy to miss

- **The repo root is the WoW `Interface\AddOns` folder.** `.gitignore` ignores everything (`/*`) and whitelists only Pandia paths. A new top-level file or folder must get a `!/...` line in `.gitignore` or it will silently stay untracked. Other folders in the working tree are third-party addons (see Scope in `AGENTS.md`).
- **`Launcher.lua` and `PandiaKit.lua` are byte-identical in all five addons** (keyed by `...` addon name into `PandiaLauncher[ADDON]` / `PandiaKit[ADDON]`). Change all five copies together; `tools/lint.py` fails otherwise.
- **Load order is the `.toc` file list.** `Locales.lua` must load before `Launcher.lua` (the launcher reads `_G[ADDON .. "Locale"]`), and `PandiaKit.lua` (plus `PandiaPlateSlots.lua` in Nameplates and Quest Markers) before the addon's own files. In Quest Markers, `ToastLogic.lua`, `QuestLogic.lua` and `CustomLogic.lua` load before `PandiaQuestMarkers.lua`, then `Toast.lua`, `Options.lua`, `CustomNpcs.lua` (they share the addon namespace `ns` from `...`).
- **Pure logic goes in WoW-API-free modules** (`PandiaQuestMarkers/ToastLogic.lua`, `QuestLogic.lua`, `CustomLogic.lua`, `PandiaQuestLinks/LinkLogic.lua`, `PandiaChat/HistoryCodec.lua`, `PandiaLavaJump/LavaLogic.lua`) exposed as globals so the offline tests can `dofile` them. New testable logic should follow that split.
- **Cross-addon coupling:** Quest Markers and Nameplates share `plate.PandiaSlots` (and `plate.PandiaQuestMark`) through `PandiaPlateSlots.lua`, which only those two ship (byte-identical). It defines the versioned global `PandiaPlateSlots` (`Set` / `Clear` / `Layout`): the newest loaded copy wins and upgrades the table in place, so **bump `VERSION` in that file whenever it changes**. Each slot carries its own stacking order (`Set(..., order)`: pips 10, threat 20, target 30, progress 40), so an older copy still stacks a newer element; slots from 1.0.8 copies (no order) fall back to their old places.
- SavedVariables are declared in each `.toc` (`Pandia*DB`; Chat also has per-character `PandiaChatHistoryDB`).

## Releases

Per-addon `.pkgmeta` (excludes `AGENTS.md`) and `CHANGELOG.md`. Bump `## Version:` in the `.toc` and the matching `CHANGELOG.md` in a PR; after merge, a `v*` tag on `main` triggers `.github/workflows/release.yml`, which stages each addon as its own git root and packages it with BigWigs packager (`-g forever`) for CurseForge and the GitHub Release. Details in `docs/CURSEFORGE.md`.
