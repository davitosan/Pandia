-- Display styles for the metronome. Each style draws the same two facts the timing logic
-- gives every frame: how far through the tick we are (f, 0 just after a deadline, ->1 at the
-- next) and whether it is time to jump. Styles are built lazily, once, into their own holder
-- frame under the shared root; switching style only hides one holder and shows another.
--
-- View interface:
--   view.frame                      holder frame (sized; the root centers it)
--   view.jump                       { point, relPoint, x, y } for the JUMP text, relative to the holder
--   view:Zone(frac)                 window length / tick length (0..1), on settings or tick change
--   view:Update(f, x, inWindow, P)  per frame: x is the side-to-side position (0..1)
--   view:SetActive(on)              only when the window opens or closes

local _, ns = ...
local Logic = PandiaLavaJumpLogic
local L = PandiaLavaJumpLocale

local floor = math.floor
local TEX = "Interface\\AddOns\\PandiaLavaJump\\"
local GREEN = { 0.25, 0.9, 0.35 }
local LAVA = { 1, 0.48, 0.1 }
local ZONE_IDLE, ZONE_ACTIVE = 0.35, 0.9

ns.STYLE_ORDER = { "bounce", "side", "ring", "fill", "pulse", "scroll" }
ns.STYLE_LABEL = {
	bounce = function() return L.STYLE_BOUNCE end,
	side = function() return L.STYLE_SIDE end,
	ring = function() return L.STYLE_RING end,
	fill = function() return L.STYLE_FILL end,
	pulse = function() return L.STYLE_PULSE end,
	scroll = function() return L.STYLE_SCROLL end,
}

local function Holder(root, w, h)
	local f = CreateFrame("Frame", nil, root)
	f:SetSize(w, h)
	f:SetPoint("CENTER")
	f:Hide()
	return f
end

local function Rect(parent, layer, w, h, r, g, b, a)
	local t = parent:CreateTexture(nil, layer)
	t:SetSize(w, h)
	t:SetColorTexture(r, g, b, a or 1)
	return t
end

-- A track with a black border, centered in the holder.
local function Track(holder, w, h)
	local border = Rect(holder, "BACKGROUND", w + 4, h + 4, 0, 0, 0, 0.9)
	border:SetPoint("CENTER")
	local track = Rect(holder, "BORDER", w, h, 0.1, 0.1, 0.1, 0.85)
	track:SetPoint("CENTER")
	return track
end

local function Zone(holder, w, h)
	local z = Rect(holder, "ARTWORK", w, h, GREEN[1], GREEN[2], GREEN[3], 1)
	z:SetAlpha(ZONE_IDLE)
	return z
end

local function Marker(holder, w, h)
	local m = Rect(holder, "OVERLAY", w, h, 1, 1, 1, 1)
	return m
end

local function MarkerActive(m, on)
	if on then
		m:SetColorTexture(0.45, 1, 0.45, 1)
	else
		m:SetColorTexture(1, 1, 1, 1)
	end
end

local function Circle(holder, layer, file, size)
	local t = holder:CreateTexture(nil, layer)
	t:SetTexture(TEX .. file)
	t:SetSize(size, size)
	t:SetPoint("CENTER")
	return t
end

local build = {}

-- 1. Bounce: vertical bar, the marker rises and lands on the bottom at each deadline.
function build.bounce(root)
	local W, H = 14, 220
	local v = { frame = Holder(root, 40, H + 4), jump = { "LEFT", "BOTTOMRIGHT", 4, 30 } }
	local track = Track(v.frame, W, H)
	local zone = Zone(v.frame, W, 10)
	zone:SetPoint("BOTTOM", track, "BOTTOM")
	local marker = Marker(v.frame, 30, 5)
	marker:SetPoint("CENTER", track, "BOTTOM", 0, 0)
	function v:Zone(frac)
		zone:SetHeight(Logic.Clamp(2 * frac, 0.05, 0.9) * H)
	end
	function v:Update(f)
		marker:SetPoint("CENTER", track, "BOTTOM", 0, Logic.Height(f) * H)
	end
	function v:SetActive(on)
		zone:SetAlpha(on and ZONE_ACTIVE or ZONE_IDLE)
		MarkerActive(marker, on)
	end
	return v
end

-- 2. Side to side: horizontal slider, an end reached at each deadline, a zone at both ends.
function build.side(root)
	local W, H = 240, 12
	local v = { frame = Holder(root, W + 4, 30), jump = { "BOTTOM", "TOP", 0, 10 } }
	local track = Track(v.frame, W, H)
	local zoneL, zoneR = Zone(v.frame, 10, H), Zone(v.frame, 10, H)
	zoneL:SetPoint("LEFT", track, "LEFT")
	zoneR:SetPoint("RIGHT", track, "RIGHT")
	local marker = Marker(v.frame, 5, 26)
	marker:SetPoint("CENTER", track, "LEFT", 0, 0)
	function v:Zone(frac)
		local w = Logic.Clamp(frac, 0.04, 0.45) * W
		zoneL:SetWidth(w)
		zoneR:SetWidth(w)
	end
	function v:Update(_, x)
		marker:SetPoint("CENTER", track, "LEFT", x * W, 0)
	end
	function v:SetActive(on)
		zoneL:SetAlpha(on and ZONE_ACTIVE or ZONE_IDLE)
		zoneR:SetAlpha(on and ZONE_ACTIVE or ZONE_IDLE)
		MarkerActive(marker, on)
	end
	return v
end

-- 3. Closing ring: a white ring shrinks onto the green target ring once per tick and meets
-- it at the deadline. A faint ring shows where the jump window starts.
function build.ring(root)
	local TARGET, START = 72, 168
	local v = { frame = Holder(root, START, START), jump = { "CENTER", "CENTER", 0, 0 } }
	local target = Circle(v.frame, "ARTWORK", "ring", TARGET)
	target:SetVertexColor(GREEN[1], GREEN[2], GREEN[3], 0.9)
	local windowRing = Circle(v.frame, "BORDER", "ring", TARGET)
	windowRing:SetVertexColor(GREEN[1], GREEN[2], GREEN[3], 0.25)
	local approach = Circle(v.frame, "OVERLAY", "ring", START)
	approach:SetVertexColor(1, 1, 1, 1)
	function v:Zone(frac)
		local s = TARGET + (START - TARGET) * Logic.Clamp(frac, 0.04, 0.9)
		windowRing:SetSize(s, s)
	end
	function v:Update(f)
		local s = TARGET + (START - TARGET) * (1 - f)
		approach:SetSize(s, s)
	end
	function v:SetActive(on)
		if on then
			approach:SetVertexColor(0.45, 1, 0.45, 1)
		else
			approach:SetVertexColor(1, 1, 1, 1)
		end
		target:SetAlpha(on and 1 or 0.9)
	end
	return v
end

-- 4. Fill and reset: a lava bar fills once per tick and empties at the deadline, with a
-- countdown to the end. The green zone is the last part of the bar.
function build.fill(root)
	local W, H = 240, 16
	local v = { frame = Holder(root, W + 4, 30), jump = { "BOTTOM", "TOP", 0, 10 } }
	local track = Track(v.frame, W, H)
	local zone = Zone(v.frame, 10, H)
	zone:SetPoint("RIGHT", track, "RIGHT")
	local fill = Rect(v.frame, "ARTWORK", 1, H, LAVA[1], LAVA[2], LAVA[3], 0.95)
	fill:SetPoint("LEFT", track, "LEFT")
	local count = v.frame:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
	count:SetPoint("LEFT", track, "RIGHT", 8, 0)
	local shownTenth
	function v:Zone(frac)
		zone:SetWidth(Logic.Clamp(frac, 0.04, 0.6) * W)
	end
	function v:Update(f, _, _, P)
		fill:SetWidth(math.max(1, f * W))
		local tenth = floor((1 - f) * P * 10 + 0.5)
		if tenth ~= shownTenth then
			shownTenth = tenth
			count:SetFormattedText("%.1fs", tenth / 10)
		end
	end
	function v:SetActive(on)
		zone:SetAlpha(on and ZONE_ACTIVE or ZONE_IDLE)
		if on then
			fill:SetColorTexture(0.45, 1, 0.45, 0.95)
		else
			fill:SetColorTexture(LAVA[1], LAVA[2], LAVA[3], 0.95)
		end
	end
	return v
end

-- 5. Pulse: a dot swells as the tick nears and turns green to jump. Smallest footprint.
function build.pulse(root)
	local MIN, MAX = 22, 80
	local v = { frame = Holder(root, MAX, MAX), jump = { "BOTTOM", "TOP", 0, 2 } }
	local dot = Circle(v.frame, "ARTWORK", "dot", MIN)
	dot:SetVertexColor(LAVA[1], LAVA[2], LAVA[3], 0.9)
	function v:Zone() end
	function v:Update(f)
		local s = MIN + (MAX - MIN) * f
		dot:SetSize(s, s)
	end
	function v:SetActive(on)
		if on then
			dot:SetVertexColor(0.45, 1, 0.45, 1)
		else
			dot:SetVertexColor(LAVA[1], LAVA[2], LAVA[3], 0.9)
		end
	end
	return v
end

-- 6. Scrolling beats: upcoming ticks scroll left into a fixed jump line, a tick reaching
-- the line at its deadline. The green band right of the line is the jump window.
function build.scroll(root)
	local W, H, LINE_X, SPACING, DOT = 270, 30, 24, 96, 18
	local v = { frame = Holder(root, W, H), jump = { "BOTTOM", "TOP", 0, 8 } }
	local lane = Rect(v.frame, "BACKGROUND", W, 2, 0.5, 0.5, 0.5, 0.8)
	lane:SetPoint("LEFT", v.frame, "LEFT")
	local zone = Zone(v.frame, 10, H - 6)
	zone:SetPoint("LEFT", v.frame, "LEFT", LINE_X, 0)
	local line = Marker(v.frame, 4, H + 4)
	line:SetPoint("CENTER", v.frame, "LEFT", LINE_X, 0)
	local beats = {}
	for k = 1, 3 do
		local b = Circle(v.frame, "OVERLAY", "dot", DOT)
		b:SetVertexColor(LAVA[1], LAVA[2], LAVA[3], 1)
		beats[k] = b
	end
	function v:Zone(frac)
		zone:SetWidth(Logic.Clamp(frac, 0.04, 0.9) * SPACING)
	end
	function v:Update(f)
		local left = 1 - f
		for k = 1, 3 do
			local x = LINE_X + (left + k - 1) * SPACING
			local b = beats[k]
			if x <= W - DOT / 2 then
				b:SetPoint("CENTER", v.frame, "LEFT", x, 0)
				b:Show()
			else
				b:Hide()
			end
		end
	end
	function v:SetActive(on)
		zone:SetAlpha(on and ZONE_ACTIVE or ZONE_IDLE)
		MarkerActive(line, on)
	end
	return v
end

local views = {}

function ns.ValidStyle(key)
	return build[key] and key or "bounce"
end

function ns.GetStyleView(root, key)
	key = ns.ValidStyle(key)
	local v = views[key]
	if not v then
		v = build[key](root)
		views[key] = v
	end
	return v
end

