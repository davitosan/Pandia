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
