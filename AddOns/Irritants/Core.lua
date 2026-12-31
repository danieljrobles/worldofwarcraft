--[[
  Irritants — personal list of annoying players.
  Marks their chat lines and shows a note on name mouseover.
  /irritants or /irk
]]

local PREFIX = "|cff6b3a3a▌|r|cffff9a8a Irritants|r|cff555555 · |r"
local MARK = "|cffff6a6a※|r"

IrritantsDB = IrritantsDB or {}

local db

local CHAT_EVENTS = {
	"CHAT_MSG_SAY",
	"CHAT_MSG_YELL",
	"CHAT_MSG_EMOTE",
	"CHAT_MSG_TEXT_EMOTE",
	"CHAT_MSG_PARTY",
	"CHAT_MSG_PARTY_LEADER",
	"CHAT_MSG_RAID",
	"CHAT_MSG_RAID_LEADER",
	"CHAT_MSG_RAID_WARNING",
	"CHAT_MSG_INSTANCE_CHAT",
	"CHAT_MSG_INSTANCE_CHAT_LEADER",
	"CHAT_MSG_GUILD",
	"CHAT_MSG_OFFICER",
	"CHAT_MSG_WHISPER",
	"CHAT_MSG_BN_WHISPER",
	"CHAT_MSG_CHANNEL",
}

local function Print(msg)
	DEFAULT_CHAT_FRAME:AddMessage(PREFIX .. tostring(msg))
end

local function EnsureDB()
	if type(IrritantsDB) ~= "table" then
		IrritantsDB = {}
	end
	db = IrritantsDB
	if type(db.list) ~= "table" then
		db.list = {}
	end
	db.markChat = db.markChat ~= false
	db.tooltip = db.tooltip ~= false
end

--- Bare name lowercased for keys; display keeps original casing when possible.
local function Normalize(name)
	if type(name) ~= "string" then return nil, nil end
	name = name:gsub("^%s+", ""):gsub("%s+$", "")
	name = name:gsub('^["\']', ""):gsub('["\']$', "")
	if name == "" then return nil, nil end
	-- Strip realm / BNet leftovers for matching.
	local bare = name:match("^([^%-]+)") or name
	bare = bare:gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", "")
	bare = bare:gsub("|H.-|h%[(.-)%]|h", "%1")
	bare = bare:gsub("^%s+", ""):gsub("%s+$", "")
	if bare == "" then return nil, nil end
	return bare:lower(), bare
end

local function GetEntry(name)
	local key = Normalize(name)
	if not key then return nil, nil end
	return db.list[key], key
end

local function Count()
	local n = 0
	for _ in pairs(db.list) do
		n = n + 1
	end
	return n
end

local function SortedKeys()
	local keys = {}
	for k in pairs(db.list) do
		keys[#keys + 1] = k
	end
	table.sort(keys)
	return keys
end

local function Add(name, note)
	local key, display = Normalize(name)
	if not key then
		Print("need a name — |cffffffff/irk add Name [note]|r")
		return
	end
	local existing = db.list[key]
	if existing then
		if note and note ~= "" then
			existing.note = note
			Print(string.format("updated |cffff9a8a%s|r — %s", existing.name or display, note))
		else
			Print(string.format("|cffff9a8a%s|r is already listed", existing.name or display))
		end
		return
	end
	db.list[key] = {
		name = display,
		note = (note and note ~= "") and note or nil,
		added = time and time() or 0,
	}
	local suffix = note and note ~= "" and (" — " .. note) or ""
	Print(string.format("added |cffff9a8a%s|r%s  (|cffffffff%d|r on list)", display, suffix, Count()))
end

local function Remove(name)
	local entry, key = GetEntry(name)
	if not entry then
		Print(string.format("|cffffffff%s|r is not on the list", tostring(name)))
		return
	end
	local shown = entry.name or key
	db.list[key] = nil
	Print(string.format("removed |cffff9a8a%s|r  (|cffffffff%d|r left)", shown, Count()))
end

local function ListAll()
	local keys = SortedKeys()
	local n = #keys
	if n == 0 then
		Print("list is empty — |cffffffff/irk add Name [note]|r")
		return
	end
	Print(string.format("|cffffffff%d|r irritant%s:", n, n == 1 and "" or "s"))
	for i = 1, n do
		local e = db.list[keys[i]]
		local note = e.note and (" |cff9aa0a6— " .. e.note .. "|r") or ""
		Print(string.format("  %s |cffff9a8a%s|r%s", MARK, e.name or keys[i], note))
	end
end

local function IsSecret(value)
	if value == nil or type(issecretvalue) ~= "function" then return false end
	local ok, secret = pcall(issecretvalue, value)
	return ok and secret == true
end

local function SenderFromArgs(arg2, arg5)
	-- arg2 = speaker name on most chat events; arg5 sometimes carries channel speaker variants.
	return Normalize(arg2) and arg2 or arg5
end

local function FilterChat(_, _event, msg, author, ...)
	if not db or not db.markChat then return false end
	if type(msg) ~= "string" then return false end
	if msg:find(MARK, 1, true) then return false end
	local entry = GetEntry(author)
	if not entry then return false end
	local note = entry.note and (" |cff9aa0a6(" .. entry.note .. ")|r") or ""
	return false, MARK .. " " .. msg .. note, author, ...
end

local function AddNote(tip)
	if tip ~= GameTooltip or not db or not db.tooltip or not tip.GetUnit then return end
	local ok, _, unit = pcall(tip.GetUnit, tip)
	if not ok or not unit or IsSecret(unit) or not UnitIsPlayer then return end
	local isPlayer = UnitIsPlayer(unit)
	if IsSecret(isPlayer) or not isPlayer then return end
	local name = UnitName and UnitName(unit)
	if IsSecret(name) then return end
	local entry = GetEntry(name)
	if not entry then return end
	local line = "|cffff6a6airritant|r"
	if entry.note and entry.note ~= "" then
		line = line .. " |cff9aa0a6— " .. entry.note .. "|r"
	end
	tip:AddLine(line)
	tip:Show()
end

-- This client has no OnTooltipSetUnit script. Unit tooltips come through TooltipDataProcessor.
local tooltipHooked = false
local function HookTooltip()
	if tooltipHooked or not GameTooltip then return end
	if TooltipDataProcessor and TooltipDataProcessor.AddTooltipPostCall and Enum and Enum.TooltipDataType then
		tooltipHooked = true
		TooltipDataProcessor.AddTooltipPostCall(Enum.TooltipDataType.Unit, AddNote)
	elseif GameTooltip.HasScript and GameTooltip:HasScript("OnTooltipSetUnit") then
		tooltipHooked = true
		GameTooltip:HookScript("OnTooltipSetUnit", AddNote)
	end
end

local function Usage()
	Print("commands:")
	Print("  |cffffffff/irk add Name [note]|r")
	Print("  |cffffffff/irk remove Name|r")
	Print("  |cffffffff/irk list|r")
	Print("  |cffffffff/irk note Name text|r")
	Print("  |cffffffff/irk chat on|off|r  — mark their chat lines")
	Print("  |cffffffff/irk tip on|off|r   — mouseover note")
end

local function Slash(msg)
	EnsureDB()
	msg = tostring(msg or ""):gsub("^%s+", ""):gsub("%s+$", "")
	if msg == "" or msg:lower() == "help" then
		Usage()
		return
	end

	local cmd, rest = msg:match("^(%S+)%s*(.-)$")
	cmd = cmd and cmd:lower() or ""
	rest = rest or ""

	if cmd == "add" or cmd == "a" then
		local name, note = rest:match("^(%S+)%s*(.-)$")
		Add(name, note ~= "" and note or nil)
		return
	end
	if cmd == "remove" or cmd == "rm" or cmd == "del" or cmd == "delete" then
		local name = rest:match("^(%S+)")
		Remove(name)
		return
	end
	if cmd == "list" or cmd == "ls" then
		ListAll()
		return
	end
	if cmd == "note" then
		local name, note = rest:match("^(%S+)%s*(.-)$")
		local entry = GetEntry(name)
		if not entry then
			Add(name, note ~= "" and note or nil)
			return
		end
		if not note or note == "" then
			Print(string.format("|cffff9a8a%s|r — %s", entry.name, entry.note or "|cff9aa0a6(no note)|r"))
			return
		end
		entry.note = note
		Print(string.format("note set on |cffff9a8a%s|r — %s", entry.name, note))
		return
	end
	if cmd == "chat" then
		local on = rest:lower()
		if on == "on" or on == "1" or on == "true" then
			db.markChat = true
		elseif on == "off" or on == "0" or on == "false" then
			db.markChat = false
		else
			db.markChat = not db.markChat
		end
		Print("chat marks " .. (db.markChat and "|cff55ff55on|r" or "|cffaaaaaaoff|r"))
		return
	end
	if cmd == "tip" or cmd == "tooltip" then
		local on = rest:lower()
		if on == "on" or on == "1" or on == "true" then
			db.tooltip = true
		elseif on == "off" or on == "0" or on == "false" then
			db.tooltip = false
		else
			db.tooltip = not db.tooltip
		end
		Print("mouseover tip " .. (db.tooltip and "|cff55ff55on|r" or "|cffaaaaaaoff|r"))
		return
	end

	-- Bare name shortcut: /irk SomeName [note]
	Add(cmd, rest ~= "" and rest or nil)
end

local function RegisterFilters()
	if not ChatFrame_AddMessageEventFilter then return end
	for i = 1, #CHAT_EVENTS do
		ChatFrame_AddMessageEventFilter(CHAT_EVENTS[i], FilterChat)
	end
end

local boot = CreateFrame("Frame")
boot:RegisterEvent("ADDON_LOADED")
boot:RegisterEvent("PLAYER_LOGIN")
boot:SetScript("OnEvent", function(_, event, name)
	if event == "ADDON_LOADED" and name == "Irritants" then
		EnsureDB()
		return
	end
	if event == "PLAYER_LOGIN" then
		EnsureDB()
		RegisterFilters()
		HookTooltip()
	end
end)

SLASH_IRRITANTS1 = "/irritants"
SLASH_IRRITANTS2 = "/irk"
SlashCmdList.IRRITANTS = Slash
