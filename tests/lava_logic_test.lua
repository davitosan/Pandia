-- Offline tests for PandiaLavaJumpLogic. Run from repo root:
--   lua tests/lava_logic_test.lua

local here = arg and arg[0] or "./lava_logic_test.lua"
local dir = here:match("^(.*[/\\])") or ""
dofile(dir .. "../PandiaLavaJump/LavaLogic.lua")

local M = PandiaLavaJumpLogic
local fails = 0

local function check(name, got, want)
	if got == want then
		return
	end
	fails = fails + 1
	print("FAIL " .. name .. ": got " .. tostring(got) .. " want " .. tostring(want))
end

local function near(name, got, want, tol)
	if type(got) == "number" and math.abs(got - want) <= (tol or 1e-6) then
		return
	end
	fails = fails + 1
	print("FAIL " .. name .. ": got " .. tostring(got) .. " want " .. tostring(want) .. " +-" .. tostring(tol))
end

local function yes()
	return true
end
local function no()
	return false
end

-- Run frames at 60 fps from t0 to t1; returns the last results seen and calls onResult.
local function run(s, t0, t1, lead, window, falling, onResult)
	local t = t0
	while t < t1 do
		local _, _, result = M.Step(s, t, lead, window, falling)
		if result and onResult then
			onResult(result, t)
		end
		t = t + 1 / 60
	end
	return t
end

-- Period from the in-game probe (2026-12-08): ticks seen 2.03, 2.02, 2.01s apart.
do
	local s = M.New()
	check("first trusted hit starts", M.Hit(s, 100.00, true), "start")
	check("next tick syncs", M.Hit(s, 102.03, true), "sync")
	M.Hit(s, 104.05, true)
	M.Hit(s, 106.06, true)
	near("learned period", s.period, 2.02, 0.001)
	check("hits counted as marks", s.markCount, 1)
end

-- Not swimming: one hit is only a candidate (could be a mob's fire spell); a second one a
-- whole number of ticks later confirms it.
do
	local s = M.New()
	check("untrusted hit is a candidate", M.Hit(s, 10, false), "candidate")
	check("no session yet", M.Active(s), false)
	check("same-tick duplicate ignored", M.Hit(s, 10.2, false), "dup")
	check("two ticks later starts", M.Hit(s, 14.04, false), "start")
	near("period from the pair", s.period, 2.02, 0.001)
	check("first two hits kept", #s.hits, 2)

	local s2 = M.New()
	M.Hit(s2, 10, false)
	check("off-spacing hit replaces candidate", M.Hit(s2, 11.1, false), "candidate")
	check("still no session", M.Active(s2), false)
end

-- Bad saved periods fall back to the default.
check("bad saved period", M.New(5).period, M.DEFAULT_PERIOD)
check("nil saved period", M.New(nil).period, M.DEFAULT_PERIOD)
near("good saved period", M.New(2.02).period, 2.02)

-- Slider: bounces end to end once per tick, reaching an end exactly at each deadline.
do
	local s = M.New(2)
	M.Hit(s, 100, true)
	local lead = 0.06
	local deadline = 100 + 2 - lead
	local xBefore, inBefore = M.Step(s, deadline - 0.01, lead, 0.5, no)
	near("reaches the right end at the deadline", xBefore, 1, 0.01)
	check("in window just before the deadline", inBefore, true)
	local xMid, inMid = M.Step(s, deadline - 1, lead, 0.5, no)
	near("halfway mid tick", xMid, 0.5, 0.01)
	check("not in window mid tick", inMid, false)
	local xAfter = M.Step(s, deadline + 0.2, lead, 0.5, no)
	near("bounces back after the deadline", xAfter, 0.9, 0.01)
	local _, inEdge = M.Step(s, deadline - 0.49, lead, 0.5, no)
	check("window opens 0.5s before", inEdge, true)
	local _, outEdge = M.Step(s, deadline - 0.51, lead, 0.5, no)
	check("window closed before that", outEdge, false)
end

-- Vertical bounce: on the bottom at each deadline, at the top mid tick.
do
	local s = M.New(2)
	M.Hit(s, 100, true)
	local lead = 0.06
	local deadline = 100 + 2 - lead
	local _, _, _, f = M.Step(s, deadline - 0.01, lead, 0.5, no)
	near("lands on the bottom at the deadline", M.Height(f), 0, 0.02)
	_, _, _, f = M.Step(s, deadline - 1, lead, 0.5, no)
	near("top mid tick", M.Height(f), 1, 0.01)
	_, _, _, f = M.Step(s, deadline + 0.2, lead, 0.5, no)
	near("rises after the deadline", M.Height(f), 0.2, 0.01)
	local _, inWin
	_, inWin, _, f = M.Step(s, deadline - 0.49, lead, 0.5, no)
	check("window is the bottom zone", inWin and M.Height(f) <= 2 * 0.5 / 2 + 1e-9, true)
end

-- Grading: airborne at the deadline and no hit = dodged; hit = hit; on the ground and no
-- hit = out, and two outs end the session.
do
	local s = M.New(2)
	M.Hit(s, 100, true)
	local lead, results = 0.06, {}
	local function rec(r)
		results[#results + 1] = r
	end
	run(s, 100, 104.5, lead, 0.5, yes, rec)
	check("two dodged ticks", table.concat(results, ","), "dodged,dodged")
	check("dodged counted", s.dodged, 2)
	-- Next tick hits us: it shows up ~lead after the deadline.
	results = {}
	run(s, 104.5, 106, lead, 0.5, no, rec)
	M.Hit(s, 106.0, true)
	run(s, 106, 106.6, lead, 0.5, no, rec)
	check("hit graded as hit", table.concat(results, ","), "hit")
	check("marks: hit, dodged, dodged, hit", tostring(M.Mark(s, 1)) .. tostring(M.Mark(s, 2)) .. tostring(M.Mark(s, 3)) .. tostring(M.Mark(s, 4)), "falsetruetruefalse")
	check("still in lava", M.ShouldEnd(s, 106.6), false)
	results = {}
	run(s, 106.6, 111, lead, 0.5, no, rec)
	check("out of the lava", table.concat(results, ","), "out,out")
	check("session ends", M.ShouldEnd(s, 111), true)
	check("outs are not marks", s.markCount, 4)
end

-- Large lead (tick delay ~0.72s + ping): the deadline comes well before the client-seen
-- tick, and the hit still grades against that tick.
do
	local s = M.New(2)
	M.Hit(s, 100, true)
	local lead, results = 0.78, {}
	local function rec(r)
		results[#results + 1] = r
	end
	run(s, 100, 101.5, lead, 0.3, yes, rec)
	local _, inWin = M.Step(s, 102 - lead - 0.1, lead, 0.3, yes)
	check("window before the early deadline", inWin, true)
	run(s, 101.0, 102, lead, 0.3, yes, rec)
	M.Hit(s, 102.01, true)
	run(s, 102, 102.6, lead, 0.3, yes, rec)
	run(s, 102.6, 104.6, lead, 0.3, yes, rec)
	check("large lead: hit then dodge", table.concat(results, ","), "hit,dodged")
end

-- No drift: with the learned 2.02s tick, ten dodged ticks later the deadline still sits
-- lead before the real tick. A plain 2.00s metronome would be 0.2s early by then.
do
	local s = M.New()
	local truePeriod, lead = 2.02, 0.061
	M.Hit(s, 50, true)
	M.Hit(s, 50 + truePeriod, true)
	local anchor = 50 + truePeriod
	local crossings = {}
	local t = anchor
	while t < anchor + 10 * truePeriod + 0.5 do
		M.Step(s, t, lead, 0.5, function()
			crossings[#crossings + 1] = t
			return true
		end)
		t = t + 1 / 120
	end
	local tenth = crossings[10]
	near("tenth deadline on time", tenth, anchor + 10 * truePeriod - lead, 0.02)
	check("ten dodges", s.dodged, 10)
end

-- A mob's off-beat fire hit during a session does not move the beat; two off-beat hits
-- that agree with each other do (the session had started on the wrong hit).
do
	local s = M.New(2)
	M.Hit(s, 100, false)
	M.Hit(s, 102, false)
	check("off-beat mob hit ignored", M.Hit(s, 103, true), "offbeat")
	near("anchor kept", s.anchor, 102)
	check("agreeing off-beat hit re-anchors", M.Hit(s, 105, true), "sync")
	near("new anchor", s.anchor, 105)
	check("marks kept across re-anchor", s.markCount, 1)
end

-- Direction keeps bouncing across a re-anchor after an odd number of silent ticks.
do
	local s = M.New(2)
	M.Hit(s, 100, true)
	local lead = 0
	local x1 = M.Step(s, 105.9, lead, 0.5, yes) -- third tick ahead: moving right->left? check sign
	local x2 = M.Step(s, 105.95, lead, 0.5, yes)
	local dirBefore = x2 > x1 and 1 or -1
	M.Hit(s, 106, true) -- k = 3
	local y1 = M.Step(s, 106.05, lead, 0.5, yes)
	local y2 = M.Step(s, 106.1, lead, 0.5, yes)
	local dirAfter = y2 > y1 and 1 or -1
	check("slider turns around at the tick after a re-anchor", dirAfter, -dirBefore)
end

-- A hit long after the last one starts a fresh session.
do
	local s = M.New(2)
	M.Hit(s, 100, true)
	check("stale hit starts over", M.Hit(s, 140, true), "start")
	check("fresh marks", s.markCount, 1)
end

-- Mark ring keeps the newest MAX_MARKS.
do
	local s = M.New(2)
	M.Hit(s, 0, true)
	for i = 1, M.MAX_MARKS + 3 do
		M.PushMark(s, i % 2 == 0)
	end
	check("ring size", s.markCount, M.MAX_MARKS)
	check("newest mark last", M.Mark(s, M.MAX_MARKS), (M.MAX_MARKS + 3) % 2 == 0)
	check("out of range", M.Mark(s, 0), nil)
end

check("lead clamped", select(1, M.Clamp(5, -0.5, M.MAX_LEAD)), M.MAX_LEAD)

-- Self-calibration: samples are airborne intervals relative to the built-in deadline.
do
	local list = {}
	near("no samples: no shift", M.Calibrate(list), 0)
	for _ = 1, 4 do
		M.AddSample(list, -0.30, 0.30, true)
	end
	near("dodges around the deadline keep it", M.Calibrate(list), 0)
	-- Server moment ~0.2s earlier: presses late in the zone get hit while airborne.
	local late = {}
	M.AddSample(late, -0.30, 0.30, true)
	M.AddSample(late, -0.10, 0.50, false)
	M.AddSample(late, -0.12, 0.48, false)
	local t = M.Calibrate(late)
	check("hits after the moment move the zone earlier (" .. t .. ")", t < -0.12 and t >= -0.30, true)
	check("verdict late", M.Verdict(-0.10, 0.50, t), "late")
	-- Zone too early: early presses land before the moment, late presses dodge.
	local early = {}
	M.AddSample(early, -0.25, 0.35, false)
	M.AddSample(early, -0.20, 0.40, false)
	M.AddSample(early, 0.05, 0.65, true)
	local te = M.Calibrate(early)
	check("landing before the moment moves the zone later (" .. te .. ")", te > 0.40 and te <= 0.65, true)
	check("verdict early", M.Verdict(-0.25, 0.35, te), "early")
	-- Two samples are not enough to move anything.
	local few = {}
	M.AddSample(few, -0.10, 0.50, false)
	M.AddSample(few, -0.10, 0.50, false)
	near("needs CAL_MIN samples", M.Calibrate(few), 0)
	-- The list keeps only the newest CAL_MAX samples.
	local many = {}
	for k = 1, M.CAL_MAX + 5 do
		M.AddSample(many, k, k + 1, true)
	end
	check("sample list capped", #many, M.CAL_MAX)
	check("oldest dropped", many[1][1], 6)
end

-- A dodging streak keeps the session alive past END_IDLE, and the next hit after it still
-- syncs instead of starting over.
do
	local s = M.New(2)
	M.Hit(s, 100, true)
	run(s, 100, 160, 0.06, 0.5, yes)
	check("dodging for a minute does not end it", M.ShouldEnd(s, 160), false)
	check("hit after a dodge streak syncs", M.Hit(s, 162.0, true), "sync")
	run(s, 162, 200, 0.06, 0.5, no)
	check("no hit and no dodge ends it", M.ShouldEnd(s, 200), true)
end

-- In combat a session needs more hits on one beat (a mob's fire DoT stops within ~8s).
do
	local s = M.New(2)
	local t = 100
	for k = 1, 5 do
		check("combat hit " .. k .. " waits", M.Hit(s, t, false, 6), "candidate")
		t = t + 2
	end
	check("sixth hit on the beat starts", M.Hit(s, t, false, 6), "start")
	local s2 = M.New(2)
	M.Hit(s2, 100, false, 6)
	M.Hit(s2, 102, false, 6)
	check("off-beat hit restarts the count", M.Hit(s2, 103.1, false, 6), "candidate")
	check("count restarted", #s2.chain, 1)
	check("swimming starts at once in combat", M.Hit(M.New(2), 50, true, 6), "start")
end

-- Burns: a Fireball at 363.29 ticked at 365.33 and 367.35 in game.
do
	local b = {}
	M.AddBurn(b, 363.29)
	check("first burn tick dropped", M.IsBurnTick(b, 365.33), true)
	check("lava off the beat counts", M.IsBurnTick(b, 366.30), false)
	check("second burn tick dropped", M.IsBurnTick(b, 367.35), true)
	check("a missed tick ends the track", M.IsBurnTick(b, 371.41), false)
	check("track removed", #b, 0)
	for i = 1, 6 do
		M.AddBurn(b, i)
	end
	check("tracks capped", #b, M.BURN_SLOTS)
	local c = {}
	M.AddBurn(c, 0)
	local t = 0
	for _ = 1, 7 do
		t = t + 2.02
		M.IsBurnTick(c, t)
	end
	check("tracks end after BURN_MAX", M.IsBurnTick(c, t + 2.02), false)
end

-- A miss after a minute of dodging: the learned tick length was a little short (2.01s against
-- a real 2.025s), so the beat is 0.45s behind. The hit still re-anchors, is graded a hit, and
-- the span from the first hit fixes the tick length.
do
	local s = M.New(2)
	local P = 2.025
	M.Hit(s, 100, true)
	M.Hit(s, 100 + P - 0.015, true)
	M.Hit(s, 100 + 2 * P - 0.03, true)
	near("short learned period", s.period, 2.01, 0.001)
	local results = {}
	local miss = 100 + 32 * P
	run(s, 100 + 2 * P, miss - 0.3, 0.06, 0.5, yes)
	run(s, miss - 0.3, miss, 0.06, 0.5, no, function(r) results[#results + 1] = r end)
	check("late miss re-anchors", M.Hit(s, miss, true), "sync")
	run(s, miss, miss + 1, 0.06, 0.5, no, function(r) results[#results + 1] = r end)
	check("late miss graded a hit", results[#results], "hit")
	near("period fixed by the long span", s.period, P, 0.002)
	check("mob hit half a tick off still ignored", M.Hit(s, miss + 3 * P + P / 2, true), "offbeat")
end

if fails > 0 then
	print(fails .. " failed")
	os.exit(1)
end
print("ok")
