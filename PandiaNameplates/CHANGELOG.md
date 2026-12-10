# Changelog

## 1.0.12

- No changes in this addon; version matches the other Pandia addons

## 1.0.11

- No changes in this addon; version matches the other Pandia addons (first release of Pandia Lava Jump)

## 1.0.10

- Addon list description (Notes) updated in every language to cover the 1.0.9 features

## 1.0.9

- New Threat module: your threat % on each mob that has you on its threat list, on its nameplate. Yellow when you are above the tank, orange when you are tanking but about to lose it, red when you are tanking. Pick its position and scale, or turn it off
- Options are split into one page per module: Target-of-target, Threat, Combo points, then Minimap
- On a shared side, threat sits between the combo pips and the target name
- Nameplates and Quest Markers now share one nameplate layout, so elements stay put even when the two addons are on different versions (from this release on)

## 1.0.8

- Target names under nameplates really are class-colored in dungeons now (1.0.7 still showed them white). Inside instances a mob's pet or NPC target can show its own class color instead of white, since the game no longer tells addons whether it is a player there

## 1.0.7

- Combo pips under the target's nameplate keep up with your combo points in dungeons again: they no longer freeze at their pre-combat count (often 1)
- Target names under nameplates are class-colored again in dungeons and raids: when the game hides the class of a mob's target, the name is matched to your party or raid member instead

## 1.0.6

- Position options match Pandia Quest Markers: same eight sides, labels and dropdown for the target name and combo pips
- Target name can now go on the left or right
- On a shared side, combo pips sit closest to the bar, then the target name, then quest progress
- Options rows lined up like the Quest Markers options

## 1.0.5

- No changes in this addon; version matches the other Pandia addons

## 1.0.4

- Target name and combo pips no longer overlap each other: elements on the same side stack, including quest progress from Pandia Quest Markers
- Elements start past the mob name, debuffs, cast bar, raid mark, elite icon, level box and crowd control icons while those show
- Combo pips on the right clear the level box

## 1.0.3

- Minimap options moved to their own Minimap page under the addon in the options list
- Event-driven repaint with one overlay per nameplate: much less work per frame, no font/anchor churn
- Errors other than Forever secret-value ones now reach BugSack instead of being swallowed

## 1.0.2

Minimap button and Addon Compartment toggles (plus reset position).

## 1.0.1

Fix CurseForge package contents so the zip includes the full addon (TOC and Lua).

## 1.0.0

Initial CurseForge release for WoW Forever.

- Class-colored nameplate target-of-target names (white for non-player ToTs such as pets)
- Rogue/Druid Blizzard combo-point pips while in combat
- Settings canvas under Esc → Options → AddOns
