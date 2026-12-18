-- Offline smoke test: loads all four Pandia addons against tests/wow_mock.lua, fires the
-- events and frame ticks a play session would, and checks for errors plus basic behaviour.
-- Run from repo root:  lua tests/smoke_test.lua   (add "-v" to print API call counts)

local here = arg and arg[0] or "./smoke_test.lua"
local dir = here:match("^(.*[/\\])") or "./"
local verbose = arg and arg[1] == "-v"
local W = dofile(dir .. "wow_mock.lua")
local root = dir .. "../"

local fails = 0
local function check(name, cond, detail)
	if cond then
		return
	end
	fails = fails + 1
	print("FAIL " .. name .. (detail and (": " .. tostring(detail)) or ""))
end

local function run(name, fn, ...)
	local ok, err = pcall(fn, ...)
	check(name .. " runs", ok, err)
end

local function objectiveLines(done)
	return {
		{ type = 8, leftText = "Boars slain: " .. done .. "/8", completed = done >= 8, numFulfilled = done, numRequired = 8 },
	}
end

local minimapPages = 0
local pagesByAddon = {}
local pageFrames = {}
local registerSub = Settings.RegisterCanvasLayoutSubcategory
Settings.RegisterCanvasLayoutSubcategory = function(parent, frame, name)
	if name == "Minimap" then
		minimapPages = minimapPages + 1
	end
	if parent then
		pageFrames[parent.id .. "/" .. name] = frame
		local pages = pagesByAddon[parent.id] or {}
		pagesByAddon[parent.id] = pages
		pages[#pages + 1] = name
	end
	return registerSub(parent, frame, name)
end

-- Unit right-click menus (Menu.ModifyMenu): keep each callback to open later.
local unitMenus = {}
Menu = {
	ModifyMenu = function(tag, fn)
		unitMenus[tag] = fn
	end,
}
local function openMenu(tag, unit)
	local root = { buttons = {} }
	function root:CreateDivider() end
	function root:CreateButton(text, fn)
		self.buttons[#self.buttons + 1] = { text = text, fn = fn }
	end
	unitMenus[tag](nil, root, { unit = unit })
	return root.buttons
end

-- Load -----------------------------------------------------------------------
for _, addon in ipairs({ "PandiaChat", "PandiaLavaJump", "PandiaNameplates", "PandiaQuestLinks", "PandiaQuestMarkers" }) do
	run("load " .. addon, W.LoadAddon, root, addon)
end
run("timers after load", W.FlushTimers)
check("Minimap options page per addon", minimapPages == 5, minimapPages)
-- Every addon with options: a parent page, one page per feature, Minimap last.
local function checkPages(addon, want)
	local got = table.concat(pagesByAddon[addon] or {}, ",")
	check(addon .. ": one page per feature, Minimap last", got == want, got)
end
checkPages("Pandia Nameplates", "Target-of-target,Threat,Combo points,Minimap")
checkPages("Pandia Quest Markers", "Marking,Nameplate progress,Sound,Custom NPCs,Minimap")
checkPages("Pandia Quest Links", "Status text,Minimap")
checkPages("Pandia Lava Jump", "Display,Timing,Alerts,Minimap")
run("PLAYER_LOGIN", W.Fire, "PLAYER_LOGIN")
run("PLAYER_ENTERING_WORLD", W.Fire, "PLAYER_ENTERING_WORLD")
run("UPDATE_CHAT_WINDOWS", W.Fire, "UPDATE_CHAT_WINDOWS")
run("timers after login", W.FlushTimers)
check("SV tables created", PandiaChatDB and PandiaNameplatesDB and PandiaQuestLinksDB and PandiaQuestMarkersDB and PandiaLavaJumpDB)

-- Quest area: 6 quest mobs (hostile, incomplete), 4 unrelated mobs. -----------
for i = 1, 10 do
	local quest = i <= 6
	run("add plate " .. i, W.AddPlate, "nameplate" .. i, {
		guid = "Creature-0-0-0-0-100-" .. i,
		name = quest and ("Boar " .. i) or ("Wolf " .. i),
		hostile = true,
		related = quest,
		lines = quest and objectiveLines(3) or {},
	})
end
W.units.target = W.units.nameplate1
-- Three mobs target players (class-colored ToT names), one targets a pet.
for i = 1, 3 do
	W.units["nameplate" .. i .. "target"] = { guid = "Player-1-" .. i, name = "Hero" .. i, player = true, class = "MAGE" }
end
W.units.nameplate4target = { guid = "Pet-1", name = "Wolfie" }
W.units.nameplate1.cp = 3
W.ResetCounts()
run("10s of frames at 20 fps", W.Frames, 200, 0.05)
local c = W.counts
if verbose then
	local keys = {}
	for k in pairs(c) do
		keys[#keys + 1] = k
	end
	table.sort(keys)
	for _, k in ipairs(keys) do
		print(string.format("  %-22s %d", k, c[k]))
	end
end
-- 6 quest mobs over 10s. Uncached this was ~6 scans per mob per 0.4s tick (~900).
check("tooltip scans bounded", (c.GetUnit or 0) <= 6 * 12, c.GetUnit)
-- The context gate must not run per frame (200 frames here).
check("context checks not per frame", (c.IsInInstance or 0) < 20, c.IsInInstance)
-- ToT font set once per plate, not every repaint.
check("SetFont not per repaint", (c.SetFont or 0) <= 12, c.SetFont)
check("no re-parenting", (c.SetParent or 0) == 0, c.SetParent)

-- Marks: 6 quest mobs get distinct icons.
local blizzShown = 0
for i = 1, 6 do
	local icon = W.plates["nameplate" .. i].UnitFrame.RaidTargetFrame.RaidTargetIcon
	if icon._shown then
		blizzShown = blizzShown + 1
	end
end
check("quest mobs marked", blizzShown == 6, blizzShown)
local wolfIcon = W.plates.nameplate8.UnitFrame.RaidTargetFrame.RaidTargetIcon
check("unrelated mob not marked", not wolfIcon._shown)

-- Toast secure attributes are not rewritten every tick once set.
W.ResetCounts()
run("2s more", W.Frames, 40, 0.05)
check("toast attributes stable", (W.counts.SetAttribute or 0) == 0, W.counts.SetAttribute)
check("portraits not redrawn", (W.counts.SetPortraitTexture or 0) == 0, W.counts.SetPortraitTexture)

-- Event bursts fold into the next tick.
W.ResetCounts()
for _ = 1, 25 do
	run("QUEST_LOG_UPDATE burst", W.Fire, "QUEST_LOG_UPDATE")
	run("UNIT_FACTION raid member", W.Fire, "UNIT_FACTION", "raid7")
end
check("burst does no tooltip work inline", (W.counts.GetUnit or 0) == 0, W.counts.GetUnit)
run("tick after burst", W.Frames, 10, 0.05)

-- Kill a quest mob: icon released, plate removed.
W.units.nameplate2.dead = true
run("tick after death", W.Frames, 10, 0.05)
run("remove dead plate", W.RemovePlate, "nameplate2")
run("tick after removal", W.Frames, 10, 0.05)
-- Objectives finished: marks drop after the quest log update.
for i = 1, 6 do
	if W.units["nameplate" .. i] then
		W.units["nameplate" .. i].lines = objectiveLines(8)
	end
end
run("QUEST_LOG_UPDATE done", W.Fire, "QUEST_LOG_UPDATE")
run("tick after completion", W.Frames, 20, 0.05)
local still = 0
for i = 1, 6 do
	local p = W.plates["nameplate" .. i]
	if p._active and p.UnitFrame.RaidTargetFrame.RaidTargetIcon._shown then
		still = still + 1
	end
end
check("finished quest mobs unmarked", still == 0, still)

run("RAID_TARGET_UPDATE", W.Fire, "RAID_TARGET_UPDATE")
run("GROUP_ROSTER_UPDATE", W.Fire, "GROUP_ROSTER_UPDATE")
W.inCombat = true
run("combat ticks", W.Frames, 20, 0.05)
W.inCombat = false
run("PLAYER_REGEN_ENABLED", W.Fire, "PLAYER_REGEN_ENABLED")
for i = 1, 10 do
	if W.plates["nameplate" .. i]._active then
		run("remove plate " .. i, W.RemovePlate, "nameplate" .. i)
	end
end
run("ticks with no plates", W.Frames, 20, 0.05)

-- ToT class colors in a dungeon party. Forever returns the class and "is player" of
-- "nameplateNtarget" as secrets there and refuses UnitIsUnit against party tokens, so the
-- secret class has to go straight through C_ClassColor into SetTextColor.
local function totColor(token)
	local slot = W.plates[token].PandiaSlots and W.plates[token].PandiaSlots.target
	return slot and slot.on and slot.region._color
end
local function sameRGB(got, want)
	return got and got[1] == want[1] and got[2] == want[2] and got[3] == want[3]
end
local paladin = { guid = "Player-1-P", name = "Quillex", player = true, class = "PALADIN" }
W.units.party1 = paladin
W.restrictedCompare = true
for i = 1, 3 do
	run("add dungeon mob " .. i, W.AddPlate, "nameplate" .. i, { guid = "Creature-D" .. i, name = "Sandfury " .. i, hostile = true })
end
W.units.nameplate1target = { guid = "Player-1-P", name = "Quillex", player = true, class = "PALADIN", secretPlayer = true, secretClass = true }
W.units.nameplate2target = { guid = "Player-1-X", name = "Stranger", player = true, class = "MAGE", secretPlayer = true, secretClass = true }
W.units.nameplate3target = { guid = "Pet-2", name = "Wolfie", secretPlayer = true, secretClass = true }
run("UNIT_TARGET party ToT", W.Fire, "UNIT_TARGET", "nameplate1")
run("dungeon ticks", W.Frames, 20, 0.05)
local c1 = totColor("nameplate1")
check("secret party ToT gets class color", sameRGB(c1, W.CLASS_RGB.PALADIN), c1 and table.concat(c1, ","))
check("secret class color passed as secret", W.plates.nameplate1.PandiaSlots.target.region._colorSecret)
check("secret non-group player ToT gets class color", sameRGB(totColor("nameplate2"), W.CLASS_RGB.MAGE))
check("secret ToT without a class stays white", sameRGB(totColor("nameplate3"), { 1, 1, 1 }))
-- Target change: the name recolors on UNIT_TARGET without waiting for the safety tick.
W.units.nameplate1target = W.units.nameplate2target
run("UNIT_TARGET switch", W.Fire, "UNIT_TARGET", "nameplate1")
check("recolor on target switch", sameRGB(totColor("nameplate1"), W.CLASS_RGB.MAGE))
W.restrictedCompare = nil
-- Readable ToT (open world): players colored, NPCs / pets white.
W.units.nameplate1target = { guid = "Player-1-M", name = "Hero", player = true, class = "MAGE" }
W.units.nameplate2target = { guid = "Creature-N", name = "Guard", class = "WARRIOR" }
run("open world ticks", W.Frames, 20, 0.05)
check("readable ToT colored directly", sameRGB(totColor("nameplate1"), W.CLASS_RGB.MAGE))
check("readable NPC ToT stays white", sameRGB(totColor("nameplate2"), { 1, 1, 1 }))
W.units.party1 = nil
for i = 1, 3 do
	run("remove dungeon mob " .. i, W.RemovePlate, "nameplate" .. i)
	W.units["nameplate" .. i .. "target"] = nil
end

-- Combo pips keep updating in combat even when the target name raises a secret-value error
-- (it used to stop the paint before the pips, freezing them at the old count).
do
	local function lit()
		local f = W.plates.nameplate1.PandiaSlots and W.plates.nameplate1.PandiaSlots.pips
		if not (f and f.on and f.region._shown) then
			return nil
		end
		local n = 0
		for _, d in ipairs({ f.region:GetChildren() }) do
			if d._active then
				n = n + 1
			end
		end
		return n
	end
	run("add scarab", W.AddPlate, "nameplate1", { guid = "Creature-S1", name = "Scarab", hostile = true, cp = 1 })
	W.units.nameplate1target = { guid = "Player-1-D", name = "Dave", player = true, class = "DRUID" }
	run("first point", W.Fire, "UNIT_POWER_UPDATE", "player", "COMBO_POINTS")
	check("one pip", lit() == 1, lit())
	local kit = PandiaPlateSlots
	local realSetSlot = kit.Set
	kit.Set = function(plate, key, ...)
		if key == "target" then
			error("attempt to perform boolean test on a secret value")
		end
		return realSetSlot(plate, key, ...)
	end
	W.units.nameplate1.cp = 3
	run("points with a secret ToT", W.Fire, "UNIT_POWER_UPDATE", "player", "COMBO_POINTS")
	check("pips update past a secret target name", lit() == 3, lit())
	kit.Set = realSetSlot
	W.units.nameplate1target = nil
	run("remove scarab", W.RemovePlate, "nameplate1")
end

-- Threat %: shown per mob on your threat list, colored by status; secret values go straight
-- to SetFormattedText and the color curve.
do
	local function threatFS()
		local s = W.plates.nameplate1.PandiaSlots and W.plates.nameplate1.PandiaSlots.threat
		if not (s and s.on and s.region._shown) then
			return nil
		end
		return s.region
	end
	local function rgbIs(fs, r, g, b)
		local c = fs and fs._color
		return c and math.abs(c[1] - r) < 0.01 and math.abs(c[2] - g) < 0.01 and math.abs(c[3] - b) < 0.01
	end
	run("add threat mob", W.AddPlate, "nameplate1", { guid = "Creature-T1", name = "Ogre", hostile = true })
	check("no threat list, no text", threatFS() == nil)
	W.units.nameplate1.threat = { status = 3, pct = 100 }
	run("UNIT_THREAT_LIST_UPDATE tanking", W.Fire, "UNIT_THREAT_LIST_UPDATE", "nameplate1")
	local fs = threatFS()
	check("tanking shows 100%", fs and fs._text == "100%", fs and fs._text)
	check("tanking is red", rgbIs(fs, 1, 0, 0))
	W.units.nameplate1.threat = { status = 1, pct = 87.6 }
	run("UNIT_THREAT_SITUATION_UPDATE above tank", W.Fire, "UNIT_THREAT_SITUATION_UPDATE", "player")
	fs = threatFS()
	check("rounded percent", fs and fs._text == "88%", fs and fs._text)
	check("above the tank is yellow", rgbIs(fs, 1, 1, 0.47))
	W.units.nameplate1.threat = { status = 0, pct = 12 }
	run("low threat tick", W.Frames, 12, 0.05)
	check("low threat is white", rgbIs(threatFS(), 1, 1, 1))
	W.units.nameplate1.threat = { status = 2, pct = 100, secret = true }
	run("secret threat tick", W.Frames, 12, 0.05)
	fs = threatFS()
	check("secret percent passed through", fs and fs._text == "100%" and fs._textSecret, fs and fs._text)
	check("secret status colored via curve", rgbIs(fs, 1, 0.6, 0) and fs._colorSecret)
	W.units.nameplate1.threat = { status = 3, pct = 100 }
	run("plain again", W.Frames, 12, 0.05)
	fs = threatFS()
	check("plain after secret repaints", fs and rgbIs(fs, 1, 0, 0) and not fs._textSecret)
	PandiaNameplatesDB.threat.enabled = false
	run("tick threat off", W.Frames, 12, 0.05)
	check("option off hides threat", threatFS() == nil)
	PandiaNameplatesDB.threat.enabled = true
	W.units.nameplate1.threat = nil
	run("left threat list", W.Frames, 12, 0.05)
	check("off the list hides threat", threatFS() == nil)
	run("remove threat mob", W.RemovePlate, "nameplate1")
end

-- Toast rows of mobs out of sight: gone when their quest completes, or after 15s, even while
-- another quest mob stays visible.
local function toastShows(name)
	for _, row in ipairs(PandiaQuestMarkersToast.rows) do
		if row._alpha == 1 and row.nameFS._text == name then
			return true
		end
	end
	return false
end
run("ticks to expire old rows", W.Frames, 340, 0.05)
local questDone = {}
C_QuestLog.IsComplete = function(id)
	return questDone[id] or false
end
local function questMob(token, name, guid, id)
	run("add " .. name, W.AddPlate, token, {
		guid = guid, name = name, hostile = true, related = true,
		lines = { { type = 17, id = id, leftText = "Quest" }, objectiveLines(3)[1] },
	})
end
questMob("nameplate1", "Kobold", "Creature-K", 50)
questMob("nameplate2", "Young Wolf", "Creature-W1", 51)
questMob("nameplate3", "Gone Rat", "Creature-R", 52)
run("tick with all", W.Frames, 10, 0.05)
check("toast lists all", toastShows("Kobold") and toastShows("Young Wolf") and toastShows("Gone Rat"))
run("wolf leaves", W.RemovePlate, "nameplate2")
run("rat leaves", W.RemovePlate, "nameplate3")
run("tick after leaving", W.Frames, 10, 0.05)
check("toast holds unseen rows", toastShows("Young Wolf") and toastShows("Gone Rat"))
questDone[51] = true
run("QUEST_LOG_UPDATE wolf done", W.Fire, "QUEST_LOG_UPDATE")
run("tick after wolf done", W.Frames, 10, 0.05)
check("completed quest row dropped", not toastShows("Young Wolf"))
check("other unseen row still held", toastShows("Gone Rat"))
run("16s with kobold visible", W.Frames, 320, 0.05)
check("unseen row expires", not toastShows("Gone Rat"))
check("visible row stays", toastShows("Kobold"))
run("kobold leaves", W.RemovePlate, "nameplate1")

-- Icons: marks of mobs out of sight are reused; a visible mob never loses its icon.
local function iconOf(i)
	local tex = W.plates["nameplate" .. i].UnitFrame.RaidTargetFrame.RaidTargetIcon
	return tex._shown and tex.pandiaQuestIcon or nil
end
for i = 1, 8 do
	questMob("nameplate" .. i, "Left behind " .. i, "Creature-L" .. i, 50)
end
run("tick to mark eight", W.Frames, 10, 0.05)
for i = 1, 8 do
	run("leave " .. i, W.RemovePlate, "nameplate" .. i)
end
questMob("nameplate1", "Kobold Worker", "Creature-V1", 50)
questMob("nameplate2", "Kobold Worker", "Creature-V2", 50)
local a, b = iconOf(1), iconOf(2)
check("both workers marked", a and b and a ~= b, tostring(a) .. " " .. tostring(b))
for _ = 1, 10 do
	run("worker tick", W.Frames, 10, 0.05)
	check("worker icons stable", iconOf(1) == a and iconOf(2) == b)
	run("raid target update", W.Fire, "RAID_TARGET_UPDATE")
	check("stale marks not painted on recycled plates", iconOf(1) == a and iconOf(2) == b)
end
for i = 3, 9 do
	questMob("nameplate" .. i, "Kobold Worker", "Creature-V" .. i, 50)
end
local before = {}
for i = 1, 9 do
	before[i] = iconOf(i)
end
check("eight visible icons, ninth none", #before == 8, #before)
for _ = 1, 5 do
	run("nine tick", W.Frames, 10, 0.05)
	for i = 1, 9 do
		check("nine visible stable " .. i, iconOf(i) == before[i])
	end
end
run("ninth gets a freed icon: leave", W.RemovePlate, "nameplate4")
run("tick after leave", W.Frames, 10, 0.05)
check("ninth takes the freed icon", iconOf(9) == before[4], iconOf(9))
for i = 1, 9 do
	if i ~= 4 then
		run("cleanup " .. i, W.RemovePlate, "nameplate" .. i)
	end
end

-- Custom NPCs: tracked by NPC ID from the right-click menu, marked without a quest.
do
	local function marked(i)
		return W.plates["nameplate" .. i].UnitFrame.RaidTargetFrame.RaidTargetIcon._shown
	end
	check("target menu hooked", unitMenus.MENU_UNIT_TARGET ~= nil)
	run("ticks to expire old toast rows", W.Frames, 340, 0.05)
	run("add yeti", W.AddPlate, "nameplate1", { guid = "Creature-0-1-1-1-777-0A", name = "Rare Yeti", hostile = true })
	run("add second yeti", W.AddPlate, "nameplate2", { guid = "Creature-0-1-1-1-777-0B", name = "Rare Yeti", hostile = true })
	run("add bear", W.AddPlate, "nameplate3", { guid = "Creature-0-1-1-1-778-0C", name = "Bear", hostile = true })
	run("tick before tracking", W.Frames, 10, 0.05)
	check("untracked yeti not marked", not marked(1))
	local buttons = openMenu("MENU_UNIT_TARGET", "nameplate1")
	check("menu offers track", #buttons == 1 and buttons[1].text == PandiaQuestMarkersLocale.CUSTOM_MENU_TRACK)
	run("track yeti", buttons[1].fn)
	local entry = PandiaQuestMarkersDB.customNpcs[777]
	check("yeti saved by id", entry and entry.name == "Rare Yeti" and entry.enabled)
	run("tick after tracking", W.Frames, 10, 0.05)
	check("tracked yeti marked", marked(1))
	check("same npc id marked", marked(2))
	check("other npc not marked", not marked(3))
	check("yeti on toast", toastShows("Rare Yeti"))
	-- Open-world group with "Group" off (the default): tracked NPCs only, no quest mobs.
	questMob("nameplate5", "Group Kobold", "Creature-0-1-1-1-779-0D", 53)
	W.inGroup = true
	run("join group", W.Fire, "GROUP_ROSTER_UPDATE")
	run("tick in group", W.Frames, 10, 0.05)
	check("tracked yeti marked in group with group off", marked(1) and marked(2))
	check("quest mob not marked with group off", not marked(5))
	check("yeti on toast in group", toastShows("Rare Yeti"))
	check("quest mob not on toast with group off", not toastShows("Group Kobold"))
	-- Inside instances GUIDs and names are secret. Anything added to the menu would taint its
	-- layout, which then trips over the secret unit name, so the menu must stay untouched.
	W.instanceType = "party"
	local function untouched(unitInfo)
		W.units.nameplate6 = unitInfo
		local added = 0
		local root = {}
		function root:CreateDivider() added = added + 1 end
		function root:CreateButton() added = added + 1 end
		function root:CreateTitle() added = added + 1 end
		unitMenus.MENU_UNIT_TARGET(nil, root, { unit = "nameplate6" })
		W.units.nameplate6 = nil
		return added == 0
	end
	check("secret guid: menu untouched", untouched({ guid = W.SECRET, name = W.SECRET, hostile = true }))
	check("secret name: menu untouched", untouched({ guid = "Creature-0-1-1-1-780-0E", name = W.SECRET, hostile = true }))
	run("enter dungeon", W.Fire, "PLAYER_ENTERING_WORLD")
	run("tick in dungeon", W.Frames, 10, 0.05)
	check("no custom-only scan inside instances", not marked(1) and not marked(5))
	W.inGroup, W.instanceType = nil, nil
	run("leave group", W.Fire, "GROUP_ROSTER_UPDATE")
	run("tick after leaving group", W.Frames, 10, 0.05)
	check("quest mob marked again solo", marked(5))
	check("tracked yeti marked again solo", marked(1))
	run("cleanup group kobold", W.RemovePlate, "nameplate5")
	buttons = openMenu("MENU_UNIT_TARGET", "nameplate1")
	check("menu offers untrack", #buttons == 1 and buttons[1].text == PandiaQuestMarkersLocale.CUSTOM_MENU_UNTRACK)
	W.units.nameplate4target = { guid = "Player-1-Q", name = "Hero", player = true }
	check("no menu entry for players", #openMenu("MENU_UNIT_TARGET", "nameplate4target") == 0)
	W.units.nameplate4target = nil
	W.units.nameplate1.tapDenied = true
	run("tick tagged by others", W.Frames, 30, 0.05)
	check("tagged custom npc skipped", not marked(1))
	check("untagged one stays", marked(2))
	W.units.nameplate1.tapDenied = nil
	run("untrack yeti", buttons[1].fn)
	check("yeti removed", PandiaQuestMarkersDB.customNpcs[777] == nil)
	run("tick after untracking", W.Frames, 10, 0.05)
	check("untracked yeti unmarked", not marked(1) and not marked(2))
	for i = 1, 3 do
		run("cleanup custom " .. i, W.RemovePlate, "nameplate" .. i)
	end
end

-- Custom NPCs added by ID: the name comes from the game's creature cache, retried once
-- up to three times when the client has not seen the NPC yet. Unknown IDs stay unnamed.
do
	local list = PandiaQuestMarkersDB.customNpcs
	W.npcNames = { [7523] = "Suffering Highborne", [2850] = "Broken Tooth" }
	W.npcPending = { [2850] = 3 }
	list[7523] = { enabled = true }
	list[2850] = { enabled = true }
	list[99999] = { enabled = true }
	local startAsks = W.counts.GetHyperlink or 0
	local page = pageFrames["Pandia Quest Markers/Custom NPCs"]
	check("custom npcs page found", page ~= nil)
	run("open custom npcs page", page.OnRefresh)
	check("cached npc named on open", list[7523].name == "Suffering Highborne", list[7523].name)
	check("uncached npc not named yet", list[2850].name == nil)
	run("name retries", W.FlushTimers)
	check("uncached npc named on the last retry", list[2850].name == "Broken Tooth", list[2850].name)
	check("unknown npc stays unnamed", list[99999].name == nil)
	check("unknown npc asked 4 times", W.counts.GetHyperlink - startAsks == 4 + 4 + 1, W.counts.GetHyperlink - startAsks)
	local before = W.counts.GetHyperlink or 0
	run("reopen custom npcs page", page.OnRefresh)
	run("timers after reopen", W.FlushTimers)
	check("no repeat lookups", (W.counts.GetHyperlink or 0) == before, (W.counts.GetHyperlink or 0) - before)
	list[7523], list[2850], list[99999] = nil, nil, nil
	W.npcNames, W.npcPending = nil, nil
end

-- Quest progress next to the health bar.
local function progressFrame(i)
	local f = W.plates["nameplate" .. i].PandiaQuestProgress
	return f and f._shown and f or nil
end
local function progressText(i)
	local f = progressFrame(i)
	return f and f.text._text
end
W.objectives = {
	[60] = { { text = "Boars slain: 3/8", type = "monster", numFulfilled = 3, numRequired = 8 } },
	[61] = { { text = "Boars slain: 3/8", type = "item", numFulfilled = 3, numRequired = 8 } },
}
questMob("nameplate1", "Vermin", "Creature-P1", 60)
questMob("nameplate2", "Wolf", "Creature-P2", 61)
questMob("nameplate3", "Unmatched", "Creature-P3", 50)
run("add plain", W.AddPlate, "nameplate4", { guid = "Creature-P4", name = "Cow", hostile = true, related = false, lines = {} })
check("progress shown", progressText(1) and progressText(1):find("3/8", 1, true), progressText(1))
check("kill icon", progressText(1):find("Attack", 1, true) and not progressText(1):find("Bag", 1, true), progressText(1))
check("collect icon", progressText(2):find("ParagonReputation_Bag", 1, true), progressText(2))
check("no icon when unmatched", progressText(3) == "3/8", progressText(3))
check("plain mob has no progress", progressFrame(4) == nil)
check("default position", progressFrame(1)._point[1] == "TOP" and progressFrame(1)._point[3] == "BOTTOM")
for _, pos in ipairs({ "TOPLEFT", "TOP", "TOPRIGHT", "LEFT", "RIGHT", "BOTTOMLEFT", "BOTTOMRIGHT", "bogus", "BOTTOM" }) do
	PandiaQuestMarkersDB.plateProgressPos = pos
	run("tick at " .. pos, W.Frames, 10, 0.05)
	check("anchored at " .. pos, progressFrame(1)._point[3] == (pos == "bogus" and "BOTTOM" or pos), progressFrame(1)._point[3])
end
NamePlateConstants = { NAME_ANCHOR_STYLES = { InsideHealthBar = 1, AboveHealthBar = 2 } }
NamePlateSetupOptions = { unitNameAnchorStyle = 2, healthBarFontHeight = 20, healthBarToNameAboveSpacing = 3 }
PandiaQuestMarkersDB.plateProgressPos = "TOP"
run("tick top above name", W.Frames, 10, 0.05)
local barTop = W.plates.nameplate1.UnitFrame.healthBar
check("top clears the name", progressFrame(1)._point[2] == barTop and progressFrame(1)._point[5] == 25, progressFrame(1)._point[5])
check("top draws over the plate", progressFrame(1)._level > W.plates.nameplate1.UnitFrame._level)
NamePlateSetupOptions.unitNameAnchorStyle = 1
run("tick top name inside", W.Frames, 10, 0.05)
check("top sits on the bar when the name is inside", progressFrame(1)._point[5] == 2, progressFrame(1)._point[5])
PandiaQuestMarkersDB.plateProgressPos = "BOTTOM"
run("tick bottom again", W.Frames, 10, 0.05)
-- The target name from Pandia Nameplates shares the bottom row: drop below it while it shows.
local function progressY()
	return progressFrame(1)._point[5]
end
W.units.nameplate1target = nil
run("no target name", W.Frames, 20, 0.05)
check("bottom on the bar without a target name", progressY() == -2, progressY())
PandiaNameplatesDB.name.enabled, PandiaNameplatesDB.name.position, PandiaNameplatesDB.name.scale = true, "BOTTOMRIGHT", 1
W.units.nameplate1target = { guid = "Player-1-9", name = "Hero", player = true, class = "MAGE" }
run("target name appears", W.Frames, 20, 0.05)
check("bottom drops below target name", progressY() == -17, progressY())
PandiaQuestMarkersDB.plateProgressPos = "BOTTOMLEFT"
run("tick opposite corner", W.Frames, 20, 0.05)
check("opposite corner stays on the row", progressY() == -2, progressY())
PandiaQuestMarkersDB.plateProgressPos = "BOTTOM"
W.units.nameplate1target = nil
run("target name gone", W.Frames, 20, 0.05)
check("bottom returns to the bar", progressY() == -2, progressY())
-- Blizzard's elements push the slots outward only while they show.
do
	local uf = W.plates.nameplate1.UnitFrame
	local function at(pos)
		PandiaQuestMarkersDB.plateProgressPos = pos
		run("tick slots at " .. pos, W.Frames, 20, 0.05)
		local p = progressFrame(1)._point
		return (pos == "LEFT" or pos == "RIGHT") and p[4] or p[5]
	end
	NamePlateSetupOptions.castBarToHealthBarSpacing, NamePlateSetupOptions.castBarHeight = 2, 6
	NamePlateSetupOptions.castBarFontHeight = 10
	uf.castBar = W.NewRegion("StatusBar", nil, uf)
	check("bottom clears the cast bar", at("BOTTOM") == -20, at("BOTTOM"))
	uf.castBar:Hide()
	check("bottom returns after the cast", at("BOTTOM") == -2, at("BOTTOM"))
	uf.PlayerLevelDiffFrame = W.NewRegion("Frame", nil, uf)
	uf.PlayerLevelDiffFrame._w = 28
	check("right clears the level box", at("RIGHT") == 37, at("RIGHT"))
	check("left clears the mark", at("LEFT") == -26, at("LEFT"))
	uf.AurasFrame = W.NewRegion("Frame", nil, uf)
	uf.AurasFrame.DebuffListFrame = W.NewRegion("Frame", nil, uf.AurasFrame)
	local icons = 0
	function uf.AurasFrame.DebuffListFrame:GetNumChildren()
		return icons
	end
	local noDebuffs = at("TOP")
	icons = 1
	check("top stays down beside one debuff", at("TOP") == noDebuffs, at("TOP"))
	icons = 2
	check("top clears debuffs", at("TOP") == noDebuffs + 25, at("TOP"))
	uf.AurasFrame, uf.PlayerLevelDiffFrame, uf.castBar = nil, nil, nil
	at("BOTTOM")
end
W.units.nameplate3.lines = {}
W.units.nameplate1.lines[2] = objectiveLines(4)[1]
run("QUEST_LOG_UPDATE kill credit", W.Fire, "QUEST_LOG_UPDATE")
run("tick after credit", W.Frames, 10, 0.05)
check("progress updates", progressText(1):find("4/8", 1, true), progressText(1))
check("unreadable tooltip holds progress", progressText(3) == "3/8", progressText(3))
W.ResetCounts()
run("progress steady", W.Frames, 60, 0.05)
check("progress not re-anchored", (W.counts.SetPoint or 0) == 0, W.counts.SetPoint)
PandiaQuestMarkersDB.plateProgress = false
run("tick option off", W.Frames, 10, 0.05)
check("option off hides progress", progressFrame(1) == nil)
PandiaQuestMarkersDB.plateProgress = true
run("tick option on", W.Frames, 10, 0.05)
check("option on shows progress", progressText(1) and progressText(1):find("4/8", 1, true), progressText(1))
W.units.nameplate1.lines[3] = { type = 17, id = 61, leftText = "Drops" }
W.units.nameplate1.lines[4] = objectiveLines(3)[1]
run("QUEST_LOG_UPDATE second quest", W.Fire, "QUEST_LOG_UPDATE")
run("tick with both", W.Frames, 10, 0.05)
local bothText = progressText(1) or ""
check("kill and drop shown together", bothText:find("Attack.-4/8.-Bag.-3/8"), bothText)
PandiaQuestMarkersDB.plateProgressShow = "item"
run("QUEST_LOG_UPDATE drops only", W.Fire, "QUEST_LOG_UPDATE")
run("tick drops only", W.Frames, 10, 0.05)
check("drops only", progressText(1) and not progressText(1):find("Attack", 1, true) and progressText(1):find("3/8", 1, true), progressText(1))
PandiaQuestMarkersDB.plateProgressShow = "all"
W.units.nameplate1.lines[3], W.units.nameplate1.lines[4] = nil, nil
W.units.nameplate1.lines[2] = objectiveLines(8)[1]
run("QUEST_LOG_UPDATE finished", W.Fire, "QUEST_LOG_UPDATE")
run("tick after finish", W.Frames, 10, 0.05)
check("finished mob has no progress", progressFrame(1) == nil)
run("recycle remove", W.RemovePlate, "nameplate2")
run("recycle add", W.AddPlate, "nameplate2", { guid = "Creature-P5", name = "Sheep", hostile = true, related = false, lines = {} })
check("recycled plate has no progress", progressFrame(2) == nil)
for i = 1, 4 do
	run("cleanup progress " .. i, W.RemovePlate, "nameplate" .. i)
end

run("options UIs", W.PokeOptions)
run("ticks after options", W.Frames, 20, 0.05)

-- Lava Jump ------------------------------------------------------------------
-- UNIT_COMBAT on "player": action and school readable, amount secret (as seen in game).
do
	local metronome
	for _, f in ipairs(W.allFrames) do
		if f._parent == UIParent and f._scripts.OnUpdate and f._scripts.OnDragStart then
			metronome = f
		end
	end
	local function shown()
		return metronome ~= nil and metronome._shown
	end
	local function lava(school, action)
		W.Fire("UNIT_COMBAT", "player", action or "WOUND", "", W.SECRET, school or 4)
		W.Fire("COMBAT_TEXT_UPDATE", "DAMAGE")
		W.FlushTimers()
	end
	-- A mob's fire spell: same UNIT_COMBAT, but combat text says SPELL_DAMAGE.
	local function fireSpell(kind)
		W.Fire("COMBAT_TEXT_UPDATE", kind or "SPELL_DAMAGE")
		W.Fire("UNIT_COMBAT", "player", "WOUND", "", W.SECRET, 4)
		W.FlushTimers()
	end
	check("lava metronome not built before a hit", metronome == nil)
	W.swimming = true
	run("melee hit", lava, 1)
	run("secret action", W.Fire, "UNIT_COMBAT", "player", W.SECRET, "", W.SECRET, 4)
	run("party member hit", W.Fire, "UNIT_COMBAT", "party1", "WOUND", "", W.SECRET, 4)
	for _, f in ipairs(W.allFrames) do
		if f._parent == UIParent and f._scripts.OnUpdate and f._scripts.OnDragStart then
			metronome = f
		end
	end
	check("no metronome for melee, secret or other units", not shown())
	run("lava hit while swimming", lava)
	for _, f in ipairs(W.allFrames) do
		if f._parent == UIParent and f._scripts.OnUpdate and f._scripts.OnDragStart then
			metronome = f
		end
	end
	check("lava hit shows the metronome", shown())
	PandiaLavaJumpDB.debug = true
	local realPrint = print
	local printed = 0
	print = function() printed = printed + 1 end
	W.ResetCounts()
	W.falling = true
	local t0 = W.time
	run("one tick of frames", W.Frames, 121, 1 / 60)
	check("at most three region moves per frame", (W.counts.SetPoint or 0) <= 121 * 3 + 12, W.counts.SetPoint)
	check("falling sampled per tick, not per frame", (W.counts.IsFalling or 0) <= 2, W.counts.IsFalling)
	check("ping throttled", (W.counts.GetNetStats or 0) <= 1, W.counts.GetNetStats)
	W.time = t0 + 2.02
	run("next lava tick", lava)
	run("frames in lava", W.Frames, 240, 1 / 60)
	check("still shown while dodging", shown())
	print = realPrint
	PandiaLavaJumpDB.debug = false
	check("timing printout per tick", printed >= 2, printed)
	W.falling, W.swimming = false, false
	run("out of the lava", W.Frames, 480, 1 / 60)
	check("hidden after leaving the lava", not shown())
	check("learned tick saved only after 3 hits", PandiaLavaJumpDB.period == nil, PandiaLavaJumpDB.period)
	-- Not swimming (shallow lava): one hit waits for a second one on the beat.
	run("stray fire hit on land", lava)
	run("frames", W.Frames, 30, 1 / 60)
	check("one hit on land does not show", not shown())
	W.time = W.time + 2.02 - 0.5
	run("second ground hit on the beat", lava, 8)
	check("two slime ticks show it", shown())
	W.Fire("PLAYER_ENTERING_WORLD")
	run("fade", W.Frames, 60, 1 / 60)
	W.Fire("PLAYER_ENTERING_WORLD")
	run("fade", W.Frames, 60, 1 / 60)
	-- A mob's Fireball is spell damage; its burn then ticks as plain DAMAGE on the impact's beat.
	W.swimming = true
	run("fireball", fireSpell)
	W.time = W.time + 2.04
	run("fireball burn", lava)
	W.time = W.time + 2.02
	run("fireball burn 2", lava)
	W.Frames(5, 1 / 60)
	check("mob fire spells and their burns never start it, even swimming", not shown())
	W.time = W.time + 1.0
	W.Fire("COMBAT_TEXT_UPDATE", "SPELL_AURA_END_HARMFUL")
	W.Fire("COMBAT_TEXT_UPDATE", "PERIODIC_HEAL")
	run("lava off the burn's beat, as a debuff ends", lava)
	check("lava on its own beat still counts during a burn", shown())
	W.swimming = false
	W.Fire("PLAYER_ENTERING_WORLD")
	run("fade", W.Frames, 60, 1 / 60)
	-- A loading screen ends the session.
	W.Fire("PLAYER_ENTERING_WORLD")
	run("fade", W.Frames, 60, 1 / 60)
	check("loading screen ends the session", not shown())
	check("first-session hint marked as seen", PandiaLavaJumpDB.hintSeen == true)
	-- A mob's poison DoT ticks as plain DAMAGE on the beat too; while its debuff is up, hits on
	-- land do not start it. Once the debuff ends they do again.
	W.Fire("COMBAT_TEXT_UPDATE", "SPELL_AURA_START_HARMFUL")
	run("poison tick", lava, 8)
	W.time = W.time + 2.02
	run("poison tick 2", lava, 8)
	W.Frames(5, 1 / 60)
	check("a DoT on land does not start it", not shown())
	W.Fire("COMBAT_TEXT_UPDATE", "SPELL_AURA_END_HARMFUL")
	W.time = W.time + 2.02
	run("slime tick", lava, 8)
	W.time = W.time + 2.02
	run("slime tick 2", lava, 8)
	check("slime after the debuff ends shows it", shown())
	W.Fire("PLAYER_ENTERING_WORLD")
	run("fade", W.Frames, 60, 1 / 60)
	W.Fire("PLAYER_ENTERING_WORLD")
	run("fade", W.Frames, 60, 1 / 60)
	-- Self-calibration: jumping late in the zone and still getting hit (the server moment was
	-- earlier) moves the zone earlier, after a few samples.
	do
		local function untilTime(t)
			local n = math.ceil((t - W.time) * 60)
			if n > 0 then
				W.Frames(n, 1 / 60)
			end
		end
		W.swimming = true
		local t0 = W.time
		run("calibration session", lava)
		local lead = 0.72 + 0.061
		for k = 1, 4 do
			local tick = t0 + k * 2.0
			untilTime(tick - lead - 0.05)
			JumpOrAscendStart()
			W.falling = true
			untilTime(tick - lead + 0.55)
			W.falling = false
			untilTime(tick)
			run("late hit " .. k, lava)
			untilTime(tick + 1.0)
		end
		check("calibration samples kept", #PandiaLavaJumpDB.calib >= 3, #PandiaLavaJumpDB.calib)
		check("late hits move the zone earlier", (PandiaLavaJumpDB.auto or 0) > 0, PandiaLavaJumpDB.auto)
		W.swimming = false
		W.Fire("PLAYER_ENTERING_WORLD")
		run("fade", W.Frames, 60, 1 / 60)
		PandiaLavaJumpDB.calib, PandiaLavaJumpDB.auto = {}, 0
	end
	-- Test mode from the options button.
	local testBtn
	for _, f in ipairs(W.allFrames) do
		if f._kind == "Button" and f._text == PandiaLavaJumpLocale.TEST then
			testBtn = f
		end
	end
	check("test button exists", testBtn)
	if testBtn then
		run("start test", testBtn._scripts.OnClick, testBtn)
		check("test shows the metronome", shown())
		check("button says stop", testBtn._text == PandiaLavaJumpLocale.STOP_TEST, testBtn._text)
		run("test keeps running", W.Frames, 50 * 30, 1 / 30)
		check("test runs until stopped", shown())
		run("forgotten test", W.Frames, 12 * 30, 1 / 30)
		check("test turns itself off after 60s", not shown())
		check("button back to test after timeout", testBtn._text == PandiaLavaJumpLocale.TEST, testBtn._text)
		-- Real lava during a test hands over to a real session (no 60s cutoff).
		run("test before lava", testBtn._scripts.OnClick, testBtn)
		run("lava during test", lava)
		check("button back to test on real lava", testBtn._text == PandiaLavaJumpLocale.TEST, testBtn._text)
		W.falling = true
		for _ = 1, 35 do
			run("dodging frames", W.Frames, 121, 1 / 60)
		end
		check("dodging past 60s keeps the metronome", shown())
		W.falling = false
		W.Fire("PLAYER_ENTERING_WORLD")
		run("fade", W.Frames, 60, 1 / 60)
		run("start again", testBtn._scripts.OnClick, testBtn)
		run("stop test", testBtn._scripts.OnClick, testBtn)
		run("fade after stop", W.Frames, 60, 1 / 60)
		check("test ends on second press", not shown())
		check("button says test again", testBtn._text == PandiaLavaJumpLocale.TEST, testBtn._text)
		-- Every display style draws a few seconds of test beats without errors, and stays
		-- within a few region moves per frame.
		local combos = {}
		for _, style in ipairs({ "slider", "fill", "scroll" }) do
			for _, layout in ipairs({ "left", "right", "bottom", "top" }) do
				combos[#combos + 1] = { style, layout, false }
			end
		end
		combos[#combos + 1] = { "slider", "bottom", true }
		combos[#combos + 1] = { "slider", "right", true }
		combos[#combos + 1] = { "ring" }
		combos[#combos + 1] = { "ring", nil, nil, "grow" }
		combos[#combos + 1] = { "pulse" }
		combos[#combos + 1] = { "pulse", nil, nil, "shrink" }
		combos[#combos + 1] = { "bogus", "bogus" }
		for i, c in ipairs(combos) do
			local style = c[1] .. ":" .. tostring(c[2]) .. (c[3] and ":both" or "")
			PandiaLavaJumpDB.style, PandiaLavaJumpDB.layout, PandiaLavaJumpDB.bothEnds, PandiaLavaJumpDB.dirs = c[1], c[2], c[3], { ring = c[4], pulse = c[4] }
			if i > 1 then
				run("stop before " .. style, testBtn._scripts.OnClick, testBtn)
			end
			run("test " .. style, testBtn._scripts.OnClick, testBtn)
			W.ResetCounts()
			run("frames " .. style, W.Frames, 120, 1 / 60)
			check(style .. " shows", shown())
			local moves = (W.counts.SetPoint or 0)
			check(style .. " moves per frame bounded", moves <= 120 * 3 + 30, moves)
		end
		PandiaLavaJumpDB.style, PandiaLavaJumpDB.layout, PandiaLavaJumpDB.bothEnds = "scroll", "left", false
		run("stop last test", testBtn._scripts.OnClick, testBtn)
		run("fade last test", W.Frames, 60, 1 / 60)
		check("last test stopped", not shown())
	end
	W.falling = nil
end

-- Quest Links ------------------------------------------------------------------
local filter = W.chatFilters.CHAT_MSG_SAY and W.chatFilters.CHAT_MSG_SAY[1]
check("quest link filter registered", filter)
if filter then
	local link = "|cffffff00|Hquest:1:10|h[Boar Hunt]|h|r"
	local ok, skip, newMsg = pcall(filter, nil, "CHAT_MSG_SAY", "do " .. link, "Someone")
	check("filter runs", ok, skip)
	check("filter annotates", ok and type(newMsg) == "string" and newMsg:find(link .. "|cff", 1, true), newMsg)
	local ok2, _, plain = pcall(filter, nil, "CHAT_MSG_SAY", "no links here", "Someone")
	check("filter leaves plain text", ok2 and plain == nil, plain)
	local ok3 = pcall(filter, nil, "CHAT_MSG_SAY", W.SECRET, "Someone")
	check("filter ignores secret text", ok3)
end

-- Chat history -------------------------------------------------------------------
for i = 1, 1500 do
	ChatFrame1:AddMessage("line " .. i, 1, 1, 0)
end
ChatFrame1:AddMessage(W.SECRET, 1, 1, 1)
ChatFrame2:AddMessage("combat log line", 1, 1, 1)
-- Battle.net whisper: this session Alice is ID 2, Bob is ID 5.
local bnFriends = {
	{ bnetAccountID = 2, accountName = "|Kq2|k", battleTag = "Alice#1" },
	{ bnetAccountID = 5, accountName = "|Kq5|k", battleTag = "Bob#2" },
}
BNGetNumFriends = function()
	return #bnFriends
end
C_BattleNet = C_BattleNet or {}
C_BattleNet.GetFriendAccountInfo = function(i)
	return bnFriends[i]
end
ChatFrame3:AddMessage("|HBNplayer:|Kq2|k:2:0:BN_WHISPER:|Kq2|k|h[|Kq2|k]|h whispers: hi", 0, 1, 1)
run("PLAYER_LOGOUT", W.Fire, "PLAYER_LOGOUT")
local store = PandiaChatHistoryDB
check("history saved", store and type(store.blob) == "string" and #store.blob > 0)
check("history version 3", store and store.version == 3, store and store.version)
-- Reload: restore into a fresh frame and check the newest lines come back.
ChatFrame1._messages = {}
ChatFrame3._messages = {}
-- Next session the IDs swap: the restored whisper must still name Alice.
bnFriends[1].bnetAccountID, bnFriends[1].accountName = 5, "|Kq5|k"
bnFriends[2].bnetAccountID, bnFriends[2].accountName = 2, "|Kq2|k"
run("reload history", PandiaChatHistory.OnAddonLoaded)
run("restore history", PandiaChatHistory.OnLogin)
run("timers after restore", W.FlushTimers)
local msgs = ChatFrame1._messages or {}
check("restored cap lines + break", #msgs == PandiaChatDB.historyCap + 1, #msgs)
check("restored newest line", msgs[#msgs - 1] == "line 1500", msgs[#msgs - 1])
local bnLine
for _, m in ipairs(ChatFrame3._messages or {}) do
	if m:find("whispers", 1, true) then
		bnLine = m
	end
end
check(
	"restored Battle.net sender",
	bnLine == "|HBNplayer:|Kq5|k:5:0:BN_WHISPER:|Kq5|k|h[|Kq5|k]|h whispers: hi",
	bnLine
)

-- Errors reported through SafeCall
if W.errors then
	for _, e in ipairs(W.errors) do
		check("no reported errors", false, e)
	end
end

if fails > 0 then
	print(fails .. " failed")
	os.exit(1)
end
print("ok")
