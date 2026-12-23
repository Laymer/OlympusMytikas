-- Globals, overwritten table keys, same-scope redefinitions and unreachable code.
std = "lua51"
only = { "1", "314", "41", "51" }
exclude_files = {
  "Mytikas/libs/**", "Mytikas/Guild/Libs/**",
  "Mytikas/Guild/Core/RaidGuideData.lua",
  "Mytikas/Guild/Core/RaidProfiles.lua", "tests/raid-readiness-data.lua",
}

-- WoW API, library entry points and addon exports. Writes belong to their owners below.
read_globals = {
  "BackdropTemplateMixin", "BigBookDB", "ButtonFrameTemplate_HideButtonBar", "C_AddOns", "C_CVar",
  "C_ChatInfo", "C_Club", "C_CreatureInfo", "C_DeathRecap", "C_GuildInfo", "C_InputInterfaceStyle",
  "C_Item", "C_Map", "C_NamePlate", "C_PartyInfo", "C_Spell", "C_Texture", "C_Timer", "C_TooltipInfo",
  "C_TradeSkillUI", "CanGuildInvite", "ChatFrameUtil", "ChatFrame_OpenChat",
  "ChatFrame_RemoveChannel", "ChatTypeInfo", "CompactUnitFrame_UpdateName", "CreateFrame",
  "DEFAULT_CHAT_FRAME", "Enum", "GameFontHighlightSmall", "GameTooltip", "GetAddOnMetadata",
  "GetBuildInfo", "GetChannelName", "GetCursorPosition", "GetGuildBankMoney",
  "GetGuildBankWithdrawMoney", "GetGuildEventInfo", "GetGuildInfo", "GetGuildRosterInfo", "GetLocale",
  "GetModifierState", "GetNormalizedRealmName", "GetNumGroupMembers", "GetNumGuildEvents",
  "GetNumGuildMembers", "GetPlayerInfoByGUID", "GetRealZoneText", "GetRealmName", "GetServerTime",
  "GetTime", "GetUnitName", "GuildRoster", "GuildyDB", "HBD_PINS_WORLDMAP_SHOW_CONTINENT",
  "InCombatLockdown", "InviteUnit", "IsAddOnLoaded", "IsControlKeyDown", "IsGuildLeader", "IsInGroup",
  "IsInGuild", "IsInInstance", "IsInRaid", "IsMouseButtonDown", "IsShiftKeyDown", "JoinChannelByName",
  "JoinPermanentChannel", "JoinTemporaryChannel", "KillOnSightDB", "LOCALIZED_CLASS_NAMES_MALE",
  "LeaveChannelByName", "LibStub", "Menu", "Minimap", "Mytikas", "MytikasBigBook_UI", "MytikasDB",
  "MytikasLoaded", "MytikasRecruitDB", "Mytikas_Minimap", "NUM_CHAT_WINDOWS", "NamePlateSetupOptions",
  "PanelTemplates_SetNumTabs", "PanelTemplates_SetTab", "PanelTemplates_TabResize", "PlaySoundFile",
  "QueryGuildEventLog", "RaidNotice_AddMessage", "RaidWarningFrame", "SendAddonMessage",
  "SendChatMessage", "SetPortraitTexture", "SlashCmdList", "StaticPopupDialogs", "StaticPopup_Show",
  "UIErrorsFrame", "UIParent", "UISpecialFrames", "UNKNOWN", "UnitCanAttack", "UnitClass",
  "UnitClassBase", "UnitExists", "UnitFactionGroup", "UnitFullName", "UnitGUID", "UnitInParty",
  "UnitInRaid", "UnitIsConnected", "UnitIsDeadOrGhost", "UnitIsFriend", "UnitIsGroupLeader",
  "UnitIsInGuild", "UnitIsPartyLeader", "UnitIsPlayer", "UnitIsUnit", "UnitIsVisible", "UnitLevel",
  "UnitName", "UnitPlayerControlled", "UnitPosition", "UnitRace", "UnitSex", "UnitTokenFromGUID",
  "canaccesstable", "canaccessvalue", "date", "hooksecurefunc", "issecrettable", "issecretvalue",
  "time", "tinsert"
}

files["Mytikas/BigBook.lua"].globals = {
  "MytikasBigBook_UI", "SLASH_BIGBOOK1", "SlashCmdList"
}

files["Mytikas/Guild/Core/API.lua"].globals = {
  "GuildyAPI"
}

files["Mytikas/Guild/Core/Init.lua"].globals = {
  "GuildyDB", "SLASH_GUILDY1", "SlashCmdList"
}

files["Mytikas/Guild/UI/Main.lua"].globals = {
  "UISpecialFrames"
}

files["Mytikas/Guild/UI/TabBlacklist.lua"].globals = {
  "MytikasDB"
}

files["Mytikas/KoS.lua"].globals = {
  "KillOnSightDB", "KillOnSight_Enabled", "KillOnSight_SetEnabled", "MytikasDB", "SLASH_KILLONSIGHT1",
  "SLASH_KILLONSIGHT2", "SlashCmdList"
}

files["Mytikas/Recruit.lua"].globals = {
  "MytikasRecruitDB", "MytikasRecruit_Post", "MytikasRecruit_UI", "SLASH_MYTIKASOM1",
  "SLASH_MYTIKASOM2", "SlashCmdList", "StaticPopupDialogs"
}

files["Mytikas/Shell.lua"].globals = {
  "GuildyDB", "MytikasChat", "MytikasDB", "MytikasEventFrame", "MytikasVersion", "Mytikas_Minimap",
  "SLASH_MYTIKAS1", "SLASH_MYTIKAS2", "SlashCmdList"
}

files["Mytikas/Whitepaper.lua"].globals = {
  "MytikasLoaded", "UISpecialFrames"
}

files["scripts/bench.lua"].globals = {
  "C_Timer", "CreateFrame", "GetBuildInfo", "GetGuildRosterInfo", "GetNumGuildMembers", "GetTime",
  "Mytikas", "MytikasDB"
}

files["tests/bigbook-replay.lua"].globals = {
  "BigBookDB", "C_ChatInfo", "C_Timer", "CreateFrame", "GetTime", "IsInGuild", "UnitName", "time"
}

files["tests/gear-privacy.lua"].globals = {
  "C_ChatInfo", "C_Timer", "GetServerTime", "GetTime", "GuildyDB", "IsInGuild", "UnitName",
  "geterrorhandler"
}

files["tests/raid-readiness.lua"].globals = {
  "C_ChatInfo", "C_ClassTalents", "C_Timer", "C_Traits", "GetBuildInfo", "GetInventoryItemID",
  "GetTime", "InCombatLockdown", "NotifyInspect", "SendAddonMessage", "SendChatMessage",
  "WOW_PROJECT_CAMELOT", "WOW_PROJECT_ID", "canaccesstable"
}

files["tests/rank-roster.lua"].globals = {
  "CreateFrame", "GetGuildRosterInfo", "GetNumGuildMembers", "Mytikas", "MytikasDB"
}

files["scripts/run-suite.lua"].globals = { "arg" }
