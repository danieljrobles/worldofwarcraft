--[[
  Quest Route — quest pathing for WoW Forever (Classic-era).
  Orders active quests with Questie distances, flight-aware travel, clusters,
  Hard/Skip, combat on-task focus, and an optional TomTom arrow.

  Lua 5.1 allows 200 locals in this main chunk. Core.lua is at that cap.
  A new file-scope local prevents the addon from loading. Nest new helpers
  inside an existing function, or store them on a frame field.
]]

local ADDON = ...
-- Chat brand: thin accent bar + name (used by Print and inline annotations).
local PREFIX = "|cff2f6f8f▌|r|cff8fd0f0 Quest Route|r|cff555555 · |r"
local CHAT_MARK = "|cff8fd0f0‹|r" -- marks our loot/rep chat annotations
-- Thin tinted bar between chat columns (works in default chat font; RPG font can't).
local CHAT_PIPE = "|TInterface\\Buttons\\WHITE8X8:10:2:0:0:8:8:0:8:0:8:47:112:143|t"

-- RPG Awesome (SIL OFL 1.1). Glyphs are private-use code points in that font.
local ICON_FONT = "Interface\\AddOns\\" .. ADDON .. "\\Fonts\\rpgawesome-webfont.ttf"
local ICON_CP = {
	promote = 0xEA69, -- player-lift
	demote = 0xE9B8, -- fall-down
	cog = 0xE970,
	compass = 0xE972,
	scroll = 0xEA8F, -- scroll-unfurled
	arrow = 0xE945, -- broadhead-arrow
	cycle = 0xE988,
}

local function IconChar(cp)
	if type(utf8) == "table" and type(utf8.char) == "function" then
		local ok, text = pcall(utf8.char, cp)
		if ok and type(text) == "string" then return text end
	end
	return string.char(
		0xE0 + math.floor(cp / 4096),
		0x80 + (math.floor(cp / 64) % 64),
		0x80 + (cp % 64)
	)
end

--- Draw one RPG Awesome glyph. Returns false when the font file did not load.
local function SetIcon(fs, name, size)
	if not fs then return false end
	local cp = ICON_CP[name]
	if not cp then return false end
	local ok = fs:SetFont(ICON_FONT, size or 13, "")
	if not ok then
		fs:SetFontObject(GameFontNormalSmall)
		return false
	end
	fs:SetText(IconChar(cp))
	return true
end

QuestRouteDB = QuestRouteDB or {}

local db
local lastRoute = {} -- scored entries from the last /route
local lastWaypoint
local lastArrowKey -- avoid re-adding the same TomTom point (chat spam)
local lastArrowQuestId -- quest the live TomTom pin is for
local arrowManual = false -- true = user picked a row; keep until that quest leaves the route
local detailUI -- quest detail side panel
-- Live combat focus: target matches an active quest objective
local combatFocus = { questId = nil, title = nil, npcName = nil, announced = nil, needsText = nil }
local lastTaxiLearnAt = 0 -- debounce TAXIMAP_OPENED (fires twice often)
-- Forward decls (Lua 5.1) for UI helpers used from TomTom sync
local UpdatePinChrome, ClearManualPin, UpdateCombatFocusUI, SetArrow, SetWaypointsEnabled, ResolveUiMapId, AdviseNoMapPin
-- Forward decl: CollectQuestDetails / NpcName call Import before its definition below
local Import

--- When false, Quest Route never writes TomTom (side tasks / manual pins elsewhere).
--- Uses SavedVariables directly so it is safe before EnsureDB runs.
local function WaypointsEnabled()
	if type(QuestRouteDB) == "table" and QuestRouteDB.setArrow == false then
		return false
	end
	return true
end

local function Print(msg)
	DEFAULT_CHAT_FRAME:AddMessage(PREFIX .. tostring(msg))
end

--- Pad / trim by visible length (color codes ignored) so chat columns line up.
local function ChatFit(text, width, alignRight)
	local raw = tostring(text or "")
	local plain = raw:gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", ""):gsub("|T.-|t", ""):gsub("|H.-|h.-|h", "")
	local len = #plain
	if len > width then
		return plain:sub(1, math.max(1, width - 3)) .. "..."
	end
	local pad = string.rep(" ", width - len)
	if alignRight then
		return pad .. raw
	end
	return raw .. pad
end

local function ArrowKey(row)
	if not row or not row.spawn or not row.zone then return nil end
	return string.format(
		"%s:%s:%.4f:%.4f:%s",
		tostring(row.id or row.questId or row.title or ""),
		tostring(row.zone),
		tonumber(row.spawn[1]) or 0,
		tonumber(row.spawn[2]) or 0,
		row.turnIn and "1" or "0"
	)
end

local function Slugify(title)
	title = tostring(title or ""):lower()
	title = title:gsub("[''`´]", "")
	title = title:gsub("&", " and ")
	title = title:gsub("[^%w]+", "-")
	title = title:gsub("^%-+", ""):gsub("%-+$", "")
	return title ~= "" and title or "quest"
end

local function WowheadQuestURL(questId, title)
	local id = tonumber(questId)
	if not id then return nil end
	return string.format("https://www.wowhead.com/forever/quest=%d/%s", id, Slugify(title))
end

local function NpcName(npcId)
	npcId = tonumber(npcId)
	if not npcId then return nil end
	local QuestieDB = Import("QuestieDB")
	if QuestieDB and QuestieDB.GetNPC then
		local ok, npc = pcall(function() return QuestieDB:GetNPC(npcId) end)
		if ok and npc and (npc.name or npc.Name) then
			return npc.name or npc.Name
		end
	end
	if QuestieDB and QuestieDB.QueryNPCSingle then
		local ok, name = pcall(QuestieDB.QueryNPCSingle, npcId, "name")
		if ok and type(name) == "string" then return name end
	end
	return "NPC " .. tostring(npcId)
end

local function FirstId(list)
	if type(list) ~= "table" then return nil end
	for _, v in pairs(list) do
		if type(v) == "number" then return v end
		if type(v) == "table" and type(v[1]) == "number" then return v[1] end
	end
	return nil
end

--- Build objective / how-to lines from Questie DB + live log.
local function FindQuestLogIndex(questId)
	questId = tonumber(questId) or questId
	if not questId or not GetNumQuestLogEntries or not GetQuestLogTitle then return nil end
	local n = GetNumQuestLogEntries() or 0
	for i = 1, n do
		local title, _, _, isHeader, _, _, _, qid = GetQuestLogTitle(i)
		qid = tonumber(qid) or qid
		if not isHeader and qid == questId then
			return i, title
		end
	end
	return nil
end

local function ObjectiveTypeLabel(rawType)
	if not rawType then return nil end
	local t = tostring(rawType):lower()
	if t == "monster" or t == "kill" or t == "npc" then return "Kill" end
	if t == "item" or t == "collect" then return "Collect" end
	if t == "object" or t == "gameobject" then return "Interact" end
	if t == "event" or t == "explore" or t == "area" then return "Explore" end
	if t == "reputation" or t == "rep" then return "Reputation" end
	if t == "player" or t == "talk" or t == "speak" then return "Talk" end
	return nil
end

local function AsCount(v)
	if type(v) == "number" then return v end
	if type(v) == "string" then return tonumber(v) end
	return nil
end

local function FormatObjectiveLine(text, have, need, rawType, done)
	text = tostring(text or ""):gsub("^%s+", ""):gsub("%s+$", "")
	if text == "" then return nil end
	local tag = ObjectiveTypeLabel(rawType)
	have = AsCount(have)
	need = AsCount(need)
	-- Blizzard text often already has "0/3 Soothing Spices" — keep it, stamp Kill/Collect in front
	local textHasCounts = text:find("%d+%s*/%s*%d+") ~= nil
	local body = text
	if need and need > 0 and not textHasCounts then
		body = string.format("%s: %d/%d", text, have or 0, need)
	end
	local prefix = tag and ("|cffffd37a" .. tag:upper() .. "|r  ") or "|cffffd37aOBJECTIVE|r  "
	if done then
		return prefix .. "|cff55ff55" .. body .. "|r"
	end
	return prefix .. "|cffffffff" .. body .. "|r"
end

--- Same source the Questie tracker uses — already has "0/3 Soothing Spices".
local function ObjectivesFromQuestLogCache(questId)
	local lines = {}
	questId = tonumber(questId) or questId
	local QuestLogCache = Import and Import("QuestLogCache")
	if not QuestLogCache or not QuestLogCache.TryGetQuest then return lines end
	local cached = QuestLogCache.TryGetQuest(questId)
	if not cached or type(cached.objectives) ~= "table" then return lines end
	local indices = {}
	for index in pairs(cached.objectives) do
		indices[#indices + 1] = index
	end
	table.sort(indices)
	for _, index in ipairs(indices) do
		local o = cached.objectives[index]
		if o then
			local line = FormatObjectiveLine(o.text, o.numFulfilled, o.numRequired, o.type, o.finished)
			if line then lines[#lines + 1] = line end
		end
	end
	return lines
end

--- Pull live objective text from the Blizzard quest log / Questie cache.
local function ObjectivesFromQuestLog(questId)
	questId = tonumber(questId) or questId
	local lines = ObjectivesFromQuestLogCache(questId)
	if #lines > 0 then return lines end

	if C_QuestLog and C_QuestLog.GetQuestObjectives and questId then
		local ok, objs = pcall(C_QuestLog.GetQuestObjectives, questId)
		if ok and type(objs) == "table" then
			for _, o in ipairs(objs) do
				local line = FormatObjectiveLine(
					o.text,
					o.numFulfilled,
					o.numRequired,
					o.type,
					o.finished
				)
				if line then lines[#lines + 1] = line end
			end
			if #lines > 0 then return lines end
		end
	end

	local idx = FindQuestLogIndex(questId)
	if not idx then return lines end

	local n = 0
	if GetNumQuestLeaderBoards then
		local ok, v = pcall(GetNumQuestLeaderBoards, idx)
		if ok then n = AsCount(v) or 0 end
	end
	if n <= 0 and GetNumQuestLeaderBoards then
		if SelectQuestLogEntry then pcall(SelectQuestLogEntry, idx) end
		local ok, v = pcall(GetNumQuestLeaderBoards)
		if ok then n = AsCount(v) or 0 end
	end
	for i = 1, n do
		local ok, text, otype, finished = pcall(GetQuestLogLeaderBoard, i, idx)
		if not ok or not text then
			ok, text, otype, finished = pcall(GetQuestLogLeaderBoard, i)
		end
		if ok and text and text ~= "" then
			local have, need = tostring(text):match("(%d+)%s*/%s*(%d+)")
			local line = FormatObjectiveLine(text, have, need, otype, finished)
			if line then lines[#lines + 1] = line end
		end
	end
	return lines
end

local function ObjectivesFromQuestie(live, q)
	local lines = {}
	local function pushObj(obj)
		if type(obj) ~= "table" then return end
		local text = obj.Description or obj.description or obj.Text or obj.text or obj.Name or obj.name
		if type(text) == "function" then
			local ok, v = pcall(text, obj)
			if ok then text = v end
		end
		local have = obj.Collected or obj.collected or obj.NumFulfilled or obj.numFulfilled
		local need = obj.Needed or obj.needed or obj.NumRequired or obj.numRequired
		local otype = obj.Type or obj.type or obj.ObjectiveType
		local done = obj.Completed or obj.completed or obj.finished
		if (not text or text == "") and obj.Id and otype then
			local label = ObjectiveTypeLabel(otype) or "Objective"
			text = label .. " #" .. tostring(obj.Id)
		end
		local line = FormatObjectiveLine(text, have, need, otype, done)
		if line then lines[#lines + 1] = line end
	end

	if live and live.Objectives then
		for _, obj in pairs(live.Objectives) do
			pushObj(obj)
		end
	end
	if #lines == 0 and live and live.SpecialObjectives then
		for _, obj in pairs(live.SpecialObjectives) do
			pushObj(obj)
		end
	end
	if #lines == 0 and q and q.ObjectiveData then
		for _, obj in ipairs(q.ObjectiveData) do
			pushObj(obj)
		end
	end
	return lines
end

local function CollectQuestDetails(row)
	local lines = {}
	local questId = row and row.id
	local QuestieDB = Import("QuestieDB")
	local q
	if QuestieDB and QuestieDB.GetQuest and questId then
		local ok, quest = pcall(function() return QuestieDB.GetQuest(questId) end)
		if ok then q = quest end
	end

	-- Live objectives from ActiveQuests if present
	local ActiveQuests = Import("ActiveQuests")
	local live = ActiveQuests and questId and ActiveQuests.GetQuest and ActiveQuests:GetQuest(questId)
	if not live and ActiveQuests and ActiveQuests.Get then
		local ok, a = pcall(function() return ActiveQuests.Get(questId) end)
		if ok and a then live = a.quest or a end
	end
	if not live and ActiveQuests and ActiveQuests.Iterate then
		for id, acceptance in ActiveQuests.Iterate() do
			if id == questId and acceptance and acceptance.quest then
				live = acceptance.quest
				break
			end
		end
	end

	local desc = q and (q.Description or q.objectivesText)
	if type(desc) == "table" then
		for _, line in ipairs(desc) do
			if type(line) == "string" and line ~= "" then
				lines[#lines + 1] = line
			end
		end
	elseif type(desc) == "string" and desc ~= "" then
		lines[#lines + 1] = desc
	end

	-- Prefer Blizzard log text (shows Collect/Kill + 0/12), then Questie
	local objLines = ObjectivesFromQuestLog(questId)
	if #objLines == 0 then
		objLines = ObjectivesFromQuestie(live, q)
	end

	local starter, finisher
	if q and q.Starts and q.Starts.NPC then
		starter = NpcName(FirstId(q.Starts.NPC))
	end
	if q and q.Finisher and q.Finisher.NPC then
		finisher = NpcName(FirstId(q.Finisher.NPC))
	elseif q and q.finishedBy and q.finishedBy[1] then
		finisher = NpcName(FirstId(q.finishedBy[1]))
	end

	return {
		description = lines,
		objectives = objLines,
		starter = starter,
		finisher = finisher, -- never fall back to kill-target spawn name
		quest = q,
		live = live,
	}
end

local COL_KEYS = { "lv", "prog", "dist", "xp", "gold", "item", "prio", "hard", "skip", "map" }

local TOP_N_MAX = 12 -- keep in sync with MAX_ROWS (list UI cap)

local function ClampTopN(n)
	n = math.floor(tonumber(n) or 8)
	if n < 1 then n = 1 end
	if n > TOP_N_MAX then n = TOP_N_MAX end
	return n
end

local function EnsureDB()
	if type(QuestRouteDB) ~= "table" then QuestRouteDB = {} end
	db = QuestRouteDB
	db.topN = ClampTopN(db.topN)
	db.setArrow = db.setArrow ~= false
	db.autoRefresh = db.autoRefresh ~= false -- refresh list when quest log changes
	db.chat = db.chat == true -- UI by default; /route chat on for spam in chat
	db.chain = db.chain ~= false -- greedy path: next stop from previous, not only from you
	-- near = chained path. gold / xp / ease reorder the unpinned list.
	if db.rankBy ~= "gold" and db.rankBy ~= "xp" and db.rankBy ~= "ease" then
		db.rankBy = "near"
	end
	-- true = row pick sticks through quest updates; false = next update returns to #1
	db.pinSticky = db.pinSticky ~= false
	-- Hard/Skip rows hidden from the list by default (still in db.marks; /route shelved to show)
	db.showShelved = db.showShelved == true
	-- Remember open/closed across /reload (accept bool or legacy 1)
	db.shown = db.shown == true or db.shown == 1
	-- Small-screen mode: one row, the current top quest
	db.minimized = db.minimized == true
	-- Details panel plate (off = text only over the world)
	db.detailPanelBg = db.detailPanelBg ~= false
	-- Extras start off. This once-clears the old defaults that had turned them on.
	if db.extrasDefaultOff ~= true then
		db.lootStackTotal = false
		db.repStanding = false
		db.mapLevels = false
		db.junkVendorTotal = false
		db.fishLevels = false
		db.auctionChat = false
		db.auctionChatSet = true
		db.extrasDefaultOff = true
	end
	-- That switch cleared extras already in use. Put those three back once.
	if db.extrasKeep ~= true then
		db.mapLevels = true
		db.lootStackTotal = true
		db.repStanding = true
		db.extrasKeep = true
	end
	db.lootStackTotal = db.lootStackTotal == true
	db.repStanding = db.repStanding == true
	db.mapLevels = db.mapLevels == true
	db.junkVendorTotal = db.junkVendorTotal == true
	db.fishLevels = db.fishLevels == true
	db.auctionChat = db.auctionChat == true
	db.point = db.point or "CENTER"
	db.rel = db.rel or "CENTER"
	db.x = db.x or 280
	db.y = db.y or 80
	if type(db.cols) ~= "table" then db.cols = {} end
	for _, k in ipairs(COL_KEYS) do
		if db.cols[k] == nil then db.cols[k] = true end
	end
	if type(db.marks) ~= "table" then db.marks = {} end
	-- Manual route order: quest id strings, front = do first
	if type(db.priority) ~= "table" then db.priority = {} end
end

-- ---------------------------------------------------------------------------
-- Optional loot chat: bags + bank counts under the loot line
-- ---------------------------------------------------------------------------

local lootStackFilterHooked = false

local function LootItemMaxStack(itemId)
	itemId = tonumber(itemId)
	if not itemId then return nil end
	if C_Item and C_Item.GetItemMaxStackSizeByID then
		local ok, n = pcall(C_Item.GetItemMaxStackSizeByID, itemId)
		if ok and type(n) == "number" and n > 0 then return n end
	end
	if GetItemInfo then
		local ok, _, _, _, _, _, _, _, maxStack = pcall(GetItemInfo, itemId)
		if ok and type(maxStack) == "number" and maxStack > 0 then return maxStack end
	end
	return nil
end

--- Bags only (includeBank=false). Bank-only = withBank - bags.
local function LootCount(itemId, includeBank)
	itemId = tonumber(itemId)
	if not itemId or not GetItemCount then return 0 end
	local ok, n = pcall(GetItemCount, itemId, includeBank and true or false)
	if ok and type(n) == "number" then return n end
	return 0
end

--- How many this loot line added (…|h[Silk Cloth]|h|rx2 → 2). Default 1.
local function LootQtyFromMessage(msg)
	local q = msg:match("|h|rx(%d+)")
		or msg:match("|h%[.-%]|h|rx(%d+)")
		or msg:match("|h%[.-%]|hx(%d+)")
		or msg:match("|r%s*x(%d+)")
		or msg:match("%]x(%d+)")
	return tonumber(q) or 1
end

--- Vendor unit price in copper (0 if unknown / no value).
local function LootUnitSell(itemId)
	itemId = tonumber(itemId)
	if not itemId or not GetItemInfo then return 0 end
	local ok, _n, _l, _q, _ilvl, _min, _type, _sub, _stack, _equip, _tex, sell =
		pcall(GetItemInfo, itemId)
	if ok and type(sell) == "number" and sell > 0 then return sell end
	return 0
end

-- Coin icons, same rules as the backpack: skip a denomination that is zero.
local function LootMoneyText(copper)
	copper = math.floor(tonumber(copper) or 0)
	if copper <= 0 then
		return "|cff9aa0a6----|r"
	end
	if GetCoinTextureString then
		local ok, text = pcall(GetCoinTextureString, copper, 14)
		if ok and type(text) == "string" and text ~= "" then return text end
	end
	local g = math.floor(copper / 10000)
	local s = math.floor((copper % 10000) / 100)
	local c = copper % 100
	local bits = {}
	if g > 0 then
		bits[#bits + 1] = string.format("|cffffd100%d|r|TInterface\\MoneyFrame\\UI-GoldIcon:0:0:2:0|t", g)
	end
	if s > 0 or (g > 0 and c > 0) then
		bits[#bits + 1] = string.format("|cffc7c7cf%d|r|TInterface\\MoneyFrame\\UI-SilverIcon:0:0:2:0|t", s)
	end
	if c > 0 or #bits == 0 then
		bits[#bits + 1] = string.format("|cffc8602e%d|r|TInterface\\MoneyFrame\\UI-CopperIcon:0:0:2:0|t", c)
	end
	return table.concat(bits, " ")
end

local function FilterLootStackTotal(_, _event, msg, ...)
	EnsureDB()
	if not db.lootStackTotal then return false end
	if type(msg) ~= "string" then return false end
	-- "(12 total)" is Loot Stack Total's tag. Still add bags / vend / ah under it.
	if msg:find(CHAT_MARK, 1, true) then return false end
	local itemId = tonumber(msg:match("|Hitem:(%d+)"))
	if not itemId then return false end
	local maxStack = LootItemMaxStack(itemId)
	-- Gear / uniques: skip. Unknown stack: only if we hold/loot enough to stack.
	if maxStack and maxStack < 2 then return false end
	local bagPre = LootCount(itemId, false)
	local withBankPre = LootCount(itemId, true)
	local bank = withBankPre - bagPre
	if bank < 0 then bank = 0 end
	local qty = LootQtyFromMessage(msg)
	-- CHAT_MSG_LOOT fires before bags update — GetItemCount is still pre-loot.
	local bags = bagPre + qty
	if bags <= 0 and bank <= 0 then return false end
	if not maxStack and (bags + bank) < 2 then return false end
	local held = bags + bank
	local unit = LootUnitSell(itemId)
	local est = unit > 0 and (unit * held) or 0
	-- Auctionator market unit × held (same basis as vendor column).
	local ah = 0
	local link = msg:match("(|Hitem:.-|h.-|h)")
	if Auctionator and Auctionator.API and Auctionator.API.v1 then
		local api = Auctionator.API.v1
		if link and api.GetAuctionPriceByItemLink then
			local ok, price = pcall(api.GetAuctionPriceByItemLink, "QuestRoute", link)
			if ok and type(price) == "number" and price > 0 then ah = price end
		end
		if ah <= 0 and api.GetAuctionPriceByItemID then
			local ok, price = pcall(api.GetAuctionPriceByItemID, "QuestRoute", itemId)
			if ok and type(price) == "number" and price > 0 then ah = price end
		end
	end
	local ahEst = ah > 0 and (ah * held) or 0
	-- Fixed-width fields (digit pads, not spaces) so pipes line up across loot rows.
	-- Chat fonts are proportional; spaces drift, digits stay much closer.
	return false, msg .. "|n" .. string.format(
		"   %s |cff9aa0a6bags|r|cffffffff%5d|r %s |cff9aa0a6bank|r|cffffffff%5d|r %s |cff9aa0a6vend|r%s %s |cff9aa0a6ah  |r%s",
		CHAT_MARK,
		bags,
		CHAT_PIPE,
		bank,
		CHAT_PIPE,
		LootMoneyText(est),
		CHAT_PIPE,
		LootMoneyText(ahEst)
	), ...
end

local function EnsureLootStackFilter()
	if lootStackFilterHooked then return end
	if not ChatFrame_AddMessageEventFilter then return end
	ChatFrame_AddMessageEventFilter("CHAT_MSG_LOOT", FilterLootStackTotal)
	lootStackFilterHooked = true
end

-- ---------------------------------------------------------------------------
-- Coin loot chat: the purse total under "You loot 3 Silver"
-- ---------------------------------------------------------------------------

-- Nested and hooked at load, so Core.lua gains no file-scope locals.
do
	-- The purse updates a moment after the loot line. Print the total once it has.
	local function ShowTotal()
		if type(GetMoney) ~= "function" then return end
		local ok, money = pcall(GetMoney)
		if not ok or type(money) ~= "number" then return end
		if issecretvalue and issecretvalue(money) then return end
		local chat = DEFAULT_CHAT_FRAME
		if chat and chat.AddMessage then
			chat:AddMessage("   " .. CHAT_MARK .. " |cff9aa0a6total|r " .. LootMoneyText(money))
		end
	end

	local waiting = false

	local function FilterCoinTotal(_, _event, msg)
		if type(msg) ~= "string" then return false end
		if issecretvalue and issecretvalue(msg) then return false end
		if waiting then return false end
		waiting = true
		if C_Timer and C_Timer.After then
			-- Coin picked up together prints one total.
			C_Timer.After(0.3, function()
				if waiting then
					waiting = false
					ShowTotal()
				end
			end)
		else
			waiting = false
			ShowTotal()
		end
		return false
	end

	local watch = CreateFrame("Frame")
	watch:SetScript("OnEvent", function()
		if not waiting then return end
		waiting = false
		ShowTotal()
	end)

	if ChatFrame_AddMessageEventFilter then
		ChatFrame_AddMessageEventFilter("CHAT_MSG_MONEY", FilterCoinTotal)
		pcall(watch.RegisterEvent, watch, "PLAYER_MONEY")
	end
end

-- ---------------------------------------------------------------------------
-- Optional rep chat: "...increased by 10. (Friendly 350/3000 — 12%)"
-- Helpers live in one closure so Core.lua stays under Lua's 200-local limit.
-- ---------------------------------------------------------------------------

local EnsureRepStandingFilter, DescribeWatchedRep
(function()
	local hooked = false

	local function readable(v)
		if v == nil then return nil end
		if issecretvalue and issecretvalue(v) then return nil end
		return v
	end

	local function standingLabel(standingID)
		standingID = tonumber(readable(standingID))
		if not standingID then return nil end
		local key = "FACTION_STANDING_LABEL" .. tostring(standingID)
		local label = _G[key]
		if type(label) == "string" and label ~= "" then return label end
		local names = {
			[1] = "Hated", [2] = "Hostile", [3] = "Unfriendly", [4] = "Neutral",
			[5] = "Friendly", [6] = "Honored", [7] = "Revered", [8] = "Exalted",
		}
		return names[standingID]
	end

	local function numFactions()
		if C_Reputation and C_Reputation.GetNumFactions then
			return C_Reputation.GetNumFactions() or 0
		end
		if GetNumFactions then return GetNumFactions() or 0 end
		return 0
	end

	local function factionRow(index)
		if C_Reputation and C_Reputation.GetFactionDataByIndex then
			local ok, d = pcall(C_Reputation.GetFactionDataByIndex, index)
			if ok and type(d) == "table" then
				local name = readable(d.name)
				return {
					name = type(name) == "string" and name or nil,
					standingID = tonumber(readable(d.reaction)),
					barMin = tonumber(readable(d.currentReactionThreshold)),
					barMax = tonumber(readable(d.nextReactionThreshold)),
					barValue = tonumber(readable(d.currentStanding)),
					isHeader = d.isHeader and true or false,
					isCollapsed = d.isCollapsed and true or false,
				}
			end
		end
		if GetFactionInfo then
			local ok, name, _desc, standingID, barMin, barMax, barValue, _a, _t, isHeader, isCollapsed =
				pcall(GetFactionInfo, index)
			if ok then
				name = readable(name)
				return {
					name = type(name) == "string" and name or nil,
					standingID = tonumber(readable(standingID)),
					barMin = tonumber(readable(barMin)),
					barMax = tonumber(readable(barMax)),
					barValue = tonumber(readable(barValue)),
					isHeader = isHeader and true or false,
					isCollapsed = isCollapsed and true or false,
				}
			end
		end
		return nil
	end

	local function standingFromData(d)
		if not d or d.isHeader or not d.name or not d.standingID then return nil end
		if not d.barMin or not d.barMax or not d.barValue then return nil end
		return d.standingID, d.barMin, d.barMax, d.barValue, d.name
	end

	local function matchInPanel(want)
		local partial
		local n = numFactions()
		for idx = 1, n do
			local standingID, barMin, barMax, barValue, name = standingFromData(factionRow(idx))
			if standingID and name then
				local lower = name:lower()
				if lower == want then
					return standingID, barMin, barMax, barValue, name
				end
				if not partial and (lower:find(want, 1, true) or want:find(lower, 1, true)) then
					partial = { standingID, barMin, barMax, barValue, name }
				end
			end
		end
		if partial then
			return partial[1], partial[2], partial[3], partial[4], partial[5]
		end
		return nil
	end

	local function findStanding(factionName)
		if type(factionName) ~= "string" or factionName == "" then return nil end
		local want = factionName:lower():gsub("%.%s*$", ""):gsub("%s+$", "")
		if want == "" then return nil end

		local standingID, barMin, barMax, barValue, name = matchInPanel(want)
		if standingID then return standingID, barMin, barMax, barValue, name end

		local n = numFactions()
		local i = 1
		local expanded = false
		while i <= n do
			local row = factionRow(i)
			if row and row.isHeader and row.isCollapsed and ExpandFactionHeader then
				pcall(ExpandFactionHeader, i)
				expanded = true
				n = numFactions()
			end
			i = i + 1
		end
		if expanded then
			standingID, barMin, barMax, barValue, name = matchInPanel(want)
			if standingID then return standingID, barMin, barMax, barValue, name end
		end

		if C_Reputation and C_Reputation.GetWatchedFactionData then
			local ok, d = pcall(C_Reputation.GetWatchedFactionData)
			if ok and type(d) == "table" then
				local wname = readable(d.name)
				if type(wname) == "string" and wname:lower() == want then
					return tonumber(readable(d.reaction)),
						tonumber(readable(d.currentReactionThreshold)),
						tonumber(readable(d.nextReactionThreshold)),
						tonumber(readable(d.currentStanding)),
						wname
				end
			end
		end
		return nil
	end

	local STANDING_COLOR = {
		[1] = "cc2222", -- Hated
		[2] = "ff4400", -- Hostile
		[3] = "ff8800", -- Unfriendly
		[4] = "ffcc33", -- Neutral
		[5] = "55dd55", -- Friendly
		[6] = "55bbff", -- Honored
		[7] = "cc88ff", -- Revered
		[8] = "ffd100", -- Exalted
	}

	local function miniBar(pct, color)
		local filled = math.floor((pct / 10) + 0.5)
		if filled < 0 then filled = 0 end
		if filled > 10 then filled = 10 end
		color = tostring(color or "aaaaaa")
		local r = tonumber(color:sub(1, 2), 16) or 170
		local g = tonumber(color:sub(3, 4), 16) or 170
		local b = tonumber(color:sub(5, 6), 16) or 170
		-- Chat fonts drop the block glyph and draw a cyan box, so the bar
		-- is a tinted texture. Filled squares use the standing color; empty
		-- squares keep that hue, darkened, so the track still reads as progress.
		local on = string.format("|TInterface\\Buttons\\WHITE8X8:14:14:0:0:8:8:0:8:0:8:%d:%d:%d|t", r, g, b)
		local off = string.format(
			"|TInterface\\Buttons\\WHITE8X8:14:14:0:0:8:8:0:8:0:8:%d:%d:%d|t",
			math.floor(r * 0.32 + 0.5),
			math.floor(g * 0.32 + 0.5),
			math.floor(b * 0.32 + 0.5)
		)
		local out = ""
		for i = 1, 10 do
			if i <= filled then
				out = out .. on
			else
				out = out .. off
			end
		end
		return out
	end

	local function formatProgress(standingID, barMin, barMax, barValue)
		barMin = tonumber(barMin) or 0
		barMax = tonumber(barMax) or 0
		barValue = tonumber(barValue) or 0
		local span = barMax - barMin
		if span <= 0 then return nil end
		local cur = barValue - barMin
		if cur < 0 then cur = 0 end
		if cur > span then cur = span end
		local pct = (cur / span) * 100
		local label = standingLabel(standingID) or "?"
		local color = STANDING_COLOR[tonumber(standingID)] or "aaaaaa"
		local curText = BreakUpLargeNumbers and BreakUpLargeNumbers(cur) or tostring(cur)
		local spanText = BreakUpLargeNumbers and BreakUpLargeNumbers(span) or tostring(span)
		-- Fixed columns: Standing(11)  cur(6)/span(6)  bar  pct(4)
		return string.format(
			"|cff%s%s|r  |cffffffff%s|r|cff666666/|r|cffbbbbbb%s|r  %s  |cff88e0b0%s|r",
			color,
			ChatFit(label, 11),
			ChatFit(curText, 6, true),
			ChatFit(spanText, 6),
			miniBar(pct, color),
			ChatFit(string.format("%.0f%%", pct), 4, true)
		)
	end

	local function parseFaction(msg)
		if type(msg) ~= "string" then return nil end
		local plain = msg:gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", "")
		local faction = plain:match("[Rr]eputation with (.+) increased by%s+%d+")
			or plain:match("[Rr]eputation with (.+) decreased by%s+%d+")
			or plain:match("[Rr]eputation with (.+) increased by")
			or plain:match("[Rr]eputation with (.+) decreased by")
			or plain:match("[Rr]eputation with (.+) increased")
			or plain:match("[Rr]eputation with (.+) decreased")
		if not faction then return nil end
		faction = faction:gsub("%.%s*$", ""):gsub("%s+$", "")
		faction = faction:gsub("%s+[Ii]ncreased by.*$", ""):gsub("%s+[Dd]ecreased by.*$", "")
		return faction
	end

	local function filter(_, _event, msg, ...)
		EnsureDB()
		if not db.repStanding then return false end
		if type(msg) ~= "string" then return false end
		if msg:find(CHAT_MARK, 1, true) or msg:find("|cffaaaaaa%(", 1, true) then return false end
		local faction = parseFaction(msg)
		if not faction then return false end
		local standingID, barMin, barMax, barValue = findStanding(faction)
		if not standingID then return false end
		local progress = formatProgress(standingID, barMin, barMax, barValue)
		if not progress then return false end
		-- Own line under the Blizzard message so columns stay readable
		return false, msg .. "|n" .. string.format("   %s %s", CHAT_MARK, progress), ...
	end

	DescribeWatchedRep = function()
		if not (C_Reputation and C_Reputation.GetWatchedFactionData) then return nil end
		local ok, d = pcall(C_Reputation.GetWatchedFactionData)
		if not ok or type(d) ~= "table" then return nil end
		local name = readable(d.name)
		local progress = formatProgress(
			tonumber(readable(d.reaction)),
			tonumber(readable(d.currentReactionThreshold)),
			tonumber(readable(d.nextReactionThreshold)),
			tonumber(readable(d.currentStanding))
		)
		if type(name) == "string" and progress then
			return string.format("|cffffffff%s|r  %s", name, progress)
		end
		return nil
	end

	-- Weapon Skills category, including Defense. Dual Wield has no rising rank.
	local WEAPON_SKILL_ID = {
		43, 44, 45, 46, 54, 55, 95, 136, 160, 162, 172, 173, 176, 226, 228, 229, 473,
	}
	local WEAPON_SKILL_NAME = {
		axes = true, ["two-handed axes"] = true, bows = true, guns = true,
		maces = true, ["two-handed maces"] = true, polearms = true, staves = true,
		swords = true, ["two-handed swords"] = true, daggers = true, thrown = true,
		crossbows = true, wands = true, ["fist weapons"] = true, unarmed = true,
		defense = true,
	}
	-- Professions and secondary skills that rise on use.
	local TRADE_SKILL_ID = {
		40, 129, 164, 165, 171, 182, 185, 186, 197, 202, 333, 356, 393, 633,
	}
	local TRADE_SKILL_NAME = {
		poisons = true, ["first aid"] = true, blacksmithing = true, leatherworking = true,
		alchemy = true, herbalism = true, cooking = true, mining = true,
		tailoring = true, engineering = true, enchanting = true, fishing = true,
		skinning = true, lockpicking = true,
	}

	local function skillRow(info)
		if type(info) ~= "table" or readable(info.isHeader) then return nil end
		local name = readable(info.name)
		if type(name) ~= "string" or name == "" then return nil end
		return {
			name = name,
			rank = tonumber(readable(info.rank)),
			maxRank = tonumber(readable(info.maxRank)),
			skillID = tonumber(readable(info.skillID)),
			category = tonumber(readable(info.skillLineCategoryID)),
		}
	end

	local function findSkill(skillName)
		if type(skillName) ~= "string" or skillName == "" then return nil end
		local want = skillName:lower()
		if C_SkillInfo and C_SkillInfo.GetNumSkillLines and C_SkillInfo.GetSkillLineInfo then
			local okCount, count = pcall(C_SkillInfo.GetNumSkillLines)
			count = okCount and tonumber(count) or 0
			for i = 1, count do
				local ok, info = pcall(C_SkillInfo.GetSkillLineInfo, i)
				local row = ok and skillRow(info) or nil
				if row and row.name:lower() == want then return row end
			end
		end
		if C_SkillInfo and C_SkillInfo.GetSkillLineInfoByID then
			local function byId(ids)
				for i = 1, #ids do
					local ok, info = pcall(C_SkillInfo.GetSkillLineInfoByID, ids[i])
					local row = ok and skillRow(info) or nil
					if row and row.name:lower() == want then return row end
				end
			end
			local row = byId(WEAPON_SKILL_ID) or byId(TRADE_SKILL_ID)
			if row then return row end
		end
		if GetNumSkillLines and GetSkillLineInfo then
			local okCount, count = pcall(GetNumSkillLines)
			count = okCount and tonumber(count) or 0
			for i = 1, count do
				local ok, name, header, _exp, rank, _temp, _mod, maxRank = pcall(GetSkillLineInfo, i)
				name = ok and readable(name) or nil
				if type(name) == "string" and not header and name:lower() == want then
					return {
						name = name,
						rank = tonumber(readable(rank)),
						maxRank = tonumber(readable(maxRank)),
					}
				end
			end
		end
		return nil
	end

	local function idIn(ids, skillID)
		if not skillID then return false end
		for i = 1, #ids do
			if ids[i] == skillID then return true end
		end
		return false
	end

	local function isWeaponSkill(row, skillName)
		if row and row.category == 6 then return true end
		if row and idIn(WEAPON_SKILL_ID, row.skillID) then return true end
		local want = type(skillName) == "string" and skillName:lower() or ""
		return WEAPON_SKILL_NAME[want] == true
	end

	local function isTradeSkill(row, skillName)
		if row and (row.category == 9 or row.category == 11) then return true end
		if row and idIn(TRADE_SKILL_ID, row.skillID) then return true end
		local want = type(skillName) == "string" and skillName:lower() or ""
		return TRADE_SKILL_NAME[want] == true
	end

	local function formatSkillProgress(name, rank, maxRank)
		rank = tonumber(rank)
		maxRank = tonumber(maxRank)
		if not rank or not maxRank or maxRank <= 1 then return nil end
		if rank < 0 then rank = 0 end
		if rank > maxRank then rank = maxRank end
		local pct = (rank / maxRank) * 100
		local color = "e0c36a"
		return string.format(
			"|cff%s%s|r  |cffffffff%s|r|cff666666/|r|cffbbbbbb%s|r  %s  |cff88e0b0%s|r",
			color,
			ChatFit(name, 18),
			ChatFit(tostring(rank), 4, true),
			ChatFit(tostring(maxRank), 4),
			miniBar(pct, color),
			ChatFit(string.format("%.0f%%", pct), 4, true)
		)
	end

	local function skillFilter(_, _event, msg, ...)
		if type(msg) ~= "string" then return false end
		if msg:find(CHAT_MARK, 1, true) then return false end
		local plain = msg:gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", "")
		local skillName, gained = plain:match("[Yy]our skill in (.+) has increased to (%d+)")
		if not skillName then
			skillName = plain:match("[Yy]our skill in (.+) has increased")
		end
		if not skillName then return false end
		skillName = skillName:gsub("%.%s*$", ""):gsub("%s+$", "")
		local row = findSkill(skillName)
		local weapon = isWeaponSkill(row, skillName)
		if not weapon and not isTradeSkill(row, skillName) then return false end
		local rank = tonumber(gained) or (row and row.rank)
		local maxRank = row and row.maxRank
		if (not maxRank or maxRank <= 1) and weapon then
			local level = tonumber(readable(UnitLevel("player"))) or 1
			maxRank = level * 5
		end
		local progress = formatSkillProgress(row and row.name or skillName, rank, maxRank)
		if not progress then return false end
		return false, msg .. "|n" .. string.format("   %s %s", CHAT_MARK, progress), ...
	end

	EnsureRepStandingFilter = function()
		if hooked then return end
		if not ChatFrame_AddMessageEventFilter then return end
		ChatFrame_AddMessageEventFilter("CHAT_MSG_COMBAT_FACTION_CHANGE", filter)
		pcall(ChatFrame_AddMessageEventFilter, "CHAT_MSG_SYSTEM", filter)
		pcall(ChatFrame_AddMessageEventFilter, "CHAT_MSG_SKILL", skillFilter)
		hooked = true
	end
end)()

local function ColVisible(key)
	EnsureDB()
	return db.cols[key] ~= false
end

local function SafeNumber(v)
	if type(v) ~= "number" then return nil end
	if issecretvalue and issecretvalue(v) then return nil end
	return v
end

local function PlayerLevel()
	return SafeNumber(UnitLevel("player")) or 1
end

local function MarkKey(questId)
	if questId == nil then return nil end
	return tostring(questId)
end

--- Returns "hard", "skip", or nil.
--- "hard" sticks until you clear it, or you gain HARD_CLEAR_LEVELS since marking
--- (do NOT clear just because you're already at the quest level — that's when you mark it).
local HARD_CLEAR_LEVELS = 3

local function GetQuestMark(questId, questLevel)
	EnsureDB()
	local key = MarkKey(questId)
	if not key then return nil end
	local m = db.marks[key]
	if not m then return nil end
	local kind, atLevel, markedQuestLevel
	if type(m) == "string" then
		kind, atLevel = m, nil
	elseif type(m) == "table" then
		kind, atLevel, markedQuestLevel = m.kind, m.atLevel, m.questLevel
	else
		return nil
	end
	if kind == "hard" then
		local pl = PlayerLevel()
		local at = SafeNumber(atLevel)
		local qlv = SafeNumber(questLevel) or SafeNumber(markedQuestLevel)
		-- Marked while underleveled, and you've now reached the quest level → retry
		if at and qlv and at < qlv and pl >= qlv then
			db.marks[key] = nil
			return nil
		end
		-- Same-level / blocked path: retry after a few levels
		if at and pl >= at + HARD_CLEAR_LEVELS then
			db.marks[key] = nil
			return nil
		end
	end
	if kind == "hard" or kind == "skip" then return kind end
	return nil
end

local function SetQuestMark(questId, kind, title, questLevel)
	EnsureDB()
	local key = MarkKey(questId)
	if not key then return end
	if not kind then
		db.marks[key] = nil
		return
	end
	db.marks[key] = {
		kind = kind,
		atLevel = PlayerLevel(),
		questLevel = SafeNumber(questLevel),
		title = title,
	}
end

local function ToggleQuestMark(questId, kind, title, questLevel)
	EnsureDB()
	-- Raw mark check (don't auto-expire while toggling off)
	local key = MarkKey(questId)
	local raw = key and db.marks[key]
	local cur
	if type(raw) == "string" then
		cur = raw
	elseif type(raw) == "table" then
		cur = raw.kind
	end
	if cur == kind then
		SetQuestMark(questId, nil)
		Print((kind == "hard" and "too hard" or "skip") .. " cleared: " .. tostring(title or questId))
		return nil
	end
	SetQuestMark(questId, kind, title, questLevel)
	if kind == "hard" then
		Print("marked too hard: " .. tostring(title or questId) .. " — off the route. Click Unshelve to put it back.")
	else
		Print("skipped: " .. tostring(title or questId) .. " — click Unskip to put it back.")
	end
	return kind
end

-- ---------------------------------------------------------------------------
-- Manual priority (promote / demote in the route table)
-- ---------------------------------------------------------------------------

local function EnsurePriority()
	EnsureDB()
	if type(db.priority) ~= "table" then db.priority = {} end
end

local function PriorityRank(questId)
	EnsurePriority()
	local key = MarkKey(questId)
	if not key then return nil end
	for i, id in ipairs(db.priority) do
		if tostring(id) == key then return i end
	end
	return nil
end

local function PriorityRemove(questId)
	EnsurePriority()
	local key = MarkKey(questId)
	if not key then return end
	for i = #db.priority, 1, -1 do
		if tostring(db.priority[i]) == key then
			table.remove(db.priority, i)
		end
	end
end

--- Left-click: add as #1, or bump one slot toward #1. Shift: force #1.
local function PriorityPromote(questId, toTop)
	EnsurePriority()
	local key = MarkKey(questId)
	if not key then return nil end
	local rank = PriorityRank(questId)
	if not rank then
		table.insert(db.priority, 1, key)
		return 1
	end
	if toTop or rank <= 1 then
		PriorityRemove(questId)
		table.insert(db.priority, 1, key)
		return 1
	end
	db.priority[rank], db.priority[rank - 1] = db.priority[rank - 1], db.priority[rank]
	return rank - 1
end

--- Right-click: bump toward end of priority list; off the list when last.
local function PriorityDemote(questId)
	EnsurePriority()
	local rank = PriorityRank(questId)
	if not rank then return nil end
	if rank >= #db.priority then
		PriorityRemove(questId)
		return nil
	end
	db.priority[rank], db.priority[rank + 1] = db.priority[rank + 1], db.priority[rank]
	return rank + 1
end

-- ---------------------------------------------------------------------------
-- Questie bridge
-- ---------------------------------------------------------------------------

local function QuestieReady()
	return Questie and Questie.API and Questie.API.isReady and QuestieLoader
end

Import = function(name)
	if not QuestieLoader then return nil end
	local ok, mod = pcall(function()
		return QuestieLoader:ImportModule(name)
	end)
	if ok then return mod end
	return nil
end

local function ObjectiveProgress(quest)
	local need, have = 0, 0
	for _, objective in pairs(quest.Objectives or {}) do
		if objective.Needed and objective.Needed > 0 then
			need = need + objective.Needed
			have = have + math.min(objective.Collected or 0, objective.Needed)
		end
	end
	for _, objective in pairs(quest.SpecialObjectives or {}) do
		if objective.Needed and objective.Needed > 0 then
			need = need + objective.Needed
			have = have + math.min(objective.Collected or 0, objective.Needed)
		end
	end
	if need <= 0 then
		-- No counted objectives: treat complete quests as done, else mid.
		local complete = quest.IsComplete and quest:IsComplete()
		if complete == 1 or quest.isComplete then return 1 end
		return 0.35
	end
	return have / need
end

local function IsTurnIn(quest)
	if not quest then return false end
	local complete = quest.IsComplete and quest:IsComplete()
	if complete == 1 or quest.isComplete == true or quest.isComplete == 1 then
		return true
	end
	-- Questie's flag can lag the log. The log is what shows "Ready for turn-in".
	local qid = quest.Id or quest.id or quest.questId
	local idx = FindQuestLogIndex(qid)
	if idx and GetQuestLogTitle then
		local _, _, _, _, _, isComplete = GetQuestLogTitle(idx)
		if isComplete == 1 then return true end
	end
	return false
end

local function QuestLevel(quest)
	local level = quest.level or quest.questLevel
	if type(level) == "number" and level > 0 then return level end
	return PlayerLevel()
end

-- Pathing band: do nearby quests up through +2; harder ones need a reason.
local ULTRA_LOCAL_YARDS = 500  -- under your feet — always beats a distant cluster
local NEARBY_YARDS = 1200   -- "you're basically there"
local LOCAL_YARDS = 2500    -- same zone / short hop
local CLUSTER_YARDS = 2000  -- other objectives that share this stop's neighborhood
local AT_HUB_YARDS = 700   -- standing at a flight master / town hub

local function LevelGapCost(quest, playerLevel)
	local gap = QuestLevel(quest) - playerLevel
	-- Soft penalty only past +2; +1/+2 are intentionally allowed
	if gap > 2 then return 55 * (gap - 2) end
	if gap < -7 then return 25 end
	return 0
end

--- Quest/NPC difficulty for pathing: elite tags, dungeon, elite NPC ranks vs your level.
--- Returns table attached to each route row.
local function AssessQuestDifficulty(quest, questId, playerLevel)
	local info = {
		tagId = nil,
		tagName = nil,
		eliteQuest = false,
		dungeon = false,
		raid = false,
		eliteNpc = false,
		npcRank = 0,
		npcLevel = nil,
		npcName = nil,
		severity = 0, -- 0 ok · 1 caution · 2 hard · 3 skip-for-now
		reason = nil,
	}
	playerLevel = playerLevel or PlayerLevel()
	local qLevel = QuestLevel(quest)
	local gap = qLevel - playerLevel

	local QuestieDB = Import and Import("QuestieDB")
	if QuestieDB and questId then
		if QuestieDB.GetQuestTagInfo then
			local ok, tagId, tagName = pcall(QuestieDB.GetQuestTagInfo, questId)
			if ok then
				info.tagId = tagId
				info.tagName = tagName
			end
		end
		if QuestieDB.IsGroupQuest and QuestieDB.IsGroupQuest(questId) then
			info.eliteQuest = true
		end
		if QuestieDB.IsDungeonQuest and QuestieDB.IsDungeonQuest(questId) then
			info.dungeon = true
		end
		if QuestieDB.IsRaidQuest and QuestieDB.IsRaidQuest(questId) then
			info.raid = true
		end
		-- Fallback: tag id 1 = Elite in Questie enum
		if info.tagId == 1 then info.eliteQuest = true end
		if info.tagId == 81 then info.dungeon = true end
		if info.tagId == 62 or info.tagId == 88 or info.tagId == 89 then info.raid = true end
	end

	-- Scan objective NPCs. Important: collect quests often list a rare elite
	-- (e.g. Zalas Witherbark) alongside normal farm mobs — that optional rare
	-- must NOT mark the whole quest "too hard to solo."
	-- Per objective: if any normal (rank 0) source exists, treat that objective
	-- as soloable; only required elites/bosses raise severity.
	local requiredElite = {
		rank = 0,
		level = nil,
		name = nil,
	}

	local function npcMeta(npcId)
		npcId = tonumber(npcId)
		if not npcId or not QuestieDB or not QuestieDB.QueryNPCSingle then return nil end
		local okR, rank = pcall(QuestieDB.QueryNPCSingle, npcId, "rank")
		rank = okR and tonumber(rank) or 0
		local okMax, maxLv = pcall(QuestieDB.QueryNPCSingle, npcId, "maxLevel")
		maxLv = okMax and tonumber(maxLv) or nil
		local okMin, minLv = pcall(QuestieDB.QueryNPCSingle, npcId, "minLevel")
		minLv = okMin and tonumber(minLv) or maxLv
		local okN, nName = pcall(QuestieDB.QueryNPCSingle, npcId, "name")
		return {
			rank = rank or 0,
			level = maxLv or minLv,
			name = (okN and nName) or nil,
		}
	end

	local function noteRequiredElite(meta)
		if not meta then return end
		-- rank: 1 elite, 2 rare elite, 3 boss, 4 rare (non-elite)
		if meta.rank ~= 1 and meta.rank ~= 2 and meta.rank ~= 3 then return end
		if meta.rank > (requiredElite.rank or 0)
			or (meta.rank == requiredElite.rank and meta.level and (not requiredElite.level or meta.level > requiredElite.level))
		then
			requiredElite.rank = meta.rank
			requiredElite.level = meta.level
			requiredElite.name = meta.name
		end
	end

	--- Score one objective's NPC set. Returns whether a normal farm source exists.
	local function scoreObjectiveNpcs(npcIds)
		local hasNormal = false
		local elites = {}
		for _, npcId in ipairs(npcIds) do
			local meta = npcMeta(npcId)
			if meta then
				if meta.rank == 0 or meta.rank == 4 then
					-- Normal or non-elite rare: viable solo farm
					hasNormal = true
				elseif meta.rank == 1 or meta.rank == 2 or meta.rank == 3 then
					elites[#elites + 1] = meta
				end
			end
		end
		if hasNormal then
			-- Optional elites/rares on this objective (Zalas for tusks) — ignore
			return
		end
		for _, meta in ipairs(elites) do
			noteRequiredElite(meta)
		end
	end

	local function scanObj(obj)
		if type(obj) ~= "table" then return end
		local ids = {}
		local otype = tostring(obj.Type or obj.type or ""):lower()
		if otype == "monster" or otype == "npc" or otype == "killcredit" then
			local id = obj.Id or obj.id
			if id then ids[#ids + 1] = id end
		end
		if obj.spawnList then
			for npcId in pairs(obj.spawnList) do
				ids[#ids + 1] = npcId
			end
		end
		if #ids > 0 then
			scoreObjectiveNpcs(ids)
		end
	end

	if quest then
		if quest.Objectives then
			for _, obj in pairs(quest.Objectives) do scanObj(obj) end
		end
		if quest.SpecialObjectives then
			for _, obj in pairs(quest.SpecialObjectives) do scanObj(obj) end
		end
		if quest.ObjectiveData then
			for _, obj in ipairs(quest.ObjectiveData) do scanObj(obj) end
		end
	end

	if requiredElite.rank > 0 then
		info.eliteNpc = true
		info.npcRank = requiredElite.rank
		info.npcLevel = requiredElite.level
		info.npcName = requiredElite.name
	end

	-- Severity vs your level
	if info.raid then
		info.severity = 3
		info.reason = "Raid quest"
	elseif info.dungeon then
		info.severity = 3
		info.reason = "Dungeon quest"
	elseif info.eliteNpc then
		local mobLv = info.npcLevel or qLevel
		local mobGap = mobLv - playerLevel
		local rankLabel = (info.npcRank == 3 and "Boss")
			or (info.npcRank == 2 and "Rare elite")
			or "Elite"
		if mobGap >= 2 or (info.npcRank >= 2 and mobGap >= 0) then
			info.severity = 3
			info.reason = string.format("%s %s (lv%s) — tough to solo at %d",
				rankLabel, tostring(info.npcName or "mob"), tostring(mobLv), playerLevel)
		elseif mobGap >= 0 or gap >= 1 then
			info.severity = 2
			info.reason = string.format("%s %s (lv%s)",
				rankLabel, tostring(info.npcName or "mob"), tostring(mobLv))
		else
			info.severity = 1
			info.reason = string.format("%s objective (on-level)", rankLabel)
		end
	elseif info.eliteQuest then
		if gap >= 2 then
			info.severity = 3
			info.reason = string.format("Elite quest +%d vs you", gap)
		elseif gap >= 0 then
			info.severity = 2
			info.reason = "Elite / group quest"
		else
			info.severity = 1
			info.reason = "Elite / group quest (below your level)"
		end
	elseif gap >= 4 then
		info.severity = 2
		info.reason = string.format("Quest level +%d vs you", gap)
	elseif gap >= 3 then
		info.severity = 1
		info.reason = string.format("Quest level +%d vs you", gap)
	end

	return info
end

local function DifficultyCost(diff)
	if not diff then return 0 end
	local s = diff.severity or 0
	if s >= 3 then return 320 end -- deprioritize hard elites / dungeons
	if s == 2 then return 160 end
	if s == 1 then return 55 end
	return 0
end

--- Prefer local on-level / slightly-above quests so we don't walk past a +1
--- for a distant turn-in (e.g. Sentry Point while heading across Dustwallow).
--- scale (0–1) dampens this when a denser cluster exists elsewhere.
local function NearbyLevelBonus(gap, yards, scale)
	yards = SafeNumber(yards)
	if not yards then return 0 end
	scale = scale or 1
	-- Too hard even if close: allow turn-ins elsewhere, not fresh combat at +4
	if gap > 2 then return 0 end
	local bonus = 0
	if yards <= NEARBY_YARDS then
		if gap >= 0 and gap <= 2 then
			bonus = 130 - 15 * gap
		else
			bonus = 70
		end
	elseif yards <= LOCAL_YARDS and gap >= -2 and gap <= 2 then
		bonus = 45 - 10 * math.max(0, gap)
	end
	return bonus * scale
end

--- Turn-ins are good, but a far turn-in should not outrank a nearby +1 objective.
local function TurnInBonus(yards)
	yards = SafeNumber(yards)
	if not yards then return 70 end
	if yards <= NEARBY_YARDS then return 130 end
	if yards <= LOCAL_YARDS then return 75 end
	if yards <= 4500 then return 35 end
	return 10
end

--- Unfinished kill/collect still on the ground near `fromWorld` (not ready to turn in).
--- Used so we finish the pack before a town round-trip.
local function CountLocalIncomplete(fromWorld, pool)
	local n, nearest = 0, nil
	if not fromWorld or not pool or not QuestRouteFlight or not QuestRouteFlight.Distance then
		return 0, nil
	end
	for _, row in ipairs(pool) do
		if not row.turnIn and not row.far and row.world then
			local d = QuestRouteFlight.Distance(fromWorld, row.world)
			if d and d <= CLUSTER_YARDS then
				n = n + 1
				if not nearest or d < nearest then nearest = d end
			end
		end
	end
	return n, nearest
end

--- How many other active objectives sit in this stop's neighborhood.
local function PrecomputeClusters(candidates)
	if not QuestRouteFlight or not QuestRouteFlight.Distance then
		for _, row in ipairs(candidates) do row.cluster = 0 end
		return
	end
	for _, row in ipairs(candidates) do
		local n = 0
		if row.world and not row.far then
			for _, other in ipairs(candidates) do
				if other ~= row and other.world and not other.far and other.id ~= row.id then
					local d = QuestRouteFlight.Distance(row.world, other.world)
					if d and d <= CLUSTER_YARDS then
						n = n + 1
					end
				end
			end
		end
		row.cluster = n
	end
end

--- Best cluster size among candidates (for dampening lonely nearby pulls).
local function MaxCluster(candidates)
	local best = 0
	for _, row in ipairs(candidates or {}) do
		if (row.cluster or 0) > best then best = row.cluster end
	end
	return best
end

--- Player / chain origin is next to a learned flight master.
local function HubContext(fromWorld)
	if not fromWorld or not QuestRouteFlight or not QuestRouteFlight.AtHub then
		return { atHub = false }
	end
	local at, hub, dist = QuestRouteFlight.AtHub(fromWorld, AT_HUB_YARDS)
	return {
		atHub = at and true or false,
		hub = hub,
		hubDist = dist,
		hubName = hub and hub.node and hub.node.taxi,
	}
end

-- ---------------------------------------------------------------------------
-- Combat focus — target mob matched to an active quest objective (any zone)
-- ---------------------------------------------------------------------------

local function ParseCreatureId(guid)
	if type(guid) ~= "string" then return nil end
	-- Creature-0-server-instance-zone-NPCID-spawn
	local id = guid:match("^Creature%-%d+%-%d+%-%d+%-%d+%-(%d+)%-")
	if not id then
		id = guid:match("^Creature%-%d+%-%d+%-%d+%-(%d+)%-")
	end
	if not id then
		id = guid:match("Creature%-.-%-(%d+)%-%x+$")
	end
	return tonumber(id)
end

local function QuestObjectiveMatchesTarget(quest, npcId, npcName)
	if not quest then return false end
	local nameLower = npcName and tostring(npcName):lower() or nil

	local function checkObj(obj)
		if type(obj) ~= "table" then return false end
		local otype = tostring(obj.Type or obj.type or ""):lower()
		local oid = tonumber(obj.Id or obj.id)
		if npcId and oid and oid == npcId then
			if otype == "" or otype == "monster" or otype == "npc" or otype == "killcredit" or otype == "item" then
				return true
			end
		end
		if npcId and obj.spawnList and obj.spawnList[npcId] then
			return true
		end
		local text = obj.Description or obj.description or obj.Text or obj.text or obj.Name
		if type(text) == "function" then
			local ok, v = pcall(text, obj)
			if ok then text = v end
		end
		if type(text) == "string" and nameLower and #nameLower > 2 then
			if text:lower():find(nameLower, 1, true) then
				return true
			end
		end
		return false
	end

	if quest.ObjectiveData then
		for _, obj in ipairs(quest.ObjectiveData) do
			if checkObj(obj) then return true end
		end
	end
	if quest.Objectives then
		for _, obj in pairs(quest.Objectives) do
			if checkObj(obj) then return true end
		end
	end
	if quest.SpecialObjectives then
		for _, obj in pairs(quest.SpecialObjectives) do
			if checkObj(obj) then return true end
		end
	end
	return false
end

local function FindQuestForTarget(npcId, npcName)
	-- Prefer matching against the current route rows first (fast + shelved-aware)
	if npcName and #lastRoute > 0 then
		local lower = npcName:lower()
		for _, row in ipairs(lastRoute) do
			if not row.mark and row.targetName and row.targetName:lower():find(lower, 1, true) then
				return row.id, row.title, row
			end
		end
	end

	local ActiveQuests = Import and Import("ActiveQuests")
	if not ActiveQuests or not ActiveQuests.Iterate then return nil end
	for questId, acceptance in ActiveQuests.Iterate() do
		local quest = acceptance and acceptance.quest
		if quest and QuestObjectiveMatchesTarget(quest, npcId, npcName) then
			if GetQuestMark(questId, QuestLevel(quest)) then
				-- shelved — still report match but caller may ignore
				return questId, quest.name or quest.Name, nil, true
			end
			local row
			for _, r in ipairs(lastRoute) do
				if r.id == questId then row = r break end
			end
			return questId, quest.name or quest.Name or ("Quest " .. tostring(questId)), row, false
		end
	end
	return nil
end

-- Only objectives this mob actually counts toward. Lives on combatFocus (Core is at the 200-local cap).
combatFocus.RefreshNeeds = function(questId)
	questId = tonumber(questId) or questId
	combatFocus.needsText = nil
	local bullets = {}
	if not questId then return bullets end
	local npcId = tonumber(combatFocus.npcId)
	local npcName = type(combatFocus.npcName) == "string" and combatFocus.npcName or nil
	local nameLower = npcName and npcName:lower() or nil

	local function cleanName(text)
		text = tostring(text or ""):gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", "")
		text = text:gsub("^%s+", ""):gsub("%s+$", "")
		text = text:gsub("^%u+%s+", "")
		text = text:gsub("^%d+%s*/%s*%d+%s+", "")
		text = text:gsub(":%s*%d+%s*/%s*%d+%s*$", "")
		text = text:gsub("%s+%d+%s*/%s*%d+%s*$", "")
		return (text:gsub("^%s+", ""):gsub("%s+$", ""))
	end

	local rows = {}
	local function push(name, have, need, done)
		name = cleanName(name)
		if name == "" then return end
		have, need = tonumber(have), tonumber(need)
		if have and need and need > 0 and have >= need then done = true end
		local key = name:lower()
		for i = 1, #rows do
			if rows[i].key == key then return end
		end
		rows[#rows + 1] = { key = key, name = name, have = have, need = need, done = done and true or false }
	end

	local function listed(spawnList)
		if not spawnList or not npcId then return false end
		return spawnList[npcId] ~= nil or spawnList[tostring(npcId)] ~= nil
	end

	local function consider(obj)
		if type(obj) ~= "table" or obj.IsSourceItem or obj.IsRequiredSourceItem then return end
		local otype = tostring(obj.Type or obj.type or ""):lower()
		local oid = tonumber(obj.Id or obj.id)
		local hit = false
		if otype == "item" or otype == "object" then
			hit = listed(obj.spawnList)
		else
			if npcId and oid and oid == npcId then hit = true end
			if not hit then hit = listed(obj.spawnList) end
			if not hit and nameLower and #nameLower > 2 then
				local text = obj.Description or obj.description or obj.Name or obj.name or obj.Text or obj.text or ""
				if type(text) == "function" then
					local ok, v = pcall(text, obj)
					text = ok and v or ""
				end
				if type(text) == "string" and text:lower():find(nameLower, 1, true) then hit = true end
			end
		end
		if not hit then return end
		local text = obj.Description or obj.description or obj.Name or obj.name or obj.Text or obj.text or ""
		if type(text) == "function" then
			local ok, v = pcall(text, obj)
			text = ok and v or ""
		end
		local have = obj.Collected or obj.collected or obj.NumFulfilled or obj.numFulfilled
		local need = obj.Needed or obj.needed or obj.NumRequired or obj.numRequired
		local done = obj.Completed or obj.completed or obj.finished
		if type(text) == "string" and (not have or not need) then
			local h, n = text:match("(%d+)%s*/%s*(%d+)")
			have, need = have or h, need or n
		end
		push(text, have, need, done)
	end

	local ActiveQuests = Import and Import("ActiveQuests")
	local quest
	if ActiveQuests and ActiveQuests.Get then
		local ok, acc = pcall(ActiveQuests.Get, questId)
		if ok and type(acc) == "table" then quest = acc.quest or acc end
	end
	if quest then
		if quest.Objectives then
			for _, obj in pairs(quest.Objectives) do consider(obj) end
		end
		if quest.ObjectiveData then
			for _, obj in pairs(quest.ObjectiveData) do consider(obj) end
		end
		if quest.SpecialObjectives then
			for _, obj in pairs(quest.SpecialObjectives) do consider(obj) end
		end
	end

	-- No structured hit: keep a log line only when it names this mob.
	if #rows == 0 and nameLower and #nameLower > 2 then
		local raw = ObjectivesFromQuestLog(questId)
		if type(raw) == "table" then
			for i = 1, #raw do
				local plain = tostring(raw[i]):gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", "")
				if plain:lower():find(nameLower, 1, true) then
					local have, need = plain:match("(%d+)%s*/%s*(%d+)")
					push(plain, have, need, have and need and tonumber(have) >= tonumber(need))
				end
			end
		end
	end

	table.sort(rows, function(a, b)
		if a.done ~= b.done then return not a.done end
		return a.name < b.name
	end)

	local pending
	for i = 1, #rows do
		local row = rows[i]
		local count = ""
		if row.have and row.need and row.need > 0 then
			count = string.format("%d/%d  ", row.have, row.need)
		end
		if row.done then
			bullets[#bullets + 1] = "|cff3dba7a•|r  |cff7dffa8" .. count .. row.name .. "|r"
		else
			bullets[#bullets + 1] = "|cffffcc66•|r  |cffffcc66" .. count .. "|r|cffffffff" .. row.name .. "|r"
			if not pending then pending = "|cffffcc66" .. count .. row.name .. "|r" end
		end
	end
	if pending then
		combatFocus.needsText = pending
	elseif #bullets > 0 then
		combatFocus.needsText = "|cff7dffa8done|r"
	end
	return bullets
end

local function ClearCombatFocus(silent)
	local had = combatFocus.questId
	combatFocus.questId = nil
	combatFocus.title = nil
	combatFocus.npcName = nil
	combatFocus.announced = nil
	combatFocus.needsText = nil
	combatFocus.npcId = nil
	if had and not silent and UpdateCombatFocusUI then
		UpdateCombatFocusUI()
	end
end

local function ApplyCombatFocus(questId, title, row, shelved)
	if shelved or not questId then return end
	-- The fight is over. Don't hold the arrow on the kill pack while the turn-in is right here.
	if row and row.turnIn then
		if combatFocus.questId == questId then
			ClearCombatFocus(true)
		end
		return
	end
	combatFocus.questId = questId
	combatFocus.title = title
	-- Promote arrow only when waypoints are on and nothing is manually pinned
	if WaypointsEnabled() and not arrowManual then
		if row then
			SetArrow(row, true, false, false)
		elseif lastRoute then
			for _, r in ipairs(lastRoute) do
				if r.id == questId and not r.mark then
					SetArrow(r, true, false, false)
					break
				end
			end
		end
	end
	local stamp = tostring(questId) .. "\0" .. tostring(combatFocus.npcId or combatFocus.npcName or "")
	if combatFocus.announced ~= stamp then
		combatFocus.announced = stamp
		local bullets = combatFocus.RefreshNeeds(questId)
		Print("|cff55ff88On task|r  |cffffffff" .. tostring(title) .. "|r")
		if type(combatFocus.npcName) == "string" and combatFocus.npcName ~= "" then
			Print("   |cff8ec8d8" .. combatFocus.npcName .. "|r")
		end
		if type(bullets) == "table" then
			for i = 1, #bullets do
				Print("   " .. bullets[i])
			end
		end
		if UIErrorsFrame and UIErrorsFrame.AddMessage then
			local flash = "|cff55ff88On task|r  " .. tostring(title)
			if combatFocus.needsText then flash = flash .. "   " .. combatFocus.needsText end
			UIErrorsFrame:AddMessage(flash, 0.45, 1, 0.8)
		end
	else
		combatFocus.RefreshNeeds(questId)
	end
	if UpdateCombatFocusUI then UpdateCombatFocusUI() end
end

local function EvaluateCombatFocus()
	if not UnitExists("target") or UnitIsDead("target") then
		-- Keep focus through combat even if you tab off briefly
		if combatFocus.questId and UnitAffectingCombat("player") then
			if UpdateCombatFocusUI then UpdateCombatFocusUI() end
			return
		end
		ClearCombatFocus(false)
		return
	end
	if UnitIsFriend("player", "target") then
		return
	end
	local guid = UnitGUID("target")
	local npcId = ParseCreatureId(guid)
	-- UnitName can be a secret value. Do not call the global SafeString; it is not ours and errors.
	local rawName = UnitName("target")
	local npcName = (type(rawName) == "string") and rawName or nil
	combatFocus.npcId = npcId
	combatFocus.npcName = npcName
	local questId, title, row, shelved = FindQuestForTarget(npcId, npcName)
	if questId and not shelved then
		ApplyCombatFocus(questId, title, row, false)
	elseif UnitAffectingCombat("player") and combatFocus.questId then
		-- Still fighting but tabbed onto something unrelated — keep prior focus
		if UpdateCombatFocusUI then UpdateCombatFocusUI() end
	else
		ClearCombatFocus(false)
	end
end

-- ---------------------------------------------------------------------------
-- Rewards (XP / gold / item) via Questie XP DB + quest log reward APIs
-- ---------------------------------------------------------------------------

local function FormatXP(xp)
	xp = SafeNumber(xp) or 0
	if xp <= 0 then return "—" end
	if xp >= 10000 then return string.format("%.1fk", xp / 1000) end
	if xp >= 1000 then return string.format("%.2fk", xp / 1000) end
	return tostring(math.floor(xp + 0.5))
end

local function FormatMoney(copper)
	copper = SafeNumber(copper) or 0
	if copper <= 0 then return "—" end
	if GetCoinTextureString then
		local ok, text = pcall(GetCoinTextureString, copper, 12)
		if ok and type(text) == "string" and text ~= "" then return text end
	end
	local g = math.floor(copper / 10000)
	local s = math.floor((copper % 10000) / 100)
	local c = copper % 100
	local coinG = "|TInterface\\MoneyFrame\\UI-GoldIcon:12:12:1:0|t"
	local coinS = "|TInterface\\MoneyFrame\\UI-SilverIcon:12:12:1:0|t"
	local coinC = "|TInterface\\MoneyFrame\\UI-CopperIcon:12:12:1:0|t"
	if g > 0 then
		if s > 0 then return string.format("%d%s %d%s", g, coinG, s, coinS) end
		return string.format("%d%s", g, coinG)
	end
	if s > 0 then
		if c > 0 then return string.format("%d%s %d%s", s, coinS, c, coinC) end
		return string.format("%d%s", s, coinS)
	end
	return string.format("%d%s", c, coinC)
end

--- True when a "name" is just a bare item id (uncached tooltip data).
local function LooksLikeBareItemId(name, itemId)
	if name == nil then return true end
	if type(name) == "number" then return true end
	if type(name) ~= "string" then return true end
	local trimmed = name:match("^%s*(.-)%s*$") or name
	if trimmed == "" then return true end
	if trimmed:match("^#?%d+$") then return true end
	if itemId and trimmed == tostring(itemId) then return true end
	return false
end

--- Resolve item id → name / link / icon via client cache, QuestieDB, AllTheThings.
--- onLoaded(meta) fires once if the client loads the item asynchronously.
local function ResolveItemMeta(itemId, onLoaded)
	itemId = tonumber(itemId)
	if not itemId or itemId <= 0 then return nil end

	local function pack(name, link, quality, tex, source)
		if LooksLikeBareItemId(name, itemId) then name = nil end
		if not name and not tex and not link then return nil end
		return {
			id = itemId,
			name = name,
			link = link,
			quality = SafeNumber(quality),
			tex = tex,
			source = source,
			label = name or ("Item #" .. tostring(itemId)),
		}
	end

	-- 1) Live client cache
	if GetItemInfo then
		local ok, name, link, quality, _, _, _, _, _, _, tex = pcall(GetItemInfo, itemId)
		if ok and name and not LooksLikeBareItemId(name, itemId) then
			return pack(name, link, quality, tex, "api")
		end
	end
	if C_Item and C_Item.GetItemInfo then
		local ok, name, link, quality, _, _, _, _, _, _, tex = pcall(C_Item.GetItemInfo, itemId)
		if ok and name and not LooksLikeBareItemId(name, itemId) then
			return pack(name, link, quality, tex, "c_item")
		end
	end
	if GetItemInfoInstant then
		local ok, name, _, quality, _, _, _, _, _, tex = pcall(GetItemInfoInstant, itemId)
		if ok and name and not LooksLikeBareItemId(name, itemId) then
			return pack(name, nil, quality, tex, "instant")
		end
	end
	if C_Item and C_Item.GetItemNameByID then
		local ok, name = pcall(C_Item.GetItemNameByID, itemId)
		if ok and name and not LooksLikeBareItemId(name, itemId) then
			local tex
			if C_Item.GetItemIconByID then
				local ok2, t = pcall(C_Item.GetItemIconByID, itemId)
				if ok2 then tex = t end
			end
			return pack(name, nil, nil, tex, "name_by_id")
		end
	end

	-- 2) Questie item DB (Forever-aware)
	local QuestieDB = Import and Import("QuestieDB")
	if QuestieDB and QuestieDB.GetItem then
		local ok, item = pcall(function() return QuestieDB:GetItem(itemId) end)
		if ok and item and item.name and not LooksLikeBareItemId(item.name, itemId) then
			local tex
			if GetItemIcon then
				local ok2, t = pcall(GetItemIcon, itemId)
				if ok2 then tex = t end
			end
			return pack(item.name, nil, nil, tex, "questie")
		end
	end

	-- 3) AllTheThings search
	local att = AllTheThings
	if att and att.SearchForObject then
		local ok, obj = pcall(att.SearchForObject, "itemID", itemId, "field")
		if (not ok or not obj) and att.SearchForObject then
			ok, obj = pcall(att.SearchForObject, "itemID", itemId, "key")
		end
		if ok and type(obj) == "table" then
			local name = obj.name or obj.text or obj.link
			if type(name) == "function" then
				local ok2, v = pcall(name, obj)
				if ok2 then name = v end
			end
			if type(name) == "string" and not LooksLikeBareItemId(name, itemId) then
				-- strip color codes / link wrappers for display
				name = name:gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", ""):gsub("|H.-|h%[(.-)%]|h", "%1"):gsub("%[", ""):gsub("%]", "")
				local tex = obj.icon or obj.texture
				return pack(name, obj.link, obj.quality or obj.rarity, tex, "att")
			end
		end
	end

	-- 4) Ask client to load, then refresh caller
	if onLoaded then
		if Item and Item.CreateFromItemID then
			local ok, itemObj = pcall(Item.CreateFromItemID, Item, itemId)
			if ok and itemObj and itemObj.ContinueOnItemLoad then
				pcall(function()
					itemObj:ContinueOnItemLoad(function()
						local meta = ResolveItemMeta(itemId, nil)
						if meta and onLoaded then onLoaded(meta) end
					end)
				end)
			end
		elseif C_Item and C_Item.RequestLoadItemDataByID then
			pcall(C_Item.RequestLoadItemDataByID, itemId)
			if C_Timer and C_Timer.After then
				C_Timer.After(0.35, function()
					local meta = ResolveItemMeta(itemId, nil)
					if meta and meta.name and onLoaded then onLoaded(meta) end
				end)
			end
		end
	end

	-- Icon-only fallback so the row still shows something
	local tex
	if C_Item and C_Item.GetItemIconByID then
		local ok, t = pcall(C_Item.GetItemIconByID, itemId)
		if ok then tex = t end
	elseif GetItemIcon then
		local ok, t = pcall(GetItemIcon, itemId)
		if ok then tex = t end
	end
	return pack(nil, nil, nil, tex, "id")
end

--- First item reward (fixed) or first choice item. Returns texture, name, itemId, isChoice.
local function GetQuestItemReward(questId)
	if not questId then return nil end
	local n = 0
	if GetNumQuestLogRewards then
		local ok, v = pcall(GetNumQuestLogRewards, questId)
		if ok then n = SafeNumber(v) or 0 end
	end
	if n > 0 and GetQuestLogRewardInfo then
		local ok, tex, name, _, _, _, itemId = pcall(GetQuestLogRewardInfo, 1, questId)
		if ok and (tex or itemId) then
			return tex, name, itemId, false
		end
	end
	local nc = 0
	if GetNumQuestLogChoices then
		local ok, v = pcall(GetNumQuestLogChoices, questId)
		if ok then nc = SafeNumber(v) or 0 end
	end
	if nc > 0 and GetQuestLogChoiceInfo then
		local ok, tex, name, _, _, _, itemId = pcall(GetQuestLogChoiceInfo, 1, questId)
		if ok and (tex or itemId) then
			return tex, name, itemId, true
		end
	end
	return nil
end

local function GetQuestRewards(questId)
	local xp, money = 0, 0
	local QuestXP = Import("QuestXP")
	if QuestXP and QuestXP.GetQuestLogRewardXP then
		local ok, v = pcall(function()
			return QuestXP:GetQuestLogRewardXP(questId, false)
		end)
		if ok then xp = SafeNumber(v) or 0 end
	elseif GetQuestLogRewardXP then
		local ok, v = pcall(GetQuestLogRewardXP, questId)
		if ok then xp = SafeNumber(v) or 0 end
	end

	if QuestXP and QuestXP.GetQuestRewardMoney then
		local ok, v = pcall(QuestXP.GetQuestRewardMoney, questId)
		if ok then money = SafeNumber(v) or 0 end
	elseif GetQuestLogRewardMoney then
		local ok, v = pcall(GetQuestLogRewardMoney, questId)
		if ok then money = SafeNumber(v) or 0 end
	end

	local tex, itemName, itemId, isChoice = GetQuestItemReward(questId)
	local meta = itemId and ResolveItemMeta(itemId, nil)
	if meta then
		if meta.name then itemName = meta.name end
		if meta.tex then tex = meta.tex end
	elseif LooksLikeBareItemId(itemName, itemId) then
		itemName = nil
	end
	if not tex and itemId and C_Item and C_Item.GetItemIconByID then
		local ok, t = pcall(C_Item.GetItemIconByID, itemId)
		if ok then tex = t end
	end
	if not tex and itemId and GetItemIcon then
		local ok, t = pcall(GetItemIcon, itemId)
		if ok then tex = t end
	end

	-- Usable / required quest item (Makeshift Bandages, etc.). Nested: 200-local cap.
	-- Prefer this over the reward icon in the table — same idea as Questie's tracker button.
	local useId, useTex, useName, useLink
	do
		local function finishUse(id, texHint)
			id = tonumber(id)
			if not id or id <= 0 then return end
			useId = id
			useTex = texHint
			local um = ResolveItemMeta(id, nil)
			if um then
				if um.name then useName = um.name end
				if um.tex then useTex = um.tex end
				useLink = um.link
			end
			if not useTex and C_Item and C_Item.GetItemIconByID then
				local ok, t = pcall(C_Item.GetItemIconByID, id)
				if ok then useTex = t end
			end
			if not useTex and GetItemIcon then
				local ok, t = pcall(GetItemIcon, id)
				if ok then useTex = t end
			end
		end

		if GetQuestLogSpecialItemInfo then
			local idx = FindQuestLogIndex(questId)
			if idx then
				local ok, link, icon = pcall(GetQuestLogSpecialItemInfo, idx)
				if ok and type(link) == "string" then
					finishUse(link:match("item:(%d+)"), icon)
				end
			end
		end

		if not useId then
			local ActiveQuests = Import and Import("ActiveQuests")
			local acceptance = ActiveQuests and ActiveQuests.Get and ActiveQuests.Get(questId)
			local quest = acceptance and (acceptance.quest or acceptance) or nil
			if type(quest) ~= "table" then
				local QP = Import and Import("QuestiePlayer")
				quest = QP and QP.currentQuestlog and QP.currentQuestlog[questId]
			end
			if type(quest) == "table" then
				if quest.sourceItemId then
					finishUse(quest.sourceItemId, nil)
				end
				if not useId and type(quest.requiredSourceItems) == "table" then
					for _, rid in pairs(quest.requiredSourceItems) do
						finishUse(rid, nil)
						if useId then break end
					end
				end
			end
		end
	end

	local showTex, showName, showId, showLink, showChoice, itemUse
	if useId or useTex then
		showTex, showName, showId, showLink = useTex, useName, useId, useLink
		showChoice, itemUse = false, true
	else
		showTex, showName, showId = tex, itemName, itemId
		showLink = meta and meta.link or nil
		showChoice, itemUse = isChoice and true or false, false
	end

	return {
		xp = xp,
		money = money,
		itemTex = showTex,
		itemName = showName,
		itemId = showId,
		itemLink = showLink,
		itemChoice = showChoice,
		itemUse = itemUse,
		hasItem = showTex ~= nil or showId ~= nil,
		rewardItemTex = tex,
		rewardItemName = itemName,
		rewardItemId = itemId,
		rewardItemLink = meta and meta.link or nil,
		rewardItemChoice = isChoice and true or false,
	}
end

local function AttachRewards(row)
	if not row or not row.id then return row end
	local r = GetQuestRewards(row.id)
	row.xp = r.xp
	row.money = r.money
	row.itemTex = r.itemTex
	row.itemName = r.itemName
	row.itemId = r.itemId
	row.itemLink = r.itemLink
	row.itemChoice = r.itemChoice
	row.itemUse = r.itemUse
	row.hasItem = r.hasItem
	row.rewardItemTex = r.rewardItemTex
	row.rewardItemName = r.rewardItemName
	row.rewardItemId = r.rewardItemId
	row.rewardItemLink = r.rewardItemLink
	row.rewardItemChoice = r.rewardItemChoice
	return row
end

--- Score a leg from `fromWorld` to this candidate.
--- ctx: { atHub, maxCluster, firstLeg } — abstract hub/cluster bias (any zone).
local function ScoreLeg(fromWorld, row, playerLevel, ctx)
	ctx = ctx or {}
	local travelYards = row.rawDist
	local travelMode, travelVia = "walk", nil
	local walkYards, flyYards = travelYards, nil

	if row.far then
		return 5000 + LevelGapCost({ level = row.level }, playerLevel), nil, "far", nil, nil, nil
	end

	if fromWorld and row.world and QuestRouteFlight and QuestRouteFlight.Estimate then
		local est = QuestRouteFlight.Estimate(fromWorld, row.world)
		if est and est.yards then
			travelYards = est.yards
			travelMode = est.mode or "walk"
			travelVia = est.via
			walkYards = est.walkYards
			flyYards = est.flyYards
		end
	elseif row.world and fromWorld and QuestRouteFlight and QuestRouteFlight.Distance then
		local d = QuestRouteFlight.Distance(fromWorld, row.world)
		if d then
			travelYards = d
			walkYards = d
		end
	end

	local qLevel = row.level or playerLevel
	local gap = qLevel - playerLevel
	local yards = travelYards or 50000
	local walk = walkYards or yards
	local cluster = row.cluster or 0
	local maxCluster = ctx.maxCluster or 0

	-- When a rich cluster exists elsewhere, don't let a lonely mid-range pin win —
	-- but NEVER dampen something under your feet (was sending people past 13yd stops).
	local nearbyScale = 1
	local underfoot = walk and walk <= ULTRA_LOCAL_YARDS
	if underfoot then
		nearbyScale = 1
	elseif maxCluster >= 2 and cluster == 0 and walk and walk <= LOCAL_YARDS then
		nearbyScale = 0.35
	elseif maxCluster >= 1 and cluster == 0 and walk and walk <= NEARBY_YARDS then
		nearbyScale = 0.55
	end

	-- Lower cost = do sooner. A finished quest has no fight left, elite tag or not.
	local cost = yards / 50
	cost = cost + LevelGapCost({ level = qLevel }, playerLevel)
	if not row.turnIn then
		cost = cost + DifficultyCost(row.difficulty)
	end
	cost = cost - NearbyLevelBonus(gap, walk, nearbyScale)
	cost = cost - 70 * (row.progress or 0)
	-- Incomplete hard elites: don't lead the route just because XP looks good
	if row.difficulty and (row.difficulty.severity or 0) >= 2 and not row.turnIn then
		cost = cost + 40
	end

	-- Standing on it / next block over: always before a cross-zone pack
	if underfoot then
		cost = cost - 300
		if walk <= 150 then
			cost = cost - 150
		elseif walk <= 300 then
			cost = cost - 80
		end
	end

	-- Density: one trip covers several objectives in the same neighborhood
	-- (skipped as a reason to leave ultra-local work — underfoot bonus already wins)
	if cluster > 0 and not underfoot then
		cost = cost - 40 * cluster
		if cluster >= 2 then
			cost = cost - 30 -- extra pull toward real packs
		end
	elseif cluster > 0 and underfoot then
		cost = cost - 20 * cluster -- still nice, but not the main signal
	end

	-- You're fighting this quest's mobs right now — keep it as the live focus.
	-- A ready turn-in is not a pack. Don't drag the route back to the corpses.
	if combatFocus.questId and row.id == combatFocus.questId and not row.turnIn then
		cost = cost - 250
	end

	local localInc = ctx.localIncomplete or 0

	if row.turnIn then
		cost = cost - TurnInBonus(yards)
		-- Next to the hand-in: do it. Low level and elite no longer matter.
		if walk and walk <= NEARBY_YARDS then
			cost = cost - 450
			if walk <= ULTRA_LOCAL_YARDS then
				cost = cost - 450
			end
		end
		if gap > 2 then
			cost = cost - LevelGapCost({ level = qLevel }, playerLevel)
		end
		-- Still have kill/collect next to you: don't yo-yo to town and back
		if localInc > 0 and walk and walk > NEARBY_YARDS then
			cost = cost + 110 + 35 * math.min(localInc, 3)
		elseif localInc > 0 and walk and walk > 500 then
			cost = cost + 50
		end
	elseif localInc > 0 and walk and walk <= CLUSTER_YARDS then
		-- Finish field work in this neighborhood before any turn-in trip
		cost = cost - (75 + 20 * math.min(localInc, 3))
		-- Low-level leftovers next to you still beat leaving for a turn-in
		if gap < 0 and walk <= NEARBY_YARDS then
			cost = cost - 40
		end
	end

	-- At a flight hub / town: grab local pickups & turn-ins before leaving,
	-- then prefer dense packs over a lonely short walk the other direction.
	if ctx.atHub and ctx.firstLeg then
		if walk and walk <= AT_HUB_YARDS + 500 then
			-- Yellow ! / town NPC right next to the flight master
			cost = cost - 180
		end
		-- Don't fly out to a pack while something underfoot is unfinished
		if underfoot then
			-- already heavily boosted above
		elseif travelMode == "fly" and cluster >= 1 then
			cost = cost - (90 + 20 * cluster)
		elseif travelMode == "walk" and cluster >= 2 then
			-- Same-hub zones (e.g. Theramore → west Dustwallow): no second FP,
			-- but the dense pack still beats a lonely south pin.
			cost = cost - (70 + 25 * cluster)
		elseif travelMode == "walk" and cluster == 0 and walk and walk > AT_HUB_YARDS and walk <= LOCAL_YARDS then
			cost = cost + 55 -- lonely spur away from hub
		end
	elseif travelMode == "fly" and cluster >= 1 and not underfoot then
		-- Even mid-route: flying into a pack is worth more than flying to a loner
		cost = cost - (40 + 15 * cluster)
	end

	return cost, travelYards, travelMode, travelVia, walkYards, flyYards
end

--- Greedy chain: always pick the best next stop from where the previous stop left you.
--- Uses cluster density + flight-hub context (zone-agnostic).
local function ChainOrder(candidates, startWorld, playerLevel)
	EnsureDB()
	PrecomputeClusters(candidates)
	local maxCl = MaxCluster(candidates)

	local function scoreAll(fromWorld, firstLeg, pool)
		local hub = HubContext(fromWorld)
		local localInc = CountLocalIncomplete(fromWorld, pool or candidates)
		local ctx = {
			atHub = hub.atHub,
			maxCluster = maxCl,
			firstLeg = firstLeg and true or false,
			hubName = hub.hubName,
			localIncomplete = localInc,
		}
		return ctx
	end

	if db.chain == false then
		local ctx = scoreAll(startWorld, true, candidates)
		for _, row in ipairs(candidates) do
			local cost, yards, mode, via, walk, fly = ScoreLeg(startWorld, row, playerLevel, ctx)
			row.cost = cost
			row.dist = yards
			row.travelMode = mode
			row.travelVia = via
			row.walkYards = walk
			row.flyYards = fly
		end
		table.sort(candidates, function(a, b) return (a.cost or 0) < (b.cost or 0) end)
		return candidates
	end

	local pool = {}
	for i = 1, #candidates do pool[i] = candidates[i] end
	local ordered = {}
	local cur = startWorld

	while #pool > 0 do
		local firstLeg = (#ordered == 0)
		-- Recompute clusters among remaining pool so density stays accurate
		PrecomputeClusters(pool)
		local ctx = scoreAll(cur, firstLeg, pool)
		ctx.maxCluster = MaxCluster(pool)

		local bestI, bestCost, bestYards, bestMode, bestVia, bestWalk, bestFly
		for i = 1, #pool do
			local cost, yards, mode, via, walk, fly = ScoreLeg(cur, pool[i], playerLevel, ctx)
			if not bestCost or cost < bestCost then
				bestI, bestCost = i, cost
				bestYards, bestMode, bestVia = yards, mode, via
				bestWalk, bestFly = walk, fly
			end
		end
		local pick = table.remove(pool, bestI)
		pick.cost = bestCost
		pick.dist = bestYards
		pick.travelMode = bestMode or pick.travelMode
		pick.travelVia = bestVia
		pick.walkYards = bestWalk
		pick.flyYards = bestFly
		pick.cluster = pick.cluster or 0
		pick.legIndex = #ordered + 1
		ordered[#ordered + 1] = pick
		if pick.world then
			cur = pick.world
		end
	end
	return ordered
end

--- Manual promotes first (db.priority order), then ChainOrder the rest from there.
local function ApplyManualPriority(active, playerWorld, playerLevel)
	EnsurePriority()
	local byId = {}
	for _, row in ipairs(active) do
		local k = MarkKey(row.id)
		if k then byId[k] = row end
		row.priority = nil
	end
	-- Drop finished / shelved / missing ids
	local cleaned = {}
	for _, id in ipairs(db.priority) do
		local k = tostring(id)
		if byId[k] then cleaned[#cleaned + 1] = k end
	end
	db.priority = cleaned
	if #cleaned == 0 then
		return ChainOrder(active, playerWorld, playerLevel)
	end

	local head, rest, inHead = {}, {}, {}
	for i, id in ipairs(cleaned) do
		local row = byId[id]
		if row then
			row.priority = i
			head[#head + 1] = row
			inHead[id] = true
		end
	end
	for _, row in ipairs(active) do
		local k = MarkKey(row.id)
		if not k or not inHead[k] then
			rest[#rest + 1] = row
		end
	end

	PrecomputeClusters(active)
	local maxCl = MaxCluster(active)
	local cur = playerWorld
	for i, row in ipairs(head) do
		local hub = HubContext(cur)
		local ctx = {
			atHub = hub.atHub,
			maxCluster = maxCl,
			firstLeg = (i == 1),
			hubName = hub.hubName,
			localIncomplete = CountLocalIncomplete(cur, active),
		}
		local cost, yards, mode, via, walk, fly = ScoreLeg(cur, row, playerLevel, ctx)
		row.cost = cost
		row.dist = yards
		row.travelMode = mode or row.travelMode
		row.travelVia = via
		row.walkYards = walk
		row.flyYards = fly
		row.cluster = row.cluster or 0
		row.legIndex = i
		if row.world then cur = row.world end
	end

	local tail = ChainOrder(rest, cur, playerLevel)
	for _, row in ipairs(tail) do
		head[#head + 1] = row
	end
	return head
end

function combatFocus.RankNote()
	EnsureDB()
	if db.rankBy == "gold" then return "by gold" end
	if db.rankBy == "xp" then return "by experience" end
	if db.rankBy == "ease" then return "by ease" end
	if db.chain == false then return "from you" end
	return "chained path"
end

--- Manual pins stay first. gold / xp / ease then reorder the rest.
--- near keeps the chained path from ApplyManualPriority.
function combatFocus.OrderByRank(rows, playerWorld, playerLevel)
	EnsureDB()
	local ordered = ApplyManualPriority(rows, playerWorld, playerLevel)
	local mode = db.rankBy
	if mode ~= "gold" and mode ~= "xp" and mode ~= "ease" then
		return ordered
	end
	local head, rest = {}, {}
	for i = 1, #ordered do
		local row = ordered[i]
		if row.priority then
			head[#head + 1] = row
		else
			rest[#rest + 1] = row
		end
	end
	local function metric(row)
		if mode == "gold" then
			return -(tonumber(row.money) or 0)
		end
		if mode == "xp" then
			return -(tonumber(row.xp) or 0)
		end
		local yards = tonumber(row.rawDist) or tonumber(row.dist) or 999999
		if row.far then yards = 999999 end
		-- A hand-in you can see is the easy move. Level and elite do not outrank it.
		if row.turnIn then
			local cost = yards / 25
			if yards <= 500 then
				cost = cost - 5000
			elseif yards <= 1200 then
				cost = cost - 3500
			elseif yards <= 2500 then
				cost = cost - 800
			else
				cost = cost + 1500
			end
			return cost
		end
		local diff = row.difficulty
		local sev = diff and tonumber(diff.severity) or 0
		local gap = (tonumber(row.level) or playerLevel or 1) - (playerLevel or 1)
		local cost = 800 + yards / 25 + sev * 400
		if gap > 2 then
			cost = cost + (gap - 2) * 80
		elseif gap > 0 then
			cost = cost + gap * 20
		elseif gap < -7 then
			cost = cost - 40
		end
		cost = cost - (tonumber(row.progress) or 0) * 90
		if diff and diff.dungeon then cost = cost + 280 end
		if diff and diff.raid then cost = cost + 420 end
		if diff and diff.eliteQuest then cost = cost + 120 end
		return cost
	end
	table.sort(rest, function(a, b)
		local ka, kb = metric(a), metric(b)
		if ka ~= kb then return ka < kb end
		local da = tonumber(a.rawDist) or tonumber(a.dist) or 999999
		local dbv = tonumber(b.rawDist) or tonumber(b.dist) or 999999
		if da ~= dbv then return da < dbv end
		return tostring(a.title or "") < tostring(b.title or "")
	end)
	for i = 1, #rest do
		head[#head + 1] = rest[i]
	end
	return head
end

--- Build scored rows from Questie ActiveQuests (walk vs fly aware, chained path).
local function BuildRouteQuestie()
	local ActiveQuests = Import("ActiveQuests")
	local DistanceUtils = Import("DistanceUtils")
	local ZoneDB = Import("ZoneDB")
	if not ActiveQuests or not DistanceUtils then
		return nil, "Questie modules not available yet — wait a few seconds after login"
	end

	local playerLevel = PlayerLevel()
	local playerWorld = QuestRouteFlight and QuestRouteFlight.PlayerWorld and QuestRouteFlight.PlayerWorld()
	local rows = {}

	for questId, acceptance in ActiveQuests.Iterate() do
		local quest = acceptance and acceptance.quest
		if quest then
			local turnIn = IsTurnIn(quest)
			local ok, spawn, zone, name, dist = pcall(DistanceUtils.GetNearestSpawnForQuest, quest)
			-- Log says ready, but Questie may still be pointing at the kill camp.
			if turnIn and quest.Finisher and DistanceUtils.GetNearestFinisherOrStarter then
				local okF, fSpawn, fZone, fName, fDist = pcall(DistanceUtils.GetNearestFinisherOrStarter, quest.Finisher)
				if okF and fSpawn and type(fDist) == "number" and fDist < 400000 then
					ok, spawn, zone, name, dist = true, fSpawn, fZone, fName, fDist
				end
			end
			-- Another continent comes back as 500000+. That is "far", not "no location".
			if ok and spawn and dist then
				local far = dist >= 400000
				local progress = ObjectiveProgress(quest)
				local qLevel = QuestLevel(quest)
				local difficulty = AssessQuestDifficulty(quest, questId, playerLevel)

				local objWorld
				local uiMap
				if ZoneDB and zone then
					local okMap, mapped = pcall(function() return ZoneDB:GetUiMapIdByAreaId(zone) end)
					uiMap = (okMap and mapped) or nil
					-- Forever may already use uiMapId as the spawn zone key
					if not uiMap and C_Map and C_Map.GetMapInfo then
						local okInfo, info = pcall(C_Map.GetMapInfo, zone)
						if okInfo and type(info) == "table" then uiMap = zone end
					end
				end
				if QuestRouteFlight and spawn and uiMap then
					objWorld = QuestRouteFlight.WorldFromMap(uiMap, spawn[1], spawn[2])
				end

				local zoneName
				if uiMap and C_Map and C_Map.GetMapInfo then
					local id, guard, fallback = uiMap, 0, nil
					while id and guard < 6 do
						local okInfo, info = pcall(C_Map.GetMapInfo, id)
						if not okInfo or type(info) ~= "table" or type(info.name) ~= "string" then break end
						if not fallback then fallback = info.name end
						local kind = info.mapType
						-- 3 is the zone. A cave or town map walks up until that name.
						if kind == 3 then
							zoneName = info.name
							break
						end
						if kind == 2 and not zoneName then zoneName = info.name end
						local parent = info.parentMapID
						if not parent or parent == 0 or parent == id then break end
						id = parent
						guard = guard + 1
					end
					if not zoneName then zoneName = fallback end
				end
				if (not zoneName or zoneName == "") and zone and C_Map and C_Map.GetAreaInfo then
					local okArea, areaName = pcall(C_Map.GetAreaInfo, zone)
					if okArea and type(areaName) == "string" and areaName ~= "" then
						zoneName = areaName
					end
				end

				rows[#rows + 1] = AttachRewards({
					id = questId,
					title = quest.name or quest.Name or ("Quest " .. tostring(questId)),
					rawDist = SafeNumber(dist),
					world = objWorld,
					level = qLevel,
					progress = progress,
					turnIn = turnIn,
					far = far or nil,
					travelMode = far and "far" or nil,
					spawn = spawn,
					zone = zone,
					uiMapId = uiMap,
					targetName = name,
					zoneName = zoneName,
					difficulty = difficulty,
				})
			elseif ok and dist and dist >= 400000 then
				rows[#rows + 1] = AttachRewards({
					id = questId,
					title = quest.name or quest.Name or ("Quest " .. tostring(questId)),
					rawDist = SafeNumber(dist),
					level = QuestLevel(quest),
					progress = ObjectiveProgress(quest),
					turnIn = IsTurnIn(quest),
					far = true,
					travelMode = "far",
					difficulty = AssessQuestDifficulty(quest, questId, playerLevel),
				})
			end
		end
	end

	-- Apply marks: hard/skip stay listed at the bottom but never enter the path
	local active, shelved = {}, {}
	for _, row in ipairs(rows) do
		local mark = GetQuestMark(row.id, row.level)
		row.mark = mark
		if mark then
			row.shelved = true
			shelved[#shelved + 1] = row
		else
			active[#active + 1] = row
		end
	end

	local ordered = combatFocus.OrderByRank(active, playerWorld, playerLevel)
	-- Annotate true distance-from-you (Dist column was showing chain-leg yards and
	-- looked like "13 yd away" when that was only 13 yd from the previous stop).
	if playerWorld and QuestRouteFlight then
		for _, row in ipairs(ordered) do
			if row.world then
				local est = QuestRouteFlight.Estimate and QuestRouteFlight.Estimate(playerWorld, row.world)
				if est and (est.walkYards or est.yards) then
					row.fromYouYards = est.walkYards or est.yards
					row.fromYouMode = est.mode
					row.fromYouTravel = est.yards
				elseif QuestRouteFlight.Distance then
					row.fromYouYards = QuestRouteFlight.Distance(playerWorld, row.world)
				end
			elseif not row.far and SafeNumber(row.rawDist) and SafeNumber(row.rawDist) < 400000 then
				row.fromYouYards = SafeNumber(row.rawDist)
			end
		end
	end
	table.sort(shelved, function(a, b)
		if a.mark ~= b.mark then return (a.mark or "") < (b.mark or "") end
		return (a.title or "") < (b.title or "")
	end)
	for _, row in ipairs(shelved) do
		ordered[#ordered + 1] = row
	end
	return ordered
end

-- Fallback without Questie: quest log titles + level only.
local function BuildRouteFallback()
	local playerLevel = PlayerLevel()
	local active, shelved = {}, {}
	local n = GetNumQuestLogEntries and GetNumQuestLogEntries() or 0
	for i = 1, n do
		local title, level, _, isHeader, _, isComplete, _, questID = GetQuestLogTitle(i)
		if title and not isHeader and questID then
			level = level or playerLevel
			local gap = level - playerLevel
			local cost = 100
			if gap > 3 then cost = cost + 80 * (gap - 3) end
			if gap < -7 then cost = cost + 25 end
			if isComplete == 1 then cost = cost - 120 end
			local mark = GetQuestMark(questID, level)
			local row = AttachRewards({
				id = questID,
				title = title,
				cost = cost,
				level = level,
				progress = isComplete == 1 and 1 or 0,
				turnIn = isComplete == 1,
				noCoords = true,
				mark = mark,
				shelved = mark and true or nil,
			})
			if mark then
				shelved[#shelved + 1] = row
			else
				active[#active + 1] = row
			end
		end
	end
	table.sort(active, function(a, b) return a.cost < b.cost end)
	active = combatFocus.OrderByRank(active, nil, playerLevel)
	for _, row in ipairs(shelved) do
		active[#active + 1] = row
	end
	return active
end

local function PlayerHasWorldCoords()
	local pw = QuestRouteFlight and QuestRouteFlight.PlayerWorld and QuestRouteFlight.PlayerWorld()
	return pw ~= nil
end

local function PlayerOnTaxi()
	return UnitOnTaxi and UnitOnTaxi("player") and true or false
end

--- True while the client hides your map position (flight path, some loading).
local function WaitingOnCoords()
	return PlayerOnTaxi() or not PlayerHasWorldCoords()
end

local function BuildRoute()
	EnsureDB()
	if QuestieReady() then
		local rows, err = BuildRouteQuestie()
		-- Empty while flying is normal: Questie distance needs your position.
		if rows and #rows == 0 and WaitingOnCoords() then
			local fb = BuildRouteFallback()
			if #fb > 0 then
				return fb, PlayerOnTaxi() and "taxi" or "no-coords"
			end
		end
		if rows then
			local mode = (db.rankBy == "gold" or db.rankBy == "xp" or db.rankBy == "ease") and db.rankBy
				or ((db.chain ~= false) and "chain" or "questie")
			if WaitingOnCoords() and #rows > 0 then
				-- Had some spawns but no self-position for Dist / chaining
				mode = PlayerOnTaxi() and "taxi" or "no-coords"
			end
			return rows, mode
		end
		return BuildRouteFallback(), "fallback:" .. tostring(err)
	end
	if WaitingOnCoords() then
		return BuildRouteFallback(), PlayerOnTaxi() and "taxi" or "no-coords"
	end
	return BuildRouteFallback(), "fallback"
end

-- ---------------------------------------------------------------------------
-- TomTom
-- ---------------------------------------------------------------------------

local qrWritingTomTom = false -- true while we AddWaypoint (so yield-hook ignores us)
local tomtomYieldHooked = false

local function WaypointIsLive(uid)
	if not uid or not TomTom then return false end
	if TomTom.IsValidWaypoint then
		local ok, valid = pcall(function() return TomTom:IsValidWaypoint(uid) end)
		return ok and valid and true or false
	end
	return false
end

local function ForgetArrowState()
	lastWaypoint = nil
	lastArrowKey = nil
	lastArrowQuestId = nil
	arrowManual = false
end

local function ClearArrow()
	if lastWaypoint and TomTom and TomTom.RemoveWaypoint and WaypointIsLive(lastWaypoint) then
		pcall(function() TomTom:RemoveWaypoint(lastWaypoint) end)
	end
	ForgetArrowState()
end

--- You (or another addon) placed a TomTom pin — stop overwriting it on auto-refresh.
local function YieldTomTomToUser()
	EnsureDB()
	if not WaypointsEnabled() then return end
	-- Remove only our pin; leave theirs alone
	if lastWaypoint and TomTom and TomTom.RemoveWaypoint and WaypointIsLive(lastWaypoint) then
		qrWritingTomTom = true
		pcall(function() TomTom:RemoveWaypoint(lastWaypoint) end)
		qrWritingTomTom = false
	end
	ForgetArrowState()
	db.setArrow = false
	if UpdatePinChrome then UpdatePinChrome() end
	if settingsUI and settingsUI.arrowCb then
		settingsUI.arrowCb:SetChecked(false)
	end
	Print("waypoints paused — kept your TomTom pin (press play to resume)")
end

local function EnsureTomTomYieldHook()
	if tomtomYieldHooked then return end
	if not (TomTom and TomTom.AddWaypoint) then return end
	tomtomYieldHooked = true
	hooksecurefunc(TomTom, "AddWaypoint", function()
		if qrWritingTomTom then return end
		if not WaypointsEnabled() then return end
		YieldTomTomToUser()
	end)
end

--- Drop our bookkeeping if the player wiped TomTom pins manually.
local function SanitizeArrowState()
	if lastWaypoint and not WaypointIsLive(lastWaypoint) then
		-- Pin gone, but remember which quest we were following so we can re-add #1 / pin
		lastWaypoint = nil
		lastArrowKey = nil
	end
end

--- Set TomTom crazy arrow. quiet=true skips chat (used by auto-refresh).
--- force=true always recreates even if we think we already point there.
--- manual=true marks a user pick (right-click /go) so auto-sync won't steal until that quest leaves.
SetArrow = function(row, quiet, force, manual)
	EnsureTomTomYieldHook()
	SanitizeArrowState()
	-- Auto population respects pause; right-click /go (manual) still allowed
	if not manual and not WaypointsEnabled() then
		return false
	end
	-- Manual route pick while paused: turn waypoints back on for this pin
	if manual and not WaypointsEnabled() then
		EnsureDB()
		db.setArrow = true
		if settingsUI and settingsUI.arrowCb then
			settingsUI.arrowCb:SetChecked(true)
		end
	end
	if not row or not row.spawn or not row.zone then
		if not quiet then
			AdviseNoMapPin(row)
		end
		return false
	end
	if not (TomTom and TomTom.AddWaypoint) then
		if not quiet then
			Print("TomTom not loaded — list only. Enable TomTom for the arrow.")
		end
		return false
	end
	local key = ArrowKey(row)
	if not force and key and key == lastArrowKey and lastWaypoint and WaypointIsLive(lastWaypoint) then
		lastArrowQuestId = row.id
		if manual then arrowManual = true end
		if UpdatePinChrome then UpdatePinChrome() end
		return true -- already pointing here; don't spam chat / TomTom
	end
	local uiMapId = ResolveUiMapId(row)
	if not uiMapId then
		if not quiet then
			Print("could not map zone id " .. tostring(row.zone or row.zoneName or "?"))
		end
		return false
	end
	row.uiMapId = uiMapId
	-- Remove old pin without wiping manual/auto intent mid-set
	if lastWaypoint and TomTom and TomTom.RemoveWaypoint and WaypointIsLive(lastWaypoint) then
		qrWritingTomTom = true
		pcall(function() TomTom:RemoveWaypoint(lastWaypoint) end)
		qrWritingTomTom = false
	end
	lastWaypoint = nil
	lastArrowKey = nil

	local x = row.spawn[1] / 100
	local y = row.spawn[2] / 100
	local title = (row.turnIn and "Turn in: " or "") .. row.title
	if row.targetName then title = title .. " (" .. row.targetName .. ")" end
	qrWritingTomTom = true
	local ok, uid = pcall(function()
		return TomTom:AddWaypoint(uiMapId, x, y, {
			title = title,
			crazy = true,
			persistent = false,
			minimap = true,
			world = true,
			silent = true, -- never announce into chat frame
			from = "QuestRoute",
		})
	end)
	qrWritingTomTom = false
	if ok and uid then
		lastWaypoint = uid
		lastArrowKey = key
		lastArrowQuestId = row.id
		arrowManual = manual and true or false
		if not quiet then
			Print("arrow → " .. title)
		end
		if UpdatePinChrome then UpdatePinChrome() end
		return true
	end
	if not quiet then
		Print("TomTom waypoint failed")
	end
	return false
end

--- true when a manual row pick should survive quest-log / route rebuilds
local function PinShouldStick()
	EnsureDB()
	return arrowManual and db.pinSticky ~= false
end

local function FirstActiveRouteRow()
	for _, row in ipairs(lastRoute or {}) do
		if row and not row.shelved and not row.mark then
			return row
		end
	end
	return nil
end

--- After route rebuild: drop stale pins, retarget moved objectives, or advance to #1.
--- force=true always recreates the #1 pin (Refresh / /route after wiping TomTom).
--- Sticky pin (option): keep row pick through updates. Soft pin: updates return to #1.
local function SyncWaypointAfterRoute(force)
	EnsureDB()
	SanitizeArrowState()
	-- Paused: never touch TomTom (even if we used to own a pin)
	if not WaypointsEnabled() then
		return
	end

	if not lastRoute or #lastRoute == 0 then
		ClearArrow()
		if detailUI and detailUI:IsShown() then COL.HideSafe(detailUI) end
		return
	end

	local target
	local pinnedStillThere = false
	-- Sticky mode: keep the user-chosen row (unless they Hard/Skip'd it). Soft mode / force: follow #1.
	if not force and PinShouldStick() and lastArrowQuestId then
		for _, row in ipairs(lastRoute) do
			if row.id == lastArrowQuestId and not row.shelved and not row.mark then
				target = row
				pinnedStillThere = true
				break
			end
		end
	end
	-- In combat on a matched quest: hold that focus over auto #1
	if not target and not force and combatFocus.questId and UnitAffectingCombat("player") then
		for _, row in ipairs(lastRoute) do
			if row.id == combatFocus.questId and not row.shelved and not row.mark then
				target = row
				break
			end
		end
	end
	-- Quest finished / abandoned / marked / soft pin → first active suggestion
	if not target then
		arrowManual = false
		target = FirstActiveRouteRow()
	end
	if not target then
		ClearArrow()
		return
	end

	-- Details panel: keep open while that quest exists (content refresh happens in ShowRoute)
	if detailUI and detailUI:IsShown() and detailUI.row and detailUI.row.id then
		local still = false
		for _, row in ipairs(lastRoute) do
			if row.id == detailUI.row.id then
				detailUI.row = row
				still = true
				break
			end
		end
		if not still then
			detailUI.stickyOpen = nil
			COL.HideSafe(detailUI)
		end
	end

	local keyChanged = ArrowKey(target) ~= lastArrowKey
	local questChanged = target.id ~= lastArrowQuestId
	local needForce = force or not pinnedStillThere or questChanged or keyChanged or not WaypointIsLive(lastWaypoint)
	if needForce then
		lastArrowKey = nil
	end
	-- Auto-follow never marks manual; preserve pin flag only when sticky + still on that quest
	SetArrow(target, not force, needForce, pinnedStillThere and PinShouldStick())
	if UpdatePinChrome then UpdatePinChrome() end
end

-- ---------------------------------------------------------------------------
-- Display (column table)
-- ---------------------------------------------------------------------------

local ui
local settingsUI
-- Lua 5.1: locals used before their definition must be forward-declared
local BuildUI, BuildSettings, ShowQuestDetails, ShowRoute, EnsureRefreshHook, HideRoute, HideQuestDetails

local ROW_H = 26
local HEADER_H = 18
local MAX_ROWS = TOP_N_MAX
local BASE_W = 280 -- # + quest + padding; optional cols add on
local COL = {
	numW = 28,
	questLeft = 34,
	pad = 6,
	gap = 4,
	bg = BurroSkin.bg,
	edge = BurroSkin.edge,
	text = BurroSkin.text,
	muted = BurroSkin.muted,
	heading = BurroSkin.heading,
	accent = BurroSkin.accent,
	line = BurroSkin.line,
	chip = BurroSkin.chip,
}

-- Not new chunk locals: Core.lua is at the 200-local cap.
-- Chip fill, hairline edge, gold hover. Never the red Blizzard close button.
function COL.HoverMark(b, on)
	if not b or not b.SetBackdropBorderColor then return end
	local e = on and COL.accent or COL.line
	local ink = on and COL.accent or COL.text
	b:SetBackdropBorderColor(e[1], e[2], e[3], 1)
	if b.label then b.label:SetTextColor(ink[1], ink[2], ink[3]) end
end

function COL.SkinWindow(frame, alpha)
	if not frame or not frame.SetBackdrop then return end
	local a = alpha
	if a == nil then a = COL.bg[4] end
	frame:SetBackdrop({
		bgFile = "Interface\\Buttons\\WHITE8X8",
		edgeFile = "Interface\\Tooltips\\UI-Tooltip-Border",
		edgeSize = 14,
		insets = { left = 3, right = 3, top = 3, bottom = 3 },
	})
	frame:SetBackdropColor(COL.bg[1], COL.bg[2], COL.bg[3], a)
	frame:SetBackdropBorderColor(COL.edge[1], COL.edge[2], COL.edge[3], a > 0 and 1 or 0)
	if frame.roundSolid then frame.roundSolid:Hide() end
end

function COL.BringUp(frame)
	if not frame then return end
	-- Do not call SetToplevel here. Doing it on a click makes this client close the world map.
	if frame.Raise then frame:Raise() end
end

function COL.Chip(frame)
	if not frame then return end
	local c, e = COL.chip, COL.line
	COL.Round(frame, c[1], c[2], c[3], 1, e[1], e[2], e[3], 1, 0)
	if frame.label then frame.label:SetTextColor(COL.text[1], COL.text[2], COL.text[3]) end
end

function COL.RememberRow(parent, row, text)
	parent.searchRows = parent.searchRows or {}
	row.search = text or ""
	parent.searchRows[#parent.searchRows + 1] = row
end

-- A settings heading with a hairline under it. Returns the next y.
function COL.SettingHead(parent, y, text)
	local row = CreateFrame("Frame", nil, parent)
	row:SetPoint("TOPLEFT", 2, y)
	row:SetPoint("RIGHT", parent, "RIGHT", -2, 0)
	row:SetHeight(26)
	row.kind = "head"
	local fs = row:CreateFontString(nil, "OVERLAY", "GameFontNormal")
	fs:SetPoint("TOPLEFT", 0, -2)
	fs:SetText(text)
	fs:SetTextColor(COL.heading[1], COL.heading[2], COL.heading[3])
	local line = row:CreateTexture(nil, "ARTWORK")
	line:SetHeight(1)
	line:SetPoint("BOTTOMLEFT", 0, 2)
	line:SetPoint("BOTTOMRIGHT", 0, 2)
	line:SetColorTexture(COL.line[1], COL.line[2], COL.line[3], 1)
	COL.RememberRow(parent, row, text)
	return y - 30
end

-- Name on the left, checkbox on the right, muted note under the name.
-- Returns the checkbox and the next y.
function COL.SettingCheck(parent, y, label, help)
	local row = CreateFrame("Frame", nil, parent)
	row:SetPoint("TOPLEFT", 2, y)
	row:SetPoint("RIGHT", parent, "RIGHT", -2, 0)
	row.kind = "check"
	local name = row:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
	name:SetPoint("TOPLEFT", 0, -2)
	name:SetText(label or "")
	name:SetTextColor(COL.text[1], COL.text[2], COL.text[3])
	local box = COL.Check(row)
	box:SetPoint("TOPRIGHT", -2, -2)
	box:SetHitRectInsets(-260, -2, -4, -8)
	local used = 28
	if type(help) == "string" and help ~= "" then
		local sub = row:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
		sub:SetPoint("TOPLEFT", 0, -16)
		sub:SetPoint("RIGHT", box, "LEFT", -14, 0)
		sub:SetJustifyH("LEFT")
		sub:SetWordWrap(true)
		sub:SetText(help)
		sub:SetTextColor(COL.muted[1], COL.muted[2], COL.muted[3])
		local h = sub:GetStringHeight() or 12
		if h < 12 then h = 12 end
		used = 18 + h + 10
	end
	row:SetHeight(used)
	COL.RememberRow(parent, row, (label or "") .. " " .. (help or ""))
	return box, y - used - 2
end

-- Fill + continuous 1px border. Uses WHITE8X8 backdrop so corners meet.
-- (The old Media/round.tga 9-slice left gaps at every corner on Forever.)
function COL.Round(frame, fr, fg, fb, fa, er, eg, eb, ea, _rad)
	if not frame then return end
	if frame.SetBackdrop then
		frame:SetBackdrop({
			bgFile = "Interface\\Buttons\\WHITE8X8",
			edgeFile = "Interface\\Buttons\\WHITE8X8",
			edgeSize = 1,
			insets = { left = 1, right = 1, top = 1, bottom = 1 },
		})
		frame:SetBackdropColor(fr, fg, fb, fa)
		frame:SetBackdropBorderColor(er, eg, eb, ea)
	end
	-- Hide any leftover 9-slice pieces from an older build in the same session.
	if frame.roundFill then
		for i = 1, #frame.roundFill do frame.roundFill[i]:Hide() end
	end
	if frame.roundEdge then
		for i = 1, #frame.roundEdge do frame.roundEdge[i]:Hide() end
	end
	frame.roundFill = nil
	frame.roundEdge = nil
	if not frame.roundSolid then
		local solid = frame:CreateTexture(nil, "BACKGROUND", nil, -8)
		solid:SetColorTexture(fr, fg, fb, fa)
		solid:SetPoint("TOPLEFT", 1, -1)
		solid:SetPoint("BOTTOMRIGHT", -1, 1)
		frame.roundSolid = solid
	else
		frame.roundSolid:SetColorTexture(fr, fg, fb, fa)
		frame.roundSolid:Show()
	end
end

function COL.RoundColors(frame, fr, fg, fb, fa, er, eg, eb, ea)
	if not frame then return end
	if frame.roundSolid then
		frame.roundSolid:SetColorTexture(fr, fg, fb, fa)
	end
	if frame.SetBackdropColor then
		frame:SetBackdropColor(fr, fg, fb, fa)
		frame:SetBackdropBorderColor(er, eg, eb, ea)
	end
	if frame.roundFill then
		for i = 1, #frame.roundFill do frame.roundFill[i]:SetVertexColor(fr, fg, fb, fa) end
	end
	if frame.roundEdge then
		for i = 1, #frame.roundEdge do frame.roundEdge[i]:SetVertexColor(er, eg, eb, ea) end
	end
end

function COL.Check(parent)
	local b = CreateFrame("Button", nil, parent)
	b:SetSize(14, 14)
	b:RegisterForClicks("LeftButtonUp")
	b:SetHitRectInsets(-4, -210, -4, -4)
	local edge = b:CreateTexture(nil, "BACKGROUND")
	edge:SetAllPoints()
	edge:SetColorTexture(1, 1, 1, 1)
	local bg = b:CreateTexture(nil, "BORDER")
	bg:SetPoint("TOPLEFT", 1, -1)
	bg:SetPoint("BOTTOMRIGHT", -1, 1)
	bg:SetColorTexture(1, 1, 1, 1)
	local mark = b:CreateTexture(nil, "ARTWORK")
	mark:SetPoint("CENTER", 0, 0)
	mark:SetSize(10, 10)
	mark:SetTexture("Interface\\AddOns\\QuestRoute\\Media\\check")
	b.edge, b.bg, b.mark = edge, bg, mark
	b.checked = false
	function b:GetChecked()
		return self.checked and true or false
	end
	function b:SetChecked(on)
		self.checked = on and true or false
		self:Paint()
	end
	function b:Paint()
		if self.checked then
			self.edge:SetVertexColor(COL.accent[1], COL.accent[2], COL.accent[3], 1)
			self.bg:SetVertexColor(0.29, 0.24, 0.16, 1)
			self.mark:SetVertexColor(0.98, 0.95, 0.88, 1)
			self.mark:Show()
		else
			self.edge:SetVertexColor(COL.line[1], COL.line[2], COL.line[3], 1)
			self.bg:SetVertexColor(COL.bg[1], COL.bg[2], COL.bg[3], 1)
			self.mark:Hide()
		end
	end
	local rawSet = b.SetScript
	function b:SetScript(event, handler)
		if event == "OnClick" and type(handler) == "function" then
			rawSet(self, event, function(self, ...)
				self:SetChecked(not self:GetChecked())
				return handler(self, ...)
			end)
		else
			rawSet(self, event, handler)
		end
	end
	b:HookScript("OnEnter", function(self)
		self.edge:SetVertexColor(COL.accent[1], COL.accent[2], COL.accent[3], 1)
	end)
	b:HookScript("OnLeave", function(self) self:Paint() end)
	b:SetChecked(false)
	return b
end

COL.menus = COL.menus or {}

function COL.CloseMenus()
	for i = 1, #COL.menus do
		if COL.menus[i] then COL.menus[i]:Hide() end
	end
end

-- Light popup, one row per entry. parent is only the owner; the menu itself sits on UIParent.
function COL.Menu(owner)
	local m = CreateFrame("Frame", nil, UIParent, "BackdropTemplate")
	m:SetFrameStrata("TOOLTIP")
	m:SetClampedToScreen(true)
	m:EnableMouse(true)
	m:Hide()
	m:SetBackdrop({
		bgFile = "Interface\\Buttons\\WHITE8X8",
		edgeFile = "Interface\\Buttons\\WHITE8X8",
		edgeSize = 1,
	})
	COL.SkinWindow(m, 0.98)
	m.rows = {}
	m.items = {}
	m.owner = owner
	COL.menus[#COL.menus + 1] = m
	function m:Clear()
		self.items = {}
	end
	function m:Add(text, onClick, icon, gap)
		self.items[#self.items + 1] = { text = text, click = onClick, icon = icon, gap = gap }
	end
	function m:Open(anchor)
		COL.CloseMenus()
		local y = -6
		for i = 1, #self.items do
			local item = self.items[i]
			local row = self.rows[i]
			if not row then
				row = CreateFrame("Button", nil, self)
				row:SetHeight(22)
				local bg = row:CreateTexture(nil, "BACKGROUND")
				bg:SetAllPoints()
				bg:SetColorTexture(COL.bg[1], COL.bg[2], COL.bg[3], 0)
				row.bg = bg
				local ic = row:CreateFontString(nil, "OVERLAY")
				ic:SetPoint("LEFT", 8, 0)
				row.icon = ic
				local lab = row:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
				lab:SetPoint("LEFT", 12, 0)
				lab:SetTextColor(COL.text[1], COL.text[2], COL.text[3])
				row.lab = lab
				local line = self:CreateTexture(nil, "ARTWORK")
				line:SetHeight(1)
				line:SetColorTexture(COL.line[1], COL.line[2], COL.line[3], 1)
				line:Hide()
				row.line = line
				row:SetScript("OnEnter", function(self)
					self.bg:SetColorTexture(0.21, 0.19, 0.15, 1)
				end)
				row:SetScript("OnLeave", function(self)
					self.bg:SetColorTexture(COL.bg[1], COL.bg[2], COL.bg[3], 0)
				end)
				self.rows[i] = row
			end
			if item.gap then
				y = y - 8
				row.line:ClearAllPoints()
				row.line:SetPoint("TOPLEFT", self, "TOPLEFT", 12, y + 4)
				row.line:SetPoint("RIGHT", self, "RIGHT", -12, 0)
				row.line:Show()
			else
				row.line:Hide()
			end
			row:ClearAllPoints()
			row:SetPoint("TOPLEFT", 6, y)
			row:SetPoint("RIGHT", self, "RIGHT", -6, 0)
			row.lab:SetText(item.text)
			row.lab:ClearAllPoints()
			if item.icon and SetIcon(row.icon, item.icon, 13) then
				row.icon:SetTextColor(COL.accent[1], COL.accent[2], COL.accent[3])
				row.icon:Show()
				row.lab:SetPoint("LEFT", 30, 0)
			else
				row.icon:Hide()
				row.lab:SetPoint("LEFT", 12, 0)
			end
			row:SetScript("OnClick", function()
				self:Hide()
				if item.click then item.click() end
			end)
			row:Show()
			y = y - 22
		end
		for i = #self.items + 1, #self.rows do
			self.rows[i]:Hide()
			if self.rows[i].line then self.rows[i].line:Hide() end
		end
		self:SetHeight(-y + 6)
		self:SetWidth(self.menuWidth or 168)
		self:ClearAllPoints()
		self:SetPoint("TOPLEFT", anchor, "BOTTOMLEFT", 0, -4)
		self:Show()
		self:Raise()
	end
	if COL.Stack and COL.Stack.Watch then COL.Stack.Watch(m, "menu") end
	return m
end

function COL.Drop(parent)
	local b = CreateFrame("Button", nil, parent, "BackdropTemplate")
	b:SetSize(148, 22)
	b:SetBackdrop({
		bgFile = "Interface\\Buttons\\WHITE8X8",
		edgeFile = "Interface\\Buttons\\WHITE8X8",
		edgeSize = 1,
	})
	COL.Chip(b)
	local lab = b:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
	lab:SetPoint("LEFT", 8, 0)
	lab:SetPoint("RIGHT", -16, 0)
	lab:SetJustifyH("LEFT")
	lab:SetTextColor(COL.text[1], COL.text[2], COL.text[3])
	b.value = lab
	-- Pixel caret. A font "v" sits too heavy in this row.
	local caret = {
		{ 7, 1, 1 },
		{ 5, 1, 0 },
		{ 3, 1, -1 },
		{ 1, 1, -2 },
	}
	for i = 1, #caret do
		local t = b:CreateTexture(nil, "OVERLAY")
		t:SetSize(caret[i][1], 1)
		t:SetPoint("RIGHT", -7, caret[i][3])
		t:SetColorTexture(COL.accent[1], COL.accent[2], COL.accent[3], 0.9)
	end
	b.menu = COL.Menu(b)
	function b:SetValue(text)
		self.value:SetText(text or "")
	end
	function b:SetChoices(list, current, onPick)
		self.menu:Clear()
		for i = 1, #list do
			local choice = list[i]
			local text, icon, gap = choice, nil, nil
			if type(choice) == "table" then
				text, icon, gap = choice[1], choice[2], choice[3]
			end
			self.menu:Add(tostring(text), function()
				self:SetValue(text)
				if onPick then onPick(text) end
			end, icon, gap)
		end
		self:SetValue(current)
	end
	b:SetScript("OnClick", function(self)
		if self.menu:IsShown() then
			self.menu:Hide()
		else
			self.menu:Open(self)
		end
	end)
	b:SetScript("OnEnter", function(self)
		COL.HoverMark(self, true)
	end)
	b:SetScript("OnLeave", function(self)
		COL.Chip(self)
	end)
	return b
end

function COL.MarkButton(parent, glyph)
	local b = CreateFrame("Button", nil, parent, "BackdropTemplate")
	b:SetSize(22, 22)
	b:EnableMouse(true)
	b:RegisterForClicks("LeftButtonUp")
	b:SetBackdrop({
		bgFile = "Interface\\Buttons\\WHITE8X8",
		edgeFile = "Interface\\Buttons\\WHITE8X8",
		edgeSize = 1,
	})
	COL.Chip(b)
	local lab = b:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
	lab:SetPoint("CENTER", 0, 1)
	lab:SetText(glyph or "x")
	lab:SetTextColor(COL.text[1], COL.text[2], COL.text[3])
	b.label = lab
	b:SetFontString(lab)
	local hi = b:CreateTexture(nil, "HIGHLIGHT")
	hi:SetAllPoints()
	hi:SetColorTexture(COL.accent[1], COL.accent[2], COL.accent[3], 0.12)
	b:SetScript("OnEnter", function(self) COL.HoverMark(self, true) end)
	b:SetScript("OnLeave", function(self) COL.HoverMark(self, false) end)
	return b
end

--- Hide fails in combat once a frame has a secure child (quest item buttons).
function COL.HideSafe(frame)
	if not frame then return end
	if InCombatLockdown and InCombatLockdown() and frame.IsProtected and frame:IsProtected() then
		return
	end
	frame:Hide()
end

--- Same mark as COL.MarkButton, but the click hides the parent from secure code so it works in combat.
function COL.SecureHideButton(parent, glyph)
	local b = CreateFrame("Button", nil, parent, "SecureHandlerClickTemplate,BackdropTemplate")
	b:SetSize(22, 22)
	b:EnableMouse(true)
	b:RegisterForClicks("AnyUp")
	b:SetBackdrop({
		bgFile = "Interface\\Buttons\\WHITE8X8",
		edgeFile = "Interface\\Buttons\\WHITE8X8",
		edgeSize = 1,
	})
	COL.Chip(b)
	local lab = b:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
	lab:SetPoint("CENTER", 0, 1)
	lab:SetText(glyph or "x")
	lab:SetTextColor(COL.text[1], COL.text[2], COL.text[3])
	b.label = lab
	b:SetFontString(lab)
	local hi = b:CreateTexture(nil, "HIGHLIGHT")
	hi:SetAllPoints()
	hi:SetColorTexture(COL.accent[1], COL.accent[2], COL.accent[3], 0.12)
	b:SetScript("OnEnter", function(self) COL.HoverMark(self, true) end)
	b:SetScript("OnLeave", function(self) COL.HoverMark(self, false) end)
	if b.SetFrameRef then
		b:SetFrameRef("panel", parent)
		b:SetAttribute("_onclick", [[
			local panel = self:GetFrameRef("panel")
			if panel then panel:Hide() end
			local extra = self:GetFrameRef("extra")
			if extra then extra:Hide() end
		]])
	end
	return b
end

--- Bind a SecureActionButton to use a bag item (quest bandages, etc.).
--- Left-click uses when wantUse and the item is owned; otherwise caller handles click.
function COL.SetItemUseButton(btn, itemId, wantUse)
	if not btn then return false end
	itemId = tonumber(itemId)
	local count = 0
	if itemId and GetItemCount then
		local ok, n = pcall(GetItemCount, itemId)
		if ok then count = tonumber(n) or 0 end
	end
	local canUse = wantUse and itemId and count > 0
	btn._qrUse = canUse and true or false
	btn._qrUseId = canUse and itemId or nil
	if InCombatLockdown and InCombatLockdown() then
		return canUse
	end
	if btn.SetAttribute then
		if canUse then
			btn:SetAttribute("type1", "item")
			btn:SetAttribute("item1", "item:" .. tostring(itemId))
		else
			btn:SetAttribute("type1", nil)
			btn:SetAttribute("item1", nil)
		end
	end
	return canUse
end

--- Use a quest item from the description. The description stays a normal frame so it can close in combat.
function COL.UseOwnedItem(itemId)
	itemId = tonumber(itemId)
	if not itemId then return end
	if InCombatLockdown and InCombatLockdown() then return end
	local slots = GetContainerNumSlots
	local slotId = GetContainerItemID
	local use = UseContainerItem
	if not slots and C_Container then
		slots = C_Container.GetContainerNumSlots
		slotId = C_Container.GetContainerItemID
		use = C_Container.UseContainerItem
	end
	if slots and slotId and use then
		for bag = 0, 4 do
			local n = slots(bag) or 0
			for slot = 1, n do
				if slotId(bag, slot) == itemId then
					use(bag, slot)
					return
				end
			end
		end
	end
	if UseItemByName and GetItemInfo then
		local name = GetItemInfo(itemId)
		if name then UseItemByName(name) end
	end
end

function COL.PanelButton(parent)
	local b = CreateFrame("Button", nil, parent, "BackdropTemplate")
	b:SetSize(80, 22)
	b:EnableMouse(true)
	b:RegisterForClicks("LeftButtonUp")
	b:SetBackdrop({
		bgFile = "Interface\\Buttons\\WHITE8X8",
		edgeFile = "Interface\\Buttons\\WHITE8X8",
		edgeSize = 1,
	})
	COL.Chip(b)
	local lab = b:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
	lab:SetPoint("CENTER", 0, 0)
	lab:SetTextColor(COL.text[1], COL.text[2], COL.text[3])
	b.label = lab
	b:SetFontString(lab)
	b:SetNormalFontObject(GameFontHighlightSmall)
	b:SetDisabledFontObject(GameFontDisableSmall)
	local hi = b:CreateTexture(nil, "HIGHLIGHT")
	hi:SetAllPoints()
	hi:SetColorTexture(COL.accent[1], COL.accent[2], COL.accent[3], 0.12)
	b:SetScript("OnEnter", function(self)
		if self:IsEnabled() then COL.HoverMark(self, true) end
	end)
	b:SetScript("OnLeave", function(self)
		if self:IsEnabled() then COL.HoverMark(self, false) end
	end)
	b:SetScript("OnDisable", function(self)
		COL.RoundColors(self, 0.10, 0.095, 0.08, 0.55, 0.18, 0.17, 0.15, 0.6)
		if self.label then self.label:SetTextColor(COL.muted[1], COL.muted[2], COL.muted[3]) end
	end)
	b:SetScript("OnEnable", function(self)
		COL.Chip(self)
	end)
	return b
end
-- Optional columns (right side). width + label + justify
local COL_DEFS = {
	{ key = "lv", label = "Lv", width = 28, justify = "RIGHT" },
	{ key = "prog", label = "Prog", width = 52, justify = "CENTER" },
	{ key = "dist", label = "Dist", width = 78, justify = "RIGHT" },
	{ key = "xp", label = "XP", width = 52, justify = "RIGHT" },
	{ key = "gold", label = "Gold", width = 108, justify = "RIGHT" },
	{ key = "item", label = "Item", width = 28, justify = "CENTER" },
	{ key = "prio", label = "Prio", width = 46, justify = "CENTER", prio = true },
	{ key = "hard", label = "Hard", width = 36, justify = "CENTER", mark = "hard" },
	{ key = "skip", label = "Skip", width = 36, justify = "CENTER", mark = "skip" },
	{ key = "map", label = "Map", width = 36, justify = "CENTER" },
}

local function YardsText(d)
	if not d then return "?" end
	if d >= 1000 then return string.format("%.1fk", d / 1000) end
	return string.format("%.0f", d)
end

local function DistText(row)
	if row.far or row.travelMode == "far" then return "far" end
	if row.noCoords then return "?" end
	-- From you (not chain-leg) so "walk 13" means 13 yd from where you stand
	local yards = row.fromYouYards or row.dist
	if not yards then return "?" end
	local mode = row.fromYouMode or row.travelMode
	if mode == "fly" then
		return "fly " .. YardsText(row.fromYouTravel or yards)
	end
	return "walk " .. YardsText(yards)
end

local function ProgText(row)
	if row.turnIn then return "TURN" end
	return string.format("%d%%", math.floor((row.progress or 0) * 100))
end

local function FormatChatHeader()
	return string.format(
		"%s |cff6a7a88%s %s %s %s %s %s %s %s %s %s %s %s|r",
		CHAT_MARK,
		ChatFit("#", 2, true),
		ChatFit("Quest", 26),
		CHAT_PIPE,
		ChatFit("Lv", 2, true),
		CHAT_PIPE,
		ChatFit("Prog", 5, true),
		CHAT_PIPE,
		ChatFit("Dist", 10, true),
		CHAT_PIPE,
		ChatFit("XP", 6, true),
		CHAT_PIPE,
		ChatFit("Gold", 8, true)
	)
end

local function FormatChatRow(i, row)
	local prog = row.turnIn and "|cff55ff55TURN|r"
		or string.format("|cffffff88%3d%%|r", math.floor((row.progress or 0) * 100))
	local item = row.hasItem and " |cff88ccffI|r" or ""
	return string.format(
		"%s |cff9aa0a6%s|r |cffffffff%s|r %s |cffbbbbbb%s|r %s %s %s |cff7eb6ff%s|r %s |cff88ff88%s|r %s |cffffd100%s|r%s",
		CHAT_MARK,
		ChatFit(tostring(i), 2, true),
		ChatFit(row.title or "?", 26),
		CHAT_PIPE,
		ChatFit(tostring(row.level or 0), 2, true),
		CHAT_PIPE,
		ChatFit(prog, 5, true),
		CHAT_PIPE,
		ChatFit(DistText(row), 10, true),
		CHAT_PIPE,
		ChatFit(FormatXP(row.xp), 6, true),
		CHAT_PIPE,
		ChatFit(FormatMoney(row.money), 8, true),
		item
	)
end

--- Visible optional columns from the right: { key, width, rightEdge }
local function VisibleColLayout()
	local layout = {}
	local x = COL.pad + ((COL.Pod and COL.Pod.gutter) or 0)
	for i = #COL_DEFS, 1, -1 do
		local def = COL_DEFS[i]
		local folded = COL.Pod and COL.Pod.hideCol and COL.Pod.hideCol[def.key]
		if ColVisible(def.key) and not folded then
			layout[#layout + 1] = {
				key = def.key,
				label = def.label,
				width = def.width,
				justify = def.justify,
				right = -x,
			}
			x = x + def.width + COL.gap
		end
	end
	-- reverse so left-to-right order among visible
	local ordered = {}
	for i = #layout, 1, -1 do
		ordered[#ordered + 1] = layout[i]
	end
	local totalExtra = x - COL.pad
	if #layout > 0 then totalExtra = totalExtra - COL.gap end
	return ordered, totalExtra
end

local function FrameWidthForCols()
	local _, extra = VisibleColLayout()
	return math.max(BASE_W + extra + 40, 360)
end

local function LayoutColumns()
	if not ui then return end
	if COL.Pod and COL.Pod.Prep then COL.Pod.Prep() end
	local ordered = VisibleColLayout()

	-- Header labels
	if ui.headerLabels then
		for _, fs in pairs(ui.headerLabels) do fs:Hide() end
	end
	ui.headerLabels = ui.headerLabels or {}
	local byKey = {}
	for _, def in ipairs(COL_DEFS) do
		local fs = ui.headerLabels[def.key]
		if not fs then
			fs = ui.header:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
			fs:SetTextColor(COL.muted[1], COL.muted[2], COL.muted[3])
			ui.headerLabels[def.key] = fs
		end
		byKey[def.key] = fs
		fs:Hide()
	end
	for _, col in ipairs(ordered) do
		local fs = byKey[col.key]
		fs:ClearAllPoints()
		fs:SetText(col.label)
		fs:SetJustifyH(col.justify)
		fs:SetWidth(col.width)
		fs:SetPoint("RIGHT", col.right, 0)
		fs:Show()
	end

	-- Row cells
	for _, btn in ipairs(ui.rows) do
		local questRight
		for _, def in ipairs(COL_DEFS) do
			local cell = btn.cells and btn.cells[def.key]
			if cell then
				if cell.text then cell.text:Hide() end
				if cell.icon then cell.icon:Hide() end
				if cell.empty then cell.empty:Hide() end
				if cell.btn then cell.btn:Hide() end
				if cell.down then cell.down:Hide() end
			end
		end
		for _, col in ipairs(ordered) do
			local cell = btn.cells[col.key]
			if cell then
				if col.key == "item" then
					-- Anchor inside the Item column (col.right), not the row's far-right edge
					local cx = col.right - col.width / 2
					if cell.btn then
						cell.btn:ClearAllPoints()
						cell.btn:SetPoint("CENTER", btn, "RIGHT", cx, 0)
						cell.btn:SetSize(math.max(col.width, 22), 22)
						cell.btn:SetFrameLevel((btn:GetFrameLevel() or 1) + 6)
						cell.btn:Show()
					elseif cell.icon then
						cell.icon:ClearAllPoints()
						cell.icon:SetPoint("CENTER", btn, "RIGHT", cx, 0)
					end
					if cell.empty then
						cell.empty:ClearAllPoints()
						cell.empty:SetJustifyH("CENTER")
						cell.empty:SetWidth(col.width)
						cell.empty:SetPoint("CENTER", btn, "RIGHT", cx, 0)
					end
				elseif col.key == "prio" then
					local level = (btn:GetFrameLevel() or 1) + 6
					if cell.down then
						cell.down:ClearAllPoints()
						cell.down:SetPoint("RIGHT", btn, "RIGHT", col.right, 0)
						cell.down:SetSize(18, 18)
						cell.down:SetFrameLevel(level)
						cell.down:Show()
					end
					if cell.btn then
						cell.btn:ClearAllPoints()
						if cell.down then
							cell.btn:SetPoint("RIGHT", cell.down, "LEFT", -2, 0)
						else
							cell.btn:SetPoint("RIGHT", btn, "RIGHT", col.right, 0)
						end
						cell.btn:SetSize(18, 18)
						cell.btn:SetFrameLevel(level)
						cell.btn:Show()
					end
				elseif col.key == "hard" or col.key == "skip" or col.key == "map" then
					if cell.btn then
						cell.btn:ClearAllPoints()
						cell.btn:SetPoint("RIGHT", col.right + 2, 0)
						cell.btn:SetWidth(col.width - 2)
						cell.btn:SetFrameLevel((btn:GetFrameLevel() or 1) + 5)
						cell.btn:Show()
					end
				elseif cell.text then
					cell.text:ClearAllPoints()
					cell.text:SetJustifyH(col.justify)
					cell.text:SetWidth(col.width)
					cell.text:SetPoint("RIGHT", col.right, 0)
					cell.text:Show()
				end
				local leftEdge = col.right - col.width
				if not questRight or leftEdge < questRight then
					questRight = leftEdge
				end
			end
		end
		-- Quest fills until leftmost optional column
		btn.quest:ClearAllPoints()
		btn.quest:SetPoint("LEFT", COL.questLeft, 0)
		if questRight then
			btn.quest:SetPoint("RIGHT", questRight - 8, 0)
		else
			local right = -COL.pad
			if COL.Pod and COL.Pod.foldActions then right = -((COL.Pod.gutter or 26)) end
			btn.quest:SetPoint("RIGHT", right, 0)
		end
	end
end

local function PaintRow(btn, index, row)
	btn.index = index
	btn.row = row
	if not row then
		btn:Hide()
		if btn.more then btn.more:Hide() end
		return
	end
	btn:Show()
	btn.num:SetText(tostring(index))
	local title = row.title or "?"
	local prio = row.priority or PriorityRank(row.id)
	row.priority = prio
	if prio then
		title = string.format("|cff7dffb0[P%d]|r %s", prio, title)
	end
	if row.difficulty and (row.difficulty.severity or 0) >= 3 and not row.turnIn then
		title = "|cffff6655[Hard]|r " .. title
	elseif row.difficulty and not row.turnIn and (row.difficulty.eliteQuest or row.difficulty.eliteNpc) then
		title = "|cffffaa55[Elite]|r " .. title
	end
	if type(row.zoneName) == "string" and row.zoneName ~= "" then
		title = title .. "   |cff9aa0a6" .. row.zoneName .. "|r"
	end
	btn.quest:SetText(title)

	local cells = btn.cells
	if cells.lv and cells.lv.text then
		cells.lv.text:SetText(tostring(row.level or "?"))
	end
	if cells.prog and cells.prog.text then
		cells.prog.text:SetText(ProgText(row))
		if row.turnIn then
			cells.prog.text:SetTextColor(0.4, 1, 0.45)
		else
			cells.prog.text:SetTextColor(1, 0.92, 0.45)
		end
	end
	if cells.dist and cells.dist.text then
		cells.dist.text:SetText(DistText(row))
		if row.travelMode == "fly" then
			cells.dist.text:SetTextColor(0.45, 0.95, 0.65)
		else
			cells.dist.text:SetTextColor(0.55, 0.75, 1)
		end
	end
	if cells.xp and cells.xp.text then
		cells.xp.text:SetText(FormatXP(row.xp))
	end
	if cells.gold and cells.gold.text then
		cells.gold.text:SetText(FormatMoney(row.money))
	end
	if cells.item then
		if ColVisible("item") then
			local hasIcon = row.hasItem and row.itemTex
			if cells.item.btn then
				cells.item.btn.row = row
				cells.item.btn.itemId = row.itemId
				cells.item.btn.itemLink = row.itemLink
				cells.item.btn.itemName = row.itemName
				cells.item.btn.itemUse = row.itemUse and true or false
				COL.SetItemUseButton(cells.item.btn, row.itemId, row.itemUse == true)
				if hasIcon and cells.item.icon then
					cells.item.icon:SetTexture(row.itemTex)
					cells.item.icon:SetTexCoord(0.07, 0.93, 0.07, 0.93)
					cells.item.icon:Show()
					cells.item.empty:Hide()
					cells.item.btn:Show()
					cells.item.btn:Enable()
				else
					if cells.item.icon then cells.item.icon:Hide() end
					cells.item.empty:Show()
					cells.item.btn:Show()
					cells.item.btn:Enable() -- still opens details even with no icon
				end
			elseif cells.item.icon then
				if hasIcon then
					cells.item.icon:SetTexture(row.itemTex)
					cells.item.icon:SetTexCoord(0.07, 0.93, 0.07, 0.93)
					cells.item.icon:Show()
					cells.item.empty:Hide()
				else
					cells.item.icon:Hide()
					cells.item.empty:Show()
				end
			end
		end
	end

	local mark = row.mark or GetQuestMark(row.id, row.level)
	row.mark = mark
	if cells.prio and cells.prio.btn and cells.prio.label then
		cells.prio.label:SetFontObject(GameFontHighlightSmall)
		cells.prio.label:SetText("+")
		if prio then
			cells.prio.label:SetTextColor(COL.accent[1], COL.accent[2], COL.accent[3])
			cells.prio.bg:SetColorTexture(0.29, 0.24, 0.16, 0.95)
		else
			cells.prio.label:SetTextColor(COL.muted[1], COL.muted[2], COL.muted[3])
			cells.prio.bg:SetColorTexture(COL.chip[1], COL.chip[2], COL.chip[3], 0.9)
		end
		cells.prio.btn.row = row
		if cells.prio.down and cells.prio.downLabel and cells.prio.downBg then
			cells.prio.down.row = row
			cells.prio.downLabel:SetFontObject(GameFontHighlightSmall)
			cells.prio.downLabel:SetText("-")
			if prio then
				cells.prio.downLabel:SetTextColor(COL.accent[1], COL.accent[2], COL.accent[3])
				cells.prio.downBg:SetColorTexture(0.29, 0.24, 0.16, 0.95)
				cells.prio.down:SetAlpha(1)
			else
				cells.prio.downLabel:SetTextColor(COL.muted[1], COL.muted[2], COL.muted[3])
				cells.prio.downBg:SetColorTexture(COL.chip[1], COL.chip[2], COL.chip[3], 0.55)
				cells.prio.down:SetAlpha(0.7)
			end
		end
	end
	if cells.hard and cells.hard.btn and cells.hard.label then
		local on = mark == "hard"
		cells.hard.label:SetText("H")
		if on then
			cells.hard.label:SetTextColor(1, 0.45, 0.35)
			cells.hard.bg:SetColorTexture(0.45, 0.12, 0.08, 0.95)
		else
			cells.hard.label:SetTextColor(COL.muted[1], COL.muted[2], COL.muted[3])
			cells.hard.bg:SetColorTexture(COL.chip[1], COL.chip[2], COL.chip[3], 0.7)
		end
		cells.hard.btn.row = row
	end
	if cells.skip and cells.skip.btn and cells.skip.label then
		local on = mark == "skip"
		cells.skip.label:SetText("S")
		if on then
			cells.skip.label:SetTextColor(0.85, 0.75, 0.35)
			cells.skip.bg:SetColorTexture(0.35, 0.28, 0.08, 0.95)
		else
			cells.skip.label:SetTextColor(COL.muted[1], COL.muted[2], COL.muted[3])
			cells.skip.bg:SetColorTexture(COL.chip[1], COL.chip[2], COL.chip[3], 0.7)
		end
		cells.skip.btn.row = row
	end
	if cells.map and cells.map.btn and cells.map.label then
		cells.map.btn.row = row
		if not SetIcon(cells.map.label, "compass", 12) then
			cells.map.label:SetText("M")
		end
		if row.spawn then
			cells.map.label:SetTextColor(COL.accent[1], COL.accent[2], COL.accent[3])
			cells.map.bg:SetColorTexture(0.29, 0.24, 0.16, 0.95)
		else
			cells.map.label:SetTextColor(COL.muted[1], COL.muted[2], COL.muted[3])
			cells.map.bg:SetColorTexture(COL.chip[1], COL.chip[2], COL.chip[3], 0.55)
		end
	end

	local pinned = arrowManual and row.id and lastArrowQuestId and row.id == lastArrowQuestId
	local onTask = combatFocus.questId and row.id == combatFocus.questId
	if onTask then
		btn.bg:SetColorTexture(0.28, 0.22, 0.12, 0.95)
		btn.quest:SetTextColor(COL.accent[1], COL.accent[2], COL.accent[3])
	elseif pinned then
		btn.bg:SetColorTexture(0.32, 0.22, 0.08, 0.95)
	elseif prio then
		btn.bg:SetColorTexture(0.22, 0.18, 0.12, 0.95)
		btn.quest:SetTextColor(COL.heading[1], COL.heading[2], COL.heading[3])
	elseif mark == "hard" then
		btn.bg:SetColorTexture(0.22, 0.08, 0.08, 0.85)
		btn.quest:SetTextColor(0.75, 0.55, 0.5)
	elseif mark == "skip" then
		btn.bg:SetColorTexture(0.18, 0.16, 0.08, 0.85)
		btn.quest:SetTextColor(0.7, 0.65, 0.45)
	elseif index == 1 then
		btn.bg:SetColorTexture(0.23, 0.20, 0.14, 0.95)
		btn.quest:SetTextColor(COL.heading[1], COL.heading[2], COL.heading[3])
	else
		btn.bg:SetColorTexture(0.12, 0.115, 0.10, index % 2 == 0 and 0.72 or 0.4)
		btn.quest:SetTextColor(COL.text[1], COL.text[2], COL.text[3])
	end
	if COL.Pod and COL.Pod.EnsureMore then
		local more = COL.Pod.EnsureMore(btn)
		if more then more:SetShown(COL.Pod.foldActions and true or false) end
	end
end

UpdateCombatFocusUI = function()
	if not ui then return end
	if ui.focusBanner then
		if combatFocus.questId and combatFocus.title then
			-- Keep need counts live while the fight stays on this quest.
			combatFocus.RefreshNeeds(combatFocus.questId)
			local needs = combatFocus.needsText and ("   " .. combatFocus.needsText) or ""
			ui.focusBanner:SetText("|cff55ff88ON TASK|r  " .. combatFocus.title .. needs)
			ui.focusBanner:Show()
		else
			ui.focusBanner:SetText("")
			ui.focusBanner:Hide()
		end
	end
	-- Repaint rows so cyan highlight tracks the fight
	local n = math.min(db and db.topN or 8, #lastRoute, MAX_ROWS)
	for i = 1, MAX_ROWS do
		local btn = ui.rows and ui.rows[i]
		if btn and btn.row then
			PaintRow(btn, i, btn.row)
		end
	end
	if ui.ApplyListChrome then ui.ApplyListChrome() end
end

local pendingMarkRow -- for Hard popup
local hardDialog
local AbandonQuestById, AfterMarkChange, ShowHardDialog

local function HideHardDialog()
	if hardDialog then hardDialog:Hide() end
	pendingMarkRow = nil
end

local function BuildHardDialog()
	if hardDialog then return hardDialog end
	local f = CreateFrame("Frame", "QuestRouteHardDialog", UIParent, "BackdropTemplate")
	f:SetSize(420, 210)
	f:SetPoint("CENTER", UIParent, "CENTER", 0, 40)
	COL.SkinWindow(f)
	f:SetFrameStrata("DIALOG")
	f:SetFrameLevel(250)
	f:SetClampedToScreen(true)
	f:EnableMouse(true)
	f:Hide()

	local brand = f:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
	brand:SetPoint("TOPLEFT", 16, -12)
	brand:SetTextColor(COL.accent[1], COL.accent[2], COL.accent[3])
	brand:SetText("Quest Route")

	local title = f:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge")
	title:SetPoint("TOPLEFT", 16, -32)
	title:SetPoint("RIGHT", -16, 0)
	title:SetJustifyH("LEFT")
	title:SetTextColor(1, 0.55, 0.45)
	title:SetText("Hard")
	f.title = title

	local body = f:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
	body:SetPoint("TOPLEFT", 16, -62)
	body:SetPoint("RIGHT", -16, 0)
	body:SetJustifyH("LEFT")
	body:SetJustifyV("TOP")
	body:SetWordWrap(true)
	body:SetSpacing(3)
	body:SetTextColor(0.85, 0.88, 0.92)
	f.body = body

	local function MakeBtn(text, width)
		local b = COL.PanelButton(f)
		b:SetSize(width, 24)
		b:SetText(text)
		return b
	end

	local abandon = MakeBtn("Abandon", 100)
	abandon:SetPoint("BOTTOMLEFT", 16, 14)
	abandon:SetScript("OnClick", function()
		local r = pendingMarkRow
		HideHardDialog()
		if not r then return end
		SetQuestMark(r.id, "hard", r.title, r.level)
		AbandonQuestById(r.id, r.title)
		HideQuestDetails()
		AfterMarkChange(r)
	end)
	f.abandon = abandon

	local hideBtn = MakeBtn("Hide from route", 130)
	hideBtn:SetPoint("LEFT", abandon, "RIGHT", 8, 0)
	hideBtn:SetScript("OnClick", function()
		local r = pendingMarkRow
		HideHardDialog()
		if not r then return end
		SetQuestMark(r.id, "hard", r.title, r.level)
		AfterMarkChange(r)
		Print("hidden from route: " .. tostring(r.title) .. " (still in quest log / on map)")
	end)
	f.hideBtn = hideBtn

	local cancel = MakeBtn("Cancel", 90)
	cancel:SetPoint("BOTTOMRIGHT", -16, 14)
	cancel:SetScript("OnClick", HideHardDialog)
	f.cancel = cancel

	hardDialog = f
	if COL.Stack and COL.Stack.Watch then COL.Stack.Watch(f, "hard") end
	return f
end

ShowHardDialog = function(row)
	if not row then return end
	pendingMarkRow = row
	local f = BuildHardDialog()
	f.title:SetText("Hard · " .. tostring(row.title or "quest"))
	f.body:SetText(
		"|cffffffffAbandon|r removes it from your log and Questie map.\n\n"
			.. "|cffffffffHide from route|r keeps the quest but drops it from Quest Route "
			.. "(and stops the TomTom arrow for it).\n\n"
			.. "|cff8899aaPut it back with Unshelve on that quest.|r"
	)
	f:Show()
	f:Raise()
end

AbandonQuestById = function(questId, title)
	questId = tonumber(questId) or questId
	if not questId then
		Print("can't abandon — missing quest id")
		return false
	end
	local idx = FindQuestLogIndex(questId)
	if not idx then
		Print("quest not in log: " .. tostring(title or questId))
		return false
	end
	-- Classic-style first (Forever is Classic-based)
	if SelectQuestLogEntry and SetAbandonQuest and AbandonQuest then
		local ok = pcall(function()
			SelectQuestLogEntry(idx)
			SetAbandonQuest()
			AbandonQuest()
		end)
		if ok then
			SetQuestMark(questId, nil)
			PriorityRemove(questId)
			Print("abandoned: " .. tostring(title or questId))
			return true
		end
	end
	if C_QuestLog and C_QuestLog.AbandonQuest then
		local ok = pcall(function()
			if C_QuestLog.SetSelectedQuest then C_QuestLog.SetSelectedQuest(questId) end
			if C_QuestLog.SetAbandonQuest then C_QuestLog.SetAbandonQuest() end
			C_QuestLog.AbandonQuest()
		end)
		if ok then
			SetQuestMark(questId, nil)
			PriorityRemove(questId)
			Print("abandoned: " .. tostring(title or questId))
			return true
		end
	end
	Print("abandon failed — use the quest log Abandon button")
	return false
end

AfterMarkChange = function(row)
	if not row then return end
	if lastArrowQuestId == row.id or (arrowManual and lastArrowQuestId == row.id) then
		arrowManual = false
		lastArrowKey = nil
		ClearArrow()
	end
	if ShowRoute then
		ShowRoute(true)
	end
end

local function AfterPriorityChange(row, note)
	if note then Print(note) end
	if ShowRoute then
		-- Rebuild order; put arrow on new #1 unless paused
		arrowManual = false
		ShowRoute(WaypointsEnabled() and true or false)
	end
end

local function ApplyPriorityClick(row, button)
	if not row or not row.id then return end
	if row.mark or row.shelved then
		Print("un-Hard / un-Skip that quest before promoting it")
		return
	end
	local shift = IsShiftKeyDown and IsShiftKeyDown()
	if button == "RightButton" then
		if not PriorityRank(row.id) then
			Print(tostring(row.title or row.id) .. " is not prioritized — click + first")
			return
		end
		if shift then
			PriorityRemove(row.id)
			AfterPriorityChange(row, "priority cleared: " .. tostring(row.title or row.id))
		else
			local rank = PriorityDemote(row.id)
			if rank then
				AfterPriorityChange(row, string.format("priority P%d: %s", rank, tostring(row.title or row.id)))
			else
				AfterPriorityChange(row, "priority cleared: " .. tostring(row.title or row.id))
			end
		end
		return
	end
	local rank = PriorityPromote(row.id, shift and true or false)
	AfterPriorityChange(row, string.format("priority P%d: %s", rank or 1, tostring(row.title or row.id)))
end

--- Skip = hide from route only. Hard = ask: abandon (clears map) or just hide.
local function ApplyQuestMarkToggle(row, kind)
	if not row or not row.id then
		Print("can't mark — no quest on that row")
		return
	end

	-- Turning an existing mark off
	local cur = GetQuestMark(row.id, row.level)
	if cur == kind then
		ToggleQuestMark(row.id, kind, row.title, row.level)
		AfterMarkChange(row)
		return
	end

	if kind == "skip" then
		ToggleQuestMark(row.id, "skip", row.title, row.level)
		AfterMarkChange(row)
		return
	end

	-- Hard: Quest Route branded choice dialog (not Blizzard StaticPopup)
	ShowHardDialog(row)
end

local function StylePauseButton(btn, wpOn)
	if not btn then return end
	-- Waypoints on → this is pause. Paused → this is play, which resumes.
	btn:SetText("")
	if btn.label then btn.label:SetText("") end
	if not btn.pauseA then
		local function Mark(w, h, x, y)
			local t = btn:CreateTexture(nil, "OVERLAY")
			t:SetSize(w, h)
			t:SetPoint("CENTER", x, y)
			t:SetColorTexture(COL.text[1], COL.text[2], COL.text[3], 1)
			return t
		end
		btn.pauseA = Mark(3, 10, -3, 0)
		btn.pauseB = Mark(3, 10, 3, 0)
		-- Tall on the left, point on the right.
		btn.playBits = {
			Mark(2, 10, -4, 0),
			Mark(2, 8, -2, 0),
			Mark(2, 6, 0, 0),
			Mark(2, 4, 2, 0),
			Mark(2, 2, 4, 0),
		}
	end
	if wpOn then
		btn.pauseA:Show()
		btn.pauseB:Show()
		for i = 1, #btn.playBits do btn.playBits[i]:Hide() end
	else
		btn.pauseA:Hide()
		btn.pauseB:Hide()
		for i = 1, #btn.playBits do btn.playBits[i]:Show() end
	end
end

UpdatePinChrome = function()
	if not ui then return end
	EnsureDB()
	local wpOn = WaypointsEnabled()
	if ui.hint then
		if not wpOn then
			ui.hint:SetText("Waypoints paused  ·  TomTom is yours  ·  play resumes the route")
			ui.hint:Show()
		elseif arrowManual and lastArrowQuestId then
			local mode = db.pinSticky ~= false and "sticky" or "until next update"
			ui.hint:SetText("Pinned (" .. mode .. ")  ·  Right-click the row again or Auto to clear")
			ui.hint:Show()
		else
			ui.hint:SetText("")
			ui.hint:Hide()
		end
	end
	StylePauseButton(ui.arrowBtn, wpOn)
	if ui.optsBtn and ui.optsBtn.label and SetIcon(ui.optsBtn.label, "cog", 14) then
		ui.optsBtn.label:SetTextColor(COL.text[1], COL.text[2], COL.text[3])
	end
	if ui.autoBtn then
		ui.autoBtn:SetEnabled(wpOn and arrowManual and true or false)
		ui.autoBtn:SetText("Auto")
	end
	for i = 1, MAX_ROWS do
		local btn = ui.rows[i]
		if btn and btn:IsShown() and btn.row then
			PaintRow(btn, i, btn.row)
		end
	end
end

SetWaypointsEnabled = function(on, quiet)
	EnsureDB()
	local want = on and true or false
	if (db.setArrow ~= false) == want and quiet then
		UpdatePinChrome()
		return
	end
	db.setArrow = want
	if not want then
		arrowManual = false
		ClearArrow()
		if not quiet then
			Print("waypoints paused — set your own TomTom for the side task, then press play")
		end
	else
		if not quiet then
			Print("waypoints on — arrow follows the route")
		end
		SyncWaypointAfterRoute(true)
	end
	if ui and ui.sub then
		local chainNote = combatFocus.RankNote()
		local pinNote = want and "" or " · |cffffaa55waypoints paused|r"
		ui.sub:SetText(string.format("%d quests · %s%s", #lastRoute, chainNote, pinNote))
	end
	UpdatePinChrome()
end

--- Drop a manual row pin and retarget TomTom to route #1.
ClearManualPin = function(quiet)
	EnsureDB()
	if not WaypointsEnabled() then
		arrowManual = false
		if not quiet then Print("waypoints are paused — press play to resume") end
		UpdatePinChrome()
		return
	end
	if not arrowManual and not lastArrowQuestId then
		if not quiet then Print("already on auto (#1)") end
		UpdatePinChrome()
		return
	end
	arrowManual = false
	lastArrowKey = nil
	local first = FirstActiveRouteRow()
	if first then
		SetArrow(first, quiet and true or false, true, false)
		if not quiet then Print("pin cleared → auto #1") end
	else
		ClearArrow()
		if not quiet then Print("pin cleared") end
	end
	UpdatePinChrome()
end

--- Active path rows, then shelved ones so they can be put back.
local function VisibleRouteRows()
	EnsureDB()
	local active, shelved = {}, {}
	for _, r in ipairs(lastRoute or {}) do
		if r.mark then
			shelved[#shelved + 1] = r
		else
			active[#active + 1] = r
		end
	end
	local reserve = #shelved
	if reserve > 4 then reserve = 4 end
	if reserve > MAX_ROWS - 1 then reserve = MAX_ROWS - 1 end
	local cap = math.min(db.topN or 8, MAX_ROWS - reserve)
	if cap < 1 then cap = 1 end
	local out = {}
	for i = 1, math.min(cap, #active) do
		out[#out + 1] = active[i]
	end
	for i = 1, #shelved do
		if #out >= MAX_ROWS then break end
		out[#out + 1] = shelved[i]
	end
	return out
end

local loadPulseAt = 0
local loadPulseTick = 0
local loadWatch

local function IsWaitingOnAddons()
	if Questie and not QuestieReady() then return true, "questie" end
	return false, nil
end

local function SetLoadingVisible(show, why)
	if not ui or not ui.loadPanel then return end
	if show then
		ui.loadPanel:Show()
		if ui.header then ui.header:SetAlpha(0.35) end
		for i = 1, MAX_ROWS do
			if ui.rows[i] then ui.rows[i]:Hide() end
		end
		local dots = ({ ".", "..", "...", "…" })[((loadPulseTick % 4) + 1)]
		if why == "questie" then
			ui.loadTitle:SetText("Waiting for Questie")
			ui.loadSub:SetText("Loading addons" .. dots)
			ui.sub:SetText("|cff7ec8ffloading · waiting for Questie" .. dots .. "|r")
		else
			ui.loadTitle:SetText("Loading")
			ui.loadSub:SetText("Building route" .. dots)
			ui.sub:SetText("|cff7ec8ffloading" .. dots .. "|r")
		end
	else
		ui.loadPanel:Hide()
		if ui.header then ui.header:SetAlpha(1) end
	end
end

local function EnsureLoadWatch()
	if loadWatch then return end
	loadWatch = CreateFrame("Frame")
	loadWatch:SetScript("OnUpdate", function(_, elapsed)
		local waiting, why = IsWaitingOnAddons()
		if not waiting then
			loadWatch:Hide()
			if ui and ui:IsShown() and ui.loadPanel and ui.loadPanel:IsShown() then
				SetLoadingVisible(false)
				if ShowRoute then ShowRoute("auto") end
			end
			return
		end
		loadPulseAt = loadPulseAt + (elapsed or 0)
		if loadPulseAt < 0.4 then return end
		loadPulseAt = 0
		loadPulseTick = loadPulseTick + 1
		if ui and ui:IsShown() then
			SetLoadingVisible(true, why)
		end
	end)
	loadWatch:Hide()
end

local function StartAddonWait()
	EnsureLoadWatch()
	loadWatch:Show()
	SetLoadingVisible(true, "questie")
end

local function RefreshUI(mode)
	if not ui then return end
	EnsureDB()
	LayoutColumns()

	local waiting, why = IsWaitingOnAddons()
	if waiting then
		StartAddonWait()
		ui:SetHeight(160)
		ui:Show()
		UpdatePinChrome()
		if ui.ApplyListChrome then ui.ApplyListChrome() end
		return
	end
	SetLoadingVisible(false)

	local visible = VisibleRouteRows()
	local n = #visible
	local chainNote = combatFocus.RankNote()
	if mode == "taxi" then
		chainNote = "|cffffcc66on flight path — no coords yet|r"
	elseif mode == "no-coords" then
		chainNote = "|cffffcc66waiting for your map position|r"
	end
	local pinNote = ""
	if not WaypointsEnabled() then
		pinNote = " · |cffffaa55waypoints paused|r"
	elseif arrowManual and lastArrowQuestId then
		pinNote = db.pinSticky ~= false and " · pinned" or " · soft pin"
	end
	local shelved = 0
	for _, r in ipairs(lastRoute) do
		if r.mark then shelved = shelved + 1 end
	end
	local markNote = shelved > 0 and string.format(" · %d shelved", shelved) or ""
	ui.sub:SetText(string.format("%s · %d quests · %s%s%s", tostring(mode or "route"), #lastRoute, chainNote, pinNote, markNote))
	if COL.Table and COL.Table.Active and COL.Table.Active() then
		ui.sub:SetText(COL.Table.Subtitle())
	end
	if ui.PaintRank then ui.PaintRank() end
	local tableOn = COL.Table and COL.Table.Active and COL.Table.Active()
	for i = 1, MAX_ROWS do
		if tableOn then
			if ui.rows[i] then ui.rows[i]:Hide() end
		else
			PaintRow(ui.rows[i], i, i <= n and visible[i] or nil)
		end
	end
	local height = 76 + HEADER_H + (n * ROW_H) + 36
	ui:Show()
	UpdatePinChrome()
	UpdateCombatFocusUI()
	if ui.ApplyListChrome then ui.ApplyListChrome(math.max(140, height)) end
	if COL.Stack and COL.Stack.Sync then COL.Stack.Sync() end
end

-- Escape only leaves the table for the route, or closes the description popout.
-- It never dismisses the main pod.
COL.Stack = { frames = {} }

function COL.Stack.Watch(frame, kind)
	if not frame or frame._qrWatch then return end
	frame._qrWatch = true
	frame._qrKind = kind
	COL.Stack.frames[#COL.Stack.frames + 1] = frame
	frame:HookScript("OnShow", function(self)
		self._opened = GetTime()
		COL.Stack.Sync()
	end)
	frame:HookScript("OnHide", function()
		COL.Stack.Sync()
	end)
end

function COL.Stack.WantsEscape()
	if detailUI and detailUI:IsShown() then return true end
	if ui and ui:IsShown() and COL.Table and COL.Table.Active and COL.Table.Active() then return true end
	return false
end

function COL.Stack.OnEscape()
	if detailUI and detailUI:IsShown() then
		HideQuestDetails()
		return
	end
	if COL.Table and COL.Table.Active and COL.Table.Active() then
		EnsureDB()
		db.view = "route"
		RefreshUI("route")
	end
end

function COL.Stack.Sync()
	local sink = COL.Stack.sink
	if not sink or sink._busy then return end
	local want = COL.Stack.WantsEscape()
	if want == sink:IsShown() then return end
	sink._busy = true
	if want then sink:Show() else sink:Hide() end
	sink._busy = nil
end

function COL.Stack.Install()
	if COL.Stack.sink then return end
	local sink = CreateFrame("Frame", "QuestRouteEscape", UIParent)
	sink:SetSize(1, 1)
	sink:SetPoint("TOPLEFT", UIParent, "TOPLEFT", -2000, 2000)
	sink:EnableMouse(false)
	sink:Hide()
	sink:SetScript("OnHide", function(self)
		if self._busy then return end
		self._busy = true
		COL.Stack.OnEscape()
		self._busy = nil
		COL.Stack.Sync()
	end)
	COL.Stack.sink = sink
	if type(UISpecialFrames) == "table" then
		local listed = false
		for i = 1, #UISpecialFrames do
			if UISpecialFrames[i] == "QuestRouteEscape" then
				listed = true
				break
			end
		end
		if not listed then
			UISpecialFrames[#UISpecialFrames + 1] = "QuestRouteEscape"
		end
	end
end

COL.Stack.Install()

local function SetTopN(n, quiet)
	EnsureDB()
	db.topN = ClampTopN(n)
	if settingsUI and settingsUI.topNBox and not settingsUI.topNBox:HasFocus() then
		settingsUI.topNBox:SetText(tostring(db.topN))
	end
	if not quiet then
		Print(string.format("ranking top %d quest%s", db.topN, db.topN == 1 and "" or "s"))
	end
	if lastRoute and #lastRoute > 0 then
		RefreshUI("questie")
	end
	return db.topN
end

-- Saved width and height for the route list, the table, and the minimized bar.
COL.Pod = COL.Pod or {}

function COL.Pod.Mode()
	if not db then return "route" end
	if db.minimized == true then return "mini" end
	if COL.Table and COL.Table.Active and COL.Table.Active() then return "table" end
	return "route"
end

function COL.Pod.Limits(mode)
	if mode == "table" then
		return 520, 1800, 200, 1100
	end
	if mode == "mini" then
		return 300, 1600, 30, 96
	end
	local minH = 76 + HEADER_H + ROW_H + 36
	local maxH = 76 + HEADER_H + (MAX_ROWS * ROW_H) + 36
	local cols = FrameWidthForCols()
	return 420, math.max(cols + 520, 1600), minH, maxH
end

function COL.Pod.Clamp(mode, w, h)
	local minW, maxW, minH, maxH = COL.Pod.Limits(mode)
	w = math.floor((tonumber(w) or minW) + 0.5)
	h = math.floor((tonumber(h) or minH) + 0.5)
	if w < minW then w = minW end
	if w > maxW then w = maxW end
	if h < minH then h = minH end
	if h > maxH then h = maxH end
	return w, h
end

-- Saved heights grow once with the taller header, so no row drops off.
function COL.Pod.GrowSaved()
	if db.podGap == 10 then return end
	db.podGap = 10
	if type(db.podSize) ~= "table" then return end
	for _, mode in ipairs({ "route", "table" }) do
		local saved = db.podSize[mode]
		if type(saved) == "table" and tonumber(saved.h) then saved.h = tonumber(saved.h) + 10 end
	end
end

function COL.Pod.Get(mode)
	EnsureDB()
	COL.Pod.GrowSaved()
	local bag = db.podSize
	local saved = type(bag) == "table" and bag[mode]
	if type(saved) ~= "table" then return nil end
	if not tonumber(saved.w) or not tonumber(saved.h) then return nil end
	return COL.Pod.Clamp(mode, saved.w, saved.h)
end

function COL.Pod.Set(mode, w, h)
	EnsureDB()
	COL.Pod.GrowSaved()
	if type(db.podSize) ~= "table" then db.podSize = {} end
	w, h = COL.Pod.Clamp(mode, w, h)
	db.podSize[mode] = { w = w, h = h }
	return w, h
end

function COL.Pod.RowsFor(height)
	local fit = math.floor(((tonumber(height) or 0) - 76 - HEADER_H - 36) / ROW_H + 0.001)
	if fit < 1 then fit = 1 end
	if fit > MAX_ROWS then fit = MAX_ROWS end
	return fit
end

function COL.Pod.ShowRouteRows(height)
	if not ui or not ui.rows then return end
	local limit = COL.Pod.RowsFor(height)
	for i = 1, MAX_ROWS do
		local btn = ui.rows[i]
		if btn then
			if btn.row and i <= limit then btn:Show() else btn:Hide() end
		end
	end
end

function COL.Pod.Use(mode, natW, natH)
	if not ui or COL.Pod.dragging then return end
	local w, h = COL.Pod.Get(mode)
	if not w then w, h = natW, natH end
	w, h = COL.Pod.Clamp(mode, w, h)
	pcall(ui.SetSize, ui, w, h)
	if mode == "route" then COL.Pod.ShowRouteRows(h) end
end

function COL.Pod.Attach(frame)
	if not frame or frame.sizeGrip then return end
	local grip = CreateFrame("Button", nil, frame)
	grip:SetSize(18, 18)
	grip:SetPoint("BOTTOMRIGHT", -2, 2)
	grip:SetFrameLevel((frame:GetFrameLevel() or 1) + 40)
	grip:EnableMouse(true)
	grip:RegisterForDrag("LeftButton")
	local function dot(x, y)
		local t = grip:CreateTexture(nil, "ARTWORK")
		t:SetSize(2, 2)
		t:SetPoint("BOTTOMRIGHT", -x, y)
		t:SetColorTexture(COL.muted[1], COL.muted[2], COL.muted[3], 0.95)
	end
	dot(3, 3)
	dot(7, 3)
	dot(3, 7)
	dot(11, 3)
	dot(7, 7)
	dot(3, 11)
	grip:SetScript("OnEnter", function(self)
		GameTooltip:SetOwner(self, "ANCHOR_TOP")
		GameTooltip:SetText("Resize", 1, 1, 1)
		GameTooltip:AddLine("Drag the corner. Right-click returns this window to its usual size.", 0.8, 0.8, 0.8, true)
		GameTooltip:Show()
	end)
	grip:SetScript("OnLeave", function() GameTooltip:Hide() end)
	grip:SetScript("OnDragStart", function(self)
		if InCombatLockdown and InCombatLockdown() then return end
		local left, top = frame:GetLeft(), frame:GetTop()
		if not left or not top then return end
		local scale = frame:GetEffectiveScale() or 1
		local uiScale = UIParent:GetEffectiveScale() or 1
		local x = left * scale / uiScale
		local y = top * scale / uiScale
		local placed = pcall(function()
			frame:ClearAllPoints()
			frame:SetPoint("TOPLEFT", UIParent, "BOTTOMLEFT", x, y)
		end)
		if not placed then return end
		EnsureDB()
		db.point, db.rel, db.x, db.y = "TOPLEFT", "BOTTOMLEFT", x, y
		local cx, cy = GetCursorPosition()
		COL.Pod.dragging = true
		self.drag = {
			mode = COL.Pod.Mode(),
			cx = cx / scale,
			cy = cy / scale,
			w = frame:GetWidth(),
			h = frame:GetHeight(),
		}
	end)
	grip:SetScript("OnUpdate", function(self)
		local drag = self.drag
		if not drag then return end
		local scale = frame:GetEffectiveScale() or 1
		local cx, cy = GetCursorPosition()
		cx, cy = cx / scale, cy / scale
		if InCombatLockdown and InCombatLockdown() then
			self.drag = nil
			COL.Pod.dragging = nil
			return
		end
		local w, h = COL.Pod.Clamp(drag.mode, drag.w + (cx - drag.cx), drag.h - (cy - drag.cy))
		if not pcall(frame.SetSize, frame, w, h) then return end
		local before = COL.Pod.HideSig and COL.Pod.HideSig() or ""
		if COL.Pod.Prep then COL.Pod.Prep() end
		if COL.Pod.HideSig and COL.Pod.HideSig() ~= before then LayoutColumns() end
		if drag.mode == "route" then COL.Pod.ShowRouteRows(h) end
		if COL.Pod.SyncChrome then COL.Pod.SyncChrome(w) end
	end)
	grip:SetScript("OnDragStop", function(self)
		local drag = self.drag
		self.drag = nil
		COL.Pod.dragging = nil
		if not drag then return end
		local _, h = COL.Pod.Set(drag.mode, frame:GetWidth(), frame:GetHeight())
		if drag.mode == "route" then
			local fit = COL.Pod.RowsFor(h)
			if db.topN ~= fit then
				SetTopN(fit, true)
				return
			end
			COL.Pod.ShowRouteRows(h)
		elseif drag.mode == "table" and COL.Table and COL.Table.Refresh then
			COL.Table.Refresh()
		end
		if COL.Pod.Prep then COL.Pod.Prep() end
		LayoutColumns()
		if drag.mode == "route" then COL.Pod.ShowRouteRows(h) end
		if COL.Pod.SyncChrome then COL.Pod.SyncChrome() end
	end)
	grip:SetScript("OnMouseUp", function(self, button)
		if button ~= "RightButton" or self.drag then return end
		EnsureDB()
		local mode = COL.Pod.Mode()
		if type(db.podSize) == "table" then db.podSize[mode] = nil end
		if RefreshUI then RefreshUI("route") end
	end)
	frame.sizeGrip = grip

	local menuBtn = COL.MarkButton(frame, "")
	menuBtn.label:SetText("")
	local function bar(dy)
		local t = menuBtn:CreateTexture(nil, "OVERLAY")
		t:SetSize(12, 2)
		t:SetPoint("CENTER", 0, dy)
		t:SetColorTexture(COL.text[1], COL.text[2], COL.text[3], 1)
	end
	bar(4)
	bar(0)
	bar(-4)
	menuBtn.menu = COL.Menu(menuBtn)
	menuBtn.menu.menuWidth = 196
	menuBtn:SetScript("OnClick", function(self)
		if self.menu:IsShown() then
			self.menu:Hide()
			return
		end
		COL.Pod.FillMenu(self.menu)
		self.menu:Open(self)
	end)
	menuBtn:SetScript("OnEnter", function(self)
		COL.HoverMark(self, true)
		GameTooltip:SetOwner(self, "ANCHOR_BOTTOM")
		GameTooltip:SetText("Menu", 1, 1, 1)
		GameTooltip:AddLine("View, ranking, and the actions that no longer fit on the bar.", 0.8, 0.8, 0.8, true)
		GameTooltip:Show()
	end)
	menuBtn:SetScript("OnLeave", function(self)
		COL.HoverMark(self, false)
		GameTooltip:Hide()
	end)
	menuBtn:Hide()
	frame.menuBtn = menuBtn
end

COL.Pod.hideOrder = { "map", "skip", "hard", "prio", "item", "gold", "dist", "xp", "prog", "lv" }
COL.Pod.actionKeys = { map = true, skip = true, hard = true, prio = true, item = true }

function COL.Pod.FullWidth()
	local hide, gutter, fold = COL.Pod.hideCol, COL.Pod.gutter, COL.Pod.foldActions
	COL.Pod.hideCol, COL.Pod.gutter, COL.Pod.foldActions = nil, 0, false
	local w = FrameWidthForCols()
	COL.Pod.hideCol, COL.Pod.gutter, COL.Pod.foldActions = hide, gutter, fold
	return w
end

function COL.Pod.HideSig()
	local hide = COL.Pod.hideCol
	if not hide then return "" end
	local s = ""
	local order = COL.Pod.hideOrder
	for i = 1, #order do
		if hide[order[i]] then s = s .. order[i] end
	end
	return s
end

function COL.Pod.Prep()
	if not ui or not db then return end
	local width = ui:GetWidth() or 0
	COL.Pod.hideCol = {}
	COL.Pod.gutter = 0
	COL.Pod.foldActions = false
	local function needed()
		return FrameWidthForCols()
	end
	if needed() <= width + 8 then return end
	local tableOn = COL.Table and COL.Table.Active and COL.Table.Active()
	if not tableOn then return end
	local order = COL.Pod.hideOrder
	COL.Pod.foldActions = true
	COL.Pod.gutter = 26
	for i = 1, #order do
		if COL.Pod.actionKeys[order[i]] then COL.Pod.hideCol[order[i]] = true end
	end
	if needed() <= width + 8 then return end
	for i = 1, #order do
		local key = order[i]
		if not COL.Pod.actionKeys[key] then
			COL.Pod.hideCol[key] = true
			if needed() <= width + 8 then break end
		end
	end
end

function COL.Pod.Compact(width)
	local tableOn = COL.Table and COL.Table.Active and COL.Table.Active()
	if not tableOn then return false end
	return (width or 0) < 640
end

function COL.Pod.EnsureMore(btn)
	if not btn then return nil end
	if btn.more then return btn.more end
	if InCombatLockdown and InCombatLockdown() then return nil end
	local b = CreateFrame("Button", nil, btn, "BackdropTemplate")
	b:SetSize(18, 18)
	b:SetPoint("RIGHT", -4, 0)
	b:SetFrameLevel((btn:GetFrameLevel() or 1) + 12)
	b:SetBackdrop({
		bgFile = "Interface\\Buttons\\WHITE8X8",
		edgeFile = "Interface\\Buttons\\WHITE8X8",
		edgeSize = 1,
	})
	COL.Chip(b)
	local function dot(x)
		local t = b:CreateTexture(nil, "OVERLAY")
		t:SetSize(2, 2)
		t:SetPoint("CENTER", x, 0)
		t:SetColorTexture(COL.text[1], COL.text[2], COL.text[3], 1)
	end
	dot(-4)
	dot(0)
	dot(4)
	b.menu = COL.Menu(b)
	b.menu.menuWidth = 160
	b:SetScript("OnClick", function(self)
		local row = btn.row
		if not row then return end
		local menu = self.menu
		if menu:IsShown() then
			menu:Hide()
			return
		end
		menu:Clear()
		menu:Add("Promote", function() ApplyPriorityClick(row, "LeftButton") end)
		menu:Add("Demote", function() ApplyPriorityClick(row, "RightButton") end)
		menu:Add(row.mark == "hard" and "Unshelve" or "Too hard", function() ApplyQuestMarkToggle(row, "hard") end)
		menu:Add(row.mark == "skip" and "Unskip" or "Skip", function() ApplyQuestMarkToggle(row, "skip") end)
		menu:Add("Map", function()
			if COL.Pod.MapRow then COL.Pod.MapRow(row) end
		end, nil, true)
		local pinned = arrowManual and lastArrowQuestId and row.id == lastArrowQuestId
		menu:Add(pinned and "Clear pin" or "Pin", function()
			if pinned then
				ClearManualPin(false)
			else
				SetArrow(row, false, true, true)
				if UpdatePinChrome then UpdatePinChrome() end
			end
		end)
		menu:Open(self)
	end)
	b:SetScript("OnEnter", function(self)
		COL.HoverMark(self, true)
		GameTooltip:SetOwner(self, "ANCHOR_LEFT")
		GameTooltip:SetText("Row actions", 1, 1, 1)
		GameTooltip:AddLine("Promote, demote, hard, skip, map, and pin.", 0.8, 0.8, 0.8, true)
		GameTooltip:Show()
	end)
	b:SetScript("OnLeave", function(self)
		COL.HoverMark(self, false)
		GameTooltip:Hide()
	end)
	b:Hide()
	btn.more = b
	return b
end

function COL.Pod.FillMenu(menu)
	if not menu then return end
	menu:Clear()
	local tableOn = COL.Table and COL.Table.Active and COL.Table.Active()
	menu:Add(tableOn and "Route view" or "Table view", function()
		EnsureDB()
		db.minimized = false
		COL.Table.Ensure()
		db.view = tableOn and "route" or "table"
		COL.Table.resetScroll = true
		if RefreshUI then RefreshUI(db.view) end
	end)
	local function rank(key, label, gap)
		local on = (db.rankBy or "near") == key
		menu:Add((on and "* " or "") .. label, function()
			EnsureDB()
			if db.rankBy ~= key then
				db.rankBy = key
				local note = combatFocus.RankNote and combatFocus.RankNote() or label
				Print("ranking " .. note)
				if ShowRoute then ShowRoute(false) end
			end
			if ui and ui.PaintRank then ui.PaintRank() end
		end, nil, gap)
	end
	rank("near", "Near", true)
	rank("gold", "Gold")
	rank("xp", "XP")
	rank("ease", "Easy")
	menu:Add(WaypointsEnabled() and "Pause waypoints" or "Play waypoints", function()
		SetWaypointsEnabled(not WaypointsEnabled(), false)
	end, nil, true)
	menu:Add("Return to auto", function() ClearManualPin(false) end)
	menu:Add("Refresh", function()
		if ui and ui.OnRefresh then ui.OnRefresh() end
	end)
	if tableOn then
		local function pickGroup(key, label, gap)
			local on = (db.tableGroup or "level") == key
			menu:Add((on and "* " or "") .. label, function()
				COL.Table.Ensure()
				db.tableGroup = key
				COL.Table.resetScroll = true
				if RefreshUI then RefreshUI("table") end
			end, nil, gap)
		end
		pickGroup("none", "Group: one list", true)
		pickGroup("level", "Group: level")
		pickGroup("area", "Group: area")
		pickGroup("kind", "Group: elite")
		local function pickSort(key, label, gap)
			local on = (db.tableSort or "level") == key
			menu:Add((on and "* " or "") .. label, function()
				COL.Table.Ensure()
				db.tableSort = key
				COL.Table.resetScroll = true
				if RefreshUI then RefreshUI("table") end
			end, nil, gap)
		end
		pickSort("level", "Sort: level", true)
		pickSort("area", "Sort: area")
		pickSort("name", "Sort: name")
		pickSort("dist", "Sort: distance")
		pickSort("prog", "Sort: progress")
		pickSort("xp", "Sort: XP")
		pickSort("gold", "Sort: gold")
		local desc = db.tableDir == "desc"
		menu:Add(desc and "* Descending" or "Ascending", function()
			EnsureDB()
			db.tableDir = db.tableDir == "desc" and "asc" or "desc"
			COL.Table.resetScroll = true
			if RefreshUI then RefreshUI("table") end
		end, nil, true)
	end
end

function COL.Pod.SyncChrome(width)
	if not ui or not db then return end
	width = width or ui:GetWidth() or 0
	local mini = db.minimized == true
	local compact = COL.Pod.Compact(width)
	local btn = ui.menuBtn
	if btn then
		btn:ClearAllPoints()
		if compact then
			btn:SetPoint("TOPRIGHT", mini and -76 or -80, -4)
			btn:SetFrameLevel((ui:GetFrameLevel() or 1) + 24)
			btn:Show()
		else
			btn:Hide()
			if btn.menu then btn.menu:Hide() end
		end
	end
	if mini then
		if ui.miniRefresh then ui.miniRefresh:SetShown(not compact) end
	else
		if ui.rankHost then ui.rankHost:SetShown(not compact) end
		if ui.viewBtn then ui.viewBtn:SetShown(not compact) end
		if ui.refresh then ui.refresh:SetShown(not compact) end
		if ui.autoBtn then ui.autoBtn:SetShown(not compact) end
		if ui.arrowBtn then ui.arrowBtn:SetShown(not compact) end
	end
	if ui.sub and ui.title then
		ui.sub:ClearAllPoints()
		ui.sub:SetPoint("TOPLEFT", ui.title, "BOTTOMLEFT", 0, -1)
		if compact and btn then
			ui.sub:SetPoint("RIGHT", btn, "LEFT", -8, 0)
		elseif ui.viewBtn and not mini then
			-- Same row as the filters, centered on them.
			ui.sub:ClearAllPoints()
			ui.sub:SetPoint("LEFT", ui, "TOPLEFT", 14, -50)
			ui.sub:SetPoint("RIGHT", ui.viewBtn, "LEFT", -12, 0)
		else
			ui.sub:SetPoint("RIGHT", -8, 0)
		end
		if ui.focusBanner then
			ui.focusBanner:ClearAllPoints()
			if ui.viewBtn and not mini and not compact then
				-- Beside the title, left of the header buttons.
				-- The title box spans the row, so measure its text. Buttons take 86 on the right.
				ui.focusBanner:SetPoint("LEFT", ui, "TOPLEFT", 30 + (ui.title:GetStringWidth() or 100), -19)
				ui.focusBanner:SetPoint("RIGHT", ui, "TOPRIGHT", -98, -19)
				ui.focusBanner:SetWordWrap(false)
			else
				ui.focusBanner:SetPoint("TOPLEFT", ui.sub, "BOTTOMLEFT", 0, -2)
				ui.focusBanner:SetPoint("RIGHT", -80, 0)
				ui.focusBanner:SetWordWrap(true)
			end
		end
	end
	local tableOn = COL.Table and COL.Table.Active and COL.Table.Active()
	local foldBar = compact and tableOn
	if COL.Table then
		if COL.Table.groupLab then COL.Table.groupLab:SetShown(not foldBar) end
		local chips = COL.Table.groupBtns
		if chips then
			for i = 1, #chips do chips[i]:SetShown(not foldBar) end
		end
		if COL.Table.sortDrop then COL.Table.sortDrop:SetShown(not foldBar) end
		if COL.Table.dirBtn then COL.Table.dirBtn:SetShown(not foldBar) end
		local search = COL.Table.search
		if search and chips and chips[4] and COL.Table.sortDrop then
			search:ClearAllPoints()
			search:SetHeight(20)
			if foldBar then
				search:SetPoint("LEFT", search:GetParent(), "LEFT", 2, 0)
				search:SetPoint("RIGHT", search:GetParent(), "RIGHT", -2, 0)
			else
				search:SetPoint("LEFT", chips[4], "RIGHT", 8, 0)
				search:SetPoint("RIGHT", COL.Table.sortDrop, "LEFT", -8, 0)
			end
		end
		if COL.Table.panel then
			COL.Table.panel:ClearAllPoints()
			COL.Table.panel:SetPoint("TOPLEFT", ui, "TOPLEFT", 8, -66)
			COL.Table.panel:SetPoint("BOTTOMRIGHT", ui, "BOTTOMRIGHT", -8, (compact and not mini) and 16 or 36)
		end
	end
	if ui.rows then
		for i = 1, MAX_ROWS do
			local rowBtn = ui.rows[i]
			if rowBtn then
				if COL.Pod.foldActions and rowBtn.row and rowBtn:IsShown() then
					local more = COL.Pod.EnsureMore(rowBtn)
					if more then more:Show() end
				elseif rowBtn.more then
					rowBtn.more:Hide()
				end
			end
		end
	end
end

local SETTINGS_W = 468
local SETTINGS_H = 640

--- Place options beside/above/below the route window using free screen space.
local function PlaceSettingsPanel(anchor)
	if not settingsUI or not anchor then return end
	settingsUI:ClearAllPoints()
	local pad = 6
	local needW = SETTINGS_W + pad
	local needH = SETTINGS_H + pad

	local aLeft = anchor:GetLeft() or 0
	local aRight = anchor:GetRight() or 0
	local aTop = anchor:GetTop() or 0
	local aBottom = anchor:GetBottom() or 0
	local screenLeft = (UIParent and UIParent:GetLeft()) or 0
	local screenRight = (UIParent and UIParent:GetRight()) or 0
	local screenTop = (UIParent and UIParent:GetTop()) or 0
	local screenBottom = (UIParent and UIParent:GetBottom()) or 0

	local spaceLeft = aLeft - screenLeft
	local spaceRight = screenRight - aRight
	local spaceBelow = aBottom - screenBottom
	local spaceAbove = screenTop - aTop

	-- Prefer left (near the gear), then right, then below, then above.
	if spaceLeft >= needW then
		settingsUI:SetPoint("TOPRIGHT", anchor, "TOPLEFT", -pad, 0)
	elseif spaceRight >= needW then
		settingsUI:SetPoint("TOPLEFT", anchor, "TOPRIGHT", pad, 0)
	elseif spaceBelow >= needH then
		settingsUI:SetPoint("TOPRIGHT", anchor, "BOTTOMRIGHT", 0, -pad)
	elseif spaceAbove >= needH then
		settingsUI:SetPoint("BOTTOMRIGHT", anchor, "TOPRIGHT", 0, pad)
	elseif spaceBelow >= spaceAbove then
		settingsUI:SetPoint("TOPRIGHT", anchor, "BOTTOMRIGHT", 0, -pad)
	else
		settingsUI:SetPoint("BOTTOMRIGHT", anchor, "TOPRIGHT", 0, pad)
	end
	EnsureDB()
	settingsUI:SetSize(db.settingsW or SETTINGS_W, db.settingsH or SETTINGS_H)
end

local function ToggleSettings()
	EnsureDB()
	BuildUI()
	if not settingsUI and ui then
		BuildSettings(ui)
	end
	if not settingsUI then return end
	local show = not settingsUI:IsShown()
	if show then
		if not db.settingsPoint then
			PlaceSettingsPanel(ui)
		else
			local p = db.settingsPoint
			settingsUI:ClearAllPoints()
			settingsUI:SetPoint(p[1] or "TOPLEFT", UIParent, p[2] or "TOPLEFT", p[3] or 80, p[4] or -80)
		end
		settingsUI:Show()
		COL.BringUp(settingsUI)
		if not db.settingsPoint then
			local left, top = settingsUI:GetLeft(), settingsUI:GetTop()
			if left and top then
				db.settingsPoint = {
					"TOPLEFT", "TOPLEFT",
					left - (UIParent:GetLeft() or 0),
					top - (UIParent:GetTop() or 0),
				}
				settingsUI:ClearAllPoints()
				settingsUI:SetPoint("TOPLEFT", UIParent, "TOPLEFT", db.settingsPoint[3], db.settingsPoint[4])
			end
		end
	else
		settingsUI:Hide()
	end
end

HideQuestDetails = function()
	if detailUI then
		detailUI.stickyOpen = nil
		COL.HideSafe(detailUI)
	end
end

local function PlaceDetailPanel(anchor)
	if not detailUI or not anchor then return end
	detailUI:ClearAllPoints()
	local uiRight = anchor:GetRight() or 0
	local parentRight = (UIParent and UIParent:GetRight()) or 0
	local spaceRight = parentRight - uiRight
	if spaceRight >= 400 then
		detailUI:SetPoint("TOPLEFT", anchor, "TOPRIGHT", 6, 0)
	else
		local uiLeft = anchor:GetLeft() or 0
		if uiLeft >= 400 then
			detailUI:SetPoint("TOPRIGHT", anchor, "TOPLEFT", -6, 0)
		else
			detailUI:SetPoint("TOPLEFT", anchor, "BOTTOMLEFT", 0, -6)
		end
	end
end

--- Questie areaId → uiMapId, with Forever fallbacks (zone may already be a uiMapId).
--- Do not strip Forever secret numbers — OpenWorldMap / TomTom still accept them.
ResolveUiMapId = function(row)
	if not row then return nil end
	local function usable(id)
		if id == nil then return nil end
		if type(id) == "number" then
			if id <= 0 then return nil end
			return id
		end
		local n = tonumber(id)
		if n and n > 0 then return n end
		return nil
	end

	local id = usable(row.uiMapId)
	if id then return id end
	if row.world then
		id = usable(row.world.map)
		if id then return id end
	end

	local ZoneDB = Import and Import("ZoneDB")
	local zone = row.zone
	if type(zone) ~= "number" then zone = tonumber(zone) or zone end
	if ZoneDB and zone then
		if ZoneDB.GetUiMapIdByAreaId then
			local ok, mapped = pcall(function() return ZoneDB:GetUiMapIdByAreaId(zone) end)
			id = ok and usable(mapped) or nil
			if id then return id end
		end
		-- Forever / some builds already pass uiMapId as the "zone" key
		id = usable(zone)
		if id then return id end
	end

	if ZoneDB and row.zoneName and ZoneDB.GetAreaIdByName then
		local ok, areaId = pcall(function() return ZoneDB:GetAreaIdByName(row.zoneName) end)
		if ok and areaId and ZoneDB.GetUiMapIdByAreaId then
			local ok2, mapped = pcall(function() return ZoneDB:GetUiMapIdByAreaId(areaId) end)
			id = ok2 and usable(mapped) or nil
			if id then return id end
		end
	end

	-- Re-ask Questie for this quest's nearest spawn zone
	if row.id and QuestieReady() then
		local DistanceUtils = Import and Import("DistanceUtils")
		local ActiveQuests = Import and Import("ActiveQuests")
		local quest
		if ActiveQuests and ActiveQuests.Iterate then
			for qid, acceptance in ActiveQuests.Iterate() do
				if qid == row.id and acceptance and acceptance.quest then
					quest = acceptance.quest
					break
				end
			end
		end
		if quest and DistanceUtils and DistanceUtils.GetNearestSpawnForQuest then
			local ok, spawn, zoneId = pcall(DistanceUtils.GetNearestSpawnForQuest, quest)
			if ok and zoneId then
				if spawn and (not row.spawn) then
					row.spawn = spawn
					row.zone = zoneId
				elseif spawn then
					row.spawn = row.spawn or spawn
					row.zone = row.zone or zoneId
				end
				if ZoneDB and ZoneDB.GetUiMapIdByAreaId then
					local ok2, mapped = pcall(function() return ZoneDB:GetUiMapIdByAreaId(zoneId) end)
					id = ok2 and usable(mapped) or usable(zoneId)
					if id then
						row.uiMapId = id
						return id
					end
				else
					id = usable(zoneId)
					if id then
						row.uiMapId = id
						return id
					end
				end
			end
		end
	end

	return nil
end

local function OpenWorldMapSafe(uiMapId)
	if not uiMapId then return false end
	if InCombatLockdown and InCombatLockdown() then
		Print("can't open the map in combat")
		return false
	end
	local Compat = Import and Import("QuestieCompat")
	if Compat and Compat.OpenWorldMap then
		local ok, opened = pcall(Compat.OpenWorldMap, uiMapId)
		if ok and opened then return true end
	end
	if C_Map and C_Map.OpenWorldMap then
		local ok = pcall(C_Map.OpenWorldMap, uiMapId)
		if ok then return true end
	end
	if WorldMapFrame then
		if not WorldMapFrame:IsShown() then
			if ShowUIPanel then
				pcall(ShowUIPanel, WorldMapFrame)
			else
				pcall(function() WorldMapFrame:Show() end)
			end
		end
		if WorldMapFrame.SetMapID then
			local ok = pcall(function() WorldMapFrame:SetMapID(uiMapId) end)
			if ok then return true end
		end
	end
	return false
end

local function StripUiCodes(text)
	if type(text) ~= "string" then return "" end
	text = text:gsub("|c%x%x%x%x%x%x%x%x", "")
	text = text:gsub("|r", "")
	text = text:gsub("|H.-|h(.-)|h", "%1")
	text = text:gsub("|T.-|t", "")
	text = text:gsub("|n", " ")
	text = text:gsub("%s+", " "):gsub("^%s+", ""):gsub("%s+$", "")
	return text
end

--- No map pin for this step — tell the player how to get / finish the objective.
AdviseNoMapPin = function(row)
	if not row then return end
	local title = row.title or "This quest"
	Print(CHAT_MARK .. " |cffffcc66No map pin|r")
	Print("   |cffffffff" .. tostring(title) .. "|r")

	local infoOk, info = pcall(CollectQuestDetails, row)
	if not infoOk or type(info) ~= "table" then
		info = { objectives = {}, description = {}, finisher = nil }
	end

	if row.turnIn or (row.progress or 0) >= 1 then
		if info.finisher then
			Print("   |cff9aa0a6turn in|r  |cff55ff55" .. tostring(info.finisher) .. "|r"
				.. (row.zoneName and ("  |cff888888" .. row.zoneName .. "|r") or ""))
		else
			Print("   |cff9aa0a6turn in|r  return to the quest giver")
		end
	else
		local objs = info.objectives or {}
		local advised = false
		for i = 1, #objs do
			local line = StripUiCodes(objs[i])
			if line ~= "" then
				if not advised then
					Print("   |cff9aa0a6need|r")
					advised = true
				end
				Print("     · " .. line)
			end
		end
		if not advised then
			local desc = info.description and info.description[1]
			if desc and desc ~= "" then
				local short = StripUiCodes(desc)
				if #short > 140 then short = short:sub(1, 137) .. "..." end
				Print("   |cff9aa0a6how|r   " .. short)
			else
				Print("   |cff9aa0a6how|r   check the quest log — no world location yet")
			end
		end
		if info.finisher then
			Print("   |cff9aa0a6then|r  |cff55ff55" .. tostring(info.finisher) .. "|r"
				.. (row.zoneName and ("  |cff888888" .. row.zoneName .. "|r") or ""))
		end
	end

	-- Keep details open on the how-to
	if ShowQuestDetails then
		ShowQuestDetails(row, { noArrow = true })
	end
	if UIErrorsFrame and UIErrorsFrame.AddMessage then
		UIErrorsFrame:AddMessage("|cffffcc66No map pin|r — see chat for what to get", 1, 0.85, 0.4)
	end
end

--- Open the world map on the objective and drop a TomTom pin so it isn't buried under !.
local function OpenObjectiveOnMap(row)
	if not row then return end
	-- Prefer the live route row (freshest coords)
	if row.id and lastRoute then
		for _, r in ipairs(lastRoute) do
			if r.id == row.id then
				row = r
				if detailUI and detailUI.row and detailUI.row.id == row.id then
					detailUI.row = r
				end
				break
			end
		end
	end

	-- No world location for this step → teach how to get / finish it
	if not row.spawn then
		AdviseNoMapPin(row)
		return
	end

	local uiMapId = ResolveUiMapId(row)
	if uiMapId then
		row.uiMapId = uiMapId
	end

	-- Last resort: Questie's own "show quest on map" (same as tracker)
	if not uiMapId and row.id and QuestieReady() then
		local TrackerUtils = Import and Import("TrackerUtils")
		if TrackerUtils and TrackerUtils.ShowQuestOnMap then
			local ok, shown = pcall(TrackerUtils.ShowQuestOnMap, row.id)
			if ok and shown then
				SetArrow(row, false, true, true)
				Print("map → Questie")
				return
			end
		end
	end

	if not uiMapId then
		AdviseNoMapPin(row)
		return
	end

	if not OpenWorldMapSafe(uiMapId) then
		Print("could not open the world map")
		return
	end

	-- Pin through pause so the objective isn't lost under yellow !
	if row.zone or uiMapId then
		if not row.zone then row.zone = uiMapId end
		SetArrow(row, false, true, true)
	end

	local where = row.zoneName
	if (not where or where == "") and C_Map and C_Map.GetMapInfo then
		local ok, info = pcall(C_Map.GetMapInfo, uiMapId)
		where = ok and info and info.name or nil
	end
	where = where or ("map " .. tostring(uiMapId))
	if row.spawn[1] and row.spawn[2] then
		where = string.format("%s (%.1f, %.1f)", where, row.spawn[1], row.spawn[2])
	end
	Print("map → " .. where .. " · TomTom on objective")
	if UIErrorsFrame and UIErrorsFrame.AddMessage then
		UIErrorsFrame:AddMessage("|cff7ec8ffMap|r " .. where, 0.5, 0.85, 1)
	end
end

COL.Pod.MapRow = OpenObjectiveOnMap

local DETAIL_INNER_W = 332
local DETAIL_LABEL_W = 108
local DETAIL_VALUE_W = DETAIL_INNER_W - DETAIL_LABEL_W - 8

local function DetailClearRows(d)
	if not d or not d.rows then return end
	for _, row in ipairs(d.rows) do
		row:Hide()
		if row.itemBtn then row.itemBtn:Hide() end
	end
	d._y = 0
	d._used = 0
end

local function DetailAcquireRow(d)
	d.rows = d.rows or {}
	d._used = (d._used or 0) + 1
	local i = d._used
	local row = d.rows[i]
	if not row then
		row = CreateFrame("Frame", nil, d.content)
		row:SetWidth(DETAIL_INNER_W)

		row.header = row:CreateFontString(nil, "OVERLAY", "GameFontNormal")
		row.header:SetPoint("TOPLEFT", 0, 0)
		row.header:SetPoint("RIGHT", 0, 0)
		row.header:SetJustifyH("LEFT")
		row.header:SetTextColor(0.49, 0.78, 1)

		row.label = row:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
		row.label:SetPoint("TOPLEFT", 0, 0)
		row.label:SetWidth(DETAIL_LABEL_W)
		row.label:SetJustifyH("LEFT")
		row.label:SetJustifyV("TOP")
		row.label:SetWordWrap(false)

		row.value = row:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
		row.value:SetPoint("TOPLEFT", DETAIL_LABEL_W + 6, 0)
		row.value:SetWidth(DETAIL_VALUE_W)
		row.value:SetJustifyH("LEFT")
		row.value:SetJustifyV("TOP")
		row.value:SetWordWrap(true)

		row.full = row:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
		row.full:SetPoint("TOPLEFT", 0, 0)
		row.full:SetWidth(DETAIL_INNER_W)
		row.full:SetJustifyH("LEFT")
		row.full:SetJustifyV("TOP")
		row.full:SetWordWrap(true)

		local itemIcon = row:CreateTexture(nil, "ARTWORK")
		itemIcon:SetSize(18, 18)
		itemIcon:Hide()
		row.itemIcon = itemIcon

		local itemBtn = CreateFrame("Button", "QuestRouteDetailItem" .. i, row)
		itemBtn:SetSize(DETAIL_VALUE_W, 18)
		itemBtn:SetPoint("TOPLEFT", DETAIL_LABEL_W + 6, 0)
		itemBtn:RegisterForClicks("LeftButtonUp", "RightButtonUp")
		itemBtn:Hide()
		itemBtn:SetScript("OnClick", function(self, button)
			if button == "RightButton" or not self._qrUse then return end
			COL.UseOwnedItem(self.itemId)
		end)
		itemBtn:SetScript("OnEnter", function(self)
			if not self.itemId then return end
			GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
			if self.itemLink then
				GameTooltip:SetHyperlink(self.itemLink)
			elseif GameTooltip.SetItemByID then
				GameTooltip:SetItemByID(self.itemId)
			else
				GameTooltip:SetText(self.itemName or ("Item #" .. tostring(self.itemId)), 1, 1, 1)
			end
			GameTooltip:AddLine(" ")
			if self._qrUse then
				GameTooltip:AddLine("Click: use item", 0.55, 1, 0.65)
			end
			GameTooltip:Show()
		end)
		itemBtn:SetScript("OnLeave", function() GameTooltip:Hide() end)
		row.itemBtn = itemBtn

		d.rows[i] = row
	end
	row:ClearAllPoints()
	row:SetPoint("TOPLEFT", d.content, "TOPLEFT", 0, -(d._y or 0))
	row:Show()
	row.header:Hide()
	row.label:Hide()
	row.value:Hide()
	row.full:Hide()
	if row.itemIcon then row.itemIcon:Hide() end
	if row.itemBtn then
		row.itemBtn:Hide()
		row.itemBtn.itemId = nil
		row.itemBtn.itemLink = nil
		row.itemBtn.itemName = nil
		row.itemBtn.itemUse = nil
		COL.SetItemUseButton(row.itemBtn, nil, false)
	end
	return row
end

local function DetailPushY(d, h)
	d._y = (d._y or 0) + (h or 0)
end

local function DetailAddHeader(d, text)
	local row = DetailAcquireRow(d)
	row.header:SetText(text)
	row.header:Show()
	row:SetHeight(18)
	DetailPushY(d, 20)
end

local function DetailAddKV(d, key, value, r, g, b)
	if value == nil or value == "" then return end
	local row = DetailAcquireRow(d)
	row.label:SetText(tostring(key))
	row.label:Show()
	row.value:SetText(tostring(value))
	if r then
		row.value:SetTextColor(r, g or r, b or r)
	else
		row.value:SetTextColor(1, 1, 1)
	end
	row.value:Show()
	local vh = row.value:GetStringHeight() or 12
	local h = math.max(14, vh)
	row:SetHeight(h)
	DetailPushY(d, h + 3)
end

local function DetailAddFull(d, text, r, g, b)
	if not text or text == "" then return end
	local row = DetailAcquireRow(d)
	row.full:SetText(tostring(text))
	if r then
		row.full:SetTextColor(r, g or r, b or r)
	else
		row.full:SetTextColor(0.85, 0.85, 0.88)
	end
	row.full:Show()
	local vh = row.full:GetStringHeight() or 12
	row:SetHeight(math.max(14, vh))
	DetailPushY(d, (row:GetHeight() or 14) + 3)
end

local function DetailAddSpacer(d, px)
	DetailPushY(d, px or 8)
end

local function DetailAddItemKV(d, key, itemId, itemName, itemLink, itemTex, asUse)
	if not itemId and not itemName then return end
	local row = DetailAcquireRow(d)
	row.label:SetText(tostring(key))
	row.label:Show()
	local label = itemName or ("Item #" .. tostring(itemId or "?"))

	local iconW = 0
	if row.itemIcon then
		local tex = itemTex
		if not tex and itemId then
			if C_Item and C_Item.GetItemIconByID then
				local ok, t = pcall(C_Item.GetItemIconByID, itemId)
				if ok then tex = t end
			elseif GetItemIcon then
				local ok, t = pcall(GetItemIcon, itemId)
				if ok then tex = t end
			end
		end
		if tex then
			row.itemIcon:ClearAllPoints()
			row.itemIcon:SetPoint("TOPLEFT", DETAIL_LABEL_W + 6, 0)
			row.itemIcon:SetTexture(tex)
			row.itemIcon:SetTexCoord(0.07, 0.93, 0.07, 0.93)
			row.itemIcon:Show()
			iconW = 22
		else
			row.itemIcon:Hide()
		end
	end

	row.value:ClearAllPoints()
	row.value:SetPoint("TOPLEFT", DETAIL_LABEL_W + 6 + iconW, 0)
	row.value:SetWidth(DETAIL_VALUE_W - iconW)
	row.value:SetText(label)
	row.value:SetTextColor(0.9, 0.82, 1)
	row.value:Show()
	if row.itemBtn and itemId then
		row.itemBtn.itemId = itemId
		row.itemBtn.itemLink = itemLink
		row.itemBtn.itemName = label
		row.itemBtn.itemUse = asUse and true or false
		COL.SetItemUseButton(row.itemBtn, itemId, asUse and true or false)
		row.itemBtn:ClearAllPoints()
		row.itemBtn:SetPoint("TOPLEFT", DETAIL_LABEL_W + 6, 0)
		row.itemBtn:SetWidth(DETAIL_VALUE_W)
		row.itemBtn:SetHeight(math.max(18, row.value:GetStringHeight() or 18))
		row.itemBtn:Show()
	end
	local h = math.max(18, row.value:GetStringHeight() or 14)
	row:SetHeight(h)
	DetailPushY(d, h + 3)
end

local function BuildDetailPanel()
	if detailUI then return detailUI end
	-- Parent UIParent so we are never clipped by the list frame
	local d = CreateFrame("Frame", "QuestRouteDetails", UIParent, "BackdropTemplate")
	EnsureDB()
	d:SetSize(db.detailW or 380, db.detailH or 520)
	COL.SkinWindow(d)
	d:SetFrameStrata("MEDIUM")
	d:SetToplevel(true)
	d:SetClampedToScreen(true)
	d:EnableMouse(true)
	d:Hide()
	if COL.Stack and COL.Stack.Watch then COL.Stack.Watch(d, "details") end
	d.rows = {}
	-- Nested: apply / clear the details plate without a new file-scope local.
	d.ApplyBg = function(self)
		EnsureDB()
		local on = db.detailPanelBg ~= false
		if on then
			COL.SkinWindow(self, 0.985)
		else
			COL.SkinWindow(self, 0)
		end
	end
	d:ApplyBg()

	-- Normal button. A secure close (or a secure item button) protects this frame, and then combat blocks Hide.
	local close = COL.MarkButton(d, "x")
	close:SetPoint("TOPRIGHT", -8, -8)
	close:SetFrameLevel((d:GetFrameLevel() or 1) + 20)
	close:SetScript("OnClick", HideQuestDetails)

	local title = d:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge")
	title:SetPoint("TOPLEFT", 14, -12)
	title:SetPoint("RIGHT", -28, 0)
	title:SetJustifyH("LEFT")
	title:SetTextColor(COL.heading[1], COL.heading[2], COL.heading[3])
	d.title = title
	BurroSkin.FitHeader(d, { title = title, close = close, titleX = 14, titleY = -12, titleMin = 140 })

	local sub = d:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
	sub:SetPoint("TOPLEFT", title, "BOTTOMLEFT", 0, -2)
	sub:SetPoint("RIGHT", -14, 0)
	sub:SetJustifyH("LEFT")
	d.sub = sub

	local scroll = CreateFrame("ScrollFrame", nil, d)
	scroll:SetPoint("TOPLEFT", 12, -48)
	scroll:SetPoint("BOTTOMRIGHT", -12, 128)

	local content = CreateFrame("Frame", nil, scroll)
	content:SetWidth(DETAIL_INNER_W)
	content:SetHeight(1)
	scroll:SetScrollChild(content)
	d.scroll = scroll
	d.content = content

	scroll:EnableMouseWheel(true)
	scroll:SetScript("OnMouseWheel", function(_, delta)
		local cur = scroll:GetVerticalScroll() or 0
		local max = math.max(0, (content:GetHeight() or 0) - (scroll:GetHeight() or 0))
		scroll:SetVerticalScroll(math.min(max, math.max(0, cur - delta * 28)))
	end)

	local whLabel = d:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
	whLabel:SetPoint("BOTTOMLEFT", 14, 102)
	whLabel:SetTextColor(COL.muted[1], COL.muted[2], COL.muted[3])
	whLabel:SetText("Wowhead")

	local urlBox = CreateFrame("EditBox", nil, d, "BackdropTemplate")
	urlBox:SetPoint("BOTTOMLEFT", 14, 78)
	urlBox:SetPoint("BOTTOMRIGHT", -14, 78)
	urlBox:SetHeight(22)
	urlBox:SetAutoFocus(false)
	urlBox:SetFontObject(GameFontHighlightSmall)
	urlBox:SetTextInsets(6, 6, 0, 0)
	urlBox:SetBackdrop({
		bgFile = "Interface\\Buttons\\WHITE8X8",
		edgeFile = "Interface\\Buttons\\WHITE8X8",
		edgeSize = 1,
	})
	urlBox:SetBackdropColor(COL.chip[1], COL.chip[2], COL.chip[3], 1)
	urlBox:SetBackdropBorderColor(COL.line[1], COL.line[2], COL.line[3], 1)
	urlBox:SetTextColor(COL.text[1], COL.text[2], COL.text[3])
	urlBox:SetScript("OnEscapePressed", function(self) self:ClearFocus() end)
	urlBox:SetScript("OnEditFocusGained", function(self) self:HighlightText() end)
	urlBox:SetScript("OnEnterPressed", function(self) self:ClearFocus() end)
	d.urlBox = urlBox

	local function Tip(btn, title, line)
		btn:SetScript("OnEnter", function(self)
			COL.HoverMark(self, true)
			GameTooltip:SetOwner(self, "ANCHOR_TOP")
			GameTooltip:SetText(title, 1, 1, 1)
			GameTooltip:AddLine(line, 0.8, 0.8, 0.8, true)
			GameTooltip:Show()
		end)
		btn:SetScript("OnLeave", function(self)
			COL.HoverMark(self, false)
			GameTooltip:Hide()
		end)
	end

	local function PlaceRow(buttons, y)
		local gap = 4
		local width = ((d:GetWidth() or 380) - 28 - gap * (#buttons - 1)) / #buttons
		for i = 1, #buttons do
			local btn = buttons[i]
			btn:ClearAllPoints()
			btn:SetSize(width, 24)
			if i == 1 then
				btn:SetPoint("BOTTOMLEFT", 14, y)
			else
				btn:SetPoint("LEFT", buttons[i - 1], "RIGHT", gap, 0)
			end
		end
	end

	local mapBtn = COL.PanelButton(d)
	mapBtn:SetText("Map")
	mapBtn:SetScript("OnClick", function()
		d.abandonArmed = nil
		if d.dropBtn then d.dropBtn:SetText("Abandon") end
		if d.row then OpenObjectiveOnMap(d.row) end
	end)
	Tip(mapBtn, "Map", "Opens the zone map and pins the objective. If this step has no pin, chat says what to get.")
	d.mapBtn = mapBtn

	local arrowBtn = COL.PanelButton(d)
	arrowBtn:SetText("Set Arrow")
	arrowBtn:SetScript("OnClick", function()
		d.abandonArmed = nil
		if d.dropBtn then d.dropBtn:SetText("Abandon") end
		if d.row then
			SetArrow(d.row, false, true, true)
			if COL.SyncDetailMarks then COL.SyncDetailMarks(d.row) end
		end
	end)
	Tip(arrowBtn, "Set Arrow", "Points the TomTom arrow at this quest and keeps it there.")
	d.arrowBtn = arrowBtn

	local chatBtn = COL.PanelButton(d)
	chatBtn:SetText("Link")
	chatBtn:SetScript("OnClick", function()
		d.abandonArmed = nil
		if d.dropBtn then d.dropBtn:SetText("Abandon") end
		local url = d.url
		if not url then return end
		d.urlBox:SetFocus()
		d.urlBox:HighlightText()
		Print("|cff71d5ff" .. url .. "|r")
		Print("Wowhead page selected. Copy it with Ctrl+C.")
	end)
	Tip(chatBtn, "Link", "Selects the Wowhead address so you can copy it, and prints it in chat.")
	d.chatBtn = chatBtn
	BurroSkin.Resize(d, {
		minW = 320,
		minH = 360,
		resetW = 380,
		resetH = 520,
		onStop = function(frame, w, h)
			EnsureDB()
			db.detailW, db.detailH = w, h
		end,
	})

	local hardBtn = COL.PanelButton(d)
	hardBtn:SetText("Hard")
	hardBtn:SetScript("OnClick", function()
		d.abandonArmed = nil
		if d.dropBtn then d.dropBtn:SetText("Abandon") end
		if d.row then ApplyQuestMarkToggle(d.row, "hard") end
	end)
	Tip(hardBtn, "Hard", "Asks whether to abandon the quest or only hide it from the route. Unshelve puts it back.")
	d.hardBtn = hardBtn

	local skipBtn = COL.PanelButton(d)
	skipBtn:SetText("Skip")
	skipBtn:SetScript("OnClick", function()
		d.abandonArmed = nil
		if d.dropBtn then d.dropBtn:SetText("Abandon") end
		if d.row then ApplyQuestMarkToggle(d.row, "skip") end
	end)
	Tip(skipBtn, "Skip", "Hides the quest from the route and leaves it in your log. Unskip puts it back.")
	d.skipBtn = skipBtn

	local dropBtn = COL.PanelButton(d)
	dropBtn:SetText("Abandon")
	dropBtn:SetScript("OnClick", function()
		if not d.row then return end
		if not d.abandonArmed then
			d.abandonArmed = true
			dropBtn:SetText("Confirm")
			return
		end
		d.abandonArmed = nil
		dropBtn:SetText("Abandon")
		if AbandonQuestById(d.row.id, d.row.title) then
			HideQuestDetails()
		end
	end)
	Tip(dropBtn, "Abandon", "Removes the quest from your log. Click again to confirm.")
	d.dropBtn = dropBtn

	PlaceRow({ mapBtn, arrowBtn, chatBtn }, 42)
	PlaceRow({ hardBtn, skipBtn, dropBtn }, 12)

	detailUI = d
	return d
end

function COL.SyncDetailMarks(row)
	local d = detailUI
	if not d then return end
	local mark = row and row.mark
	if d.hardBtn then
		d.hardBtn:SetText(mark == "hard" and "Unshelve" or "Hard")
	end
	if d.skipBtn then
		d.skipBtn:SetText(mark == "skip" and "Unskip" or "Skip")
	end
	if d.arrowBtn then
		local pinned = arrowManual and row and row.id and lastArrowQuestId == row.id
		d.arrowBtn:SetText(pinned and "Arrow set" or "Set Arrow")
	end
	if d.dropBtn and not d.abandonArmed then
		d.dropBtn:SetText("Abandon")
	end
end

local function FillQuestDetails(d, row, skipAsync)
	DetailClearRows(d)

	local infoOk, info = pcall(CollectQuestDetails, row)
	if not infoOk or type(info) ~= "table" then
		info = { description = {}, objectives = {}, starter = nil, finisher = nil }
	end

	-- Refresh reward meta (item name may have been a bare id)
	if row.itemId then
		local meta = ResolveItemMeta(row.itemId, (not skipAsync) and function(loaded)
			if not detailUI or not detailUI:IsShown() then return end
			if not detailUI.row or detailUI.row.id ~= row.id then return end
			if loaded.name then detailUI.row.itemName = loaded.name end
			if loaded.link then detailUI.row.itemLink = loaded.link end
			if loaded.tex then detailUI.row.itemTex = loaded.tex end
			FillQuestDetails(detailUI, detailUI.row, true)
		end or nil)
		if meta then
			if meta.name then row.itemName = meta.name end
			if meta.link then row.itemLink = meta.link end
			if meta.tex then row.itemTex = meta.tex end
		end
	end

	if info.description and #info.description > 0 then
		DetailAddHeader(d, "DESCRIPTION")
		for _, line in ipairs(info.description) do
			DetailAddFull(d, line, 0.82, 0.82, 0.86)
		end
		DetailAddSpacer(d, 10)
	end

	DetailAddHeader(d, "WHAT TO DO")
	if row.turnIn then
		DetailAddKV(d, "Status", "Ready to turn in", 0.35, 1, 0.4)
		if info.finisher then
			DetailAddKV(d, "Turn in to", info.finisher)
		elseif row.targetName then
			DetailAddKV(d, "Turn in at", row.targetName)
		end
	elseif info.objectives and #info.objectives > 0 then
		for _, line in ipairs(info.objectives) do
			DetailAddFull(d, line, 1, 1, 1)
		end
	else
		local retry = ObjectivesFromQuestLog(row.id)
		if #retry > 0 then
			for _, line in ipairs(retry) do
				DetailAddFull(d, line, 1, 1, 1)
			end
		else
			DetailAddFull(d, "Could not read objectives from the quest log.", 1, 0.4, 0.4)
			if row.targetName then
				DetailAddKV(d, "Nearest", row.targetName)
			end
		end
	end

	local diff = row.difficulty
	if diff and (diff.severity or 0) > 0 then
		DetailAddSpacer(d, 8)
		DetailAddHeader(d, "DIFFICULTY")
		local sev = diff.severity
		local toneR, toneG, toneB = 1, 0.85, 0.35
		local label = "Caution"
		if sev >= 3 then
			label = "Too hard to solo right now"
			toneR, toneG, toneB = 1, 0.4, 0.35
		elseif sev == 2 then
			label = "Hard for your level"
			toneR, toneG, toneB = 1, 0.55, 0.3
		end
		DetailAddKV(d, "Rating", label, toneR, toneG, toneB)
		if diff.reason then
			DetailAddKV(d, "Why", diff.reason, toneR, toneG, toneB)
		end
	end

	DetailAddSpacer(d, 10)
	DetailAddHeader(d, "HOW TO GET THERE")
	DetailAddKV(d, "Zone", row.zoneName)
	if row.spawn and row.spawn[1] and row.spawn[2] then
		DetailAddKV(d, "Map coords", string.format("%.1f, %.1f", row.spawn[1], row.spawn[2]))
	end
	if row.targetName and not row.turnIn then
		DetailAddKV(d, "Nearest", row.targetName)
	end

	local fromYou
	if QuestRouteFlight and row.world then
		local pw = QuestRouteFlight.PlayerWorld and QuestRouteFlight.PlayerWorld()
		if pw then
			fromYou = QuestRouteFlight.Estimate(pw, row.world)
		end
	end
	if fromYou and fromYou.mode == "fly" then
		DetailAddKV(d, "Suggestion", "FLY", 0.35, 1, 0.55)
		if fromYou.arriveName then
			DetailAddKV(d, "Fly to", fromYou.arriveName, 0.35, 1, 0.55)
		end
		if fromYou.plan then
			DetailAddKV(d, "Plan", fromYou.plan)
		elseif fromYou.via then
			DetailAddKV(d, "Route", tostring(fromYou.via))
		end
		if fromYou.arriveYards then
			DetailAddKV(d, "Then walk", YardsText(fromYou.arriveYards) .. " yd from the flight point")
		end
		if fromYou.walkYards then
			DetailAddKV(d, "Walk-only", YardsText(fromYou.walkYards) .. " yd")
		end
	elseif fromYou and fromYou.walkYards then
		local nFly = QuestRouteFlight and QuestRouteFlight.LearnedCount() or 0
		local walkY = fromYou.walkYards or 0
		local nearby = walkY <= 2000
		local far = walkY > 3500
		if nFly <= 0 then
			DetailAddKV(d, "Suggestion", "walk")
			DetailAddFull(d, "No flight points learned yet — open a flight master once.", 1, 0.7, 0.35)
			DetailAddKV(d, "Walk distance", YardsText(walkY) .. " yd")
		elseif nearby then
			-- Darkshire → north STV (~800 yd): just walk; don't pitch Stormwind
			DetailAddKV(d, "Suggestion", "walk — you're close", 0.55, 0.95, 0.75)
			DetailAddKV(d, "Walk distance", YardsText(walkY) .. " yd")
			if fromYou.usefulFly and fromYou.plan and not fromYou.sameHub then
				DetailAddKV(d, "Alt fly", fromYou.plan, 0.65, 0.7, 0.75)
			end
		elseif fromYou.usefulFly and fromYou.plan and far then
			DetailAddKV(d, "Suggestion", "FLY (cross-zone)", 0.35, 1, 0.55)
			if fromYou.arriveName then
				DetailAddKV(d, "Fly to", fromYou.arriveName, 0.35, 1, 0.55)
			end
			DetailAddKV(d, "Plan", fromYou.plan)
			if fromYou.arriveYards then
				DetailAddKV(d, "Then walk", YardsText(fromYou.arriveYards) .. " yd from the flight point")
			end
			DetailAddKV(d, "Walk-only", YardsText(walkY) .. " yd")
		elseif fromYou.usefulFly and fromYou.plan and not fromYou.sameHub then
			DetailAddKV(d, "Suggestion", "walk from here")
			DetailAddKV(d, "Alt fly", fromYou.plan)
			DetailAddKV(d, "Walk distance", YardsText(walkY) .. " yd")
		else
			DetailAddKV(d, "Suggestion", "walk")
			DetailAddKV(d, "Walk distance", YardsText(walkY) .. " yd")
			if fromYou.nearestHubName then
				DetailAddFull(
					d,
					string.format(
						"Nearest FP (%s) is still %.0f yd from the objective — walking straight is better.",
						fromYou.nearestHubName,
						fromYou.nearestHubYards or 0
					),
					0.65,
					0.7,
					0.75
				)
			end
		end
	else
		DetailAddKV(d, "Travel", DistText(row))
	end
	if row.fromYouYards and not row.far and row.fromYouYards < 400000 then
		DetailAddKV(d, "From you", YardsText(row.fromYouYards) .. " yd", 0.55, 0.95, 0.75)
	end
	if row.legIndex and row.legIndex > 1 and row.dist then
		DetailAddKV(d, "Next leg", YardsText(row.dist) .. " yd (chained)", 0.7, 0.85, 1)
	end

	if row.itemUse and (row.itemId or row.itemTex) then
		DetailAddSpacer(d, 10)
		DetailAddHeader(d, "USE ITEM")
		DetailAddItemKV(d, "Required", row.itemId, row.itemName, row.itemLink, row.itemTex, true)
		if row.itemId then
			DetailAddKV(d, "Item ID", tostring(row.itemId), 0.55, 0.6, 0.65)
		end
	end

	DetailAddSpacer(d, 10)
	DetailAddHeader(d, "REWARDS")
	DetailAddKV(d, "XP", FormatXP(row.xp), 0.45, 0.95, 0.45)
	DetailAddKV(d, "Gold", FormatMoney(row.money), 1, 0.85, 0.25)
	do
		local rid = row.rewardItemId or ((not row.itemUse) and row.itemId) or nil
		local rname = row.rewardItemName or ((not row.itemUse) and row.itemName) or nil
		local rlink = row.rewardItemLink or ((not row.itemUse) and row.itemLink) or nil
		local rtex = row.rewardItemTex or ((not row.itemUse) and row.itemTex) or nil
		local rchoice = row.rewardItemChoice or ((not row.itemUse) and row.itemChoice)
		if rid or rtex then
			DetailAddItemKV(d, rchoice and "Choice" or "Item", rid, rname, rlink, rtex)
			if rid then
				DetailAddKV(d, "Item ID", tostring(rid), 0.55, 0.6, 0.65)
			end
		else
			DetailAddKV(d, "Item", "—")
		end
	end

	if info.starter or info.finisher then
		DetailAddSpacer(d, 10)
		DetailAddHeader(d, "NPCS")
		DetailAddKV(d, "Starts", info.starter)
		DetailAddKV(d, "Ends", info.finisher)
	end

	d.content:SetWidth(DETAIL_INNER_W)
	d.content:SetHeight(math.max((d._y or 0) + 8, 200))
	d.scroll:SetVerticalScroll(0)
end

--- Keep an open details panel in sync with live quest log / route rebuilds (any quest).
local function RefreshOpenQuestDetails()
	if not detailUI or not detailUI:IsShown() or not detailUI.row or not detailUI.row.id then
		return
	end
	local qid = detailUI.row.id
	local fresh
	for _, row in ipairs(lastRoute or {}) do
		if row.id == qid then
			fresh = row
			break
		end
	end
	if not fresh then
		detailUI.stickyOpen = nil
		COL.HideSafe(detailUI)
		return
	end

	local scrollPos = 0
	if detailUI.scroll then
		scrollPos = detailUI.scroll:GetVerticalScroll() or 0
	end

	detailUI.row = fresh
	detailUI.title:SetText(fresh.title or "Quest")
	local status = fresh.turnIn and "|cff55ff55Ready to turn in|r"
		or string.format("|cffffff88%d%% complete|r", math.floor((fresh.progress or 0) * 100))
	detailUI.sub:SetText(
		string.format("Lv %s  ·  %s  ·  id %s", tostring(fresh.level or "?"), status, tostring(fresh.id or "?"))
	)
	FillQuestDetails(detailUI, fresh, true)
	if COL.SyncDetailMarks then COL.SyncDetailMarks(fresh) end

	if detailUI.scroll then
		local maxScroll = 0
		if detailUI.scroll.GetVerticalScrollRange then
			maxScroll = detailUI.scroll:GetVerticalScrollRange() or 0
		end
		detailUI.scroll:SetVerticalScroll(math.min(scrollPos, maxScroll))
	end
	if detailUI.stickyOpen then
		detailUI:Raise()
	end
end

--- opts: { noArrow=true } when opening from the Item cell (keep panel, don't yank TomTom)
ShowQuestDetails = function(row, opts)
	if not row then return end
	opts = opts or {}
	local ok, err = pcall(function()
		EnsureDB()
		BuildUI()
		local d = BuildDetailPanel()
		d.row = row
		d.abandonArmed = nil
		d.stickyOpen = true
		d.title:SetText(row.title or "Quest")

		local status = row.turnIn and "|cff55ff55Ready to turn in|r" or string.format("|cffffff88%d%% complete|r", math.floor((row.progress or 0) * 100))
		d.sub:SetText(string.format("Lv %s  ·  %s  ·  id %s", tostring(row.level or "?"), status, tostring(row.id or "?")))

		FillQuestDetails(d, row)
		if COL.SyncDetailMarks then COL.SyncDetailMarks(row) end

		local url = WowheadQuestURL(row.id, row.title)
		d.url = url
		d.urlBox:SetText(url or "")
		d.urlBox:SetCursorPosition(0)

		PlaceDetailPanel(ui)
		d:Show()
		d:Raise()
		if not opts.noArrow and not row.mark and not row.shelved then
			SetArrow(row, true, true, false)
		end
	end)
	if not ok then
		Print("details failed: " .. tostring(err))
	end
end

BuildSettings = function(parent)
	if settingsUI then return settingsUI end
	local s = CreateFrame("Frame", "QuestRouteSettings", UIParent, "BackdropTemplate")
	EnsureDB()
	s:SetSize(db.settingsW or SETTINGS_W, db.settingsH or SETTINGS_H)
	s:SetPoint("CENTER", UIParent, "CENTER", 0, 40)
	COL.SkinWindow(s, 0.985)
	s:SetFrameStrata("MEDIUM")
	s:SetToplevel(true)
	s:SetMovable(true)
	s:SetClampedToScreen(true)
	s:EnableMouse(true)
	s:Hide()
	if COL.Stack and COL.Stack.Watch then COL.Stack.Watch(s, "settings") end
	s:SetScript("OnMouseDown", function(self) COL.BringUp(self) end)
	local drag = CreateFrame("Frame", nil, s)
	drag:SetPoint("TOPLEFT", 0, 0)
	drag:SetPoint("TOPRIGHT", 0, 0)
	drag:SetHeight(36)
	drag:EnableMouse(true)
	drag:RegisterForDrag("LeftButton")
	drag:SetScript("OnDragStart", function() s:StartMoving() end)
	drag:SetScript("OnDragStop", function()
		s:StopMovingOrSizing()
		local point, _, rel, x, y = s:GetPoint(1)
		if point then
			EnsureDB()
			local left, top = s:GetLeft(), s:GetTop()
			if left and top then
				db.settingsPoint = {
					"TOPLEFT", "TOPLEFT",
					left - (UIParent:GetLeft() or 0),
					top - (UIParent:GetTop() or 0),
				}
			else
				db.settingsPoint = { point, rel or "CENTER", x or 0, y or 0 }
			end
		end
	end)
	local title = s:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge")
	title:SetPoint("TOPLEFT", 16, -12)
	title:SetText("Settings")
	title:SetTextColor(COL.accent[1], COL.accent[2], COL.accent[3])

	local close = COL.MarkButton(s, "x")
	close:SetPoint("TOPRIGHT", -8, -8)
	close:SetFrameLevel((s:GetFrameLevel() or 1) + 12)
	close:SetScript("OnClick", function()
		s:Hide()
	end)
	BurroSkin.Resize(s, {
		minW = 360,
		minH = 320,
		resetW = SETTINGS_W,
		resetH = SETTINGS_H,
		onStop = function(frame, w, h)
			EnsureDB()
			db.settingsW, db.settingsH = w, h
		end,
	})
	local searchOk, search = pcall(CreateFrame, "EditBox", "QuestRouteSettingsSearch", s, "SearchBoxTemplate")
	if not searchOk or not search then
		search = CreateFrame("EditBox", nil, s, "BackdropTemplate")
		search:SetAutoFocus(false)
		search:SetFontObject(GameFontHighlightSmall)
		search:SetTextInsets(8, 8, 0, 0)
		COL.Chip(search)
	end
	search:SetSize(180, 20)
	search:SetPoint("RIGHT", close, "LEFT", -8, 0)
	search:SetFrameLevel((s:GetFrameLevel() or 1) + 12)
	if search.Instructions then search.Instructions:SetText("Search") end
	title:SetPoint("RIGHT", search, "LEFT", -12, 0)
	title:SetJustifyH("LEFT")
	BurroSkin.FitHeader(s, { title = title, close = close, keep = { search }, titleX = 16, titleY = -12, titleMin = 90 })
	search:SetScript("OnEscapePressed", function(box)
		box:SetText("")
		box:ClearFocus()
	end)
	search:SetScript("OnEnterPressed", function(box) box:ClearFocus() end)
	search:SetScript("OnTextChanged", function(box)
		if SearchBoxTemplate_OnTextChanged then pcall(SearchBoxTemplate_OnTextChanged, box) end
		if s.ApplySearch then s:ApplySearch(box:GetText()) end
	end)
	s.search = search

	local function MakePage()
		local p = CreateFrame("Frame", nil, s)
		p:SetPoint("TOPLEFT", 140, -36)
		p:SetPoint("BOTTOMRIGHT", -12, 10)
		p:SetFrameLevel((s:GetFrameLevel() or 1) + 6)
		p:EnableMouse(true)
		p:Hide()
		return p
	end

	local routePage = MakePage()
	local extrasPage = MakePage()
	local about = MakePage()

	-- --- Route: columns + pathing / waypoints ---
	local y = -4
	y = COL.SettingHead(routePage, y, "Columns")

	for _, def in ipairs(COL_DEFS) do
		local cb
		cb, y = COL.SettingCheck(routePage, y, def.label)
		cb:SetChecked(ColVisible(def.key))
		cb:SetScript("OnClick", function(self)
			EnsureDB()
			db.cols[def.key] = self:GetChecked() and true or false
			if ui and ui:IsShown() then
				LayoutColumns()
				RefreshUI("questie")
			end
		end)
	end

	y = COL.SettingHead(routePage, y - 8, "Pathing")

	local chain
	chain, y = COL.SettingCheck(routePage, y, "Chained path", "Nearby stops stay together, instead of ranking everything only from you.")
	chain:SetChecked(db.chain ~= false)
	chain:SetScript("OnClick", function(self)
		EnsureDB()
		db.chain = self:GetChecked() and true or false
		if parent.OnRefresh then parent.OnRefresh() end
	end)
	chain:SetScript("OnEnter", function(self)
		GameTooltip:SetOwner(self, "ANCHOR_LEFT")
		GameTooltip:SetText("Chained path", 1, 1, 1)
		GameTooltip:AddLine("Orders stops from the previous one, so nearby walk legs stay together instead of ranking everything only from you.", 0.8, 0.8, 0.8, true)
		GameTooltip:Show()
	end)
	chain:SetScript("OnLeave", function() GameTooltip:Hide() end)
	s.chain = chain

	local arrowCb
	arrowCb, y = COL.SettingCheck(routePage, y, "TomTom waypoints", "Off leaves the arrow alone so you can do a side task.")
	arrowCb:SetChecked(db.setArrow ~= false)
	arrowCb:SetScript("OnClick", function(self)
		SetWaypointsEnabled(self:GetChecked() and true or false, false)
	end)
	arrowCb:SetScript("OnEnter", function(self)
		GameTooltip:SetOwner(self, "ANCHOR_LEFT")
		GameTooltip:SetText("TomTom waypoints", 1, 1, 1)
		GameTooltip:AddLine("Off: Quest Route stops writing TomTom so you can do a side task with your own arrow.", 0.8, 0.8, 0.8, true)
		GameTooltip:AddLine("On: arrow follows the route (and combat on-task).", 0.8, 0.8, 0.8, true)
		GameTooltip:Show()
	end)
	arrowCb:SetScript("OnLeave", function() GameTooltip:Hide() end)
	s.arrowCb = arrowCb

	local pinSticky
	pinSticky, y = COL.SettingCheck(routePage, y, "Pin overrides auto", "A row you pin keeps the arrow until you clear it or finish the quest.")
	pinSticky:SetChecked(db.pinSticky ~= false)
	pinSticky:SetScript("OnClick", function(self)
		EnsureDB()
		db.pinSticky = self:GetChecked() and true or false
		if db.pinSticky then
			Print("pin sticky — row pick keeps the arrow through quest updates")
		else
			Print("pin soft — quest updates return the arrow to #1")
			if arrowManual then
				ClearManualPin(true)
			end
		end
		UpdatePinChrome()
	end)
	pinSticky:SetScript("OnEnter", function(self)
		GameTooltip:SetOwner(self, "ANCHOR_LEFT")
		GameTooltip:SetText("Pin overrides auto", 1, 1, 1)
		GameTooltip:AddLine("On: right-click a row and that destination sticks until you clear it or finish the quest.", 0.8, 0.8, 0.8, true)
		GameTooltip:AddLine("Off: a row pick is temporary — the next quest update puts the arrow back on #1.", 0.8, 0.8, 0.8, true)
		GameTooltip:AddLine("Clear a pin: right-click the amber row again, or press Auto.", COL.accent[1], COL.accent[2], COL.accent[3], true)
		GameTooltip:Show()
	end)
	pinSticky:SetScript("OnLeave", function() GameTooltip:Hide() end)
	s.pinSticky = pinSticky

	local detailBg
	detailBg, y = COL.SettingCheck(routePage, y, "Details background", "Off leaves the quest text on the world, with no plate behind it.")
	detailBg:SetChecked(db.detailPanelBg ~= false)
	detailBg:SetScript("OnClick", function(self)
		EnsureDB()
		db.detailPanelBg = self:GetChecked() and true or false
		if detailUI and detailUI.ApplyBg then
			detailUI:ApplyBg()
		end
		Print("details background " .. (db.detailPanelBg and "on" or "off"))
	end)
	detailBg:SetScript("OnEnter", function(self)
		GameTooltip:SetOwner(self, "ANCHOR_LEFT")
		GameTooltip:SetText("Details background", 1, 1, 1)
		GameTooltip:AddLine("On: dark plate behind the quest details panel (default).", 0.8, 0.8, 0.8, true)
		GameTooltip:AddLine("Off: text and icons only — see the world through the panel.", 0.8, 0.8, 0.8, true)
		GameTooltip:Show()
	end)
	detailBg:SetScript("OnLeave", function() GameTooltip:Hide() end)
	s.detailBg = detailBg

	y = COL.SettingHead(routePage, y - 4, "List")
	local rankRow = CreateFrame("Frame", nil, routePage)
	rankRow:SetHeight(28)
	rankRow.kind = "check"
	rankRow:SetPoint("TOPLEFT", 2, y)
	rankRow:SetPoint("RIGHT", routePage, "RIGHT", -2, 0)
	COL.RememberRow(routePage, rankRow, "quests to rank list length")
	local topLabel = rankRow:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
	topLabel:SetPoint("LEFT", 0, 0)
	topLabel:SetText("Quests to rank")
	topLabel:SetTextColor(COL.text[1], COL.text[2], COL.text[3])
	local rankList = {}
	for n = 1, TOP_N_MAX do rankList[n] = n end
	local rankDrop = COL.Drop(rankRow)
	rankDrop:SetPoint("RIGHT", -2, 0)
	rankDrop:SetSize(72, 22)
	rankDrop:SetChoices(rankList, ClampTopN(db.topN), function(n)
		SetTopN(n, true)
	end)
	rankDrop:SetScript("OnEnter", function(self)
		COL.HoverMark(self, true)
		GameTooltip:SetOwner(self, "ANCHOR_LEFT")
		GameTooltip:SetText("Quests to rank", 1, 1, 1)
		GameTooltip:AddLine("How many quests appear in the ranked list (1–" .. tostring(TOP_N_MAX) .. "). Does not change Hard/Skip shelving.", 0.8, 0.8, 0.8, true)
		GameTooltip:AddLine("/route top <n>", COL.accent[1], COL.accent[2], COL.accent[3], true)
		GameTooltip:Show()
	end)
	rankDrop:HookScript("OnLeave", function() GameTooltip:Hide() end)
	s.topNBox = {
		HasFocus = function() return false end,
		SetText = function(_, text) rankDrop:SetValue(text) end,
	}

	-- --- Extras: opt-in helpers (off by default) ---
	local ey = COL.SettingHead(extrasPage, -4, "Chat")

	local lootTotal
	lootTotal, ey = COL.SettingCheck(extrasPage, ey, "Loot details", "Under a loot line: bags, bank, vendor, and auction value.")
	lootTotal:SetChecked(db.lootStackTotal == true)
	lootTotal:SetScript("OnClick", function(self)
		EnsureDB()
		db.lootStackTotal = self:GetChecked() and true or false
		EnsureLootStackFilter()
		Print("loot stack totals " .. (db.lootStackTotal and "on" or "off"))
	end)
	lootTotal:SetScript("OnEnter", function(self)
		GameTooltip:SetOwner(self, "ANCHOR_LEFT")
		GameTooltip:SetText("chat: loot details", 1, 1, 1)
		GameTooltip:AddLine("When you loot stackable items (cloth, quest mats), chat shows bags, bank, vendor, and auction value under the loot line.", 0.8, 0.8, 0.8, true)
		GameTooltip:AddLine("Auction uses Auctionator prices when available.", 0.8, 0.8, 0.8, true)
		GameTooltip:AddLine("Off by default. Useful while farming quest reagents.", COL.accent[1], COL.accent[2], COL.accent[3], true)
		GameTooltip:Show()
	end)
	lootTotal:SetScript("OnLeave", function() GameTooltip:Hide() end)
	s.lootTotal = lootTotal

	local junkTotal
	junkTotal, ey = COL.SettingCheck(extrasPage, ey, "Junk vendor value", "The sell price of junk in your bags, above your gold.")
	junkTotal:SetChecked(db.junkVendorTotal == true)
	junkTotal:SetScript("OnClick", function(self)
		EnsureDB()
		db.junkVendorTotal = self:GetChecked() and true or false
		if QuestRouteJunkValue and QuestRouteJunkValue.Refresh then
			QuestRouteJunkValue.Refresh()
		end
		Print("junk vendor value " .. (db.junkVendorTotal and "on" or "off"))
	end)
	junkTotal:SetScript("OnEnter", function(self)
		GameTooltip:SetOwner(self, "ANCHOR_LEFT")
		GameTooltip:SetText("chat: junk vendor value", 1, 1, 1)
		GameTooltip:AddLine("Sums the sell price of junk-marked bag items (grey trash / Peddler coins) and shows it above your bag gold.", 0.8, 0.8, 0.8, true)
		GameTooltip:AddLine("Off by default. /route junk toggles this.", COL.accent[1], COL.accent[2], COL.accent[3], true)
		GameTooltip:Show()
	end)
	junkTotal:SetScript("OnLeave", function() GameTooltip:Hide() end)
	s.junkTotal = junkTotal

	local repStanding
	repStanding, ey = COL.SettingCheck(extrasPage, ey, "Reputation details", "Standing and percent to the next rank, on the reputation line.")
	repStanding:SetChecked(db.repStanding == true)
	repStanding:SetScript("OnClick", function(self)
		EnsureDB()
		db.repStanding = self:GetChecked() and true or false
		EnsureRepStandingFilter()
		if db.repStanding then
			local sample = DescribeWatchedRep()
			if sample then
				Print("rep standing in chat on · watched: " .. sample)
			else
				Print("rep standing in chat on · shows on next reputation gain/loss in chat")
			end
		else
			Print("rep standing in chat off")
		end
	end)
	repStanding:SetScript("OnEnter", function(self)
		GameTooltip:SetOwner(self, "ANCHOR_LEFT")
		GameTooltip:SetText("chat: reputation details", 1, 1, 1)
		GameTooltip:AddLine("Annotates reputation chat lines with standing progress and % to the next rank — e.g. (Friendly 350/3000 — 12%). Nothing appears until you gain or lose rep.", 0.8, 0.8, 0.8, true)
		GameTooltip:AddLine("Off by default. /route rep toggles this.", COL.accent[1], COL.accent[2], COL.accent[3], true)
		GameTooltip:Show()
	end)
	repStanding:SetScript("OnLeave", function() GameTooltip:Hide() end)
	s.repStanding = repStanding

	local auctionChat
	auctionChat, ey = COL.SettingCheck(extrasPage, ey, "Auction details", "Listing count and sale notes under the yellow auction line.")
	auctionChat:SetChecked(db.auctionChat == true)
	auctionChat:SetScript("OnClick", function(self)
		EnsureDB()
		db.auctionChat = self:GetChecked() and true or false
		db.auctionChatSet = true
		if QuestRouteAuctionChat and QuestRouteAuctionChat.Refresh then
			QuestRouteAuctionChat.Refresh()
		end
		Print("auction chat " .. (db.auctionChat and "on" or "off"))
	end)
	auctionChat:SetScript("OnEnter", function(self)
		GameTooltip:SetOwner(self, "ANCHOR_LEFT")
		GameTooltip:SetText("chat: auction details", 1, 1, 1)
		GameTooltip:AddLine("Creating an auction: listing count and estimated total value.", 0.8, 0.8, 0.8, true)
		GameTooltip:AddLine("Sold: gross/net estimate and clock time when mail gold should arrive (~1 hour).", 0.8, 0.8, 0.8, true)
		GameTooltip:AddLine("The sale note is added under the yellow auction line.", 0.8, 0.8, 0.8, true)
		GameTooltip:AddLine("On unless you turn it off. /route auction toggles this.", COL.accent[1], COL.accent[2], COL.accent[3], true)
		GameTooltip:Show()
	end)
	auctionChat:SetScript("OnLeave", function() GameTooltip:Hide() end)
	s.auctionChat = auctionChat

	ey = COL.SettingHead(extrasPage, ey - 4, "Map")
	local fishLevels
	fishLevels, ey = COL.SettingCheck(extrasPage, ey, "Fishing level ranges", "Each zone shows the Fishing skill you need. Off by default.")
	fishLevels:SetChecked(db.fishLevels == true)
	fishLevels:SetScript("OnClick", function(self)
		EnsureDB()
		db.fishLevels = self:GetChecked() and true or false
		if QuestRouteFishLevels and QuestRouteFishLevels.Refresh then
			QuestRouteFishLevels.Refresh()
		end
		Print("fishing skill on map " .. (db.fishLevels and "on" or "off"))
	end)
	fishLevels:SetScript("OnEnter", function(self)
		GameTooltip:SetOwner(self, "ANCHOR_LEFT")
		GameTooltip:SetText("map: fishing level ranges", 1, 1, 1)
		GameTooltip:AddLine("Continent: each zone shows the minimum Fishing skill to cast. Zone map: min, no-escape, and your skill.", 0.8, 0.8, 0.8, true)
		GameTooltip:AddLine("Red = too low, yellow = some fish escape, green = solid. Off by default. /route fishing toggles this.", COL.accent[1], COL.accent[2], COL.accent[3], true)
		GameTooltip:Show()
	end)
	fishLevels:SetScript("OnLeave", function() GameTooltip:Hide() end)
	s.fishLevels = fishLevels

	local mapLevels
	mapLevels, ey = COL.SettingCheck(extrasPage, ey, "Level ranges", "Outlines each area and writes its level range. Off by default.")
	mapLevels:SetChecked(db.mapLevels == true)
	mapLevels:SetScript("OnClick", function(self)
		EnsureDB()
		db.mapLevels = self:GetChecked() and true or false
		if QuestRouteMapLevels and QuestRouteMapLevels.Refresh then
			QuestRouteMapLevels.Refresh()
		end
		Print("map level ranges " .. (db.mapLevels and "on" or "off"))
	end)
	mapLevels:SetScript("OnEnter", function(self)
		GameTooltip:SetOwner(self, "ANCHOR_LEFT")
		GameTooltip:SetText("map: level ranges", 1, 1, 1)
		GameTooltip:AddLine("Outlines each area on the world map and writes its level range. Color is versus you.", 0.8, 0.8, 0.8, true)
		GameTooltip:AddLine("Grey trivial, green easy, yellow your range, orange and red above you.", COL.accent[1], COL.accent[2], COL.accent[3], true)
		GameTooltip:AddLine("Off by default. Continent shows zones; a zone shows pockets. /route levels toggles this.", COL.accent[1], COL.accent[2], COL.accent[3], true)
		GameTooltip:Show()
	end)
	mapLevels:SetScript("OnLeave", function() GameTooltip:Hide() end)
	s.mapLevels = mapLevels

	-- --- About ---
	local aboutIcon = about:CreateFontString(nil, "OVERLAY")
	aboutIcon:SetPoint("TOP", 0, -8)
	if not SetIcon(aboutIcon, "compass", 22) then
		aboutIcon:SetText("")
	end
	aboutIcon:SetTextColor(COL.accent[1], COL.accent[2], COL.accent[3])

	local aboutTitle = about:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge")
	aboutTitle:SetPoint("TOP", aboutIcon, "BOTTOM", 0, -4)
	aboutTitle:SetTextColor(COL.heading[1], COL.heading[2], COL.heading[3])
	aboutTitle:SetText("Quest Route")

	local scroll = CreateFrame("ScrollFrame", nil, about)
	scroll:SetPoint("TOPLEFT", 6, -58)
	scroll:SetPoint("BOTTOMRIGHT", -6, 6)
	local child = CreateFrame("Frame", nil, scroll)
	local childW = 300
	child:SetWidth(childW)
	child:SetHeight(1)
	scroll:SetScrollChild(child)
	scroll:EnableMouseWheel(true)
	local function ScrollAbout(_, delta)
		local cur = scroll:GetVerticalScroll() or 0
		local maxScroll = math.max(0, (child:GetHeight() or 0) - (scroll:GetHeight() or 0))
		scroll:SetVerticalScroll(math.min(maxScroll, math.max(0, cur - delta * 28)))
	end
	scroll:SetScript("OnMouseWheel", ScrollAbout)
	about:EnableMouseWheel(true)
	about:SetScript("OnMouseWheel", ScrollAbout)

	local ay = -2
	local function AddHeading(text)
		local fs = child:CreateFontString(nil, "OVERLAY", "GameFontNormal")
		fs:SetPoint("TOPLEFT", 2, ay)
		fs:SetWidth(childW - 4)
		fs:SetJustifyH("LEFT")
		fs:SetTextColor(0.78, 0.80, 0.84)
		fs:SetText(text)
		ay = ay - 18
	end
	local function AddCopy(text)
		local fs = child:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
		fs:SetPoint("TOPLEFT", 2, ay)
		fs:SetWidth(childW - 4)
		fs:SetJustifyH("LEFT")
		fs:SetJustifyV("TOP")
		fs:SetWordWrap(true)
		fs:SetSpacing(2)
		fs:SetText(text)
		local h = fs:GetStringHeight() or 0
		if h < 8 then
			local lines = 1
			for _ in text:gmatch("\n") do lines = lines + 1 end
			h = lines * 14
		end
		ay = ay - h - 8
	end
	local function AddLink(url)
		local box = CreateFrame("EditBox", nil, child, "InputBoxTemplate")
		box:SetAutoFocus(false)
		box:SetFontObject(GameFontHighlightSmall)
		box:SetHeight(18)
		box:SetPoint("TOPLEFT", 6, ay)
		box:SetPoint("RIGHT", child, "RIGHT", -8, 0)
		box:SetText(url)
		box:SetCursorPosition(0)
		box:SetScript("OnEscapePressed", function(self) self:ClearFocus() end)
		box:SetScript("OnEditFocusGained", function(self) self:HighlightText() end)
		box:SetScript("OnEditFocusLost", function(self) self:HighlightText(0, 0) end)
		ay = ay - 26
	end

	local version = ""
	if C_AddOns and C_AddOns.GetAddOnMetadata then
		version = C_AddOns.GetAddOnMetadata(ADDON, "Version") or ""
	elseif GetAddOnMetadata then
		version = GetAddOnMetadata(ADDON, "Version") or ""
	end
	if version ~= "" then
		AddCopy("Version " .. version)
	end

	AddHeading("About")
	AddCopy("Quest Route is by Burro, for the Forever client. It orders the quests in your log. You decide what comes first.")
	AddLink("https://github.com/danieljrobles/worldofwarcraft")

	AddHeading("Requirements")
	AddCopy("Quest Route uses these.")
	local requirements = {
		{ "Questie", "Distances, objectives, and the route.", "https://www.curseforge.com/wow/addons/questie" },
		{ "QuestieDB", "The database Questie reads. Install it with Questie.", "https://www.curseforge.com/wow/addons/questiedb" },
		{ "TomTom", "The arrow. The list still works without it.", "https://www.curseforge.com/wow/addons/tomtom" },
		{ "All The Things", "Item names the client has not seen yet.", "https://www.curseforge.com/wow/addons/all-the-things" },
	}
	for i = 1, #requirements do
		local name, why, url = requirements[i][1], requirements[i][2], requirements[i][3]
		local nameFs = child:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
		nameFs:SetPoint("TOPLEFT", 2, ay)
		nameFs:SetWidth(childW - 4)
		nameFs:SetJustifyH("LEFT")
		nameFs:SetText(name)
		ay = ay - 14
		AddCopy(why)
		AddLink(url)
	end

	AddHeading("Icons")
	AddCopy("The gear and the compass are RPG Awesome, by Daniela Howe and Ivan Montiel.\n\nThe font is under the SIL Open Font License 1.1. A copy is in this addon's Fonts folder.\n\nThe pictures began as Game Icons, game-icons.net.")
	AddLink("https://github.com/nagoshiashumari/Rpg-Awesome")
	child:SetHeight(math.max(1, -ay + 8))

	local pages = {
		route = routePage,
		extras = extrasPage,
		about = about,
	}
	local pageNames = { route = "Quest Route", extras = "Extras", about = "About" }
	local navOrder = { "route", "extras", "about" }
	local rule = s:CreateTexture(nil, "ARTWORK")
	rule:SetWidth(1)
	rule:SetPoint("TOPLEFT", 132, -36)
	rule:SetPoint("BOTTOMLEFT", 132, 12)
	rule:SetColorTexture(COL.line[1], COL.line[2], COL.line[3], 1)
	s.nav = {}
	for i = 1, #navOrder do
		local id = navOrder[i]
		local b = CreateFrame("Button", nil, s)
		b:SetSize(116, 26)
		b:SetPoint("TOPLEFT", 12, -40 - (i - 1) * 30)
		b:SetFrameLevel((s:GetFrameLevel() or 1) + 12)
		local bg = b:CreateTexture(nil, "BACKGROUND")
		bg:SetAllPoints()
		b.bg = bg
		local bar = b:CreateTexture(nil, "ARTWORK")
		bar:SetWidth(3)
		bar:SetPoint("TOPLEFT", 0, -4)
		bar:SetPoint("BOTTOMLEFT", 0, 4)
		bar:SetColorTexture(COL.accent[1], COL.accent[2], COL.accent[3], 1)
		bar:Hide()
		b.bar = bar
		local lab = b:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
		lab:SetPoint("LEFT", 10, 0)
		lab:SetText(pageNames[id])
		b.lab = lab
		b.id = id
		b:SetScript("OnClick", function(self)
			if s.ShowPage then s.ShowPage(self.id) end
		end)
		b:SetScript("OnEnter", function(self)
			if s.page ~= self.id then
				self.lab:SetTextColor(COL.text[1], COL.text[2], COL.text[3])
			end
		end)
		b:SetScript("OnLeave", function()
			if s.PaintNav then s:PaintNav() end
		end)
		s.nav[i] = b
	end

	function s:PaintNav()
		for n = 1, #self.nav do
			local b = self.nav[n]
			b.bg:SetColorTexture(0, 0, 0, 0)
			if b.id == self.page then
				b.lab:SetTextColor(COL.heading[1], COL.heading[2], COL.heading[3])
				if b.bar then b.bar:Show() end
			else
				b.lab:SetTextColor(COL.muted[1], COL.muted[2], COL.muted[3])
				if b.bar then b.bar:Hide() end
			end
		end
	end

	local function ShowPage(page)
		if page == "options" or page == "cols" or page == "columns" or page == "settings" then
			page = "route"
		elseif page ~= "extras" and page ~= "about" then
			page = "route"
		end
		s.page = page
		for name, frame in pairs(pages) do
			frame:SetShown(name == page)
		end
		s:PaintNav()
	end
	s.ShowPage = ShowPage

	function s:ApplySearch(raw)
		local q = (raw or ""):lower():gsub("^%s+", ""):gsub("%s+$", "")
		local function Reflow(page)
			local rows = page.searchRows
			if not rows then return 0 end
			local show = {}
			for i = 1, #rows do
				local row = rows[i]
				local blob = (row.search or ""):lower()
				if q == "" or row.kind == "head" then
					show[i] = q == ""
				else
					show[i] = blob:find(q, 1, true) and true or false
				end
			end
			if q ~= "" then
				for i = 1, #rows do
					if rows[i].kind == "head" then
						local headHit = ((rows[i].search or ""):lower()):find(q, 1, true) and true or false
						local child = false
						for j = i + 1, #rows do
							if rows[j].kind == "head" then break end
							if headHit then show[j] = true end
							if show[j] then child = true end
						end
						show[i] = headHit or child
					end
				end
			end
			local y = -4
			local hits = 0
			for i = 1, #rows do
				local row = rows[i]
				if show[i] then
					row:ClearAllPoints()
					row:SetPoint("TOPLEFT", page, "TOPLEFT", 2, y)
					row:SetPoint("RIGHT", page, "RIGHT", -2, 0)
					row:Show()
					y = y - (row:GetHeight() or 26) - 2
					if row.kind ~= "head" then hits = hits + 1 end
				else
					row:Hide()
				end
			end
			return hits
		end
		local routeHits = Reflow(routePage)
		local extraHits = Reflow(extrasPage)
		if q ~= "" then
			local aboutHit = q == "about" or q == "questie" or q == "tomtom"
			if routeHits == 0 and extraHits > 0 and s.page ~= "extras" then
				ShowPage("extras")
			elseif extraHits == 0 and routeHits > 0 and s.page ~= "route" then
				ShowPage("route")
			elseif routeHits == 0 and extraHits == 0 and aboutHit then
				ShowPage("about")
			end
		end
	end

	ShowPage("route")
	s:ApplySearch("")

	local function Soften(frame)
		if not frame or not frame.GetNumRegions then return end
		for i = 1, frame:GetNumRegions() do
			local region = select(i, frame:GetRegions())
			if region and region.GetObjectType and region:GetObjectType() == "FontString" then
				local r, g, b = region:GetTextColor()
				if r and g and b and r > 0.9 and g > 0.9 and b > 0.9 then
					region:SetTextColor(COL.text[1], COL.text[2], COL.text[3])
				end
			end
		end
	end
	Soften(routePage)
	Soften(extrasPage)
	Soften(about)
	Soften(child)

	s:HookScript("OnHide", COL.CloseMenus)
	local function ShutMenus() COL.CloseMenus() end
	s:HookScript("OnMouseDown", ShutMenus)
	routePage:HookScript("OnMouseDown", ShutMenus)
	extrasPage:HookScript("OnMouseDown", ShutMenus)
	about:HookScript("OnMouseDown", ShutMenus)

	s:SetScript("OnShow", function()
		EnsureDB()
		chain:SetChecked(db.chain ~= false)
		arrowCb:SetChecked(db.setArrow ~= false)
		pinSticky:SetChecked(db.pinSticky ~= false)
		detailBg:SetChecked(db.detailPanelBg ~= false)
		rankDrop:SetValue(ClampTopN(db.topN))
		lootTotal:SetChecked(db.lootStackTotal == true)
		repStanding:SetChecked(db.repStanding == true)
		mapLevels:SetChecked(db.mapLevels == true)
		junkTotal:SetChecked(db.junkVendorTotal == true)
		fishLevels:SetChecked(db.fishLevels == true)
		auctionChat:SetChecked(db.auctionChat == true)
	end)

	settingsUI = s
	return s
end

function combatFocus.BuildRank(f)
	if not f or f.rankHost then return end
	local host = CreateFrame("Frame", nil, f, "BackdropTemplate")
	host:SetHeight(20)
	host:SetFrameLevel((f:GetFrameLevel() or 1) + 8)
	COL.Chip(host)
	f.rankHost = host

	local defs = {
		{ key = "gold", label = "Gold", w = 44, tip = "Highest gold reward first." },
		{ key = "xp", label = "XP", w = 32, tip = "Highest experience first." },
		{ key = "near", label = "Near", w = 44, tip = "Closest stops first. Uses the chained path." },
		{ key = "ease", label = "Easy", w = 44, tip = "A turn-in next to you comes first, even if the quest is low level. Then shorter, safer work." },
	}
	f.rankBtns = {}
	local x = 1
	for i = 1, #defs do
		local def = defs[i]
		local b = CreateFrame("Button", nil, host)
		b:SetSize(def.w, 18)
		b:SetPoint("LEFT", x, 0)
		local fill = b:CreateTexture(nil, "BACKGROUND")
		fill:SetPoint("TOPLEFT", 0, 0)
		fill:SetPoint("BOTTOMRIGHT", 0, 0)
		fill:SetColorTexture(COL.chip[1], COL.chip[2], COL.chip[3], 1)
		b.fill = fill
		if i < #defs then
			local div = host:CreateTexture(nil, "ARTWORK")
			div:SetWidth(1)
			div:SetPoint("TOP", b, "TOPRIGHT", 0, -3)
			div:SetPoint("BOTTOM", b, "BOTTOMRIGHT", 0, 3)
			div:SetColorTexture(COL.line[1], COL.line[2], COL.line[3], 1)
		end
		local lab = b:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
		lab:SetPoint("CENTER", 0, 0)
		lab:SetText(def.label)
		b.label = lab
		b:SetFontString(lab)
		b.key = def.key
		b.tip = def.tip
		b:SetScript("OnClick", function(self)
			EnsureDB()
			if db.rankBy ~= self.key then
				db.rankBy = self.key
				Print("ranking " .. combatFocus.RankNote())
				ShowRoute(false)
			end
			if f.PaintRank then f.PaintRank() end
		end)
		b:SetScript("OnEnter", function(self)
			if self.fill and db.rankBy ~= self.key then
				self.fill:SetColorTexture(0.21, 0.19, 0.15, 1)
			end
			GameTooltip:SetOwner(self, "ANCHOR_BOTTOM")
			GameTooltip:SetText(self:GetText() or "Rank", 1, 1, 1)
			GameTooltip:AddLine(self.tip or "", 0.8, 0.8, 0.8, true)
			GameTooltip:AddLine("Pins you promoted stay at the top.", COL.accent[1], COL.accent[2], COL.accent[3], true)
			GameTooltip:Show()
		end)
		b:SetScript("OnLeave", function()
			GameTooltip:Hide()
			if f.PaintRank then f.PaintRank() end
		end)
		f.rankBtns[i] = b
		x = x + def.w
	end
	host:SetWidth(x + 1)
	-- Header buttons end 30 down. Leave a 10 gap above the filters.
	host:SetPoint("TOPRIGHT", -8, -40)
	if f.sub and f.title then
		f.sub:ClearAllPoints()
		f.sub:SetPoint("TOPLEFT", f.title, "BOTTOMLEFT", 0, -1)
		f.sub:SetPoint("RIGHT", host, "LEFT", -8, 0)
	end

	function f.PaintRank()
		EnsureDB()
		local mode = db.rankBy or "near"
		local btns = f.rankBtns
		if not btns then return end
		for n = 1, #btns do
			local b = btns[n]
			if b.key == mode then
				if b.fill then b.fill:SetColorTexture(0.23, 0.20, 0.14, 1) end
				if b.label then b.label:SetTextColor(COL.accent[1], COL.accent[2], COL.accent[3]) end
			else
				if b.fill then b.fill:SetColorTexture(COL.chip[1], COL.chip[2], COL.chip[3], 0.35) end
				if b.label then b.label:SetTextColor(COL.muted[1], COL.muted[2], COL.muted[3]) end
			end
		end
	end
	f.PaintRank()
end

-- Quest table. Fields on COL, so this adds no chunk local.
COL.Table = {
	cols = {
		{ key = "gold", label = "Gold", w = 108, justify = "RIGHT" },
		{ key = "xp", label = "XP", w = 52, justify = "RIGHT" },
		{ key = "dist", label = "Dist", w = 78, justify = "RIGHT" },
		{ key = "prog", label = "Prog", w = 48, justify = "CENTER" },
		{ key = "area", label = "Area", w = 140, justify = "LEFT" },
		{ key = "lv", label = "Lv", w = 36, justify = "RIGHT" },
	},
}

function COL.Table.Ensure()
	EnsureDB()
	if db.tableGroup ~= "none" and db.tableGroup ~= "level" and db.tableGroup ~= "area" and db.tableGroup ~= "kind" then
		db.tableGroup = "level"
	end
	local sortOk = db.tableSort == "name" or db.tableSort == "level" or db.tableSort == "area"
		or db.tableSort == "prog" or db.tableSort == "dist" or db.tableSort == "xp" or db.tableSort == "gold"
	if not sortOk then db.tableSort = "level" end
	if db.tableDir ~= "desc" then db.tableDir = "asc" end
	if type(db.tableFold) ~= "table" then db.tableFold = {} end
end

function COL.Table.Active()
	return db and db.view == "table" and db.minimized ~= true
end

function COL.Table.Query()
	local q = COL.Table.query
	if type(q) ~= "string" then return "" end
	return (q:gsub("^%s+", ""):gsub("%s+$", ""))
end

function COL.Table.Matches(row, query)
	if not query or query == "" then return true end
	if not row then return false end
	local parts = {
		tostring(row.title or ""),
		tostring(row.zoneName or ""),
		tostring(row.targetName or ""),
		tostring(row.level or ""),
		tostring(row.id or ""),
	}
	if row.turnIn then parts[#parts + 1] = "turn in" end
	if row.mark == "hard" then parts[#parts + 1] = "shelved hard" end
	if row.mark == "skip" then parts[#parts + 1] = "skip" end
	local d = row.difficulty
	if d then
		if d.eliteQuest or d.eliteNpc then parts[#parts + 1] = "elite" end
		if d.dungeon then parts[#parts + 1] = "dungeon" end
		if d.raid then parts[#parts + 1] = "raid" end
	end
	local blob = table.concat(parts, " "):lower()
	for word in query:lower():gmatch("%S+") do
		if not blob:find(word, 1, true) then return false end
	end
	return true
end

function COL.Table.Subtitle(matched)
	local grouped = "one list"
	if db.tableGroup == "area" then grouped = "by area"
	elseif db.tableGroup == "kind" then grouped = "by elite"
	elseif db.tableGroup == "level" then grouped = "by level"
	end
	local total = #lastRoute
	local count = tostring(total)
	if COL.Table.Query() ~= "" and matched then
		count = string.format("%d of %d", matched, total)
	end
	return string.format("table · %s quests · %s · %s %s", count, grouped, db.tableSort or "level", db.tableDir or "asc")
end

function COL.Table.SortLabel(key)
	if key == "name" then return "Name" end
	if key == "area" then return "Area" end
	if key == "prog" then return "Progress" end
	if key == "dist" then return "Distance" end
	if key == "xp" then return "XP" end
	if key == "gold" then return "Gold" end
	return "Level"
end

function COL.Table.Before(a, b)
	local key = db.tableSort or "level"
	local desc = db.tableDir == "desc"
	local function titleLess()
		return tostring(a.title or "") < tostring(b.title or "")
	end
	if key == "dist" then
		local function yards(row)
			if row.far or row.travelMode == "far" then return nil end
			return tonumber(row.fromYouYards or row.rawDist or row.dist)
		end
		local da, dbv = yards(a), yards(b)
		if da == nil or dbv == nil then
			if da == nil and dbv == nil then return titleLess() end
			return da ~= nil
		end
		if da ~= dbv then
			if desc then return da > dbv end
			return da < dbv
		end
		return titleLess()
	end
	if key == "name" or key == "area" then
		local function text(row)
			if key == "name" then return tostring(row.title or ""):lower() end
			local z = row.zoneName
			if type(z) ~= "string" or z == "" then return nil end
			return z:lower()
		end
		local ta, tb = text(a), text(b)
		if ta == nil or tb == nil then
			if ta == nil and tb == nil then return titleLess() end
			return ta ~= nil
		end
		if ta ~= tb then
			if desc then return ta > tb end
			return ta < tb
		end
		return titleLess()
	end
	local function num(row)
		if key == "xp" then return tonumber(row.xp) or 0 end
		if key == "gold" then return tonumber(row.money) or 0 end
		if key == "prog" then
			if row.turnIn then return 100 end
			return math.floor((tonumber(row.progress) or 0) * 100)
		end
		return tonumber(row.level) or 0
	end
	local na, nb = num(a), num(b)
	if na ~= nb then
		if desc then return na > nb end
		return na < nb
	end
	return titleLess()
end

function COL.Table.SetSort(key)
	COL.Table.Ensure()
	if db.tableSort == key then
		db.tableDir = db.tableDir == "desc" and "asc" or "desc"
	else
		db.tableSort = key
		if key == "xp" or key == "gold" or key == "prog" then
			db.tableDir = "desc"
		else
			db.tableDir = "asc"
		end
	end
	COL.Table.resetScroll = true
	if RefreshUI then RefreshUI("table") end
end

function COL.Table.ToggleFold(key)
	COL.Table.Ensure()
	if not key then return end
	if db.tableFold[key] then db.tableFold[key] = nil else db.tableFold[key] = true end
	COL.Table.Refresh()
end

function COL.Table.Wheel(delta)
	local s = COL.Table.scroll
	if not s then return end
	local cur = s:GetVerticalScroll() or 0
	local maxv = 0
	if s.GetVerticalScrollRange then maxv = s:GetVerticalScrollRange() or 0 end
	local nxt = cur - (delta or 0) * 48
	if nxt < 0 then nxt = 0 end
	if nxt > maxv then nxt = maxv end
	s:SetVerticalScroll(nxt)
end

function COL.Table.PaintChips()
	if not COL.Table.view then return end
	COL.Table.Ensure()
	local function paint(b, on)
		if not b or not b.SetBackdropBorderColor then return end
		if on then
			b:SetBackdropBorderColor(COL.accent[1], COL.accent[2], COL.accent[3], 1)
			if b.label then b.label:SetTextColor(COL.accent[1], COL.accent[2], COL.accent[3]) end
		else
			b:SetBackdropBorderColor(COL.line[1], COL.line[2], COL.line[3], 1)
			if b.label then b.label:SetTextColor(COL.muted[1], COL.muted[2], COL.muted[3]) end
		end
	end
	local group = db.tableGroup or "level"
	local chips = COL.Table.groupBtns
	if chips then
		for i = 1, #chips do paint(chips[i], chips[i].key == group) end
	end
	local dir = COL.Table.dirBtn
	if dir then
		dir:SetText(db.tableDir == "desc" and "Desc" or "Asc")
		paint(dir, true)
	end
	paint(COL.Table.view, db.view == "table")
	if COL.Table.sortDrop then
		COL.Table.sortDrop:SetValue("Sort: " .. COL.Table.SortLabel(db.tableSort))
	end
	local heads = COL.Table.heads
	if heads then
		local sort = db.tableSort or "level"
		for key, b in pairs(heads) do
			local on = key == sort
			if b.label then
				if on then
					b.label:SetTextColor(COL.accent[1], COL.accent[2], COL.accent[3])
				else
					b.label:SetTextColor(COL.muted[1], COL.muted[2], COL.muted[3])
				end
			end
		end
	end
end

function COL.Table.PaintLine(b)
	if not b or not b.bg then return end
	if b.kind == "group" then
		b.bg:SetColorTexture(0.16, 0.15, 0.13, 1)
		return
	end
	local row = b.row
	if not row then
		b.bg:SetColorTexture(0, 0, 0, 0)
		return
	end
	local pinned = arrowManual and row.id and lastArrowQuestId and row.id == lastArrowQuestId
	local onTask = combatFocus and combatFocus.questId and row.id == combatFocus.questId
	if onTask then
		b.bg:SetColorTexture(0.28, 0.22, 0.12, 0.95)
	elseif pinned then
		b.bg:SetColorTexture(0.32, 0.22, 0.08, 0.95)
	elseif row.mark == "hard" then
		b.bg:SetColorTexture(0.22, 0.08, 0.08, 0.85)
	elseif row.mark == "skip" then
		b.bg:SetColorTexture(0.18, 0.16, 0.08, 0.85)
	elseif b.stripe then
		b.bg:SetColorTexture(0.12, 0.115, 0.10, 0.72)
	else
		b.bg:SetColorTexture(0.12, 0.115, 0.10, 0.35)
	end
end

function COL.Table.LayoutLine(b, groupLine)
	local cols = COL.Table.cols
	local right = -6
	for i = 1, #cols do
		local col = cols[i]
		local fs = b.cells[col.key]
		fs:ClearAllPoints()
		if groupLine then
			fs:Hide()
		else
			fs:SetWidth(col.w)
			fs:SetJustifyH(col.justify or "RIGHT")
			fs:SetPoint("RIGHT", b, "RIGHT", right, 0)
			fs:Show()
			right = right - col.w - 6
		end
	end
	local gutter = 0
	if not groupLine and b.clearBtn and b.row and b.row.mark then
		gutter = 76
		b.clearBtn:SetText(b.row.mark == "hard" and "Unshelve" or "Unskip")
		b.clearBtn:ClearAllPoints()
		b.clearBtn:SetPoint("RIGHT", b, "RIGHT", right, 0)
		b.clearBtn:Show()
	elseif b.clearBtn then
		b.clearBtn:Hide()
	end
	b.num:ClearAllPoints()
	b.num:SetPoint("LEFT", 6, 0)
	b.num:SetWidth(18)
	b.name:ClearAllPoints()
	b.name:SetPoint("LEFT", 28, 0)
	if groupLine then
		b.name:SetPoint("RIGHT", b, "RIGHT", -8, 0)
	else
		b.name:SetPoint("RIGHT", b, "RIGHT", right - gutter, 0)
	end
end

function COL.Table.LevelColor(level)
	local player = PlayerLevel()
	level = tonumber(level) or player
	local gap = level - player
	if gap >= 5 then return 1, 0.102, 0.102 end
	if gap >= 3 then return 1, 0.502, 0.251 end
	if gap >= -2 then return 1, 1, 0 end
	local range = 6
	if C_QuestLog and C_QuestLog.GetTrivialRange then
		range = SafeNumber(C_QuestLog.GetTrivialRange()) or range
	elseif GetQuestGreenRange then
		range = SafeNumber(GetQuestGreenRange()) or range
	end
	if -gap <= range then return 0.251, 0.753, 0.251 end
	return 0.753, 0.753, 0.753
end

function COL.Table.FillLine(b, row, index, stripe)
	b.kind = "quest"
	b.row = row
	b.foldKey = nil
	b.stripe = stripe
	b.num:SetText(tostring(index or ""))
	b.num:SetTextColor(COL.muted[1], COL.muted[2], COL.muted[3])
	local title = row.title or "?"
	local prio = row.priority or PriorityRank(row.id)
	if prio then
		title = string.format("|cff7dffb0[P%d]|r %s", prio, title)
	end
	local sev = row.difficulty and row.difficulty.severity or 0
	if sev >= 3 and not row.turnIn then
		title = "|cffff6655[Hard]|r " .. title
	elseif row.difficulty and not row.turnIn and (row.difficulty.eliteQuest or row.difficulty.eliteNpc) then
		title = "|cffffaa55[Elite]|r " .. title
	end
	if row.mark == "hard" then
		title = title .. "  |cff886666shelved|r"
	elseif row.mark == "skip" then
		title = title .. "  |cff887744skip|r"
	end
	b.name:SetText(title)
	if row.mark then
		b.name:SetTextColor(0.7, 0.66, 0.6)
	else
		b.name:SetTextColor(COL.text[1], COL.text[2], COL.text[3])
	end
	b.cells.lv:SetText(tostring(row.level or "?"))
	b.cells.lv:SetTextColor(COL.Table.LevelColor(row.level))
	local zone = row.zoneName
	if type(zone) ~= "string" or zone == "" then
		b.cells.area:SetText("—")
		b.cells.area:SetTextColor(COL.muted[1], COL.muted[2], COL.muted[3])
	else
		b.cells.area:SetText(zone)
		b.cells.area:SetTextColor(COL.text[1], COL.text[2], COL.text[3])
	end
	b.cells.prog:SetText(ProgText(row))
	if row.turnIn then
		b.cells.prog:SetTextColor(0.4, 1, 0.45)
	else
		b.cells.prog:SetTextColor(1, 0.92, 0.45)
	end
	b.cells.dist:SetText(DistText(row))
	if row.fromYouMode == "fly" or row.travelMode == "fly" then
		b.cells.dist:SetTextColor(0.45, 0.95, 0.65)
	else
		b.cells.dist:SetTextColor(0.55, 0.75, 1)
	end
	b.cells.xp:SetText(FormatXP(row.xp))
	if (tonumber(row.xp) or 0) > 0 then
		b.cells.xp:SetTextColor(0.7, 0.82, 1)
	else
		b.cells.xp:SetTextColor(COL.muted[1], COL.muted[2], COL.muted[3])
	end
	b.cells.gold:SetText(FormatMoney(row.money))
	b.cells.gold:SetTextColor(1, 1, 1)
	COL.Table.LayoutLine(b, false)
	COL.Table.PaintLine(b)
end

function COL.Table.FillGroup(b, label, count, foldKey, folded)
	b.kind = "group"
	b.row = nil
	b.foldKey = foldKey
	b.stripe = false
	b.num:SetText(folded and "+" or "-")
	b.num:SetTextColor(COL.accent[1], COL.accent[2], COL.accent[3])
	b.name:SetText(label .. "   |cff8f8c86(" .. tostring(count) .. ")|r")
	b.name:SetTextColor(COL.heading[1], COL.heading[2], COL.heading[3])
	COL.Table.LayoutLine(b, true)
	COL.Table.PaintLine(b)
end

function COL.Table.Refresh()
	local panel = COL.Table.panel
	if not panel or not ui then return end
	if COL.Table.busy then return end
	if not COL.Table.Active() then
		panel:Hide()
		return
	end
	COL.Table.busy = true
	COL.Table.Ensure()
	panel:Show()
	COL.Table.PaintChips()
	local child = COL.Table.child
	local scroll = COL.Table.scroll
	local width = scroll:GetWidth() or 0
	if width < 40 then width = (panel:GetWidth() or 700) - 4 end
	child:SetWidth(width)
	local rows = {}
	local indexOf = {}
	for i = 1, #lastRoute do
		rows[i] = lastRoute[i]
		indexOf[lastRoute[i]] = i
	end
	local query = COL.Table.Query()
	if query ~= "" then
		local kept = {}
		for i = 1, #rows do
			if COL.Table.Matches(rows[i], query) then
				kept[#kept + 1] = rows[i]
			end
		end
		rows = kept
	end
	if ui.sub then ui.sub:SetText(COL.Table.Subtitle(#rows)) end
	table.sort(rows, COL.Table.Before)
	local lines = {}
	if db.tableGroup == "none" then
		for i = 1, #rows do
			lines[#lines + 1] = { kind = "quest", row = rows[i] }
		end
	else
		local order = {}
		local buckets = {}
		for i = 1, #rows do
			local row = rows[i]
			local key
			if db.tableGroup == "area" then
				local z = row.zoneName
				if type(z) ~= "string" or z == "" then key = "Unknown" else key = z end
			elseif db.tableGroup == "kind" then
				local d = row.difficulty
				if d and d.raid then
					key = 2
				elseif d and d.dungeon then
					key = 1
				elseif d and (d.eliteQuest or d.eliteNpc) then
					key = 0
				else
					key = 3
				end
			else
				key = tonumber(row.level) or 0
			end
			local id = db.tableGroup .. ":" .. tostring(key)
			local bucket = buckets[id]
			if not bucket then
				bucket = { key = key, id = id, rows = {} }
				buckets[id] = bucket
				order[#order + 1] = bucket
			end
			bucket.rows[#bucket.rows + 1] = row
		end
		table.sort(order, function(a, b)
			if a.key == "Unknown" and b.key ~= "Unknown" then return false end
			if b.key == "Unknown" and a.key ~= "Unknown" then return true end
			-- Reverse the groups only when the sort is the same field they are grouped by.
			local desc = db.tableDir == "desc" and db.tableSort == db.tableGroup
			if type(a.key) == "number" and type(b.key) == "number" then
				if desc then return a.key > b.key end
				return a.key < b.key
			end
			local sa, sb = tostring(a.key), tostring(b.key)
			if desc then return sa > sb end
			return sa < sb
		end)
		for i = 1, #order do
			local bucket = order[i]
			local label
			if db.tableGroup == "level" then
				if bucket.key == 0 then label = "Level ?" else label = "Level " .. tostring(bucket.key) end
			elseif db.tableGroup == "kind" then
				if bucket.key == 0 then label = "Elite"
				elseif bucket.key == 1 then label = "Dungeon"
				elseif bucket.key == 2 then label = "Raid"
				else label = "Other" end
			else
				label = tostring(bucket.key)
			end
			local folded = db.tableFold[bucket.id] and true or false
			lines[#lines + 1] = { kind = "group", label = label, count = #bucket.rows, id = bucket.id, folded = folded }
			if not folded then
				for n = 1, #bucket.rows do
					lines[#lines + 1] = { kind = "quest", row = bucket.rows[n] }
				end
			end
		end
	end
	local pool = COL.Table.pool
	local y = 0
	local stripe = false
	if COL.Table.empty then
		if #lines == 0 and query ~= "" then
			COL.Table.empty:SetText("No matches.")
		else
			COL.Table.empty:SetText("No quests yet.")
		end
		COL.Table.empty:SetShown(#lines == 0)
	end
	for i = 1, #lines do
		local line = lines[i]
		local b = pool[i]
		if not b then
			b = COL.Table.MakeRow(child)
			pool[i] = b
		end
		b:ClearAllPoints()
		b:SetPoint("TOPLEFT", child, "TOPLEFT", 0, -y)
		b:SetPoint("TOPRIGHT", child, "TOPRIGHT", 0, -y)
		if line.kind == "group" then
			b:SetHeight(24)
			COL.Table.FillGroup(b, line.label, line.count, line.id, line.folded)
			y = y + 25
		else
			stripe = not stripe
			b:SetHeight(22)
			COL.Table.FillLine(b, line.row, indexOf[line.row], stripe)
			y = y + 23
		end
		b:Show()
	end
	for i = #lines + 1, #pool do
		pool[i]:Hide()
	end
	if y < 20 then y = 20 end
	child:SetHeight(y)
	if COL.Table.resetScroll then
		scroll:SetVerticalScroll(0)
		COL.Table.resetScroll = nil
	else
		local maxv = scroll:GetVerticalScrollRange() or 0
		local cur = scroll:GetVerticalScroll() or 0
		if cur > maxv then scroll:SetVerticalScroll(maxv) end
	end
	COL.Table.busy = false
end

function COL.Table.MakeRow(parent)
	local b = CreateFrame("Button", nil, parent)
	b:SetHeight(22)
	b:RegisterForClicks("LeftButtonUp", "RightButtonUp")
	b:EnableMouseWheel(true)
	local bg = b:CreateTexture(nil, "BACKGROUND")
	bg:SetAllPoints()
	b.bg = bg
	b.num = b:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
	b.num:SetJustifyH("CENTER")
	b.name = b:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
	b.name:SetJustifyH("LEFT")
	b.name:SetWordWrap(false)
	b.cells = {}
	local cols = COL.Table.cols
	for i = 1, #cols do
		local fs = b:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
		fs:SetWordWrap(false)
		b.cells[cols[i].key] = fs
	end
	b:SetScript("OnClick", function(self, button)
		if self.kind == "group" then
			COL.Table.ToggleFold(self.foldKey)
			return
		end
		if not self.row then return end
		if button == "RightButton" then
			if arrowManual and lastArrowQuestId and self.row.id == lastArrowQuestId then
				ClearManualPin(false)
			else
				SetArrow(self.row, false, true, true)
				UpdatePinChrome()
			end
		else
			ShowQuestDetails(self.row)
		end
	end)
	b:SetScript("OnEnter", function(self)
		if not self.bg then return end
		if self.kind == "group" then
			self.bg:SetColorTexture(0.22, 0.19, 0.14, 1)
		else
			self.bg:SetColorTexture(0.28, 0.22, 0.12, 0.95)
		end
	end)
	b:SetScript("OnLeave", function(self)
		COL.Table.PaintLine(self)
	end)
	b:SetScript("OnMouseWheel", function(_, delta)
		COL.Table.Wheel(delta)
	end)
	b:SetScript("OnMouseDown", function()
		if ui then COL.BringUp(ui) end
	end)
	local clearBtn = COL.PanelButton(b)
	clearBtn:SetSize(70, 16)
	clearBtn:SetFrameLevel((b:GetFrameLevel() or 1) + 5)
	clearBtn:Hide()
	clearBtn:SetScript("OnClick", function()
		local row = b.row
		if not row or not row.mark then return end
		ApplyQuestMarkToggle(row, row.mark)
	end)
	clearBtn:SetScript("OnEnter", function(self)
		COL.HoverMark(self, true)
		local row = b.row
		GameTooltip:SetOwner(self, "ANCHOR_TOP")
		if row and row.mark == "skip" then
			GameTooltip:SetText("Unskip", 1, 1, 1)
		else
			GameTooltip:SetText("Unshelve", 1, 1, 1)
		end
		GameTooltip:AddLine("Put this quest back on the route.", 0.8, 0.8, 0.8, true)
		GameTooltip:Show()
	end)
	clearBtn:SetScript("OnLeave", function(self)
		COL.HoverMark(self, false)
		GameTooltip:Hide()
	end)
	b.clearBtn = clearBtn
	return b
end

function COL.Table.Build(f)
	if not f or COL.Table.panel then return end
	COL.Table.pool = {}
	COL.Table.heads = {}
	local view = COL.PanelButton(f)
	view:SetSize(52, 20)
	if f.rankHost then
		view:SetPoint("RIGHT", f.rankHost, "LEFT", -8, 0)
	else
		view:SetPoint("TOPRIGHT", -168, -40)
	end
	view:SetFrameLevel((f:GetFrameLevel() or 1) + 12)
	view:SetText("Table")
	view:SetScript("OnClick", function()
		COL.Table.Ensure()
		if db.view == "table" then db.view = "route" else db.view = "table" end
		COL.Table.resetScroll = true
		if RefreshUI then RefreshUI(db.view) end
	end)
	view:SetScript("OnEnter", function(self)
		COL.HoverMark(self, true)
		GameTooltip:SetOwner(self, "ANCHOR_BOTTOM")
		if db and db.view == "table" then
			GameTooltip:SetText("Route", 1, 1, 1)
			GameTooltip:AddLine("Back to the ranked route.", 0.8, 0.8, 0.8, true)
		else
			GameTooltip:SetText("Table", 1, 1, 1)
			GameTooltip:AddLine("Every quest in one list. Search, group by level, area, or elite and dungeon, and sort the columns.", 0.8, 0.8, 0.8, true)
		end
		GameTooltip:Show()
	end)
	view:SetScript("OnLeave", function(self)
		GameTooltip:Hide()
		COL.Table.PaintChips()
	end)
	COL.Table.view = view
	f.viewBtn = view
	if f.sub then
		f.sub:ClearAllPoints()
		f.sub:SetPoint("TOPLEFT", f.title, "BOTTOMLEFT", 0, -1)
		f.sub:SetPoint("RIGHT", view, "LEFT", -8, 0)
	end

	local panel = CreateFrame("Frame", nil, f)
	panel:SetPoint("TOPLEFT", 8, -66)
	panel:SetPoint("BOTTOMRIGHT", -8, 36)
	panel:EnableMouseWheel(true)
	panel:SetScript("OnMouseWheel", function(_, delta) COL.Table.Wheel(delta) end)
	panel:Hide()
	COL.Table.panel = panel

	local bar = CreateFrame("Frame", nil, panel)
	bar:SetPoint("TOPLEFT", 0, 0)
	bar:SetPoint("TOPRIGHT", 0, 0)
	bar:SetHeight(26)
	local groupLab = bar:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
	COL.Table.groupLab = groupLab
	groupLab:SetPoint("LEFT", 2, 0)
	groupLab:SetText("Group")
	groupLab:SetTextColor(COL.muted[1], COL.muted[2], COL.muted[3])
	local function groupChip(text, key, w, anchor, x)
		local b = COL.PanelButton(bar)
		b:SetSize(w, 20)
		b:SetPoint("LEFT", anchor, "RIGHT", x, 0)
		b:SetText(text)
		b.key = key
		b:SetScript("OnClick", function(self)
			COL.Table.Ensure()
			db.tableGroup = self.key
			COL.Table.resetScroll = true
			if RefreshUI then RefreshUI("table") end
		end)
		b:SetScript("OnLeave", function()
			COL.Table.PaintChips()
		end)
		return b
	end
	local all = groupChip("All", "none", 40, groupLab, 8)
	local byLevel = groupChip("Level", "level", 52, all, 4)
	local byArea = groupChip("Area", "area", 48, byLevel, 4)
	local byKind = groupChip("Elite", "kind", 52, byArea, 4)
	byKind:SetScript("OnEnter", function(self)
		COL.HoverMark(self, true)
		GameTooltip:SetOwner(self, "ANCHOR_BOTTOM")
		GameTooltip:SetText("Elite and dungeon", 1, 1, 1)
		GameTooltip:AddLine("Groups elite quests, dungeon quests, and raids apart from the rest.", 0.8, 0.8, 0.8, true)
		GameTooltip:Show()
	end)
	byKind:SetScript("OnLeave", function()
		GameTooltip:Hide()
		COL.Table.PaintChips()
	end)
	COL.Table.groupBtns = { all, byLevel, byArea, byKind }

	local dir = COL.PanelButton(bar)
	dir:SetSize(46, 20)
	dir:SetPoint("RIGHT", -2, 0)
	dir:SetText("Asc")
	dir:SetScript("OnClick", function()
		COL.Table.Ensure()
		db.tableDir = db.tableDir == "desc" and "asc" or "desc"
		COL.Table.resetScroll = true
		if RefreshUI then RefreshUI("table") end
	end)
	dir:SetScript("OnEnter", function(self)
		COL.HoverMark(self, true)
		GameTooltip:SetOwner(self, "ANCHOR_BOTTOM")
		GameTooltip:SetText("Direction", 1, 1, 1)
		GameTooltip:AddLine("Ascending or descending. Click a column heading to sort by that column.", 0.8, 0.8, 0.8, true)
		GameTooltip:Show()
	end)
	dir:SetScript("OnLeave", function()
		GameTooltip:Hide()
		COL.Table.PaintChips()
	end)
	COL.Table.dirBtn = dir

	local drop = COL.Drop(bar)
	drop:SetSize(132, 20)
	drop:SetPoint("RIGHT", dir, "LEFT", -6, 0)
	drop:SetFrameLevel((bar:GetFrameLevel() or 1) + 4)
	local function pickSort(key)
		COL.Table.Ensure()
		db.tableSort = key
		COL.Table.resetScroll = true
		if RefreshUI then RefreshUI("table") end
	end
	local function pickDir(dirKey)
		COL.Table.Ensure()
		db.tableDir = dirKey
		COL.Table.resetScroll = true
		if RefreshUI then RefreshUI("table") end
	end
	drop.menu:Clear()
	drop.menu:Add("Level", function() pickSort("level") end)
	drop.menu:Add("Area", function() pickSort("area") end)
	drop.menu:Add("Name", function() pickSort("name") end)
	drop.menu:Add("Distance", function() pickSort("dist") end)
	drop.menu:Add("Progress", function() pickSort("prog") end)
	drop.menu:Add("XP", function() pickSort("xp") end)
	drop.menu:Add("Gold", function() pickSort("gold") end)
	drop.menu:Add("Ascending", function() pickDir("asc") end, nil, true)
	drop.menu:Add("Descending", function() pickDir("desc") end)
	drop:SetValue("Sort: Level")
	COL.Table.sortDrop = drop

	local searchOk, search = pcall(CreateFrame, "EditBox", "QuestRouteTableSearch", bar, "SearchBoxTemplate")
	if not searchOk or not search then
		search = CreateFrame("EditBox", nil, bar, "BackdropTemplate")
		search:SetAutoFocus(false)
		search:SetFontObject(GameFontHighlightSmall)
		search:SetTextInsets(8, 22, 0, 0)
		COL.Chip(search)
		local hint = search:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
		hint:SetPoint("LEFT", 8, 0)
		hint:SetText("Search")
		hint:SetTextColor(COL.muted[1], COL.muted[2], COL.muted[3])
		search.hint = hint
	end
	search:SetAutoFocus(false)
	search:SetHeight(20)
	search:SetPoint("LEFT", byKind, "RIGHT", 8, 0)
	search:SetPoint("RIGHT", drop, "LEFT", -8, 0)
	search:SetFrameLevel((bar:GetFrameLevel() or 1) + 6)
	if search.Instructions then search.Instructions:SetText("Search") end
	search:SetScript("OnEscapePressed", function(box)
		if box:GetText() ~= "" then box:SetText("") end
		box:ClearFocus()
	end)
	search:SetScript("OnEnterPressed", function(box) box:ClearFocus() end)
	search:SetScript("OnTextChanged", function(box)
		if SearchBoxTemplate_OnTextChanged then pcall(SearchBoxTemplate_OnTextChanged, box) end
		if box.hint then box.hint:SetShown(box:GetText() == "") end
		local text = box:GetText() or ""
		if text == (COL.Table.query or "") then return end
		COL.Table.query = text
		COL.Table.resetScroll = true
		if COL.Table.scroll and COL.Table.Active() then COL.Table.Refresh() end
	end)
	search:SetScript("OnEditFocusGained", function()
		if ui then COL.BringUp(ui) end
	end)
	COL.Table.search = search

	local head = CreateFrame("Frame", nil, panel)
	head:SetPoint("TOPLEFT", 0, -28)
	head:SetPoint("TOPRIGHT", 0, -28)
	head:SetHeight(18)
	local headBg = head:CreateTexture(nil, "BACKGROUND")
	headBg:SetAllPoints()
	headBg:SetColorTexture(COL.chip[1], COL.chip[2], COL.chip[3], 1)
	local hash = head:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
	hash:SetPoint("LEFT", 4, 0)
	hash:SetWidth(22)
	hash:SetJustifyH("CENTER")
	hash:SetText("#")
	hash:SetTextColor(COL.muted[1], COL.muted[2], COL.muted[3])
	local function headButton(key, label, w, justify)
		local b = CreateFrame("Button", nil, head)
		b:SetHeight(18)
		if w then b:SetWidth(w) end
		local lab = b:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
		lab:SetAllPoints()
		lab:SetJustifyH(justify or "RIGHT")
		lab:SetText(label)
		lab:SetTextColor(COL.muted[1], COL.muted[2], COL.muted[3])
		b.label = lab
		b:SetScript("OnClick", function()
			COL.Table.SetSort(key)
		end)
		b:SetScript("OnEnter", function(self)
			self.label:SetTextColor(COL.accent[1], COL.accent[2], COL.accent[3])
			GameTooltip:SetOwner(self, "ANCHOR_BOTTOM")
			GameTooltip:SetText("Sort by " .. label, 1, 1, 1)
			GameTooltip:AddLine("Click again to reverse ascending and descending.", 0.8, 0.8, 0.8, true)
			GameTooltip:Show()
		end)
		b:SetScript("OnLeave", function()
			GameTooltip:Hide()
			COL.Table.PaintChips()
		end)
		COL.Table.heads[key] = b
		return b
	end
	local right = -6
	local cols = COL.Table.cols
	for i = 1, #cols do
		local col = cols[i]
		local b = headButton(col.key, col.label, col.w, col.justify)
		b:SetPoint("RIGHT", head, "RIGHT", right, 0)
		right = right - col.w - 6
	end
	local questHead = headButton("name", "Quest", nil, "LEFT")
	questHead:ClearAllPoints()
	questHead:SetPoint("LEFT", head, "LEFT", 28, 0)
	questHead:SetPoint("RIGHT", head, "RIGHT", right, 0)
	questHead.label:ClearAllPoints()
	questHead.label:SetPoint("LEFT", 0, 0)
	questHead.label:SetPoint("RIGHT", -4, 0)
	questHead.label:SetJustifyH("LEFT")

	local scroll = CreateFrame("ScrollFrame", nil, panel)
	scroll:SetPoint("TOPLEFT", 0, -48)
	scroll:SetPoint("BOTTOMRIGHT", 0, 0)
	scroll:EnableMouseWheel(true)
	scroll:SetScript("OnMouseWheel", function(_, delta) COL.Table.Wheel(delta) end)
	local child = CreateFrame("Frame", nil, scroll)
	child:SetSize(400, 40)
	child:EnableMouseWheel(true)
	child:SetScript("OnMouseWheel", function(_, delta) COL.Table.Wheel(delta) end)
	scroll:SetScrollChild(child)
	scroll:SetScript("OnSizeChanged", function(self, w)
		if w and w > 0 then child:SetWidth(w) end
		if not COL.Table.busy and COL.Table.Active() then
			COL.Table.Refresh()
		end
	end)
	COL.Table.scroll = scroll
	COL.Table.child = child
	local empty = panel:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
	empty:SetPoint("TOP", scroll, "TOP", 0, -28)
	empty:SetText("No quests yet.")
	empty:Hide()
	COL.Table.empty = empty
	COL.Table.PaintChips()
end


BuildUI = function()
	if ui then return end
	EnsureDB()
	local f = CreateFrame("Frame", "QuestRouteFrame", UIParent, "BackdropTemplate")
	f:SetSize(FrameWidthForCols(), 200)
	f:SetPoint(db.point, UIParent, db.rel, db.x, db.y)
	COL.SkinWindow(f, 0.96)
	f:EnableMouse(true)
	f:SetMovable(true)
	f:RegisterForDrag("LeftButton")
	f:SetScript("OnDragStart", f.StartMoving)
	f:SetScript("OnDragStop", function(self)
		self:StopMovingOrSizing()
		local point, _, rel, x, y = self:GetPoint(1)
		db.point, db.rel, db.x, db.y = point, rel, x, y
	end)
	f:SetFrameStrata("MEDIUM")
	f:SetToplevel(true)
	f:HookScript("OnMouseDown", function(self) COL.BringUp(self) end)
	f:SetClampedToScreen(true)
	f:Hide()
	if COL.Stack and COL.Stack.Watch then COL.Stack.Watch(f, "pod") end
	-- Mark open while visible; never clear here (unload OnHide would break restore)
	f:HookScript("OnShow", function()
		EnsureDB()
		db.shown = true
	end)

	local title = f:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge")
	title:SetPoint("TOPLEFT", 14, -10)
	title:SetTextColor(COL.accent[1], COL.accent[2], COL.accent[3])
	title:SetText("Quest Route")
	f.title = title

	local sub = f:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
	sub:SetPoint("TOPLEFT", title, "BOTTOMLEFT", 0, -1)
	sub:SetPoint("RIGHT", -80, 0)
	sub:SetJustifyH("LEFT")
	f.sub = sub

	local focusBanner = f:CreateFontString(nil, "OVERLAY", "GameFontNormal")
	focusBanner:SetPoint("TOPLEFT", sub, "BOTTOMLEFT", 0, -2)
	focusBanner:SetPoint("RIGHT", -80, 0)
	focusBanner:SetJustifyH("LEFT")
	focusBanner:SetTextColor(COL.accent[1], COL.accent[2], COL.accent[3])
	focusBanner:Hide()
	f.focusBanner = focusBanner

	local close = COL.SecureHideButton(f, "x")
	close:SetPoint("TOPRIGHT", -8, -8)
	close:SetFrameLevel((f:GetFrameLevel() or 1) + 8)
	close:SetScript("OnClick", function()
		HideRoute()
	end)
	f.closeBtn = close

	-- Collapse to the current top quest. Sits left of the gear; moves next to close when collapsed.
	local minBtn = COL.MarkButton(f, "-")
	minBtn:SetPoint("TOPRIGHT", -64, -8)
	minBtn:SetFrameLevel((close:GetFrameLevel() or 1) + 2)
	local minLabel = minBtn.label
	minBtn:SetScript("OnClick", function()
		EnsureDB()
		db.minimized = not db.minimized
		RefreshUI("route")
	end)
	minBtn:SetScript("OnEnter", function(self)
		COL.HoverMark(self, true)
		GameTooltip:SetOwner(self, "ANCHOR_BOTTOM")
		if db.minimized then
			GameTooltip:SetText("Show the route", 1, 1, 1)
			GameTooltip:AddLine("Opens the full list again.", 0.8, 0.8, 0.8, true)
		else
			GameTooltip:SetText("Minimize", 1, 1, 1)
			GameTooltip:AddLine("Collapses the list to one row, with the same columns.", 0.8, 0.8, 0.8, true)
		end
		GameTooltip:Show()
	end)
	minBtn:SetScript("OnLeave", function(self)
		COL.HoverMark(self, false)
		GameTooltip:Hide()
	end)
	f.minBtn = minBtn
	f.minLabel = minLabel

	-- Grip, shown only while minimized. The quest row covers the frame, so the bar needs its own handle.
	local drag = COL.MarkButton(f, "")
	drag.label:SetText("")
	drag:SetPoint("RIGHT", close, "LEFT", -6, 0)
	drag:SetFrameLevel((close:GetFrameLevel() or 1) + 2)
	drag:RegisterForDrag("LeftButton")
	local function Arrow(w, h, x, y)
		local t = drag:CreateTexture(nil, "OVERLAY")
		t:SetSize(w, h)
		t:SetPoint("CENTER", x, y)
		t:SetColorTexture(COL.text[1], COL.text[2], COL.text[3], 1)
	end
	Arrow(7, 1, 0, 0)
	Arrow(1, 7, 0, 0)
	Arrow(5, 1, 0, 4)
	Arrow(3, 1, 0, 5)
	Arrow(1, 1, 0, 6)
	Arrow(5, 1, 0, -4)
	Arrow(3, 1, 0, -5)
	Arrow(1, 1, 0, -6)
	Arrow(1, 5, -4, 0)
	Arrow(1, 3, -5, 0)
	Arrow(1, 1, -6, 0)
	Arrow(1, 5, 4, 0)
	Arrow(1, 3, 5, 0)
	Arrow(1, 1, 6, 0)
	drag:SetScript("OnDragStart", function()
		f:StartMoving()
	end)
	drag:SetScript("OnDragStop", function()
		f:StopMovingOrSizing()
		local point, _, rel, x, y = f:GetPoint(1)
		db.point, db.rel, db.x, db.y = point, rel, x, y
	end)
	drag:SetScript("OnEnter", function(self)
		COL.HoverMark(self, true)
		GameTooltip:SetOwner(self, "ANCHOR_BOTTOM")
		GameTooltip:SetText("Move", 1, 1, 1)
		GameTooltip:AddLine("Drag the bar.", 0.8, 0.8, 0.8, true)
		GameTooltip:Show()
	end)
	drag:SetScript("OnLeave", function(self)
		COL.HoverMark(self, false)
		GameTooltip:Hide()
	end)
	drag:Hide()
	f.dragBtn = drag

	-- Same refresh as the full window. Only the minimized bar shows this mark.
	local miniRefresh = COL.MarkButton(f, "")
	-- The button font string drops a custom font, and the refresh glyph then draws as a box.
	miniRefresh.label:SetText("")
	miniRefresh.icon = miniRefresh:CreateFontString(nil, "OVERLAY")
	miniRefresh.icon:SetPoint("CENTER", 0, 0)
	if not SetIcon(miniRefresh.icon, "cycle", 13) then
		miniRefresh.icon:SetText("R")
	end
	miniRefresh.icon:SetTextColor(COL.text[1], COL.text[2], COL.text[3])
	miniRefresh:SetPoint("TOPRIGHT", -76, -4)
	miniRefresh:SetFrameLevel((close:GetFrameLevel() or 1) + 2)
	miniRefresh:SetScript("OnClick", function()
		if f.OnRefresh then f.OnRefresh() end
	end)
	miniRefresh:SetScript("OnEnter", function(self)
		COL.HoverMark(self, true)
		GameTooltip:SetOwner(self, "ANCHOR_BOTTOM")
		GameTooltip:SetText("Refresh", 1, 1, 1)
		GameTooltip:AddLine("Rebuilds the route.", 0.8, 0.8, 0.8, true)
		GameTooltip:Show()
	end)
	miniRefresh:SetScript("OnLeave", function(self)
		COL.HoverMark(self, false)
		GameTooltip:Hide()
	end)
	miniRefresh:Hide()
	f.miniRefresh = miniRefresh

	-- Options gear. Same chip as minimize and close.
	local optsBtn = COL.MarkButton(f, "")
	optsBtn:SetPoint("RIGHT", close, "LEFT", -6, 0)
	optsBtn:SetFrameLevel((close:GetFrameLevel() or 1) + 2)
	minBtn:ClearAllPoints()
	minBtn:SetPoint("RIGHT", optsBtn, "LEFT", -6, 0)
	SetIcon(optsBtn.label, "cog", 14)
	optsBtn.label:SetTextColor(COL.text[1], COL.text[2], COL.text[3])
	optsBtn:SetScript("OnClick", function()
		ToggleSettings()
	end)
	optsBtn:SetScript("OnEnter", function(self)
		COL.HoverMark(self, true)
		GameTooltip:SetOwner(self, "ANCHOR_BOTTOM")
		GameTooltip:SetText("Options", 1, 1, 1)
		GameTooltip:AddLine("Route: columns and pathing. Table lists every quest, grouped and sorted. Extras stay off until you turn them on.", 0.8, 0.8, 0.8, true)
		GameTooltip:Show()
	end)
	optsBtn:SetScript("OnLeave", function(self)
		COL.HoverMark(self, false)
		GameTooltip:Hide()
	end)
	f.optsBtn = optsBtn
	BurroSkin.FitHeader(f, {
		title = title,
		close = close,
		options = optsBtn,
		keep = { minBtn },
		titleX = 14,
		titleY = -10,
		titleMin = 110,
	})
	combatFocus.BuildRank(f)

	local refresh = COL.PanelButton(f)
	refresh:SetSize(70, 22)
	refresh:SetPoint("BOTTOMRIGHT", -24, 8)
	refresh:SetText("Refresh")
	refresh:SetScript("OnClick", function()
		if f.OnRefresh then f.OnRefresh() end
	end)
	f.refresh = refresh

	local autoBtn = COL.PanelButton(f)
	autoBtn:SetSize(50, 22)
	autoBtn:SetPoint("RIGHT", refresh, "LEFT", -6, 0)
	autoBtn:SetText("Auto")
	autoBtn:SetScript("OnClick", function()
		ClearManualPin(false)
	end)
	autoBtn:SetScript("OnEnter", function(self)
		GameTooltip:SetOwner(self, "ANCHOR_TOP")
		GameTooltip:SetText("Return to auto", 1, 1, 1)
		GameTooltip:AddLine("Clears a manual row pin and puts the TomTom arrow back on route #1.", 0.8, 0.8, 0.8, true)
		GameTooltip:Show()
	end)
	autoBtn:SetScript("OnLeave", function() GameTooltip:Hide() end)
	autoBtn:Disable()
	f.autoBtn = autoBtn

	local arrowBtn = COL.PanelButton(f)
	arrowBtn:SetSize(28, 22)
	arrowBtn:SetPoint("RIGHT", autoBtn, "LEFT", -6, 0)
	StylePauseButton(arrowBtn, WaypointsEnabled())
	arrowBtn:SetScript("OnClick", function()
		SetWaypointsEnabled(not WaypointsEnabled(), false)
		if settingsUI and settingsUI.arrowCb then
			settingsUI.arrowCb:SetChecked(WaypointsEnabled())
		end
	end)
	arrowBtn:SetScript("OnEnter", function(self)
		COL.HoverMark(self, true)
		GameTooltip:SetOwner(self, "ANCHOR_TOP")
		if WaypointsEnabled() then
			GameTooltip:SetText("Pause", 1, 1, 1)
			GameTooltip:AddLine("Quest Route stops writing TomTom so you can do a side task.", 0.8, 0.8, 0.8, true)
		else
			GameTooltip:SetText("Play", 1, 1, 1)
			GameTooltip:AddLine("The arrow follows the route again.", 0.8, 0.8, 0.8, true)
		end
		GameTooltip:Show()
	end)
	arrowBtn:SetScript("OnLeave", function(self)
		COL.HoverMark(self, false)
		GameTooltip:Hide()
	end)
	f.arrowBtn = arrowBtn

	local hint = f:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
	hint:SetPoint("BOTTOMLEFT", 14, 12)
	hint:SetPoint("RIGHT", arrowBtn, "LEFT", -8, 0)
	hint:SetJustifyH("LEFT")
	hint:SetText("")
	hint:Hide()
	f.hint = hint

	local header = CreateFrame("Frame", nil, f)
	header:EnableMouse(true)
	header:SetPoint("TOPLEFT", 10, -68)
	header:SetPoint("TOPRIGHT", -10, -68)
	header:SetHeight(HEADER_H)
	local hBg = header:CreateTexture(nil, "BACKGROUND")
	hBg:SetAllPoints()
	hBg:SetColorTexture(COL.chip[1], COL.chip[2], COL.chip[3], 1)

	local hNum = header:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
	hNum:SetPoint("LEFT", COL.pad, 0)
	hNum:SetWidth(COL.numW)
	hNum:SetJustifyH("CENTER")
	hNum:SetTextColor(COL.muted[1], COL.muted[2], COL.muted[3])
	hNum:SetText("#")

	local hQuest = header:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
	hQuest:SetPoint("LEFT", COL.questLeft, 0)
	hQuest:SetTextColor(COL.muted[1], COL.muted[2], COL.muted[3])
	hQuest:SetText("Quest")

	f.header = header
	f.headerLabels = {}
	f.rows = {}

	local function MakeText(parent, template, justify, r, g, b)
		local fs = parent:CreateFontString(nil, "OVERLAY", template or "GameFontHighlightSmall")
		fs:SetJustifyH(justify or "LEFT")
		fs:SetWordWrap(false)
		if r then fs:SetTextColor(r, g, b) end
		return fs
	end

	for i = 1, MAX_ROWS do
		local btn = CreateFrame("Button", nil, f)
		btn:HookScript("OnMouseDown", function() COL.BringUp(f) end)
		btn:SetHeight(ROW_H - 1)
		btn:SetPoint("TOPLEFT", 10, -68 - HEADER_H - (i - 1) * ROW_H)
		btn:SetPoint("TOPRIGHT", -10, -68 - HEADER_H - (i - 1) * ROW_H)

		local bg = btn:CreateTexture(nil, "BACKGROUND")
		bg:SetAllPoints()
		btn.bg = bg

		btn.num = MakeText(btn, "GameFontNormal", "CENTER", COL.muted[1], COL.muted[2], COL.muted[3])
		btn.num:SetPoint("LEFT", COL.pad, 0)
		btn.num:SetWidth(COL.numW)

		btn.quest = MakeText(btn, "GameFontHighlight", "LEFT")
		btn.quest:SetPoint("LEFT", COL.questLeft, 0)

		btn.cells = {}
		for _, def in ipairs(COL_DEFS) do
			local cell = {}
			if def.key == "item" then
				local itemHit = CreateFrame("Button", "QuestRouteRowItem" .. i, btn, "SecureActionButtonTemplate")
				itemHit:SetSize(22, 22)
				itemHit:EnableMouse(true)
				itemHit:RegisterForClicks("LeftButtonUp", "RightButtonUp")
				itemHit:SetFrameLevel((btn:GetFrameLevel() or 1) + 6)
				local icon = itemHit:CreateTexture(nil, "ARTWORK")
				icon:SetSize(18, 18)
				icon:SetPoint("CENTER")
				icon:Hide()
				cell.btn = itemHit
				cell.icon = icon
				cell.empty = MakeText(btn, "GameFontDisableSmall", "CENTER")
				cell.empty:SetText("—")
				itemHit:SetScript("OnClick", function(self, button)
					-- Usable quest item: left-click is handled by SecureActionButton (use item).
					if self._qrUse and button ~= "RightButton" then
						return
					end
					local row = self.row or (self:GetParent() and self:GetParent().row)
					if not row then return end
					ShowQuestDetails(row, { noArrow = true })
					if detailUI then
						detailUI:Show()
						detailUI:Raise()
					end
				end)
				itemHit:SetScript("OnEnter", function(self)
					local row = self.row
					GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
					if self.itemId then
						if self.itemLink then
							GameTooltip:SetHyperlink(self.itemLink)
						elseif GameTooltip.SetItemByID then
							GameTooltip:SetItemByID(self.itemId)
						else
							GameTooltip:SetText(self.itemName or ("Item #" .. tostring(self.itemId)), 1, 1, 1)
						end
						GameTooltip:AddLine(" ")
						if self._qrUse then
							GameTooltip:AddLine("Click: use item", 0.55, 1, 0.65)
							GameTooltip:AddLine("Right-click: quest details", COL.accent[1], COL.accent[2], COL.accent[3])
						else
							GameTooltip:AddLine("Click: open quest details (stays open)", COL.accent[1], COL.accent[2], COL.accent[3])
						end
					elseif row then
						GameTooltip:SetText(row.title or "Quest", 1, 1, 1)
						GameTooltip:AddLine("No quest/use item cached", 0.7, 0.7, 0.7)
						GameTooltip:AddLine("Click: open quest details", COL.accent[1], COL.accent[2], COL.accent[3])
					end
					GameTooltip:Show()
				end)
				itemHit:SetScript("OnLeave", function() GameTooltip:Hide() end)
			elseif def.key == "prio" then
				local prioBtn = CreateFrame("Button", nil, btn)
				prioBtn:SetSize(18, 18)
				prioBtn:EnableMouse(true)
				prioBtn:RegisterForClicks("LeftButtonUp", "RightButtonUp")
				prioBtn:SetFrameLevel((btn:GetFrameLevel() or 1) + 6)
				local bg = prioBtn:CreateTexture(nil, "BACKGROUND")
				bg:SetAllPoints()
				bg:SetColorTexture(BurroSkin.chip[1], BurroSkin.chip[2], BurroSkin.chip[3], 0.95)
				local label = prioBtn:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
				label:SetPoint("CENTER")
				label:SetText("+")
				label:SetTextColor(BurroSkin.accent[1], BurroSkin.accent[2], BurroSkin.accent[3])
				prioBtn:SetScript("OnClick", function(self, button)
					local row = self.row or (self:GetParent() and self:GetParent().row)
					if not row then
						Print("can't promote — refresh the route list first")
						return
					end
					if button == "RightButton" then
						ApplyPriorityClick(row, "RightButton")
					else
						ApplyPriorityClick(row, "LeftButtonUp")
					end
				end)
				prioBtn:SetScript("OnEnter", function(self)
					GameTooltip:SetOwner(self, "ANCHOR_TOP")
					GameTooltip:SetText("Promote", 0.55, 1, 0.75)
					GameTooltip:AddLine("Click +: move this quest up the route. First click means do it next.", 0.8, 0.8, 0.8, true)
					GameTooltip:AddLine("Shift+click: force #1. The place shows on the quest name as P1, P2, ...", 0.8, 0.8, 0.8, true)
					GameTooltip:Show()
				end)
				prioBtn:SetScript("OnLeave", function() GameTooltip:Hide() end)

				local downBtn = CreateFrame("Button", nil, btn)
				downBtn:SetSize(18, 18)
				downBtn:EnableMouse(true)
				downBtn:RegisterForClicks("LeftButtonUp", "RightButtonUp")
				downBtn:SetFrameLevel((btn:GetFrameLevel() or 1) + 6)
				local downBg = downBtn:CreateTexture(nil, "BACKGROUND")
				downBg:SetAllPoints()
				downBg:SetColorTexture(0.12, 0.14, 0.18, 0.55)
				local downLabel = downBtn:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
				downLabel:SetPoint("CENTER")
				downLabel:SetText("-")
				downLabel:SetTextColor(0.4, 0.42, 0.45)
				downBtn:SetScript("OnClick", function(self, button)
					local row = self.row or (self:GetParent() and self:GetParent().row)
					if not row then
						Print("can't demote — refresh the route list first")
						return
					end
					ApplyPriorityClick(row, "RightButton")
				end)
				downBtn:SetScript("OnEnter", function(self)
					GameTooltip:SetOwner(self, "ANCHOR_TOP")
					GameTooltip:SetText("Demote", COL.accent[1], COL.accent[2], COL.accent[3])
					GameTooltip:AddLine("Click -: move this quest down one step.", 0.8, 0.8, 0.8, true)
					GameTooltip:AddLine("At the bottom of the list, another click clears priority. Shift+click clears it now.", 0.8, 0.8, 0.8, true)
					GameTooltip:Show()
				end)
				downBtn:SetScript("OnLeave", function() GameTooltip:Hide() end)
				cell.btn = prioBtn
				cell.bg = bg
				cell.label = label
				cell.down = downBtn
				cell.downBg = downBg
				cell.downLabel = downLabel
			elseif def.key == "hard" or def.key == "skip" then
				local markBtn = CreateFrame("Button", nil, btn)
				markBtn:SetSize(32, 22)
				markBtn:EnableMouse(true)
				markBtn:RegisterForClicks("LeftButtonUp", "RightButtonUp")
				markBtn:SetFrameLevel((btn:GetFrameLevel() or 1) + 5)
				local bg = markBtn:CreateTexture(nil, "BACKGROUND")
				bg:SetAllPoints()
				bg:SetColorTexture(0.12, 0.14, 0.18, 0.7)
				local label = markBtn:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
				label:SetPoint("CENTER")
				label:SetText(def.key == "hard" and "H" or "S")
				label:SetTextColor(0.45, 0.5, 0.55)
				markBtn.markKind = def.mark
				markBtn:SetScript("OnClick", function(self, button)
					local row = self.row or (self:GetParent() and self:GetParent().row)
					if not row then
						Print("can't mark — refresh the route list first")
						return
					end
					ApplyQuestMarkToggle(row, self.markKind or def.mark)
				end)
				markBtn:SetScript("OnEnter", function(self)
					GameTooltip:SetOwner(self, "ANCHOR_TOP")
					local row = self.row
					local on = row and row.mark == def.mark
					if def.mark == "hard" then
						if on then
							GameTooltip:SetText("Unshelve", 0.55, 1, 0.65)
							GameTooltip:AddLine("Put this quest back on the route.", 0.8, 0.8, 0.8, true)
						else
							GameTooltip:SetText("Too hard", 1, 0.55, 0.4)
							GameTooltip:AddLine("Opens a choice: Abandon (off your map) or Hide from the route only.", 0.8, 0.8, 0.8, true)
						end
					elseif on then
						GameTooltip:SetText("Unskip", 1, 0.9, 0.45)
						GameTooltip:AddLine("Put this quest back on the route.", 0.8, 0.8, 0.8, true)
					else
						GameTooltip:SetText("Skip", 1, 0.9, 0.45)
						GameTooltip:AddLine("Hide from the route but keep it in your quest log.", 0.8, 0.8, 0.8, true)
					end
					GameTooltip:Show()
				end)
				markBtn:SetScript("OnLeave", function() GameTooltip:Hide() end)
				cell.btn = markBtn
				cell.bg = bg
				cell.label = label
			elseif def.key == "map" then
				local mapBtn = CreateFrame("Button", nil, btn)
				mapBtn:SetSize(28, 18)
				mapBtn:EnableMouse(true)
				mapBtn:RegisterForClicks("LeftButtonUp")
				mapBtn:SetFrameLevel((btn:GetFrameLevel() or 1) + 5)
				local bg = mapBtn:CreateTexture(nil, "BACKGROUND")
				bg:SetAllPoints()
				bg:SetColorTexture(COL.chip[1], COL.chip[2], COL.chip[3], 0.95)
				local label = mapBtn:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
				label:SetPoint("CENTER")
				if not SetIcon(label, "compass", 12) then
					label:SetText("M")
				end
				label:SetTextColor(COL.text[1], COL.text[2], COL.text[3])
				mapBtn:SetScript("OnClick", function(self)
					local row = self.row or (self:GetParent() and self:GetParent().row)
					if not row then
						Print("can't open the map — refresh the route list first")
						return
					end
					OpenObjectiveOnMap(row)
				end)
				mapBtn:SetScript("OnEnter", function(self)
					GameTooltip:SetOwner(self, "ANCHOR_TOP")
					GameTooltip:SetText("Map", COL.accent[1], COL.accent[2], COL.accent[3])
					GameTooltip:AddLine("Opens the map on this quest's objective.", 0.8, 0.8, 0.8, true)
					GameTooltip:Show()
				end)
				mapBtn:SetScript("OnLeave", function() GameTooltip:Hide() end)
				cell.btn = mapBtn
				cell.bg = bg
				cell.label = label
			else
				cell.text = MakeText(btn, "GameFontHighlightSmall", def.justify)
				if def.key == "xp" then cell.text:SetTextColor(0.55, 0.95, 0.55) end
				if def.key == "gold" then cell.text:SetTextColor(1, 0.85, 0.25) end
				if def.key == "lv" then cell.text:SetTextColor(0.75, 0.75, 0.8) end
			end
			btn.cells[def.key] = cell
		end

		btn:SetScript("OnEnter", function(self)
			if self.index == 1 then
				self.bg:SetColorTexture(0.18, 0.35, 0.28, 0.95)
			else
				self.bg:SetColorTexture(0.16, 0.20, 0.28, 0.92)
			end
			local r = self.row
			if not r then return end
			-- Same column pattern as Better Forever XP: muted label, value on the right.
			-- Long single lines were stretching the tip so the values sat far away.
			local LR, LG, LB = 0.72, 0.77, 0.86
			local function Pair(left, right, rr, rg, rb)
				GameTooltip:AddDoubleLine(left, right or "—", LR, LG, LB, rr or 1, rg or 1, rb or 1)
			end
			local function Section(title)
				GameTooltip:AddLine(" ")
				GameTooltip:AddLine(title, 0.45, 0.84, 1)
			end
			local function Wrap(text)
				text = StripUiCodes(text):gsub("%s+", " ")
				local width, lines = 38, 0
				while text ~= "" and lines < 3 do
					lines = lines + 1
					if #text <= width or lines == 3 then
						if #text > width then text = text:sub(1, width - 3) .. "..." end
						GameTooltip:AddLine(text, LR, LG, LB)
						return
					end
					local cut = text:sub(1, width)
					local sp = cut:match("^.*() ")
					if not sp or sp < 10 then sp = width end
					GameTooltip:AddLine(text:sub(1, sp - 1), LR, LG, LB)
					text = text:sub(sp + 1)
				end
			end
			local function TaskParts(line)
				local plain = StripUiCodes(line)
				local rest = plain:match("^[A-Z]+%s+(.+)$") or plain
				local have, need, name = rest:match("^(%d+)%s*/%s*(%d+)%s+(.+)$")
				if not have then
					name, have, need = rest:match("^(.-)%s*:?%s*(%d+)%s*/%s*(%d+)$")
				end
				if have and name and name ~= "" then
					return name, have .. "/" .. need, tonumber(have) >= tonumber(need)
				end
				return rest, nil, false
			end

			GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
			GameTooltip:ClearLines()
			GameTooltip:AddLine(r.title or "Quest", 1, 1, 1)
			local sub = r.zoneName or ""
			if r.turnIn then
				sub = (sub ~= "" and (sub .. "  •  ") or "") .. "Ready to turn in"
			elseif r.mark == "hard" then
				sub = (sub ~= "" and (sub .. "  •  ") or "") .. "Shelved, too hard"
			elseif r.mark == "skip" then
				sub = (sub ~= "" and (sub .. "  •  ") or "") .. "Skipped"
			end
			if sub ~= "" then
				GameTooltip:AddLine(sub, 0.88, 0.92, 1)
			end

			local infoOk, info = pcall(CollectQuestDetails, r)
			if infoOk and type(info) == "table" then
				local objs = info.objectives or {}
				if #objs > 0 or r.turnIn then
					Section("Task")
				end
				local shown = 0
				for i = 1, #objs do
					if shown >= 4 then break end
					local line = objs[i]
					if type(line) == "string" and line ~= "" then
						local name, qty, done = TaskParts(line)
						if #name > 32 then name = name:sub(1, 29) .. "..." end
						if qty then
							if done then
								Pair(name, qty, 0.55, 1, 0.64)
							else
								Pair(name, qty, 1, 0.82, 0.42)
							end
						else
							Pair(name, "—")
						end
						shown = shown + 1
					end
				end
				if #objs > 4 then
					Pair("More", "+" .. (#objs - 4))
				end
				if shown == 0 and r.turnIn then
					Pair("Turn in", info.finisher or "Ready", 0.55, 1, 0.64)
				end
				local desc = info.description and info.description[1]
				if type(desc) == "string" and desc ~= "" then
					desc = StripUiCodes(desc):gsub("%s+", " ")
					local sentence = desc:match("^(.-%. )") or desc:match("^(.-%.)") or desc
					local same = false
					for i = 1, math.min(4, #objs) do
						if StripUiCodes(objs[i]):find(sentence, 1, true) then same = true end
					end
					if sentence ~= "" and not same then
						GameTooltip:AddLine(" ")
						Wrap(sentence)
					end
				end
			end

			Section("Route")
			if r.fromYouYards and not r.far and r.fromYouYards < 400000 then
				Pair("From you", YardsText(r.fromYouYards) .. " yd", 0.55, 1, 0.64)
			end
			if r.legIndex and r.legIndex > 1 and r.dist then
				Pair("Next leg", YardsText(r.dist) .. " yd", 0.7, 0.85, 1)
			end
			Pair("XP", FormatXP(r.xp), 0.55, 1, 0.64)
			Pair("Gold", FormatMoney(r.money), 1, 0.82, 0.42)
			if r.hasItem then
				local label = r.itemUse and "Use" or (r.itemChoice and "Choice" or "Item")
				local item = r.itemName or ("item " .. tostring(r.itemId or "?"))
				if #item > 22 then item = item:sub(1, 19) .. "..." end
				Pair(label, item, 0.9, 0.85, 1)
			end
			if r.walkYards then
				Pair("Walk", YardsText(r.walkYards) .. " yd")
			end
			if r.flyYards then
				Pair("Fly", YardsText(r.flyYards) .. " yd", 0.55, 1, 0.64)
			end
			if (r.cluster or 0) > 0 then
				Pair("Nearby", tostring(r.cluster), 0.55, 1, 0.64)
			end
			if r.priority then
				Pair("Pin", "P" .. tostring(r.priority), 0.55, 1, 0.64)
			end

			GameTooltip:AddLine(" ")
			if r.mark == "hard" then
				GameTooltip:AddLine("Click H to unshelve", 0.55, 1, 0.65)
			elseif r.mark == "skip" then
				GameTooltip:AddLine("Click S to unskip", 1, 0.9, 0.45)
			end
			local pinned = arrowManual and r.id and lastArrowQuestId and r.id == lastArrowQuestId
			if pinned then
				GameTooltip:AddLine("Pinned  •  Right-click to clear", 0.55, 0.62, 0.72)
			else
				GameTooltip:AddLine("Click for details  •  Right-click to pin", 0.55, 0.62, 0.72)
			end
			GameTooltip:Show()
		end)
		btn:SetScript("OnLeave", function(self)
			if self.row then PaintRow(self, self.index, self.row) end
			GameTooltip:Hide()
		end)
		btn:RegisterForClicks("LeftButtonUp", "RightButtonUp")
		btn:EnableMouse(true)
		btn:SetScript("OnClick", function(self, button)
			if not self.row then return end
			if button == "RightButton" then
				-- Toggle: pin this row, or clear pin if it's already selected
				if arrowManual and lastArrowQuestId and self.row.id == lastArrowQuestId then
					ClearManualPin(false)
				else
					SetArrow(self.row, false, true, true)
					UpdatePinChrome()
				end
			else
				ShowQuestDetails(self.row)
			end
		end)

		btn:Hide()
		f.rows[i] = btn
	end

	-- Loading overlay while Questie (and coords) come up
	local loadPanel = CreateFrame("Frame", nil, f)
	loadPanel:SetPoint("TOPLEFT", header, "BOTTOMLEFT", 0, -4)
	loadPanel:SetPoint("BOTTOMRIGHT", -10, 40)
	loadPanel:Hide()
	local loadBg = loadPanel:CreateTexture(nil, "BACKGROUND")
	loadBg:SetAllPoints()
	loadBg:SetColorTexture(0.06, 0.09, 0.14, 0.92)
	local loadTitle = loadPanel:CreateFontString(nil, "OVERLAY", "GameFontNormal")
	loadTitle:SetPoint("CENTER", 0, 10)
	loadTitle:SetTextColor(COL.accent[1], COL.accent[2], COL.accent[3])
	loadTitle:SetText("Waiting for Questie")
	local loadSub = loadPanel:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
	loadSub:SetPoint("TOP", loadTitle, "BOTTOM", 0, -6)
	loadSub:SetTextColor(0.7, 0.78, 0.88)
	loadSub:SetText("Loading addons…")
	f.loadPanel = loadPanel
	f.loadTitle = loadTitle
	f.loadSub = loadSub

	-- Not a chunk local: this file is at Lua's 200-local cap.
	-- Minimized: the same full top row (every column). Expanded: the whole list.
	f.ApplyListChrome = function(fullHeight)
		if not ui or not db then return end
		local mini = db.minimized == true
		local tableOn = COL.Table and COL.Table.Active and COL.Table.Active()
		if COL.Table and COL.Table.PaintChips then COL.Table.PaintChips() end
		if COL.Table and COL.Table.panel and not tableOn then COL.Table.panel:Hide() end
		if ui.minLabel then
			ui.minLabel:SetText(mini and "+" or "-")
		end
		local chrome = { ui.title, ui.sub, ui.header, ui.hint, ui.refresh, ui.autoBtn, ui.arrowBtn, ui.optsBtn, ui.rankHost, ui.viewBtn }
		for _, w in ipairs(chrome) do
			if w then
				if mini then w:Hide() else w:Show() end
			end
		end
		if mini then
			if ui.focusBanner then ui.focusBanner:Hide() end
			if ui.loadPanel then ui.loadPanel:Hide() end
			-- The bar is one row tall. A top anchor drops the buttons onto the bottom edge,
			-- and the resize grip covers Close.
			if ui.closeBtn then
				ui.closeBtn:ClearAllPoints()
				ui.closeBtn:SetPoint("RIGHT", ui, "RIGHT", -8, 0)
			end
			if ui.sizeGrip then ui.sizeGrip:Hide() end
			if ui.dragBtn then
				ui.dragBtn:ClearAllPoints()
				ui.dragBtn:SetPoint("RIGHT", ui.closeBtn, "LEFT", -6, 0)
				ui.dragBtn:Show()
			end
			if ui.minBtn then
				ui.minBtn:ClearAllPoints()
				ui.minBtn:SetPoint("RIGHT", ui.dragBtn, "LEFT", -6, 0)
			end
			if ui.miniRefresh then
				ui.miniRefresh:ClearAllPoints()
				ui.miniRefresh:SetPoint("RIGHT", ui.minBtn, "LEFT", -6, 0)
				ui.miniRefresh:Show()
				if ui.miniRefresh.icon and not SetIcon(ui.miniRefresh.icon, "cycle", 13) then
					ui.miniRefresh.icon:SetText("R")
				end
			end
		else
			if ui.closeBtn then
				ui.closeBtn:ClearAllPoints()
				ui.closeBtn:SetPoint("TOPRIGHT", -8, -8)
			end
			if ui.sizeGrip then ui.sizeGrip:Show() end
			if ui.dragBtn then ui.dragBtn:Hide() end
			if ui.miniRefresh then ui.miniRefresh:Hide() end
			if ui.minBtn then
				ui.minBtn:ClearAllPoints()
				ui.minBtn:SetPoint("RIGHT", ui.optsBtn, "LEFT", -6, 0)
			end
		end
		for i = 1, MAX_ROWS do
			local btn = ui.rows and ui.rows[i]
			if btn then
				btn:ClearAllPoints()
				if mini then
					btn:SetPoint("TOPLEFT", 6, -5)
					btn:SetPoint("BOTTOMRIGHT", -102, 5)
					if i > 1 then btn:Hide() end
				elseif tableOn then
					btn:Hide()
				else
					btn:SetHeight(ROW_H - 1)
					btn:SetPoint("TOPLEFT", 10, -68 - HEADER_H - (i - 1) * ROW_H)
					btn:SetPoint("TOPRIGHT", -10, -68 - HEADER_H - (i - 1) * ROW_H)
				end
			end
		end
		local top = ui.rows and ui.rows[1]
		if mini and top then
			if not top:IsShown() then
				top.row = nil
				top.index = 1
				top.num:SetText("")
				if top.quest then
					top.quest:ClearAllPoints()
					top.quest:SetPoint("LEFT", COL.questLeft, 0)
					top.quest:SetPoint("RIGHT", -4, 0)
					local status = ui.sub and ui.sub:GetText() or ""
					status = status:gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", "")
					if status == "" then status = "no quests" end
					top.quest:SetText(status)
					top.quest:SetTextColor(0.7, 0.78, 0.88)
				end
				top.bg:SetColorTexture(0.09, 0.11, 0.15, 0.9)
				top:Show()
			end
			-- Extra width is the gutter for refresh, +, the grip, and X, so the columns keep their size.
			COL.Pod.Use("mini", COL.Pod.FullWidth() + 92, ROW_H + 12)
			local above = (top:GetFrameLevel() or 1) + 10
			if ui.miniRefresh then ui.miniRefresh:SetFrameLevel(above) end
			if ui.minBtn then ui.minBtn:SetFrameLevel(above) end
			if ui.dragBtn then ui.dragBtn:SetFrameLevel(above) end
			local close = ui.closeBtn
			if close then close:SetFrameLevel(above) end
		elseif tableOn then
			if ui.header then ui.header:Hide() end
			COL.Pod.Use("table", 740, 534)
			if COL.Table and COL.Table.Refresh then COL.Table.Refresh() end
		elseif fullHeight then
			if ui.header then ui.header:Show() end
			COL.Pod.Use("route", COL.Pod.FullWidth(), fullHeight)
		end
		LayoutColumns()
		if COL.Pod.SyncChrome then COL.Pod.SyncChrome() end
		-- FitHeader runs when the bar changes size and moves the minimize button back.
		if mini and ui.closeBtn then
			ui.closeBtn:ClearAllPoints()
			ui.closeBtn:SetPoint("RIGHT", ui, "RIGHT", -8, 0)
			if ui.dragBtn then
				ui.dragBtn:ClearAllPoints()
				ui.dragBtn:SetPoint("RIGHT", ui.closeBtn, "LEFT", -6, 0)
			end
			if ui.minBtn and ui.dragBtn then
				ui.minBtn:ClearAllPoints()
				ui.minBtn:SetPoint("RIGHT", ui.dragBtn, "LEFT", -6, 0)
			end
			if ui.miniRefresh and ui.minBtn then
				ui.miniRefresh:ClearAllPoints()
				ui.miniRefresh:SetPoint("RIGHT", ui.minBtn, "LEFT", -6, 0)
			end
		end
	end

	COL.Pod.Attach(f)
	COL.Table.Build(f)
	f._qrRaise = true
	local function RaiseKids(frame)
		if frame.HookScript and not frame._qrRaise then
			frame._qrRaise = true
			frame:HookScript("OnMouseDown", function() COL.BringUp(f) end)
		end
		if frame.GetChildren then
			local kids = { frame:GetChildren() }
			for n = 1, #kids do RaiseKids(kids[n]) end
		end
	end
	RaiseKids(f)
	BuildSettings(f)
	BuildDetailPanel()
	if close.SetFrameRef and detailUI then
		close:SetFrameRef("extra", detailUI)
	end
	ui = f
	LayoutColumns()
end

HideRoute = function()
	EnsureDB()
	db.shown = false
	if ui then COL.HideSafe(ui) end
	if settingsUI then COL.HideSafe(settingsUI) end
	HideQuestDetails()
end

--- Persist whether the list was open — call on logout/reload before SV flush.
--- Do not clear shown from OnHide (frame hide during unload would wipe it).
local function SyncShownForSave()
	EnsureDB()
	if ui and ui:IsShown() then
		db.shown = true
	end
end

--- Rebuild route into lastRoute without forcing the window open.
local function RebuildRouteQuiet()
	EnsureDB()
	local rows = BuildRoute()
	lastRoute = rows or {}
	return lastRoute
end

--- setArrow: true = set arrow, false = list only, "auto" = quiet retarget, "restore" = reopen after reload (no chat spam)
ShowRoute = function(setArrow)
	EnsureDB()
	BuildUI()
	db.shown = true
	local restoring = setArrow == "restore"
	if Questie and not QuestieReady() then
		if not restoring then
			-- Quiet: loader in the table is enough
		end
		lastRoute = {}
		StartAddonWait()
		ui:Show()
		return
	end
	local rows, mode = BuildRoute()
	lastRoute = rows or {}
	local waitingCoords = mode == "taxi" or mode == "no-coords" or WaitingOnCoords()
	if #lastRoute == 0 then
		-- Flying without coords is expected — don't treat it as a failure.
		if not restoring and not waitingCoords then
			Print("no quests to route (empty log, or Questie has no coords yet)")
		end
		if ui then
			SetLoadingVisible(false)
			if waitingCoords then
				ui.sub:SetText(PlayerOnTaxi()
					and "on flight path — route pauses until you land"
					or "no map position yet — will retry when coords return")
			else
				ui.sub:SetText("no quests to route")
			end
			for i = 1, MAX_ROWS do PaintRow(ui.rows[i], i, nil) end
			ui:Show()
			UpdatePinChrome()
			if ui.ApplyListChrome then ui.ApplyListChrome() end
		end
		if WaypointsEnabled() and not waitingCoords then
			SyncWaypointAfterRoute()
		end
		return
	end

	RefreshUI(mode)

	if db.chat and not restoring and not waitingCoords then
		local n = math.min(db.topN or 8, #lastRoute)
		Print(string.format("%s |cffcfd8dcorder|r  |cff9aa0a6%s|r  top %d / %d",
			CHAT_MARK, tostring(mode), n, #lastRoute))
		Print(FormatChatHeader())
		for i = 1, n do
			Print(FormatChatRow(i, lastRoute[i]))
		end
	end

	SanitizeArrowState()
	if waitingCoords then
		-- Don't invent TomTom pins from bad/missing self-position mid-flight.
		UpdatePinChrome()
	elseif not WaypointsEnabled() then
		-- List only — leave TomTom alone for side tasks
		UpdatePinChrome()
	elseif setArrow == "auto" then
		-- Pathing may have reordered; follow #1 unless user manually pinned
		SyncWaypointAfterRoute(false)
	elseif setArrow == "restore" then
		SyncWaypointAfterRoute(true)
	elseif setArrow ~= false then
		-- /route and Refresh: always put arrow on first active (not Hard/Skip) stop
		arrowManual = false
		ForgetArrowState()
		local first = FirstActiveRouteRow()
		if first then
			SetArrow(first, false, true, false)
		else
			ClearArrow()
			Print("all quests are Hard/Skip — unmark one to path again")
		end
	else
		SyncWaypointAfterRoute(false)
	end
	RefreshOpenQuestDetails()
	EvaluateCombatFocus()
end

-- Wire refresh after ShowRoute exists
EnsureRefreshHook = function()
	BuildUI()
	ui.OnRefresh = function()
		arrowManual = false
		SanitizeArrowState()
		if WaypointsEnabled() then
			ForgetArrowState()
			ShowRoute(true)
		else
			ShowRoute(false)
		end
	end
end

-- ---------------------------------------------------------------------------
-- Auto-refresh when the quest log changes (turn-in / accept / abandon / progress)
-- ---------------------------------------------------------------------------

local refreshPending = false
local questieHooked = false

local function UIIsOpen()
	return ui and ui:IsShown()
end

local function DetailsIsOpen()
	return detailUI and detailUI:IsShown() and detailUI.row and detailUI.row.id
end

local function HasLiveWaypoint()
	return lastWaypoint ~= nil or lastArrowQuestId ~= nil
end

--- Debounced refresh so a turn-in (many events) only rebuilds once, after Questie catches up.
--- Also runs when the window is closed if we still own a TomTom pin (so completed quests don't keep a stale arrow).
--- Open details alone still refresh so objective counts / % stay live.
local function ScheduleAutoRefresh(reason)
	EnsureDB()
	if not db.autoRefresh then return end
	if not UIIsOpen() and not DetailsIsOpen() and not HasLiveWaypoint() and not db.setArrow then return end
	if refreshPending then return end
	refreshPending = true
	local delay = 0.75
	if reason == "QUEST_TURNED_IN" or reason == "QUEST_REMOVED" or reason == "QUEST_COMPLETE" then
		delay = 1.1 -- Questie needs a beat to drop finished quests
	end
	if C_Timer and C_Timer.After then
		C_Timer.After(delay, function()
			refreshPending = false
			if not db.autoRefresh then return end
			if UIIsOpen() then
				ShowRoute("auto")
			else
				RebuildRouteQuiet()
				RefreshOpenQuestDetails()
				SyncWaypointAfterRoute()
			end
		end)
	else
		refreshPending = false
		if UIIsOpen() then
			ShowRoute("auto")
		else
			RebuildRouteQuiet()
			RefreshOpenQuestDetails()
			SyncWaypointAfterRoute()
		end
	end
end

local function HookQuestieUpdates()
	if questieHooked then return end
	if not (Questie and Questie.API and Questie.API.RegisterForQuestUpdates) then return end
	local ok = pcall(function()
		Questie.API.RegisterForQuestUpdates(function(_questId, _objectiveIndex, _reason)
			ScheduleAutoRefresh("questie")
		end)
	end)
	if ok then questieHooked = true end
end

-- ---------------------------------------------------------------------------
-- Events / slash
-- ---------------------------------------------------------------------------

local frame = CreateFrame("Frame")
frame:RegisterEvent("ADDON_LOADED")
frame:RegisterEvent("PLAYER_LOGIN")
frame:RegisterEvent("PLAYER_ENTERING_WORLD")
frame:RegisterEvent("PLAYER_LOGOUT")
frame:RegisterEvent("QUEST_TURNED_IN")
frame:RegisterEvent("QUEST_ACCEPTED")
frame:RegisterEvent("QUEST_REMOVED")
frame:RegisterEvent("QUEST_COMPLETE")
frame:RegisterEvent("UNIT_QUEST_LOG_CHANGED")
frame:RegisterEvent("TAXIMAP_OPENED")
frame:RegisterEvent("PLAYER_TARGET_CHANGED")
frame:RegisterEvent("PLAYER_REGEN_DISABLED")
frame:RegisterEvent("PLAYER_REGEN_ENABLED")
frame:RegisterEvent("PLAYER_CONTROL_GAINED")
frame:RegisterEvent("PLAYER_CONTROL_LOST")
pcall(function() frame:RegisterEvent("QUEST_LOG_UPDATE") end)
pcall(function() frame:RegisterUnitEvent("UNIT_TARGET", "player") end)
pcall(function() frame:RegisterEvent("PLAYER_LEAVING_WORLD") end)

local restoreTried = false

local function RestoreWindow()
	EnsureDB()
	if not db.shown then return end
	if ui and ui:IsShown() then return end
	ShowRoute("restore")
end

local function ScheduleRestore()
	EnsureDB()
	if not db.shown then return end
	if C_Timer and C_Timer.After then
		C_Timer.After(0.5, RestoreWindow)
		C_Timer.After(1.5, RestoreWindow)
		C_Timer.After(3.0, RestoreWindow)
	else
		RestoreWindow()
	end
end

frame:SetScript("OnEvent", function(_, event, arg1)
	if event == "ADDON_LOADED" then
		if arg1 == ADDON then
			EnsureDB()
		elseif arg1 == "TomTom" then
			EnsureTomTomYieldHook()
		end
		return
	end
	if event == "PLAYER_LOGOUT" or event == "PLAYER_LEAVING_WORLD" then
		SyncShownForSave()
		return
	end
	if event == "PLAYER_LOGIN" then
		EnsureDB()
		EnsureRefreshHook()
		EnsureLootStackFilter()
		EnsureRepStandingFilter()
		EnsureTomTomYieldHook()
		if Questie and Questie.API and Questie.API.RegisterOnReady then
			pcall(function()
				Questie.API.RegisterOnReady(function()
					HookQuestieUpdates()
					RestoreWindow()
				end)
			end)
		end
		HookQuestieUpdates()
		local nFly = QuestRouteFlight and QuestRouteFlight.LearnedCount() or 0
		if QuestieReady() then
			Print(string.format("loaded · /route · %d flight points", nFly))
		else
			Print("loaded · /route · waiting for Questie")
		end
		ScheduleRestore()
		return
	end
	if event == "PLAYER_ENTERING_WORLD" then
		if not restoreTried then
			restoreTried = true
			ScheduleRestore()
		end
		return
	end
	if event == "PLAYER_CONTROL_LOST" then
		-- Taxi takeoff: coords often vanish — soft refresh so the UI explains itself
		if UIIsOpen() or db.shown then
			ScheduleAutoRefresh("taxi_start")
		end
		return
	end
	if event == "PLAYER_CONTROL_GAINED" then
		-- Landed (or regained control): coords return — rebuild real distances
		if UIIsOpen() or db.shown or HasLiveWaypoint() then
			if C_Timer and C_Timer.After then
				C_Timer.After(0.4, function()
					ScheduleAutoRefresh("landed")
				end)
				C_Timer.After(1.2, function()
					ScheduleAutoRefresh("landed")
				end)
			else
				ScheduleAutoRefresh("landed")
			end
		end
		return
	end
	if event == "PLAYER_TARGET_CHANGED" or event == "UNIT_TARGET" or event == "PLAYER_REGEN_DISABLED" then
		EvaluateCombatFocus()
		return
	end
	if event == "PLAYER_REGEN_ENABLED" then
		-- Fight over — clear focus shortly, then refresh progress
		if C_Timer and C_Timer.After then
			C_Timer.After(0.6, function()
				ClearCombatFocus(false)
				ScheduleAutoRefresh("combat_end")
			end)
		else
			ClearCombatFocus(false)
			ScheduleAutoRefresh("combat_end")
		end
		return
	end
	if event == "TAXIMAP_OPENED" then
		-- Classic often fires this twice per open; only announce real new FPs
		local now = (GetTime and GetTime()) or 0
		if (now - (lastTaxiLearnAt or 0)) < 2.5 then
			return
		end
		lastTaxiLearnAt = now
		if QuestRouteFlight and QuestRouteFlight.LearnFromTaxiMap then
			local newly = QuestRouteFlight.LearnFromTaxiMap()
			if newly and newly > 0 then
				Print(string.format("learned %d new flight point(s) · total %d", newly, QuestRouteFlight.LearnedCount()))
				ScheduleAutoRefresh("taxi")
			end
		end
		return
	end
	if event == "UNIT_QUEST_LOG_CHANGED" and arg1 ~= "player" then
		return
	end
	-- Don't yank the route mid-fight on a matched pack
	if combatFocus.questId and UnitAffectingCombat("player") then
		if event == "QUEST_LOG_UPDATE" or event == "UNIT_QUEST_LOG_CHANGED" then
			-- progress tick is fine; keep focus, light refresh only
			EvaluateCombatFocus()
			return
		end
	end
	-- Quest log events while the window is open
	if event == "QUEST_TURNED_IN"
		or event == "QUEST_ACCEPTED"
		or event == "QUEST_REMOVED"
		or event == "QUEST_COMPLETE"
		or event == "UNIT_QUEST_LOG_CHANGED"
		or event == "QUEST_LOG_UPDATE"
	then
		ScheduleAutoRefresh(event)
	end
end)

local function Help()
	Print("/route — open list, refresh order, arrow on #1")
	Print("/route list — refresh UI without moving the arrow")
	Print("/route go [n] — pin arrow to row n   ·  /route unpin — back to auto")
	Print("/route pin sticky|soft — keep row pick, or let updates retarget #1")
	Print("/route top <n> · /route flights · /route options · /route reset")
	Print("/route arrow on|off — pause or play TomTom from the panel")
	Print("/route auto|chain|chat on|off — toggles")
	Print("/route rank gold|xp|near|ease — list order")
	Print("/route levels [on|off] — map level ranges (Extras; off by default)")
	Print("/route junk [on|off] — junk vendor total on bags (Extras; off by default)")
	Print("/route fishing [on|off] — fishing skill on map (Extras; off by default)")
	Print("/route rep [on|off] — rep standing in chat (Extras; off by default)")
	Print("/route auction [on|off|status] — AH create/sold chat (Extras)")
	Print("/route extras · /route about")
	Print("UI: pause / play = waypoints · + / - = priority · H/S = Hard/Skip · click = details · right-click = pin")
end

SLASH_QUESTROUTE1 = "/route"
SLASH_QUESTROUTE2 = "/qr"
SLASH_QUESTROUTE3 = "/questroute"
SlashCmdList.QUESTROUTE = function(msg)
	EnsureDB()
	EnsureRefreshHook()
	msg = (msg or ""):gsub("^%s+", ""):gsub("%s+$", "")
	local cmd, rest = msg:match("^(%S+)%s*(.*)$")
	cmd = cmd and cmd:lower() or ""

	if cmd == "" then
		ShowRoute(true)
	elseif cmd == "list" then
		ShowRoute(false)
	elseif cmd == "go" then
		if #lastRoute == 0 then ShowRoute(false) end
		local n = tonumber(rest) or 1
		local row = lastRoute[n]
		if not row then
			Print("no suggestion #" .. tostring(n) .. " — run /route first")
			return
		end
		SetArrow(row, false, true, true)
		UpdatePinChrome()
	elseif cmd == "unpin" or cmd == "clearpin" then
		ClearManualPin(false)
	elseif cmd == "hard" or cmd == "skip" then
		if #lastRoute == 0 then ShowRoute(false) end
		local n = tonumber(rest) or 1
		local row = lastRoute[n]
		if not row then
			Print("no suggestion #" .. tostring(n) .. " — run /route first")
			return
		end
		ApplyQuestMarkToggle(row, cmd)
	elseif cmd == "shelved" then
		db.showShelved = not db.showShelved
		Print("shelved rows " .. (db.showShelved and "shown" or "hidden"))
		if #lastRoute > 0 then RefreshUI("questie") end
	elseif cmd == "pin" then
		local sub = (rest or ""):lower()
		if sub == "sticky" or sub == "on" or sub == "override" then
			db.pinSticky = true
			Print("pin sticky — row pick overrides quest updates")
		elseif sub == "soft" or sub == "off" or sub == "auto" then
			db.pinSticky = false
			Print("pin soft — quest updates override row pick")
			if arrowManual then ClearManualPin(true) end
		elseif sub == "clear" or sub == "unpin" then
			ClearManualPin(false)
		else
			Print("pin is " .. (db.pinSticky ~= false and "sticky (row overrides auto)" or "soft (updates override row)"))
			Print("usage: /route pin sticky|soft   or   /route unpin")
		end
		UpdatePinChrome()
	elseif cmd == "top" then
		local n = tonumber(rest)
		if not n then
			Print(string.format("ranking top %d · usage: /route top <1-%d>", db.topN or 8, TOP_N_MAX))
			return
		end
		SetTopN(n)
	elseif cmd == "arrow" or cmd == "wp" or cmd == "waypoints" then
		local sub = (rest or ""):lower()
		if sub == "on" then
			SetWaypointsEnabled(true, false)
		elseif sub == "off" or sub == "pause" then
			SetWaypointsEnabled(false, false)
		else
			SetWaypointsEnabled(not WaypointsEnabled(), false)
		end
	elseif cmd == "auto" then
		local sub = (rest or ""):lower()
		if sub == "on" then db.autoRefresh = true
		elseif sub == "off" then db.autoRefresh = false
		else db.autoRefresh = not db.autoRefresh end
		Print("auto refresh " .. (db.autoRefresh and "on" or "off"))
	elseif cmd == "flights" or cmd == "fp" then
		local n = QuestRouteFlight and QuestRouteFlight.LearnedCount() or 0
		Print(string.format("%d learned flight point(s). Open a flight master map to teach more.", n))
		if n == 0 then
			Print("Until then, routes assume walking only.")
		end
	elseif cmd == "chat" then
		local sub = (rest or ""):lower()
		if sub == "on" then db.chat = true
		elseif sub == "off" then db.chat = false
		else db.chat = not db.chat end
		Print("chat list " .. (db.chat and "on" or "off"))
	elseif cmd == "levels" or cmd == "maplevels" then
		local sub = (rest or ""):lower()
		local on
		if sub == "on" then on = true
		elseif sub == "off" then on = false
		else on = not (db.mapLevels == true) end
		db.mapLevels = on and true or false
		if QuestRouteMapLevels and QuestRouteMapLevels.Refresh then
			QuestRouteMapLevels.Refresh()
		end
		Print("map level ranges " .. (db.mapLevels and "on" or "off"))
	elseif cmd == "junk" or cmd == "junkvalue" then
		local sub = (rest or ""):lower()
		local on
		if sub == "on" then on = true
		elseif sub == "off" then on = false
		else on = not (db.junkVendorTotal == true) end
		db.junkVendorTotal = on and true or false
		if QuestRouteJunkValue and QuestRouteJunkValue.Refresh then
			QuestRouteJunkValue.Refresh()
		end
		Print("junk vendor value " .. (db.junkVendorTotal and "on" or "off"))
	elseif cmd == "rep" or cmd == "reputation" or cmd == "standing" then
		local sub = (rest or ""):lower()
		local on
		if sub == "on" then on = true
		elseif sub == "off" then on = false
		else on = not (db.repStanding == true) end
		db.repStanding = on and true or false
		EnsureRepStandingFilter()
		if db.repStanding then
			local sample = DescribeWatchedRep()
			if sample then
				Print("rep standing in chat on · watched: " .. sample)
			else
				Print("rep standing in chat on · shows on next reputation gain/loss in chat")
			end
		else
			Print("rep standing in chat off")
		end
	elseif cmd == "fishing" or cmd == "fish" or cmd == "fishlevels" then
		local sub = (rest or ""):lower()
		local on
		if sub == "on" then on = true
		elseif sub == "off" then on = false
		else on = not (db.fishLevels == true) end
		db.fishLevels = on and true or false
		if QuestRouteFishLevels and QuestRouteFishLevels.Refresh then
			QuestRouteFishLevels.Refresh()
		end
		Print("fishing skill on map " .. (db.fishLevels and "on" or "off"))
	elseif cmd == "auction" or cmd == "ah" or cmd == "auctions" then
		local sub = (rest or ""):lower()
		if sub == "status" or sub == "sum" or sub == "summary" then
			if QuestRouteAuctionChat and QuestRouteAuctionChat.PrintSummary then
				QuestRouteAuctionChat.PrintSummary()
			end
		elseif sub:match("^test") then
			local name = (rest or ""):match("^%S+%s+(.+)$")
			if QuestRouteAuctionChat and QuestRouteAuctionChat.TestSold then
				QuestRouteAuctionChat.TestSold(name)
			else
				Print("auction chat module missing")
			end
		else
			local on
			if sub == "on" then on = true
			elseif sub == "off" then on = false
			else on = not (db.auctionChat == true) end
			db.auctionChat = on and true or false
			db.auctionChatSet = true
			if QuestRouteAuctionChat and QuestRouteAuctionChat.Refresh then
				QuestRouteAuctionChat.Refresh()
			end
			Print("auction chat " .. (db.auctionChat and "on" or "off"))
		end
	elseif cmd == "rank" or cmd == "sort" then
		local sub = (rest or ""):lower()
		if sub == "gold" or sub == "g" then db.rankBy = "gold"
		elseif sub == "xp" or sub == "exp" or sub == "experience" then db.rankBy = "xp"
		elseif sub == "near" or sub == "proximity" or sub == "dist" then db.rankBy = "near"
		elseif sub == "ease" or sub == "easy" then db.rankBy = "ease"
		else
			Print("rank is " .. tostring(db.rankBy or "near") .. " · /route rank gold|xp|near|ease")
			return
		end
		BuildUI()
		if ui and ui.PaintRank then ui.PaintRank() end
		Print("ranking " .. combatFocus.RankNote())
		ShowRoute(false)
	elseif cmd == "chain" then
		local sub = (rest or ""):lower()
		if sub == "on" then db.chain = true
		elseif sub == "off" then db.chain = false
		else db.chain = not db.chain end
		Print("chained path " .. (db.chain and "on" or "off"))
		ShowRoute(false)
	elseif cmd == "about" or cmd == "extras" then
		BuildUI()
		if not ui:IsShown() then ShowRoute(false) end
		if not settingsUI:IsShown() then
			PlaceSettingsPanel(ui)
			settingsUI:Show()
			settingsUI:Raise()
		end
		if settingsUI.ShowPage then settingsUI.ShowPage(cmd) end
	elseif cmd == "cols" or cmd == "columns" or cmd == "settings" or cmd == "options" then
		BuildUI()
		if not ui:IsShown() then ShowRoute(false) end
		if not settingsUI:IsShown() then
			ToggleSettings()
		else
			PlaceSettingsPanel(ui)
			settingsUI:Raise()
		end
		if settingsUI and settingsUI.ShowPage then settingsUI.ShowPage("route") end
	elseif cmd == "reset" then
		db.point, db.rel, db.x, db.y = "CENTER", "CENTER", 280, 80
		if ui then
			ui:ClearAllPoints()
			ui:SetPoint(db.point, UIParent, db.rel, db.x, db.y)
		end
		Print("window position reset")
	elseif cmd == "help" or cmd == "?" then
		Help()
	else
		Help()
	end
end
