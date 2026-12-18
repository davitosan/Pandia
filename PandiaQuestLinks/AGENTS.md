# Pandia Quest Links

Appends colored, configurable status text after `|Hquest:…|h` chat links (failed / ready / on quest / completed / none).

## Notes

- Filter via `ChatFrameUtil.AddMessageEventFilter`; return `false, newMsg, …` to rewrite.
- Keep the hyperlink and any trailing `|r` intact: append after the `|r` when one follows, otherwise right after `|h`. A broken link stops being clickable.
- Filters run once per chat frame per message: bail out on secret text and on lines without `|Hquest:` (plain `find`) before any pattern work. Status strings are cached and rebuilt on option edits.
- Color UI: `ColorPickerFrame:SetupColorPickerAndShow` with a legacy fallback; hex is 6 digits.
- The `none` status stays off by default in `Defaults()`.
