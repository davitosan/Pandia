-- Offline tests for PandiaQuestMarkersQuestLogic. Run from repo root:
--   lua tests/quest_logic_test.lua

local here = arg and arg[0] or "./quest_logic_test.lua"
local dir = here:match("^(.*[/\\])") or ""
dofile(dir .. "../PandiaQuestMarkers/QuestLogic.lua")

local M = PandiaQuestMarkersQuestLogic
local fails = 0
local SECRET = {}
issecretvalue = function(v)
	return v == SECRET
end

local TYPES = { QuestObjective = "obj", QuestTitle = "title" }

local function check(name, got, want)
	if got == want then
		return
	end
	fails = fails + 1
	print("FAIL " .. name .. ": got " .. tostring(got) .. " want " .. tostring(want))
end

local function work(lines, isComplete)
	local state, reason = M.QuestWorkStateFromLines(lines, isComplete, false, TYPES)
	return state, reason
end

local state, reason = work({
	{ type = "obj", completed = false, leftText = "Boars" },
}, nil)
check("incomplete completed=false", state, true)
check("incomplete reason", reason, "incomplete_objective")

state, reason = work({
	{ type = "obj", completed = true, leftText = "Boars" },
}, nil)
check("finished completed=true", state, false)
check("finished reason", reason, "objectives_finished")

state, reason = work({
	{ type = "obj", numFulfilled = 2, numRequired = 2, leftText = "Boars" },
}, nil)
check("finished counts", state, false)

state, reason = work({
	{ type = "obj", leftText = "0 / 3 Boars" },
}, nil)
check("incomplete text", state, true)

state, reason = work({
	{ type = "obj", completed = SECRET, numFulfilled = SECRET, numRequired = SECRET, leftText = SECRET },
}, nil)
check("secret state", state, nil)
check("secret reason", reason, "objectives_secret")

state, reason = work({
	{ type = "title", id = 12, leftText = "A Simple Task" },
}, function(id)
	if id == 12 then
		return false
	end
	return nil
end)
check("title incomplete", state, true)
check("title incomplete reason", reason, "quest_not_complete")

state, reason = work({
	{ type = "title", id = 12, leftText = "A Simple Task" },
}, function()
	return true
end)
check("title complete", state, false)
check("title complete reason", reason, "quest_complete")

-- Ready for turn-in: an unfinished row under it (group member) is not our work.
local wolf = {
	{ type = "title", id = 7, leftText = "Wolves" },
	{ type = "obj", completed = true, leftText = "Wolf Meat: 8/8" },
	{ type = "obj", completed = false, leftText = "Wolf Meat: 3/8" },
}
local function sevenDone(id)
	return id == 7
end
check("complete quest ignores rows", (work(wolf, sevenDone)), false)
check("incomplete quest keeps rows", (work(wolf, function()
	return false
end)), true)
-- The same mob can still be needed by a second quest.
wolf[#wolf + 1] = { type = "title", id = 8, leftText = "Pelts" }
wolf[#wolf + 1] = { type = "obj", completed = false, leftText = "Pelts: 0/5" }
local w8, _, _, id8 = M.QuestWorkStateFromLines(wolf, sevenDone, false, TYPES)
check("second quest still work", w8, true)
check("second quest id", id8, 8)

state, reason = work({
	{ type = "other", leftText = "Hello" },
}, nil)
check("no quest lines", state, nil)
check("no quest lines reason", reason, "no_quest_tooltip_lines")

state, reason = M.QuestWorkStateFromLines(nil, nil, false, TYPES)
check("nil lines", reason, "no_tooltip_data")

local d = M.Decide(true, false, false, "quest_complete")
check("friendly turn-in ok", d.ok, true)
check("friendly turn-in reason", d.reason, "friendly_related")
check("friendly turn-in uncertain", d.uncertain, nil)

d = M.Decide(true, true, true, "incomplete_objective")
check("hostile incomplete ok", d.ok, true)
check("hostile incomplete reason", d.reason, "hostile_incomplete_objective")

d = M.Decide(true, true, false, "objectives_finished")
check("hostile finished ok", d.ok, false)
check("hostile finished reason", d.reason, "hostile_skip_objectives_finished")
check("hostile finished uncertain", d.uncertain, nil)

d = M.Decide(true, true, nil, "objectives_secret")
check("hostile secret ok", d.ok, false)
check("hostile secret uncertain", d.uncertain, true)
check("hostile secret reason", d.reason, "hostile_unknown_objectives_secret")

d = M.Decide(false, true, true, "incomplete_objective")
check("unrelated ok", d.ok, false)
check("unrelated reason", d.reason, "not_related")

d = M.Decide(true, true, true, "incomplete_objective", true)
check("tap denied ok", d.ok, false)
check("tap denied reason", d.reason, "tap_denied")
check("tap denied uncertain", d.uncertain, nil)

d = M.Decide(true, false, false, "quest_complete", true)
check("tap denied friendly ok", d.ok, false)
check("tap denied friendly reason", d.reason, "tap_denied")

-- Progress text for the nameplate name.
local PT = { QuestObjective = "obj", QuestTitle = "title", QuestPlayer = "player" }
local function progressOf(lines, isComplete, me)
	return (select(5, M.QuestWorkStateFromLines(lines, isComplete, false, PT, { playerName = me })))
end
check("progress from counts", progressOf({ { type = "obj", numFulfilled = 7, numRequired = 10 } }), "7/10")
check("progress from text", progressOf({ { type = "obj", completed = false, leftText = "7/10 Kobold Worker slain" } }), "7/10")
check("progress skips finished row", progressOf({
	{ type = "obj", leftText = "8/8 Meat" },
	{ type = "obj", leftText = "2/5 Pelts" },
}), "2/5")
check("no progress when done", progressOf({ { type = "obj", leftText = "10/10 Kobold" } }), nil)
check("no progress for 0/1", progressOf({ { type = "obj", leftText = "0/1 Boss slain" } }), nil)
check("no progress when secret", progressOf({ { type = "obj", completed = false, leftText = SECRET } }), nil)
check("progress skips group member", progressOf({
	{ type = "title", id = 9, leftText = "Cleanup" },
	{ type = "player", leftText = "Friend" },
	{ type = "obj", leftText = "1/10 Kobold" },
	{ type = "player", leftText = "Me" },
	{ type = "obj", leftText = "7/10 Kobold" },
}, nil, "Me"), "7/10")

-- Kill or collect.
local objs = {
	{ text = "3/8 Wolf Meat", type = "item", numFulfilled = 3, numRequired = 8 },
	{ text = "3/10 Wolf slain", type = "monster", numFulfilled = 3, numRequired = 10 },
}
check("kind by text", M.ObjectiveKind(objs, { leftText = "- 3/10 Wolf slain" }, 3, 10), "monster")
check("kind by counts", M.ObjectiveKind(objs, { leftText = "Wolf Meat: 3/8" }, 3, 8), "item")
check("kind unsure", M.ObjectiveKind(objs, { leftText = "Other: 1/4" }, 1, 4), nil)
check("kind only type", M.ObjectiveKind({ objs[1] }, { leftText = "Meat: 2/8" }, 2, 8), "item")
check("kind ambiguous counts", M.ObjectiveKind({
	{ text = "a", type = "item", numFulfilled = 1, numRequired = 5 },
	{ text = "b", type = "monster", numFulfilled = 1, numRequired = 5 },
}, { leftText = SECRET }, 1, 5), nil)
check("kind no list", M.ObjectiveKind(false, { leftText = "x" }, 1, 5), nil)
local ICONS = { item = "B ", monster = "S " }
local function both(lines, show)
	return (select(5, M.QuestWorkStateFromLines(lines, nil, false, PT, { show = show, icons = ICONS, getObjectives = function(id)
		return id == 9 and objs or id == 10 and { { text = "2/10 Kobold slain", type = "monster", numFulfilled = 2, numRequired = 10 } }
	end })))
end
check("icon from kind", both({
	{ type = "title", id = 9, leftText = "Wolves" },
	{ type = "obj", completed = false, leftText = "3/8 Wolf Meat" },
}), "B 3/8")
check("kill and drop together", both({
	{ type = "title", id = 10, leftText = "Ridge" },
	{ type = "obj", completed = false, leftText = "2/10 Kobold slain" },
	{ type = "title", id = 9, leftText = "Wolves" },
	{ type = "obj", completed = false, leftText = "3/8 Wolf Meat" },
}), "S 2/10  B 3/8")
check("finished part drops out", both({
	{ type = "title", id = 10, leftText = "Ridge" },
	{ type = "obj", completed = true, leftText = "10/10 Kobold slain" },
	{ type = "title", id = 9, leftText = "Wolves" },
	{ type = "obj", completed = false, leftText = "3/8 Wolf Meat" },
}), "B 3/8")
local MIXED = {
	{ type = "title", id = 10, leftText = "Ridge" },
	{ type = "obj", completed = false, leftText = "2/10 Kobold slain" },
	{ type = "title", id = 9, leftText = "Wolves" },
	{ type = "obj", completed = false, leftText = "3/8 Wolf Meat" },
	{ type = "title", id = 11, leftText = "Other" },
	{ type = "obj", completed = false, leftText = "1/4 Thing" },
}
check("show all", both(MIXED, "all"), "S 2/10  B 3/8  1/4")
check("show kills only", both(MIXED, "monster"), "S 2/10")
check("show drops only", both(MIXED, "item"), "B 3/8")
check("show lowest only", both(MIXED, "lowest"), "S 2/10")
check("lowest is a share, not a count", both({
	{ type = "title", id = 10, leftText = "Ridge" },
	{ type = "obj", completed = false, leftText = "2/10 Kobold slain" },
	{ type = "title", id = 11, leftText = "Other" },
	{ type = "obj", completed = false, leftText = "1/4 Thing" },
}, "lowest"), "S 2/10")
check("lowest counts an untouched one", both({
	{ type = "title", id = 10, leftText = "Ridge" },
	{ type = "obj", completed = false, leftText = "2/10 Kobold slain" },
	{ type = "title", id = 11, leftText = "Other" },
	{ type = "obj", completed = false, leftText = "0/4 Thing" },
}, "lowest"), "0/4")
check("nothing of that kind", both({
	{ type = "title", id = 9, leftText = "Wolves" },
	{ type = "obj", completed = false, leftText = "3/8 Wolf Meat" },
}, "monster"), nil)
check("unmatched part has no icon", both({
	{ type = "title", id = 11, leftText = "Other" },
	{ type = "obj", completed = false, leftText = "1/4 Thing" },
}), "1/4")

if fails > 0 then
	print(fails .. " failed")
	os.exit(1)
end
print("ok")
