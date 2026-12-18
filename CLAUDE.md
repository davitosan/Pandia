# CLAUDE.md

@AGENTS.md

Each addon folder has a `CLAUDE.md` that imports its own `AGENTS.md`, so those notes load when you work there. Change rules in the `AGENTS.md` files, not in the `CLAUDE.md` files.

## Commands

No build step: WoW loads the files directly. Testing in game means `/reload` in the Forever client.

Offline tests (plain Lua; CI uses `lua5.4`), from the repo root:

```bash
lua tests/toast_logic_test.lua
lua tests/quest_logic_test.lua
lua tests/custom_npcs_test.lua
lua tests/quest_links_test.lua
lua tests/chat_history_test.lua
lua tests/lava_logic_test.lua
lua tests/plate_slots_test.lua
lua tests/smoke_test.lua -v      # all addons against tests/wow_mock.lua; not the client
python3 tools/lint.py            # needs: pip install lupa
```

Each file runs on its own and exits 1 on failure. `.luacheckrc` is for editors; CI does not run luacheck.
