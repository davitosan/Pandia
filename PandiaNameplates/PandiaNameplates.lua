-- Nameplate ToT names, Forever combo pips (Blizzard class templates) and threat %.
-- Event-driven: one overlay per nameplate frame, repainted on events plus a slow safety tick.
-- Each overlay remembers what it last applied, so a repaint only touches what changed.

local L = PandiaNameplatesLocale
local Kit = PandiaKit.PandiaNameplates
-- Shared with Quest Markers; the newest loaded copy upgrades this table in place.
local Slots = PandiaPlateSlots
local MAX_CP = 5
local _, PLAYER_CLASS = UnitClass("player")
local SHOW_CP_CLASS = PLAYER_CLASS == "ROGUE" or PLAYER_CLASS == "DRUID"
local CP_TEMPLATE = PLAYER_CLASS == "DRUID" and "DruidComboPointTemplate" or "RogueComboPointTemplate"
local DB
local CAT_FORM = 1
-- Safety repaint for anything events miss (secret-value cases, mark icons from other addons).
local SAFETY_TICK = 0.5

-- Same eight sides, order and labels as Quest Markers' progress position. On Left/Right pips
-- form a vertical column.
local POSITIONS = { "TOPLEFT", "TOP", "TOPRIGHT", "LEFT", "RIGHT", "BOTTOMLEFT", "BOTTOM", "BOTTOMRIGHT" }
local POS_LABEL = {
	TOPLEFT = function() return L.POS_TOPLEFT end,
	TOP = function() return L.POS_TOP end,
	TOPRIGHT = function() return L.POS_TOPRIGHT end,
	LEFT = function() return L.POS_LEFT end,
	RIGHT = function() return L.POS_RIGHT end,
	BOTTOMLEFT = function() return L.POS_BOTTOMLEFT end,
	BOTTOM = function() return L.POS_BOTTOM end,
	BOTTOMRIGHT = function() return L.POS_BOTTOMRIGHT end,
}

local PIP_STEP = 24

-- Slot stacking order, closest to the bar first (Quest Markers' progress is 40).
local ORDER_PIPS, ORDER_THREAT, ORDER_TARGET = 10, 20, 30

-- "nameplate3" -> "nameplate3target", built once per token.
local TOT_TOKEN = setmetatable({}, {
	__index = function(t, unit)
		local tot = unit .. "target"
		t[unit] = tot
		return tot
	end,
})

local function Defaults()
	return {
		name = { enabled = true, position = "BOTTOMRIGHT", scale = 1 },
		cps = { enabled = true, position = "BOTTOMLEFT", scale = 0.55, hideAtZero = true },
		threat = { enabled = true, position = "TOPRIGHT", scale = 1 },
		minimap = PandiaLauncher.PandiaNameplates.Defaults().minimap,
	}
end

local function ClampScale(value, fallback)
	local s = tonumber(value)
	if not s then
		return fallback
	end
	if s < 0.35 then
		return 0.35
	end
	if s > 1.25 then
		return 1.25
	end
	return s
end

local function NameScale()
	return ClampScale(DB and DB.name and DB.name.scale, 1)
end

local function CPScale()
	return ClampScale(DB and DB.cps and DB.cps.scale, 0.55)
end

local function ThreatScale()
	return ClampScale(DB and DB.threat and DB.threat.scale, 1)
end

local CopyDefaults = Kit.CopyDefaults
local Secret = Kit.IsSecret

local function ValidPos(pos)
	return POS_LABEL[pos] and pos or nil
end

local function LayoutCps(f, vertical)
	if vertical then
		f.cps:SetSize(20, MAX_CP * PIP_STEP - 4)
		for i = 1, MAX_CP do
			f.dots[i]:ClearAllPoints()
			f.dots[i]:SetPoint("TOPLEFT", 0, -(i - 1) * PIP_STEP)
		end
	else
		f.cps:SetSize(MAX_CP * PIP_STEP - 4, 20)
		for i = 1, MAX_CP do
			f.dots[i]:ClearAllPoints()
			f.dots[i]:SetPoint("TOPLEFT", (i - 1) * PIP_STEP, 0)
		end
	end
end

local probeBar = CreateFrame("StatusBar")
probeBar:Hide()
probeBar:SetMinMaxValues(0, MAX_CP)
local probeFS = probeBar:CreateFontString()
probeFS:Hide()

local function InCatForm()
	if PLAYER_CLASS ~= "DRUID" then
		return false
	end
	local ok, formID = pcall(GetShapeshiftFormID)
	return ok and not Secret(formID) and formID == CAT_FORM
end

local function PlainCP(unit)
	local ok, pts = pcall(GetComboPoints, "player", unit)
	if not ok or pts == nil then
		return nil
	end
	if not Secret(pts) and type(pts) == "number" then
		return pts
	end
	pcall(probeBar.SetValue, probeBar, pts)
	local okV, val = pcall(probeBar.GetValue, probeBar)
	if okV and not Secret(val) and type(val) == "number" and val >= 0 and val <= MAX_CP then
		return val
	end
	pcall(probeFS.SetText, probeFS, pts)
	local okT, text = pcall(probeFS.GetText, probeFS)
	if okT and not Secret(text) and type(text) == "string" then
		local num = tonumber(text)
		if num and num >= 0 and num <= MAX_CP then
			return num
		end
	end
	return nil
end

local function MakePip(parent)
	local d = CreateFrame("Frame", nil, parent, CP_TEMPLATE)
	d:Setup()
	d:SetActiveNoAnimation(false)
	return d
end

-- One overlay per nameplate frame. Blizzard recycles plate frames, so this stays bounded,
-- and an overlay never moves to another plate (no SetParent churn, cached state stays valid).
local overlays = {} -- [plate] = overlay

local function Overlay(plate)
	local f = overlays[plate]
	if f then
		return f
	end
	f = CreateFrame("Frame", nil, plate)
	f.name = f:CreateFontString(nil, "OVERLAY")
	f.name:SetFont(STANDARD_TEXT_FONT, 12, "OUTLINE")
	f.name:SetJustifyH("RIGHT")
	f.threat = f:CreateFontString(nil, "OVERLAY")
	f.threat:SetFont(STANDARD_TEXT_FONT, 12, "OUTLINE")
	if SHOW_CP_CLASS then
		f.cps = CreateFrame("Frame", nil, f)
		f.dots = {}
		for i = 1, MAX_CP do
			f.dots[i] = MakePip(f.cps)
		end
	end
	overlays[plate] = f
	return f
end

-- Forget what an overlay applied (options changed): the next paint re-applies everything.
local function ResetOverlayState(f)
	f._strata, f._level = nil, nil
	f._nameScale, f._nameShown = nil, nil
	f._cpVertical, f._cpScale, f._cp, f._cpShown = nil, nil, nil, nil
	f._threatScale, f._threatPct, f._threatStatus, f._threatShown = nil, nil, nil, nil
	f._shown = nil
end

local function SetShownCached(region, key, holder, shown)
	if holder[key] ~= shown then
		holder[key] = shown
		region:SetShown(shown)
	end
end

local function Join(a, b)
	return a .. " " .. b
end

-- Settings read once per paint pass, not per plate.
local pass = {}

local function BeginPass()
	pass.nameOn = DB.name.enabled and true or false
	pass.namePos = ValidPos(DB.name.position) or "BOTTOMRIGHT"
	pass.nameScale = NameScale()
	pass.cpsOn = SHOW_CP_CLASS and DB.cps.enabled and true or false
	pass.cpsPos = ValidPos(DB.cps.position) or "BOTTOMLEFT"
	pass.cpsScale = CPScale()
	pass.hideAtZero = DB.cps.hideAtZero and true or false
	pass.catForm = pass.cpsOn and not pass.hideAtZero and InCatForm() or false
	pass.threatOn = DB.threat.enabled and true or false
	pass.threatPos = ValidPos(DB.threat.position) or "TOPRIGHT"
	pass.threatScale = ThreatScale()
end

-- The slot layout keeps the overlay clear of the cast bar, so one level always works.
local function SetOverlayLevel(f, plate, uf)
	local level = ((uf and uf:GetFrameLevel()) or plate:GetFrameLevel() or 0) + 20
	if f._level ~= level then
		f._level = level
		f:SetFrameLevel(level)
	end
end

-- Group tokens to match a ToT against. In instances Forever can return the class (and
-- "is player") of a compound token such as "nameplate3target" as a secret value, while the
-- same player's own party/raid token stays readable.
local PARTY_TOKENS = { "player", "party1", "party2", "party3", "party4" }
local RAID_TOKENS = {}
for i = 1, 40 do
	RAID_TOKENS[i] = "raid" .. i
end

local function PlainClass(unit)
	local ok, _, class = pcall(UnitClass, unit)
	if ok and not Secret(class) and class ~= nil then
		return class
	end
	return nil
end

-- Class of the group member the ToT token points at, or nil.
local function GroupClass(tot)
	local list, n = PARTY_TOKENS, #PARTY_TOKENS
	local okRaid, inRaid = pcall(IsInRaid)
	if okRaid and not Secret(inRaid) and inRaid then
		list = RAID_TOKENS
		local okNum, num = pcall(GetNumGroupMembers)
		n = (okNum and type(num) == "number" and not Secret(num)) and math.min(num, 40) or 40
	end
	for i = 1, n do
		local token = list[i]
		local ok, same = pcall(UnitIsUnit, tot, token)
		if ok and not Secret(same) and same then
			local okP, isPlayer = pcall(UnitIsPlayer, token)
			if okP and not Secret(isPlayer) and isPlayer then
				return PlainClass(token)
			end
			return nil
		end
	end
	return nil
end

-- One protected call for the whole chain: in instances class is a secret, and so are the
-- color and its RGB. C_ClassColor and SetTextColor take secrets; Lua must not test them.
local function ClassRGB(class)
	return C_ClassColor.GetClassColor(class):GetRGB()
end

local function SetClassColor(fs, class)
	if not C_ClassColor then
		return false
	end
	local ok, r, g, b = pcall(ClassRGB, class)
	if not ok then
		return false
	end
	return (pcall(fs.SetTextColor, fs, r, g, b))
end

-- Colors fs by the ToT's class when it is a player. Returns false to leave it white.
-- Open world: everything is readable, so NPC / pet ToTs stay white. In dungeons and raids
-- Forever makes the class and "is player" of "nameplateNtarget" secret, and comparing it with
-- party tokens (UnitIsUnit) is refused, so the secret class is passed straight to
-- C_ClassColor. There a pet or NPC ToT shows its own class color instead of white.
local function ApplyClassColor(fs, tot)
	local okPlayer, isPlayer = pcall(UnitIsPlayer, tot)
	local playerKnown = okPlayer and not Secret(isPlayer)
	if playerKnown and not isPlayer then
		return false -- NPC / pet
	end
	local okClass, _, class = pcall(UnitClass, tot)
	if not okClass then
		return false
	end
	if Secret(class) then
		local groupClass = GroupClass(tot)
		return SetClassColor(fs, groupClass or class)
	end
	if class == nil then
		return false
	end
	if not playerKnown then
		class = GroupClass(tot) or class
	end
	return SetClassColor(fs, class)
end

local function PaintName(f, unit, plate)
	if not pass.nameOn then
		Slots.Clear(plate, "target")
		SetShownCached(f.name, "_nameShown", f, false)
		return false
	end
	local tot = TOT_TOKEN[unit]
	-- Avoid comparing unit names (can be secret on Forever); SetText accepts them.
	local okName, name, second = pcall(UnitFullName, tot)
	if not okName or (not Secret(name) and name == nil) then
		Slots.Clear(plate, "target")
		SetShownCached(f.name, "_nameShown", f, false)
		return false
	end
	if Secret(second) or second ~= nil then
		local okJoin, joined = pcall(Join, name, second)
		if okJoin then
			name = joined
		end
	end
	if f._nameScale ~= pass.nameScale then
		f._nameScale = pass.nameScale
		f.name:SetFont(STANDARD_TEXT_FONT, 12 * pass.nameScale, "OUTLINE")
	end
	pcall(f.name.SetText, f.name, name)
	-- A secret name has no readable width: count it as wide as the bar.
	local okWidth, width = pcall(f.name.GetStringWidth, f.name)
	if not okWidth or Secret(width) or type(width) ~= "number" then
		width = 133
	end
	Slots.Set(plate, "target", f.name, pass.namePos, width, 12 * pass.nameScale, 1, ORDER_TARGET)
	-- Class color only for player ToTs. Pets / NPCs / unknown class stay white.
	if not ApplyClassColor(f.name, tot) then
		f.name:SetTextColor(1, 1, 1)
	end
	SetShownCached(f.name, "_nameShown", f, true)
	return true
end

local function PaintCps(f, unit, plate)
	if not f.cps then
		return false
	end
	local cp = pass.cpsOn and PlainCP(unit) or nil
	-- Points > 0 always; empty pips only in cat form when hideAtZero is off.
	local showCps = cp ~= nil and (cp > 0 or pass.catForm)
	if not showCps then
		Slots.Clear(plate, "pips")
		SetShownCached(f.cps, "_cpShown", f, false)
		return false
	end
	local pos = pass.cpsPos
	local vertical = pos == "LEFT" or pos == "RIGHT"
	if f._cpVertical ~= vertical then
		f._cpVertical = vertical
		LayoutCps(f, vertical)
	end
	local long, short = (MAX_CP * PIP_STEP - 4) * pass.cpsScale, 20 * pass.cpsScale
	Slots.Set(plate, "pips", f.cps, pos, vertical and short or long, vertical and long or short, pass.cpsScale, ORDER_PIPS)
	if f._cpScale ~= pass.cpsScale then
		f._cpScale = pass.cpsScale
		f.cps:SetScale(pass.cpsScale)
	end
	if f._cp ~= cp then
		f._cp = cp
		for i = 1, MAX_CP do
			f.dots[i]:SetActiveNoAnimation(cp >= i)
		end
	end
	SetShownCached(f.cps, "_cpShown", f, true)
	return true
end

-- Threat ---------------------------------------------------------------------
-- Status from UnitThreatSituation: 0 low, 1 above the tank, 2 tanking but losing it, 3 tanking.
-- Same colors as Blizzard's GetThreatStatusColor, except 0 stays white (no threat worth showing).
local THREAT_RGB = { [0] = { 1, 1, 1 }, { 1, 1, 0.47 }, { 1, 0.6, 0 }, { 1, 0, 0 } }
-- Cache marker after painting a secret: it never equals a plain value, so the next plain one applies.
local SECRET_MARK = {}
-- Secret "100%" has no readable width: reserve this much at scale 1.
local THREAT_SECRET_W = 36

-- A step color curve maps a secret status to its color without Lua reading the status.
local threatCurve -- nil: not built yet, false: not available on this client
local function BuildThreatCurve()
	local curve = C_CurveUtil.CreateColorCurve()
	curve:SetType(Enum.LuaCurveType.Step)
	for status = 0, 3 do
		local rgb = THREAT_RGB[status]
		curve:AddPoint(status, CreateColor(rgb[1], rgb[2], rgb[3], 1))
	end
	return curve
end

local function ThreatCurve()
	if threatCurve == nil then
		local ok, curve = pcall(BuildThreatCurve)
		threatCurve = ok and curve or false
	end
	return threatCurve
end

-- Colors fs by a secret threat status. Never compares or indexes the secret: it only goes
-- into Blizzard calls inside pcall. Returns false when no path took it (caller paints white).
local function SecretThreatColor(fs, status)
	local curve = ThreatCurve()
	if curve then
		local ok, r, g, b = pcall(curve.EvaluateUnpacked, curve, status)
		if ok and pcall(fs.SetTextColor, fs, r, g, b) then
			return true
		end
	end
	if GetThreatStatusColor then
		local ok, r, g, b = pcall(GetThreatStatusColor, status)
		if ok and pcall(fs.SetTextColor, fs, r, g, b) then
			return true
		end
	end
	return false
end

local function HideThreat(f, plate)
	Slots.Clear(plate, "threat")
	SetShownCached(f.threat, "_threatShown", f, false)
	return false
end

-- The player's threat % on this mob, colored by threat status. Forever (12.0 rules) can make
-- both secret, in instances or combat: then they go straight to SetFormattedText / the color
-- curve inside pcall, with no comparison or arithmetic in Lua.
local function PaintThreat(f, unit, plate)
	if not pass.threatOn then
		return HideThreat(f, plate)
	end
	local okS, status = pcall(UnitThreatSituation, "player", unit)
	if not okS then
		return HideThreat(f, plate)
	end
	local statusSecret = Secret(status)
	-- Plain nil: not on this mob's threat list.
	if not statusSecret and status == nil then
		return HideThreat(f, plate)
	end
	local okD, _, _, pct = pcall(UnitDetailedThreatSituation, "player", unit)
	if not okD then
		return HideThreat(f, plate)
	end
	local pctSecret = Secret(pct)
	if not pctSecret and type(pct) ~= "number" then
		return HideThreat(f, plate)
	end
	local fs, scale = f.threat, pass.threatScale
	if f._threatScale ~= scale then
		f._threatScale = scale
		fs:SetFont(STANDARD_TEXT_FONT, 12 * scale, "OUTLINE")
	end
	if pctSecret then
		f._threatPct = SECRET_MARK
		if not pcall(fs.SetFormattedText, fs, "%.0f%%", pct) then
			pcall(fs.SetText, fs, pct)
		end
	else
		pct = math.floor(pct + 0.5)
		if f._threatPct ~= pct then
			f._threatPct = pct
			fs:SetFormattedText("%d%%", pct)
		end
	end
	if statusSecret then
		f._threatStatus = SECRET_MARK
		if not SecretThreatColor(fs, status) then
			fs:SetTextColor(1, 1, 1)
		end
	elseif f._threatStatus ~= status then
		f._threatStatus = status
		local rgb = THREAT_RGB[status] or THREAT_RGB[0]
		fs:SetTextColor(rgb[1], rgb[2], rgb[3])
	end
	local width = THREAT_SECRET_W * scale
	if not pctSecret then
		local okW, w = pcall(fs.GetStringWidth, fs)
		if okW and not Secret(w) and type(w) == "number" and w > 0 then
			width = w
		end
	end
	Slots.Set(plate, "threat", fs, pass.threatPos, width, 12 * scale, 1, ORDER_THREAT)
	SetShownCached(fs, "_threatShown", f, true)
	return true
end

local function Paint(unit, plate)
	local f = Overlay(plate)
	local uf = plate.UnitFrame
	-- Stay on the nameplate's strata so pips sort/hide with it (not over World Map / UI).
	local strata = plate:GetFrameStrata()
	if f._strata ~= strata then
		f._strata = strata
		f:SetFrameStrata(strata)
	end
	SetOverlayLevel(f, plate, uf)
	-- Separate calls: a secret-value error in the target name (common in combat) must not
	-- stop the pips, which then froze at their pre-combat count.
	local okName, nameShown = Kit.SafeCall(PaintName, f, unit, plate)
	local okCps, cpsShown = Kit.SafeCall(PaintCps, f, unit, plate)
	local okThreat, threatShown = Kit.SafeCall(PaintThreat, f, unit, plate)
	nameShown, cpsShown, threatShown = okName and nameShown, okCps and cpsShown, okThreat and threatShown
	Slots.Layout(plate)
	SetShownCached(f, "_shown", f, (nameShown or cpsShown or threatShown) and true or false)
end

local function Active()
	return DB and (DB.name.enabled or (SHOW_CP_CLASS and DB.cps.enabled) or DB.threat.enabled) and true or false
end

local function UnitToken(plate)
	local unit = plate.unitToken or plate.namePlateUnitToken or (plate.UnitFrame and plate.UnitFrame.unit)
	if type(unit) == "string" and not Secret(unit) and unit:find("^nameplate") then
		return unit
	end
	return nil
end

local function HideOverlay(plate)
	local f = plate and overlays[plate]
	if f then
		Slots.Clear(plate, "target")
		Slots.Clear(plate, "pips")
		Slots.Clear(plate, "threat")
		SetShownCached(f, "_shown", f, false)
	end
end

local function PaintPlate(plate)
	local unit = UnitToken(plate)
	if unit then
		Kit.SafeCall(Paint, unit, plate)
	else
		HideOverlay(plate)
	end
end

local function PaintUnit(unit)
	if not Active() then
		return
	end
	local ok, plate = pcall(C_NamePlate.GetNamePlateForUnit, unit)
	if ok and plate then
		BeginPass()
		PaintPlate(plate)
	end
end

local function PaintAll()
	if not Active() then
		return
	end
	BeginPass()
	local plates = C_NamePlate.GetNamePlates()
	if not plates then
		return
	end
	for i = 1, #plates do
		PaintPlate(plates[i])
	end
end

local function HideAll()
	for plate in pairs(overlays) do
		HideOverlay(plate)
	end
end

local driver = CreateFrame("Frame")
local elapsed = 0

local function OnTick(_, dt)
	elapsed = elapsed + dt
	if elapsed < SAFETY_TICK then
		return
	end
	elapsed = 0
	PaintAll()
end

local function OnEvent(_, event, unit, powerType)
	if event == "NAME_PLATE_UNIT_ADDED" then
		PaintUnit(unit)
	elseif event == "NAME_PLATE_UNIT_REMOVED" then
		local ok, plate = pcall(C_NamePlate.GetNamePlateForUnit, unit)
		if ok and plate then
			HideOverlay(plate)
		end
	elseif event == "UNIT_POWER_UPDATE" then
		if powerType == "COMBO_POINTS" then
			PaintAll()
		end
	elseif type(unit) == "string" and unit:find("^nameplate") then
		-- UNIT_TARGET (ToT changed), threat list changes, and cast start/stop (bottom slots
		-- move past the cast bar).
		PaintUnit(unit)
	elseif event ~= "UNIT_TARGET" and event ~= "UNIT_THREAT_LIST_UPDATE" and event:sub(1, 15) ~= "UNIT_SPELLCAST_" then
		-- Includes UNIT_THREAT_SITUATION_UPDATE (player only): status can change on every mob.
		PaintAll()
	end
end

local DRIVER_EVENTS = {
	"NAME_PLATE_UNIT_ADDED",
	"NAME_PLATE_UNIT_REMOVED",
	"UNIT_TARGET",
	"PLAYER_TARGET_CHANGED",
	"RAID_TARGET_UPDATE",
	"UNIT_SPELLCAST_START",
	"UNIT_SPELLCAST_STOP",
	"UNIT_SPELLCAST_CHANNEL_START",
	"UNIT_SPELLCAST_CHANNEL_STOP",
	"UNIT_SPELLCAST_INTERRUPTED",
	"UNIT_SPELLCAST_FAILED",
}

-- Turn the driver on or off for the current options, and repaint from scratch.
local function Reconfigure()
	for _, f in pairs(overlays) do
		ResetOverlayState(f)
	end
	if not Active() then
		driver:UnregisterAllEvents()
		driver:SetScript("OnUpdate", nil)
		HideAll()
		return
	end
	for i = 1, #DRIVER_EVENTS do
		driver:RegisterEvent(DRIVER_EVENTS[i])
	end
	if SHOW_CP_CLASS then
		driver:RegisterUnitEvent("UNIT_POWER_UPDATE", "player")
		if PLAYER_CLASS == "DRUID" then
			driver:RegisterEvent("UPDATE_SHAPESHIFT_FORM")
		end
	end
	if DB.threat.enabled then
		driver:RegisterEvent("UNIT_THREAT_LIST_UPDATE")
		driver:RegisterUnitEvent("UNIT_THREAT_SITUATION_UPDATE", "player")
	else
		driver:UnregisterEvent("UNIT_THREAT_LIST_UPDATE")
		driver:UnregisterEvent("UNIT_THREAT_SITUATION_UPDATE")
	end
	driver:SetScript("OnEvent", OnEvent)
	driver:SetScript("OnUpdate", OnTick)
	PaintAll()
end

-- Options (Esc > Options > AddOns): a short parent page, then one canvas per module
-- (ToT, Threat, Combo points) and the launcher's Minimap page last. Canvas avoids Settings
-- control taint that triggers ADDON_ACTION_FORBIDDEN on IsUserOAuthed().

local widgets = {}

local HasWowDropdown = Kit.HasWowDropdown
local AddSectionHeader = Kit.AddSectionHeader

local function RefreshPosDropdown(drop)
	if not drop then
		return
	end
	if drop.GenerateMenu then
		drop:GenerateMenu()
	elseif drop.Update then
		drop:Update()
	elseif drop.isCycle and drop.Refresh then
		drop:Refresh()
	end
end

-- Every page refreshes every widget: all pages are built together, so all widgets exist.
local function RefreshCanvas()
	if not DB then
		return
	end
	widgets.nameCheck:SetChecked(DB.name.enabled)
	RefreshPosDropdown(widgets.namePos)
	widgets.nameScale:SetValue(NameScale() * 100)
	widgets.nameScaleLabel:SetText(string.format("%.0f%%", NameScale() * 100))
	widgets.cpsCheck:SetChecked(DB.cps.enabled)
	widgets.cpsHideAtZero:SetChecked(DB.cps.hideAtZero and true or false)
	RefreshPosDropdown(widgets.cpsPos)
	widgets.cpsScale:SetValue(CPScale() * 100)
	widgets.cpsScaleLabel:SetText(string.format("%.0f%%", CPScale() * 100))
	widgets.threatCheck:SetChecked(DB.threat.enabled)
	RefreshPosDropdown(widgets.threatPos)
	widgets.threatScale:SetValue(ThreatScale() * 100)
	widgets.threatScaleLabel:SetText(string.format("%.0f%%", ThreatScale() * 100))
end

-- Rows match Quest Markers' options: ROW_H tall, label and control centered on one line.
local ROW_H = 34
local labelW, controlX = 160, 188

local function AddRowLabel(parent, y, text)
	local label = parent:CreateFontString(nil, "ARTWORK", "GameFontHighlight")
	label:SetPoint("LEFT", parent, "TOPLEFT", 16, y - 16)
	label:SetWidth(labelW)
	label:SetWordWrap(false)
	label:SetJustifyH("LEFT")
	label:SetText(text)
end

local function AddCheckRow(parent, y, labelText, onClick)
	AddRowLabel(parent, y, labelText)
	local check = CreateFrame("CheckButton", nil, parent, "UICheckButtonTemplate")
	check:SetPoint("TOPLEFT", controlX, y)
	check:SetScript("OnClick", onClick)
	return check, y - ROW_H
end

local function AddPosDropdown(parent, y, labelText, getPos, setPos)
	AddRowLabel(parent, y, labelText)

	if HasWowDropdown() then
		local drop = CreateFrame("DropdownButton", nil, parent, "WowStyle1DropdownTemplate")
		drop:SetPoint("LEFT", parent, "TOPLEFT", controlX, y - 16)
		drop:SetWidth(180)
		drop:SetupMenu(function(_, root)
			for _, pos in ipairs(POSITIONS) do
				root:CreateRadio(POS_LABEL[pos](), function()
					return getPos() == pos
				end, function()
					setPos(pos)
				end)
			end
		end)
		return drop, y - ROW_H
	end

	-- Fallback: cycle button if the modern dropdown template is missing.
	local btn = CreateFrame("Button", nil, parent, "UIPanelButtonTemplate")
	btn:SetSize(180, 22)
	btn:SetPoint("LEFT", parent, "TOPLEFT", controlX, y - 16)
	btn.isCycle = true
	function btn:Refresh()
		local pos = ValidPos(getPos()) or POSITIONS[1]
		self:SetText(POS_LABEL[pos]())
	end
	btn:SetScript("OnClick", function(self)
		local cur = ValidPos(getPos()) or POSITIONS[1]
		local nextPos = POSITIONS[1]
		for i, pos in ipairs(POSITIONS) do
			if pos == cur then
				nextPos = POSITIONS[i % #POSITIONS + 1]
				break
			end
		end
		setPos(nextPos)
		self:Refresh()
	end)
	btn:Refresh()
	return btn, y - ROW_H
end

local function AddScaleRow(parent, y, labelText, onValue)
	AddRowLabel(parent, y, labelText)
	local slider = CreateFrame("Slider", nil, parent, "UISliderTemplate")
	slider:SetPoint("LEFT", parent, "TOPLEFT", controlX + 4, y - 16)
	slider:SetSize(172, 16)
	slider:SetMinMaxValues(35, 125)
	slider:SetValueStep(5)
	slider:SetObeyStepOnDrag(true)
	local valueFS = parent:CreateFontString(nil, "ARTWORK", "GameFontHighlight")
	valueFS:SetPoint("LEFT", slider, "RIGHT", 8, 0)
	valueFS:SetWidth(40)
	valueFS:SetJustifyH("LEFT")
	slider:SetScript("OnValueChanged", function(self, value, user)
		value = math.floor(value / 5 + 0.5) * 5
		valueFS:SetText(string.format("%.0f%%", value))
		if user then
			onValue(value / 100)
		end
	end)
	return slider, valueFS, y - ROW_H
end

local function NewCanvas()
	local frame = CreateFrame("Frame")
	frame:Hide()
	frame.OnCommit = function() end
	frame.OnDefault = function() end
	frame.OnRefresh = RefreshCanvas
	frame:SetScript("OnShow", RefreshCanvas)
	return frame
end

-- One label column for every page, as wide as the widest label, like Quest Markers.
local function MeasureLabels(frame)
	local probe = frame:CreateFontString(nil, "ARTWORK", "GameFontHighlight")
	local widest = 0
	local texts = {
		L.TOT_NAME, L.TOT_POSITION, L.TOT_SCALE,
		L.COMBO, L.COMBO_HIDE_ZERO, L.COMBO_POSITION, L.COMBO_SCALE,
		L.THREAT, L.THREAT_POSITION, L.THREAT_SCALE,
	}
	for i = 1, #texts do
		probe:SetText(texts[i])
		local sw = probe:GetStringWidth() or 0
		if sw > widest then
			widest = sw
		end
	end
	probe:Hide()
	if widest > 1 then
		labelW = math.ceil(widest + 8)
	end
	controlX = 16 + labelW + 12
end

local function BuildParentCanvas()
	local frame = NewCanvas()
	local blurb = frame:CreateFontString(nil, "ARTWORK", "GameFontHighlight")
	blurb:SetPoint("TOPLEFT", 16, -16)
	blurb:SetWidth(480)
	blurb:SetJustifyH("LEFT")
	blurb:SetText(L.OPTIONS_BLURB)
	MeasureLabels(frame)
	return frame
end

local function BuildTotCanvas()
	local frame = NewCanvas()
	local y = AddSectionHeader(frame, -16, L.SECTION_TOT)
	widgets.nameCheck, y = AddCheckRow(frame, y, L.TOT_NAME, function(self)
		DB.name.enabled = self:GetChecked() and true or false
		Reconfigure()
	end)
	widgets.namePos, y = AddPosDropdown(frame, y, L.TOT_POSITION, function()
		return ValidPos(DB.name.position) or "BOTTOMRIGHT"
	end, function(pos)
		DB.name.position = pos
		Reconfigure()
	end)
	widgets.nameScale, widgets.nameScaleLabel = AddScaleRow(frame, y, L.TOT_SCALE, function(scale)
		DB.name.scale = scale
		Reconfigure()
	end)
	return frame
end

-- Always show combo options (pips still only render for Rogue/Druid).
local function BuildComboCanvas()
	local frame = NewCanvas()
	local y = AddSectionHeader(frame, -16, L.SECTION_COMBO)
	widgets.cpsCheck, y = AddCheckRow(frame, y, L.COMBO, function(self)
		DB.cps.enabled = self:GetChecked() and true or false
		Reconfigure()
	end)
	widgets.cpsHideAtZero, y = AddCheckRow(frame, y, L.COMBO_HIDE_ZERO, function(self)
		DB.cps.hideAtZero = self:GetChecked() and true or false
		Reconfigure()
	end)
	widgets.cpsPos, y = AddPosDropdown(frame, y, L.COMBO_POSITION, function()
		return ValidPos(DB.cps.position) or "BOTTOMLEFT"
	end, function(pos)
		DB.cps.position = pos
		Reconfigure()
	end)
	widgets.cpsScale, widgets.cpsScaleLabel = AddScaleRow(frame, y, L.COMBO_SCALE, function(scale)
		DB.cps.scale = scale
		Reconfigure()
	end)
	return frame
end

local function BuildThreatCanvas()
	local frame = NewCanvas()
	local y = AddSectionHeader(frame, -16, L.SECTION_THREAT)
	widgets.threatCheck, y = AddCheckRow(frame, y, L.THREAT, function(self)
		DB.threat.enabled = self:GetChecked() and true or false
		Reconfigure()
	end)
	widgets.threatPos, y = AddPosDropdown(frame, y, L.THREAT_POSITION, function()
		return ValidPos(DB.threat.position) or "TOPRIGHT"
	end, function(pos)
		DB.threat.position = pos
		Reconfigure()
	end)
	widgets.threatScale, widgets.threatScaleLabel, y = AddScaleRow(frame, y, L.THREAT_SCALE, function(scale)
		DB.threat.scale = scale
		Reconfigure()
	end)
	local note = frame:CreateFontString(nil, "ARTWORK", "GameFontDisableSmall")
	note:SetPoint("TOPLEFT", 16, y - 4)
	note:SetWidth(480)
	note:SetJustifyH("LEFT")
	note:SetText(L.THREAT_NOTE)
	return frame
end

local optionsCategory, firstModuleCategory

local function RegisterOptions()
	local parent, layout = Settings.RegisterCanvasLayoutCategory(BuildParentCanvas(), L.OPTIONS_TITLE)
	if layout and layout.AddAnchorPoint then
		layout:AddAnchorPoint("TOPLEFT", 10, -10)
		layout:AddAnchorPoint("BOTTOMRIGHT", -10, 10)
	end
	Settings.RegisterAddOnCategory(parent)
	-- Module order is fixed; the launcher's Minimap page always comes last.
	firstModuleCategory = Settings.RegisterCanvasLayoutSubcategory(parent, BuildTotCanvas(), L.SECTION_TOT)
	Settings.RegisterCanvasLayoutSubcategory(parent, BuildThreatCanvas(), L.SECTION_THREAT)
	Settings.RegisterCanvasLayoutSubcategory(parent, BuildComboCanvas(), L.SECTION_COMBO)
	PandiaLauncher.PandiaNameplates.RegisterSubcategory(parent)
	optionsCategory = parent
end

function PandiaNameplates_OnAddonCompartmentClick()
	local category = firstModuleCategory or optionsCategory
	if InCombatLockdown() or not category then
		return
	end
	Settings.OpenToCategory(category:GetID())
end

local loader = CreateFrame("Frame")
loader:RegisterEvent("ADDON_LOADED")
loader:SetScript("OnEvent", function(_, _, name)
	if name ~= "PandiaNameplates" then
		return
	end
	PandiaNameplatesDB = PandiaNameplatesDB or {}
	CopyDefaults(PandiaNameplatesDB, Defaults())
	DB = PandiaNameplatesDB
	Reconfigure()
	-- Defer so Settings registration is not on the ADDON_LOADED stack (taint).
	C_Timer.After(0, function()
		PandiaLauncher.PandiaNameplates.Setup(DB, PandiaNameplates_OnAddonCompartmentClick)
		RegisterOptions()
	end)
	loader:UnregisterEvent("ADDON_LOADED")
end)
