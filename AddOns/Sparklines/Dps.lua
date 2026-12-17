--[[
  DPS sparkline. One point per second, for the last minute.

  Forever hides combat-log numbers during a fight, and registering
  COMBAT_LOG_EVENT_UNFILTERED is what raises the Blizzard-only dialog.
  This file never touches that event.

  The Combat Log line is the hit. "damaged Silvermane Wolf 182 Shadow"
  counts as 182. Overkill in parentheses is not added. The meter is used
  only for a second with no parsed line.
]]

local CHAT_EVENTS = {
	"CHAT_MSG_COMBAT_SELF_HITS",
	"CHAT_MSG_SPELL_SELF_DAMAGE",
	"CHAT_MSG_SPELL_PERIODIC_SELF_DAMAGE",
	"CHAT_MSG_COMBAT_PET_HITS",
	"CHAT_MSG_SPELL_PET_DAMAGE",
	"CHAT_MSG_SPELL_PERIODIC_PET_DAMAGE",
}

local bucket = 0
local lastTotal
local totalWasSecret = false

local function Secret(v)
	if Sparklines and Sparklines.Secret then return Sparklines.Secret(v) end
	return false
end

local function SecretTable(t)
	if type(t) ~= "table" then return true end
	if type(issecrettable) ~= "function" then return false end
	local ok, secret = pcall(issecrettable, t)
	return ok and secret == true
end

local function DamageFromChat(msg)
	if Secret(msg) or type(msg) ~= "string" then return nil end
	msg = msg:gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", "")
	local n = msg:match("[Dd]amaged%s+.-%s+(%d+)")
		or msg:match("[Ff]or (%d+)")
		or msg:match("[Ss]uffers (%d+)")
		or msg:match(" (%d+) damage")
	n = tonumber(n)
	if n and n > 0 then return n end
	return nil
end

local function SessionType()
	local e = Enum and Enum.DamageMeterSessionType
	return (e and e.Current) or 1
end

local function DamageKind()
	local e = Enum and Enum.DamageMeterType
	return (e and e.DamageDone) or 0
end

-- The local player's damage-meter row, or nil.
local function PlayerSource()
	local DM = C_DamageMeter
	if type(DM) ~= "table" or type(DM.GetCombatSessionFromType) ~= "function" then return nil end
	local ok, src = pcall(function()
		local session = DM.GetCombatSessionFromType(SessionType(), DamageKind())
		if SecretTable(session) then return nil end
		local sources = session.combatSources
		if SecretTable(sources) then return nil end
		local n = #sources
		if Secret(n) or type(n) ~= "number" then return nil end
		for i = 1, n do
			local row = sources[i]
			if type(row) == "table" then
				local mine = row.isLocalPlayer
				if not Secret(mine) and mine == true then return row end
			end
		end
		return nil
	end)
	if not ok then return nil end
	return src
end

-- Damage dealt since the last sample. A stuck fight average is not damage.
-- Nil only when the meter has no player row.
local function MeterSample()
	local src = PlayerSource()
	if not src then return nil end
	local total = src.totalAmount
	if Secret(total) then
		totalWasSecret = true
		local rate = src.amountPerSecond
		if rate ~= nil then return rate, true end
		return nil, false
	end
	if type(total) ~= "number" then return nil, false end
	-- First readable total after a hidden fight is the whole fight, not this second.
	if totalWasSecret or type(lastTotal) ~= "number" then
		totalWasSecret = false
		lastTotal = total
		return 0, false
	end
	local dealt = 0
	if total > lastTotal then dealt = total - lastTotal end
	lastTotal = total
	return dealt, false
end

local watch = CreateFrame("Frame")
watch:SetScript("OnEvent", function(_, _, msg)
	local amount = DamageFromChat(msg)
	if amount then bucket = bucket + amount end
end)

for i = 1, #CHAT_EVENTS do
	pcall(watch.RegisterEvent, watch, CHAT_EVENTS[i])
end

Sparklines.Register({
	id = "dps",
	label = "DPS",
	r = 0.55,
	g = 0.95,
	b = 0.72,
	Style = "bars", -- damage dealt each second
	Readout = "now",
	Poll = function(dt)
		dt = dt or 1
		if dt <= 0 then dt = 1 end
		local fromChat = bucket
		bucket = 0
		-- A readable meter total is the whole second. Chat is only the fallback
		-- when that row is missing, so the same hit is not added again next tick.
		local dealt, isRate = MeterSample()
		if isRate then return dealt end
		if dealt ~= nil then return dealt / dt end
		if fromChat > 0 then return fromChat / dt end
		return 0
	end,
})
