-- Options canvas for PandiaQuestMarkers (Esc > Options > AddOns).
-- Shares state with PandiaQuestMarkers.lua and Toast.lua through the addon namespace.

local ADDON, ns = ...
local L = PandiaQuestMarkersLocale
local Kit = PandiaKit[ADDON]
local Defaults = ns.Defaults
local SOUND_KEYS, SOUND_ID, SOUND_LABEL = ns.SOUND_KEYS, ns.SOUND_ID, ns.SOUND_LABEL
local SOUND_WHEN_KEYS, SOUND_WHEN_LABEL = ns.SOUND_WHEN_KEYS, ns.SOUND_WHEN_LABEL
local CHANNELS, CHANNEL_LABEL = ns.CHANNELS, ns.CHANNEL_LABEL
local PlayConfiguredSound = ns.PlayConfiguredSound
local SetContextFlag = ns.SetContextFlag
local HideClickMarkToast = ns.HideClickMarkToast
local ApplyContextGate = ns.ApplyContextGate
local ScanVisible = ns.ScanVisible
local DebugPrint = ns.DebugPrint
local DB

local canvas
local widgets = {}

local HasWowDropdown = Kit.HasWowDropdown

local function RefreshDropdown(drop)
	if not drop then
		return
	end
	if drop.GenerateMenu then
		drop:GenerateMenu()
	elseif drop.Refresh then
		drop:Refresh()
	end
end

local function RefreshCanvas()
	if not canvas or not DB then
		return
	end
	widgets.solo:SetChecked(DB.solo)
	widgets.group:SetChecked(DB.group)
	widgets.raid:SetChecked(DB.raid)
	widgets.pvp:SetChecked(DB.pvp)
	widgets.clickMark:SetChecked(DB.clickMark)
	widgets.skipTapDenied:SetChecked(DB.skipTapDenied ~= false)
	widgets.plateProgress:SetChecked(DB.plateProgress)
	RefreshDropdown(widgets.plateProgressShow)
	RefreshDropdown(widgets.plateProgressPos)
	widgets.debug:SetChecked(DB.debug)
	widgets.sound:SetChecked(DB.sound)
	RefreshDropdown(widgets.soundKey)
	RefreshDropdown(widgets.soundChannel)
	RefreshDropdown(widgets.soundWhen)
end

local AddSectionHeader = Kit.AddSectionHeader

local function AddLabeledCheck(parent, x, y, labelText, onClick)
	local check = CreateFrame("CheckButton", nil, parent, "UICheckButtonTemplate")
	check:SetPoint("TOPLEFT", x, y)
	check:SetScript("OnClick", onClick)
	local label = parent:CreateFontString(nil, "ARTWORK", "GameFontHighlight")
	label:SetPoint("LEFT", check, "RIGHT", 4, 0)
	label:SetText(labelText)
	return check
end

-- Every row is ROW_H tall with label and control centered on the same line.
local ROW_H = 34
local SECTION_GAP = 16

local function AddRowLabel(parent, y, text, labelW)
	local label = parent:CreateFontString(nil, "ARTWORK", "GameFontHighlight")
	label:SetPoint("LEFT", parent, "TOPLEFT", 16, y - 16)
	label:SetWidth(labelW)
	label:SetWordWrap(false)
	label:SetJustifyH("LEFT")
	label:SetText(text)
end

local function AddCheckRow(parent, y, labelText, onClick, labelW, controlX)
	AddRowLabel(parent, y, labelText, labelW)
	local check = CreateFrame("CheckButton", nil, parent, "UICheckButtonTemplate")
	check:SetPoint("TOPLEFT", controlX, y)
	check:SetScript("OnClick", onClick)
	return check, y - ROW_H
end

local function AddChoiceDropdown(parent, y, labelText, keys, getKey, setKey, labelFn, labelW, controlX)
	AddRowLabel(parent, y, labelText, labelW)

	if HasWowDropdown() then
		local drop = CreateFrame("DropdownButton", nil, parent, "WowStyle1DropdownTemplate")
		drop:SetPoint("LEFT", parent, "TOPLEFT", controlX, y - 16)
		drop:SetWidth(180)
		drop:SetupMenu(function(_, root)
			for i = 1, #keys do
				local key = keys[i]
				root:CreateRadio(labelFn(key), function()
					return getKey() == key
				end, function()
					setKey(key)
				end)
			end
		end)
		return drop, y - ROW_H
	end

	local btn = CreateFrame("Button", nil, parent, "UIPanelButtonTemplate")
	btn:SetSize(180, 22)
	btn:SetPoint("LEFT", parent, "TOPLEFT", controlX, y - 16)
	function btn:Refresh()
		self:SetText(labelFn(getKey()))
	end
	btn:SetScript("OnClick", function(self)
		local cur = getKey()
		local nextKey = keys[1]
		for i = 1, #keys do
			if keys[i] == cur then
				nextKey = keys[i % #keys + 1]
				break
			end
		end
		setKey(nextKey)
		self:Refresh()
	end)
	btn:Refresh()
	return btn, y - ROW_H
end

local function SoundWhenSummary()
	DB.soundWhen = DB.soundWhen or Defaults().soundWhen
	local n = 0
	for i = 1, #SOUND_WHEN_KEYS do
		if DB.soundWhen[SOUND_WHEN_KEYS[i]] then
			n = n + 1
		end
	end
	if n == 0 then
		return L.SOUND_WHEN_NONE
	end
	if n == #SOUND_WHEN_KEYS then
		return L.SOUND_WHEN_ALL
	end
	local parts = {}
	for i = 1, #SOUND_WHEN_KEYS do
		local key = SOUND_WHEN_KEYS[i]
		if DB.soundWhen[key] then
			parts[#parts + 1] = SOUND_WHEN_LABEL[key]()
		end
	end
	return table.concat(parts, ", ")
end

local function AddMultiCheckboxDropdown(parent, y, labelText, keys, labelFn, isOn, setOn, summaryFn, labelW, controlX)
	AddRowLabel(parent, y, labelText, labelW)

	if HasWowDropdown() then
		local drop = CreateFrame("DropdownButton", nil, parent, "WowStyle1DropdownTemplate")
		drop:SetPoint("LEFT", parent, "TOPLEFT", controlX, y - 16)
		drop:SetWidth(280)
		drop:SetupMenu(function(_, root)
			for i = 1, #keys do
				local key = keys[i]
				root:CreateCheckbox(labelFn(key), function()
					return isOn(key)
				end, function()
					setOn(key, not isOn(key))
					if drop.GenerateMenu then
						drop:GenerateMenu()
					end
				end)
			end
		end)
		-- Show summary on the closed control when possible.
		if drop.SetDefaultText then
			drop:SetDefaultText(summaryFn())
		end
		function drop:Refresh()
			if self.SetDefaultText then
				self:SetDefaultText(summaryFn())
			end
			if self.GenerateMenu then
				self:GenerateMenu()
			end
		end
		return drop, y - ROW_H
	end

	local btn = CreateFrame("Button", nil, parent, "UIPanelButtonTemplate")
	btn:SetSize(280, 22)
	btn:SetPoint("LEFT", parent, "TOPLEFT", controlX, y - 16)
	function btn:Refresh()
		self:SetText(summaryFn())
	end
	btn:SetScript("OnClick", function(self)
		local key = keys[1]
		for i = 1, #keys do
			if isOn(keys[i]) then
				key = keys[i % #keys + 1]
				break
			end
		end
		for i = 1, #keys do
			setOn(keys[i], keys[i] == key)
		end
		self:Refresh()
	end)
	btn:Refresh()
	return btn, y - ROW_H
end

local function BuildCanvas()
	canvas = CreateFrame("Frame")
	canvas:Hide()
	canvas.OnCommit = function() end
	canvas.OnDefault = function() end
	canvas.OnRefresh = RefreshCanvas
	canvas:SetScript("OnShow", RefreshCanvas)

	local y = -16
	local labelW = 240
	do
		local probe = canvas:CreateFontString(nil, "ARTWORK", "GameFontHighlight")
		local widest = 0
		local texts = { L.CLICK_MARK, L.SKIP_TAP_DENIED, L.PLATE_PROGRESS, L.PLATE_PROGRESS_SHOW, L.PLATE_PROGRESS_POS, L.SOUND_ENABLE, L.SOUND_WHEN, L.SOUND, L.SOUND_CHANNEL, L.DEBUG }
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
	end
	local controlX = 16 + labelW + 12
	y = AddSectionHeader(canvas, y, L.SECTION_CONTEXT)
	widgets.solo = AddLabeledCheck(canvas, 16, y, L.CTX_SOLO, function(self)
		SetContextFlag("solo", self:GetChecked())
	end)
	widgets.group = AddLabeledCheck(canvas, 140, y, L.CTX_GROUP, function(self)
		SetContextFlag("group", self:GetChecked())
	end)
	widgets.raid = AddLabeledCheck(canvas, 264, y, L.CTX_RAID, function(self)
		SetContextFlag("raid", self:GetChecked())
	end)
	widgets.pvp = AddLabeledCheck(canvas, 388, y, L.CTX_PVP, function(self)
		SetContextFlag("pvp", self:GetChecked())
	end)
	y = y - ROW_H
	widgets.clickMark, y = AddCheckRow(canvas, y, L.CLICK_MARK, function(self)
		DB.clickMark = self:GetChecked() and true or false
		if not DB.clickMark then
			HideClickMarkToast()
		end
	end, labelW, controlX)
	widgets.skipTapDenied, y = AddCheckRow(canvas, y, L.SKIP_TAP_DENIED, function(self)
		DB.skipTapDenied = self:GetChecked() and true or false
		ns.InvalidateDecisions()
		if ApplyContextGate() then
			ScanVisible()
		end
	end, labelW, controlX)

	y = AddSectionHeader(canvas, y - SECTION_GAP, L.SECTION_PROGRESS)
	widgets.plateProgress, y = AddCheckRow(canvas, y, L.PLATE_PROGRESS, function(self)
		DB.plateProgress = self:GetChecked() and true or false
		if ApplyContextGate() then
			ScanVisible()
		end
	end, labelW, controlX)
	widgets.plateProgressShow, y = AddChoiceDropdown(canvas, y, L.PLATE_PROGRESS_SHOW, ns.PROGRESS_SHOW, function()
		return L["SHOW_" .. tostring(DB.plateProgressShow)] and DB.plateProgressShow or "all"
	end, function(show)
		DB.plateProgressShow = show
		ns.InvalidateDecisions()
		if ApplyContextGate() then
			ScanVisible()
		end
	end, function(show)
		return L["SHOW_" .. show]
	end, labelW, controlX)
	widgets.plateProgressPos, y = AddChoiceDropdown(canvas, y, L.PLATE_PROGRESS_POS, ns.PROGRESS_POSITIONS, function()
		return L["POS_" .. tostring(DB.plateProgressPos)] and DB.plateProgressPos or "BOTTOM"
	end, function(pos)
		DB.plateProgressPos = pos
		if ApplyContextGate() then
			ScanVisible()
		end
	end, function(pos)
		return L["POS_" .. pos]
	end, labelW, controlX)

	y = AddSectionHeader(canvas, y - SECTION_GAP, L.SECTION_SOUND)
	widgets.sound, y = AddCheckRow(canvas, y, L.SOUND_ENABLE, function(self)
		DB.sound = self:GetChecked() and true or false
	end, labelW, controlX)
	widgets.soundWhen, y = AddMultiCheckboxDropdown(canvas, y, L.SOUND_WHEN, SOUND_WHEN_KEYS, function(key)
		return SOUND_WHEN_LABEL[key]()
	end, function(key)
		DB.soundWhen = DB.soundWhen or Defaults().soundWhen
		return DB.soundWhen[key] and true or false
	end, function(key, on)
		DB.soundWhen = DB.soundWhen or Defaults().soundWhen
		DB.soundWhen[key] = on and true or false
	end, SoundWhenSummary, labelW, controlX)

	local soundY = y
	widgets.soundKey, y = AddChoiceDropdown(canvas, y, L.SOUND, SOUND_KEYS, function()
		return SOUND_ID[DB.soundKey] and DB.soundKey or "friend"
	end, function(key)
		DB.soundKey = key
	end, function(key)
		return SOUND_LABEL[key]()
	end, labelW, controlX)
	local preview = CreateFrame("Button", nil, canvas, "UIPanelButtonTemplate")
	preview:SetSize(90, 22)
	preview:SetPoint("LEFT", canvas, "TOPLEFT", controlX + 188, soundY - 16)
	preview:SetText(L.SOUND_PREVIEW)
	preview:SetScript("OnClick", PlayConfiguredSound)
	widgets.soundPreview = preview

	widgets.soundChannel, y = AddChoiceDropdown(canvas, y, L.SOUND_CHANNEL, CHANNELS, function()
		return CHANNEL_LABEL[DB.soundChannel] and DB.soundChannel or "SFX"
	end, function(key)
		DB.soundChannel = key
	end, function(key)
		return CHANNEL_LABEL[key]()
	end, labelW, controlX)

	y = AddSectionHeader(canvas, y - SECTION_GAP, L.SECTION_ADVANCED)
	widgets.debug, y = AddCheckRow(canvas, y, L.DEBUG, function(self)
		DB.debug = self:GetChecked() and true or false
		if DB.debug then
			DebugPrint("debug logging enabled")
		end
	end, labelW, controlX)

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
	PandiaLauncher.PandiaQuestMarkers.RegisterSubcategory(category)
	optionsCategory = category
end

function PandiaQuestMarkers_OnAddonCompartmentClick()
	if InCombatLockdown() or not optionsCategory then
		return
	end
	Settings.OpenToCategory(optionsCategory:GetID())
end

function ns.OptionsOnDBReady(db)
	DB = db
end
ns.RegisterOptions = RegisterOptions
