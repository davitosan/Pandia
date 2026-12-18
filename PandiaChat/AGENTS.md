# Pandia Chat

Keeps chat settings that have no Esc → Options control and no chat-tab right-click control (font flags and shadow, fade, clamp to edge, insert mode, max lines, sticky channels, side buttons), and optionally saves chat history across sessions.

Stock options already cover font size, background color and opacity, channel and class colors and timestamps. Do not duplicate them.

## Vendored libs

- `Libs/LibDeflate`: LibDeflate 1.0.2-release, zlib License; keep `LICENSE.txt`. Do not edit it for feature work; upgrade by replacing the upstream file and re-checking the license notice.
- `Libs/LibStub`: public-domain LibStub minor 2, hand-copied rather than a pinned upstream file. Replace it with an official `LibStub.lua` when convenient; do not change its API. LibDeflate also runs without it.

## Saved history

- Store: `PandiaChatHistoryDB` (per character), or `PandiaChatDB.sharedHistory` with option `historyShared`.
- Capture with a `hooksecurefunc` post-hook on `AddMessage`. Replacing the method taints chat.
- Never hook or save the Combat Log frame.
- Skip `issecretvalue` lines (Forever instance lockdown); do not compare or serialize them.
- Keep an in-memory buffer, trimmed in batches by line count only (no age pruning). Compress (LibDeflate + `EncodeForPrint`) only on `PLAYER_LOGOUT` and when switching stores. Raw deflate bytes in SavedVariables corrupt the file, so always `EncodeForPrint`.
- SV format V3: one `rrggbb<TAB>escaped text` line per message. V1 (three float colors) and V2 still load.
- Battle.net names (`|Kq2|k` Kstrings) and `BNplayer` link IDs change every session, so never save them raw. Capture swaps each Kstring for the friend's BattleTag between `\001` marks (`Codec.StabilizeBNet`); restore looks the BattleTag up and rebuilds the Kstring and link ID (`Codec.ResolveBNet`). Unknown friends lose the link.
- Restore through `frame:AddMessage` with a restoring flag so the post-hook does not save twice.
- After restore, add one grey `SESSION_BREAK` line per window (not Combat Log), with the client timestamp format when timestamps are on. It is saved into history so past reloads stay marked.
- Offline guild messages via `C_Club` cannot be filled in: club message bodies are protected and cannot be injected into a ChatFrame.

## Applying settings

- Keep each window's current font size from `GetFont()`; Pandia never owns size.
- Re-apply on login, `UPDATE_CHAT_WINDOWS`, after `FCF_SetChatWindowFontSize`, and on option edits. Sliders debounce to one `ApplyAll` after the drag; `ScheduleApply` coalesces to one call per frame.
- `SetMaxLines` clears the window and does not survive a reload: apply it per frame at `PLAYER_LOGIN` before restoring history, then only when the value changes (`appliedMaxLines[frame]`).
- Side buttons: only `Show()` frames Pandia hid itself (`hiddenByPandia`); Blizzard hides some on its own.
- Sticky: write `ChatTypeInfo[type].sticky` only when it differs from the current value. Every write taints that field, and `ChatFrameEditBox` reads it in `ResetChatType` before arithmetic on a header width that can be secret. With default settings Pandia must not write it.
- Turning clamp-to-edge off leaves Blizzard's insets alone.
- Do not replace Blizzard chat frames or message filters.

## Options

Unlike the other addons: the parent page holds the blurb and Reset, then **Display**, **History**, **Sticky** and the launcher's **Minimap**. The compartment opens Display. Dropdowns use `WowStyle1DropdownTemplate` with a cycle-button fallback.
