--[[
  Sparklines — small rolling charts for WoW Forever.
  Sources register themselves. DPS is the first one. Add another by calling
  Sparklines.Register from a later file. Do not fold this into Quest Route.
]]

local ADDON = ...

SparklinesDB = SparklinesDB or {}

local WINDOW = 60 -- one minute of history, one sample per second
local ROW_H = 40
local PLOT_H = 18
local LABEL_PAD = 3 -- gap between plot and name/value under it
local PAD = 8
local DEFAULT_BG = { r = BurroSkin.bg[1], g = BurroSkin.bg[2], b = BurroSkin.bg[3], a = BurroSkin.bg[4] }
local EDGE = { r = BurroSkin.edge[1], g = BurroSkin.edge[2], b = BurroSkin.edge[3], a = 0.95 }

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
	if type(db.bg) ~= "table" then db.bg = {} end
	local bg = db.bg
	if type(bg.r) ~= "number" then bg.r = DEFAULT_BG.r end
	if type(bg.g) ~= "number" then bg.g = DEFAULT_BG.g end
	if type(bg.b) ~= "number" then bg.b = DEFAULT_BG.b end
	if type(bg.a) ~= "number" then bg.a = DEFAULT_BG.a end
	-- Old default was a dark teal. Saved copies of that color hid the shared skin.
	if math.abs(bg.r - 0.051) < 0.003 and math.abs(bg.g - 0.078) < 0.003 and math.abs(bg.b - 0.071) < 0.003 then
		bg.r, bg.g, bg.b, bg.a = DEFAULT_BG.r, DEFAULT_BG.g, DEFAULT_BG.b, DEFAULT_BG.a
	end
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

-- Public registry. A source is {
--   id, label, r, g, b,
--   Style = "line" | "bars",  -- rates → line; moment hits → bars
--   Poll = function(dt) return number end
-- }.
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
	local s = { n = 0 }
	for i = 1, WINDOW do s[i] = 0 end
	return s
end

local function PushSample(samples, value)
	if not Secret(value) then
		if type(value) ~= "number" or value < 0 then value = 0 end
	end
	table.remove(samples, 1)
	samples[#samples + 1] = value
	local n = samples.n or 0
	if n < WINDOW then samples.n = n + 1 end
end

-- Current is the newest second. Avg is the mean of seconds actually recorded
-- (the leading zeros are empty buffer, not time you stood still). Max is the
-- highest of those seconds. A secret anywhere in that span cannot be added.
local function FilledStats(samples)
	local n = samples.n or 0
	if n < 1 then return 0, 0, 0, false end
	if n > #samples then n = #samples end
	local start = #samples - n + 1
	local current = samples[#samples]
	if Secret(current) then return current, nil, nil, true end
	local total, count, maxv = 0, 0, 0
	for i = start, #samples do
		local v = samples[i]
		if Secret(v) then return current, nil, nil, true end
		if type(v) == "number" then
			total = total + v
			count = count + 1
			if v > maxv then maxv = v end
		end
	end
	local avg = 0
	if count > 0 then avg = total / count end
	return current, avg, maxv, false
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
	local format = (src and src.Format) or FormatNum
	local style = (src and src.Style) or "line"

	-- Sum = running total in the readout; chart samples are per-second gains.
	if style == "sum" then
		local total = tonumber(src and src.total) or 0
		local peak = tonumber(src and src.peak) or total
		if peak < total then peak = total end
		local cur = format(total)
		if peak > 0 then
			font:SetText(cur .. "  max " .. format(peak))
		else
			font:SetText(cur)
		end
		return
	end

	-- Current, then the mean of the recorded minute, then the highest second.
	local current, avg, maxv, hidden = FilledStats(samples)
	if hidden or Secret(current) then
		ShowValue(font, current)
		return
	end
	current = tonumber(current) or 0
	avg = tonumber(avg) or 0
	maxv = tonumber(maxv) or 0
	-- DPS, Taken, and Self are the live second only.
	if src and src.Readout == "now" then
		font:SetText(format(current))
		return
	end
	if current <= 0 and avg <= 0 and maxv <= 0 then
		font:SetText("0")
		return
	end
	font:SetText(format(current) .. "  avg " .. format(avg) .. "  max " .. format(maxv))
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

local function SampleTipText(src, value)
	if Secret(value) then
		return Rounded(value) or "?"
	end
	local format = (src and src.Format) or FormatNum
	return format(tonumber(value) or 0)
end

-- Full-height hover strips so each second's column can show its value.
local function LayoutHits(plot, n, w, h)
	plot.hits = plot.hits or {}
	local slot = w / n
	local level = (plot:GetFrameLevel() or 1) + 6
	for i = 1, n do
		local hit = plot.hits[i]
		if not hit then
			hit = CreateFrame("Button", nil, plot)
			hit:SetScript("OnEnter", function(self)
				local samples = plot.samples
				local src = plot.src
				if not samples then return end
				local idx = self.index
				local age = #samples - idx
				local when = age <= 0 and "now" or (tostring(age) .. "s ago")
				local label = (src and src.label) or "Value"
				GameTooltip:SetOwner(self, "ANCHOR_TOP")
				GameTooltip:SetText(label .. "  ·  " .. when, 1, 1, 1)
				GameTooltip:AddLine(SampleTipText(src, samples[idx]), 0.85, 0.95, 0.9, true)
				GameTooltip:Show()
			end)
			hit:SetScript("OnLeave", function()
				GameTooltip:Hide()
			end)
			plot.hits[i] = hit
		end
		hit.index = i
		hit:SetFrameLevel(level)
		hit:EnableMouse(true)
		hit:ClearAllPoints()
		hit:SetPoint("BOTTOMLEFT", plot, "BOTTOMLEFT", (i - 1) * slot, 0)
		hit:SetSize(math.max(1, slot), h)
		hit:Show()
	end
	for i = n + 1, #plot.hits do plot.hits[i]:Hide() end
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
	LayoutHits(plot, n, w, h)
end

-- style "line" = rates; "bars" = per-second amounts.
local function DrawPlot(plot, samples, r, g, b, style)
	style = style or "line"
	plot.samples = samples
	if HasSecret(samples) then
		-- Secret combat values can only be drawn as meter bars.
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
	local n = #samples
	local wantLine = style == "line" and type(plot.CreateLine) == "function"
	if wantLine then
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
				if y < 2 then y = 2 end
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
		-- Peak tick marks where the high was. Skip when it's the newest sample.
		local peak, maxi = PlainMax(samples)
		if peak > 0 and maxi > 0 and maxi < n then
			local x = (maxi - 1) / (n - 1) * w
			local y = peak / maxv * (h - 2)
			if y < 2 then y = 2 end
			MarkMax(plot, x, y)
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
		if peak > 0 and maxi > 0 and maxi < n then
			local x = (maxi - 1) * (w / n) + bw / 2
			MarkMax(plot, x, peak / maxv * (h - 2))
		else
			HideMax(plot)
		end
	end
	LayoutHits(plot, n, w, h)
end

local function DrawLine(plot, samples, r, g, b)
	DrawPlot(plot, samples, r, g, b, "line")
end

local function ApplyLock()
	if not ui then return end
	ui:RegisterForDrag("LeftButton")
	if ui.grip then ui.grip:RegisterForDrag("LeftButton") end
end

local function ApplyBg()
	if not ui then return end
	EnsureDB()
	local c = db.bg
	if ui.SetBackdropColor then
		ui:SetBackdropColor(c.r, c.g, c.b, c.a)
		ui:SetBackdropBorderColor(EDGE.r, EDGE.g, EDGE.b, EDGE.a)
	end
end

local opts

local function SyncOpts()
	if not opts then return end
	EnsureDB()
	if opts.lockVal then
		opts.lockVal:SetText(db.locked and "On" or "Off")
		opts.lockVal:SetTextColor(db.locked and 0.55 or 0.72, db.locked and 0.85 or 0.93, db.locked and 1 or 0.82)
	end
	if opts.swatch and db.bg then
		opts.swatch:SetColorTexture(db.bg.r or 0, db.bg.g or 0, db.bg.b or 0, 1)
	end
end

local function OpenBgPicker()
	EnsureDB()
	local c = db.bg
	local prev = { r = c.r, g = c.g, b = c.b, a = c.a }
	local function ReadRGB()
		if ColorPickerFrame.GetColorRGB then
			local r, g, b = ColorPickerFrame:GetColorRGB()
			return r, g, b
		end
		return c.r, c.g, c.b
	end
	local function ReadAlpha()
		if OpacitySliderFrame and OpacitySliderFrame.GetValue then
			return OpacitySliderFrame:GetValue()
		end
		if ColorPickerFrame.GetColorAlpha then
			return ColorPickerFrame:GetColorAlpha()
		end
		return c.a
	end
	local function ApplyLive()
		local r, g, b = ReadRGB()
		c.r, c.g, c.b = r, g, b
		c.a = ReadAlpha()
		ApplyBg()
		SyncOpts()
	end
	local function Cancel(restore)
		local src = restore or prev
		c.r, c.g, c.b, c.a = src.r, src.g, src.b, src.a
		ApplyBg()
		SyncOpts()
	end
	if ColorPickerFrame.SetupColorPickerAndShow then
		ColorPickerFrame:SetupColorPickerAndShow({
			r = c.r,
			g = c.g,
			b = c.b,
			opacity = c.a,
			hasOpacity = true,
			swatchFunc = ApplyLive,
			opacityFunc = ApplyLive,
			cancelFunc = Cancel,
		})
		return
	end
	ColorPickerFrame.func = ApplyLive
	ColorPickerFrame.opacityFunc = ApplyLive
	ColorPickerFrame.cancelFunc = Cancel
	ColorPickerFrame.hasOpacity = true
	ColorPickerFrame.opacity = c.a
	if ColorPickerFrame.SetColorRGB then
		ColorPickerFrame:SetColorRGB(c.r, c.g, c.b)
	end
	if OpacitySliderFrame and OpacitySliderFrame.SetValue then
		OpacitySliderFrame:SetValue(c.a)
	end
	ColorPickerFrame:Show()
end

local function ClearCharts()
	for i = 1, #rows do
		local row = rows[i]
		row.samples = BlankSamples()
		if row:IsShown() and row.src then
			ShowReading(row.value, row.samples, row.src)
			local src = row.src
			DrawPlot(row.plot, row.samples, src.r or 0.55, src.g or 0.95, src.b or 0.75, src.Style or "line")
		end
	end
end

local function ToggleOpts()
	if not ui then return end
	if not opts then return end
	if opts:IsShown() then
		opts:Hide()
	else
		SyncOpts()
		opts:ClearAllPoints()
		opts:SetPoint("TOPRIGHT", ui.optsBtn or ui, "BOTTOMRIGHT", 0, -4)
		opts:Show()
	end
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
	local width = db.w or 280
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
		-- Plot on top; name + value together under the line (avoids value looking like the next row's).
		row.plot:ClearAllPoints()
		row.plot:SetPoint("TOPLEFT", 6, -2)
		row.plot:SetPoint("TOPRIGHT", -6, -2)
		row.plot:SetHeight(PLOT_H)
		row.label:ClearAllPoints()
		row.label:SetPoint("TOPLEFT", row.plot, "BOTTOMLEFT", 0, -LABEL_PAD)
		row.label:SetJustifyH("LEFT")
		row.value:ClearAllPoints()
		row.value:SetPoint("TOPRIGHT", row.plot, "BOTTOMRIGHT", 0, -LABEL_PAD)
		row.value:SetJustifyH("RIGHT")
		row:ClearAllPoints()
		row:SetPoint("TOPLEFT", PAD, -34 - (i - 1) * ROW_H)
		row:SetPoint("TOPRIGHT", -PAD, -34 - (i - 1) * ROW_H)
		row.label:SetText(src.label or src.id)
		row.label:SetTextColor(src.r or 0.72, src.g or 0.93, src.b or 0.82)
		row.value:SetTextColor(0.85, 0.95, 0.9)
		row.src = src
		row.plot.src = src
		row:Show()
		ShowReading(row.value, row.samples, src)
		DrawPlot(row.plot, row.samples, src.r or 0.55, src.g or 0.95, src.b or 0.75, src.Style or "line")
	end
	for i = #sources + 1, #rows do
		rows[i]:Hide()
	end
	local n = math.max(1, #sources)
	local tall = 34 + n * ROW_H + 8
	if type(db.h) == "number" and db.h > tall then tall = db.h end
	ui:SetSize(width, tall)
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
			local last = row.samples and row.samples[#row.samples]
			local ok, value = pcall(row.src.Poll, dt)
			-- A single failed/nil poll used to write 0 and gouge sum lines (XP/Gold V-dips).
			if not ok or value == nil then
				value = last or 0
			elseif not Secret(value) and type(value) ~= "number" then
				value = last or 0
			elseif not Secret(value) and row.src.HoldZero and type(last) == "number" and value < last and value <= 0 then
				-- Opt-in only. A real zero (you stopped) must be recorded.
				value = last
			end
			PushSample(row.samples, value)
			ShowReading(row.value, row.samples, row.src)
			local src = row.src
			row.plot.src = src
			DrawPlot(row.plot, row.samples, src.r or 0.55, src.g or 0.95, src.b or 0.75, src.Style or "line")
		end
	end
end

-- Continuous 1px border. The old round.tga 9-slice left corner gaps.
local function PaintRound(frame, fr, fg, fb, fa, er, eg, eb, ea, _rad)
	if frame.SetBackdrop then
		frame:SetBackdrop({
			bgFile = "Interface\\Buttons\\WHITE8X8",
			edgeFile = "Interface\\Buttons\\WHITE8X8",
			edgeSize = 1,
			insets = { left = 1, right = 1, top = 1, bottom = 1 },
		})
		frame:SetBackdropColor(fr, fg, fb, fa)
		frame:SetBackdropBorderColor(er, eg, eb, ea)
	end
	if frame.roundFill then
		for i = 1, #frame.roundFill do frame.roundFill[i]:Hide() end
	end
	if frame.roundEdge then
		for i = 1, #frame.roundEdge do frame.roundEdge[i]:Hide() end
	end
	frame.roundFill = nil
	frame.roundEdge = nil
end

local function EdgeColor(frame, r, g, b, a)
	if frame.SetBackdropBorderColor then
		frame:SetBackdropBorderColor(r, g, b, a)
	end
end

local function Build()
	if ui then return end
	EnsureDB()
	local f = CreateFrame("Frame", "SparklinesFrame", UIParent, "BackdropTemplate")
	f:SetSize(db.w or 280, db.h or (34 + ROW_H + 8))
	f:SetPoint(db.point, UIParent, db.rel, db.x, db.y)
	BurroSkin.Paint(f)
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
	BurroSkin.Chip(grip)
	PaintRound(grip, BurroSkin.chip[1], BurroSkin.chip[2], BurroSkin.chip[3], 1, BurroSkin.line[1], BurroSkin.line[2], BurroSkin.line[3], 1, 4)
	grip:EnableMouse(true)
	grip:SetMovable(true)
	grip:RegisterForDrag("LeftButton")
	local function Arrow(w, h, x, y)
		local t = grip:CreateTexture(nil, "OVERLAY")
		t:SetSize(w, h)
		t:SetPoint("CENTER", x, y)
		t:SetColorTexture(BurroSkin.text[1], BurroSkin.text[2], BurroSkin.text[3], 1)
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
		EdgeColor(self, BurroSkin.accent[1], BurroSkin.accent[2], BurroSkin.accent[3], 1)
		GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
		GameTooltip:SetText("Move", 1, 1, 1)
		GameTooltip:AddLine("Drag Sparklines. /sparklines lock keeps it still.", 0.8, 0.8, 0.8, true)
		GameTooltip:Show()
	end)
	grip:SetScript("OnLeave", function(self)
		EdgeColor(self, BurroSkin.line[1], BurroSkin.line[2], BurroSkin.line[3], 1)
		GameTooltip:Hide()
	end)
	f.grip = grip

	local title = f:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
	title:SetPoint("LEFT", grip, "RIGHT", 4, 0)
	title:SetText("Sparklines")
	title:SetTextColor(BurroSkin.heading[1], BurroSkin.heading[2], BurroSkin.heading[3])

	local close = CreateFrame("Button", nil, f, "BackdropTemplate")
	close:SetSize(22, 22)
	close:SetPoint("TOPRIGHT", -8, -8)
	close:SetBackdrop({
		bgFile = "Interface\\Buttons\\WHITE8X8",
		edgeFile = "Interface\\Buttons\\WHITE8X8",
		edgeSize = 1,
	})
	BurroSkin.Chip(close)
	PaintRound(close, BurroSkin.chip[1], BurroSkin.chip[2], BurroSkin.chip[3], 1, BurroSkin.line[1], BurroSkin.line[2], BurroSkin.line[3], 1, 4)
	local xlab = close:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
	xlab:SetPoint("CENTER", 0, 0)
	xlab:SetText("x")
	xlab:SetTextColor(BurroSkin.text[1], BurroSkin.text[2], BurroSkin.text[3])
	close:SetScript("OnClick", function()
		EnsureDB()
		db.shown = false
		f:Hide()
	end)
	close:SetScript("OnEnter", function(self)
		EdgeColor(self, BurroSkin.accent[1], BurroSkin.accent[2], BurroSkin.accent[3], 1)
		GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
		GameTooltip:SetText("Hide", 1, 1, 1)
		GameTooltip:AddLine("/sparklines shows it again.", 0.8, 0.8, 0.8, true)
		GameTooltip:Show()
	end)
	close:SetScript("OnLeave", function(self)
		EdgeColor(self, BurroSkin.line[1], BurroSkin.line[2], BurroSkin.line[3], 1)
		GameTooltip:Hide()
	end)

	local optsBtn = CreateFrame("Button", nil, f, "BackdropTemplate")
	optsBtn:SetSize(22, 22)
	optsBtn:SetPoint("RIGHT", close, "LEFT", -6, 0)
	optsBtn:SetBackdrop({
		bgFile = "Interface\\Buttons\\WHITE8X8",
		edgeFile = "Interface\\Buttons\\WHITE8X8",
		edgeSize = 1,
	})
	BurroSkin.Chip(optsBtn)
	PaintRound(optsBtn, BurroSkin.chip[1], BurroSkin.chip[2], BurroSkin.chip[3], 1, BurroSkin.line[1], BurroSkin.line[2], BurroSkin.line[3], 1, 4)
	local gear = optsBtn:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
	gear:SetPoint("CENTER", 0.5, 0)
	-- UTF-8 gear (⚙), same idea as Quest Route's cog.
	gear:SetText("\226\154\153")
	gear:SetTextColor(BurroSkin.text[1], BurroSkin.text[2], BurroSkin.text[3])
	optsBtn:SetScript("OnClick", ToggleOpts)
	optsBtn:SetScript("OnEnter", function(self)
		EdgeColor(self, BurroSkin.accent[1], BurroSkin.accent[2], BurroSkin.accent[3], 1)
		GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
		GameTooltip:SetText("Options", 1, 1, 1)
		GameTooltip:AddLine("Background, lock, and chart controls.", 0.8, 0.8, 0.8, true)
		GameTooltip:Show()
	end)
	optsBtn:SetScript("OnLeave", function(self)
		EdgeColor(self, BurroSkin.line[1], BurroSkin.line[2], BurroSkin.line[3], 1)
		GameTooltip:Hide()
	end)
	f.optsBtn = optsBtn
	BurroSkin.FitHeader(f, {
		title = title,
		close = close,
		options = optsBtn,
		titleMin = 70,
		keepTitlePoint = true,
	})
	BurroSkin.Resize(f, {
		minW = 220,
		minH = 70,
		resetW = 280,
		resetH = 34 + ROW_H + 8,
		onStop = function(frame, w, h)
			EnsureDB()
			db.w, db.h = w, h
			SavePoint(frame)
			Sparklines.Layout()
		end,
		onReset = function()
			EnsureDB()
			db.w, db.h = nil, nil
		end,
	})

	-- Options panel (opened from the gear).
	local panel = CreateFrame("Frame", "SparklinesOptions", f, "BackdropTemplate")
	panel:SetSize(188, 118)
	panel:SetPoint("TOPRIGHT", optsBtn, "BOTTOMRIGHT", 0, -4)
	panel:SetBackdrop({
		bgFile = "Interface\\Buttons\\WHITE8X8",
		edgeFile = "Interface\\Buttons\\WHITE8X8",
		edgeSize = 1,
		insets = { left = 1, right = 1, top = 1, bottom = 1 },
	})
	panel:SetBackdropColor(BurroSkin.bg[1], BurroSkin.bg[2], BurroSkin.bg[3], 0.97)
	panel:SetBackdropBorderColor(BurroSkin.edge[1], BurroSkin.edge[2], BurroSkin.edge[3], 1)
	panel:SetFrameStrata("HIGH")
	panel:EnableMouse(true)
	panel:Hide()
	local optTitle = panel:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
	optTitle:SetPoint("TOPLEFT", 8, -7)
	optTitle:SetText("Options")
	optTitle:SetTextColor(BurroSkin.heading[1], BurroSkin.heading[2], BurroSkin.heading[3])

	local function OptRow(y, labelText, onClick)
		local row = CreateFrame("Button", nil, panel, "BackdropTemplate")
		row:SetHeight(20)
		row:SetPoint("TOPLEFT", 6, y)
		row:SetPoint("TOPRIGHT", -6, y)
		row:SetBackdrop({
			bgFile = "Interface\\Buttons\\WHITE8X8",
			edgeFile = "Interface\\Buttons\\WHITE8X8",
			edgeSize = 1,
		})
		row:SetBackdropColor(BurroSkin.chip[1], BurroSkin.chip[2], BurroSkin.chip[3], 0.9)
		row:SetBackdropBorderColor(BurroSkin.line[1], BurroSkin.line[2], BurroSkin.line[3], 0.85)
		local lab = row:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
		lab:SetPoint("LEFT", 6, 0)
		lab:SetText(labelText)
		lab:SetTextColor(BurroSkin.text[1], BurroSkin.text[2], BurroSkin.text[3])
		row.label = lab
		row:SetScript("OnClick", onClick)
		row:SetScript("OnEnter", function(self)
			self:SetBackdropBorderColor(BurroSkin.accent[1], BurroSkin.accent[2], BurroSkin.accent[3], 1)
		end)
		row:SetScript("OnLeave", function(self)
			self:SetBackdropBorderColor(BurroSkin.line[1], BurroSkin.line[2], BurroSkin.line[3], 0.85)
		end)
		return row
	end

	local lockRow = OptRow(-24, "Lock position", function()
		EnsureDB()
		db.locked = not db.locked
		ApplyLock()
		SyncOpts()
	end)
	local lockVal = lockRow:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
	lockVal:SetPoint("RIGHT", -6, 0)
	lockVal:SetText("Off")
	panel.lockVal = lockVal

	local bgRow = OptRow(-46, "Background", function()
		OpenBgPicker()
	end)
	local swatch = bgRow:CreateTexture(nil, "OVERLAY")
	swatch:SetSize(12, 12)
	swatch:SetPoint("RIGHT", -6, 0)
	swatch:SetColorTexture(DEFAULT_BG.r, DEFAULT_BG.g, DEFAULT_BG.b, 1)
	panel.swatch = swatch

	OptRow(-68, "Reset background", function()
		EnsureDB()
		db.bg.r, db.bg.g, db.bg.b, db.bg.a = DEFAULT_BG.r, DEFAULT_BG.g, DEFAULT_BG.b, DEFAULT_BG.a
		ApplyBg()
		SyncOpts()
	end)

	OptRow(-90, "Clear charts", function()
		ClearCharts()
	end)

	opts = panel
	f.opts = panel

	local empty = f:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
	empty:SetPoint("CENTER", 0, -6)
	empty:SetText("No charts yet")
	f.empty = empty

	ui = f
	ApplyBg()
	ApplyLock()
	SyncOpts()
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
		SyncOpts()
		Print(db.locked and "locked" or "unlocked")
	elseif msg == "reset" then
		ClearCharts()
		Print("charts cleared")
	elseif msg == "hide" then
		db.shown = false
		if opts then opts:Hide() end
		ui:Hide()
	elseif msg == "options" or msg == "config" or msg == "opt" then
		db.shown = true
		ui:Show()
		if opts and opts:IsShown() then
			opts:Hide()
		else
			ToggleOpts()
		end
	else
		db.shown = true
		ui:Show()
		Print("showing  ·  /sparklines options  ·  /sparklines lock  ·  /sparklines reset  ·  /sparklines hide")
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
