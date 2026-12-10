# Changelog

## Unreleased

- Custom NPCs added by NPC ID or Wowhead link now show their name instead of "Unknown NPC" when the game knows that NPC. NPCs already in your list get their name the next time you open the Custom NPCs page

## 1.0.11

- No changes in this addon; version matches the other Pandia addons (first release of Pandia Lava Jump)

## 1.0.10

- Addon list description (Notes) updated in every language to cover the 1.0.9 features
- Fixed a Lua error ("secret number value, while execution tainted by PandiaQuestMarkers") when right-clicking a target, focus or boss frame inside instances. The right-click menu no longer shows the "can't be tracked inside instances" line there

## 1.0.9

- Options are split into one page per feature, like Pandia Nameplates: Marking, Nameplate progress, Sound, Custom NPCs, then Minimap
- Quest progress on nameplates shares one layout with Pandia Nameplates, so it stays clear of new Nameplates elements such as threat %, even when the two addons are on different versions (from this release on)
- Track your own NPCs: right-click a target or focus frame and pick "Track with Pandia Quest Markers", or add an NPC ID / Wowhead link on the new Custom NPCs options page. Tracked NPCs are marked like quest mobs (same icons, sound and click-to-mark toast), even without a quest
- Custom NPCs are matched by NPC ID and saved for the whole account. They work in the open world only: the game hides NPC IDs and names from addons inside instances, and the right-click menu says so there
- Tracked NPCs are marked even when Solo / Group / Raid / PvP marking is off, so a rare on your list still gets its icon while you are in a group

## 1.0.8

- No changes in this addon; version matches the other Pandia addons

## 1.0.7

- No changes in this addon; version matches the other Pandia addons

## 1.0.6

- Removed the debug logging option
- Quest progress now sits after Pandia Nameplates' combo pips and target name when they share a side

## 1.0.5

- Nameplate progress shows every open objective on a mob side by side, kills and drops each with their own icon
- New "Show objectives" option: All, Kills only, Drops only, or Lowest progress only

## 1.0.4

- New: quest progress (7/10) on quest mob nameplates, with a sword icon for kills and a bag for item drops; toggle and position in the options
- Progress stacks with the target name and combo pips from Pandia Nameplates and keeps clear of Blizzard's nameplate elements
- Options grouped into sections
- Click-to-mark toast drops mobs when their quest is ready for turn-in, and mobs out of sight after 15 seconds each
- Mark icons no longer jump between visible mobs when all eight are in use; extra mobs get no icon until one frees up
- Objectives under a completed quest no longer count as work (group members' rows)

## 1.0.3

- Minimap options moved to their own Minimap page under the addon in the options list
- Click-to-mark toast rows stay tied to their mob in combat, so surviving mobs are not hidden and clicks do not use a dead mob's macro
- Large CPU and garbage reduction in quest areas: cached quest decisions, guid-to-nameplate map, cached group context, coalesced quest-log/faction events, no duplicate raid-target sync
- Toast only rewrites secure macros, layout and portraits when something changed
- Per-mob memory is pruned after 5 minutes out of sight
- Code split into core, Toast.lua and Options.lua

## 1.0.2

Minimap button and Addon Compartment toggles (plus reset position).

## 1.0.1

Fix CurseForge package contents so the zip includes the full addon (TOC and Lua).

## 1.0.0

Initial CurseForge release for WoW Forever.

- Raid-target icons on quest-related nameplates
- Optional click-to-mark toast with combat-safe macros and tap-denied skip
- Optional sound on new detections
- Settings canvas under Esc → Options → AddOns
