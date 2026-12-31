-- Gear Better: bag and loot items scored against what you wear.
-- Live item stats win. GearQuest's item table fills in when the client has not cached the item.

local ADDON = ...
local PREFIX = "|cff2f6f8f▌|r|cff8fd0f0 Gear Better|r|cff555555 · |r"

local db, charDb
local panel
local scanTip
local pending = false
local upgrades = {}
local lootLog = {}
local lootSeq = 0
local questPick
local questMarkTries = 0
local MarkQuestChoices
local MoneyText
local PickMark
local NoteBagStep
local BackpackShown
local FindBagFrame
local MarkText

local SLOT_OF = {
	INVTYPE_HEAD = "HEAD",
	INVTYPE_NECK = "NECK",
	INVTYPE_SHOULDER = "SHOULDER",
	INVTYPE_CHEST = "CHEST",
	INVTYPE_ROBE = "CHEST",
	INVTYPE_WAIST = "WAIST",
	INVTYPE_LEGS = "LEGS",
	INVTYPE_FEET = "FEET",
	INVTYPE_WRIST = "WRIST",
	INVTYPE_HAND = "HAND",
	INVTYPE_FINGER = "FINGER",
	INVTYPE_TRINKET = "TRINKET",
	INVTYPE_CLOAK = "CLOAK",
	INVTYPE_WEAPON = "MAIN",
	INVTYPE_2HWEAPON = "MAIN",
	INVTYPE_WEAPONMAINHAND = "MAIN",
	INVTYPE_WEAPONOFFHAND = "OFF",
	INVTYPE_HOLDABLE = "OFF",
	INVTYPE_SHIELD = "OFF",
	INVTYPE_RANGED = "RANGED",
	INVTYPE_RANGEDRIGHT = "RANGED",
	INVTYPE_THROWN = "RANGED",
	INVTYPE_RELIC = "RANGED",
}

local INV_SLOT = {
	HEAD = { 1 }, NECK = { 2 }, SHOULDER = { 3 }, CHEST = { 5 }, WAIST = { 6 },
	LEGS = { 7 }, FEET = { 8 }, WRIST = { 9 }, HAND = { 10 }, FINGER = { 11, 12 },
	TRINKET = { 13, 14 }, CLOAK = { 15 }, MAIN = { 16 }, OFF = { 17 }, RANGED = { 18 },
}

local ARMOR_AT = {
	WARRIOR = { Cloth = 1, Leather = 1, Mail = 1, Plate = 40 },
	PALADIN = { Cloth = 1, Leather = 1, Mail = 1, Plate = 40 },
	HUNTER = { Cloth = 1, Leather = 1, Mail = 40 },
	SHAMAN = { Cloth = 1, Leather = 1, Mail = 40 },
	ROGUE = { Cloth = 1, Leather = 1 },
	DRUID = { Cloth = 1, Leather = 1 },
	PRIEST = { Cloth = 1 },
	MAGE = { Cloth = 1 },
	WARLOCK = { Cloth = 1 },
}

local WEAPON_SKILL = {
	["One-Handed Axes"] = "Axes",
	["Two-Handed Axes"] = "Two-Handed Axes",
	["Bows"] = "Bows",
	["Guns"] = "Guns",
	["One-Handed Maces"] = "Maces",
	["Two-Handed Maces"] = "Two-Handed Maces",
	["Polearms"] = "Polearms",
	["One-Handed Swords"] = "Swords",
	["Two-Handed Swords"] = "Two-Handed Swords",
	["Staves"] = "Staves",
	["Fist Weapons"] = "Fist Weapons",
	["Daggers"] = "Daggers",
	["Thrown"] = "Thrown",
	["Crossbows"] = "Crossbows",
	["Wands"] = "Wands",
}

local STAT_KEY = {
	ITEM_MOD_STRENGTH_SHORT = "str",
	ITEM_MOD_AGILITY_SHORT = "agi",
	ITEM_MOD_STAMINA_SHORT = "sta",
	ITEM_MOD_INTELLECT_SHORT = "int",
	ITEM_MOD_SPIRIT_SHORT = "spi",
	ITEM_MOD_ATTACK_POWER_SHORT = "ap",
	ITEM_MOD_RANGED_ATTACK_POWER_SHORT = "rap",
	ITEM_MOD_FERAL_ATTACK_POWER_SHORT = "feralAp",
	ITEM_MOD_SPELL_POWER_SHORT = "sp",
	ITEM_MOD_SPELL_DAMAGE_DONE_SHORT = "sp",
	ITEM_MOD_SPELL_HEALING_DONE_SHORT = "heal",
	ITEM_MOD_HIT_RATING_SHORT = "hit",
	ITEM_MOD_CRIT_RATING_SHORT = "crit",
	ITEM_MOD_HASTE_RATING_SHORT = "haste",
	ITEM_MOD_HIT_SPELL_RATING_SHORT = "spellHit",
	ITEM_MOD_CRIT_SPELL_RATING_SHORT = "spellCrit",
	ITEM_MOD_DEFENSE_SKILL_RATING_SHORT = "defense",
	ITEM_MOD_DODGE_RATING_SHORT = "dodge",
	ITEM_MOD_PARRY_RATING_SHORT = "parry",
	ITEM_MOD_BLOCK_RATING_SHORT = "block",
	ITEM_MOD_POWER_REGEN0_SHORT = "mp5",
	ITEM_MOD_MANA_REGENERATION_SHORT = "mp5",
	RESISTANCE0_NAME = "armor",
}

local GQ_KEY = {
	str = "str", agi = "agi", sta = "sta", int = "int", spi = "spi",
	ap = "ap", rap = "rap", feralAp = "feralAp", sp = "sp", heal = "heal",
	hit = "hit", crit = "crit", haste = "haste", spellHit = "spellHit",
	spellCrit = "spellCrit", defense = "defense", dodge = "dodge",
	parry = "parry", armor = "armor", mp5 = "mp5", dps = "dps",
	damageDone = "sp",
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
	value = Plain(value)
	return tonumber(value)
end

local function EnsureDB()
	GearBetterDB = GearBetterDB or {}
	GearBetterCharDB = GearBetterCharDB or {}
	db = GearBetterDB
	charDb = GearBetterCharDB
	db.chars = db.chars or {}
	if db.debug == nil then db.debug = true end
	if db.hideUnwearable == nil then db.hideUnwearable = true end
	if db.shortItems == nil then db.shortItems = true end
	if charDb.build == "" then charDb.build = nil end
end

local function PlayerBits()
	local _, classFile = UnitClass("player")
	local _, raceFile = UnitRace("player")
	local level = Num(UnitLevel("player")) or 1
	return classFile, raceFile, level
end

local function TalentBuild(classFile)
	if not GetNumTalentTabs or not GetTalentTabInfo then return nil end
	local bestTab, bestPoints = nil, 0
	local tabs = GetNumTalentTabs() or 0
	for tab = 1, tabs do
		local _, _, points = GetTalentTabInfo(tab)
		points = Num(points) or 0
		if points > bestPoints then
			bestPoints = points
			bestTab = tab
		end
	end
	if not bestTab or bestPoints <= 0 then return nil end
	return GearBetterWeights.TabBuild(classFile, bestTab)
end

local function CurrentBuild()
	EnsureDB()
	local classFile = select(1, PlayerBits())
	if charDb.build and GearBetterWeights.Builds(classFile) and GearBetterWeights.Builds(classFile)[charDb.build] then
		return charDb.build
	end
	return TalentBuild(classFile) or GearBetterWeights.DefaultBuild(classFile)
end

local function RememberChar()
	EnsureDB()
	local classFile, raceFile, level = PlayerBits()
	local name = UnitName("player")
	if type(name) ~= "string" then return end
	db.chars[name] = {
		class = classFile,
		race = raceFile,
		level = level,
		build = CurrentBuild(),
	}
end

local function LoadGearQuestStats()
	local loader = C_AddOns and C_AddOns.LoadAddOn or LoadAddOn
	if type(loader) ~= "function" then return end
	if GearQuest then
		pcall(loader, "GearQuestForever_ItemStats")
	end
end

local function GearQuestRow(itemId)
	local gq = _G.GearQuest
	local stats = gq and gq.Data and gq.Data.itemStats
	if type(stats) ~= "table" or not itemId then return nil end
	local row = stats[itemId]
	if type(row) ~= "table" then return nil end
	return row
end

local function ItemInfo(linkOrId)
	if IsSecret(linkOrId) then return nil end
	local function read(getter)
		if type(getter) ~= "function" then return nil end
		local ok, name, link, quality, ilvl, reqLevel, _, subclass, _, equipLoc, _, _, classId, subclassId = pcall(getter, linkOrId)
		if not ok or not Plain(name) then return nil end
		return Plain(name), Plain(link), Num(quality), Num(ilvl), Num(reqLevel), Plain(subclass), Plain(equipLoc), Num(classId), Num(subclassId)
	end
	local name, link, quality, ilvl, reqLevel, subclass, equipLoc, classId, subclassId = read(C_Item and C_Item.GetItemInfo)
	if name then
		return name, link, quality, ilvl, reqLevel, subclass, equipLoc, classId, subclassId
	end
	return read(GetItemInfo)
end

local function RequestItem(itemId)
	if not itemId then return end
	if C_Item and C_Item.RequestLoadItemDataByID then
		pcall(C_Item.RequestLoadItemDataByID, itemId)
	end
end

local function LiveStats(link)
	local raw
	if C_Item and C_Item.GetItemStats then
		local ok, stats = pcall(C_Item.GetItemStats, link)
		if ok then raw = stats end
	end
	if type(raw) ~= "table" and GetItemStats then
		local ok, stats = pcall(GetItemStats, link)
		if ok then raw = stats end
	end
	if type(raw) ~= "table" or IsSecret(raw) then return nil end
	local out = {}
	local any = false
	for token, key in pairs(STAT_KEY) do
		local value = Num(raw[token])
		if value and value ~= 0 then
			out[key] = (out[key] or 0) + value
			any = true
		end
	end
	if any then return out end
	return nil
end

local function StatsFromQuest(itemId)
	local row = GearQuestRow(itemId)
	if not row then return nil end
	local out = {}
	for src, key in pairs(GQ_KEY) do
		local value = Num(row[src])
		if value and value ~= 0 then
			out[key] = (out[key] or 0) + value
		end
	end
	return out, row
end

local weaponScan = {}

local function ScanWeapon(link)
	if type(link) == "string" and weaponScan[link] then
		return weaponScan[link].dps, weaponScan[link].speed
	end
	if not scanTip then
		scanTip = CreateFrame("GameTooltip", "GearBetterScanTip", nil, "GameTooltipTemplate")
		scanTip:SetOwner(UIParent, "ANCHOR_NONE")
	end
	scanTip:ClearLines()
	scanTip:SetOwner(UIParent, "ANCHOR_NONE")
	local ok = pcall(scanTip.SetHyperlink, scanTip, link)
	if not ok then return nil, nil end
	local dps, speed
	for i = 1, scanTip:NumLines() do
		local left = _G["GearBetterScanTipTextLeft" .. i]
		local text = left and Plain(left:GetText())
		if type(text) == "string" then
			local found = text:match("([%d%.]+) damage per second")
			if found then dps = tonumber(found) end
			local spd = text:match("Speed%s+([%d%.]+)")
			if spd then speed = tonumber(spd) end
		end
	end
	if type(link) == "string" and dps then
		weaponScan[link] = { dps = dps, speed = speed }
	end
	return dps, speed
end

local function SkillKnown(skillName)
	if not skillName then return true end
	if C_SkillInfo and C_SkillInfo.GetSkillLineInfoByID then
		-- Fall through to the skill list so a missing id still works.
	end
	local count = C_SkillInfo and C_SkillInfo.GetNumSkillLines and C_SkillInfo.GetNumSkillLines()
	if count and C_SkillInfo.GetSkillLineInfo then
		for i = 1, count do
			local info = C_SkillInfo.GetSkillLineInfo(i)
			if type(info) == "table" and not Plain(info.isHeader) and Plain(info.name) == skillName then
				return (Num(info.rank) or 0) > 0
			end
		end
	end
	if GetNumSkillLines and GetSkillLineInfo then
		for i = 1, GetNumSkillLines() do
			local name, header, _, rank = GetSkillLineInfo(i)
			if not header and Plain(name) == skillName then
				return (Num(rank) or 0) > 0
			end
		end
	end
	return true
end

local function CanUse(link, classFile, level)
	link = Plain(link)
	if type(link) ~= "string" then return false, "unreadable" end
	local name, _, _, _, reqLevel, subclass, equipLoc, classId = ItemInfo(link)
	if not name then return false, "loading" end
	if reqLevel and reqLevel > level then return false, "level" end
	local slot = SLOT_OF[equipLoc or ""]
	if not slot then return false, "slot" end
	if classId == 4 then
		local armorName = subclass
		local need = ARMOR_AT[classFile] and ARMOR_AT[classFile][armorName]
		if armorName and armorName ~= "Miscellaneous" and armorName ~= "Shields" and not need then
			return false, "armor"
		end
		if need and level < need then return false, "armor" end
		if armorName == "Shields" and classFile ~= "WARRIOR" and classFile ~= "PALADIN" and classFile ~= "SHAMAN" then
			return false, "armor"
		end
	elseif classId == 2 then
		local skill = WEAPON_SKILL[subclass or ""]
		if skill and not SkillKnown(skill) then return false, "skill" end
	end
	if IsUsableItem then
		local ok, usable = pcall(IsUsableItem, link)
		usable = ok and Plain(usable)
		if usable == false then return false, "armor" end
	end
	return true, slot
end

local function ReadItem(link)
	local itemId = tonumber(link and link:match("item:(%d+)"))
	local name, fullLink, quality, ilvl, reqLevel, subclass, equipLoc = ItemInfo(link)
	if not name then
		RequestItem(itemId)
		local row = GearQuestRow(itemId)
		if not row then return nil end
		local stats = StatsFromQuest(itemId)
		return {
			id = itemId,
			link = link,
			name = link,
			stats = stats or {},
			dps = Num(row.dps),
			ilvl = Num(row.ilvl),
			kind = row.kind,
			slot = nil,
		}
	end
	local stats = LiveStats(fullLink or link)
	local questStats, row = StatsFromQuest(itemId)
	if not stats then stats = questStats or {} end
	local dps = stats.dps
	if not dps and (SLOT_OF[equipLoc or ""] == "MAIN" or SLOT_OF[equipLoc or ""] == "OFF" or SLOT_OF[equipLoc or ""] == "RANGED") then
		dps = ScanWeapon(fullLink or link)
	end
	if not dps and row then dps = Num(row.dps) end
	return {
		id = itemId,
		link = fullLink or link,
		name = name,
		quality = quality,
		stats = stats,
		dps = dps,
		ilvl = ilvl or (row and Num(row.ilvl)),
		reqLevel = reqLevel,
		subclass = subclass,
		equipLoc = equipLoc,
		slot = SLOT_OF[equipLoc or ""],
		kind = row and row.kind or subclass,
	}
end

local function ScoreItem(item, weights)
	if not item or not weights then return 0 end
	local score = 0
	for key, value in pairs(item.stats or {}) do
		local weight = weights[key]
		if weight and value then score = score + value * weight end
	end
	if item.dps and weights.dps then
		score = score + item.dps * weights.dps
	end
	return score
end

local function WornLink(slotId)
	if not GetInventoryItemLink then return nil end
	local ok, link = pcall(GetInventoryItemLink, "player", slotId)
	if not ok or IsSecret(link) or type(link) ~= "string" or link == "" then return nil end
	return link
end

local function WornScore(slot, weights)
	local ids = INV_SLOT[slot]
	if not ids then return 0, nil end
	local worst, worstLink
	for i = 1, #ids do
		local link = WornLink(ids[i])
		local score = 0
		if link then
			score = ScoreItem(ReadItem(link), weights)
		end
		if worst == nil or score < worst then
			worst = score
			worstLink = link
		end
	end
	return worst or 0, worstLink
end

local function CompareLink(link, weights, classFile, level)
	link = Plain(link)
	if type(link) ~= "string" then return nil end
	local usable, slotOrWhy = CanUse(link, classFile, level)
	local item = ReadItem(link)
	if not item then return nil end
	if not usable then
		return { item = item, usable = false, why = slotOrWhy }
	end
	local slot = item.slot or slotOrWhy
	item.slot = slot
	local score = ScoreItem(item, weights)
	local worn, wornLink = WornScore(slot, weights)
	-- A two-hander replaces the off-hand too.
	if item.equipLoc == "INVTYPE_2HWEAPON" then
		local off = WornLink(17)
		if off then worn = worn + ScoreItem(ReadItem(off), weights) end
	end
	local delta = score - worn
	return {
		item = item,
		usable = true,
		slot = slot,
		score = score,
		worn = worn,
		wornLink = wornLink,
		delta = delta,
		better = delta > 0,
	}
end

local function BagSlots()
	local bags = {}
	local last = NUM_BAG_SLOTS or 4
	for bag = 0, last do
		local slots = Num(C_Container and C_Container.GetContainerNumSlots and C_Container.GetContainerNumSlots(bag)) or 0
		for slot = 1, slots do
			local ok, link = pcall(C_Container.GetContainerItemLink, bag, slot)
			link = ok and Plain(link) or nil
			if type(link) == "string" then
				bags[#bags + 1] = { bag = bag, slot = slot, link = link }
			end
		end
	end
	return bags
end

local function Refresh()
	EnsureDB()
	RememberChar()
	local classFile, _, level = PlayerBits()
	local build = CurrentBuild()
	local weights = GearBetterWeights.For(classFile, build, level)
	upgrades = {}
	if not weights then return end
	local bestBySlot = {}
	local misses = {}
	local bagCount = 0
	for _, entry in ipairs(BagSlots()) do
		bagCount = bagCount + 1
		local ok, cmp = pcall(CompareLink, entry.link, weights, classFile, level)
		if ok and cmp and cmp.better then
			entry.cmp = cmp
			upgrades[#upgrades + 1] = entry
			local prev = bestBySlot[cmp.slot]
			if not prev or cmp.delta > prev.cmp.delta then
				bestBySlot[cmp.slot] = entry
			end
		elseif ok and cmp and cmp.usable and (cmp.delta or 0) > 0 then
			misses[#misses + 1] = {
				link = entry.link,
				name = cmp.item and cmp.item.name,
				slot = cmp.slot,
				delta = cmp.delta,
			}
		end
	end
	table.sort(upgrades, function(a, b) return a.cmp.delta > b.cmp.delta end)
	GearBetterBest = bestBySlot
	GearBetterScan = { bags = bagCount, upgrades = #upgrades, best = bestBySlot, misses = misses }
	if panel and panel:IsShown() and panel.Refresh then panel:Refresh() end
end

local function QueueRefresh()
	if pending then return end
	pending = true
	C_Timer.After(0.2, function()
		pending = false
		local ok, err = pcall(Refresh)
		local markOk, markErr = true, nil
		local bagsOpen = BackpackShown()
		if bagsOpen then
			markOk, markErr = pcall(GearBetterMarkBags)
		else
			GearBetterMarkInfo = { buttons = 0, marked = 0 }
		end
		if not GearBetterLogRefresh or not NoteBagStep then return end
		GearBetterLogRefresh = nil
		if ok then
			NoteBagStep("refresh", string.format("bags %d  upgrades %d", (GearBetterScan and GearBetterScan.bags) or 0, (GearBetterScan and GearBetterScan.upgrades) or 0))
		else
			NoteBagStep("refresh error", tostring(err))
		end
		if not bagsOpen then return end
		if markOk then
			NoteBagStep("mark bags", MarkText())
		else
			NoteBagStep("mark error", tostring(markErr))
		end
	end)
end

local function LinkIsUpgrade(link)
	link = Plain(link)
	if type(link) ~= "string" then return false end
	local id = tonumber(link:match("item:(%d+)"))
	for _, entry in pairs(GearBetterBest or {}) do
		if entry.link == link then return true end
		local otherId = entry.link and tonumber(entry.link:match("item:(%d+)"))
		if id and otherId and id == otherId then return true end
	end
	return false
end

function GearBetterIsUpgrade(link)
	return LinkIsUpgrade(link)
end

local function BagBadge(button)
	if button.gearBetterBag then return button.gearBetterBag end
	if button.gearBetterPick then button.gearBetterPick:Hide() end
	local badge = CreateFrame("Frame", nil, button)
	badge:SetAllPoints(button)
	badge:EnableMouse(false)
	if button.GetFrameLevel then
		badge:SetFrameLevel(button:GetFrameLevel() + 20)
	end
	local green = { 0.15, 0.95, 0.22, 1 }
	local function edge(p1, x1, y1, p2, x2, y2, width, height)
		local tex = badge:CreateTexture(nil, "OVERLAY")
		tex:SetColorTexture(green[1], green[2], green[3], green[4])
		tex:SetPoint(p1, badge, p1, x1, y1)
		tex:SetPoint(p2, badge, p2, x2, y2)
		if width then tex:SetWidth(width) end
		if height then tex:SetHeight(height) end
	end
	edge("TOPLEFT", -2, 2, "TOPRIGHT", 2, 2, nil, 2)
	edge("BOTTOMLEFT", -2, -2, "BOTTOMRIGHT", 2, -2, nil, 2)
	edge("TOPLEFT", -2, 2, "BOTTOMLEFT", -2, -2, 2, nil)
	edge("TOPRIGHT", 2, 2, "BOTTOMRIGHT", 2, -2, 2, nil)
	local check = badge:CreateTexture(nil, "OVERLAY")
	check:SetTexture("Interface\\RaidFrame\\ReadyCheck-Ready")
	check:SetSize(16, 16)
	check:SetPoint("TOPLEFT", badge, "TOPLEFT", -2, 2)
	badge:Hide()
	button.gearBetterBag = badge
	return badge
end

local function ButtonItem(button)
	if not button then return end
	local bag, slot
	if button.GetBagID then
		local ok, id = pcall(button.GetBagID, button)
		if ok then bag = Num(id) end
	end
	if button.GetID then slot = Num(button:GetID()) end
	if type(bag) ~= "number" and button.GetParent then
		local parent = button:GetParent()
		if parent and parent.GetID then bag = Num(parent:GetID()) end
	end
	local link
	if type(bag) == "number" and type(slot) == "number" and slot > 0 and C_Container and C_Container.GetContainerItemLink then
		local ok, containerLink = pcall(C_Container.GetContainerItemLink, bag, slot)
		if ok then link = Plain(containerLink) end
	end
	if not link and button.BGR then link = Plain(button.BGR.itemLink) end
	local itemId = button.BGR and Num(button.BGR.itemID)
	if not itemId and type(link) == "string" then itemId = tonumber(link:match("item:(%d+)")) end
	return link, itemId
end

local function MarkBagButton(button, link, itemId)
	if not button then return end
	link = Plain(link)
	itemId = Num(itemId)
	if type(link) ~= "string" or not itemId then
		local resolvedLink, resolvedId = ButtonItem(button)
		if type(link) ~= "string" then link = resolvedLink end
		if not itemId then itemId = resolvedId end
	end
	if type(link) ~= "string" and not itemId then return end
	local better = type(link) == "string" and LinkIsUpgrade(link)
	if not better and itemId then
		better = LinkIsUpgrade("item:" .. tostring(itemId))
	end
	if better then BagBadge(button) end
	if button.gearBetterBag then
		button.gearBetterBag:SetShown(better and true or false)
	end
	return better and true or false
end

function GearBetterMarkBags()
	if not GearBetterBest then pcall(Refresh) end
	local buttons, marked = 0, 0
	local seen = {}
	local function buttonLink(button, bag, slot)
		local link = button and button.BGR and Plain(button.BGR.itemLink)
		if not link and bag and slot and C_Container and C_Container.GetContainerItemLink then
			link = Plain(C_Container.GetContainerItemLink(bag, slot))
		end
		return link
	end

	local function bagSlot(frame)
		if not frame or not frame.GetID then return end
		local slot = Num(frame:GetID())
		local bag
		if frame.GetParent then
			local parent = frame:GetParent()
			if parent and parent.GetID then bag = Num(parent:GetID()) end
		end
		if type(bag) ~= "number" and frame.GetBagID then
			local ok, id = pcall(frame.GetBagID, frame)
			if ok then bag = Num(id) end
		end
		if type(bag) == "number" and type(slot) == "number" and slot > 0 and bag >= 0 then
			return bag, slot
		end
	end

	local function frameShown(frame)
		if not frame or not frame.IsShown then return false end
		local ok, shown = pcall(frame.IsShown, frame)
		if not ok or IsSecret(shown) then return false end
		return shown and true or false
	end

	local function isBagButton(frame)
		if not frame then return false end
		if frame.BGR then return true end
		if frame.GetBagID then return true end
		local ok, kind = pcall(frame.GetObjectType, frame)
		return ok and kind == "ItemButton"
	end

	local function hookButton(button)
		if not button or not button.SetItemDetails or not hooksecurefunc or button.gearBetterDetailsHook then return end
		button.gearBetterDetailsHook = true
		pcall(hooksecurefunc, button, "SetItemDetails", function(markedButton)
			if C_Timer and C_Timer.After then
				C_Timer.After(0, function() MarkBagButton(markedButton) end)
			else
				MarkBagButton(markedButton)
			end
		end)
	end

	local function buttonVisible(button)
		if not button or not button.IsShown then return false end
		local ok, shown = pcall(button.IsShown, button)
		if not ok then return false end
		-- Forever can hide the shown flag. A listed bag button still gets marked.
		if IsSecret(shown) then return true end
		return shown and true or false
	end

	local function consider(button)
		if not button or seen[button] or not isBagButton(button) or not buttonVisible(button) then return end
		seen[button] = true
		hookButton(button)
		local bag, slot = bagSlot(button)
		local itemId = button.BGR and Num(button.BGR.itemID)
		buttons = buttons + 1
		if MarkBagButton(button, buttonLink(button, bag, slot), itemId) then
			marked = marked + 1
		end
	end

	local function markList(list)
		if type(list) ~= "table" then return end
		for i = 1, #list do consider(list[i]) end
	end

	local function markLayouts(layouts)
		if type(layouts) ~= "table" then return 0 end
		local count = 0
		for i = 1, #layouts do
			local layout = layouts[i]
			if layout then
				count = count + 1
				markList(layout.buttons)
			end
		end
		return count
	end

	local function walk(frame, depth)
		if not frame or depth > 20 or not frame.GetChildren then return end
		consider(frame)
		local ok, kids = pcall(function() return { frame:GetChildren() } end)
		if ok and kids then
			for i = 1, #kids do walk(kids[i], depth + 1) end
		end
	end

	local function markPool(pool)
		if not pool then return false end
		local found = false
		local function take(button)
			if button then
				found = true
				consider(button)
			end
		end
		if pool.EnumerateActive then
			local ok, iter, state, first = pcall(pool.EnumerateActive, pool)
			if ok and iter then
				for button in iter, state, first do take(button) end
			end
		end
		if not found and type(pool.activeObjects) == "table" then
			for button in pairs(pool.activeObjects) do take(button) end
		end
		if not found and pool.EnumeratePools then
			local ok, iter, state, first = pcall(pool.EnumeratePools, pool)
			if ok and iter then
				for inner in iter, state, first do
					if inner and inner.EnumerateActive then
						local innerOk, innerIter, innerState, innerFirst = pcall(inner.EnumerateActive, inner)
						if innerOk and innerIter then
							for button in innerIter, innerState, innerFirst do take(button) end
						end
					end
				end
			end
		end
		return found and buttons > 0
	end

	local bagFrame = FindBagFrame and FindBagFrame() or nil
	local layouts = 0
	if bagFrame then
		layouts = markLayouts(bagFrame.LiveLayouts)
		if buttons == 0 then layouts = math.max(layouts, markLayouts(bagFrame.activeLayouts)) end
		if buttons == 0 and bagFrame.Container then
			layouts = math.max(layouts, markLayouts(bagFrame.Container.Layouts))
		end
		if bagFrame.Container and bagFrame.Container.BagLive then
			markList(bagFrame.Container.BagLive.buttons)
		end
		if type(bagFrame.CollapsingBags) == "table" then
			for _, section in pairs(bagFrame.CollapsingBags) do
				if type(section) == "table" and section.live then
					markList(section.live.buttons)
				end
			end
		end
		if buttons == 0 then markPool(bagFrame.liveItemButtonPool) end
	end
	for i = 1, 13 do
		local frame = _G["ContainerFrame" .. i]
		if frameShown(frame) then
			local bag = frame.GetID and Num(frame:GetID())
			local size = frame.size or 0
			for slot = 1, size do
				local button = _G[frame:GetName() .. "Item" .. slot]
				consider(button)
				if button and not seen[button] then
					buttons = buttons + 1
					if MarkBagButton(button, buttonLink(button, bag, slot)) then
						marked = marked + 1
					end
				end
			end
		end
	end
	GearBetterMarkInfo = { buttons = buttons, marked = marked, frame = bagFrame and true or false, layouts = layouts }
end

local function RegisterBaganatorUpgrade()
	if not Baganator or not Baganator.API or not Baganator.API.RegisterUpgradePlugin then return end
	if GearBetterBaganatorUpgrade then return end
	GearBetterBaganatorUpgrade = true
	Baganator.API.RegisterUpgradePlugin("Gear Better", "gear_better", function(itemLink)
		return LinkIsUpgrade(itemLink)
	end)
	if Baganator.API.RegisterCornerWidget and not GearBetterBaganatorCorner then
		GearBetterBaganatorCorner = true
		pcall(Baganator.API.RegisterCornerWidget, "Gear Better", "gear_better", function()
			-- The bag badge already draws the check. A second corner check doubled the mark.
			return false
		end, function()
			local check = CreateFrame("Frame")
			check:SetSize(16, 16)
			local tex = check:CreateTexture(nil, "OVERLAY")
			tex:SetAllPoints()
			tex:SetTexture("Interface\\RaidFrame\\ReadyCheck-Ready")
			return check
		end, { corner = "top_left", priority = 1 }, true)
	end
	local function hookMixin(mixin)
		if not mixin or not mixin.SetItemDetails or not hooksecurefunc or mixin.gearBetterDetailsHook then return end
		mixin.gearBetterDetailsHook = true
		hooksecurefunc(mixin, "SetItemDetails", function(button)
			if C_Timer and C_Timer.After then
				C_Timer.After(0, function()
					if not GearBetterBest then pcall(Refresh) end
					MarkBagButton(button)
				end)
			end
		end)
	end
	-- Forever bags use the retail button. The classic mixin exists too, so hook both.
	hookMixin(_G.BaganatorRetailLiveContainerItemButtonMixin)
	hookMixin(_G.BaganatorClassicLiveContainerItemButtonMixin)
	hookMixin(_G.BaganatorRetailCachedItemButtonMixin)
	hookMixin(_G.BaganatorClassicCachedItemButtonMixin)
	if Baganator.CallbackRegistry and not GearBetterBaganatorShow then
		GearBetterBaganatorShow = true
		pcall(Baganator.CallbackRegistry.RegisterCallback, Baganator.CallbackRegistry, "BagShow", function()
			QueueRefresh()
		end)
	end
	if Baganator.API.RequestItemButtonsRefresh then
		pcall(Baganator.API.RequestItemButtonsRefresh)
	end
end

local function ScanText()
	local scan = GearBetterScan or {}
	return string.format("bags %d  upgrades %d", scan.bags or 0, scan.upgrades or 0)
end

MarkText = function()
	local info = GearBetterMarkInfo or {}
	local text = string.format("buttons %d  marked %d", info.buttons or 0, info.marked or 0)
	if (info.buttons or 0) == 0 then
		text = text .. (info.frame and "  frame yes" or "  frame no")
		text = text .. "  layouts " .. tostring(info.layouts or 0)
	end
	return text
end

local function LogScan()
	if not NoteBagStep then return end
	NoteBagStep("refresh", ScanText())
	local best = GearBetterBest or {}
	for slot, entry in pairs(best) do
		local cmp = entry.cmp or {}
		local name = cmp.item and cmp.item.name or entry.link or "?"
		NoteBagStep("best " .. tostring(slot), string.format("%s  %+.2f", name, cmp.delta or 0))
	end
	local misses = GearBetterScan and GearBetterScan.misses or {}
	for i = 1, #misses do
		local miss = misses[i]
		NoteBagStep("below cutoff " .. tostring(miss.slot or "-"), string.format("%s  %+.2f", miss.name or miss.link or "?", miss.delta or 0))
	end
end

local function MarkOpenBags()
	WatchBagFrames(true)
	if not BackpackShown() then
		GearBetterBagOpen = nil
		return
	end
	if GearBetterBagOpen then return end
	GearBetterBagOpen = true
	if NoteBagStep then NoteBagStep("bag opened", "refresh, then mark") end
	local ok, err = pcall(Refresh)
	if NoteBagStep then
		if ok then LogScan() else NoteBagStep("refresh error", tostring(err)) end
	end
	local markOk, markErr = pcall(GearBetterMarkBags)
	if NoteBagStep then
		if markOk then NoteBagStep("mark bags", MarkText()) else NoteBagStep("mark error", tostring(markErr)) end
	end
	if C_Timer and C_Timer.After and (not GearBetterMarkInfo or (GearBetterMarkInfo.buttons or 0) == 0) then
		C_Timer.After(0.35, function()
			if not BackpackShown() then return end
			local againOk, againErr = pcall(GearBetterMarkBags)
			if not NoteBagStep then return end
			if againOk then NoteBagStep("mark bags retry", MarkText()) else NoteBagStep("mark error", tostring(againErr)) end
		end)
	end
end

-- Walking every global is costly. Only Baganator makes these frames, and an
-- empty result is kept for a while so the bag watch does not rescan each tick.
local function BagFrameNames(force)
	local names = GearBetterBagFrameNames
	if names and #names > 0 then return names end
	names = names or {}
	GearBetterBagFrameNames = names
	local loaded = _G.Baganator
	if not loaded then
		local check = (C_AddOns and C_AddOns.IsAddOnLoaded) or IsAddOnLoaded
		if check then loaded = check("Baganator") end
	end
	if not loaded then return names end
	local now = GetTime()
	if not force and GearBetterBagScanAt and now - GearBetterBagScanAt < 5 then return names end
	GearBetterBagScanAt = now
	for name in pairs(_G) do
		if type(name) == "string" and (name:find("Baganator_CategoryViewBackpackViewFrame", 1, true) or name:find("Baganator_SingleViewBackpackViewFrame", 1, true)) then
			names[#names + 1] = name
		end
	end
	GearBetterBagFrameNames = names
	return names
end

local function FrameVisible(frame)
	if not frame then return false end
	local fn = frame.IsVisible or frame.IsShown
	if not fn then return false end
	local ok, vis = pcall(fn, frame)
	if not ok or IsSecret(vis) then return false end
	return vis and true or false
end

local function FrameScore(frame)
	if not FrameVisible(frame) then return 0 end
	local score = 1
	if type(frame.LiveLayouts) == "table" and #frame.LiveLayouts > 0 then score = score + 4 end
	if type(frame.activeLayouts) == "table" and #frame.activeLayouts > 0 then score = score + 2 end
	local bagLive = frame.Container and frame.Container.BagLive
	if bagLive and type(bagLive.buttons) == "table" and #bagLive.buttons > 0 then score = score + 3 end
	return score
end

FindBagFrame = function()
	local best, bestScore = nil, 0
	local cached = GearBetterBagFrame
	local cachedScore = FrameScore(cached)
	if cachedScore >= 5 then return cached end
	local names = BagFrameNames()
	for i = 1, #names do
		local frame = _G[names[i]]
		local score = FrameScore(frame)
		if score > bestScore then
			best, bestScore = frame, score
		end
	end
	if best then GearBetterBagFrame = best end
	return best
end

function WatchBagFrames(force)
	local function hook(frame)
		if not frame or not frame.HookScript or frame.gearBetterBagHook then return end
		frame.gearBetterBagHook = true
		pcall(frame.HookScript, frame, "OnShow", MarkOpenBags)
	end
	local names = BagFrameNames(force)
	for i = 1, #names do
		hook(_G[names[i]])
	end
	for i = 1, 13 do
		hook(_G["ContainerFrame" .. i])
	end
end

BackpackShown = function()
	if FindBagFrame() then return true end
	for i = 1, 13 do
		local frame = _G["ContainerFrame" .. i]
		if frame and frame.IsShown and frame:IsShown() then return true end
	end
	return false
end

local function StartBagWatch()
	if GearBetterBagWatch then return end
	local watch = CreateFrame("Frame")
	GearBetterBagWatch = watch
	local wasShown = false
	local waited = 0
	watch:SetScript("OnUpdate", function(_, elapsed)
		waited = waited + (elapsed or 0)
		if waited < 0.1 then return end
		waited = 0
		if not GearBetterBagFrame then WatchBagFrames() end
		local shown = BackpackShown()
		if shown and not wasShown then MarkOpenBags() end
		if not shown then GearBetterBagOpen = nil end
		wasShown = shown
	end)
end

local function AddTip(tt, link)
	if not tt or not link or tt.gearBetterLink == link then return end
	local classFile, _, level = PlayerBits()
	local weights = GearBetterWeights.For(classFile, CurrentBuild(), level)
	local cmp = CompareLink(link, weights, classFile, level)
	if not cmp or not cmp.item then return end
	if not cmp.slot and not cmp.item.equipLoc then return end
	tt.gearBetterLink = link
	local build = GearBetterWeights.Label(CurrentBuild())
	if not cmp.usable then
		if cmp.why == "level" and cmp.item.reqLevel then
			tt:AddLine(string.format("Gear Better: wearable at level %d", cmp.item.reqLevel), 0.7, 0.7, 0.7)
		end
		return
	end
	if cmp.better then
		tt:AddLine(string.format("Gear Better: upgrade for %s  +%.1f", build, cmp.delta), 0.3, 0.95, 0.45)
	else
		tt:AddLine(string.format("Gear Better: not an upgrade for %s  %.1f", build, cmp.delta), 0.65, 0.65, 0.65)
	end
end

local function HookTips()
	if TooltipDataProcessor and TooltipDataProcessor.AddTooltipPostCall and Enum and Enum.TooltipDataType then
		TooltipDataProcessor.AddTooltipPostCall(Enum.TooltipDataType.Item, function(tt, data)
			if tt ~= GameTooltip and tt ~= ItemRefTooltip then return end
			local link = data and Plain(data.hyperlink)
			if not link and tt.GetItem then
				local _, itemLink = tt:GetItem()
				link = Plain(itemLink)
			end
			AddTip(tt, link)
		end)
	end
	GameTooltip:HookScript("OnTooltipCleared", function(self) self.gearBetterLink = nil end)
end

local function JsonEscape(text)
	text = tostring(text)
	text = text:gsub("\\", "\\\\"):gsub("\"", "\\\""):gsub("\n", "\\n"):gsub("\r", "\\r"):gsub("\t", "\\t"):gsub("|", "\\u007c")
	return text
end

local function JsonValue(value, indent)
	local kind = type(value)
	if value == nil then return "null" end
	if kind == "boolean" then return value and "true" or "false" end
	if kind == "number" then return tostring(value) end
	if kind == "string" then return "\"" .. JsonEscape(value) .. "\"" end
	if kind ~= "table" then return "\"" .. JsonEscape(tostring(value)) .. "\"" end
	local nextIndent = indent .. "  "
	local count = 0
	local array = true
	for key in pairs(value) do
		count = count + 1
		if type(key) ~= "number" then array = false end
	end
	if array then
		for i = 1, count do
			if value[i] == nil then array = false break end
		end
	end
	if count == 0 then return array and "[]" or "{}" end
	local lines = {}
	if array then
		for i = 1, count do
			lines[#lines + 1] = nextIndent .. JsonValue(value[i], nextIndent)
		end
		return "[\n" .. table.concat(lines, ",\n") .. "\n" .. indent .. "]"
	end
	local keys = {}
	for key in pairs(value) do keys[#keys + 1] = key end
	table.sort(keys, function(a, b) return tostring(a) < tostring(b) end)
	for i = 1, #keys do
		local key = keys[i]
		lines[#lines + 1] = nextIndent .. "\"" .. JsonEscape(tostring(key)) .. "\": " .. JsonValue(value[key], nextIndent)
	end
	return "{\n" .. table.concat(lines, ",\n") .. "\n" .. indent .. "}"
end

local function SafeCopy(value)
	if IsSecret(value) then return "<secret>" end
	local kind = type(value)
	if kind == "nil" or kind == "boolean" or kind == "number" or kind == "string" then return value end
	if kind ~= "table" then return tostring(value) end
	local out = {}
	for key, child in pairs(value) do
		if not IsSecret(key) then
			local outKey = key
			if type(key) ~= "number" and type(key) ~= "string" then outKey = tostring(key) end
			out[outKey] = SafeCopy(child)
		end
	end
	return out
end

local function LinkParts(link)
	local itemString = type(link) == "string" and link:match("|H(item:[^|]+)|h")
	if not itemString then return nil end
	local parts = {}
	for piece in (itemString .. ":"):gmatch("(.-):") do
		parts[#parts + 1] = piece
	end
	return {
		itemString = itemString,
		itemId = tonumber(parts[2]),
		enchantId = tonumber(parts[3]),
		gem1 = tonumber(parts[4]),
		gem2 = tonumber(parts[5]),
		gem3 = tonumber(parts[6]),
		gem4 = tonumber(parts[7]),
		suffixId = tonumber(parts[8]),
		uniqueId = tonumber(parts[9]),
		linkLevel = tonumber(parts[10]),
		specializationId = tonumber(parts[11]),
		upgradeId = tonumber(parts[12]),
		instanceDifficultyId = tonumber(parts[13]),
		numBonusIds = tonumber(parts[14]),
		raw = parts,
	}
end

local function FullItemInfo(linkOrId)
	local getter = (C_Item and C_Item.GetItemInfo) or GetItemInfo
	if type(getter) ~= "function" or IsSecret(linkOrId) then return nil end
	local ok, name, link, quality, ilvl, reqLevel, itemType, subclass, stack, equipLoc, texture, sellPrice, classId, subclassId, bindType, expansionId, setId, crafting, description = pcall(getter, linkOrId)
	if not ok or not Plain(name) then return nil end
	return {
		name = Plain(name),
		link = Plain(link),
		quality = Num(quality),
		itemLevel = Num(ilvl),
		reqLevel = Num(reqLevel),
		itemType = Plain(itemType),
		subclass = Plain(subclass),
		stackCount = Num(stack),
		equipLoc = Plain(equipLoc),
		texture = Num(texture) or Plain(texture),
		sellPrice = Num(sellPrice),
		classId = Num(classId),
		subclassId = Num(subclassId),
		bindType = Num(bindType),
		expansionId = Num(expansionId),
		setId = Num(setId),
		isCraftingReagent = Plain(crafting),
		description = Plain(description),
	}
end

local function TooltipLines(link)
	if not scanTip then
		scanTip = CreateFrame("GameTooltip", "GearBetterScanTip", nil, "GameTooltipTemplate")
	end
	scanTip:SetOwner(UIParent, "ANCHOR_NONE")
	scanTip:ClearLines()
	if not pcall(scanTip.SetHyperlink, scanTip, link) then return nil end
	local lines = {}
	for i = 1, scanTip:NumLines() do
		local left = _G["GearBetterScanTipTextLeft" .. i]
		local right = _G["GearBetterScanTipTextRight" .. i]
		lines[#lines + 1] = {
			left = left and Plain(left:GetText()) or nil,
			right = right and Plain(right:GetText()) or nil,
		}
	end
	return lines
end

local function FindBagItem(itemId, link)
	if not itemId or not C_Container then return nil end
	local last = NUM_BAG_SLOTS or 4
	for bag = 0, last do
		local slots = C_Container.GetContainerNumSlots(bag) or 0
		for slot = 1, slots do
			local info = C_Container.GetContainerItemInfo(bag, slot)
			if type(info) == "table" and not IsSecret(info) then
				local same = Num(info.itemID) == itemId
				if same and (not link or Plain(info.hyperlink) == link or true) then
					return {
						bag = bag,
						slot = slot,
						itemID = Num(info.itemID),
						stackCount = Num(info.stackCount),
						quality = Num(info.quality),
						hyperlink = Plain(info.hyperlink),
						isBound = Plain(info.isBound),
						hasLoot = Plain(info.hasLoot),
						isLocked = IsSecret(info.isLocked) and "<secret>" or Plain(info.isLocked),
					}
				end
			end
		end
	end
	return nil
end

local function BuildCompare(link)
	local classFile, _, level = PlayerBits()
	local build = CurrentBuild()
	local wearable, why = CanUse(link, classFile, level)
	local compare = {
		wearable = wearable and true or false,
		build = build,
		level = level,
	}
	if not wearable then compare.why = why end
	if not wearable then return compare end
	local weights = GearBetterWeights.For(classFile, build, level)
	local cmp = CompareLink(link, weights, classFile, level)
	if not cmp or not cmp.usable then
		compare.wearable = false
		compare.why = cmp and cmp.why or "unreadable"
		return compare
	end
	local wornName
	if cmp.wornLink then
		wornName = ItemInfo(cmp.wornLink)
	end
	compare.slot = cmp.slot
	compare.candidate = {
		name = cmp.item and cmp.item.name or nil,
		score = cmp.score,
		armor = cmp.item and cmp.item.stats and cmp.item.stats.armor or nil,
	}
	compare.worn = cmp.wornLink and {
		name = wornName,
		link = cmp.wornLink,
		score = cmp.worn,
	} or nil
	compare.wornScore = cmp.worn
	compare.delta = cmp.delta
	compare.better = (cmp.delta or 0) > 0
	return compare
end

local function ShortItem(capture)
	local info = capture.itemInfo or {}
	local stats = capture.stats or {}
	return string.format(
		"%s  id %s  %s  ilvl %s  armor %s  req %s",
		info.name or capture.link or "?",
		tostring(capture.linkParts and capture.linkParts.itemId or "?"),
		tostring(capture.slot or info.equipLoc or "-"),
		tostring(info.itemLevel or "-"),
		tostring(stats.RESISTANCE0_NAME or "-"),
		tostring(info.reqLevel or "-")
	)
end

local function FillLootRow(entry)
	if not entry or entry.source == "bag" or entry.step then return end
	local info = FullItemInfo(entry.link)
	local stats
	if C_Item and C_Item.GetItemStats then
		local ok, raw = pcall(C_Item.GetItemStats, entry.link)
		if ok then stats = SafeCopy(raw) end
	end
	if not stats and GetItemStats then
		local ok, raw = pcall(GetItemStats, entry.link)
		if ok then stats = SafeCopy(raw) end
	end
	local classFile, raceFile, level = PlayerBits()
	entry.ready = info ~= nil
	entry.name = info and info.name or entry.name
	entry.link = (info and info.link) or entry.link
	entry.slot = info and SLOT_OF[info.equipLoc or ""] or entry.slot
	entry.capture = {
		seq = entry.seq,
		time = entry.time,
		qty = entry.qty,
		ready = entry.ready,
		link = entry.link,
		linkParts = LinkParts(entry.link),
		chat = entry.chat,
		itemInfo = info,
		stats = stats,
		gearQuest = SafeCopy(GearQuestRow(entry.id)),
		tooltip = info and TooltipLines(entry.link) or nil,
		bag = FindBagItem(entry.id, entry.link),
		slot = entry.slot,
		player = {
			name = Plain(UnitName("player")),
			class = classFile,
			race = raceFile,
			level = level,
			build = CurrentBuild(),
		},
	}
	if info then
		entry.capture.compare = BuildCompare(entry.link)
	else
		entry.capture.compare = { wearable = false, why = "loading" }
		RequestItem(entry.id)
	end
end

local function LootJson()
	EnsureDB()
	local rows = {}
	for i = 1, #lootLog do
		local capture = lootLog[i].capture or { seq = lootLog[i].seq, ready = false }
		local compare = capture.compare
		local loading = compare and compare.why == "loading"
		local wearable = compare and compare.wearable
		local source = capture.source or lootLog[i].source
		local questRow = source == "quest reward" or source == "quest offer" or source == "bag"
		if questRow or not (db.hideUnwearable and wearable == false and not loading) then
			rows[#rows + 1] = capture
		end
	end
	if not db.shortItems then return JsonValue(rows, "") end
	local lines = {}
	for i = 1, #rows do
		local capture = rows[i]
		if capture.source == "bag" or capture.step then
			lines[#lines + 1] = string.format("%s  %s  %s", capture.time or "", capture.step or "bag", capture.detail or "")
		else
		local compare = capture.compare or {}
		local info = capture.itemInfo or {}
		local worn = compare.worn and compare.worn.name or (compare.wearable and "empty slot" or "-")
		local verdict = "skip"
		if compare.why == "loading" then
			verdict = "loading"
		elseif compare.wearable and Plain(compare.better) then
			verdict = string.format("BETTER %+.1f", Num(compare.delta) or 0)
		elseif compare.wearable then
			verdict = string.format("worse %+.1f", Num(compare.delta) or 0)
		elseif compare.why then
			verdict = compare.why
		end
		lines[#lines + 1] = string.format(
			"%s  %s  %s  %s  vs %s  sell %s",
			capture.source or "loot",
			info.name or capture.link or "?",
			compare.slot or capture.slot or "-",
			verdict,
			worn,
			MoneyText(info.sellPrice)
		)
		end
	end
	if questPick then
		lines[#lines + 1] = ""
		lines[#lines + 1] = "Select this: " .. questPick
	end
	if #lines == 0 then return "No wearable rows." end
	return table.concat(lines, "\n")
end

local function BuildPanel()
	if panel then return panel end
	local f = CreateFrame("Frame", "GearBetterPanel", UIParent, "BackdropTemplate")
	f:SetClampedToScreen(true)
	EnsureDB()
	f:SetSize((db.panel and db.panel.w) or 640, (db.panel and db.panel.h) or 480)
	local pos = db.panel
	if pos and pos.point and pos.x and pos.y then
		f:SetPoint(pos.point, UIParent, pos.rel or pos.point, pos.x, pos.y)
	else
		f:SetPoint("CENTER", 220, 20)
	end
	BurroSkin.Paint(f)
	f:SetMovable(true)
	f:EnableMouse(true)
	f:RegisterForDrag("LeftButton")
	f:SetScript("OnDragStart", function(self) self:StartMoving() end)
	f:SetScript("OnDragStop", function(self)
		self:StopMovingOrSizing()
		local point, _, rel, x, y = self:GetPoint(1)
		if not point then return end
		EnsureDB()
		local shown = db.panel and db.panel.shown
		db.panel = { point = point, rel = rel, x = x, y = y, w = self:GetWidth(), h = self:GetHeight(), shown = shown }
		self:ClearAllPoints()
		self:SetPoint(point, UIParent, rel or point, x, y)
	end)
	f:Hide()

	local title = f:CreateFontString(nil, "OVERLAY", "GameFontNormal")
	title:SetPoint("TOPLEFT", 12, -10)
	title:SetText("Gear Better  debug")
	BurroSkin.Ink(title, "heading")
	f.title = title

	local sub = f:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
	sub:SetPoint("TOPLEFT", 12, -28)
	sub:SetText("Feed is empty.")
	BurroSkin.Ink(sub, "muted")
	f.sub = sub

	local close = BurroSkin.Mark(f, "x")
	close:SetPoint("TOPRIGHT", -8, -8)
	close:SetScript("OnClick", function()
		f:Hide()
		EnsureDB()
		db.panel = db.panel or {}
		db.panel.shown = false
	end)

	local clear = BurroSkin.Button(f)
	clear:SetSize(64, 20)
	clear:SetPoint("RIGHT", close, "LEFT", -6, 0)
	clear:SetText("Clear")
	clear:SetScript("OnClick", function()
		lootLog = {}
		lootSeq = 0
		f:Refresh()
	end)

	local copy = BurroSkin.Button(f)
	copy:SetSize(64, 20)
	copy:SetPoint("RIGHT", clear, "LEFT", -6, 0)
	copy:SetText("Copy")
	copy:SetScript("OnClick", function()
		f.box:SetFocus()
		f.box:HighlightText()
		Print("JSON selected. Ctrl+C copies it.")
	end)

	local filter = BurroSkin.Button(f)
	filter:SetSize(78, 20)
	filter:SetPoint("RIGHT", copy, "LEFT", -6, 0)
	f.filter = filter
	filter:SetScript("OnClick", function()
		EnsureDB()
		db.hideUnwearable = not db.hideUnwearable
		f:Refresh()
	end)

	local short = BurroSkin.Button(f)
	short:SetSize(64, 20)
	short:SetPoint("RIGHT", filter, "LEFT", -6, 0)
	f.short = short
	short:SetScript("OnClick", function()
		EnsureDB()
		db.shortItems = not db.shortItems
		f:Refresh()
	end)
	BurroSkin.FitHeader(f, {
		title = title,
		close = close,
		buttons = { short, filter, copy, clear },
		titleMin = 130,
	})

	local scroll = CreateFrame("ScrollFrame", "GearBetterDebugScroll", f, "UIPanelScrollFrameTemplate")
	scroll:SetPoint("TOPLEFT", 12, -52)
	scroll:SetPoint("BOTTOMRIGHT", -32, 12)

	local box = CreateFrame("EditBox", nil, scroll)
	box:SetMultiLine(true)
	box:SetFontObject(GameFontHighlightSmall)
	box:SetTextColor(BurroSkin.text[1], BurroSkin.text[2], BurroSkin.text[3])
	box:SetWidth(580)
	f:SetScript("OnSizeChanged", function(self)
		if self.box then self.box:SetWidth(math.max(200, self:GetWidth() - 60)) end
	end)
	box:SetAutoFocus(false)
	box:SetMaxLetters(50000)
	box:SetScript("OnEscapePressed", function(self) self:ClearFocus() end)
	box:SetScript("OnTextChanged", function(self)
		local _, fontHeight = self:GetFont()
		local lines = 1
		for _ in (self:GetText() or ""):gmatch("\n") do lines = lines + 1 end
		self:SetHeight(math.max(400, lines * ((fontHeight or 12) + 2)))
		scroll:UpdateScrollChildRect()
	end)
	scroll:SetScrollChild(box)
	f.box = box

	function f:Refresh()
		EnsureDB()
		self.filter:SetText(db.hideUnwearable and "Wearable" or "All items")
		self.short:SetText(db.shortItems and "Short" or "Full")
		local text
		if #lootLog == 0 then
			text = "Feed is empty.\nOpen bags, loot, a quest reward, or a vendor fills this."
		else
			local ok, json = pcall(LootJson)
			text = ok and json or ("Feed error: " .. tostring(json))
		end
		local counts = {}
		for i = 1, #lootLog do
			local capture = lootLog[i].capture
			local source = (capture and capture.source) or lootLog[i].source or "loot"
			counts[source] = (counts[source] or 0) + 1
		end
		local bits = {}
		for _, source in ipairs({ "bag", "loot", "quest reward", "quest offer", "vendor" }) do
			if counts[source] then
				bits[#bits + 1] = counts[source] .. " " .. source
			end
		end
		self.sub:SetText((#bits > 0 and table.concat(bits, " · ") or "Feed is empty.") .. (db.shortItems and ". One line per item." or ". Comparison is in compare."))
		if #lootLog > 0 and (text == "[]" or text == "") then
			self.sub:SetText(table.concat(bits, " · ") .. ". Wearable filter hid every row. Click Wearable to show all.")
		end
		self.pendingJson = nil
		local range = scroll:GetVerticalScrollRange()
		local current = scroll:GetVerticalScroll()
		local stick = true
		if not IsSecret(range) and not IsSecret(current) and type(range) == "number" and type(current) == "number" then
			stick = range <= 0 or (range - current) <= 12
		end
		local ok, err = pcall(self.box.SetText, self.box, text)
		if not ok then
			self.box:SetText("Feed error: " .. tostring(err))
		end
		scroll:UpdateScrollChildRect()
		local function place()
			if stick then
				local bottom = scroll:GetVerticalScrollRange()
				if not IsSecret(bottom) and type(bottom) == "number" then
					scroll:SetVerticalScroll(bottom)
					local bar = _G.GearBetterDebugScrollScrollBar
					if bar and bar.SetValue then bar:SetValue(bottom) end
				end
			elseif not IsSecret(current) and type(current) == "number" then
				scroll:SetVerticalScroll(current)
			end
		end
		place()
		if C_Timer and C_Timer.After then C_Timer.After(0, place) end
	end

	box:SetScript("OnEditFocusLost", function()
		if f.pendingJson then f:Refresh() end
	end)

	BurroSkin.Resize(f, {
		minW = 420,
		minH = 280,
		resetW = 640,
		resetH = 480,
		onStop = function(frame, w, h)
			EnsureDB()
			db.panel = db.panel or {}
			db.panel.w = w
			db.panel.h = h
			local point, _, rel, x, y = frame:GetPoint(1)
			if point then
				db.panel.point, db.panel.rel, db.panel.x, db.panel.y = point, rel, x, y
			end
		end,
	})
	panel = f
	return f
end

local function PanelIsShown()
	if not panel then return false end
	local ok, shown = pcall(panel.IsShown, panel)
	if not ok or IsSecret(shown) then return false end
	return shown and true or false
end

local function RememberPanel(shown)
	EnsureDB()
	db.panel = db.panel or {}
	db.panel.shown = shown and true or false
end

local function ShowDebug(force)
	EnsureDB()
	if db.panel and db.panel.shown == false then return end
	if not force and not PanelIsShown() then return end
	local f = BuildPanel()
	local pos = db.panel
	if pos and pos.point and pos.x and pos.y then
		f:ClearAllPoints()
		f:SetPoint(pos.point, UIParent, pos.rel or pos.point, pos.x, pos.y)
	end
	f:Show()
	RememberPanel(true)
	if f.box then f.box:ClearFocus() end
	f:Refresh()
end

NoteBagStep = function(step, detail)
	EnsureDB()
	if not db or not db.debug then return end
	lootSeq = lootSeq + 1
	local stamp = date and date("%H:%M:%S") or nil
	local entry = {
		seq = lootSeq,
		time = stamp,
		source = "bag",
		step = step,
		detail = detail,
		capture = {
			seq = lootSeq,
			time = stamp,
			source = "bag",
			step = step,
			detail = detail,
			ready = true,
		},
	}
	lootLog[#lootLog + 1] = entry
	if #lootLog > 80 then table.remove(lootLog, 1) end
	if GearBetterDebugQueued then return end
	GearBetterDebugQueued = true
	if C_Timer and C_Timer.After then
		C_Timer.After(0, function()
			GearBetterDebugQueued = nil
			ShowDebug()
		end)
	else
		GearBetterDebugQueued = nil
		ShowDebug()
	end
end

local function NoteLoot(msg, ...)
	if type(msg) ~= "string" then return end
	local plain = msg:gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", "")
	if not plain:find("You receive", 1, true) then return end
	local link = msg:match("(|c%x+|Hitem:.-|h.-|h|r)") or msg:match("(|Hitem:.-|h.-|h)")
	if not link then return end
	local qty = tonumber(plain:match("x(%d+)")) or 1
	local sender, language, channel, _, flags, zoneChannel, channelIndex, channelBase, languageId, lineId, guid = ...
	lootSeq = lootSeq + 1
	local entry = {
		seq = lootSeq,
		time = date and date("%H:%M:%S") or nil,
		link = link,
		id = tonumber(link:match("item:(%d+)")),
		qty = qty,
		chat = {
			message = msg,
			plain = plain,
			sender = Plain(sender),
			language = Plain(language),
			channel = Plain(channel),
			flags = Plain(flags),
			zoneChannel = Num(zoneChannel),
			channelIndex = Num(channelIndex),
			channelBase = Plain(channelBase),
			languageId = Num(languageId),
			lineId = Num(lineId),
			guid = Plain(guid),
		},
	}
	local ok, err = pcall(FillLootRow, entry)
	if not ok then
		entry.capture = entry.capture or { seq = entry.seq, link = entry.link }
		entry.capture.error = tostring(err)
	end
	lootLog[#lootLog + 1] = entry
	if #lootLog > 80 then table.remove(lootLog, 1) end
	ShowDebug()
end

local lastOfferKey
local lastOfferLinks = {}

local function NoteOffer(source, link, extra)
	if type(link) ~= "string" or link == "" or IsSecret(link) then return end
	lootSeq = lootSeq + 1
	local entry = {
		seq = lootSeq,
		time = date and date("%H:%M:%S") or nil,
		link = link,
		id = tonumber(link:match("item:(%d+)")),
		qty = 1,
		source = source,
		offer = extra,
	}
	local ok, err = pcall(FillLootRow, entry)
	if not ok then
		entry.capture = entry.capture or { seq = entry.seq, link = entry.link }
		entry.capture.error = tostring(err)
	end
	if entry.capture then
		entry.capture.source = source
		if extra then entry.capture.offer = extra end
	end
	lootLog[#lootLog + 1] = entry
	if #lootLog > 80 then table.remove(lootLog, 1) end
end

local function RecordOffers(source, links, extra)
	if not db or not db.debug then return end
	if #links == 0 then return end
	local key = source .. ":" .. tostring(extra and extra.quest or "")
	if key ~= lastOfferKey then
		lastOfferKey = key
		lastOfferLinks = {}
	end
	local added = false
	for i = 1, #links do
		local link = links[i]
		if link and not lastOfferLinks[link] then
			lastOfferLinks[link] = true
			NoteOffer(source, link, extra)
			added = true
		end
	end
	if added then ShowDebug() end
end

local function QuestCount(fn)
	if type(fn) ~= "function" then return 0 end
	local ok, n = pcall(fn)
	return (ok and Num(n)) or 0
end

local function QuestOfferLinks()
	local links = {}
	if not GetQuestItemLink then return links end
	local function add(kind, count)
		count = Num(count) or 0
		for i = 1, count do
			local ok, link = pcall(GetQuestItemLink, kind, i)
			link = ok and Plain(link) or nil
			if type(link) == "string" then
				links[#links + 1] = link
			end
		end
	end
	add("choice", QuestCount(GetNumQuestChoices))
	add("reward", QuestCount(GetNumQuestRewards))
	return links
end

local function MerchantLinks()
	local links = {}
	if not GetMerchantNumItems or not GetMerchantItemLink then return links end
	local count = QuestCount(GetMerchantNumItems)
	for i = 1, count do
		local ok, link = pcall(GetMerchantItemLink, i)
		link = ok and Plain(link) or nil
		if type(link) == "string" then
			links[#links + 1] = link
		end
	end
	return links
end

function MoneyText(copper)
	copper = Num(copper)
	if not copper then return "-" end
	local gold = math.floor(copper / 10000)
	local silver = math.floor((copper % 10000) / 100)
	local rest = copper % 100
	if gold > 0 then return string.format("%dg %ds %dc", gold, silver, rest) end
	if silver > 0 then return string.format("%ds %dc", silver, rest) end
	return tostring(rest) .. "c"
end

local function EachQuestButton(fn)
	local seen = {}
	local function add(btn)
		if btn and not seen[btn] then
			seen[btn] = true
			fn(btn)
		end
	end
	local rewards = _G.QuestInfoRewardsFrame
	if rewards then
		if rewards.RewardButtons then
			for _, btn in ipairs(rewards.RewardButtons) do add(btn) end
		end
		for i = 1, 10 do
			add(rewards["QuestInfoItem" .. i])
			add(rewards["Item" .. i])
			add(_G["QuestInfoRewardsFrameQuestInfoItem" .. i])
		end
	end
	for i = 1, 10 do
		add(_G["QuestInfoItem" .. i])
		add(_G["QuestRewardItem" .. i])
	end
end

local function ClearQuestMarks()
	EachQuestButton(function(btn)
		if btn.gearBetterPick then btn.gearBetterPick:Hide() end
	end)
end

function PickMark(btn)
	if btn.gearBetterPick and btn.gearBetterPick.gearBetterFrame then
		return btn.gearBetterPick
	end
	if btn.gearBetterPick then btn.gearBetterPick:Hide() end
	local mark = CreateFrame("Frame", nil, btn)
	mark.gearBetterFrame = true
	mark:SetAllPoints(btn)
	mark:EnableMouse(false)
	if btn.GetFrameLevel then
		mark:SetFrameLevel(btn:GetFrameLevel() + 8)
	end
	local green = { 0.15, 0.95, 0.22, 1 }
	local function edge(p1, x1, y1, p2, x2, y2, width, height)
		local tex = mark:CreateTexture(nil, "OVERLAY")
		tex:SetColorTexture(green[1], green[2], green[3], green[4])
		tex:SetPoint(p1, mark, p1, x1, y1)
		tex:SetPoint(p2, mark, p2, x2, y2)
		if width then tex:SetWidth(width) end
		if height then tex:SetHeight(height) end
	end
	edge("TOPLEFT", -3, 3, "TOPRIGHT", 3, 3, nil, 3)
	edge("BOTTOMLEFT", -3, -3, "BOTTOMRIGHT", 3, -3, nil, 3)
	edge("TOPLEFT", -3, 3, "BOTTOMLEFT", -3, -3, 3, nil)
	edge("TOPRIGHT", 3, 3, "BOTTOMRIGHT", 3, -3, 3, nil)
	local check = mark:CreateTexture(nil, "OVERLAY")
	check:SetTexture("Interface\\RaidFrame\\ReadyCheck-Ready")
	check:SetSize(18, 18)
	check:SetPoint("TOPLEFT", mark, "TOPLEFT", -6, 6)
	mark:Hide()
	btn.gearBetterPick = mark
	return mark
end

local function ButtonItemId(btn)
	local link = Plain(rawget(btn, "link"))
	if not link and btn.GetItem then
		local ok, _, itemLink = pcall(btn.GetItem, btn)
		if ok then link = Plain(itemLink) end
	end
	if type(link) == "string" then return tonumber(link:match("item:(%d+)")) end
	return nil
end

local function QuestButtonLinks()
	local links = {}
	EachQuestButton(function(btn)
		local shown = false
		if btn.IsShown then
			local ok, value = pcall(btn.IsShown, btn)
			shown = ok and value and true or false
		end
		if not shown then return end
		local link = Plain(rawget(btn, "link"))
		if not link and btn.GetItem then
			local ok, _, itemLink = pcall(btn.GetItem, btn)
			if ok then link = Plain(itemLink) end
		end
		if type(link) == "string" then
			links[#links + 1] = link
		end
	end)
	return links
end

local function SellPrice(link)
	local info = FullItemInfo(link)
	if not info then return nil end
	return info.sellPrice
end

function MarkQuestChoices()
	questPick = nil
	ClearQuestMarks()
	if not GetQuestItemLink or not GetNumQuestChoices then return end
	local count = QuestCount(GetNumQuestChoices)
	if count <= 0 then return end

	local classFile, _, level = PlayerBits()
	local choices = {}
	local loading = false
	local winners = {}
	for i = 1, count do
		local ok, link = pcall(GetQuestItemLink, "choice", i)
		link = ok and Plain(link) or nil
		if type(link) == "string" then
			local wearable, why = CanUse(link, classFile, level)
			local compare = wearable and BuildCompare(link) or { wearable = false, why = why }
			local price = SellPrice(link)
			if why == "loading" or price == nil then loading = true end
			choices[i] = {
				index = i,
				id = tonumber(link:match("item:(%d+)")),
				link = link,
				name = ItemInfo(link) or link,
				wearable = wearable and true or false,
				better = compare.better and true or false,
				price = price,
			}
			if choices[i].wearable and choices[i].better then
				winners[i] = choices[i]
			end
		else
			loading = true
		end
	end

	local picks = {}
	local reason
	for i = 1, count do
		if winners[i] then
			picks[#picks + 1] = winners[i]
			reason = "upgrade"
		end
	end
	if #picks == 0 and (not loading or questMarkTries >= 10) then
		local best
		for i = 1, count do
			local choice = choices[i]
			if choice and choice.price ~= nil and (not best or choice.price > best.price) then
				best = choice
			end
		end
		if best then
			picks[1] = best
			reason = "best value"
		end
	end
	if #picks > 0 then
		local names = {}
		for i = 1, #picks do names[#names + 1] = picks[i].name or "?" end
		questPick = table.concat(names, ", ") .. " · " .. reason
	end

	local pickIds = {}
	for i = 1, #picks do
		if picks[i].id then pickIds[picks[i].id] = true end
	end

	local shownIndex = 0
	EachQuestButton(function(btn)
		if not (btn.IsShown and btn:IsShown()) then return end
		shownIndex = shownIndex + 1
		PickMark(btn)
		local kind = rawget(btn, "type")
		local index = Num(rawget(btn, "index"))
		if not index and btn.GetID then index = Num(btn:GetID()) end
		local id = ButtonItemId(btn)
		local show = false
		if kind ~= "reward" then
			if id and pickIds[id] then
				show = true
			elseif kind == "choice" and index and winners[index] then
				show = true
			elseif kind == "choice" and index and picks[1] and picks[1].index == index and reason == "best value" then
				show = true
			elseif (not kind or kind == "choice") and choices[shownIndex] then
				local choice = choices[shownIndex]
				if choice and ((choice.wearable and choice.better) or (reason == "best value" and picks[1] and picks[1].index == choice.index)) then
					show = true
				end
			end
		end
		btn.gearBetterPick:SetShown(show)
	end)

	if loading and questMarkTries < 10 and C_Timer and C_Timer.After then
		questMarkTries = questMarkTries + 1
		C_Timer.After(0.3, function()
			if QuestFrame and QuestFrame:IsShown() then MarkQuestChoices() end
		end)
	elseif not loading then
		questMarkTries = 0
	end
	if panel and panel:IsShown() and panel.Refresh then panel:Refresh() end
end

local function CaptureQuestOffers(kind)
	local title
	if GetTitleText then
		local ok, value = pcall(GetTitleText)
		if ok then title = Plain(value) end
	end
	questMarkTries = 0
	local links = QuestOfferLinks()
	if #links == 0 then links = QuestButtonLinks() end
	RecordOffers(kind, links, { quest = title })
	pcall(MarkQuestChoices)
end

local function OpenQuestFeed()
	if not (QuestFrame and QuestFrame.IsShown) then return end
	local ok, shown = pcall(QuestFrame.IsShown, QuestFrame)
	if not ok or not shown then return end
	local kind = "quest offer"
	if QuestFrameRewardPanel and QuestFrameRewardPanel.IsShown then
		local rewardOk, rewardShown = pcall(QuestFrameRewardPanel.IsShown, QuestFrameRewardPanel)
		if rewardOk and rewardShown then kind = "quest reward" end
	elseif QuestCount(GetNumQuestChoices) > 0 then
		kind = "quest reward"
	end
	CaptureQuestOffers(kind)
end

local function CaptureMerchant()
	RecordOffers("vendor", MerchantLinks(), nil)
end

local function RefreshLootRows()
	for i = 1, #lootLog do
		if lootLog[i].source ~= "bag" and not lootLog[i].step then
			local ok, err = pcall(FillLootRow, lootLog[i])
			if not ok then
				lootLog[i].capture = lootLog[i].capture or { seq = lootLog[i].seq }
				lootLog[i].capture.error = tostring(err)
			end
		end
	end
	if MarkQuestChoices and QuestFrame and QuestFrame:IsShown() then MarkQuestChoices() end
	if panel and panel:IsShown() then panel:Refresh() end
end

local function SetBuild(build)
	EnsureDB()
	local classFile = select(1, PlayerBits())
	local builds = GearBetterWeights.Builds(classFile)
	if not build or not builds or not builds[build] then
		Print("builds: " .. table.concat((function()
			local names = {}
			for id in pairs(builds or {}) do names[#names + 1] = id end
			table.sort(names)
			return names
		end)(), ", "))
		return
	end
	charDb.build = build
	Refresh()
	Print("build " .. GearBetterWeights.Label(build))
end

local function OnLoot(msg, ...)
	if db and db.debug then
		NoteLoot(msg, ...)
		return
	end
	if type(msg) ~= "string" then return end
	local link = msg:match("(|c%x+|Hitem:.-|h.-|h|r)") or msg:match("(|Hitem:.-|h.-|h)")
	if not link then return end
	local classFile, _, level = PlayerBits()
	local weights = GearBetterWeights.For(classFile, CurrentBuild(), level)
	local cmp = CompareLink(link, weights, classFile, level)
	if cmp and cmp.better then
		Print(string.format("upgrade %s  %s  +%.1f", cmp.slot, cmp.item.name or link, cmp.delta))
	end
end

SLASH_GEARBETTER1 = "/gb"
SLASH_GEARBETTER2 = "/gearbetter"
SlashCmdList.GEARBETTER = function(msg)
	msg = (msg or ""):lower():gsub("^%s+", ""):gsub("%s+$", "")
	if msg:sub(1, 5) == "build" then
		SetBuild(msg:match("^build%s+(%S+)"))
		return
	end
	local f = BuildPanel()
	if not (db and db.debug) then Refresh() end
	if PanelIsShown() then
		f:Hide()
		RememberPanel(false)
	else
		pcall(OpenQuestFeed)
		if MerchantFrame and MerchantFrame.IsShown then
			local ok, shown = pcall(MerchantFrame.IsShown, MerchantFrame)
			if ok and shown then pcall(CaptureMerchant) end
		end
		RememberPanel(true)
		f:Show()
		f:Refresh()
	end
end

local events = CreateFrame("Frame")
events:RegisterEvent("ADDON_LOADED")
events:RegisterEvent("PLAYER_LOGIN")
events:RegisterEvent("PLAYER_LEVEL_UP")
events:RegisterEvent("BAG_UPDATE")
events:RegisterEvent("PLAYER_EQUIPMENT_CHANGED")
pcall(events.RegisterEvent, events, "CHARACTER_POINTS_CHANGED")
events:RegisterEvent("CHAT_MSG_LOOT")
events:RegisterEvent("GET_ITEM_INFO_RECEIVED")
events:RegisterEvent("QUEST_DETAIL")
events:RegisterEvent("QUEST_COMPLETE")
events:RegisterEvent("QUEST_FINISHED")
events:RegisterEvent("MERCHANT_SHOW")
events:RegisterEvent("MERCHANT_UPDATE")
events:SetScript("OnEvent", function(_, event, arg1, ...)
	if event == "ADDON_LOADED" and arg1 == ADDON then
		EnsureDB()
		return
	end
	if event == "PLAYER_LOGIN" then
		EnsureDB()
		if db.debug and not (db.panel and db.panel.shown == false) then
			ShowDebug(true)
			Print("debug · loot window · /gb")
		elseif db.debug then
			Print("debug · loot window closed · /gb")
		else
			Print("ready · /gb · build " .. GearBetterWeights.Label(CurrentBuild()))
		end
		pcall(LoadGearQuestStats)
		pcall(HookTips)
		if QuestInfo_Display and hooksecurefunc then
			pcall(hooksecurefunc, "QuestInfo_Display", function()
				if C_Timer and C_Timer.After then
					C_Timer.After(0, MarkQuestChoices)
				else
					MarkQuestChoices()
				end
			end)
		end
		local ok, err = pcall(Refresh)
		if not ok then Print("bag mark error · " .. tostring(err)) end
		pcall(RegisterBaganatorUpgrade)
		pcall(WatchBagFrames)
		pcall(StartBagWatch)
		pcall(GearBetterMarkBags)
		if hooksecurefunc then
			pcall(hooksecurefunc, "ToggleBackpack", MarkOpenBags)
			pcall(hooksecurefunc, "ToggleBag", MarkOpenBags)
			pcall(hooksecurefunc, "OpenAllBags", MarkOpenBags)
			pcall(hooksecurefunc, "ToggleAllBags", MarkOpenBags)
		end
		if BackpackShown() then MarkOpenBags() end
		if db.debug and C_Timer and C_Timer.After then
			C_Timer.After(0.2, function()
				pcall(OpenQuestFeed)
				if MerchantFrame and MerchantFrame.IsShown then
					local shownOk, shown = pcall(MerchantFrame.IsShown, MerchantFrame)
					if shownOk and shown then pcall(CaptureMerchant) end
				end
			end)
		end
		return
	end
	if event == "CHAT_MSG_LOOT" then
		OnLoot(arg1, ...)
		QueueRefresh()
		return
	end
	if event == "QUEST_DETAIL" or event == "QUEST_COMPLETE" then
		local kind = event == "QUEST_COMPLETE" and "quest reward" or "quest offer"
		if C_Timer and C_Timer.After then
			C_Timer.After(0, function() pcall(CaptureQuestOffers, kind) end)
			C_Timer.After(0.25, function() pcall(CaptureQuestOffers, kind) end)
			C_Timer.After(0.6, function() pcall(CaptureQuestOffers, kind) end)
		else
			pcall(CaptureQuestOffers, kind)
		end
		return
	end
	if event == "QUEST_FINISHED" then
		questPick = nil
		ClearQuestMarks()
		return
	end
	if event == "MERCHANT_SHOW" or event == "MERCHANT_UPDATE" then
		if C_Timer and C_Timer.After then
			C_Timer.After(0, function() pcall(CaptureMerchant) end)
		else
			pcall(CaptureMerchant)
		end
		return
	end
	if event == "BAG_UPDATE" or event == "PLAYER_EQUIPMENT_CHANGED" then
		if db and db.debug then
			pcall(RefreshLootRows)
			if NoteBagStep and not GearBetterLogRefresh then
				NoteBagStep(event == "BAG_UPDATE" and "bag changed" or "gear changed", "refresh queued")
			end
			GearBetterLogRefresh = true
		end
		QueueRefresh()
		return
	end
	if db and db.debug and event == "GET_ITEM_INFO_RECEIVED" then
		pcall(RefreshLootRows)
		QueueRefresh()
		return
	end
	if event == "GET_ITEM_INFO_RECEIVED" and MarkQuestChoices and QuestFrame and QuestFrame:IsShown() then
		pcall(MarkQuestChoices)
		return
	end
	if event == "PLAYER_LOGIN" then return end
	QueueRefresh()
end)
