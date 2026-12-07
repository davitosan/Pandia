-- Appends local quest status after |Hquest: links in chat.

local L = PandiaQuestLinksLocale
local Kit = PandiaKit.PandiaQuestLinks
local LinkLogic = PandiaQuestLinksLinkLogic
local DB

local STATE_ORDER = { "failed", "ready", "onQuest", "completed", "none" }
local STATE_LABEL = {
	failed = function() return L.LABEL_FAILED end,
	ready = function() return L.LABEL_READY end,
	onQuest = function() return L.LABEL_ON_QUEST end,
	completed = function() return L.LABEL_COMPLETED end,
	none = function() return L.LABEL_NONE end,
}
local STATE_DEFAULT_TEXT = {
	failed = function() return L.FAILED end,
	ready = function() return L.READY end,
	onQuest = function() return L.ON_QUEST end,
	completed = function() return L.COMPLETED end,
	none = function() return L.NONE end,
}
local STATE_DEFAULT_COLOR = {
	failed = "ff2020",
	ready = "40ff40",
	onQuest = "ffff00",
	completed = "9d9d9d",
	none = "808080",
}

local function Defaults()
	local t = {
		minimap = PandiaLauncher.PandiaQuestLinks.Defaults().minimap,
	}
	for _, key in ipairs(STATE_ORDER) do
		t[key] = {
			enabled = key ~= "none",
			text = STATE_DEFAULT_TEXT[key](),
			color = STATE_DEFAULT_COLOR[key],
		}
	end
	return t
end

local CopyDefaults = Kit.CopyDefaults

local function HexOK(hex)
	return type(hex) == "string" and hex:match("^%x%x%x%x%x%x$") ~= nil
end

local function HexToRGB(hex)
	hex = HexOK(hex) and hex or "ffffff"
	return tonumber(hex:sub(1, 2), 16) / 255, tonumber(hex:sub(3, 4), 16) / 255, tonumber(hex:sub(5, 6), 16) / 255
end

local function RGBToHex(r, g, b)
	return string.format("%02x%02x%02x", r * 255 + 0.5, g * 255 + 0.5, b * 255 + 0.5)
end

-- Formatted "(text)" per state; rebuilt lazily after any option change.
local statusCache = {}
local NO_STATUS = false

local function FormatStatusUncached(key)
	local s = DB[key]
	if not s or not s.enabled then
		return nil
	end
	local text = s.text
	if type(text) ~= "string" or text == "" then
		return nil
	end
	local color = HexOK(s.color) and s.color or STATE_DEFAULT_COLOR[key]
	return "|cff" .. color .. "(" .. text .. ")|r"
end

local function FormatStatus(key)
	if not DB then
		return nil
	end
	local cached = statusCache[key]
	if cached == nil then
		cached = FormatStatusUncached(key) or NO_STATUS
		statusCache[key] = cached
	end
	return cached or nil
end

local function InvalidateStatus()
	wipe(statusCache)
end

local RefreshCanvas

local function SetSwatchColor(swatch, hex)
	local r, g, b = HexToRGB(hex)
	if swatch.SetColorRGB then
		swatch:SetColorRGB(r, g, b)
	elseif swatch.GetNormalTexture and swatch:GetNormalTexture() then
		swatch:GetNormalTexture():SetVertexColor(r, g, b)
	elseif swatch.tex then
		swatch.tex:SetVertexColor(r, g, b)
	end
end

local function OpenColorPicker(key, swatch)
	local r, g, b = HexToRGB(DB[key].color)
	local function apply(nr, ng, nb)
		DB[key].color = RGBToHex(nr, ng, nb)
		SetSwatchColor(swatch, DB[key].color)
		RefreshCanvas()
	end
	if ColorPickerFrame and ColorPickerFrame.SetupColorPickerAndShow then
		ColorPickerFrame:SetupColorPickerAndShow({
			r = r,
			g = g,
			b = b,
			hasOpacity = false,
			swatchFunc = function()
				apply(ColorPickerFrame:GetColorRGB())
			end,
			cancelFunc = function(prev)
				if prev then
					apply(prev.r or r, prev.g or g, prev.b or b)
				end
			end,
		})
		return
	end
	-- Legacy ColorPickerFrame
	ColorPickerFrame.func = function()
		apply(ColorPickerFrame:GetColorRGB())
	end
	ColorPickerFrame.cancelFunc = function(prev)
		if type(prev) == "table" then
			apply(prev.r, prev.g, prev.b)
		end
	end
	ColorPickerFrame:SetColorRGB(r, g, b)
	ColorPickerFrame:Show()
end

local function Annotate(questID)
	if C_QuestLog.IsOnQuest(questID) then
		if C_QuestLog.IsFailed(questID) then
			return FormatStatus("failed")
		end
		if C_QuestLog.IsComplete(questID) then
			return FormatStatus("ready")
		end
		return FormatStatus("onQuest")
	end
	if C_QuestLog.IsQuestFlaggedCompleted(questID) then
		return FormatStatus("completed")
	end
	return FormatStatus("none")
end

local function Filter(_, _, msg, ...)
	-- Forever can hand filters secret text in instances: never touch it.
	if not DB or Kit.IsSecret(msg) or type(msg) ~= "string" then
		return false
	end
	local newMsg, n = LinkLogic.Annotate(msg, Annotate)
	if n > 0 then
		return false, newMsg, ...
	end
	return false
end

for _, event in ipairs({
	"CHAT_MSG_SAY", "CHAT_MSG_YELL", "CHAT_MSG_EMOTE",
	"CHAT_MSG_WHISPER", "CHAT_MSG_WHISPER_INFORM",
	"CHAT_MSG_BN_WHISPER", "CHAT_MSG_BN_WHISPER_INFORM",
	"CHAT_MSG_PARTY", "CHAT_MSG_PARTY_LEADER",
	"CHAT_MSG_RAID", "CHAT_MSG_RAID_LEADER", "CHAT_MSG_RAID_WARNING",
	"CHAT_MSG_INSTANCE_CHAT", "CHAT_MSG_INSTANCE_CHAT_LEADER",
	"CHAT_MSG_GUILD", "CHAT_MSG_OFFICER", "CHAT_MSG_CHANNEL",
}) do
	ChatFrameUtil.AddMessageEventFilter(event, Filter)
end

-- Options (Esc > Options > AddOns): same layout as the other Pandia addons, a short
-- parent page, then the Status text page and the launcher's Minimap page last.

local canvas
local rows = {}

function RefreshCanvas()
	-- Every option edit ends here, so drop formatted strings first.
	InvalidateStatus()
	if not canvas then
		return
	end
	for key, row in pairs(rows) do
		local s = DB[key]
		row.check:SetChecked(s.enabled)
		row.text:SetText(s.text or "")
		SetSwatchColor(row.swatch, s.color or STATE_DEFAULT_COLOR[key])
		row.preview:SetText(FormatStatus(key) or ("|cff808080(" .. STATE_LABEL[key]() .. ")|r"))
	end
end

-- Rows match the other Pandia options: ROW_H tall, label and controls centered on one line.
local ROW_H = 34

local function NewCanvas()
	local frame = CreateFrame("Frame")
	frame:Hide()
	frame.OnCommit = function() end
	frame.OnDefault = function() end
	frame.OnRefresh = RefreshCanvas
	frame:SetScript("OnShow", RefreshCanvas)
	return frame
end

-- Label column as wide as the widest localized state label.
local function MeasureLabels(frame)
	local probe = frame:CreateFontString(nil, "ARTWORK", "GameFontHighlight")
	local widest = 0
	for _, key in ipairs(STATE_ORDER) do
		probe:SetText(STATE_LABEL[key]())
		local sw = probe:GetStringWidth() or 0
		if sw > widest then
			widest = sw
		end
	end
	probe:Hide()
	return math.max(100, math.ceil(widest + 8))
end

local function BuildParentCanvas()
	local frame = NewCanvas()
	local blurb = frame:CreateFontString(nil, "ARTWORK", "GameFontHighlight")
	blurb:SetPoint("TOPLEFT", 16, -16)
	blurb:SetWidth(480)
	blurb:SetJustifyH("LEFT")
	blurb:SetText(L.OPTIONS_BLURB)
	return frame
end

local function BuildStatusCanvas()
	canvas = NewCanvas()
	local labelW = MeasureLabels(canvas)
	local checkX = 16 + labelW + 12
	local textX = checkX + 42
	local swatchX = textX + 196
	local previewX = swatchX + 40

	local y = Kit.AddSectionHeader(canvas, -16, L.SECTION_STATUS)
	local function ColumnHeader(x, text)
		local h = canvas:CreateFontString(nil, "ARTWORK", "GameFontNormalSmall")
		h:SetPoint("TOPLEFT", x, y)
		h:SetText(text)
	end
	ColumnHeader(checkX + 2, L.COL_ENABLE)
	ColumnHeader(textX, L.COL_TEXT)
	ColumnHeader(swatchX, L.COL_COLOR)
	y = y - 14

	for _, key in ipairs(STATE_ORDER) do
		local row = {}
		local label = canvas:CreateFontString(nil, "ARTWORK", "GameFontHighlight")
		label:SetPoint("LEFT", canvas, "TOPLEFT", 16, y - 16)
		label:SetWidth(labelW)
		label:SetWordWrap(false)
		label:SetJustifyH("LEFT")
		label:SetText(STATE_LABEL[key]())

		row.check = CreateFrame("CheckButton", nil, canvas, "UICheckButtonTemplate")
		row.check:SetPoint("TOPLEFT", checkX, y)
		row.check:SetScript("OnClick", function(self)
			DB[key].enabled = self:GetChecked() and true or false
			RefreshCanvas()
		end)

		row.text = CreateFrame("EditBox", nil, canvas, "InputBoxTemplate")
		row.text:SetSize(180, 20)
		row.text:SetPoint("LEFT", canvas, "TOPLEFT", textX + 6, y - 16)
		row.text:SetAutoFocus(false)
		row.text:SetScript("OnEnterPressed", function(self)
			DB[key].text = self:GetText() or ""
			self:ClearFocus()
			RefreshCanvas()
		end)
		row.text:SetScript("OnEditFocusLost", function(self)
			DB[key].text = self:GetText() or ""
			RefreshCanvas()
		end)

		local swatch = CreateFrame("Button", nil, canvas, "ColorSwatchTemplate")
		if not swatch.SetColorRGB then
			swatch = CreateFrame("Button", nil, canvas)
			swatch:SetSize(24, 24)
			local tex = swatch:CreateTexture(nil, "OVERLAY")
			tex:SetAllPoints()
			tex:SetTexture("Interface\\ChatFrame\\ChatFrameColorSwatch")
			swatch.tex = tex
		end
		swatch:SetPoint("LEFT", canvas, "TOPLEFT", swatchX, y - 16)
		swatch:SetScript("OnClick", function(self)
			OpenColorPicker(key, self)
		end)
		row.swatch = swatch

		row.preview = canvas:CreateFontString(nil, "ARTWORK", "GameFontHighlight")
		row.preview:SetPoint("LEFT", canvas, "TOPLEFT", previewX, y - 16)
		row.preview:SetWidth(180)
		row.preview:SetWordWrap(false)
		row.preview:SetJustifyH("LEFT")

		rows[key] = row
		y = y - ROW_H
	end

	local reset = CreateFrame("Button", nil, canvas, "UIPanelButtonTemplate")
	reset:SetSize(120, 22)
	reset:SetPoint("TOPLEFT", 16, y - 8)
	reset:SetText(L.RESET)
	reset:SetScript("OnClick", function()
		wipe(PandiaQuestLinksDB)
		CopyDefaults(PandiaQuestLinksDB, Defaults())
		DB = PandiaQuestLinksDB
		PandiaLauncher.PandiaQuestLinks.Setup(DB, PandiaQuestLinks_OnAddonCompartmentClick)
		RefreshCanvas()
	end)
	return canvas
end

local optionsCategory, firstModuleCategory

local function RegisterOptions()
	local parent, layout = Settings.RegisterCanvasLayoutCategory(BuildParentCanvas(), L.OPTIONS_TITLE)
	if layout and layout.AddAnchorPoint then
		layout:AddAnchorPoint("TOPLEFT", 10, -10)
		layout:AddAnchorPoint("BOTTOMRIGHT", -10, 10)
	end
	Settings.RegisterAddOnCategory(parent)
	firstModuleCategory = Settings.RegisterCanvasLayoutSubcategory(parent, BuildStatusCanvas(), L.SECTION_STATUS)
	PandiaLauncher.PandiaQuestLinks.RegisterSubcategory(parent)
	optionsCategory = parent
end

function PandiaQuestLinks_OnAddonCompartmentClick()
	local category = firstModuleCategory or optionsCategory
	if InCombatLockdown() or not category then
		return
	end
	Settings.OpenToCategory(category:GetID())
end

local loader = CreateFrame("Frame")
loader:RegisterEvent("ADDON_LOADED")
loader:SetScript("OnEvent", function(_, _, name)
	if name ~= "PandiaQuestLinks" then
		return
	end
	PandiaQuestLinksDB = PandiaQuestLinksDB or {}
	CopyDefaults(PandiaQuestLinksDB, Defaults())
	DB = PandiaQuestLinksDB
	-- Defer so Settings registration is not on the ADDON_LOADED stack (taint).
	C_Timer.After(0, function()
		PandiaLauncher.PandiaQuestLinks.Setup(DB, PandiaQuestLinks_OnAddonCompartmentClick)
		RegisterOptions()
	end)
	loader:UnregisterEvent("ADDON_LOADED")
end)
