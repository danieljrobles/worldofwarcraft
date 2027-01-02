--[[
  Loot Value — vendor + auction prices for creature drops and item tips.

  Creature hover: lists known drops with vend / AH (Questie drop tables).
  ForeverDrops is optional enrichment only — not required.
  Item hover: appends one Worth block with vend + AH.
  On login, turns off the same facts other addons were repeating.
]]

local ADDON = ...

LootValueDB = LootValueDB or {}

local PREFIX = "|cff2f6f8f▌|r|cff8fd0f0 Loot Value|r|cff555555 · |r"
local GREY = "|cff9aa0a6"
local HEAD = "|cff8fd0f0Loot Value|r"
local WORTH = "|cff8fd0f0Worth|r"
local CLEAN_REV = 2
local MAX_LINES = 8
local MIN_CHANCE = 0.5 -- hide tiny % noise

local db
local tipPostLast
local byNpc -- npcId -> { { id, chance }, ... } sorted
local indexBuilt = false
local indexBuilding = false

local function EnsureDB()
	if type(LootValueDB) ~= "table" then LootValueDB = {} end
	db = LootValueDB
	if db.enabled == nil then db.enabled = true end
	if db.itemTips == nil then db.itemTips = true end
	if db.unitTips == nil then db.unitTips = true end
	if db.cleanRev == nil then db.cleanRev = 0 end
end

local function SetItemTree(key, value)
	local settings = ItemTree and ItemTree.db and ItemTree.db.settings
	if type(settings) == "table" then settings[key] = value end
end

local function ApplyTipClean()
	EnsureDB()
	if AllTheThings and AllTheThings.Settings and AllTheThings.Settings.SetTooltipSetting then
		pcall(AllTheThings.Settings.SetTooltipSetting, AllTheThings.Settings, "Locations", 5)
		pcall(AllTheThings.Settings.SetTooltipSetting, AllTheThings.Settings, "SummarizeThings", false)
	end
	SetItemTree("tooltipShowUses", true)
	SetItemTree("tooltipShowQuests", true)
	SetItemTree("tooltipShowHint", false)
	SetItemTree("tooltipShowProfessions", true)
	SetItemTree("tooltipShowCrates", true)
	SetItemTree("tooltipShowDarkmoon", true)
	SetItemTree("showGuessSources", true)
	SetItemTree("tooltipCompact", false)
	SetItemTree("tooltipShowGear", true)
	local fp = ForeverPlus and ForeverPlus.GetModule and ForeverPlus:GetModule("Tooltip")
	if fp and type(fp.db) == "table" then
		fp.db.vendorPrice = false
		fp.db.stock = false
		fp.db.stockPlaces = false
	end
	if Auctionator and Auctionator.Config and Auctionator.Config.Set then
		pcall(Auctionator.Config.Set, "vendor_tooltips", false)
		pcall(Auctionator.Config.Set, "auction_tooltips", false)
	end
	if Syndicator and Syndicator.Config and Syndicator.Config.Set then
		pcall(Syndicator.Config.Set, "show_tooltips_on_shift", false)
		pcall(Syndicator.Config.Set, "show_guild_banks_in_tooltips", true)
	elseif type(SYNDICATOR_CONFIG) == "table" then
		SYNDICATOR_CONFIG.show_tooltips_on_shift = false
		SYNDICATOR_CONFIG.show_guild_banks_in_tooltips = true
	end
	db.cleanRev = CLEAN_REV
end

local function HideShoppingTips()
	if GameTooltip and GameTooltip:IsShown() then return end
	local function hide(tip)
		if tip and tip ~= GameTooltip and tip.IsShown and tip:IsShown() then
			tip:Hide()
		end
	end
	hide(_G.ShoppingTooltip1)
	hide(_G.ShoppingTooltip2)
	hide(_G.ShoppingTooltip3)
	local extra = GameTooltip and GameTooltip.shoppingTooltips
	if type(extra) == "table" then
		for i = 1, #extra do hide(extra[i]) end
	end
end

local function WatchShoppingTips()
	if not GameTooltip or GameTooltip.lvShopWatch then return end
	GameTooltip.lvShopWatch = true
	GameTooltip:HookScript("OnHide", function()
		HideShoppingTips()
		if C_Timer and C_Timer.After then
			C_Timer.After(0, HideShoppingTips)
		end
	end)
end

local function Print(msg)
	DEFAULT_CHAT_FRAME:AddMessage(PREFIX .. tostring(msg))
end

-- Visible length ignoring color / texture codes (for column padding).
local function PlainLen(text)
	local plain = tostring(text or "")
		:gsub("|c%x%x%x%x%x%x%x%x", "")
		:gsub("|r", "")
		:gsub("|T.-|t", "")
		:gsub("|A.-|a", "")
	return #plain
end

local function Fit(text, width, alignRight)
	local raw = tostring(text or "")
	local len = PlainLen(raw)
	if len > width then
		local plain = raw:gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", "")
		return plain:sub(1, math.max(1, width - 2)) .. ".."
	end
	local pad = string.rep(" ", width - len)
	if alignRight then return pad .. raw end
	return raw .. pad
end

-- Same three slots on every row. A missing coin is a clear spacer, not a black square.
local function CoinIcon(file)
	return "|TInterface\\MoneyFrame\\" .. file .. ":13:13:1:0|t"
end
local G_ON = CoinIcon("UI-GoldIcon")
local S_ON = CoinIcon("UI-SilverIcon")
local C_ON = CoinIcon("UI-CopperIcon")
local COIN_OFF = "|TInterface\\AddOns\\LootValue\\Media\\blank:13:13:1:0|t"
local GOLD_W, SILVER_W, COPPER_W = 3, 2, 2
local MONEY_W = GOLD_W + SILVER_W + COPPER_W
-- Leading places are blank spacers, not zeros. This client draws |c00000000 as dark digits.
-- A spacer keeps a 7 under a 55 so the coins still stack.
local DIGIT = "|TInterface\\AddOns\\LootValue\\Media\\blank:8:12|t"
local function Denom(n, width, color, iconOn, iconOff)
	local places = ""
	if n > 0 then
		if n > (10 ^ width) - 1 then n = (10 ^ width) - 1 end
		local shown = tostring(n)
		for _ = 1, width - #shown do
			places = places .. DIGIT
		end
		return places .. "|cff" .. color .. shown .. "|r" .. iconOn
	end
	for _ = 1, width do
		places = places .. DIGIT
	end
	return places .. iconOff
end
local function MoneyCol(copper)
	copper = math.floor(tonumber(copper) or 0)
	local g = math.floor(copper / 10000)
	local s = math.floor((copper % 10000) / 100)
	local c = copper % 100
	return Denom(g, GOLD_W, "ffd100", G_ON, COIN_OFF)
		.. Denom(s, SILVER_W, "c7c7cf", S_ON, COIN_OFF)
		.. Denom(c, COPPER_W, "c8602e", C_ON, COIN_OFF)
end
local function MoneyHead(label)
	return Fit(label, MONEY_W) .. COIN_OFF .. COIN_OFF .. COIN_OFF
end

local function ChanceCol(chance)
	chance = tonumber(chance) or 0
	if chance <= 0 then
		return GREY .. Fit("--", 6, true) .. "|r"
	end
	-- Digits pad more evenly than spaces in the default tooltip font.
	return GREY .. string.format("%5.1f%%", chance) .. "|r"
end

local function ColGap()
	return "  "
end

local function IsSecret(value)
	if not issecretvalue then return false end
	local ok, secret = pcall(issecretvalue, value)
	return ok and secret and true or false
end

-- Must be defined before PriceCols/RowRight — Lua locals are not forward-visible.
local function VendorCopper(itemId)
	itemId = tonumber(itemId)
	if not itemId then return 0 end
	-- Classic GetItemInfo: 11th return is vendor sell price (copper).
	if GetItemInfo then
		local ok, sell = pcall(function()
			return select(11, GetItemInfo(itemId))
		end)
		if ok and type(sell) == "number" and sell > 0 then return sell end
	end
	if C_Item and C_Item.GetItemInfo then
		local ok, a, b, c, d, e, f, g, h, i, j, k = pcall(C_Item.GetItemInfo, itemId)
		if ok then
			if type(a) == "table" and type(a.sellPrice) == "number" and a.sellPrice > 0 then
				return a.sellPrice
			end
			-- Multi-return form (same layout as GetItemInfo).
			if type(k) == "number" and k > 0 then return k end
		end
	end
	-- Auctionator vendor cache (items seen at vendors / scanned).
	if Auctionator and Auctionator.API and Auctionator.API.v1
		and Auctionator.API.v1.GetVendorPriceByItemID then
		local ok, price = pcall(Auctionator.API.v1.GetVendorPriceByItemID, "LootValue", itemId)
		if ok and type(price) == "number" and price > 0 then return price end
	end
	return 0
end

local function TipItemName(tt)
	if not tt or not tt.GetName then return nil end
	local tipName = tt:GetName()
	local line = tipName and _G[tipName .. "TextLeft1"]
	if not line or not line.GetText then return nil end
	local ok, text = pcall(line.GetText, line)
	if not ok or IsSecret(text) or type(text) ~= "string" or text == "" then return nil end
	local stripped = pcall(function()
		text = text:gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", ""):gsub("|T.-|t", ""):gsub("|A.-|a", "")
	end)
	if not stripped or text == "" then return nil end
	return text
end

local function SuffixIndex(suffix)
	if not suffix or suffix == "" then return nil end
	local labels = Auctionator and Auctionator.Utilities and Auctionator.Utilities.SuffixesToLabel
	if type(labels) == "table" and labels[suffix] then return labels[suffix] end
	if Auctionator and Auctionator.Utilities and type(Auctionator.Utilities.SuffixLabels) == "table" then
		for i, label in ipairs(Auctionator.Utilities.SuffixLabels) do
			if label == suffix then return i end
		end
	end
	return nil
end

local function PriceItemName(itemId, tt)
	if tt and tt.lvItemLink and not IsSecret(tt.lvItemLink) and C_Item and C_Item.GetItemInfo then
		local ok, itemName = pcall(C_Item.GetItemInfo, tt.lvItemLink)
		if ok and not IsSecret(itemName) and type(itemName) == "string" and itemName ~= "" then return itemName end
	end
	return TipItemName(tt)
end

local function SuffixPriceKey(itemId, tt)
	local name = PriceItemName(itemId, tt)
	if not name then return nil end
	local suffix
	if C_Item and C_Item.GetItemNameByID then
		local ok, base = pcall(C_Item.GetItemNameByID, itemId)
		if ok and not IsSecret(base) and type(base) == "string" and base ~= "" and name ~= base and name:sub(1, #base) == base then
			suffix = name:sub(#base + 2)
		end
	end
	local index = SuffixIndex(suffix)
	-- The base name can still be loading. Match the longest suffix on the shown name.
	if not index and Auctionator and Auctionator.Utilities and type(Auctionator.Utilities.SuffixLabels) == "table" then
		local best
		for i, label in ipairs(Auctionator.Utilities.SuffixLabels) do
			if type(label) == "string" and #label > 0 and name:sub(-#label - 1) == (" " .. label) then
				if not best or #label > #best.label then best = { index = i, label = label } end
			end
		end
		if best then index = best.index end
	end
	if not index then return nil end
	return "gr:" .. itemId .. ":" .. index
end

local function PriceFromKey(key)
	if not key or not (Auctionator and Auctionator.Database and Auctionator.Database.GetPrice) then return nil end
	local ok, price = pcall(Auctionator.Database.GetPrice, Auctionator.Database, key)
	if ok and not IsSecret(price) and type(price) == "number" and price > 0 then return price end
	return nil
end

local function AuctionCopper(itemId, tt)
	itemId = tonumber(itemId)
	if not itemId then return 0 end
	-- Random-suffix gear is stored as gr:item:suffix, which the item-id lookup misses.
	local suffixKey = SuffixPriceKey(itemId, tt)
	local suffixPrice = PriceFromKey(suffixKey)
	if suffixPrice then return suffixPrice end
	if Auctionator and Auctionator.API and Auctionator.API.v1 and Auctionator.API.v1.GetAuctionPriceByItemID then
		local ok, price = pcall(Auctionator.API.v1.GetAuctionPriceByItemID, "LootValue", itemId)
		if ok and not IsSecret(price) and type(price) == "number" and price > 0 then return price end
	end
	local basePrice = PriceFromKey(tostring(itemId))
	if basePrice then return basePrice end
	return 0
end

local function AuctionText(itemId, tt)
	local copper = AuctionCopper(itemId, tt)
	if copper > 0 then return MoneyCol(copper) end
	return "|cff9aa0a6No price|r"
end

local function PriceCols(itemId)
	return MoneyCol(VendorCopper(itemId)) .. ColGap() .. MoneyCol(AuctionCopper(itemId, GameTooltip))
end

local function HeaderRight()
	return GREY
		.. Fit("%", 6, true)
		.. ColGap()
		.. MoneyHead("vend")
		.. ColGap()
		.. MoneyHead("ah")
		.. "|r"
end

local function RowRight(itemId, chance)
	return ChanceCol(chance) .. ColGap() .. PriceCols(itemId)
end

local NAME_W = 18

local function ItemName(itemId)
	itemId = tonumber(itemId)
	if not itemId then return Fit("item?", NAME_W) end
	if GetItemInfo then
		local ok, name, _, quality = pcall(GetItemInfo, itemId)
		if ok and type(name) == "string" and name ~= "" then
			local hex = "|cffffffff"
			if ITEM_QUALITY_COLORS and quality and ITEM_QUALITY_COLORS[quality] then
				hex = ITEM_QUALITY_COLORS[quality].hex or hex
			end
			return Fit(hex .. name .. "|r", NAME_W)
		end
	end
	-- Request cache fill for next hover.
	if C_Item and C_Item.RequestLoadItemDataByID then
		pcall(C_Item.RequestLoadItemDataByID, itemId)
	elseif GetItemInfo then
		pcall(GetItemInfo, itemId)
	end
	return Fit(GREY .. "item #" .. itemId .. "|r", NAME_W)
end

local function ParseCreatureId(guid)
	if type(guid) ~= "string" then return nil end
	local id = guid:match("^Creature%-%d+%-%d+%-%d+%-%d+%-(%d+)%-")
		or guid:match("^Creature%-%d+%-%d+%-%d+%-(%d+)%-")
		or guid:match("Creature%-.-%-(%d+)%-%x+$")
	return tonumber(id)
end

local function IngestDropTable(tbl, into)
	if type(tbl) ~= "table" then return end
	for itemId, npcs in pairs(tbl) do
		itemId = tonumber(itemId)
		if itemId and type(npcs) == "table" then
			for npcId, chance in pairs(npcs) do
				npcId = tonumber(npcId)
				chance = tonumber(chance)
				if npcId and chance and chance >= 0 then
					local list = into[npcId]
					if not list then
						list = {}
						into[npcId] = list
					end
					local prev = list[itemId]
					if not prev or chance > prev then
						list[itemId] = chance
					end
				end
			end
		end
	end
end

local function FinalizeIndex(raw)
	byNpc = {}
	for npcId, items in pairs(raw) do
		local rows = {}
		for itemId, chance in pairs(items) do
			if chance >= MIN_CHANCE then
				rows[#rows + 1] = { id = itemId, chance = chance }
			end
		end
		table.sort(rows, function(a, b)
			if a.chance == b.chance then return a.id < b.id end
			return a.chance > b.chance
		end)
		byNpc[npcId] = rows
	end
	indexBuilt = true
	indexBuilding = false
end

local function TryQuestieDropDB()
	local DropDB
	if QuestieLoader and QuestieLoader.ImportModule then
		local ok, mod = pcall(function()
			return QuestieLoader:ImportModule("DropDB")
		end)
		if ok then DropDB = mod end
	end
	if type(DropDB) ~= "table" then return nil end
	if not DropDB.tableWowhead and not DropDB.tablePserver then return nil end
	return DropDB
end

local function BuildIndex()
	if indexBuilt or indexBuilding then return end
	indexBuilding = true
	local raw = {}

	local DropDB = TryQuestieDropDB()
	if DropDB then
		IngestDropTable(DropDB.tableCorrections, raw)
		IngestDropTable(DropDB.tablePserver, raw)
		IngestDropTable(DropDB.tableWowhead, raw)
	end

	-- Optional ForeverDrops enrichment (not required).
	local FD = ForeverDrops and ForeverDrops.Data
	if FD and FD.DropsOf and type(FD.Get) == "function" then
		-- Only merge when we already have Questie rows for that NPC, or when
		-- Questie gave us nothing at all for this session yet — still OK to
		-- walk ForeverDrops keys if present.
		if type(ForeverDropsDB) == "table" or true then
			-- ForeverDrops stores under agg via D.Get("M:"..id); DropsOf needs a key.
			-- Without enumerating all keys, per-NPC merge happens in DropsForNpc.
		end
	end

	FinalizeIndex(raw)
end

local function ForeverDropsForNpc(npcId)
	local FD = ForeverDrops and ForeverDrops.Data
	if not (FD and FD.DropsOf) then return nil end
	local ok, drops = pcall(FD.DropsOf, "M:" .. npcId)
	if not ok or type(drops) ~= "table" then return nil end
	local rows = {}
	for i = 1, #drops do
		local d = drops[i]
		if type(d) == "table" and d.id then
			local chance = tonumber(d.chance)
			-- ForeverDrops chance is 0–1; Questie uses 0–100.
			if chance and chance > 0 and chance <= 1 then chance = chance * 100 end
			rows[#rows + 1] = { id = tonumber(d.id), chance = chance or 0 }
		end
	end
	table.sort(rows, function(a, b)
		if a.chance == b.chance then return (a.id or 0) < (b.id or 0) end
		return a.chance > b.chance
	end)
	return rows
end

local function DropsForNpc(npcId)
	npcId = tonumber(npcId)
	if not npcId then return nil end
	BuildIndex()
	local rows = byNpc and byNpc[npcId]
	if rows and #rows > 0 then return rows end
	-- Fall back to ForeverDrops only when Questie has no row for this NPC.
	return ForeverDropsForNpc(npcId)
end

local function AddItemPrices(tt, itemId)
	if not db or not db.itemTips then return end
	itemId = tonumber(itemId)
	if not itemId then return end
	tt:AddLine(" ")
	tt:AddDoubleLine(
		WORTH,
		GREY .. Fit("vend", MONEY_W, true) .. ColGap() .. Fit("ah", MONEY_W, true) .. "|r",
		1, 1, 1, 1, 1, 1
	)
	tt:AddDoubleLine(
		"Vendor",
		MoneyCol(VendorCopper(itemId)),
		0.84, 0.83, 0.79, 1, 1, 1
	)
	tt:AddDoubleLine(
		"Auction",
		AuctionText(itemId, tt),
		0.84, 0.83, 0.79, 1, 1, 1
	)
	tt:Show()
end

local function AddUnitPrices(tt, unit)
	if not db or not db.unitTips then return end
	if not unit or UnitIsPlayer(unit) then return end
	local guid = UnitGUID(unit)
	local npcId = ParseCreatureId(guid)
	if not npcId then return end
	local drops = DropsForNpc(npcId)
	if not drops or #drops == 0 then return end

	tt:AddLine(" ")
	tt:AddLine(HEAD)
	tt:AddDoubleLine(
		GREY .. Fit("item", NAME_W) .. "|r",
		HeaderRight(),
		1, 1, 1, 1, 1, 1
	)
	local n = math.min(MAX_LINES, #drops)
	for i = 1, n do
		local d = drops[i]
		tt:AddDoubleLine(
			ItemName(d.id),
			RowRight(d.id, d.chance),
			1, 1, 1, 1, 1, 1
		)
	end
	if #drops > MAX_LINES then
		tt:AddLine(GREY .. "+" .. (#drops - MAX_LINES) .. " more drops|r")
	end
	-- Show() cancels the world fade and leaves the unit tip up after the cursor moves off.
	local mouseOK, same = pcall(function()
		return UnitExists("mouseover") and UnitGUID("mouseover") == UnitGUID(unit)
	end)
	if mouseOK and same then tt:Show() end
end

local function PublicItemId(value)
	if value == nil or IsSecret(value) then return nil end
	local id = tonumber(value)
	if id and id > 0 then return id end
	if type(value) == "string" then
		id = tonumber(value:match("item:(%d+)"))
		if id and id > 0 then return id end
	end
	return nil
end

local function RememberLink(tt, link)
	if not tt or link == nil or IsSecret(link) or type(link) ~= "string" then return end
	if link:find("item:", 1, true) then tt.lvItemLink = link end
end

local function ItemIdFromTooltip(tt)
	if not tt then return nil end
	local stored = PublicItemId(tt.lvItemId)
	if stored and tt.lvItemLink then return stored end
	if tt.GetItem then
		local ok, _name, link, itemId = pcall(tt.GetItem, tt)
		if ok then
			RememberLink(tt, link)
			local spellTip = false
			if tt.GetSpell then
				local okS, spellName = pcall(tt.GetSpell, tt)
				spellTip = okS and not IsSecret(spellName) and type(spellName) == "string" and spellName ~= ""
			end
			local hasItemLink = not IsSecret(link) and type(link) == "string" and link:find("item:", 1, true)
			if hasItemLink or not spellTip then
				local id = PublicItemId(itemId) or PublicItemId(link)
				if id then return id end
			end
		end
	end
	if tt.GetTooltipData then
		local ok, data = pcall(tt.GetTooltipData, tt)
		if ok and type(data) == "table" and not IsSecret(data) then
			RememberLink(tt, data.hyperlink)
			-- A spell or aura tooltip stores the spell id in data.id. That is not an item.
			local linkId = not IsSecret(data.hyperlink) and type(data.hyperlink) == "string" and data.hyperlink:find("item:", 1, true) and PublicItemId(data.hyperlink)
			if linkId then return linkId end
			local itemType = Enum and Enum.TooltipDataType and Enum.TooltipDataType.Item
			local dtype = data.type
			if itemType and not IsSecret(dtype) and dtype == itemType then
				local id = PublicItemId(data.id)
				if id then return id end
			end
		end
	end
	if TooltipUtil and TooltipUtil.GetDisplayedItem then
		local ok, _name, link = pcall(TooltipUtil.GetDisplayedItem, tt)
		if ok then
			RememberLink(tt, link)
			local id = PublicItemId(link)
			if id then return id end
		end
	end
	-- Bag and equipped hovers can hide GetItem. The tooltip call still names the slot.
	local info = tt.processingInfo or tt.info
	if type(info) == "table" and not IsSecret(info) and type(info.getterArgs) == "table" and not IsSecret(info.getterArgs) then
		local getter = info.getterName
		local args = info.getterArgs
		if getter == "GetBagItem" or getter == "GetContainerItem" then
			local bag, slot = args[1], args[2]
			if not IsSecret(bag) and not IsSecret(slot) then
				if ItemLocation and ItemLocation.CreateFromBagAndSlot and C_Item and C_Item.GetItemLink then
					local okLoc, loc = pcall(ItemLocation.CreateFromBagAndSlot, ItemLocation, bag, slot)
					if okLoc and loc then
						local okLink, link = pcall(C_Item.GetItemLink, loc)
						if okLink then
							RememberLink(tt, link)
							local id = PublicItemId(link)
							if id then return id end
						end
					end
				end
				if C_Container and C_Container.GetContainerItemID then
					local ok, id = pcall(C_Container.GetContainerItemID, bag, slot)
					if ok then id = PublicItemId(id); if id then return id end end
				end
				if GetContainerItemID then
					local ok, id = pcall(GetContainerItemID, bag, slot)
					if ok then id = PublicItemId(id); if id then return id end end
				end
			end
		elseif getter == "GetInventoryItem" then
			local unit, slot = args[1], args[2]
			if not IsSecret(unit) and not IsSecret(slot) then
				if GetInventoryItemLink then
					local ok, link = pcall(GetInventoryItemLink, unit, slot)
					if ok then
						RememberLink(tt, link)
						local id = PublicItemId(link)
						if id then return id end
					end
				end
				if GetInventoryItemID then
					local ok, id = pcall(GetInventoryItemID, unit, slot)
					if ok then id = PublicItemId(id); if id then return id end end
				end
			end
		elseif getter == "GetMerchantItem" and GetMerchantItemLink then
			local ok, link = pcall(GetMerchantItemLink, args[1])
			if ok then
				RememberLink(tt, link)
				local id = PublicItemId(link)
				if id then return id end
			end
		elseif not IsSecret(args[1]) and type(args[1]) == "string" and args[1]:find("item:", 1, true) then
			RememberLink(tt, args[1])
			local id = PublicItemId(args[1])
			if id then return id end
		end
	end
	return stored
end

local function OnItem(tt)
	if not db or not db.enabled or tt.lvItemDone then return end
	tt.lvItemDone = true
	local id = ItemIdFromTooltip(tt)
	if id then AddItemPrices(tt, id) end
end

local function OnUnit(tt)
	if not db or not db.enabled or tt.lvUnitDone then return end
	tt.lvUnitDone = true
	local ok, _name, unit = pcall(tt.GetUnit, tt)
	if not ok or type(unit) ~= "string" then return end
	AddUnitPrices(tt, unit)
end

local function EnsureOwnLines(tip)
	if tip ~= GameTooltip and tip ~= ItemRefTooltip then return end
	OnItem(tip)
	if tip == GameTooltip then OnUnit(tip) end
end

local function HookTooltip(tt)
	if not tt or tt.lvHooked then return end
	tt.lvHooked = true
	tt:HookScript("OnTooltipCleared", function(self)
		self.lvItemDone = nil
		self.lvUnitDone = nil
		self.lvItemId = nil
		self.lvItemLink = nil
	end)
	if not (TooltipDataProcessor and TooltipDataProcessor.AddTooltipPostCall) then
		if tt.HasScript and tt:HasScript("OnTooltipSetItem") then
			tt:HookScript("OnTooltipSetItem", OnItem)
		end
		if tt.HasScript and tt:HasScript("OnTooltipSetUnit") then
			tt:HookScript("OnTooltipSetUnit", OnUnit)
		end
	end
end

local function Install()
	EnsureDB()
	HookTooltip(GameTooltip)
	HookTooltip(ItemRefTooltip)
	-- Register after the other addons so our lines are added last.
	local function RegisterLast()
		if tipPostLast then return end
		if not (TooltipDataProcessor and TooltipDataProcessor.AddTooltipPostCall and Enum and Enum.TooltipDataType) then return end
		tipPostLast = true
		TooltipDataProcessor.AddTooltipPostCall(Enum.TooltipDataType.Item, function(tt, data)
			if type(data) == "table" and not IsSecret(data) then
				tt.lvItemId = PublicItemId(data.id) or PublicItemId(data.hyperlink) or tt.lvItemId
				RememberLink(tt, data.hyperlink)
			end
			if tt == GameTooltip or tt == ItemRefTooltip then OnItem(tt) end
		end)
		TooltipDataProcessor.AddTooltipPostCall(Enum.TooltipDataType.Unit, function(tt)
			if tt == GameTooltip then OnUnit(tt) end
		end)
	end
	if C_Timer and C_Timer.After then
		C_Timer.After(0, RegisterLast)
		C_Timer.After(1, RegisterLast)
	else
		RegisterLast()
	end
	-- Questie drop tables may finish loading after us.
	if C_Timer and C_Timer.After then
		C_Timer.After(3, function()
			indexBuilt = false
			BuildIndex()
		end)
	end
end

SLASH_LOOTVALUE1 = "/lootvalue"
SLASH_LOOTVALUE2 = "/lv"
SlashCmdList.LOOTVALUE = function(msg)
	EnsureDB()
	msg = (msg or ""):lower():gsub("^%s+", ""):gsub("%s+$", "")
	if msg == "off" then
		db.enabled = false
		Print("off")
	elseif msg == "on" then
		db.enabled = true
		Print("on")
	elseif msg == "clean" then
		db.cleanRev = 0
		ApplyTipClean()
		Print("tooltip lines trimmed")
	elseif msg == "rebuild" then
		indexBuilt = false
		BuildIndex()
		local n = 0
		if byNpc then for _ in pairs(byNpc) do n = n + 1 end end
		Print("index rebuilt · " .. n .. " NPCs")
	else
		Print((db.enabled and "on" or "off") .. "  ·  /lootvalue on|off|rebuild|clean")
	end
end

local SECTION_ORDER = { "Item", "Scale", "Source", "Details", "Disenchant", "Gear", "Uses", "Owned", "Compare", "Worth", "More" }
local panels = {}

local function PlainTip(text)
	if text == nil or IsSecret(text) then return "" end
	local ok, plain = pcall(function()
		return (tostring(text)
			:gsub("|c%x%x%x%x%x%x%x%x", "")
			:gsub("|r", "")
			:gsub("|T.-|t", "")
			:gsub("|A.-|a", ""))
	end)
	if not ok or type(plain) ~= "string" then return "" end
	return plain
end

local function SectionOf(plain, current)
	local text = plain or ""
	if text == "" then return current end
	if text:find("Worth", 1, true) or text == "Vendor" or text == "Auction" then return "Worth" end
	if text:find("GearQuest", 1, true) or text:find("Rank #", 1, true) then return "Gear" end
	if text:find("Disenchant", 1, true) or text:find("DE value", 1, true) or text:find("Material auction", 1, true) then return "Disenchant" end
	if text:find("No rank", 1, true) or text:find("Ranked at", 1, true) then return "Gear" end
	if text:find("ItemTree", 1, true) or text:find("Hold Ctrl", 1, true) or text == "Keep" or text:find("Changed in Forever", 1, true) then return "Uses" end
	if text == "Source" or text:find("ATT", 1, true) or text == "Forever Drops" then return "Source" end
	if text:find("Item ID", 1, true) or text:find("Added With Patch", 1, true) then return "Details" end
	if text:find("Inventory", 1, true) or text:find("Total:", 1, true) then return "Owned" end
	if text:find("^AH Price", 1) or text:find("^Sell Price", 1) or text:find("^Seen ", 1) then return "Worth" end
	if text:find("If you replace", 1, true) then return "Compare" end
	if text == "Scale" then return "Scale" end
	if current == "Disenchant" or current == "Gear" or current == "Uses" or current == "Source" or current == "Owned" or current == "Compare" or current == "Worth" or current == "Details" or current == "Scale" then
		return current
	end
	return "Item"
end

local function FontHeight(fs)
	if not fs then return nil end
	if fs.GetStringHeight then
		local ok, h = pcall(fs.GetStringHeight, fs)
		if ok and not IsSecret(h) and type(h) == "number" and h > 1 then return h end
	end
	if fs.GetHeight then
		local ok, h = pcall(fs.GetHeight, fs)
		if ok and not IsSecret(h) and type(h) == "number" and h > 1 then return h end
	end
	return nil
end

local function RememberHeights(tip)
	if not tip or not tip.GetName then return end
	local name = tip:GetName()
	if not name then return end
	local count = 0
	if tip.NumLines then
		local ok, n = pcall(tip.NumLines, tip)
		if ok and not IsSecret(n) and type(n) == "number" then count = n end
	end
	local heights = tip.lvHeights or {}
	for i = 1, count do
		local h = FontHeight(_G[name .. "TextLeft" .. i])
		-- A hidden line can report one line of height. Keep the taller measure from this hover.
		if h and (not heights[i] or h > heights[i]) then heights[i] = h end
	end
	tip.lvHeights = heights
end

local function TipBlank(text)
	if text == nil then return true end
	local ok, empty = pcall(function()
		return text == ""
	end)
	return ok and empty
end

local function ReadTipLines(tip)
	local rows = {}
	local count = 0
	if tip.NumLines then
		local ok, n = pcall(tip.NumLines, tip)
		if ok and not IsSecret(n) and type(n) == "number" then count = n end
	end
	local name = tip.GetName and tip:GetName()
	for i = 1, count do
		local left = name and _G[name .. "TextLeft" .. i]
		local right = name and _G[name .. "TextRight" .. i]
		local l = left and left.GetText and left:GetText() or ""
		local r = ""
		-- The overlay hides these strings every frame. Hidden right text is still this hover.
		if right and right.GetText and ((right.IsShown and right:IsShown()) or right.lvFaceHidden) then
			r = right:GetText() or ""
		end
		if IsSecret(l) or IsSecret(r) then
			rows.secret = true
			if IsSecret(r) then r = "" end
			-- A blank aura line still arrives as a secret string. Keeping it opens a tall gap.
			if not (TipBlank(l) and TipBlank(r)) then
				rows[#rows + 1] = { l = l, r = r or "", lr = 1, lg = 1, lb = 1, rr = 1, rg = 1, rb = 1, secret = true, h = FontHeight(left) or (tip.lvHeights and tip.lvHeights[i]) }
			end
		elseif (l and l ~= "") or (r and r ~= "") then
			local lr, lg, lb = 1, 1, 1
			local rr, rg, rb = 1, 1, 1
			if left and left.GetTextColor then
				local okC, cr, cg, cb = pcall(left.GetTextColor, left)
				if okC and not IsSecret(cr) and not IsSecret(cg) and not IsSecret(cb) then
					lr, lg, lb = cr or 1, cg or 1, cb or 1
				end
			end
			if right and right.GetTextColor then
				local okC, cr, cg, cb = pcall(right.GetTextColor, right)
				if okC and not IsSecret(cr) and not IsSecret(cg) and not IsSecret(cb) then
					rr, rg, rb = cr or 1, cg or 1, cb or 1
				end
			end
			local row = { l = l or "", r = r or "", lr = lr, lg = lg, lb = lb, rr = rr, rg = rg, rb = rb, h = FontHeight(left) or (tip.lvHeights and tip.lvHeights[i]) }
			-- Camp Benefits and other spell tips keep several sentences in one line, split by line breaks.
			if type(row.l) == "string" and (row.l:find("\n", 1, true) or row.l:find("\r", 1, true) or row.l:find("|n", 1, true)) then
				local normalized = row.l:gsub("\r\n", "\n"):gsub("\r", "\n"):gsub("|n", "\n")
				local first = true
				for part in (normalized .. "\n"):gmatch("(.-)\n") do
					if part ~= "" then
						rows[#rows + 1] = {
							l = part,
							r = first and row.r or "",
							lr = row.lr, lg = row.lg, lb = row.lb,
							rr = row.rr, rg = row.rg, rb = row.rb,
						}
						first = false
					end
				end
			else
				rows[#rows + 1] = row
			end
		end
	end
	return rows
end

local function SetTipFace(tip, alpha)
	if not tip then return end
	-- Leave the frame shown. Alpha 0 makes the compare tip hide and show again.
	if tip.NineSlice and tip.NineSlice.SetAlpha then tip.NineSlice:SetAlpha(alpha) end
	local name = tip.GetName and tip:GetName()
	if not name then return end
	-- Long item tips run past line 40. Those leftover lines stay visible with no box.
	local limit = 80
	if tip.NumLines then
		local ok, n = pcall(tip.NumLines, tip)
		if ok and not IsSecret(n) and type(n) == "number" and n > limit then limit = n end
	end
	for i = 1, limit do
		local left = _G[name .. "TextLeft" .. i]
		local right = _G[name .. "TextRight" .. i]
		if left then
			if left.SetAlpha then left:SetAlpha(alpha) end
			if alpha == 0 then
				if left.IsShown and left:IsShown() then left.lvFaceHidden = true end
				if left.Hide then left:Hide() end
			elseif alpha == 1 then
				left.lvFaceHidden = nil
				if left.Show then left:Show() end
			end
		end
		if right then
			if right.SetAlpha then right:SetAlpha(alpha) end
			if alpha == 0 then
				if right.IsShown and right:IsShown() then right.lvFaceHidden = true end
				if right.Hide then right:Hide() end
			elseif alpha == 1 then
				right.lvFaceHidden = nil
				if right.Show then right:Show() end
			end
		end
	end
	if tip.GetRegions then
		local regions = { tip:GetRegions() }
		for i = 1, #regions do
			local region = regions[i]
			if region and region.SetAlpha then region:SetAlpha(alpha) end
			-- Spell tips can keep extra font strings past the named lines. Fade alone leaves them readable.
			if region and region.GetObjectType and region:GetObjectType() == "FontString" then
				if alpha == 0 then
					if region.IsShown and region:IsShown() then region.lvFaceHidden = true end
					if region.Hide then region:Hide() end
				elseif alpha == 1 then
					region.lvFaceHidden = nil
					if region.Show then region:Show() end
				end
			end
		end
	end
	-- Minimap hover rebuilds the tooltip every frame. Child widgets come back with it.
	if tip.GetChildren then
		local kids = { tip:GetChildren() }
		for i = 1, #kids do
			if kids[i] and kids[i].SetAlpha then kids[i]:SetAlpha(alpha) end
		end
	end
	-- The Equipped tab is a child frame, so hiding regions leaves it behind.
	if tip.CompareHeader and tip.CompareHeader.SetAlpha then
		tip.CompareHeader:SetAlpha(alpha)
	end
	-- Unit health is a child bar. Hiding the text leaves that green bar behind.
	local bar = tip.StatusBar or (name and _G[name .. "StatusBar"])
	if bar and bar.SetAlpha then bar:SetAlpha(alpha) end
end

local function IsCompareTip(tip)
	return tip == _G.ShoppingTooltip1 or tip == _G.ShoppingTooltip2
		or tip == _G.ItemRefShoppingTooltip1 or tip == _G.ItemRefShoppingTooltip2
end

local function CompareHeaderText(tip)
	local header = tip and tip.CompareHeader
	if header then
		if header.Text and header.Text.GetText then
			local text = header.Text:GetText()
			if text and text ~= "" then return text end
		end
		if header.GetRegions then
			local regions = { header:GetRegions() }
			for i = 1, #regions do
				if regions[i] and regions[i].GetText then
					local text = regions[i]:GetText()
					if text and text ~= "" then return text end
				end
			end
		end
	end
	return EQUIPPED or "Equipped"
end

local function SetEquipTab(panel, tip)
	if not IsCompareTip(tip) then
		if panel.equipTab then panel.equipTab:Hide() end
		return
	end
	local tab = panel.equipTab
	if not tab then
		tab = CreateFrame("Frame", nil, panel, "BackdropTemplate")
		BurroSkin.Paint(tab, 0.96)
		tab:SetPoint("BOTTOMLEFT", panel, "TOPLEFT", 10, -4)
		tab:EnableMouse(false)
		local label = tab:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
		label:SetPoint("CENTER", tab, "CENTER", 0, 1)
		BurroSkin.Ink(label, "heading")
		tab.text = label
		panel.equipTab = tab
	end
	tab.text:SetText(CompareHeaderText(tip))
	local width = 72
	if tab.text.GetStringWidth then
		width = math.max(72, (tab.text:GetStringWidth() or 56) + 18)
	end
	tab:SetSize(width, 20)
	tab:Show()
end

local function PlacePanel(panel, tip)
	if not tip then return end
	panel:ClearAllPoints()
	panel:SetPoint("TOPLEFT", tip, "TOPLEFT", 0, 0)
end

local function CursorOnMinimap()
	if not Minimap or not Minimap.IsMouseOver then return false end
	local ok, over = pcall(Minimap.IsMouseOver, Minimap)
	return ok and over and true or false
end

local function FrameLeft(frame)
	if not frame or not frame.GetLeft then return nil end
	local ok, left = pcall(frame.GetLeft, frame)
	if not ok or IsSecret(left) or type(left) ~= "number" then return nil end
	local frameScale = frame.GetEffectiveScale and frame:GetEffectiveScale() or 1
	local parentScale = UIParent:GetEffectiveScale() or 1
	if parentScale == 0 then parentScale = 1 end
	return left * frameScale / parentScale
end

local function FrameRight(frame)
	if not frame or not frame.GetRight then return nil end
	local ok, right = pcall(frame.GetRight, frame)
	if not ok or IsSecret(right) or type(right) ~= "number" then return nil end
	local frameScale = frame.GetEffectiveScale and frame:GetEffectiveScale() or 1
	local parentScale = UIParent:GetEffectiveScale() or 1
	if parentScale == 0 then parentScale = 1 end
	return right * frameScale / parentScale
end

local function TipOwnerIsUI(tip)
	if not tip or not tip.GetOwner then return false end
	local ok, owner = pcall(tip.GetOwner, tip)
	if not ok or not owner or IsSecret(owner) then return false end
	if owner == UIParent or owner == WorldFrame or owner == GameTooltipDefaultContainer then return false end
	return true
end

local function BagWindowLeft()
	local bags = _G.ContainerFrameCombinedBags
	if bags and bags.IsShown and bags:IsShown() then
		return FrameLeft(bags)
	end
	return nil
end

local function MouseOverUI()
	if CursorOnMinimap() then return true end
	local focus
	if GetMouseFoci then
		local ok, foci = pcall(GetMouseFoci)
		if ok and type(foci) == "table" then focus = foci[1] end
	end
	if not focus and GetMouseFocus then
		local ok, frame = pcall(GetMouseFocus)
		if ok then focus = frame end
	end
	if not focus or focus == WorldFrame or focus == UIParent or focus == GameTooltip then return false end
	if IsSecret(focus) then return false end
	return true
end

local function BottomClearance()
	local top = 8
	local names = { "MainMenuBar", "MainActionBar", "MultiBarBottomLeft", "MultiBarBottomRight", "StanceBar", "OverrideActionBar" }
	for i = 1, #names do
		local frame = _G[names[i]]
		if frame and frame.IsShown and frame:IsShown() and frame.GetTop then
			local ok, edge = pcall(frame.GetTop, frame)
			if ok and not IsSecret(edge) and type(edge) == "number" then
				local frameScale = frame.GetEffectiveScale and frame:GetEffectiveScale() or 1
				local parentScale = UIParent:GetEffectiveScale() or 1
				if parentScale == 0 then parentScale = 1 end
				local y = edge * frameScale / parentScale
				if y > top then top = y end
			end
		end
	end
	return top + 8
end

local function LayoutTips()
	local main = panels[GameTooltip]
	if not main or not main:IsShown() then
		if ItemRefTooltip and panels[ItemRefTooltip] and panels[ItemRefTooltip]:IsShown() then
			PlacePanel(panels[ItemRefTooltip], ItemRefTooltip)
		end
		return
	end
	local shop = panels[_G.ShoppingTooltip1]
	local shop2 = panels[_G.ShoppingTooltip2]
	local gap = 8
	local cursorGap = 28
	local shopOn = shop and shop:IsShown()
	local shop2On = shop2 and shop2:IsShown()

	local scale = UIParent:GetEffectiveScale() or 1
	local cx, cy = GetCursorPosition()
	cx, cy = (cx or 0) / scale, (cy or 0) / scale
	local screenW = UIParent:GetWidth() or 800
	local screenH = UIParent:GetHeight() or 600
	local mouseOnRight = cx > screenW * 0.5
	local floorY = BottomClearance()
	-- A bag button owns the tip. Mouse focus can flicker and park that tip on the bags.
	if main.hoverUI == nil then main.hoverUI = TipOwnerIsUI(GameTooltip) or MouseOverUI() end

	-- Hovered item stays beside the cursor. Equipped sits on the far side.
	local order = {}
	if mouseOnRight then
		if shopOn then order[#order + 1] = shop end
		if shop2On then order[#order + 1] = shop2 end
		order[#order + 1] = main
	else
		order[#order + 1] = main
		if shopOn then order[#order + 1] = shop end
		if shop2On then order[#order + 1] = shop2 end
	end

	local total = 0
	local tall = 0
	local tab = 0
	for i = 1, #order do
		local wide = order[i]:GetWidth()
		local high = order[i]:GetHeight()
		if IsSecret(wide) or type(wide) ~= "number" then wide = 360 end
		if IsSecret(high) or type(high) ~= "number" then high = 0 end
		total = total + wide
		if i > 1 then total = total + gap end
		tall = math.max(tall, high)
		if order[i].equipTab and order[i].equipTab:IsShown() then
			tab = math.max(tab, 18)
		end
	end
	if (shopOn or shop2On) and tab == 0 then tab = 18 end

	-- Bags and action bars follow the cursor. World units and objects stay on the screen edge.
	local worldHover = not main.hoverUI

	local left
	local top
	if worldHover then
		-- Follow the Edit Mode tooltip anchor. The user placed that on the right.
		local anchorRight, anchorTop
		local container = GameTooltipDefaultContainer
		if container and container.GetRight and container.GetTop then
			local okR, right = pcall(container.GetRight, container)
			local okT, topEdge = pcall(container.GetTop, container)
			if okR and okT and not IsSecret(right) and not IsSecret(topEdge) and type(right) == "number" and type(topEdge) == "number" then
				local containerScale = container.GetEffectiveScale and container:GetEffectiveScale() or 1
				local parentScale = UIParent:GetEffectiveScale() or 1
				if parentScale == 0 then parentScale = 1 end
				anchorRight = right * containerScale / parentScale
				anchorTop = topEdge * containerScale / parentScale
			end
		end
		if not anchorRight then
			anchorRight = screenW - 24
			anchorTop = screenH - 160
		end
		left = anchorRight - total
		top = anchorTop - tab
		if left < 8 then left = 8 end
		if top > screenH - 8 then top = screenH - 8 end
		if top - tall < floorY then top = math.min(screenH - 8 - tab, tall + floorY) end
	else
		if mouseOnRight then
			left = cx - cursorGap - total
			-- The bag window sits under the cursor and covers the tip's right edge.
			local bagLeft = BagWindowLeft()
			if bagLeft and bagLeft > 40 then
				left = math.min(left, bagLeft - cursorGap - total)
			end
		else
			left = cx + cursorGap
		end
		if left < 8 then left = 8 end
		if left + total > screenW - 8 then left = math.max(8, screenW - 8 - total) end
		top = math.min(screenH - 8 - tab, cy + 40)
		if top - tall < floorY then top = math.min(screenH - 8 - tab, tall + floorY) end
	end
	-- Keep the whole pair on screen and above the action bar.
	if left < 8 then left = 8 end
	if left + total > screenW - 8 then left = math.max(8, screenW - 8 - total) end
	local maxTop = screenH - 8 - tab
	if tall + tab + floorY + 8 > screenH then
		top = maxTop
	else
		if top > maxTop then top = maxTop end
		if top - tall < floorY then top = tall + floorY end
	end

	-- A tip under the cursor steals the hover, then the game hides it and shows it again.
	if cx >= left and cx <= left + total and cy <= top and cy >= top - tall then
		if mouseOnRight then
			left = cx - cursorGap - total
		else
			left = cx + cursorGap
		end
		if left < 8 then left = 8 end
		if left + total > screenW - 8 then left = math.max(8, screenW - 8 - total) end
	end

	-- Keep the pair off the hovered bag or button. Covering it drops the hover and the tip blinks.
	local owner = GameTooltip.GetOwner and GameTooltip:GetOwner()
	if main.hoverUI and owner and owner ~= UIParent and owner ~= WorldFrame then
		local ownerLeft = FrameLeft(owner)
		local ownerRight = FrameRight(owner)
		if mouseOnRight and ownerLeft then
			left = math.min(left, ownerLeft - cursorGap - total)
		elseif ownerRight then
			left = math.max(left, ownerRight + cursorGap)
		end
		if left < 8 then left = 8 end
	end

	-- HealKit's spell card sits beside the frame. This tip was covering it.
	local card = _G.HealKitBindingCard
	if card and card.IsShown and card:IsShown() then
		local cardScale = card.GetEffectiveScale and card:GetEffectiveScale() or 1
		local parentScale = UIParent:GetEffectiveScale() or 1
		if parentScale == 0 then parentScale = 1 end
		local function cardEdge(method)
			if not card[method] then return nil end
			local ok, value = pcall(card[method], card)
			if not ok or IsSecret(value) or type(value) ~= "number" then return nil end
			return value * cardScale / parentScale
		end
		local cardLeft, cardRight = cardEdge("GetLeft"), cardEdge("GetRight")
		local cardTop, cardBottom = cardEdge("GetTop"), cardEdge("GetBottom")
		if cardLeft and cardRight and cardTop and cardBottom then
			local function hits(x, y)
				return x < cardRight + gap and x + total > cardLeft - gap
					and y > cardBottom - gap and y - tall < cardTop + gap
			end
			if hits(left, top) then
				local choices = {
					{ cardRight + gap, top },
					{ cardLeft - gap - total, top },
					{ left, cardTop + gap + tall },
					{ left, cardBottom - gap },
				}
				for i = 1, #choices do
					local x, y = choices[i][1], choices[i][2]
					local onScreen = x >= 8 and x + total <= screenW - 8
						and y <= screenH - 8 and y - tall >= floorY
					if onScreen and not hits(x, y) then
						left, top = x, y
						break
					end
				end
			end
		end
		-- The game tooltip sits on the card too, even after its text is hidden.
		pcall(function()
			GameTooltip:ClearAllPoints()
			GameTooltip:SetPoint("TOPLEFT", UIParent, "BOTTOMLEFT", left, top)
		end)
	end

	local x = left
	for i = 1, #order do
		order[i]:ClearAllPoints()
		order[i]:SetPoint("TOPLEFT", UIParent, "BOTTOMLEFT", x, top)
		x = x + (order[i]:GetWidth() or 360) + gap
	end
end

local SPEC_ICON = {
	Frost = "Interface\\Icons\\Spell_Frost_FrostBolt02",
	Fire = "Interface\\Icons\\Spell_Fire_FireBolt02",
	Arcane = "Interface\\Icons\\Spell_Holy_ArcaneIntellect",
	Arms = "Interface\\Icons\\Ability_Warrior_SavageBlow",
	Fury = "Interface\\Icons\\Ability_Warrior_InnerRage",
	Protection = "Interface\\Icons\\Ability_Warrior_DefensiveStance",
	Holy = "Interface\\Icons\\Spell_Holy_HolyBolt",
	Retribution = "Interface\\Icons\\Spell_Holy_AuraOfLight",
	Combat = "Interface\\Icons\\Ability_BackStab",
	Assassination = "Interface\\Icons\\Ability_Rogue_Eviscerate",
	Subtlety = "Interface\\Icons\\Ability_Stealth",
	Beast = "Interface\\Icons\\Ability_Hunter_BeastTaming",
	Marksmanship = "Interface\\Icons\\Ability_Hunter_AimedShot",
	Survival = "Interface\\Icons\\Ability_Hunter_SwiftStrike",
}

local function SpecMark(spec)
	local icon = spec and SPEC_ICON[spec]
	if not icon then return "" end
	return "|T" .. icon .. ":14|t "
end

local function GearVerdict(rows)
	local yours, rank, skip
	for i = 1, #rows do
		local plain = PlainTip(rows[i].l)
		if plain:find("not scoring", 1, true) or plain:find("Not for your class", 1, true) then
			skip = plain
		end
		if plain:find("your selected spec", 1, true) then
			yours = plain:match("^(%S+)")
			rank = tonumber(plain:match("Rank #(%d+)"))
		end
	end
	if skip then return "Skip. " .. skip end
	if rank and rank <= 5 then return "Look at this. Rank #" .. rank .. " for " .. (yours or "your spec") .. "." end
	if rank then return "Low priority. Rank #" .. rank .. " for " .. (yours or "your spec") .. "." end
	return "No rank for your spec on this item."
end

local function DropRows(tip)
	local id = ItemIdFromTooltip(tip)
	local data = ForeverDrops and ForeverDrops.Data
	if not id or not data or not data.SourcesForItem then return nil end
	local ok, sources = pcall(data.SourcesForItem, id)
	if not ok or type(sources) ~= "table" or #sources == 0 then return nil end
	local out = {}
	local n = math.min(#sources, 5)
	for i = 1, n do
		local s = sources[i]
		local name = data.SourceName and data.SourceName(s.key, s.rec) or s.key
		local chance = math.floor((tonumber(s.chance) or 0) * 1000 + 0.5) / 10
		out[#out + 1] = { name = name, chance = chance, samples = s.samples or 0 }
	end
	return out
end

local function TipSignature(tip, rows)
	local parts = { tostring(#rows), tostring(ItemIdFromTooltip(tip) or "") }
	if rows.secret then
		-- Secret text can change without a new line. A new size means lay it out again.
		local okW, w = pcall(tip.GetWidth, tip)
		local okH, h = pcall(tip.GetHeight, tip)
		if okW and not IsSecret(w) and type(w) == "number" then parts[#parts + 1] = math.floor(w) end
		if okH and not IsSecret(h) and type(h) == "number" then parts[#parts + 1] = math.floor(h) end
	end
	for i = 1, #rows do
		if rows[i].secret or IsSecret(rows[i].l) or IsSecret(rows[i].r) then
			parts[#parts + 1] = "secret" .. (rows[i].h and math.floor(rows[i].h) or "")
		else
			parts[#parts + 1] = rows[i].l or ""
			parts[#parts + 1] = rows[i].r or ""
		end
	end
	return table.concat(parts, "\n")
end

local function PublicText(value)
	if value == nil or IsSecret(value) or type(value) ~= "string" or value == "" then return nil end
	return value
end

local function PublicNumber(value)
	if value == nil or IsSecret(value) or type(value) ~= "number" then return nil end
	return value
end

local function MinimapMouseoverData()
	if not CursorOnMinimap() then return nil end
	if not (C_TooltipInfo and C_TooltipInfo.GetMinimapMouseover) then return nil end
	local ok, data = pcall(C_TooltipInfo.GetMinimapMouseover)
	if not ok or type(data) ~= "table" or IsSecret(data) then return nil end
	return data
end

local function ItemIdFromName(name)
	name = PublicText(name)
	if not name then return nil end
	name = name:match("^[^\r\n]+") or name
	local link
	if GetItemInfo then
		local ok, _, itemLink = pcall(GetItemInfo, name)
		if ok then link = PublicText(itemLink) end
	end
	if not link and C_Item and C_Item.GetItemInfo then
		local ok, _, itemLink = pcall(C_Item.GetItemInfo, name)
		if ok then link = PublicText(itemLink) end
	end
	return link and tonumber(link:match("item:(%d+)")) or nil
end

local function ItemIdFromObject(objectId)
	objectId = PublicNumber(objectId)
	local data = ForeverDrops and ForeverDrops.Data
	if not objectId or not data or not data.DropsOf then return nil end
	local ok, drops = pcall(data.DropsOf, "G:" .. objectId)
	if not ok or type(drops) ~= "table" or not drops[1] then return nil end
	return PublicNumber(drops[1].id) or tonumber(drops[1].id)
end

local function MinimapItemId(data, rows)
	local name = rows[1] and rows[1].l
	local fromName = ItemIdFromName(name)
	if fromName then return fromName end
	if type(data) ~= "table" then return nil end
	local guid = PublicText(data.guid)
	if guid then
		local objectId = tonumber(guid:match("GameObject%-%d+%-%d+%-%d+%-%d+%-(%d+)%-"))
		local fromObject = ItemIdFromObject(objectId)
		if fromObject then return fromObject end
	end
	local id = PublicNumber(data.id)
	if not id then return nil end
	local itemName
	if GetItemInfo then
		local ok, found = pcall(GetItemInfo, id)
		if ok then itemName = PublicText(found) end
	end
	local node = ItemIdFromObject(id)
	if itemName and not node then return id end
	if node and not itemName then return node end
	return nil
end

local function AddRow(rows, left, right, lr, lg, lb)
	rows[#rows + 1] = {
		l = left or "",
		r = right or "",
		lr = lr or 1, lg = lg or 1, lb = lb or 1,
		rr = 1, rg = 1, rb = 1,
	}
end

local function AppendItemFacts(rows, itemId)
	itemId = tonumber(itemId)
	if not itemId then return rows end
	if C_Item and C_Item.RequestLoadItemDataByID then
		pcall(C_Item.RequestLoadItemDataByID, itemId)
	end
	local info
	if C_TooltipInfo and C_TooltipInfo.GetItemByID then
		local ok, data = pcall(C_TooltipInfo.GetItemByID, itemId)
		if ok and type(data) == "table" and not IsSecret(data) then info = data end
	end
	if info and type(info.lines) == "table" and not IsSecret(info.lines) then
		for i = 1, #info.lines do
			local line = info.lines[i]
			if type(line) == "table" and not IsSecret(line) then
				local lineType = PublicNumber(line.type)
				if not (i == 1 or lineType == 22) then
					local left = line.leftText
					local right = line.rightText
					if IsSecret(left) or IsSecret(right) then
						rows.secret = true
						rows[#rows + 1] = { l = left or "", r = IsSecret(right) and "" or (right or ""), lr = 1, lg = 1, lb = 1, rr = 1, rg = 1, rb = 1, secret = true }
					elseif (PublicText(left) or PublicText(right)) then
						local lr, lg, lb = 1, 1, 1
						if type(line.leftColor) == "table" and not IsSecret(line.leftColor) then
							lr = PublicNumber(line.leftColor.r) or 1
							lg = PublicNumber(line.leftColor.g) or 1
							lb = PublicNumber(line.leftColor.b) or 1
						end
						AddRow(rows, left or "", right or "", lr, lg, lb)
					end
				end
			end
		end
	end
	local count = 0
	if GetItemCount then
		local ok, n = pcall(GetItemCount, itemId, true)
		if ok then count = PublicNumber(n) or 0 end
	end
	AddRow(rows, "Total: " .. count, "", 0.8, 0.8, 0.8)
	local drops = ForeverDrops and ForeverDrops.Data and ForeverDrops.Data.SourcesForItem
	if drops then
		local ok, sources = pcall(drops, itemId)
		if ok and type(sources) == "table" and #sources > 0 then
			AddRow(rows, "Source", "", 1, 0.82, 0)
			local n = math.min(#sources, 5)
			for i = 1, n do
				local s = sources[i]
				local label = ForeverDrops.Data.SourceName and ForeverDrops.Data.SourceName(s.key, s.rec) or s.key
				if PublicText(label) then
					local chance = math.floor((tonumber(s.chance) or 0) * 1000 + 0.5) / 10
					AddRow(rows, label, string.format("%.1f%%", chance), 1, 1, 1)
				end
			end
		end
	end
	AddRow(rows, "Worth", "", 0.56, 0.82, 0.94)
	AddRow(rows, "Vendor", MoneyCol(VendorCopper(itemId)), 0.84, 0.83, 0.79)
	AddRow(rows, "Auction", MoneyCol(AuctionCopper(itemId, GameTooltip)), 0.84, 0.83, 0.79)
	return rows
end

local function EnrichMinimapRows(rows)
	local data = MinimapMouseoverData()
	if not data then return rows end
	if #rows == 0 and type(data.lines) == "table" and not IsSecret(data.lines) and data.lines[1] then
		for i = 1, #data.lines do
			local line = data.lines[i]
			local left = type(line) == "table" and not IsSecret(line) and line.leftText or nil
			if left ~= nil then
				local row = { l = left, r = "", lr = 1, lg = 0.82, lb = 0, rr = 1, rg = 1, rb = 1, secret = IsSecret(left) or nil }
				rows[#rows + 1] = row
				if row.secret then rows.secret = true end
			end
		end
	end
	local itemId = MinimapItemId(data, rows)
	if itemId then AppendItemFacts(rows, itemId) end
	return rows
end

-- A tainted tooltip can drop a world object's secret lines, such as a camp
-- object's boon, and keep only its name. The world cursor data still has them.
function EnrichWorldRows(rows)
	if CursorOnMinimap() then return rows end
	if not (C_TooltipInfo and C_TooltipInfo.GetWorldCursor) then return rows end
	local ok, data = pcall(C_TooltipInfo.GetWorldCursor)
	if not ok or type(data) ~= "table" or IsSecret(data) then return rows end
	local lines = data.lines
	if type(lines) ~= "table" or IsSecret(lines) or #lines <= #rows then return rows end
	for i = #rows + 1, #lines do
		local line = lines[i]
		if type(line) == "table" and not IsSecret(line) and line.leftText ~= nil then
			local left, right = line.leftText, line.rightText
			local secret = IsSecret(left) or IsSecret(right)
			if IsSecret(right) then right = "" end
			rows[#rows + 1] = { l = left, r = right or "", lr = 1, lg = 1, lb = 1, rr = 1, rg = 1, rb = 1, secret = secret or nil }
			if secret then rows.secret = true end
		end
	end
	return rows
end

local function OwnerStillHovered(tip)
	if not tip or not tip.GetOwner then return false end
	local ok, owner = pcall(tip.GetOwner, tip)
	if not ok or not owner or IsSecret(owner) or not owner.IsMouseOver then return false end
	local overOK, over = pcall(owner.IsMouseOver, owner)
	return overOK and over and true or false
end

-- Item stats and effects as short bullets. Anything not understood stays whole.
local Effects = {}

function Effects.Cap(text)
	return (text:gsub("^%l", string.upper))
end

function Effects.Trim(text)
	return (text:gsub("^%s+", ""):gsub("%s+$", ""))
end

-- "1 |4Sec:Sec;" becomes "1 Sec".
function Effects.Plural(text)
	return (text:gsub("(%d[%d,]*)(%s*)|4([^:;]*):([^;]*);", function(n, gap, one, many)
		return n .. gap .. (n == "1" and one or many)
	end))
end

function Effects.Sentences(text)
	local out = {}
	text = text:gsub("\r", ""):gsub("([%.!%?])%s+(%u)", "%1\n%2"):gsub("([%.!%?])%s+(%d)", "%1\n%2")
	for part in text:gmatch("[^\n]+") do
		part = Effects.Trim(part)
		if part ~= "" then
			out[#out + 1] = (part:gsub("([^%.])%.$", "%1"))
		end
	end
	return out
end

-- Split "5 A, 6 B, and 7 C" only when every piece reads on its own.
function Effects.List(text)
	local marked = text:gsub(",? and ", "\n"):gsub(", ", "\n")
	local parts = {}
	for part in marked:gmatch("[^\n]+") do parts[#parts + 1] = part end
	if #parts < 2 then return { text } end
	local numbers, words = true, true
	for i = 1, #parts do
		if not parts[i]:find("^%d") then numbers = false end
		if not parts[i]:find("^%u%l+$") then words = false end
	end
	if numbers or words then return parts end
	return { text }
end

function Effects.Plus(text)
	if text:find("^%d") then return "+" .. text end
	return Effects.Cap(text)
end

function Effects.Boon(text)
	local what, amount, rest = text:match("^([%a%s]-) is increased by ([%d%.,]+%%?)(.*)$")
	if what then
		what = what:gsub("^experience gained from ", "experience from ")
		return "+" .. amount .. " " .. what .. rest
	end
	amount, rest = text:match("^Restores ([%d,]+) (.+ per %d+ sec)$")
	if amount then return "+" .. amount .. " " .. rest end
	what, amount, rest = text:match("^[Ii]ncreases (.-) by ([%d%.,]+%%?)(.*)$")
	if what and not what:find(" and ") and (rest == "" or rest:find("^ for [%d%.,]+ %a+$")) then
		what = what:gsub("^your ", ""):gsub("^the ", "")
		if not what:find("%d") then return "+" .. amount .. " " .. what .. rest end
	end
	return Effects.Cap(text)
end

function Effects.Parse(label, body)
	local out = {}
	local function add(kind, text) out[#out + 1] = { kind = kind, text = text } end
	local cooldown
	body = Effects.Trim(Effects.Plural(body))
	local before, cd = body:match("^(.-)%s*%(([^%(%)]-[Cc]ooldown)%)$")
	if before and before ~= "" then body, cooldown = before, cd end
	local sentences = Effects.Sentences(body)
	local changed = false
	local notes = {}
	for i = 1, #sentences do
		local s = sentences[i]
		local done = false
		if label == "Use" then
			local gain, span = s:match("^Restores (%d.-) (over [%d%.,]+ %a+)$")
			if not gain then gain = s:match("^Restores (%d.-)$") end
			if gain and not gain:find(" per ") and not gain:find(" every ") and not gain:find(" for ") and not gain:find(" but ") then
				local parts = Effects.List(gain)
				for p = 1, #parts do
					add("bullet", "+" .. parts[p] .. (span and (" " .. span) or ""))
				end
				done, changed = true, true
			elseif s:find("^Must remain seated") or s:find("^Usable only") then
				notes[#notes + 1] = s
				done, changed = true, true
			else
				local wait, verb, rest = s:match("^If you spend at least ([%d%.,]+ %a+) (%a+),? (.*)$")
				local state, gains = (rest or ""):match("^you will become (.-) and gain (.+)$")
				if state then
					local list, dur = gains:match("^(.-) for ([%d%.,]+ %a+)$")
					local head = Effects.Cap(state:lower())
					if dur then head = head .. " for " .. dur else list = gains end
					add("head", head .. " (after " .. wait .. " " .. verb .. ")")
					local parts = Effects.List(list)
					for p = 1, #parts do add("bullet", Effects.Plus(parts[p])) end
					done, changed = true, true
				end
			end
		end
		if not done then
			local extra = s:match("^Additionally, (.+)$") or s:match("^Also (.+)$")
			local boon = Effects.Boon(extra or s)
			if boon:find("^%+") then changed = true end
			add("bullet", boon)
		end
	end
	if #out == 0 and #notes == 0 then return nil end
	if label == "Use" and not changed and #sentences < 2 then return nil end
	for i = 1, #notes do add("note", notes[i]) end
	if cooldown then add("note", cooldown) end
	table.insert(out, 1, { kind = "head", text = label, first = true })
	return out
end

-- Returns replacement rows for one item line, or nil to draw it as is.
function Effects.Rows(row)
	if row.secret or row.r ~= "" or type(row.l) ~= "string" then return nil end
	local text = row.l
	local r, g, b = row.lr, row.lg, row.lb
	local hex, inner = text:match("^|c%x%x(%x%x%x%x%x%x)(.*)|r$")
	if hex then
		text = inner
		r = tonumber(hex:sub(1, 2), 16) / 255
		g = tonumber(hex:sub(3, 4), 16) / 255
		b = tonumber(hex:sub(5, 6), 16) / 255
	end
	text = Effects.Plural(text)
	if text:find("|", 1, true) then return nil end
	if text:find("^[%+%-]%d[%d,%.]*%%? %a") and not text:find("\n") then
		return { { kind = "bullet", text = text, r = r, g = g, b = b } }
	end
	local label, body = text:match("^(Use): (.+)$")
	if not label then label, body = text:match("^(Equip): (.+)$") end
	if not label then label, body = text:match("^(Chance on hit): (.+)$") end
	if not label then return nil end
	local out = Effects.Parse(label, body)
	if not out then return nil end
	for i = 1, #out do out[i].r, out[i].g, out[i].b = r, g, b end
	return out
end

local NEXT_RANK = {
	[53] = 2589,
	[72] = 1671,
	[78] = 284,
	[99] = 1735,
	[100] = 6178,
	[284] = 285,
	[285] = 1608,
	[408] = 8643,
	[465] = 10290,
	[633] = 2800,
	[643] = 10291,
	[694] = 7400,
	[703] = 8631,
	[769] = 9754,
	[772] = 6546,
	[779] = 780,
	[780] = 769,
	[845] = 7369,
	[1032] = 10292,
	[1079] = 9492,
	[1082] = 3029,
	[1160] = 6190,
	[1464] = 8820,
	[1608] = 11564,
	[1671] = 1672,
	[1715] = 7372,
	[1735] = 9490,
	[1742] = 1753,
	[1752] = 1757,
	[1753] = 1754,
	[1754] = 1755,
	[1755] = 1756,
	[1756] = 16697,
	[1757] = 1758,
	[1758] = 1759,
	[1759] = 1760,
	[1760] = 8621,
	[1766] = 1767,
	[1767] = 1768,
	[1768] = 1769,
	[1776] = 1777,
	[1777] = 8629,
	[1784] = 1785,
	[1785] = 1786,
	[1786] = 1787,
	[1822] = 1823,
	[1823] = 1824,
	[1824] = 9904,
	[1850] = 9821,
	[1856] = 1857,
	[1943] = 8639,
	[1966] = 6768,
	[2018] = 3100,
	[2070] = 11297,
	[2098] = 6760,
	[2108] = 3104,
	[2259] = 3101,
	[2366] = 2368,
	[2383] = 8387,
	[2550] = 3102,
	[2575] = 2576,
	[2577] = 2578,
	[2578] = 2579,
	[2580] = 8388,
	[2589] = 2590,
	[2590] = 2591,
	[2591] = 8721,
	[2649] = 14916,
	[2800] = 10310,
	[2947] = 8316,
	[2983] = 8696,
	[3010] = 3009,
	[3029] = 5201,
	[3100] = 3538,
	[3101] = 3464,
	[3102] = 3413,
	[3104] = 3811,
	[3110] = 7799,
	[3273] = 3274,
	[3274] = 7924,
	[3413] = 18260,
	[3464] = 11611,
	[3538] = 9785,
	[3564] = 10248,
	[3570] = 11993,
	[3716] = 7809,
	[3811] = 10662,
	[3908] = 3909,
	[3909] = 3910,
	[3910] = 12180,
	[4036] = 4037,
	[4037] = 4038,
	[4038] = 12656,
	[4187] = 4188,
	[4188] = 4189,
	[4189] = 4190,
	[4190] = 4191,
	[4191] = 4192,
	[4192] = 4193,
	[4193] = 4194,
	[4194] = 5041,
	[5041] = 5042,
	[5171] = 6774,
	[5201] = 9849,
	[5211] = 6798,
	[5215] = 6783,
	[5217] = 6793,
	[5221] = 6800,
	[5242] = 6192,
	[5308] = 20658,
	[5487] = 9634,
	[6178] = 11578,
	[6190] = 11554,
	[6192] = 11549,
	[6280] = 6281,
	[6281] = 6282,
	[6282] = 6283,
	[6283] = 6286,
	[6307] = 7804,
	[6311] = 6314,
	[6314] = 6315,
	[6315] = 6316,
	[6316] = 6317,
	[6328] = 6331,
	[6331] = 6332,
	[6332] = 6333,
	[6333] = 6334,
	[6343] = 8198,
	[6360] = 7813,
	[6443] = 6444,
	[6444] = 6445,
	[6445] = 6446,
	[6446] = 6447,
	[6546] = 6547,
	[6547] = 6548,
	[6548] = 11572,
	[6552] = 6554,
	[6572] = 6574,
	[6574] = 7379,
	[6673] = 5242,
	[6760] = 6761,
	[6761] = 6762,
	[6762] = 8623,
	[6768] = 8637,
	[6770] = 2070,
	[6783] = 9913,
	[6785] = 6787,
	[6787] = 9866,
	[6793] = 9845,
	[6798] = 8983,
	[6800] = 8992,
	[6807] = 6808,
	[6808] = 6809,
	[6809] = 8972,
	[7294] = 10298,
	[7369] = 11608,
	[7371] = 26177,
	[7372] = 7373,
	[7379] = 11600,
	[7384] = 7887,
	[7386] = 7405,
	[7400] = 7402,
	[7402] = 20559,
	[7405] = 8380,
	[7411] = 7412,
	[7412] = 7413,
	[7413] = 13920,
	[7620] = 7731,
	[7731] = 7732,
	[7732] = 18248,
	[7799] = 7800,
	[7800] = 7801,
	[7801] = 7802,
	[7802] = 11762,
	[7804] = 7805,
	[7805] = 11766,
	[7809] = 7810,
	[7810] = 7811,
	[7811] = 11774,
	[7812] = 19438,
	[7813] = 11784,
	[7814] = 7815,
	[7815] = 7816,
	[7816] = 11778,
	[7887] = 11584,
	[7924] = 10846,
	[8198] = 8204,
	[8204] = 8205,
	[8205] = 11580,
	[8316] = 8317,
	[8317] = 11770,
	[8380] = 11596,
	[8613] = 8617,
	[8617] = 8618,
	[8618] = 10768,
	[8621] = 11293,
	[8623] = 8624,
	[8624] = 11299,
	[8629] = 11285,
	[8631] = 8632,
	[8632] = 8633,
	[8633] = 11289,
	[8637] = 11303,
	[8639] = 8640,
	[8640] = 11273,
	[8647] = 8649,
	[8649] = 8650,
	[8650] = 11197,
	[8676] = 8724,
	[8696] = 11305,
	[8721] = 11279,
	[8724] = 8725,
	[8725] = 11267,
	[8820] = 11604,
	[8972] = 9745,
	[8992] = 9829,
	[8998] = 9000,
	[9000] = 9892,
	[9005] = 9823,
	[9007] = 9824,
	[9490] = 9747,
	[9492] = 9493,
	[9493] = 9752,
	[9745] = 9880,
	[9747] = 9898,
	[9752] = 9894,
	[9823] = 9827,
	[9824] = 9826,
	[9829] = 9830,
	[9845] = 9846,
	[9849] = 9850,
	[9866] = 9867,
	[9880] = 9881,
	[9894] = 9896,
	[10290] = 643,
	[10291] = 1032,
	[10292] = 10293,
	[10298] = 10299,
	[10299] = 10300,
	[10300] = 10301,
	[11197] = 11198,
	[11267] = 11268,
	[11268] = 11269,
	[11273] = 11274,
	[11274] = 11275,
	[11279] = 11280,
	[11280] = 11281,
	[11281] = 25300,
	[11285] = 11286,
	[11289] = 11290,
	[11293] = 11294,
	[11299] = 11300,
	[11300] = 31016,
	[11303] = 25302,
	[11549] = 11550,
	[11550] = 11551,
	[11551] = 25289,
	[11554] = 11555,
	[11555] = 11556,
	[11564] = 11565,
	[11565] = 11566,
	[11566] = 11567,
	[11567] = 25286,
	[11572] = 11573,
	[11573] = 11574,
	[11580] = 11581,
	[11584] = 11585,
	[11596] = 11597,
	[11600] = 11601,
	[11601] = 25288,
	[11604] = 11605,
	[11608] = 11609,
	[11609] = 20569,
	[11762] = 11763,
	[11766] = 11767,
	[11770] = 11771,
	[11774] = 11775,
	[11778] = 11779,
	[11779] = 11780,
	[11784] = 11785,
	[12294] = 21551,
	[14916] = 14917,
	[14917] = 14918,
	[14918] = 14919,
	[14919] = 14920,
	[14920] = 14921,
	[16827] = 16828,
	[16828] = 16829,
	[16829] = 16830,
	[16830] = 16831,
	[16831] = 16832,
	[16832] = 3010,
	[17253] = 17255,
	[17255] = 17256,
	[17256] = 17257,
	[17257] = 17258,
	[17258] = 17259,
	[17259] = 17260,
	[17260] = 17261,
	[17735] = 17750,
	[17750] = 17751,
	[17751] = 17752,
	[17767] = 17850,
	[17850] = 17851,
	[17851] = 17852,
	[17852] = 17853,
	[17853] = 17854,
	[19244] = 19647,
	[19438] = 19440,
	[19440] = 19441,
	[19441] = 19442,
	[19442] = 19443,
	[19478] = 19655,
	[19505] = 19731,
	[19655] = 19656,
	[19656] = 19660,
	[19731] = 19734,
	[19734] = 19736,
	[19876] = 19895,
	[19888] = 19897,
	[19891] = 19899,
	[19895] = 19896,
	[19897] = 19898,
	[19899] = 19900,
	[20154] = 21084,
	[20252] = 20616,
	[20559] = 20560,
	[20616] = 20617,
	[20658] = 20660,
	[20660] = 20661,
	[20661] = 20662,
	[21551] = 21552,
	[21552] = 21553,
	[22568] = 22827,
	[22571] = 1238074,
	[22827] = 22828,
	[22828] = 22829,
	[22829] = 31018,
	[22842] = 22895,
	[22895] = 22896,
	[23099] = 23109,
	[23109] = 23110,
	[23145] = 23147,
	[23147] = 23148,
	[23881] = 23892,
	[23892] = 23893,
	[23893] = 23894,
	[23922] = 23923,
	[23923] = 23924,
	[23924] = 23925,
	[23992] = 24439,
	[24423] = 24577,
	[24439] = 24444,
	[24444] = 24445,
	[24446] = 24447,
	[24447] = 24448,
	[24448] = 24449,
	[24450] = 24452,
	[24452] = 24453,
	[24488] = 24505,
	[24492] = 24502,
	[24493] = 24497,
	[24497] = 24500,
	[24500] = 24501,
	[24502] = 24503,
	[24503] = 24504,
	[24505] = 24506,
	[24506] = 24507,
	[24545] = 24549,
	[24549] = 24550,
	[24550] = 24551,
	[24551] = 24552,
	[24552] = 24553,
	[24553] = 24554,
	[24554] = 24555,
	[24555] = 24629,
	[24577] = 24578,
	[24578] = 24579,
	[24583] = 24586,
	[24586] = 24587,
	[24603] = 24597,
	[24604] = 24605,
	[24605] = 24603,
	[24629] = 24630,
	[24640] = 24583,
	[24844] = 25008,
	[25008] = 25009,
	[25009] = 25010,
	[25010] = 25011,
	[25011] = 25012,
	[26090] = 26187,
	[26177] = 26178,
	[26178] = 26179,
	[26179] = 26201,
	[26187] = 26188,
	[26188] = 1264455,
	[33388] = 33391,
	[399956] = 1241582,
	[399963] = 1241505,
	[407995] = 1238069,
	[414644] = 1235826,
	[444678] = 444681,
	[1235826] = 1235827,
	[1238069] = 1238070,
	[1238074] = 1238075,
	[1238075] = 1238077,
	[1240193] = 1464,
	[1240365] = 1240366,
	[1240366] = 1240367,
	[1240367] = 1240368,
	[1240927] = 1240928,
	[1240928] = 1240929,
	[1240929] = 1240930,
	[1240943] = 1240954,
	[1240944] = 1240955,
	[1240945] = 1240956,
	[1240946] = 1240957,
	[1240947] = 1240958,
	[1240948] = 1240959,
	[1240949] = 1240960,
	[1240950] = 1240961,
	[1240951] = 1240962,
	[1240952] = 1240963,
	[1240953] = 1240964,
	[1240954] = 1240965,
	[1240955] = 1240966,
	[1240956] = 1240967,
	[1240957] = 1240968,
	[1240959] = 1240970,
	[1240960] = 1240971,
	[1240961] = 1240972,
	[1240962] = 1240973,
	[1240963] = 1240974,
	[1240964] = 1240976,
	[1240965] = 1240977,
	[1240966] = 1240979,
	[1240967] = 1240980,
	[1240968] = 1240981,
	[1240970] = 1240983,
	[1240971] = 1240984,
	[1240972] = 1240985,
	[1240973] = 1240986,
	[1240974] = 1240987,
	[1240976] = 1240988,
	[1241505] = 1241507,
	[1241507] = 1241508,
	[1241508] = 1241509,
	[1241582] = 1241584,
	[1263849] = 1263850,
	[1263850] = 1082,
	[1264494] = 1264497,
	[1264497] = 1264498,
	[1264498] = 1264501,
	[1264501] = 1264502,
	[1264735] = 1264736,
	[1264736] = 1264739,
	[1264739] = 1264741,
	[1264741] = 1264742,
	[1264758] = 1264927,
	[1264927] = 1264929,
	[1264929] = 1264930,
	[1264930] = 1264933,
	[1265038] = 1265039,
	[1265039] = 1265040,
	[1265040] = 1265041,
	[1265041] = 1265042,
	[1265054] = 1265055,
	[1265055] = 1265056,
	[1265056] = 1265057,
	[1265057] = 1265058,
	[1265065] = 1265066,
	[1265066] = 1265067,
	[1265067] = 1265068,
	[1265068] = 1265069,
	[1265843] = 1265878,
	[1265878] = 1265880,
	[1265880] = 1265881,
	[1265881] = 1265883,
	[1265899] = 1265901,
	[1265901] = 1265902,
	[1265902] = 1265903,
	[1265903] = 1265904,
	[1316709] = 1325756,
	[1325756] = 1325757,
	[1325757] = 1325758,
	[1328616] = 414644,
	[1328617] = 1328616,
	[1328618] = 22568,
	[1329283] = 1329549,
}
local RANK_FACT = {
	[1328618] = { rank = 1, level = 24, stepLo = 30, stepHi = 30, energy = 0.7 },
	[22568] = { rank = 2, level = 32, stepLo = 45, stepHi = 50, energy = 1.2 },
	[22827] = { rank = 3, level = 40, stepLo = 74, stepHi = 74, energy = 1.8 },
	[22828] = { rank = 4, level = 48, stepLo = 115, stepHi = 115, energy = 2.5 },
	[22829] = { rank = 5, level = 56, stepLo = 160, stepHi = 160, energy = 3.1 },
	[31018] = { rank = 6, level = 60, stepLo = 181, stepHi = 181, energy = 3.3 },
}
local scaleCache = {}

local function SpellIdFromTip(tip)
	if not tip then return nil end
	if tip.GetTooltipData then
		local ok, data = pcall(tip.GetTooltipData, tip)
		if ok and type(data) == "table" and not IsSecret(data) then
			local link = data.hyperlink
			if type(link) == "string" and not IsSecret(link) then
				local id = PublicNumber(tonumber(link:match("spell:(%d+)")))
				if id and id > 0 then return id end
			end
			local id = PublicNumber(data.id)
			local spellType = Enum and Enum.TooltipDataType and Enum.TooltipDataType.Spell
			if id and id > 0 and spellType and not IsSecret(data.type) and data.type == spellType then return id end
		end
	end
	if tip.GetSpell then
		local ok, _name, second, third = pcall(tip.GetSpell, tip)
		if ok then
			local id = PublicNumber(third) or PublicNumber(second)
			if id and id > 0 then return id end
		end
	end
	return nil
end

local function ComboFromText(text)
	if type(text) ~= "string" or text == "" or IsSecret(text) then return nil end
	local hits = {}
	local plain = PlainTip(text)
	for n, lo, hi in plain:gmatch("(%d+)%s+points?%s*:?%s*(%d+)%s*%-%s*(%d+)%s+damage") do
		hits[tonumber(n)] = { tonumber(lo), tonumber(hi) }
	end
	return hits
end

local function ComboFromRows(rows)
	local hits = {}
	local blob = ""
	for i = 1, #rows do
		local row = rows[i]
		if row and not row.secret then
			local left = PlainTip(row.l)
			local right = PlainTip(row.r)
			blob = blob .. "\n" .. left .. " " .. right
			local n = tonumber(left:match("^(%d+)%s+points?"))
			local lo, hi = (left .. " " .. right):match("(%d+)%s*%-%s*(%d+)%s+damage")
			if n and lo and hi then hits[n] = { tonumber(lo), tonumber(hi) } end
		end
	end
	local fromText = ComboFromText(blob)
	if fromText then
		for n, pair in pairs(fromText) do
			if not hits[n] then hits[n] = pair end
		end
	end
	return hits, blob
end

local function StepBounds(hits)
	if not hits then return nil end
	local lo, hi
	for n = 2, 5 do
		local prev, cur = hits[n - 1], hits[n]
		if prev and cur then
			local dlo = cur[1] - prev[1]
			local dhi = cur[2] - prev[2]
			if not lo or dlo < lo then lo = dlo end
			if not lo or dhi < lo then lo = math.min(lo or dhi, dhi) end
			if not hi or dlo > hi then hi = dlo end
			if not hi or dhi > hi then hi = math.max(hi or dhi, dhi) end
		end
	end
	return lo, hi
end

local function StepText(lo, hi)
	if not lo or not hi then return nil end
	if lo == hi then return "+" .. lo .. " damage" end
	return "+" .. lo .. " to +" .. hi .. " damage"
end

local function EnergyFromText(text)
	if type(text) ~= "string" or IsSecret(text) then return nil end
	local energy = PlainTip(text):match("energy into%s+([%d%.]+)")
	return energy
end

local function SpellDesc(id)
	if not id then return nil end
	if C_Spell and C_Spell.GetSpellDescription then
		local ok, text = pcall(C_Spell.GetSpellDescription, id)
		if ok and type(text) == "string" and text ~= "" and not IsSecret(text) then return text end
	end
	if GetSpellDescription then
		local ok, text = pcall(GetSpellDescription, id)
		if ok and type(text) == "string" and text ~= "" and not IsSecret(text) then return text end
	end
	return nil
end

local function RankFact(id)
	if not id then return nil end
	if scaleCache[id] then return scaleCache[id] end
	local fact = {}
	local stored = RANK_FACT[id]
	if stored then
		fact.rank = stored.rank
		fact.level = stored.level
		fact.stepLo = stored.stepLo
		fact.stepHi = stored.stepHi
		fact.energy = stored.energy
	end
	local text = SpellDesc(id)
	if text then
		local lo, hi = StepBounds(ComboFromText(text))
		if lo and hi then
			fact.stepLo = lo
			fact.stepHi = hi
		end
		local energy = EnergyFromText(text)
		if energy then fact.energy = tonumber(energy) or energy end
	end
	if C_Spell and C_Spell.GetSpellSubtext then
		local ok, sub = pcall(C_Spell.GetSpellSubtext, id)
		if ok and type(sub) == "string" and not IsSecret(sub) then
			local rank = tonumber(sub:match("Rank%s+(%d+)"))
			if rank then fact.rank = rank end
		end
	end
	if (not fact.level or fact.level == 0) and C_Spell and C_Spell.GetSpellLevelLearned then
		local ok, level = pcall(C_Spell.GetSpellLevelLearned, id)
		if ok and not IsSecret(level) and type(level) == "number" and level > 0 then fact.level = level end
	end
	if not fact.stepLo then return nil end
	scaleCache[id] = fact
	return fact
end

local function ScaleRow(rows, left, right)
	rows[#rows + 1] = {
		l = left,
		r = right or "",
		lr = 0.84, lg = 0.83, lb = 0.79,
		rr = 1, rg = 0.92, rb = 0.55,
	}
end

local function AppendScale(rows, tip)
	local hits, blob = ComboFromRows(rows)
	local count = 0
	for n = 1, 5 do
		if hits[n] then count = count + 1 end
	end
	if count < 2 then return rows end
	local out = {}
	for i = 1, #rows do out[i] = rows[i] end
	ScaleRow(out, "Scale", "")
	local lo, hi = StepBounds(hits)
	local step = StepText(lo, hi)
	if step then ScaleRow(out, "Each extra point", step) end
	if hits[1] and hits[5] then
		local dlo = hits[5][1] - hits[1][1]
		local dhi = hits[5][2] - hits[1][2]
		local span = dlo == dhi and ("+" .. dlo .. " damage") or ("+" .. dlo .. " to +" .. dhi .. " damage")
		ScaleRow(out, "5 points vs 1", span)
	end
	local energy = EnergyFromText(blob)
	if energy then ScaleRow(out, "Each extra energy", "+" .. energy .. " damage") end
	local level = UnitLevel and UnitLevel("player")
	if level and not IsSecret(level) and type(level) == "number" and level > 0 then
		ScaleRow(out, "Your level", tostring(level))
	end
	local id = SpellIdFromTip(tip)
	local fact = id and RankFact(id)
	if fact and fact.rank then
		local label = "Rank " .. fact.rank
		if fact.level and fact.level > 0 then label = label .. ", level " .. fact.level end
		ScaleRow(out, label, (step or StepText(fact.stepLo, fact.stepHi) or "") .. " per point")
	end
	local seen = 0
	local cur = id
	while cur and seen < 8 do
		seen = seen + 1
		local nxt = NEXT_RANK[cur]
		if not nxt then break end
		cur = nxt
		local later = RankFact(cur)
		if later and later.stepLo then
			local label = later.rank and ("Rank " .. later.rank) or "Next rank"
			if later.level and later.level > 0 then label = label .. ", level " .. later.level end
			local right = (StepText(later.stepLo, later.stepHi) or "") .. " per point"
			if later.energy and (not energy or tostring(later.energy) ~= tostring(energy)) then
				right = right .. ", +" .. later.energy .. " per energy"
			end
			ScaleRow(out, label, right)
		end
	end
	return out
end

-- Other addons repeat the same item facts. Keep one copy of each, and keep any detail the second copy adds.
local function CompactItemRows(rows)
	local function plainOf(row)
		if not row or row.secret or IsSecret(row.l) or IsSecret(row.r) then return nil end
		return PlainTip(row.l), PlainTip(row.r)
	end
	local function materialName(plain)
		plain = (plain or ""):gsub("^%s+", ""):gsub("%s+$", "")
		return (plain:gsub("%s+x[%d%.]+$", ""))
	end
	local function quantityOf(plain)
		return (plain or ""):match("%s+(x[%d%.]+)%s*$")
	end
	local function withQuantity(text, qty)
		if not qty or text:find(qty, 1, true) then return text end
		if text:find("|r", 1, true) then return (text:gsub("|r$", " " .. qty .. "|r")) end
		return text .. " " .. qty
	end
	local function deHeader(plain)
		return plain:find("Disenchant possibilities", 1, true) or plain == "Disenchants into" or plain:find("^Disenchants into", 1)
	end
	local function deStart(plain)
		return plain:find("DE value", 1, true) or deHeader(plain) or plain:find("Material auction", 1, true)
	end
	local function sectionBreak(plain)
		return plain == "Inventory" or plain == "Forever Drops" or plain == "Worth" or plain == "Source"
			or plain:find("^AH Price", 1) or plain:find("ItemTree", 1, true) or plain:find("Hold Ctrl", 1, true)
			or plain:find("No rank", 1, true) or plain:find("Rank #", 1, true) or plain == "Keep"
	end

	local kept, seen, seenInv, skipInv = {}, {}, false, false
	local blocks, block = {}, nil
	local i = 1
	while i <= #rows do
		local row = rows[i]
		local plain, right = plainOf(row)
		if not plain then
			kept[#kept + 1] = row
			block = nil
			skipInv = false
		elseif plain:find("^Sell Price", 1) then
			-- Worth already shows the vendor price.
		elseif plain == "Inventory" and seenInv then
			skipInv = true
		elseif skipInv then
			local cont = right:find("Total:", 1, true) or right:find("Bags:", 1, true) or right:find("Bank", 1, true) or right:find("Mail", 1, true)
			if plain ~= "Inventory" and not cont then
				skipInv = false
				i = i - 1
			end
		else
			if plain == "Inventory" then seenInv = true end
			local key = plain .. "\t" .. right
			if seen[key] and plain ~= "" then
				-- Same line already kept.
			elseif deStart(plain) or block then
				if deStart(plain) and not block then
					block = {}
					blocks[#blocks + 1] = block
				end
				if block and (deStart(plain) or not sectionBreak(plain)) then
					block[#block + 1] = row
					if sectionBreak(plain) and not deStart(plain) then
						block[#block] = nil
						block = nil
						i = i - 1
					end
				else
					block = nil
					i = i - 1
				end
			else
				seen[key] = true
				kept[#kept + 1] = row
			end
		end
		i = i + 1
	end

	if #blocks > 0 then
		local merged, materials, notes, values = {}, {}, {}, {}
		for b = 1, #blocks do
			for r = 1, #blocks[b] do
				local row = blocks[b][r]
				local plain, right = plainOf(row)
				if not plain then
					merged[#merged + 1] = row
				elseif deHeader(plain) then
					if right ~= "" and not notes[right] then
						notes[right] = true
						merged[#merged + 1] = { l = right, r = "", lr = 0.6, lg = 0.6, lb = 0.6, rr = 1, rg = 1, rb = 1 }
					end
				elseif plain:find("DE value", 1, true) or plain:find("Value %(Auctionator%)", 1) or plain:find("Value (Auctionator)", 1, true) then
					local stamp = right ~= "" and right or plain
					if not values[stamp] then
						values[stamp] = true
						merged[#merged + 1] = row
					end
				elseif plain:find("Material auction", 1, true) then
					if not notes[plain] then
						notes[plain] = true
						merged[#merged + 1] = row
					end
				else
					local name = materialName(plain)
					local prev = materials[name]
					if not prev then
						materials[name] = #merged + 1
						merged[#merged + 1] = row
					else
						local qty = quantityOf(plain)
						local keptRow = merged[prev]
						if qty and not IsSecret(keptRow.l) then keptRow.l = withQuantity(keptRow.l, qty) end
						if (keptRow.r == nil or keptRow.r == "") and right ~= "" then keptRow.r = row.r end
					end
				end
			end
		end
		-- Disenchant sat where the first block started. Put the merged block back there.
		local insertAt = #kept + 1
		for n = 1, #kept do
			local plain = plainOf(kept[n])
			if plain and (plain == "Inventory" or plain == "Forever Drops" or plain == "Worth" or plain:find("^AH Price", 1)) then
				insertAt = n
				break
			end
		end
		for n = #merged, 1, -1 do table.insert(kept, insertAt, merged[n]) end
	end
	return kept
end

local function PaintPanel(panel)
	local tip = panel.tip
	if not tip or not tip:IsShown() then
		-- A shop rebuild hides the tip for a moment. The leave timer closes the panel.
		return
	end
	-- Other addons and the minimap write their lines first. Format after that.
	EnsureOwnLines(tip)
	local rows = ReadTipLines(tip)
	if tip == GameTooltip then rows = EnrichMinimapRows(rows) end
	if tip == GameTooltip then rows = EnrichWorldRows(rows) end
	if (tip == GameTooltip or tip == ItemRefTooltip) and ItemIdFromTooltip(tip) then
		rows = CompactItemRows(rows)
	end
	local spellTip = false
	local itemTip = false
	local scaleTip = false
	if tip.GetSpell then
		local okS, spellName = pcall(tip.GetSpell, tip)
		spellTip = okS and not IsSecret(spellName) and type(spellName) == "string" and spellName ~= ""
	end
	if tip == GameTooltip or tip == ItemRefTooltip then
		local itemId = ItemIdFromTooltip(tip)
		if itemId then
			itemTip = true
			spellTip = false
			-- Rebuild the price block from our own strings. A blank auction amount was dropping the value.
			local kept = {}
			for i = 1, #rows do
				local plain = rows[i].secret and "" or PlainTip(rows[i].l)
				if plain ~= "Worth" and plain ~= "Vendor" and plain ~= "Auction" then
					kept[#kept + 1] = rows[i]
				end
			end
			kept[#kept + 1] = { l = "Worth", r = "", lr = 0.56, lg = 0.82, lb = 0.94, rr = 1, rg = 1, rb = 1 }
			kept[#kept + 1] = { l = "Vendor", r = MoneyCol(VendorCopper(itemId)), lr = 0.84, lg = 0.83, lb = 0.79, rr = 1, rg = 1, rb = 1 }
			kept[#kept + 1] = { l = "Auction", r = AuctionText(itemId, tip), lr = 0.84, lg = 0.83, lb = 0.79, rr = 1, rg = 1, rb = 1 }
			rows = kept
		end
	end
	if spellTip and not rows.secret then
		local scaled = AppendScale(rows, tip)
		if scaled ~= rows then
			rows = scaled
			scaleTip = true
		end
	end
	if #rows == 0 then
		-- One empty read while the hover is still up used to hide the panel and flash the native tip.
		if panel:IsShown() and panel.sig then
			SetTipFace(tip, 0)
			return
		end
		SetTipFace(tip, 1)
		panel:Hide()
		return
	end
	local sig = TipSignature(tip, rows)
	if panel.sig ~= sig then panel.laidOut = nil end
	-- The first paint can measure a line before it has wrapped. Paint once more.
	if panel.sig == sig and panel:IsShown() and panel.laidOut then
		-- Secret text all looks alike here. Moving from a quest area onto a herb inside it
		-- keeps one line, so copy the current text over every time.
		local slots = panel.secretSlots
		if slots then
			for i = 1, #rows do
				if slots[i] then slots[i]:SetText(rows[i].l) end
			end
		end
		SetTipFace(tip, 0)
		SetEquipTab(panel, tip)
		if tip == ItemRefTooltip then PlacePanel(panel, tip) else LayoutTips() end
		panel:SetAlpha(1)
		return
	end
	if panel.sig == sig and panel:IsShown() then panel.laidOut = true end
	panel.sig = sig
	panel.secretSlots = nil

	local buckets = {}
	local current = "Item"
	for i = 1, #rows do
		if rows[i].secret then rows[i].src = i end
				local plain = rows[i].secret and "" or PlainTip(rows[i].l)
		if plain == "" and not rows[i].secret then plain = PlainTip(rows[i].r) end
		current = SectionOf(plain, current)
		buckets[current] = buckets[current] or {}
		local list = buckets[current]
		list[#list + 1] = rows[i]
	end

	panel.lines = panel.lines or {}
	local used = 0
	local y = -8
	local width = 360
	local tipWide = 0
	if tip.GetWidth then
		local okWide, measuredWide = pcall(tip.GetWidth, tip)
		if okWide and not IsSecret(measuredWide) and type(measuredWide) == "number" then tipWide = measuredWide end
	end
	local wrapFull = 400
	if tipWide > 120 then wrapFull = math.max(320, math.min(560, tipWide - 28)) end
	local wrapSide = math.max(220, wrapFull - 140)
	local needW = 160
	local function placeRight(line, y, inset)
		line:SetWordWrap(false)
		line:SetJustifyH("RIGHT")
		local wide = 24
		if line.GetStringWidth then
			local ok, measured = pcall(line.GetStringWidth, line)
			if ok and not IsSecret(measured) and type(measured) == "number" and measured > 0 then
				wide = math.ceil(measured) + 2
			end
		end
		local plain = line.GetText and PlainTip(line:GetText()) or ""
		if #plain > 2 then wide = math.max(wide, #plain * 7) end
		-- The width stays open. A tight width made "30 yd range" wrap and spill past the edge.
		line.lvRight = true
		if line.SetWidth then line:SetWidth(0) end
		line:ClearAllPoints()
		line:SetPoint("TOPRIGHT", panel, "TOPRIGHT", -(inset or 16), y)
		return wide
	end
	local function take()
		used = used + 1
		local line = panel.lines[used]
		if not line then
			line = panel:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
			panel.lines[used] = line
		end
		-- A reused line keeps the last width, font, and justify. Worth then draws on the far side.
		line.indent = nil
		line:ClearAllPoints()
		if line.SetFontObject then line:SetFontObject(GameFontHighlight) end
		if line.SetWidth then pcall(line.SetWidth, line, 0) end
		if line.SetWordWrap then line:SetWordWrap(false) end
		line:SetJustifyH("LEFT")
		line.lvRight = nil
		line:Show()
		return line
	end

	for s = 1, #SECTION_ORDER do
		local key = SECTION_ORDER[s]
		local list = buckets[key]
		if list and #list > 0 then
			if key ~= "Item" then
				y = y - 6
				local head = take()
				head:ClearAllPoints()
				head:SetPoint("TOPLEFT", panel, "TOPLEFT", 10, y)
				if head.SetFontObject then head:SetFontObject(GameFontNormal) end
				head:SetText(string.upper(key == "Gear" and "Rank" or key))
				head:SetTextColor(0.49, 0.78, 1)
				y = y - 18
			end
			if key == "Gear" then
				local verdict = take()
				verdict:ClearAllPoints()
				verdict:SetPoint("TOPLEFT", panel, "TOPLEFT", 10, y)
				verdict:SetWidth(340)
				verdict:SetWordWrap(true)
				verdict:SetText(GearVerdict(list))
				verdict:SetTextColor(BurroSkin.heading[1], BurroSkin.heading[2], BurroSkin.heading[3])
				y = y - 28
				local cols = take()
				cols:ClearAllPoints()
				cols:SetPoint("TOPLEFT", panel, "TOPLEFT", 10, y)
				cols:SetText("Spec                         Rank    Meaning")
				cols:SetTextColor(BurroSkin.muted[1], BurroSkin.muted[2], BurroSkin.muted[3])
				y = y - 16
			elseif key == "Source" then
				local drops = DropRows(tip)
				if drops then
					local cols = take()
					cols:ClearAllPoints()
					cols:SetPoint("TOPLEFT", panel, "TOPLEFT", 10, y)
					cols:SetText("Where")
					cols:SetTextColor(BurroSkin.muted[1], BurroSkin.muted[2], BurroSkin.muted[3])
					local chanceHead = take()
					chanceHead:SetText("Chance")
					chanceHead:SetTextColor(BurroSkin.muted[1], BurroSkin.muted[2], BurroSkin.muted[3])
					placeRight(chanceHead, y, 72)
					local lootHead = take()
					lootHead:SetText("Loots")
					lootHead:SetTextColor(BurroSkin.muted[1], BurroSkin.muted[2], BurroSkin.muted[3])
					placeRight(lootHead, y, 16)
					y = y - 16
					for d = 1, #drops do
						local line = take()
						line:ClearAllPoints()
						line:SetPoint("TOPLEFT", panel, "TOPLEFT", 10, y)
						line:SetText(drops[d].name)
						line:SetTextColor(BurroSkin.text[1], BurroSkin.text[2], BurroSkin.text[3])
						local chance = take()
						chance:ClearAllPoints()
						chance:SetText(string.format("%.1f%%", drops[d].chance))
						chance:SetTextColor(BurroSkin.accent[1], BurroSkin.accent[2], BurroSkin.accent[3])
						placeRight(chance, y, 72)
						local loots = take()
						loots:SetText(tostring(drops[d].samples))
						placeRight(loots, y, 16)
						loots:SetTextColor(BurroSkin.muted[1], BurroSkin.muted[2], BurroSkin.muted[3])
						y = y - 16
					end
				end
			elseif key == "Disenchant" or key == "Worth" then
				local cols = take()
				cols:ClearAllPoints()
				cols:SetPoint("TOPLEFT", panel, "TOPLEFT", 10, y)
				cols:SetText(key == "Worth" and "Price" or "Material")
				cols:SetTextColor(BurroSkin.muted[1], BurroSkin.muted[2], BurroSkin.muted[3])
				local amount = take()
				amount:SetText(key == "Worth" and "Amount" or "Chance")
				amount:SetTextColor(BurroSkin.muted[1], BurroSkin.muted[2], BurroSkin.muted[3])
				placeRight(amount, y, 16)
				y = y - 16
			end
			for i = 1, #list do
				local row = list[i]
				local plainRow = row.secret and "" or PlainTip(row.l)
				local effects = (key == "Item" and i > 1) and Effects.Rows(row) or nil
				if effects then
					local nextFx = list[i + 1] and Effects.Rows(list[i + 1]) or nil
					local group = effects[1].kind == "head" and effects[1].text or "stat"
					local nextGroup = nextFx and (nextFx[1].kind == "head" and nextFx[1].text or "stat")
					for e = 1, #effects do
						local fx = effects[e]
						local indent = 0
						if fx.first and group ~= "Use" and list.fxGroup == group then
							fx.skip = true
						elseif fx.kind == "head" then
							if not fx.first then y = y - 6 elseif i > 2 then y = y - 4 end
						elseif fx.kind == "bullet" then
							indent = 14
							local dot = take()
							dot:SetPoint("TOPLEFT", panel, "TOPLEFT", 12, y)
							dot:SetText("\226\128\162")
							dot:SetTextColor(fx.r, fx.g, fx.b)
						elseif effects[e - 1] and effects[e - 1].kind ~= "note" then
							y = y - 4
						end
						if not fx.skip then
									local line = take()
									line.indent = indent
									line:SetPoint("TOPLEFT", panel, "TOPLEFT", 10 + indent, y)
									local fxW = wrapFull - indent
									line:SetWidth(fxW)
									line:SetText(fx.text)
									if fx.kind == "head" then
										line:SetTextColor(BurroSkin.accent[1], BurroSkin.accent[2], BurroSkin.accent[3])
									elseif fx.kind == "note" then
										line:SetTextColor(BurroSkin.muted[1], BurroSkin.muted[2], BurroSkin.muted[3])
									else
										line:SetTextColor(fx.r, fx.g, fx.b)
									end
									-- In combat the game can hand back a width addons may not compare.
									local wide = 0
									local measure = line.GetUnboundedStringWidth or line.GetStringWidth
									if measure then
										local okW, measured = pcall(measure, line)
										if okW and not IsSecret(measured) and type(measured) == "number" then wide = measured end
									end
									line:SetWordWrap(true)
									local fxH = 17
									if wide > fxW + 2 then
										fxH = math.max(math.ceil(wide / math.max(40, fxW - 16)) * 14 + 4, (FontHeight(line) or 0) + 4)
									end
									y = y - fxH
									end
					end
					if nextGroup ~= group or group == "Use" then y = y - 6 end
					list.fxGroup = group
				elseif not row.secret and key == "Gear" and (plainRow == "GearQuest" or plainRow == "") then
					-- The rank table already names the section.
				elseif (key == "Source" and (plainRow == "Source" or plainRow:find("Forever Drops", 1, true)))
					or (key == "Worth" and plainRow == "Worth")
					or (key == "Scale" and plainRow == "Scale") then
					-- The section header already names this block.
				else
				list.fxGroup = nil
				local left = take()
				left:ClearAllPoints()
				left:SetPoint("TOPLEFT", panel, "TOPLEFT", 10, y)
				local wrapW = (not row.secret and row.r ~= "") and wrapSide or wrapFull
				left:SetWidth(wrapW)
				left:SetWordWrap(true)
				left:SetJustifyH("LEFT")
				local shown = row.l
				local titleRow = key == "Item" and i == 1
				local spellLabel, spellValue
				-- Buff tips use the quest layout: the name on the left, the benefit beside it.
				if not itemTip and not titleRow and not row.secret and row.r == "" and type(plainRow) == "string" then
					spellLabel, spellValue = plainRow:match("^([^:]+):%s+(.+)$")
				end
				if spellLabel and spellValue then
					shown = spellLabel
					wrapW = 136
					left:SetWidth(wrapW)
				end
				if key == "Gear" then
					local spec = plainRow:match("^(%S+)")
					local rank = plainRow:match("Rank #(%d+)")
					local level = plainRow:match("level (%d+)")
					if rank and spec and spec ~= "Rank" then
						local meaning = level and ("last ranked at level " .. level) or "for your level"
						shown = SpecMark(spec) .. spec .. "    #" .. rank .. "    " .. meaning
					end
				end
				if titleRow and left.SetFontObject then left:SetFontObject(GameFontNormalLarge) end
				left:SetText(shown)
				if row.secret and row.src then
					panel.secretSlots = panel.secretSlots or {}
					panel.secretSlots[row.src] = left
				end
				if spellLabel and spellValue then
					left:SetTextColor(BurroSkin.muted[1], BurroSkin.muted[2], BurroSkin.muted[3])
				elseif not row.secret and row.r ~= "" and not titleRow then
					-- Label on the left, value on the right, like the quest description.
					left:SetTextColor(BurroSkin.muted[1], BurroSkin.muted[2], BurroSkin.muted[3])
				else
					left:SetTextColor(row.lr, row.lg, row.lb)
				end
				local rowH = titleRow and 24 or 18
				local measuredH
				if left.GetStringHeight then
					local ok, height = pcall(left.GetStringHeight, left)
					if ok and not IsSecret(height) and type(height) == "number" and height > 0 then
						measuredH = height
					end
				end
				local stringW
				if left.GetStringWidth then
					left:SetWordWrap(false)
					local okW, wide = pcall(left.GetStringWidth, left)
					left:SetWordWrap(true)
					if okW and not IsSecret(wide) and type(wide) == "number" then stringW = wide end
				end
				-- A short line stays one row. Extra height is for wrapping or a manual line break.
				-- Secret text, such as a minimap herb name, can be drawn but not searched.
				local manual = not row.secret and not IsSecret(shown) and type(shown) == "string" and (shown:find("\n", 1, true) or shown:find("|n", 1, true))
				if stringW and wrapW > 0 and stringW > wrapW + 2 then
					local lines = math.ceil(stringW / math.max(40, wrapW - 16))
					rowH = math.max(rowH, lines * 18 + 4)
					if measuredH then rowH = math.max(rowH, measuredH + 4) end
				elseif row.secret and measuredH and measuredH > 18 then
					-- The minimap stacks a quest and the herb under it in one secret line.
					rowH = measuredH + 4
				elseif row.secret and not measuredH and row.h and row.h > 18 then
					rowH = row.h + 4
				elseif manual and measuredH and measuredH > 18 then
					rowH = measuredH + 4
				elseif manual then
					local breaks = 1
					for _ in shown:gmatch("\n") do breaks = breaks + 1 end
					for _ in shown:gmatch("|n") do breaks = breaks + 1 end
					rowH = breaks * 18
				elseif stringW then
					rowH = 18
				elseif measuredH and measuredH > 24 then
					rowH = measuredH + 4
				elseif row.h and row.h > 24 then
					rowH = row.h + 4
				end
				-- A wrapped line used to keep one row of height, and the next buff line drew on top of it.
				if not row.secret and type(shown) == "string" and wrapW > 40 then
					local wide = stringW
					if not wide then wide = #shown * 7 end
					if wide > wrapW + 2 then
						local lines = math.ceil(wide / math.max(40, wrapW - 8))
						rowH = math.max(rowH, lines * 16 + 4)
					end
				end
				if measuredH and measuredH + 2 > rowH then rowH = measuredH + 4 end
				if titleRow then rowH = math.max(rowH, (measuredH or 20) + 6) end
				if spellLabel and spellValue then
					local value = take()
					value:ClearAllPoints()
					value:SetPoint("TOPLEFT", panel, "TOPLEFT", 150, y)
					value:SetWidth(math.max(120, wrapFull - 140))
					value:SetWordWrap(true)
					value:SetJustifyH("LEFT")
					value:SetText(spellValue)
					value:SetTextColor(BurroSkin.text[1], BurroSkin.text[2], BurroSkin.text[3])
					local valueH = 18
					if value.GetStringHeight then
						local okV, vh = pcall(value.GetStringHeight, value)
						if okV and not IsSecret(vh) and type(vh) == "number" and vh > 0 then valueH = math.max(18, vh + 4) end
					end
					local valueW = math.max(120, wrapFull - 140)
					local valueWide
					if value.GetStringWidth then
						value:SetWordWrap(false)
						local okW, vw = pcall(value.GetStringWidth, value)
						value:SetWordWrap(true)
						if okW and not IsSecret(vw) and type(vw) == "number" then valueWide = vw end
					end
					if not valueWide and type(spellValue) == "string" then valueWide = #spellValue * 7 end
					if valueWide and valueWide > valueW + 2 then
						local lines = math.ceil(valueWide / math.max(40, valueW - 8))
						valueH = math.max(valueH, lines * 16 + 4)
					end
					rowH = math.max(rowH, valueH)
				elseif not row.secret and row.r ~= "" then
					local right = take()
					right:SetText(row.r)
					right:SetTextColor(row.rr, row.rg, row.rb)
					local rightW = placeRight(right, y, 16)
					local rowNeed = 32 + (stringW or 0) + 16 + rightW
					if rowNeed > needW then needW = rowNeed end
				end
				if stringW and (32 + stringW) > needW then needW = 32 + stringW end
				y = y - rowH
				local plainLeft = row.secret and "" or PlainTip(row.l)
				local nextPlain = ""
				if list[i + 1] and not list[i + 1].secret then nextPlain = PlainTip(list[i + 1].l) end
				-- Keep the Use line, the fill list, and the lines after it apart.
				if plainLeft:find("^Use:") or plainLeft:find("^Use ") then
					y = y - 8
				elseif plainLeft:find("^%d") and nextPlain ~= "" and not nextPlain:find("^%d") then
					y = y - 8
				end
				local plain = row.secret and "" or (PlainTip(row.l) .. PlainTip(row.r))
				local need = 28 + #plain * 6
				if need > width then width = math.min(need, 440) end
				end
			end
		end
	end
	for i = used + 1, #panel.lines do panel.lines[i]:Hide() end

	local tipW = 0
	if tip.GetWidth then
		local okW, measured = pcall(tip.GetWidth, tip)
		if okW and not IsSecret(measured) and type(measured) == "number" then tipW = measured end
	end
	-- Right-hand values were drawing past the panel edge.
	local needed = 160
	local missed = false
	local hasRight = false
	for i = 1, #rows do
		if not rows[i].secret and not TipBlank(rows[i].r) then hasRight = true end
	end
	if hasRight then needed = 360 end
	if spellTip then needed = math.max(needed, 360) end
	if scaleTip then needed = math.max(needed, 440) end
	needed = math.max(needed, needW)
	for i = 1, used do
		local line = panel.lines[i]
		if line and line.IsShown and line:IsShown() and line.GetStringWidth then
			if line.SetWordWrap then line:SetWordWrap(false) end
			local okS, stringW = pcall(line.GetStringWidth, line)
			-- A right-hand value keeps its wrap off, or it stacks one word per line.
			if line.SetWordWrap and not line.lvRight then line:SetWordWrap(true) end
			if line.lvRight then
				if okS and not IsSecret(stringW) and type(stringW) == "number" then
					needed = math.max(needed, stringW + 48)
				end
			elseif okS and not IsSecret(stringW) and type(stringW) == "number" then
				needed = math.max(needed, stringW + 28 + (line.indent or 0))
			else
				missed = true
			end
		end
	end
	-- Keep the game width only when a line could not be measured.
	if missed and tipW > needed then needed = tipW end
	local height = -y + 18
	if missed and tip == GameTooltip then
		-- Unmeasured text, on the minimap or a world object: make room for every line the game drew.
		local okH, tipH = pcall(tip.GetHeight, tip)
		if okH and not IsSecret(tipH) and type(tipH) == "number" then height = math.max(height, tipH + 8) end
		if tipW == 0 then needed = math.max(needed, 280) end
		for _, line in pairs(panel.secretSlots or {}) do line:SetWidth(math.min(needed, 620) - 20) end
	end
	width = math.min(needed, 620)
	panel:SetSize(width, height)
	panel:SetFrameStrata("TOOLTIP")
	panel:SetFrameLevel((tip.GetFrameLevel and tip:GetFrameLevel() or 1) + 20)
	panel:SetAlpha(1)
	SetTipFace(tip, 0)
	SetEquipTab(panel, tip)
	if tip == ItemRefTooltip then PlacePanel(panel, tip) else LayoutTips() end
	panel:Show()
end

local QueuePaint

local function PanelFor(tip)
	local panel = panels[tip]
	if panel then return panel end
	panel = CreateFrame("Frame", nil, UIParent, "BackdropTemplate")
	panel.tip = tip
	BurroSkin.Paint(panel, 1)
	panel:EnableMouse(false)
	panel:Hide()
	panel:SetScript("OnUpdate", function(self)
		local tip = self.tip
		if not tip or not tip:IsShown() then
			-- Keep the panel through a shop rebuild. Close it once the hover is gone.
			local compareHold = IsCompareTip(tip) and GameTooltip and GameTooltip:IsShown()
			if not OwnerStillHovered(tip) and not compareHold then
				self.hoverUI = nil
				self:Hide()
			end
			return
		end
		-- Minimap_OnUpdate puts the native name back every frame. Hide it again
		-- while this panel is the hover the player should see.
		if tip == GameTooltip or IsCompareTip(tip) then
			RememberHeights(tip)
			SetTipFace(tip, 0)
		end
		QueuePaint(tip)
	end)
	panels[tip] = panel
	return panel
end

local paintQueued = {}

QueuePaint = function(tip)
	if not tip or paintQueued[tip] then return end
	paintQueued[tip] = true
	local function run()
		paintQueued[tip] = nil
		if not tip:IsShown() then return end
		local panel = panels[tip] or PanelFor(tip)
		PaintPanel(panel)
	end
	if C_Timer and C_Timer.After then
		C_Timer.After(0, run)
	else
		run()
	end
end

local function WatchTip(tip)
	if not tip or tip.lvSectionWatch then return end
	tip.lvSectionWatch = true
	tip:HookScript("OnShow", function(self)
		local panel = PanelFor(self)
		panel.sig = nil
		panel.laidOut = nil
		panel.hoverUI = nil
		-- Hide the native tip before the frame draws. The paint runs later.
		self.lvHeights = nil
		RememberHeights(self)
		SetTipFace(self, 0)
		QueuePaint(self)
	end)
	if hooksecurefunc then
		hooksecurefunc(tip, "Show", function(self)
			if self.lvSectionWatch and self:IsShown() then
				RememberHeights(self)
				SetTipFace(self, 0)
				QueuePaint(self)
			end
		end)
	end
	if tip.HookScript and tip.HasScript then
		local okScript, hasUpdate = pcall(tip.HasScript, tip, "OnUpdate")
		if okScript and hasUpdate then
			pcall(tip.HookScript, tip, "OnUpdate", function(self)
				local panel = panels[self]
				if panel and panel:IsShown() and self:IsShown() then
					RememberHeights(self)
					SetTipFace(self, 0)
				end
			end)
		end
	end
	tip:HookScript("OnHide", function(self)
		local panel = panels[self]
		if C_Timer and C_Timer.After then
			local wait = IsCompareTip(self) and 0.2 or 0.05
			C_Timer.After(wait, function()
				if self:IsShown() then
					if panel then panel.sig = nil end
					QueuePaint(self)
					return
				end
				-- Merchant and compare tips hide while the game rebuilds the same hover.
				if OwnerStillHovered(self) or (IsCompareTip(self) and GameTooltip and GameTooltip:IsShown()) then
					C_Timer.After(0.15, function()
						if self:IsShown() then
							if panel then panel.sig = nil end
							QueuePaint(self)
							return
						end
						if OwnerStillHovered(self) or (IsCompareTip(self) and GameTooltip and GameTooltip:IsShown()) then
							return
						end
						if panel then
							panel.hoverUI = nil
							panel:Hide()
						end
						SetTipFace(self, 1)
					end)
					return
				end
				if panel then
					panel.hoverUI = nil
					panel:Hide()
				end
				SetTipFace(self, 1)
			end)
			return
		end
		if panel then panel:Hide() end
		SetTipFace(self, 1)
	end)
end

local function WatchSectionTips()
	WatchTip(GameTooltip)
	WatchTip(ItemRefTooltip)
	WatchTip(_G.ShoppingTooltip1)
	WatchTip(_G.ShoppingTooltip2)
	if hooksecurefunc and GameTooltip then
		local function keepShopTip(tip)
			if tip ~= GameTooltip or not tip:IsShown() then return end
			RememberHeights(tip)
			SetTipFace(tip, 0)
			QueuePaint(tip)
		end
		if GameTooltip.SetMerchantItem then hooksecurefunc(GameTooltip, "SetMerchantItem", keepShopTip) end
		if GameTooltip.SetBuybackItem then hooksecurefunc(GameTooltip, "SetBuybackItem", keepShopTip) end
	end
	if hooksecurefunc and Minimap_OnUpdate then
		hooksecurefunc("Minimap_OnUpdate", function()
			local panel = panels[GameTooltip]
			if panel and panel:IsShown() and MinimapMouseoverData() then
				SetTipFace(GameTooltip, 0)
			end
		end)
	end
end

local function Secret(value)
	return issecretvalue and issecretvalue(value)
end

local worldGoneSince
local unitGoneSince

local function HideWorldTip(tip)
	worldGoneSince = nil
	unitGoneSince = nil
	tip:Hide()
	local panel = panels[tip]
	if panel then
		panel.hoverUI = nil
		panel:Hide()
	end
end

local function WorldCursorGone()
	if not (C_TooltipInfo and C_TooltipInfo.GetWorldCursor) then return false end
	local ok, data = pcall(C_TooltipInfo.GetWorldCursor)
	if not ok then return false end
	if data == nil then return true end
	if type(data) ~= "table" or Secret(data.type) then return false end
	return false
end

local function WorldHoverGone()
	if not WorldCursorGone() then
		worldGoneSince = nil
		return false
	end
	local now = GetTime and GetTime() or 0
	if not worldGoneSince then
		worldGoneSince = now
		return false
	end
	return (now - worldGoneSince) >= 0.12
end

-- World tips fade for a couple of seconds. Drop them as soon as the cursor leaves.
local function HideLeftUnitTip()
	local tip = GameTooltip
	if CursorOnMinimap() then return end
	if not tip or not tip:IsShown() then return end

	local owner = tip.GetOwner and tip:GetOwner()
	local worldOwner = (not owner) or owner == UIParent or owner == WorldFrame or owner == GameTooltipDefaultContainer
	if owner and not worldOwner then
		if owner.IsMouseOver then
			local overOK, over = pcall(owner.IsMouseOver, owner)
			if overOK and over then return end
		end
		return
	end

	local itemOK, _, itemLink = false, nil, nil
	if tip.GetItem then itemOK, _, itemLink = pcall(tip.GetItem, tip) end
	if itemOK and not IsSecret(itemLink) and type(itemLink) == "string" and itemLink ~= "" then return end

	local ok, _, unit = false, nil, nil
	if tip.GetUnit then ok, _, unit = pcall(tip.GetUnit, tip) end
	if not ok or IsSecret(unit) or type(unit) ~= "string" or unit == "" then
		-- Herbs and other objects have no unit. Hide when the world cursor is empty.
		if WorldHoverGone() then HideWorldTip(tip) end
		return
	end

	local owner = tip.GetOwner and tip:GetOwner()
	if owner and owner ~= UIParent and owner ~= WorldFrame and owner.IsMouseOver then
		local overOK, over = pcall(owner.IsMouseOver, owner)
		if overOK and over then return end
	end

	local guidOK, tipGUID = pcall(UnitGUID, unit)
	if not guidOK or type(tipGUID) ~= "string" or Secret(tipGUID) then return end

	local mouseOK, mouseGUID = pcall(function()
		if not UnitExists("mouseover") then return nil end
		local guid = UnitGUID("mouseover")
		if Secret(guid) then return false end
		return guid
	end)
	if not mouseOK or mouseGUID == false then return end
	if type(mouseGUID) == "string" and mouseGUID == tipGUID then
		unitGoneSince = nil
		return
	end

	-- A one-frame mouseover miss hid the unit tip, and the game showed it again.
	local now = GetTime and GetTime() or 0
	if not unitGoneSince then
		unitGoneSince = now
		return
	end
	if (now - unitGoneSince) < 0.12 then return end
	unitGoneSince = nil
	HideWorldTip(tip)
end

local function WatchUnitTipLeave()
	if GameTooltip and GameTooltip.lvUnitLeave then return end
	if GameTooltip then GameTooltip.lvUnitLeave = true end
	local watch = CreateFrame("Frame")
	pcall(watch.RegisterEvent, watch, "WORLD_CURSOR_TOOLTIP_UPDATE")
	watch:SetScript("OnEvent", function(_, _, anchorType)
		local none = Enum and Enum.WorldCursorAnchorType and Enum.WorldCursorAnchorType.None or 0
		if anchorType ~= none and anchorType ~= 0 then
			worldGoneSince = nil
			return
		end
		if CursorOnMinimap() then return end
		local tip = GameTooltip
		if not tip or not tip:IsShown() then return end
		-- A single empty cursor update was hiding the tip and the game showed it again.
		if not WorldHoverGone() then return end
		local owner = tip.GetOwner and tip:GetOwner()
		if owner and owner ~= UIParent and owner ~= WorldFrame and owner ~= GameTooltipDefaultContainer then return end
		local itemOK, _, itemLink = false, nil, nil
		if tip.GetItem then itemOK, _, itemLink = pcall(tip.GetItem, tip) end
		if itemOK and not IsSecret(itemLink) and type(itemLink) == "string" and itemLink ~= "" then return end
		HideWorldTip(tip)
	end)
	watch:SetScript("OnUpdate", HideLeftUnitTip)
end

local boot = CreateFrame("Frame")
boot:RegisterEvent("ADDON_LOADED")
boot:RegisterEvent("PLAYER_LOGIN")
boot:SetScript("OnEvent", function(_, event, name)
	if event == "ADDON_LOADED" and name == ADDON then
		EnsureDB()
	elseif event == "PLAYER_LOGIN" then
		EnsureDB()
		Install()
		WatchShoppingTips()
		WatchSectionTips()
		WatchUnitTipLeave()
		if db.cleanRev ~= CLEAN_REV then
			ApplyTipClean()
			if C_Timer and C_Timer.After then
				C_Timer.After(2, ApplyTipClean)
			end
		end
		Print("loaded  ·  /lootvalue")
	end
end)
