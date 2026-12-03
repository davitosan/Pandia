# Pandia Nameplates

Read [../AGENTS.md](../AGENTS.md) first (workspace rules). This file is Nameplates-only.

## Purpose

Class-colored target-of-target names on enemy nameplates (players only; pets / no class stay white); Rogue/Druid combo pips via Blizzard templates.

## Key files

- `PandiaNameplates.toc` — Forever load gate, `PandiaNameplatesDB`, compartment hook
- `PandiaNameplates.lua` — paint loop, options canvas, defaults
- `Locales.lua` → `PandiaNameplatesLocale`

## Paint model

- One overlay per nameplate frame (`overlays[plate]`), never re-parented. Blizzard recycles plate frames, so this stays bounded.
- Event-driven: `NAME_PLATE_UNIT_ADDED/REMOVED`, `UNIT_TARGET` (ToT), `UNIT_POWER_UPDATE` (`COMBO_POINTS`), target/raid-target/shapeshift changes and nameplate cast start/stop, plus a 0.5s safety repaint. Nothing runs when both features are off.
- Each overlay caches what it applied (`_nameScale`, `_namePos`, `_cpVertical`, `_cp`, …); options call `Reconfigure()` to reset those caches.

## Forever / API notes

- Nameplates: `C_NamePlate.GetNamePlates()`; only tokens matching `^nameplate`.
- Secret values: guard with `issecretvalue`; do not compare or stringify secret unit/name values for logic — `pcall` + `SetText` for names.
- ToT class color: in instances `UnitIsPlayer` / `UnitClass` on `nameplateNtarget` come back secret. `ApplyClassColor` then matches the ToT to `player`/`party1-4` (or `raid1..GetNumGroupMembers()`) with `UnitIsUnit` and reads the class from that token. Only runs when the direct read is secret.
- Combo points: `PlayerCP` reads `UnitPower("player", Enum.PowerType.ComboPoints)` once per paint pass (what Blizzard's own combo bar uses), falling back to `GetComboPoints("player", "target")`; `ReadablePoints` uses a hidden probe for secrets. Pips show on the target's plate only (`C_NamePlate.GetNamePlateForUnit("target")`, a frame, never secret). Do not read `GetComboPoints` per nameplate token: it went stale in packs of same-named mobs.
- Pips use `DruidComboPointTemplate` / `RogueComboPointTemplate` for the art, but `SetPipLit` sets the template textures' alphas directly (`PIP_OFF` / `PIP_ON`). Do not use the templates' `SetActive` / `SetActiveNoAnimation`: on nameplates those left only the first pip lit. Do not hard-code atlas names either: the retail `UF-DruidCP-*` atlases drew nothing on Forever.
- Positions: the target name and combo pips offer the same eight sides as Quest Markers' progress (`POSITIONS`), with the same labels and dropdown. On Left/Right the slot layout puts them past the mark or level box; a long name there can run past the plate edge.
- Parent overlays to the **nameplate** (not `UIParent`) so they hide with the plate.
- Positions: never anchor elements directly. Register them with `Kit.SetSlot` and call `Kit.LayoutSlots` (shared with Quest Markers); it stacks them past Blizzard's elements, including the cast bar.
- Cross-addon: `plate.PandiaSlots` is shared with Quest Markers. Slot keys: `target`, `pips` (here), `progress` (there).

- `Paint` runs `PaintName` and `PaintCps` in separate `Kit.SafeCall`s. In combat the ToT name path can raise a secret-value error (silenced by `SafeCall`); in one call that skipped the pips and froze them. Test `Secret(x)` before any truthiness test or comparison of a possibly secret value (`not Secret(v) and v`, never `v and not Secret(v)`).

## Do not

- Parent overlays to `UIParent` or raise strata above unrelated UI.
- Register options synchronously on `ADDON_LOADED`.
