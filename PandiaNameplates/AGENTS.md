# Pandia Nameplates

Class-colored target-of-target names on enemy nameplates (players only; pets and classless units stay white), Rogue/Druid combo pips from Blizzard templates, and the player's threat % per nameplate colored by threat status.

## Paint model

- One overlay per nameplate frame (`overlays[plate]`), parented to the nameplate so it hides with it, never re-parented. Blizzard recycles plate frames, so this stays bounded. Do not parent to `UIParent` or raise strata above unrelated UI.
- Event-driven, with a 0.5s safety repaint; nothing runs when every module is off. Threat events are registered only while Threat is on.
- Each overlay caches what it applied (`_nameScale`, `_namePos`, `_cp`, …); options call `Reconfigure()` to reset those caches.
- `Paint` runs `PaintName`, `PaintCps` and `PaintThreat` in separate `Kit.SafeCall`s. In combat the ToT name can raise a secret-value error; in one shared call that skipped the pips and froze them.
- Test `Secret(x)` before any truthiness test or comparison of a possibly secret value: `not Secret(v) and v`, never `v and not Secret(v)`.
- Options: one page per module (Target-of-target, Threat, Combo points). A new module gets its own page before Combo points.

## Forever / API notes

- Only tokens matching `^nameplate` from `C_NamePlate.GetNamePlates()`.
- ToT class color: in instances `UnitIsPlayer` / `UnitClass` on `nameplateNtarget` are secret, and `UnitIsUnit` against party/raid tokens returns nil for nameplate tokens, so matching group members does not work there. `ApplyClassColor` passes the secret class straight to `C_ClassColor.GetClassColor(...):GetRGB()` → `SetTextColor` in one `pcall`. The group match stays as a fallback for builds that allow it. Trade-off: in instances a pet/NPC ToT shows its own class color.
- Combo points: `PlainCP` uses a hidden probe when `GetComboPoints` returns secrets.
- Threat: status from `UnitThreatSituation("player", unit)`, % from `UnitDetailedThreatSituation`; Forever can make either secret. A secret % goes to `SetFormattedText` in a pcall, a secret status to a Step `C_CurveUtil` color curve (then `GetThreatStatusColor`) in a pcall, else white. After a secret paint, reset caches to `SECRET_MARK`. The mock does not prove in-game behaviour.
- Positions: never anchor elements directly. Register them with `Slots.Set(..., order)` and call `Slots.Layout` (`PandiaPlateSlots.lua`), which stacks them past Blizzard's elements, including the cast bar. Orders: pips 10, threat 20, target 30; Quest Markers' `progress` is 40. A new element picks its own number.
- On Left/Right a long target name can run past the plate edge.
