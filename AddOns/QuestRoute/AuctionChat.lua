--[[
  Quest Route Extra — auction house chat helpers.
  · Creating an auction: summary of your listings (# and estimated value)
  · Auction sold: sale amount + ETA when gold hits the mailbox (~1h Classic)
  · If mailbox already has collectible gold, note that too
  Off until QuestRouteDB.auctionChat is enabled.
]]

QuestRouteAuctionChat = QuestRouteAuctionChat or {}

local PREFIX = "|cff2f6f8f▌|r|cff8fd0f0 Quest Route|r|cff555555 · |r"
local CHAT_MARK = "|cff8fd0f0‹|r"
local CHAT_PIPE = "|TInterface\\Buttons\\WHITE8X8:10:2:0:0:8:8:0:8:0:8:47:112:143|t"

-- Classic AH cut is 5%. Deposit is returned on a successful sale.
local AH_CUT = 0.05
local MAIL_DELAY_SEC = 60 * 60

local ownedCache = {} -- { { name, count, buyout, minBid, price, link }, ... }
local ownedValue = 0
local byName = {} -- lower name -> last known listing (for sold lookup)
local filterHooked = false
local inboxPending = false
local pendingCreateSummary = false
local createSummaryToken = 0

local function Enabled()
	return type(QuestRouteDB) == "table" and QuestRouteDB.auctionChat == true
end

local function Print(msg)
	DEFAULT_CHAT_FRAME:AddMessage(PREFIX .. tostring(msg))
end

local function MoneyText(copper)
	copper = math.floor(tonumber(copper) or 0)
	if copper < 0 then copper = 0 end
	if GetCoinTextureString then
		local ok, text = pcall(GetCoinTextureString, copper)
		if ok and type(text) == "string" and text ~= "" then return text end
	end
	if GetMoneyString then
		local ok, text = pcall(GetMoneyString, copper, true)
		if ok and type(text) == "string" and text ~= "" then return text end
	end
	local g = math.floor(copper / 10000)
	local s = math.floor((copper % 10000) / 100)
	local c = copper % 100
	return string.format("%dg %ds %dc", g, s, c)
end

local function NetProceeds(gross, deposit)
	gross = tonumber(gross) or 0
	deposit = tonumber(deposit) or 0
	local cut = math.floor(gross * AH_CUT + 0.5)
	return math.max(0, gross - cut + deposit)
end

local function StripLinkName(text)
	if type(text) ~= "string" then return nil end
	local name = text:match("|h%[(.-)%]|h") or text
	name = name:gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", "")
	name = name:gsub("^%s+", ""):gsub("%s+$", "")
	return name ~= "" and name or nil
end

local function PatternFromGlobal(fmt)
	if type(fmt) ~= "string" or fmt == "" then return nil end
	local escaped = fmt:gsub("([%(%)%.%%%+%-%*%?%[%]%^%$])", "%%%1")
	escaped = escaped:gsub("%%%%s", "(.+)")
	return "^" .. escaped .. "$"
end

local soldPattern
local startedPattern

local function EnsurePatterns()
	if not soldPattern then
		soldPattern = PatternFromGlobal(ERR_AUCTION_SOLD_S)
			or "^A buyer has been found for your auction of (.+)%.?$"
	end
	if not startedPattern then
		startedPattern = PatternFromGlobal(ERR_AUCTION_STARTED)
			or "^Auction created%.?$"
	end
end

local function SnapshotOwned()
	ownedCache = {}
	ownedValue = 0
	byName = {}
	if not GetNumAuctionItems or not GetAuctionItemInfo then
		return ownedCache, ownedValue
	end
	local n = GetNumAuctionItems("owner") or 0
	for i = 1, n do
		local ok, name, _tex, count, _q, _can, _lvl, _lvlH, minBid, _inc, buyout, bidAmount, _hb, _bf, _own, _of, saleStatus, itemId =
			pcall(GetAuctionItemInfo, "owner", i)
		if ok and type(name) == "string" and name ~= "" then
			-- saleStatus 1 = already sold / pending mail in some clients
			if saleStatus ~= 1 then
				local buy = tonumber(buyout) or 0
				local bid = tonumber(bidAmount) or 0
				local minB = tonumber(minBid) or 0
				local price = buy > 0 and buy or (bid > 0 and bid or minB)
				local link
				if GetAuctionItemLink then
					local okL, l = pcall(GetAuctionItemLink, "owner", i)
					if okL then link = l end
				end
				local row = {
					name = name,
					count = tonumber(count) or 1,
					buyout = buy,
					minBid = minB,
					price = price,
					itemId = itemId,
					link = link,
				}
				ownedCache[#ownedCache + 1] = row
				ownedValue = ownedValue + price
				local key = name:lower()
				byName[key] = row
			end
		end
	end
	return ownedCache, ownedValue
end

local function RememberListing(name, buyout, minBid, count, link)
	if type(name) ~= "string" or name == "" then return end
	local buy = tonumber(buyout) or 0
	local minB = tonumber(minBid) or 0
	local price = buy > 0 and buy or minB
	local row = {
		name = name,
		count = tonumber(count) or 1,
		buyout = buy,
		minBid = minB,
		price = price,
		link = link,
		listedAt = GetTime and GetTime() or 0,
	}
	byName[name:lower()] = row
end

local function FindListing(itemText)
	local name = StripLinkName(itemText)
	if not name then return nil, nil end
	local row = byName[name:lower()]
	if row then return row, name end
	-- Partial match (stack links / quality colors already stripped)
	for key, r in pairs(byName) do
		if key:find(name:lower(), 1, true) or name:lower():find(key, 1, true) then
			return r, r.name
		end
	end
	return nil, name
end

local function EtaClock(delaySec)
	delaySec = tonumber(delaySec) or MAIL_DELAY_SEC
	if type(time) == "function" and type(date) == "function" then
		local when = time() + delaySec
		return date("%H:%M", when), when
	end
	-- Fallback: game time + 1 hour (hour wraps)
	if GetGameTime then
		local h, m = GetGameTime()
		h, m = tonumber(h) or 0, tonumber(m) or 0
		local total = h * 60 + m + math.floor(delaySec / 60)
		total = total % (24 * 60)
		return string.format("%02d:%02d", math.floor(total / 60), total % 60), nil
	end
	return "~1h", nil
end

--- Collectible gold now vs still-pending sale invoices (needs recent CheckInbox).
local function InboxGoldTotals()
	if not GetInboxNumItems or not GetInboxHeaderInfo then
		return 0, 0
	end
	local n = GetInboxNumItems() or 0
	local ready, pending = 0, 0
	for i = 1, n do
		local ok, _pi, _si, _sender, subject, money = pcall(GetInboxHeaderInfo, i)
		if ok then
			money = tonumber(money) or 0
			if money > 0 then
				ready = ready + money
			end
		end
		if GetInboxInvoiceInfo then
			local okInv, invType, _item, _player, bid, buyout, deposit, consignment, moneyDelay =
				pcall(GetInboxInvoiceInfo, i)
			if okInv and (invType == "seller" or invType == "seller_temp_invoice") then
				local gross = (tonumber(buyout) or 0) > 0 and (tonumber(buyout) or 0) or (tonumber(bid) or 0)
				local net = NetProceeds(gross, deposit)
				-- Override with consignment if client provides it as the AH cut
				if tonumber(consignment) and tonumber(consignment) > 0 and gross > 0 then
					net = math.max(0, gross - tonumber(consignment) + (tonumber(deposit) or 0))
				end
				local delay = tonumber(moneyDelay) or 0
				if invType == "seller_temp_invoice" or delay > 0 or money == 0 then
					pending = pending + net
				end
			end
		end
	end
	return ready, pending
end

local function PrintOwnedSummary(reason)
	local list, value = SnapshotOwned()
	local n = #list
	Print(string.format(
		"%s |cffffd100auctions|r  %s |cff9aa0a6%s|r |cffffffff%d|r  %s |cff9aa0a6%s|r |cffffffff%s|r",
		CHAT_MARK,
		CHAT_PIPE,
		"listed",
		n,
		CHAT_PIPE,
		"est. value",
		MoneyText(value)
	))
	if reason then
		Print(string.format("   |cff9aa0a6%s|r", reason))
	end
	if n > 0 and n <= 8 then
		for i = 1, n do
			local row = list[i]
			local label = row.link or ("|cffffffff" .. row.name .. "|r")
			local qty = (row.count and row.count > 1) and (" |cff9aa0a6x" .. row.count .. "|r") or ""
			Print(string.format(
				"   %s %s%s  %s  |cffffffff%s|r",
				CHAT_MARK, label, qty, CHAT_PIPE, MoneyText(row.price)
			))
		end
	elseif n > 8 then
		Print(string.format("   |cff9aa0a6(+ %d more — open AH Auctions tab for the full list)|r", n - 8))
	end
end

--- Debounced summary after "Auction created." / PostAuction (Forever uses PostAuction, not StartAuction).
local function ScheduleCreateSummary(reason)
	pendingCreateSummary = true
	createSummaryToken = createSummaryToken + 1
	local token = createSummaryToken
	local delay = 0.45
	if C_Timer and C_Timer.After then
		C_Timer.After(delay, function()
			if token ~= createSummaryToken then return end
			if not Enabled() then return end
			pendingCreateSummary = false
			PrintOwnedSummary(reason or "auction created")
		end)
	else
		pendingCreateSummary = false
		PrintOwnedSummary(reason or "auction created")
	end
end

local function IsAuctionCreatedMsg(msg)
	if type(msg) ~= "string" then return false end
	-- Exact match like Auctionator (most reliable on Forever).
	if ERR_AUCTION_STARTED and msg == ERR_AUCTION_STARTED then return true end
	EnsurePatterns()
	if startedPattern and msg:match(startedPattern) then return true end
	-- Loose fallback for clients with slightly different punctuation/spacing.
	local plain = msg:gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", ""):gsub("^%s+", ""):gsub("%s+$", "")
	return plain:lower() == "auction created" or plain:lower() == "auction created."
end

local function PrintMailboxNote()
	local ready, pending = InboxGoldTotals()
	if ready <= 0 and pending <= 0 then return end
	if ready > 0 then
		Print(string.format(
			"%s |cff55ff55mailbox|r  %s |cff9aa0a6%s|r |cffffffff%s|r  |cff9aa0a6ready to collect|r",
			CHAT_MARK, CHAT_PIPE, "gold", MoneyText(ready)
		))
	end
	if pending > 0 then
		Print(string.format(
			"%s |cffffcc66pending|r  %s |cff9aa0a6%s|r |cffffffff%s|r  |cff9aa0a6sale mail in transit|r",
			CHAT_MARK, CHAT_PIPE, "gold", MoneyText(pending)
		))
	end
end

local function RequestInboxRefresh()
	if not CheckInbox then return end
	inboxPending = true
	pcall(CheckInbox)
	if C_Timer and C_Timer.After then
		C_Timer.After(0.75, function()
			if not Enabled() then return end
			PrintMailboxNote()
			inboxPending = false
		end)
	end
end

local function OnAuctionSold(itemText)
	local row, name = FindListing(itemText)
	local eta, _when = EtaClock(MAIL_DELAY_SEC)
	local label = (row and row.link) or (name and ("|cffffffff" .. name .. "|r")) or "|cffffffffauction|r"
	local qty = (row and row.count and row.count > 1) and (" |cff9aa0a6x" .. row.count .. "|r") or ""

	if row and row.price and row.price > 0 then
		local net = NetProceeds(row.price, 0)
		Print(string.format(
			"%s |cff55ff55sold|r  %s%s  %s |cff9aa0a6%s|r |cffffffff%s|r  %s |cff9aa0a6%s|r |cffffffff%s|r",
			CHAT_MARK, label, qty,
			CHAT_PIPE, "gross", MoneyText(row.price),
			CHAT_PIPE, "net ~", MoneyText(net)
		))
	else
		Print(string.format(
			"%s |cff55ff55sold|r  %s%s  %s |cff9aa0a6price unknown — open AH before listing next time to track it|r",
			CHAT_MARK, label, qty, CHAT_PIPE
		))
	end
	Print(string.format(
		"%s |cff8fd0f0ETA|r  %s |cff9aa0a6mail gold ~|r |cffffffff%s|r  |cff9aa0a6(about 1 hour)|r",
		CHAT_MARK, CHAT_PIPE, eta
	))
	RequestInboxRefresh()
end

-- Create/sold handling lives on CHAT_MSG_SYSTEM (same approach as Auctionator).
-- Kept as a no-op filter hook so other extras can share the pattern later if needed.
local function FilterSystem(_, _event, _msg, ...)
	return false
end

local function EnsureFilter()
	if filterHooked or not ChatFrame_AddMessageEventFilter then return end
	ChatFrame_AddMessageEventFilter("CHAT_MSG_SYSTEM", FilterSystem)
	filterHooked = true
end

local function OnPostOrStart(minBid, buyoutPrice, _runTime, stackSize, _numStacks)
	if not Enabled() then return end
	local name, count
	if GetAuctionSellItemInfo then
		local ok, n, _tex, c = pcall(GetAuctionSellItemInfo)
		if ok then
			name = n
			count = c
		end
	end
	RememberListing(name or "?", buyoutPrice, minBid, stackSize or count, nil)
	ScheduleCreateSummary("auction created")
end

local function HookPostApis()
	-- Forever / Auctionator Legacy AH posts via PostAuction; some clients still use StartAuction.
	if PostAuction and not QuestRouteAuctionChat._hookedPost then
		hooksecurefunc("PostAuction", OnPostOrStart)
		QuestRouteAuctionChat._hookedPost = true
	end
	if StartAuction and not QuestRouteAuctionChat._hookedStart then
		hooksecurefunc("StartAuction", OnPostOrStart)
		QuestRouteAuctionChat._hookedStart = true
	end
end

local events = CreateFrame("Frame")
events:RegisterEvent("PLAYER_LOGIN")
events:RegisterEvent("AUCTION_HOUSE_SHOW")
events:RegisterEvent("AUCTION_OWNED_LIST_UPDATE")
events:RegisterEvent("MAIL_INBOX_UPDATE")
events:RegisterEvent("CHAT_MSG_SYSTEM")
pcall(function() events:RegisterEvent("AUCTION_HOUSE_CLOSED") end)

events:SetScript("OnEvent", function(_, event, arg1)
	if event == "PLAYER_LOGIN" then
		EnsureFilter()
		HookPostApis()
		EnsurePatterns()
		return
	end
	if not Enabled() then return end
	if event == "CHAT_MSG_SYSTEM" then
		if IsAuctionCreatedMsg(arg1) then
			ScheduleCreateSummary("auction created")
			return
		end
		if type(arg1) == "string" then
			EnsurePatterns()
			local soldItem = soldPattern and arg1:match(soldPattern)
			if soldItem then
				-- Defer so we don't re-enter chat event handlers mid-dispatch.
				if C_Timer and C_Timer.After then
					C_Timer.After(0, function()
						if Enabled() then OnAuctionSold(soldItem) end
					end)
				else
					OnAuctionSold(soldItem)
				end
			end
		end
		return
	end
	if event == "AUCTION_HOUSE_SHOW" then
		SnapshotOwned()
		return
	end
	if event == "AUCTION_OWNED_LIST_UPDATE" then
		SnapshotOwned()
		-- Owned list refreshed right after a create — print if still waiting.
		if pendingCreateSummary then
			ScheduleCreateSummary("auction created")
		end
		return
	end
	if event == "MAIL_INBOX_UPDATE" and inboxPending then
		-- Timer handler also prints; avoid double if timer already fired
		return
	end
end)

function QuestRouteAuctionChat.Refresh()
	EnsureFilter()
	HookPostApis()
	if Enabled() then
		SnapshotOwned()
	end
end

function QuestRouteAuctionChat.PrintSummary()
	if not Enabled() then
		Print("auction chat is off — /route auction on")
		return
	end
	PrintOwnedSummary("current listings")
	RequestInboxRefresh()
end
