-- Pure custom-NPC helpers (no WoW API). Shared by the addon and offline tests.
-- The tracked list lives in PandiaQuestMarkersDB.customNpcs: [npcID] = { name = "...", enabled = true }.
PandiaQuestMarkersCustomLogic = PandiaQuestMarkersCustomLogic or {}
local M = PandiaQuestMarkersCustomLogic

-- Only these GUID kinds are NPCs with an ID in field 6. Players, pets and objects are not.
local NPC_KINDS = { Creature = true, Vehicle = true }

-- npcID (number) from "Creature-0-serverID-instanceID-zoneUID-npcID-spawnUID", or nil.
function M.NpcIdFromGUID(guid)
	if type(guid) ~= "string" then
		return nil
	end
	local kind, id = guid:match("^(%a+)%-[^-]*%-[^-]*%-[^-]*%-[^-]*%-(%d+)%-")
	if not kind or not NPC_KINDS[kind] then
		return nil
	end
	id = tonumber(id)
	if not id or id <= 0 then
		return nil
	end
	return id
end

-- Entry for a tracked and enabled npcID, or nil.
function M.Tracked(list, npcID)
	if type(list) ~= "table" or not npcID then
		return nil
	end
	local entry = list[npcID]
	if type(entry) ~= "table" or entry.enabled == false then
		return nil
	end
	return entry
end

-- True when at least one entry is enabled: tracked NPCs keep scanning on while the
-- Solo / Group / Raid / PvP context is off.
function M.AnyEnabled(list)
	if type(list) ~= "table" then
		return false
	end
	for id, entry in pairs(list) do
		if type(id) == "number" and type(entry) == "table" and entry.enabled ~= false then
			return true
		end
	end
	return false
end

-- npcID typed by the player: "12345", "  12345 ", or a link such as ".../npc=12345/name".
function M.ParseInput(text)
	if type(text) ~= "string" then
		return nil
	end
	local id = text:match("npc[=/](%d+)") or text:match("^%s*(%d+)%s*$")
	id = tonumber(id)
	if not id or id <= 0 or id >= 2 ^ 31 then
		return nil
	end
	return id
end

-- Adds or re-enables an entry. Keeps a known name over a missing one. Returns the entry.
function M.Add(list, npcID, name)
	if type(list) ~= "table" or not npcID then
		return nil
	end
	local entry = list[npcID]
	if type(entry) ~= "table" then
		entry = {}
		list[npcID] = entry
	end
	entry.enabled = true
	if type(name) == "string" and name ~= "" then
		entry.name = name
	end
	return entry
end

-- Entries sorted by name (unnamed last), then ID: { { id, name, enabled }, ... }.
function M.Sorted(list)
	local out = {}
	if type(list) ~= "table" then
		return out
	end
	for id, entry in pairs(list) do
		if type(id) == "number" and type(entry) == "table" then
			out[#out + 1] = { id = id, name = entry.name, enabled = entry.enabled ~= false }
		end
	end
	table.sort(out, function(a, b)
		if a.name and b.name and a.name ~= b.name then
			return a.name:lower() < b.name:lower()
		end
		if (a.name == nil) ~= (b.name == nil) then
			return a.name ~= nil
		end
		return a.id < b.id
	end)
	return out
end

-- Folds a tracked NPC into a quest decision (see QuestLogic.Decide).
-- Tagged by someone outside the group stays skipped. Otherwise the NPC is marked whatever its
-- quest state; questID and progress from a quest decision are kept.
function M.Apply(decision, tapDenied)
	if tapDenied then
		decision.ok = false
		decision.uncertain = nil
		decision.custom = true
		decision.reason = "custom_tap_denied"
		return decision
	end
	decision.ok = true
	decision.uncertain = nil
	decision.custom = true
	decision.reason = "custom"
	return decision
end
