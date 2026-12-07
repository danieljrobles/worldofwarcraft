--[[
  XP sparkline. Same idea as DPS/Taken: one bar per second = XP gained
  that second. Readout is instant + window average. No hourly rate, no sum.
]]

local lastXP
local lastLevel
local bucket = 0
local primed = false

local function Secret(v)
	return Sparklines and Sparklines.Secret and Sparklines.Secret(v)
end

local function FormatXp(amount)
	local n = tonumber(amount) or 0
	if n <= 0 then return "0" end
	if n >= 1000000 then
		return string.format("%.1fM", n / 1000000)
	end
	if n >= 10000 then
		return string.format("%.1fk", n / 1000)
	end
	if n >= 1000 then
		return string.format("%.2fk", n / 1000)
	end
	return string.format("%.0f", n)
end

local function ReadXP()
	if type(UnitXP) ~= "function" then return nil, nil end
	local ok, xp = pcall(UnitXP, "player")
	if not ok or Secret(xp) or type(xp) ~= "number" then return nil, nil end
	local level
	if type(UnitLevel) == "function" then
		local okL, lv = pcall(UnitLevel, "player")
		if okL and not Secret(lv) and type(lv) == "number" then
			level = lv
		end
	end
	return xp, level
end

local function NoteXP()
	local xp, level = ReadXP()
	if not xp then return end
	if not primed then
		lastXP = xp
		lastLevel = level
		primed = true
		return
	end
	if level and lastLevel and level > lastLevel then
		lastXP = xp
		lastLevel = level
		return
	end
	local gained = xp - (lastXP or xp)
	if gained > 0 then
		bucket = bucket + gained
	end
	lastXP = xp
	if level then lastLevel = level end
end

local watch = CreateFrame("Frame")
watch:SetScript("OnEvent", function(_, event)
	if event == "PLAYER_LEVEL_UP" then
		primed = false
		lastXP = nil
		bucket = 0
		return
	end
	NoteXP()
end)
pcall(watch.RegisterEvent, watch, "PLAYER_XP_UPDATE")
pcall(watch.RegisterEvent, watch, "PLAYER_LEVEL_UP")
pcall(watch.RegisterEvent, watch, "PLAYER_ENTERING_WORLD")

Sparklines.Register({
	id = "xp",
	label = "XP",
	r = 0.55,
	g = 0.82,
	b = 1.00,
	Format = FormatXp,
	Style = "bars",
	Poll = function()
		NoteXP()
		local xp = bucket or 0
		bucket = 0
		return xp
	end,
})
