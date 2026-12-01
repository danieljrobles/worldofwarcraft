--[[
  Sparklines — small rolling charts for WoW Forever.
  Sources register themselves. DPS is the first one. Add another by calling
  Sparklines.Register from a later file. Do not fold this into Quest Route.
]]

local ADDON = ...

SparklinesDB = SparklinesDB or {}

local WINDOW = 60 -- one minute of history, one sample per second
local ROW_H = 42
local PLOT_H = 18
local PAD = 8

local db
local ui
local rows = {}

local function EnsureDB()
	if type(SparklinesDB) ~= "table" then SparklinesDB = {} end
	db = SparklinesDB
	db.point = db.point or "TOP"
	db.rel = db.rel or "TOP"
	db.x = db.x or 0
	db.y = db.y or -80
	db.shown = db.shown ~= false
	db.locked = db.locked == true
end

local function Secret(v)
	if type(issecretvalue) ~= "function" then return false end
	local ok, secret = pcall(issecretvalue, v)
	return ok and secret == true
end

local function FormatNum(n)
	n = tonumber(n) or 0
	if n >= 10000 then
		return string.format("%.1fk", n / 1000)
	end
	if n >= 1000 then
		return string.format("%.2fk", n / 1000)
	end
	return tostring(math.floor(n + 0.5))
end

-- Whole numbers. A raw secret prints as 103.06666666667 if it is handed to SetText.
local numCfg
local function Rounded(value)
	if not Secret(value) then return FormatNum(value) end
	if type(CreateAbbreviateConfig) ~= "function" or type(AbbreviateNumbers) ~= "function" then return nil end
	if not numCfg then
		local ok, cfg = pcall(CreateAbbreviateConfig, {
			{ breakpoint = 1000000, abbreviation = "M", significandDivisor = 10000, fractionDivisor = 100, abbreviationIsGlobal = false },
			{ breakpoint = 1000, abbreviation = "k", significandDivisor = 100, fractionDivisor = 10, abbreviationIsGlobal = false },
			{ breakpoint = 1, abbreviation = "", significandDivisor = 1, fractionDivisor = 1, abbreviationIsGlobal = false },
		})
		if ok and cfg then numCfg = { config = cfg } end
	end
	if not numCfg then return nil end
	local ok, text = pcall(AbbreviateNumbers, value, numCfg)
	if ok and text ~= nil then return text end
	return nil
end

-- Public registry. A source is { id, label, r, g, b, Poll = function(dt) return number end }.
Sparklines = Sparklines or {}
Sparklines.sources = Sparklines.sources or {}

function Sparklines.Register(def)
	if type(def) ~= "table" or not def.id or type(def.Poll) ~= "function" then return end
	for i = 1, #Sparklines.sources do
		if Sparklines.sources[i].id == def.id then
			Sparklines.sources[i] = def
			if Sparklines.Layout then Sparklines.Layout() end
			return
		end
	end
	Sparklines.sources[#Sparklines.sources + 1] = def
	if Sparklines.Layout then Sparklines.Layout() end
end

function Sparklines.Secret(v)
	return Secret(v)
end

local function BlankSamples()
	local s = {}
	for i = 1, WINDOW do s[i] = 0 end
	return s
end

local function PushSample(samples, value)
	if not Secret(value) then
		if type(value) ~= "number" or value < 0 then value = 0 end
	end
	table.remove(samples, 1)
	samples[#samples + 1] = value
end

local function Recent(samples, n)
	local latest = samples[#samples]
	if Secret(latest) then return latest end
	local total, count = 0, 0
	local i = #samples
	while i > 0 and count < n do
		local v = samples[i]
		if Secret(v) then break end
		if type(v) == "number" then
			total = total + v
			count = count + 1
		end
		i = i - 1
	end
	if count == 0 then return 0 end
	return total / count
end

local function PlainMax(samples)
	local maxv, maxi = 0, 0
	for i = 1, #samples do
		local v = samples[i]
		if not Secret(v) and type(v) == "number" and v > 0 and v >= maxv then
			maxv, maxi = v, i
		end
	end
	return maxv, maxi
end

local function HideMax(plot)
	if plot.maxMark then plot.maxMark:Hide() end
end

local function MarkMax(plot, x, y)
	if not plot.maxMark then
		local mark = plot:CreateTexture(nil, "OVERLAY")
		mark:SetWidth(2)
		mark:SetColorTexture(0.85, 0.97, 1, 0.95)
		plot.maxMark = mark
	end
	if y < 2 then
		plot.maxMark:Hide()
		return
	end
	plot.maxMark:ClearAllPoints()
	plot.maxMark:SetPoint("BOTTOM", plot, "BOTTOMLEFT", x, 0)
	plot.maxMark:SetHeight(y)
	plot.maxMark:Show()
end

local function ShowValue(font, value)
	local text = Rounded(value)
	if text ~= nil then font:SetText(text) end
end

local function ShowReading(font, samples, src)
	local span = (src and src.Span) or 5
	local latest = Recent(samples, span)
	if Secret(latest) then
		ShowValue(font, latest)
		return
	end
	local format = (src and src.Format) or FormatNum
	local maxv = PlainMax(samples)
	local cur = format(latest)
	if maxv > 0 then
		font:SetText(cur .. "  max " .. format(maxv))
	else
		font:SetText(cur)
	end
end

local function HasSecret(samples)
	for i = 1, #samples do
		if Secret(samples[i]) then return true end
	end
	return false
end

-- Newest hidden reading. Each bar is drawn against it by the widget.
-- Lua cannot compare these numbers while the fight is on.
local function SecretScale(samples)
	for i = #samples, 1, -1 do
		if Secret(samples[i]) then return samples[i] end
	end
	return 1
end

local function HideLines(plot)
	if not plot.lines then return end
	for i = 1, #plot.lines do plot.lines[i]:Hide() end
end

local function HideMeters(plot)
	if not plot.meters then return end
	for i = 1, #plot.meters do plot.meters[i]:Hide() end
end

local function DrawSecret(plot, samples, r, g, b)
	HideMax(plot)
	local w = plot:GetWidth() or 1
	local h = plot:GetHeight() or 1
	if w < 2 then w = 2 end
	if h < 2 then h = 2 end
	HideLines(plot)
	plot.meters = plot.meters or {}
	local n = #samples
	local bw = math.max(1, (w / n) - 1)
	local scale = SecretScale(samples)
	for i = 1, n do
		local bar = plot.meters[i]
		if not bar then
			bar = CreateFrame("StatusBar", nil, plot)
			bar:SetStatusBarTexture("Interface\\Buttons\\WHITE8X8")
			bar:SetOrientation("VERTICAL")
			bar:EnableMouse(false)
			plot.meters[i] = bar
		end
		bar:ClearAllPoints()
		bar:SetPoint("BOTTOMLEFT", plot, "BOTTOMLEFT", (i - 1) * (w / n), 0)
		bar:SetSize(bw, h - 1)
		pcall(bar.SetMinMaxValues, bar, 0, scale)
		pcall(bar.SetValue, bar, samples[i] or 0)
		bar:SetStatusBarColor(r, g, b, 0.95)
		bar:Show()
	end
	for i = n + 1, #plot.meters do plot.meters[i]:Hide() end
end

local function DrawLine(plot, samples, r, g, b)
	if HasSecret(samples) then
		DrawSecret(plot, samples, r, g, b)
		return
	end
	HideMeters(plot)
	local w = plot:GetWidth() or 1
	local h = plot:GetHeight() or 1
	if w < 2 then w = 2 end
	if h < 2 then h = 2 end
	local maxv = 1
	for i = 1, #samples do
		local v = samples[i]
		if not Secret(v) and type(v) == "number" and v > maxv then maxv = v end
	end
	plot.lines = plot.lines or {}
	plot.bars = plot.bars or {}
	local useLines = type(plot.CreateLine) == "function"
	local n = #samples
	if useLines then
		for i = 1, #plot.bars do plot.bars[i]:Hide() end
		local need = math.max(0, n - 1)
		for i = 1, need do
			local line = plot.lines[i]
			if not line then
				line = plot:CreateLine(nil, "OVERLAY")
				line:SetThickness(1.6)
				plot.lines[i] = line
			end
			local x1 = (i - 1) / (n - 1) * w
			local x2 = i / (n - 1) * w
			local function Y(v)
				if Secret(v) or type(v) ~= "number" or v <= 0 then return 0 end
				local y = v / maxv * (h - 2)
				if y < 3 then y = 3 end
				return y
			end
			local y1 = Y(samples[i])
			local y2 = Y(samples[i + 1])
			line:SetColorTexture(r, g, b, 0.95)
			line:SetStartPoint("BOTTOMLEFT", plot, x1, y1)
			line:SetEndPoint("BOTTOMLEFT", plot, x2, y2)
			line:Show()
		end
		for i = need + 1, #plot.lines do plot.lines[i]:Hide() end
		local peak, maxi = PlainMax(samples)
		if peak > 0 and maxi > 0 then
			local x = (maxi - 1) / (n - 1) * w
			MarkMax(plot, x, h - 2)
		else
			HideMax(plot)
		end
	else
		for i = 1, #plot.lines do plot.lines[i]:Hide() end
		local bw = math.max(1, (w / n) - 1)
		for i = 1, n do
			local bar = plot.bars[i]
			if not bar then
				bar = plot:CreateTexture(nil, "ARTWORK")
				plot.bars[i] = bar
			end
			local bh = 0
			if not Secret(samples[i]) and type(samples[i]) == "number" and samples[i] > 0 then
				bh = samples[i] / maxv * (h - 2)
				if bh < 3 then bh = 3 end
			end
			bar:ClearAllPoints()
			if bh < 1 then
				bar:Hide()
			else
				bar:SetPoint("BOTTOMLEFT", plot, "BOTTOMLEFT", (i - 1) * (w / n), 0)
				bar:SetSize(bw, bh)
				bar:SetColorTexture(r, g, b, 0.9)
				bar:Show()
			end
		end
		for i = n + 1, #plot.bars do plot.bars[i]:Hide() end
		local peak, maxi = PlainMax(samples)
		if peak > 0 and maxi > 0 then
			local x = (maxi - 1) * (w / n) + bw / 2
			MarkMax(plot, x, peak / maxv * (h - 2))
		else
			HideMax(plot)
		end
	end
end

local function ApplyLock()
	if not ui then return end
	ui:RegisterForDrag("LeftButton")
	if ui.grip then ui.grip:RegisterForDrag("LeftButton") end
end

local function SavePoint(frame)
	local point, _, rel, x, y = frame:GetPoint(1)
	db.point, db.rel, db.x, db.y = point, rel, x, y
end

local function StopDrag(frame)
	frame:StopMovingOrSizing()
	SavePoint(frame)
end

function Sparklines.Layout()
	if not ui then return end
	EnsureDB()
	local sources = Sparklines.sources
	local width = 280
	for i = 1, #sources do
		local src = sources[i]
		local row = rows[i]
		if not row then
			row = CreateFrame("Frame", nil, ui)
			row.label = row:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
			row.label:SetJustifyH("LEFT")
			row.value = row:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
			row.value:SetJustifyH("RIGHT")
			row.plot = CreateFrame("Frame", nil, row)
			local base = row.plot:CreateTexture(nil, "BACKGROUND")
			base:SetPoint("BOTTOMLEFT")
			base:SetPoint("BOTTOMRIGHT")
			base:SetHeight(1)
			base:SetColorTexture(0.45, 0.78, 0.62, 0.35)
			row.samples = BlankSamples()
			rows[i] = row
		end
		row:SetHeight(ROW_H)
		row.label:ClearAllPoints()
		row.label:SetPoint("TOPLEFT", 6, -1)
		row.value:ClearAllPoints()
		row.value:SetPoint("TOPRIGHT", -6, -1)
		row.plot:ClearAllPoints()
		row.plot:SetPoint("BOTTOMLEFT", 6, 3)
		row.plot:SetPoint("BOTTOMRIGHT", -6, 3)
		row.plot:SetHeight(PLOT_H)
		row:ClearAllPoints()
		row:SetPoint("TOPLEFT", PAD, -18 - (i - 1) * ROW_H)
		row:SetPoint("TOPRIGHT", -PAD, -18 - (i - 1) * ROW_H)
		row.label:SetText(src.label or src.id)
		row.label:SetTextColor(src.r or 0.72, src.g or 0.93, src.b or 0.82)
		row.value:SetTextColor(0.85, 0.95, 0.9)
		row.src = src
		row:Show()
		DrawLine(row.plot, row.samples, src.r or 0.55, src.g or 0.95, src.b or 0.75)
	end
	for i = #sources + 1, #rows do
		rows[i]:Hide()
	end
	local n = math.max(1, #sources)
	ui:SetSize(width, 22 + n * ROW_H + 6)
	if #sources == 0 then
		ui.empty:Show()
	else
		ui.empty:Hide()
	end
end

local function Tick()
	if not ui or not ui:IsShown() then return end
	local dt = 1
	for i = 1, #rows do
		local row = rows[i]
		if row:IsShown() and row.src and row.src.Poll then
			local ok, value = pcall(row.src.Poll, dt)
			if not ok or value == nil then value = 0 end
			if not Secret(value) and type(value) ~= "number" then value = 0 end
			PushSample(row.samples, value)
			ShowReading(row.value, row.samples, row.src)
			local src = row.src
			DrawLine(row.plot, row.samples, src.r or 0.55, src.g or 0.95, src.b or 0.75)
		end
	end
end

local function PaintRound(frame, fr, fg, fb, fa, er, eg, eb, ea, rad)
	local tex = "Interface\\AddOns\\Sparklines\\Media\\round"
	local R = rad or 8
	local function parts(layer, outset, cr, cg, cb, ca)
		local list = {}
		local function add(l, r, t, b)
			local p = frame:CreateTexture(nil, layer)
			p:SetTexture(tex)
			p:SetTexCoord(l, r, t, b)
			p:SetVertexColor(cr, cg, cb, ca)
			list[#list + 1] = p
			return p
		end
		local tl = add(0, 0.25, 0, 0.25)
		tl:SetSize(R, R)
		tl:SetPoint("TOPLEFT", frame, "TOPLEFT", -outset, outset)
		local tr = add(0.75, 1, 0, 0.25)
		tr:SetSize(R, R)
		tr:SetPoint("TOPRIGHT", frame, "TOPRIGHT", outset, outset)
		local bl = add(0, 0.25, 0.75, 1)
		bl:SetSize(R, R)
		bl:SetPoint("BOTTOMLEFT", frame, "BOTTOMLEFT", -outset, -outset)
		local br = add(0.75, 1, 0.75, 1)
		br:SetSize(R, R)
		br:SetPoint("BOTTOMRIGHT", frame, "BOTTOMRIGHT", outset, -outset)
		local top = add(0.25, 0.75, 0, 0.25)
		top:SetPoint("TOPLEFT", frame, "TOPLEFT", R, outset)
		top:SetPoint("BOTTOMRIGHT", frame, "TOPRIGHT", -R, outset - R)
		local bot = add(0.25, 0.75, 0.75, 1)
		bot:SetPoint("TOPLEFT", frame, "BOTTOMLEFT", R, -outset + R)
		bot:SetPoint("BOTTOMRIGHT", frame, "BOTTOMRIGHT", -R, -outset)
		local left = add(0, 0.25, 0.25, 0.75)
		left:SetPoint("TOPLEFT", frame, "TOPLEFT", -outset, -R)
		left:SetPoint("BOTTOMRIGHT", frame, "BOTTOMLEFT", -outset + R, R)
		local right = add(0.75, 1, 0.25, 0.75)
		right:SetPoint("TOPLEFT", frame, "TOPRIGHT", outset - R, -R)
		right:SetPoint("BOTTOMRIGHT", frame, "BOTTOMRIGHT", outset, R)
		if outset == 0 then
			local mid = add(0.25, 0.75, 0.25, 0.75)
			mid:SetPoint("TOPLEFT", frame, "TOPLEFT", R, -R)
			mid:SetPoint("BOTTOMRIGHT", frame, "BOTTOMRIGHT", -R, R)
		end
		return list
	end
	if frame.SetBackdropColor then
		frame:SetBackdropColor(0, 0, 0, 0)
		frame:SetBackdropBorderColor(0, 0, 0, 0)
	end
	frame.roundFill = parts("BORDER", 0, fr, fg, fb, fa)
	frame.roundEdge = parts("BACKGROUND", 1, er, eg, eb, ea)
end

local function EdgeColor(frame, r, g, b, a)
	if not frame.roundEdge then return end
	for i = 1, #frame.roundEdge do frame.roundEdge[i]:SetVertexColor(r, g, b, a) end
end

local function Build()
	if ui then return end
	EnsureDB()
	local f = CreateFrame("Frame", "SparklinesFrame", UIParent, "BackdropTemplate")
	f:SetSize(280, 22 + ROW_H + 6)
	f:SetPoint(db.point, UIParent, db.rel, db.x, db.y)
	f:SetBackdrop({
		bgFile = "Interface\\Buttons\\WHITE8X8",
		edgeFile = "Interface\\Buttons\\WHITE8X8",
		edgeSize = 1,
	})
	f:SetBackdropColor(0.05, 0.08, 0.07, 0.92)
	f:SetBackdropBorderColor(0.45, 0.78, 0.62, 0.95)
	PaintRound(f, 0.05, 0.08, 0.07, 0.92, 0.45, 0.78, 0.62, 0.95, 8)
	f:SetFrameStrata("MEDIUM")
	f:SetClampedToScreen(true)
	f:EnableMouse(true)
	f:SetMovable(true)
	f:SetScript("OnDragStart", function(self)
		if db.locked then return end
		self:StartMoving()
	end)
	f:SetScript("OnDragStop", function(self) StopDrag(self) end)

	local grip = CreateFrame("Button", nil, f, "BackdropTemplate")
	grip:SetSize(16, 16)
	grip:SetPoint("TOPLEFT", 3, -2)
	grip:SetBackdrop({
		bgFile = "Interface\\Buttons\\WHITE8X8",
		edgeFile = "Interface\\Buttons\\WHITE8X8",
		edgeSize = 1,
	})
	grip:SetBackdropColor(0.08, 0.20, 0.16, 0.96)
	grip:SetBackdropBorderColor(0.45, 0.78, 0.62, 0.95)
	PaintRound(grip, 0.08, 0.20, 0.16, 0.96, 0.45, 0.78, 0.62, 0.95, 4)
	grip:EnableMouse(true)
	grip:SetMovable(true)
	grip:RegisterForDrag("LeftButton")
	local function Arrow(w, h, x, y)
		local t = grip:CreateTexture(nil, "OVERLAY")
		t:SetSize(w, h)
		t:SetPoint("CENTER", x, y)
		t:SetColorTexture(0.72, 0.93, 0.82, 1)
	end
	Arrow(5, 1, 0, 0)
	Arrow(1, 5, 0, 0)
	Arrow(3, 1, 0, 3)
	Arrow(1, 1, 0, 4)
	Arrow(3, 1, 0, -3)
	Arrow(1, 1, 0, -4)
	Arrow(1, 3, -3, 0)
	Arrow(1, 1, -4, 0)
	Arrow(1, 3, 3, 0)
	Arrow(1, 1, 4, 0)
	grip:SetScript("OnDragStart", function()
		if db.locked then return end
		f:StartMoving()
	end)
	grip:SetScript("OnDragStop", function() StopDrag(f) end)
	grip:SetScript("OnEnter", function(self)
		EdgeColor(self, 0.55, 0.85, 1, 1)
		GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
		GameTooltip:SetText("Move", 1, 1, 1)
		GameTooltip:AddLine("Drag Sparklines. /sparklines lock keeps it still.", 0.8, 0.8, 0.8, true)
		GameTooltip:Show()
	end)
	grip:SetScript("OnLeave", function(self)
		EdgeColor(self, 0.45, 0.78, 0.62, 0.95)
		GameTooltip:Hide()
	end)
	f.grip = grip

	local title = f:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
	title:SetPoint("LEFT", grip, "RIGHT", 4, 0)
	title:SetText("Sparklines")
	title:SetTextColor(0.55, 0.85, 1)

	local close = CreateFrame("Button", nil, f, "BackdropTemplate")
	close:SetSize(14, 14)
	close:SetPoint("TOPRIGHT", -4, -3)
	close:SetBackdrop({
		bgFile = "Interface\\Buttons\\WHITE8X8",
		edgeFile = "Interface\\Buttons\\WHITE8X8",
		edgeSize = 1,
	})
	close:SetBackdropColor(0.08, 0.20, 0.16, 0.96)
	close:SetBackdropBorderColor(0.45, 0.78, 0.62, 0.95)
	PaintRound(close, 0.08, 0.20, 0.16, 0.96, 0.45, 0.78, 0.62, 0.95, 4)
	local xlab = close:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
	xlab:SetPoint("CENTER", 0, 0)
	xlab:SetText("x")
	xlab:SetTextColor(0.72, 0.93, 0.82)
	close:SetScript("OnClick", function()
		EnsureDB()
		db.shown = false
		f:Hide()
	end)
	close:SetScript("OnEnter", function(self)
		EdgeColor(self, 0.55, 0.85, 1, 1)
		GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
		GameTooltip:SetText("Hide", 1, 1, 1)
		GameTooltip:AddLine("/sparklines shows it again.", 0.8, 0.8, 0.8, true)
		GameTooltip:Show()
	end)
	close:SetScript("OnLeave", function(self)
		EdgeColor(self, 0.45, 0.78, 0.62, 0.95)
		GameTooltip:Hide()
	end)

	local empty = f:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
	empty:SetPoint("CENTER", 0, -6)
	empty:SetText("No charts yet")
	f.empty = empty

	ui = f
	ApplyLock()
	Sparklines.Layout()
	if db.shown then f:Show() else f:Hide() end
end

local elapsed = 0
local ticker = CreateFrame("Frame")
ticker:SetScript("OnUpdate", function(_, dt)
	elapsed = elapsed + (dt or 0)
	if elapsed < 1 then return end
	elapsed = 0
	Tick()
end)

local function Print(msg)
	DEFAULT_CHAT_FRAME:AddMessage("|cff2f6f8f▌|r|cff8fd0f0 Sparklines|r|cff555555 · |r" .. tostring(msg))
end

local function Slash(msg)
	EnsureDB()
	Build()
	msg = (msg or ""):lower():gsub("^%s+", ""):gsub("%s+$", "")
	if msg == "lock" then
		db.locked = not db.locked
		ApplyLock()
		Print(db.locked and "locked" or "unlocked")
	elseif msg == "reset" then
		for i = 1, #rows do
			rows[i].samples = BlankSamples()
		end
		Tick()
		Print("charts cleared")
	elseif msg == "hide" then
		db.shown = false
		ui:Hide()
	else
		db.shown = true
		ui:Show()
		Print("showing  ·  /sparklines lock  ·  /sparklines reset  ·  /sparklines hide")
	end
end

SLASH_SPARKLINES1 = "/sparklines"
SLASH_SPARKLINES2 = "/spark"
SlashCmdList.SPARKLINES = Slash

local events = CreateFrame("Frame")
events:RegisterEvent("ADDON_LOADED")
events:RegisterEvent("PLAYER_LOGIN")
events:SetScript("OnEvent", function(_, event, arg1)
	if event == "ADDON_LOADED" and arg1 == ADDON then
		EnsureDB()
	elseif event == "PLAYER_LOGIN" then
		EnsureDB()
		Build()
		Print("loaded  ·  /sparklines")
	end
end)
