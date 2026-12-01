-- Pure quest-tooltip / mark decisions (no WoW API). Shared by the addon and offline tests.
PandiaQuestMarkersQuestLogic = PandiaQuestMarkersQuestLogic or {}
local M = PandiaQuestMarkersQuestLogic

function M.Secret(v)
	return v ~= nil and type(issecretvalue) == "function" and issecretvalue(v)
end

function M.SafeText(v)
	if v == nil or M.Secret(v) or type(v) ~= "string" then
		return nil
	end
	return v
end

function M.SafeNum(v)
	if v == nil or M.Secret(v) or type(v) ~= "number" then
		return nil
	end
	return v
end

function M.SafeBool(v)
	if v == nil or M.Secret(v) then
		return nil
	end
	if v == true then
		return true
	end
	if v == false then
		return false
	end
	return nil
end

-- done, required from an objective row, or nil when unreadable.
function M.ObjectiveCounts(line)
	local a, b = M.SafeNum(line.numFulfilled), M.SafeNum(line.numRequired)
	if a and b then
		return a, b
	end
	local text = M.SafeText(line.leftText)
	if text then
		local x, y = text:match("(%d+)%s*/%s*(%d+)")
		return tonumber(x), tonumber(y)
	end
	return nil
end

-- true = incomplete, false = finished, nil = unknown (incl. secret Forever fields)
function M.TooltipObjectiveIncomplete(line)
	local completed = M.SafeBool(line.completed)
	if completed == true then
		return false
	end
	if completed == false then
		return true
	end
	local a, b = M.ObjectiveCounts(line)
	if a and b then
		return a < b
	end
	return nil
end

-- "monster" (kill), "item" (collect), ... of the objective a tooltip row shows, or nil when unsure.
-- The row has no type of its own: match its text, then its counts, then take the only type there is.
function M.ObjectiveKind(objectives, line, done, required)
	if type(objectives) ~= "table" then
		return nil
	end
	local text = M.SafeText(line.leftText)
	local byCount, only
	for i = 1, #objectives do
		local o = objectives[i]
		local kind = M.SafeText(o.type)
		local otext = M.SafeText(o.text)
		if text and otext and otext ~= "" and text:find(otext, 1, true) then
			return kind
		end
		if M.SafeNum(o.numFulfilled) == done and M.SafeNum(o.numRequired) == required then
			byCount = (byCount == nil or byCount == kind) and kind or false
		end
		only = (only == nil or only == kind) and kind or false
	end
	return byCount or only or nil
end

-- work, reason, detail, questID (of the incomplete work) from tooltip lines (units or world objects).
-- Fifth value: "2/10  1/8", the incomplete rows that are ours, each led by its icon. opts (optional):
--   playerName      tells group members' rows apart
--   getObjectives   getObjectives(questID) -> C_QuestLog.GetQuestObjectives list
--   icons           icons[kind] -> text before the count
--   show            "all" (default), "monster" or "item" (that kind only), "lowest" (furthest from done)
-- isComplete(questID) -> true/false/nil. wantDetail includes debug strings.
function M.QuestWorkStateFromLines(lines, isComplete, wantDetail, lineTypes, opts)
	if not lines then
		return nil, "no_tooltip_data", ""
	end
	lineTypes = lineTypes or (Enum and Enum.TooltipDataLineType)
	local objType = lineTypes and lineTypes.QuestObjective
	local titleType = lineTypes and lineTypes.QuestTitle
	local playerType = lineTypes and lineTypes.QuestPlayer
	local otherPlayer = false
	local playerName = opts and opts.playerName
	local getObjectives = opts and opts.getObjectives
	local icons = opts and opts.icons
	local show = opts and opts.show or "all"
	local progress, lowest
	local sawObjective = false
	local sawIncomplete = false
	local sawKnownObjective = false
	local sawCompleteQuest = false
	local sawIncompleteQuest = false
	-- Quest the current objective rows belong to (title rows come first).
	local titleID, titleComplete
	local workID, incompleteTitleID
	-- Debug detail only: no table or string building on the normal path.
	local bits = wantDetail and {} or nil
	for i = 1, #lines do
		local line = lines[i]
		local lineType = line.type
		if M.Secret(lineType) then
			-- skip opaque rows
		elseif objType and lineType == objType then
			sawObjective = true
			-- Ready for turn-in: no row under this title is our work (group members' rows included).
			local state = nil
			if not titleComplete then
				state = M.TooltipObjectiveIncomplete(line)
			end
			local label = M.SafeText(line.leftText) or "?"
			if state ~= nil then
				sawKnownObjective = true
				if state then
					sawIncomplete = true
					workID = workID or titleID
					if not otherPlayer then
						local done, required = M.ObjectiveCounts(line)
						-- "0/1" (interact, boss) says nothing.
						if done and required and required > 1 then
							local kind = titleID and getObjectives and M.ObjectiveKind(getObjectives(titleID), line, done, required)
							local entry = string.format("%s%d/%d", icons and icons[kind or ""] or "", done, required)
							if show == "lowest" then
								if not lowest or done / required < lowest then
									progress, lowest = entry, done / required
								end
							elseif show == "all" or show == kind then
								progress = progress and progress .. "  " .. entry or entry
							end
						end
					end
				end
			end
			if wantDetail then
				bits[#bits + 1] = string.format(
					"obj[%s completed=%s %s/%s]",
					label,
					tostring(M.SafeBool(line.completed)),
					tostring(M.SafeNum(line.numFulfilled) or "?"),
					tostring(M.SafeNum(line.numRequired) or "?")
				)
			end
		elseif playerType and lineType == playerType then
			local who = M.SafeText(line.leftText)
			otherPlayer = not (who and playerName and who:find(playerName, 1, true))
		elseif titleType and lineType == titleType then
			otherPlayer = false
			local qid = M.SafeNum(line.id)
			local complete = nil
			if qid and isComplete then
				complete = M.SafeBool(isComplete(qid))
			end
			titleID, titleComplete = qid, complete == true
			local title = M.SafeText(line.leftText) or (qid and ("#" .. tostring(qid)) or "?")
			if complete == true then
				sawCompleteQuest = true
			elseif complete == false then
				sawIncompleteQuest = true
				incompleteTitleID = incompleteTitleID or qid
			end
			if wantDetail then
				bits[#bits + 1] = string.format(
					"title[%s id=%s IsComplete=%s]",
					title,
					tostring(qid or "?"),
					tostring(complete)
				)
			end
		end
	end
	local detail = bits and table.concat(bits, "; ") or ""
	if sawIncomplete then
		return true, "incomplete_objective", detail, workID, progress
	end
	if sawKnownObjective then
		return false, "objectives_finished", detail
	end
	if sawIncompleteQuest then
		return true, "quest_not_complete", detail, incompleteTitleID
	end
	if sawCompleteQuest then
		return false, "quest_complete", detail
	end
	-- Objective rows present but every progress field was secret/unreadable.
	if sawObjective then
		return nil, "objectives_secret", detail
	end
	return nil, "no_quest_tooltip_lines", detail
end

-- Hostile: mark only while work is incomplete. Friendly related: always ok (turn-in).
-- work nil on a hostile is uncertain (hold marks / sound; do not clear).
-- tapDenied: tagged by someone outside the group — never mark / drop existing.
function M.Decide(related, hostile, work, workReason, tapDenied)
	local meta = {
		ok = false,
		related = related and true or false,
		hostile = hostile and true or false,
		work = work,
		reason = "not_related",
		tapDenied = tapDenied and true or false,
	}
	if not meta.related then
		return meta
	end
	if meta.tapDenied then
		meta.reason = "tap_denied"
		return meta
	end
	if meta.hostile then
		if work == true then
			meta.ok = true
			meta.reason = "hostile_" .. workReason
		elseif work == false then
			meta.ok = false
			meta.reason = "hostile_skip_" .. workReason
		else
			meta.ok = false
			meta.uncertain = true
			meta.reason = "hostile_unknown_" .. tostring(workReason)
		end
		return meta
	end
	meta.ok = true
	meta.reason = "friendly_related"
	return meta
end
