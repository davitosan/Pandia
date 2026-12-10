-- Minimal WoW client stand-in for offline smoke tests (no rendering, no real game state).
-- Unknown frame methods are no-ops so addon UI code runs; unknown *globals* stay nil so a
-- typo or missing local still errors. Not a substitute for an in-game /reload.

local W = {}
local unpack = unpack or table.unpack

W.time = 1000
W.counts = {} -- api name -> calls
local function count(name)
	W.counts[name] = (W.counts[name] or 0) + 1
end
W.count = count

local function noop() end
-- Value inside a mock secret (see W.Secret); plain values pass through.
local function Unwrap(v)
	if issecretvalue(v) then
		return v.value
	end
	return v
end

-- Frames ---------------------------------------------------------------------
local eventFrames = {} -- event -> { frame = true }
local allFrames = {}
W.allFrames = allFrames
local Frame = {}
local METHOD_PREFIXES = {
	"^Set", "^Get", "^Clear", "^Enable", "^Disable", "^Register", "^Unregister", "^Start", "^Stop",
	"^Lock", "^Unlock", "^Setup", "^Generate", "^Update", "^Refresh", "^Raise", "^Lower", "^Is",
	"^Has", "^Create", "^Hook",
}
local FrameMT = {
	__index = function(_, k)
		local m = Frame[k]
		if m ~= nil then
			return m
		end
		-- Unknown widget methods are no-ops; unknown fields (child frames etc.) stay nil.
		if type(k) == "string" then
			for i = 1, #METHOD_PREFIXES do
				if k:find(METHOD_PREFIXES[i]) then
					return noop
				end
			end
		end
		return nil
	end,
}

local function NewRegion(kind, name, parent)
	local f = setmetatable({
		_kind = kind,
		_name = name,
		_parent = parent,
		_shown = true,
		_scripts = {},
		_attrs = {},
		_level = parent and parent._level and parent._level + 1 or 1,
		_strata = "MEDIUM",
		_w = 100,
		_h = 20,
	}, FrameMT)
	allFrames[#allFrames + 1] = f
	if parent then
		parent._children = parent._children or {}
		parent._children[#parent._children + 1] = f
	end
	if name then
		_G[name] = f
	end
	return f
end
W.NewRegion = NewRegion

function Frame:SetScript(k, fn)
	self._scripts[k] = fn
end
function Frame:GetScript(k)
	return self._scripts[k]
end
function Frame:HookScript(k, fn)
	local old = self._scripts[k]
	self._scripts[k] = function(...)
		if old then
			old(...)
		end
		fn(...)
	end
end
function Frame:RegisterEvent(e)
	eventFrames[e] = eventFrames[e] or {}
	eventFrames[e][self] = true
end
Frame.RegisterUnitEvent = Frame.RegisterEvent
function Frame:UnregisterEvent(e)
	if eventFrames[e] then
		eventFrames[e][self] = nil
	end
end
function Frame:UnregisterAllEvents()
	for _, set in pairs(eventFrames) do
		set[self] = nil
	end
end
function Frame:Show()
	count("Show")
	self._shown = true
end
function Frame:Hide()
	count("Hide")
	self._shown = false
end
function Frame:SetShown(v)
	if v then
		self:Show()
	else
		self:Hide()
	end
end
function Frame:IsShown()
	return self._shown
end
function Frame:IsVisible()
	return self._shown
end
function Frame:GetChildren()
	return unpack(self._children or {})
end
function Frame:GetParent()
	return self._parent
end
function Frame:SetParent(p)
	count("SetParent")
	self._parent = p
end
function Frame:GetName()
	return self._name
end
function Frame:GetFrameLevel()
	return self._level
end
function Frame:SetFrameLevel(l)
	count("SetFrameLevel")
	self._level = l
end
function Frame:GetFrameStrata()
	return self._strata
end
function Frame:SetFrameStrata(s)
	count("SetFrameStrata")
	self._strata = s
end
function Frame:SetSize(w, h)
	self._w, self._h = w, h
end
function Frame:SetWidth(w)
	self._w = w
end
function Frame:SetHeight(h)
	self._h = h
end
function Frame:GetWidth()
	return self._w
end
function Frame:GetHeight()
	return self._h
end
function Frame:GetLeft()
	return 0
end
function Frame:GetTop()
	return 0
end
function Frame:GetCenter()
	return 0, 0
end
function Frame:GetEffectiveScale()
	return 1
end
function Frame:SetPoint(...)
	count("SetPoint")
	self._point = { ... }
end
function Frame:ClearAllPoints()
	count("ClearAllPoints")
end
function Frame:SetFont(path, size, flags)
	count("SetFont")
	self._font = { path, size, flags }
end
function Frame:GetFont()
	if self._font then
		return unpack(self._font)
	end
	return "Fonts\\FRIZQT__.TTF", 12, ""
end
function Frame:SetAlpha(a)
	self._alpha = a
end
function Frame:SetText(t)
	self._text = t
end
function Frame:GetText()
	return self._text
end
-- Takes secrets like the client: the text is kept (unwrapped) and flagged secret.
function Frame:SetFormattedText(fmt, ...)
	local args, secret = { ... }, nil
	for i = 1, select("#", ...) do
		if issecretvalue(args[i]) then
			secret = true
		end
		args[i] = Unwrap(args[i])
	end
	self._text = string.format(fmt, unpack(args, 1, select("#", ...)))
	self._textSecret = secret
end
function Frame:SetTextColor(r, g, b)
	self._colorSecret = issecretvalue(r) or nil
	self._color = { Unwrap(r), Unwrap(g), Unwrap(b) }
end
function Frame:GetStringWidth()
	return 60
end
function Frame:SetAtlas(t)
	self._tex = t
end
function Frame:SetTexture(t)
	self._tex = t
end
function Frame:GetTexture()
	return self._tex
end
function Frame:SetAttribute(k, v)
	count("SetAttribute")
	self._attrs[k] = v
end
function Frame:GetAttribute(k)
	return self._attrs[k]
end
function Frame:IsForbidden()
	return false
end
function Frame:SetValue(v)
	self._value = v
end
function Frame:GetValue()
	return self._value
end
function Frame:GetChecked()
	return self._checked
end
function Frame:SetChecked(v)
	self._checked = v
end
function Frame:SetScale(s)
	count("SetScale")
	self._scale = s
end
function Frame:SetActiveNoAnimation(active)
	count("SetActiveNoAnimation")
	self._active = active
end
function Frame:CreateFontString(name)
	return NewRegion("FontString", name, self)
end
function Frame:CreateTexture(name)
	return NewRegion("Texture", name, self)
end
function Frame:AddMessage(text, r, g, b)
	self._messages = self._messages or {}
	self._messages[#self._messages + 1] = text
end

function CreateFrame(kind, name, parent, template)
	count("CreateFrame")
	return NewRegion(kind, name, parent)
end

UIParent = NewRegion("Frame", "UIParent")
Minimap = NewRegion("Frame", "Minimap")
GameTooltip = NewRegion("GameTooltip", "GameTooltip")
ChatFontNormal = NewRegion("Font", "ChatFontNormal")
ColorPickerFrame = NewRegion("Frame", "ColorPickerFrame")
NUM_CHAT_WINDOWS = 10
for i = 1, NUM_CHAT_WINDOWS do
	NewRegion("ScrollingMessageFrame", "ChatFrame" .. i)
	NewRegion("Frame", "ChatFrame" .. i .. "ButtonFrame")
end
ChatFrame2.isCombatLog = true
ChatFrameMenuButton = NewRegion("Button", "ChatFrameMenuButton")
STANDARD_TEXT_FONT = "Fonts\\FRIZQT__.TTF"
ChatTypeInfo = { SAY = { sticky = 1 }, PARTY = { sticky = 1 }, RAID = { sticky = 1 }, GUILD = { sticky = 1 } }

-- Script runtime -------------------------------------------------------------
local timers = {}
C_Timer = {
	After = function(_, fn)
		timers[#timers + 1] = fn
	end,
}

function W.FlushTimers()
	while #timers > 0 do
		local list = timers
		timers = {}
		for i = 1, #list do
			list[i]()
		end
	end
end

function W.Fire(event, ...)
	local set = eventFrames[event]
	if not set then
		return
	end
	local list = {}
	for f in pairs(set) do
		list[#list + 1] = f
	end
	for i = 1, #list do
		local fn = list[i]._scripts.OnEvent
		if fn then
			fn(list[i], event, ...)
		end
	end
end

-- Advance time; runs every frame's OnUpdate once per step (one step = one rendered frame).
function W.Frames(n, dt)
	dt = dt or 0.05
	for _ = 1, n do
		W.time = W.time + dt
		for i = 1, #allFrames do
			local f = allFrames[i]
			local fn = f._scripts.OnUpdate
			if fn then
				fn(f, dt)
			end
		end
	end
end

function GetTime()
	return W.time
end
function time()
	return 1700000000
end
function GetCursorPosition()
	return W.cursorX or 0, W.cursorY or 0
end
-- Movement and network state for Lava Jump (W.falling / W.swimming / W.pingWorld).
function IsFalling()
	count("IsFalling")
	return W.falling or false
end
function JumpOrAscendStart() end
function IsSwimming()
	return W.swimming or false
end
function GetNetStats()
	count("GetNetStats")
	return 0, 0, W.pingHome or 40, W.pingWorld or 61
end
function UnitAffectingCombat(unit)
	return W.unitInCombat or false
end
function InCombatLockdown()
	return W.inCombat or false
end
function hooksecurefunc(a, b, c)
	local tbl, name, fn = a, b, c
	if type(a) == "string" then
		tbl, name, fn = _G, a, b
	end
	local orig = tbl[name]
	tbl[name] = function(...)
		local r = { orig(...) }
		fn(...)
		return unpack(r)
	end
end
function geterrorhandler()
	return function(err)
		W.errors = W.errors or {}
		W.errors[#W.errors + 1] = err
	end
end
function wipe(t)
	for k in pairs(t) do
		t[k] = nil
	end
	return t
end
function issecretvalue(v)
	return type(v) == "table" and v.__secret == true
end
W.SECRET = { __secret = true }
-- A secret that still carries its value, so mock C APIs that take secrets can use it.
function W.Secret(v)
	return { __secret = true, value = v }
end
function Mixin(o, ...)
	return o
end
function GetLocale()
	return "enUS"
end
function GetChatTimestampFormat()
	return nil
end
function PlaySound()
	count("PlaySound")
end
SOUNDKIT = {}

Settings = {
	RegisterCanvasLayoutCategory = function(frame, name)
		local c = { id = name }
		function c:GetID()
			return self.id
		end
		return c, { AddAnchorPoint = noop }
	end,
	RegisterCanvasLayoutSubcategory = function(parent, frame, name)
		return Settings.RegisterCanvasLayoutCategory(frame, name)
	end,
	RegisterAddOnCategory = noop,
	OpenToCategory = noop,
}
AddonCompartmentFrame = { registeredAddons = {}, RegisterAddon = function(self, e)
	self.registeredAddons[#self.registeredAddons + 1] = e
end }

local chatFilters = {}
ChatFrameUtil = {
	AddMessageEventFilter = function(event, fn)
		chatFilters[event] = chatFilters[event] or {}
		table.insert(chatFilters[event], fn)
	end,
}
W.chatFilters = chatFilters

-- Units ----------------------------------------------------------------------
-- W.units[token] = { guid, name, dead, player, related, hostile, tapDenied, raid, lines, class }
W.units = {}
local function U(unit)
	return type(unit) == "string" and W.units[unit] or nil
end

function UnitGUID(unit)
	count("UnitGUID")
	local u = U(unit)
	return u and u.guid
end
function UnitExists(unit)
	return U(unit) ~= nil
end
function UnitName(unit)
	local u = U(unit)
	return u and u.name
end
function UnitFullName(unit)
	local u = U(unit)
	return u and u.name, u and u.realm
end
-- Secret-aware: a unit with secretPlayer / secretClass returns secrets, as Forever does for
-- compound tokens (e.g. "nameplate3target") in instances.
function UnitIsPlayer(unit)
	local u = U(unit)
	if u and u.secretPlayer then
		return W.SECRET
	end
	return u and u.player or false
end
function UnitClass(unit)
	if unit == "player" then
		return "Rogue", W.playerClass or "ROGUE"
	end
	local u = U(unit)
	if u and u.secretClass then
		return W.Secret(u.class), W.Secret(u.class)
	end
	return u and u.class, u and u.class
end
-- Same unit when both tokens map to the same W.units entry or share a guid. Like 12.0.5+ in
-- restricted content (W.restrictedCompare), a comparison with a nameplate token is refused (nil).
function UnitIsUnit(a, b)
	count("UnitIsUnit")
	if W.restrictedCompare and (tostring(a):find("^nameplate") or tostring(b):find("^nameplate")) then
		return nil
	end
	local ua, ub = U(a), U(b)
	if not ua or not ub then
		return false
	end
	return ua == ub or (ua.guid ~= nil and ua.guid == ub.guid)
end
function UnitIsDead(unit)
	local u = U(unit)
	return u and u.dead or false
end
UnitIsDeadOrGhost = UnitIsDead
function UnitCanAttack(_, unit)
	local u = U(unit)
	return u and u.hostile or false
end
function UnitIsTapDenied(unit)
	local u = U(unit)
	return u and u.tapDenied or false
end
function UnitIsVisible(unit)
	return U(unit) ~= nil
end
function GetRaidTargetIndex(unit)
	local u = U(unit)
	return u and u.raid
end
function UnitCastingInfo()
	return nil
end
function UnitChannelInfo()
	return nil
end
-- unit.threat = { status = 0..3, pct = 0..100, secret = bool }. Secret threat returns secrets
-- that still carry the value, as Forever does when threat values are restricted.
local function Threat(mob)
	local u = U(mob)
	local t = u and u.threat
	if not t then
		return nil
	end
	if t.secret then
		return W.Secret(t.status), W.Secret(t.pct)
	end
	return t.status, t.pct
end
function UnitThreatSituation(_, mob)
	count("UnitThreatSituation")
	return (Threat(mob))
end
function UnitDetailedThreatSituation(_, mob)
	count("UnitDetailedThreatSituation")
	local status, pct = Threat(mob)
	if status == nil then
		return nil
	end
	return status == 3, status, pct, pct, 0
end
function CreateColor(r, g, b, a)
	return { r = r, g = g, b = b, a = a }
end
-- Step color curve: the color of the last point at or below x. A secret x gives secret parts.
C_CurveUtil = {
	CreateColorCurve = function()
		local curve = { points = {} }
		function curve:SetType(t)
			self.type = t
		end
		function curve:AddPoint(x, color)
			self.points[#self.points + 1] = { x = x, color = color }
			table.sort(self.points, function(a, b)
				return a.x < b.x
			end)
		end
		function curve:EvaluateUnpacked(x)
			local secret = issecretvalue(x)
			x = Unwrap(x)
			local c = self.points[1].color
			for _, p in ipairs(self.points) do
				if p.x <= x then
					c = p.color
				end
			end
			if secret then
				return W.Secret(c.r), W.Secret(c.g), W.Secret(c.b), W.Secret(c.a)
			end
			return c.r, c.g, c.b, c.a
		end
		return curve
	end,
}
function GetComboPoints(_, unit)
	local u = U(unit)
	return u and u.cp or 0
end
function GetShapeshiftFormID()
	return nil
end
function SetPortraitTexture(tex)
	count("SetPortraitTexture")
	tex._tex = "portrait"
end
function IsInInstance()
	count("IsInInstance")
	return W.instanceType ~= nil, W.instanceType or "none"
end
function IsInRaid()
	count("IsInRaid")
	return W.inRaid or false
end
function GetNumGroupMembers()
	return W.numGroupMembers or 0
end
function IsInGroup()
	count("IsInGroup")
	return W.inGroup or false
end
-- Distinct color per class so tests can tell which class colored a name.
local CLASS_RGB = { MAGE = { 0.25, 0.78, 0.92 }, PALADIN = { 0.96, 0.55, 0.73 }, PRIEST = { 1, 1, 1 } }
C_ClassColor = {
	-- Takes secrets like the client: a secret class gives a color with secret components.
	GetClassColor = function(class)
		local secret = issecretvalue(class)
		class = Unwrap(class)
		if type(class) ~= "string" then
			return nil
		end
		local rgb = CLASS_RGB[class] or { 1, 0, 0 }
		return { GetRGB = function()
			if secret then
				return W.Secret(rgb[1]), W.Secret(rgb[2]), W.Secret(rgb[3])
			end
			return rgb[1], rgb[2], rgb[3]
		end }
	end,
}
W.CLASS_RGB = CLASS_RGB

Enum = {
	TooltipDataLineType = { QuestObjective = 8, QuestTitle = 17, QuestPlayer = 18 },
	TooltipDataType = { Unit = 2, Object = 9 },
	LuaCurveType = { Linear = 0, Step = 1 },
}
C_TooltipInfo = {
	GetUnit = function(unit)
		count("GetUnit")
		local u = U(unit)
		return u and { type = 2, lines = u.lines or {} }
	end,
	GetWorldCursor = function()
		count("GetWorldCursor")
		return nil
	end,
	-- Creature cache: W.npcNames[id] = name. W.npcPending[id] = n answers empty n times,
	-- like an NPC the client has not seen yet, then caches it.
	GetHyperlink = function(link)
		count("GetHyperlink")
		local id = tonumber(tostring(link):match("^unit:Creature%-0%-0%-0%-0%-(%d+)%-"))
		if id and W.npcPending and W.npcPending[id] then
			W.npcPending[id] = W.npcPending[id] > 1 and W.npcPending[id] - 1 or nil
			return { type = 2, lines = {} }
		end
		local name = id and W.npcNames and W.npcNames[id]
		return { type = 2, lines = name and { { leftText = name } } or {} }
	end,
}
TooltipDataProcessor = { AddTooltipPostCall = noop }
C_QuestLog = {
	UnitIsRelatedToActiveQuest = function(unit)
		local u = U(unit)
		return u and u.related or false
	end,
	IsComplete = function()
		return false
	end,
	GetQuestObjectives = function(id)
		count("GetQuestObjectives")
		return W.objectives and W.objectives[id]
	end,
	IsOnQuest = function(id)
		return id == 1
	end,
	IsFailed = function()
		return false
	end,
	IsQuestFlaggedCompleted = function(id)
		return id == 2
	end,
}

-- Nameplates: token "nameplateN" -> plate frame with a UnitFrame/healthBar.
W.plates = {}
function W.AddPlate(token, unit)
	W.units[token] = unit
	local plate = W.plates[token]
	if not plate then
		plate = NewRegion("Frame", nil, UIParent)
		plate.UnitFrame = NewRegion("Button", nil, plate)
		plate.UnitFrame.name = NewRegion("FontString", nil, plate.UnitFrame)
		plate.UnitFrame.healthBar = NewRegion("StatusBar", nil, plate.UnitFrame)
		plate.UnitFrame.healthBar._w = 160
		plate.UnitFrame.RaidTargetFrame = NewRegion("Frame", nil, plate.UnitFrame)
		plate.UnitFrame.RaidTargetFrame.RaidTargetIcon = NewRegion("Texture", nil, plate.UnitFrame.RaidTargetFrame)
		plate.UnitFrame.RaidTargetFrame.RaidTargetIcon._shown = false
		W.plates[token] = plate
	end
	plate.namePlateUnitToken = token
	plate.unitToken = token
	plate.UnitFrame.unit = token
	plate._active = true
	W.Fire("NAME_PLATE_UNIT_ADDED", token)
	return plate
end
function W.RemovePlate(token)
	W.Fire("NAME_PLATE_UNIT_REMOVED", token)
	local plate = W.plates[token]
	if plate then
		plate._active = false
	end
	W.units[token] = nil
end
C_NamePlate = {
	GetNamePlates = function()
		count("GetNamePlates")
		local list = {}
		for i = 1, 40 do
			local p = W.plates["nameplate" .. i]
			if p and p._active then
				list[#list + 1] = p
			end
		end
		return list
	end,
	GetNamePlateForUnit = function(unit)
		local p = W.plates[unit]
		return p and p._active and p or nil
	end,
}

-- Load an addon's .toc file list with `...` = (addonName, private namespace).
function W.LoadAddon(root, name)
	local ns = {}
	local toc = io.open(root .. name .. "/" .. name .. ".toc"):read("*a")
	for line in toc:gmatch("[^\r\n]+") do
		if not line:match("^##") and line:match("%S") then
			local path = root .. name .. "/" .. line:gsub("\\", "/")
			local chunk = assert(loadfile(path))
			chunk(name, ns)
		end
	end
	W.Fire("ADDON_LOADED", name)
	return ns
end

-- Exercise option UIs: OnShow every frame, click each checkbox twice, nudge each slider.
function W.PokeOptions()
	local list = {}
	for i = 1, #allFrames do
		list[i] = allFrames[i]
	end
	for i = 1, #list do
		local f = list[i]
		if f._scripts.OnShow then
			f._scripts.OnShow(f)
		end
	end
	for i = 1, #list do
		local f = list[i]
		if f._kind == "CheckButton" and f._scripts.OnClick then
			for _ = 1, 2 do
				f._checked = not f._checked
				f._scripts.OnClick(f)
			end
		elseif f._kind == "Slider" and f._scripts.OnValueChanged then
			f._scripts.OnValueChanged(f, 100, true)
		end
	end
	W.FlushTimers()
end

function W.ResetCounts()
	W.counts = {}
end

return W
