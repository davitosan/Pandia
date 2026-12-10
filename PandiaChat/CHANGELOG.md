# Changelog

## 1.0.12

- No changes in this addon; version matches the other Pandia addons

## 1.0.11

- No changes in this addon; version matches the other Pandia addons (first release of Pandia Lava Jump)

## 1.0.10

- Addon list description (Notes) updated in every language to cover the 1.0.9 features

## 1.0.9

- Saved chat history now shows the right Battle.net friend on restored whispers. The game gives friends a new temporary ID each session, so older history could name a different friend; history now remembers the BattleTag and looks the friend up again. Battle.net names in history saved before this fix show as Unknown

## 1.0.8

- No changes in this addon; version matches the other Pandia addons

## 1.0.7

- No changes in this addon; version matches the other Pandia addons

## 1.0.6

- No changes in this addon; version matches the other Pandia addons

## 1.0.5

- No changes in this addon; version matches the other Pandia addons

## 1.0.4

- No changes in this addon; version matches the other Pandia addons (shared code updated)

## 1.0.3

- Minimap options moved to their own Minimap page under the addon in the options list
- Chat history: post-hook instead of replacing `AddMessage` (less taint), no per-line list shifting, faster login restore, smaller saved history (older saves still load)
- History-cap and other sliders no longer re-compress history or re-style every chat window on each drag step
- Max chat lines is re-applied after reload (before history restore); side buttons are only re-shown if Pandia hid them

## 1.0.2

- Minimap button and Addon Compartment toggles (plus reset position)
- Skip Forever secret chat lines so history capture does not error in instances

## 1.0.1

Fix CurseForge package contents so the zip includes the full addon (TOC and Lua).

## 1.0.0

Initial CurseForge release for WoW Forever.

- Chat outline, shadow, fade, layout, sticky channels, and side-button options
- Compressed chat history with restore on login/reload and a session break line
- Settings canvas under Esc → Options → AddOns (no slash commands)
