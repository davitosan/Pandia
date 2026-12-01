-- Offline tests for PandiaQuestLinksLinkLogic. Run from repo root:
--   lua tests/quest_links_test.lua

local here = arg and arg[0] or "./quest_links_test.lua"
local dir = here:match("^(.*[/\\])") or ""
dofile(dir .. "../PandiaQuestLinks/LinkLogic.lua")

local M = PandiaQuestLinksLinkLogic
local fails = 0

local function check(name, got, want)
	if got == want then
		return
	end
	fails = fails + 1
	print("FAIL " .. name .. ": got " .. tostring(got) .. " want " .. tostring(want))
end

local function status(id)
	if id == 99 then
		return nil
	end
	return "(" .. id .. ")"
end

local LINK = "|cffffff00|Hquest:123:20|h[Kill Boars]|h|r"
local LINK2 = "|cffffff00|Hquest:456:20|h[Find [Thing]]|h|r"

local out, n = M.Annotate("plain text", status)
check("no link unchanged", out, "plain text")
check("no link count", n, 0)

out, n = M.Annotate("go " .. LINK .. " now", status)
check("after |r", out, "go " .. LINK .. "(123) now")
check("one link", n, 1)

out, n = M.Annotate(LINK .. LINK2, status)
check("two adjacent links", out, LINK .. "(123)" .. LINK2 .. "(456)")
check("two count", n, 2)

-- Link without |r right before another color code: status must not split the escape.
local bare = "|Hquest:123:20|h[Kill Boars]|h"
out = M.Annotate(bare .. "|cff00ff00x|r", status)
check("no |r before |c", out, bare .. "(123)" .. "|cff00ff00x|r")

out = M.Annotate(bare, status)
check("bare at end", out, bare .. "(123)")

out, n = M.Annotate("a |cffffff00|Hquest:99:1|h[Skip]|h|r b " .. LINK, status)
check("nil status keeps text", out, "a |cffffff00|Hquest:99:1|h[Skip]|h|r b " .. LINK .. "(123)")
check("nil status count", n, 1)

out, n = M.Annotate(nil, status)
check("nil msg", out, nil)
check("nil msg count", n, 0)

if fails > 0 then
	print(fails .. " failed")
	os.exit(1)
end
print("ok")
