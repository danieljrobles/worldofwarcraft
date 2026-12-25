-- XP Bar: stats on the experience bar.
-- Progress, rested, last gain, rate, and time to level. Hover for the full list.

XpBarDB = XpBarDB or {}

local db
local strip
local tipOwner
local lastXP, lastMax, lastLevel
local lastGain = 0
local sessionXP = 0
local sessionStart
local gains = {}
local gainSum = 0
local bucket = 0
local WINDOW = 300

for i = 1, WINDOW do gains[i] = 0 end

local function Secret(v)
	if v == nil or type(issecretvalue) ~= "function" then return false end
	local ok, secret = pcall(issecretvalue, v)
	return ok and secret == true
end

local function Num(v)
	if Secret(v) then return nil end
	return tonumber(v)
end

local function CallNum(fn, ...)
	if type(fn) ~= "function" then return nil end
	local ok, value = pcall(fn, ...)
	if not ok then return nil end
	return Num(value)
end

local function Comma(n)
	n = math.floor((tonumber(n) or 0) + 0.5)
	local sign = n < 0 and "-" or ""
	local text = tostring(math.abs(n))
	local out = text:reverse():gsub("(%d%d%d)", "%1,"):reverse():gsub("^,", "")
	return sign .. out
end

local function Short(n)
	n = tonumber(n) or 0
	if n >= 1000000 then return string.format("%.2fM", n / 1000000) end
	if n >= 10000 then return string.format("%.1fk", n / 1000) end
	if n >= 1000 then return string.format("%.2fk", n / 1000) end
	return Comma(n)
end

local function Clock(seconds)
	seconds = math.max(0, math.floor(tonumber(seconds) or 0))
	local h = math.floor(seconds / 3600)
	local m = math.floor((seconds % 3600) / 60)
	if h > 0 then return string.format("%dh %dm", h, m) end
	if m > 0 then return string.format("%dm", m) end
	return string.format("%ds", seconds)
end

local function EnsureDB()
	if type(XpBarDB) ~= "table" then XpBarDB = {} end
	db = XpBarDB
	if db.shown == nil then db.shown = true end
end

local function ReadXP()
	local xp = CallNum(UnitXP, "player")
	local max = CallNum(UnitXPMax, "player")
	local level = CallNum(UnitLevel, "player")
	local rested = CallNum(GetXPExhaustion) or 0
	return xp, max, level, rested
end

local function NoteGain()
	local xp, max, level = ReadXP()
	if not xp or not max or not level then return end
	if not lastXP then
		lastXP, lastMax, lastLevel = xp, max, level
		sessionStart = sessionStart or (GetTime and GetTime()) or 0
		return
	end
	local gained = 0
	if level > lastLevel or xp < lastXP then
		gained = math.max(0, (lastMax or 0) - lastXP) + xp
	elseif xp > lastXP then
		gained = xp - lastXP
	end
	if gained > 0 then
		lastGain = gained
		sessionXP = sessionXP + gained
		bucket = bucket + gained
	end
	lastXP, lastMax, lastLevel = xp, max, level
end

local function PushSecond()
	NoteGain()
	local oldest = gains[1] or 0
	table.remove(gains, 1)
	gains[#gains + 1] = bucket
	gainSum = math.max(0, gainSum - oldest + bucket)
	bucket = 0
end

local function RecentRate()
	local elapsed = WINDOW
	if sessionStart and GetTime then
		elapsed = math.min(WINDOW, math.max(1, GetTime() - sessionStart))
	end
	return ((gainSum + bucket) / elapsed) * 3600
end

local function SessionRate()
	if not sessionStart or not GetTime then return 0 end
	local elapsed = math.max(1, GetTime() - sessionStart)
	return (sessionXP / elapsed) * 3600
end

local function ReadyQuestXP()
	if not C_QuestLog or type(C_QuestLog.GetNumQuestLogEntries) ~= "function" then return nil end
	if type(GetQuestLogRewardXP) ~= "function" and not (C_QuestLog.GetQuestLogRewardXP) then return nil end
	local ok, count = pcall(C_QuestLog.GetNumQuestLogEntries)
	count = ok and Num(count) or nil
	if not count then return nil end
	local total = 0
	local money = CallNum(GetMoney) or 0
	for index = 1, count do
		local infoOk, info = pcall(C_QuestLog.GetInfo, index)
		if infoOk and type(info) == "table" and not info.isHeader and not Secret(info.questID) then
			local questID = Num(info.questID)
			if questID then
				local complete = false
				if C_QuestLog.IsComplete then
					local cOk, done = pcall(C_QuestLog.IsComplete, questID)
					complete = cOk and done and not Secret(done)
				end
				if not complete and C_QuestLog.GetNumQuestObjectives then
					local nOk, objectives = pcall(C_QuestLog.GetNumQuestObjectives, questID)
					objectives = nOk and Num(objectives) or nil
					local need = 0
					if C_QuestLog.GetRequiredMoney then
						local mOk, required = pcall(C_QuestLog.GetRequiredMoney, questID)
						need = mOk and Num(required) or 0
					end
					complete = objectives == 0 and money >= need and not info.startEvent
				end
				local failed = false
				if C_QuestLog.IsFailed then
					local fOk, isFailed = pcall(C_QuestLog.IsFailed, questID)
					failed = fOk and isFailed and not Secret(isFailed)
				end
				if complete and not failed and not info.isTask then
					local reward
					if C_QuestLog.GetQuestLogRewardXP then
						local rOk, value = pcall(C_QuestLog.GetQuestLogRewardXP, questID)
						reward = rOk and Num(value) or nil
					end
					if not reward then
						local rOk, value = pcall(GetQuestLogRewardXP, questID)
						reward = rOk and Num(value) or nil
					end
					if reward and reward > 0 then total = total + reward end
				end
			end
		end
	end
	return total
end

local function FindXpBar()
	local managers = { _G.BT4StatusTrackingBarManager, _G.StatusTrackingBarManager }
	local expIndex = StatusTrackingBarInfo and StatusTrackingBarInfo.BarsEnum and StatusTrackingBarInfo.BarsEnum.Experience
	for m = 1, #managers do
		local manager = managers[m]
		local containers = manager and manager.barContainers
		if type(containers) == "table" then
			for i = 1, #containers do
				local container = containers[i]
				local bars = container and container.bars
				local bar = expIndex and bars and bars[expIndex]
				if bar and bar.IsShown then
					local ok, shown = pcall(bar.IsShown, bar)
					if ok and shown and not Secret(shown) then return bar end
				end
			end
		end
	end
	local classic = _G.MainMenuExpBar or _G.ExpBar
	if classic and classic.IsShown then
		local ok, shown = pcall(classic.IsShown, classic)
		if ok and shown and not Secret(shown) then return classic end
	end
end

local function Stats()
	local xp, max, level, rested = ReadXP()
	if not xp or not max or not level or max <= 0 then return nil end
	local remain = math.max(0, max - xp)
	local pct = (xp / max) * 100
	local recent = RecentRate()
	local session = SessionRate()
	local rate = recent > 0 and recent or session
	local ttl = rate > 0 and (remain / rate) * 3600 or nil
	local quest = ReadyQuestXP()
	return {
		xp = xp,
		max = max,
		level = level,
		rested = rested or 0,
		remain = remain,
		pct = pct,
		recent = recent,
		session = session,
		rate = rate,
		ttl = ttl,
		quest = quest,
		last = lastGain,
		sessionXP = sessionXP,
		sessionTime = sessionStart and GetTime and (GetTime() - sessionStart) or 0,
	}
end

local function StripText(s)
	local parts = {
		"Lv " .. tostring(s.level),
		Comma(s.xp) .. " / " .. Comma(s.max),
		string.format("%.1f%%", s.pct),
		Comma(s.remain) .. " left",
	}
	if s.rested > 0 then
		parts[#parts + 1] = "rested " .. Short(s.rested)
	end
	if s.last > 0 then
		parts[#parts + 1] = "+" .. Comma(s.last)
	end
	if s.rate > 0 then
		parts[#parts + 1] = Short(s.rate) .. "/h"
	end
	if s.ttl then
		parts[#parts + 1] = Clock(s.ttl)
	end
	if s.quest and s.quest > 0 then
		parts[#parts + 1] = "quests " .. Short(s.quest)
	end
	return table.concat(parts, "   ")
end

local function FillTip(s)
	GameTooltip:SetText("Experience", 0.55, 0.82, 1)
	GameTooltip:AddDoubleLine("Level", tostring(s.level), 0.8, 0.8, 0.8, 1, 1, 1)
	GameTooltip:AddDoubleLine("Experience", Comma(s.xp) .. " / " .. Comma(s.max), 0.8, 0.8, 0.8, 1, 1, 1)
	GameTooltip:AddDoubleLine("Percent", string.format("%.2f%%", s.pct), 0.8, 0.8, 0.8, 1, 1, 1)
	GameTooltip:AddDoubleLine("To level", Comma(s.remain), 0.8, 0.8, 0.8, 1, 1, 1)
	GameTooltip:AddDoubleLine("Rested", Comma(s.rested) .. string.format("  %.1f%%", s.max > 0 and (s.rested / s.max) * 100 or 0), 0.8, 0.8, 0.8, 0.7, 0.55, 1)
	GameTooltip:AddDoubleLine("Last gain", Comma(s.last), 0.8, 0.8, 0.8, 1, 1, 1)
	GameTooltip:AddDoubleLine("Session", Comma(s.sessionXP) .. "   " .. Clock(s.sessionTime), 0.8, 0.8, 0.8, 1, 1, 1)
	GameTooltip:AddDoubleLine("Session rate", Short(s.session) .. "/h", 0.8, 0.8, 0.8, 1, 1, 1)
	GameTooltip:AddDoubleLine("Recent rate", Short(s.recent) .. "/h", 0.8, 0.8, 0.8, 1, 1, 1)
	GameTooltip:AddDoubleLine("Time to level", s.ttl and Clock(s.ttl) or "--", 0.8, 0.8, 0.8, 1, 1, 1)
	if s.quest then
		GameTooltip:AddDoubleLine("Ready quests", Comma(s.quest), 0.8, 0.8, 0.8, 1, 0.82, 0.2)
		if s.quest > 0 then
			local after = s.xp + s.quest
			GameTooltip:AddDoubleLine("After turn-in", after >= s.max and "level up" or (Comma(after) .. " / " .. Comma(s.max)), 0.8, 0.8, 0.8, 1, 1, 1)
		end
	end
	GameTooltip:Show()
end

local function BuildStrip()
	if strip then return strip end
	strip = CreateFrame("Frame", "BurroXpBarStrip", UIParent)
	strip:SetHeight(16)
	strip:SetFrameStrata("HIGH")
	strip:EnableMouse(true)
	strip.text = strip:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
	strip.text:SetPoint("CENTER")
	strip.text:SetTextColor(0.85, 0.92, 1)
	strip:SetScript("OnEnter", function(self)
		local s = Stats()
		if not s then return end
		GameTooltip:SetOwner(self, "ANCHOR_TOP")
		FillTip(s)
	end)
	strip:SetScript("OnLeave", function() GameTooltip:Hide() end)
	strip:Hide()
	return strip
end

local function PlaceStrip(bar)
	local frame = BuildStrip()
	frame:ClearAllPoints()
	frame:SetPoint("BOTTOMLEFT", bar, "TOPLEFT", 0, 2)
	frame:SetPoint("BOTTOMRIGHT", bar, "TOPRIGHT", 0, 2)
	local width = bar.GetWidth and bar:GetWidth() or 400
	if width < 40 then width = 400 end
	frame:SetWidth(width)
end

local function Refresh()
	EnsureDB()
	NoteGain()
	local bar = FindXpBar()
	local s = Stats()
	if not db.shown or not bar or not s then
		if strip then strip:Hide() end
		return
	end
	PlaceStrip(bar)
	strip.text:SetText(StripText(s))
	strip:Show()
	if tipOwner and GameTooltip:IsOwned(tipOwner) then
		FillTip(s)
	end
end

local function HookBar(bar)
	if not bar or bar.burroXpHook or not bar.HookScript then return end
	bar.burroXpHook = true
	pcall(bar.HookScript, bar, "OnEnter", function(self)
		local s = Stats()
		if not s or not GameTooltip then return end
		tipOwner = self
		if not GameTooltip:IsShown() then
			GameTooltip:SetOwner(self, "ANCHOR_TOP")
		end
		FillTip(s)
	end)
	pcall(bar.HookScript, bar, "OnLeave", function()
		tipOwner = nil
	end)
end

local events = CreateFrame("Frame")
events:RegisterEvent("PLAYER_LOGIN")
events:RegisterEvent("PLAYER_ENTERING_WORLD")
events:RegisterEvent("PLAYER_XP_UPDATE")
events:RegisterEvent("PLAYER_LEVEL_UP")
events:RegisterEvent("UPDATE_EXHAUSTION")
events:RegisterEvent("QUEST_LOG_UPDATE")
events:SetScript("OnEvent", function(_, event)
	if event == "PLAYER_LEVEL_UP" then
		lastXP = nil
	end
	if event == "PLAYER_XP_UPDATE" or event == "PLAYER_LEVEL_UP" then
		NoteGain()
	end
	local bar = FindXpBar()
	if bar then HookBar(bar) end
	Refresh()
end)

local ticker = CreateFrame("Frame")
local waited = 0
local second = 0
ticker:SetScript("OnUpdate", function(_, elapsed)
	waited = waited + (elapsed or 0)
	second = second + (elapsed or 0)
	if second >= 1 then
		second = second - 1
		PushSecond()
	end
	if waited < 0.25 then return end
	waited = 0
	local bar = FindXpBar()
	if bar then HookBar(bar) end
	Refresh()
end)

SLASH_XPBAR1 = "/xpbar"
SlashCmdList.XPBAR = function(msg)
	EnsureDB()
	msg = (msg or ""):lower():gsub("^%s+", ""):gsub("%s+$", "")
	if msg == "off" or msg == "hide" then
		db.shown = false
	elseif msg == "on" or msg == "show" then
		db.shown = true
	else
		db.shown = not db.shown
	end
	Refresh()
	print("|cff8fd0f0XP Bar|r  " .. (db.shown and "shown" or "hidden") .. "  /xpbar")
end
