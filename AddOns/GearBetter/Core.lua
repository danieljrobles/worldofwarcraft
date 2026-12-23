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
	WARRIOR = { Cloth = 1, Leather = 1, Mail = 40, Plate = 40 },
	PALADIN = { Cloth = 1, Leather = 1, Mail = 40, Plate = 40 },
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
	if C_Item and C_Item.GetItemInfo then
		local name, link, quality, ilvl, reqLevel, _, subclass, _, equipLoc, _, _, classId, subclassId = C_Item.GetItemInfo(linkOrId)
		if name then
			return Plain(name), Plain(link), Num(quality), Num(ilvl), Num(reqLevel), Plain(subclass), Plain(equipLoc), Num(classId), Num(subclassId)
		end
	end
	if GetItemInfo then
		local name, link, quality, ilvl, reqLevel, _, subclass, _, equipLoc, _, _, classId, subclassId = GetItemInfo(linkOrId)
		if name then
			return Plain(name), Plain(link), Num(quality), Num(ilvl), Num(reqLevel), Plain(subclass), Plain(equipLoc), Num(classId), Num(subclassId)
		end
	end
	return nil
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

local function ScanWeapon(link)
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
	return GetInventoryItemLink("player", slotId)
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
		better = delta > 0.5,
	}
end

local function BagSlots()
	local bags = {}
	local last = NUM_BAG_SLOTS or 4
	for bag = 0, last do
		local slots = C_Container and C_Container.GetContainerNumSlots and C_Container.GetContainerNumSlots(bag) or 0
		for slot = 1, slots do
			local link = C_Container.GetContainerItemLink(bag, slot)
			if link then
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
	for _, entry in ipairs(BagSlots()) do
		local cmp = CompareLink(entry.link, weights, classFile, level)
		if cmp and cmp.better then
			entry.cmp = cmp
			upgrades[#upgrades + 1] = entry
			local prev = bestBySlot[cmp.slot]
			if not prev or cmp.delta > prev.cmp.delta then
				bestBySlot[cmp.slot] = entry
			end
		end
	end
	table.sort(upgrades, function(a, b) return a.cmp.delta > b.cmp.delta end)
	GearBetterBest = bestBySlot
	if panel and panel:IsShown() and panel.Refresh then panel:Refresh() end
end

local function QueueRefresh()
	if db and db.debug then return end
	if pending then return end
	pending = true
	C_Timer.After(0.2, function()
		pending = false
		Refresh()
		GearBetterMarkBags()
	end)
end

function GearBetterMarkBags()
	local function mark(button, bag, slot)
		if not button then return end
		local link = bag and slot and C_Container.GetContainerItemLink(bag, slot)
		local better = false
		if link then
			for i = 1, #upgrades do
				if upgrades[i].bag == bag and upgrades[i].slot == slot then
					better = true
					break
				end
			end
		end
		if better and not button.gearBetterMark then
			local markTex = button:CreateTexture(nil, "OVERLAY")
			markTex:SetSize(12, 12)
			markTex:SetPoint("TOPLEFT", button, "TOPLEFT", 1, -1)
			markTex:SetTexture("Interface\\Buttons\\WHITE8X8")
			markTex:SetVertexColor(0.25, 0.9, 0.4, 0.95)
			button.gearBetterMark = markTex
		end
		if button.gearBetterMark then
			button.gearBetterMark:SetShown(better)
		end
	end

	local function walk(frame, depth)
		if not frame or depth > 8 or not frame.GetChildren then return end
		if frame.GetBagID and frame.GetID and frame.icon then
			local bag = frame:GetBagID()
			local slot = frame:GetID()
			if type(bag) == "number" and type(slot) == "number" then
				mark(frame, bag, slot)
			end
		end
		local kids = { frame:GetChildren() }
		for i = 1, #kids do walk(kids[i], depth + 1) end
	end

	for i = 1, 4 do
		walk(_G["Baganator_CategoryViewBackpackViewFrame" .. i], 0)
		walk(_G["Baganator_SingleViewBackpackViewFrame" .. i], 0)
	end
	for i = 1, 13 do
		local frame = _G["ContainerFrame" .. i]
		if frame and frame:IsShown() then
			local bag = frame.GetID and frame:GetID()
			local size = frame.size or 0
			for slot = 1, size do
				mark(_G[frame:GetName() .. "Item" .. slot], bag, slot)
			end
		end
	end
end

local function AddTip(tt, link)
	if db and db.debug then return end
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

local function FillLootRow(entry)
	local name, link, quality, ilvl, reqLevel, subclass, equipLoc = ItemInfo(entry.link)
	entry.name = name
	entry.quality = quality
	entry.ilvl = ilvl
	entry.reqLevel = reqLevel
	entry.subclass = subclass
	entry.equipLoc = equipLoc
	entry.slot = SLOT_OF[equipLoc or ""]
	entry.ready = name ~= nil
	if link then entry.link = link end
	if not name then RequestItem(entry.id) end
end

local function BuildPanel()
	if panel then return panel end
	local f = CreateFrame("Frame", "GearBetterPanel", UIParent, "BackdropTemplate")
	f:SetSize(520, 360)
	f:SetPoint("CENTER", 220, 20)
	f:SetBackdrop({
		bgFile = "Interface\\Buttons\\WHITE8X8",
		edgeFile = "Interface\\Buttons\\WHITE8X8",
		edgeSize = 1,
	})
	f:SetBackdropColor(0.06, 0.07, 0.08, 0.94)
	f:SetBackdropBorderColor(0.25, 0.45, 0.55, 1)
	f:SetMovable(true)
	f:EnableMouse(true)
	f:RegisterForDrag("LeftButton")
	f:SetScript("OnDragStart", f.StartMoving)
	f:SetScript("OnDragStop", f.StopMovingOrSizing)
	f:Hide()

	local title = f:CreateFontString(nil, "OVERLAY", "GameFontNormal")
	title:SetPoint("TOPLEFT", 12, -10)
	title:SetText("Gear Better  debug")
	f.title = title

	local sub = f:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
	sub:SetPoint("TOPLEFT", 12, -28)
	sub:SetText("Looted items. Upgrade checks are paused.")
	f.sub = sub

	local close = CreateFrame("Button", nil, f, "UIPanelCloseButton")
	close:SetPoint("TOPRIGHT", 2, 2)

	local clear = CreateFrame("Button", nil, f, "UIPanelButtonTemplate")
	clear:SetSize(64, 20)
	clear:SetPoint("TOPRIGHT", -28, -8)
	clear:SetText("Clear")
	clear:SetScript("OnClick", function()
		lootLog = {}
		lootSeq = 0
		f:Refresh()
	end)

	f.rows = {}
	for i = 1, 12 do
		local row = f:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
		row:SetPoint("TOPLEFT", 12, -52 - (i - 1) * 24)
		row:SetWidth(496)
		row:SetJustifyH("LEFT")
		f.rows[i] = row
	end

	function f:Refresh()
		self.sub:SetText(string.format("Looted items: %d. Upgrade checks are paused.", #lootLog))
		local first = math.max(1, #lootLog - 11)
		for i = 1, 12 do
			local entry = lootLog[first + i - 1]
			if entry then
				local state = entry.ready and "ready" or "waiting"
				local slot = entry.slot or entry.equipLoc or "-"
				self.rows[i]:SetText(string.format(
					"%d  %s  id %s  %s  %s  ilvl %s  req %s  x%s",
					entry.seq,
					entry.link or entry.name or "?",
					tostring(entry.id or "?"),
					state,
					tostring(slot),
					tostring(entry.ilvl or "-"),
					tostring(entry.reqLevel or "-"),
					tostring(entry.qty or 1)
				))
			else
				self.rows[i]:SetText(i == 1 and #lootLog == 0 and "Loot something to fill this window." or "")
			end
		end
	end

	panel = f
	return f
end

local function ShowDebug()
	local f = BuildPanel()
	f:Show()
	f:Refresh()
end

local function NoteLoot(msg)
	if type(msg) ~= "string" then return end
	local plain = msg:gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", "")
	if not plain:find("You receive", 1, true) then return end
	local link = msg:match("(|c%x+|Hitem:.-|h.-|h|r)") or msg:match("(|Hitem:.-|h.-|h)")
	if not link then return end
	local qty = tonumber(plain:match("x(%d+)")) or 1
	lootSeq = lootSeq + 1
	local entry = {
		seq = lootSeq,
		link = link,
		id = tonumber(link:match("item:(%d+)")),
		qty = qty,
		raw = plain,
	}
	FillLootRow(entry)
	lootLog[#lootLog + 1] = entry
	if #lootLog > 40 then table.remove(lootLog, 1) end
	ShowDebug()
end

local function RefreshLootRows()
	for i = 1, #lootLog do
		if not lootLog[i].ready then FillLootRow(lootLog[i]) end
	end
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

local function OnLoot(msg)
	if db and db.debug then
		NoteLoot(msg)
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
	if f:IsShown() then f:Hide() else f:Show(); f:Refresh() end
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
events:SetScript("OnEvent", function(_, event, arg1)
	if event == "ADDON_LOADED" and arg1 == ADDON then
		EnsureDB()
		return
	end
	if event == "PLAYER_LOGIN" then
		EnsureDB()
		LoadGearQuestStats()
		HookTips()
		if db.debug then
			ShowDebug()
			Print("debug · loot window · /gb")
		else
			Refresh()
			Print("ready · /gb · build " .. GearBetterWeights.Label(CurrentBuild()))
		end
		return
	end
	if event == "CHAT_MSG_LOOT" then
		OnLoot(arg1)
		QueueRefresh()
		return
	end
	if event == "GET_ITEM_INFO_RECEIVED" and db and db.debug then
		RefreshLootRows()
		return
	end
	if event == "PLAYER_LOGIN" then return end
	QueueRefresh()
end)
