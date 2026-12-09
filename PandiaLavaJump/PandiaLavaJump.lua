-- Lava jump metronome: one beat per ground-damage tick, drawn in the style the user picks
-- (Styles.lua), with a jump window that ends at the press-by deadline. Timing logic lives in
-- LavaLogic.lua.
--
-- Forever forbids COMBAT_LOG_EVENT_UNFILTERED, so hits come from UNIT_COMBAT on "player".
-- Checked in game (2026-12-08): lava ticks arrive as action "WOUND", school 4; action and
-- school are readable, the amount is secret (never touched here).

local ADDON, ns = ...
local L = PandiaLavaJumpLocale
local Kit = PandiaKit[ADDON]
local Logic = PandiaLavaJumpLogic
local DB

-- Ground damage schools: fire (lava, burning ground) and nature (slime).
local GROUND_SCHOOL = { [4] = true, [8] = true }
-- A fully absorbed or resisted tick still marks the beat.
local TICK_ACTION = { WOUND = true, ABSORB = true, RESIST = true, IMMUNE = true }

local MARK_SIZE = 14
local PING_EVERY = 5
local FADE_SECONDS = 0.8
local DEFAULT_POS = { point = "CENTER", x = 0, y = -150 }
local MARK_READY = "Interface\\RaidFrame\\ReadyCheck-Ready"
local MARK_HIT = "Interface\\RaidFrame\\ReadyCheck-NotReady"

-- Window-open sounds (SOUNDKIT names, numeric ids as fallback), played on Master.
local SOUND_ORDER = { "ping", "click", "warning", "alarm" }
local SOUNDS = {
	ping = { "MAP_PING", 3175 },
	click = { "IG_MAINMENU_OPTION_CHECKBOX_ON", 856 },
	warning = { "RAID_WARNING", 8959 },
	alarm = { "ALARM_CLOCK_WARNING_2", 12867 },
}
local SOUND_LABEL = {
	ping = function() return L.SOUND_PING end,
	click = function() return L.SOUND_CLICK end,
	warning = function() return L.SOUND_WARNING end,
	alarm = function() return L.SOUND_ALARM end,
}

local function ValidSound(key)
	return SOUNDS[key] and key or "ping"
end

local function PlayAlert(key)
	local s = SOUNDS[ValidSound(key)]
	local id = (SOUNDKIT and SOUNDKIT[s[1]]) or s[2]
	PlaySound(id, "Master")
end

local function Defaults()
	return {
		minimap = PandiaLauncher[ADDON].Defaults().minimap,
		scale = 1,
		pos = { point = DEFAULT_POS.point, x = DEFAULT_POS.x, y = DEFAULT_POS.y },
		marks = true,
		ping = true,
		pingComp = true,
		offset = 0, -- ms; positive moves the window earlier
		window = 300, -- ms
		debug = false, -- print each graded tick to chat
		sound = true,
		soundKind = "ping", -- see SOUNDS
		jumpText = true,
		style = "scroll", -- see Styles.lua
		layout = "left", -- jump end for slider / fill / scroll
		bothEnds = false, -- slider only
		dirs = {}, -- per style ("ring", "pulse"): "shrink" or "grow"; unset = style default
	}
end

local S = Logic.New()
local testing = false
local testEnd = 0
local TEST_MAX_SECONDS = 60 -- backup: a forgotten test turns itself off
local testButton -- options button; its label follows the test state
local fading = nil -- seconds of fade left
local pingMs, nextPing = 0, 0
local inWindowShown = nil
local view -- the current style's view (Styles.lua)
local viewKey

-- Display ---------------------------------------------------------------------

local ui

-- Measured in game (2026-12-08, ping 61): the damage shows up ~0.7s after the moment you
-- have to be airborne. Jumps pressed 738-753 ms before the hit-based deadline dodged, jumps
-- pressed 590-669 ms before it got hit while still in the air. So the press-by point sits
-- TICK_DELAY before the client-seen tick, on top of ping.
local TICK_DELAY = 720

local function Lead()
	local ms = TICK_DELAY + (DB.pingComp and pingMs or 0) + (tonumber(DB.offset) or 0)
	return ms / 1000
end

local function WindowSeconds()
	return Logic.Clamp((tonumber(DB.window) or 300) / 1000, 0.1, 1.0)
end

local function UpdatePing(now)
	if now < nextPing then
		return
	end
	nextPing = now + PING_EVERY
	local _, _, home, world = GetNetStats()
	local ms = tonumber(world) or 0
	if ms <= 0 then
		ms = tonumber(home) or 0
	end
	pingMs = ms
	if ui and DB.ping then
		ui.ping:SetFormattedText(L.PING_FMT, ms)
	end
end

local function ApplyZones()
	local frac = WindowSeconds() / S.period
	if view and view.zoneFrac ~= frac then
		view.zoneFrac = frac
		view:Zone(frac)
	end
end

local function SetInWindow(on)
	if inWindowShown == on then
		return
	end
	inWindowShown = on
	view:SetActive(on)
	ui.jump:SetShown(on and DB.jumpText)
end

local function RefreshMarks()
	local n = DB.marks and S.markCount or 0
	for i = 1, Logic.MAX_MARKS do
		local tex = ui.marks[i]
		if i <= n then
			tex:SetTexture(Logic.Mark(S, i) and MARK_READY or MARK_HIT)
			tex:Show()
		else
			tex:Hide()
		end
	end
	-- Centered under the style: newest on the right.
	local left = -(n * MARK_SIZE) / 2
	for i = 1, n do
		ui.marks[i]:SetPoint("TOPLEFT", view.frame, "BOTTOM", left + (i - 1) * MARK_SIZE, -8)
	end
end

local function FlashHit()
	ui.flash:Show()
	C_Timer.After(0.3, function()
		if ui then
			ui.flash:Hide()
		end
	end)
end

-- Show the chosen style's holder and hang the shared pieces (JUMP text, marks, ping, test
-- label, hit flash) around it.
local function ApplyStyle()
	local key = ns.ViewKey(DB.style, DB.layout, DB.bothEnds, DB.dirs)
	if view and viewKey == key then
		return
	end
	if view then
		view.frame:Hide()
	end
	view, viewKey = ns.GetStyleView(ui, DB.style, DB.layout, DB.bothEnds, DB.dirs)
	view.frame:Show()
	view.zoneFrac = nil
	local fw, fh = view.frame:GetWidth(), view.frame:GetHeight()
	ui:SetSize(math.max(fw, MARK_SIZE * Logic.MAX_MARKS) + 40, fh + 80)
	local j = view.jump
	ui.jump:ClearAllPoints()
	ui.jump:SetPoint(j[1], view.frame, j[2], j[3], j[4])
	ui.ping:ClearAllPoints()
	ui.ping:SetPoint("TOP", view.frame, "BOTTOM", 0, -26)
	ui.test:ClearAllPoints()
	ui.test:SetPoint("BOTTOM", view.frame, "TOP", 0, 34)
	ui.flash:ClearAllPoints()
	ui.flash:SetAllPoints(view.frame)
	inWindowShown = nil
	view:SetActive(false)
	ApplyZones()
end

local function ApplyPosition()
	local pos = DB.pos
	ui:ClearAllPoints()
	ui:SetPoint(pos.point or "CENTER", UIParent, pos.point or "CENTER", tonumber(pos.x) or 0, tonumber(pos.y) or 0)
end

local function ApplySettings()
	if not ui then
		return
	end
	ui:SetScale(Logic.Clamp(tonumber(DB.scale) or 1, 0.5, 2))
	ApplyPosition()
	ApplyStyle()
	ApplyZones()
	ui.ping:SetShown(DB.ping and true or false)
	ui.ping:SetFormattedText(L.PING_FMT, pingMs)
	inWindowShown = nil
	RefreshMarks()
end

local EndSession

-- Last jump key press (JumpOrAscendStart post-hook), for the timing printout.
local lastJump
if type(JumpOrAscendStart) == "function" then
	hooksecurefunc("JumpOrAscendStart", function()
		lastJump = GetTime()
	end)
end

-- Timing printout: when you pressed jump relative to the deadline, and when the hit came
-- relative to the predicted tick. Positive = before the deadline / after the prediction.
local function PrintTick(result)
	local d = S.gradeDeadline
	local jump = "-"
	-- Only a press before the deadline belongs to this tick.
	if d and lastJump and d - lastJump >= 0 and d - lastJump < 1.5 then
		jump = string.format("%+d", math.floor((d - lastJump) * 1000 + 0.5))
	end
	local err = "-"
	if result == "hit" and S.gradeErr then
		err = string.format("%+d", math.floor(S.gradeErr * 1000 + 0.5))
	end
	print(string.format(L.DEBUG_FMT, L["RESULT_" .. result] or result, jump, err, pingMs, S.period, S.pFalling and L.YES or L.NO))
end

local function OnUpdate(_, elapsed)
	if fading then
		fading = fading - elapsed
		if fading <= 0 then
			fading = nil
			ui:Hide()
		else
			ui:SetAlpha(fading / FADE_SECONDS)
		end
		return
	end
	if not Logic.Active(S) then
		ui:Hide()
		return
	end
	local now = GetTime()
	UpdatePing(now)
	local x, inWindow, result, f = Logic.Step(S, now, Lead(), WindowSeconds(), IsFalling)
	view:Update(f, x, inWindow, S.period)
	SetInWindow(inWindow)
	if inWindow and not ui.wasIn and DB.sound then
		PlayAlert(DB.soundKind)
	end
	ui.wasIn = inWindow
	if result and DB.debug then
		PrintTick(result)
	end
	if result then
		if testing and result == "out" then
			-- Practice on land: on the ground at the end of the bar would have been a hit.
			S.outs = 0
			Logic.PushMark(S, false)
			result = "hit"
		end
		if result == "hit" then
			FlashHit()
		end
		RefreshMarks()
	end
	if testing then
		if now >= testEnd then
			EndSession()
		end
	elseif Logic.ShouldEnd(S, now) then
		EndSession()
	end
end

local function BuildUI()
	if ui then
		return ui
	end
	ui = CreateFrame("Frame", nil, UIParent)
	ui:SetSize(280, 300)
	ui:SetFrameStrata("MEDIUM")
	ui:SetClampedToScreen(true)
	ui:SetMovable(true)
	ui:EnableMouse(false)
	ui:RegisterForDrag("LeftButton")
	ui:SetScript("OnDragStart", function(self)
		if testing then
			self:StartMoving()
		end
	end)
	ui:SetScript("OnDragStop", function(self)
		self:StopMovingOrSizing()
		local point, _, _, x, y = self:GetPoint()
		DB.pos = { point = point or "CENTER", x = math.floor((x or 0) + 0.5), y = math.floor((y or 0) + 0.5) }
	end)
	ui:Hide()

	ui.flash = ui:CreateTexture(nil, "OVERLAY", nil, 7)
	ui.flash:SetColorTexture(0.9, 0.1, 0.05, 0.35)
	ui.flash:Hide()

	ui.jump = ui:CreateFontString(nil, "OVERLAY", "GameFontNormalHuge")
	ui.jump:SetTextColor(0.45, 1, 0.45)
	ui.jump:SetText(L.JUMP)
	ui.jump:Hide()

	ui.ping = ui:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")

	ui.test = ui:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
	ui.test:SetText(L.TEST_LABEL)

	ui.marks = {}
	for i = 1, Logic.MAX_MARKS do
		local tex = ui:CreateTexture(nil, "OVERLAY")
		tex:SetSize(MARK_SIZE, MARK_SIZE)
		tex:Hide()
		ui.marks[i] = tex
	end

	ui:SetScript("OnUpdate", OnUpdate)
	ApplySettings()
	return ui
end

local function ShowSession()
	BuildUI()
	fading = nil
	inWindowShown = nil
	ui.wasIn = false
	nextPing = 0
	ApplyStyle()
	ApplyZones()
	RefreshMarks()
	ui.test:SetShown(testing)
	ui:EnableMouse(testing)
	ui:SetAlpha(1)
	ui:Show()
end

function EndSession()
	-- Keep a tick length learned from real hits for the next swim.
	if not testing and #S.hits >= 3 then
		DB.period = S.period
	end
	Logic.Stop(S)
	testing = false
	if testButton then
		testButton:SetText(L.TEST)
	end
	if ui then
		ui:EnableMouse(false)
		if ui:IsShown() then
			fading = FADE_SECONDS
		end
	end
end

-- The options button toggles test mode: it runs until pressed again.
local function ToggleTest()
	if testing then
		EndSession()
		return
	end
	EndSession()
	testing = true
	testEnd = GetTime() + TEST_MAX_SECONDS
	if testButton then
		testButton:SetText(L.STOP_TEST)
	end
	S = Logic.New(DB.period)
	Logic.Hit(S, GetTime(), true)
	-- Practice starts with a clean row of marks.
	S.markHead, S.markCount, S.hitCount = 0, 0, 0
	ShowSession()
end

-- Events ------------------------------------------------------------------------

local function OnCombat(unit, action, _, _, school)
	if testing or unit ~= "player" then
		return
	end
	if Kit.IsSecret(action) or Kit.IsSecret(school) then
		return
	end
	if not TICK_ACTION[action] or not GROUND_SCHOOL[school] then
		return
	end
	if not Logic.Active(S) then
		S.period = Logic.New(DB.period).period
	end
	local r = Logic.Hit(S, GetTime(), IsSwimming() and true or false)
	if r == "start" then
		ShowSession()
		FlashHit()
	elseif r == "sync" then
		ApplyZones()
	end
end

local events = CreateFrame("Frame")
events:SetScript("OnEvent", function(_, event, ...)
	if event == "UNIT_COMBAT" then
		Kit.SafeCall(OnCombat, ...)
	elseif event == "PLAYER_ENTERING_WORLD" or event == "PLAYER_DEAD" then
		if Logic.Active(S) then
			EndSession()
		end
	end
end)

local function RegisterEvents()
	events:RegisterUnitEvent("UNIT_COMBAT", "player")
	events:RegisterEvent("PLAYER_ENTERING_WORLD")
	events:RegisterEvent("PLAYER_DEAD")
end

-- Options (Esc > Options > AddOns): a short parent page, then Display, Timing, Alerts, and
-- the launcher's Minimap page last.

local widgets = {}
local ROW_H = 34
local labelW, controlX = 160, 188

local function RefreshChoice(drop)
	if drop.GenerateMenu then
		drop:GenerateMenu()
	elseif drop.isCycle then
		drop:Refresh()
	end
end

local function RefreshCanvas()
	if not DB then
		return
	end
	widgets.scale:SetValue((tonumber(DB.scale) or 1) * 100)
	widgets.marks:SetChecked(DB.marks and true or false)
	widgets.ping:SetChecked(DB.ping and true or false)
	widgets.pingComp:SetChecked(DB.pingComp and true or false)
	widgets.offset:SetValue(tonumber(DB.offset) or 0)
	widgets.window:SetValue(tonumber(DB.window) or 300)
	widgets.debug:SetChecked(DB.debug and true or false)
	widgets.sound:SetChecked(DB.sound and true or false)
	RefreshChoice(widgets.soundKind)
	widgets.jumpText:SetChecked(DB.jumpText and true or false)
	RefreshChoice(widgets.style)
	RefreshChoice(widgets.layout)
	widgets.bothEnds:SetChecked(DB.bothEnds and true or false)
	-- Layout applies to slider / fill / scroll, both ends to the slider only.
	local usesLayout = ns.UsesLayout(DB.style)
	widgets.layout:SetEnabled(usesLayout)
	widgets.layout:SetAlpha(usesLayout and 1 or 0.4)
	local slider = ns.ValidStyle(DB.style) == "slider"
	widgets.bothEnds:SetEnabled(slider)
	widgets.bothEnds:SetAlpha(slider and 1 or 0.4)
	RefreshChoice(widgets.dir)
	local sized = ns.UsesDirection(DB.style)
	widgets.dir:SetEnabled(sized)
	widgets.dir:SetAlpha(sized and 1 or 0.4)
	if DB.period then
		widgets.tick:SetFormattedText("%.3f s", DB.period)
	else
		widgets.tick:SetText(L.TICK_UNKNOWN)
	end
end

-- Live preview on the Display page: the chosen style on a looping simulated beat.
local preview

local function RefreshPreview()
	if not preview then
		return
	end
	local key = ns.ViewKey(DB.style, DB.layout, DB.bothEnds, DB.dirs)
	if preview.key ~= key then
		if preview.view then
			preview.view.frame:Hide()
		end
		preview.view, preview.key = ns.GetStyleView(preview.root, DB.style, DB.layout, DB.bothEnds, DB.dirs)
		preview.view.frame:Show()
		local j = preview.view.jump
		preview.jump:ClearAllPoints()
		preview.jump:SetPoint(j[1], preview.view.frame, j[2], j[3], j[4])
		preview.active = nil
		preview.view:SetActive(false)
	end
	preview.period = Logic.New(DB.period).period
	preview.view:Zone(WindowSeconds() / preview.period)
end

local function PreviewOnUpdate()
	if not (preview.canvas:IsShown() and preview.view) then
		return
	end
	local P = preview.period
	local u = GetTime() / P
	local j = math.floor(u)
	local f = u - j
	local x = (j % 2 == 0) and f or (1 - f)
	local inWindow = (1 - f) * P <= WindowSeconds()
	preview.view:Update(f, x, inWindow, P)
	if preview.active ~= inWindow then
		preview.active = inWindow
		preview.view:SetActive(inWindow)
		preview.jump:SetShown(inWindow and DB.jumpText)
	end
end

local function BuildPreview(canvas)
	local box = CreateFrame("Frame", nil, canvas)
	-- Right of the controls column (dropdowns 180 wide, slider + value ~250).
	-- Stretches between the controls and the canvas edge, and clips what does not fit.
	box:SetHeight(230)
	box:SetPoint("TOPLEFT", canvas, "TOPLEFT", controlX + 262, -44)
	box:SetPoint("TOPRIGHT", canvas, "TOPRIGHT", -12, -44)
	box:SetClipsChildren(true)
	local bg = box:CreateTexture(nil, "BACKGROUND")
	bg:SetAllPoints()
	bg:SetColorTexture(0.18, 0.06, 0.02, 0.9)
	local title = box:CreateFontString(nil, "ARTWORK", "GameFontNormalSmall")
	title:SetPoint("TOP", 0, -6)
	title:SetText(L.PREVIEW)
	-- Styles are drawn at full size, so shrink them to fit the box.
	local root = CreateFrame("Frame", nil, box)
	root:SetSize(300, 300)
	root:SetScale(0.55)
	root:SetPoint("CENTER", box, "CENTER", 0, -6)
	local jump = root:CreateFontString(nil, "OVERLAY", "GameFontNormalHuge")
	jump:SetTextColor(0.45, 1, 0.45)
	jump:SetText(L.JUMP)
	jump:Hide()
	preview = { canvas = canvas, root = root, jump = jump }
	box:SetScript("OnUpdate", PreviewOnUpdate)
end

local function Changed()
	ApplySettings()
	RefreshCanvas()
	RefreshPreview()
end

local function AddRowLabel(parent, y, text)
	local label = parent:CreateFontString(nil, "ARTWORK", "GameFontHighlight")
	label:SetPoint("LEFT", parent, "TOPLEFT", 16, y - 16)
	label:SetWidth(labelW)
	label:SetWordWrap(false)
	label:SetJustifyH("LEFT")
	label:SetText(text)
end

local function AddCheckRow(parent, y, labelText, key, after)
	AddRowLabel(parent, y, labelText)
	local check = CreateFrame("CheckButton", nil, parent, "UICheckButtonTemplate")
	check:SetPoint("TOPLEFT", controlX, y)
	check:SetScript("OnClick", function(self)
		DB[key] = self:GetChecked() and true or false
		if after then
			after()
		end
		Changed()
	end)
	return check, y - ROW_H
end

local function AddSliderRow(parent, y, labelText, lo, hi, step, fmt, onValue)
	AddRowLabel(parent, y, labelText)
	local slider = CreateFrame("Slider", nil, parent, "UISliderTemplate")
	slider:SetPoint("LEFT", parent, "TOPLEFT", controlX + 4, y - 16)
	slider:SetSize(172, 16)
	slider:SetMinMaxValues(lo, hi)
	slider:SetValueStep(step)
	slider:SetObeyStepOnDrag(true)
	local valueFS = parent:CreateFontString(nil, "ARTWORK", "GameFontHighlight")
	valueFS:SetPoint("LEFT", slider, "RIGHT", 8, 0)
	valueFS:SetWidth(70)
	valueFS:SetJustifyH("LEFT")
	slider:SetScript("OnValueChanged", function(_, value, user)
		value = Logic.Clamp(math.floor(value / step + 0.5) * step, lo, hi)
		valueFS:SetFormattedText(fmt, value)
		if user then
			onValue(value)
			ApplySettings()
		end
	end)
	return slider, y - ROW_H
end

-- Dropdown row (cycle button when the modern dropdown template is missing).
local function AddChoiceRow(parent, y, labelText, order, labels, get, set)
	AddRowLabel(parent, y, labelText)
	if Kit.HasWowDropdown() then
		local drop = CreateFrame("DropdownButton", nil, parent, "WowStyle1DropdownTemplate")
		drop:SetPoint("LEFT", parent, "TOPLEFT", controlX, y - 16)
		drop:SetWidth(180)
		drop:SetupMenu(function(_, root)
			for _, key in ipairs(order) do
				root:CreateRadio(labels[key](), function()
					return get() == key
				end, function()
					set(key)
				end)
			end
		end)
		return drop, y - ROW_H
	end
	local btn = CreateFrame("Button", nil, parent, "UIPanelButtonTemplate")
	btn:SetSize(180, 22)
	btn:SetPoint("LEFT", parent, "TOPLEFT", controlX, y - 16)
	btn.isCycle = true
	function btn:Refresh()
		self:SetText(labels[get()]())
	end
	btn:SetScript("OnClick", function(self)
		local cur = get()
		for i, key in ipairs(order) do
			if key == cur then
				set(order[i % #order + 1])
				break
			end
		end
		self:Refresh()
	end)
	return btn, y - ROW_H
end

local function AddButton(parent, x, y, text, onClick)
	local btn = CreateFrame("Button", nil, parent, "UIPanelButtonTemplate")
	btn:SetSize(160, 22)
	btn:SetPoint("TOPLEFT", x, y)
	btn:SetText(text)
	btn:SetScript("OnClick", onClick)
	return btn
end

local function AddNote(parent, y, text)
	local note = parent:CreateFontString(nil, "ARTWORK", "GameFontDisableSmall")
	note:SetPoint("TOPLEFT", 16, y - 4)
	note:SetWidth(480)
	note:SetJustifyH("LEFT")
	note:SetText(text)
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

-- One label column for every page, as wide as the widest localized label.
local function MeasureLabels(frame)
	local probe = frame:CreateFontString(nil, "ARTWORK", "GameFontHighlight")
	local widest = 0
	local texts = { L.STYLE, L.LAYOUT, L.BOTH_ENDS, L.SIZE_DIR, L.SCALE, L.SHOW_MARKS, L.SHOW_PING, L.PING_COMP, L.OFFSET, L.WINDOW, L.TICK_LENGTH, L.DEBUG, L.SOUND, L.SOUND_KIND, L.JUMP_TEXT }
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

local function BuildDisplayCanvas()
	local frame = NewCanvas()
	local y = Kit.AddSectionHeader(frame, -16, L.SECTION_DISPLAY)
	BuildPreview(frame)
	frame:HookScript("OnShow", RefreshPreview)
	widgets.style, y = AddChoiceRow(frame, y, L.STYLE, ns.STYLE_ORDER, ns.STYLE_LABEL, function()
		return ns.ValidStyle(DB.style)
	end, function(key)
		DB.style = key
		Changed()
	end)
	widgets.layout, y = AddChoiceRow(frame, y, L.LAYOUT, ns.LAYOUT_ORDER, ns.LAYOUT_LABEL, function()
		return ns.ValidLayout(DB.layout)
	end, function(key)
		DB.layout = key
		Changed()
	end)
	widgets.bothEnds, y = AddCheckRow(frame, y, L.BOTH_ENDS, "bothEnds")
	widgets.dir, y = AddChoiceRow(frame, y, L.SIZE_DIR, ns.DIR_ORDER, ns.DIR_LABEL, function()
		return ns.Direction(DB.style, DB.dirs)
	end, function(key)
		if ns.UsesDirection(DB.style) then
			DB.dirs[ns.ValidStyle(DB.style)] = key
		end
		Changed()
	end)
	widgets.scale, y = AddSliderRow(frame, y, L.SCALE, 50, 200, 5, "%d%%", function(v)
		DB.scale = v / 100
	end)
	widgets.marks, y = AddCheckRow(frame, y, L.SHOW_MARKS, "marks")
	widgets.ping, y = AddCheckRow(frame, y, L.SHOW_PING, "ping")
	testButton = AddButton(frame, 16, y - 6, L.TEST, ToggleTest)
	AddButton(frame, 186, y - 6, L.RESET_POSITION, function()
		DB.pos = { point = DEFAULT_POS.point, x = DEFAULT_POS.x, y = DEFAULT_POS.y }
		ApplySettings()
	end)
	y = y - 36
	AddNote(frame, y, L.TEST_NOTE)
	return frame
end

local function BuildTimingCanvas()
	local frame = NewCanvas()
	local y = Kit.AddSectionHeader(frame, -16, L.SECTION_TIMING)
	widgets.pingComp, y = AddCheckRow(frame, y, L.PING_COMP, "pingComp")
	widgets.offset, y = AddSliderRow(frame, y, L.OFFSET, -500, 500, 10, "%+d ms", function(v)
		DB.offset = v
	end)
	widgets.window, y = AddSliderRow(frame, y, L.WINDOW, 200, 900, 50, "%d ms", function(v)
		DB.window = v
	end)
	AddRowLabel(frame, y, L.TICK_LENGTH)
	widgets.tick = frame:CreateFontString(nil, "ARTWORK", "GameFontHighlight")
	widgets.tick:SetPoint("LEFT", frame, "TOPLEFT", controlX + 4, y - 16)
	local forget = CreateFrame("Button", nil, frame, "UIPanelButtonTemplate")
	forget:SetSize(90, 22)
	forget:SetPoint("LEFT", frame, "TOPLEFT", controlX + 120, y - 16)
	forget:SetText(L.FORGET_TICK)
	forget:SetScript("OnClick", function()
		DB.period = nil
		RefreshCanvas()
	end)
	y = y - ROW_H
	widgets.debug, y = AddCheckRow(frame, y, L.DEBUG, "debug")
	AddNote(frame, y, L.TIMING_NOTE .. "\n\n" .. L.DEBUG_NOTE)
	return frame
end

local function BuildAlertsCanvas()
	local frame = NewCanvas()
	local y = Kit.AddSectionHeader(frame, -16, L.SECTION_ALERTS)
	widgets.sound, y = AddCheckRow(frame, y, L.SOUND, "sound")
	widgets.soundKind, y = AddChoiceRow(frame, y, L.SOUND_KIND, SOUND_ORDER, SOUND_LABEL, function()
		return ValidSound(DB.soundKind)
	end, function(key)
		DB.soundKind = key
		PlayAlert(key)
		Changed()
	end)
	widgets.jumpText = AddCheckRow(frame, y, L.JUMP_TEXT, "jumpText")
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
	firstModuleCategory = Settings.RegisterCanvasLayoutSubcategory(parent, BuildDisplayCanvas(), L.SECTION_DISPLAY)
	Settings.RegisterCanvasLayoutSubcategory(parent, BuildTimingCanvas(), L.SECTION_TIMING)
	Settings.RegisterCanvasLayoutSubcategory(parent, BuildAlertsCanvas(), L.SECTION_ALERTS)
	PandiaLauncher[ADDON].RegisterSubcategory(parent)
	optionsCategory = parent
end

function PandiaLavaJump_OnAddonCompartmentClick()
	local category = firstModuleCategory or optionsCategory
	if InCombatLockdown() or not category then
		return
	end
	Settings.OpenToCategory(category:GetID())
end

local loader = CreateFrame("Frame")
loader:RegisterEvent("ADDON_LOADED")
loader:SetScript("OnEvent", function(_, _, name)
	if name ~= ADDON then
		return
	end
	PandiaLavaJumpDB = PandiaLavaJumpDB or {}
	-- Test builds had Bounce and Side to side as styles; both are the Slider now.
	local old = PandiaLavaJumpDB.style
	if old == "bounce" then
		PandiaLavaJumpDB.style, PandiaLavaJumpDB.layout, PandiaLavaJumpDB.bothEnds = "slider", "bottom", false
	elseif old == "side" then
		PandiaLavaJumpDB.style, PandiaLavaJumpDB.layout, PandiaLavaJumpDB.bothEnds = "slider", "right", true
	end
	Kit.CopyDefaults(PandiaLavaJumpDB, Defaults())
	DB = PandiaLavaJumpDB
	if type(DB.pos) ~= "table" then
		DB.pos = Defaults().pos
	end
	-- Test builds had an Enable checkbox; the addon is always on now.
	PandiaLavaJumpDB.enabled = nil
	RegisterEvents()
	-- Defer so Settings registration is not on the ADDON_LOADED stack (taint).
	C_Timer.After(0, function()
		PandiaLauncher[ADDON].Setup(DB, PandiaLavaJump_OnAddonCompartmentClick)
		RegisterOptions()
	end)
	loader:UnregisterEvent("ADDON_LOADED")
end)
