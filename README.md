# Pandia

Small, lightweight World of Warcraft: Forever addons.

| Addon | What it does | CurseForge |
|-------|----------------|------------|
| **Pandia Chat** | Chat outline, shadow, font, fade, layout, sticky channels and side buttons, plus chat history saved between sessions | [pandia-chat](https://www.curseforge.com/wow/addons/pandia-chat) |
| **Pandia Lava Jump** | Metronome for lava, slime and fire on the ground: one beat per damage tick in five display styles, a ping-adjusted green jump zone with an optional sound, dodged / hit marks, test mode | [pandia-lava-jump](https://www.curseforge.com/wow/addons/pandia-lava-jump) |
| **Pandia Nameplates** | Class-colored target-of-target names, threat % and Rogue/Druid combo pips on enemy nameplates | [pandia-nameplates](https://www.curseforge.com/wow/addons/pandia-nameplates) |
| **Pandia Quest Links** | Your quest status after quest links in chat (localized, customizable text and color) | [pandia-quest-links](https://www.curseforge.com/wow/addons/pandia-quest-links) |
| **Pandia Quest Markers** | Raid-target icons and quest progress (7/10) on quest mob nameplates, custom tracked NPCs (open world), click-to-mark toast, optional sound | [pandia-quest-markers](https://www.curseforge.com/wow/addons/pandia-quest-markers) |

## Install

**CurseForge / WowUp:** install each Pandia addon you want (Forever client). Links are in the table above.

**Manual:** copy `PandiaChat`, `PandiaLavaJump`, `PandiaNameplates`, `PandiaQuestLinks`, and/or `PandiaQuestMarkers` into:

`World of Warcraft\_forever_\Interface\AddOns\`

Enable them at character select. Forever only (`## Interface: 16001`, `AllowLoadGameType: forever`).

Author release checklist: [docs/CURSEFORGE.md](docs/CURSEFORGE.md).

## Options

Esc → **Options** → **AddOns** → Pandia Chat / Lava Jump / Nameplates / Quest Links / Quest Markers. Each addon has one page per feature, with Minimap last:

- **Pandia Chat:** Display, History, Sticky chat, Minimap
- **Pandia Lava Jump:** Display, Timing, Alerts, Minimap
- **Pandia Nameplates:** Target-of-target, Threat, Combo points, Minimap
- **Pandia Quest Links:** Status text, Minimap
- **Pandia Quest Markers:** Marking, Nameplate progress, Sound, Custom NPCs, Minimap

No slash commands.

Each addon can also open options from its minimap button or the Blizzard Addon Compartment (both optional in that addon's options).

## Testing

Offline, no WoW client (CI uses `lua5.4`), from the repo root:

```bash
lua tests/toast_logic_test.lua   # click-to-mark toast layout and icon reservation
lua tests/quest_logic_test.lua   # quest tooltip work state, hostile vs friendly mark decision
lua tests/custom_npcs_test.lua   # custom NPC IDs, typed IDs / Wowhead links, tracked-NPC decision
lua tests/quest_links_test.lua   # status text placement after quest links
lua tests/chat_history_test.lua  # chat history encoding round trip
lua tests/lava_logic_test.lua    # lava jump timing and dodge grading
lua tests/plate_slots_test.lua   # shared nameplate slot layout
lua tests/smoke_test.lua -v      # all five addons against a WoW API mock
python3 tools/lint.py            # needs: pip install lupa
```

GitHub Actions runs the tests (job **tests / toast-logic**) and the linter (job **tests / lint**) on pull requests and pushes to `main`. To require them before merge: repo **Settings → Branches → Branch protection** on `main`, enable **Require status checks**, and select both jobs.

## License

[GPL-3.0-or-later](LICENSE)
