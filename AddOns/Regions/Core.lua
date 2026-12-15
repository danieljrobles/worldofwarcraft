--[[
  Regional resource table. The rows come from the region you are standing in.
  Un'Goro is the first region. Later regions plug in the same way.
  While you fish, the same window lists what you have caught this session.
  /regions hides or shows the window. Drag the title to move it.
]]

local COLS = {
	{ key = "item", head = "Item", w = 108, lock = true, justify = "LEFT" },
	{ key = "n", head = "#", w = 28, lock = true, justify = "RIGHT", tip = "In your bags" },
	{ key = "each", head = "Ea", w = 44, justify = "RIGHT", tip = "Vendor price for one" },
	{ key = "vend", head = "Vend", w = 48, justify = "RIGHT", tip = "Total if sold to a vendor" },
	{ key = "ah", head = "AH", w = 48, justify = "RIGHT", tip = "Total at the auction price" },
	{ key = "turn", head = "Turn", w = 40, justify = "RIGHT", tip = "Repeatable turn-ins this stack covers" },
}

local function Crystal(id, name, short, r, g, b, icon, order)
	return {
		id = id, name = name, short = short, r = r, g = g, b = b, icon = icon,
		order = order, turn = 10, turnTip = "Each pylon use takes 10 of this color.",
	}
end

local REGIONS = {
	ungoro = {
		name = "Un'Goro",
		zones = { ["Un'Goro Crater"] = true, ["Un'Goro"] = true },
		sections = {
			{
				title = "Crystals",
				sort = "count",
				items = {
					Crystal(11186, "Red Power Crystal", "Red", 1, 0.35, 0.3, "Interface\\Icons\\INV_Misc_Gem_Ruby_03", 1),
					Crystal(11184, "Blue Power Crystal", "Blue", 0.4, 0.65, 1, "Interface\\Icons\\INV_Misc_Gem_Sapphire_03", 2),
					Crystal(11188, "Yellow Power Crystal", "Yellow", 1, 0.85, 0.25, "Interface\\Icons\\INV_Misc_Gem_Topaz_03", 3),
					Crystal(11185, "Green Power Crystal", "Green", 0.4, 0.9, 0.4, "Interface\\Icons\\INV_Misc_Gem_Emerald_03", 4),
				},
			},
			{
				title = "Other",
				items = {
					{
						id = 11315, name = "Bloodpetal Sprout", short = "Sprout",
						r = 0.95, g = 0.45, b = 0.5, icon = "Interface\\Icons\\INV_Misc_Food_45",
						turn = 15, turnTip = "Dadanga wants 15 sprouts each time.",
					},
					{
						id = 11018, name = "Un'Goro Soil", short = "Soil",
						r = 0.76, g = 0.62, b = 0.38, icon = "Interface\\Icons\\INV_Misc_Dust_02",
						turn = 20, turnTip = "Two soil and one Tharlendris seed packet grow one Morrowgrain. A repeatable turn-in is 10 Morrowgrain, so 20 soil.",
					},
				},
			},
		},
	},
	plaguelands = {
		name = "Plaguelands",
		zones = {
			["Western Plaguelands"] = true,
			["Eastern Plaguelands"] = true,
			["The Western Plaguelands"] = true,
			["The Eastern Plaguelands"] = true,
		},
		sections = {
			{
				title = "Stones",
				sort = "count",
				items = {
					{
						id = 12840, name = "Minion's Scourgestone", short = "Minion",
						r = 0.62, g = 0.78, b = 0.48, icon = 133447, order = 1,
						turn = 20, turnTip = "Argent Dawn takes 20 minion stones.",
					},
					{
						id = 12841, name = "Invader's Scourgestone", short = "Invader",
						r = 0.62, g = 0.48, b = 0.9, icon = 133446, order = 2,
						turn = 10, turnTip = "Argent Dawn takes 10 invader stones.",
					},
					{
						id = 12843, name = "Corruptor's Scourgestone", short = "Corruptor",
						r = 0.92, g = 0.42, b = 0.32, icon = 133445, order = 3,
						turn = 1, turnTip = "Argent Dawn takes 1 corruptor stone.",
					},
				},
			},
		},
	},
	azshara = {
		name = "Azshara",
		zones = { ["Azshara"] = true },
		sections = {
			{
				title = "Horns",
				items = {
					{
						id = 235256, name = "Severed Legashi Horn", short = "Horn",
						r = 0.82, g = 0.68, b = 0.42, icon = 237398,
						turn = 5, turnTip = "Blackmaw takes 5 Legashi horns.",
					},
				},
			},
		},
	},
}

local ROW_H = 22
local GAP = 6
local PAD = 8
local SKIN = {
	bg = { 0.10, 0.095, 0.08, 0.985 },
	edge = { 0.36, 0.33, 0.28, 1 },
	text = { 0.84, 0.83, 0.79 },
	muted = { 0.56, 0.55, 0.51 },
	heading = { 0.93, 0.91, 0.88 },
	accent = { 0.98, 0.78, 0.46 },
	line = { 0.23, 0.22, 0.20, 1 },
	chip = { 0.15, 0.145, 0.13, 1 },
}
local frame

local function DB()
	if type(RegionsDB) ~= "table" then RegionsDB = {} end
	if type(RegionsDB.columns) ~= "table" then RegionsDB.columns = {} end
	return RegionsDB
end

local function ColOn(key)
	return DB().columns[key] ~= false
end

local function ZoneName()
	local z = GetRealZoneText and GetRealZoneText()
	if type(z) == "string" and z ~= "" then return z end
	z = GetZoneText and GetZoneText()
	if type(z) == "string" then return z end
	return ""
end

local function RegionByZone(zone)
	for id, region in pairs(REGIONS) do
		if region.zones[zone] then return id, region end
	end
end

local function ActiveRegion()
	local db = DB()
	local id = RegionByZone(ZoneName())
	if id then
		db.region = id
	end
	id = db.region or "ungoro"
	return REGIONS[id] or REGIONS.ungoro
end

local function BagCount(itemID)
	local total = 0
	for bag = 0, 4 do
		local slots = 0
		if C_Container and C_Container.GetContainerNumSlots then
			slots = C_Container.GetContainerNumSlots(bag) or 0
		elseif GetContainerNumSlots then
			slots = GetContainerNumSlots(bag) or 0
		end
		for slot = 1, slots do
			local id, count
			if C_Container and C_Container.GetContainerItemInfo then
				local info = C_Container.GetContainerItemInfo(bag, slot)
				if type(info) == "table" then
					id = info.itemID
					count = info.stackCount
				end
			end
			if not id and GetContainerItemInfo then
				local _, stack, _, _, _, _, link = GetContainerItemInfo(bag, slot)
				count = stack
				if link then
					id = tonumber(string.match(link, "item:(%d+)"))
				elseif GetContainerItemID then
					id = GetContainerItemID(bag, slot)
				end
			end
			if id == itemID then
				total = total + (tonumber(count) or 1)
			end
		end
	end
	return total
end

local function CountItem(itemID)
	if GetItemCount then
		local ok, n = pcall(GetItemCount, itemID)
		if ok and type(n) == "number" then return n end
	end
	return BagCount(itemID)
end

local function VendorCopper(itemID)
	if GetItemInfo then
		local ok, sell = pcall(function() return select(11, GetItemInfo(itemID)) end)
		if ok and type(sell) == "number" and sell > 0 then return sell end
	end
	if Auctionator and Auctionator.API and Auctionator.API.v1
		and Auctionator.API.v1.GetVendorPriceByItemID then
		local ok, price = pcall(Auctionator.API.v1.GetVendorPriceByItemID, "Regions", itemID)
		if ok and type(price) == "number" and price > 0 then return price end
	end
	return 0
end

local function AuctionCopper(itemID)
	if not (Auctionator and Auctionator.API and Auctionator.API.v1) then return 0 end
	local api = Auctionator.API.v1
	if not api.GetAuctionPriceByItemID then return 0 end
	local ok, price = pcall(api.GetAuctionPriceByItemID, "Regions", itemID)
	if ok and type(price) == "number" and price > 0 then return price end
	return 0
end

local function Money(copper)
	copper = math.floor(tonumber(copper) or 0)
	if copper <= 0 then return "—" end
	local g = math.floor(copper / 10000)
	local s = math.floor((copper % 10000) / 100)
	if g >= 100 then return tostring(g) .. "g" end
	if g >= 1 then
		if s > 0 then return string.format("%d.%dg", g, math.floor(s / 10)) end
		return tostring(g) .. "g"
	end
	if s >= 1 then return tostring(s) .. "s" end
	return tostring(copper % 100) .. "c"
end

local function Font(fs)
	fs:SetFontObject(GameFontHighlightSmall)
end

local function Skin(frame, alpha)
	if not frame or not frame.SetBackdrop then return end
	frame:SetBackdrop({
		bgFile = "Interface\\Buttons\\WHITE8X8",
		edgeFile = "Interface\\Tooltips\\UI-Tooltip-Border",
		edgeSize = 14,
		insets = { left = 3, right = 3, top = 3, bottom = 3 },
	})
	frame:SetBackdropColor(SKIN.bg[1], SKIN.bg[2], SKIN.bg[3], alpha or SKIN.bg[4])
	frame:SetBackdropBorderColor(SKIN.edge[1], SKIN.edge[2], SKIN.edge[3], 1)
end

local function Chip(b)
	if not b or not b.SetBackdrop then return end
	b:SetBackdrop({
		bgFile = "Interface\\Buttons\\WHITE8X8",
		edgeFile = "Interface\\Buttons\\WHITE8X8",
		edgeSize = 1,
	})
	b:SetBackdropColor(SKIN.chip[1], SKIN.chip[2], SKIN.chip[3], 1)
	b:SetBackdropBorderColor(SKIN.line[1], SKIN.line[2], SKIN.line[3], 1)
	if b.label then
		b.label:SetTextColor(SKIN.text[1], SKIN.text[2], SKIN.text[3])
	end
end

local function HoverChip(b, on)
	if not b or not b.SetBackdropBorderColor then return end
	local e = on and SKIN.accent or SKIN.line
	local ink = on and SKIN.accent or SKIN.text
	b:SetBackdropBorderColor(e[1], e[2], e[3], 1)
	if b.label then b.label:SetTextColor(ink[1], ink[2], ink[3]) end
end

local function IconOf(item)
	if GetItemInfo then
		local _, _, _, _, _, _, _, _, _, icon = GetItemInfo(item.id)
		if type(icon) == "string" and icon ~= "" then return icon end
		if type(icon) == "number" and icon > 0 then return icon end
	end
	return item.icon
end

local function VisibleCols()
	local list = {}
	for i = 1, #COLS do
		local col = COLS[i]
		if col.lock or ColOn(col.key) then
			list[#list + 1] = col
		end
	end
	return list
end

local function SavePlace()
	local db = DB()
	local point, _, relative, x, y = frame:GetPoint(1)
	db.point, db.relative, db.x, db.y = point, relative, x, y
end

local function MakeButton(parent, text, tip)
	local b = CreateFrame("Button", nil, parent, "BackdropTemplate")
	b:SetSize(22, 22)
	b:RegisterForClicks("LeftButtonUp")
	local fs = b:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
	fs:SetPoint("CENTER", 0, 1)
	fs:SetText(text)
	b.label = fs
	b:SetFontString(fs)
	Chip(b)
	local hi = b:CreateTexture(nil, "HIGHLIGHT")
	hi:SetAllPoints()
	hi:SetColorTexture(SKIN.accent[1], SKIN.accent[2], SKIN.accent[3], 0.12)
	b:SetScript("OnEnter", function(self)
		HoverChip(self, true)
		if tip then
			GameTooltip:SetOwner(self, "ANCHOR_BOTTOM")
			GameTooltip:SetText(tip, 1, 1, 1)
			GameTooltip:Show()
		end
	end)
	b:SetScript("OnLeave", function(self)
		HoverChip(self, false)
		GameTooltip:Hide()
	end)
	return b
end

local function BindTip(widget, text)
	widget.tipText = text
	widget:EnableMouse(true)
	widget:SetScript("OnEnter", function(self)
		GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
		GameTooltip:SetText(self.tipText or text, 1, 0.95, 0.8)
		GameTooltip:Show()
	end)
	widget:SetScript("OnLeave", function() GameTooltip:Hide() end)
end

local Fish = {
	rows = {},
	order = {},
}

local function Build()
	if frame then return frame end
	frame = CreateFrame("Frame", "RegionsFrame", UIParent, "BackdropTemplate")
	frame:SetFrameStrata("MEDIUM")
	frame:SetClampedToScreen(true)
	frame:SetMovable(true)
	frame:EnableMouse(true)
	frame:RegisterForDrag("LeftButton")
	if frame.SetToplevel then frame:SetToplevel(true) end
	Skin(frame)

	frame.title = frame:CreateFontString(nil, "OVERLAY", "GameFontNormal")
	frame.title:SetPoint("TOPLEFT", 12, -8)
	frame.title:SetTextColor(SKIN.accent[1], SKIN.accent[2], SKIN.accent[3])

	frame.closeBtn = MakeButton(frame, "x", "Close")
	frame.closeBtn:SetPoint("TOPRIGHT", -6, -6)
	frame.closeBtn:SetScript("OnClick", function()
		frame:Hide()
		if frame.panel then frame.panel:Hide() end
		DB().shown = false
	end)

	frame.gearBtn = MakeButton(frame, "...", "Columns")
	frame.gearBtn:SetPoint("RIGHT", frame.closeBtn, "LEFT", -4, 0)

	frame.heads = {}
	for i = 1, #COLS do
		local col = COLS[i]
		local fs = frame:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
		Font(fs)
		fs:SetText(col.head)
		fs:SetTextColor(SKIN.muted[1], SKIN.muted[2], SKIN.muted[3])
		fs:SetJustifyH(col.justify or "RIGHT")
		if col.tip then BindTip(fs, col.head .. "  " .. col.tip) end
		frame.heads[col.key] = fs
	end

	frame.sectionLabels = {}
	frame.rows = {}
	local function EnsureRow(item)
		local row = frame.rows[item.id]
		if row then return row end
		row = CreateFrame("Frame", nil, frame)
		row:SetHeight(ROW_H)
		row.item = item
		row.bg = row:CreateTexture(nil, "BACKGROUND")
		row.bg:SetAllPoints()
		row.icon = row:CreateTexture(nil, "ARTWORK")
		row.icon:SetSize(16, 16)
		row.label = row:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
		Font(row.label)
		row.label:SetText(item.short)
		row.label:SetTextColor(item.r, item.g, item.b)
		row.cells = {}
		for i = 1, #COLS do
			local key = COLS[i].key
			if key ~= "item" then
				local fs = row:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
				Font(fs)
				fs:SetJustifyH("RIGHT")
				row.cells[key] = fs
			end
		end
		row:EnableMouse(true)
		row:SetScript("OnEnter", function(self)
			GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
			if self.item and self.item.empty then
				GameTooltip:SetText("Nothing yet", 1, 1, 1)
				GameTooltip:AddLine("Catches show up here as you loot them.", 0.8, 0.8, 0.7, true)
				GameTooltip:Show()
				return
			end
			if GameTooltip.SetItemByID then
				GameTooltip:SetItemByID(self.item.id)
			else
				GameTooltip:SetText(self.item.name, 1, 1, 1)
			end
			if self.item.session then
				GameTooltip:AddLine("Caught this session: " .. tostring(self.item.caught or 0), 0.8, 0.8, 0.7, true)
			end
			if self.item.turnTip then
				GameTooltip:AddLine(self.item.turnTip, 0.8, 0.8, 0.7, true)
			end
			GameTooltip:Show()
		end)
		row:SetScript("OnLeave", function() GameTooltip:Hide() end)
		frame.rows[item.id] = row
		return row
	end
	frame.EnsureRow = EnsureRow

	local panel = CreateFrame("Frame", nil, frame, "BackdropTemplate")
	panel:SetSize(196, 148)
	panel:SetPoint("TOPLEFT", frame, "TOPRIGHT", 6, 0)
	panel:SetFrameLevel((frame:GetFrameLevel() or 1) + 5)
	panel:Hide()
	Skin(panel)
	local ptitle = panel:CreateFontString(nil, "OVERLAY", "GameFontNormal")
	ptitle:SetPoint("TOPLEFT", 12, -10)
	ptitle:SetText("Columns")
	ptitle:SetTextColor(SKIN.heading[1], SKIN.heading[2], SKIN.heading[3])
	local pline = panel:CreateTexture(nil, "ARTWORK")
	pline:SetHeight(1)
	pline:SetPoint("TOPLEFT", 12, -28)
	pline:SetPoint("TOPRIGHT", -12, -28)
	pline:SetColorTexture(SKIN.line[1], SKIN.line[2], SKIN.line[3], 1)
	local checks = {
		{ key = "each", label = "Ea", help = "Vendor price for one" },
		{ key = "vend", label = "Vend", help = "Total if sold to a vendor" },
		{ key = "ah", label = "AH", help = "Total at the auction price" },
		{ key = "turn", label = "Turn", help = "Repeatable turn-ins this stack covers" },
	}
	for i = 1, #checks do
		local spec = checks[i]
		local row = CreateFrame("Frame", nil, panel)
		row:SetPoint("TOPLEFT", 12, -34 - (i - 1) * 26)
		row:SetPoint("RIGHT", -10, 0)
		row:SetHeight(24)
		local name = row:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
		name:SetPoint("LEFT", 0, 0)
		name:SetText(spec.label)
		name:SetTextColor(SKIN.text[1], SKIN.text[2], SKIN.text[3])
		local help = row:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
		help:SetPoint("LEFT", 36, 0)
		help:SetText(spec.help)
		help:SetTextColor(SKIN.muted[1], SKIN.muted[2], SKIN.muted[3])
		local box = CreateFrame("Button", nil, row)
		box:SetSize(14, 14)
		box:SetPoint("RIGHT", 0, 0)
		local edge = box:CreateTexture(nil, "BACKGROUND")
		edge:SetAllPoints()
		edge:SetColorTexture(SKIN.line[1], SKIN.line[2], SKIN.line[3], 1)
		local fill = box:CreateTexture(nil, "BORDER")
		fill:SetPoint("TOPLEFT", 1, -1)
		fill:SetPoint("BOTTOMRIGHT", -1, 1)
		fill:SetColorTexture(SKIN.chip[1], SKIN.chip[2], SKIN.chip[3], 1)
		local mark = box:CreateTexture(nil, "ARTWORK")
		mark:SetPoint("TOPLEFT", 3, -3)
		mark:SetPoint("BOTTOMRIGHT", -3, 3)
		mark:SetColorTexture(SKIN.accent[1], SKIN.accent[2], SKIN.accent[3], 1)
		local function sync()
			local on = ColOn(spec.key)
			if on then
				edge:SetVertexColor(SKIN.accent[1], SKIN.accent[2], SKIN.accent[3], 1)
				mark:Show()
			else
				edge:SetVertexColor(SKIN.line[1], SKIN.line[2], SKIN.line[3], 1)
				mark:Hide()
			end
		end
		box:SetScript("OnClick", function()
			DB().columns[spec.key] = not ColOn(spec.key)
			sync()
			frame:Layout()
		end)
		row:EnableMouse(true)
		row:SetScript("OnMouseDown", function() box:Click() end)
		sync()
	end
	frame.panel = panel
	frame.gearBtn:SetScript("OnClick", function()
		if panel:IsShown() then panel:Hide() else panel:Show() end
	end)

	frame:SetScript("OnDragStart", function(self) self:StartMoving() end)
	frame:SetScript("OnDragStop", function(self)
		self:StopMovingOrSizing()
		SavePlace()
	end)

	function frame:Layout()
		local fishing = Fish.Mode()
		local region = fishing and Fish.Region() or ActiveRegion()
		local zone = ZoneName()
		self.title:SetText(fishing and (zone ~= "" and zone or "Fishing") or region.name)
		if self.heads.n then
			self.heads.n.tipText = fishing and "#  Caught this session" or "#  In your bags"
		end
		local cols = VisibleCols()
		local numbers = 0
		for i = 1, #cols do
			if cols[i].key ~= "item" then
				numbers = numbers + cols[i].w + GAP
			end
		end
		local width = PAD + 112 + numbers + PAD
		if width < 240 then width = 240 end
		local headY = -34
		local right = -PAD
		for i = #cols, 1, -1 do
			local col = cols[i]
			if col.key ~= "item" then
				local head = self.heads[col.key]
				head:ClearAllPoints()
				head:SetWidth(col.w)
				head:SetJustifyH("RIGHT")
				head:SetPoint("TOPRIGHT", right, headY)
				head:Show()
				right = right - col.w - GAP
			end
		end
		local itemHead = self.heads.item
		itemHead:ClearAllPoints()
		itemHead:SetPoint("TOPLEFT", PAD + 4, headY)
		itemHead:SetJustifyH("LEFT")
		itemHead:Show()
		for i = 1, #COLS do
			local key = COLS[i].key
			local shown = false
			for c = 1, #cols do
				if cols[c].key == key then shown = true end
			end
			if not shown then self.heads[key]:Hide() end
		end
		for _, row in pairs(self.rows) do
			row:Hide()
		end
		local y = headY - 18
		local stripe = 0
		local sIndex = 0
		self.sectionBars = self.sectionBars or {}
		for s = 1, #region.sections do
			local section = region.sections[s]
			sIndex = sIndex + 1
			local bar = self.sectionBars[sIndex]
			if not bar then
				bar = CreateFrame("Frame", nil, self)
				bar:SetHeight(ROW_H)
				bar.bg = bar:CreateTexture(nil, "BACKGROUND")
				bar.bg:SetAllPoints()
				bar.bg:SetColorTexture(0.16, 0.15, 0.13, 1)
				bar.text = bar:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
				bar.text:SetPoint("LEFT", 8, 0)
				self.sectionBars[sIndex] = bar
			end
			bar:ClearAllPoints()
			bar:SetPoint("TOPLEFT", 4, y)
			bar:SetPoint("TOPRIGHT", -4, y)
			bar.text:SetText(section.title)
			bar.text:SetTextColor(SKIN.heading[1], SKIN.heading[2], SKIN.heading[3])
			bar:Show()
			y = y - ROW_H
			local items = {}
			for i = 1, #section.items do
				local item = section.items[i]
				if item.session then
					item.n = item.caught or 0
				else
					item.n = CountItem(item.id)
				end
				items[i] = item
			end
			if section.sort == "count" then
				table.sort(items, function(a, b)
					if a.n ~= b.n then return a.n < b.n end
					return (a.order or 0) < (b.order or 0)
				end)
			end
			for i = 1, #items do
				local item = items[i]
				stripe = stripe + 1
				local row = self.EnsureRow(item)
				row.item = item
				row:ClearAllPoints()
				row:SetPoint("TOPLEFT", 4, y)
				row:SetPoint("TOPRIGHT", -4, y)
				row:Show()
				if stripe % 2 == 0 then
					row.bg:SetColorTexture(0.12, 0.115, 0.10, 0.72)
				else
					row.bg:SetColorTexture(0.12, 0.115, 0.10, 0.35)
				end
				local values
				if item.empty then
					values = { n = "—", each = "—", vend = "—", ah = "—", turn = "—" }
				else
					local each = VendorCopper(item.id)
					local turnN = item.turn and item.turn > 0 and math.floor(item.n / item.turn) or 0
					values = {
						n = tostring(item.n),
						each = Money(each),
						vend = Money(each * item.n),
						ah = Money(AuctionCopper(item.id) * item.n),
						turn = item.session and "—" or tostring(turnN),
					}
				end
				local edge = -PAD
				for c = #cols, 1, -1 do
					local col = cols[c]
					if col.key ~= "item" then
						local fs = row.cells[col.key]
						fs:ClearAllPoints()
						fs:SetWidth(col.w)
						fs:SetJustifyH("RIGHT")
						fs:SetPoint("RIGHT", edge, 0)
						fs:SetText(values[col.key] or "")
						local blank = values[col.key] == "—" or values[col.key] == "0"
						if blank then
							fs:SetTextColor(SKIN.muted[1], SKIN.muted[2], SKIN.muted[3])
						elseif col.key == "turn" or col.key == "n" then
							fs:SetTextColor(SKIN.text[1], SKIN.text[2], SKIN.text[3])
						else
							fs:SetTextColor(SKIN.accent[1], SKIN.accent[2], SKIN.accent[3])
						end
						fs:Show()
						edge = edge - col.w - GAP
					end
				end
				row.icon:ClearAllPoints()
				row.icon:SetPoint("LEFT", PAD, 0)
				row.icon:SetTexture(IconOf(item))
				row.icon:Show()
				row.label:ClearAllPoints()
				row.label:SetPoint("LEFT", row.icon, "RIGHT", 6, 0)
				row.label:SetPoint("RIGHT", row, "RIGHT", edge, 0)
				row.label:SetJustifyH("LEFT")
				row.label:SetText(item.short)
				row.label:SetTextColor(item.r, item.g, item.b)
				row.label:Show()
				for c = 1, #COLS do
					local key = COLS[c].key
					if key ~= "item" then
						local shown = false
						for v = 1, #cols do
							if cols[v].key == key then shown = true end
						end
						if not shown then row.cells[key]:Hide() end
					end
				end
				y = y - ROW_H
			end
		end
		for i = sIndex + 1, #self.sectionBars do
			self.sectionBars[i]:Hide()
		end
		self:SetSize(width, -y + 10)
	end

	local db = DB()
	frame:ClearAllPoints()
	if db.point and db.x and db.y then
		frame:SetPoint(db.point, UIParent, db.relative or db.point, db.x, db.y)
	else
		frame:SetPoint("BOTTOM", UIParent, "BOTTOM", 0, 160)
	end
	if db.shown == false then frame:Hide() else frame:Show() end
	frame:Layout()
	return frame
end

local FISH_SPELL = {
	[7620] = true,
	[7731] = true,
	[7732] = true,
	[18248] = true,
	[33095] = true,
	[51294] = true,
	[88868] = true,
	[110410] = true,
	[131474] = true,
	[131476] = true,
}

local FISH_HOLD = 30

local function FishingSpellName()
	if GetProfessions and GetProfessionInfo then
		local ok, _, _, _, fishing = pcall(GetProfessions)
		if ok and type(fishing) == "number" then
			local named, name = pcall(GetProfessionInfo, fishing)
			if named and type(name) == "string" and name ~= "" then return name end
		end
	end
	return "Fishing"
end

local function PlayerIsFishing()
	if type(UnitChannelInfo) ~= "function" then return false end
	local ok, name, _, _, _, _, _, _, spellID = pcall(UnitChannelInfo, "player")
	if not ok then return false end
	if issecretvalue then
		if issecretvalue(name) then name = nil end
		if issecretvalue(spellID) then spellID = nil end
	end
	if type(spellID) == "number" and FISH_SPELL[spellID] then return true end
	if type(name) == "string" and name ~= "" then
		if name == "Fishing" or name == FishingSpellName() then return true end
		local lower = name:lower()
		if lower == "fishing" then return true end
	end
	return false
end

local function FishSpell(...)
	for i = 1, select("#", ...) do
		local v = select(i, ...)
		if not (issecretvalue and issecretvalue(v)) then
			if v == "Fishing" or (type(v) == "number" and FISH_SPELL[v]) then return true end
		end
	end
	return PlayerIsFishing()
end

local function FishLive()
	if Fish.active then return true end
	if Fish.untilAt and GetTime() < Fish.untilAt then return true end
	return false
end

function Fish.Mode()
	return FishLive()
end

local function FishIcon()
	if GetSpellTexture then
		local tex = GetSpellTexture(7620) or GetSpellTexture("Fishing")
		if tex then return tex end
	end
	return 134400
end

local function PaintCatch(item)
	if item.empty or not GetItemInfo then return end
	local name, _, quality, _, _, _, _, _, _, icon = GetItemInfo(item.id)
	if type(name) == "string" and name ~= "" then
		item.name = name
		item.short = name
	end
	if type(icon) == "string" and icon ~= "" then
		item.icon = icon
	elseif type(icon) == "number" and icon > 0 then
		item.icon = icon
	end
	if ITEM_QUALITY_COLORS and quality and ITEM_QUALITY_COLORS[quality] then
		local c = ITEM_QUALITY_COLORS[quality]
		item.r, item.g, item.b = c.r, c.g, c.b
	end
end

function Fish.Region()
	local items = {}
	for i = 1, #Fish.order do
		local item = Fish.order[i]
		PaintCatch(item)
		items[i] = item
	end
	table.sort(items, function(a, b)
		if a.caught ~= b.caught then return a.caught > b.caught end
		return (a.when or 0) > (b.when or 0)
	end)
	if #items == 0 then
		items[1] = {
			id = -1,
			name = "Nothing yet",
			short = "Nothing yet",
			session = true,
			empty = true,
			caught = 0,
			r = SKIN.muted[1], g = SKIN.muted[2], b = SKIN.muted[3],
			icon = FishIcon(),
		}
	end
	return {
		name = "Fishing",
		sections = {
			{ title = "Catches", items = items },
		},
	}
end

function Fish.Clear()
	Fish.rows = {}
	Fish.order = {}
	Fish.active = false
	Fish.untilAt = nil
	Fish.popped = false
	Fish.lastWhen = nil
	Fish.lastSig = nil
	Fish.lootStamp = nil
end

local function FishShow(fresh)
	local now = GetTime()
	if fresh and not FishLive() then
		Fish.rows = {}
		Fish.order = {}
		Fish.lastSig = nil
		Fish.lootStamp = nil
	end
	Fish.untilAt = now + FISH_HOLD
	local f = Build()
	if not f:IsShown() then
		Fish.popped = true
		f:Show()
	end
end

function Fish.Begin()
	FishShow(true)
	Fish.active = true
	if frame then frame:Layout() end
end

function Fish.Stop()
	Fish.active = false
	if Fish.untilAt then
		Fish.untilAt = GetTime() + FISH_HOLD
	end
end

function Fish.Add(id, qty, name, icon)
	id = tonumber(id)
	if not id then return end
	qty = tonumber(qty) or 1
	if qty < 1 then qty = 1 end
	local now = GetTime()
	local row = Fish.rows[id]
	if not row then
		row = {
			id = id,
			name = name or ("Item " .. id),
			short = name or ("Item " .. id),
			caught = 0,
			session = true,
			icon = icon,
			r = SKIN.text[1], g = SKIN.text[2], b = SKIN.text[3],
			when = now,
		}
		Fish.rows[id] = row
		Fish.order[#Fish.order + 1] = row
	end
	if type(name) == "string" and name ~= "" then
		row.name = name
		row.short = name
	end
	if icon and not row.icon then row.icon = icon end
	row.caught = row.caught + qty
	row.when = now
	PaintCatch(row)
end

local function LootIsFish()
	if type(IsFishingLoot) == "function" then
		local ok, v = pcall(IsFishingLoot)
		if ok then return v and true or false end
	end
	return FishLive()
end

function Fish.Record()
	if not LootIsFish() then return end
	local n = 0
	if GetNumLootItems then n = GetNumLootItems() or 0 end
	local found = {}
	for i = 1, n do
		local link = GetLootSlotLink and GetLootSlotLink(i)
		local id = link and tonumber(string.match(link, "item:(%d+)"))
		if id then
			local texture, name, qty
			if GetLootSlotInfo then
				texture, name, qty = GetLootSlotInfo(i)
			end
			found[#found + 1] = { id = id, qty = tonumber(qty) or 1, name = name, texture = texture }
		end
	end
	if #found == 0 then return end
	local parts = {}
	for i = 1, #found do
		parts[i] = tostring(found[i].id) .. "x" .. tostring(found[i].qty)
	end
	local key = table.concat(parts, "|")
	local now = GetTime()
	if Fish.lastSig == key and Fish.lastWhen and (now - Fish.lastWhen) < 1.5 then return end
	FishShow(true)
	for i = 1, #found do
		local slot = found[i]
		Fish.Add(slot.id, slot.qty, slot.name, slot.texture)
	end
	Fish.lastSig = key
	Fish.lastWhen = now
	Fish.lootStamp = now
	if frame then frame:Layout() end
end

function Fish.FromChat(msg)
	if type(msg) ~= "string" then return end
	if not string.find(msg, "You receive loot", 1, true) then return end
	if not FishLive() then return end
	if Fish.lootStamp and (GetTime() - Fish.lootStamp) < 2 then return end
	local id = tonumber(string.match(msg, "item:(%d+)"))
	if not id then return end
	local qty = tonumber(string.match(msg, "|h|rx(%d+)")) or tonumber(string.match(msg, "%]x(%d+)")) or 1
	local sig = tostring(id) .. "x" .. tostring(qty)
	local now = GetTime()
	if Fish.lastSig == sig and Fish.lastWhen and (now - Fish.lastWhen) < 1.2 then return end
	local name = string.match(msg, "%[(.-)%]")
	FishShow(false)
	Fish.Add(id, qty, name)
	Fish.lastSig = sig
	Fish.lastWhen = now
	if frame then frame:Layout() end
end

function Fish.On(event, ...)
	if event == "UNIT_SPELLCAST_CHANNEL_START" or event == "UNIT_SPELLCAST_CHANNEL_UPDATE" then
		if ... == "player" and (PlayerIsFishing() or FishSpell(select(2, ...))) then
			if not Fish.active then Fish.Begin() end
			return true
		end
	elseif event == "UNIT_SPELLCAST_CHANNEL_STOP" or event == "UNIT_SPELLCAST_CHANNEL_INTERRUPTED" then
		if ... == "player" and Fish.active then
			Fish.Stop()
			return true
		end
	elseif event == "UNIT_SPELLCAST_INTERRUPTED"
		or event == "UNIT_SPELLCAST_FAILED"
		or event == "UNIT_SPELLCAST_FAILED_QUIET" then
		if ... == "player" and Fish.active and FishSpell(select(2, ...)) then
			Fish.Stop()
			return true
		end
	elseif event == "LOOT_OPENED" then
		Fish.Record()
		return true
	elseif event == "CHAT_MSG_LOOT" then
		Fish.FromChat(...)
		return true
	end
	return false
end

local events = CreateFrame("Frame")
events:RegisterEvent("PLAYER_LOGIN")
events:RegisterEvent("PLAYER_ENTERING_WORLD")
events:RegisterEvent("ZONE_CHANGED_NEW_AREA")
events:RegisterEvent("BAG_UPDATE")
events:RegisterEvent("GET_ITEM_INFO_RECEIVED")
local function Watch(event)
	pcall(events.RegisterEvent, events, event)
end
Watch("UNIT_SPELLCAST_CHANNEL_START")
Watch("UNIT_SPELLCAST_CHANNEL_UPDATE")
Watch("UNIT_SPELLCAST_CHANNEL_STOP")
Watch("UNIT_SPELLCAST_CHANNEL_INTERRUPTED")
Watch("UNIT_SPELLCAST_INTERRUPTED")
Watch("UNIT_SPELLCAST_FAILED")
Watch("UNIT_SPELLCAST_FAILED_QUIET")
Watch("LOOT_OPENED")
Watch("CHAT_MSG_LOOT")
events:SetScript("OnEvent", function(_, event, ...)
	if event == "PLAYER_LOGIN" or not frame then
		Build()
		if event == "PLAYER_LOGIN" then return end
	end
	if event == "ZONE_CHANGED_NEW_AREA" then
		local popped = Fish.popped
		Fish.Clear()
		if popped and DB().shown == false and frame then
			frame:Hide()
		end
	elseif Fish.On(event, ...) then
		return
	end
	if frame then frame:Layout() end
end)

local fishPulse = 0
events:SetScript("OnUpdate", function(_, elapsed)
	fishPulse = fishPulse + (elapsed or 0)
	if fishPulse < 0.4 then return end
	fishPulse = 0
	if PlayerIsFishing() then
		if not Fish.active then Fish.Begin() end
		return
	end
	if Fish.active then Fish.Stop() end
	if not Fish.untilAt then return end
	if GetTime() < Fish.untilAt then return end
	Fish.untilAt = nil
	if not frame then return end
	if Fish.popped and DB().shown == false then
		frame:Hide()
	end
	Fish.popped = false
	frame:Layout()
end)

SLASH_REGIONS1 = "/regions"
SlashCmdList["REGIONS"] = function()
	local f = Build()
	if f:IsShown() then
		f:Hide()
	else
		f:Show()
		f:Layout()
	end
	DB().shown = f:IsShown() and true or false
end
