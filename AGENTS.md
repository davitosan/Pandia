# WoW Forever AddOns workspace

This folder is `_forever_\Interface\AddOns` (WoW Forever / toc `16001`, product flavor `wowf`).

Git repo: [davitosan/Pandia](https://github.com/davitosan/Pandia) (`origin`), default branch `main`. `.gitignore` tracks only Pandia addons + docs — third-party AddOns stay untracked.

**Progressive disclosure:** this file is workspace-wide. When editing a specific addon, also read that addon's `AGENTS.md`.

| Addon | Agent notes |
|-------|-------------|
| [PandiaChat](PandiaChat/) | [PandiaChat/AGENTS.md](PandiaChat/AGENTS.md) |
| [PandiaLavaJump](PandiaLavaJump/) | [PandiaLavaJump/AGENTS.md](PandiaLavaJump/AGENTS.md) |
| [PandiaNameplates](PandiaNameplates/) | [PandiaNameplates/AGENTS.md](PandiaNameplates/AGENTS.md) |
| [PandiaQuestLinks](PandiaQuestLinks/) | [PandiaQuestLinks/AGENTS.md](PandiaQuestLinks/AGENTS.md) |
| [PandiaQuestMarkers](PandiaQuestMarkers/) | [PandiaQuestMarkers/AGENTS.md](PandiaQuestMarkers/AGENTS.md) |

## Scope

- Prefer editing **our** addons (table above).
- Treat other addons as third-party (`ForeverLootSparkles`, `Auctionator`, `BugSack`, `!BugGrabber`, Wowhead_*): read/debug OK; avoid drive-by refactors. Updates overwrite local edits.
- Do **not** edit Blizzard_* UI unless explicitly asked.
- Do **not** use third-party addon trees (especially `Auctionator`) as a basis to reimplement or copy their code.

## Forever load gate

Prefer toc lines:

```
## Interface: 16001
## AllowLoadGameType: forever
## ExcludeLoadGameType: standard, classic
```

`ExcludeLoadGameType` is required so clients that do not know `forever` do not load the addon anyway. Prefer that over a bare `Interface` line or relying only on a `_Forever.toc` suffix.

Forever uses the Mainline UI family (not Classic Era).

## Git workflow

Every code/doc change ships through a branch and a pull request — never commit straight to `main`.

1. Start from an up-to-date `main` (`git fetch` + `git checkout main` + `git pull`).
2. Create a focused branch (`fix/…`, `feat/…`, `chore/…`).
3. Make the change; keep the PR to one logical unit when practical.
4. Commit on that branch (clear message; UTF-8 sources only).
5. Push the branch and open a PR targeting `main` (`gh pr create`).
6. **Never merge pull requests** (the user merges). Do not force-push `main`.

Shell tip: if `git` / `gh` are missing from PATH, use `C:\Program Files\Git\cmd` and GitHub CLI paths.

Unrelated local WIP: leave it unstaged or on its own branch — do not fold it into an unrelated PR.

## Encoding (critical)

- Save all `.lua` / `.toc` as **UTF-8 without BOM** (never UTF-16). UTF-16 causes `unexpected symbol near '-'`.

## Shared Forever pitfalls

- Protected calls (`Show`/`Hide`/`SetParent`, `Settings.OpenToCategory` / `OpenSettingsPanel`) fail or taint in combat — use `InCombatLockdown()` and prefer non-Settings UI when opening options.
- Forever inherits modern combat restrictions (secret values, limited combat-log visibility). Do not assume Classic-era addon APIs or unrestricted combat data.
- `UnitGUID(nil)` errors — always guard unit tokens.
- StaticPopup fields are `EditBox` (capital E), not legacy `editBox`.
- Settings categories need numeric IDs (`category:GetID()`), not display-name strings.
- Install path is `_forever_\Interface\AddOns` only — not `_classic_era_`, `_retail_`, or leftover `_classic_beta_`.

## Shared addon patterns

- Locales: `Locales.lua` → `Pandia*Locale`; `enUS` fallback.
- Shared helpers: `PandiaKit.lua` (`PandiaKit[ADDON]`: `CopyDefaults`, `IsSecret`, `HasWowDropdown`, `SafeCall`, `AddSectionHeader`). Byte-identical in every addon, like `Launcher.lua`; CI fails if copies differ.
- Nameplate slot layout: `PandiaPlateSlots.lua`, shipped only by Nameplates and Quest Markers (byte-identical, CI-checked). Versioned global `PandiaPlateSlots` (`Set` / `Clear` / `Layout`), newest loaded copy wins; bump its `VERSION` on every change. Each slot passes its own stacking order.
- Wrap secret-prone calls in `pcall`, but use `Kit.SafeCall` around whole handlers so real bugs still reach BugSack (errors mentioning "secret" stay silent).
- Hot paths: no per-frame API calls (throttle first, then work), no tables/closures created per tick, and remember what was applied to a frame so repeats skip `SetFont`/`SetPoint`/`SetAttribute`.
- Options: custom canvas via `Settings.RegisterCanvasLayoutCategory` (avoids Settings control taint); register with `C_Timer.After(0, …)` off `ADDON_LOADED`.
- Options layout (Nameplates, Quest Markers, Quest Links, Lava Jump): a short parent page (a blurb naming the pages), then one canvas subcategory per feature, each opening with `Kit.AddSectionHeader` named like the page; the launcher's Minimap page is last. Rows are 34px tall with the label column as wide as the widest localized label. The compartment opens the first feature page. `tests/smoke_test.lua` checks each addon's page order.
- Minimap options: `Launcher.lua` registers a **Minimap** subcategory under each addon's category (`RegisterSubcategory`).
- Addon compartment → `Pandia*_OnAddonCompartmentClick` → open category by `GetID()`; block in combat.
- No slash commands in these addons (options UI only).

## CurseForge

Release packaging and author checklist: [docs/CURSEFORGE.md](docs/CURSEFORGE.md). Tag `v*` runs `.github/workflows/release.yml` (Forever zips on the GitHub Release).

## Tests

Offline, no WoW client. CI job **tests / toast-logic** runs:

- `lua tests/toast_logic_test.lua` — toast width, centering, sticky rows, icon reservation
- `lua tests/quest_logic_test.lua` — tooltip work state and hostile vs friendly mark decision
- `lua tests/custom_npcs_test.lua` — custom NPC IDs from GUIDs, typed IDs / Wowhead links, list sorting, tracked-NPC decision
- `lua tests/quest_links_test.lua` — status text placement after quest links (with/without `|r`)
- `lua tests/plate_slots_test.lua` — nameplate slot layout (target, pips, threat, progress): every position combination stays clear
- `lua tests/lava_logic_test.lua` — lava jump timing: hit sync, learned tick length, ping-shifted jump window, dodge/hit grading, session end
- `lua tests/chat_history_test.lua` — history escape/serialize round trip, V1 blobs, trimming
- `lua tests/smoke_test.lua` — loads all five addons against `tests/wow_mock.lua`, fires login/nameplate/quest/combat events and frame ticks, pokes every options checkbox/slider, and checks behaviour plus API call budgets (`-v` prints call counts). A mock, not the client: still `/reload` in game.

CI job **tests / lint** runs `python tools/lint.py` (needs `pip install lupa`): compile check, accidental globals, locals read before their declaration, shared files identical, UTF-8 without BOM.
