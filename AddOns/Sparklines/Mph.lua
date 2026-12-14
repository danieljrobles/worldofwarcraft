--[[
  Speed sparkline. Each second is how far you actually moved, in miles per hour.
  A mile is 1760 yards. Standing still, including sitting, is 0.
]]

local YARDS_PER_MILE = 1760
local SECONDS_PER_HOUR = 3600

local lastX, lastY, lastT

local function FormatMph(amount)
	local n = tonumber(amount) or 0
	if n <= 0 then return "0" end
	return string.format("%.1f", n)
end

local function MapPoint()
	if not (C_Map and C_Map.GetBestMapForUnit and C_Map.GetPlayerMapPosition and C_Map.GetWorldPosFromMapPos and CreateVector2D) then
		return nil
	end
	local okM, mapID = pcall(C_Map.GetBestMapForUnit, "player")
	if not okM or not mapID then return nil end
	local okP, pos, y2 = pcall(C_Map.GetPlayerMapPosition, mapID, "player")
	if not okP or pos == nil then return nil end
	local nx, ny
	if type(pos) == "number" and type(y2) == "number" then
		nx, ny = pos, y2
	elseif type(pos) == "table" then
		if pos.GetXY then
			nx, ny = pos:GetXY()
		else
			nx, ny = pos.x, pos.y
		end
	end
	if type(nx) ~= "number" or type(ny) ~= "number" then return nil end
	if nx <= 0 and ny <= 0 then return nil end
	local okW, _, world = pcall(C_Map.GetWorldPosFromMapPos, mapID, CreateVector2D(nx, ny))
	if not okW or type(world) ~= "table" then return nil end
	local wx, wy
	if world.GetXY then
		wx, wy = world:GetXY()
	else
		wx, wy = world.x, world.y
	end
	if type(wx) ~= "number" or type(wy) ~= "number" then return nil end
	return wx, wy
end

local function MilesPerHour()
	local x, y = MapPoint()
	local now = (GetTime and GetTime()) or 0
	if not x then
		lastX, lastY, lastT = nil, nil, nil
		return 0
	end
	local px, py, pt = lastX, lastY, lastT
	lastX, lastY, lastT = x, y, now
	if not px or not pt or now <= pt then return 0 end
	local dt = now - pt
	if dt <= 0 or dt > 3 then return 0 end
	local dx, dy = x - px, y - py
	local yards = math.sqrt(dx * dx + dy * dy)
	local yps = yards / dt
	-- A loading screen or hearth is not travel.
	if yps > 80 or yps < 0.2 then return 0 end
	return yps * SECONDS_PER_HOUR / YARDS_PER_MILE
end

Sparklines.Register({
	id = "mph",
	label = "MPH",
	r = 0.72,
	g = 0.62,
	b = 0.95,
	Format = FormatMph,
	Style = "bars",
	Instant = true,
	Poll = function()
		return MilesPerHour()
	end,
})
