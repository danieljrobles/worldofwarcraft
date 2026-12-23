--[[
  Bag Organizer. Reads the bags and groups items by what the other Burro addons already know.
  Organize moves items into that order. Baganator can keep drawing the bags.
]]

local ADDON = ...
BagOrganizerDB = BagOrganizerDB or {}

local GROUPS = {
	{ key = "upgrade", label = "Upgrade" },
	{ key = "quest", label = "Quest" },
	{ key = "mats", label = "Mats" },
	{ key = "keep", label = "Keep" },
	{ key = "sell", label = "Sell" },
}

local GROUP_RANK = { upgrade = 1, quest = 2, mats = 3, keep = 4, sell = 5 }

local db
local frame
local scan = {}
local moving = false
local moveQueue = {}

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

local function ItemInfo(link, itemID)
	local key = link or itemID
	if not key or not GetItemInfo then return nil end
	local ok, name, _, quality, _, _, itemType, _, stack, _, _, sell = pcall(GetItemInfo, key)
	if not ok then return nil end
	name = Plain(name)
	quality = Plain(quality)
	itemType = Plain(itemType)
	stack = Plain(stack)
	sell = Plain(sell)
	if type(name) ~= "string" then return nil end
	return {
		name = name,
		quality = type(quality) == "number" and quality or nil,
		itemType = type(itemType) == "string" and itemType or nil,
		stack = type(stack) == "number" and stack or 1,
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

local function IsUpgrade(link)
	if type(GearBetterIsUpgrade) == "function" then
		local ok, better = pcall(GearBetterIsUpgrade, link)
		if ok and better then return true end
	end
	if type(GearBetterBest) ~= "table" or type(link) ~= "string" then return false end
	local id = tonumber(link:match("item:(%d+)"))
	for _, entry in pairs(GearBetterBest) do
		if entry.link == link then return true end
		local other = entry.link and tonumber(tostring(entry.link):match("item:(%d+)"))
		if id and other and id == other then return true end
	end
	return false
end

local function IsSell(entry, info)
	if entry.hasNoValue then return false end
	if Peddler and Peddler.itemIsToBeSold and entry.link then
		local itemID = entry.itemID or tonumber(entry.link:match("item:(%d+)"))
		local ok, sell = pcall(Peddler.itemIsToBeSold, itemID, itemID, false)
		if ok and sell then return true end
	end
	local quality = entry.quality
	if quality == nil and info then quality = info.quality end
	if quality ~= 0 then return false end
	return info and info.sell and info.sell > 0
end

local function Classify(entry)
	local info = ItemInfo(entry.link, entry.itemID)
	entry.name = (info and info.name) or entry.link or ("item " .. tostring(entry.itemID or "?"))
	entry.sell = info and info.sell or 0
	if IsUpgrade(entry.link) then
		entry.group = "upgrade"
	elseif info and info.itemType == "Quest" then
		entry.group = "quest"
	elseif IsSell(entry, info) then
		entry.group = "sell"
	elseif info and (info.itemType == "Trade Goods" or info.itemType == "Tradeskill") then
		entry.group = "mats"
	else
		entry.group = "keep"
	end
	return entry
end

local function ScanBags()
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
	table.sort(scan, function(a, b)
		local ra, rb = GROUP_RANK[a.group] or 9, GROUP_RANK[b.group] or 9
		if ra ~= rb then return ra < rb end
		if a.name ~= b.name then return tostring(a.name) < tostring(b.name) end
		if a.bag ~= b.bag then return a.bag < b.bag end
		return a.slot < b.slot
	end)
	return scan
end

local function GroupCounts()
	local counts = { upgrade = 0, quest = 0, mats = 0, keep = 0, sell = 0 }
	for i = 1, #scan do
		local key = scan[i].group
		counts[key] = (counts[key] or 0) + 1
	end
	return counts
end

local function FeedText()
	if #scan == 0 then return "Bags are empty." end
	local lines = {}
	local last
	for i = 1, #scan do
		local entry = scan[i]
		if entry.group ~= last then
			if last then lines[#lines + 1] = "" end
			lines[#lines + 1] = (entry.group or "keep"):gsub("^%l", string.upper)
			last = entry.group
		end
		local count = entry.count and entry.count > 1 and ("  x" .. entry.count) or ""
		lines[#lines + 1] = "  " .. entry.name .. count
	end
	return table.concat(lines, "\n")
end

local function AllSlots()
	local slots = {}
	local last = NUM_BAG_SLOTS or 4
	for bag = 0, last do
		local n = 0
		if C_Container and C_Container.GetContainerNumSlots then
			local ok, count = pcall(C_Container.GetContainerNumSlots, bag)
			if ok and type(count) == "number" then n = count end
		end
		for slot = 1, n do
			slots[#slots + 1] = { bag = bag, slot = slot }
		end
	end
	return slots
end

local function Pickup(bag, slot)
	if C_Container and C_Container.PickupContainerItem then
		C_Container.PickupContainerItem(bag, slot)
	end
end

local function Swap(a, b)
	if ClearCursor then ClearCursor() end
	Pickup(a.bag, a.slot)
	Pickup(b.bag, b.slot)
	if ClearCursor then ClearCursor() end
end

local function SameItem(a, b)
	if not a or not b then return false end
	if a.link and b.link and a.link == b.link and a.count == b.count then return true end
	return a.itemID and b.itemID and a.itemID == b.itemID and a.count == b.count
end

local function NextMove()
	ScanBags()
	local slots = AllSlots()
	for i = 1, #scan do
		local dest = slots[i]
		local want = scan[i]
		if dest and want and not want.locked then
			local here = SlotInfo(dest.bag, dest.slot)
			if here and here.locked then
				-- Leave a locked slot where it is.
			elseif not SameItem(here, want) then
				return { from = { bag = want.bag, slot = want.slot }, to = dest }
			end
		end
	end
end

local function FinishMove(msg)
	moving = false
	moveQueue = {}
	ScanBags()
	if frame and frame:IsShown() and frame.Refresh then frame:Refresh() end
	if msg then Print(msg) end
end

local function StepMoves()
	if not moving then return end
	if InCombatLockdown and InCombatLockdown() then
		FinishMove("combat stopped the organize")
		return
	end
	local steps = 0
	while steps < 6 do
		local move = NextMove()
		if not move then
			FinishMove("organized")
			return
		end
		local from = SlotInfo(move.from.bag, move.from.slot)
		if not from or from.locked then
			FinishMove("a locked item stopped the organize")
			return
		end
		Swap(move.from, move.to)
		steps = steps + 1
		moveQueue.steps = (moveQueue.steps or 0) + 1
		if moveQueue.steps > 400 then
			FinishMove("organize stopped after too many moves")
			return
		end
	end
	if C_Timer and C_Timer.After then
		C_Timer.After(0.05, StepMoves)
	else
		StepMoves()
	end
end

local function Organize()
	if moving then return end
	if InCombatLockdown and InCombatLockdown() then
		Print("organize waits until combat ends")
		return
	end
	if not NextMove() then
		Print("bags already follow the groups")
		if frame and frame.Refresh then frame:Refresh() end
		return
	end
	moving = true
	moveQueue = { steps = 0 }
	Print("organizing")
	StepMoves()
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
	organize:SetText("Organize")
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
		local counts = GroupCounts()
		self.sub:SetText(string.format(
			"%d upgrade  %d quest  %d mats  %d keep  %d sell",
			counts.upgrade, counts.quest, counts.mats, counts.keep, counts.sell
		))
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
	if msg == "go" or msg == "sort" then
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
events:RegisterEvent("PLAYER_REGEN_ENABLED")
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
	if event == "BAG_UPDATE" and frame and frame:IsShown() and not moving then
		frame:Refresh()
	end
end)
