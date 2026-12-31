-- Gear Better: scores the gear you carry against what you wear, for the build you play.
-- Bag arrows are drawn by BagSmith, which asks this addon for the answer.
-- All work follows an event (bags, gear, level, talents). Nothing runs every frame.

local ADDON = ...
local PREFIX = "|cff2f6f8f▌|r|cff8fd0f0 Gear Better|r|cff555555 · |r"
local SOURCE = "gear_better"

local db, charDb
local ctx                -- class, level, build and weights in use
local items = {}         -- link -> stats read from the game
local itemCount = 0
local verdicts = {}      -- link -> comparison, or false when it is no upgrade
local worn = {}          -- inventory slot -> { link, item, score }, or false when empty
local waiting = {}       -- item id -> true while the game loads it
local best = {}          -- slot -> best upgrade in the bags
local bestKey = ""
local lastMs, lastSlots
local queued, dirty, wipe = false, false, true
local announced = {}

local SLOT_OF = {
	INVTYPE_HEAD = "HEAD", INVTYPE_NECK = "NECK", INVTYPE_SHOULDER = "SHOULDER",
	INVTYPE_CHEST = "CHEST", INVTYPE_ROBE = "CHEST", INVTYPE_WAIST = "WAIST",
	INVTYPE_LEGS = "LEGS", INVTYPE_FEET = "FEET", INVTYPE_WRIST = "WRIST",
	INVTYPE_HAND = "HAND", INVTYPE_FINGER = "FINGER", INVTYPE_TRINKET = "TRINKET",
	INVTYPE_CLOAK = "CLOAK", INVTYPE_WEAPON = "MAIN", INVTYPE_2HWEAPON = "MAIN",
	INVTYPE_WEAPONMAINHAND = "MAIN", INVTYPE_WEAPONOFFHAND = "OFF", INVTYPE_HOLDABLE = "OFF",
	INVTYPE_SHIELD = "OFF", INVTYPE_RANGED = "RANGED", INVTYPE_RANGEDRIGHT = "RANGED",
	INVTYPE_THROWN = "RANGED", INVTYPE_RELIC = "RANGED",
}

local INV_SLOT = {
	HEAD = { 1 }, NECK = { 2 }, SHOULDER = { 3 }, CHEST = { 5 }, WAIST = { 6 },
	LEGS = { 7 }, FEET = { 8 }, WRIST = { 9 }, HAND = { 10 }, FINGER = { 11, 12 },
	TRINKET = { 13, 14 }, CLOAK = { 15 }, MAIN = { 16 }, OFF = { 17 }, RANGED = { 18 },
}

local SLOT_NAME = {
	HEAD = "head", NECK = "neck", SHOULDER = "shoulder", CHEST = "chest", WAIST = "waist",
	LEGS = "legs", FEET = "feet", WRIST = "wrist", HAND = "hands", FINGER = "ring",
	TRINKET = "trinket", CLOAK = "cloak", MAIN = "main hand", OFF = "off hand", RANGED = "ranged",
}

-- Level each class can first wear an armor type. Item subclass ids: 1 cloth, 2 leather, 3 mail, 4 plate, 6 shield.
local ARMOR_AT = {
	WARRIOR = { 1, 1, 1, 40, [6] = 1 }, PALADIN = { 1, 1, 1, 40, [6] = 1 },
	HUNTER = { 1, 1, 40 }, SHAMAN = { 1, 1, 40, [6] = 1 },
	ROGUE = { 1, 1 }, DRUID = { 1, 1 },
	PRIEST = { 1 }, MAGE = { 1 }, WARLOCK = { 1 },
}

-- Weapon subclass ids: 0 axe, 1 two-hand axe, 2 bow, 3 gun, 4 mace, 5 two-hand mace, 6 polearm, 7 sword,
-- 8 two-hand sword, 10 staff, 13 fist, 15 dagger, 16 thrown, 18 crossbow, 19 wand.
local function Set(...)
	local out = {}
	for i = 1, select("#", ...) do out[(select(i, ...))] = true end
	return out
end
local WEAPON_OK = {
	WARRIOR = Set(0, 1, 2, 3, 4, 5, 6, 7, 8, 10, 13, 15, 16, 18),
	PALADIN = Set(0, 1, 4, 5, 6, 7, 8),
	HUNTER = Set(0, 1, 2, 3, 6, 7, 8, 10, 13, 15, 16, 18),
	ROGUE = Set(2, 3, 4, 7, 13, 15, 16, 18),
	PRIEST = Set(4, 10, 15, 19),
	SHAMAN = Set(0, 1, 4, 5, 10, 13, 15),
	MAGE = Set(7, 10, 15, 19),
	WARLOCK = Set(7, 10, 15, 19),
	DRUID = Set(4, 5, 6, 10, 13, 15),
}
local WEAPON_SKILL = {
	[0] = "Axes", [1] = "Two-Handed Axes", [2] = "Bows", [3] = "Guns", [4] = "Maces",
	[5] = "Two-Handed Maces", [6] = "Polearms", [7] = "Swords", [8] = "Two-Handed Swords",
	[10] = "Staves", [13] = "Fist Weapons", [15] = "Daggers", [16] = "Thrown",
	[18] = "Crossbows", [19] = "Wands",
}
local DUAL_WIELD = { WARRIOR = 20, ROGUE = 10, HUNTER = 20 }
local CASTER = { PRIEST = true, MAGE = true, WARLOCK = true }

local STAT_KEY = {
	ITEM_MOD_STRENGTH_SHORT = "str", ITEM_MOD_AGILITY_SHORT = "agi", ITEM_MOD_STAMINA_SHORT = "sta",
	ITEM_MOD_INTELLECT_SHORT = "int", ITEM_MOD_SPIRIT_SHORT = "spi",
	ITEM_MOD_ATTACK_POWER_SHORT = "ap", ITEM_MOD_RANGED_ATTACK_POWER_SHORT = "rap",
	ITEM_MOD_FERAL_ATTACK_POWER_SHORT = "feralAp",
	ITEM_MOD_SPELL_POWER_SHORT = "sp", ITEM_MOD_SPELL_DAMAGE_DONE_SHORT = "sp",
	ITEM_MOD_SPELL_HEALING_DONE_SHORT = "heal",
	ITEM_MOD_HIT_RATING_SHORT = "hit", ITEM_MOD_CRIT_RATING_SHORT = "crit",
	ITEM_MOD_HASTE_RATING_SHORT = "haste", ITEM_MOD_HIT_SPELL_RATING_SHORT = "spellHit",
	ITEM_MOD_CRIT_SPELL_RATING_SHORT = "spellCrit",
	ITEM_MOD_DEFENSE_SKILL_RATING_SHORT = "defense", ITEM_MOD_DEFENSE_SKILL_SHORT = "defense",
	ITEM_MOD_DODGE_RATING_SHORT = "dodge", ITEM_MOD_PARRY_RATING_SHORT = "parry",
	ITEM_MOD_BLOCK_RATING_SHORT = "block",
	ITEM_MOD_POWER_REGEN0_SHORT = "mp5", ITEM_MOD_MANA_REGENERATION_SHORT = "mp5",
	ITEM_MOD_DAMAGE_PER_SECOND_SHORT = "dps",
	RESISTANCE0_NAME = "armor",
}

local function Print(msg)
	DEFAULT_CHAT_FRAME:AddMessage(PREFIX .. tostring(msg))
end

local function IsSecret(value)
	if value == nil or type(issecretvalue) ~= "function" then return false end
	local ok, secret = pcall(issecretvalue, value)
	return ok and secret and true or false
end

local function Plain(value)
	if IsSecret(value) then return nil end
	return value
end

local function Num(value)
	return tonumber(Plain(value))
end

local function InCombat()
	return InCombatLockdown and InCombatLockdown() and true or false
end

local function EnsureDB()
	GearBetterDB = GearBetterDB or {}
	GearBetterCharDB = GearBetterCharDB or {}
	db, charDb = GearBetterDB, GearBetterCharDB
	if db.tip == nil then db.tip = true end
	if db.quest == nil then db.quest = true end
	if db.loot == nil then db.loot = true end
	if charDb.build == "" then charDb.build = nil end
end

------------------------------------------------------------------------
-- The character
------------------------------------------------------------------------
local function TalentBuild(classFile)
	if not GetNumTalentTabs or not GetTalentTabInfo then return nil end
	local bestTab, bestPoints = nil, 0
	for tab = 1, Num(GetNumTalentTabs()) or 0 do
		local ok, _, _, points = pcall(GetTalentTabInfo, tab)
		points = ok and Num(points) or 0
		if points > bestPoints then bestTab, bestPoints = tab, points end
	end
	return bestTab and GearBetterWeights.TabBuild(classFile, bestTab) or nil
end

local function ReadSkills()
	local known = {}
	if C_SkillInfo and C_SkillInfo.GetNumSkillLines and C_SkillInfo.GetSkillLineInfo then
		local ok, count = pcall(C_SkillInfo.GetNumSkillLines)
		for i = 1, ok and Num(count) or 0 do
			local okInfo, info = pcall(C_SkillInfo.GetSkillLineInfo, i)
			if okInfo and type(info) == "table" and not Plain(info.isHeader) then
				local name = Plain(info.name)
				if type(name) == "string" then known[name] = Num(info.rank) or Num(info.skillRank) or 1 end
			end
		end
	elseif GetNumSkillLines and GetSkillLineInfo then
		for i = 1, Num(GetNumSkillLines()) or 0 do
			local name, header, _, rank = GetSkillLineInfo(i)
			name = Plain(name)
			if type(name) == "string" and not Plain(header) then known[name] = Num(rank) or 1 end
		end
	end
	return known
end

local function Context()
	if ctx then return ctx end
	EnsureDB()
	local _, classFile = UnitClass("player")
	local builds = GearBetterWeights.Builds(classFile)
	if not builds then return nil end
	local level = Num(UnitLevel("player")) or 1
	local build = charDb.build
	if not (build and builds[build]) then
		build = TalentBuild(classFile) or GearBetterWeights.DefaultBuild(classFile)
	end
	ctx = {
		class = classFile, level = level, build = build,
		weights = GearBetterWeights.For(classFile, build, level),
		skills = ReadSkills(),
	}
	return ctx
end

------------------------------------------------------------------------
-- Items
------------------------------------------------------------------------
local function ItemId(link)
	return type(link) == "string" and tonumber(link:match("item:(%d+)")) or nil
end

local function EquipLoc(link)
	local fn = (C_Item and C_Item.GetItemInfoInstant) or GetItemInfoInstant
	if not fn then return nil end
	local ok, _, _, _, loc = pcall(fn, link)
	return ok and Plain(loc) or nil
end

-- Weapons whose damage per second is missing from the item stats.
local function TooltipDps(link)
	if not (C_TooltipInfo and C_TooltipInfo.GetHyperlink) then return nil end
	local ok, data = pcall(C_TooltipInfo.GetHyperlink, link)
	if not ok or type(data) ~= "table" or IsSecret(data) or type(data.lines) ~= "table" then return nil end
	for i = 1, #data.lines do
		local line = data.lines[i]
		local text = type(line) == "table" and Plain(line.leftText)
		local dps = type(text) == "string" and text:match("([%d%.]+) damage per second")
		if dps then return tonumber(dps) end
	end
end

-- The item's stats, or nil while the game is still loading it.
local function ReadItem(link)
	if items[link] then return items[link] end
	local getter = (C_Item and C_Item.GetItemInfo) or GetItemInfo
	local ok, name, _, quality, _, reqLevel, _, _, _, equipLoc, _, _, classId, subclassId = pcall(getter, link)
	if not ok or not Plain(name) then
		local id = ItemId(link)
		if id and not waiting[id] then
			waiting[id] = true
			if C_Item and C_Item.RequestLoadItemDataByID then pcall(C_Item.RequestLoadItemDataByID, id) end
		end
		return nil
	end
	local raw
	if C_Item and C_Item.GetItemStats then
		local okStats, stats = pcall(C_Item.GetItemStats, link)
		if okStats then raw = stats end
	elseif GetItemStats then
		local okStats, stats = pcall(GetItemStats, link)
		if okStats then raw = stats end
	end
	local stats = {}
	if type(raw) == "table" and not IsSecret(raw) then
		for token, key in pairs(STAT_KEY) do
			local value = Num(raw[token])
			-- Two tokens can name the same bonus. Count it once.
			if value and value > (stats[key] or 0) then stats[key] = value end
		end
	end
	local item = {
		name = Plain(name), link = link, stats = stats, quality = Num(quality),
		reqLevel = Num(reqLevel) or 0, equipLoc = Plain(equipLoc),
		classId = Num(classId), subclassId = Num(subclassId),
	}
	item.slot = SLOT_OF[item.equipLoc or ""]
	if item.classId == 2 and not stats.dps then stats.dps = TooltipDps(link) end
	if itemCount >= 400 then items, itemCount = {}, 0 end
	items[link] = item
	itemCount = itemCount + 1
	return item
end

local function CanUse(item, c)
	if not item.slot or item.reqLevel > c.level then return false end
	if item.classId == 4 then
		local sub = item.subclassId
		if sub and ((sub >= 1 and sub <= 4) or sub == 6) then
			-- Cloaks are cloth for everyone.
			local need = ARMOR_AT[c.class] and ARMOR_AT[c.class][sub]
			if not need or c.level < need then return false end
		end
	elseif item.classId == 2 then
		local sub = item.subclassId
		if WEAPON_SKILL[sub or -1] then
			if not (WEAPON_OK[c.class] and WEAPON_OK[c.class][sub]) then return false end
			-- Untrained counts as unusable only when the skill list shows weapon skills at all.
			local listed = false
			for _, name in pairs(WEAPON_SKILL) do
				if c.skills[name] then listed = true break end
			end
			if listed and (c.skills[WEAPON_SKILL[sub]] or 0) <= 0 then return false end
		end
		if item.equipLoc == "INVTYPE_WEAPONOFFHAND" then
			local at = DUAL_WIELD[c.class]
			if not (at and c.level >= at) and not c.skills["Dual Wield"] then return false end
		end
	end
	return true
end

-- Weapon damage only counts where the class fights with it.
local function DpsWeight(c, slot)
	local base = c.weights.dps
	if CASTER[c.class] then return slot == "RANGED" and 1 or 0 end
	if not base then return 0 end
	if c.class == "HUNTER" then return slot == "RANGED" and base or base * 0.15 end
	return slot == "RANGED" and base * 0.05 or base
end

local function Score(item, c)
	local score = 0
	for key, value in pairs(item.stats) do
		if key == "dps" then
			score = score + value * DpsWeight(c, item.slot)
		elseif c.weights[key] then
			score = score + value * c.weights[key]
		end
	end
	return score
end

-- What a slot holds now: false when empty, nil while loading.
local function Worn(id, c)
	if worn[id] ~= nil then return worn[id] end
	local ok, link = pcall(GetInventoryItemLink, "player", id)
	if not ok or IsSecret(link) then return nil end
	if type(link) ~= "string" or link == "" then
		worn[id] = false
		return false
	end
	local item = ReadItem(link)
	if not item then return nil end
	worn[id] = { link = link, item = item, score = Score(item, c) }
	return worn[id]
end

-- The score an item has to beat, or nil while loading.
local function ToBeat(item, c)
	local slot = item.slot
	if slot == "MAIN" or slot == "OFF" then
		local main, off = Worn(16, c), Worn(17, c)
		if main == nil or off == nil then return nil end
		local mainScore = main and main.score or 0
		local offScore = off and off.score or 0
		local mainTwo = main and main.item.equipLoc == "INVTYPE_2HWEAPON"
		if item.equipLoc == "INVTYPE_2HWEAPON" then return mainScore + offScore end
		if mainTwo then return mainScore end
		if slot == "OFF" then return offScore end
		if item.equipLoc == "INVTYPE_WEAPON" and off and off.item.classId == 2 then
			return math.min(mainScore, offScore)
		end
		return mainScore
	end
	local lowest
	for _, id in ipairs(INV_SLOT[slot]) do
		local held = Worn(id, c)
		if held == nil then return nil end
		local score = held and held.score or 0
		if not lowest or score < lowest then lowest = score end
	end
	return lowest or 0
end

-- A comparison table for an upgrade, false for anything else, nil while the game loads it.
local function Evaluate(link)
	link = Plain(link)
	if type(link) ~= "string" then return false end
	if verdicts[link] ~= nil then return verdicts[link] end
	local loc = EquipLoc(link)
	if loc and not SLOT_OF[loc] then return false end
	local c = Context()
	if not c or not c.weights then return false end
	local item = ReadItem(link)
	if not item then return nil end
	if not CanUse(item, c) then
		verdicts[link] = false
		return false
	end
	for _, id in ipairs(INV_SLOT[item.slot]) do
		local held = Worn(id, c)
		if held and held.link == link then return false end
	end
	local beat = ToBeat(item, c)
	if not beat then return nil end
	local score = Score(item, c)
	local delta = score - beat
	-- Under one percent is noise.
	if delta <= math.max(0.1, beat * 0.01) then
		verdicts[link] = false
		return false
	end
	verdicts[link] = {
		item = item, link = link, slot = item.slot, delta = delta,
		percent = beat > 0 and delta / beat * 100 or nil,
	}
	return verdicts[link]
end

-- Only the best piece for a slot is marked, so two rings do not both light up.
local function Answer(link)
	local cmp = Evaluate(link)
	if not cmp then return cmp end
	local top = best[cmp.slot]
	if top and top.link ~= link and top.delta >= cmp.delta then return false end
	return true, cmp.percent
end

function GearBetterIsUpgrade(link)
	return Answer(link) == true
end

local function Gain(cmp)
	if not cmp.percent then return "fills an empty slot" end
	return string.format("+%.0f%%", math.max(1, cmp.percent))
end

------------------------------------------------------------------------
-- Bags
------------------------------------------------------------------------
local function BagLinks()
	local out = {}
	for bag = 0, NUM_BAG_SLOTS or 4 do
		local ok, slots = pcall(C_Container.GetContainerNumSlots, bag)
		for slot = 1, ok and Num(slots) or 0 do
			local okLink, link = pcall(C_Container.GetContainerItemLink, bag, slot)
			link = okLink and Plain(link) or nil
			if type(link) == "string" then out[#out + 1] = link end
		end
	end
	return out
end

local function TellBagSmith()
	local api = BagSmith and BagSmith.API
	if api and api.UpgradesChanged then pcall(api.UpgradesChanged, SOURCE) end
end

local function Refresh()
	local started = debugprofilestop and debugprofilestop()
	if wipe then
		wipe, ctx, verdicts, worn = false, nil, {}, {}
	end
	local found, links = {}, BagLinks()
	for i = 1, #links do
		local cmp = Evaluate(links[i])
		if cmp and (not found[cmp.slot] or cmp.delta > found[cmp.slot].delta) then
			found[cmp.slot] = cmp
		end
	end
	best = found
	local keys = {}
	for slot, cmp in pairs(found) do keys[#keys + 1] = slot .. cmp.link end
	table.sort(keys)
	local key = table.concat(keys, ";")
	lastSlots = #links
	lastMs = started and (debugprofilestop() - started) or nil
	if key ~= bestKey then
		bestKey = key
		TellBagSmith()
	end
end

local function Queue(clear)
	if clear then wipe = true end
	dirty = true
	if queued or InCombat() then return end
	queued = true
	C_Timer.After(0.3, function()
		queued = false
		if not dirty or InCombat() then return end
		dirty = false
		Refresh()
	end)
end

local function JoinBagSmith()
	local api = BagSmith and BagSmith.API
	if not (api and api.RegisterUpgradeSource) then return false end
	return api.RegisterUpgradeSource("Gear Better", SOURCE, function(details)
		return Answer(details.itemLink)
	end) and true or false
end

------------------------------------------------------------------------
-- Tooltip and loot
------------------------------------------------------------------------
local function AddTip(tt, data)
	if not db.tip or (tt ~= GameTooltip and tt ~= ItemRefTooltip) then return end
	if type(data) ~= "table" or IsSecret(data) then return end
	local link = Plain(data.hyperlink)
	if type(link) ~= "string" and tt.GetItem then
		local ok, _, itemLink = pcall(tt.GetItem, tt)
		link = ok and Plain(itemLink) or nil
	end
	local cmp = type(link) == "string" and Evaluate(link)
	if not cmp then return end
	tt:AddLine(string.format("Gear Better: %s  %s", Gain(cmp), GearBetterWeights.Label(ctx.build)), 0.3, 0.95, 0.45)
end

local function OnLoot(msg)
	msg = Plain(msg)
	if not db.loot or type(msg) ~= "string" or not msg:find("You receive", 1, true) then return end
	local link = msg:match("(|c[^|]*|Hitem:.-|h.-|h|r)") or msg:match("(|Hitem:.-|h.-|h)")
	if not link or announced[link] then return end
	C_Timer.After(0.6, function()
		if announced[link] or InCombat() then return end
		local up = Answer(link)
		local cmp = up and Evaluate(link)
		if not cmp then return end
		announced[link] = true
		Print(string.format("%s is an upgrade for your %s, %s", link, SLOT_NAME[cmp.slot], Gain(cmp)))
	end)
end

------------------------------------------------------------------------
-- Quest rewards: one pick, the best upgrade, else the one that sells for most.
------------------------------------------------------------------------
local questMarks = {}
local questTries = 0

local function ClearQuestMarks()
	for i = 1, #questMarks do questMarks[i]:Hide() end
end

local function QuestMark(button)
	if button.gearBetterPick then return button.gearBetterPick end
	local mark = CreateFrame("Frame", nil, button)
	mark:SetAllPoints(button)
	mark:EnableMouse(false)
	mark:SetFrameLevel((button:GetFrameLevel() or 0) + 8)
	local function edge(p1, x1, y1, p2, x2, y2, width, height)
		local tex = mark:CreateTexture(nil, "OVERLAY")
		tex:SetColorTexture(0.15, 0.95, 0.22, 1)
		tex:SetPoint(p1, mark, p1, x1, y1)
		tex:SetPoint(p2, mark, p2, x2, y2)
		if width then tex:SetWidth(width) end
		if height then tex:SetHeight(height) end
	end
	edge("TOPLEFT", -2, 2, "TOPRIGHT", 2, 2, nil, 2)
	edge("BOTTOMLEFT", -2, -2, "BOTTOMRIGHT", 2, -2, nil, 2)
	edge("TOPLEFT", -2, 2, "BOTTOMLEFT", -2, -2, 2, nil)
	edge("TOPRIGHT", 2, 2, "BOTTOMRIGHT", 2, -2, 2, nil)
	mark:Hide()
	button.gearBetterPick = mark
	questMarks[#questMarks + 1] = mark
	return mark
end

local function QuestButton(index)
	local rewards = QuestInfoFrame and QuestInfoFrame.rewardsFrame
	if rewards and QuestInfo_GetRewardButton then
		local ok, button = pcall(QuestInfo_GetRewardButton, rewards, index)
		if ok and button then return button end
	end
	return _G["QuestInfoRewardsFrameQuestInfoItem" .. index] or _G["QuestInfoItem" .. index]
end

local function MarkQuest()
	ClearQuestMarks()
	if not db.quest or not (QuestFrame and QuestFrame:IsShown()) or not GetNumQuestChoices then return end
	local count = Num(GetNumQuestChoices()) or 0
	if count < 2 then return end
	local pick, pickDelta, rich, richPrice, loading
	for i = 1, count do
		local ok, link = pcall(GetQuestItemLink, "choice", i)
		link = ok and Plain(link) or nil
		if type(link) ~= "string" then
			loading = true
		else
			local cmp = Evaluate(link)
			if cmp == nil then
				loading = true
			elseif cmp and (not pickDelta or cmp.delta > pickDelta) then
				pick, pickDelta = i, cmp.delta
			end
			local getter = (C_Item and C_Item.GetItemInfo) or GetItemInfo
			local info = { pcall(getter, link) }
			local price = info[1] and Num(info[12])
			if not price then
				loading = true
			elseif price > (richPrice or 0) then
				rich, richPrice = i, price
			end
		end
	end
	if loading and questTries < 10 then
		questTries = questTries + 1
		C_Timer.After(0.3, MarkQuest)
		return
	end
	local button = (pick or rich) and QuestButton(pick or rich)
	if button then QuestMark(button):Show() end
end

------------------------------------------------------------------------
-- Commands
------------------------------------------------------------------------
local function ListUpgrades()
	Refresh()
	local c = Context()
	Print("build " .. GearBetterWeights.Label(c and c.build or "?") .. (charDb.build and "" or " (from talents)"))
	local rows = {}
	for _, cmp in pairs(best) do rows[#rows + 1] = cmp end
	table.sort(rows, function(a, b) return a.delta > b.delta end)
	if #rows == 0 then Print("nothing in your bags beats what you wear") end
	for i = 1, #rows do
		Print(string.format("%s  %s  %s", rows[i].link, SLOT_NAME[rows[i].slot], Gain(rows[i])))
	end
	if lastMs then Print(string.format("checked %d items in %.1f ms", lastSlots or 0, lastMs)) end
end

local function SetBuild(build)
	local _, classFile = UnitClass("player")
	local builds = GearBetterWeights.Builds(classFile) or {}
	if build == "auto" then
		charDb.build = nil
	elseif build and builds[build] then
		charDb.build = build
	else
		local names = {}
		for id in pairs(builds) do names[#names + 1] = id end
		table.sort(names)
		Print("/gb build auto, " .. table.concat(names, ", "))
		return
	end
	wipe = true
	Refresh()
	TellBagSmith()
	Print("build " .. GearBetterWeights.Label(Context().build))
end

SLASH_GEARBETTER1 = "/gb"
SLASH_GEARBETTER2 = "/gearbetter"
SlashCmdList.GEARBETTER = function(msg)
	EnsureDB()
	local cmd, rest = (msg or ""):lower():match("^%s*(%S*)%s*(.-)%s*$")
	if cmd == "build" then
		SetBuild(rest ~= "" and rest or nil)
	elseif cmd == "tip" or cmd == "quest" or cmd == "loot" then
		db[cmd] = not db[cmd]
		Print(cmd .. (db[cmd] and " on" or " off"))
		if cmd == "quest" then MarkQuest() end
	elseif cmd == "" then
		ListUpgrades()
	else
		Print("/gb lists upgrades · /gb build · /gb tip · /gb quest · /gb loot")
	end
end

------------------------------------------------------------------------
-- Events
------------------------------------------------------------------------
local events = CreateFrame("Frame")
local function Listen(event) pcall(events.RegisterEvent, events, event) end
events:RegisterEvent("ADDON_LOADED")
events:RegisterEvent("PLAYER_LOGIN")

local CLEARS = {
	PLAYER_EQUIPMENT_CHANGED = true, PLAYER_LEVEL_UP = true, CHARACTER_POINTS_CHANGED = true,
	PLAYER_TALENT_UPDATE = true, SKILL_LINES_CHANGED = true,
}

local function Login()
	EnsureDB()
	for event in pairs(CLEARS) do Listen(event) end
	Listen("BAG_UPDATE_DELAYED")
	Listen("PLAYER_REGEN_ENABLED")
	Listen("GET_ITEM_INFO_RECEIVED")
	Listen("CHAT_MSG_LOOT")
	Listen("QUEST_DETAIL")
	Listen("QUEST_COMPLETE")
	Listen("QUEST_FINISHED")
	if TooltipDataProcessor and TooltipDataProcessor.AddTooltipPostCall and Enum and Enum.TooltipDataType then
		TooltipDataProcessor.AddTooltipPostCall(Enum.TooltipDataType.Item, AddTip)
	end
	local joined = JoinBagSmith()
	Queue(true)
	Print(joined and "ready · bag arrows show in BagSmith · /gb" or "ready · no BagSmith, so no bag arrows · /gb")
end

events:SetScript("OnEvent", function(_, event, arg1)
	if event == "ADDON_LOADED" then
		if arg1 == ADDON then
			EnsureDB()
			events:UnregisterEvent("ADDON_LOADED")
		end
	elseif event == "PLAYER_LOGIN" then
		Login()
	elseif CLEARS[event] then
		Queue(true)
	elseif event == "BAG_UPDATE_DELAYED" then
		Queue()
	elseif event == "PLAYER_REGEN_ENABLED" then
		if dirty then Queue() end
	elseif event == "GET_ITEM_INFO_RECEIVED" then
		local id = Num(arg1)
		if id and waiting[id] then
			waiting[id] = nil
			Queue()
		end
	elseif event == "CHAT_MSG_LOOT" then
		OnLoot(arg1)
	elseif event == "QUEST_DETAIL" or event == "QUEST_COMPLETE" then
		questTries = 0
		C_Timer.After(0.1, MarkQuest)
	elseif event == "QUEST_FINISHED" then
		ClearQuestMarks()
	end
end)
