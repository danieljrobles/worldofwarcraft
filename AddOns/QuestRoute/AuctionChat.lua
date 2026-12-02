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

local ownedCache = {}
local ownedValue = 0
local byName = {}
local filterHooked = false
local inboxPending = false
local pendingCreateSummary = false
local createSummaryToken = 0
local announced = {}
local soldSummaryCache = {}

local function Enabled()
	return type(QuestRouteDB) == "table" and QuestRouteDB.auctionChat == true
end

local function Print(msg)
	DEFAULT_CHAT_FRAME:AddMessage(PREFIX .. tostring(msg))
end

local function Yellow(line)
	if type(line) ~= "string" or line == "" then return end
	if not UIErrorsFrame or not UIErrorsFrame.AddMessage then return end
	UIErrorsFrame:AddMessage(line, 0.55, 0.85, 1, 1)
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

--- Build a ^...$ Lua pattern from a Blizzard ERR_* format string (%s → capture).
local function PatternFromGlobal(fmt)
	if type(fmt) ~= "string" or fmt == "" then return nil end
	local out = {}
	local i = 1
	local n = #fmt
	while i <= n do
		local c = fmt:sub(i, i)
		if c == "%" then
			local nextc = fmt:sub(i + 1, i + 1)
			if nextc == "s" or nextc == "d" then
				out[#out + 1] = "(.+)"
				i = i + 2
			elseif nextc == "%" then
				out[#out + 1] = "%%"
				i = i + 2
			else
				-- %1$s / similar — skip positional bits until the type letter
				local j = i + 1
				while j <= n and fmt:sub(j, j):match("[%d%$]") do
					j = j + 1
				end
				local typ = fmt:sub(j, j)
				if typ == "s" or typ == "d" then
					out[#out + 1] = "(.+)"
					i = j + 1
				else
					out[#out + 1] = "%%"
					i = i + 1
				end
			end
		elseif c:match("[%^%$%(%)%.%[%]%*%+%-%?]") then
			out[#out + 1] = "%" .. c
			i = i + 1
		else
			out[#out + 1] = c
			i = i + 1
		end
	end
	return "^" .. table.concat(out) .. "$"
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

local function Listings()
	if type(QuestRouteDB) ~= "table" then return nil end
	if type(QuestRouteDB.auctionListings) ~= "table" then
		QuestRouteDB.auctionListings = {}
	end
	return QuestRouteDB.auctionListings
end

local function SaveListing(row)
	if not row or type(row.name) ~= "string" or row.name == "" then return end
	local store = Listings()
	if not store then return end
	store[row.name:lower()] = {
		name = row.name,
		count = row.count,
		price = row.price,
		buyout = row.buyout,
		minBid = row.minBid,
		link = row.link,
		itemId = row.itemId,
	}
end

local function SaveAllListings()
	local store = Listings()
	if not store then return end
	for k in pairs(store) do store[k] = nil end
	for i = 1, #ownedCache do
		SaveListing(ownedCache[i])
	end
end

local function SnapshotOwned()
	ownedCache = {}
	ownedValue = 0
	byName = {}
	local n = 0
	if GetNumAuctionItems and GetAuctionItemInfo then
		n = GetNumAuctionItems("owner") or 0
	end
	for i = 1, n do
		local ok, name, _tex, count, _q, _can, _lvl, _lvlH, minBid, _inc, buyout, bidAmount, _hb, _bf, _own, _of, saleStatus, itemId =
			pcall(GetAuctionItemInfo, "owner", i)
		if ok and type(name) == "string" and name ~= "" then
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
				byName[name:lower()] = row
			end
		end
	end
	if #ownedCache > 0 then SaveAllListings() end
	return ownedCache, ownedValue
end

local function RememberListing(name, buyout, minBid, count, link)
	if type(name) ~= "string" or name == "" or name == "?" then return end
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
	SaveListing(row)
end

local function FindListing(itemText)
	local name = StripLinkName(itemText)
	if not name then return nil, nil end
	local function take(row, key)
		if not row then return nil end
		return row, row.name or name, key
	end
	local key = name:lower()
	local row = byName[key]
	if row then return take(row, key) end
	local store = Listings()
	if store and store[key] then
		byName[key] = store[key]
		return take(store[key], key)
	end
	local function scan(tbl)
		if not tbl then return nil end
		for k, r in pairs(tbl) do
			if type(k) == "string" and (k:find(key, 1, true) or key:find(k, 1, true)) then
				return r, k
			end
		end
	end
	local found, foundKey = scan(byName)
	if not found then found, foundKey = scan(store) end
	if found then
		byName[foundKey] = found
		return take(found, foundKey)
	end
	return nil, name, nil
end

local function MarketUnit(itemId, link)
	if not (Auctionator and Auctionator.API and Auctionator.API.v1) then return nil end
	local api = Auctionator.API.v1
	if link and api.GetAuctionPriceByItemLink then
		local ok, price = pcall(api.GetAuctionPriceByItemLink, "QuestRoute", link)
		if ok and type(price) == "number" and price > 0 then return price end
	end
	if itemId and api.GetAuctionPriceByItemID then
		local ok, price = pcall(api.GetAuctionPriceByItemID, "QuestRoute", itemId)
		if ok and type(price) == "number" and price > 0 then return price end
	end
end

local function ForgetListing(key)
	if not key then return end
	byName[key] = nil
	local store = Listings()
	if store then store[key] = nil end
end

local function RemainingValue()
	local store = Listings()
	local n, value = 0, 0
	if not store then return 0, 0 end
	for _, row in pairs(store) do
		n = n + 1
		value = value + (tonumber(row.price) or 0)
	end
	return n, value
end

local function EtaClock(delaySec)
	delaySec = tonumber(delaySec) or MAIL_DELAY_SEC
	if type(time) == "function" and type(date) == "function" then
		local when = time() + delaySec
		return date("%H:%M", when), when
	end
	if GetGameTime then
		local h, m = GetGameTime()
		h, m = tonumber(h) or 0, tonumber(m) or 0
		local total = h * 60 + m + math.floor(delaySec / 60)
		total = total % (24 * 60)
		return string.format("%02d:%02d", math.floor(total / 60), total % 60), nil
	end
	return "~1h", nil
end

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
	local head = string.format(
		"%s |cffffd100auctions|r  %s |cff9aa0a6%s|r |cffffffff%d|r  %s |cff9aa0a6%s|r |cffffffff%s|r",
		CHAT_MARK, CHAT_PIPE, "listed", n, CHAT_PIPE, "est. value", MoneyText(value)
	)
	Print(head)
	Yellow(head)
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

local function ScheduleCreateSummary(reason)
	pendingCreateSummary = true
	createSummaryToken = createSummaryToken + 1
	local token = createSummaryToken
	if C_Timer and C_Timer.After then
		C_Timer.After(0.45, function()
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
	if ERR_AUCTION_STARTED and msg == ERR_AUCTION_STARTED then return true end
	EnsurePatterns()
	if startedPattern and msg:match(startedPattern) then return true end
	local plain = msg:gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", ""):gsub("^%s+", ""):gsub("%s+$", "")
	plain = plain:lower()
	return plain == "auction created" or plain == "auction created."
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

local function SoldItemFromMsg(msg)
	if type(msg) ~= "string" or msg == "" then return nil end
	if msg:find(CHAT_MARK, 1, true) then return nil end
	local plain = msg:gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", "")
	plain = plain:gsub("|H.-|h%[(.-)%]|h", "%1")
	EnsurePatterns()
	-- Exact Blizzard global when present (most reliable).
	if type(ERR_AUCTION_SOLD_S) == "string" and ERR_AUCTION_SOLD_S:find("%%s", 1, true) then
		local prefix, suffix = ERR_AUCTION_SOLD_S:match("^(.*)%%s(.*)$")
		if prefix then
			prefix = prefix:gsub("([%(%)%.%%%+%-%*%?%[%]%^%$])", "%%%1")
			suffix = (suffix or ""):gsub("([%(%)%.%%%+%-%*%?%[%]%^%$])", "%%%1")
			local item = plain:match("^" .. prefix .. "(.+)" .. suffix .. "$")
			if item then
				item = item:gsub("%.$", ""):gsub("^%s+", ""):gsub("%s+$", "")
				if item ~= "" then return item end
			end
		end
	end
	local item = soldPattern and plain:match(soldPattern)
	if not item then
		item = plain:match("^A buyer has been found for your auction of (.+)%.$")
			or plain:match("^A buyer has been found for your auction of (.+)$")
	end
	if not item then
		local lower = plain:lower()
		local at = lower:find("auction of ", 1, true)
		if at and lower:find("buyer", 1, true) then
			item = plain:sub(at + 11) -- length of "auction of "
		end
	end
	if not item then return nil end
	item = item:gsub("%.$", ""):gsub("^%s+", ""):gsub("%s+$", "")
	return (item ~= "" and item) or nil
end

local function Fresh(key)
	local now = GetTime and GetTime() or 0
	if announced[key] and (now - announced[key]) < 2.5 then return false end
	announced[key] = now
	return true
end

--- Lines hung under the yellow "buyer has been found" message (loot-stats style).
local function SoldSummary(itemText)
	if soldSummaryCache[itemText] then return soldSummaryCache[itemText] end
	local row, name, key = FindListing(itemText)
	local link = (row and row.link) or (type(itemText) == "string" and itemText:find("|Hitem:", 1, true) and itemText)
	local itemId = (row and tonumber(row.itemId)) or (type(itemText) == "string" and tonumber(itemText:match("item:(%d+)")))
	local price = row and tonumber(row.price) or 0
	local priceWord = "gross"
	if price <= 0 then
		local market = MarketUnit(itemId, link)
		if market and market > 0 then
			local count = (row and tonumber(row.count)) or 1
			price = market * count
			priceWord = "market"
		end
	end
	ForgetListing(key)
	local eta = EtaClock(MAIL_DELAY_SEC)
	local lines = {}
	if price > 0 then
		lines[#lines + 1] = string.format(
			"   %s |cff55ff55sold|r  %s |cff9aa0a6%s|r |cffffffff%s|r  %s |cff9aa0a6%s|r |cffffffff%s|r",
			CHAT_MARK, CHAT_PIPE, priceWord, MoneyText(price),
			CHAT_PIPE, "net ~", MoneyText(NetProceeds(price, 0))
		)
	else
		local label = name and ("|cffffffff" .. name .. "|r") or "|cffffffffauction|r"
		lines[#lines + 1] = string.format(
			"   %s |cff55ff55sold|r  %s  %s |cff9aa0a6price not tracked — open AH Auctions tab once to cache listings|r",
			CHAT_MARK, label, CHAT_PIPE
		)
	end
	lines[#lines + 1] = string.format(
		"   %s |cff8fd0f0ETA|r  %s |cff9aa0a6mail gold ~|r |cffffffff%s|r  |cff9aa0a6(about 1 hour)|r",
		CHAT_MARK, CHAT_PIPE, eta
	)
	local left, value = RemainingValue()
	if left > 0 then
		lines[#lines + 1] = string.format(
			"   %s |cffffd100still listed|r  %s |cff9aa0a6%s|r |cffffffff%d|r  %s |cff9aa0a6%s|r |cffffffff%s|r",
			CHAT_MARK, CHAT_PIPE, "count", left, CHAT_PIPE, "est. value", MoneyText(value)
		)
	end
	local text = table.concat(lines, "|n")
	soldSummaryCache[itemText] = text
	return text
end

local function ShowDetail(text)
	if type(text) ~= "string" or text == "" then return end
	local rest = text
	while rest ~= "" do
		local line, nxt = rest:match("^(.-)|n(.*)$")
		if not line then
			Print(rest)
			Yellow(rest)
			break
		end
		Print(line)
		Yellow(line)
		rest = nxt
	end
end

local function HandleSold(itemText)
	if not itemText or not Enabled() then return end
	local key = "sold:" .. tostring(itemText):lower()
	if not Fresh(key) then return end
	-- Always Print. Forever may ignore |n edits on SYSTEM lines, so do not
	-- rely on the chat filter to show the summary.
	ShowDetail(SoldSummary(itemText))
	RequestInboxRefresh()
end

local function HandleCreated()
	if not Enabled() then return end
	if Fresh("created") then
		ScheduleCreateSummary("auction created")
	end
end

local function AnnounceMessage(msg)
	if not Enabled() or type(msg) ~= "string" then return end
	if msg:find(CHAT_MARK, 1, true) then return end
	local soldItem = SoldItemFromMsg(msg)
	if soldItem then
		HandleSold(soldItem)
		return
	end
	if IsAuctionCreatedMsg(msg) then
		HandleCreated()
	end
end

-- Backup path if the event frame misses a line. Printing is done in HandleSold.
local function FilterSystem(_, _event, msg, ...)
	if not Enabled() or type(msg) ~= "string" then return false end
	AnnounceMessage(msg)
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
	HandleCreated()
end

local function HookPostApis()
	if PostAuction and not QuestRouteAuctionChat._hookedPost then
		hooksecurefunc("PostAuction", OnPostOrStart)
		QuestRouteAuctionChat._hookedPost = true
	end
	if StartAuction and not QuestRouteAuctionChat._hookedStart then
		hooksecurefunc("StartAuction", OnPostOrStart)
		QuestRouteAuctionChat._hookedStart = true
	end
	if UIErrorsFrame and UIErrorsFrame.AddMessage and not QuestRouteAuctionChat._hookedErr then
		hooksecurefunc(UIErrorsFrame, "AddMessage", function(_, msg)
			AnnounceMessage(msg)
		end)
		QuestRouteAuctionChat._hookedErr = true
	end
end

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

-- Self-test helper: /route auction test
function QuestRouteAuctionChat.TestSold(name)
	name = name or "Test Item"
	AnnounceMessage("A buyer has been found for your auction of " .. name .. ".")
end

local events = CreateFrame("Frame")
-- Forever rejects some Classic AH events — never let one bad name abort this file.
local function SafeReg(name)
	pcall(function() events:RegisterEvent(name) end)
end
SafeReg("ADDON_LOADED")
SafeReg("PLAYER_LOGIN")
SafeReg("PLAYER_ENTERING_WORLD")
SafeReg("AUCTION_HOUSE_SHOW")
SafeReg("AUCTION_HOUSE_CLOSED")
SafeReg("AUCTION_OWNED_LIST_UPDATE") -- Classic; missing on Forever
SafeReg("OWNED_AUCTIONS_UPDATED") -- some clients
SafeReg("MAIL_INBOX_UPDATE")
SafeReg("CHAT_MSG_SYSTEM")
SafeReg("UI_INFO_MESSAGE")
SafeReg("UI_ERROR_MESSAGE")

events:SetScript("OnEvent", function(_, event, arg1, arg2)
	if event == "ADDON_LOADED" then
		if arg1 == "QuestRoute" then
			EnsureFilter()
			HookPostApis()
			EnsurePatterns()
		end
		return
	end
	if event == "PLAYER_LOGIN" or event == "PLAYER_ENTERING_WORLD" then
		EnsureFilter()
		HookPostApis()
		EnsurePatterns()
		return
	end
	if not Enabled() then return end
	if event == "CHAT_MSG_SYSTEM" then
		AnnounceMessage(arg1)
		return
	end
	if event == "UI_INFO_MESSAGE" or event == "UI_ERROR_MESSAGE" then
		local msg = arg2
		if type(msg) ~= "string" then msg = arg1 end
		AnnounceMessage(msg)
		return
	end
	if event == "AUCTION_HOUSE_SHOW"
		or event == "AUCTION_OWNED_LIST_UPDATE"
		or event == "OWNED_AUCTIONS_UPDATED"
	then
		SnapshotOwned()
		if pendingCreateSummary and event ~= "AUCTION_HOUSE_SHOW" then
			ScheduleCreateSummary("auction created")
		end
		return
	end
	if event == "MAIL_INBOX_UPDATE" and inboxPending then
		return
	end
end)

-- File finished loading after Core — init now if login already happened.
EnsureFilter()
HookPostApis()
EnsurePatterns()
