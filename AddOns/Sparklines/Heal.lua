--[[
  Self-healing sparkline. One point per second, for the last minute.

  This is healing the player did. While solo, that is the healing that
  lands on them. The meter total is sampled the same way as DPS: the
  change since the last second, which is 0 once the fight is idle.
  The Combat Log line is the heal. "healed You 25 Physical" counts as 25.
  The meter is used only for a second with no parsed line.

  This file never registers COMBAT_LOG_EVENT_UNFILTERED.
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
	local n = msg:match("[Hh]ealed%s+[Yy]ou%s+(%d+)")
		or msg:match("[Hh]eals you for (%d+)")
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
		if rate ~= nil then return rate, true end
		return nil, false
	end
	if type(total) ~= "number" then return nil, false end
	if totalWasSecret or type(lastTotal) ~= "number" then
		totalWasSecret = false
		lastTotal = total
		return 0, false
	end
	local healed = 0
	if total > lastTotal then healed = total - lastTotal end
	lastTotal = total
	return healed, false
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
	Readout = "now",
	Poll = function(dt)
		dt = dt or 1
		if dt <= 0 then dt = 1 end
		local fromChat = bucket
		bucket = 0
		local healed, isRate = MeterSample()
		if isRate then return healed end
		if healed ~= nil then return healed / dt end
		if fromChat > 0 then return fromChat / dt end
		return 0
	end,
})
