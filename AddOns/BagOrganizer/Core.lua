--[[
  Bag Organizer. Builds Baganator sections and categories from the bags,
  then keeps items filed there. Baganator keeps drawing the bags.
  Space categories say what to bank, mail, or clear. They follow class,
  level, professions, and the other characters on the account.
]]

local ADDON = ...
BagOrganizerDB = BagOrganizerDB or {}

local db
local frame
local scan = {}
local plan = {}
local applying = false
local queued = false
local scanTip
local tipCache = {}
local lastBagKey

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

local function EnsureDB()
	if type(BagOrganizerDB) ~= "table" then BagOrganizerDB = {} end
	db = BagOrganizerDB
	db.point = db.point or "CENTER"
	db.rel = db.rel or "CENTER"
	db.x = db.x or 280
	db.y = db.y or 40
	if db.shown == nil then db.shown = true end
	if db.auto == nil then db.auto = true end
end

local function Profile()
	if type(BAGANATOR_CONFIG) ~= "table" or type(BAGANATOR_CONFIG.Profiles) ~= "table" then return nil end
	local name = BAGANATOR_CURRENT_PROFILE or "DEFAULT"
	return BAGANATOR_CONFIG.Profiles[name] or BAGANATOR_CONFIG.Profiles.DEFAULT
end

local function Copy(value)
	if type(value) ~= "table" then return value end
	local out = {}
	for key, child in pairs(value) do out[key] = Copy(child) end
	return out
end

local function TextHas(text, bit)
	return type(text) == "string" and text:lower():find(bit, 1, true) ~= nil
end

local function WordHas(text, word)
	if type(text) ~= "string" or type(word) ~= "string" then return false end
	return text:lower():find("%f[%a]" .. word:lower() .. "%f[%A]") ~= nil
end

local SHORT_PHRASE = {
	["first aid"] = "FA",
	["trade goods"] = "Trade",
	["one-hand"] = "1H",
	["two-hand"] = "2H",
	["off-hand"] = "OH",
	["starts a quest"] = "Start",
	["defense scrolls"] = "Def scr",
	["damage scrolls"] = "Dmg scr",
	["stat scrolls"] = "Stat scr",
	["other scrolls"] = "Oth scr",
	["weapon buffs"] = "Wpn buff",
	["stormwind city"] = "SW",
}

local SHORT_WORD = {
	defense = "def", defence = "def", strength = "str", agility = "agi",
	intellect = "int", spirit = "spi", stamina = "sta", damage = "dmg",
	protection = "prot", upgrades = "Upg", upgrade = "Upg", healing = "Heal",
	bandages = "Band", bandage = "Band", scrolls = "scr", scroll = "scr",
	elixirs = "Elix", elixir = "Elix", weapon = "Wpn", weapons = "Wpn",
	camping = "Camp", trinkets = "Trink", trinket = "Trink", shoulder = "Shldr",
	engineering = "Engi", blacksmithing = "BS", leatherworking = "LW",
	tailoring = "Tail", herbalism = "Herb", alchemy = "Alch", enchanting = "Ench",
	mining = "Mine", cooking = "Cook", fishing = "Fish", skinning = "Skin",
	equipment = "Equip", crafting = "Craft", potions = "Pot", potion = "Pot",
	quests = "Quest", other = "Oth", hearthstone = "Hearth", recipe = "Rec",
	consumable = "Cons", projectile = "Ammo",
}

local function ShortTitle(name)
	if type(name) ~= "string" or name == "" then return name end
	local phrase = SHORT_PHRASE[name:lower()]
	if phrase then return phrase end
	local words = {}
	for word in name:gmatch("%S+") do
		local key = word:lower():gsub("[^%w%-]", "")
		local short = SHORT_WORD[key]
		if short then
			words[#words + 1] = short
		else
			words[#words + 1] = word
		end
	end
	return table.concat(words, " ")
end

local function TipText(link, itemID)
	local cacheKey = link or (itemID and tostring(itemID)) or ""
	if cacheKey == "" then return "" end
	if tipCache[cacheKey] then return tipCache[cacheKey] end
	local bits = {}
	local function add(text)
		text = Plain(text)
		if type(text) == "string" and text ~= "" then bits[#bits + 1] = text end
	end
	if C_TooltipInfo then
		local data
		if link and C_TooltipInfo.GetHyperlink then
			local ok, info = pcall(C_TooltipInfo.GetHyperlink, link)
			if ok and type(info) == "table" and not IsSecret(info) then data = info end
		end
		if not data and itemID and C_TooltipInfo.GetItemByID then
			local ok, info = pcall(C_TooltipInfo.GetItemByID, itemID)
			if ok and type(info) == "table" and not IsSecret(info) then data = info end
		end
		if data and type(data.lines) == "table" and not IsSecret(data.lines) then
			for i = 1, #data.lines do
				local line = data.lines[i]
				if type(line) == "table" and not IsSecret(line) then
					add(line.leftText)
					add(line.rightText)
				end
			end
		end
	end
	if #bits == 0 and link then
		if not scanTip then
			scanTip = CreateFrame("GameTooltip", "BagOrganizerScanTip", nil, "GameTooltipTemplate")
		end
		scanTip:SetOwner(UIParent, "ANCHOR_NONE")
		local ok = pcall(scanTip.SetHyperlink, scanTip, link)
		if ok then
			for i = 1, scanTip:NumLines() do
				local left = _G["BagOrganizerScanTipTextLeft" .. i]
				local right = _G["BagOrganizerScanTipTextRight" .. i]
				add(left and left:GetText())
				add(right and right:GetText())
			end
		end
		scanTip:Hide()
	end
	local text = table.concat(bits, "\n")
	if text ~= "" then tipCache[cacheKey] = text end
	return text
end

local function ItemInfo(link, itemID)
	local key = link or itemID
	if not key then return nil end
	local getter = (C_Item and C_Item.GetItemInfo) or GetItemInfo
	if not getter then return nil end
	local ok, name, _, quality, itemLevel, minLevel, itemType, subType, stack, equipLoc, _, sell, classID, subclassID, bindType = pcall(getter, key)
	if not ok then return nil end
	name = Plain(name)
	if type(name) ~= "string" then
		if itemID and C_Item and C_Item.RequestLoadItemDataByID then
			pcall(C_Item.RequestLoadItemDataByID, itemID)
		end
		return nil
	end
	return {
		name = name,
		quality = Plain(quality),
		itemLevel = Plain(itemLevel),
		minLevel = Plain(minLevel) or 0,
		itemType = Plain(itemType),
		subType = Plain(subType),
		stack = Plain(stack) or 1,
		equipLoc = Plain(equipLoc),
		sell = Plain(sell) or 0,
		classID = Plain(classID),
		subclassID = Plain(subclassID),
		bindType = Plain(bindType),
	}
end

local function SlotInfo(bag, slot)
	if not C_Container or not C_Container.GetContainerItemInfo then return nil end
	local ok, info = pcall(C_Container.GetContainerItemInfo, bag, slot)
	if not ok or type(info) ~= "table" then return nil end
	local itemID = Plain(info.itemID)
	local link = Plain(info.hyperlink)
	if not itemID and not link then return nil end
	return {
		bag = bag,
		slot = slot,
		itemID = itemID,
		link = link,
		count = Plain(info.stackCount) or 1,
		quality = Plain(info.quality),
		hasNoValue = info.hasNoValue == true,
		bound = Plain(info.isBound) == true,
		hasLoot = Plain(info.hasLoot) == true,
	}
end

local FOOD_STATS = {
	{ bit = "agility", name = "Agi" },
	{ bit = "intellect", name = "Int" },
	{ bit = "spirit", name = "Spi" },
	{ bit = "stamina", name = "Sta" },
	{ bit = "strength", name = "Str" },
}

-- Food with a stat buff gets its own category. Food that only restores health stays in Food.
local function FoodBucket(tip, name)
	local text = ((type(name) == "string" and name or "") .. "\n" .. (type(tip) == "string" and tip or "")):lower()
	local keys, names = {}, {}
	for i = 1, #FOOD_STATS do
		if text:find(FOOD_STATS[i].bit, 1, true) then
			keys[#keys + 1] = FOOD_STATS[i].bit
			names[#names + 1] = FOOD_STATS[i].name
		end
	end
	if #keys == 0 then return "food", "Food" end
	return "food:" .. table.concat(keys, "+"), table.concat(names, ", ") .. " food"
end

local function Classify(entry)
	local info = ItemInfo(entry.link, entry.itemID)
	entry.info = info
	entry.name = (info and info.name) or entry.link or ("item " .. tostring(entry.itemID or "?"))
	if not info then
		entry.bucket = "loading"
		return entry
	end
	local name = info.name or ""
	local typ = info.itemType or ""
	local sub = info.subType or ""
	local tip
	local function Tip()
		if tip == nil then
			tip = TipText(entry.link, entry.itemID)
			entry.tip = tip
		end
		return tip
	end
	local quality = entry.quality or info.quality
	if entry.itemID == 6948 or TextHas(name, "hearthstone") then
		entry.bucket = "hearth"
	elseif typ == "Quest" or TextHas(Tip(), "Quest Item") then
		entry.bucket = "quest"
	elseif TextHas(name, "mining pick") then
		entry.bucket = "tool"
		entry.tool = true
		entry.profession = "Mining"
	elseif TextHas(name, "blacksmith hammer") or TextHas(name, "smithing hammer") then
		entry.bucket = "tool"
		entry.tool = true
		entry.profession = "Blacksmithing"
	elseif TextHas(name, "fishing pole") or TextHas(name, "fishing rod") then
		entry.bucket = "tool"
		entry.tool = true
		entry.profession = "Fishing"
	elseif TextHas(name, "skinning knife") then
		entry.bucket = "tool"
		entry.tool = true
		entry.profession = "Skinning"
	elseif TextHas(name, "arclight spanner") or TextHas(name, "gyromatic") then
		entry.bucket = "tool"
		entry.tool = true
		entry.profession = "Engineering"
	elseif TextHas(name, "runed") and TextHas(name, "rod") then
		entry.bucket = "tool"
		entry.tool = true
		entry.profession = "Enchanting"
	elseif typ == "Weapon" then
		local loc = info.equipLoc or ""
		if loc == "INVTYPE_2HWEAPON" then
			entry.bucket = "weapon2h"
		elseif loc == "INVTYPE_RANGED" or loc == "INVTYPE_RANGEDRIGHT" or loc == "INVTYPE_THROWN" then
			entry.bucket = "weaponranged"
		else
			entry.bucket = "weapon"
		end
	elseif info.equipLoc == "INVTYPE_TRINKET" then
		entry.bucket = "trinket"
	elseif typ == "Armor" then
		local loc = info.equipLoc or ""
		local slot = ({
			INVTYPE_HEAD = "head",
			INVTYPE_SHOULDER = "shoulder",
			INVTYPE_CHEST = "chest",
			INVTYPE_ROBE = "chest",
			INVTYPE_WRIST = "wrist",
			INVTYPE_HAND = "hands",
			INVTYPE_WAIST = "waist",
			INVTYPE_LEGS = "legs",
			INVTYPE_FEET = "feet",
			INVTYPE_CLOAK = "cloak",
			INVTYPE_SHIELD = "shield",
			INVTYPE_HOLDABLE = "offhand",
			INVTYPE_BODY = "shirt",
			INVTYPE_TABARD = "tabard",
			INVTYPE_NECK = "neck",
			INVTYPE_FINGER = "finger",
		})[loc]
		entry.bucket = slot and ("armor:" .. slot) or "armor"
	elseif sub == "Bandage" or TextHas(name, "bandage") then
		entry.bucket = "bandage"
	elseif sub == "Scroll" or TextHas(name, "scroll of") then
		local effect = (name .. "\n" .. Tip()):lower()
		local keys, names = {}, {}
		for i = 1, #FOOD_STATS do
			if effect:find(FOOD_STATS[i].bit, 1, true) then
				keys[#keys + 1] = FOOD_STATS[i].bit
				names[#names + 1] = FOOD_STATS[i].name
			end
		end
		if effect:find("protection", 1, true) or effect:find("armor", 1, true) or effect:find("defense", 1, true) then
			entry.bucket = "scrolldef"
		elseif #keys > 0 then
			entry.bucket = "scroll:" .. table.concat(keys, "+")
			entry.scrollLabel = table.concat(names, ", ") .. " scr"
		elseif effect:find("damage", 1, true) or effect:find("cryoblast", 1, true) or effect:find("fireball", 1, true) or effect:find("frostbolt", 1, true) or effect:find("flame", 1, true) then
			entry.bucket = "scrolldmg"
		else
			entry.bucket = "scroll"
		end
	elseif sub == "Elixir" or sub == "Flask" or TextHas(name, "elixir") or TextHas(name, "flask") then
		entry.bucket = "elixir"
	elseif sub == "Item Enhancement" or TextHas(name, "sharpening") or TextHas(name, "weightstone") or TextHas(name, "weapon oil") or TextHas(name, "mana oil") then
		entry.bucket = "enhance"
	elseif sub == "Potion" and (TextHas(name, "mana") or (TextHas(Tip(), "mana") and not TextHas(Tip(), "health"))) or TextHas(name, "mana potion") then
		entry.bucket = "mana"
	elseif sub == "Food & Drink" or sub == "Food" or sub == "Meal" or typ == "Consumable" and (TextHas(Tip(), "food") or TextHas(Tip(), "eating") or TextHas(name, "bread") or TextHas(name, "drink") or TextHas(name, "water")) then
		if TextHas(name, "drink") or TextHas(name, "water") or TextHas(name, "juice") or TextHas(Tip(), "mana") and not TextHas(Tip(), "health") then
			entry.bucket = "drink"
		else
			entry.bucket, entry.foodLabel = FoodBucket(Tip(), name)
		end
	elseif TextHas(name, "healing") or TextHas(name, "healthstone") or (TextHas(Tip(), "Restores") and TextHas(Tip(), "health")) then
		entry.bucket = "healing"
	elseif sub == "Potion" then
		entry.bucket = "potion"
	elseif TextHas(name, "tent") or TextHas(name, "campfire") or TextHas(name, "torch") or TextHas(name, "bedroll") or TextHas(name, "flint and tinder") then
		entry.bucket = "camping"
	elseif sub == "Herb" then
		entry.bucket = "herb"
	elseif sub == "Metal & Stone" and TextHas(name, "bar") then
		entry.bucket = "bar"
	elseif sub == "Metal & Stone" or WordHas(name, "ore") or TextHas(name, "rough stone") or TextHas(name, "coarse stone") or TextHas(name, "heavy stone") or TextHas(name, "solid stone") or TextHas(name, "dense stone") then
		entry.bucket = "ore"
	elseif sub == "Cloth" and typ == "Trade Goods" then
		entry.bucket = "cloth"
	elseif sub == "Leather" and typ == "Trade Goods" then
		entry.bucket = "leather"
	elseif sub == "Enchanting" then
		entry.bucket = "enchanting"
	elseif sub == "Elemental" then
		entry.bucket = "elemental"
	elseif sub == "Cooking" or sub == "Meat" or TextHas(name, "egg") or TextHas(name, "hops") or TextHas(name, "okra") or TextHas(name, "snout") or TextHas(name, "intestines") or TextHas(name, "flask of oil") then
		entry.bucket = "cooking"
	elseif TextHas(name, "fish") or sub == "Fish" then
		entry.bucket = "fish"
	elseif typ == "Recipe" then
		entry.bucket = "recipe"
	elseif sub == "Gem" or info.classID == 3 or TextHas(name, "malachite") or TextHas(name, "pyrite") or TextHas(name, "tigerseye") or TextHas(name, "shadowgem") or TextHas(name, "moss agate") then
		entry.bucket = "gem"
	elseif TextHas(name, "copper tube") or TextHas(name, "copper bolt") or TextHas(name, "handful of copper bolts") or TextHas(name, "blasting powder") or TextHas(name, "rough blasting") or sub == "Explosives" or sub == "Devices" or sub == "Parts" then
		entry.bucket = "parts"
	elseif TextHas(name, "feather") or TextHas(name, "shiny bauble") or TextHas(name, "nightcrawlers") then
		entry.bucket = "fishingbait"
	elseif typ == "Trade Goods" or typ == "Tradeskill" then
		entry.bucket = "trade"
	elseif typ == "Container" then
		entry.bucket = "bag"
	elseif typ == "Projectile" or typ == "Quiver" then
		entry.bucket = "projectile"
	elseif typ == "Key" then
		entry.bucket = "key"
	elseif quality == 0 then
		entry.bucket = "junk"
	elseif typ == "Consumable" then
		entry.bucket = "consumable"
	else
		entry.bucket = "other"
	end
	return entry
end

local AssignQuests
local AssignProfessions
local AssignSpace

local function BankIndexes()
	local ids = {}
	if Enum and Enum.BagIndex then
		for i = 1, 12 do
			local id = Enum.BagIndex["CharacterBankTab_" .. i]
			if type(id) == "number" then ids[#ids + 1] = id end
		end
	end
	if #ids == 0 then
		ids[1] = BANK_CONTAINER or -1
		local bags = NUM_BANKBAGSLOTS or 7
		for i = 1, bags do
			ids[#ids + 1] = (NUM_BAG_SLOTS or 4) + i
		end
	end
	return ids
end

local function ScanIndex(bag, where)
	local slots = 0
	if C_Container and C_Container.GetContainerNumSlots then
		local ok, n = pcall(C_Container.GetContainerNumSlots, bag)
		if ok and type(n) == "number" then slots = n end
	end
	local found = 0
	for slot = 1, slots do
		local entry = SlotInfo(bag, slot)
		if entry then
			entry.where = where or "bag"
			scan[#scan + 1] = Classify(entry)
			found = found + 1
		end
	end
	return slots, found
end

local function AddCachedSlots(slots)
	if type(slots) ~= "table" then return 0 end
	local found = 0
	for i = 1, #slots do
		local slot = slots[i]
		if type(slot) == "table" then
			local itemID = Plain(slot.itemID)
			local link = Plain(slot.itemLink) or Plain(slot.hyperlink)
			if itemID or link then
				scan[#scan + 1] = Classify({
					itemID = itemID,
					link = link,
					count = Plain(slot.itemCount) or Plain(slot.stackCount) or 1,
					quality = Plain(slot.quality),
					bound = slot.isBound == true,
					hasLoot = slot.hasLoot == true,
					where = "bank",
				})
				found = found + 1
			end
		end
	end
	return found
end

local function ScanCachedBank()
	if not Syndicator or not Syndicator.API or not Syndicator.API.GetCurrentCharacter or not Syndicator.API.GetCharacter then return 0 end
	local okName, name = pcall(Syndicator.API.GetCurrentCharacter)
	if not okName or type(name) ~= "string" then return 0 end
	local okData, data = pcall(Syndicator.API.GetCharacter, name)
	if not okData or type(data) ~= "table" then return 0 end
	local found = 0
	if type(data.bankTabs) == "table" then
		for i = 1, #data.bankTabs do
			local tab = data.bankTabs[i]
			if type(tab) == "table" then found = found + AddCachedSlots(tab.slots) end
		end
	end
	if found == 0 and type(data.bank) == "table" then
		for i = 1, #data.bank do
			found = found + AddCachedSlots(data.bank[i])
		end
	end
	return found
end

local function ScanBags()
	scan = {}
	local last = NUM_BAG_SLOTS or 4
	for bag = 0, last do
		ScanIndex(bag, "bag")
	end
	if Enum and Enum.BagIndex and Enum.BagIndex.ReagentBag then
		ScanIndex(Enum.BagIndex.ReagentBag, "bag")
	end
	local bankSlots, bankItems = 0, 0
	local banks = BankIndexes()
	for i = 1, #banks do
		local slots, found = ScanIndex(banks[i], "bank")
		bankSlots = bankSlots + slots
		bankItems = bankItems + found
	end
	if bankItems == 0 then ScanCachedBank() end
	AssignQuests()
	AssignProfessions()
	AssignSpace()
	return scan
end

local function QuestLog()
	local quests = {}
	if C_QuestLog and C_QuestLog.GetNumQuestLogEntries and C_QuestLog.GetInfo then
		local ok, count = pcall(C_QuestLog.GetNumQuestLogEntries)
		count = ok and Plain(count) or 0
		if type(count) ~= "number" then count = 0 end
		for i = 1, count do
			local infoOk, info = pcall(C_QuestLog.GetInfo, i)
			if infoOk and type(info) == "table" and not Plain(info.isHeader) then
				local questID = Plain(info.questID)
				local title = Plain(info.title)
				if questID and type(title) == "string" and title ~= "" then
					quests[#quests + 1] = {
						id = questID,
						title = title,
						index = i,
						complete = Plain(info.isComplete) == true,
						region = quests.region,
					}
				end
			elseif infoOk and type(info) == "table" and Plain(info.isHeader) and type(Plain(info.title)) == "string" then
				quests.region = Plain(info.title)
			end
		end
		if #quests > 0 then return quests end
	end
	if not GetNumQuestLogEntries or not GetQuestLogTitle then return quests end
	local ok, count = pcall(GetNumQuestLogEntries)
	count = ok and Plain(count) or 0
	if type(count) ~= "number" then count = 0 end
	for i = 1, count do
		local titleOk, title, _, _, isHeader, _, complete, _, questID = pcall(GetQuestLogTitle, i)
		title = titleOk and Plain(title) or nil
		questID = Plain(questID)
		if type(title) == "string" and title ~= "" and Plain(isHeader) then
			quests.region = title
		elseif type(title) == "string" and title ~= "" and not Plain(isHeader) and questID then
			quests[#quests + 1] = {
				id = questID,
				title = title,
				index = i,
				complete = Plain(complete) == 1 or Plain(complete) == true,
				region = quests.region,
			}
		end
	end
	return quests
end

local function AddQuestItem(ids, names, itemID, text)
	itemID = tonumber(Plain(itemID))
	if itemID then ids[itemID] = true end
	text = Plain(text)
	if type(text) == "string" and text ~= "" then names[#names + 1] = text:lower() end
end

local function QuestNeeds(quest)
	local ids, names = {}, {}
	if GetQuestLogSpecialItemInfo and quest.index then
		local ok, link = pcall(GetQuestLogSpecialItemInfo, quest.index)
		link = ok and Plain(link) or nil
		if type(link) == "string" then AddQuestItem(ids, names, link:match("item:(%d+)"), nil) end
	end
	if C_QuestLog and C_QuestLog.GetQuestLogSpecialItemInfo then
		local ok, link = pcall(C_QuestLog.GetQuestLogSpecialItemInfo, quest.id)
		link = ok and Plain(link) or nil
		if type(link) == "string" then AddQuestItem(ids, names, link:match("item:(%d+)"), nil) end
	end
	if C_QuestLog and C_QuestLog.GetQuestObjectives then
		local ok, objs = pcall(C_QuestLog.GetQuestObjectives, quest.id)
		if ok and type(objs) == "table" then
			for i = 1, #objs do
				local obj = objs[i]
				if type(obj) == "table" then
					AddQuestItem(ids, names, obj.itemID or obj.itemId, obj.text)
				end
			end
		end
	end
	if GetNumQuestLeaderBoards and GetQuestLogLeaderBoard and quest.index then
		local ok, n = pcall(GetNumQuestLeaderBoards, quest.index)
		n = ok and Plain(n) or 0
		if type(n) ~= "number" then n = 0 end
		for i = 1, n do
			local lineOk, text = pcall(GetQuestLogLeaderBoard, i, quest.index)
			if lineOk then AddQuestItem(ids, names, nil, text) end
		end
	end
	return ids, names
end

local function QuestDone(questID)
	questID = tonumber(questID)
	if not questID then return false end
	local fn = (C_QuestLog and C_QuestLog.IsQuestFlaggedCompleted) or IsQuestFlaggedCompleted
	if type(fn) ~= "function" then return false end
	local ok, done = pcall(fn, questID)
	done = ok and Plain(done)
	return done == true or done == 1
end

local function StartQuestId(itemID)
	itemID = tonumber(itemID)
	if not itemID or not QuestieDB or type(QuestieDB.QueryItemSingle) ~= "function" then return nil end
	local ok, questID = pcall(QuestieDB.QueryItemSingle, itemID, "startQuest")
	questID = ok and tonumber(Plain(questID)) or nil
	if questID and questID > 0 then return questID end
end

local function QuestRegion(questID, fallback)
	if type(fallback) == "string" and fallback ~= "" then return fallback end
	questID = tonumber(questID)
	if questID and QuestieDB and type(QuestieDB.QueryQuestSingle) == "function" then
		local ok, zone = pcall(QuestieDB.QueryQuestSingle, questID, "zoneOrSort")
		zone = ok and tonumber(Plain(zone)) or nil
		if zone and zone > 0 and C_Map and C_Map.GetAreaInfo then
			local nameOk, name = pcall(C_Map.GetAreaInfo, zone)
			name = nameOk and Plain(name) or nil
			if type(name) == "string" and name ~= "" then return name end
		end
	end
	return "Quest"
end

local function ZoneBucket(region)
	local key = tostring(region or "Quest"):lower():gsub("[^%w]+", "_")
	return "questzone:" .. key, region or "Quest"
end

AssignQuests = function()
	local quests = QuestLog()
	local needs, inLog = {}, {}
	for i = 1, #quests do
		local ids, names = QuestNeeds(quests[i])
		needs[i] = { ids = ids, names = names }
		inLog[quests[i].id] = quests[i]
	end
	for s = 1, #scan do
		local entry = scan[s]
		local startID = StartQuestId(entry.itemID)
		if not entry.tip and (entry.bucket == "quest" or entry.bucket == "junk" or entry.bucket == "trade" or entry.bucket == "other" or entry.bucket == "consumable" or entry.bucket == "key") then
			entry.tip = TipText(entry.link, entry.itemID)
		end
		if TextHas(entry.tip, "Quest Item") and entry.bucket ~= "quest" and entry.bucket ~= "queststart" and entry.bucket ~= "questdone" then
			entry.bucket = "quest"
		end
		local begins = TextHas(entry.tip, "begins a quest") or TextHas(entry.tip, "starts a quest")
		if startID or begins then
			if startID and QuestDone(startID) and not inLog[startID] then
				entry.bucket = "questdone"
			else
				entry.bucket = "queststart"
			end
		else
			local matched
			local itemName = type(entry.name) == "string" and entry.name:lower() or ""
			for i = 1, #quests do
				local hit = entry.itemID and needs[i].ids[entry.itemID]
				if not hit and itemName ~= "" and entry.bucket == "quest" then
					for n = 1, #needs[i].names do
						if needs[i].names[n]:find(itemName, 1, true) then
							hit = true
							break
						end
					end
				end
				if hit then
					matched = quests[i]
					break
				end
			end
			if not matched and itemName ~= "" then
				for i = 1, #quests do
					local title = type(quests[i].title) == "string" and quests[i].title:lower() or ""
					if title ~= "" and (title:find(itemName, 1, true) or itemName:find(title, 1, true)) then
						matched = quests[i]
						break
					end
				end
			end
			if matched then
				local bucket, region = ZoneBucket(QuestRegion(matched.id, matched.region))
				entry.bucket = bucket
				entry.questRegion = region
				entry.questActive = true
			elseif entry.bucket == "quest" then
				local region = QuestRegion(nil, nil)
				if entry.itemID and QuestieDB and type(QuestieDB.QueryItemSingle) == "function" then
					local ok, zone = pcall(QuestieDB.QueryItemSingle, entry.itemID, "zoneOrSort")
					zone = ok and tonumber(Plain(zone)) or nil
					if zone and zone > 0 and C_Map and C_Map.GetAreaInfo then
						local nameOk, zoneName = pcall(C_Map.GetAreaInfo, zone)
						zoneName = nameOk and Plain(zoneName) or nil
						if type(zoneName) == "string" and zoneName ~= "" then region = zoneName end
					end
				end
				if region and region ~= "Quest" then
					local bucket, label = ZoneBucket(region)
					entry.bucket = bucket
					entry.questRegion = label
				else
					entry.bucket = "quest"
				end
			end
		end
		if entry.bucket ~= "queststart" and entry.bucket ~= "questdone" and not entry.questActive then
			if not entry.tip then entry.tip = TipText(entry.link, entry.itemID) end
			local tip = entry.tip or ""
			local name = entry.name or ""
			if TextHas(tip, "reputation") or TextHas(name, "scourgestone") or TextHas(tip, "Argent Dawn") or TextHas(tip, "Timbermaw") or TextHas(tip, "Cenarion") or TextHas(tip, "Thorium Brotherhood") or TextHas(tip, "Hydraxian") or TextHas(tip, "Zandalar") then
				entry.bucket = "reputation"
			end
		end
	end
end

local PROF_FOR = {
	herb = { "Alchemy", "Herbalism" },
	ore = { "Mining", "Blacksmithing", "Engineering" },
	bar = { "Blacksmithing", "Engineering" },
	cloth = { "Tailoring", "First Aid" },
	leather = { "Leatherworking" },
	enchanting = { "Enchanting" },
	elemental = { "Alchemy", "Enchanting" },
	cooking = { "Cooking" },
	fish = { "Cooking", "Fishing" },
	gem = { "Mining", "Blacksmithing", "Engineering" },
	parts = { "Engineering", "Blacksmithing" },
	fishingbait = { "Fishing", "Cooking" },
}

local PROF_NAME = {
	Alchemy = true, Blacksmithing = true, Enchanting = true, Engineering = true,
	Herbalism = true, Leatherworking = true, Mining = true, Tailoring = true,
	Cooking = true, ["First Aid"] = true, Fishing = true, Skinning = true,
}

function KnownProfessions()
	local known = {}
	if C_SkillInfo and C_SkillInfo.GetNumSkillLines and C_SkillInfo.GetSkillLineInfo then
		local ok, count = pcall(C_SkillInfo.GetNumSkillLines)
		count = ok and Plain(count) or 0
		if type(count) == "number" then
			for i = 1, count do
				local infoOk, info = pcall(C_SkillInfo.GetSkillLineInfo, i)
				local name = infoOk and type(info) == "table" and Plain(info.name) or nil
				local rank = Plain(info.skillRank)
				if PROF_NAME[name] and not Plain(info.isHeader) and (rank == nil or rank > 0) then
					known[name] = true
				end
			end
		end
	end
	if GetNumSkillLines and GetSkillLineInfo then
		for i = 1, GetNumSkillLines() do
			local name, header, _, rank = GetSkillLineInfo(i)
			name = Plain(name)
			local plainRank = Plain(rank)
			if PROF_NAME[name] and not header and (plainRank == nil or plainRank > 0) then
				known[name] = true
			end
		end
	end
	return known
end

local function PickProfession(list, known)
	if not list then return nil end
	for i = 1, #list do
		if known[list[i]] then return list[i] end
	end
	return list[1]
end

AssignProfessions = function()
	local known = KnownProfessions()
	for i = 1, #scan do
		local entry = scan[i]
		local choices = PROF_FOR[entry.bucket or ""]
		if entry.bucket == "tool" and entry.profession then
			choices = { entry.profession }
		elseif not choices and entry.bucket == "recipe" and entry.info and PROF_NAME[entry.info.subType] then
			choices = { entry.info.subType }
		end
		local prof = PickProfession(choices, known)
		if prof then
			entry.bucket = "prof:" .. prof
			entry.profession = prof
		end
	end
end

local CATEGORY = {
	healing = { key = "bo_healing", name = "Healing", search = "healing potion|healthstone", priority = 4, section = "Use" },
	mana = { key = "bo_mana", name = "Mana", search = "mana potion", priority = 4, section = "Use" },
	potion = { key = "bo_potion", name = "Potions", search = "", priority = 3, section = "Use" },
	bandage = { key = "bo_bandage", name = "Bandages", search = "bandage", priority = 4, section = "Use" },
	scrolldef = { key = "bo_scroll_def", name = "Defense scrolls", search = "", priority = 4, section = "Use" },
	scrolldmg = { key = "bo_scroll_dmg", name = "Damage scrolls", search = "", priority = 4, section = "Use" },
	scroll = { key = "bo_scroll", name = "Other scrolls", search = "", priority = 3, section = "Use" },
	elixir = { key = "bo_elixir", name = "Elixirs", search = "elixir|flask", priority = 4, section = "Use" },
	enhance = { key = "bo_enhance", name = "Weapon buffs", search = "sharpening|weightstone|oil", priority = 4, section = "Use" },
	food = { key = "bo_food", name = "Food", search = "#food", priority = 3, section = "Use" },
	drink = { key = "bo_drink", name = "Drink", search = "drink|water", priority = 3, section = "Use" },
	camping = { key = "bo_camping", name = "Camping", search = "tent|campfire|torch|bedroll", priority = 3, section = "Use" },
	queststart = { key = "bo_quest_start", name = "Starts a quest", search = "", priority = 7, section = "Quests" },
	quest = { key = "bo_quest", name = "Quest", search = "#quest", priority = 4, section = "Quests" },
	questdone = { key = "bo_quest_done", name = "Done", search = "", priority = 5, section = "Quests" },
	reputation = { key = "bo_reputation", name = "Reputation", search = "", priority = 6, section = "Reputation" },
	trinket = { key = "bo_trinket", name = "Trinkets", search = "trinket", priority = 3, section = "Equipment" },
}

local SECTION_ORDER = { "Quests", "Reputation", "Use", "Equipment", "Crafting", "Space" }

local DEFAULT_IN = {
	hearth = "default_hearthstone",
	weapon = "default_weapon",
	armor = "default_armor",
	recipe = "default_recipe",
	trade = "default_tradegoods",
	consumable = "default_consumable",
	bag = "default_container",
	projectile = "default_projectile",
	key = "default_key",
	junk = "default_junk",
	other = "default_other",
}

local SPACE = {
	["space:bank"] = { key = "bo_space_bank", name = "Bank", priority = 12 },
	["space:mail"] = { key = "bo_space_mail", name = "Mail", priority = 12 },
	["space:sell"] = { key = "bo_space_sell", name = "Sell", priority = 12 },
	["space:auction"] = { key = "bo_space_auction", name = "Auction", priority = 12 },
	["space:disenchant"] = { key = "bo_space_disenchant", name = "Disenchant", priority = 12 },
	["space:open"] = { key = "bo_space_open", name = "Open", priority = 12 },
	["space:destroy"] = { key = "bo_space_destroy", name = "Destroy", priority = 12 },
}

local CLASS_STAT = {
	PRIEST = { intellect = true, spirit = true, stamina = true },
	MAGE = { intellect = true, spirit = true, stamina = true },
	WARLOCK = { intellect = true, spirit = true, stamina = true },
	WARRIOR = { strength = true, stamina = true },
	PALADIN = { strength = true, intellect = true, stamina = true, spirit = true },
	HUNTER = { agility = true, stamina = true, intellect = true },
	ROGUE = { agility = true, stamina = true },
	DRUID = { agility = true, strength = true, intellect = true, spirit = true, stamina = true },
	SHAMAN = { agility = true, intellect = true, strength = true, stamina = true, spirit = true },
}

local CLASS_WEAPON = {
	PRIEST = { Daggers = true, ["One-Handed Maces"] = true, Staves = true, Wands = true },
	MAGE = { Daggers = true, ["One-Handed Swords"] = true, Staves = true, Wands = true },
	WARLOCK = { Daggers = true, ["One-Handed Swords"] = true, Staves = true, Wands = true },
	WARRIOR = { Daggers = true, ["One-Handed Axes"] = true, ["Two-Handed Axes"] = true, ["One-Handed Maces"] = true, ["Two-Handed Maces"] = true, ["One-Handed Swords"] = true, ["Two-Handed Swords"] = true, Polearms = true, Staves = true, ["Fist Weapons"] = true, Guns = true, Bows = true, Crossbows = true, Thrown = true },
	PALADIN = { ["One-Handed Axes"] = true, ["Two-Handed Axes"] = true, ["One-Handed Maces"] = true, ["Two-Handed Maces"] = true, ["One-Handed Swords"] = true, ["Two-Handed Swords"] = true, Polearms = true },
	HUNTER = { Daggers = true, ["One-Handed Axes"] = true, ["Two-Handed Axes"] = true, ["One-Handed Swords"] = true, ["Two-Handed Swords"] = true, Polearms = true, Staves = true, ["Fist Weapons"] = true, Guns = true, Bows = true, Crossbows = true },
	ROGUE = { Daggers = true, ["One-Handed Maces"] = true, ["One-Handed Swords"] = true, ["Fist Weapons"] = true, Guns = true, Bows = true, Crossbows = true, Thrown = true },
	DRUID = { Daggers = true, ["One-Handed Maces"] = true, ["Two-Handed Maces"] = true, Staves = true, ["Fist Weapons"] = true, Polearms = true },
	SHAMAN = { Daggers = true, ["One-Handed Axes"] = true, ["Two-Handed Axes"] = true, ["One-Handed Maces"] = true, ["Two-Handed Maces"] = true, Staves = true, ["Fist Weapons"] = true },
}

local CLASS_REAGENT = {
	PRIEST = { ["light feather"] = 10, ["holy candle"] = 5, ["sacred candle"] = 5 },
	MAGE = { ["arcane powder"] = 5, ["rune of teleportation"] = 5, ["rune of portals"] = 2 },
	WARLOCK = { ["soul shard"] = 5 },
	DRUID = { ["wild berries"] = 5, ["wild thornroot"] = 5, ["maple seed"] = 2, ["stranglethorn seed"] = 2, ["ashwood seed"] = 2, ["hornbeam seed"] = 2, ["ironwood seed"] = 2 },
	SHAMAN = { ["ankh"] = 2 },
	PALADIN = { ["symbol of kings"] = 2, ["symbol of divinity"] = 2 },
}

local function PlayerClass()
	local _, classFile = UnitClass("player")
	return Plain(classFile) or "PRIEST"
end

local function PlayerLevel()
	return Plain(UnitLevel("player")) or 1
end

local function Bound(entry)
	if entry.bound then return true end
	local bind = entry.info and entry.info.bindType
	return bind == 1 or bind == 4
end

local function TipHasClass(tip, classFile)
	if type(tip) ~= "string" or type(classFile) ~= "string" then return nil end
	local line = tip:match("[Cc]lasses:%s*([^\n]+)")
	if not line then return nil end
	local want = classFile:sub(1, 1) .. classFile:sub(2):lower()
	if classFile == "PRIEST" then want = "Priest" end
	return line:find(want, 1, true) ~= nil
end

local function ArmorFits(classFile, level, sub)
	if type(sub) ~= "string" or sub == "" or sub == "Miscellaneous" or sub == "Shields" then
		if sub == "Shields" then
			return classFile == "WARRIOR" or classFile == "PALADIN" or classFile == "SHAMAN"
		end
		return true
	end
	if classFile == "PRIEST" or classFile == "MAGE" or classFile == "WARLOCK" then
		return sub == "Cloth"
	end
	if classFile == "ROGUE" or classFile == "DRUID" then
		return sub == "Cloth" or sub == "Leather"
	end
	if classFile == "HUNTER" or classFile == "SHAMAN" then
		if level >= 40 then return sub == "Cloth" or sub == "Leather" or sub == "Mail" end
		return sub == "Cloth" or sub == "Leather"
	end
	if classFile == "WARRIOR" or classFile == "PALADIN" then
		if level >= 40 then return sub == "Cloth" or sub == "Leather" or sub == "Mail" or sub == "Plate" end
		return sub == "Cloth" or sub == "Leather" or sub == "Mail"
	end
	return true
end

local function ClassCanUse(classFile, level, entry)
	local info = entry.info
	if not info then return false end
	local tip = entry.tip
	local listed = TipHasClass(tip, classFile)
	if listed == false then return false end
	local minLevel = info.minLevel or 0
	if minLevel > level then return false end
	local typ = info.itemType or ""
	if typ == "Armor" then
		return ArmorFits(classFile, level, info.subType)
	end
	if typ == "Weapon" then
		local allowed = CLASS_WEAPON[classFile]
		if allowed and info.subType and allowed[info.subType] == nil then return false end
		return true
	end
	return true
end

local function StatsOn(entry)
	local text = ((entry.name or "") .. "\n" .. (entry.tip or "")):lower()
	local found = {}
	for i = 1, #FOOD_STATS do
		if text:find(FOOD_STATS[i].bit, 1, true) then found[FOOD_STATS[i].bit] = true end
	end
	return found
end

local function ClassWantsStats(classFile, stats)
	local want = CLASS_STAT[classFile] or CLASS_STAT.PRIEST
	local any = false
	for bit in pairs(stats) do
		any = true
		if want[bit] then return true end
	end
	return not any
end

local function AltWhoCanUse(entry)
	if not Syndicator or not Syndicator.API or not Syndicator.API.GetAllCharacters or not Syndicator.API.GetCharacter then return nil end
	local okList, list = pcall(Syndicator.API.GetAllCharacters)
	if not okList or type(list) ~= "table" then return nil end
	local me = UnitName("player")
	local best, bestLevel
	for i = 1, #list do
		local full = list[i]
		local okData, data = pcall(Syndicator.API.GetCharacter, full)
		if okData and type(data) == "table" and type(data.details) == "table" then
			local name = data.details.character
			local classFile = data.details.className
			if type(name) == "string" and name ~= me and type(classFile) == "string" then
				local level = 1
				local bags = data.bags
				if type(bags) == "table" then
					for b = 1, #bags do
						local slots = bags[b]
						if type(slots) == "table" then
							for s = 1, #slots do
								local link = slots[s] and slots[s].itemLink
								local parsed = type(link) == "string" and tonumber(link:match("item:%d+:%d*:%d*:%d*:%d*:%d*:%d*:%d*:(%d+):"))
								if parsed then level = parsed break end
							end
						end
						if level > 1 then break end
					end
				end
				if ClassCanUse(classFile, math.max(level, entry.info and entry.info.minLevel or 1), entry) then
					if not bestLevel or level < bestLevel then
						best, bestLevel = name, level
					end
				end
			end
		end
	end
	return best
end

local function AltWhoWantsStats(stats)
	if not Syndicator or not Syndicator.API or not Syndicator.API.GetAllCharacters or not Syndicator.API.GetCharacter then return nil end
	local okList, list = pcall(Syndicator.API.GetAllCharacters)
	if not okList or type(list) ~= "table" then return nil end
	local me = UnitName("player")
	for i = 1, #list do
		local okData, data = pcall(Syndicator.API.GetCharacter, list[i])
		if okData and type(data) == "table" and type(data.details) == "table" then
			local name = data.details.character
			local classFile = data.details.className
			if type(name) == "string" and name ~= me and ClassWantsStats(classFile, stats) then
				return name
			end
		end
	end
end

local function MarkSpace(entry, action, why)
	entry.keepBucket = entry.bucket
	entry.bucket = "space:" .. action
	entry.spaceWhy = why
end

AssignSpace = function()
	local classFile = PlayerClass()
	local level = PlayerLevel()
	local known = KnownProfessions()
	local drinkIDs, manaIDs = {}, {}
	for i = 1, #scan do
		local entry = scan[i]
		if entry.where == "bag" and entry.itemID then
			if entry.bucket == "drink" then drinkIDs[entry.itemID] = (drinkIDs[entry.itemID] or 0) + (entry.count or 1) end
			if entry.bucket == "mana" then manaIDs[entry.itemID] = entry.info and entry.info.minLevel or 0 end
		end
	end
	local drinkKeep, manaKeep
	local drinkBest, manaBest = -1, -1
	for id, count in pairs(drinkIDs) do
		if count > drinkBest then drinkKeep, drinkBest = id, count end
	end
	for id, minLevel in pairs(manaIDs) do
		if minLevel > manaBest then manaKeep, manaBest = id, minLevel end
	end

	for i = 1, #scan do
		local entry = scan[i]
		if entry.where == "bag" and entry.bucket ~= "loading" and entry.bucket ~= "hearth" then
			local info = entry.info or {}
			local name = entry.name or ""
			local bucket = entry.bucket or "other"
			local quality = entry.quality or info.quality or 1
			local bound = Bound(entry)
			local minLevel = info.minLevel or 0
			local gear = info.itemType == "Armor" or info.itemType == "Weapon"
			local needsTip = gear or bucket == "food" or bucket == "junk" or bucket == "other" or bucket == "trade" or bucket == "key" or (type(bucket) == "string" and (bucket:sub(1, 5) == "food:" or bucket:sub(1, 7) == "scroll:" or bucket:sub(1, 5) == "quest" or bucket:sub(1, 10) == "questzone:"))
			if needsTip and not entry.tip then entry.tip = TipText(entry.link, entry.itemID) end
			local questish = bucket == "quest" or bucket == "queststart" or bucket == "questdone" or bucket == "reputation" or bucket == "key" or TextHas(entry.tip, "Quest Item") or (type(bucket) == "string" and bucket:sub(1, 10) == "questzone:")
			local upgrade = false
			if gear and entry.link and type(GearBetterIsUpgrade) == "function" then
				local ok, yes = pcall(GearBetterIsUpgrade, entry.link)
				upgrade = ok and yes == true
			end

			if questish then
				-- Keep quest, reputation, and key items in their own groups.
			elseif entry.hasLoot or TextHas(name, "crate") or TextHas(name, "clam") and not TextHas(name, "meat") and not TextHas(name, "chowder") and not TextHas(name, "surprise") then
				MarkSpace(entry, "open", "Open this to free the slot")
			elseif quality == 0 and (info.sell or 0) >= 0 then
				MarkSpace(entry, "sell", "Gray item")
			elseif gear and upgrade then
				-- Keep an upgrade in the bags.
			elseif gear and not ClassCanUse(classFile, level, entry) then
				local alt = not bound and AltWhoCanUse(entry) or nil
				if alt then
					MarkSpace(entry, "mail", "Mail to " .. alt)
				elseif not bound and quality >= 2 then
					MarkSpace(entry, "auction", "This class cannot use it")
				elseif bound and quality >= 2 and known.Enchanting then
					MarkSpace(entry, "disenchant", "Bound gear this class cannot use")
				elseif bound then
					MarkSpace(entry, "bank", "Bound gear for another spec or later")
				else
					MarkSpace(entry, "sell", "This class cannot use it")
				end
			elseif gear and minLevel > 0 and minLevel + 8 < level and not upgrade then
				local alt = not bound and AltWhoCanUse(entry) or nil
				if alt then
					MarkSpace(entry, "mail", "Mail to " .. alt)
				elseif bound and quality >= 2 and known.Enchanting then
					MarkSpace(entry, "disenchant", "Below this level")
				elseif not bound and quality >= 2 then
					MarkSpace(entry, "auction", "Below this level")
				else
					MarkSpace(entry, "bank", "Spare gear")
				end
			elseif gear and not upgrade then
				if bound then
					MarkSpace(entry, "bank", "Spare gear")
				elseif quality >= 2 then
					local alt = AltWhoCanUse(entry)
					if alt then MarkSpace(entry, "mail", "Mail to " .. alt) else MarkSpace(entry, "auction", "Spare gear") end
				else
					MarkSpace(entry, "bank", "Spare gear")
				end
			elseif bucket == "drink" and drinkKeep and entry.itemID ~= drinkKeep then
				MarkSpace(entry, "bank", "Extra drink")
			elseif bucket == "mana" and manaKeep and entry.itemID ~= manaKeep then
				if minLevel + 10 < level and not bound then
					local alt = AltWhoCanUse(entry)
					MarkSpace(entry, alt and "mail" or "bank", alt and ("Mail to " .. alt) or "Lower rank mana")
				else
					MarkSpace(entry, "bank", "Extra mana potion")
				end
			elseif bucket == "food" or (type(bucket) == "string" and bucket:sub(1, 5) == "food:") or (type(bucket) == "string" and bucket:sub(1, 7) == "scroll:") then
				local stats = StatsOn(entry)
				if not ClassWantsStats(classFile, stats) then
					local alt = not bound and AltWhoWantsStats(stats) or nil
					if alt then
						MarkSpace(entry, "mail", "Mail to " .. alt)
					else
						MarkSpace(entry, "bank", "Not a stat this class uses")
					end
				end
			elseif type(bucket) == "string" and bucket:sub(1, 5) == "prof:" then
				local prof = entry.profession or bucket:sub(6)
				local reagent = CLASS_REAGENT[classFile] and CLASS_REAGENT[classFile][name:lower()]
				if entry.tool or TextHas(name, "runed") and TextHas(name, "rod") then
					-- Keep the profession tool.
				elseif reagent then
					if (entry.count or 1) > reagent then
						MarkSpace(entry, "bank", "Extra class reagent")
					end
				elseif bound then
					MarkSpace(entry, "bank", "Bound material")
				end
			elseif bucket == "recipe" then
				local prof = info.subType
				if prof and known[prof] then
					MarkSpace(entry, "bank", "Recipe for " .. prof)
				elseif not bound then
					MarkSpace(entry, "mail", "Recipe for another character")
				else
					MarkSpace(entry, "bank", "Recipe")
				end
			elseif bucket == "trade" or bucket == "other" then
				if not bound and (info.sell or 0) >= 0 and quality >= 1 then
					MarkSpace(entry, quality >= 2 and "auction" or "bank", "Not used by this character")
				end
			end

		end
	end
end

local function BuildPlan()
	ScanBags()
	local present = {}
	local items = {}
	for i = 1, #scan do
		local entry = scan[i]
		local bucket = entry.bucket or "other"
		present[bucket] = true
		items[bucket] = items[bucket] or {}
		items[bucket][#items[bucket] + 1] = entry
	end
	plan = { sections = {}, present = present, items = items }
	for s = 1, #SECTION_ORDER do
		local sectionName = SECTION_ORDER[s]
		local cats = {}
		for bucket, spec in pairs(CATEGORY) do
			if spec.section == sectionName and present[bucket] then
				cats[#cats + 1] = spec
			end
		end
		if sectionName == "Space" then
			cats = {}
			local spaceOrder = { "space:open", "space:sell", "space:destroy", "space:disenchant", "space:mail", "space:auction", "space:bank" }
			for i = 1, #spaceOrder do
				local bucket = spaceOrder[i]
				if present[bucket] then
					local spec = SPACE[bucket]
					cats[#cats + 1] = { key = spec.key, name = spec.name, search = "", priority = spec.priority, bucket = bucket }
				end
			end
		elseif sectionName == "Use" then
			local foods = {}
			for bucket in pairs(present) do
				if type(bucket) == "string" and bucket:sub(1, 5) == "food:" then
					foods[#foods + 1] = bucket
				end
			end
			table.sort(foods)
			for i = 1, #foods do
				local bucket = foods[i]
				local label = (items[bucket] and items[bucket][1] and items[bucket][1].foodLabel) or "Food"
				cats[#cats + 1] = {
					key = "bo_" .. bucket:gsub("[^%w]+", "_"),
					name = label,
					search = "",
					priority = 3,
					bucket = bucket,
				}
			end
			local scrolls = {}
			for bucket in pairs(present) do
				if type(bucket) == "string" and bucket:sub(1, 7) == "scroll:" then
					scrolls[#scrolls + 1] = bucket
				end
			end
			table.sort(scrolls)
			for i = 1, #scrolls do
				local bucket = scrolls[i]
				local label = (items[bucket] and items[bucket][1] and items[bucket][1].scrollLabel) or "scr"
				cats[#cats + 1] = {
					key = "bo_" .. bucket:gsub("[^%w]+", "_"),
					name = label,
					search = "",
					priority = 4,
					bucket = bucket,
				}
			end
		end
		if sectionName ~= "Space" then
			table.sort(cats, function(a, b) return a.name < b.name end)
		end
		if sectionName == "Equipment" then
			local gear = {
				weapon = "One-hand",
				weapon2h = "Two-hand",
				weaponranged = "Ranged",
				armor = "Armor",
			}
			local slots = {
				["armor:head"] = "Head",
				["armor:shoulder"] = "Shoulder",
				["armor:chest"] = "Chest",
				["armor:wrist"] = "Wrist",
				["armor:hands"] = "Hands",
				["armor:waist"] = "Waist",
				["armor:legs"] = "Legs",
				["armor:feet"] = "Feet",
				["armor:cloak"] = "Cloak",
				["armor:shield"] = "Shield",
				["armor:offhand"] = "Off-hand",
				["armor:shirt"] = "Shirt",
				["armor:tabard"] = "Tabard",
				["armor:neck"] = "Neck",
				["armor:finger"] = "Ring",
			}
			for bucket, label in pairs(gear) do
				if present[bucket] then
					cats[#cats + 1] = { key = "bo_" .. bucket, name = label, search = "", priority = 3, bucket = bucket }
				end
			end
			for bucket, label in pairs(slots) do
				if present[bucket] then
					cats[#cats + 1] = { key = "bo_" .. bucket:gsub(":", "_"), name = label, search = "", priority = 3, bucket = bucket }
				end
			end
			table.sort(cats, function(a, b) return a.name < b.name end)
		elseif sectionName == "Crafting" then
			cats = {}
			local known = KnownProfessions()
			local profs = {}
			for bucket in pairs(present) do
				if type(bucket) == "string" and bucket:sub(1, 5) == "prof:" then
					profs[#profs + 1] = bucket
				end
			end
			table.sort(profs, function(a, b)
				local an, bn = a:sub(6), b:sub(6)
				local ak, bk = known[an] and 1 or 0, known[bn] and 1 or 0
				if ak ~= bk then return ak > bk end
				return an < bn
			end)
			for i = 1, #profs do
				local name = profs[i]:sub(6)
				cats[#cats + 1] = {
					key = "bo_prof_" .. name:lower():gsub("[^%w]+", "_"),
					name = name,
					search = "",
					priority = known[name] and 8 or 2,
					bucket = profs[i],
				}
			end
			if present.recipe then cats[#cats + 1] = { key = "bo_recipe", name = "Recipe", search = "", priority = 2, bucket = "recipe" } end
			if present.trade then cats[#cats + 1] = { key = "bo_trade", name = "Trade Goods", search = "", priority = 2, bucket = "trade" } end
		elseif sectionName == "Quests" then
			cats = {}
			if present.queststart then cats[#cats + 1] = CATEGORY.queststart end
			local regions = {}
			for bucket in pairs(present) do
				if type(bucket) == "string" and bucket:sub(1, 10) == "questzone:" then
					regions[#regions + 1] = bucket
				end
			end
			table.sort(regions, function(a, b)
				local left = (items[a] and items[a][1] and items[a][1].questRegion) or a
				local right = (items[b] and items[b][1] and items[b][1].questRegion) or b
				return left < right
			end)
			for i = 1, #regions do
				local bucket = regions[i]
				local region = items[bucket][1].questRegion or "Quest"
				cats[#cats + 1] = {
					key = "bo_" .. bucket:gsub(":", "_"),
					name = region,
					search = "",
					priority = 6,
					bucket = bucket,
				}
			end
			if present.quest then cats[#cats + 1] = CATEGORY.quest end
			if present.questdone then cats[#cats + 1] = CATEGORY.questdone end
		end
		if #cats > 0 then
			for c = 1, #cats do
				cats[c].name = ShortTitle(cats[c].name)
			end
			plan.sections[#plan.sections + 1] = { name = ShortTitle(sectionName), cats = cats }
		end
	end
	return plan
end

local function FeedText()
	if #scan == 0 then return "Bags are empty." end
	local lines = {}
	for s = 1, #plan.sections do
		local section = plan.sections[s]
		if #lines > 0 then lines[#lines + 1] = "" end
		lines[#lines + 1] = section.name
		for c = 1, #section.cats do
			local cat = section.cats[c]
			lines[#lines + 1] = "  " .. cat.name
			local bucket = cat.bucket
			if not bucket then
				for key, spec in pairs(CATEGORY) do
					if spec.key == cat.key then bucket = key end
				end
			end
			if cat.key == "default_weapon" then bucket = "weapon" end
			if cat.key == "default_armor" then bucket = "armor" end
			if cat.key == "default_recipe" then bucket = "recipe" end
			if cat.key == "default_tradegoods" then bucket = "trade" end
			local rows = bucket and plan.items[bucket] or {}
			table.sort(rows, function(a, b) return (a.name or "") < (b.name or "") end)
			for i = 1, #rows do
				local entry = rows[i]
				local count = entry.count and entry.count > 1 and ("  x" .. entry.count) or ""
				local why = entry.spaceWhy and ("  ·  " .. entry.spaceWhy) or ""
				lines[#lines + 1] = "    " .. entry.name .. count .. why
			end
		end
	end
	local tail = {
		{ "hearth", "Hearthstone" },
		{ "bag", "Bag" },
		{ "projectile", "Projectile" },
		{ "key", "Key" },
		{ "consumable", "Consumable" },
		{ "junk", "Junk" },
		{ "other", "Other" },
		{ "loading", "Loading" },
	}
	for i = 1, #tail do
		local rows = plan.items[tail[i][1]]
		if rows and #rows > 0 then
			lines[#lines + 1] = ""
			lines[#lines + 1] = tail[i][2]
			for r = 1, #rows do
				lines[#lines + 1] = "  " .. rows[r].name
			end
		end
	end
	return table.concat(lines, "\n")
end

local function Signature()
	local bits = { "titles:6" }
	for s = 1, #plan.sections do
		bits[#bits + 1] = plan.sections[s].name
		for c = 1, #plan.sections[s].cats do
			bits[#bits + 1] = plan.sections[s].cats[c].key
		end
	end
	for i = 1, #scan do
		local entry = scan[i]
		bits[#bits + 1] = tostring(entry.itemID) .. ":" .. tostring(entry.bucket)
	end
	table.sort(bits)
	return table.concat(bits, "|")
end

local function Backup(profile)
	if db.backup then return end
	db.backup = {
		custom_categories = Copy(profile.custom_categories),
		category_sections = Copy(profile.category_sections),
		category_display_order = Copy(profile.category_display_order),
		category_modifications = Copy(profile.category_modifications),
		category_hidden = Copy(profile.category_hidden),
	}
end

local function RefreshBags()
	if Baganator and Baganator.API then
		if Baganator.API.RequestLayoutUpdate then pcall(Baganator.API.RequestLayoutUpdate) end
	end
end

local function Apply()
	local profile = Profile()
	if not profile then
		Print("Baganator is not loaded")
		return
	end
	EnsureDB()
	BuildPlan()
	Backup(profile)
	local custom, sections, mods, order = {}, {}, {}, {}
	local sectionId = {}
	for s = 1, #plan.sections do
		local id = "bo" .. s
		sectionId[plan.sections[s].name] = id
		sections[id] = { name = plan.sections[s].name }
	end
	local function Place(bucket, key, title)
		if not plan.present[bucket] then return end
		order[#order + 1] = key
		custom[key] = { name = ShortTitle(title), search = "" }
		mods[key] = { priority = 3, addedItems = {} }
		local rows = plan.items[bucket] or {}
		for i = 1, #rows do
			if rows[i].itemID then
				mods[key].addedItems["i:" .. tostring(rows[i].itemID)] = true
			end
		end
	end
	Place("hearth", "bo_hearth", "Hearthstone")
	for s = 1, #plan.sections do
		local section = plan.sections[s]
		order[#order + 1] = "_" .. sectionId[section.name]
		for c = 1, #section.cats do
			local cat = section.cats[c]
			order[#order + 1] = cat.key
			if not cat.builtin then
				custom[cat.key] = { name = cat.name, search = cat.search or "" }
				mods[cat.key] = { priority = cat.priority or 3, addedItems = {} }
				cat.modKey = cat.key
			end
		end
		order[#order + 1] = "__end"
	end
	Place("consumable", "bo_consumable", "Consumable")
	Place("bag", "bo_bag", "Bag")
	Place("projectile", "bo_projectile", "Projectile")
	Place("key", "bo_key", "Key")
	Place("junk", "bo_junk", "Junk")
	Place("other", "bo_other", "Other")
	local fallback = {
		"default_quest",
		"default_armor",
		"default_weapon",
		"default_tradegoods",
		"default_consumable",
		"default_container",
		"default_junk",
		"default_other",
	}
	for i = 1, #fallback do
		order[#order + 1] = fallback[i]
	end
	order[#order + 1] = "default_special_empty"

	for s = 1, #plan.sections do
		for c = 1, #plan.sections[s].cats do
			local cat = plan.sections[s].cats[c]
			local bucket = cat.bucket
			if not bucket then
				for key, spec in pairs(CATEGORY) do
					if spec.key == cat.key then bucket = key end
				end
			end
			local rows = bucket and plan.items[bucket] or {}
			if mods[cat.key] then
				for i = 1, #rows do
					if rows[i].itemID then
						mods[cat.key].addedItems["i:" .. tostring(rows[i].itemID)] = true
					end
				end
			end
		end
	end

	applying = true
	profile.custom_categories = custom
	profile.category_sections = sections
	profile.category_display_order = order
	profile.category_modifications = mods
	profile.category_hidden = {}
	db.applied = Signature()
	RefreshBags()
	applying = false
	if frame and frame.Refresh then frame:Refresh() end
	Print("built " .. tostring(#plan.sections) .. " sections, space first")
end

local function Restore()
	local profile = Profile()
	if not profile or not db or not db.backup then
		Print("no saved category layout")
		return
	end
	applying = true
	profile.custom_categories = Copy(db.backup.custom_categories) or {}
	profile.category_sections = Copy(db.backup.category_sections) or {}
	profile.category_display_order = Copy(db.backup.category_display_order) or {}
	profile.category_modifications = Copy(db.backup.category_modifications) or {}
	profile.category_hidden = Copy(db.backup.category_hidden) or {}
	db.applied = nil
	db.auto = false
	RefreshBags()
	applying = false
	Print("restored the previous categories")
end

local function BagKey()
	local bits = {}
	local last = NUM_BAG_SLOTS or 4
	for bag = 0, last do
		local slots = 0
		if C_Container and C_Container.GetContainerNumSlots then
			local ok, n = pcall(C_Container.GetContainerNumSlots, bag)
			if ok and type(n) == "number" then slots = n end
		end
		for slot = 1, slots do
			local entry = SlotInfo(bag, slot)
			if entry then
				bits[#bits + 1] = tostring(bag) .. ":" .. tostring(slot) .. ":" .. tostring(entry.itemID or 0) .. ":" .. tostring(entry.count or 1)
			end
		end
	end
	if Enum and Enum.BagIndex and Enum.BagIndex.ReagentBag then
		local bag = Enum.BagIndex.ReagentBag
		local slots = 0
		if C_Container and C_Container.GetContainerNumSlots then
			local ok, n = pcall(C_Container.GetContainerNumSlots, bag)
			if ok and type(n) == "number" then slots = n end
		end
		for slot = 1, slots do
			local entry = SlotInfo(bag, slot)
			if entry then
				bits[#bits + 1] = "r:" .. tostring(slot) .. ":" .. tostring(entry.itemID or 0) .. ":" .. tostring(entry.count or 1)
			end
		end
	end
	local banks = BankIndexes()
	for i = 1, #banks do
		local bag = banks[i]
		local slots = 0
		if C_Container and C_Container.GetContainerNumSlots then
			local ok, n = pcall(C_Container.GetContainerNumSlots, bag)
			if ok and type(n) == "number" then slots = n end
		end
		for slot = 1, slots do
			local entry = SlotInfo(bag, slot)
			if entry then
				bits[#bits + 1] = "b" .. tostring(bag) .. ":" .. tostring(slot) .. ":" .. tostring(entry.itemID or 0)
			end
		end
	end
	return table.concat(bits, ",")
end

local function QueueApply()
	EnsureDB()
	if not db.auto or applying or queued then return end
	queued = true
	local function run()
		queued = false
		if not db.auto then return end
		local key = BagKey()
		if lastBagKey and key == lastBagKey and db.applied then
			return
		end
		lastBagKey = key
		BuildPlan()
		if db.applied and db.applied == Signature() then
			if frame and frame:IsShown() then frame:Refresh() end
			return
		end
		Apply()
	end
	if C_Timer and C_Timer.After then C_Timer.After(0.4, run) else run() end
end

local function Build()
	if frame then return frame end
	EnsureDB()
	local f = CreateFrame("Frame", "BagOrganizerFrame", UIParent, "BackdropTemplate")
	f:SetSize(db.w or 320, db.h or 420)
	f:SetPoint(db.point, UIParent, db.rel, db.x, db.y)
	BurroSkin.Paint(f)
	f:SetClampedToScreen(true)
	f:SetMovable(true)
	f:EnableMouse(true)
	f:RegisterForDrag("LeftButton")
	f:SetScript("OnDragStart", f.StartMoving)
	f:SetScript("OnDragStop", function(self)
		self:StopMovingOrSizing()
		local point, _, rel, x, y = self:GetPoint(1)
		EnsureDB()
		db.point, db.rel, db.x, db.y = point, rel, x, y
		db.w, db.h = self:GetWidth(), self:GetHeight()
	end)

	local title = f:CreateFontString(nil, "OVERLAY", "GameFontNormal")
	title:SetPoint("TOPLEFT", 12, -10)
	title:SetText("Bag Organizer")
	BurroSkin.Ink(title, "heading")

	local sub = f:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
	sub:SetPoint("TOPLEFT", 12, -28)
	sub:SetPoint("RIGHT", -12, 0)
	sub:SetJustifyH("LEFT")
	BurroSkin.Ink(sub, "muted")
	f.sub = sub

	local close = BurroSkin.Mark(f, "x")
	close:SetPoint("TOPRIGHT", -8, -8)
	close:SetScript("OnClick", function()
		EnsureDB()
		db.shown = false
		f:Hide()
	end)

	local organize = BurroSkin.Button(f)
	organize:SetSize(78, 20)
	organize:SetPoint("RIGHT", close, "LEFT", -6, 0)
	organize:SetText("Apply")
	organize:SetScript("OnClick", function()
		db.auto = true
		Apply()
	end)
	BurroSkin.FitHeader(f, {
		title = title,
		close = close,
		buttons = { organize },
		titleMin = 110,
	})

	local scroll = CreateFrame("ScrollFrame", "BagOrganizerScroll", f, "UIPanelScrollFrameTemplate")
	scroll:SetPoint("TOPLEFT", 12, -52)
	scroll:SetPoint("BOTTOMRIGHT", -32, 12)
	local child = CreateFrame("Frame", nil, scroll)
	child:SetSize(260, 400)
	local body = child:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
	body:SetPoint("TOPLEFT", 0, 0)
	body:SetWidth(260)
	body:SetJustifyH("LEFT")
	body:SetJustifyV("TOP")
	BurroSkin.Ink(body, "text")
	scroll:SetScrollChild(child)
	f.body = body
	f.child = child
	f.scroll = scroll

	f:SetScript("OnSizeChanged", function(self)
		local width = math.max(160, self:GetWidth() - 56)
		if self.body then self.body:SetWidth(width) end
		if self.child then self.child:SetWidth(width) end
	end)

	BurroSkin.Resize(f, {
		minW = 260,
		minH = 220,
		resetW = 320,
		resetH = 420,
		onStop = function(host, w, h)
			EnsureDB()
			db.w, db.h = w, h
			local point, _, rel, x, y = host:GetPoint(1)
			if point then db.point, db.rel, db.x, db.y = point, rel, x, y end
		end,
	})

	function f:Refresh()
		BuildPlan()
		self.sub:SetText("Space first, then what stays in these bags")
		local text = FeedText()
		self.body:SetText(text)
		local lines = 1
		for _ in text:gmatch("\n") do lines = lines + 1 end
		self.child:SetHeight(math.max(40, lines * 14))
		self.scroll:UpdateScrollChildRect()
	end

	frame = f
	if db.shown then f:Show() else f:Hide() end
	f:Refresh()
	return f
end

SLASH_BAGORGANIZER1 = "/organize"
SLASH_BAGORGANIZER2 = "/bagorganizer"
SlashCmdList.BAGORGANIZER = function(msg)
	msg = (msg or ""):lower():gsub("^%s+", ""):gsub("%s+$", "")
	EnsureDB()
	if msg == "restore" then
		Restore()
		return
	end
	if msg == "apply" or msg == "go" or msg == "file" or msg == "sort" then
		db.auto = true
		Apply()
		return
	end
	if msg == "auto" then
		db.auto = not db.auto
		Print(db.auto and "auto categories on" or "auto categories off")
		if db.auto then QueueApply() end
		return
	end
	local f = Build()
	if f:IsShown() then
		db.shown = false
		f:Hide()
	else
		db.shown = true
		f:Show()
		f:Refresh()
	end
end

local events = CreateFrame("Frame")
events:RegisterEvent("ADDON_LOADED")
events:RegisterEvent("PLAYER_LOGIN")
events:RegisterEvent("BAG_UPDATE")
events:RegisterEvent("GET_ITEM_INFO_RECEIVED")
events:RegisterEvent("QUEST_LOG_UPDATE")
events:RegisterEvent("PLAYER_EQUIPMENT_CHANGED")
pcall(events.RegisterEvent, events, "SKILL_LINES_CHANGED")
pcall(events.RegisterEvent, events, "QUEST_ACCEPTED")
pcall(events.RegisterEvent, events, "QUEST_REMOVED")
pcall(events.RegisterEvent, events, "QUEST_TURNED_IN")
pcall(events.RegisterEvent, events, "BANKFRAME_OPENED")
pcall(events.RegisterEvent, events, "PLAYERBANKSLOTS_CHANGED")
pcall(events.RegisterEvent, events, "BANKBAGSLOT_CHANGED")
events:SetScript("OnEvent", function(_, event, arg1)
	if event == "ADDON_LOADED" and arg1 == ADDON then
		EnsureDB()
		return
	end
	if event == "PLAYER_LOGIN" then
		EnsureDB()
		Build()
		Print("ready  ·  /organize")
		QueueApply()
		return
	end
	if event == "PLAYER_EQUIPMENT_CHANGED" or event == "SKILL_LINES_CHANGED" or event == "QUEST_LOG_UPDATE" or event == "GET_ITEM_INFO_RECEIVED" then
		lastBagKey = nil
	end
	if event == "BAG_UPDATE" or event == "GET_ITEM_INFO_RECEIVED" or event == "QUEST_LOG_UPDATE" or event == "QUEST_ACCEPTED" or event == "QUEST_REMOVED" or event == "QUEST_TURNED_IN" or event == "SKILL_LINES_CHANGED" or event == "PLAYER_EQUIPMENT_CHANGED" or event == "BANKFRAME_OPENED" or event == "PLAYERBANKSLOTS_CHANGED" or event == "BANKBAGSLOT_CHANGED" then
		if event == "BANKFRAME_OPENED" or event == "PLAYERBANKSLOTS_CHANGED" or event == "BANKBAGSLOT_CHANGED" then
			lastBagKey = nil
		end
		QueueApply()
	end
end)
