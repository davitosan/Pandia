-- Offline tests for the shared nameplate slot layout in PandiaPlateSlots.lua. Run from repo root:
--   lua tests/plate_slots_test.lua

local here = arg and arg[0] or "./plate_slots_test.lua"
local dir = here:match("^(.*[/\\])") or ""
assert(loadfile(dir .. "../PandiaQuestMarkers/PandiaPlateSlots.lua"))("Test")
local S = PandiaPlateSlots
-- Orders the addons pass: Nameplates pips 10, threat 20, target 30; Quest Markers progress 40.
local ORDER = { pips = 10, threat = 20, target = 30, progress = 40 }

local fails = 0
local function check(name, got, want)
	if got == want then
		return
	end
	fails = fails + 1
	print("FAIL " .. name .. ": got " .. tostring(got) .. " want " .. tostring(want))
end

local POSITIONS = { "TOPLEFT", "TOP", "TOPRIGHT", "LEFT", "RIGHT", "BOTTOMLEFT", "BOTTOM", "BOTTOMRIGHT" }
local KEYS = { "target", "pips", "threat", "progress" }
local BAR_H = 13

-- left, bottom, right, top with the bar's bottom left at 0, 0.
local function rect(s, env)
	local w, h = s.w, s.h
	if s.side == "LEFT" then
		return s.x - w, (BAR_H - h) / 2, s.x, (BAR_H + h) / 2
	elseif s.side == "RIGHT" then
		return env.barW + s.x, (BAR_H - h) / 2, env.barW + s.x + w, (BAR_H + h) / 2
	end
	local x = s.x0 + s.x
	local y = s.side == "TOP" and BAR_H + s.y or s.y - h
	return x, y, x + w, y + h
end

local function overlap(a, b, env)
	local al, ab, ar, at = rect(a, env)
	local bl, bb, br, bt = rect(b, env)
	return al < br and bl < ar and ab < bt and bb < at
end

-- Every position combination, with and without Blizzard's elements, short and long names.
local ENVS = {
	{ barW = 133, top = 2, bottom = 2, left = 4, right = 4, debuffW = 0, debuffH = 0 },
	{ barW = 133, top = 18, bottom = 20, left = 46, right = 75, debuffW = 25, debuffH = 25 },
	{ barW = 133, top = 18, bottom = 20, left = 46, right = 75, debuffW = 250, debuffH = 25 },
}
local combos, clashes, short = 0, 0, 0
for _, env in ipairs(ENVS) do
	for _, nameW in ipairs({ 30, 80, 160 }) do
		for _, target in ipairs(POSITIONS) do
			for _, pips in ipairs(POSITIONS) do
				for _, progress in ipairs(POSITIONS) do
					for _, threat in ipairs(POSITIONS) do
						local side = pips == "LEFT" or pips == "RIGHT"
						local slots = {
							target = { on = true, order = ORDER.target, pos = target, w = nameW, h = 12 },
							pips = { on = true, order = ORDER.pips, pos = pips, w = side and 11 or 64, h = side and 64 or 11 },
							threat = { on = true, order = ORDER.threat, pos = threat, w = 30, h = 12 },
							progress = { on = true, order = ORDER.progress, pos = progress, w = 46, h = 14 },
						}
						S.Stack(slots, env)
						combos = combos + 1
						for i = 1, #KEYS do
							local s = slots[KEYS[i]]
							for j = i + 1, #KEYS do
								local o = slots[KEYS[j]]
								if s.side == o.side and overlap(s, o, env) then
									clashes = clashes + 1
								end
							end
							local l, b, r, t = rect(s, env)
							local clear = (s.side == "TOP" and b >= BAR_H + env.top) or (s.side == "BOTTOM" and t <= -env.bottom)
								or (s.side == "LEFT" and r <= -env.left) or (s.side == "RIGHT" and l >= env.barW + env.right)
							-- Debuffs: over them, or beside them.
							if s.side == "TOP" and l < env.debuffW and r > 0 and b < BAR_H + env.top + env.debuffH then
								clear = false
							end
							if not clear then
								short = short + 1
							end
						end
					end
				end
			end
		end
	end
end
check("combinations covered", combos, 3 * 3 * 4096)
check("no element overlaps another on its side", clashes, 0)
check("every element clears Blizzard's", short, 0)

local env = ENVS[1]
local function place(a, b)
	local slots = {
		target = { on = true, order = ORDER.target, pos = a, w = 60, h = 12 },
		progress = { on = true, order = ORDER.progress, pos = b, w = 46, h = 14 },
	}
	S.Stack(slots, env)
	return slots
end
check("opposite corners that fit share a row", place("BOTTOMLEFT", "BOTTOMRIGHT").progress.y, -2)
check("same corner stacks", place("BOTTOM", "BOTTOM").progress.y, -17)
check("target name stays closest", place("BOTTOM", "BOTTOM").target.y, -2)
check("left stacks outward", place("LEFT", "LEFT").progress.x, -67)

-- One debuff at the left edge: only elements above it move up.
env = ENVS[2]
check("centered beside one debuff stays down", place("BOTTOM", "TOP").progress.y, 18)
check("left above one debuff moves up", place("BOTTOM", "TOPLEFT").progress.y, 43)
check("right beside one debuff stays down", place("BOTTOM", "TOPRIGHT").progress.y, 18)
env = ENVS[3]
check("full debuff row lifts everything", place("BOTTOM", "TOPRIGHT").progress.y, 43)
env = ENVS[1]

-- A slot that is off takes no room.
local slots = place("BOTTOM", "BOTTOM")
slots.target.on = false
S.Stack(slots, env)
check("hidden slot frees its room", slots.progress.y, -2)

-- Order out from the bar: pips, target name, progress.
local order = { pips = { on = true, order = ORDER.pips, pos = "RIGHT", w = 11, h = 64 }, target = { on = true, order = ORDER.target, pos = "RIGHT", w = 60, h = 12 } }
S.Stack(order, env)
check("pips closest to the bar", order.pips.x, 4)
check("target name past the pips", order.target.x, 18)

-- Slots written by 1.0.8 copies carry no order: the known keys keep their old places.
local legacy = {
	progress = { on = true, pos = "BOTTOM", w = 46, h = 14 },
	pips = { on = true, pos = "BOTTOM", w = 64, h = 11 },
	target = { on = true, pos = "BOTTOM", w = 60, h = 12 },
}
S.Stack(legacy, env)
check("legacy pips closest", legacy.pips.y, -2)
check("legacy target next", legacy.target.y, -16)
check("legacy progress outermost", legacy.progress.y, -31)
-- A key this copy never heard of stacks by the order it carries.
legacy.glow = { on = true, order = 5, pos = "BOTTOM", w = 64, h = 10 }
S.Stack(legacy, env)
check("new key with a low order goes first", legacy.glow.y, -2)
check("others move out past it", legacy.pips.y, -15)

-- Versioned global: an older or equal copy keeps the loaded one; a newer one upgrades the same
-- table in place, so references held by callers see the new functions.
local held, stack = PandiaPlateSlots, PandiaPlateSlots.Stack
assert(loadfile(dir .. "../PandiaNameplates/PandiaPlateSlots.lua"))("Again")
check("same version does not replace", PandiaPlateSlots == held and PandiaPlateSlots.Stack == stack, true)
held.version = 0
assert(loadfile(dir .. "../PandiaNameplates/PandiaPlateSlots.lua"))("Newer")
check("newer copy upgrades in place", PandiaPlateSlots == held and held.version > 0 and held.Stack ~= stack, true)
held.version = 999
local before = held.Stack
assert(loadfile(dir .. "../PandiaNameplates/PandiaPlateSlots.lua"))("Older")
check("older copy leaves the newer one", held.Stack == before and held.version == 999, true)

if fails > 0 then
	print(fails .. " failed")
	os.exit(1)
end
print("ok")
