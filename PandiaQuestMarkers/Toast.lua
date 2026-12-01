-- Click-to-mark toast for PandiaQuestMarkers (secure macro buttons + visual shells).
-- Shares state with PandiaQuestMarkers.lua through the addon namespace.

local _, ns = ...
local L = PandiaQuestMarkersLocale
local ToastLogic = PandiaQuestMarkersToastLogic
local MARK_ORDER = ns.MARK_ORDER
-- Token order for toast rows (target first, mouseover last).
local TOAST_UNITS = { "target", "softenemy", "softfriend", "softinteract", "mouseover" }
local marks = ns.marks
local suppressed = ns.suppressed
local IconInUse = ns.IconInUse
local QuestMarkDecision = ns.QuestMarkDecision
local UnitGUIDSafe = ns.UnitGUIDSafe
local UnitNameSafe = ns.UnitNameSafe
local UnitLooksDead = ns.UnitLooksDead
local RealMarkIndex = ns.RealMarkIndex
local FindUnitByGUID = ns.FindUnitByGUID
local PlateToken = ns.PlateToken
local PlateTokenForGUID = ns.PlateTokenForGUID
local CurrentPlates = ns.CurrentPlates
local ContextAllowed = ns.ContextAllowed
local RaidIconPath = ns.RaidIconPath
local Secret = PandiaQuestMarkersQuestLogic.Secret
local DB

-- Reused between calls (PeekIcon runs once per row per pass).
local blocked = {}
local reserved = {}

local function PeekIcon(guid)
	local existing = marks[guid]
	if existing then
		return existing.icon
	end
	wipe(blocked)
	for i = 1, #MARK_ORDER do
		local icon = MARK_ORDER[i]
		if reserved[icon] or IconInUse(icon) then
			blocked[icon] = true
		end
	end
	return ToastLogic.ReservePeek(MARK_ORDER, blocked)
end

local function AssignToastIcons(list)
	wipe(reserved)
	local n = 0
	for i = 1, #list do
		local kind = list[i]
		local icon = kind.guid and PeekIcon(kind.guid) or nil
		if icon then
			reserved[icon] = true
			kind.icon = icon
			n = n + 1
			list[n] = kind
		end
	end
	for i = n + 1, #list do
		list[i] = nil
	end
end

-- Horizontal click-to-mark toast: one slot per NPC name; stays while unmarked quest mobs exist.
-- Pre-sized visual shells (never SetSize after create) + separate secure button host.
-- Host is NOT anchored to the shell (that made shell SetSize/Show protected in combat).
local toast -- secure click host
local toastShell -- active visual chrome
local toastShells = {} -- [slotCount] = pre-sized shell
local toastWantShown = false
local toastPaused = false -- X until no eligible mobs remain
local toastStickyKinds = nil -- last shown rows; kept briefly after mouseover leaves
local TOAST_STICKY_SEC = 15
local toastFitCount = 1
local toastShownCount = 1 -- shell actually on screen; combat cannot swap it
-- Last shell layout applied out of combat; FitToastShell skips identical re-layouts.
local appliedFitCount, appliedWantShown
local toastPosX, toastPosY = 0, -120
local TOAST_MAX_SLOTS = 4
local TOAST_SLOT_W = 90
local TOAST_BODY_H = 50
local TOAST_HDR_H = 28 -- room under overhanging header plaque / close
local TOAST_PAD = 14
local TOAST_H = TOAST_HDR_H + TOAST_BODY_H + TOAST_PAD
local TOAST_CLOSE_W = 32 -- UIPanelCloseButton hit size
local TOAST_TITLE_PAD = 48 -- space around title text inside the plaque / before the X
-- Floor from locale title + padding + close; raised when the first shell measures the real string.
local TOAST_W_MIN = 200
local TOAST_W_MAX = 32 + TOAST_MAX_SLOTS * TOAST_SLOT_W

local function ToastWidthForCount(n)
	return ToastLogic.ToastWidthForCount(n, TOAST_W_MIN, TOAST_SLOT_W, TOAST_MAX_SLOTS)
end

local function CaptureShellPos(shell)
	if not shell then
		return
	end
	local parent = UIParent
	local scale = shell:GetEffectiveScale() / parent:GetEffectiveScale()
	local left = shell:GetLeft() or 0
	local top = shell:GetTop() or 0
	local pW = parent:GetWidth() or 1
	local pH = parent:GetHeight() or 1
	toastPosX = left * scale + (shell:GetWidth() * scale) / 2 - pW / 2
	toastPosY = top * scale - pH
	if DB then
		DB.toastX = toastPosX
		DB.toastY = toastPosY
	end
end

local function PlaceToastFrames()
	if InCombatLockdown() then
		return
	end
	local shell = toastShells[toastFitCount] or toastShell
	if not shell then
		return
	end
	shell:ClearAllPoints()
	shell:SetPoint("TOP", UIParent, "TOP", toastPosX, toastPosY)
	if toast then
		local w = ToastWidthForCount(toastFitCount)
		toast:ClearAllPoints()
		toast:SetPoint("TOP", UIParent, "TOP", toastPosX - w / 2 + TOAST_W_MAX / 2, toastPosY)
	end
end

local function LayoutToastButtons(count)
	if InCombatLockdown() or not toast or not toast.rows then
		return
	end
	local n = ToastLogic.ClampSlotCount(count or toastFitCount, TOAST_MAX_SLOTS)
	local shell = toastShells[n] or toastShell
	if not shell then
		return
	end
	-- Anchor to the visible shell so portraits stay centered in the title-min body
	-- even after the toast host was left-aligned at create time.
	local shellW = shell:GetWidth() or ToastWidthForCount(n)
	local left = ToastLogic.SlotLeft(shellW, n, TOAST_SLOT_W)
	local level = (shell:GetFrameLevel() or 1) + 20
	for i = 1, TOAST_MAX_SLOTS do
		local btn = toast.rows[i]
		btn:SetFrameLevel(level)
		btn:ClearAllPoints()
		btn:SetPoint("TOPLEFT", shell, "TOPLEFT", left + (i - 1) * TOAST_SLOT_W, -(TOAST_HDR_H + 2))
	end
end

local function FitToastShell(count)
	if count then
		toastFitCount = ToastLogic.ClampSlotCount(count, TOAST_MAX_SLOTS)
	end
	local active = toastShells[toastFitCount]
	if not active then
		return
	end
	toastShell = active
	-- Secure click buttons are anchored to the shell, so Show/Hide is combat-protected.
	if InCombatLockdown() then
		return
	end
	toastShownCount = toastFitCount
	if appliedFitCount == toastFitCount and appliedWantShown == toastWantShown then
		return
	end
	appliedFitCount, appliedWantShown = toastFitCount, toastWantShown
	for n, shell in pairs(toastShells) do
		if toastWantShown and n == toastFitCount then
			shell:Show()
		else
			shell:Hide()
		end
	end
	LayoutToastButtons(toastFitCount)
	PlaceToastFrames()
end

-- Extra slots stay hidden until the frame can grow. Showing them in combat draws past the shell.
local function ShellSlotsOnScreen()
	if not InCombatLockdown() then
		return toastFitCount
	end
	local n = toastShownCount or 1
	if n < 1 then
		return 1
	elseif n > TOAST_MAX_SLOTS then
		return TOAST_MAX_SLOTS
	end
	return n
end

local function ApplyToastVisibility()
	if InCombatLockdown() then
		return
	end
	if toastWantShown then
		FitToastShell(toastFitCount)
		if toast then
			toast:Show()
		end
	else
		for _, shell in pairs(toastShells) do
			shell:Hide()
		end
		appliedWantShown = false
		if toast then
			toast:Hide()
		end
	end
end

local function HideClickMarkToast()
	toastWantShown = false
	toastStickyKinds = nil
	ApplyToastVisibility()
end

local function MacroUnitToken(unit)
	if type(unit) ~= "string" or not unit:match("^[%a][%w]*$") then
		return nil
	end
	return unit
end

local function ConfigureToastRowClick(btn, name, icon, unit, guid)
	if InCombatLockdown() or not btn or type(name) ~= "string" or name == "" then
		return false
	end
	icon = tonumber(icon)
	if not icon then
		return false
	end
	-- Secure attributes fire OnAttributeChanged: skip when this row already has this macro.
	if btn._macroGuid == guid and btn._macroIcon == icon and btn._macroUnit == unit and btn._macroName == name then
		return true
	end
	local rawName = name
	-- A newline or pipe in a name would break or extend the macro.
	name = name:gsub("[\r\n|]", "")
	if name == "" then
		return false
	end
	btn:SetAttribute("type", "macro")
	btn:SetAttribute("type1", "macro")
	btn:SetAttribute("*type1", "macro")
	-- /tm !N sets that icon and does not clear it when the unit already has it.
	-- Prefer a live token (same-name safe). If that unit is gone mid-combat, fall through
	-- to /targetexact — attributes cannot be rewritten under lockdown.
	local token = MacroUnitToken(unit)
	local macro
	if token then
		macro = string.format(
			"/target [@%s,exists]\n/tm [@%s,exists] !%d\n/stopmacro [@%s,exists]\n/targetexact %s\n/tm !%d",
			token,
			token,
			icon,
			token,
			name,
			icon
		)
	end
	-- Secure macrotext max is 255; long names fall back to targetexact only.
	if not macro or #macro > 255 then
		while #name > 0 and #string.format("/targetexact %s\n/tm !%d", name, icon) > 255 do
			name = name:sub(1, #name - 1)
		end
		if name == "" then
			return false
		end
		macro = string.format("/targetexact %s\n/tm !%d", name, icon)
	end
	btn:SetAttribute("macrotext", macro)
	btn:SetAttribute("macrotext1", macro)
	btn._macroGuid = guid
	btn._macroIcon = icon
	btn._macroUnit = unit
	btn._macroName = rawName
	return true
end

local function ToastRowMacroMatches(btn, kind)
	return btn and kind and btn._macroGuid == kind.guid and btn._macroIcon == kind.icon
end

local function MakeToastShell(n)
	local name = (n == 1) and "PandiaQuestMarkersToastShell" or ("PandiaQuestMarkersToastShell" .. n)
	local okShell, shellOrErr = pcall(CreateFrame, "Frame", name, UIParent, "BackdropTemplate")
	local shell = (okShell and shellOrErr) or CreateFrame("Frame", name, UIParent)
	if not shell.SetBackdrop and BackdropTemplateMixin then
		Mixin(shell, BackdropTemplateMixin)
		if shell.OnBackdropLoaded then
			shell:OnBackdropLoaded()
		end
	end
	shell:SetPoint("TOP", UIParent, "TOP", toastPosX, toastPosY)
	shell:SetFrameStrata("DIALOG")
	shell:SetMovable(true)
	-- The body must not eat clicks. Portraits are secure buttons anchored on top of this frame.
	shell:EnableMouse(false)
	if shell.SetBackdrop then
		shell:SetBackdrop({
			bgFile = "Interface\\DialogFrame\\UI-DialogBox-Background",
			edgeFile = "Interface\\DialogFrame\\UI-DialogBox-Border",
			tile = true,
			tileSize = 32,
			edgeSize = 32,
			insets = { left = 11, right = 12, top = 12, bottom = 11 },
		})
		shell:SetBackdropColor(1, 1, 1, 1)
		shell:SetBackdropBorderColor(1, 1, 1, 1)
	else
		local bg = shell:CreateTexture(nil, "BACKGROUND")
		bg:SetPoint("TOPLEFT", 8, -8)
		bg:SetPoint("BOTTOMRIGHT", -8, 8)
		bg:SetTexture("Interface\\DialogFrame\\UI-DialogBox-Background")
	end

	-- Classic DialogBox header plaque (hangs on the top edge).
	local header = shell:CreateTexture(nil, "ARTWORK")
	header:SetTexture("Interface\\DialogFrame\\UI-DialogBox-Header")
	header:SetSize(256, 64)
	header:SetPoint("TOP", 0, 12)
	shell.header = header

	local title = shell:CreateFontString(nil, "OVERLAY", "GameFontNormal")
	title:SetJustifyH("CENTER")
	title:SetText(L.CLICK_MARK_TITLE)
	local tw = title:GetStringWidth() or 80
	-- Body min = title + padding + close (+24 edge inset) so X never overlaps the label.
	local minW = ToastLogic.TitleMinWidth(tw, TOAST_TITLE_PAD + 24, TOAST_CLOSE_W, TOAST_W_MIN)
	if minW > TOAST_W_MIN then
		TOAST_W_MIN = minW
		TOAST_W_MAX = math.max(TOAST_W_MAX, TOAST_W_MIN)
	end
	header:SetWidth(math.max(180, math.min(TOAST_W_MIN - 8, tw + TOAST_TITLE_PAD)))
	title:SetPoint("TOP", header, "TOP", 0, -14)
	shell.title = title

	shell:SetSize(ToastWidthForCount(n), TOAST_H)

	-- Drag from the plaque (easy grab; click host stays synced while moving).
	local drag = CreateFrame("Frame", nil, shell)
	drag:SetFrameLevel((shell:GetFrameLevel() or 1) + 5)
	drag:SetPoint("TOPLEFT", header, "TOPLEFT", 24, -10)
	drag:SetPoint("BOTTOMRIGHT", header, "BOTTOMRIGHT", -24, 18)
	drag:EnableMouse(true)
	drag:RegisterForDrag("LeftButton")
	drag:SetScript("OnDragStart", function()
		-- Secure click host cannot SetPoint in combat; moving only the shell desyncs chrome from buttons.
		if InCombatLockdown() then
			return
		end
		shell._dragging = true
		shell:StartMoving()
	end)
	drag:SetScript("OnDragStop", function()
		local wasDragging = shell._dragging
		shell._dragging = false
		shell:StopMovingOrSizing()
		if not wasDragging then
			return
		end
		if InCombatLockdown() then
			-- Snap chrome back to last saved spot; toast could not follow.
			PlaceToastFrames()
			return
		end
		CaptureShellPos(shell)
		appliedFitCount = nil
		for _, other in pairs(toastShells) do
			if other ~= shell then
				other:ClearAllPoints()
				other:SetPoint("TOP", UIParent, "TOP", toastPosX, toastPosY)
			end
		end
		PlaceToastFrames()
	end)
	shell:SetScript("OnUpdate", function(self)
		if not self._dragging or InCombatLockdown() or not toast then
			return
		end
		CaptureShellPos(self)
		local sw = ToastWidthForCount(toastFitCount)
		toast:ClearAllPoints()
		toast:SetPoint("TOP", UIParent, "TOP", toastPosX - sw / 2 + TOAST_W_MAX / 2, toastPosY)
	end)

	local close = CreateFrame("Button", nil, shell, "UIPanelCloseButton")
	close:SetPoint("TOPRIGHT", -2, -2)
	close:SetScript("OnClick", function()
		toastPaused = true
		HideClickMarkToast()
	end)
	shell.close = close
	shell:Hide()
	return shell
end

local function EnsureClickMarkToast()
	if toast and toastShells[1] then
		return toast
	end
	if InCombatLockdown() then
		return nil
	end

	for n = 1, TOAST_MAX_SLOTS do
		toastShells[n] = MakeToastShell(n)
	end
	toastShell = toastShells[1]

	-- Secure host: fixed max size; positioned independently of the shell.
	toast = CreateFrame("Frame", "PandiaQuestMarkersToast", UIParent)
	toast:SetSize(TOAST_W_MAX, TOAST_H)
	toast:SetFrameStrata("DIALOG")
	toast:SetFrameLevel((toastShell:GetFrameLevel() or 1) + 2)
	toast:EnableMouse(false)
	toast:Hide()
	PlaceToastFrames()

	toast.rows = {}
	for i = 1, TOAST_MAX_SLOTS do
		local btn = CreateFrame("Button", nil, toast, "SecureActionButtonTemplate")
		btn:SetSize(TOAST_SLOT_W - 4, TOAST_BODY_H)
		btn:SetPoint("TOPLEFT", 14 + (i - 1) * TOAST_SLOT_W, -(TOAST_HDR_H + 2))
		btn:SetFrameLevel((toast:GetFrameLevel() or 1) + 20)
		btn:EnableMouse(true)
		btn:RegisterForClicks("AnyUp", "AnyDown")
		btn:SetAttribute("useOnKeyDown", false)
		btn:SetAttribute("type", "macro")
		btn:SetAttribute("checkselfcast", false)
		btn:SetAttribute("checkfocuscast", false)

		local hl = btn:CreateTexture(nil, "HIGHLIGHT")
		hl:SetAllPoints()
		hl:SetTexture("Interface\\QuestFrame\\UI-QuestTitleHighlight")
		hl:SetBlendMode("ADD")
		hl:SetAlpha(0.4)

		local portrait = btn:CreateTexture(nil, "ARTWORK")
		portrait:SetSize(26, 26)
		portrait:SetPoint("TOP", 0, -2)
		btn.portrait = portrait

		local ring = btn:CreateTexture(nil, "OVERLAY")
		ring:SetTexture("Interface\\Minimap\\MiniMap-TrackingBorder")
		ring:SetSize(58, 58)
		ring:SetPoint("CENTER", portrait, "CENTER", 12, -12)

		-- Corner badge on a face, or the full slot when the face is missing.
		-- Never paint a raid icon onto portrait: SetPortraitTexture leaves a circular mask.
		local mark = btn:CreateTexture(nil, "OVERLAY", nil, 7)
		mark:SetSize(14, 14)
		mark:SetPoint("BOTTOMRIGHT", portrait, "BOTTOMRIGHT", 4, -4)
		btn.icon = mark

		local nameFS = btn:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
		nameFS:SetPoint("TOP", portrait, "BOTTOM", 0, -2)
		nameFS:SetPoint("LEFT", 2, 0)
		nameFS:SetPoint("RIGHT", -2, 0)
		nameFS:SetJustifyH("CENTER")
		nameFS:SetWordWrap(false)
		btn.nameFS = nameFS

		-- Keep shown always; combat blocks Show/Hide on secure buttons. Alpha toggles slots.
		btn:SetAlpha(0)
		btn:Show()
		toast.rows[i] = btn
	end

	LayoutToastButtons(1)
	return toast
end

local function ToastUnitStillNeeded(token)
	if not token then
		return false
	end
	if RealMarkIndex(token) or UnitLooksDead(token) then
		return false
	end
	return QuestMarkDecision(token).ok and true or false
end

-- anyState: return the unit even when dead, marked, or no longer a quest target.
-- Rows always carry a guid (ToastLogic drops rows without one). Same display name is a
-- different mob, so never substitute by name when this guid is gone.
local function ResolveToastUnit(kind, anyState)
	if not kind or type(kind.guid) ~= "string" or kind.guid == "" then
		return nil
	end
	local byGuid = FindUnitByGUID(kind.guid)
	if byGuid and (anyState or ToastUnitStillNeeded(byGuid)) then
		return byGuid
	end
	return nil
end

local function ToastUnitSnapshot(unit)
	if type(unit) ~= "string" then
		return nil
	end
	local guid = UnitGUIDSafe(unit)
	if not guid then
		return nil
	end
	local name = UnitNameSafe(unit)
	local decision = QuestMarkDecision(unit)
	return {
		name = name,
		guid = guid,
		unit = unit,
		dead = UnitLooksDead(unit),
		marked = RealMarkIndex(unit) and true or false,
		questOk = decision.ok and true or false,
		questID = decision.questID,
		suppressed = suppressed[guid] and true or false,
	}
end

local collectUnits = {}

local function AddSnapshot(unit)
	local snap = ToastUnitSnapshot(unit)
	if snap then
		collectUnits[#collectUnits + 1] = snap
	end
end

-- One row per unmarked, alive, quest-needed unit in range. Same name is still two rows.
local function CollectToastKinds()
	wipe(collectUnits)
	for i = 1, #TOAST_UNITS do
		AddSnapshot(TOAST_UNITS[i])
	end
	local plates = CurrentPlates()
	for i = 1, #plates do
		AddSnapshot(PlateToken(plates[i]))
	end
	local list = ToastLogic.CollectKinds(collectUnits)
	AssignToastIcons(list)
	return list
end

-- Sticky keeps a guid we can no longer see for TOAST_STICKY_SEC, unless its quest is finished.
-- A seen guid that is dead, marked, done, or suppressed is dropped.
local function RefreshStickyKinds(kinds, now)
	local liveByGuid = {}
	for i = 1, #kinds do
		local kind = kinds[i]
		local unit = ResolveToastUnit(kind, true)
		if unit and type(kind.guid) == "string" then
			local snap = ToastUnitSnapshot(unit)
			if snap then
				liveByGuid[kind.guid] = snap
			end
		end
	end
	return ToastLogic.RefreshSticky(kinds, liveByGuid, now - TOAST_STICKY_SEC, ns.QuestIdIsComplete)
end

local function UnitMatchesKind(token, kind)
	return type(token) == "string" and kind and UnitGUIDSafe(token) == kind.guid
end

-- Token whose current guid is this mob. A stale nameplate index now belongs to someone else, so do not use it.
local function LiveUnitForKind(kind)
	if not kind or type(kind.guid) ~= "string" or kind.guid == "" then
		return nil
	end
	local token = PlateTokenForGUID(kind.guid)
	if token then
		return token
	end
	if UnitMatchesKind(kind.unit, kind) then
		return kind.unit
	end
	for i = 1, #TOAST_UNITS do
		if UnitMatchesKind(TOAST_UNITS[i], kind) then
			return TOAST_UNITS[i]
		end
	end
	return nil
end

local function ApplyRaidIconTexture(texture, icon)
	icon = tonumber(icon)
	if not texture or not icon then
		return
	end
	-- Direct file path: SetRaidTargetIconTexture can fail here and leave the slot empty.
	texture:SetVertexColor(1, 1, 1, 1)
	texture:SetTexCoord(0, 1, 0, 1)
	texture:SetTexture(RaidIconPath(icon))
end

local function UnitPortraitReady(unit)
	if type(unit) ~= "string" or unit == "" then
		return false
	end
	local ok, exists = pcall(UnitExists, unit)
	if not ok or not exists then
		return false
	end
	-- Far / no model: SetPortraitTexture still "succeeds" with a black circle.
	if type(UnitIsVisible) == "function" then
		local okVis, visible = pcall(UnitIsVisible, unit)
		if not okVis or Secret(visible) or not visible then
			return false
		end
	end
	return true
end

-- Face when the model is in range. Otherwise the raid icon this click would set.
-- The mark texture owns the raid art: portrait keeps the circular mask from SetPortraitTexture.
local function ApplyToastPortrait(btn, kind, unit)
	-- SetPortraitTexture renders a model portrait: only redo it when the row's mob, icon,
	-- or face availability changed.
	local ready = UnitPortraitReady(unit)
	if btn._portraitGuid == kind.guid and btn._portraitIcon == kind.icon and btn._portraitReady == ready then
		return
	end
	btn._portraitGuid, btn._portraitIcon, btn._portraitReady = kind.guid, kind.icon, ready
	local portrait = btn.portrait
	local mark = btn.icon
	local drew = false
	if ready and type(SetPortraitTexture) == "function" then
		local ok, ret = pcall(SetPortraitTexture, portrait, unit)
		drew = ok and ret ~= false and portrait:GetTexture() ~= nil
	end
	ApplyRaidIconTexture(mark, kind.icon)
	if drew then
		portrait:Show()
		mark:ClearAllPoints()
		mark:SetSize(14, 14)
		mark:SetPoint("BOTTOMRIGHT", portrait, "BOTTOMRIGHT", 4, -4)
		mark:Show()
		return
	end
	portrait:SetTexture(nil)
	portrait:Hide()
	mark:ClearAllPoints()
	mark:SetSize(26, 26)
	mark:SetPoint("TOP", btn, "TOP", 0, -2)
	mark:Show()
end

local function UpdateActiveTargetToast()
	if not DB or not DB.clickMark or not ContextAllowed() then
		toastPaused = false
		HideClickMarkToast()
		return
	end
	local live = CollectToastKinds()
	local kinds = live
	local now = GetTime()
	for i = 1, #live do
		live[i].seenAt = now
	end
	-- Each row has its own timer: one visible mob must not keep the others' rows alive.
	if toastStickyKinds then
		kinds = ToastLogic.MergeKinds(RefreshStickyKinds(toastStickyKinds, now), live)
	end
	AssignToastIcons(kinds)
	if #kinds == 0 then
		toastPaused = false
		toastStickyKinds = nil
		HideClickMarkToast()
		return
	end
	toastStickyKinds = kinds
	if toastPaused then
		HideClickMarkToast()
		return
	end
	local frame = EnsureClickMarkToast()
	if not frame then
		toastWantShown = true
		return
	end
	local n = #kinds
	if n > TOAST_MAX_SLOTS then
		n = TOAST_MAX_SLOTS
	end
	FitToastShell(n)
	local slots = ShellSlotsOnScreen()
	local inCombat = InCombatLockdown()
	local clickable = 0
	for i = 1, TOAST_MAX_SLOTS do
		local btn = frame.rows[i]
		local kind = (i <= slots) and kinds[i] or nil
		if inCombat then
			-- Macros are frozen until combat ends, so a row stays bound to the guid it was given.
			-- Re-indexing by position would leave row i pointing at a dead mob's macro and hide survivors.
			kind = nil
			if i <= slots and btn._macroGuid then
				for j = 1, #kinds do
					if kinds[j].guid == btn._macroGuid then
						kind = kinds[j]
						break
					end
				end
			end
		end
		if kind then
			-- Only a unit whose guid is still this mob. A recycled nameplate must not be shared by two rows.
			local unit = LiveUnitForKind(kind)
			if not inCombat then
				ConfigureToastRowClick(btn, kind.name, kind.icon, unit, kind.guid)
			end
			-- SetAttribute is combat-protected. A row with no matching macro would look clickable
			-- but do nothing (common when the toast first appears after a group pull).
			if ToastRowMacroMatches(btn, kind) then
				btn.nameFS:SetText(kind.name)
				ApplyToastPortrait(btn, kind, unit)
				btn:SetAlpha(1)
				clickable = clickable + 1
			else
				btn:SetAlpha(0)
			end
		else
			if not inCombat then
				btn._macroGuid = nil
				btn._macroIcon = nil
			end
			btn:SetAlpha(0)
		end
	end
	if clickable == 0 then
		-- Keep sticky state; show as soon as macros can be written (leaving combat).
		toastWantShown = false
		ApplyToastVisibility()
		return
	end
	toastWantShown = true
	ApplyToastVisibility()
end

-- After combat: apply layout/visibility deferred under lockdown, then refresh rows.
local function OnCombatEnded(allowed)
	LayoutToastButtons(toastFitCount)
	PlaceToastFrames()
	ApplyToastVisibility()
	if allowed then
		UpdateActiveTargetToast()
	end
end

local function OnDBReady(db)
	DB = db
	if type(db.toastX) == "number" then
		toastPosX = db.toastX
	end
	if type(db.toastY) == "number" then
		toastPosY = db.toastY
	end
end

ns.UpdateActiveTargetToast = UpdateActiveTargetToast
ns.HideClickMarkToast = HideClickMarkToast
ns.EnsureClickMarkToast = EnsureClickMarkToast
ns.OnCombatEnded = OnCombatEnded
ns.ToastOnDBReady = OnDBReady
