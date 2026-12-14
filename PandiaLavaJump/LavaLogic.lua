-- Pure timing logic for Pandia Lava Jump: no WoW API, so tests/lava_logic_test.lua can
-- dofile it. All times are client GetTime() seconds.
--
-- Model: ground damage (lava, slime, fire) lands on a server tick about every 2s. Being
-- airborne when the tick lands avoids it. A hit is seen on the client at time A, so later
-- ticks are seen at A + k*P. To be in the air at the server tick, the jump has to reach the
-- server before it: press by A + k*P - lead. The caller builds lead from the measured delay
-- between the tick and the damage showing on the client, plus ping and the user's offset.
--
-- Accuracy: every on-beat hit re-anchors the phase, and the tick length P is learned from
-- the spacing of recent hits (the client sees ~2.02s, not 2.00), so the beat does not drift
-- while you dodge. Off-beat hits (a mob's fire spell) are ignored unless two of them agree.

local M = {}
PandiaLavaJumpLogic = M

M.DEFAULT_PERIOD = 2.0
M.MIN_PERIOD = 1.9
M.MAX_PERIOD = 2.15
M.SYNC_TOL = 0.25 -- a hit this close to a predicted tick re-anchors the beat
-- After a dodging streak the beat has run on the learned tick length alone, so a small error
-- in it adds up: the tolerance grows by DRIFT_TOL per tick since the last hit, up to
-- SYNC_TOL_MAX (well under half a tick, so the tick count stays unambiguous).
M.DRIFT_TOL = 0.015
M.SYNC_TOL_MAX = 0.6
M.AGREE_TOL = 0.15 -- two hits this close to k ticks apart agree with each other
M.GRACE = 0.4 -- how long after the expected hit a tick is graded
M.MAX_LEAD = 1.6
M.STALE_TICKS = 6 -- a hit after this many ticks with no hit or dodge starts a new session
M.MAX_HITS = 8
M.MAX_MARKS = 10
M.END_OUTS = 2 -- ticks in a row with no hit and feet on the ground: out of the lava
M.END_IDLE = 30 -- seconds with no hit and no dodge, whatever happens

local floor, abs = math.floor, math.abs

local function Clamp(v, lo, hi)
	if v < lo then
		return lo
	end
	if v > hi then
		return hi
	end
	return v
end
M.Clamp = Clamp

local function Round(x)
	return floor(x + 0.5)
end

-- Whole number of ticks between a and b, if b - a is close to one (1 to 4 ticks).
local function TicksBetween(a, b, period, tol)
	local dt = b - a
	local k = Round(dt / period)
	if k >= 1 and k <= 4 and abs(dt - k * period) <= tol then
		return k
	end
	return nil
end
M.TicksBetween = TicksBetween

function M.New(period)
	local p = tonumber(period)
	if not p or p < M.MIN_PERIOD or p > M.MAX_PERIOD then
		p = M.DEFAULT_PERIOD
	end
	return {
		period = p,
		anchor = nil, -- time of the last on-beat hit; nil while no session runs
		parity = 0, -- flips the slider direction so it keeps bouncing across re-anchors
		hits = {}, -- recent on-beat hit times, oldest first
		hitTicks = {}, -- the tick number of each of those hits
		cand = nil, -- an unconfirmed hit (off beat, or no session yet and not swimming)
		lastHit = nil,
		live = nil, -- last hit or dodge: a dodging streak keeps the session going
		nextDeadline = nil,
		lastCross = -math.huge,
		pDeadline = nil, -- a passed deadline waiting to be graded
		pFalling = false,
		marks = {}, -- ring of results: true = dodged, false = hit
		markHead = 0,
		markCount = 0,
		dodged = 0,
		hitCount = 0,
		outs = 0,
	}
end

-- How far a hit k ticks after the anchor may be from the prediction and still be on the beat.
function M.SyncTol(k)
	return Clamp(M.SYNC_TOL + M.DRIFT_TOL * ((k or 1) - 1), M.SYNC_TOL, M.SYNC_TOL_MAX)
end

-- Tick length from a chain of hits: total time over total ticks between them. With ticks
-- (each hit's tick number) it spans the oldest to the newest hit, so hits a long dodging
-- streak apart pin the length down far better than neighbours do.
function M.EstimatePeriod(hits, guess, ticks)
	if ticks and #hits >= 2 then
		local k = ticks[#ticks] - ticks[1]
		if k >= 1 then
			return Clamp((hits[#hits] - hits[1]) / k, M.MIN_PERIOD, M.MAX_PERIOD)
		end
		return guess
	end
	local sumDt, sumK = 0, 0
	for i = 2, #hits do
		local k = TicksBetween(hits[i - 1], hits[i], guess, M.SYNC_TOL)
		if k then
			sumDt = sumDt + (hits[i] - hits[i - 1])
			sumK = sumK + k
		end
	end
	if sumK == 0 then
		return guess
	end
	return Clamp(sumDt / sumK, M.MIN_PERIOD, M.MAX_PERIOD)
end

function M.PushMark(s, ok)
	s.markHead = s.markHead % M.MAX_MARKS + 1
	s.marks[s.markHead] = ok
	if s.markCount < M.MAX_MARKS then
		s.markCount = s.markCount + 1
	end
	if ok then
		s.dodged = s.dodged + 1
	else
		s.hitCount = s.hitCount + 1
	end
end

-- i = 1 is the oldest shown mark, i = markCount the newest.
function M.Mark(s, i)
	if i < 1 or i > s.markCount then
		return nil
	end
	local idx = (s.markHead - s.markCount + i - 1) % M.MAX_MARKS + 1
	return s.marks[idx]
end

local function PushHit(s, t, k)
	local hits, ticks = s.hits, s.hitTicks
	local n = #hits
	ticks[n + 1] = n > 0 and ticks[n] + (k or 1) or 0
	hits[n + 1] = t
	if n + 1 > M.MAX_HITS then
		table.remove(hits, 1)
		table.remove(ticks, 1)
	end
end

local function Start(s, first, t)
	for i = #s.hits, 1, -1 do
		s.hits[i] = nil
		s.hitTicks[i] = nil
	end
	if first then
		PushHit(s, first)
		PushHit(s, t, Round((t - first) / s.period))
	else
		PushHit(s, t)
	end
	s.period = M.EstimatePeriod(s.hits, s.period, s.hitTicks)
	s.anchor, s.lastHit, s.live, s.cand, s.chain = t, t, t, nil, nil
	s.parity, s.nextDeadline, s.lastCross, s.pDeadline = 0, nil, -math.huge, nil
	s.markHead, s.markCount, s.dodged, s.hitCount, s.outs = 0, 0, 0, 0, 0
	M.PushMark(s, false)
end

function M.Active(s)
	return s.anchor ~= nil
end

function M.Stop(s)
	s.anchor, s.cand, s.pDeadline, s.nextDeadline = nil, nil, nil, nil
end

-- A ground-damage hit seen at time t. trusted: we know it is ground damage (swimming), so a
-- single hit may start a session. need: hits on one beat before an untrusted start (default
-- 2; more in combat, where a mob's fire DoT also ticks every 2s but stops within ~8s).
-- Returns "start", "sync", "dup", "offbeat" or "candidate".
function M.Hit(s, t, trusted, need)
	if s.anchor and t - (s.live or s.anchor) > M.STALE_TICKS * s.period then
		M.Stop(s)
	end
	if not s.anchor then
		-- s.chain: untrusted hits so far, each a whole number of ticks after the one before.
		local chain = s.chain
		local last = chain and chain[#chain]
		if last and t - last < 0.5 * s.period then
			return "dup"
		end
		if trusted then
			Start(s, last, t)
			return "start"
		end
		if not (last and TicksBetween(last, t, s.period, M.AGREE_TOL)) then
			chain = {}
			s.chain = chain
		end
		chain[#chain + 1] = t
		if #chain >= (need or 2) then
			Start(s, chain[#chain - 1], t)
			return "start"
		end
		return "candidate"
	end
	local k = Round((t - s.anchor) / s.period)
	if k < 1 then
		return "dup"
	end
	local err = t - (s.anchor + k * s.period)
	if abs(err) > M.SyncTol(k) then
		local cand = s.cand
		if cand and TicksBetween(cand, t, s.period, M.AGREE_TOL) then
			-- Two off-beat hits agree: the beat we had was wrong (the session started on a
			-- mob's hit). Re-anchor on them, keep the slider going the same way.
			-- Keep the tick length: two hits are a poor measure of it.
			local parity, period = (s.parity + k) % 2, s.period
			local marks, head, count, dodged, hitCount = s.marks, s.markHead, s.markCount, s.dodged, s.hitCount
			Start(s, cand, t)
			s.parity, s.period = parity, period
			s.marks, s.markHead, s.markCount, s.dodged, s.hitCount = marks, head, count, dodged, hitCount
			return "sync"
		end
		s.cand = t
		return "offbeat"
	end
	PushHit(s, t, k)
	s.period = M.EstimatePeriod(s.hits, s.period, s.hitTicks)
	s.parity = (s.parity + k) % 2
	s.anchor, s.lastHit, s.live, s.cand = t, t, t, nil
	return "sync"
end

-- Per frame while a session runs. lead: seconds to press before the client-seen tick
-- (see top). window: length of the jump window in seconds, ending at the
-- deadline. isFalling: called once per passed deadline. Returns
--   x        slider position 0..1 (it reaches an end at each deadline)
--   inWindow true while it is time to jump
--   result   "dodged", "hit" or "out" once a passed tick is graded, else nil
--   f        fraction of the current tick elapsed, 0 just after a deadline, ->1 at the next
function M.Step(s, now, lead, window, isFalling)
	local P = s.period
	lead = Clamp(lead or 0, -0.5, M.MAX_LEAD)
	local base = s.anchor - lead
	local u = (now - base) / P
	local j = floor(u)
	local f = u - j
	local x = ((j + s.parity) % 2 == 0) and f or (1 - f)
	local deadline = base + (j + 1) * P
	local inWindow = deadline - now <= window

	if s.nextDeadline and now >= s.nextDeadline and s.nextDeadline - s.lastCross > 0.5 * P then
		s.lastCross = s.nextDeadline
		s.pDeadline = s.nextDeadline
		s.pFalling = isFalling and isFalling() and true or false
		s.pTol = M.SyncTol(Round((s.pDeadline + lead - s.anchor) / P))
	end
	s.nextDeadline = deadline

	local result
	local pd = s.pDeadline
	local tol = s.pTol or M.SYNC_TOL
	if pd and now >= pd + lead + math.max(M.GRACE, tol) then
		local expect = pd + lead
		s.gradeDeadline = pd
		s.gradeErr = s.lastHit and (s.lastHit - expect) or nil
		local hit = s.lastHit and abs(s.lastHit - expect) <= tol
		if hit then
			result = "hit"
		elseif s.pFalling then
			result = "dodged"
		else
			result = "out"
		end
		s.pDeadline = nil
		if result == "out" then
			s.outs = s.outs + 1
		else
			s.outs = 0
			if result == "dodged" then
				s.live = now
			end
			M.PushMark(s, result == "dodged")
		end
	end
	return x, inWindow, result, f
end

-- Vertical bounce: height above the bottom (0..1). The marker rises from the bottom after
-- each deadline, tops out mid tick and lands on the bottom at the next deadline, so the
-- jump window is one zone at the bottom, 2 * window / period of the bar tall.
function M.Height(f)
	return 1 - abs(2 * f - 1)
end

-- Self-calibration ------------------------------------------------------------------
-- Each graded tick where the player jumped gives one sample: the airborne interval [a, b]
-- (press to landing, seconds relative to the deadline before any learned shift) and whether
-- the tick was dodged. A dodge means the real "be airborne" moment T was inside [a, b]; a hit
-- means it was outside. Calibrate picks the T that agrees with the most samples, preferring
-- no change (0) and otherwise the smallest shift, pushed CAL_MARGIN further for safety.
M.CAL_MAX = 16 -- samples kept (saved between sessions)
M.CAL_MIN = 3 -- samples needed before the zone moves
M.CAL_RANGE = 50 -- grid half-width in CAL_STEP units (+-0.5s)
M.CAL_STEP = 0.01
M.CAL_MARGIN = 3 -- in CAL_STEP units

function M.AddSample(list, a, b, ok)
	list[#list + 1] = { a, b, ok and true or false }
	while #list > M.CAL_MAX do
		table.remove(list, 1)
	end
end

local function Score(list, t)
	local n = 0
	for i = 1, #list do
		local smp = list[i]
		local inside = t >= smp[1] and t <= smp[2]
		if inside == smp[3] then
			n = n + 1
		end
	end
	return n
end

-- Returns T in seconds (0 = the built-in timing is right; negative = the zone should end
-- earlier).
function M.Calibrate(list)
	if type(list) ~= "table" or #list < M.CAL_MIN then
		return 0
	end
	local step, R = M.CAL_STEP, M.CAL_RANGE
	local scores, best = {}, -1
	for i = -R, R do
		local sc = Score(list, i * step)
		scores[i] = sc
		if sc > best then
			best = sc
		end
	end
	if scores[0] == best then
		return 0
	end
	-- Nearest best point to 0, then CAL_MARGIN further while the score stays best.
	local pick
	for d = 1, R do
		if scores[-d] == best then
			pick = -d
			break
		elseif scores[d] == best then
			pick = d
			break
		end
	end
	local dir = pick < 0 and -1 or 1
	for _ = 1, M.CAL_MARGIN do
		local nxt = pick + dir
		if nxt < -R or nxt > R or scores[nxt] ~= best then
			break
		end
		pick = nxt
	end
	return pick * step
end

-- For a hit with a jump: "late" if the press came after T, "early" if the landing came
-- before it, else nil.
function M.Verdict(a, b, t)
	if a > t then
		return "late"
	elseif b < t then
		return "early"
	end
	return nil
end

-- The session is over: feet on the ground and no hits for a couple of ticks, or no hit and
-- no dodge for a long time.
-- Burns left by mob fire spells. A Fireball's impact is told apart by its combat text, but its
-- burn ticks are plain "DAMAGE" like lava (checked in game 2026-12-09). They tick every ~2.02s
-- counted from the impact, so each spell hit starts a track and fire hits on its beat are
-- dropped. A track ends once a tick is missed or after BURN_MAX. Lava on its own beat still
-- counts; only a lava tick that lands on a burn's beat is lost.
M.BURN_PERIOD = 2.02
M.BURN_TOL = 0.2
M.BURN_MAX = 16
M.BURN_SLOTS = 4

function M.AddBurn(list, t)
	list[#list + 1] = { start = t, last = t }
	if #list > M.BURN_SLOTS then
		table.remove(list, 1)
	end
end

-- True when a fire hit at t is the next tick of a tracked burn (that track moves on to t).
function M.IsBurnTick(list, t)
	for i = #list, 1, -1 do
		local b = list[i]
		if t - b.last > M.BURN_PERIOD + M.BURN_TOL or t - b.start > M.BURN_MAX then
			table.remove(list, i)
		end
	end
	for _, b in ipairs(list) do
		if math.abs(t - b.last - M.BURN_PERIOD) <= M.BURN_TOL then
			b.last = t
			return true
		end
	end
	return false
end

function M.ShouldEnd(s, now)
	if not s.anchor then
		return true
	end
	return s.outs >= M.END_OUTS or now - (s.live or s.anchor) > M.END_IDLE
end

return M
