-- XP Bar: stats on the experience bar.
-- Progress, rested, last gain, rate, and time to level. Hover for the full list.

XpBarDB = XpBarDB or {}

local db
local strip
local tipOwner
local TALL = 28
local INSET = 28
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

local function Paint(hex, text)
	return "|cff" .. hex .. text .. "|r"
end

local function RateText(n)
	n = tonumber(n) or 0
	if n >= 1000000 then return string.format("%.2fM", n / 1000000) end
	return Comma(n)
end

local Split = { buffs = {}, kinds = {}, missedTotal = 0, ignore = {} }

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
	if Split.FillTip then Split.FillTip() end
	GameTooltip:Show()
end

local function MakeText(parent, size)
	local text = parent:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
	local font = text:GetFont()
	if font then text:SetFont(font, size, "OUTLINE") end
	text:SetShadowColor(0, 0, 0, 1)
	text:SetShadowOffset(1, -1)
	text:SetTextColor(1, 1, 1)
	return text
end

local function BuildStrip()
	if strip then return strip end
	strip = CreateFrame("Frame", "BurroXpBarStrip", UIParent)
	strip:SetFrameStrata("HIGH")
	strip:EnableMouse(false)
	strip.plate = strip:CreateTexture(nil, "BORDER")
	strip.plate:SetPoint("CENTER")
	strip.plate:SetHeight(16)
	strip.plate:SetColorTexture(0, 0, 0, 0)
	strip.level = MakeText(strip, 12)
	strip.xp = MakeText(strip, 12)
	strip.pct = MakeText(strip, 12)
	strip.remain = MakeText(strip, 12)
	strip.rested = MakeText(strip, 12)
	strip.last = MakeText(strip, 12)
	strip.rate = MakeText(strip, 12)
	strip.ttl = MakeText(strip, 12)
	strip.quest = MakeText(strip, 12)
	strip:Hide()
	return strip
end

local function ShowStat(text, value)
	if value and value ~= "" then
		text:SetText(value)
		text:Show()
		return true
	end
	text:SetText("")
	text:Hide()
	return false
end

local function PlaceGroup(list, side, y)
	local shown = {}
	local width = 0
	for i = 1, #list do
		local text = list[i]
		if text:IsShown() then
			shown[#shown + 1] = text
			width = width + (text:GetStringWidth() or 0)
		end
	end
	if #shown == 0 then return end
	local gap = 14
	width = width + gap * (#shown - 1)
	local cursor = 0
	for i = 1, #shown do
		local text = shown[i]
		text:ClearAllPoints()
		if side == "LEFT" then
			text:SetPoint("LEFT", strip, "LEFT", INSET + cursor, y)
		elseif side == "RIGHT" then
			text:SetPoint("RIGHT", strip, "RIGHT", -INSET - (width - cursor - (text:GetStringWidth() or 0)), y)
		else
			text:SetPoint("CENTER", strip, "CENTER", cursor - width / 2 + (text:GetStringWidth() or 0) / 2, y)
		end
		cursor = cursor + (text:GetStringWidth() or 0) + gap
	end
end

local function PaintStrip(s)
	ShowStat(strip.level, Paint("ffcc33", "Lv " .. tostring(s.level)))
	ShowStat(strip.xp, Paint("ffffff", Comma(s.xp)) .. Paint("8d8d98", " / ") .. Paint("ffffff", Comma(s.max)))
	ShowStat(strip.pct, Paint("3df0ff", string.format("%.1f%%", s.pct)))
	ShowStat(strip.remain, Paint("d7d7de", "left ") .. Paint("ffffff", Comma(s.remain)))
	ShowStat(strip.rested, s.rested > 0 and (Paint("d7d7de", "rested ") .. Paint("6eb6ff", Comma(s.rested))) or nil)
	ShowStat(strip.last, s.last > 0 and Paint("3dff6a", "+" .. Comma(s.last)) or nil)
	ShowStat(strip.rate, s.rate > 0 and (Paint("d7d7de", "xp/h ") .. Paint("ffcc33", RateText(s.rate))) or nil)
	ShowStat(strip.ttl, s.ttl and (Paint("d7d7de", "to level ") .. Paint("ffffff", Clock(s.ttl))) or nil)
	ShowStat(strip.quest, s.quest and s.quest > 0 and (Paint("d7d7de", "quests ") .. Paint("ffd24a", Comma(s.quest))) or nil)
	PlaceGroup({ strip.level, strip.xp, strip.pct, strip.remain, strip.rested, strip.last, strip.rate, strip.ttl, strip.quest }, "CENTER", 0)
	local width = 16
	local texts = { strip.level, strip.xp, strip.pct, strip.remain, strip.rested, strip.last, strip.rate, strip.ttl, strip.quest }
	for i = 1, #texts do
		if texts[i]:IsShown() then
			width = width + (texts[i]:GetStringWidth() or 0) + 14
		end
	end
	strip.plate:SetWidth(width)
end

-- Alpha 0 keeps the game's text invisible even when the game shows it again.
local function HideDefaultText(bar)
	local text = bar and bar.OverlayFrame and bar.OverlayFrame.Text
	if text and text.Hide then
		if text.SetAlpha then text:SetAlpha(0) end
		text:Hide()
	end
	if bar and bar.Text and bar.Text.Hide then bar.Text:Hide() end
end

local function ShowDefaultText(bar)
	local text = bar and bar.OverlayFrame and bar.OverlayFrame.Text
	if text and text.Show then
		if text.SetAlpha then text:SetAlpha(1) end
		text:Show()
	end
end

local function PaintFill(bar)
	local status = bar and bar.StatusBar
	if not status then return end
	if status.SetStatusBarTexture then
		status:SetStatusBarTexture("Interface\\Buttons\\WHITE8X8")
	end
	if status.SetStatusBarColor then
		status:SetStatusBarColor(1, 0.86, 0.12, 1)
	end
	local fill = status.GetStatusBarTexture and status:GetStatusBarTexture()
	if fill and fill.SetVertexColor then fill:SetVertexColor(1, 0.86, 0.12, 1) end
	if fill and fill.SetAlpha then fill:SetAlpha(1) end
end

local function MakeTall(bar)
	if not bar then return end
	local container = bar.GetParent and bar:GetParent()
	if container and container.burroXpHeight == nil and container.GetHeight then
		container.burroXpHeight = container:GetHeight()
	end
	if bar.burroXpHeight == nil and bar.GetHeight then
		bar.burroXpHeight = bar:GetHeight()
	end
	if bar.StatusBar and bar.StatusBar.burroXpHeight == nil and bar.StatusBar.GetHeight then
		bar.StatusBar.burroXpHeight = bar.StatusBar:GetHeight()
	end
	pcall(function()
		if container and container.SetHeight then container:SetHeight(TALL) end
		if bar.SetHeight then bar:SetHeight(TALL) end
		if container and bar.ClearAllPoints and bar.SetAllPoints then
			bar:ClearAllPoints()
			bar:SetAllPoints(container)
		end
		if bar.StatusBar and bar.StatusBar.SetHeight then
			bar.StatusBar:SetHeight(TALL)
			if bar.StatusBar.SetAllPoints then bar.StatusBar:SetAllPoints(bar) end
			PaintFill(bar)
		end
		if container and container.dividers then
			for i = 1, #container.dividers do
				container.dividers[i]:SetHeight(TALL - 4)
			end
		end
		local manager = container and container.GetParent and container:GetParent()
		if manager and manager.SetHeight and manager.GetHeight then
			local want = TALL * 2 + 8
			if (manager:GetHeight() or 0) < want then manager:SetHeight(want) end
		end
	end)
end

local function RestoreTall(bar)
	if not bar then return end
	local container = bar.GetParent and bar:GetParent()
	pcall(function()
		if container and container.burroXpHeight and container.SetHeight then
			container:SetHeight(container.burroXpHeight)
		end
		if bar.burroXpHeight and bar.SetHeight then bar:SetHeight(bar.burroXpHeight) end
		if bar.StatusBar and bar.StatusBar.burroXpHeight and bar.StatusBar.SetHeight then
			bar.StatusBar:SetHeight(bar.StatusBar.burroXpHeight)
		end
	end)
	ShowDefaultText(bar)
end

local function TopLevel(bar)
	local top = (bar and bar.GetFrameLevel and bar:GetFrameLevel()) or 1
	local function consider(frame)
		if frame and frame.GetFrameLevel then
			local level = frame:GetFrameLevel()
			if type(level) == "number" and level > top then top = level end
		end
	end
	consider(bar and bar.StatusBar)
	consider(bar and bar.OverlayFrame)
	local container = bar and bar.GetParent and bar:GetParent()
	consider(container)
	if container and type(container.dividers) == "table" then
		for i = 1, #container.dividers do
			consider(container.dividers[i])
		end
	end
	return top
end

local function PlaceStrip(bar)
	local frame = BuildStrip()
	if frame.bar ~= bar then
		frame.bar = bar
		frame:ClearAllPoints()
		frame:SetParent(bar)
		frame:SetAllPoints(bar)
		frame:SetFrameStrata("HIGH")
	end
	local level = TopLevel(bar) + 20
	if frame:GetFrameLevel() ~= level then frame:SetFrameLevel(level) end
end

local function Refresh()
	EnsureDB()
	NoteGain()
	local bar = FindXpBar()
	local s = Stats()
	if not db.shown or not bar or not s then
		if strip then strip:Hide() end
		if bar then RestoreTall(bar) end
		return
	end
	MakeTall(bar)
	HideDefaultText(bar)
	PlaceStrip(bar)
	PaintStrip(s)
	strip:Show()
	if tipOwner and GameTooltip:IsOwned(tipOwner) then
		FillTip(s)
	end
end

local function HookBar(bar)
	if not bar or bar.burroXpHook or not bar.HookScript then return end
	bar.burroXpHook = true
	-- The game puts its own fill back whenever rested XP, a zone, or a setting
	-- changes. Repaint in the same frame so that fill is never drawn.
	local function KeepLook()
		if db and db.shown and strip and strip.bar == bar and strip:IsShown() then
			pcall(PaintFill, bar)
			pcall(HideDefaultText, bar)
		end
	end
	if hooksecurefunc then
		local function After(owner, method)
			if owner and type(owner[method]) == "function" then
				pcall(hooksecurefunc, owner, method, KeepLook)
			end
		end
		After(bar.StatusBar, "SetBarTexture")
		After(bar, "UpdateStatusBarTextures")
		After(bar, "UpdateTextVisibility")
		After(bar, "UpdateAll")
	end
	local container = bar.GetParent and bar:GetParent()
	if container and container.SetContainerWidth and hooksecurefunc and not container.burroXpLayoutHook then
		container.burroXpLayoutHook = true
		pcall(hooksecurefunc, container, "SetContainerWidth", function()
			if db and db.shown then MakeTall(bar) end
		end)
	end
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

-- Breakdown of each XP gain. The game reports only the total, so the split
-- is worked back from the buffs that were up. Measured in play: percent
-- bonuses add together on the base, rested then doubles that, and the rested
-- pool drops by twice the rested bonus.

Split.BAG_ITEM, Split.BAG_AURA, Split.FOOD_AURA = 211527, 429959, 1243969
Split.FOOD_PLAIN = { [1294007] = true } -- Well Fed that grants the bonus without saying so
Split.EXPECT = {
	{ key = "bag", name = "Sleeping Bag", pct = 3, kill = true, quest = true },
	{ key = "food", name = "Well Fed", pct = 5, kill = true },
}

function Split.Text(v)
	if Secret(v) or type(v) ~= "string" then return nil end
	return v
end

function Split.Round(n) return math.floor(n + 0.5) end

function Split.Pct(n)
	if math.abs(n - Split.Round(n)) < 0.05 then return Split.Round(n) .. "%" end
	return string.format("%.1f%%", n)
end

function Split.Amount(n)
	if n > 0 and n < 0.95 then return string.format("%.1f", n) end
	return Comma(n)
end

function Split.Hidden()
	if InCombatLockdown and InCombatLockdown() then return true end
	if C_Secrets and C_Secrets.ShouldAurasBeSecret then
		local ok, hidden = pcall(C_Secrets.ShouldAurasBeSecret)
		if not ok or Secret(hidden) or hidden then return true end
	end
	return false
end

function Split.AuraText(aura)
	local get = C_TooltipInfo and C_TooltipInfo.GetUnitBuffByAuraInstanceID
	local id = Num(aura.auraInstanceID)
	if not get or not id then return nil end
	local ok, data = pcall(get, "player", id)
	if not ok or Secret(data) or type(data) ~= "table" or Secret(data.lines) or type(data.lines) ~= "table" then return nil end
	local bits = {}
	for i = 2, #data.lines do
		local line = data.lines[i]
		local text = not Secret(line) and type(line) == "table" and Split.Text(line.leftText)
		if text then bits[#bits + 1] = text end
	end
	return (table.concat(bits, " "):gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", ""))
end

-- Reads "Experience gained from kills increased by 5%." and its variants.
function Split.Parse(text)
	if not text then return nil end
	local low = text:lower()
	local at = low:find("experience", 1, true)
	if not at then return nil end
	local from = low:sub(math.max(1, at - 20), at)
	if from:find("rested", 1, true) then return nil end
	local tail = low:sub(at):match("^(.-%%)")
	if not tail or not (tail:find("increas", 1, true) or from:find("increas", 1, true)) then return nil end
	local pct = tonumber(tail:match("(%d+%.?%d*)%%$"))
	if not pct or pct <= 0 then return nil end
	local what = tail:match("from (.-) by ") or tail:match("from (.-) increased") or ""
	what = what:gsub(" is$", ""):gsub("^slaying ", ""):gsub("^killing ", "")
	if what == "" then
		if from:find("quest", 1, true) then return { pct = pct, quest = true } end
		return { pct = pct, kill = true, quest = true }
	end
	if what:find("quest", 1, true) then return { pct = pct, quest = true } end
	if what:find("kill", 1, true) or what:find("monster", 1, true) or what:find("creature", 1, true) or what:find("enem", 1, true) then
		return { pct = pct, kill = true }
	end
	return { pct = pct, kill = true, kind = (what:gsub("s$", "")) }
end

function Split.Read(aura)
	local id = Num(aura.spellId)
	local name = Split.Text(aura.name) or "Buff"
	local b
	if id == Split.BAG_AURA then
		local stacks = math.max(1, Num(aura.applications) or 1)
		b = { key = "bag", name = "Sleeping Bag", pct = stacks, kill = true, quest = true }
	elseif id == Split.FOOD_AURA or Split.FOOD_PLAIN[id] then
		b = { key = "food", name = "Well Fed", pct = 5, kill = true }
	else
		b = Split.Parse(Split.AuraText(aura))
		if not b then return nil end
		b.name = name
		if name:lower() == "well fed" then b.key, b.name = "food", "Well Fed" end
	end
	local ends = Num(aura.expirationTime)
	b.ends = ends and ends > 0 and ends or nil
	return b
end

function Split.Char()
	local ok, who = pcall(UnitName, "player")
	who = ok and Split.Text(who) or "?"
	if type(db.chars) ~= "table" then db.chars = {} end
	if type(db.chars[who]) ~= "table" then db.chars[who] = {} end
	return db.chars[who]
end

function Split.Scan()
	if Split.Hidden() or not (C_UnitAuras and C_UnitAuras.GetAuraDataByIndex) then return end
	local found, seen = {}, {}
	local function add(b)
		if not b then return end
		local key = b.key or b.name
		if seen[key] then return end
		seen[key] = true
		found[#found + 1] = b
	end
	for i = 1, 40 do
		local ok, aura = pcall(C_UnitAuras.GetAuraDataByIndex, "player", i, "HELPFUL")
		if not ok or Secret(aura) then return end
		if not aura then break end
		if Secret(aura.spellId) or Secret(aura.name) then return end
		add(Split.Read(aura))
	end
	if not seen.food and C_UnitAuras.GetPlayerAuraBySpellID then
		local ok, aura = pcall(C_UnitAuras.GetPlayerAuraBySpellID, Split.FOOD_AURA)
		if ok and not Secret(aura) and aura then add(Split.Read(aura)) end
	end
	Split.buffs, Split.known = found, true
	if seen.bag then Split.Char().bag = true end
end

function Split.Active()
	local now, list = GetTime(), {}
	for _, b in ipairs(Split.buffs) do
		if not b.ends or b.ends > now then list[#list + 1] = b end
	end
	return list
end

function Split.OwnsBag()
	local get = (C_Item and C_Item.GetItemCount) or GetItemCount
	if (CallNum(get, Split.BAG_ITEM, true) or 0) > 0 then return true end
	return Split.Char().bag and true or false
end

function Split.NoteUnit(unit)
	if not (UnitCreatureType and UnitName) then return end
	local ok, kind = pcall(UnitCreatureType, unit)
	kind = ok and Split.Text(kind)
	if not kind then return end
	local okName, name = pcall(UnitName, unit)
	name = okName and Split.Text(name)
	if name then Split.kinds[name] = kind:lower() end
end

-- source: "kill", "quest" or "explore"
function Split.Compute(source, total, rested, mob, buffs)
	rested = math.max(0, math.min(rested or 0, total))
	local boosted = total - rested
	local parts, have, sum = {}, {}, 0
	for _, b in ipairs(buffs) do
		if b[source] and (not b.kind or (mob and Split.kinds[mob] == b.kind)) then
			parts[#parts + 1] = { name = b.name, pct = b.pct }
			sum = sum + b.pct
			if b.key then have[b.key] = b.pct end
		end
	end
	local exact = boosted / (1 + sum / 100)
	local left = boosted
	for _, p in ipairs(parts) do
		p.xp = Split.Round(exact * p.pct / 100)
		left = left - p.xp
	end
	if rested > 0 then
		parts[#parts + 1] = { name = "Rested", pct = boosted > 0 and Split.Round(rested / boosted * 100) or 100, xp = rested, rested = true }
	end
	local missed, missedXP = {}, 0
	if Split.known then
		for _, e in ipairs(Split.EXPECT) do
			local gap = e.pct - (have[e.key] or 0)
			if e[source] and gap > 0 and not Split.ignore[e.key] and (e.key ~= "bag" or Split.OwnsBag()) then
				local xp = exact * gap / 100
				missed[#missed + 1] = { name = e.name, pct = gap, xp = xp }
				missedXP = missedXP + xp
			end
		end
	end
	return { total = total, base = left, parts = parts, missed = missed, missedXP = missedXP }
end

function Split.Hex(c)
	return string.format("%02x%02x%02x", Split.Round(c[1] * 255), Split.Round(c[2] * 255), Split.Round(c[3] * 255))
end

-- Table rows: { source, bonus, xp, rule = line above, gap, stripe }.
function Split.Lines(r)
	local S = BurroSkin
	local text, muted, accent, green = Split.Hex(S.text), Split.Hex(S.muted), Split.Hex(S.accent), Split.Hex(S.green)
	local red = "f06050"
	local function row(hex, a, b, c, rule, gap)
		return { Paint(hex, a), Paint(hex, b), Paint(hex, c), rule = rule, gap = gap }
	end
	local list = { row(muted, "Source", "Bonus", "XP"), row(text, "Base", "", Comma(r.base), true) }
	for i, p in ipairs(r.parts) do
		local item = row(p.rested and "8fb4e0" or accent, p.name, "+" .. Split.Pct(p.pct), "+" .. Comma(p.xp))
		item.stripe = i % 2 == 1
		list[#list + 1] = item
	end
	list[#list + 1] = row(green, "Total", "", Comma(r.total), true)
	if #r.missed > 0 then
		list[#list + 1] = row(red, "Missed XP", "", "", false, 8)
		for i, m in ipairs(r.missed) do
			local item = row(red, m.name, Split.Pct(m.pct), Split.Amount(m.xp), i == 1)
			item.stripe = i % 2 == 0
			list[#list + 1] = item
		end
	end
	return list
end

function Split.Label(parent, template)
	local label = parent:CreateFontString(nil, "OVERLAY", template or "GameFontHighlight")
	label:SetTextColor(1, 1, 1)
	return label
end

function Split.Save(f)
	local x, y = f:GetLeft(), f:GetBottom()
	local k = f:GetScale() or 1
	if x and y then db.splitX, db.splitY = x * k, y * k end
end

function Split.Held(f)
	if not f then return false end
	if f.moving or (f.burroGrip and f.burroGrip.drag) then return true end
	if f.IsMouseOver and f:IsMouseOver() then return true end
	local opts = Split.opts
	if opts and opts:IsShown() and opts.IsMouseOver and opts:IsMouseOver() then return true end
	return false
end

function Split.PaintOptions()
	local o = Split.opts
	if not o then return end
	EnsureDB()
	if type(db.ignore) ~= "table" then db.ignore = {} end
	Split.ignore = db.ignore
	o.food:SetText(db.ignore.food and "Count Well Fed" or "Ignore Well Fed")
	o.bag:SetText(db.ignore.bag and "Count Sleeping Bag" or "Ignore Sleeping Bag")
end

function Split.Options()
	if Split.opts then return Split.opts end
	local S = BurroSkin
	local o = CreateFrame("Frame", "BurroXpSplitOptions", UIParent, "BackdropTemplate")
	o:SetFrameStrata("DIALOG")
	o:SetClampedToScreen(true)
	o:EnableMouse(true)
	o:SetSize(196, 152)
	S.Paint(o)
	o.title = Split.Label(o, "GameFontNormal")
	o.title:SetText("XP Options")
	S.Ink(o.title, "accent")
	o.close = S.Mark(o, "x")
	o.close:SetPoint("TOPRIGHT", -8, -8)
	o.close:SetScript("OnClick", function() o:Hide() end)
	S.FitHeader(o, { title = o.title, close = o.close, titleX = 12, titleY = -12, titleMin = 80 })
	local function button(y, click)
		local b = S.Button(o)
		b:SetSize(172, 22)
		b:SetPoint("TOPLEFT", 12, y)
		b:SetScript("OnClick", click)
		return b
	end
	o.reset = button(-40, function()
		Split.Command("reset")
	end)
	o.reset:SetText("Reset position")
	o.hide = button(-66, function()
		if db.split ~= false then Split.Command("split") end
		o:Hide()
	end)
	o.hide:SetText("Hide breakdown")
	o.food = button(-92, function()
		Split.Command("ignore food")
		Split.PaintOptions()
	end)
	o.bag = button(-118, function()
		Split.Command("ignore bag")
		Split.PaintOptions()
	end)
	o:Hide()
	Split.opts = o
	return o
end

function Split.ToggleOptions()
	if not BurroSkin then return end
	local o = Split.Options()
	if o:IsShown() then
		o:Hide()
		return
	end
	Split.PaintOptions()
	local f = Split.Frame()
	o:ClearAllPoints()
	o:SetPoint("BOTTOMLEFT", f, "TOPLEFT", 0, 6)
	o:Show()
	f.at = GetTime()
	f:SetAlpha(1)
end

function Split.Frame()
	if Split.frame then return Split.frame end
	local S = BurroSkin
	local f = CreateFrame("Frame", "BurroXpSplit", UIParent, "BackdropTemplate")
	f:SetFrameStrata("HIGH")
	f:SetClampedToScreen(true)
	f:SetMovable(true)
	f:EnableMouse(true)
	f:RegisterForDrag("LeftButton")
	S.Paint(f)
	f:SetScale(tonumber(db.splitScale) or 1)
	f.title = Split.Label(f, "GameFontNormal")
	f.title:SetText("XP Gain")
	S.Ink(f.title, "accent")
	f.close = S.Mark(f, "x")
	f.close:SetPoint("TOPRIGHT", -8, -8)
	f.close:SetScript("OnClick", function()
		if Split.opts then Split.opts:Hide() end
		f:Hide()
	end)
	f.options = S.Mark(f, "\226\154\153")
	f.options:SetPoint("RIGHT", f.close, "LEFT", -6, 0)
	f.options:SetScript("OnClick", function() Split.ToggleOptions() end)
	f.options:HookScript("OnEnter", function(self)
		GameTooltip:SetOwner(self, "ANCHOR_TOP")
		GameTooltip:SetText("Options", 1, 1, 1)
		GameTooltip:AddLine("Reset the panel, or choose which missed bonuses to count.", 0.8, 0.8, 0.8, true)
		GameTooltip:Show()
	end)
	f.options:HookScript("OnLeave", function() GameTooltip:Hide() end)
	S.FitHeader(f, { title = f.title, close = f.close, options = f.options, titleX = 12, titleY = -12, titleMin = 80 })
	f:SetScript("OnHide", function()
		if Split.opts then Split.opts:Hide() end
	end)
	-- The corner grip scales the whole panel so the table stays in proportion.
	local grip = S.Resize(f, {
		minW = 120, minH = 60, maxW = 900, maxH = 900,
		onReset = function() f.resetting = true end,
		onStop = function(host, w)
			local k = 1
			if not host.resetting and host.fitW then
				k = math.max(0.7, math.min(2, (host:GetScale() or 1) * w / host.fitW))
			end
			host.resetting = nil
			local left, top, old = host:GetLeft(), host:GetTop(), host:GetScale() or 1
			db.splitScale = k
			host:SetScale(k)
			host:SetSize(host.fitW, host.fitH)
			if left and top then db.splitX, db.splitY = left * old, top * old - host.fitH * k end
			Split.Place(host)
		end,
	})
	grip:HookScript("OnDragStop", function() f.at = GetTime() end)
	f.rows = {}
	f:SetScript("OnDragStart", function(self) self:StartMoving() end)
	f:SetScript("OnDragStop", function(self)
		self:StopMovingOrSizing()
		Split.Save(self)
		Split.Place(self)
	end)
	f:SetScript("OnUpdate", function(self)
		if Split.Held(self) then
			self.at = GetTime()
			self:SetAlpha(1)
			return
		end
		local age = GetTime() - (self.at or 0)
		if age > 8 then self:Hide() return end
		self:SetAlpha(age > 7 and (8 - age) or 1)
	end)
	f:Hide()
	Split.frame = f
	return f
end

-- Lower left. Sits just above the chat tabs when chat fills that corner.
function Split.Place(f)
	local x, y = 16, 16
	if type(db.splitX) == "number" and type(db.splitY) == "number" then
		x, y = db.splitX, db.splitY
	else
		local chat = _G.ChatFrame1
		if chat and chat.IsShown and chat:IsShown() then
			local left, top = CallNum(chat.GetLeft, chat), CallNum(chat.GetTop, chat)
			local k = (CallNum(chat.GetEffectiveScale, chat) or 1) / (UIParent:GetEffectiveScale() or 1)
			if left and top and left * k < 200 and top * k < (UIParent:GetHeight() or 768) * 0.6 then
				x, y = math.max(8, left * k), top * k + 36
			end
		end
	end
	local k = f:GetScale() or 1
	f:ClearAllPoints()
	f:SetPoint("BOTTOMLEFT", UIParent, "BOTTOMLEFT", x / k, y / k)
end

function Split.Show(r)
	if not BurroSkin then return end
	local f = Split.Frame()
	if f.burroGrip and f.burroGrip.drag then return end
	local S = BurroSkin
	local list = Split.Lines(r)
	local pad, step, space = 12, 19, 18
	local cols = { 90, 44, 40 }
	for i, item in ipairs(list) do
		local row = f.rows[i]
		if not row then
			row = {}
			for c = 1, 3 do
				row[c] = Split.Label(f)
				row[c]:SetJustifyH(c == 1 and "LEFT" or "RIGHT")
			end
			row.rule = f:CreateTexture(nil, "ARTWORK")
			row.rule:SetColorTexture(S.edge[1], S.edge[2], S.edge[3], 0.8)
			row.rule:SetHeight(1)
			row.stripe = f:CreateTexture(nil, "BORDER")
			row.stripe:SetColorTexture(S.chip[1], S.chip[2], S.chip[3], 1)
			f.rows[i] = row
		end
		for c = 1, 3 do
			local cell = row[c]
			cell:SetWidth(0)
			cell:SetText(item[c])
			local w = cell.GetUnboundedStringWidth and cell:GetUnboundedStringWidth() or cell:GetStringWidth()
			cols[c] = math.max(cols[c], math.ceil(w or 0) + 2)
		end
	end
	local inner = cols[1] + cols[2] + cols[3] + space * 2
	local y = 38
	for i, item in ipairs(list) do
		local row = f.rows[i]
		y = y + (item.gap or 0)
		if item.rule then
			row.rule:ClearAllPoints()
			row.rule:SetPoint("TOPLEFT", f, "TOPLEFT", pad, -y)
			row.rule:SetWidth(inner)
			y = y + 5
		end
		row.rule:SetShown(item.rule and true or false)
		row.stripe:ClearAllPoints()
		row.stripe:SetPoint("TOPLEFT", f, "TOPLEFT", pad - 4, -(y - 3))
		row.stripe:SetSize(inner + 8, step)
		row.stripe:SetShown(item.stripe and true or false)
		local x = pad
		for c = 1, 3 do
			row[c]:ClearAllPoints()
			row[c]:SetWidth(cols[c])
			row[c]:SetPoint("TOPLEFT", f, "TOPLEFT", x, -y)
			row[c]:Show()
			x = x + cols[c] + space
		end
		y = y + step
	end
	for i = #list + 1, #f.rows do
		for c = 1, 3 do f.rows[i][c]:Hide() end
		f.rows[i].rule:Hide()
		f.rows[i].stripe:Hide()
	end
	if f.moving then
		if not f.hint then f.hint = Split.Label(f, "GameFontHighlightSmall") end
		f.hint:SetText(Paint(Split.Hex(S.muted), "Drag to move"))
		f.hint:ClearAllPoints()
		f.hint:SetPoint("TOPLEFT", f, "TOPLEFT", pad, -(y + 4))
		f.hint:Show()
		y = y + 20
	elseif f.hint then
		f.hint:Hide()
	end
	f.fitW, f.fitH = math.max(inner + pad * 2, 196), y + pad - 2
	f:SetSize(f.fitW, f.fitH)
	Split.Place(f)
	f.at = GetTime()
	f:SetAlpha(1)
	f:Show()
end

function Split.FillTip()
	if db and db.split == false then return end
	local r = Split.last
	if r then
		GameTooltip:AddLine(" ")
		GameTooltip:AddDoubleLine("Last gain breakdown", Comma(r.total), 0.55, 0.82, 1, 1, 1, 1)
		GameTooltip:AddDoubleLine("  Base", Comma(r.base), 0.8, 0.8, 0.8, 1, 1, 1)
		for _, p in ipairs(r.parts) do
			GameTooltip:AddDoubleLine("  +" .. Split.Pct(p.pct) .. " from " .. p.name, Comma(p.xp), 1, 0.8, 0.2, 1, 1, 1)
		end
		for _, m in ipairs(r.missed) do
			GameTooltip:AddDoubleLine("  Missed " .. Split.Pct(m.pct) .. " from " .. m.name, Split.Amount(m.xp), 1, 0.25, 0.25, 1, 0.25, 0.25)
		end
	end
	if Split.missedTotal > 0 then
		GameTooltip:AddDoubleLine("Missed XP this session", Split.Amount(Split.missedTotal), 1, 0.25, 0.25, 1, 0.25, 0.25)
	end
end

function Split.Pool() return CallNum(GetXPExhaustion) or 0 end

function Split.WatchPool()
	local pool = Split.Pool()
	if Split.pool and pool < Split.pool then
		if Split.batch then
			Split.batch.spent = Split.batch.spent + (Split.pool - pool)
		else
			Split.early, Split.earlyAt = Split.pool - pool, GetTime()
		end
	end
	Split.pool = pool
end

function Split.Flush()
	Split.WatchPool()
	local batch = Split.batch
	Split.batch = nil
	if not batch then return end
	local killXP = 0
	for _, g in ipairs(batch.gains) do
		if g.source == "kill" then killXP = killXP + g.total end
	end
	local restedLeft = math.min(Split.Round(batch.spent / 2), math.floor(killXP / 2))
	local all = { total = 0, base = 0, parts = {}, missed = {}, missedXP = 0 }
	local index = {}
	local function merge(list, item, tag)
		local key = tag .. item.name
		local slot = index[key]
		if slot then slot.xp = slot.xp + item.xp return end
		slot = { name = item.name, pct = item.pct, xp = item.xp, rested = item.rested }
		index[key] = slot
		list[#list + 1] = slot
	end
	for _, g in ipairs(batch.gains) do
		local rested = g.rested or 0
		if g.source == "kill" and rested == 0 and restedLeft > 0 then
			rested = math.min(restedLeft, math.floor(g.total / 2))
			restedLeft = restedLeft - rested
		end
		local r = Split.Compute(g.source, g.total, rested, g.mob, batch.buffs)
		all.total, all.base, all.missedXP = all.total + r.total, all.base + r.base, all.missedXP + r.missedXP
		for _, p in ipairs(r.parts) do merge(all.parts, p, "p") end
		for _, m in ipairs(r.missed) do merge(all.missed, m, "m") end
	end
	Split.last = all
	Split.missedTotal = Split.missedTotal + all.missedXP
	Split.Show(all)
end

function Split.Gain(source, total, rested, mob)
	if not total or total <= 0 or db.split == false then return end
	if not Split.batch then
		Split.Scan()
		local early = Split.earlyAt and GetTime() - Split.earlyAt < 0.2 and Split.early or 0
		Split.early, Split.earlyAt = nil, nil
		Split.batch = { gains = {}, spent = early, buffs = Split.Active() }
		-- The rested pool drops up to half a second after the chat line.
		C_Timer.After(0.8, Split.Flush)
	end
	local gains = Split.batch.gains
	gains[#gains + 1] = { source = source, total = total, rested = rested, mob = mob }
end

function Split.OnChat(event, text)
	text = Split.Text(text)
	if not text then return end
	if event == "CHAT_MSG_SYSTEM" then
		local n = text:match("^Discovered .*: (%d+) experience gained")
		if n then Split.Gain("explore", tonumber(n)) end
		return
	end
	local mob, n = text:match("^(.-) dies, you gain (%d+) experience")
	local source = "kill"
	if not n then
		n = text:match("^You gain (%d+) experience")
		if not n then return end
		if not (text:find("group bonus", 1, true) or text:find("raid penalty", 1, true)) then source = "quest" end
	end
	local said = tonumber(text:match("%(%+?(%d+) exp .- bonus"))
	Split.Gain(source, tonumber(n), said, mob)
end

Split.events = CreateFrame("Frame")
for _, e in ipairs({ "PLAYER_ENTERING_WORLD", "CHAT_MSG_COMBAT_XP_GAIN", "CHAT_MSG_SYSTEM", "UPDATE_EXHAUSTION", "PLAYER_XP_UPDATE", "PLAYER_REGEN_ENABLED", "PLAYER_TARGET_CHANGED", "UPDATE_MOUSEOVER_UNIT" }) do
	pcall(Split.events.RegisterEvent, Split.events, e)
end
pcall(Split.events.RegisterUnitEvent, Split.events, "UNIT_AURA", "player")
Split.events:SetScript("OnEvent", function(_, event, arg)
	EnsureDB()
	if type(db.ignore) ~= "table" then db.ignore = {} end
	Split.ignore = db.ignore
	if event == "CHAT_MSG_COMBAT_XP_GAIN" or event == "CHAT_MSG_SYSTEM" then
		Split.OnChat(event, arg)
	elseif event == "UPDATE_EXHAUSTION" or event == "PLAYER_XP_UPDATE" then
		Split.WatchPool()
	elseif event == "PLAYER_TARGET_CHANGED" then
		Split.NoteUnit("target")
	elseif event == "UPDATE_MOUSEOVER_UNIT" then
		Split.NoteUnit("mouseover")
	elseif event == "PLAYER_ENTERING_WORLD" then
		Split.pool = Split.Pool()
		C_Timer.After(2, function() Split.pool = Split.Pool(); Split.Scan() end)
	elseif not Split.queued then
		Split.queued = true
		C_Timer.After(0.3, function() Split.queued = nil; Split.Scan() end)
	end
end)

function Split.Say(text) print("|cff8fd0f0XP Bar|r  " .. text) end

function Split.Command(msg)
	if type(db.ignore) ~= "table" then db.ignore = {} end
	Split.ignore = db.ignore
	if msg == "split" then
		db.split = db.split == false
		if not db.split and Split.frame then Split.frame:Hide() end
		Split.Say("XP breakdown " .. (db.split and "on" or "off"))
	elseif msg == "reset" then
		db.splitX, db.splitY, db.splitScale = nil, nil, nil
		if Split.frame then Split.frame:SetScale(1); Split.Place(Split.frame) end
		Split.Say("XP breakdown is back in the lower left")
	elseif msg == "test" or msg == "move" then
		if msg == "move" then
			local f = Split.Frame()
			f:EnableMouse(true)
			Split.Say("Drag the XP breakdown to move it")
		end
		local known = Split.known
		Split.known = true
		local r = Split.Compute("kill", 103, 0, nil, { { key = "bag", name = "Sleeping Bag", pct = 3, kill = true } })
		Split.known = known
		Split.Show(r)
	elseif msg:match("^ignore") then
		local key = msg:match("^ignore%s+(%a+)$")
		if key ~= "food" and key ~= "bag" then
			Split.Say("/xpbar ignore food  or  /xpbar ignore bag")
			return true
		end
		db.ignore[key] = not db.ignore[key] or nil
		Split.Say((key == "food" and "Well Fed" or "Sleeping Bag") .. (db.ignore[key] and " is no longer counted as missed" or " counts as missed again"))
	else
		return false
	end
	return true
end

SLASH_XPBAR1 = "/xpbar"
SlashCmdList.XPBAR = function(msg)
	EnsureDB()
	msg = (msg or ""):lower():gsub("^%s+", ""):gsub("%s+$", "")
	if Split.Command(msg) then return end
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
