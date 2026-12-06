-- Quest-related nameplate icons (raid-target art). Forever protects SetRaidTarget for addons.
-- This file: marking state, quest decisions, plate icons, scanning and events.
-- Toast.lua holds the click-to-mark toast, Options.lua the settings canvas. They share `ns`.

local ADDON, ns = ...
local L = PandiaQuestMarkersLocale
local Kit = PandiaKit[ADDON]
-- Shared with Nameplates; the newest loaded copy upgrades this table in place.
local Slots = PandiaPlateSlots
-- Slot stacking order: outside Nameplates' pips (10), threat (20) and target name (30).
local SLOT_ORDER_PROGRESS = 40
local QuestLogic = PandiaQuestMarkersQuestLogic
local CustomLogic = PandiaQuestMarkersCustomLogic
local DB

-- Tokens checked besides nameplates, in priority order.
local SPECIAL_UNITS = { "mouseover", "target", "softenemy", "softfriend", "softinteract" }
ns.SPECIAL_UNITS = SPECIAL_UNITS

-- Skull → Cross → Square → Moon → Triangle → Diamond → Circle → Star
local MARK_ORDER = { 8, 7, 6, 5, 4, 3, 2, 1 }
ns.MARK_ORDER = MARK_ORDER

local function SK(name, fallback)
	local id = SOUNDKIT and SOUNDKIT[name]
	return id or fallback
end

-- Common UI alerts (Blizzard has thousands more; these preview well for detections).
local SOUND_KEYS = {
	"quest", "questComplete", "questOpen", "map", "raid", "ready", "tell", "invite",
	"auction", "alarm1", "alarm2", "alarm3", "levelUp", "loot", "fishing",
	"mail", "igOpen", "igClose", "pvp", "friend",
}
local SOUND_ID = {
	quest = SK("IG_QUEST_LOG_ABANDON_QUEST", 846),
	questComplete = SK("IG_QUEST_LIST_COMPLETE", 878),
	questOpen = SK("IG_QUEST_LOG_OPEN", 844),
	map = SK("MAP_PING", 3175),
	raid = SK("RAID_WARNING", 8959),
	ready = SK("READY_CHECK", 8960),
	tell = SK("TELL_MESSAGE", 3081),
	invite = SK("IG_PLAYER_INVITE", 880),
	auction = SK("AUCTION_WINDOW_OPEN", 5274),
	alarm1 = SK("ALARM_CLOCK_WARNING_1", 18871),
	alarm2 = SK("ALARM_CLOCK_WARNING_2", 12867),
	alarm3 = SK("ALARM_CLOCK_WARNING_3", 12889),
	levelUp = SK("LEVEL_UP", 888),
	loot = SK("LOOT_WINDOW_OPEN_EMPTY", 1201),
	fishing = SK("FISHING_REEL_IN", 3407),
	mail = SK("IG_BACKPACK_OPEN", 862),
	igOpen = SK("IG_MAINMENU_OPEN", 850),
	igClose = SK("IG_MAINMENU_CLOSE", 851),
	pvp = SK("IG_PVP_UPDATE", 4574),
	friend = SK("GM_CHAT_WARNING", 15273),
}
local SOUND_LABEL = {
	quest = function() return L.SOUND_QUEST end,
	questComplete = function() return L.SOUND_QUEST_COMPLETE end,
	questOpen = function() return L.SOUND_QUEST_OPEN end,
	map = function() return L.SOUND_MAP end,
	raid = function() return L.SOUND_RAID end,
	ready = function() return L.SOUND_READY end,
	tell = function() return L.SOUND_TELL end,
	invite = function() return L.SOUND_INVITE end,
	auction = function() return L.SOUND_AUCTION end,
	alarm1 = function() return L.SOUND_ALARM1 end,
	alarm2 = function() return L.SOUND_ALARM2 end,
	alarm3 = function() return L.SOUND_ALARM3 end,
	levelUp = function() return L.SOUND_LEVELUP end,
	loot = function() return L.SOUND_LOOT end,
	fishing = function() return L.SOUND_FISHING end,
	mail = function() return L.SOUND_MAIL end,
	igOpen = function() return L.SOUND_MENU_OPEN end,
	igClose = function() return L.SOUND_MENU_CLOSE end,
	pvp = function() return L.SOUND_PVP end,
	friend = function() return L.SOUND_FRIEND end,
}

-- Multi-select: when a *new* mark / object detect may play sound.
local SOUND_WHEN_KEYS = { "nameplate", "mouseover", "target", "soft", "object" }
local SOUND_WHEN_LABEL = {
	nameplate = function() return L.SOUND_WHEN_NAMEPLATE end,
	mouseover = function() return L.SOUND_WHEN_MOUSEOVER end,
	target = function() return L.SOUND_WHEN_TARGET end,
	soft = function() return L.SOUND_WHEN_SOFT end,
	object = function() return L.SOUND_WHEN_OBJECT end,
}

local CHANNELS = { "Master", "SFX", "Music", "Ambience", "Dialog" }
local CHANNEL_LABEL = {
	Master = function() return L.CHAN_MASTER end,
	SFX = function() return L.CHAN_SFX end,
	Music = function() return L.CHAN_MUSIC end,
	Ambience = function() return L.CHAN_AMBIENCE end,
	Dialog = function() return L.CHAN_DIALOG end,
}

-- guid -> { icon, t, unit }
local marks = {}
-- guid -> true for sound-only (no nameplate) detections
local heard = {}
-- guid -> already played detect sound (survives icon eviction / tooltip flicker)
local sounded = {}
-- guid -> last real GetRaidTargetIndex (tracks manual set/clear)
local lastReal = {}
-- guid -> user cleared the mark; do not auto-paint until quest relation drops
local suppressed = {}
-- guid -> already emitted a debug mark line for this relation
local debugLogged = {}
-- guid -> last SEE probe signature (target/mouseover)
local debugProbe = {}
-- guid -> GetTime() we last saw it; drives pruning of the per-guid tables above
local seenAt = {}
-- How long an unseen guid keeps its sound / suppression state.
local FORGET_UNSEEN_SEC = 300
local PRUNE_EVERY_SEC = 60
ns.marks = marks
ns.suppressed = suppressed

local function Defaults()
	return {
		solo = true,
		group = false,
		raid = false,
		pvp = false,
		clickMark = true,
		skipTapDenied = true,
		plateProgress = true,
		plateProgressPos = "BOTTOM",
		plateProgressShow = "all",
		debug = false,
		sound = false,
		soundKey = "friend",
		soundChannel = "SFX",
		soundWhen = {
			nameplate = true,
			mouseover = true,
			target = true,
			soft = false,
			object = true,
		},
		-- [npcID] = { name = "...", enabled = true }. Account-wide like the rest of the DB.
		customNpcs = {},
		toastX = 0,
		toastY = -120,
		minimap = PandiaLauncher.PandiaQuestMarkers.Defaults().minimap,
	}
end

local function DebugEnabled()
	return DB and DB.debug and true or false
end

ns.Defaults = Defaults
ns.SOUND_KEYS, ns.SOUND_ID, ns.SOUND_LABEL = SOUND_KEYS, SOUND_ID, SOUND_LABEL
ns.SOUND_WHEN_KEYS, ns.SOUND_WHEN_LABEL = SOUND_WHEN_KEYS, SOUND_WHEN_LABEL
ns.CHANNELS, ns.CHANNEL_LABEL = CHANNELS, CHANNEL_LABEL

local function DebugPrint(...)
	if not DebugEnabled() then
		return
	end
	local n = select("#", ...)
	local parts = {}
	for i = 1, n do
		parts[i] = tostring(select(i, ...))
	end
	print("|cff99ff99[PandiaQM]|r " .. table.concat(parts, " "))
end
ns.DebugPrint = DebugPrint

local CopyDefaults = Kit.CopyDefaults

local Secret = QuestLogic.Secret

local function ComputeContext()
	if not DB then
		return false
	end
	local _, instanceType = IsInInstance()
	if instanceType == "pvp" or instanceType == "arena" then
		return DB.pvp and true or false
	end
	if IsInRaid() then
		return DB.raid and true or false
	end
	if IsInGroup() then
		return DB.group and true or false
	end
	return DB.solo and true or false
end

-- Cached: recomputed only after PLAYER_ENTERING_WORLD, zone, roster, or option changes
-- (it was three API calls on every rendered frame).
local contextCache
-- Tracked custom NPCs keep the scan running when the context is off (for example a party in
-- the open world with "Group" unchecked); only they are marked then. Not inside instances:
-- NPC GUIDs and names are secret there, so nothing could match. Cached with the context.
local customOnlyCache

local function ContextAllowed()
	if contextCache == nil then
		contextCache = ComputeContext()
	end
	return contextCache
end

-- True when anything may be marked: the full context, or tracked custom NPCs only.
local function ScanAllowed()
	if ContextAllowed() then
		return true
	end
	if customOnlyCache == nil then
		if not DB then
			return false
		end
		local inInstance = IsInInstance()
		customOnlyCache = not inInstance and CustomLogic.AnyEnabled(DB.customNpcs)
	end
	return customOnlyCache
end

local function InvalidateContext()
	contextCache = nil
	customOnlyCache = nil
end

local function UnitGUIDSafe(unit)
	if type(unit) ~= "string" or unit == "" then
		return nil
	end
	local ok, guid = pcall(UnitGUID, unit)
	if not ok or guid == nil or Secret(guid) then
		return nil
	end
	return guid
end

local SafeText = QuestLogic.SafeText
local SafeNum = QuestLogic.SafeNum
local SafeBool = QuestLogic.SafeBool

local function QuestIdIsComplete(questID)
	questID = SafeNum(questID)
	if not questID or not C_QuestLog or not C_QuestLog.IsComplete then
		return nil
	end
	local ok, complete = pcall(C_QuestLog.IsComplete, questID)
	if not ok then
		return nil
	end
	return SafeBool(complete)
end

ns.QuestIdIsComplete = QuestIdIsComplete

-- questID -> objectives list, wiped with the decision cache (the API builds a table per call).
local objectivesCache = {}

local function QuestObjectives(questID)
	local list = objectivesCache[questID]
	if list == nil then
		local ok, result = pcall(C_QuestLog.GetQuestObjectives, questID)
		list = ok and type(result) == "table" and result or false
		objectivesCache[questID] = list
	end
	return list
end

-- Inline icons that tell kill counts from drop counts.
local KIND_ICON = {
	monster = "|TInterface\\Cursor\\Attack:14:14|t ",
	item = "|A:ParagonReputation_Bag:14:14|a ",
}

ns.PROGRESS_SHOW = { "all", "monster", "item", "lowest" }
local lineOpts = { getObjectives = QuestObjectives, icons = KIND_ICON }

local function QuestWorkStateFromLines(lines)
	lineOpts.playerName = SafeText(UnitName("player"))
	lineOpts.show = DB and DB.plateProgressShow
	return QuestLogic.QuestWorkStateFromLines(lines, QuestIdIsComplete, DebugEnabled(), nil, lineOpts)
end

local function UnitQuestWorkState(unit)
	if not C_TooltipInfo or not C_TooltipInfo.GetUnit then
		return nil, "no_tooltip_api", ""
	end
	local ok, data = pcall(C_TooltipInfo.GetUnit, unit)
	if not ok or not data or not data.lines then
		return nil, "no_tooltip_data", ""
	end
	return QuestWorkStateFromLines(data.lines)
end

local function TooltipObjectName(lines)
	if not lines then
		return nil
	end
	for i = 1, #lines do
		local text = SafeText(lines[i].leftText)
		if text and text ~= "" then
			return text
		end
	end
	return nil
end

local function UnitIsHostile(unit)
	local ok, canAttack = pcall(UnitCanAttack, "player", unit)
	return ok and QuestLogic.SafeBool(canAttack) == true
end

-- Tagged by someone outside the group (grey / no credit). False when free or ours.
local function UnitTapDenied(unit)
	if type(UnitIsTapDenied) ~= "function" then
		return false
	end
	local ok, denied = pcall(UnitIsTapDenied, unit)
	if not ok then
		return false
	end
	return SafeBool(denied) == true
end

local function EarlyDecision(reason)
	return { ok = false, related = false, hostile = false, tapDenied = false, reason = reason, detail = "" }
end

-- Option default on: ignore mobs tagged by someone outside the group (quest and custom NPCs).
local function SkipTapDenied(unit)
	return DB and DB.skipTapDenied ~= false and UnitTapDenied(unit) or false
end

-- Tracked custom NPC entry for this guid, or nil. Inside instances the guid is secret (checked
-- in game on Forever, 2026-12, in and out of combat), so UnitGUIDSafe returned nil and nothing
-- matches.
local function IsTrackedGUID(guid)
	return guid ~= nil and DB ~= nil and CustomLogic.Tracked(DB.customNpcs, CustomLogic.NpcIdFromGUID(guid)) ~= nil
end

local function CustomEntry(guid, unit)
	local entry = DB and CustomLogic.Tracked(DB.customNpcs, CustomLogic.NpcIdFromGUID(guid))
	-- Typed in by ID: learn the name the first time the NPC is seen, for the options list.
	if entry and not entry.name then
		local ok, name = pcall(UnitName, unit)
		entry.name = ok and SafeText(name) or nil
	end
	return entry
end

-- Decision table: ok, related, hostile, tapDenied, work, reason, uncertain, detail, custom.
local function ComputeDecision(unit, guid)
	local okExists, exists = pcall(UnitExists, unit)
	if not okExists or QuestLogic.SafeBool(exists) ~= true then
		return EarlyDecision("missing")
	end
	local okPlayer, isPlayer = pcall(UnitIsPlayer, unit)
	if okPlayer and QuestLogic.SafeBool(isPlayer) == true then
		return EarlyDecision("player")
	end
	local custom = CustomEntry(guid, unit)
	local related = false
	if C_QuestLog and C_QuestLog.UnitIsRelatedToActiveQuest then
		local ok, rel = pcall(C_QuestLog.UnitIsRelatedToActiveQuest, unit)
		related = ok and QuestLogic.SafeBool(rel) == true
	end
	if not related then
		if custom then
			local d = EarlyDecision("not_related")
			d.hostile = UnitIsHostile(unit)
			return CustomLogic.Apply(d, SkipTapDenied(unit))
		end
		if not C_QuestLog or not C_QuestLog.UnitIsRelatedToActiveQuest then
			return EarlyDecision("no_related_api")
		end
		return EarlyDecision("not_related")
	end
	local hostile = UnitIsHostile(unit)
	local tapDenied = SkipTapDenied(unit)
	local work, workReason, detail, questID, progress = UnitQuestWorkState(unit)
	-- Hostiles: incomplete work only. Friendlies stay eligible (turn-in NPCs).
	local decided = QuestLogic.Decide(true, hostile, work, workReason, tapDenied)
	decided.detail = detail or ""
	decided.questID = questID
	decided.progress = progress
	if custom then
		-- Tracked NPCs are marked whatever their quest state; tap-denied still skips.
		CustomLogic.Apply(decided, tapDenied)
	end
	return decided
end

-- Tooltip scans are the expensive part of a pass, and one mob is reached through several
-- paths (special tokens, nameplate, toast rows). Decisions are cached per guid for up to
-- DECISION_TTL and dropped on quest-log, faction and option changes.
local DECISION_TTL = 1
local decisionCache = {}
local decisionCacheAt = 0

local function InvalidateDecisions(guid)
	if guid then
		decisionCache[guid] = nil
	else
		wipe(decisionCache)
		wipe(objectivesCache)
	end
end
ns.InvalidateDecisions = InvalidateDecisions

-- Called once per tick: entries live at most DECISION_TTL seconds.
local function ExpireDecisions(now)
	if now - decisionCacheAt >= DECISION_TTL then
		wipe(decisionCache)
		wipe(objectivesCache)
		decisionCacheAt = now
	end
end

-- Shared and read-only: returned for every non-custom unit while the context is off.
local CONTEXT_OFF = EarlyDecision("context_off")

local function QuestMarkDecision(unit)
	if type(unit) ~= "string" or unit == "" then
		return EarlyDecision("bad_unit")
	end
	local guid = UnitGUIDSafe(unit)
	-- Context off: only tracked custom NPCs, and no tooltip scan for anything else.
	if not ContextAllowed() and not IsTrackedGUID(guid) then
		return CONTEXT_OFF
	end
	if guid then
		local cached = decisionCache[guid]
		if cached then
			return cached
		end
	end
	local decision = ComputeDecision(unit, guid)
	if guid then
		decisionCache[guid] = decision
	end
	return decision
end
ns.QuestMarkDecision = QuestMarkDecision

local function ShouldKeepMark(unit)
	local d = QuestMarkDecision(unit)
	return d.ok or d.uncertain
end

ns.UnitGUIDSafe = UnitGUIDSafe

local function UnitNameSafe(unit)
	local ok, name = pcall(UnitName, unit)
	if ok and type(name) == "string" and name ~= "" and not Secret(name) then
		return name
	end
	return "?"
end
ns.UnitNameSafe = UnitNameSafe

local function DebugLogMark(unit, guid, source, icon, kind, meta)
	if not DebugEnabled() then
		return
	end
	if guid and debugLogged[guid] and kind ~= "new" and kind ~= "real_unrelated" and kind ~= "skip" and kind ~= "see" then
		return
	end
	if guid and kind ~= "see" then
		debugLogged[guid] = true
	end
	meta = meta or QuestMarkDecision(unit)
	DebugPrint(
		kind == "see" and "SEE" or (kind == "skip" and "SKIP" or "MARK"),
		kind,
		"name=" .. UnitNameSafe(unit),
		"unit=" .. tostring(unit),
		"icon=" .. tostring(icon),
		"source=" .. tostring(source),
		"related=" .. tostring(meta.related),
		"hostile=" .. tostring(meta.hostile),
		"tapDenied=" .. tostring(meta.tapDenied),
		"work=" .. tostring(meta.work),
		"why=" .. tostring(meta.reason),
		meta.detail ~= "" and ("tooltip=" .. meta.detail) or "tooltip=(none)"
	)
end

-- Target/mouseover: always explain current decision once per state change (catches real marks
-- on unrelated mobs that never go through the overlay mark path).
local function DebugLogSee(unit, guid, source, decision, real)
	if not DebugEnabled() or not guid then
		return
	end
	if source ~= "target" and source ~= "mouseover" then
		return
	end
	local sig = table.concat({
		tostring(decision.ok),
		tostring(decision.related),
		tostring(decision.reason),
		tostring(decision.work),
		tostring(real or 0),
	}, "|")
	if debugProbe[guid] == sig then
		return
	end
	debugProbe[guid] = sig
	DebugLogMark(unit, guid, source, real or "-", "see", decision)
end

local function PlayConfiguredSound()
	if not DB then
		return
	end
	local id = SOUND_ID[DB.soundKey] or SOUND_ID.friend
	local channel = DB.soundChannel or "SFX"
	pcall(PlaySound, id, channel)
end
ns.PlayConfiguredSound = PlayConfiguredSound

local function SoundWhenEnabled(source)
	if not DB or not DB.sound then
		return false
	end
	local w = DB.soundWhen
	if type(w) ~= "table" then
		return true
	end
	return w[source] and true or false
end

local function PlayDetectSound(source)
	if SoundWhenEnabled(source or "nameplate") then
		PlayConfiguredSound()
	end
end

-- One ping per GUID until death / definitive drop (not eviction or secret tooltip flicker).
local function PlayDetectSoundOnce(guid, source)
	if not guid or sounded[guid] then
		return
	end
	if not SoundWhenEnabled(source or "nameplate") then
		return
	end
	sounded[guid] = true
	PlayConfiguredSound()
end

-- Quest world objects (no unit / nameplate): sound-only.
-- Enter via TooltipDataProcessor (when the object tooltip appears) + GetWorldCursor backup.
-- Leave clears hover so a new object can register; per-name cooldown blocks loot tooltip re-entry.
local hoverObjectName = nil
local lastObjectSoundName = nil
local lastObjectSoundTime = 0
-- ponytail: loot/despawn flickers clear+re-enter the same name; 4s is enough. Tighten if same-name packs need faster re-ping.
local OBJECT_SOUND_COOLDOWN = 4

local function ClearHoverObject()
	hoverObjectName = nil
end

-- work/reason/detail already computed from data.lines.
local function OnQuestObjectWork(data, work, reason, detail)
	if work ~= true then
		return
	end
	local name = TooltipObjectName(data.lines) or "object"
	if name == hoverObjectName then
		return
	end
	hoverObjectName = name
	local now = GetTime()
	if name == lastObjectSoundName and (now - lastObjectSoundTime) < OBJECT_SOUND_COOLDOWN then
		return
	end
	lastObjectSoundName = name
	lastObjectSoundTime = now
	PlayDetectSound("object")
	if DebugEnabled() then
		DebugPrint(
			"OBJECT",
			"sound_only",
			"name=" .. name,
			"why=" .. tostring(reason),
			detail ~= "" and ("tooltip=" .. detail) or "tooltip=(none)"
		)
	end
end

local function OnQuestObjectTooltipData(data)
	if not ContextAllowed() or not DB or not data or not data.lines then
		return
	end
	local objectType = Enum and Enum.TooltipDataType and Enum.TooltipDataType.Object
	local dataType = data.type
	if objectType and not Secret(dataType) and dataType ~= nil and dataType ~= objectType then
		return
	end
	OnQuestObjectWork(data, QuestWorkStateFromLines(data.lines))
end

-- The world-cursor probe builds a tooltip table; skip it while the cursor has not moved.
local lastCursorX, lastCursorY

local function ConsiderWorldCursor(force)
	if not ContextAllowed() or not DB then
		ClearHoverObject()
		return
	end
	if not C_TooltipInfo or not C_TooltipInfo.GetWorldCursor then
		return
	end
	local x, y = GetCursorPosition()
	if not force and x == lastCursorX and y == lastCursorY then
		return
	end
	lastCursorX, lastCursorY = x, y
	local okExists, exists = pcall(UnitExists, "mouseover")
	if okExists and exists then
		ClearHoverObject()
		return
	end
	local ok, data = pcall(C_TooltipInfo.GetWorldCursor)
	if not ok or not data or not data.lines then
		ClearHoverObject()
		return
	end
	local objectType = Enum and Enum.TooltipDataType and Enum.TooltipDataType.Object
	local dataType = data.type
	if objectType and (Secret(dataType) or dataType ~= objectType) then
		ClearHoverObject()
		return
	end
	local work, reason, detail = QuestWorkStateFromLines(data.lines)
	if work ~= true then
		ClearHoverObject()
		return
	end
	Kit.SafeCall(OnQuestObjectWork, data, work, reason, detail)
end

do
	local tipType = Enum and Enum.TooltipDataType and Enum.TooltipDataType.Object
	if tipType and TooltipDataProcessor and TooltipDataProcessor.AddTooltipPostCall then
		TooltipDataProcessor.AddTooltipPostCall(tipType, function(tooltip, data)
			if tooltip ~= GameTooltip then
				return
			end
			-- Forever secrets object tooltip fields; never throw out of the secure tooltip path.
			Kit.SafeCall(OnQuestObjectTooltipData, data)
		end)
	end
end

local function RaidIconPath(icon)
	return "Interface\\TargetingFrame\\UI-RaidTargetingIcon_" .. tostring(icon)
end
ns.RaidIconPath = RaidIconPath

local function PlateForUnit(unit)
	if not unit or not C_NamePlate or not C_NamePlate.GetNamePlateForUnit then
		return nil
	end
	local ok, plate = pcall(C_NamePlate.GetNamePlateForUnit, unit)
	if ok then
		return plate
	end
	return nil
end

local function UnitFrameParts(plate)
	local uf = plate and plate.UnitFrame
	if not uf or (uf.IsForbidden and uf:IsForbidden()) then
		return nil
	end
	local bar = uf.healthBar or (uf.HealthBarsContainer and uf.HealthBarsContainer.healthBar)
	local rtf = uf.RaidTargetFrame
	local icon = rtf and (rtf.RaidTargetIcon or rtf.icon)
	return uf, bar, rtf, icon
end

-- Real (Blizzard) raid mark index on this unit, or nil.
local function RealMarkIndex(unit)
	local ok, idx = pcall(GetRaidTargetIndex, unit)
	if ok and not Secret(idx) and type(idx) == "number" and idx > 0 then
		return idx
	end
	return nil
end
ns.RealMarkIndex = RealMarkIndex

local function HasRealRaidTarget(unit)
	return RealMarkIndex(unit) ~= nil
end

-- Match Blizzard: RIGHT of icon to LEFT of health bar, -5.
local function EnsurePlateIcon(plate, bar)
	local f = plate.PandiaQuestMark
	local parent = bar or plate
	if not f then
		f = CreateFrame("Frame", nil, parent)
		f:SetSize(20, 20)
		f.tex = f:CreateTexture(nil, "OVERLAY")
		f.tex:SetAllPoints()
		f:Hide()
		plate.PandiaQuestMark = f
	elseif f:GetParent() ~= parent then
		f:SetParent(parent)
	end
	f:ClearAllPoints()
	if bar then
		f:SetPoint("RIGHT", bar, "LEFT", -5, 0)
	else
		f:SetPoint("RIGHT", plate, "LEFT", -5, 0)
	end
	return f
end

local function RaiseMarkLevel(frame, uf)
	if not frame then
		return
	end
	local base = (uf and uf.GetFrameLevel and uf:GetFrameLevel()) or 0
	-- Sit above combo pips / other plate overlays so X and pips can share the left slot.
	if frame:GetFrameLevel() ~= base + 40 then
		frame:SetFrameLevel(base + 40)
	end
end

local function ShowBlizzRaidIcon(uf, rtf, iconTex, icon)
	if not iconTex then
		return false
	end
	-- Runs every scan for each marked mob: only touch the texture when the icon changed
	-- or something (Blizzard, plate recycling) hid it.
	local shown = iconTex:IsShown()
	if not shown or iconTex.pandiaQuestIcon ~= icon then
		if type(SetRaidTargetIconTexture) == "function" then
			pcall(SetRaidTargetIconTexture, iconTex, icon)
		else
			iconTex:SetTexture(RaidIconPath(icon))
		end
		iconTex.pandiaQuestIcon = icon
	end
	if not shown then
		iconTex:Show()
	end
	if rtf then
		if not rtf:IsShown() then
			rtf:Show()
		end
		RaiseMarkLevel(rtf, uf)
	end
	return true
end

local function ShowUnitIcon(unit, icon)
	local plate = PlateForUnit(unit)
	if not plate then
		return false
	end
	local uf, bar, rtf, blizzIcon = UnitFrameParts(plate)
	-- Prefer Blizzard's raid-target slot so we sit in the exact default spot.
	if ShowBlizzRaidIcon(uf, rtf, blizzIcon, icon) then
		if plate.PandiaQuestMark then
			plate.PandiaQuestMark:Hide()
		end
		return true
	end
	local f = EnsurePlateIcon(plate, bar)
	f.tex:SetTexture(RaidIconPath(icon))
	RaiseMarkLevel(f, uf)
	f:Show()
	return true
end

local function HideUnitIcon(unit)
	local plate = PlateForUnit(unit)
	if not plate then
		return
	end
	if plate.PandiaQuestMark then
		plate.PandiaQuestMark:Hide()
	end
	-- Don't clear Blizzard's icon if the unit has a real raid mark.
	if HasRealRaidTarget(unit) then
		return
	end
	-- Leave the raid-target frame itself; hiding the icon is enough.
	local _, _, _, blizzIcon = UnitFrameParts(plate)
	if blizzIcon then
		blizzIcon:Hide()
	end
end

-- Quest progress next to the health bar. Same sides as the combo pips in Pandia Nameplates.
ns.PROGRESS_POSITIONS = { "TOPLEFT", "TOP", "TOPRIGHT", "LEFT", "RIGHT", "BOTTOMLEFT", "BOTTOM", "BOTTOMRIGHT" }
local PROGRESS_H = 14

local PROGRESS_VALID = {}
for _, pos in ipairs(ns.PROGRESS_POSITIONS) do
	PROGRESS_VALID[pos] = true
end

local function HideProgress(plate)
	local f = plate.PandiaQuestProgress
	if f and f:IsShown() then
		f:Hide()
		Slots.Clear(plate, "progress")
		Kit.SafeCall(Slots.Layout, plate)
	end
end

-- Runs every scan for each quest mob: only touches what changed.
local function ShowProgress(plate, text)
	local uf, bar = UnitFrameParts(plate)
	if not bar then
		return
	end
	local f = plate.PandiaQuestProgress
	if not f then
		f = CreateFrame("Frame", nil, plate)
		f.text = f:CreateFontString(nil, "OVERLAY")
		f.text:SetFont(STANDARD_TEXT_FONT, 12, "OUTLINE")
		f.text:SetPoint("CENTER")
		f:Hide()
		plate.PandiaQuestProgress = f
	end
	if f.shownText ~= text then
		f.shownText = text
		f.text:SetText(text)
		f.shownWidth = f.text:GetStringWidth()
		f:SetSize(f.shownWidth, PROGRESS_H)
	end
	local level = uf:GetFrameLevel() + 20
	if f.shownLevel ~= level then
		f.shownLevel = level
		f:SetFrameLevel(level)
	end
	local pos = PROGRESS_VALID[DB.plateProgressPos] and DB.plateProgressPos or "BOTTOM"
	Slots.Set(plate, "progress", f, pos, f.shownWidth, PROGRESS_H, 1, SLOT_ORDER_PROGRESS)
	Kit.SafeCall(Slots.Layout, plate)
	f:Show()
end

-- An unreadable tooltip keeps the last count, like marks.
local function UpdateProgress(unit, decision)
	if not unit:find("^nameplate") or (decision and decision.uncertain) then
		return
	end
	local plate = PlateForUnit(unit)
	if not plate then
		return
	end
	if decision and decision.ok and decision.progress and DB.plateProgress then
		ShowProgress(plate, decision.progress)
	else
		HideProgress(plate)
	end
end

local function PlateToken(plate)
	return plate and (plate.namePlateUnitToken or (plate.UnitFrame and plate.UnitFrame.unit))
end
ns.PlateToken = PlateToken

local function HidePlateIcon(plate)
	if not plate then
		return
	end
	HideProgress(plate)
	if plate.PandiaQuestMark then
		plate.PandiaQuestMark:Hide()
	end
	local token = PlateToken(plate)
	if token and HasRealRaidTarget(token) then
		return
	end
	local _, _, _, blizzIcon = UnitFrameParts(plate)
	if blizzIcon then
		blizzIcon:Hide()
	end
end

local function HidePlateForUnitToken(token)
	if not token or not C_NamePlate or not C_NamePlate.GetNamePlateForUnit then
		return
	end
	local ok, plate = pcall(C_NamePlate.GetNamePlateForUnit, token)
	if ok then
		HidePlateIcon(plate)
	end
end

-- Nameplate list for the current frame. GetNamePlates builds a new table on every call, and
-- one pass (scan, toast, raid sync) used to ask several times.
local EMPTY = {}
local platesAt = -1
local platesCache = EMPTY

local function CurrentPlates()
	local now = GetTime()
	if platesAt ~= now then
		platesAt = now
		platesCache = (C_NamePlate and C_NamePlate.GetNamePlates and C_NamePlate.GetNamePlates()) or EMPTY
	end
	return platesCache
end
ns.CurrentPlates = CurrentPlates

local function HideAllPlateIcons()
	local plates = CurrentPlates()
	for i = 1, #plates do
		HidePlateIcon(plates[i])
	end
	ns.HideClickMarkToast()
end

-- Tracks the last applied context so turning marking off hides icons already on plates.
local contextOpen = false

local contextFull = false

-- True while anything may be marked (see ScanAllowed). Dropping from the full context to
-- custom-only hides every icon; the next scan puts tracked NPCs back.
local function ApplyContextGate()
	local full = ContextAllowed()
	local allowed = full or ScanAllowed()
	if contextOpen and ((not allowed) or (contextFull and not full)) then
		HideAllPlateIcons()
	end
	contextOpen = allowed
	contextFull = full
	return allowed
end
ns.ApplyContextGate = ApplyContextGate
ns.ContextAllowed = ContextAllowed
ns.ScanAllowed = ScanAllowed
ns.InvalidateContext = InvalidateContext

-- guid <-> nameplate token, kept by NAME_PLATE_UNIT_ADDED/REMOVED and refreshed by each scan.
-- Replaces a pcall(UnitGUID) over every plate for each lookup.
local guidByToken = {}
local tokenByGuid = {}

local function MapToken(token)
	local guid = UnitGUIDSafe(token)
	local old = guidByToken[token]
	if old == guid then
		return guid
	end
	if old and tokenByGuid[old] == token then
		tokenByGuid[old] = nil
	end
	guidByToken[token] = guid
	if guid then
		tokenByGuid[guid] = token
	end
	return guid
end

local function UnmapToken(token)
	local guid = guidByToken[token]
	guidByToken[token] = nil
	if guid and tokenByGuid[guid] == token then
		tokenByGuid[guid] = nil
	end
end

-- Nameplate token currently showing this guid (verified), or nil.
local function PlateTokenForGUID(guid)
	local token = guid and tokenByGuid[guid]
	if token and UnitGUIDSafe(token) == guid then
		return token
	end
	return nil
end
ns.PlateTokenForGUID = PlateTokenForGUID

local function SpecialTokenForGUID(guid)
	for i = 1, #SPECIAL_UNITS do
		local unit = SPECIAL_UNITS[i]
		if UnitGUIDSafe(unit) == guid then
			return unit
		end
	end
	return nil
end

local function FindUnitByGUID(guid)
	if not guid then
		return nil
	end
	return PlateTokenForGUID(guid) or SpecialTokenForGUID(guid)
end
ns.FindUnitByGUID = FindUnitByGUID

local function ForgetGUID(guid)
	if marks[guid] then
		-- Not marks[guid].unit: a recycled token would hide or paint another mob's icon.
		local unit = FindUnitByGUID(guid)
		if unit then
			HideUnitIcon(unit)
		end
		marks[guid] = nil
	end
	heard[guid] = nil
	sounded[guid] = nil
	lastReal[guid] = nil
	suppressed[guid] = nil
	debugLogged[guid] = nil
	debugProbe[guid] = nil
	seenAt[guid] = nil
	decisionCache[guid] = nil
end

-- Drop state for guids not seen for FORGET_UNSEEN_SEC (left behind, never killed).
-- Marked guids are kept; there are at most 8 and they free on death or eviction.
local function PruneUnseen(now)
	for guid, at in pairs(seenAt) do
		if now - at > FORGET_UNSEEN_SEC and not marks[guid] then
			heard[guid] = nil
			sounded[guid] = nil
			lastReal[guid] = nil
			suppressed[guid] = nil
			debugLogged[guid] = nil
			debugProbe[guid] = nil
			seenAt[guid] = nil
		end
	end
end

-- Marked guid to take an icon from: out of sight, longest first; real raid marks last.
-- Never a visible mob: two visible mobs would take the icon from each other every scan.
local function UnseenVictim()
	local best, bestT, bestReal
	for guid, info in pairs(marks) do
		if not FindUnitByGUID(guid) then
			local real = lastReal[guid] ~= nil
			if not best or (bestReal and not real) or (bestReal == real and info.t < bestT) then
				best, bestT, bestReal = guid, info.t, real
			end
		end
	end
	return best
end

local function IconInUse(icon, exceptGuid)
	for g, info in pairs(marks) do
		if g ~= exceptGuid and info.icon == icon then
			return g
		end
	end
	return nil
end
ns.IconInUse = IconInUse

-- Priority queue: always take the first free icon in MARK_ORDER (skull → … → star).
-- Freed icons (mob killed) go back to the front of the line.
local function AllocIcon(guid)
	local existing = marks[guid]
	if existing then
		existing.t = GetTime()
		return existing.icon, false
	end
	for i = 1, #MARK_ORDER do
		local icon = MARK_ORDER[i]
		if not IconInUse(icon) then
			marks[guid] = { icon = icon, t = GetTime() }
			return icon, true
		end
	end
	-- Its old plate was cleared on removal; its last token may belong to another mob now.
	local victim = UnseenVictim()
	if victim then
		local icon = marks[victim].icon
		marks[victim] = nil
		marks[guid] = { icon = icon, t = GetTime() }
		return icon, true
	end
	-- Eight visible mobs hold every icon: the rest go without.
	return nil, false
end

local function ReleaseMarkGUID(guid)
	if guid and marks[guid] then
		ForgetGUID(guid)
	end
end

local function UnitLooksDead(unit)
	if type(unit) ~= "string" then
		return false
	end
	local ok, dead = pcall(UnitIsDead, unit)
	if ok and QuestLogic.SafeBool(dead) == true then
		return true
	end
	ok, dead = pcall(UnitIsDeadOrGhost, unit)
	return ok and QuestLogic.SafeBool(dead) == true
end
ns.UnitLooksDead = UnitLooksDead

-- Adopt manual SetRaidTarget / clear. lastReal distinguishes "never marked" from "user cleared".
local function SyncManualRaidTarget(unit)
	local guid = UnitGUIDSafe(unit)
	if not guid then
		return false
	end
	local real = RealMarkIndex(unit)
	local prev = lastReal[guid]
	if real then
		suppressed[guid] = nil
		lastReal[guid] = real
		local other = IconInUse(real, guid)
		if other then
			-- Free the pool slot; that unit will get a new auto icon on next scan if still related.
			local ou = FindUnitByGUID(other)
			marks[other] = nil
			if ou then
				HideUnitIcon(ou)
			end
		end
		if not marks[guid] then
			marks[guid] = { icon = real, t = GetTime(), unit = unit }
		else
			marks[guid].icon = real
			marks[guid].t = GetTime()
			marks[guid].unit = unit
		end
		-- Blizzard paints real marks; keep our overlay hidden.
		local plate = PlateForUnit(unit)
		if plate and plate.PandiaQuestMark then
			plate.PandiaQuestMark:Hide()
		end
		return true
	end
	if prev then
		-- Had a real mark, now none → user cleared.
		lastReal[guid] = nil
		suppressed[guid] = true
		if marks[guid] then
			HideUnitIcon(unit)
			marks[guid] = nil
		end
		return true
	end
	return false
end

local function ConsiderUnit(unit, source)
	source = source or "nameplate"
	if not ScanAllowed() then
		return
	end
	local guid = UnitGUIDSafe(unit)
	if not guid then
		return
	end
	seenAt[guid] = GetTime()
	-- Death frees the mark then re-scans the corpse as "new" — never sound/mark dead units.
	if UnitLooksDead(unit) then
		UpdateProgress(unit, nil)
		if marks[guid] then
			ReleaseMarkGUID(guid)
		end
		return
	end
	local decision = QuestMarkDecision(unit)
	local real = RealMarkIndex(unit)
	UpdateProgress(unit, decision)
	DebugLogSee(unit, guid, source, decision, real)

	-- Real raid marks (Blizzard) can sit on unrelated mobs; log those even when we won't overlay.
	if real then
		SyncManualRaidTarget(unit)
		DebugLogMark(unit, guid, source, real, decision.ok and "real" or "real_unrelated", decision)
		return
	end

	if not decision.ok then
		-- Tooltip secret/missing: keep heard/sounded. ForgetGUID would re-arm the detect ping.
		if decision.uncertain then
			if marks[guid] then
				marks[guid].unit = unit
				ShowUnitIcon(unit, marks[guid].icon)
				DebugLogMark(unit, guid, source, marks[guid].icon, "hold", decision)
			else
				HideUnitIcon(unit)
			end
			return
		end
		if decision.related then
			DebugLogMark(unit, guid, source, "-", "skip", decision)
		end
		-- Nameplates are recycled: prior overlay/Blizz-slot art can stick on an unrelated
		-- unit with no marks[guid] entry (looks like a raid mark, never logged as MARK).
		local plate = PlateForUnit(unit)
		local _, _, _, blizzIcon = UnitFrameParts(plate)
		local stale = plate
			and (
				(plate.PandiaQuestMark and plate.PandiaQuestMark:IsShown())
				or (blizzIcon and blizzIcon:IsShown())
			)
		if stale and DebugEnabled() and not marks[guid] then
			DebugPrint(
				"CLEAR",
				"stale_plate",
				"name=" .. UnitNameSafe(unit),
				"unit=" .. tostring(unit),
				"source=" .. tostring(source),
				"why=" .. tostring(decision.reason)
			)
		end
		HideUnitIcon(unit)
		if marks[guid] or heard[guid] or suppressed[guid] or lastReal[guid] then
			ForgetGUID(guid)
		end
		return
	end

	-- Manual clear → suppressed.
	if SyncManualRaidTarget(unit) and suppressed[guid] then
		return
	end
	if suppressed[guid] then
		return
	end

	local plate = PlateForUnit(unit)
	if not plate then
		-- No nameplate (gather / distant): sound once; toast via UpdateActiveTargetToast.
		if not heard[guid] and not marks[guid] then
			heard[guid] = true
			PlayDetectSoundOnce(guid, source)
			DebugLogMark(unit, guid, source, "-", "sound_only", decision)
		end
		return
	end

	local icon, isNew = AllocIcon(guid)
	if not icon then
		PlayDetectSoundOnce(guid, source)
		return
	end
	marks[guid].unit = unit
	if isNew then
		heard[guid] = nil
		PlayDetectSoundOnce(guid, source)
		DebugLogMark(unit, guid, source, icon, "new", decision)
	else
		DebugLogMark(unit, guid, source, icon, "overlay", decision)
	end
	ShowUnitIcon(unit, icon)
end

local function ScanVisible()
	if not DB or not ScanAllowed() then
		return
	end
	ConsiderUnit("mouseover", "mouseover")
	ConsiderUnit("target", "target")
	ConsiderUnit("softenemy", "soft")
	ConsiderUnit("softfriend", "soft")
	ConsiderUnit("softinteract", "soft")
	ConsiderWorldCursor()
	local plates = CurrentPlates()
	for i = 1, #plates do
		local token = PlateToken(plates[i])
		if token then
			MapToken(token)
			ConsiderUnit(token, "nameplate")
		end
	end
	ns.UpdateActiveTargetToast()
end
ns.ScanVisible = ScanVisible

local function SetContextFlag(key, checked)
	DB[key] = checked and true or false
	InvalidateContext()
	local allowed = ApplyContextGate()
	ns.UpdateTicker(allowed)
	if allowed then
		ScanVisible()
	end
end
ns.SetContextFlag = SetContextFlag

-- Clearing fields of the table being traversed (t[k] = nil) is safe with pairs().
local function ReapStale()
	for guid, info in pairs(marks) do
		local unit = FindUnitByGUID(guid) or info.unit
		if unit and UnitGUIDSafe(unit) == guid and not ShouldKeepMark(unit) then
			ForgetGUID(guid)
		end
	end
	for guid in pairs(heard) do
		local unit = FindUnitByGUID(guid)
		if unit and not ShouldKeepMark(unit) then
			heard[guid] = nil
		end
	end
	-- Suppression stays until we see the unit unrelated (not merely unreadable).
	for guid in pairs(suppressed) do
		local unit = FindUnitByGUID(guid)
		if unit then
			local d = QuestMarkDecision(unit)
			if not d.ok and not d.uncertain then
				ForgetGUID(guid)
			end
		end
	end
end

-- After Blizzard raid-target UI updates: adopt manual icons/clears, then re-paint remaining fakes.
local function SyncAllRaidTargets()
	SyncManualRaidTarget("mouseover")
	SyncManualRaidTarget("target")
	local plates = CurrentPlates()
	for i = 1, #plates do
		local token = PlateToken(plates[i])
		if token then
			SyncManualRaidTarget(token)
		end
	end
	for guid, info in pairs(marks) do
		if not suppressed[guid] and info.icon then
			local unit = FindUnitByGUID(guid)
			if unit and not RealMarkIndex(unit) then
				ShowUnitIcon(unit, info.icon)
			end
		end
	end
end

-- RAID_TARGET_UPDATE (below) drives SyncAllRaidTargets. It used to also hook
-- NamePlateDriverFrame.OnRaidTargetUpdate, which runs on the same event: double work.

-- Forever forbids addons registering COMBAT_LOG_EVENT_UNFILTERED; free icons on
-- dead nameplates / dead units instead.

local function ReleaseDeadMarks()
	for guid, info in pairs(marks) do
		local unit = FindUnitByGUID(guid) or info.unit
		if unit and UnitGUIDSafe(unit) == guid and UnitLooksDead(unit) then
			ReleaseMarkGUID(guid)
		end
	end
end

local events = CreateFrame("Frame")
local SCAN_EVERY = 0.4
local accum = 0
local needReap = false
local lastPrune = 0

local function OnTick(_, dt)
	accum = accum + dt
	if accum < SCAN_EVERY then
		return
	end
	accum = 0
	if not ApplyContextGate() then
		return
	end
	local now = GetTime()
	ExpireDecisions(now)
	if now - lastPrune >= PRUNE_EVERY_SEC then
		lastPrune = now
		PruneUnseen(now)
	end
	ReleaseDeadMarks()
	if needReap then
		needReap = false
		ReapStale()
	end
	-- World-cursor object checks ride this scan (and mouseover), not every frame.
	ScanVisible()
end

-- The 0.4s scan only runs while the context allows marking, or custom NPCs are tracked.
local function UpdateTicker(allowed)
	if allowed then
		if not events:GetScript("OnUpdate") then
			accum = SCAN_EVERY
			events:SetScript("OnUpdate", OnTick)
		end
	else
		events:SetScript("OnUpdate", nil)
	end
end
ns.UpdateTicker = UpdateTicker

local function IsWatchedUnit(unit)
	return type(unit) == "string" and (unit:find("^nameplate") or unit == "target" or unit == "mouseover")
end

events:RegisterEvent("NAME_PLATE_UNIT_ADDED")
events:RegisterEvent("NAME_PLATE_UNIT_REMOVED")
events:RegisterEvent("UPDATE_MOUSEOVER_UNIT")
events:RegisterEvent("PLAYER_TARGET_CHANGED")
events:RegisterEvent("QUEST_LOG_UPDATE")
events:RegisterEvent("QUEST_WATCH_UPDATE")
events:RegisterEvent("UNIT_QUEST_LOG_CHANGED")
events:RegisterEvent("PLAYER_ENTERING_WORLD")
events:RegisterEvent("ZONE_CHANGED_NEW_AREA")
events:RegisterEvent("RAID_TARGET_UPDATE")
events:RegisterEvent("PLAYER_REGEN_ENABLED")
events:RegisterEvent("GROUP_ROSTER_UPDATE")
events:RegisterEvent("UNIT_FACTION")
events:SetScript("OnEvent", function(_, event, arg1)
	if event == "PLAYER_ENTERING_WORLD" or event == "ZONE_CHANGED_NEW_AREA" or event == "GROUP_ROSTER_UPDATE" then
		InvalidateContext()
	end
	if event == "NAME_PLATE_UNIT_ADDED" then
		MapToken(arg1)
	elseif event == "NAME_PLATE_UNIT_REMOVED" then
		-- Release before unmapping: FindUnitByGUID still resolves this token.
		local guid = arg1 and UnitGUIDSafe(arg1)
		if guid and UnitLooksDead(arg1) then
			ReleaseMarkGUID(guid)
		else
			HidePlateForUnitToken(arg1)
		end
		UnmapToken(arg1)
		return
	end
	local allowed = ApplyContextGate()
	UpdateTicker(allowed)
	if event == "PLAYER_REGEN_ENABLED" then
		ns.OnCombatEnded(allowed)
		return
	end
	if event == "GROUP_ROSTER_UPDATE" or event == "PLAYER_ENTERING_WORLD" or event == "ZONE_CHANGED_NEW_AREA" then
		-- The next tick scans; roster updates come in bursts.
		return
	end
	if event == "QUEST_LOG_UPDATE" or event == "QUEST_WATCH_UPDATE" or event == "UNIT_QUEST_LOG_CHANGED" then
		if event == "UNIT_QUEST_LOG_CHANGED" and arg1 ~= "player" then
			return
		end
		-- Bursty (loot, kill credit, several per frame): fold into the next tick.
		InvalidateDecisions()
		needReap = true
		return
	end
	if event == "UNIT_FACTION" then
		-- Fires for every unit; only plates and target/mouseover matter (tap denied / restored).
		if allowed and IsWatchedUnit(arg1) then
			InvalidateDecisions(UnitGUIDSafe(arg1))
			ConsiderUnit(arg1, "faction")
		end
		return
	end
	if not allowed then
		if event == "NAME_PLATE_UNIT_ADDED" then
			HidePlateForUnitToken(arg1)
		end
		return
	end
	if event == "RAID_TARGET_UPDATE" then
		SyncAllRaidTargets()
		ns.UpdateActiveTargetToast()
	elseif event == "NAME_PLATE_UNIT_ADDED" then
		-- Drop recycled plate art before deciding whether this unit should be marked.
		HidePlateForUnitToken(arg1)
		ConsiderUnit(arg1, "nameplate")
	elseif event == "UPDATE_MOUSEOVER_UNIT" then
		ConsiderUnit("mouseover", "mouseover")
		ConsiderWorldCursor(true)
	elseif event == "PLAYER_TARGET_CHANGED" then
		ConsiderUnit("target", "target")
	end
end)

local loader = CreateFrame("Frame")
loader:RegisterEvent("ADDON_LOADED")
loader:SetScript("OnEvent", function(_, _, name)
	if name ~= ADDON then
		return
	end
	PandiaQuestMarkersDB = PandiaQuestMarkersDB or {}
	CopyDefaults(PandiaQuestMarkersDB, Defaults())
	DB = PandiaQuestMarkersDB
	ns.DB = DB
	InvalidateContext()
	ns.ToastOnDBReady(DB)
	ns.OptionsOnDBReady(DB)
	ns.CustomOnDBReady(DB)
	-- Build secure toast out of combat so later Show/Hide only toggles visibility.
	ns.EnsureClickMarkToast()
	C_Timer.After(0, function()
		PandiaLauncher.PandiaQuestMarkers.Setup(DB, PandiaQuestMarkers_OnAddonCompartmentClick)
		ns.RegisterOptions()
	end)
	loader:UnregisterEvent("ADDON_LOADED")
end)
