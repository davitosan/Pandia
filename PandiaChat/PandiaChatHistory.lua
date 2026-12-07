-- Persist chat history (non–Combat Log): line-capped, LibDeflate-compressed.

PandiaChatHistory = PandiaChatHistory or {}
local M = PandiaChatHistory
local Codec = PandiaChatHistoryCodec
local Kit = PandiaKit.PandiaChat

local CAP_MIN, CAP_MAX = 50, 1000
local CAP_DEFAULT = 200
-- Lines allowed past the cap before one batch trim (avoids shifting the list per message).
local TRIM_SLACK = 64

local LibDeflate
local buffers = {} -- [frameName] = { {text, r, g, b}, ... }
local hooked = {}
local restoring = false
local getDB
local sessionBreakDone = false
local cap = CAP_DEFAULT

local IsSecret = Kit.IsSecret

local function DB()
	return getDB and getDB() or nil
end

local function ComputeCap()
	local db = DB()
	local n = db and tonumber(db.historyCap) or CAP_DEFAULT
	if n < CAP_MIN then
		return CAP_MIN
	elseif n > CAP_MAX then
		return CAP_MAX
	end
	return math.floor(n + 0.5)
end

-- Call after historyCap changes. Append reads the cached value.
local function RefreshCap()
	cap = ComputeCap()
end

function M.CapBounds()
	return CAP_MIN, CAP_MAX, CAP_DEFAULT
end

local function IsCombatLogFrame(frame)
	if not frame then
		return true
	end
	if frame.isCombatLog then
		return true
	end
	if type(ChatFrame_IsCombatLog) == "function" then
		local ok, isCL = pcall(ChatFrame_IsCombatLog, frame)
		if ok and isCL then
			return true
		end
	end
	if frame == ChatFrame2 then
		return true
	end
	return false
end

local function SkipEntry(e)
	return IsSecret(e[1]) or IsSecret(e[2]) or IsSecret(e[3]) or IsSecret(e[4])
end

-- Battle.net names (see HistoryCodec StabilizeBNet). Kstrings are fixed for the session,
-- so each one is looked up once.
local tagByKString = {}

local function ForEachBNetFriend(fn)
	if not (C_BattleNet and C_BattleNet.GetFriendAccountInfo and BNGetNumFriends) then
		return
	end
	local ok, n = pcall(BNGetNumFriends)
	if not ok or type(n) ~= "number" or IsSecret(n) then
		return
	end
	for i = 1, n do
		local okInfo, info = pcall(C_BattleNet.GetFriendAccountInfo, i)
		if okInfo and type(info) == "table" and fn(info) then
			return
		end
	end
end

local function Readable(v)
	return type(v) == "string" and v ~= "" and not IsSecret(v)
end

local function BattleTagForKString(k)
	local tag = tagByKString[k]
	if tag ~= nil then
		return tag or nil
	end
	ForEachBNetFriend(function(info)
		if Readable(info.accountName) and Readable(info.battleTag) and info.accountName == k then
			tag = info.battleTag
			return true
		end
	end)
	tagByKString[k] = tag or false
	return tag
end

-- One friend scan per restore, only when a saved line names a Battle.net friend.
local friendsByTag

local function ResolveBattleTag(tag)
	if not friendsByTag then
		friendsByTag = {}
		ForEachBNetFriend(function(info)
			if Readable(info.battleTag) and Readable(info.accountName) and type(info.bnetAccountID) == "number" then
				friendsByTag[info.battleTag] = info
			end
		end)
	end
	local info = friendsByTag[tag]
	if info then
		return info.accountName, info.bnetAccountID
	end
end

local function UnknownName()
	local s = _G.UNKNOWNOBJECT
	return type(s) == "string" and s ~= "" and s or "?"
end

local function EnsureLib()
	if LibDeflate then
		return true
	end
	if LibStub then
		local ok, lib = pcall(LibStub.GetLibrary, LibStub, "LibDeflate", true)
		if ok and lib then
			LibDeflate = lib
			return true
		end
	end
	return false
end

local function HistoryStore()
	local db = DB()
	if not db then
		return nil
	end
	if db.historyShared then
		db.sharedHistory = db.sharedHistory or { version = Codec.VERSION, blob = "" }
		return db.sharedHistory
	end
	PandiaChatHistoryDB = PandiaChatHistoryDB or { version = Codec.VERSION, blob = "" }
	return PandiaChatHistoryDB
end

function M.Flush()
	local db = DB()
	if not db or not db.historyEnabled then
		return
	end
	if not EnsureLib() then
		return
	end
	local raw = Codec.Serialize(buffers, cap, SkipEntry)
	local compressed = LibDeflate:CompressDeflate(raw)
	if not compressed then
		return
	end
	local encoded = LibDeflate:EncodeForPrint(compressed)
	local store = HistoryStore()
	if store then
		store.version = Codec.VERSION
		store.blob = encoded or ""
	end
end

local function LoadBuffersFromStore()
	buffers = {}
	RefreshCap()
	local db = DB()
	if not db or not db.historyEnabled then
		return
	end
	if not EnsureLib() then
		return
	end
	local store = HistoryStore()
	local blob = store and store.blob
	if type(blob) ~= "string" or blob == "" then
		return
	end
	local compressed = LibDeflate:DecodeForPrint(blob)
	if not compressed then
		return
	end
	local raw = LibDeflate:DecompressDeflate(compressed)
	if type(raw) ~= "string" then
		return
	end
	buffers = Codec.Deserialize(raw)
	for _, list in pairs(buffers) do
		Codec.TrimList(list, cap)
	end
end

-- Only hooked (non–Combat Log) frames reach this.
local function Append(frame, text, r, g, b)
	-- Forever: in instances, AddMessage text can be secret — no compare/serialize.
	if restoring or IsSecret(text) or IsSecret(r) or IsSecret(g) or IsSecret(b) then
		return
	end
	if text == nil or text == "" then
		return
	end
	local db = DB()
	if not db or not db.historyEnabled then
		return
	end
	local name = frame:GetName()
	if not name then
		return
	end
	local list = buffers[name]
	if not list then
		list = {}
		buffers[name] = list
	end
	-- The line is on screen already; only the saved copy swaps Kstrings for BattleTags.
	if text:find("|K", 1, true) then
		text = Codec.StabilizeBNet(text, BattleTagForKString)
	end
	list[#list + 1] = { text, tonumber(r) or 1, tonumber(g) or 1, tonumber(b) or 1 }
	if #list > cap + TRIM_SLACK then
		Codec.TrimList(list, cap)
	end
end

-- Post-hook (no taint): Blizzard's AddMessage stays the real method.
local function HookFrame(frame)
	if not frame or hooked[frame] or IsCombatLogFrame(frame) then
		return
	end
	if type(frame.AddMessage) ~= "function" then
		return
	end
	hooksecurefunc(frame, "AddMessage", Append)
	hooked[frame] = true
end

function M.HookAll()
	local n = NUM_CHAT_WINDOWS or 10
	for i = 1, n do
		HookFrame(_G["ChatFrame" .. i])
	end
end

-- Show a line without saving it again (the hook sees `restoring`).
local function ShowOnly(frame, text, r, g, b)
	restoring = true
	Kit.SafeCall(frame.AddMessage, frame, text, r, g, b)
	restoring = false
end

function M.Restore()
	local db = DB()
	if not db or not db.historyEnabled then
		return
	end
	friendsByTag = nil
	local unknown = UnknownName()
	for name, list in pairs(buffers) do
		local frame = _G[name]
		if frame and not IsCombatLogFrame(frame) then
			HookFrame(frame)
			for i = 1, #list do
				local e = list[i]
				ShowOnly(frame, Codec.ResolveBNet(e[1], ResolveBattleTag, unknown), e[2], e[3], e[4])
			end
		end
	end
	friendsByTag = nil
end

-- Trim only; PLAYER_LOGOUT flushes. (Compressing here made slider drags hitch.)
function M.TrimToCap()
	RefreshCap()
	for _, list in pairs(buffers) do
		Codec.TrimList(list, cap)
	end
end

function M.Clear()
	buffers = {}
	local db = DB()
	if db then
		if db.historyShared then
			db.sharedHistory = { version = Codec.VERSION, blob = "" }
		else
			PandiaChatHistoryDB = { version = Codec.VERSION, blob = "" }
		end
	end
end

-- Same path stock chat uses: GetChatTimestampFormat / CHAT_TIMESTAMP_FORMAT + BetterDate.
local function ClientTimestampFormat()
	if type(GetChatTimestampFormat) == "function" then
		local ok, fmt = pcall(GetChatTimestampFormat)
		if ok and type(fmt) == "string" and fmt ~= "" and fmt ~= "none" then
			return fmt
		end
	end
	if ChatFrameUtil and type(ChatFrameUtil.GetTimestampFormat) == "function" then
		local ok, fmt = pcall(ChatFrameUtil.GetTimestampFormat)
		if ok and type(fmt) == "string" and fmt ~= "" and fmt ~= "none" then
			return fmt
		end
	end
	local fmt = _G.CHAT_TIMESTAMP_FORMAT
	if type(fmt) == "string" and fmt ~= "" and fmt ~= "none" then
		return fmt
	end
	if C_CVar and C_CVar.GetCVar then
		local ok, cvar = pcall(C_CVar.GetCVar, "showTimestamps")
		if ok and type(cvar) == "string" and cvar ~= "" and cvar ~= "none" then
			return cvar
		end
	end
	return nil
end

local function FormatClientTimestamp(unixSec)
	unixSec = tonumber(unixSec)
	if not unixSec then
		return ""
	end
	local fmt = ClientTimestampFormat()
	if not fmt then
		return ""
	end
	local better = (TimeUtil and TimeUtil.BetterDate) or BetterDate
	if type(better) ~= "function" then
		return ""
	end
	local ok, stamp = pcall(better, fmt, unixSec)
	if ok and type(stamp) == "string" then
		return stamp
	end
	return ""
end

-- Visible divider after restored history and before this session's live chat.
local function InjectSessionBreak()
	if sessionBreakDone then
		return
	end
	sessionBreakDone = true
	local L = PandiaChatLocale
	local text = (L and L.SESSION_BREAK) or "———— Session ————"
	local stamp = FormatClientTimestamp(time())
	if stamp ~= "" then
		text = stamp .. text
	end
	local r, g, b = 0.55, 0.55, 0.55
	local n = NUM_CHAT_WINDOWS or 10
	for i = 1, n do
		local frame = _G["ChatFrame" .. i]
		if frame and not IsCombatLogFrame(frame) then
			HookFrame(frame)
			ShowOnly(frame, text, r, g, b)
			-- Save into history so later restores keep session boundaries.
			Append(frame, text, r, g, b)
		end
	end
end

function M.Init(dbGetter)
	getDB = dbGetter
	EnsureLib()
end

function M.OnAddonLoaded()
	LoadBuffersFromStore()
	M.HookAll()
end

function M.OnLogin()
	sessionBreakDone = false
	M.HookAll()
	M.Restore()
	C_Timer.After(0, InjectSessionBreak)
end

function M.OnLogout()
	M.Flush()
end

function M.OnChatWindowsUpdate()
	M.HookAll()
end
