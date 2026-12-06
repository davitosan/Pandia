-- Optional: luacheck config for editors (CI runs tools/lint.py instead).
std = "lua51"
max_line_length = false
exclude_files = { "PandiaChat/Libs/**", ".release/**" }
ignore = {
	"212", -- unused argument (WoW callbacks have fixed signatures)
	"542", -- empty if branch
}
globals = {
	"PandiaChatDB", "PandiaChatHistoryDB", "PandiaNameplatesDB", "PandiaQuestLinksDB", "PandiaQuestMarkersDB",
	"PandiaChat_OnAddonCompartmentClick", "PandiaNameplates_OnAddonCompartmentClick",
	"PandiaQuestLinks_OnAddonCompartmentClick", "PandiaQuestMarkers_OnAddonCompartmentClick",
	"PandiaLauncher", "PandiaKit", "PandiaPlateSlots", "PandiaChatHistory", "PandiaChatHistoryCodec",
	"PandiaQuestLinksLinkLogic", "PandiaQuestMarkersQuestLogic", "PandiaQuestMarkersToastLogic", "PandiaQuestMarkersCustomLogic",
	"PandiaChatLocale", "PandiaNameplatesLocale", "PandiaQuestLinksLocale", "PandiaQuestMarkersLocale",
	-- test stubs
	"issecretvalue",
}
read_globals = {
	"AddonCompartmentFrame", "BackdropTemplateMixin", "BetterDate", "C_ClassColor", "C_CurveUtil", "C_CVar", "C_NamePlate",
	"C_QuestLog", "C_Timer", "C_TooltipInfo", "C_XMLUtil", "ChatFontNormal", "ChatFrame_IsCombatLog",
	"ChatFrame2", "ChatFrameMenuButton", "ChatFrameUtil", "ChatTypeInfo", "ColorPickerFrame", "CreateColor", "CreateFrame",
	"Enum", "FCF_SetChatWindowFontSize", "GameTooltip", "GetChatTimestampFormat", "GetComboPoints",
	"GetCursorPosition", "GetLocale", "GetNumGroupMembers", "GetRaidTargetIndex", "GetShapeshiftFormID", "GetThreatStatusColor", "GetTime",
	"DEFAULT_CHAT_FRAME", "InCombatLockdown", "IsInGroup", "IsInInstance", "IsInRaid", "LibStub", "Menu", "Minimap", "Mixin",
	"NUM_CHAT_WINDOWS", "NamePlateConstants", "NamePlateSetupOptions", "OpacitySliderFrame", "PlaySound", "SOUNDKIT", "STANDARD_TEXT_FONT",
	"SetPortraitTexture", "SetRaidTargetIconTexture", "Settings", "TimeUtil", "TooltipDataProcessor",
	"UIParent", "UnitCanAttack", "UnitCastingInfo", "UnitChannelInfo", "UnitClass", "UnitExists",
	"UnitFullName", "UnitGUID", "UnitIsDead", "UnitIsDeadOrGhost", "UnitIsPlayer", "UnitIsTapDenied", "UnitIsUnit",
	"UnitDetailedThreatSituation", "UnitIsVisible", "UnitName", "UnitThreatSituation", "geterrorhandler", "hooksecurefunc", "time", "wipe",
}
