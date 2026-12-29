--[[
  Loot Stack Total — after "You receive loot: [Silk Cloth]x2", append "(47 total)"
  for stackable bag items. Money and unique/gear (max stack 1) are left alone.
]]

local ADDON = ...
local PREFIX = "|cff66ccffLootStack|r: "

LootStackTotalDB = LootStackTotalDB or {}

local db

local function EnsureDB()
	db = LootStackTotalDB
	if db.enabled == nil then db.enabled = true end
	if db.includeBank == nil then db.includeBank = false end
	if db.minStack == nil then db.minStack = 2 end -- only items that can stack
end

local function ItemMaxStack(itemId)
	itemId = tonumber(itemId)
	if not itemId then return nil end
	if C_Item and C_Item.GetItemMaxStackSizeByID then
		local ok, n = pcall(C_Item.GetItemMaxStackSizeByID, itemId)
		if ok and type(n) == "number" and n > 0 then return n end
	end
	if GetItemInfo then
		-- Classic/Forever: 8th return is max stack
		local ok, _, _, _, _, _, _, _, maxStack = pcall(GetItemInfo, itemId)
		if ok and type(maxStack) == "number" and maxStack > 0 then return maxStack end
	end
	return nil
end

local function BagCount(itemId)
	itemId = tonumber(itemId)
	if not itemId or not GetItemCount then return 0 end
	local includeBank = db and db.includeBank
	local ok, n = pcall(GetItemCount, itemId, includeBank)
	if ok and type(n) == "number" then return n end
	return 0
end

local function AlreadyTagged(msg)
	return type(msg) == "string" and msg:find("%(%d+%s+total%)") ~= nil
end

--- Pull first item link + id from a loot line.
local function FirstItem(msg)
	if type(msg) ~= "string" then return nil end
	local link, id = msg:match("(|Hitem:(%d+):.-|h%[.-%]|h)")
	if link and id then return link, tonumber(id) end
	-- Some clients use |cnIQ…| / |Hitem without full pattern edge cases
	id = msg:match("|Hitem:(%d+)")
	if id then return nil, tonumber(id) end
	return nil
end

local function FilterLoot(_, _event, msg, ...)
	EnsureDB()
	if not db.enabled then return false end
	if AlreadyTagged(msg) then return false end

	local _, itemId = FirstItem(msg)
	if not itemId then return false end

	local maxStack = ItemMaxStack(itemId)
	local minStack = tonumber(db.minStack) or 2
	-- Skip unique / gear (stack size 1). Unknown size: show only if bag count ≥ 2.
	if maxStack and maxStack < minStack then return false end

	local total = BagCount(itemId)
	if total <= 0 then return false end
	if not maxStack and total < minStack then return false end

	local tagged = msg .. string.format(" |cffaaaaaa(%d total)|r", total)
	return false, tagged, ...
end

local function HookFilters()
	if not ChatFrame_AddMessageEventFilter then return end
	ChatFrame_AddMessageEventFilter("CHAT_MSG_LOOT", FilterLoot)
	-- Quest rewards / "You receive item:" often use the same event; some builds
	-- also emit CHAT_MSG_SYSTEM without a link — those are ignored by FirstItem.
end

local frame = CreateFrame("Frame")
frame:RegisterEvent("ADDON_LOADED")
frame:RegisterEvent("PLAYER_LOGIN")
frame:SetScript("OnEvent", function(_, event, name)
	if event == "ADDON_LOADED" and name == ADDON then
		EnsureDB()
		return
	end
	if event == "PLAYER_LOGIN" then
		EnsureDB()
		HookFilters()
	end
end)

SLASH_LOOTSTACKTOTAL1 = "/loottotal"
SLASH_LOOTSTACKTOTAL2 = "/lst"
SlashCmdList.LOOTSTACKTOTAL = function(msg)
	EnsureDB()
	msg = (msg or ""):lower():gsub("^%s+", ""):gsub("%s+$", "")
	if msg == "off" then
		db.enabled = false
		print(PREFIX .. "off")
	elseif msg == "on" then
		db.enabled = true
		print(PREFIX .. "on")
	elseif msg == "bank" then
		db.includeBank = not db.includeBank
		print(PREFIX .. "bank " .. (db.includeBank and "included" or "bags only"))
	elseif msg == "status" or msg == "" then
		print(PREFIX .. (db.enabled and "on" or "off")
			.. " · " .. (db.includeBank and "bags+bank" or "bags only")
			.. " · /lst on|off|bank")
	else
		print(PREFIX .. "/lst on|off|bank|status")
	end
end
