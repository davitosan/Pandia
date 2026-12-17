# Pandia Lava Jump

Read [../AGENTS.md](../AGENTS.md) first (workspace rules). This file is Lava Jump-only.

## Purpose

A metronome for ground damage (lava, slime, fire): one beat per server damage tick, drawn in a user-chosen style (default Scrolling beats: upcoming ticks scroll into a fixed jump line). Being airborne when the tick lands avoids the damage.

## Key files

- `PandiaLavaJump.toc` — Forever load gate, `PandiaLavaJumpDB`
- `LavaLogic.lua` — pure timing (`PandiaLavaJumpLogic`): hit sync, learned tick length, marker height, jump window, dodge/hit grading, session end. Covered by `../tests/lava_logic_test.lua`
- `Styles.lua` — display styles (`ns.GetStyleView`): scroll, slider, fill, ring, pulse. Slider, fill and scroll take a layout (`DB.layout`: the jump end, left/right/bottom/top); slider can jump at both ends (`DB.bothEnds`). Scroll beats use the player's class color (no option). Ring and pulse take a size direction (`DB.dirs[style]`: shrink/grow; defaults ring shrink, pulse grow). Views are cached per root and `ns.ViewKey(style, layout, bothEnds, dirs)`; the Display page has its own preview root. Each view gets `Update(f, x, inWindow, P)` per frame, `SetActive` on window changes, `Zone(frac)` on settings changes. `ring.tga` / `dot.tga` are generated white textures tinted with `SetVertexColor`.
- `PandiaLavaJump.lua` — `UNIT_COMBAT` handling, root frame (JUMP text, marks, ping, hit flash hang off the style's holder), test mode (toggle, stops itself after 60s), options pages (parent blurb, Display with a live preview, Timing, Alerts, then the launcher's Minimap). Alerts: Show JUMP text, then the jump zone sound (Quest Markers sound list, None first, Preview) and channel, saved as `DB.windowSound` / `DB.windowChannel` (default Raid warning on SFX)
- `Locales.lua` → `PandiaLavaJumpLocale`

## Timing model

- A hit seen at client time A means later ticks are seen at A + k·P. To be in the air at the server tick, the jump must reach the server before it: press by A + k·P − lead, with lead = `TICK_DELAY` (720 ms) + world ping + the user's offset. `TICK_DELAY` was measured in game on 2026-12-08: jumps pressed 738-753 ms before the purely ping-based deadline dodged, jumps pressed 590-669 ms before it got hit while still airborne, so the damage is shown ~0.7s after the moment you must be in the air. Every style reaches its jump point exactly at that deadline (the vertical slider uses `Height(f) = 1 - |2f - 1|`, top mid tick). The jump zone (`DB.window`, shown to players as "Jump zone length") is the last `window` ms before it; each style sizes its green zone from `window / P`.
- P is learned from the recent hits (client sees ~2.01–2.03s, not 2.00): each hit keeps its tick number, and P is the time from the oldest to the newest of the last 8 hits over the ticks between them, so hits a dodging streak apart measure it closely. It is saved to `DB.period` after a session with 3+ hits. Every on-beat hit re-anchors; on-beat means within `Logic.SyncTol(k)`, which grows from `SYNC_TOL` by `DRIFT_TOL` per tick since the last hit (cap `SYNC_TOL_MAX`), because a long dodging streak runs on P alone and a few ms of error add up (seen in game 2026-12-12: a miss a minute into a run came off-beat, was ignored and graded a dodge, and the beat stayed wrong). Off-beat hits are ignored unless two agree (the session started on a mob's hit); that re-anchor keeps P.
- Grading: at each deadline `IsFalling()` is sampled once; a hit arriving ~lead later = hit, else airborne = dodged, else "out" (feet on the ground, no damage). Two outs in a row, or 30s without a hit, end the session.
- Self-calibration: a `JumpOrAscendStart` post-hook records presses during a session; `IsFalling()` is polled per frame only for ~1s after a press to find the landing. Each graded tick with a jump adds a sample `{ a, b, dodged }` (airborne interval relative to the deadline without `offset` and `auto`) to `DB.calib` (last 16). `Logic.Calibrate` picks the moment that agrees with most samples, preferring no change; `DB.auto` moves toward `-T` ms by at most 30 ms per graded tick, capped at ±200 ms, and is added to the lead. Test mode never adds samples. A hit with a jump shows "Too early" / "Too late" (`Logic.Verdict`). Unverified in game: polling `IsFalling` for landing, and jumps from deep lava (swimming).
- Mob fire vs lava: a mob's Fireball / Flamestrike is also WOUND school 4 on a 2s beat. `COMBAT_TEXT_UPDATE` tells them apart (checked in game 2026-12-08, in combat): lava is `DAMAGE`, a mob's spell `SPELL_DAMAGE`. Each ground hit is decided `PAIR_WINDOW` (0.1s) later and dropped if a `SPELL_*` combat text that is not an aura, heal or energize came within 0.1s of it (buff/HoT texts share frames with lava ticks). The spell's burn (Fireball DoT) ticks as plain `DAMAGE`, like lava (checked 2026-12-09), every ~2.02s from the impact: each dropped spell hit starts a `Logic.AddBurn` track, and fire hits on its beat (`IsBurnTick`, ±0.2s) are dropped until a tick is missed or 16s pass. Lava on its own beat still counts. Without combat text (turned off in the client) every hit counts. Unverified: that the event fires with floating combat text off, and Flamestrike's ground burn. Debuffs are no help: `C_UnitAuras.GetAuraDataByIndex("player", i, "HARMFUL")` errors in combat.
- Mob DoTs (poison, fire): checked in game 2026-12-16, a poison ticks as WOUND school 8 with combat text `DAMAGE` on the 2s beat, so it looks like slime. Its debuff does show in combat text: `SPELL_AURA_START_HARMFUL` / `SPELL_AURA_END_HARMFUL` (no name). Harmful auras are counted from those, and while one is up (forgotten after 60s without a change) a hit on land does not start a session; swimming still does. Unverified: that lava itself puts no harmful aura on you.
- A first hit only starts a session while `IsSwimming()`; otherwise it waits for a second hit a whole number of ticks later (keeps mob fire spells from starting it). Shallow lava you walk in therefore shows from the second hit.
- Campfires stay hidden on purpose: checked in game 2026-12-10, a campfire hit is WOUND school 4 with combat text `DAMAGE` (counted like lava), but it ticks every ~3.65s on its own timer, not the ~2.02s heartbeat, and hopping nonstop does not avoid its ticks. Its hits never land a whole number of ticks apart, so no session starts. Mob ground effects (Flamestrike, Blizzard, Rain of Fire) are assumed to be the same kind of timer (not tested); do not add support for other tick lengths unless jumping is shown to dodge them.

## Forever / API notes

- `COMBAT_LOG_EVENT_UNFILTERED` is forbidden for addons. `UNIT_COMBAT` on "player" gives action and school readable (checked in game 2026-12-08: lava = "WOUND", school 4) but the **amount is secret**; `UnitHealth("player")` is secret too. Never read the amount.
- Accepted schools: 4 (fire) and 8 (nature, slime). Accepted actions: WOUND, ABSORB, RESIST, IMMUNE.
- Hot path: `OnUpdate` only runs while the metronome is shown. Per frame each style moves at most three regions (scroll: three beats); colors, marks and zones change only on state changes; ping is read every 5s. Exception: `IsFalling()` is polled per frame for up to ~1.2s after a jump press, to find the landing.

## Do not

- Read or compare the `UNIT_COMBAT` amount.
- Add slash commands (options UI only).
- Show the frame outside a session or test.
- Say "window" in player-facing text: the UI calls it the jump zone (players read "window" as a frame). Code and DB keys may keep `window`.
