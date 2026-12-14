# Pandia Chat

Read [../AGENTS.md](../AGENTS.md) first (workspace rules). This file is Chat-only.

## Purpose

Persist chat FontString / ScrollingMessageFrame / ChatFrame settings that have **no** Esc → Options control and **no** chat-tab right-click control. Optionally save chat history across sessions.

## Skip (stock already covers)

- Font size
- Chat background color / opacity
- Channel colors, class colors, timestamps, and other Esc chat options

## Include

| Area | APIs / knobs |
|------|----------------|
| Font | `SetFont` flags (`OUTLINE` / thin / thick), `SetShadowOffset`, `SetShadowColor`, optional face path, `ChatFontNormal` |
| Fade | `SetFading`, `SetTimeVisible`, `SetFadeDuration` |
| Layout | `SetClampedToScreen` + `SetClampRectInsets(0,0,0,0)` when edge snap is on; `SetInsertMode` |
| History (live) | `SetMaxLines` only when override enabled **and** the value changed (clears the window) |
| History (saved) | `hooksecurefunc` post-hook on `AddMessage` (never replace the method: taint), line-capped buffer trimmed in batches, LibDeflate compress + `EncodeForPrint` into SV; skip Combat Log |
| Sticky | `ChatTypeInfo[type].sticky` for say/party/raid/instance/guild/officer/whisper/channel |
| Side buttons | Show/Hide `ChatFrameNButtonFrame` and `ChatFrameMenuButton` |

## Key files

- `PandiaChat.toc` — Forever load gate, `PandiaChatDB`, `PandiaChatHistoryDB` (per-character), libs, compartment
- `Libs/LibStub`, `Libs/LibDeflate` — vendored; compress history blobs
- `HistoryCodec.lua` — pure escape/serialize/trim (`PandiaChatHistoryCodec`); covered by `../tests/chat_history_test.lua`
- `PandiaChatHistory.lua` — capture, flush/restore, session break
- `PandiaChat.lua` — `ApplyAll`, options canvas
- `Locales.lua` → `PandiaChatLocale`

## Vendored libs

- `Libs/LibDeflate` — **LibDeflate 1.0.2-release**, zlib License (compatible with GPL-3.0-or-later). Keep `LICENSE.txt`. Upstream: https://github.com/SafeteeWoW/LibDeflate. Do not edit for feature work; upgrade by replacing the upstream file and re-checking the license notice.
- `Libs/LibStub` — public domain **LibStub minor 2** (Kaelten et al.). Hand-copied standard stub (upstream fetch failed when vendoring); not a byte-identical git pin. Same API LibDeflate expects. Optional: LibDeflate also runs if LibStub is absent. Prefer replacing with an official `LibStub.lua` when convenient; do not invent API changes.

## Saved history rules

- Default store: `PandiaChatHistoryDB` (per character). Option `historyShared` uses `PandiaChatDB.sharedHistory` instead.
- Never hook / save the combat-log frame.
- Skip `issecretvalue` chat lines (Forever instance lockdown); do not compare or serialize them.
- In-memory buffer while playing; compress only on `PLAYER_LOGOUT` (and when switching stores). Trimming never compresses.
- SV format V3: one `rrggbb<TAB>escaped text` line per message. V1 (three float colors) and V2 still load.
- Battle.net names (`|Kq2|k` Kstrings) and `BNplayer` link IDs are session-only: never save them raw. Capture swaps each Kstring for the friend's BattleTag between `\001` marks (`Codec.StabilizeBNet`); restore looks the BattleTag up again and rebuilds the Kstring and link ID (`Codec.ResolveBNet`). Unknown friends lose the link. V1/V2 Kstrings load as unknown.
- Do **not** write raw deflate bytes into SavedVariables — always `EncodeForPrint`.
- Restore via `frame:AddMessage` with a restoring flag so the post-hook does not double-save.
- After restore, inject one grey `SESSION_BREAK` line per chat window (not Combat Log), using the client chat timestamp format when timestamps are on. Saved into history so past reloads stay marked.
- Offline guild gap-fill via `C_Club` is **not** supported: club message bodies are protected and cannot be injected into ChatFrame (use the Guild window / Guildy for that).

## Apply rules (live UI)

- Preserve each window’s current font **size** from `GetFont()`; never own size permanently.
- Re-apply on login, `UPDATE_CHAT_WINDOWS`, after `FCF_SetChatWindowFontSize`, and on options edits.
- `SetMaxLines` clears the window and does not survive a reload: apply it per frame at `PLAYER_LOGIN` **before** restoring history, then only when the value changes (`appliedMaxLines[frame]`).
- Side buttons: only `Show()` frames Pandia hid itself (`hiddenByPandia`); Blizzard hides some on its own.
- Sliders debounce `AfterChange` (one `ApplyAll` after the drag settles); `ScheduleApply` coalesces to one call per frame.
- Sticky: write `ChatTypeInfo[type].sticky` only when it differs from the current value. Every write taints that field; `ChatFrameEditBox` reads it in `ResetChatType`, then does arithmetic on the header width, which errors when that width is secret. With default settings Pandia must never write.
- Turning clamp-to-edge **off** leaves Blizzard insets alone (do not invent old values).

## Options

- Parent canvas + `Settings.RegisterCanvasLayoutSubcategory` pages: **Display** (font/fade/layout/side buttons), **History** (live max-lines + saved), **Sticky** (two-column type toggles), **Minimap** (from `Launcher.lua`). Parent holds blurb + Reset.
- Register with `C_Timer.After(0, …)` off `ADDON_LOADED`
- Outline / font face / insert mode: `WowStyle1DropdownTemplate` (cycle-button fallback)
- Shadow X/Y: sliders ±5 px; shadow alpha on the color picker only
- Controls use `GameTooltip` tips from `L.TIP_*`
- Compartment → `PandiaChat_OnAddonCompartmentClick` → open **Display** by `GetID()`; block in combat
- No slash commands

## Do not

- Replace Blizzard chat frames or message filters
- Open settings in combat
- Duplicate stock font-size or background opacity UI
- Save Combat Log
- Age-prune history (line cap only)
