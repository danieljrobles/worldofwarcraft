--[[
  Bag Organizer. Files bag items into the Baganator sections and categories already set up.
  Baganator keeps drawing the bags.
]]

local ADDON = ...
BagOrganizerDB = BagOrganizerDB or {}

local DEFAULT_LABEL = {
	default_hearthstone = "Hearthstone",
	default_consumable = "Consumable",
	default_questitem = "Quest",
	default_auto_equipment_sets = "Equipment Sets",
	default_weapon = "Weapon",
	default_armor = "Armor",
	default_tradegoods = "Trade Goods",
	default_reagent = "Reagent",
	default_recipe = "Recipe",
	default_spell_reagent = "Spell Reagent",
	default_projectile = "Projectile",
	default_container = "Bag",
	default_quiver = "Quiver",
	default_key = "Key",
	default_miscellaneous = "Miscellaneous",
	default_junk = "Junk",
	default_other = "Other",
	default_special_empty = "Empty",
}

local UNGORO = {
	[11018] = true, [11184] = true, [11185] = true, [11186] = true, [11188] = true,
	[11315] = true, [11316] = true, [11478] = true, [11479] = true,
	[11829] = true, [11830] = true, [11831] = true, [11834] = true,
}

local db
local frame
local scan = {}
local categories = {}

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
end

local function Profile()
	if type(BAGANATOR_CONFIG) ~= "table" or type(BAGANATOR_CONFIG.Profiles) ~= "table" then return nil end
	local name = BAGANATOR_CURRENT_PROFILE or "DEFAULT"
	return BAGANATOR_CONFIG.Profiles[name] or BAGANATOR_CONFIG.Profiles.DEFAULT
end

local function ItemInfo(link, itemID)
	local key = link or itemID
	if not key or not GetItemInfo then return nil end
	local ok, name, _, quality, _, _, itemType, subType, stack, equipLoc, _, sell = pcall(GetItemInfo, key)
	if not ok then return nil end
	name = Plain(name)
	quality = Plain(quality)
	itemType = Plain(itemType)
	subType = Plain(subType)
	stack = Plain(stack)
	equipLoc = Plain(equipLoc)
	sell = Plain(sell)
	if type(name) ~= "string" then return nil end
	return {
		name = name,
		quality = type(quality) == "number" and quality or nil,
		itemType = type(itemType) == "string" and itemType or nil,
		subType = type(subType) == "string" and subType or nil,
		stack = type(stack) == "number" and stack or 1,
		equipLoc = type(equipLoc) == "string" and equipLoc or nil,
		sell = type(sell) == "number" and sell or 0,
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
		locked = info.isLocked == true,
		hasNoValue = info.hasNoValue == true,
	}
end

local function LoadCategories()
	categories = {}
	local profile = Profile()
	if not profile then return categories end
	local custom = profile.custom_categories or {}
	local mods = profile.category_modifications or {}
	local sections = profile.category_sections or {}
	local section
	for _, source in ipairs(profile.category_display_order or {}) do
		if source == "__end" then
			section = nil
		elseif type(source) == "string" and source:sub(1, 1) == "_" then
			local id = source:sub(2)
			section = sections[id] and sections[id].name or id
		elseif source ~= "----" then
			local label = DEFAULT_LABEL[source]
			local search = ""
			if custom[source] then
				label = custom[source].name or source
				search = custom[source].search or ""
			end
			if label then
				categories[#categories + 1] = {
					key = source,
					label = label,
					section = section,
					search = search,
					custom = custom[source] ~= nil,
					added = mods[source] and mods[source].addedItems or nil,
				}
			end
		end
	end
	return categories
end

local function AddedCategory(itemID)
	if not itemID then return nil end
	local key = "i:" .. tostring(itemID)
	local fallback
	for i = 1, #categories do
		local cat = categories[i]
		if cat.added and cat.added[key] then
			if cat.custom then return cat end
			fallback = fallback or cat
		end
	end
	return fallback
end

local function TextHas(text, bit)
	return type(text) == "string" and text:lower():find(bit, 1, true) ~= nil
end

local function MatchesSearch(search, info)
	if type(search) ~= "string" or search == "" or not info then return false end
	local bit = search:lower():gsub("^#", "")
	if bit == "" then return false end
	return TextHas(info.subType, bit) or TextHas(info.itemType, bit) or TextHas(info.name, bit)
end

local function MatchesCustom(cat, info, entry)
	if not cat or not cat.custom or not info then return false end
	if MatchesSearch(cat.search, info) then return true end
	local name = (cat.label or ""):lower()
	local item = (info.name or ""):lower()
	local sub = info.subType or ""
	local typ = info.itemType or ""
	if name:find("ungoro", 1, true) then
		return UNGORO[entry.itemID] == true or TextHas(item, "ungoro")
	end
	if name == "camping" then
		return TextHas(item, "camp") or TextHas(item, "tent") or TextHas(item, "bedroll") or TextHas(item, "torch")
	end
	if name == "meals" or name == "meal" then
		return sub == "Food & Drink" or TextHas(sub, "food")
	end
	if name == "healing" then
		return sub == "Potion" and (TextHas(item, "heal") or TextHas(item, "health") or TextHas(item, "rejuv"))
	end
	if name == "dps" then
		return (sub == "Potion" or sub == "Elixir" or sub == "Flask") and not TextHas(item, "heal") and not TextHas(item, "mana") and not TextHas(item, "health")
	end
	if name == "pots" or name == "potions" then
		return sub == "Potion" or sub == "Elixir"
	end
	if name == "herbs" or name == "herb" then
		return sub == "Herb"
	end
	if name == "mining" then
		return sub == "Metal & Stone" or TextHas(item, "ore")
	end
	if name == "cooking" then
		return sub == "Cooking" or sub == "Meat"
	end
	if name == "fishing" or name == "fish" then
		return TextHas(item, "fish") or sub == "Fishing"
	end
	if name == "quest" or name:find("crusade", 1, true) then
		return typ == "Quest"
	end
	if name == "trinket" or name == "trinkets" then
		return info.equipLoc == "INVTYPE_TRINKET"
	end
	if name == "scroll" or name == "scrolls" then
		return TextHas(item, "scroll")
	end
	if name == "blacksmith" then
		return sub == "Metal & Stone" or TextHas(item, "bar")
	end
	return false
end

local function DefaultCategory(info, entry)
	if not info then return nil end
	local typ = info.itemType or ""
	local want
	if entry.itemID == 6948 then want = "default_hearthstone"
	elseif typ == "Quest" then want = "default_questitem"
	elseif typ == "Weapon" then want = "default_weapon"
	elseif typ == "Armor" then want = "default_armor"
	elseif typ == "Consumable" then want = "default_consumable"
	elseif typ == "Trade Goods" or typ == "Tradeskill" then want = "default_tradegoods"
	elseif typ == "Recipe" then want = "default_recipe"
	elseif typ == "Reagent" then want = "default_reagent"
	elseif typ == "Container" then want = "default_container"
	elseif typ == "Projectile" or typ == "Quiver" then want = "default_projectile"
	elseif typ == "Key" then want = "default_key"
	elseif (entry.quality or info.quality) == 0 then want = "default_junk"
	else want = "default_miscellaneous"
	end
	for i = 1, #categories do
		if categories[i].key == want then return categories[i] end
	end
end

local function Classify(entry)
	local info = ItemInfo(entry.link, entry.itemID)
	entry.name = (info and info.name) or entry.link or ("item " .. tostring(entry.itemID or "?"))
	entry.info = info
	local placed = AddedCategory(entry.itemID)
	if placed then
		entry.category = placed
		return entry
	end
	for i = 1, #categories do
		if MatchesCustom(categories[i], info, entry) then
			entry.category = categories[i]
			entry.file = true
			return entry
		end
	end
	entry.category = DefaultCategory(info, entry)
	return entry
end

local function ScanBags()
	LoadCategories()
	scan = {}
	local last = NUM_BAG_SLOTS or 4
	for bag = 0, last do
		local slots = 0
		if C_Container and C_Container.GetContainerNumSlots then
			local ok, n = pcall(C_Container.GetContainerNumSlots, bag)
			if ok and type(n) == "number" then slots = n end
		end
		for slot = 1, slots do
			local entry = SlotInfo(bag, slot)
			if entry then scan[#scan + 1] = Classify(entry) end
		end
	end
	return scan
end

local function FeedText()
	if #categories == 0 then return "Baganator categories are not loaded yet." end
	if #scan == 0 then return "Bags are empty." end
	local lines = {}
	local lastSection, lastLabel
	for c = 1, #categories do
		local cat = categories[c]
		local rows = {}
		for i = 1, #scan do
			if scan[i].category and scan[i].category.key == cat.key then
				rows[#rows + 1] = scan[i]
			end
		end
		if #rows > 0 then
			if cat.section and cat.section ~= lastSection then
				if #lines > 0 then lines[#lines + 1] = "" end
				lines[#lines + 1] = cat.section
				lastSection = cat.section
				lastLabel = nil
			end
			if cat.label ~= lastLabel then
				lines[#lines + 1] = cat.label
				lastLabel = cat.label
			end
			for i = 1, #rows do
				local entry = rows[i]
				local count = entry.count and entry.count > 1 and ("  x" .. entry.count) or ""
				local mark = entry.file and "  +" or ""
				lines[#lines + 1] = "  " .. entry.name .. count .. mark
			end
		end
	end
	if #lines == 0 then return "No bag items matched a category." end
	return table.concat(lines, "\n")
end

local function RefreshBags()
	if Baganator and Baganator.API then
		if Baganator.API.RequestLayoutUpdate then pcall(Baganator.API.RequestLayoutUpdate) end
		if Baganator.API.RequestItemButtonsRefresh then pcall(Baganator.API.RequestItemButtonsRefresh) end
	end
end

local function Organize()
	local profile = Profile()
	if not profile then
		Print("Baganator categories are not loaded")
		return
	end
	ScanBags()
	profile.category_modifications = profile.category_modifications or {}
	local filed = 0
	for i = 1, #scan do
		local entry = scan[i]
		if entry.file and entry.category and entry.itemID then
			local key = entry.category.key
			profile.category_modifications[key] = profile.category_modifications[key] or {}
			profile.category_modifications[key].addedItems = profile.category_modifications[key].addedItems or {}
			local itemKey = "i:" .. tostring(entry.itemID)
			if not profile.category_modifications[key].addedItems[itemKey] then
				profile.category_modifications[key].addedItems[itemKey] = true
				filed = filed + 1
			end
		end
	end
	RefreshBags()
	if frame and frame.Refresh then frame:Refresh() end
	Print(filed > 0 and ("filed " .. filed .. " into your categories") or "categories already hold these items")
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
	organize:SetText("File")
	organize:SetScript("OnClick", Organize)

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
		ScanBags()
		self.sub:SetText(#categories .. " categories from your bag setup")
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
	local f = Build()
	if msg == "go" or msg == "file" or msg == "sort" then
		Organize()
		return
	end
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
events:SetScript("OnEvent", function(_, event, arg1)
	if event == "ADDON_LOADED" and arg1 == ADDON then
		EnsureDB()
		return
	end
	if event == "PLAYER_LOGIN" then
		EnsureDB()
		Build()
		Print("ready  ·  /organize")
		return
	end
	if event == "BAG_UPDATE" and frame and frame:IsShown() then
		frame:Refresh()
	end
end)
