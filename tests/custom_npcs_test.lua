-- Offline tests for PandiaQuestMarkersCustomLogic. Run from repo root:
--   lua tests/custom_npcs_test.lua

local here = arg and arg[0] or "./custom_npcs_test.lua"
local dir = here:match("^(.*[/\\])") or ""
dofile(dir .. "../PandiaQuestMarkers/CustomLogic.lua")

local M = PandiaQuestMarkersCustomLogic
local fails = 0

local function check(name, got, want)
	if got ~= want then
		fails = fails + 1
		print(string.format("FAIL %s: got %s, want %s", name, tostring(got), tostring(want)))
	end
end

-- GUID parsing ---------------------------------------------------------------
check("creature id", M.NpcIdFromGUID("Creature-0-3767-1-12-1412-0000ABCDEF"), 1412)
check("vehicle id", M.NpcIdFromGUID("Vehicle-0-3767-530-28-25334-0000ABCDEF"), 25334)
check("player has no id", M.NpcIdFromGUID("Player-3767-0A1B2C3D"), nil)
check("pet has no id", M.NpcIdFromGUID("Pet-0-3767-1-12-1860-0100000001"), nil)
check("object has no id", M.NpcIdFromGUID("GameObject-0-3767-1-12-1731-0000ABCDEF"), nil)
check("nil guid", M.NpcIdFromGUID(nil), nil)
check("not a string", M.NpcIdFromGUID(42), nil)
check("short guid", M.NpcIdFromGUID("Creature-0-1"), nil)
check("zero id", M.NpcIdFromGUID("Creature-0-1-1-1-0-0000ABCDEF"), nil)

-- Input parsing --------------------------------------------------------------
check("plain id", M.ParseInput("12345"), 12345)
check("padded id", M.ParseInput("  77 "), 77)
check("wowhead link", M.ParseInput("https://www.wowhead.com/npc=1412/squirrel"), 1412)
check("wowhead classic link", M.ParseInput("https://www.wowhead.com/classic/npc=448/hogger"), 448)
check("words", M.ParseInput("Hogger"), nil)
check("mixed", M.ParseInput("12a"), nil)
check("zero", M.ParseInput("0"), nil)
check("empty", M.ParseInput(""), nil)
check("huge", M.ParseInput("99999999999"), nil)
check("nil input", M.ParseInput(nil), nil)

-- List -----------------------------------------------------------------------
local list = {}
local e = M.Add(list, 448, "Hogger")
check("add name", e.name, "Hogger")
check("add enabled", e.enabled, true)
check("tracked", M.Tracked(list, 448), e)
check("untracked id", M.Tracked(list, 1), nil)
check("nil id", M.Tracked(list, nil), nil)
check("nil list", M.Tracked(nil, 448), nil)
e.enabled = false
check("disabled not tracked", M.Tracked(list, 448), nil)
M.Add(list, 448, nil)
check("re-add enables", M.Tracked(list, 448) ~= nil, true)
check("re-add keeps name", list[448].name, "Hogger")
M.Add(list, 1412, "")
check("empty name not stored", list[1412].name, nil)
M.Add(list, 99, "abomination")
M.Add(list, 5, "Zed")

local sorted = M.Sorted(list)
check("sorted count", #sorted, 4)
check("sorted 1 case-insensitive", sorted[1].name, "abomination")
check("sorted 2", sorted[2].name, "Hogger")
check("sorted 3", sorted[3].name, "Zed")
check("unnamed last", sorted[4].id, 1412)
check("sorted empty", #M.Sorted(nil), 0)

-- Any enabled ---------------------------------------------------------------
check("any enabled: nil", M.AnyEnabled(nil), false)
check("any enabled: empty", M.AnyEnabled({}), false)
check("any enabled: only disabled", M.AnyEnabled({ [5] = { enabled = false } }), false)
check("any enabled: one on", M.AnyEnabled({ [5] = { enabled = false }, [6] = {} }), true)
check("any enabled: bad entries", M.AnyEnabled({ x = {}, [7] = true }), false)

-- Decision -------------------------------------------------------------------
local d = M.Apply({ ok = false, related = false, reason = "not_related" }, false)
check("custom marks", d.ok, true)
check("custom flag", d.custom, true)
check("custom reason", d.reason, "custom")
d = M.Apply({ ok = false, uncertain = true, related = true, questID = 7, reason = "hostile_unknown" }, false)
check("custom overrides uncertain", d.ok, true)
check("uncertain cleared", d.uncertain, nil)
check("quest id kept", d.questID, 7)
d = M.Apply({ ok = true, related = true, reason = "friendly_related" }, true)
check("tap denied skips", d.ok, false)
check("tap denied reason", d.reason, "custom_tap_denied")

if fails > 0 then
	print(fails .. " failed")
	os.exit(1)
end
print("ok")
