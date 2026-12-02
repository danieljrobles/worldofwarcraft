--[[
  Damage-taken sparkline. One point per second, for the last minute.

  This is damage that landed on the player. The meter total is sampled
  the same way as DPS: the change since the last second, which is 0 once
  the fight is idle. During a fight the total is often secret, so the
  meter's own rate is shown until the total can be read again.

  This file never registers COMBAT_LOG_EVENT_UNFILTERED. Combat chat is
  only a fallback when the meter has no row, and only lines that say
  something hit you.
]]

local CHAT_EVENTS = {
	"CHAT_MSG_COMBAT_CREATURE_VS_SELF_HITS",
	"CHAT_MSG_COMBAT_HOSTILEPLAYER_HITS",
	"CHAT_MSG_SPELL_CREATURE_VS_SELF_DAMAGE",
	"CHAT_MSG_SPELL_HOSTILEPLAYER_DAMAGE",
	"CHAT_MSG_SPELL_PERIODIC_SELF_DAMAGE",
	"CHAT_MSG_ENVIRONMENTAL_DAMAGE",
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

local function TakenFromChat(msg)
	if Secret(msg) or type(msg) ~= "string" then return nil end
	msg = msg:gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", "")
	local n = msg:match("[Yy]ou for (%d+)")
		or msg:match("[Yy]ou suffer (%d+)")
		or msg:match("[Hh]its you for (%d+)")
		or msg:match("[Cc]rits you for (%d+)")
	n = tonumber(n)
	if n and n > 0 then return n end
	return nil
end

local function SessionType()
	local e = Enum and Enum.DamageMeterSessionType
	return (e and e.Current) or 1
end

local function TakenKind()
	local e = Enum and Enum.DamageMeterType
	return (e and e.DamageTaken) or 7
end

local function PlayerSource()
	local DM = C_DamageMeter
	if type(DM) ~= "table" or type(DM.GetCombatSessionFromType) ~= "function" then return nil end
	local ok, src = pcall(function()
		local session = DM.GetCombatSessionFromType(SessionType(), TakenKind())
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

local function MeterSample()
	local src = PlayerSource()
	if not src then return nil end
	local total = src.totalAmount
	if Secret(total) then
		totalWasSecret = true
		local rate = src.amountPerSecond
		if rate ~= nil then return rate end
		return nil
	end
	if type(total) ~= "number" then return 0 end
	if totalWasSecret or type(lastTotal) ~= "number" then
		totalWasSecret = false
		lastTotal = total
		return 0
	end
	local taken = 0
	if total > lastTotal then taken = total - lastTotal end
	lastTotal = total
	return taken
end

local watch = CreateFrame("Frame")
watch:SetScript("OnEvent", function(_, _, msg)
	local amount = TakenFromChat(msg)
	if amount then bucket = bucket + amount end
end)

for i = 1, #CHAT_EVENTS do
	pcall(watch.RegisterEvent, watch, CHAT_EVENTS[i])
end

Sparklines.Register({
	id = "taken",
	label = "Taken",
	r = 0.95,
	g = 0.48,
	b = 0.42,
	Style = "bars", -- damage taken each second
	Poll = function(dt)
		local taken = MeterSample()
		if taken ~= nil then
			bucket = 0
			return taken
		end
		dt = dt or 1
		if dt <= 0 then dt = 1 end
		local taken = bucket
		bucket = 0
		return taken / dt
	end,
})
