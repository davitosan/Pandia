-- Custom NPC tracking: the player's own list of NPCs to mark, besides quest NPCs.
-- Matching happens in ComputeDecision (PandiaQuestMarkers.lua) through CustomLogic.
-- This file: add/remove helpers, the unit right-click menu entry, and the options subpage.

local ADDON, ns = ...
local L = PandiaQuestMarkersLocale
local Kit = PandiaKit[ADDON]
local CustomLogic = PandiaQuestMarkersCustomLogic
local SafeText = PandiaQuestMarkersQuestLogic.SafeText
local UnitGUIDSafe = ns.UnitGUIDSafe
local Secret = PandiaQuestMarkersQuestLogic.Secret
local DB

local RefreshList

local function List()
	if not DB then
		return nil
	end
	if type(DB.customNpcs) ~= "table" then
		DB.customNpcs = {}
	end
	return DB.customNpcs
end

local function Changed()
	ns.InvalidateDecisions()
	-- The list decides whether scanning stays on while the context is off.
	ns.InvalidateContext()
	local allowed = ns.ApplyContextGate()
	ns.UpdateTicker(allowed)
	if allowed then
		ns.ScanVisible()
	end
	if RefreshList then
		RefreshList()
	end
end

local function Say(fmt, ...)
	local frame = DEFAULT_CHAT_FRAME
	if frame and frame.AddMessage then
		frame:AddMessage("|cff33ff99" .. L.OPTIONS_TITLE .. "|r: " .. string.format(fmt, ...))
	end
end

local function Label(id, name)
	return string.format("%s (%d)", name or L.CUSTOM_UNKNOWN_NAME, id)
end

-- npcID and readable name of a unit, or nil when it is not an NPC or its guid is secret.
local function UnitNpc(unit)
	local id = CustomLogic.NpcIdFromGUID(UnitGUIDSafe(unit))
	if not id then
		return nil
	end
	local ok, name = pcall(UnitName, unit)
	name = ok and SafeText(name) or nil
	return id, name ~= "" and name or nil
end

-- Name of an NPC ID from the game's creature cache, through a unit hyperlink tooltip.
-- nil when the client has not seen that NPC yet; the request then makes it ask the server,
-- so a second try a moment later usually has the name.
local function LookupName(id)
	if not (C_TooltipInfo and C_TooltipInfo.GetHyperlink) then
		return nil
	end
	local ok, data = pcall(C_TooltipInfo.GetHyperlink, "unit:Creature-0-0-0-0-" .. id .. "-0000000000")
	local line = ok and type(data) == "table" and type(data.lines) == "table" and data.lines[1]
	local name = type(line) == "table" and SafeText(line.leftText) or nil
	return name ~= "" and name or nil
end

-- Retry delays in seconds. The game sends no event when the name arrives, so ask again a few
-- times; a slow server can take more than a second.
local NAME_RETRY = { 1, 2, 3 } -- after 1, 3 and 6 seconds
local asked = {} -- IDs already looked up this session, so the list does not ask again on every refresh

-- Fills in the name of an unnamed entry. try is the retry count so far (0 on the first ask).
local function FillName(id, try)
	local list = List()
	local entry = list and list[id]
	if type(entry) ~= "table" or entry.name then
		return
	end
	local name = LookupName(id)
	if name then
		entry.name = name
		if RefreshList then
			RefreshList()
		end
	elseif NAME_RETRY[try + 1] and C_Timer then
		C_Timer.After(NAME_RETRY[try + 1], function()
			FillName(id, try + 1)
		end)
	end
end

local function Track(id, name)
	local list = List()
	if not list or not id then
		return false
	end
	local entry = CustomLogic.Add(list, id, name or LookupName(id))
	Changed()
	Say(L.CUSTOM_ADDED, Label(id, entry.name))
	if not entry.name then
		asked[id] = true
		FillName(id, 0)
	end
	return true
end
ns.TrackNpc = Track

local function Untrack(id)
	local list = List()
	if not list or not list[id] then
		return
	end
	local name = list[id].name
	list[id] = nil
	Changed()
	Say(L.CUSTOM_REMOVED, Label(id, name))
end
ns.UntrackNpc = Untrack

local function SetEnabled(id, on)
	local list = List()
	if list and type(list[id]) == "table" then
		list[id].enabled = on and true or false
		Changed()
	end
end

-- Returns true when the unit was an NPC that could be added.
local function TrackUnit(unit)
	local id, name = UnitNpc(unit)
	if not id then
		Say(L.CUSTOM_NOT_NPC)
		return false
	end
	return Track(id, name)
end
ns.TrackUnit = TrackUnit

-- Unit right-click menu ---------------------------------------------------------
-- Target, focus and boss frames. Players get no entry, and neither does a unit whose guid or name
-- is secret (inside instances). Anything an addon adds to a menu is tainted, and the menu then lays
-- out under that taint: the menu's own title holds the unit name, so when that name is secret its
-- width comes back secret and Blizzard's layout errors (FrameUtil GetUnscaledFrameRect). So a
-- secret unit must get no element at all, not even a divider or an explanatory title.
local MENU_TAGS = { MENU_UNIT_TARGET = "target", MENU_UNIT_FOCUS = "focus", MENU_UNIT_BOSS = false }

local function UnitNameSecret(unit)
	local ok, name = pcall(UnitName, unit)
	return not ok or Secret(name)
end

local function AddMenuEntry(tag, fallbackUnit)
	Menu.ModifyMenu(tag, function(_, root, contextData)
		local unit = contextData and contextData.unit or fallbackUnit
		if not unit then
			return
		end
		local id, name = UnitNpc(unit)
		if not id or UnitNameSecret(unit) then
			return
		end
		local tracked = CustomLogic.Tracked(List(), id) ~= nil
		root:CreateDivider()
		root:CreateButton(tracked and L.CUSTOM_MENU_UNTRACK or L.CUSTOM_MENU_TRACK, function()
			if tracked then
				Untrack(id)
			else
				Track(id, name)
			end
		end)
	end)
end

local function HookUnitMenus()
	if type(Menu) ~= "table" or type(Menu.ModifyMenu) ~= "function" then
		return
	end
	for tag, unit in pairs(MENU_TAGS) do
		pcall(AddMenuEntry, tag, unit or nil)
	end
end

-- Options subpage -------------------------------------------------------------
local ROW_H = 26
local rows = {}
local content, emptyText

local function RowFor(i)
	local row = rows[i]
	if row then
		return row
	end
	row = CreateFrame("Frame", nil, content)
	row:SetSize(480, ROW_H)
	row.check = CreateFrame("CheckButton", nil, row, "UICheckButtonTemplate")
	row.check:SetPoint("LEFT", 0, 0)
	row.check:SetScript("OnClick", function(self)
		SetEnabled(row.id, self:GetChecked())
	end)
	row.label = row:CreateFontString(nil, "ARTWORK", "GameFontHighlight")
	row.label:SetPoint("LEFT", row.check, "RIGHT", 4, 0)
	row.label:SetWidth(330)
	row.label:SetJustifyH("LEFT")
	row.label:SetWordWrap(false)
	row.remove = CreateFrame("Button", nil, row, "UIPanelButtonTemplate")
	row.remove:SetSize(90, 22)
	row.remove:SetPoint("RIGHT", 0, 0)
	row.remove:SetText(L.CUSTOM_REMOVE)
	row.remove:SetScript("OnClick", function()
		Untrack(row.id)
	end)
	rows[i] = row
	return row
end

RefreshList = function()
	if not content or not DB then
		return
	end
	local sorted = CustomLogic.Sorted(List())
	for i = 1, #sorted do
		local e = sorted[i]
		local row = RowFor(i)
		row.id = e.id
		row:ClearAllPoints()
		row:SetPoint("TOPLEFT", content, "TOPLEFT", 0, -(i - 1) * ROW_H)
		row.check:SetChecked(e.enabled)
		row.label:SetText(Label(e.id, e.name))
		row:Show()
	end
	-- Entries added by ID before names were looked up, or while the client did not know them.
	for i = 1, #sorted do
		local id = sorted[i].id
		if not sorted[i].name and not asked[id] then
			asked[id] = true
			FillName(id, 0)
		end
	end
	for i = #sorted + 1, #rows do
		rows[i]:Hide()
	end
	content:SetHeight(math.max(ROW_H, #sorted * ROW_H))
	emptyText:SetShown(#sorted == 0)
end

local function BuildCanvas()
	local canvas = CreateFrame("Frame")
	canvas:Hide()
	canvas.OnCommit = function() end
	canvas.OnDefault = function() end
	canvas.OnRefresh = function()
		RefreshList()
	end
	canvas:SetScript("OnShow", function()
		RefreshList()
	end)

	local y = Kit.AddSectionHeader(canvas, -16, L.CUSTOM_TITLE)
	local help = canvas:CreateFontString(nil, "ARTWORK", "GameFontHighlightSmall")
	help:SetPoint("TOPLEFT", 16, y)
	help:SetWidth(520)
	help:SetJustifyH("LEFT")
	help:SetText(L.CUSTOM_HELP)
	y = y - 46

	local addTarget = CreateFrame("Button", nil, canvas, "UIPanelButtonTemplate")
	addTarget:SetSize(180, 22)
	addTarget:SetPoint("TOPLEFT", 16, y)
	addTarget:SetText(L.CUSTOM_ADD_TARGET)
	addTarget:SetScript("OnClick", function()
		TrackUnit("target")
	end)
	y = y - 34

	local inputLabel = canvas:CreateFontString(nil, "ARTWORK", "GameFontHighlight")
	inputLabel:SetPoint("TOPLEFT", 16, y - 4)
	inputLabel:SetText(L.CUSTOM_ADD_ID)
	local input = CreateFrame("EditBox", nil, canvas, "InputBoxTemplate")
	input:SetSize(200, 22)
	input:SetPoint("LEFT", inputLabel, "RIGHT", 12, 0)
	input:SetAutoFocus(false)
	local addId = CreateFrame("Button", nil, canvas, "UIPanelButtonTemplate")
	addId:SetSize(80, 22)
	addId:SetPoint("LEFT", input, "RIGHT", 8, 0)
	addId:SetText(L.CUSTOM_ADD)
	local function AddTyped()
		local id = CustomLogic.ParseInput(input:GetText())
		if not id then
			Say(L.CUSTOM_BAD_ID)
			return
		end
		local entry = List() and List()[id]
		Track(id, entry and entry.name or nil)
		input:SetText("")
		input:ClearFocus()
	end
	addId:SetScript("OnClick", AddTyped)
	input:SetScript("OnEnterPressed", AddTyped)
	input:SetScript("OnEscapePressed", function(self)
		self:ClearFocus()
	end)
	y = y - 40

	local scroll = CreateFrame("ScrollFrame", nil, canvas, "UIPanelScrollFrameTemplate")
	scroll:SetPoint("TOPLEFT", 16, y)
	scroll:SetPoint("BOTTOMRIGHT", -30, 12)
	content = CreateFrame("Frame", nil, scroll)
	content:SetSize(480, ROW_H)
	scroll:SetScrollChild(content)
	emptyText = content:CreateFontString(nil, "ARTWORK", "GameFontDisable")
	emptyText:SetPoint("TOPLEFT", 4, -4)
	emptyText:SetText(L.CUSTOM_EMPTY)
	return canvas
end

function ns.RegisterCustomOptions(parentCategory)
	if not Settings.RegisterCanvasLayoutSubcategory then
		return
	end
	Settings.RegisterCanvasLayoutSubcategory(parentCategory, BuildCanvas(), L.CUSTOM_TITLE)
end

function ns.CustomOnDBReady(db)
	DB = db
	HookUnitMenus()
end
