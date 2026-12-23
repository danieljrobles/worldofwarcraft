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
