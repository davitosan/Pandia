-- Nameplate ToT names + Forever combo pips (Blizzard class templates).
-- Event-driven: one overlay per nameplate frame, repainted on events plus a slow safety tick.
-- Each overlay remembers what it last applied, so a repaint only touches what changed.

local L = PandiaNameplatesLocale
local Kit = PandiaKit.PandiaNameplates
local MAX_CP = 5
local _, PLAYER_CLASS = UnitClass("player")
local SHOW_CP_CLASS = PLAYER_CLASS == "ROGUE" or PLAYER_CLASS == "DRUID"
local CP_TEMPLATE = PLAYER_CLASS == "DRUID" and "DruidComboPointTemplate" or "RogueComboPointTemplate"
local DB
local CAT_FORM = 1
-- Safety repaint for anything events miss (secret-value cases, mark icons from other addons).
local SAFETY_TICK = 0.5

-- ToT name: no LEFT/RIGHT (Forever clips past the plate edge).
local POSITIONS = { "TOPLEFT", "TOP", "TOPRIGHT", "BOTTOMLEFT", "BOTTOM", "BOTTOMRIGHT" }
-- Combo pips: LEFT/RIGHT keep a vertical column.
local CP_POSITIONS = { "TOPLEFT", "TOP", "TOPRIGHT", "LEFT", "RIGHT", "BOTTOMLEFT", "BOTTOM", "BOTTOMRIGHT" }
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

-- childPoint, barPoint, x, y, justifyH
local POS_ANCHOR = {
	TOPLEFT = { "BOTTOMLEFT", "TOPLEFT", 0, 2, "LEFT" },
	TOP = { "BOTTOM", "TOP", 0, 2, "CENTER" },
	TOPRIGHT = { "BOTTOMRIGHT", "TOPRIGHT", 0, 2, "RIGHT" },
	LEFT = { "RIGHT", "LEFT", -18, 0, "RIGHT" },
	RIGHT = { "LEFT", "RIGHT", 4, 0, "LEFT" },
	BOTTOMLEFT = { "TOPLEFT", "BOTTOMLEFT", 0, -1, "LEFT" },
	BOTTOM = { "TOP", "BOTTOM", 0, -1, "CENTER" },
	BOTTOMRIGHT = { "TOPRIGHT", "BOTTOMRIGHT", 0, -1, "RIGHT" },
}

local PIP_STEP = 24
-- Extra left shift for LEFT pips while a raid/quest mark sits left of the bar.
local MARK_NUDGE = 24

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
	return POS_ANCHOR[pos] and pos or nil
end

-- ToT names never use LEFT/RIGHT.
local function ValidNamePos(pos)
	if pos == "LEFT" or pos == "RIGHT" then
		return nil
	end
	return ValidPos(pos)
end

local function CastBar(uf)
	if not uf then
		return nil
	end
	local cast = uf.castBar or uf.CastBar
	if cast then
		return cast
	end
	local box = uf.CastBarsContainer
	if box and box.castBar then
		return box.castBar
	end
	if uf.CastBarFrame then
		return uf.CastBarFrame.castBar or uf.CastBarFrame
	end
	return nil
end

-- Cheap check first: a readable cast bar answers directly. Only a forbidden bar needs the API.
local function UnitHasCastBar(unit, cast)
	if not cast then
		return false
	end
	if not (cast.IsForbidden and cast:IsForbidden()) then
		return cast.IsShown and cast:IsShown() or false
	end
	local ok, name = pcall(UnitCastingInfo, unit)
	if ok and name ~= nil then
		return true
	end
	ok, name = pcall(UnitChannelInfo, unit)
	return ok and name ~= nil or false
end

-- Raid/quest mark sits left of the bar; nudge LEFT pips further left when it's shown.
local function MarkShowingOnPlate(plate, uf, unit)
	if plate and plate.PandiaQuestMark and plate.PandiaQuestMark:IsShown() then
		return true
	end
	local rtf = uf and uf.RaidTargetFrame
	local icon = rtf and (rtf.RaidTargetIcon or rtf.icon)
	if icon and icon.IsShown and icon:IsShown() then
		return true
	end
	local ok, idx = pcall(GetRaidTargetIndex, unit)
	if ok and not Secret(idx) and type(idx) == "number" and idx > 0 then
		return true
	end
	return false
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
	if SHOW_CP_CLASS then
		f.cps = CreateFrame("Frame", nil, f)
		f.dots = {}
		for i = 1, MAX_CP do
			f.dots[i] = MakePip(f.cps)
		end
	end
	overlays[plate] = f
	plate.PandiaNameplates = f -- read by Quest Markers to keep its progress count clear
	return f
end

-- Forget what an overlay applied (options changed): the next paint re-applies everything.
local function ResetOverlayState(f)
	f._strata, f._level = nil, nil
	f._nameScale, f._namePos, f._nameBar, f._nameShown = nil, nil, nil, nil
	f._cpVertical, f._cpPos, f._cpBar, f._cpX, f._cpScale, f._cp, f._cpShown = nil, nil, nil, nil, nil, nil, nil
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
	pass.namePos = ValidNamePos(DB.name.position) or "BOTTOMRIGHT"
	pass.nameScale = NameScale()
	pass.cpsOn = SHOW_CP_CLASS and DB.cps.enabled and true or false
	pass.cpsPos = ValidPos(DB.cps.position) or "BOTTOMLEFT"
	pass.cpsScale = CPScale()
	pass.hideAtZero = DB.cps.hideAtZero and true or false
	pass.catForm = pass.cpsOn and not pass.hideAtZero and InCatForm() or false
end

local function SetOverlayLevel(f, plate, unit, uf)
	local cast = CastBar(uf)
	local base = (uf and uf:GetFrameLevel()) or plate:GetFrameLevel() or 0
	local level
	-- While casting, sit under the cast bar so spell name stays readable.
	if cast and UnitHasCastBar(unit, cast) then
		level = math.max(0, (cast:GetFrameLevel() or base) - 1)
	else
		level = base + 20
	end
	if f._level ~= level then
		f._level = level
		f:SetFrameLevel(level)
	end
end

local function PaintName(f, unit, bar)
	if not pass.nameOn then
		SetShownCached(f.name, "_nameShown", f, false)
		return false
	end
	local tot = TOT_TOKEN[unit]
	-- Avoid comparing unit names (can be secret on Forever); SetText accepts them.
	local okName, name, second = pcall(UnitFullName, tot)
	if not okName or name == nil then
		SetShownCached(f.name, "_nameShown", f, false)
		return false
	end
	if second ~= nil then
		local okJoin, joined = pcall(Join, name, second)
		if okJoin then
			name = joined
		end
	end
	local pos = pass.namePos
	if f._namePos ~= pos or f._nameBar ~= bar then
		local a = POS_ANCHOR[pos]
		f.name:ClearAllPoints()
		f.name:SetPoint(a[1], bar, a[2], a[3], a[4])
		f.name:SetJustifyH(a[5])
		f._namePos, f._nameBar = pos, bar
	end
	if f._nameScale ~= pass.nameScale then
		f._nameScale = pass.nameScale
		f.name:SetFont(STANDARD_TEXT_FONT, 12 * pass.nameScale, "OUTLINE")
	end
	pcall(f.name.SetText, f.name, name)
	-- Class color only for player ToTs. Pets / NPCs / unknown class stay white.
	local c
	local okPlayer, isPlayer = pcall(UnitIsPlayer, tot)
	if okPlayer and not Secret(isPlayer) and isPlayer then
		local okClass, _, class = pcall(UnitClass, tot)
		if okClass and not Secret(class) and class and C_ClassColor then
			c = C_ClassColor.GetClassColor(class)
		end
	end
	if c then
		f.name:SetTextColor(c:GetRGB())
	else
		f.name:SetTextColor(1, 1, 1)
	end
	SetShownCached(f.name, "_nameShown", f, true)
	return true
end

local function PaintCps(f, unit, plate, uf, bar)
	if not f.cps then
		return false
	end
	local cp = pass.cpsOn and PlainCP(unit) or nil
	-- Points > 0 always; empty pips only in cat form when hideAtZero is off.
	local showCps = cp ~= nil and (cp > 0 or pass.catForm)
	if not showCps then
		SetShownCached(f.cps, "_cpShown", f, false)
		return false
	end
	local pos = pass.cpsPos
	local vertical = pos == "LEFT" or pos == "RIGHT"
	if f._cpVertical ~= vertical then
		f._cpVertical = vertical
		LayoutCps(f, vertical)
	end
	local a = POS_ANCHOR[pos]
	local x = a[3]
	if pos == "LEFT" and MarkShowingOnPlate(plate, uf, unit) then
		x = x - MARK_NUDGE
	end
	if f._cpPos ~= pos or f._cpBar ~= bar or f._cpX ~= x then
		f.cps:ClearAllPoints()
		f.cps:SetPoint(a[1], bar, a[2], x, a[4])
		f._cpPos, f._cpBar, f._cpX = pos, bar, x
	end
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

local function Paint(unit, plate)
	local f = Overlay(plate)
	local uf = plate.UnitFrame
	local bar = uf and (uf.healthBar or (uf.HealthBarsContainer and uf.HealthBarsContainer.healthBar)) or plate
	-- Stay on the nameplate's strata so pips sort/hide with it (not over World Map / UI).
	local strata = plate:GetFrameStrata()
	if f._strata ~= strata then
		f._strata = strata
		f:SetFrameStrata(strata)
	end
	SetOverlayLevel(f, plate, unit, uf)
	local nameShown = PaintName(f, unit, bar)
	local cpsShown = PaintCps(f, unit, plate, uf, bar)
	SetShownCached(f, "_shown", f, nameShown or cpsShown)
end

local function Active()
	return DB and (DB.name.enabled or (SHOW_CP_CLASS and DB.cps.enabled)) and true or false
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
		-- UNIT_TARGET (ToT changed) and cast start/stop (overlay level).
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

local function AddCheckRow(parent, y, labelText, onClick)
	local label = parent:CreateFontString(nil, "ARTWORK", "GameFontHighlight")
	label:SetPoint("TOPLEFT", 16, y - 6)
	label:SetWidth(160)
	label:SetJustifyH("LEFT")
	label:SetText(labelText)
	local check = CreateFrame("CheckButton", nil, parent, "UICheckButtonTemplate")
	check:SetPoint("TOPLEFT", 180, y)
	check:SetScript("OnClick", onClick)
	return check, y - 36
end

local function AddPosDropdown(parent, y, labelText, getPos, setPos, positions)
	positions = positions or POSITIONS
	local label = parent:CreateFontString(nil, "ARTWORK", "GameFontHighlight")
	label:SetPoint("TOPLEFT", 16, y - 4)
	label:SetWidth(160)
	label:SetJustifyH("LEFT")
	label:SetText(labelText)

	if HasWowDropdown() then
		local drop = CreateFrame("DropdownButton", nil, parent, "WowStyle1DropdownTemplate")
		drop:SetPoint("TOPLEFT", 180, y)
		drop:SetWidth(160)
		drop:SetupMenu(function(_, root)
			for _, pos in ipairs(positions) do
				root:CreateRadio(POS_LABEL[pos](), function()
					return getPos() == pos
				end, function()
					setPos(pos)
				end)
			end
		end)
		return drop, y - 36
	end

	-- Fallback: cycle button if the modern dropdown template is missing.
	local btn = CreateFrame("Button", nil, parent, "UIPanelButtonTemplate")
	btn:SetSize(160, 22)
	btn:SetPoint("TOPLEFT", 180, y)
	btn.isCycle = true
	function btn:Refresh()
		local pos = ValidPos(getPos()) or positions[1]
		self:SetText(POS_LABEL[pos]())
	end
	btn:SetScript("OnClick", function(self)
		local cur = ValidPos(getPos()) or positions[1]
		local nextPos = positions[1]
		for i, pos in ipairs(positions) do
			if pos == cur then
				nextPos = positions[i % #positions + 1]
				break
			end
		end
		setPos(nextPos)
		self:Refresh()
	end)
	btn:Refresh()
	return btn, y - 36
end

local function AddScaleRow(parent, y, labelText, onValue)
	local label = parent:CreateFontString(nil, "ARTWORK", "GameFontHighlight")
	label:SetPoint("TOPLEFT", 16, y - 2)
	label:SetWidth(160)
	label:SetJustifyH("LEFT")
	label:SetText(labelText)
	local slider = CreateFrame("Slider", nil, parent, "UISliderTemplate")
	slider:SetPoint("TOPLEFT", 180, y - 2)
	slider:SetSize(160, 16)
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
	return slider, valueFS, y - 40
end

local function BuildCanvas()
	canvas = CreateFrame("Frame")
	canvas:Hide()
	canvas.OnCommit = function() end
	canvas.OnDefault = function() end
	canvas.OnRefresh = RefreshCanvas
	canvas:SetScript("OnShow", RefreshCanvas)

	local y = -16
	y = AddSectionHeader(canvas, y, L.SECTION_TOT)
	widgets.nameCheck, y = AddCheckRow(canvas, y, L.TOT_NAME, function(self)
		DB.name.enabled = self:GetChecked() and true or false
		Reconfigure()
	end)
	widgets.namePos, y = AddPosDropdown(canvas, y, L.TOT_POSITION, function()
		return ValidNamePos(DB.name.position) or "BOTTOMRIGHT"
	end, function(pos)
		DB.name.position = pos
		Reconfigure()
	end, POSITIONS)
	widgets.nameScale, widgets.nameScaleLabel, y = AddScaleRow(canvas, y, L.TOT_SCALE, function(scale)
		DB.name.scale = scale
		Reconfigure()
	end)

	-- Always show combo options (pips still only render for Rogue/Druid).
	y = y - 12
	y = AddSectionHeader(canvas, y, L.SECTION_COMBO)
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
	end, CP_POSITIONS)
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
