# WoW Forever AddOns workspace

This folder is `_forever_\Interface\AddOns` (WoW Forever, toc `16001`, product flavor `wowf`). Git repo: [davitosan/Pandia](https://github.com/davitosan/Pandia), default branch `main`.

Each addon has its own `AGENTS.md` with addon-specific notes: [PandiaChat](PandiaChat/AGENTS.md), [PandiaLavaJump](PandiaLavaJump/AGENTS.md), [PandiaNameplates](PandiaNameplates/AGENTS.md), [PandiaQuestLinks](PandiaQuestLinks/AGENTS.md), [PandiaQuestMarkers](PandiaQuestMarkers/AGENTS.md). Read it before editing that addon.

## Scope

- The folder is the live WoW AddOns folder, so most of it is third-party addons. `.gitignore` ignores everything and whitelists the Pandia paths; a new top-level file or folder needs a `!/...` line there or it stays untracked.
- Third-party addons (`Auctionator`, `BugSack`, `!BugGrabber`, `Wowhead_*`, …) are fine to read and debug, but leave them unedited: their updates overwrite local edits. Do not copy or reimplement their code.
- Leave Blizzard_* UI alone unless asked.

## Forever load gate

Every Pandia `.toc` starts with:

```
## Interface: 16001
## AllowLoadGameType: forever
## ExcludeLoadGameType: standard, classic
```

`ExcludeLoadGameType` keeps clients that do not know `forever` from loading the addon anyway. Forever uses the Mainline UI family, not Classic Era.

## Git

Every change ships on a branch (`fix/…`, `feat/…`, `chore/…`) from an up-to-date `main`, as a pull request to `main`. Open the PR without being asked. The user merges PRs; never merge one yourself, and never force-push `main`. Leave unrelated local work out of the PR.

## Forever pitfalls

- Protected calls (`Show`/`Hide`/`SetParent`/`SetPoint`/`SetAttribute` on secure frames, `Settings.OpenToCategory`) fail or taint in combat. Check `InCombatLockdown()`, and block opening options in combat.
- Forever has modern combat restrictions: secret values, and no combat log for addons. Do not assume Classic-era APIs or unrestricted combat data.
- Never compare, index, stringify or do math on a value that may be secret (`issecretvalue`). Pass it straight to the API that displays it, inside a `pcall`.
- `UnitGUID(nil)` errors, so guard unit tokens.
- StaticPopup fields are `EditBox` (capital E), not `editBox`.
- Settings categories are opened by numeric ID (`category:GetID()`), not by name.
- Save `.lua` / `.toc` as UTF-8 without BOM; UTF-16 makes the client fail with `unexpected symbol near '-'`.

## Shared patterns

- `Launcher.lua` and `PandiaKit.lua` are shared by all five addons, `PandiaPlateSlots.lua` by Nameplates and Quest Markers; lint fails if the copies differ. `PandiaPlateSlots` is a versioned global where the newest loaded copy wins, so bump its `VERSION` whenever the file changes, or an older copy in the other addon keeps running.
- Load order is the `.toc` file list. `Locales.lua` must load before `Launcher.lua`, which reads `_G[ADDON .. "Locale"]`.
- Pure logic lives in WoW-API-free modules (`*Logic.lua`, `HistoryCodec.lua`) exposed as globals so the offline tests can load them. New testable logic should follow that split.
- Use `Kit.SafeCall` around whole handlers and `pcall` around single secret-prone calls: `SafeCall` silences only errors that mention "secret", so real bugs still reach BugSack.
- Hot paths: throttle before doing work, create no tables or closures per tick, and remember what was applied to a frame so repeats skip `SetFont`/`SetPoint`/`SetAttribute`. The smoke test checks API call budgets.
- Options are custom canvases (`Settings.RegisterCanvasLayoutCategory`), because Settings controls taint. Register them with `C_Timer.After(0, …)` off `ADDON_LOADED`.
- Options layout (all but Chat): a short parent page naming the pages, one subcategory per feature opening with `Kit.AddSectionHeader`, the launcher's Minimap page last. Rows are 34px with a label column as wide as the widest localized label. The addon compartment opens the first feature page.
- No slash commands; everything is in the options UI.

## Releases

Bump `## Version:` in every `.toc` and each `CHANGELOG.md` in a PR; a `v*` tag on `main` after merge runs `.github/workflows/release.yml`. Details: [docs/CURSEFORGE.md](docs/CURSEFORGE.md).
