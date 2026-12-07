--[[
  Level-range outlines on the world map.
  Continents: each zone's land shape, labeled with its level range.
  Zones: pockets of similar mob levels, traced around the mobs rather than a box.
  Color is versus you: grey trivial, green easy, yellow your range, orange and red above you.
]]

QuestRouteMapLevels = QuestRouteMapLevels or {}

local MAP_WORLD = 1
local MAP_CONTINENT = 2
local MAP_ZONE = 3

-- Used when the client has no suggested range for a classic zone.
local FALLBACK = {
	[1411] = { 1, 10 }, -- Durotar
	[1412] = { 1, 10 }, -- Mulgore
	[1413] = { 10, 25 }, -- The Barrens
	[1416] = { 30, 40 }, -- Alterac Mountains
	[1417] = { 30, 40 }, -- Arathi Highlands
	[1418] = { 35, 45 }, -- Badlands
	[1419] = { 45, 55 }, -- Blasted Lands
	[1420] = { 1, 10 }, -- Tirisfal Glades
	[1421] = { 10, 20 }, -- Silverpine Forest
	[1422] = { 51, 58 }, -- Western Plaguelands
	[1423] = { 53, 60 }, -- Eastern Plaguelands
	[1424] = { 20, 30 }, -- Hillsbrad Foothills
	[1425] = { 40, 50 }, -- The Hinterlands
	[1426] = { 1, 10 }, -- Dun Morogh
	[1427] = { 45, 50 }, -- Searing Gorge
	[1428] = { 50, 58 }, -- Burning Steppes
	[1429] = { 1, 10 }, -- Elwynn Forest
	[1430] = { 55, 60 }, -- Deadwind Pass
	[1431] = { 18, 30 }, -- Duskwood
	[1432] = { 10, 20 }, -- Loch Modan
	[1433] = { 15, 25 }, -- Redridge Mountains
	[1434] = { 30, 45 }, -- Stranglethorn Vale
	[1435] = { 35, 45 }, -- Swamp of Sorrows
	[1436] = { 10, 20 }, -- Westfall
	[1437] = { 20, 30 }, -- Wetlands
	[1438] = { 1, 10 }, -- Teldrassil
	[1439] = { 10, 20 }, -- Darkshore
	[1440] = { 18, 30 }, -- Ashenvale
	[1441] = { 25, 35 }, -- Thousand Needles
	[1442] = { 15, 27 }, -- Stonetalon Mountains
	[1443] = { 30, 40 }, -- Desolace
	[1444] = { 40, 50 }, -- Feralas
	[1445] = { 35, 45 }, -- Dustwallow Marsh
	[1446] = { 40, 50 }, -- Tanaris
	[1447] = { 45, 55 }, -- Azshara
	[1448] = { 48, 55 }, -- Felwood
	[1449] = { 48, 55 }, -- Un'Goro Crater
	[1450] = { 55, 60 }, -- Moonglade
	[1451] = { 55, 60 }, -- Silithus
	[1452] = { 53, 60 }, -- Winterspring
}

local GRID = 48 -- finer grid so pockets follow spawn clusters (was 24; looked blocky/shifted)
local BAND = 4 -- mob levels grouped 1-4, 5-8, ...
local SAMPLE = 64 -- continent hit-test resolution; the zone shape, not its bounding box
local CELL_MIN = 3 -- need this many mob samples in a cell before it counts
local COMP_MIN = 4 -- drop tiny components (noise)

local lines, labels, fills = {}, {}, {}
local usedLines, usedLabels, usedFills = 0, 0, 0
local bandCache = {} -- [uiMapID] = { points = { {x,y,level} } }
local shapeCache = {} -- [continent uiMapID] = { [zoneID] = { {ix,iy}, ... } } or false
local shapeJobs = {}
local scanning = {}
local areaToMap = {}
local zoneDB
local lastSig
local watch
local acc = 0

local function Enabled()
	return type(QuestRouteDB) == "table" and QuestRouteDB.mapLevels == true
end

local function Canvas()
	if not WorldMapFrame then return nil end
	-- Prefer the scroll child Blizzard pins use (same 0–1 space as Questie / TomTom).
	if WorldMapFrame.ScrollContainer and WorldMapFrame.ScrollContainer.GetCanvas then
		local c = WorldMapFrame.ScrollContainer:GetCanvas()
		if c then return c end
	end
	if WorldMapFrame.GetCanvas then
		return WorldMapFrame:GetCanvas()
	end
	return nil
end

--- Pixel size for 0–1 map coords. Prefer canvas API width when it differs from GetWidth.
local function CanvasWH(canvas)
	if not canvas then return nil end
	local w, h = canvas:GetWidth(), canvas:GetHeight()
	if WorldMapFrame and WorldMapFrame.ScrollContainer then
		local sc = WorldMapFrame.ScrollContainer
		if sc.GetCanvasScale and canvas.GetWidth then
			-- Layout size is what SetPoint on the canvas expects for pin math.
			w = canvas:GetWidth()
			h = canvas:GetHeight()
		end
	end
	if not w or w < 10 or not h or h < 10 then return nil end
	return w, h
end

local function PlayerLevel()
	local level = UnitLevel and UnitLevel("player")
	if type(level) ~= "number" or level < 1 then return 1 end
	return level
end

local function GreenRange()
	if type(GetQuestGreenRange) == "function" then
		local ok, n = pcall(GetQuestGreenRange)
		if ok and type(n) == "number" and n > 0 then return n end
	end
	return 8
end

--- Same thresholds as the quest log: red +5, orange +3, yellow -2..+2, then green, then grey.
local function DifficultyColor(level, playerLevel)
	local diff = level - playerLevel
	if diff >= 5 then return 1, 0.10, 0.10 end
	if diff >= 3 then return 1, 0.50, 0.25 end
	if diff >= -2 then return 1, 0.92, 0.15 end
	if -diff <= GreenRange() then return 0.25, 0.80, 0.30 end
	return 0.62, 0.62, 0.62
end

local function RangeColor(minL, maxL, playerLevel)
	if playerLevel < minL then
		return DifficultyColor(minL, playerLevel)
	end
	if playerLevel > maxL then
		return DifficultyColor(maxL - 2, playerLevel)
	end
	return 1, 0.92, 0.15
end

local function LevelsFor(mapID)
	if C_Map and C_Map.GetMapLevels then
		local ok, minL, maxL = pcall(C_Map.GetMapLevels, mapID)
		if ok and type(minL) == "number" and type(maxL) == "number" then
			minL, maxL = math.floor(minL), math.floor(maxL)
			if minL > 0 and maxL >= minL and maxL < 80 and not (minL <= 1 and maxL >= 60) then
				return minL, maxL
			end
		end
	end
	local fb = FALLBACK[mapID]
	if fb then return fb[1], fb[2] end
end

local function RangeText(minL, maxL)
	if minL == maxL then return tostring(minL) end
	return string.format("%d-%d", minL, maxL)
end

local function HideAll()
	for i = 1, #lines do lines[i]:Hide() end
	for i = 1, #labels do labels[i]:Hide() end
	for i = 1, #fills do fills[i]:Hide() end
	usedLines, usedLabels, usedFills = 0, 0, 0
end

local function ResetPools()
	usedLines, usedLabels, usedFills = 0, 0, 0
end

local function HideUnused()
	for i = usedLines + 1, #lines do lines[i]:Hide() end
	for i = usedLabels + 1, #labels do labels[i]:Hide() end
	for i = usedFills + 1, #fills do fills[i]:Hide() end
end

local function AddLine(canvas, x1, y1, x2, y2, r, g, b, width)
	local cw, ch = CanvasWH(canvas)
	if not cw then return end
	local px1, py1 = x1 * cw, -y1 * ch
	local px2, py2 = x2 * cw, -y2 * ch
	local dx, dy = px2 - px1, py2 - py1
	local len = math.sqrt(dx * dx + dy * dy)
	if len < 2 then return end
	usedLines = usedLines + 1
	local tex = lines[usedLines]
	if not tex then
		tex = canvas:CreateTexture(nil, "OVERLAY", nil, 2)
		lines[usedLines] = tex
	elseif tex:GetParent() ~= canvas then
		tex:SetParent(canvas)
	end
	if tex.SetColorTexture then
		tex:SetColorTexture(r, g, b, 0.95)
	else
		tex:SetTexture("Interface\\Buttons\\WHITE8X8")
		tex:SetVertexColor(r, g, b, 0.95)
	end
	tex:ClearAllPoints()
	tex:SetSize(len, width or 3)
	tex:SetPoint("CENTER", canvas, "TOPLEFT", (px1 + px2) / 2, (py1 + py2) / 2)
	if tex.SetRotation then
		tex:SetRotation(math.atan2(dy, dx))
	end
	tex:Show()
end

local function AddLabel(canvas, x, y, text, r, g, b, size)
	local cw, ch = CanvasWH(canvas)
	if not cw then return end
	usedLabels = usedLabels + 1
	local frame = labels[usedLabels]
	if not frame then
		frame = CreateFrame("Frame", nil, canvas)
		frame:SetSize(140, 20)
		frame:EnableMouse(false)
		if frame.SetMouseClickEnabled then frame:SetMouseClickEnabled(false) end
		frame.text = frame:CreateFontString(nil, "OVERLAY")
		labels[usedLabels] = frame
	elseif frame:GetParent() ~= canvas then
		frame:SetParent(canvas)
	end
	local fs = frame.text
	local fontOk = pcall(fs.SetFont, fs, "Fonts\\FRIZQT__.TTF", size or 13, "OUTLINE")
	if not fontOk then
		fs:SetFontObject(GameFontHighlight)
	end
	fs:ClearAllPoints()
	fs:SetPoint("CENTER")
	fs:SetText(text)
	fs:SetTextColor(r, g, b)
	frame:ClearAllPoints()
	frame:SetPoint("CENTER", canvas, "TOPLEFT", x * cw, -y * ch)
	frame:Show()
end

local function MapRect(childID, parentID)
	if not C_Map or not C_Map.GetMapRectOnMap then return nil end
	local ok, minX, maxX, minY, maxY = pcall(C_Map.GetMapRectOnMap, childID, parentID)
	if not ok or type(minX) ~= "number" or type(maxX) ~= "number" or type(minY) ~= "number" or type(maxY) ~= "number" then
		return nil
	end
	if maxX - minX < 0.012 or maxY - minY < 0.012 then return nil end
	local area = (maxX - minX) * (maxY - minY)
	if area > 0.72 then return nil end
	return minX, maxX, minY, maxY
end

--- One horizontal strip of a zone or mob pocket. No inset, so neighboring strips meet.
local function AddSpan(canvas, minX, maxX, minY, maxY, r, g, b, alpha)
	local cw, ch = CanvasWH(canvas)
	if not cw then return end
	local w, h = (maxX - minX) * cw, (maxY - minY) * ch
	if w < 1 or h < 1 then return end
	usedFills = usedFills + 1
	local tex = fills[usedFills]
	if not tex then
		tex = canvas:CreateTexture(nil, "ARTWORK", nil, 1)
		fills[usedFills] = tex
	elseif tex:GetParent() ~= canvas then
		tex:SetParent(canvas)
	end
	tex:SetTexCoord(0, 1, 0, 1)
	tex:SetBlendMode("BLEND")
	tex:SetAlpha(1)
	alpha = alpha or 0.30
	if tex.SetColorTexture then
		tex:SetColorTexture(r, g, b, alpha)
	else
		tex:SetTexture("Interface\\Buttons\\WHITE8X8")
		tex:SetVertexColor(r, g, b, alpha)
	end
	tex:ClearAllPoints()
	tex:SetSize(w, h)
	tex:SetPoint("TOPLEFT", canvas, "TOPLEFT", minX * cw, -minY * ch)
	tex:Show()
end

--- Fill and trace the cells that actually belong to one area.
local function DrawMask(canvas, cells, n, r, g, b, alpha)
	if not cells or #cells == 0 then return nil end
	local occ = {}
	local minX, minY, maxX, maxY = n, n, 1, 1
	local sx, sy = 0, 0
	for i = 1, #cells do
		local ix, iy = cells[i][1], cells[i][2]
		occ[ix * 256 + iy] = true
		if ix < minX then minX = ix end
		if iy < minY then minY = iy end
		if ix > maxX then maxX = ix end
		if iy > maxY then maxY = iy end
		sx, sy = sx + ix, sy + iy
	end
	local function has(ix, iy)
		return occ[ix * 256 + iy]
	end
	for iy = minY, maxY do
		local ix = minX
		while ix <= maxX do
			if has(ix, iy) then
				local x0 = ix
				while ix <= maxX and has(ix, iy) do ix = ix + 1 end
				AddSpan(canvas, (x0 - 1) / n, (ix - 1) / n, (iy - 1) / n, iy / n, r, g, b, alpha)
			else
				ix = ix + 1
			end
		end
	end
	-- Marching squares: straight borders stay straight, corners become diagonals
	-- instead of a staircase. Colinear pieces are joined into one stroke.
	local buckets = { h = {}, v = {}, a = {}, b = {} }
	local function quant(v)
		return math.floor(v * n * 2 + 0.5)
	end
	local function push(bucket, k, constant, lo, hi)
		local row = bucket[k]
		if not row then
			row = { c = constant, spans = {} }
			bucket[k] = row
		end
		row.spans[#row.spans + 1] = { lo, hi }
	end
	local function edge(x1, y1, x2, y2)
		local dx, dy = x2 - x1, y2 - y1
		if math.abs(dy) < 1e-5 then
			if x1 > x2 then x1, x2 = x2, x1 end
			push(buckets.h, quant(y1), y1, x1, x2)
		elseif math.abs(dx) < 1e-5 then
			if y1 > y2 then y1, y2 = y2, y1 end
			push(buckets.v, quant(x1), x1, y1, y2)
		elseif dx * dy > 0 then
			if x1 > x2 then x1, x2 = x2, x1 end
			push(buckets.a, quant(y1 - x1), y1 - x1, x1, x2)
		else
			if x1 > x2 then x1, x2 = x2, x1 end
			push(buckets.b, quant(y1 + x1), y1 + x1, x1, x2)
		end
	end
	for iy = minY - 1, maxY do
		for ix = minX - 1, maxX do
			local nw = has(ix, iy) and 1 or 0
			local ne = has(ix + 1, iy) and 2 or 0
			local sw = has(ix, iy + 1) and 4 or 0
			local se = has(ix + 1, iy + 1) and 8 or 0
			local mask = nw + ne + sw + se
			if mask ~= 0 and mask ~= 15 then
				local upx, upy = ix / n, (iy - 0.5) / n
				local rtx, rty = (ix + 0.5) / n, iy / n
				local dnx, dny = ix / n, (iy + 0.5) / n
				local lfx, lfy = (ix - 0.5) / n, iy / n
				if mask == 1 or mask == 14 then
					edge(lfx, lfy, upx, upy)
				elseif mask == 2 or mask == 13 then
					edge(upx, upy, rtx, rty)
				elseif mask == 4 or mask == 11 then
					edge(lfx, lfy, dnx, dny)
				elseif mask == 8 or mask == 7 then
					edge(rtx, rty, dnx, dny)
				elseif mask == 3 or mask == 12 then
					edge(lfx, lfy, rtx, rty)
				elseif mask == 5 or mask == 10 then
					edge(upx, upy, dnx, dny)
				elseif mask == 6 then
					edge(upx, upy, rtx, rty)
					edge(lfx, lfy, dnx, dny)
				elseif mask == 9 then
					edge(lfx, lfy, upx, upy)
					edge(rtx, rty, dnx, dny)
				end
			end
		end
	end
	local function stroke(bucket, kind)
		for _, row in pairs(bucket) do
			local spans = row.spans
			table.sort(spans, function(p, s) return p[1] < s[1] end)
			local i = 1
			while i <= #spans do
				local lo, hi = spans[i][1], spans[i][2]
				local j = i + 1
				while j <= #spans and spans[j][1] <= hi + (0.6 / n) do
					if spans[j][2] > hi then hi = spans[j][2] end
					j = j + 1
				end
				if kind == "h" then
					AddLine(canvas, lo, row.c, hi, row.c, r, g, b, 2)
				elseif kind == "v" then
					AddLine(canvas, row.c, lo, row.c, hi, r, g, b, 2)
				elseif kind == "a" then
					AddLine(canvas, lo, lo + row.c, hi, hi + row.c, r, g, b, 2)
				else
					AddLine(canvas, lo, row.c - lo, hi, row.c - hi, r, g, b, 2)
				end
				i = j
			end
		end
	end
	stroke(buckets.h, "h")
	stroke(buckets.v, "v")
	stroke(buckets.a, "a")
	stroke(buckets.b, "b")
	local count = #cells
	return (sx / count - 0.5) / n, (sy / count - 0.5) / n
end

local function ZoneType()
	if Enum and Enum.UIMapType and Enum.UIMapType.Zone then
		return Enum.UIMapType.Zone
	end
	return MAP_ZONE
end

local function IsBroad(mapType)
	if mapType == MAP_WORLD or mapType == MAP_CONTINENT then return true end
	if Enum and Enum.UIMapType then
		if mapType == Enum.UIMapType.World or mapType == Enum.UIMapType.Continent then return true end
	end
	return false
end

local function KnownZones(mapID)
	local known = {}
	if not C_Map.GetMapChildrenInfo then return known end
	local ok, children = pcall(C_Map.GetMapChildrenInfo, mapID, ZoneType(), true)
	if not ok or type(children) ~= "table" then return known end
	for i = 1, #children do
		local child = children[i]
		local id = child and (child.mapID or child.mapId)
		local childType = child and child.mapType
		if id and id ~= mapID and LevelsFor(id) and (childType == nil or childType == ZoneType() or childType == MAP_ZONE) then
			known[id] = true
		end
	end
	return known
end

--- The zone under a continent point, walking up from a cave or dungeon to the zone we have levels for.
local function ZoneAt(parentMap, x, y, known)
	if not C_Map.GetMapInfoAtPosition then return nil end
	local ok, info = pcall(C_Map.GetMapInfoAtPosition, parentMap, x, y)
	if not ok or type(info) ~= "table" then return nil end
	local id = info.mapID
	local guard = 0
	while type(id) == "number" and id ~= parentMap and guard < 6 do
		if known[id] then return id end
		if not C_Map.GetMapInfo then return nil end
		local okInfo, parentInfo = pcall(C_Map.GetMapInfo, id)
		if not okInfo or type(parentInfo) ~= "table" then return nil end
		id = parentInfo.parentMapID
		guard = guard + 1
	end
end

local function DrawZonesFromCells(canvas, zones, n)
	local player = PlayerLevel()
	local drew = false
	for id, cells in pairs(zones) do
		local minL, maxL = LevelsFor(id)
		if minL and cells and #cells > 0 then
			local r, g, b = RangeColor(minL, maxL, player)
			local cx, cy = DrawMask(canvas, cells, n, r, g, b, 0.30)
			if cx then
				AddLabel(canvas, cx, cy, RangeText(minL, maxL), r, g, b, 13)
				drew = true
			end
		end
	end
	return drew
end

local function DrawChildRects(mapID, canvas)
	if not C_Map.GetMapChildrenInfo then return false end
	local ok, children = pcall(C_Map.GetMapChildrenInfo, mapID, ZoneType(), true)
	if not ok or type(children) ~= "table" then return false end
	local player = PlayerLevel()
	local drew = false
	for i = 1, #children do
		local child = children[i]
		local childID = child and (child.mapID or child.mapId)
		local childType = child and child.mapType
		if childID and childID ~= mapID and (childType == nil or childType == ZoneType() or childType == MAP_ZONE) then
			local minX, maxX, minY, maxY = MapRect(childID, mapID)
			local minL, maxL = LevelsFor(childID)
			if minX and minL then
				local r, g, b = RangeColor(minL, maxL, player)
				AddSpan(canvas, minX, maxX, minY, maxY, r, g, b, 0.30)
				AddLabel(canvas, (minX + maxX) / 2, (minY + maxY) / 2, RangeText(minL, maxL), r, g, b, 13)
				drew = true
			end
		end
	end
	return drew
end

local function StepShapes(mapID)
	local job = shapeJobs[mapID]
	if not job then return end
	local n = job.n
	local budget = 480
	while budget > 0 and job.iy <= n do
		local zone = ZoneAt(mapID, (job.ix - 0.5) / n, (job.iy - 0.5) / n, job.known)
		if zone then
			local list = job.zones[zone]
			if not list then
				list = {}
				job.zones[zone] = list
			end
			list[#list + 1] = { job.ix, job.iy }
		end
		job.ix = job.ix + 1
		if job.ix > n then
			job.ix = 1
			job.iy = job.iy + 1
		end
		budget = budget - 1
	end
	if job.iy > n then
		local any = false
		for _, cells in pairs(job.zones) do
			if #cells > 0 then
				any = true
				break
			end
		end
		shapeCache[mapID] = any and job.zones or false
		shapeJobs[mapID] = nil
	end
	lastSig = nil
	if C_Timer and C_Timer.After then
		C_Timer.After(0, QuestRouteMapLevels.Pump)
	end
end

local function StartShapes(mapID)
	if shapeCache[mapID] ~= nil or shapeJobs[mapID] then return end
	local known = KnownZones(mapID)
	local any = false
	for _ in pairs(known) do
		any = true
		break
	end
	if not any or not C_Map.GetMapInfoAtPosition then
		shapeCache[mapID] = false
		return
	end
	shapeJobs[mapID] = { ix = 1, iy = 1, n = SAMPLE, known = known, zones = {} }
end

local function DrawChildren(mapID, canvas)
	if shapeCache[mapID] == false then
		return DrawChildRects(mapID, canvas)
	end
	if shapeCache[mapID] then
		return DrawZonesFromCells(canvas, shapeCache[mapID], SAMPLE)
	end
	if not shapeJobs[mapID] then
		StartShapes(mapID)
		if shapeCache[mapID] == false then
			return DrawChildRects(mapID, canvas)
		end
	end
	if shapeJobs[mapID] then
		StepShapes(mapID)
	end
	if shapeCache[mapID] == false then
		return DrawChildRects(mapID, canvas)
	end
	if shapeCache[mapID] then
		return DrawZonesFromCells(canvas, shapeCache[mapID], SAMPLE)
	end
	if shapeJobs[mapID] then
		return DrawZonesFromCells(canvas, shapeJobs[mapID].zones, SAMPLE)
	end
	return false
end

local function ZoneModule()
	if zoneDB ~= nil then return zoneDB or nil end
	if not QuestieLoader or not QuestieLoader.ImportModule then
		return nil
	end
	local ok, mod = pcall(function() return QuestieLoader:ImportModule("ZoneDB") end)
	if ok and type(mod) == "table" then
		zoneDB = mod
		return mod
	end
	return nil
end

local function UiMapForArea(areaId)
	areaId = tonumber(areaId)
	if not areaId then return nil end
	if areaToMap[areaId] ~= nil then
		return areaToMap[areaId] or nil
	end
	local mod = ZoneModule()
	local mapped
	if mod and mod.GetUiMapIdByAreaId then
		local ok, id = pcall(function() return mod:GetUiMapIdByAreaId(areaId) end)
		if ok and type(id) == "number" and id > 0 then mapped = id end
	end
	-- Forever: spawn keys are sometimes already uiMapIds
	if not mapped and C_Map and C_Map.GetMapInfo then
		local ok, info = pcall(C_Map.GetMapInfo, areaId)
		if ok and type(info) == "table" then mapped = areaId end
	end
	areaToMap[areaId] = mapped or false
	return mapped
end

--- Project a spawn (areaId + 0–1 xy) onto the map we're viewing. Subzone → parent via HBD.
local function SpawnOnMap(areaId, x, y, mapID)
	areaId = tonumber(areaId)
	if not areaId or not x or not y or not mapID then return nil end
	if x > 1.5 or y > 1.5 then
		x, y = x / 100, y / 100
	end
	if x <= 0.001 or x >= 0.999 or y <= 0.001 or y >= 0.999 then return nil end

	local mapped = UiMapForArea(areaId)
	if not mapped then return nil end
	if mapped == mapID then
		return x, y
	end

	local HBD = QuestRouteFlight and QuestRouteFlight.GetHBD and QuestRouteFlight.GetHBD()
	if not HBD then return nil end
	local wx, wy, instance = HBD:GetWorldCoordinatesFromZone(x, y, mapped)
	if not wx or not wy then return nil end
	local mx, my
	if HBD.GetZoneCoordinatesFromWorld then
		mx, my = HBD:GetZoneCoordinatesFromWorld(wx, wy, instance, mapID)
	elseif HBD.GetZoneCoordinatesFromWorldInstance then
		mx, my = HBD:GetZoneCoordinatesFromWorldInstance(wx, wy, instance, mapID)
	end
	if type(mx) == "number" and type(my) == "number"
		and mx > 0.001 and mx < 0.999 and my > 0.001 and my < 0.999 then
		return mx, my
	end
	return nil
end

local function DrawHullComponent(canvas, cells, minL, maxL, player)
	local r, g, b = RangeColor(minL, maxL, player)
	local cx, cy = DrawMask(canvas, cells, GRID, r, g, b, 0.18)
	if cx then
		AddLabel(canvas, cx, cy, RangeText(minL, maxL), r, g, b, 12)
	end
end

local function DrawBands(canvas, points)
	local levels = {}
	local band = {}
	for i = 1, #points do
		local p = points[i]
		local ix = math.min(GRID, math.max(1, math.floor(p.x * GRID) + 1))
		local iy = math.min(GRID, math.max(1, math.floor(p.y * GRID) + 1))
		levels[ix] = levels[ix] or {}
		local list = levels[ix][iy]
		if not list then
			list = {}
			levels[ix][iy] = list
		end
		list[#list + 1] = p.level
	end
	for ix = 1, GRID do
		for iy = 1, GRID do
			local list = levels[ix] and levels[ix][iy]
			if list and #list >= CELL_MIN then
				table.sort(list)
				local med = list[math.ceil(#list / 2)]
				local lo, hi = med, med
				for n = 1, #list do
					local lv = list[n]
					if math.abs(lv - med) <= 3 then
						if lv < lo then lo = lv end
						if lv > hi then hi = lv end
					end
				end
				band[ix] = band[ix] or {}
				band[ix][iy] = math.floor((med - 1) / BAND)
				levels[ix][iy] = { lo = lo, hi = hi }
			end
		end
	end

	-- Erode lonely cells so thin bridges don't drag pockets off-center
	local eroded = {}
	for ix = 1, GRID do
		for iy = 1, GRID do
			if band[ix] and band[ix][iy] ~= nil then
				local n = 0
				if band[ix - 1] and band[ix - 1][iy] ~= nil then n = n + 1 end
				if band[ix + 1] and band[ix + 1][iy] ~= nil then n = n + 1 end
				if band[ix][iy - 1] ~= nil then n = n + 1 end
				if band[ix][iy + 1] ~= nil then n = n + 1 end
				if n >= 1 then
					eroded[ix] = eroded[ix] or {}
					eroded[ix][iy] = band[ix][iy]
				end
			end
		end
	end
	band = eroded

	local seen = {}
	local components = {}
	local function seenKey(ix, iy) return ix * 256 + iy end
	for ix = 1, GRID do
		for iy = 1, GRID do
			local b = band[ix] and band[ix][iy]
			-- Band 0 is levels 1-4. Zero is a real bucket, so test nil rather than truth.
			if b ~= nil and not seen[seenKey(ix, iy)] then
				local stack = { { ix, iy } }
				seen[seenKey(ix, iy)] = true
				local cells = {}
				local lo, hi = 999, 0
				while #stack > 0 do
					local c = stack[#stack]
					stack[#stack] = nil
					cells[#cells + 1] = c
					local span = levels[c[1]] and levels[c[1]][c[2]]
					if span then
						if span.lo < lo then lo = span.lo end
						if span.hi > hi then hi = span.hi end
					end
					local neighbors = { { 1, 0 }, { -1, 0 }, { 0, 1 }, { 0, -1 } }
					for n = 1, 4 do
						local nx, ny = c[1] + neighbors[n][1], c[2] + neighbors[n][2]
						if nx >= 1 and nx <= GRID and ny >= 1 and ny <= GRID then
							local nb = band[nx] and band[nx][ny]
							if nb == b and not seen[seenKey(nx, ny)] then
								seen[seenKey(nx, ny)] = true
								stack[#stack + 1] = { nx, ny }
							end
						end
					end
				end
				if #cells >= COMP_MIN and hi >= lo then
					components[#components + 1] = { cells = cells, min = lo, max = hi }
				end
			end
		end
	end

	table.sort(components, function(a, b) return #a.cells > #b.cells end)
	local player = PlayerLevel()
	local limit = math.min(#components, 12)
	for i = 1, limit do
		local c = components[i]
		DrawHullComponent(canvas, c.cells, c.min, c.max, player)
	end
	return limit > 0
end

local function DrawCaption(canvas, mapID)
	local minL, maxL = LevelsFor(mapID)
	if not minL then return false end
	local r, g, b = RangeColor(minL, maxL, PlayerLevel())
	AddLabel(canvas, 0.5, 0.06, RangeText(minL, maxL), r, g, b, 16)
	AddLine(canvas, 0.44, 0.09, 0.56, 0.09, r, g, b)
	return true
end

local function StartScan(mapID)
	local Npc = _G.NpcDB
	if not Npc or not Npc.GetAllIds or not Npc.Get then return end
	if not ZoneModule() then return end
	if scanning[mapID] then return end
	scanning[mapID] = true
	local ids = Npc.GetAllIds()
	local index = 1
	local points = {}
	local function finish(stored)
		scanning[mapID] = nil
		bandCache[mapID] = { points = stored or points }
		lastSig = nil
		if QuestRouteMapLevels.Pump then QuestRouteMapLevels.Pump() end
	end
	local function step()
		if not scanning[mapID] then return end
		local ok, err = pcall(function()
			local last = math.min(index + 140, #ids)
			for n = index, last do
				local id = ids[n]
				local friendly = Npc.Get(id, "friendlyToFaction")
				local minL = tonumber(Npc.Get(id, "minLevel"))
				local maxL = tonumber(Npc.Get(id, "maxLevel")) or minL
				local rank = tonumber(Npc.Get(id, "rank")) or 0
				if type(friendly) ~= "string" and minL and minL >= 1 and minL <= 63 and maxL and maxL >= 2 and rank < 3 then
					local zoneID = Npc.Get(id, "zoneID")
					-- Keep NPCs whose home zone is this map, or unknown (Forever keys vary).
					local home = type(zoneID) == "number" and UiMapForArea(zoneID) or nil
					if home == nil or home == mapID then
						local spawns = Npc.Get(id, "spawns")
						if type(spawns) == "table" then
							local level = math.floor((minL + maxL) / 2 + 0.5)
							for areaId, list in pairs(spawns) do
								if type(list) == "table" then
									for s = 1, #list do
										local pt = list[s]
										if type(pt) == "table" then
											local x, y = tonumber(pt[1]), tonumber(pt[2])
											if x and y and #points < 5000 then
												-- Remap subzone / mismatched area keys onto the viewed uiMap.
												local mx, my = SpawnOnMap(areaId, x, y, mapID)
												if mx and my then
													points[#points + 1] = { x = mx, y = my, level = level }
												end
											end
										end
									end
								end
							end
						end
					end
				end
			end
			index = last + 1
		end)
		if not ok then
			scanning[mapID] = nil
			bandCache[mapID] = { points = {} }
			return
		end
		if index <= #ids then
			if C_Timer and C_Timer.After then
				C_Timer.After(0, step)
			else
				finish(points)
			end
		else
			finish(points)
		end
	end
	step()
end

local function DrawZone(mapID, canvas)
	local cached = bandCache[mapID]
	if not cached and not scanning[mapID] then
		StartScan(mapID)
	end
	if cached and cached.points and #cached.points >= 8 then
		if DrawBands(canvas, cached.points) then return end
	end
	if scanning[mapID] and not cached then
		DrawCaption(canvas, mapID)
		return
	end
	DrawCaption(canvas, mapID)
end

local function Draw()
	if not Enabled() or not WorldMapFrame or not WorldMapFrame:IsShown() then
		HideAll()
		return
	end
	local canvas = Canvas()
	if not canvas then
		HideAll()
		return
	end
	local mapID = WorldMapFrame.GetMapID and WorldMapFrame:GetMapID()
	if not mapID or mapID == 0 then
		HideAll()
		return
	end
	ResetPools()
	local info = C_Map and C_Map.GetMapInfo and C_Map.GetMapInfo(mapID)
	local mapType = info and info.mapType
	if IsBroad(mapType) then
		local drew = DrawChildren(mapID, canvas)
		if not drew then
			AddLabel(canvas, 0.5, 0.5, "Zoom to a continent to see level ranges", 0.85, 0.85, 0.85, 13)
		end
	else
		DrawZone(mapID, canvas)
	end
	HideUnused()
end

local function Signature()
	if not WorldMapFrame or not WorldMapFrame:IsShown() then return "hidden" end
	local canvas = Canvas()
	if not canvas then return "nocanvas" end
	local id = WorldMapFrame:GetMapID() or 0
	local w = math.floor(canvas:GetWidth() or 0)
	local h = math.floor(canvas:GetHeight() or 0)
	local scale = 0
	if WorldMapFrame.ScrollContainer and WorldMapFrame.ScrollContainer.GetCanvasScale then
		scale = WorldMapFrame.ScrollContainer:GetCanvasScale() or 0
	end
	local player = PlayerLevel()
	local on = Enabled() and 1 or 0
	return string.format("%d:%d:%d:%d:%d:%d", on, id, w, h, math.floor(scale * 100), player)
end

function QuestRouteMapLevels.Pump()
	if not WorldMapFrame then return end
	if not Enabled() then
		HideAll()
		lastSig = Signature()
		return
	end
	local sig = Signature()
	if sig ~= lastSig then
		lastSig = sig
		Draw()
		return
	end
	-- Mob data can show up after the first paint. Try again without waiting for a zoom.
	if not WorldMapFrame:IsShown() or not Enabled() then return end
	local mapID = WorldMapFrame.GetMapID and WorldMapFrame:GetMapID()
	if not mapID or bandCache[mapID] or scanning[mapID] then return end
	local info = C_Map and C_Map.GetMapInfo and C_Map.GetMapInfo(mapID)
	if info and IsBroad(info.mapType) then return end
	StartScan(mapID)
end

function QuestRouteMapLevels.Refresh()
	wipe(bandCache)
	wipe(scanning)
	wipe(areaToMap)
	lastSig = nil
	QuestRouteMapLevels.Pump()
end

local function EnsureWatch()
	if watch or not WorldMapFrame then return end
	watch = CreateFrame("Frame", nil, WorldMapFrame)
	watch:SetScript("OnUpdate", function(_, elapsed)
		acc = acc + (elapsed or 0)
		if acc < 0.25 then return end
		acc = 0
		QuestRouteMapLevels.Pump()
	end)
	if WorldMapFrame.HookScript then
		WorldMapFrame:HookScript("OnShow", function()
			lastSig = nil
		end)
	end
end

local events = CreateFrame("Frame")
events:RegisterEvent("PLAYER_LOGIN")
events:RegisterEvent("PLAYER_LEVEL_UP")
events:RegisterEvent("ADDON_LOADED")
events:SetScript("OnEvent", function(_, event, name)
	if event == "ADDON_LOADED" and name ~= "Blizzard_WorldMap" then return end
	EnsureWatch()
	if event == "PLAYER_LEVEL_UP" then
		QuestRouteMapLevels.Refresh()
	end
end)
