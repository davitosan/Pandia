-- Offline tests for PandiaChatHistoryCodec. Run from repo root:
--   lua tests/chat_history_test.lua

local here = arg and arg[0] or "./chat_history_test.lua"
local dir = here:match("^(.*[/\\])") or ""
dofile(dir .. "../PandiaChat/HistoryCodec.lua")

local M = PandiaChatHistoryCodec
local fails = 0

local function check(name, got, want)
	if got == want then
		return
	end
	fails = fails + 1
	print("FAIL " .. name .. ": got " .. tostring(got) .. " want " .. tostring(want))
end

local tricky = "a\\b\nc\rd\te |cffff0000red|r |Hquest:1|h[x]|h \\n literal"
check("escape has no raw newline", M.Escape(tricky):find("\n", 1, true), nil)
check("escape round trip", M.Unescape(M.Escape(tricky)), tricky)
check("unescape unknown keeps char", M.Unescape("\\q"), "q")
check("unescape trailing backslash", M.Unescape("x\\"), "x\\")

check("hex white", M.ColorToHex(1, 1, 1), "ffffff")
check("hex clamps", M.ColorToHex(-1, 2, 0.5), "00ff80")
local r, g, b = M.HexToColor("ff8000")
check("hex r", r, 1)
check("hex g", math.floor(g * 255 + 0.5), 128)
check("hex b", b, 0)

local buffers = {
	ChatFrame1 = { { "one", 1, 1, 0 }, { tricky, 0.5, 0.25, 1 }, { "three", 1, 1, 1 } },
	ChatFrame3 = { { "x", 0, 0, 0 } },
}
local raw = M.Serialize(buffers)
local back = M.Deserialize(raw)
check("frames kept", back.ChatFrame3 and back.ChatFrame3[1][1], "x")
check("line count", #back.ChatFrame1, 3)
check("tricky text", back.ChatFrame1[2][1], tricky)
check("color byte", math.floor(back.ChatFrame1[2][3] * 255 + 0.5), 64)

-- cap writes only the newest lines
back = M.Deserialize(M.Serialize(buffers, 2))
check("cap count", #back.ChatFrame1, 2)
check("cap keeps newest", back.ChatFrame1[1][1], tricky)

-- skip drops entries
back = M.Deserialize(M.Serialize(buffers, nil, function(e)
	return e[1] == "one"
end))
check("skip", back.ChatFrame1[1][1], tricky)

-- V1 blobs from older versions still load
local v1 = "V1\n#ChatFrame1\n1.0000\t0.5000\t0.0000\thello\\nworld\n#ChatFrame4\n0.1000\t0.2000\t0.3000\tz"
back = M.Deserialize(v1)
check("v1 text", back.ChatFrame1[1][1], "hello\nworld")
check("v1 g", back.ChatFrame1[1][3], 0.5)
check("v1 second frame", back.ChatFrame4[1][1], "z")
check("empty", next(M.Deserialize("")), nil)

local list = {}
for i = 1, 10 do
	list[i] = i
end
M.TrimList(list, 4)
check("trim len", #list, 4)
check("trim first", list[1], 7)
check("trim last", list[4], 10)
M.TrimList(list, 10)
check("trim noop", #list, 4)

if fails > 0 then
	print(fails .. " failed")
	os.exit(1)
end
print("ok")
