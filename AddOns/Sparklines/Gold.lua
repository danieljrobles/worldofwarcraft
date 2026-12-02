--[[
  Gold gained. Each tick adds this second's gold into a running sum.
  No ×60 / ×3600 rate — just the total stored so far, plus a peak.
]]

local COPPER = 10000
local last
local bucket = 0
local primed = false
local credit = 0
local seenAt, seenAmt = 0, 0
local total = 0 -- gold gained (gold units)
local peak = 0

local function Secret(v)
	return Sparklines and Sparklines.Secret and Sparklines.Secret(v)
end

local function FormatGold(amount)
	local n = tonumber(amount) or 0
	if n <= 0 then return "0" end
	if n >= 100 then return string.format("%.0fg", n) end
	if n >= 1 then return string.format("%.1fg", n) end
	if n >= 0.01 then return string.format("%.2fg", n) end
	local copper = math.floor(n * COPPER + 0.5)
	if copper >= 100 then return string.format("%.0fs", copper / 100) end
	return tostring(copper) .. "c"
end

local function AddCopper(copper)
	if type(copper) ~= "number" or copper <= 0 then return end
	bucket = bucket + copper
end

local function Purse()
	if type(GetMoney) ~= "function" then return nil end
	local ok, money = pcall(GetMoney)
	if not ok or Secret(money) or type(money) ~= "number" then return nil end
	return money
end

local function NotePurse()
	local money = Purse()
	if not money then return false end
	if not primed then
		last = money
		primed = true
		return false
	end
	local gained = money - (last or money)
	if gained > 0 then
		AddCopper(gained)
		last = money
		credit = 0
		seenAt, seenAmt = GetTime(), gained
		return true
	end
	if gained == 0 then
		credit = 0
		return false
	end
	local drop = -gained
	if credit > 0 and drop <= credit + 1 then
		return false
	end
	last = money
	credit = 0
	return false
end

local function CoinAmount(text)
	if Secret(text) or type(text) ~= "string" then return nil end
	text = text:gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", "")
	local totalCopper, found = 0, false
	local function take(pattern, mult)
		local n = text:match(pattern)
		if n then
			totalCopper = totalCopper + (tonumber(n) or 0) * mult
			found = true
		end
	end
	local function fromGlobal(name, mult)
		local fmt = _G[name]
		if type(fmt) ~= "string" then return end
		local pattern = fmt:gsub("([%(%)%.%+%-%*%?%[%]%^%$])", "%%%1")
		pattern = pattern:gsub("%%%%d", "(%%d+)")
		take(pattern, mult)
	end
	fromGlobal("GOLD_AMOUNT", COPPER)
	fromGlobal("SILVER_AMOUNT", 100)
	fromGlobal("COPPER_AMOUNT", 1)
	if not found then
		take("(%d+)%s*[Gg]old", COPPER)
		take("(%d+)%s*[Ss]ilver", 100)
		take("(%d+)%s*[Cc]opper", 1)
	end
	if found and totalCopper > 0 then return totalCopper end
	return nil
end

local function NoteChat(msg)
	local copper = CoinAmount(msg)
	if not copper then return end
	if seenAmt > 0 and math.abs(seenAmt - copper) < 1 and (GetTime() - seenAt) < 2 then
		seenAmt = 0
		return
	end
	local before = last
	if NotePurse() and type(before) == "number" and type(last) == "number" then
		local purseGain = last - before
		if purseGain > 0 and math.abs(purseGain - copper) < 1 then return end
		if purseGain >= copper then return end
	end
	AddCopper(copper)
	credit = credit + copper
	if type(last) == "number" then last = last + copper end
end

local watch = CreateFrame("Frame")
watch:SetScript("OnEvent", function(_, event, msg)
	if event == "PLAYER_MONEY" then
		NotePurse()
		return
	end
	NoteChat(msg)
end)
pcall(watch.RegisterEvent, watch, "PLAYER_MONEY")
pcall(watch.RegisterEvent, watch, "CHAT_MSG_MONEY")

local def = {
	id = "gold",
	label = "Gold",
	r = 0.95,
	g = 0.78,
	b = 0.28,
	Format = FormatGold,
	Style = "line",
	Span = 1,
	peak = 0,
	Poll = function()
		NotePurse()
		local gold = (bucket or 0) / COPPER
		bucket = 0
		if gold > 0 then
			total = total + gold
			if total > peak then peak = total end
			def.peak = peak
		end
		return total
	end,
}

Sparklines.Register(def)
