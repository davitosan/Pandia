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
- ToT class color: in instances `UnitIsPlayer` / `UnitClass` on `nameplateNtarget` come back secret, and `UnitIsUnit` against party/raid tokens is refused (nil) for nameplate tokens, so matching group members does not work there (1.0.7 relied on it and stayed white). `ApplyClassColor` passes the secret class straight to `C_ClassColor.GetClassColor(...):GetRGB()` → `SetTextColor` inside one `pcall`; never test the secret in Lua. The group match stays as a fallback for builds that allow it. Trade-off: in instances a pet/NPC ToT shows its own class color, since "is player" is unreadable.
- Combo points: `PlainCP` uses a hidden probe when `GetComboPoints` returns secrets.
- Positions: the target name and combo pips offer the same eight sides as Quest Markers' progress (`POSITIONS`), with the same labels and dropdown. On Left/Right the slot layout puts them past the mark or level box; a long name there can run past the plate edge.
- Parent overlays to the **nameplate** (not `UIParent`) so they hide with the plate.
- Positions: never anchor elements directly. Register them with `Kit.SetSlot` and call `Kit.LayoutSlots` (shared with Quest Markers); it stacks them past Blizzard's elements, including the cast bar.
- Cross-addon: `plate.PandiaSlots` is shared with Quest Markers. Slot keys: `target`, `pips` (here), `progress` (there).

- `Paint` runs `PaintName` and `PaintCps` in separate `Kit.SafeCall`s. In combat the ToT name path can raise a secret-value error (silenced by `SafeCall`); in one call that skipped the pips and froze them. Test `Secret(x)` before any truthiness test or comparison of a possibly secret value (`not Secret(v) and v`, never `v and not Secret(v)`).

## Do not

- Parent overlays to `UIParent` or raise strata above unrelated UI.
- Register options synchronously on `ADDON_LOADED`.
