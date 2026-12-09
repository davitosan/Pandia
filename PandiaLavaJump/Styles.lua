-- Display styles for the metronome. Each style draws the same two facts the timing logic
-- gives every frame: how far through the tick we are (f, 0 just after a deadline, ->1 at the
-- next) and whether it is time to jump. Views are built lazily, once per style + layout,
-- into their own holder frame under the shared root; switching only hides one holder and
-- shows another.
--
-- Layout (Slider, Fill and reset, Scrolling beats): the side of the track where you jump,
-- "bottom" / "top" (vertical) or "left" / "right" (horizontal). Slider can also jump at
-- both ends (the old side-to-side metronome). Ring and Pulse ignore the layout.
--
-- View interface:
--   view.frame                      holder frame (sized; the root centers it)
--   view.jump                       { point, relPoint, x, y } for the JUMP text, relative to the holder
--   view:Zone(frac)                 window length / tick length (0..1), on settings or tick change
--   view:Update(f, x, inWindow, P)  per frame: x is the both-ends position (0..1)
--   view:SetActive(on)              only when the window opens or closes

local _, ns = ...
local Logic = PandiaLavaJumpLogic
local L = PandiaLavaJumpLocale

local floor = math.floor
local TEX = "Interface\\AddOns\\PandiaLavaJump\\"
local GREEN = { 0.25, 0.9, 0.35 }
local LAVA = { 1, 0.48, 0.1 }
local ZONE_IDLE, ZONE_ACTIVE = 0.35, 0.9

ns.STYLE_ORDER = { "scroll", "slider", "fill", "ring", "pulse" }
ns.STYLE_LABEL = {
	scroll = function() return L.STYLE_SCROLL end,
	slider = function() return L.STYLE_SLIDER end,
	fill = function() return L.STYLE_FILL end,
	ring = function() return L.STYLE_RING end,
	pulse = function() return L.STYLE_PULSE end,
}
-- Size direction for Closing ring and Pulse (each style keeps its own setting).
ns.DIR_ORDER = { "shrink", "grow" }
ns.DIR_LABEL = {
	shrink = function() return L.DIR_SHRINK end,
	grow = function() return L.DIR_GROW end,
}
ns.DIR_DEFAULT = { ring = "shrink", pulse = "grow" }
ns.LAYOUT_ORDER = { "left", "right", "bottom", "top" }
ns.LAYOUT_LABEL = {
	left = function() return L.LAYOUT_LEFT end,
	right = function() return L.LAYOUT_RIGHT end,
	bottom = function() return L.LAYOUT_BOTTOM end,
	top = function() return L.LAYOUT_TOP end,
}
local USES_LAYOUT = { scroll = true, slider = true, fill = true }

-- Axis helpers --------------------------------------------------------------------
-- p is the distance from the jump end along the track, in pixels.
local AXIS = {
	bottom = { vertical = true, edge = "BOTTOM", dx = 0, dy = 1 },
	top = { vertical = true, edge = "TOP", dx = 0, dy = -1 },
	left = { vertical = false, edge = "LEFT", dx = 1, dy = 0 },
	right = { vertical = false, edge = "RIGHT", dx = -1, dy = 0 },
}
local FAR = { bottom = "TOP", top = "BOTTOM", left = "RIGHT", right = "LEFT" }

local function Holder(root, length, thickness, ax)
	local f = CreateFrame("Frame", nil, root)
	if ax.vertical then
		f:SetSize(thickness, length)
	else
		f:SetSize(length, thickness)
	end
	f:SetPoint("CENTER")
	f:Hide()
	return f
end

-- Region centered on the axis, p pixels from the jump end.
local function Place(region, holder, ax, p)
	region:SetPoint("CENTER", holder, ax.edge, ax.dx * p, ax.dy * p)
end

-- Size along the axis (len) and across it (thick).
local function SizeAlong(region, ax, len, thick)
	if ax.vertical then
		region:SetSize(thick, len)
	else
		region:SetSize(len, thick)
	end
end

local function SetLength(region, ax, len)
	if ax.vertical then
		region:SetHeight(len)
	else
		region:SetWidth(len)
	end
end

-- Pinned to an end of the holder (the jump end or the far end), inset toward the middle.
local function PinEnd(region, holder, edge, inset, ax)
	local p = inset or 0
	local sign = (edge == ax.edge) and 1 or -1
	region:SetPoint(edge, holder, edge, sign * ax.dx * p, sign * ax.dy * p)
end

local function Rect(parent, layer, r, g, b, a)
	local t = parent:CreateTexture(nil, layer)
	t:SetColorTexture(r, g, b, a or 1)
	return t
end

-- A track with a black border filling the holder.
local function Track(holder)
	local border = Rect(holder, "BACKGROUND", 0, 0, 0, 0.9)
	border:SetPoint("TOPLEFT", -2, 2)
	border:SetPoint("BOTTOMRIGHT", 2, -2)
	local track = Rect(holder, "BORDER", 0.1, 0.1, 0.1, 0.85)
	track:SetAllPoints()
	return track
end

local function Zone(holder)
	local z = Rect(holder, "ARTWORK", GREEN[1], GREEN[2], GREEN[3], 1)
	z:SetAlpha(ZONE_IDLE)
	return z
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

-- JUMP text: beside a vertical track near the jump end, above a horizontal one.
local function JumpAnchor(ax)
	if ax.vertical then
		local y = ax.edge == "BOTTOM" and 30 or -30
		return { "LEFT", ax.edge .. "RIGHT", 16, y }
	end
	return { "BOTTOM", "TOP", 0, 12 }
end

local build = {}

-- Slider: the marker reaches the jump end at each deadline. One end: it rises and falls
-- back (Height). Both ends: it sweeps end to end, a jump zone at each end.
function build.slider(root, layout, bothEnds)
	local ax = AXIS[layout]
	local LEN, THICK = ax.vertical and 220 or 240, ax.vertical and 14 or 12
	local v = { frame = Holder(root, LEN, THICK, ax), jump = JumpAnchor(ax) }
	Track(v.frame)
	local zoneA = Zone(v.frame)
	SizeAlong(zoneA, ax, 10, THICK)
	PinEnd(zoneA, v.frame, ax.edge, 0, ax)
	local zoneB
	if bothEnds then
		zoneB = Zone(v.frame)
		SizeAlong(zoneB, ax, 10, THICK)
		PinEnd(zoneB, v.frame, FAR[layout], 0, ax)
	end
	local marker = Rect(v.frame, "OVERLAY", 1, 1, 1, 1)
	SizeAlong(marker, ax, 5, THICK + 16)
	Place(marker, v.frame, ax, 0)
	function v:Zone(frac)
		if bothEnds then
			local len = Logic.Clamp(frac, 0.04, 0.45) * LEN
			SetLength(zoneA, ax, len)
			SetLength(zoneB, ax, len)
		else
			SetLength(zoneA, ax, Logic.Clamp(2 * frac, 0.05, 0.9) * LEN)
		end
	end
	function v:Update(f, x)
		local p = bothEnds and x or Logic.Height(f)
		Place(marker, v.frame, ax, p * LEN)
	end
	function v:SetActive(on)
		zoneA:SetAlpha(on and ZONE_ACTIVE or ZONE_IDLE)
		if zoneB then
			zoneB:SetAlpha(on and ZONE_ACTIVE or ZONE_IDLE)
		end
		MarkerActive(marker, on)
	end
	return v
end

-- Fill and reset: a lava bar fills from the far end toward the jump end once per tick and
-- empties at the deadline, with a countdown. The green zone is the last part of the bar.
function build.fill(root, layout)
	local ax = AXIS[layout]
	local LEN, THICK = ax.vertical and 220 or 240, 16
	local v = { frame = Holder(root, LEN, THICK, ax), jump = JumpAnchor(ax) }
	Track(v.frame)
	local zone = Zone(v.frame)
	SizeAlong(zone, ax, 10, THICK)
	PinEnd(zone, v.frame, ax.edge, 0, ax)
	local fill = Rect(v.frame, "ARTWORK", LAVA[1], LAVA[2], LAVA[3], 0.95)
	SizeAlong(fill, ax, 1, THICK)
	PinEnd(fill, v.frame, FAR[layout], 0, ax)
	local count = v.frame:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
	if ax.vertical then
		count:SetPoint("RIGHT", v.frame, "LEFT", -8, 0)
	else
		count:SetPoint("CENTER", v.frame, "CENTER", 0, 0)
	end
	local shownTenth
	function v:Zone(frac)
		SetLength(zone, ax, Logic.Clamp(frac, 0.04, 0.6) * LEN)
	end
	function v:Update(f, _, _, P)
		SetLength(fill, ax, math.max(1, f * LEN))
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

-- Beats in the player's class color (falls back to lava orange).
local function ClassRGB()
	local ok, r, g, b = pcall(function()
		local _, class = UnitClass("player")
		local c = class and C_ClassColor and C_ClassColor.GetClassColor(class)
		if c then
			return c:GetRGB()
		end
	end)
	if ok and type(r) == "number" then
		return r, g, b
	end
	return LAVA[1], LAVA[2], LAVA[3]
end

-- Scrolling beats: upcoming ticks scroll toward a fixed jump line near the jump end and
-- reach it at their deadline. The green band before the line is the jump window.
function build.scroll(root, layout)
	local ax = AXIS[layout]
	local LEN, THICK, LINE, SPACING, DOT = 270, 30, 24, 96, 18
	local v = { frame = Holder(root, LEN, THICK, ax), jump = JumpAnchor(ax) }
	local lane = Rect(v.frame, "BACKGROUND", 0.5, 0.5, 0.5, 0.8)
	SizeAlong(lane, ax, LEN, 2)
	lane:SetPoint("CENTER")
	local zone = Zone(v.frame)
	SizeAlong(zone, ax, 10, THICK - 6)
	PinEnd(zone, v.frame, ax.edge, LINE, ax)
	local line = Rect(v.frame, "OVERLAY", 1, 1, 1, 1)
	SizeAlong(line, ax, 4, THICK + 4)
	Place(line, v.frame, ax, LINE)
	local beats = {}
	local cr, cg, cb = ClassRGB()
	for k = 1, 3 do
		local b = Circle(v.frame, "OVERLAY", "dot", DOT)
		b:SetVertexColor(cr, cg, cb, 1)
		beats[k] = b
	end
	function v:Zone(frac)
		SetLength(zone, ax, Logic.Clamp(frac, 0.04, 0.9) * SPACING)
	end
	function v:Update(f)
		local left = 1 - f
		for k = 1, 3 do
			local p = LINE + (left + k - 1) * SPACING
			local b = beats[k]
			if p <= LEN - DOT / 2 then
				Place(b, v.frame, ax, p)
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

-- Closing ring: a white ring shrinks onto the green target ring once per tick and meets
-- it at the deadline (or grows out onto it, with grow). A faint ring shows where the jump
-- window starts.
function build.ring(root, _, _, grow)
	local TARGET, START = 72, 168
	if grow then
		TARGET, START = 150, 20
	end
	local f = CreateFrame("Frame", nil, root)
	f:SetSize(math.max(TARGET, START), math.max(TARGET, START))
	f:SetPoint("CENTER")
	f:Hide()
	local v = { frame = f, jump = { "CENTER", "CENTER", 0, 0 } }
	local target = Circle(f, "ARTWORK", "ring", TARGET)
	target:SetVertexColor(GREEN[1], GREEN[2], GREEN[3], 0.9)
	local windowRing = Circle(f, "BORDER", "ring", TARGET)
	windowRing:SetVertexColor(GREEN[1], GREEN[2], GREEN[3], 0.25)
	local approach = Circle(f, "OVERLAY", "ring", START)
	function v:Zone(frac)
		local s = TARGET + (START - TARGET) * Logic.Clamp(frac, 0.04, 0.9)
		windowRing:SetSize(s, s)
	end
	function v:Update(fr)
		local s = TARGET + (START - TARGET) * (1 - fr)
		approach:SetSize(s, s)
	end
	function v:SetActive(on)
		if on then
			approach:SetVertexColor(0.45, 1, 0.45, 1)
		else
			approach:SetVertexColor(1, 1, 1, 1)
		end
	end
	return v
end

-- Pulse: a dot swells as the tick nears (or shrinks to a point, with shrink) and turns green
-- to jump. Smallest footprint.
function build.pulse(root, _, _, grow)
	local MIN, MAX = 22, 80
	local f = CreateFrame("Frame", nil, root)
	f:SetSize(MAX, MAX)
	f:SetPoint("CENTER")
	f:Hide()
	local v = { frame = f, jump = { "BOTTOM", "TOP", 0, 2 } }
	local dot = Circle(f, "ARTWORK", "dot", MIN)
	dot:SetVertexColor(LAVA[1], LAVA[2], LAVA[3], 0.9)
	function v:Zone() end
	function v:Update(fr)
		local s = grow and (MIN + (MAX - MIN) * fr) or (MAX - (MAX - MIN) * fr)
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

function ns.ValidStyle(key)
	return build[key] and key or "scroll"
end

function ns.ValidLayout(key)
	return AXIS[key] and key or "left"
end

function ns.UsesLayout(style)
	return USES_LAYOUT[ns.ValidStyle(style)] or false
end

-- Cache key for a view: style, plus layout and both-ends where the style uses them.
function ns.UsesDirection(style)
	return ns.DIR_DEFAULT[ns.ValidStyle(style)] ~= nil
end

-- Direction for a ring / pulse style from the saved per-style table.
function ns.Direction(style, dirs)
	style = ns.ValidStyle(style)
	local d = type(dirs) == "table" and dirs[style]
	if d == "grow" or d == "shrink" then
		return d
	end
	return ns.DIR_DEFAULT[style] or "shrink"
end

function ns.ViewKey(style, layout, bothEnds, dirs)
	style = ns.ValidStyle(style)
	if ns.DIR_DEFAULT[style] then
		return style .. ":" .. ns.Direction(style, dirs)
	end
	if not USES_LAYOUT[style] then
		return style
	end
	local key = style .. ":" .. ns.ValidLayout(layout)
	if style == "slider" and bothEnds then
		key = key .. ":both"
	end
	return key
end

-- Views are cached per root (the in-game metronome and the options preview each get their own).
local viewsByRoot = {}

function ns.GetStyleView(root, style, layout, bothEnds, dirs)
	local key = ns.ViewKey(style, layout, bothEnds, dirs)
	local views = viewsByRoot[root]
	if not views then
		views = {}
		viewsByRoot[root] = views
	end
	local v = views[key]
	if not v then
		v = build[ns.ValidStyle(style)](root, ns.ValidLayout(layout), bothEnds and true or false, ns.Direction(style, dirs) == "grow")
		views[key] = v
	end
	return v, key
end
