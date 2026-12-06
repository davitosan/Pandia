-- Small shared helpers. Byte-identical across Pandia addons (CI checks this), like Launcher.lua.
-- Keyed by addon name so two addons shipping different versions never overwrite each other.
local ADDON = ...

PandiaKit = PandiaKit or {}
local K = {}
PandiaKit[ADDON] = K

-- Fill missing keys from src (recursively). Never overwrites saved values.
function K.CopyDefaults(dst, src)
	for k, v in pairs(src) do
		if type(v) == "table" then
			if type(dst[k]) ~= "table" then
				dst[k] = {}
			end
			K.CopyDefaults(dst[k], v)
		elseif dst[k] == nil then
			dst[k] = v
		end
	end
	return dst
end

-- Forever secret values: never compare, test, or stringify them in Lua.
function K.IsSecret(v)
	return v ~= nil and type(issecretvalue) == "function" and issecretvalue(v) and true or false
end

-- Modern dropdown template, checked once. Avoids creating a throwaway frame when the
-- client can answer from template metadata.
local hasWowDropdown
function K.HasWowDropdown()
	if hasWowDropdown ~= nil then
		return hasWowDropdown
	end
	if C_XMLUtil and type(C_XMLUtil.GetTemplateInfo) == "function" then
		local ok, info = pcall(C_XMLUtil.GetTemplateInfo, "WowStyle1DropdownTemplate")
		if ok then
			hasWowDropdown = info ~= nil
			return hasWowDropdown
		end
	end
	local ok, frame = pcall(CreateFrame, "DropdownButton", nil, UIParent, "WowStyle1DropdownTemplate")
	hasWowDropdown = (ok and frame) and true or false
	if hasWowDropdown then
		frame:Hide()
	end
	return hasWowDropdown
end

-- pcall that still lets real bugs reach BugSack: the first error per distinct message is
-- forwarded to the error handler. Errors about secret values are expected on Forever and
-- stay silent.
local reported = {}
local function Report(err)
	if type(err) ~= "string" or err:find("secret", 1, true) or reported[err] then
		return
	end
	reported[err] = true
	local handler = type(geterrorhandler) == "function" and geterrorhandler()
	if handler then
		pcall(handler, ADDON .. ": " .. err)
	end
end

local function Pack(ok, ...)
	if not ok then
		Report((...))
		return false
	end
	return true, ...
end

function K.SafeCall(fn, ...)
	return Pack(pcall(fn, ...))
end

function K.AddSectionHeader(parent, y, text)
	local hdr = parent:CreateFontString(nil, "ARTWORK", "GameFontNormalLarge")
	hdr:SetPoint("TOPLEFT", 16, y)
	hdr:SetText(text)
	return y - 28
end

-- Nameplate slots: one layout for everything Pandia addons put around the health bar.
-- Each element registers a side, size and region in plate.PandiaSlots (shared by the addons);
-- LayoutSlots stacks what is showing, starting past Blizzard's own elements on that side.
local SLOT_ORDER = { "pips", "threat", "target", "progress" } -- closest to the bar first
local SLOT_GAP = 3

-- Place slots in order. Sets point, rel, x, y on each slot that is on. env: barW, and how far
-- Blizzard's elements reach on each side (top, bottom, left, right). Debuffs fill only part of
-- the row above top, from the bar's left edge: debuffW wide, debuffH high.
function K.StackSlots(slots, env)
	local left, right = env.left, env.right
	for i = 1, #SLOT_ORDER do
		local s = slots[SLOT_ORDER[i]]
		if s and s.on then
			local side, align = s.pos:match("^(TOP)(.*)$")
			if not side then
				side, align = s.pos:match("^(BOTTOM)(.*)$")
			end
			if side then
				local x0 = (align == "LEFT" and 0) or (align == "RIGHT" and env.barW - s.w) or (env.barW - s.w) / 2
				local d = side == "TOP" and env.top or env.bottom
				if side == "TOP" and x0 < env.debuffW + SLOT_GAP and x0 + s.w + SLOT_GAP > 0 then
					d = d + env.debuffH
				end
				-- Move outward until clear of every slot already placed on this side.
				local moved = true
				while moved do
					moved = false
					for j = 1, i - 1 do
						local p = slots[SLOT_ORDER[j]]
						if p and p.on and p.side == side and x0 < p.x0 + p.w + SLOT_GAP and p.x0 < x0 + s.w + SLOT_GAP
							and d < p.d + p.h and p.d < d + s.h then
							d = p.d + p.h + SLOT_GAP
							moved = true
						end
					end
				end
				s.side, s.x0, s.d = side, x0, d
				s.rel = side .. align
				s.point = (side == "TOP" and "BOTTOM" or "TOP") .. align
				s.x, s.y = 0, side == "TOP" and d or -d
			elseif s.pos == "LEFT" then
				s.side, s.point, s.rel, s.x, s.y = "LEFT", "RIGHT", "LEFT", -left, 0
				left = left + s.w + SLOT_GAP
			else
				s.side, s.point, s.rel, s.x, s.y = "RIGHT", "LEFT", "RIGHT", right, 0
				right = right + s.w + SLOT_GAP
			end
		end
	end
end

local function PlainNumber(v, fallback)
	if K.IsSecret(v) or type(v) ~= "number" then
		return fallback
	end
	return v
end

local function Showing(region)
	if not region or (region.IsForbidden and region:IsForbidden()) then
		return false
	end
	local shown = region:IsShown()
	return not K.IsSecret(shown) and shown and true or false
end

local function CastShowing(uf)
	local cast = uf.castBar or (uf.CastBarsContainer and uf.CastBarsContainer.castBar)
	if not cast then
		return false
	end
	if not (cast.IsForbidden and cast:IsForbidden()) then
		return Showing(cast)
	end
	local unit = uf.unit
	local ok, name = pcall(UnitCastingInfo, unit)
	if ok and name ~= nil then
		return true
	end
	ok, name = pcall(UnitChannelInfo, unit)
	return ok and name ~= nil
end

-- Icons in one of Blizzard's aura lists (the list frame itself stays shown when empty).
local function AuraCount(list)
	if not Showing(list) then
		return 0
	end
	local ok, n = pcall(list.GetNumChildren, list)
	return ok and PlainNumber(n, 0) or 0
end

local env = {}
local NO_OPTIONS = {}

-- How far Blizzard's elements reach around this plate's bar right now.
local function MeasurePlate(plate, uf, bar)
	local opt = NamePlateSetupOptions or NO_OPTIONS
	local auras = uf.AurasFrame
	local auraSize = 25 * PlainNumber(auras and auras.auraItemScale, 1)
	env.barW = PlainNumber(bar:GetWidth(), 133)

	env.top = 2
	if Showing(uf.name) then
		local styles = NamePlateConstants and NamePlateConstants.NAME_ANCHOR_STYLES
		-- Not the name region: its anchors make its top edge differ from where the text ends.
		if not styles or opt.unitNameAnchorStyle ~= styles.InsideHealthBar then
			env.top = env.top + (opt.healthBarFontHeight or 14) + (opt.healthBarToNameAboveSpacing or 2)
		end
	end
	-- shortcut: one row of debuffs; a second row (over 10) can still touch the stack.
	local debuffs = math.min(AuraCount(auras and auras.DebuffListFrame), 10)
	env.debuffW = debuffs * auraSize
	env.debuffH = debuffs > 0 and auraSize + (tonumber(C_CVar and C_CVar.GetCVar("nameplateDebuffPadding")) or 0) or 0

	env.bottom = 2
	if CastShowing(uf) then
		env.bottom = env.bottom + (opt.castBarToHealthBarSpacing or 2) + (opt.castBarHeight or 16)
			+ (opt.spellNameInsideCastBar and 0 or opt.castBarFontHeight or 10)
	end

	local rtf = uf.RaidTargetFrame
	local icon = rtf and (rtf.RaidTargetIcon or rtf.icon)
	env.left = 4
	if Showing(uf.ClassificationFrame) then
		env.left = env.left + 20 + (Showing(rtf) and 22 or 0)
	elseif Showing(rtf) and Showing(icon) then
		env.left = env.left + 22
	elseif Showing(plate.PandiaQuestMark) then
		env.left = env.left + 25
	end
	local buffs = AuraCount(auras and auras.BuffListFrame)
	if buffs > 0 then
		env.left = env.left + 5 + buffs * auraSize
	end

	env.right = 4
	local levelReach = 0
	local level = uf.PlayerLevelDiffFrame
	if Showing(level) then
		levelReach = 5 + PlainNumber(level:GetWidth(), opt.playerLevelDiffWidth or 28)
		env.right = env.right + levelReach
	end
	local cc = AuraCount(auras and auras.CrowdControlListFrame)
	local loc = auras and Showing(auras.LossOfControlFrame) and Showing(auras.LossOfControlFrame.AuraItemFrame)
	if cc > 0 or loc then
		-- Blizzard leaves the level box width again between the box and these icons.
		env.right = env.right + levelReach + 5 + math.max(cc * auraSize, loc and 30 or 0)
	end
	return env
end

-- region: frame or font string to anchor. w, h in plate units (scale included).
function K.SetSlot(plate, key, region, pos, w, h, scale)
	local slots = plate.PandiaSlots
	if not slots then
		slots = {}
		plate.PandiaSlots = slots
	end
	local s = slots[key]
	if not s then
		s = {}
		slots[key] = s
	end
	s.on, s.region, s.pos, s.w, s.h, s.scale = true, region, pos, w, h, scale or 1
end

function K.ClearSlot(plate, key)
	local s = plate.PandiaSlots and plate.PandiaSlots[key]
	if s then
		s.on = false
	end
end

-- Runs on every paint and scan: only moves regions whose place changed.
function K.LayoutSlots(plate)
	local slots, uf = plate.PandiaSlots, plate.UnitFrame
	if not slots or not uf or (uf.IsForbidden and uf:IsForbidden()) then
		return
	end
	local any = false
	for i = 1, #SLOT_ORDER do
		local s = slots[SLOT_ORDER[i]]
		any = any or (s and s.on) or false
	end
	local bar = uf.healthBar or (uf.HealthBarsContainer and uf.HealthBarsContainer.healthBar)
	if not any or not bar then
		return
	end
	K.StackSlots(slots, MeasurePlate(plate, uf, bar))
	for i = 1, #SLOT_ORDER do
		local s = slots[SLOT_ORDER[i]]
		if s and s.on then
			-- Offsets are in the region's own scale.
			local x, y = s.x / s.scale, s.y / s.scale
			if s.atRegion ~= s.region or s.atBar ~= bar or s.atPoint ~= s.point or s.atX ~= x or s.atY ~= y then
				s.atRegion, s.atBar, s.atPoint, s.atX, s.atY = s.region, bar, s.point, x, y
				s.region:ClearAllPoints()
				s.region:SetPoint(s.point, bar, s.rel, x, y)
			end
		end
	end
end
