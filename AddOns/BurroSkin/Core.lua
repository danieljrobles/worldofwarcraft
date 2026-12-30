-- Shared chrome for Burro addons. Warm charcoal fill, gold accent, quiet chips.

BurroSkin = BurroSkin or {}
local S = BurroSkin

S.bg = { 0.10, 0.095, 0.08, 0.985 }
S.edge = { 0.36, 0.33, 0.28, 1 }
S.text = { 0.84, 0.83, 0.79 }
S.muted = { 0.56, 0.55, 0.51 }
S.heading = { 0.93, 0.91, 0.88 }
S.accent = { 0.98, 0.78, 0.46 }
S.line = { 0.23, 0.22, 0.20, 1 }
S.chip = { 0.15, 0.145, 0.13, 1 }
S.green = { 0.45, 0.9, 0.5 }

function S.Paint(frame, alpha)
	if not frame or not frame.SetBackdrop then return end
	local a = alpha
	if a == nil then a = S.bg[4] end
	frame:SetBackdrop({
		bgFile = "Interface\\Buttons\\WHITE8X8",
		edgeFile = "Interface\\Tooltips\\UI-Tooltip-Border",
		edgeSize = 14,
		insets = { left = 3, right = 3, top = 3, bottom = 3 },
	})
	frame:SetBackdropColor(S.bg[1], S.bg[2], S.bg[3], a)
	frame:SetBackdropBorderColor(S.edge[1], S.edge[2], S.edge[3], a > 0 and 1 or 0)
end

function S.Chip(frame)
	if not frame or not frame.SetBackdrop then return end
	frame:SetBackdrop({
		bgFile = "Interface\\Buttons\\WHITE8X8",
		edgeFile = "Interface\\Buttons\\WHITE8X8",
		edgeSize = 1,
	})
	frame:SetBackdropColor(S.chip[1], S.chip[2], S.chip[3], 1)
	frame:SetBackdropBorderColor(S.line[1], S.line[2], S.line[3], 1)
	if frame.label then
		frame.label:SetTextColor(S.text[1], S.text[2], S.text[3])
	end
end

function S.Hover(button, on)
	if not button or not button.SetBackdropBorderColor then return end
	local edge = on and S.accent or S.line
	local ink = on and S.accent or S.text
	button:SetBackdropBorderColor(edge[1], edge[2], edge[3], 1)
	if button.label then
		button.label:SetTextColor(ink[1], ink[2], ink[3])
	end
end

function S.Ink(fontString, key)
	if not fontString then return end
	local color = S[key or "text"] or S.text
	fontString:SetTextColor(color[1], color[2], color[3])
end

function S.Mark(parent, glyph)
	local button = CreateFrame("Button", nil, parent, "BackdropTemplate")
	button:SetSize(22, 22)
	button:EnableMouse(true)
	button:RegisterForClicks("LeftButtonUp")
	S.Chip(button)
	local label = button:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
	label:SetPoint("CENTER", 0, 1)
	label:SetText(glyph or "x")
	label:SetTextColor(S.text[1], S.text[2], S.text[3])
	button.label = label
	button:SetFontString(label)
	local hi = button:CreateTexture(nil, "HIGHLIGHT")
	hi:SetAllPoints()
	hi:SetColorTexture(S.accent[1], S.accent[2], S.accent[3], 0.12)
	button:SetScript("OnEnter", function(self) S.Hover(self, true) end)
	button:SetScript("OnLeave", function(self) S.Hover(self, false) end)
	return button
end

function S.Button(parent)
	local button = CreateFrame("Button", nil, parent, "BackdropTemplate")
	button:SetSize(64, 20)
	S.Chip(button)
	local label = button:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
	label:SetPoint("CENTER")
	label:SetTextColor(S.text[1], S.text[2], S.text[3])
	button.label = label
	button:SetFontString(label)
	function button:SetText(text)
		label:SetText(text or "")
	end
	function button:GetText()
		return label:GetText()
	end
	button:SetScript("OnEnter", function(self) S.Hover(self, true) end)
	button:SetScript("OnLeave", function(self) S.Hover(self, false) end)
	return button
end

function S.FitHeader(frame, spec)
	if not frame or frame.burroHeader then return frame and frame.burroHeader end
	spec = spec or {}
	local buttons = spec.buttons or {}
	local keep = spec.keep or {}
	local anchor = spec.options or spec.close
	if not anchor then return end

	local more = S.Mark(frame, "...")
	more:Hide()
	local menu = CreateFrame("Frame", nil, UIParent, "BackdropTemplate")
	S.Paint(menu)
	menu:SetFrameStrata("FULLSCREEN_DIALOG")
	menu:EnableMouse(true)
	menu:Hide()
	local rows = {}

	local function HideMenu()
		menu:Hide()
	end

	local function OpenMenu()
		local n = 0
		for i = 1, #buttons do
			local src = buttons[i]
			if src then
				n = n + 1
				local row = rows[n]
				if not row then
					row = S.Button(menu)
					rows[n] = row
				end
				row:SetSize(128, 20)
				row:ClearAllPoints()
				row:SetPoint("TOPLEFT", 6, -6 - (n - 1) * 24)
				row:SetText((src.GetText and src:GetText()) or "")
				row:SetScript("OnClick", function()
					HideMenu()
					local click = src:GetScript("OnClick")
					if click then click(src, "LeftButton") end
				end)
				row:Show()
			end
		end
		for i = n + 1, #rows do rows[i]:Hide() end
		menu:SetSize(140, 12 + math.max(1, n) * 24)
		menu:ClearAllPoints()
		menu:SetPoint("TOPRIGHT", more, "BOTTOMRIGHT", 0, -4)
		menu:Show()
	end

	more:SetScript("OnClick", function()
		if menu:IsShown() then HideMenu() else OpenMenu() end
	end)

	local function Layout()
		local width = frame:GetWidth() or 0
		local right = 8 + 22
		if spec.options then right = right + 28 end
		for i = 1, #keep do
			if keep[i] then right = right + (keep[i]:GetWidth() or 22) + 6 end
		end
		local buttonsW = 0
		for i = 1, #buttons do
			local button = buttons[i]
			if button then buttonsW = buttonsW + (button:GetWidth() or 64) + 6 end
		end
		local titleMin = spec.titleMin or 120
		local compact = #buttons > 0 and width < (12 + titleMin + right + buttonsW + 8)
		if compact then
			for i = 1, #buttons do
				if buttons[i] then buttons[i]:Hide() end
			end
			local prev = anchor
			for i = #keep, 1, -1 do
				local held = keep[i]
				if held then
					held:ClearAllPoints()
					held:SetPoint("RIGHT", prev, "LEFT", -6, 0)
					prev = held
				end
			end
			more:ClearAllPoints()
			more:SetPoint("RIGHT", prev, "LEFT", -6, 0)
			more:Show()
		else
			HideMenu()
			more:Hide()
			local prev = anchor
			for i = #keep, 1, -1 do
				local held = keep[i]
				if held then
					held:ClearAllPoints()
					held:SetPoint("RIGHT", prev, "LEFT", -6, 0)
					prev = held
				end
			end
			for i = #buttons, 1, -1 do
				local button = buttons[i]
				if button then
					button:Show()
					button:ClearAllPoints()
					button:SetPoint("RIGHT", prev, "LEFT", -6, 0)
					prev = button
				end
			end
		end
		local edge = anchor
		if compact and #buttons > 0 then
			edge = more
		elseif #buttons > 0 and buttons[1] then
			edge = buttons[1]
		elseif #keep > 0 and keep[1] then
			edge = keep[1]
		end
		if spec.title then
			if not spec.keepTitlePoint then
				spec.title:ClearAllPoints()
				spec.title:SetPoint("TOPLEFT", frame, "TOPLEFT", spec.titleX or 12, spec.titleY or -10)
			end
			spec.title:SetPoint("RIGHT", edge, "LEFT", -8, 0)
			spec.title:SetJustifyH("LEFT")
			if spec.title.SetWordWrap then spec.title:SetWordWrap(false) end
		end
	end

	frame:HookScript("OnSizeChanged", Layout)
	frame:HookScript("OnShow", Layout)
	frame:HookScript("OnHide", HideMenu)
	Layout()
	frame.burroHeader = { more = more, menu = menu, layout = Layout }
	return frame.burroHeader
end

function S.Resize(frame, spec)
	if not frame then return end
	if frame.burroGrip then return frame.burroGrip end
	spec = spec or {}
	local minW = spec.minW or 240
	local minH = spec.minH or 120
	local maxW = spec.maxW or 1400
	local maxH = spec.maxH or 1000
	local grip = CreateFrame("Button", nil, frame)
	grip:SetSize(16, 16)
	grip:SetPoint("BOTTOMRIGHT", -3, 3)
	grip:SetFrameLevel((frame:GetFrameLevel() or 1) + 24)
	grip:EnableMouse(true)
	grip:RegisterForClicks("LeftButtonUp", "RightButtonUp")
	grip:RegisterForDrag("LeftButton")
	local function dot(x, y)
		local t = grip:CreateTexture(nil, "OVERLAY")
		t:SetSize(2, 2)
		t:SetPoint("BOTTOMRIGHT", -x, y)
		t:SetColorTexture(S.muted[1], S.muted[2], S.muted[3], 0.95)
	end
	dot(2, 2)
	dot(6, 2)
	dot(2, 6)
	dot(10, 2)
	dot(6, 6)
	dot(2, 10)
	grip:SetScript("OnEnter", function(self)
		GameTooltip:SetOwner(self, "ANCHOR_TOP")
		GameTooltip:SetText("Resize", 1, 1, 1)
		GameTooltip:AddLine("Drag the corner. Right-click restores the usual size.", 0.8, 0.8, 0.8, true)
		GameTooltip:Show()
	end)
	grip:SetScript("OnLeave", function() GameTooltip:Hide() end)
	grip:SetScript("OnDragStart", function(self)
		if InCombatLockdown and InCombatLockdown() then return end
		local left, top = frame:GetLeft(), frame:GetTop()
		if not left or not top then return end
		local scale = frame:GetEffectiveScale() or 1
		local uiScale = UIParent:GetEffectiveScale() or 1
		frame:ClearAllPoints()
		frame:SetPoint("TOPLEFT", UIParent, "BOTTOMLEFT", left * scale / uiScale, top * scale / uiScale)
		local cx, cy = GetCursorPosition()
		self.drag = { cx = cx / scale, cy = cy / scale, w = frame:GetWidth(), h = frame:GetHeight() }
	end)
	grip:SetScript("OnUpdate", function(self)
		local drag = self.drag
		if not drag then return end
		if InCombatLockdown and InCombatLockdown() then
			self.drag = nil
			return
		end
		local scale = frame:GetEffectiveScale() or 1
		local cx, cy = GetCursorPosition()
		cx, cy = cx / scale, cy / scale
		local w = drag.w + (cx - drag.cx)
		local h = drag.h - (cy - drag.cy)
		if w < minW then w = minW end
		if h < minH then h = minH end
		if w > maxW then w = maxW end
		if h > maxH then h = maxH end
		frame:SetSize(w, h)
		if spec.onSize then spec.onSize(frame, w, h) end
	end)
	grip:SetScript("OnDragStop", function(self)
		if not self.drag then return end
		self.drag = nil
		if spec.onStop then spec.onStop(frame, frame:GetWidth(), frame:GetHeight()) end
	end)
	grip:SetScript("OnClick", function(self, button)
		if button ~= "RightButton" or self.drag then return end
		local w = spec.resetW or frame:GetWidth()
		local h = spec.resetH or frame:GetHeight()
		frame:SetSize(w, h)
		if spec.onReset then spec.onReset(frame, w, h) end
		if spec.onStop then spec.onStop(frame, w, h) end
	end)
	frame.burroGrip = grip
	return grip
end

local function ReadyBackdrop(frame)
	if not frame then return false end
	if frame.SetBackdrop then return true end
	if Mixin and BackdropTemplateMixin then
		Mixin(frame, BackdropTemplateMixin)
		if frame.OnBackdropLoaded then frame:OnBackdropLoaded() end
	end
	return frame.SetBackdrop ~= nil
end

local function Fade(part)
	if part and part.SetAlpha then part:SetAlpha(0) end
end

function S.DressProfession(frame)
	if not frame or not ReadyBackdrop(frame) then return end
	S.Paint(frame)
	Fade(frame.NineSlice)
	Fade(frame.PortraitContainer)
	Fade(frame.Portrait)
	Fade(frame.Bg)
	Fade(frame.TopTileStreaks)
	local native = frame.CloseButton
	if native then
		native:SetAlpha(0)
		native:EnableMouse(false)
	end
	local close = frame.burroClose
	if not close then
		close = S.Mark(frame, "x")
		close:SetPoint("TOPRIGHT", -8, -8)
		close:SetFrameLevel((frame:GetFrameLevel() or 1) + 20)
		close:SetScript("OnClick", function()
			if native and native.Click then
				native:EnableMouse(true)
				native:Click()
				native:EnableMouse(false)
			elseif HideUIPanel then
				HideUIPanel(frame)
			else
				frame:Hide()
			end
		end)
		frame.burroClose = close
	end
	close:Show()
end

local function WatchProfession(name)
	local frame = _G[name]
	if not frame or frame.burroProfession then return end
	frame.burroProfession = true
	frame:HookScript("OnShow", function(self)
		S.DressProfession(self)
	end)
	frame:HookScript("OnUpdate", function(self, elapsed)
		self.burroDressWait = (self.burroDressWait or 0) + (elapsed or 0)
		if self.burroDressWait < 0.4 then return end
		self.burroDressWait = 0
		if self:IsShown() then S.DressProfession(self) end
	end)
	if frame:IsShown() then S.DressProfession(frame) end
end

local skinBoot = CreateFrame("Frame")
skinBoot:RegisterEvent("PLAYER_LOGIN")
skinBoot:RegisterEvent("ADDON_LOADED")
skinBoot:SetScript("OnEvent", function()
	WatchProfession("ProfessionsFrame")
	WatchProfession("TradeSkillFrame")
end)
