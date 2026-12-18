# Pandia Quest Markers

Raid-target-style icons on quest-related nameplates, an optional detect sound, and a click-to-mark toast. Addons cannot call `SetRaidTarget` on Forever, so the toast sets marks with a secure `/tm !N` macro.

## Quest / tooltip logic

- Hostiles get a mark only while their tooltip shows incomplete work (`C_TooltipInfo.GetUnit` + quest line types). Related units: `C_QuestLog.UnitIsRelatedToActiveQuest`.
- **Skip mobs tagged by others** (default on): skip and drop mobs tapped outside the group (`UnitIsTapDenied`); free or group-tagged mobs stay eligible. Re-check on `UNIT_FACTION`.
- A secret or missing tooltip gives `uncertain`: hold existing marks and sound-only detects, and do not `ForgetGUID`, because that re-arms the detect sound and tooltip flicker would then ping again.
- Context off (Solo / Group / Raid / PvP checkbox, or the instance does not match): hide quest icons and quest toast rows; turning it back on rescans.
- World objects: `TooltipDataProcessor` post-call, plus `GetWorldCursor` on mouseover and the 0.4s scan. Do not poll the cursor from `OnUpdate`.
- Dead mobs free their icon through dead unit / nameplate removed; addons cannot use the combat log on Forever.
- Plate progress (`plate.PandiaQuestProgress`) is its own frame with every open count side by side, each with a sword (kill) or bag (collect) icon from `C_QuestLog.GetQuestObjectives` (no icon when unmatched). It is placed by the shared slot layout (key `progress`, order 40). Do not write into Blizzard's name text: it is cut at the bar's width.
- Debug output has no option. To turn it on, set `["debug"] = true` in `WTF/Account/<account>/SavedVariables/PandiaQuestMarkers.lua` with the game closed.

## Custom NPCs

- `DB.customNpcs[npcID] = { name, enabled }`, account-wide, matched by NPC ID (GUID field 6, `Creature`/`Vehicle` only), never by name.
- `ComputeDecision` checks the list before giving up on "not related": a tracked NPC is `ok` (reason `custom`) whatever its quest state, keeping questID/progress when it also has a quest. Skip mobs tagged by others still applies. Everything after the decision is the quest path unchanged.
- Inside instances the GUID and the name are both secret, in and out of combat (checked in game, 2026-12), so custom NPCs are not matched there. A name fallback would not help, since names are secret too and marks are keyed by guid.
- The unit menu gets no element at all (not even a divider or title) when the guid or name is secret: anything an addon adds taints the menu layout, and Blizzard's title with the secret name then errors in `FrameUtil` `GetUnscaledFrameRect`.
- Outside instances, custom NPCs ignore the marking context. `ScanAllowed()` (context on, or not in an instance with any enabled entry) gates the ticker, scan, nameplate events and toast; `ContextAllowed()` still gates quest marking and world objects, and with it off `QuestMarkDecision` returns the shared `CONTEXT_OFF` decision before any tooltip scan.
- A typed ID or Wowhead link gets its name from the client's creature cache (`C_TooltipInfo.GetHyperlink("unit:Creature-0-0-0-0-<id>-0000000000")`, line 1), retried after 1, 3 and 6s because an uncached NPC answers empty and no event fires when the name arrives. Unnamed entries are looked up once per session when the page lists them. The user chose this over taking names from nameplates or the link slug; do not re-propose those.
- List changes call `InvalidateDecisions()` and rescan, so removed NPCs drop their marks.

## Performance

- Quest decisions are cached per guid (`QuestMarkDecision`, up to 1s, wiped on quest-log / faction / tap-option changes). `C_TooltipInfo.GetUnit` is called only from `ComputeDecision`.
- Units are found by guid through `tokenByGuid`; `CurrentPlates()` fetches `GetNamePlates` once per frame.
- Context and the custom-only flag are cached and recomputed on world entry, zone, roster, option and list changes. The 0.4s ticker runs only while `ScanAllowed()`.
- Quest-log and roster bursts set flags for the next tick; `UNIT_FACTION` matters only for nameplate / target / mouseover tokens.
- Per-guid tables (`sounded`, `heard`, `suppressed`, …) are pruned after 5 minutes unseen.

## Toast / combat

- A portrait click runs a secure macro (`SecureActionButtonTemplate`): `/target` + `/tm !N` on a live token, then `/stopmacro` and `/targetexact Name` + `/tm !N` if that token is gone, since attributes cannot change in combat. Use `/tm !N`, never plain `/tm` (it toggles the icon off), `SetRaidTarget`, or a `raidtarget` button type (this client has no secure handler for it).
- Use a token only while its current guid is still that mob: a recycled nameplate index must not be shared by two rows. Rows without a matching pre-combat macro stay hidden rather than looking clickable.
- No face (`UnitIsVisible` false or a blank `SetPortraitTexture`): hide the portrait and draw the raid icon in its slot. Do not paint the mark onto the portrait texture; its circular mask turns the mark into a blob.
- Secure buttons are anchored to pre-sized shells, so shell `Show`/`Hide` is protected too. In combat, change only row alpha; apply visibility and layout on `PLAYER_REGEN_ENABLED`. Do not raise alpha on a slot the current shell cannot hold, since its buttons would draw outside the frame.
- One proposed icon per visible guid per pass (`AssignToastIcons` / `ToastLogic.ReservePeek`), so two mobs never both show the first free icon. When all icons are taken, skip the row instead of repeating skull. Same name, different guid: separate rows.
- A row stays `TOAST_STICKY_SEC` (15s, per row) after its guid leaves sight, or until the quest is ready for turn-in. It drops at once when that guid is visible but dead, marked, finished or suppressed. A different mob with the same name does not count as seeing it.
- Layout and icon-reservation math belong in `ToastLogic.lua`, tooltip work state and mark decisions in `QuestLogic.lua`, where the offline tests cover them.

## Options

- One label column is shared by every page (`MeasureLabels` on the parent page), so add new row labels to its list.

## Sound

- At most one detect ping per GUID (`sounded`), surviving icon eviction.
- With all eight icons taken, evict only a mob out of sight (`UnseenVictim`). With eight visible, extra mobs get no icon: evicting a visible mob makes icons jump every scan.
- Object detect keeps a short per-name cooldown against loot-tooltip flicker.
