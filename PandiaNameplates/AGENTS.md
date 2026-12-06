# Pandia Nameplates

Read [../AGENTS.md](../AGENTS.md) first (workspace rules). This file is Nameplates-only.

## Purpose

Class-colored target-of-target names on enemy nameplates (players only; pets / no class stay white); Rogue/Druid combo pips via Blizzard templates; the player's threat % per nameplate, colored by threat status.

## Key files

- `PandiaNameplates.toc` — Forever load gate, `PandiaNameplatesDB`, compartment hook
- `PandiaNameplates.lua` — paint loop, options pages, defaults
- Options: a parent page (blurb) plus one canvas subcategory per module, in this order: Target-of-target, Threat, Combo points; the launcher's Minimap page stays last. A new module gets its own page; Combo points stays second to last, Minimap last. The compartment opens the first module page.
- `Locales.lua` → `PandiaNameplatesLocale`

## Paint model

- One overlay per nameplate frame (`overlays[plate]`), never re-parented. Blizzard recycles plate frames, so this stays bounded.
- Event-driven: `NAME_PLATE_UNIT_ADDED/REMOVED`, `UNIT_TARGET` (ToT), `UNIT_POWER_UPDATE` (`COMBO_POINTS`), `UNIT_THREAT_LIST_UPDATE` (nameplate units only) and `UNIT_THREAT_SITUATION_UPDATE` (player) while Threat is on, target/raid-target/shapeshift changes and nameplate cast start/stop, plus a 0.5s safety repaint. Nothing runs when every module is off.
- Each overlay caches what it applied (`_nameScale`, `_namePos`, `_cpVertical`, `_cp`, …); options call `Reconfigure()` to reset those caches.

## Forever / API notes

- Nameplates: `C_NamePlate.GetNamePlates()`; only tokens matching `^nameplate`.
- Secret values: guard with `issecretvalue`; do not compare or stringify secret unit/name values for logic — `pcall` + `SetText` for names.
- ToT class color: in instances `UnitIsPlayer` / `UnitClass` on `nameplateNtarget` come back secret, and `UnitIsUnit` against party/raid tokens is refused (nil) for nameplate tokens, so matching group members does not work there (1.0.7 relied on it and stayed white). `ApplyClassColor` passes the secret class straight to `C_ClassColor.GetClassColor(...):GetRGB()` → `SetTextColor` inside one `pcall`; never test the secret in Lua. The group match stays as a fallback for builds that allow it. Trade-off: in instances a pet/NPC ToT shows its own class color, since "is player" is unreadable.
- Combo points: `PlainCP` uses a hidden probe when `GetComboPoints` returns secrets.
- Threat: status from `UnitThreatSituation("player", unit)`, % from `UnitDetailedThreatSituation` (scaled %). Forever can make either secret (`C_Secrets.ShouldUnitThreatStateBeSecret` / `...ValuesBeSecret`). Plain values are rounded and colored from `THREAT_RGB`; a secret % goes to `SetFormattedText` in a pcall, a secret status to a Step `C_CurveUtil` color curve (then `GetThreatStatusColor`) in a pcall, else white. Never compare, index or do math on them; reset caches to `SECRET_MARK` after a secret paint. In-game behaviour is unverified by the mock.
- Positions: the target name and combo pips offer the same eight sides as Quest Markers' progress (`POSITIONS`), with the same labels and dropdown. On Left/Right the slot layout puts them past the mark or level box; a long name there can run past the plate edge.
- Parent overlays to the **nameplate** (not `UIParent`) so they hide with the plate.
- Positions: never anchor elements directly. Register them with `Slots.Set(..., order)` and call `Slots.Layout` (`PandiaPlateSlots.lua`, shared with Quest Markers; bump its `VERSION` on any change); it stacks them past Blizzard's elements, including the cast bar. Orders here: pips 10, threat 20, target 30 (`ORDER_*`); a new element picks its own number.
- Cross-addon: `plate.PandiaSlots` is shared with Quest Markers. Slot keys: `target`, `pips`, `threat` (here), `progress` (there).

- `Paint` runs `PaintName`, `PaintCps` and `PaintThreat` in separate `Kit.SafeCall`s. In combat the ToT name path can raise a secret-value error (silenced by `SafeCall`); in one call that skipped the pips and froze them. Test `Secret(x)` before any truthiness test or comparison of a possibly secret value (`not Secret(v) and v`, never `v and not Secret(v)`).

## Do not

- Parent overlays to `UIParent` or raise strata above unrelated UI.
- Register options synchronously on `ADDON_LOADED`.
