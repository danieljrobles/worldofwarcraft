--[[
  BetterChatLog — captures system/chat spam and correlates
  "No player named 'X' is currently playing" with the addon that
  last whispered X (via SendChatMessage or SendAddonMessage).
]]

local ADDON = ...
local PREFIX = "|cff2f6f8f▌|r|cff8fd0f0 BetterChatLog|r|cff555555 · |r"

BetterChatLogDB = BetterChatLogDB or {}

local db
local recentWhispers = {} -- ring of { t, target, kind, prefix, addon, stack }
local MAX_RECENT = 80
local CORRELATE_WINDOW = 8 -- seconds after a whisper to attribute a not-found line
local MAX_LOG = 500

local notFoundPattern -- compiled from ERR_CHAT_PLAYER_NOT_FOUND_S when available

local function Print(msg)
	DEFAULT_CHAT_FRAME:AddMessage(PREFIX .. tostring(msg))
end

local function EnsureDB()
	if type(BetterChatLogDB) ~= "table" then
		BetterChatLogDB = {}
	end
	db = BetterChatLogDB
	-- One-shot: old builds were on by default and spammed chat.
	if db.quietDefault ~= true then
		db.enabled = false
		db.chatEcho = false
		db.quietDefault = true
	end
	-- Opt-in: off until /bcl on
	db.enabled = db.enabled == true
	db.chatEcho = db.chatEcho == true -- live "No player … likely Addon" lines in chat
	db.logSystem = db.logSystem ~= false
	db.logWhispers = db.logWhispers ~= false
	db.logAllChat = db.logAllChat == true
	db.entries = db.entries or {}
	db.stats = db.stats or { notFound = 0, attributed = 0, whispers = 0 }
end

local function NowStamp()
	return date("%Y-%m-%d %H:%M:%S")
end

local function NormalizeName(name)
	if not name or name == "" then return nil end
	name = name:gsub("^%s+", ""):gsub("%s+$", "")
	name = name:gsub('^["\']', ""):gsub('["\']$', "")
	-- drop realm for matching (SomeName-Realm -> SomeName)
	local bare = name:match("^([^%-]+)") or name
	return bare:lower(), name
end

local function AddonFromStack(stack)
	if not stack then return "unknown" end
	-- Prefer Interface\AddOns\<Name>\
	local addon = stack:match("[Ii]nterface\\[Aa]dd[Oo]ns\\([^\\/\n]+)")
	if addon then return addon end
	addon = stack:match("[Ii]nterface/[Aa]dd[Oo]ns/([^\\/\n]+)")
	if addon then return addon end
	-- Blizzard UI / secure path
	if stack:find("[Ff]rame[Xx][Mm][Ll]", 1, false) or stack:find("Blizzard_", 1, true) then
		return "Blizzard"
	end
	return "unknown"
end

local function PushRecent(entry)
	recentWhispers[#recentWhispers + 1] = entry
	while #recentWhispers > MAX_RECENT do
		table.remove(recentWhispers, 1)
	end
end

local function FindCulprit(playerBare)
	local now = GetTime()
	for i = #recentWhispers, 1, -1 do
		local w = recentWhispers[i]
		if now - w.t <= CORRELATE_WINDOW then
			local bare = NormalizeName(w.target)
			if bare and bare == playerBare then
				return w
			end
		end
	end
	return nil
end

local function TrimLog()
	local e = db.entries
	while #e > MAX_LOG do
		table.remove(e, 1)
	end
end

local function AddEntry(entry)
	entry.time = entry.time or NowStamp()
	entry.t = entry.t or GetTime()
	db.entries[#db.entries + 1] = entry
	TrimLog()
end

local function RecordWhisper(kind, target, prefix, textPreview)
	if not db or not db.enabled or not db.logWhispers then return end
	if not target or target == "" then return end

	local stack = debugstack(3, 12, 0) or debugstack(2, 12, 0) or ""
	local addon = AddonFromStack(stack)
	local bare, raw = NormalizeName(target)

	PushRecent({
		t = GetTime(),
		target = raw or target,
		bare = bare,
		kind = kind,
		prefix = prefix,
		addon = addon,
		stack = stack,
	})

	db.stats.whispers = (db.stats.whispers or 0) + 1
	AddEntry({
		type = "whisper",
		kind = kind,
		target = raw or target,
		prefix = prefix,
		addon = addon,
		preview = textPreview and textPreview:sub(1, 80) or nil,
	})
end

local function OnNotFound(text, playerRaw)
	local bare = NormalizeName(playerRaw)
	local culprit = bare and FindCulprit(bare) or nil

	db.stats.notFound = (db.stats.notFound or 0) + 1
	local entry = {
		type = "not_found",
		text = text,
		player = playerRaw,
	}

	if culprit then
		db.stats.attributed = (db.stats.attributed or 0) + 1
		entry.addon = culprit.addon
		entry.kind = culprit.kind
		entry.prefix = culprit.prefix
		entry.whisperAge = string.format("%.2fs", GetTime() - culprit.t)
		if db.chatEcho then
			Print(string.format(
				"No player |cffff6666%s|r — likely |cffffff00%s|r (%s%s)",
				tostring(playerRaw),
				tostring(culprit.addon),
				tostring(culprit.kind),
				culprit.prefix and ("/" .. culprit.prefix) or ""
			))
		end
	else
		entry.addon = "unattributed"
		if db.chatEcho then
			Print(string.format(
				"No player |cffff6666%s|r — no recent whisper matched (within %ds)",
				tostring(playerRaw),
				CORRELATE_WINDOW
			))
		end
	end

	AddEntry(entry)
end

local function BuildNotFoundPattern()
	local fmt = ERR_CHAT_PLAYER_NOT_FOUND_S
	if type(fmt) ~= "string" or fmt == "" then
		-- English Forever/Classic fallback
		notFoundPattern = "^No player named ['\"]?(.+?)['\"]? is currently playing%.?$"
		return
	end
	local escaped = fmt:gsub("([%(%)%.%%%+%-%*%?%[%]%^%$])", "%%%1")
	escaped = escaped:gsub("%%%%s", "(.+)")
	notFoundPattern = "^" .. escaped .. "$"
end

local function TryMatchNotFound(text)
	if not text or not notFoundPattern then return nil end
	local who = text:match(notFoundPattern)
	if who then return who end
	-- loose fallback for quote variants / locale quirks
	who = text:match("[Nn]o player named ['\"]?([^'\"]+)['\"]? is currently")
	return who
end

-- -----------------------------------------------------------------------------
-- Hooks
-- -----------------------------------------------------------------------------

local hooked = false

local function HookSends()
	if hooked then return end
	hooked = true

	hooksecurefunc("SendChatMessage", function(msg, chatType, _lang, target)
		if type(chatType) == "string" and chatType:upper() == "WHISPER" then
			RecordWhisper("chat", target, nil, msg)
		end
	end)

	if C_ChatInfo and C_ChatInfo.SendAddonMessage then
		hooksecurefunc(C_ChatInfo, "SendAddonMessage", function(prefix, message, chatType, target)
			if type(chatType) == "string" and chatType:upper() == "WHISPER" then
				RecordWhisper("addon", target, prefix, message)
			end
		end)
	elseif SendAddonMessage then
		hooksecurefunc("SendAddonMessage", function(prefix, message, chatType, target)
			if type(chatType) == "string" and chatType:upper() == "WHISPER" then
				RecordWhisper("addon", target, prefix, message)
			end
		end)
	end
end

-- -----------------------------------------------------------------------------
-- Events
-- -----------------------------------------------------------------------------

local frame = CreateFrame("Frame")
frame:RegisterEvent("ADDON_LOADED")
frame:RegisterEvent("PLAYER_LOGIN")
frame:RegisterEvent("CHAT_MSG_SYSTEM")
frame:RegisterEvent("CHAT_MSG_WHISPER")
frame:RegisterEvent("CHAT_MSG_WHISPER_INFORM")
frame:RegisterEvent("CHAT_MSG_CHANNEL")
frame:RegisterEvent("CHAT_MSG_SAY")
frame:RegisterEvent("CHAT_MSG_YELL")
frame:RegisterEvent("CHAT_MSG_GUILD")
frame:RegisterEvent("CHAT_MSG_PARTY")
frame:RegisterEvent("CHAT_MSG_PARTY_LEADER")
frame:RegisterEvent("CHAT_MSG_RAID")
frame:RegisterEvent("CHAT_MSG_RAID_LEADER")
frame:RegisterEvent("CHAT_MSG_INSTANCE_CHAT")

frame:SetScript("OnEvent", function(_, event, ...)
	if event == "ADDON_LOADED" then
		local name = ...
		if name ~= ADDON then return end
		EnsureDB()
		BuildNotFoundPattern()
		HookSends()
		return
	end

	if event == "PLAYER_LOGIN" then
		EnsureDB()
		BuildNotFoundPattern()
		HookSends()
		-- Stay quiet when disabled (default).
		if db.enabled then
			Print(string.format(
				"ready — /bcl help  |  not-found %d (attributed %d)  |  whispers tracked %d",
				db.stats.notFound or 0,
				db.stats.attributed or 0,
				db.stats.whispers or 0
			))
		end
		return
	end

	if not db or not db.enabled then return end

	if event == "CHAT_MSG_SYSTEM" then
		local text = ...
		if not db.logSystem then return end
		local who = TryMatchNotFound(text)
		if who then
			OnNotFound(text, who)
		else
			AddEntry({ type = "system", text = text })
		end
		return
	end

	if db.logAllChat then
		local text, sender = ...
		AddEntry({
			type = "chat",
			channel = event:gsub("^CHAT_MSG_", ""),
			sender = sender,
			text = text and text:sub(1, 200) or nil,
		})
	end
end)

-- -----------------------------------------------------------------------------
-- Slash commands
-- -----------------------------------------------------------------------------

local function CountByAddon()
	local counts = {}
	for _, e in ipairs(db.entries) do
		if e.type == "not_found" then
			local a = e.addon or "unattributed"
			counts[a] = (counts[a] or 0) + 1
		end
	end
	return counts
end

local function CmdHelp()
	Print("/bcl status  — counters and settings")
	Print("/bcl last [n] — print last n not-found lines (default 10)")
	Print("/bcl top — which addons caused the most not-found spam")
	Print("/bcl dump — print a compact dump (also saved in SavedVariables)")
	Print("/bcl clear — wipe the log")
	Print("/bcl on|off — enable/disable logging (off by default)")
	Print("/bcl echo on|off — print live not-found attribution in chat (off by default)")
	Print("/bcl all on|off — also log normal chat (off by default)")
	Print("Saved to: WTF\\Account\\...\\SavedVariables\\BetterChatLog.lua")
end

local function CmdStatus()
	EnsureDB()
	Print(string.format(
		"enabled=%s  echo=%s  system=%s  whispers=%s  allChat=%s",
		tostring(db.enabled),
		tostring(db.chatEcho),
		tostring(db.logSystem),
		tostring(db.logWhispers),
		tostring(db.logAllChat)
	))
	Print(string.format(
		"entries=%d  not-found=%d  attributed=%d  whispers=%d",
		#db.entries,
		db.stats.notFound or 0,
		db.stats.attributed or 0,
		db.stats.whispers or 0
	))
end

local function CmdLast(n)
	EnsureDB()
	n = tonumber(n) or 10
	local shown = 0
	for i = #db.entries, 1, -1 do
		local e = db.entries[i]
		if e.type == "not_found" then
			shown = shown + 1
			Print(string.format(
				"%s | %s | addon=%s | %s%s",
				e.time or "?",
				e.player or "?",
				e.addon or "?",
				e.kind or "",
				e.prefix and ("/" .. e.prefix) or ""
			))
			if shown >= n then break end
		end
	end
	if shown == 0 then
		Print("no not-found entries yet — leave logging on while the spam happens")
	end
end

local function CmdTop()
	EnsureDB()
	local counts = CountByAddon()
	local list = {}
	for addon, c in pairs(counts) do
		list[#list + 1] = { addon = addon, count = c }
	end
	table.sort(list, function(a, b) return a.count > b.count end)
	if #list == 0 then
		Print("no not-found entries yet")
		return
	end
	Print("not-found by culprit addon:")
	for i, row in ipairs(list) do
		if i > 15 then break end
		Print(string.format("  %3d  %s", row.count, row.addon))
	end
end

local function CmdDump()
	EnsureDB()
	CmdStatus()
	CmdTop()
	Print("--- last 20 not-found ---")
	CmdLast(20)
	Print("Full log is in SavedVariables (logout or /reload to flush to disk).")
end

local function CmdClear()
	EnsureDB()
	db.entries = {}
	db.stats = { notFound = 0, attributed = 0, whispers = 0 }
	wipe(recentWhispers)
	Print("log cleared")
end

SLASH_BETTERCHATLOG1 = "/bcl"
SLASH_BETTERCHATLOG2 = "/betterchatlog"
SlashCmdList.BETTERCHATLOG = function(msg)
	EnsureDB()
	msg = (msg or ""):gsub("^%s+", ""):gsub("%s+$", "")
	local cmd, rest = msg:match("^(%S+)%s*(.*)$")
	cmd = cmd and cmd:lower() or "help"

	if cmd == "help" or cmd == "?" then
		CmdHelp()
	elseif cmd == "status" then
		CmdStatus()
	elseif cmd == "last" then
		CmdLast(rest)
	elseif cmd == "top" then
		CmdTop()
	elseif cmd == "dump" then
		CmdDump()
	elseif cmd == "clear" then
		CmdClear()
	elseif cmd == "on" then
		db.enabled = true
		Print("logging on (silent unless /bcl echo on)")
	elseif cmd == "off" then
		db.enabled = false
		Print("logging off")
	elseif cmd == "echo" then
		local sub = (rest or ""):lower()
		if sub == "on" then
			db.chatEcho = true
			Print("chat echo on — not-found lines print live")
		elseif sub == "off" then
			db.chatEcho = false
			Print("chat echo off")
		else
			Print("usage: /bcl echo on|off")
		end
	elseif cmd == "all" then
		local sub = (rest or ""):lower()
		if sub == "on" then
			db.logAllChat = true
			Print("logging all chat channels")
		elseif sub == "off" then
			db.logAllChat = false
			Print("not logging normal chat (system + whisper probes only)")
		else
			Print("usage: /bcl all on|off")
		end
	else
		Print("unknown command — /bcl help")
	end
end
