-- Offline tests for the nameplate slot layout in PandiaKit.lua. Run from repo root:
--   lua tests/plate_slots_test.lua

local here = arg and arg[0] or "./plate_slots_test.lua"
local dir = here:match("^(.*[/\\])") or ""
assert(loadfile(dir .. "../PandiaQuestMarkers/PandiaKit.lua"))("Test")
local K = PandiaKit.Test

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
							target = { on = true, pos = target, w = nameW, h = 12 },
							pips = { on = true, pos = pips, w = side and 11 or 64, h = side and 64 or 11 },
							threat = { on = true, pos = threat, w = 30, h = 12 },
							progress = { on = true, pos = progress, w = 46, h = 14 },
						}
						K.StackSlots(slots, env)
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
		target = { on = true, pos = a, w = 60, h = 12 },
		progress = { on = true, pos = b, w = 46, h = 14 },
	}
	K.StackSlots(slots, env)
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
K.StackSlots(slots, env)
check("hidden slot frees its room", slots.progress.y, -2)

-- Order out from the bar: pips, target name, progress.
local order = { pips = { on = true, pos = "RIGHT", w = 11, h = 64 }, target = { on = true, pos = "RIGHT", w = 60, h = 12 } }
K.StackSlots(order, env)
check("pips closest to the bar", order.pips.x, 4)
check("target name past the pips", order.target.x, 18)

if fails > 0 then
	print(fails .. " failed")
	os.exit(1)
end
print("ok")
