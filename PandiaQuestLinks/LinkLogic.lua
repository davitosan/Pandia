-- Pure quest-link annotation (no WoW API). Shared by the addon and offline tests.
PandiaQuestLinksLinkLogic = PandiaQuestLinksLinkLogic or {}
local M = PandiaQuestLinksLinkLogic

M.LINK_PATTERN = "|Hquest:(%d+)[^|]*|h%b[]|h"

-- Appends statusFor(questID) after each quest hyperlink (after its closing |r when present).
-- statusFor returns a string or nil (nil leaves that link alone).
-- Returns newMsg, count. When nothing changed, returns msg itself and 0.
function M.Annotate(msg, statusFor)
	if type(msg) ~= "string" or not msg:find("|Hquest:", 1, true) then
		return msg, 0
	end
	local parts
	local copied, search, n = 1, 1, 0
	while true do
		local s, e, id = msg:find(M.LINK_PATTERN, search)
		if not s then
			break
		end
		if msg:sub(e + 1, e + 2) == "|r" then
			e = e + 2
		end
		local status = statusFor(tonumber(id))
		if status then
			parts = parts or {}
			parts[#parts + 1] = msg:sub(copied, e)
			parts[#parts + 1] = status
			copied = e + 1
			n = n + 1
		end
		search = e + 1
	end
	if n == 0 then
		return msg, 0
	end
	parts[#parts + 1] = msg:sub(copied)
	return table.concat(parts), n
end
