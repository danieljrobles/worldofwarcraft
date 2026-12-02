--[[
  Self-healing sparkline. One point per second, for the last minute.

  This is healing the player did. While solo, that is the healing that
  lands on them. The meter total is sampled the same way as DPS: the
  change since the last second, which is 0 once the fight is idle.
  During a fight the total is often secret, so the meter's own rate is
  shown until the total can be read again.

  This file never registers COMBAT_LOG_EVENT_UNFILTERED. Combat chat is
  only a fallback when the meter has no row, and only lines that say a
  spell healed you.
]]

local CHAT_EVENTS = {
	"CHAT_MSG_SPELL_SELF_BUFF",
	"CHAT_MSG_SPELL_PERIODIC_SELF_BUFFS",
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

local function HealFromChat(msg)
	if Secret(msg) or type(msg) ~= "string" then return nil end
	msg = msg:gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", "")
	local n = msg:match("[Hh]eals you for (%d+)")
	n = tonumber(n)
	if n and n > 0 then return n end
	return nil
end

local function SessionType()
	local e = Enum and Enum.DamageMeterSessionType
	return (e and e.Current) or 1
end

local function HealingKind()
	local e = Enum and Enum.DamageMeterType
	return (e and e.HealingDone) or 2
end

local function PlayerSource()
	local DM = C_DamageMeter
	if type(DM) ~= "table" or type(DM.GetCombatSessionFromType) ~= "function" then return nil end
	local ok, src = pcall(function()
		local session = DM.GetCombatSessionFromType(SessionType(), HealingKind())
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
	local healed = 0
	if total > lastTotal then healed = total - lastTotal end
	lastTotal = total
	return healed
end

local watch = CreateFrame("Frame")
watch:SetScript("OnEvent", function(_, _, msg)
	local amount = HealFromChat(msg)
	if amount then bucket = bucket + amount end
end)

for i = 1, #CHAT_EVENTS do
	pcall(watch.RegisterEvent, watch, CHAT_EVENTS[i])
end

Sparklines.Register({
	id = "heal",
	label = "Self",
	r = 0.45,
	g = 0.86,
	b = 0.95,
	Style = "bars", -- healing each second
	Poll = function(dt)
		local healed = MeterSample()
		if healed ~= nil then
			bucket = 0
			return healed
		end
		dt = dt or 1
		if dt <= 0 then dt = 1 end
		local healed = bucket
		bucket = 0
		return healed / dt
	end,
})
