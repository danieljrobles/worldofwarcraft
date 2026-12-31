--[[
  Bag Organizer. Says what each thing in your bags is for, which quest items are finished with,
  what is taking up the slots, and what can go.
  It only advises. It never moves, sells or deletes anything, and never changes the bag window's size.
  ItemTree's facts (quests, professions, vendors) are used when that addon is there.
]]

local ADDON = ...
BagOrganizerDB = BagOrganizerDB or {}

local db
local frame
local entries = {}       -- the last finished scan
local marks = {}         -- "bag:slot" -> { link, verdict }
local marksKey = ""
local byLink = {}        -- link -> entry, for tooltips
local usage = { order = {}, slots = {} }
local facts = {}         -- link -> ItemTree's answer
local tips = {}          -- link -> tooltip text in lower case
local queued, dirty = false, false
local scanRun = 0
local hookedTree = false
local loadTries = 0

local HEARTHSTONE, SOUL_SHARD = 6948, 6265
local BUDGET_MS = 3      -- per frame while asking ItemTree

local GROUPS = {
	{ key = "go", title = "Safe to get rid of", color = { 1, 0.45, 0.4 } },
	{ key = "move", title = "Sell, auction or use up", color = { 0.98, 0.78, 0.46 } },
	{ key = "check", title = "Not sure, check first", color = { 1, 0.9, 0.4 } },
	{ key = "quest", title = "Quest items to keep", color = { 0.45, 0.9, 0.5 } },
	{ key = "keep", title = "Keep", color = { 0.84, 0.83, 0.79 } },
}

local REPUTATION = {
	"scourgestone", "argent dawn", "timbermaw", "cenarion", "thorium brotherhood",
	"hydraxian", "zandalar", "reputation",
}

local function Print(msg)
	DEFAULT_CHAT_FRAME:AddMessage("|cff8fd0f0Bag Organizer|r  " .. tostring(msg))
end

local function IsSecret(value)
	if value == nil or type(issecretvalue) ~= "function" then return false end
	local ok, secret = pcall(issecretvalue, value)
	return ok and secret == true
end

local function Plain(value)
	if value == nil or IsSecret(value) then return nil end
	return value
end

local function InCombat()
	return InCombatLockdown and InCombatLockdown() and true or false
end

local function EnsureDB()
	if type(BagOrganizerDB) ~= "table" then BagOrganizerDB = {} end
	db = BagOrganizerDB
	db.point = db.point or "CENTER"
	db.rel = db.rel or "CENTER"
	db.x = db.x or 280
	db.y = db.y or 40
	if type(db.keep) ~= "table" then db.keep = {} end
	if type(db.closed) ~= "table" then db.closed = { keep = true } end
	if db.shown == nil then db.shown = false end
	if db.marks == nil then db.marks = true end
end

------------------------------------------------------------------------
-- Quests in the log
------------------------------------------------------------------------
local function QuestLog()
	local quests = { list = {}, byId = {} }
	local region
	local function header(title)
		title = Plain(title)
		if type(title) == "string" and title ~= "" then region = title end
	end
	local function add(id, title, index)
		id, title = tonumber(Plain(id)), Plain(title)
		if not id or type(title) ~= "string" or title == "" then return end
		local quest = { id = id, title = title, index = index, region = region, needs = {}, ids = {} }
		quests.list[#quests.list + 1] = quest
		quests.byId[id] = quest
	end
	if C_QuestLog and C_QuestLog.GetNumQuestLogEntries and C_QuestLog.GetInfo then
		local ok, count = pcall(C_QuestLog.GetNumQuestLogEntries)
		for i = 1, ok and tonumber(Plain(count)) or 0 do
			local okInfo, info = pcall(C_QuestLog.GetInfo, i)
			if okInfo and type(info) == "table" then
				if Plain(info.isHeader) then header(info.title) else add(info.questID, info.title, i) end
			end
		end
	end
	if #quests.list == 0 then region = nil end
	if #quests.list == 0 and GetNumQuestLogEntries and GetQuestLogTitle then
		local ok, count = pcall(GetNumQuestLogEntries)
		for i = 1, ok and tonumber(Plain(count)) or 0 do
			local okTitle, title, _, _, isHeader, _, _, _, questID = pcall(GetQuestLogTitle, i)
			if okTitle then
				if Plain(isHeader) then header(title) else add(questID, title, i) end
			end
		end
	end
	for _, quest in ipairs(quests.list) do
		local function text(value)
			value = Plain(value)
			if type(value) == "string" and value ~= "" then quest.needs[#quest.needs + 1] = value:lower() end
		end
		if C_QuestLog and C_QuestLog.GetQuestObjectives then
			local ok, list = pcall(C_QuestLog.GetQuestObjectives, quest.id)
			if ok and type(list) == "table" and not IsSecret(list) then
				for _, objective in pairs(list) do
					if type(objective) == "table" then text(objective.text) end
				end
			end
		end
		if GetNumQuestLeaderBoards and GetQuestLogLeaderBoard then
			local ok, count = pcall(GetNumQuestLeaderBoards, quest.index)
			for i = 1, ok and tonumber(Plain(count)) or 0 do
				local okLine, line = pcall(GetQuestLogLeaderBoard, i, quest.index)
				if okLine then text(line) end
			end
		end
		if GetQuestLogSpecialItemInfo then
			local ok, link = pcall(GetQuestLogSpecialItemInfo, quest.index)
			link = ok and Plain(link) or nil
			local id = type(link) == "string" and tonumber(link:match("item:(%d+)"))
			if id then quest.ids[id] = true end
		end
	end
	return quests
end

local function QuestDone(id)
	local fn = (C_QuestLog and C_QuestLog.IsQuestFlaggedCompleted) or IsQuestFlaggedCompleted
	if not id or not fn then return false end
	local ok, done = pcall(fn, id)
	done = ok and Plain(done)
	return done == true or done == 1
end

-- The quest in the log that wants this item, by its objective text.
local function ActiveQuest(entry, quests)
	local name = entry.name:lower()
	for _, quest in ipairs(quests.list) do
		if quest.ids[entry.itemID] then return quest end
		for i = 1, #quest.needs do
			if quest.needs[i]:find(name, 1, true) then return quest end
		end
	end
	if entry.quest then
		for _, quest in ipairs(quests.list) do
			if quest.title:lower():find(name, 1, true) then return quest end
		end
	end
end

------------------------------------------------------------------------
-- Reading the bags
------------------------------------------------------------------------
local function Kind(entry)
	local class = entry.classID
	if entry.quest then return "Quest" end
	if entry.quality == 0 then return "Junk" end
	if class == 2 or class == 4 then return "Gear" end
	if class == 3 or class == 5 or class == 7 or class == 9 then return "Crafting" end
	if class == 0 then return "Consumables" end
	if class == 1 or class == 6 or class == 11 then return "Bags and ammo" end
	return "Other"
end

local function ReadSlot(bag, slot)
	local ok, info = pcall(C_Container.GetContainerItemInfo, bag, slot)
	if not ok or type(info) ~= "table" or IsSecret(info) then return nil end
	local itemID, link = Plain(info.itemID), Plain(info.hyperlink)
	if not itemID or type(link) ~= "string" then return nil end
	local entry = {
		bag = bag, slot = slot, itemID = itemID, link = link,
		count = Plain(info.stackCount) or 1, quality = Plain(info.quality), icon = Plain(info.iconFileID),
	}
	local getter = (C_Item and C_Item.GetItemInfo) or GetItemInfo
	local data = { pcall(getter, link) }
	local name = data[1] and Plain(data[2])
	if type(name) ~= "string" then
		entry.loading = true
		entry.name = link:match("%[(.-)%]") or ("item " .. itemID)
		if C_Item and C_Item.RequestLoadItemDataByID then pcall(C_Item.RequestLoadItemDataByID, itemID) end
	else
		entry.name = name
		entry.quality = entry.quality or Plain(data[4])
		entry.stack = Plain(data[9]) or 1
		entry.sell = Plain(data[12]) or 0
		entry.equipLoc = Plain(data[10])
		entry.subType = Plain(data[8])
		entry.classID = Plain(data[13])
		entry.quest = entry.classID == 12 or Plain(data[15]) == 4
	end
	if C_Container.GetContainerItemQuestInfo then
		local okQuest, quest = pcall(C_Container.GetContainerItemQuestInfo, bag, slot)
		if okQuest and type(quest) == "table" and not IsSecret(quest) then
			if Plain(quest.isQuestItem) then entry.quest = true end
			entry.starts = tonumber(Plain(quest.questID))
			if entry.starts then entry.quest = true end
		end
	end
	entry.kind = Kind(entry)
	return entry
end

local function BagIds()
	local ids = {}
	for bag = 0, NUM_BAG_SLOTS or 4 do ids[#ids + 1] = bag end
	local reagent = Enum and Enum.BagIndex and Enum.BagIndex.ReagentBag
	if reagent and reagent > ids[#ids] then ids[#ids + 1] = reagent end
	return ids
end

local function SetItems()
	local out = {}
	if not (C_EquipmentSet and C_EquipmentSet.GetEquipmentSetIDs and C_EquipmentSet.GetItemIDs) then return out end
	local ok, sets = pcall(C_EquipmentSet.GetEquipmentSetIDs)
	if not ok or type(sets) ~= "table" then return out end
	for _, id in pairs(sets) do
		local okItems, list = pcall(C_EquipmentSet.GetItemIDs, id)
		if okItems and type(list) == "table" then
			for _, itemID in pairs(list) do
				if type(itemID) == "number" and itemID > 1 then out[itemID] = true end
			end
		end
	end
	return out
end

------------------------------------------------------------------------
-- What to say about an item
------------------------------------------------------------------------
local function Tree()
	local api = rawget(_G, "ItemTreeAPI")
	if type(api) ~= "table" or api.version ~= 1 or type(api.GetItemFacts) ~= "function" then return nil end
	return api
end

local function FactsFor(entry)
	local known = facts[entry.link]
	if known then return known end
	local api = Tree()
	if not api then return nil end
	local ok, answer = pcall(api.GetItemFacts, entry.itemID, entry.link)
	if ok and type(answer) == "table" and type(answer.keep) == "table" then
		facts[entry.link] = answer
		return answer
	end
end

local function TipText(link)
	if tips[link] then return tips[link] end
	local bits = {}
	if C_TooltipInfo and C_TooltipInfo.GetHyperlink then
		local ok, data = pcall(C_TooltipInfo.GetHyperlink, link)
		if ok and type(data) == "table" and not IsSecret(data) and type(data.lines) == "table" then
			for _, line in ipairs(data.lines) do
				local left = type(line) == "table" and Plain(line.leftText)
				if type(left) == "string" then bits[#bits + 1] = left:lower() end
			end
		end
	end
	local text = table.concat(bits, "\n")
	if text ~= "" then tips[link] = text end
	return text
end

local function Reputation(entry)
	local text = entry.name:lower() .. "\n" .. TipText(entry.link)
	for i = 1, #REPUTATION do
		if text:find(REPUTATION[i], 1, true) then return true end
	end
	return false
end

------------------------------------------------------------------------
-- The heading an item sits under: quest items by region, food and scrolls by stat, gear by slot.
------------------------------------------------------------------------
local GEAR_SLOT = {
	INVTYPE_HEAD = "Head", INVTYPE_NECK = "Neck", INVTYPE_SHOULDER = "Shoulder", INVTYPE_CLOAK = "Cloak",
	INVTYPE_CHEST = "Chest", INVTYPE_ROBE = "Chest", INVTYPE_BODY = "Shirt", INVTYPE_TABARD = "Tabard",
	INVTYPE_WRIST = "Wrist", INVTYPE_HAND = "Hands", INVTYPE_WAIST = "Waist", INVTYPE_LEGS = "Legs",
	INVTYPE_FEET = "Feet", INVTYPE_FINGER = "Finger", INVTYPE_TRINKET = "Trinket",
	INVTYPE_WEAPON = "One-hand weapon", INVTYPE_WEAPONMAINHAND = "One-hand weapon",
	INVTYPE_WEAPONOFFHAND = "Off hand", INVTYPE_HOLDABLE = "Off hand", INVTYPE_SHIELD = "Shield",
	INVTYPE_2HWEAPON = "Two-hand weapon", INVTYPE_RANGED = "Ranged", INVTYPE_RANGEDRIGHT = "Ranged",
	INVTYPE_THROWN = "Ranged", INVTYPE_RELIC = "Relic",
}
local STATS = { "Agility", "Intellect", "Spirit", "Stamina", "Strength" }

local function StatNames(text)
	local names = {}
	for _, stat in ipairs(STATS) do
		if text:find(stat:lower(), 1, true) then names[#names + 1] = stat end
	end
	return #names > 0 and table.concat(names, ", ") or nil
end

-- Quests in the log carry their region. Questie knows it for the others.
local function QuestRegion(id, log)
	if not id then return nil end
	if log.byId[id] and log.byId[id].region then return log.byId[id].region end
	local loader = rawget(_G, "QuestieLoader")
	if type(loader) ~= "table" or type(loader.ImportModule) ~= "function" then return nil end
	local ok, questie = pcall(loader.ImportModule, loader, "QuestieDB")
	if not ok or type(questie) ~= "table" or type(questie.QueryQuestSingle) ~= "function" then return nil end
	local okZone, zone = pcall(questie.QueryQuestSingle, id, "zoneOrSort")
	zone = okZone and tonumber(Plain(zone)) or nil
	if not zone or zone <= 0 or not (C_Map and C_Map.GetAreaInfo) then return nil end
	local okName, name = pcall(C_Map.GetAreaInfo, zone)
	name = okName and Plain(name) or nil
	return type(name) == "string" and name ~= "" and name or nil
end

local function Section(entry, log)
	if entry.quest or entry.questId then
		if entry.why == "Reputation turn-in" then return "Quest: Reputation" end
		return "Quest: " .. (QuestRegion(entry.questId, log) or "Region not known")
	end
	if entry.kind == "Gear" then return "Gear: " .. (GEAR_SLOT[entry.equipLoc or ""] or "Other") end
	if entry.kind == "Consumables" then
		local name = entry.name:lower()
		local text = name .. "\n" .. TipText(entry.link)
		if entry.subType == "Scroll" or name:find("scroll of", 1, true) then
			if text:find("protection", 1, true) or text:find("armor", 1, true) then return "Scrolls: Defense" end
			return "Scrolls: " .. (StatNames(text) or "Other")
		end
		if text:find("remain seated", 1, true) or text:find("well fed", 1, true)
			or entry.subType == "Food & Drink" or entry.subType == "Food" then
			return "Food: " .. (StatNames(text) or "No stat")
		end
	end
	return entry.kind
end

local function Titles(quests, ids)
	local id = type(ids) == "table" and ids[1]
	local title = id and type(quests.titles) == "table" and quests.titles[id]
	return type(title) == "string" and title or nil
end

local function HasTag(keep, tag)
	for _, found in ipairs(type(keep.tags) == "table" and keep.tags or {}) do
		if found == tag then return true end
	end
	return false
end

local function QuestVerdict(entry, fact, log, held)
	local active = ActiveQuest(entry, log)
	local quests = fact and type(fact.quests) == "table" and fact.quests or {}
	if not active and type(quests.needs) == "table" then
		for _, id in ipairs(quests.needs) do
			if log.byId[id] then active = log.byId[id] break end
		end
	end
	if active then
		entry.questId = active.id
		local why = "For " .. active.title
		local need = type(quests.counts) == "table" and quests.counts[active.id]
		if type(need) == "number" and held > need and #(quests.needs or {}) <= 1 then
			why = why .. string.format(" (needs %d, you have %d)", need, held)
		end
		return "quest", why
	end
	if entry.starts then
		entry.questId = entry.starts
		if log.byId[entry.starts] then return "quest", "For " .. log.byId[entry.starts].title end
		if QuestDone(entry.starts) then return "go", "Starts a quest you have done" end
		return "quest", "Starts a quest"
	end
	if not entry.quest then return nil end
	if not fact then return "check", "No quest in your log asks for it" end
	if type(quests.starts) == "table" and #quests.starts > 0 then
		entry.questId = quests.starts[1]
		return "quest", "Starts a quest"
	end
	if type(quests.needs) == "table" and #quests.needs > 0 then
		entry.questId = quests.needs[1]
		local title = Titles(quests, quests.needs)
		return "quest", title and ("Needed later for " .. title) or "Needed for a later quest"
	end
	local finished = fact.keep.finished
	if type(finished) == "table" and not fact.keep.marked then
		for _, key in ipairs({ "complete", "abandoned", "below" }) do
			local ids = finished[key]
			if not entry.questId and type(ids) == "table" then entry.questId = ids[1] end
		end
		local title = Titles(finished, finished.complete)
		if type(finished.complete) == "table" and #finished.complete > 0 then
			return "go", title and ("Quest done: " .. title) or "Its quest is done"
		end
		return "check", "Its quest was dropped or is too low for you"
	end
	if quests.stale and not fact.keep.marked and not (type(fact.uses) == "table" and (fact.uses.current or 0) > 0) then
		return "go", "Its quest is done and nothing else uses it"
	end
	if fact.keep.marked or (type(fact.uses) == "table" and (fact.uses.current or 0) > 0) then
		return "quest", "Still has a use"
	end
	return "check", "No quest in your log asks for it"
end

local function Money(copper)
	if not copper or copper <= 0 then return nil end
	local gold, silver = math.floor(copper / 10000), math.floor(copper % 10000 / 100)
	if gold > 0 then return gold .. "g " .. silver .. "s" end
	if silver > 0 then return silver .. "s " .. copper % 100 .. "c" end
	return copper .. "c"
end

local function Judge(entry, log, held, sets)
	if db.keep[entry.itemID] then return "keep", "You marked it keep" end
	if entry.itemID == HEARTHSTONE or entry.itemID == SOUL_SHARD then return "keep", "Always kept" end
	if entry.loading then return "keep", "Loading" end
	local fact = FactsFor(entry)
	local verdict, why = QuestVerdict(entry, fact, log, held)
	if verdict then
		if (verdict == "go" or verdict == "check") and not entry.starts and Reputation(entry) then
			return "quest", "Reputation turn-in"
		end
		return verdict, why
	end
	if sets[entry.itemID] then return "keep", "In a gear set" end
	if entry.kind == "Gear" and type(GearBetterIsUpgrade) == "function" then
		local ok, up = pcall(GearBetterIsUpgrade, entry.link)
		if ok and up then return "keep", "Gear Better: upgrade" end
	end
	local worth = Money((entry.sell or 0) * entry.count)
	local keep = fact and fact.keep
	if keep and keep.off then return "keep", "ItemTree is off for it" end
	if keep and not keep.marked then
		if HasTag(keep, "open") then return "move", "Open it" end
		if HasTag(keep, "use") then return "move", "Use it" end
	end
	if keep and (keep.marked or keep.state == "keep") and keep.state ~= "keepDisenchant" then
		local lines = type(keep.lines) == "table" and keep.lines or {}
		return "keep", lines[2] or lines[1] or "Worth keeping"
	end
	if entry.quality == 0 then
		return "go", worth and ("Junk, sells for " .. worth) or "Junk"
	end
	if not keep then return "keep", "No advice for it" end
	verdict = nil
	if keep.state == "sell" then
		verdict, why = "move", "Auction it"
	elseif keep.state == "disenchant" or keep.state == "keepDisenchant" then
		verdict, why = "move", "Disenchant it"
	elseif keep.state == "vendor" then
		verdict, why = "move", worth and ("Vendor it for " .. worth) or "Vendor it"
	elseif keep.state == "worthless" then
		verdict, why = "go", "No use and no sell price"
	end
	if not verdict then return "keep", "No advice for it" end
	if Reputation(entry) then return "keep", "Reputation turn-in" end
	if verdict == "go" and (entry.quality or 1) >= 2 then return "check", why end
	return verdict, why
end

------------------------------------------------------------------------
-- The scan: once after something changed, a few items a frame, never in combat.
------------------------------------------------------------------------
local function CountUsage(list, free, total)
	local slots, order, stacks = {}, {}, {}
	for _, entry in ipairs(list) do
		if not slots[entry.kind] then
			slots[entry.kind] = 0
			order[#order + 1] = entry.kind
		end
		slots[entry.kind] = slots[entry.kind] + 1
		if (entry.stack or 1) > 1 then
			local s = stacks[entry.itemID] or { slots = 0, count = 0, max = entry.stack }
			s.slots, s.count = s.slots + 1, s.count + entry.count
			stacks[entry.itemID] = s
		end
	end
	table.sort(order, function(a, b)
		if slots[a] ~= slots[b] then return slots[a] > slots[b] end
		return a < b
	end)
	local split = 0
	for _, s in pairs(stacks) do split = split + s.slots - math.ceil(s.count / s.max) end
	usage = { slots = slots, order = order, free = free, total = total, split = split }
end

local Queue

local function RefreshMarks()
	local api = BagSmith and BagSmith.API
	if api and api.RequestItemButtonsRefresh then pcall(api.RequestItemButtonsRefresh) end
end

local function Finish(list)
	entries, marks, byLink = list, {}, {}
	local keys, unread = {}, false
	for _, entry in ipairs(list) do
		if entry.loading then unread = true end
		if not byLink[entry.link] then byLink[entry.link] = entry end
		if entry.verdict == "go" or entry.verdict == "check" then
			local key = entry.bag .. ":" .. entry.slot
			marks[key] = { link = entry.link, verdict = entry.verdict }
			keys[#keys + 1] = key .. entry.verdict .. entry.itemID
		end
	end
	local key = table.concat(keys, ";")
	if key ~= marksKey then
		marksKey = key
		if db.marks then RefreshMarks() end
	end
	if frame and frame:IsShown() then frame:Refresh() end
	-- The game may have loaded the last names while this scan ran.
	if not unread then
		loadTries = 0
	elseif loadTries < 5 then
		loadTries = loadTries + 1
		C_Timer.After(2, function() Queue() end)
	end
end

local function Scan()
	scanRun = scanRun + 1
	local run = scanRun
	local list, held, free, total = {}, {}, 0, 0
	for _, bag in ipairs(BagIds()) do
		local ok, slots = pcall(C_Container.GetContainerNumSlots, bag)
		slots = ok and tonumber(Plain(slots)) or 0
		total = total + slots
		for slot = 1, slots do
			local entry = ReadSlot(bag, slot)
			if entry then
				list[#list + 1] = entry
				held[entry.itemID] = (held[entry.itemID] or 0) + entry.count
			end
		end
		local okFree, open = pcall(C_Container.GetContainerNumFreeSlots, bag)
		free = free + (okFree and tonumber(Plain(open)) or 0)
	end
	CountUsage(list, free, total)
	local log, sets = QuestLog(), SetItems()
	local at = 1
	local function step()
		if run ~= scanRun then return end
		if InCombat() then dirty = true return end
		local started = debugprofilestop and debugprofilestop()
		local done = 0
		while at <= #list do
			local entry = list[at]
			at = at + 1
			local ok, verdict, why = pcall(Judge, entry, log, held[entry.itemID], sets)
			entry.verdict = ok and verdict or "keep"
			entry.why = ok and why or "Could not be read"
			local okSection, section = pcall(Section, entry, log)
			entry.section = okSection and section or entry.kind
			done = done + 1
			if started and debugprofilestop() - started >= BUDGET_MS or not started and done >= 5 then break end
		end
		if at <= #list then C_Timer.After(0, step) else Finish(list) end
	end
	step()
end

Queue = function(forget)
	if forget then facts = {} end
	dirty = true
	if queued or InCombat() then return end
	queued = true
	C_Timer.After(0.6, function()
		queued = false
		if not dirty or InCombat() then return end
		dirty = false
		Scan()
	end)
end

local function HookTree()
	local api = Tree()
	if hookedTree or not api then return end
	hookedTree = true
	if type(api.RegisterReadyCallback) == "function" then pcall(api.RegisterReadyCallback, function() Queue(true) end) end
	if type(api.RegisterChangeCallback) == "function" then pcall(api.RegisterChangeCallback, function() Queue(true) end) end
end

------------------------------------------------------------------------
-- Marks on BagSmith's icons: a red cross can go, a yellow question mark needs a look.
------------------------------------------------------------------------
local ART = {
	go = "Interface\\RaidFrame\\ReadyCheck-NotReady",
	check = "Interface\\RaidFrame\\ReadyCheck-Waiting",
}

local function JoinBagSmith()
	local api = BagSmith and BagSmith.API
	if not (api and api.RegisterCornerWidget) then return false end
	return api.RegisterCornerWidget("Bag Organizer", "bag_organizer", function(widget, details)
		if not db.marks or not details.bagID then return false end
		local mark = marks[details.bagID .. ":" .. details.slotID]
		if not mark or mark.link ~= details.itemLink then return false end
		widget.art:SetTexture(ART[mark.verdict])
		return true
	end, function(button)
		local widget = CreateFrame("Frame", nil, button)
		widget:SetSize(14, 14)
		widget.bagsmithScale = true
		widget.art = widget:CreateTexture(nil, "OVERLAY")
		widget.art:SetAllPoints()
		return widget
	end, { corner = "top_left", priority = 3 }, true, { listRows = true }) and true or false
end

-- Only quest items get a tooltip line. Other addons already describe the rest.
local function AddTip(tt, data)
	if tt ~= GameTooltip or type(data) ~= "table" or IsSecret(data) then return end
	local link = Plain(data.hyperlink)
	local entry = type(link) == "string" and byLink[link]
	if not entry or not entry.quest or not entry.why then return end
	local word = entry.verdict == "go" and "Can go" or entry.verdict == "check" and "Not sure" or "Keep"
	local color = GROUPS[entry.verdict == "go" and 1 or entry.verdict == "check" and 3 or 4].color
	tt:AddLine("Bag Organizer: " .. word .. ". " .. entry.why, color[1], color[2], color[3], true)
end

------------------------------------------------------------------------
-- The window
------------------------------------------------------------------------
local ROW = 20

local function SavePlace(f)
	local point, _, rel, x, y = f:GetPoint(1)
	if point then db.point, db.rel, db.x, db.y = point, rel, x, y end
	db.w, db.h = f:GetWidth(), f:GetHeight()
end

local function UsageText()
	local bits = {}
	for _, kind in ipairs(usage.order) do bits[#bits + 1] = kind .. " " .. usage.slots[kind] end
	local text = string.format("%d of %d slots free", usage.free or 0, usage.total or 0)
	if #bits > 0 then text = text .. "\n" .. table.concat(bits, " · ") end
	if (usage.split or 0) > 0 then
		text = text .. string.format("\nCombining split stacks frees %d", usage.split)
	end
	return text
end

local function RowEnter(row)
	if not row.entry then return end
	GameTooltip:SetOwner(row, "ANCHOR_LEFT")
	GameTooltip:SetHyperlink(row.entry.link)
	GameTooltip:AddLine(db.keep[row.entry.itemID] and "Click to stop always keeping it" or "Click to always keep it", 0.6, 0.6, 0.6)
	GameTooltip:Show()
end

local function RowClick(row)
	if row.group then
		db.closed[row.group] = not db.closed[row.group] or nil
		frame:Refresh()
	elseif row.entry then
		local id = row.entry.itemID
		db.keep[id] = not db.keep[id] or nil
		Queue()
	end
end

local function Heading(row, inset, text, color)
	row.entry, row.group = nil, nil
	row.icon:Hide()
	row.why:SetText("")
	row.name:ClearAllPoints()
	row.name:SetPoint("LEFT", inset, 0)
	row.name:SetPoint("RIGHT", -2, 0)
	row.name:SetText(text)
	if color then
		row.name:SetTextColor(color[1], color[2], color[3])
	else
		BurroSkin.Ink(row.name, "muted")
	end
	row:Show()
end

local function Row(f, index)
	local row = f.rows[index]
	if row then return row end
	row = CreateFrame("Button", nil, f.child)
	row:SetHeight(ROW)
	row:SetPoint("TOPLEFT", 0, -(index - 1) * ROW)
	row:SetPoint("RIGHT", 0, 0)
	row:RegisterForClicks("LeftButtonUp")
	row.icon = row:CreateTexture(nil, "ARTWORK")
	row.icon:SetSize(16, 16)
	row.icon:SetPoint("LEFT", 12, 0)
	row.name = row:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
	row.name:SetJustifyH("LEFT")
	row.name:SetWordWrap(false)
	row.why = row:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
	row.why:SetPoint("LEFT", row, "CENTER", 0, 0)
	row.why:SetPoint("RIGHT", -2, 0)
	row.why:SetJustifyH("LEFT")
	row.why:SetWordWrap(false)
	BurroSkin.Ink(row.why, "muted")
	local hover = row:CreateTexture(nil, "HIGHLIGHT")
	hover:SetAllPoints()
	hover:SetColorTexture(1, 1, 1, 0.06)
	row:SetScript("OnEnter", RowEnter)
	row:SetScript("OnLeave", function() GameTooltip:Hide() end)
	row:SetScript("OnClick", RowClick)
	f.rows[index] = row
	return row
end

local function Refresh(self)
	self.sub:SetText(UsageText())
	local groups = {}
	for _, entry in ipairs(entries) do
		local key = entry.verdict or "keep"
		groups[key] = groups[key] or {}
		table.insert(groups[key], entry)
	end
	local used = 0
	for _, group in ipairs(GROUPS) do
		local list = groups[group.key]
		if list then
			used = used + 1
			local head = Row(self, used)
			Heading(head, 2, string.format("%s %s  ·  %d", db.closed[group.key] and "+" or "-", group.title, #list), group.color)
			head.group = group.key
			if not db.closed[group.key] then
				table.sort(list, function(a, b)
					if a.section ~= b.section then return a.section < b.section end
					if a.name ~= b.name then return a.name < b.name end
					if a.bag ~= b.bag then return a.bag < b.bag end
					return a.slot < b.slot
				end)
				local section
				for _, entry in ipairs(list) do
					if entry.section ~= section then
						section = entry.section
						used = used + 1
						Heading(Row(self, used), 12, section)
					end
					used = used + 1
					local row = Row(self, used)
					row.entry, row.group = entry, nil
					row.icon:SetTexture(entry.icon)
					row.icon:Show()
					row.name:ClearAllPoints()
					row.name:SetPoint("LEFT", row.icon, "RIGHT", 6, 0)
					row.name:SetPoint("RIGHT", row, "CENTER", -6, 0)
					row.name:SetText(entry.name .. (entry.count > 1 and "  x" .. entry.count or ""))
					BurroSkin.Ink(row.name, "text")
					row.why:SetText(entry.why)
					row:Show()
				end
			end
		end
	end
	for i = used + 1, #self.rows do self.rows[i]:Hide() end
	self.child:SetHeight(math.max(1, used * ROW))
	self.scroll:UpdateScrollChildRect()
end

local function Build()
	if frame then return frame end
	local f = CreateFrame("Frame", "BagOrganizerFrame", UIParent, "BackdropTemplate")
	f:SetSize(db.w or 420, db.h or 440)
	f:SetPoint(db.point, UIParent, db.rel, db.x, db.y)
	BurroSkin.Paint(f)
	f:SetClampedToScreen(true)
	f:SetMovable(true)
	f:EnableMouse(true)
	f:RegisterForDrag("LeftButton")
	f:SetScript("OnDragStart", f.StartMoving)
	f:SetScript("OnDragStop", function(self)
		self:StopMovingOrSizing()
		SavePlace(self)
	end)
	f.rows = {}

	local title = f:CreateFontString(nil, "OVERLAY", "GameFontNormal")
	title:SetPoint("TOPLEFT", 12, -10)
	title:SetText("Bag Organizer")
	BurroSkin.Ink(title, "heading")

	f.sub = f:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
	f.sub:SetPoint("TOPLEFT", 12, -34)
	f.sub:SetPoint("RIGHT", -12, 0)
	f.sub:SetJustifyH("LEFT")
	BurroSkin.Ink(f.sub, "muted")

	local close = BurroSkin.Mark(f, "x")
	close:SetPoint("TOPRIGHT", -8, -8)
	close:SetScript("OnClick", function()
		db.shown = false
		f:Hide()
	end)
	BurroSkin.FitHeader(f, { title = title, close = close, titleMin = 110 })

	f.scroll = CreateFrame("ScrollFrame", "BagOrganizerScroll", f, "UIPanelScrollFrameTemplate")
	f.scroll:SetPoint("TOPLEFT", 12, -90)
	f.scroll:SetPoint("BOTTOMRIGHT", -32, 20)
	f.child = CreateFrame("Frame", nil, f.scroll)
	f.child:SetSize(math.max(160, f:GetWidth() - 48), 1)
	f.scroll:SetScrollChild(f.child)
	f:SetScript("OnSizeChanged", function(self)
		self.child:SetWidth(math.max(160, self:GetWidth() - 48))
	end)

	BurroSkin.Resize(f, { minW = 320, minH = 220, resetW = 420, resetH = 440, onStop = SavePlace })
	f.Refresh = Refresh
	f:Hide()
	frame = f
	return f
end

local function Toggle()
	local f = Build()
	db.shown = not f:IsShown()
	f:SetShown(db.shown)
	if db.shown then
		f:Refresh()
		Queue()
	end
end

SLASH_BAGORGANIZER1 = "/organize"
SLASH_BAGORGANIZER2 = "/bagorganizer"
SlashCmdList.BAGORGANIZER = function(msg)
	EnsureDB()
	msg = (msg or ""):lower():match("^%s*(.-)%s*$")
	if msg == "marks" then
		db.marks = not db.marks
		Print("bag marks " .. (db.marks and "on" or "off"))
		RefreshMarks()
	elseif msg == "" then
		Toggle()
	else
		Print("/organize opens the list · /organize marks turns the bag marks on or off")
	end
end

------------------------------------------------------------------------
-- Events
------------------------------------------------------------------------
local events = CreateFrame("Frame")
events:RegisterEvent("PLAYER_LOGIN")

-- true: what an item is for may have changed. false: only look at the bags again.
local WATCH = {
	BAG_UPDATE_DELAYED = false, QUEST_ACCEPTED = true, QUEST_REMOVED = true, QUEST_TURNED_IN = true,
	PLAYER_EQUIPMENT_CHANGED = true, PLAYER_LEVEL_UP = true, EQUIPMENT_SETS_CHANGED = false,
}

events:SetScript("OnEvent", function(_, event, arg1)
	if event == "PLAYER_LOGIN" then
		EnsureDB()
		for name in pairs(WATCH) do pcall(events.RegisterEvent, events, name) end
		pcall(events.RegisterEvent, events, "PLAYER_REGEN_ENABLED")
		pcall(events.RegisterEvent, events, "GET_ITEM_INFO_RECEIVED")
		if TooltipDataProcessor and TooltipDataProcessor.AddTooltipPostCall and Enum and Enum.TooltipDataType then
			TooltipDataProcessor.AddTooltipPostCall(Enum.TooltipDataType.Item, AddTip)
		end
		local joined = JoinBagSmith()
		HookTree()
		if db.shown then Build():Show() end
		Queue()
		Print("ready · /organize" .. (joined and "" or " · no BagSmith, so no marks on the bags"))
	elseif WATCH[event] ~= nil then
		HookTree()
		Queue(WATCH[event])
	elseif event == "PLAYER_REGEN_ENABLED" then
		if dirty then Queue() end
	elseif event == "GET_ITEM_INFO_RECEIVED" then
		for _, entry in ipairs(entries) do
			if entry.loading and entry.itemID == Plain(arg1) then
				Queue()
				return
			end
		end
	end
end)
