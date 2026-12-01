# Changelog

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
