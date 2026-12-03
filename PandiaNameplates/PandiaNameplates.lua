-- Nameplate ToT names + Forever combo pips (Blizzard class templates).
-- Event-driven: one overlay per nameplate frame, repainted on events plus a slow safety tick.
-- Each overlay remembers what it last applied, so a repaint only touches what changed.

local L = PandiaNameplatesLocale
local Kit = PandiaKit.PandiaNameplates
local MAX_CP = 5
local _, PLAYER_CLASS = UnitClass("player")
local SHOW_CP_CLASS = PLAYER_CLASS == "ROGUE" or PLAYER_CLASS == "DRUID"
local CP_TEMPLATE = PLAYER_CLASS == "DRUID" and "DruidComboPointTemplate" or "RogueComboPointTemplate"
-- Template textures for an empty and a lit pip. The pips are lit by setting these alphas, not
-- with the template's SetActive animations: on nameplates those left only the first pip lit.
local PIP_OFF, PIP_ON
if PLAYER_CLASS == "DRUID" then
	PIP_OFF, PIP_ON = { "BG_Inactive" }, { "BG_Active", "Point_Icon" }
else
	PIP_OFF, PIP_ON = { "BGInactive" }, { "BGActive", "IconUncharged" }
end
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

-- A combo point count as a plain number 0..MAX_CP, or nil when it can't be read.
local function ReadablePoints(pts)
	if pts == nil then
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

local CP_POWER = (Enum and Enum.PowerType and Enum.PowerType.ComboPoints) or 4

-- The player's combo points, read the way Blizzard's own combo bar does (UnitPower on the
-- player). Reading GetComboPoints("player", "nameplateN") per plate left a pack of same-named
-- mobs showing 1 pip while the player bar showed 4. It is only a fallback, against the target.
local function PlayerCP()
	local ok, pts = pcall(UnitPower, "player", CP_POWER)
	local cp = ok and ReadablePoints(pts) or nil
	if cp == nil then
		local okLegacy, legacy = pcall(GetComboPoints, "player", "target")
		cp = okLegacy and ReadablePoints(legacy) or nil
	end
	return cp
end

-- Plate of the player's target. A frame reference, so it is never a secret value.
local function TargetPlate()
	local ok, plate = pcall(C_NamePlate.GetNamePlateForUnit, "target")
	return ok and plate or nil
end

local function SetAlphas(d, keys, alpha)
	for i = 1, #keys do
		local t = d[keys[i]]
		if t then
			t:SetAlpha(alpha)
		end
	end
end

local function SetPipLit(d, lit)
	if d._direct then
		SetAlphas(d, PIP_OFF, lit and 0 or 1)
		SetAlphas(d, PIP_ON, lit and 1 or 0)
	else
		d:SetActiveNoAnimation(lit)
	end
end

-- Setup() stops the template's animations and clears its effect textures, so the alphas set
-- here stick. A client whose template lacks these textures falls back to SetActiveNoAnimation.
local function MakePip(parent)
	local d = CreateFrame("Frame", nil, parent, CP_TEMPLATE)
	d:Setup()
	d._direct = d[PIP_OFF[1]] ~= nil and d[PIP_ON[1]] ~= nil
	SetPipLit(d, false)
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
	-- Combo points belong to the player and show on the target's plate only.
	pass.cp = pass.cpsOn and PlayerCP() or nil
	pass.targetPlate = pass.cp ~= nil and TargetPlate() or nil
	pass.targetToken = nil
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

local function SetClassColor(fs, class)
	if not C_ClassColor then
		return false
	end
	local okColor, c = pcall(C_ClassColor.GetClassColor, class)
	if not okColor or not c then
		return false
	end
	local okRGB, r, g, b = pcall(c.GetRGB, c)
	if not okRGB then
		return false
	end
	return (pcall(fs.SetTextColor, fs, r, g, b))
end

-- Colors fs by the ToT's class when it is a player. Returns false to leave it white.
local function ApplyClassColor(fs, tot)
	local okPlayer, isPlayer = pcall(UnitIsPlayer, tot)
	local playerKnown = okPlayer and not Secret(isPlayer)
	if playerKnown and not isPlayer then
		return false -- NPC / pet
	end
	local class = playerKnown and PlainClass(tot) or nil
	if not class then
		-- Secret on the compound token: resolve through the group member it points at.
		class = GroupClass(tot)
	end
	if class then
		return SetClassColor(fs, class)
	end
	return false
end

local function PaintName(f, unit, plate)
	if not pass.nameOn then
		Kit.ClearSlot(plate, "target")
		SetShownCached(f.name, "_nameShown", f, false)
		return false
	end
	local tot = TOT_TOKEN[unit]
	-- Avoid comparing unit names (can be secret on Forever); SetText accepts them.
	local okName, name, second = pcall(UnitFullName, tot)
	if not okName or (not Secret(name) and name == nil) then
		Kit.ClearSlot(plate, "target")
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
	Kit.SetSlot(plate, "target", f.name, pass.namePos, width, 12 * pass.nameScale)
	-- Class color only for player ToTs. Pets / NPCs / unknown class stay white.
	if not ApplyClassColor(f.name, tot) then
		f.name:SetTextColor(1, 1, 1)
	end
	SetShownCached(f.name, "_nameShown", f, true)
	return true
end

local function UnitToken(plate)
	local unit = plate.unitToken or plate.namePlateUnitToken or (plate.UnitFrame and plate.UnitFrame.unit)
	if type(unit) == "string" and not Secret(unit) and unit:find("^nameplate") then
		return unit
	end
	return nil
end

-- Is this plate the player's target? Several checks, any one is enough: on Forever the frame
-- from GetNamePlateForUnit("target") did not match the plate being painted, so also compare
-- UnitFrames, the target plate's unit token, and a readable UnitIsUnit.
local function IsTargetPlate(unit, plate)
	local t = pass.targetPlate
	if t then
		if plate == t or plate.UnitFrame == t or (t.UnitFrame and (t.UnitFrame == plate or t.UnitFrame == plate.UnitFrame)) then
			return true
		end
		if pass.targetToken == nil then
			pass.targetToken = UnitToken(t) or (t.UnitFrame and UnitToken(t.UnitFrame)) or false
		end
		if pass.targetToken and pass.targetToken == unit then
			return true
		end
	end
	local ok, same = pcall(UnitIsUnit, unit, "target")
	return ok and not Secret(same) and same == true
end

local function PaintCps(f, unit, plate)
	if not f.cps then
		return false
	end
	local cp = pass.cp ~= nil and IsTargetPlate(unit, plate) and pass.cp or nil
	-- Points > 0 always; empty pips only in cat form when hideAtZero is off.
	local showCps = cp ~= nil and (cp > 0 or pass.catForm)
	if not showCps then
		Kit.ClearSlot(plate, "pips")
		SetShownCached(f.cps, "_cpShown", f, false)
		f._cp = nil
		return false
	end
	local pos = pass.cpsPos
	local vertical = pos == "LEFT" or pos == "RIGHT"
	if f._cpVertical ~= vertical then
		f._cpVertical = vertical
		LayoutCps(f, vertical)
	end
	local long, short = (MAX_CP * PIP_STEP - 4) * pass.cpsScale, 20 * pass.cpsScale
	Kit.SetSlot(plate, "pips", f.cps, pos, vertical and short or long, vertical and long or short, pass.cpsScale)
	if f._cpScale ~= pass.cpsScale then
		f._cpScale = pass.cpsScale
		f.cps:SetScale(pass.cpsScale)
	end
	SetShownCached(f.cps, "_cpShown", f, true)
	return true
end

local function ApplyPips(f)
	local cp = pass.cp
	if f._cp == cp or not cp then
		return
	end
	f._cp = cp
	for i = 1, MAX_CP do
		SetPipLit(f.dots[i], cp >= i)
	end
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
	nameShown, cpsShown = okName and nameShown, okCps and cpsShown
	Kit.LayoutSlots(plate)
	SetShownCached(f, "_shown", f, nameShown or cpsShown)
	if cpsShown then
		ApplyPips(f)
	end
end

local function Active()
	return DB and (DB.name.enabled or (SHOW_CP_CLASS and DB.cps.enabled)) and true or false
end

local function HideOverlay(plate)
	local f = plate and overlays[plate]
	if f then
		Kit.ClearSlot(plate, "target")
		Kit.ClearSlot(plate, "pips")
		SetShownCached(f, "_shown", f, false)
		f._cp = nil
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
		-- UNIT_TARGET (ToT changed) and cast start/stop (bottom slots move past the cast bar).
		PaintUnit(unit)
	elseif event ~= "UNIT_TARGET" and event:sub(1, 15) ~= "UNIT_SPELLCAST_" then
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
	driver:SetScript("OnEvent", OnEvent)
	driver:SetScript("OnUpdate", OnTick)
	PaintAll()
end

-- Options canvas (Esc > Options > AddOns). Canvas avoids Settings control
-- taint that triggers ADDON_ACTION_FORBIDDEN on IsUserOAuthed().

local canvas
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

local function RefreshCanvas()
	if not canvas or not DB then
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
end

-- Rows match Quest Markers' options: ROW_H tall, label and control centered on one line.
local ROW_H = 34
local SECTION_GAP = 16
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

local function BuildCanvas()
	canvas = CreateFrame("Frame")
	canvas:Hide()
	canvas.OnCommit = function() end
	canvas.OnDefault = function() end
	canvas.OnRefresh = RefreshCanvas
	canvas:SetScript("OnShow", RefreshCanvas)

	-- Label column as wide as the widest label, like Quest Markers.
	do
		local probe = canvas:CreateFontString(nil, "ARTWORK", "GameFontHighlight")
		local widest = 0
		local texts = { L.TOT_NAME, L.TOT_POSITION, L.TOT_SCALE, L.COMBO, L.COMBO_HIDE_ZERO, L.COMBO_POSITION, L.COMBO_SCALE }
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

	local y = -16
	y = AddSectionHeader(canvas, y, L.SECTION_TOT)
	widgets.nameCheck, y = AddCheckRow(canvas, y, L.TOT_NAME, function(self)
		DB.name.enabled = self:GetChecked() and true or false
		Reconfigure()
	end)
	widgets.namePos, y = AddPosDropdown(canvas, y, L.TOT_POSITION, function()
		return ValidPos(DB.name.position) or "BOTTOMRIGHT"
	end, function(pos)
		DB.name.position = pos
		Reconfigure()
	end)
	widgets.nameScale, widgets.nameScaleLabel, y = AddScaleRow(canvas, y, L.TOT_SCALE, function(scale)
		DB.name.scale = scale
		Reconfigure()
	end)

	-- Always show combo options (pips still only render for Rogue/Druid).
	y = AddSectionHeader(canvas, y - SECTION_GAP, L.SECTION_COMBO)
	widgets.cpsCheck, y = AddCheckRow(canvas, y, L.COMBO, function(self)
		DB.cps.enabled = self:GetChecked() and true or false
		Reconfigure()
	end)
	widgets.cpsHideAtZero, y = AddCheckRow(canvas, y, L.COMBO_HIDE_ZERO, function(self)
		DB.cps.hideAtZero = self:GetChecked() and true or false
		Reconfigure()
	end)
	widgets.cpsPos, y = AddPosDropdown(canvas, y, L.COMBO_POSITION, function()
		return ValidPos(DB.cps.position) or "BOTTOMLEFT"
	end, function(pos)
		DB.cps.position = pos
		Reconfigure()
	end)
	widgets.cpsScale, widgets.cpsScaleLabel, y = AddScaleRow(canvas, y, L.COMBO_SCALE, function(scale)
		DB.cps.scale = scale
		Reconfigure()
	end)

	return canvas
end

local optionsCategory

local function RegisterOptions()
	local frame = BuildCanvas()
	local category, layout = Settings.RegisterCanvasLayoutCategory(frame, L.OPTIONS_TITLE)
	if layout and layout.AddAnchorPoint then
		layout:AddAnchorPoint("TOPLEFT", 10, -10)
		layout:AddAnchorPoint("BOTTOMRIGHT", -10, 10)
	end
	Settings.RegisterAddOnCategory(category)
	PandiaLauncher.PandiaNameplates.RegisterSubcategory(category)
	optionsCategory = category
end

function PandiaNameplates_OnAddonCompartmentClick()
	if InCombatLockdown() or not optionsCategory then
		return
	end
	Settings.OpenToCategory(optionsCategory:GetID())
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
