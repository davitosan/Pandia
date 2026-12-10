# Pandia Quest Markers

Read [../AGENTS.md](../AGENTS.md) first (workspace rules). This file is Quest Markers-only.

## Purpose

Raid-target-style icons on quest-related nameplates; optional detect sound; click-to-mark toast that sets marks with a secure `/tm !N` macro (addons cannot call `SetRaidTarget` on Forever).

## Key files

- `PandiaQuestMarkers.toc` — load `Locales.lua`, then `ToastLogic.lua`, `QuestLogic.lua`, `CustomLogic.lua`, then `PandiaQuestMarkers.lua`, `Toast.lua`, `Options.lua`, `CustomNpcs.lua`
- `ToastLogic.lua` — pure layout, sticky, and icon-reservation helpers (`PandiaQuestMarkersToastLogic`); no WoW API; covered by `../tests/toast_logic_test.lua`
- `QuestLogic.lua` — pure tooltip work state + hostile/friendly/tap-denied mark decision (`PandiaQuestMarkersQuestLogic`); covered by `../tests/quest_logic_test.lua`
- `CustomLogic.lua` — pure custom-NPC helpers (`PandiaQuestMarkersCustomLogic`): NPC ID from GUID, typed ID / Wowhead link parsing, list add/sort, folding a tracked NPC into a decision; covered by `../tests/custom_npcs_test.lua`
- `CustomNpcs.lua` — custom NPC add/remove, unit right-click menu entry (`Menu.ModifyMenu`), "Custom NPCs" options subpage
- `PandiaQuestMarkers.lua` — marking state, quest decisions, plate icons, scanning, events (exports helpers on `ns`)
- `Toast.lua` — click-to-mark toast (secure rows, shells)
- `Options.lua` — options pages: a parent page (blurb), then Marking, Nameplate progress, Sound; `CustomNpcs.lua` adds Custom NPCs and the launcher adds Minimap last. The compartment opens Marking
- `Locales.lua` → `PandiaQuestMarkersLocale`

## Quest / tooltip logic

- Related: `C_QuestLog.UnitIsRelatedToActiveQuest`.
- Hostiles: mark only when tooltip shows **incomplete** work (`C_TooltipInfo.GetUnit` + quest line types).
- `UnitIsTapDenied`: when option **Skip mobs tagged by others** is on (default), skip (and drop) mobs tagged by someone outside the group; free or group-tagged stay eligible. Re-check on `UNIT_FACTION`.
- Debug chat output has no option (removed from the UI). To turn it on for troubleshooting, set `["debug"] = true` in `WTF/Account/<account>/SavedVariables/PandiaQuestMarkers.lua` with the game closed.
- Secret/missing tooltip → `uncertain`: **hold** existing marks and sound-only detects; do not `ForgetGUID` (that re-arms detect sound).
- Context off (Solo / Group / Raid / PvP checkbox, or the current instance does not match): hide quest icons and quest toast rows. Turning the context back on scans again. Tracked custom NPCs ignore the context (see Custom NPCs).
- World objects: `TooltipDataProcessor` post-call, plus `GetWorldCursor` on mouseover and the 0.4s scan. Do not poll the cursor from `OnUpdate`. Wrap handlers in `pcall`.
- No `COMBAT_LOG_EVENT_UNFILTERED` — free icons via dead unit / nameplate removed.
- Plate progress (`plate.PandiaQuestProgress`): own frame on the nameplate with every open count on the mob side by side, each with an inline sword (kill) or bag (collect) icon, placed by the shared slot layout (`Slots.Set` / `Slots.Layout` from `PandiaPlateSlots.lua`, key `progress`, order 40). Do not write into Blizzard's name text: it cuts at the bar's width. The kind comes from `C_QuestLog.GetQuestObjectives`; no icon when the objective cannot be matched.

## Custom NPCs

- `DB.customNpcs[npcID] = { name, enabled }`, account-wide. Matched by NPC ID (GUID field 6, `Creature`/`Vehicle` only), never by name.
- `ComputeDecision` checks the list before giving up on "not related": a tracked NPC is `ok` (reason `custom`) whatever its quest state, keeping questID/progress when it also has a quest. **Skip mobs tagged by others** still applies. Everything after the decision (icons, 8-icon cap, sound, toast, death release) is the quest path unchanged.
- Inside instances the GUID **and** the name are secret, in and out of combat (checked in game on Forever, 2026-12). `UnitGUIDSafe` → nil, so custom NPCs are not matched there. Do not add a name fallback: names are secret too, and marks/toast rows are keyed by guid. The unit menu gets **no element at all** (not even a divider or title) when the guid or name is secret: anything an addon adds to a menu taints its layout, and the Blizzard title holding the secret unit name then errors in `FrameUtil` `GetUnscaledFrameRect` ("secret number value, while execution tainted by PandiaQuestMarkers").
- Outside instances, custom NPCs ignore the Solo / Group / Raid / PvP context. `ScanAllowed()` (context on, or not in an instance and any enabled entry via `CustomLogic.AnyEnabled`) gates the ticker, scan, nameplate events and toast. `ContextAllowed()` still gates quest marking and world objects: with the context off, `QuestMarkDecision` returns the shared read-only `CONTEXT_OFF` decision for every non-tracked guid before any tooltip scan.
- Names: from the unit when added from a target. A typed ID or Wowhead link gets its name from the client's creature cache (`C_TooltipInfo.GetHyperlink("unit:Creature-0-0-0-0-<id>-0000000000")`, line 1), retried after 1, 3 and 6s (no event fires when it arrives) since an uncached NPC answers empty and makes the client ask the server. Unnamed entries are looked up once per session when the Custom NPCs page lists them. David chose this over filling names from nameplates/targets or from the Wowhead link slug (2026-12-10). Confirmed in game by David (2026-12-10).
- List changes call `InvalidateDecisions()` and rescan, so removed NPCs drop their marks on the next pass.
- Add points: unit menu (`MENU_UNIT_TARGET`, `MENU_UNIT_FOCUS`, `MENU_UNIT_BOSS`; no entry for players; a greyed-out title for secret guids), options "Add current target", typed ID or Wowhead `npc=` link. No slash command.

## Performance rules

- Quest decisions are cached per guid (`QuestMarkDecision`, ≤1s, wiped on quest-log / faction / tap-option changes). Do not call `C_TooltipInfo.GetUnit` outside `ComputeDecision`.
- Find units by guid through the nameplate map (`tokenByGuid`, kept by `NAME_PLATE_UNIT_*` and each scan); `CurrentPlates()` fetches `GetNamePlates` once per frame.
- Context (solo/group/raid/pvp) and the custom-only flag are cached and recomputed on `PLAYER_ENTERING_WORLD`, zone, roster, option and custom-list changes. The 0.4s ticker only runs while `ScanAllowed()`.
- Quest-log / roster bursts set flags for the next tick; `UNIT_FACTION` only matters for nameplate / target / mouseover tokens.
- Per-guid tables (`sounded`, `heard`, `suppressed`, …) are pruned after 5 minutes unseen.
- The toast skips unchanged shell layout, secure attributes and portraits.

## Toast / combat

- Secure host: `SecureActionButtonTemplate`. A portrait click runs a secure macro: `/target` + `/tm !N` on a live token when possible, then `/stopmacro` and `/targetexact Name` + `/tm !N` if that token is gone (attributes cannot change in combat). The `!` sets that icon and does not clear it. The token is used only when its current guid is still that mob — a recycled nameplate index must not be shared by two rows. Rows without a matching pre-combat macro stay hidden instead of looking clickable and doing nothing. A missing face (`UnitIsVisible` false, or `SetPortraitTexture` blank) hides the portrait texture and draws that row's raid icon in the same slot — never paint the mark onto the portrait texture, because `SetPortraitTexture` leaves a circular mask that turns the mark into a black/blue blob. Same display name is a separate row per guid, so the second mob gets the next icon. Do not call `SetRaidTarget` from Lua, and do not use a `raidtarget` button type — this client has no secure handler for it.
- Pre-sized visual shells; host is **not** parented/anchored in a way that protects shell `SetSize` at create time — but secure buttons are `SetPoint`'d to the shell, so shell `Show`/`Hide` is combat-protected.
- In combat: do not `Show`/`Hide`/`SetAttribute`/`SetPoint` toast chrome; use row **alpha**; apply visibility/layout on `PLAYER_REGEN_ENABLED`. Do not raise alpha on a slot the shell actually on screen cannot hold — the frame cannot grow until combat ends, and those buttons draw outside it.
- Never `/run SetRaidTarget*` or plain `/tm` (plain `/tm` toggles the icon off).
- One proposed icon per visible guid in a pass (`AssignToastIcons` / `ToastLogic.ReservePeek`). Two mobs must not both display the first free icon before either is stored in `marks`. When every icon is taken, skip the extra row instead of repeating skull.
- After a guid leaves sight, keep its toast row for `TOAST_STICKY_SEC` (15s, per row: other visible mobs must not extend it), or until its quest is ready for turn-in. Drop it immediately when that guid is still visible but dead, marked, finished, or suppressed. A different mob with the same name does not count as seeing it.

## Options

- Row labels take the width of the widest localized string (`GetStringWidth` + padding). Controls sit to the right of that. Do not freeze the label column at 140px. One label column is shared by every page (`MeasureLabels` on the parent page), so add new row labels to its list.

## Sound

- At most **one** detect ping per GUID (`sounded`); survives icon eviction.
- When all eight icons are taken, evict only a mob out of sight (`UnseenVictim`; not a full `ForgetGUID`). With eight visible, extra mobs get no icon: evicting a visible mob makes the icon jump every scan.
- Object detect keeps a short per-name cooldown (loot tooltip flicker).

## Cross-addon

- `plate.PandiaQuestMark` and `plate.PandiaSlots` are shared with Nameplates through the slot layout in `PandiaPlateSlots.lua` (versioned global, newest copy wins; bump its `VERSION` on any change).

## Do not

- Call `SetRaidTarget` / plain `/tm` (that toggles the icon off). Use `/tm !N` from the secure portrait macro.
- Register combat-log listeners for deaths.
- Clear marks on `uncertain` tooltip flicker.
- Create/move/show toast frames under `InCombatLockdown()`.
- Put layout or icon-reservation math only in the main file when it belongs in `ToastLogic.lua` (keep `lua tests/toast_logic_test.lua` green).
- Put tooltip work-state or hostile/friendly mark decisions only in the main file when they belong in `QuestLogic.lua` (keep `lua tests/quest_logic_test.lua` green).
- Poll `GetWorldCursor` every frame.
