-- Pure chat-history encoding (no WoW API). Shared by PandiaChatHistory.lua and offline tests.
PandiaChatHistoryCodec = PandiaChatHistoryCodec or {}
local M = PandiaChatHistoryCodec

M.VERSION = 2

local ESC = { ["\\"] = "\\\\", ["\n"] = "\\n", ["\r"] = "\\r", ["\t"] = "\\t" }
local UNESC = { n = "\n", r = "\r", t = "\t", ["\\"] = "\\" }

local function UnescapeChar(c)
	return UNESC[c] or c
end

function M.Escape(s)
	return (tostring(s):gsub("[\\\n\r\t]", ESC))
end

function M.Unescape(s)
	return (tostring(s or ""):gsub("\\(.)", UnescapeChar))
end

local function Byte(v)
	v = tonumber(v) or 1
	if v < 0 then
		v = 0
	elseif v > 1 then
		v = 1
	end
	return math.floor(v * 255 + 0.5)
end

function M.ColorToHex(r, g, b)
	return string.format("%02x%02x%02x", Byte(r), Byte(g), Byte(b))
end

function M.HexToColor(hex)
	local r, g, b = hex:match("^(%x%x)(%x%x)(%x%x)$")
	if not r then
		return 1, 1, 1
	end
	return tonumber(r, 16) / 255, tonumber(g, 16) / 255, tonumber(b, 16) / 255
end

-- buffers: { [frameName] = { {text, r, g, b}, ... } }. Only the newest `cap` lines per frame
-- are written. skip(entry) -> true drops an entry (e.g. secret values).
function M.Serialize(buffers, cap, skip)
	local parts = { "V" .. M.VERSION }
	local names = {}
	for name in pairs(buffers) do
		names[#names + 1] = name
	end
	table.sort(names)
	for _, name in ipairs(names) do
		local list = buffers[name]
		parts[#parts + 1] = "#" .. name
		local first = 1
		if cap and #list > cap then
			first = #list - cap + 1
		end
		for i = first, #list do
			local e = list[i]
			if e and not (skip and skip(e)) then
				parts[#parts + 1] = M.ColorToHex(e[2], e[3], e[4]) .. "\t" .. M.Escape(e[1])
			end
		end
	end
	return table.concat(parts, "\n")
end

-- Reads V1 ("r\tg\tb\ttext" floats) and V2 ("rrggbb\ttext").
function M.Deserialize(str)
	local out = {}
	if type(str) ~= "string" or str == "" then
		return out
	end
	local cur
	local version = 1
	for line in (str .. "\n"):gmatch("(.-)\n") do
		local first = line:sub(1, 1)
		if first == "V" and not cur then
			version = tonumber(line:sub(2)) or 1
		elseif first == "#" then
			cur = line:sub(2)
			out[cur] = out[cur] or {}
		elseif cur and line ~= "" then
			local list = out[cur]
			if version >= 2 then
				local hex, text = line:match("^(%x%x%x%x%x%x)\t(.*)$")
				if hex then
					local r, g, b = M.HexToColor(hex)
					list[#list + 1] = { M.Unescape(text), r, g, b }
				end
			else
				local r, g, b, text = line:match("^([%d%.]+)\t([%d%.]+)\t([%d%.]+)\t(.*)$")
				if r then
					list[#list + 1] = { M.Unescape(text), tonumber(r) or 1, tonumber(g) or 1, tonumber(b) or 1 }
				end
			end
		end
	end
	return out
end

-- Drop the oldest entries so at most `cap` remain. One pass, no table.remove shifting.
function M.TrimList(list, cap)
	local n = #list
	local extra = n - cap
	if extra <= 0 then
		return
	end
	for i = 1, cap do
		list[i] = list[i + extra]
	end
	for i = cap + 1, n do
		list[i] = nil
	end
end
