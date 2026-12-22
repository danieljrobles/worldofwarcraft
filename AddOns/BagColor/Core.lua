-- Baganator greys an icon from the bag slot's locked flag.
-- On this client that flag is often unreadable, and the icon stays grey.

local function IsSecret(value)
	if value == nil or type(issecretvalue) ~= "function" then return false end
	local ok, secret = pcall(issecretvalue, value)
	return ok and secret and true or false
end

local function PlainTrue(value)
	if value == nil or IsSecret(value) then return false end
	return value == true
end

local function SlotLocked(button)
	local parent = button.GetParent and button:GetParent()
	local bag = button.GetBagID and button:GetBagID() or (parent and parent.GetID and parent:GetID())
	local slot = button.GetID and button:GetID()
	if IsSecret(bag) or IsSecret(slot) or type(bag) ~= "number" or type(slot) ~= "number" then
		return false
	end
	if not C_Container or not C_Container.GetContainerItemInfo then return false end
	local ok, info = pcall(C_Container.GetContainerItemInfo, bag, slot)
	if not ok or type(info) ~= "table" or IsSecret(info) then return false end
	return PlainTrue(info.isLocked)
end

local function KeepGrey(button)
	if button.BGR and PlainTrue(button.BGR.persistIconGrey) then return true end
	return SlotLocked(button)
end

local function Restore(button)
	local icon = button.icon
	if not icon or not icon.SetDesaturated or not icon.IsDesaturated then return end
	local ok, grey = pcall(icon.IsDesaturated, icon)
	if not ok or IsSecret(grey) or not grey then return end
	if KeepGrey(button) then return end
	icon.bagColorFixing = true
	icon:SetDesaturated(false)
	icon.bagColorFixing = nil
end

local function HookButton(button)
	if not button or button.bagColorHooked or not button.icon or not button.icon.SetDesaturated then return end
	button.bagColorHooked = true
	hooksecurefunc(button.icon, "SetDesaturated", function(icon, flag)
		if icon.bagColorFixing then return end
		local secret = IsSecret(flag)
		if not secret and flag ~= true then return end
		if KeepGrey(button) then return end
		icon.bagColorFixing = true
		icon:SetDesaturated(false)
		icon.bagColorFixing = nil
	end)
end

local function IsItemButton(frame)
	return frame and frame.icon and frame.SetItemDetails and (frame.BGR ~= nil or frame.BGRisLive or frame.bagColorHooked)
end

local function Walk(frame, depth)
	if not frame or depth > 8 or not frame.GetChildren then return end
	if IsItemButton(frame) then
		HookButton(frame)
		Restore(frame)
	end
	local kids = { frame:GetChildren() }
	for i = 1, #kids do
		Walk(kids[i], depth + 1)
	end
end

local function Scan()
	for i = 1, 4 do
		Walk(_G["Baganator_CategoryViewBackpackViewFrame" .. i], 0)
		Walk(_G["Baganator_SingleViewBackpackViewFrame" .. i], 0)
		Walk(_G["Baganator_CategoryViewBankViewFrame" .. i], 0)
		Walk(_G["Baganator_SingleViewBankViewFrame" .. i], 0)
	end
end

local watcher = CreateFrame("Frame")
local elapsed = 0
watcher:RegisterEvent("PLAYER_LOGIN")
watcher:RegisterEvent("BAG_UPDATE_DELAYED")
watcher:SetScript("OnEvent", function()
	Scan()
end)
watcher:SetScript("OnUpdate", function(_, dt)
	elapsed = elapsed + dt
	if elapsed < 0.2 then return end
	elapsed = 0
	Scan()
end)
