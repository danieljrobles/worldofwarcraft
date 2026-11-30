--[[
  Quest Route Extra — vendor value of junk (grey / marked) bag items.
  Shows next to the backpack money display (Baganator when present).
  Off until QuestRouteDB.junkVendorTotal is enabled.
]]

QuestRouteJunkValue = QuestRouteJunkValue or {}

local ADDON = "QuestRoute"
local POOR = (Enum and Enum.ItemQuality and Enum.ItemQuality.Poor) or 0

local label
local pending
local watch

local function Enabled()
	return type(QuestRouteDB) == "table" and QuestRouteDB.junkVendorTotal == true
end

local function MoneyText(copper)
	copper = tonumber(copper) or 0
	if copper < 0 then copper = 0 end
	if GetMoneyString then
		local ok, text = pcall(GetMoneyString, copper, true)
		if ok and type(text) == "string" and text ~= "" then return text end
	end
	if GetCoinTextureString then
		local ok, text = pcall(GetCoinTextureString, copper)
		if ok and type(text) == "string" and text ~= "" then return text end
	end
	local g = math.floor(copper / 10000)
	local s = math.floor((copper % 10000) / 100)
	local c = copper % 100
	return string.format("%dg %ds %dc", g, s, c)
end

local function BagNumSlots(bag)
	if C_Container and C_Container.GetContainerNumSlots then
		local ok, n = pcall(C_Container.GetContainerNumSlots, bag)
		if ok and type(n) == "number" then return n end
	end
	if GetContainerNumSlots then
		local ok, n = pcall(GetContainerNumSlots, bag)
		if ok and type(n) == "number" then return n end
	end
	return 0
end

local function SlotData(bag, slot)
	if C_Container and C_Container.GetContainerItemInfo then
		local ok, info = pcall(C_Container.GetContainerItemInfo, bag, slot)
		if ok and type(info) == "table" and info.itemID then
			return {
				itemID = info.itemID,
				count = info.stackCount or info.quantity or 1,
				quality = info.quality,
				hasNoValue = info.hasNoValue == true,
				link = info.hyperlink,
			}
		end
	end
	if GetContainerItemInfo then
		local ok, texture, count, _locked, quality, _readable, _lootable, link, _filtered, noValue, itemID =
			pcall(GetContainerItemInfo, bag, slot)
		if ok and (itemID or link) then
			return {
				itemID = itemID,
				count = count or 1,
				quality = quality,
				hasNoValue = noValue == true,
				link = link,
			}
		end
	end
	return nil
end

local function SellPrice(itemID, link)
	local id = itemID or (link and tonumber(tostring(link):match("item:(%d+)")))
	if not id then return 0 end
	if GetItemInfo then
		local ok, _n, _l, _q, _ilvl, _min, _type, _sub, _stack, _equip, _tex, sell =
			pcall(GetItemInfo, id)
		if ok and type(sell) == "number" and sell > 0 then return sell end
	end
	if link and GetItemInfo then
		local ok, _n, _l, _q, _ilvl, _min, _type, _sub, _stack, _equip, _tex, sell =
			pcall(GetItemInfo, link)
		if ok and type(sell) == "number" and sell > 0 then return sell end
	end
	return 0
end

local function UniqueFromLink(link)
	if type(link) ~= "string" then return nil, nil end
	local _, _, itemID, _, _, _, _, suffixID = strsplit(":", link)
	itemID = tonumber(itemID)
	suffixID = tonumber(suffixID)
	if not itemID then return nil, nil end
	local unique = itemID
	if suffixID and suffixID ~= 0 then
		unique = itemID .. suffixID
	end
	return itemID, unique
end

--- Coin-marked (Peddler) or Baganator Junk category (poor + sellable).
local function IsJunk(_bag, _slot, data)
	if not data or data.hasNoValue then return false end

	if Peddler and Peddler.itemIsToBeSold then
		local itemID, unique = UniqueFromLink(data.link)
		if unique then
			local ok, sell = pcall(Peddler.itemIsToBeSold, itemID or data.itemID, unique, false)
			if ok and sell then return true end
		end
	end

	local q = data.quality
	if q == nil and data.itemID and GetItemInfo then
		local ok, _, _, quality = pcall(GetItemInfo, data.itemID)
		if ok then q = quality end
	end
	if q ~= POOR then return false end
	return SellPrice(data.itemID, data.link) > 0
end

function QuestRouteJunkValue.SumBags()
	local total = 0
	local bags = { 0, 1, 2, 3, 4 }
	if Enum and Enum.BagIndex then
		bags = {
			Enum.BagIndex.Backpack or 0,
			Enum.BagIndex.Bag_1 or 1,
			Enum.BagIndex.Bag_2 or 2,
			Enum.BagIndex.Bag_3 or 3,
			Enum.BagIndex.Bag_4 or 4,
		}
	end
	for i = 1, #bags do
		local bag = bags[i]
		local slots = BagNumSlots(bag)
		for slot = 1, slots do
			local data = SlotData(bag, slot)
			if data and IsJunk(bag, slot, data) then
				local price = SellPrice(data.itemID, data.link)
				if price > 0 then
					total = total + price * (tonumber(data.count) or 1)
				end
			end
		end
	end
	return total
end

local BACKPACK_NAMES = {
	"Baganator_CategoryViewBackpackViewFrame",
	"Baganator_SingleViewBackpackViewFrame",
}
local BACKPACK_SUFFIXES = {
	"",
	"blizzard",
	"blizzard_black",
	"dark",
	"ellesmereui",
	"1",
	"2",
	"3",
}

local function FindShownBackpack()
	for _, prefix in ipairs(BACKPACK_NAMES) do
		for _, suffix in ipairs(BACKPACK_SUFFIXES) do
			local f = _G[prefix .. suffix]
			if f and f.IsShown and f:IsShown() and f.CurrencyWidget and f.CurrencyWidget.Money then
				return f
			end
		end
	end
	-- Any visible Baganator backpack (unknown theme suffix)
	if type(EnumerateFrames) == "function" then
		-- skip; too heavy. Fall through.
	end
	for _, prefix in ipairs(BACKPACK_NAMES) do
		for _, suffix in ipairs(BACKPACK_SUFFIXES) do
			local f = _G[prefix .. suffix]
			if f and f.IsShown and f:IsShown() then
				return f
			end
		end
	end
	return nil
end

local function EnsureLabel(parent)
	if label and label:GetParent() == parent then return label end
	if label then label:Hide() end
	label = parent:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
	label:SetJustifyH("RIGHT")
	label:Hide()
	local tip = CreateFrame("Frame", nil, parent)
	tip:SetFrameLevel((parent:GetFrameLevel() or 1) + 20)
	tip:EnableMouse(true)
	tip:SetScript("OnEnter", function(self)
		GameTooltip:SetOwner(self, "ANCHOR_TOP")
		GameTooltip:SetText("Junk vendor value", 1, 1, 1)
		GameTooltip:AddLine("Total sell price of junk-marked items in your bags (grey trash / Peddler marks).", 0.8, 0.8, 0.8, true)
		GameTooltip:Show()
	end)
	tip:SetScript("OnLeave", function() GameTooltip:Hide() end)
	label.tip = tip
	return label
end

local function PlaceLabel(backpack)
	local money = backpack.CurrencyWidget and backpack.CurrencyWidget.Money
	local fs = EnsureLabel(backpack)
	fs:ClearAllPoints()
	if money then
		fs:SetPoint("BOTTOMRIGHT", money, "TOPRIGHT", 0, 4)
	else
		fs:SetPoint("BOTTOMRIGHT", backpack, "BOTTOMRIGHT", -14, 36)
	end
	local tip = fs.tip
	if tip then
		tip:ClearAllPoints()
		tip:SetAllPoints(fs)
		tip:Show()
	end
	return fs
end

local function HideLabel()
	if label then
		label:Hide()
		if label.tip then label.tip:Hide() end
	end
end

function QuestRouteJunkValue.Refresh()
	pending = nil
	if not Enabled() then
		HideLabel()
		return
	end
	local backpack = FindShownBackpack()
	if not backpack then
		-- Blizzard bags fallback
		local moneyFrame = _G.ContainerFrame1MoneyFrame or _G.ContainerFrameCombinedBagsMoneyFrame
		local bag = _G.ContainerFrameCombinedBags or _G.ContainerFrame1
		if bag and bag:IsShown() and moneyFrame then
			local fs = EnsureLabel(bag)
			fs:ClearAllPoints()
			fs:SetPoint("BOTTOMRIGHT", moneyFrame, "TOPRIGHT", 0, 2)
			local total = QuestRouteJunkValue.SumBags()
			fs:SetText("|cffaaaaaaJunk|r " .. MoneyText(total))
			fs:Show()
			if fs.tip then
				fs.tip:ClearAllPoints()
				fs.tip:SetAllPoints(fs)
				fs.tip:Show()
			end
			return
		end
		HideLabel()
		return
	end
	local fs = PlaceLabel(backpack)
	local total = QuestRouteJunkValue.SumBags()
	fs:SetText("|cffaaaaaaJunk|r " .. MoneyText(total))
	fs:Show()
end

local function ScheduleRefresh()
	if pending then return end
	pending = true
	if C_Timer and C_Timer.After then
		C_Timer.After(0.15, QuestRouteJunkValue.Refresh)
	else
		QuestRouteJunkValue.Refresh()
	end
end

local function HookBackpack(frame)
	if not frame or frame.qrJunkHooked then return end
	frame.qrJunkHooked = true
	if frame.HookScript then
		frame:HookScript("OnShow", ScheduleRefresh)
		frame:HookScript("OnHide", function()
			if label and label:GetParent() == frame then HideLabel() end
		end)
	end
end

local function ScanForBackpacks()
	for _, prefix in ipairs(BACKPACK_NAMES) do
		for _, suffix in ipairs(BACKPACK_SUFFIXES) do
			HookBackpack(_G[prefix .. suffix])
		end
	end
end

local events = CreateFrame("Frame")
events:RegisterEvent("PLAYER_LOGIN")
events:RegisterEvent("BAG_UPDATE")
pcall(function() events:RegisterEvent("BAG_UPDATE_DELAYED") end)
events:RegisterEvent("PLAYER_ENTERING_WORLD")
events:RegisterEvent("ADDON_LOADED")

events:SetScript("OnEvent", function(_, event, arg1)
	if event == "ADDON_LOADED" then
		if arg1 == "Baganator" or arg1 == ADDON then
			ScanForBackpacks()
		end
		return
	end
	if event == "PLAYER_LOGIN" or event == "PLAYER_ENTERING_WORLD" then
		ScanForBackpacks()
		ScheduleRefresh()
		return
	end
	if event == "BAG_UPDATE" or event == "BAG_UPDATE_DELAYED" then
		if Enabled() then ScheduleRefresh() end
	end
end)

-- Light poll while bags may open without events we catch
watch = CreateFrame("Frame")
watch:SetScript("OnUpdate", function(_, elapsed)
	watch.t = (watch.t or 0) + (elapsed or 0)
	if watch.t < 0.5 then return end
	watch.t = 0
	if not Enabled() then
		HideLabel()
		return
	end
	ScanForBackpacks()
	local bp = FindShownBackpack()
	local blizzard = (_G.ContainerFrameCombinedBags and _G.ContainerFrameCombinedBags:IsShown())
		or (_G.ContainerFrame1 and _G.ContainerFrame1:IsShown())
	if bp or blizzard then
		QuestRouteJunkValue.Refresh()
	elseif label and label:IsShown() then
		HideLabel()
	end
end)
