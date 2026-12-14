--[[
  Level ranges on the world map.
  Continents and the region map use each zone's own highlight, so the color follows the land
  instead of the zone's rectangle. One chip per zone shows the range.
  A zone map is a wash of that zone's range.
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

-- Forever's map ids are not always the classic uiMap ids above.
local BY_NAME = {
	["Durotar"] = { 1, 10 },
	["Mulgore"] = { 1, 10 },
	["The Barrens"] = { 10, 25 },
	["Alterac Mountains"] = { 30, 40 },
	["Arathi Highlands"] = { 30, 40 },
	["Badlands"] = { 35, 45 },
	["Blasted Lands"] = { 45, 55 },
	["Tirisfal Glades"] = { 1, 10 },
	["Silverpine Forest"] = { 10, 20 },
	["Western Plaguelands"] = { 51, 58 },
	["Eastern Plaguelands"] = { 53, 60 },
	["Hillsbrad Foothills"] = { 20, 30 },
	["The Hinterlands"] = { 40, 50 },
	["Dun Morogh"] = { 1, 10 },
	["Searing Gorge"] = { 45, 50 },
	["Burning Steppes"] = { 50, 58 },
	["Elwynn Forest"] = { 1, 10 },
	["Deadwind Pass"] = { 55, 60 },
	["Duskwood"] = { 18, 30 },
	["Loch Modan"] = { 10, 20 },
	["Redridge Mountains"] = { 15, 25 },
	["Stranglethorn Vale"] = { 30, 45 },
	["Swamp of Sorrows"] = { 35, 45 },
	["Westfall"] = { 10, 20 },
	["Wetlands"] = { 20, 30 },
	["Teldrassil"] = { 1, 10 },
	["Darkshore"] = { 10, 20 },
	["Ashenvale"] = { 18, 30 },
	["Thousand Needles"] = { 25, 35 },
	["Stonetalon Mountains"] = { 15, 27 },
	["Desolace"] = { 30, 40 },
	["Feralas"] = { 40, 50 },
	["Dustwallow Marsh"] = { 35, 45 },
	["Tanaris"] = { 40, 50 },
	["Azshara"] = { 45, 55 },
	["Felwood"] = { 48, 55 },
	["Un'Goro Crater"] = { 48, 55 },
	["Moonglade"] = { 55, 60 },
	["Silithus"] = { 55, 60 },
	["Winterspring"] = { 53, 60 },
	["Northern Barrens"] = { 10, 25 },
	["Southern Barrens"] = { 25, 35 },
	["Northern Stranglethorn"] = { 25, 35 },
	["The Cape of Stranglethorn"] = { 30, 45 },
	["Cape of Stranglethorn"] = { 30, 45 },
}

local function NormName(name)
	if type(name) ~= "string" then return nil end
	name = name:gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", "")
	name = name:lower():gsub("^the ", ""):gsub("'", "")
	name = name:gsub("%s+", " ")
	return (name:gsub("^%s+", ""):gsub("%s+$", ""))
end

local BY_NORM = {}
for name, range in pairs(BY_NAME) do
	local key = NormName(name)
	if key then BY_NORM[key] = range end
end
BY_NORM["barrens"] = { 10, 25 }

local GRID = 48 -- finer grid so pockets follow spawn clusters (was 24; looked blocky/shifted)
local BAND = 4 -- mob levels grouped 1-4, 5-8, ...
local SAMPLE = 64 -- continent hit-test resolution; the zone shape, not its bounding box
local CELL_MIN = 3 -- need this many mob samples in a cell before it counts
local COMP_MIN = 4 -- drop tiny components (noise)

local lines, labels, fills, arts = {}, {}, {}, {}
local usedLines, usedLabels, usedFills, usedArts = 0, 0, 0, 0
local labelAnchors = {}
local bandCache = {} -- [uiMapID] = { points = { {x,y,level} } }
local shapeCache = {} -- [continent uiMapID] = { [zoneID] = { {ix,iy}, ... } } or false
local shapeJobs = {}
local landJobs, landCache = {}, {}
local LAND_N = 64
local scanning = {}
local areaToMap = {}
local zoneDB
local lastSig
local paintedCanvas
local failSig, failN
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
	if C_Map and C_Map.GetMapInfo then
		local ok, info = pcall(C_Map.GetMapInfo, mapID)
		local name = ok and type(info) == "table" and (info.name or info.mapName)
		if type(name) == "string" then
			local named = BY_NAME[name] or BY_NORM[NormName(name) or ""]
			if named then return named[1], named[2] end
		end
	end
end

local function RangeText(minL, maxL)
	if minL == maxL then return tostring(minL) end
	-- Spaces keep "1 - 10" from reading as 110 when the wash is behind it.
	return string.format("%d - %d", minL, maxL)
end

local host

local function OverlayHost(canvas)
	if not canvas then return nil end
	if not host then
		host = CreateFrame("Frame", "QuestRouteLevelOverlay", canvas)
		host:EnableMouse(false)
		if host.SetMouseClickEnabled then host:SetMouseClickEnabled(false) end
		if host.SetMouseMotionEnabled then host:SetMouseMotionEnabled(false) end
	end
	if host:GetParent() ~= canvas then
		host:SetParent(canvas)
	end
	host:ClearAllPoints()
	host:SetAllPoints(canvas)
	local level = (canvas:GetFrameLevel() or 1) + 30
	if host:GetFrameLevel() ~= level then host:SetFrameLevel(level) end
	host:Show()
	return host
end

local function HideAll()
	for i = 1, #lines do lines[i]:Hide() end
	for i = 1, #labels do labels[i]:Hide() end
	for i = 1, #fills do fills[i]:Hide() end
	for i = 1, #arts do arts[i]:Hide() end
	if host then host:Hide() end
	usedLines, usedLabels, usedFills, usedArts = 0, 0, 0, 0
	wipe(labelAnchors)
end

local function ResetPools()
	usedLines, usedLabels, usedFills, usedArts = 0, 0, 0, 0
	wipe(labelAnchors)
end

local function HideUnused()
	for i = usedLines + 1, #lines do lines[i]:Hide() end
	for i = usedLabels + 1, #labels do labels[i]:Hide() end
	for i = usedFills + 1, #fills do fills[i]:Hide() end
	for i = usedArts + 1, #arts do arts[i]:Hide() end
end

local function AddLine(canvas, x1, y1, x2, y2, r, g, b, width)
	local cw, ch = CanvasWH(canvas)
	if not cw then return end
	local px1, py1 = x1 * cw, -y1 * ch
	local px2, py2 = x2 * cw, -y2 * ch
	local dx, dy = px2 - px1, py2 - py1
	local len = math.sqrt(dx * dx + dy * dy)
	if len < 2 then return end
	-- Extend past the joint so corners meet instead of leaving a gap.
	local pad = (width or 3) * 0.65
	local ux, uy = dx / len, dy / len
	px1, py1 = px1 - ux * pad, py1 - uy * pad
	px2, py2 = px2 + ux * pad, py2 + uy * pad
	len = len + pad * 2
	local parent = OverlayHost(canvas)
	if not parent then return end
	usedLines = usedLines + 1
	local frame = lines[usedLines]
	if not frame or not frame.tex then
		frame = CreateFrame("Frame", nil, parent)
		frame:EnableMouse(false)
		if frame.SetMouseClickEnabled then frame:SetMouseClickEnabled(false) end
		frame.tex = frame:CreateTexture(nil, "OVERLAY")
		frame.tex:SetAllPoints()
		lines[usedLines] = frame
	elseif frame:GetParent() ~= parent then
		frame:SetParent(parent)
	end
	local tex = frame.tex
	tex:SetTexture("Interface\\Buttons\\WHITE8X8")
	tex:SetVertexColor(r or 1, g or 1, b or 1, 0.95)
	frame:ClearAllPoints()
	frame:SetSize(len, width or 3)
	frame:SetPoint("CENTER", canvas, "TOPLEFT", (px1 + px2) / 2, (py1 + py2) / 2)
	if tex.SetRotation then
		tex:SetRotation(math.atan2(dy, dx))
	end
	frame:Show()
end

local function AddLabel(canvas, x, y, text, r, g, b, size)
	local cw, ch = CanvasWH(canvas)
	if not cw then return end
	local parent = OverlayHost(canvas)
	if not parent then return end
	size = size or 13
	r, g, b = r or 1, g or 1, b or 1
	-- Nudge a chip that would sit on another one. Stop after a couple of steps
	-- so it stays over the zone it belongs to.
	local px, py = x, y
	local guard = 0
	while guard < 3 do
		local hit = false
		for i = 1, #labelAnchors do
			local ox, oy = labelAnchors[i][1], labelAnchors[i][2]
			if math.abs(px - ox) < 0.05 and math.abs(py - oy) < 0.03 then
				py = oy + 0.032
				hit = true
				break
			end
		end
		if not hit then break end
		guard = guard + 1
	end
	if py > 0.97 then py = y end
	labelAnchors[#labelAnchors + 1] = { px, py }
	usedLabels = usedLabels + 1
	local frame = labels[usedLabels]
	if not frame then
		frame = CreateFrame("Frame", nil, parent)
		frame:SetSize(140, 20)
		frame:EnableMouse(false)
		if frame.SetMouseClickEnabled then frame:SetMouseClickEnabled(false) end
		frame.text = frame:CreateFontString(nil, "OVERLAY")
		frame.plate = frame:CreateTexture(nil, "BACKGROUND")
		frame.plate:SetTexture("Interface\\Buttons\\WHITE8X8")
		labels[usedLabels] = frame
	elseif frame:GetParent() ~= parent then
		frame:SetParent(parent)
	end
	local fs = frame.text
	local fontOk = pcall(fs.SetFont, fs, "Fonts\\FRIZQT__.TTF", size, "OUTLINE")
	if not fontOk then
		fs:SetFontObject(GameFontHighlight)
	end
	fs:ClearAllPoints()
	fs:SetPoint("CENTER")
	fs:SetText(text)
	fs:SetTextColor(0.35 + 0.65 * r, 0.35 + 0.65 * g, 0.35 + 0.65 * b)
	local tw = fs:GetStringWidth() or 0
	local th = fs:GetStringHeight() or 0
	if tw < 8 then tw = #tostring(text) * size * 0.5 end
	if th < 8 then th = size end
	if not frame.plate then
		frame.plate = frame:CreateTexture(nil, "BACKGROUND")
		frame.plate:SetTexture("Interface\\Buttons\\WHITE8X8")
	end
	frame.plate:ClearAllPoints()
	frame.plate:SetPoint("CENTER")
	frame.plate:SetSize(tw + 10, th + 4)
	frame.plate:SetVertexColor(r * 0.18, g * 0.18, b * 0.18, 0.9)
	frame.plate:Show()
	frame:ClearAllPoints()
	frame:SetSize(tw + 12, th + 6)
	frame:SetPoint("CENTER", canvas, "TOPLEFT", px * cw, -py * ch)
	frame:SetFrameLevel((parent:GetFrameLevel() or 1) + 4)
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
	local parent = OverlayHost(canvas)
	if not parent then return end
	usedFills = usedFills + 1
	local frame = fills[usedFills]
	if not frame or not frame.tex then
		frame = CreateFrame("Frame", nil, parent)
		frame:EnableMouse(false)
		if frame.SetMouseClickEnabled then frame:SetMouseClickEnabled(false) end
		if frame.SetMouseMotionEnabled then frame:SetMouseMotionEnabled(false) end
		frame.tex = frame:CreateTexture(nil, "ARTWORK")
		frame.tex:SetAllPoints()
		fills[usedFills] = frame
	elseif frame:GetParent() ~= parent then
		frame:SetParent(parent)
	end
	local tex = frame.tex
	tex:SetTexCoord(0, 1, 0, 1)
	tex:SetBlendMode("BLEND")
	tex:SetAlpha(1)
	alpha = alpha or 0.36
	tex:SetTexture("Interface\\Buttons\\WHITE8X8")
	tex:SetVertexColor(r or 1, g or 1, b or 1, alpha)
	frame:SetFrameLevel((parent:GetFrameLevel() or 1) + 2)
	frame:ClearAllPoints()
	frame:SetSize(w, h)
	frame:SetPoint("TOPLEFT", canvas, "TOPLEFT", minX * cw, -minY * ch)
	frame:Show()
end

--- Fill and trace the cells that actually belong to one area.
--- The grid outline is a staircase. Chain it, cut the corners, then drop any
--- bend smaller than about one cell so a slope becomes one straight side.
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
	local function on(ix, iy)
		return occ[ix * 256 + iy]
	end
	local function neighbors(ix, iy)
		local c = 0
		for dy = -1, 1 do
			for dx = -1, 1 do
				if (dx ~= 0 or dy ~= 0) and on(ix + dx, iy + dy) then c = c + 1 end
			end
		end
		return c
	end
	-- Drop one-cell spurs, then fill one-cell notches. Real bays stay.
	local drop, add = {}, {}
	for iy = minY, maxY do
		for ix = minX, maxX do
			if on(ix, iy) and neighbors(ix, iy) <= 1 then
				drop[#drop + 1] = ix * 256 + iy
			end
		end
	end
	for i = 1, #drop do occ[drop[i]] = nil end
	for iy = minY - 1, maxY + 1 do
		for ix = minX - 1, maxX + 1 do
			if ix >= 1 and iy >= 1 and ix <= n and iy <= n and not on(ix, iy) and neighbors(ix, iy) >= 5 then
				add[#add + 1] = { ix, iy }
			end
		end
	end
	for i = 1, #add do
		local ix, iy = add[i][1], add[i][2]
		occ[ix * 256 + iy] = true
		if ix < minX then minX = ix end
		if iy < minY then minY = iy end
		if ix > maxX then maxX = ix end
		if iy > maxY then maxY = iy end
	end

	-- Solid cells. The outline fill broke the wash into pockets, then a later redraw cleared it.
	for iy = minY, maxY do
		local ix = minX
		while ix <= maxX do
			if on(ix, iy) then
				local x0 = ix
				while ix <= maxX and on(ix, iy) do ix = ix + 1 end
				AddSpan(canvas, (x0 - 1) / n, (ix - 1) / n, (iy - 1) / n, iy / n, r, g, b, alpha)
			else
				ix = ix + 1
			end
		end
	end
	local count = #cells
	return (sx / count - 0.5) / n, (sy / count - 0.5) / n
end

local function ZoneType()
	if Enum and Enum.UIMapType and Enum.UIMapType.Zone then
		return Enum.UIMapType.Zone
	end
	return MAP_ZONE
end

local function IsWorld(mapType)
	if mapType == MAP_WORLD then return true end
	if Enum and Enum.UIMapType and mapType == Enum.UIMapType.World then return true end
	return false
end

local function IsContinent(mapType)
	if mapType == MAP_CONTINENT then return true end
	if Enum and Enum.UIMapType and mapType == Enum.UIMapType.Continent then return true end
	return false
end

local function IsBroad(mapType)
	return IsWorld(mapType) or IsContinent(mapType)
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

--- The zone under a point on the open map. A cave walks up to the zone that has a level range.
local function ZoneAt(parentMap, x, y)
	if not C_Map.GetMapInfoAtPosition then return nil end
	local ok, info = pcall(C_Map.GetMapInfoAtPosition, parentMap, x, y)
	if not ok or type(info) ~= "table" then return nil end
	local id = info.mapID or info.mapId
	local guard = 0
	while type(id) == "number" and id ~= parentMap and guard < 8 do
		if LevelsFor(id) then return id end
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
		local zone = ZoneAt(mapID, (job.ix - 0.5) / n, (job.iy - 0.5) / n)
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
	if not C_Map or not C_Map.GetMapInfoAtPosition then
		shapeCache[mapID] = false
		return
	end
	shapeJobs[mapID] = { ix = 1, iy = 1, n = SAMPLE, zones = {} }
end

local zoneCatalog
local rectCache = {}

local function VecXY(v)
	if type(v) ~= "table" or not v.GetXY then return nil end
	local x, y = v:GetXY()
	if type(x) ~= "number" or type(y) ~= "number" then return nil end
	return x, y
end

local function MapPoint(first, second)
	if type(first) == "number" and type(second) == "number" then return first, second end
	local x, y = VecXY(first)
	if x then return x, y end
	return VecXY(second)
end

--- A point on a zone map, placed on the map that is open (zone, continent, or Azeroth).
local function ProjectPoint(srcID, x, y, viewID)
	if srcID == viewID then return x, y end
	if not (C_Map and C_Map.GetWorldPosFromMapPos and C_Map.GetMapPosFromWorldPos and CreateVector2D) then
		return nil
	end
	local ok, cont, world = pcall(C_Map.GetWorldPosFromMapPos, srcID, CreateVector2D(x, y))
	if not ok or not world then return nil end
	local wx, wy = VecXY(world)
	if not wx then return nil end
	local ok2, first, second = pcall(C_Map.GetMapPosFromWorldPos, cont, CreateVector2D(wx, wy), viewID)
	if not ok2 then return nil end
	local mx, my = MapPoint(first, second)
	if not mx or mx < -0.08 or my < -0.08 or mx > 1.08 or my > 1.08 then return nil end
	return mx, my
end

local function CornerSpan(srcID, viewID, inset)
	local lo, hi = inset, 1 - inset
	local pts = { { lo, lo }, { hi, lo }, { lo, hi }, { hi, hi } }
	local minX, maxX, minY, maxY
	local n = 0
	for i = 1, 4 do
		local x, y = ProjectPoint(srcID, pts[i][1], pts[i][2], viewID)
		if x then
			if not minX or x < minX then minX = x end
			if not maxX or x > maxX then maxX = x end
			if not minY or y < minY then minY = y end
			if not maxY or y > maxY then maxY = y end
			n = n + 1
		end
	end
	return n, minX, maxX, minY, maxY
end

local function ProjectedRect(srcID, viewID)
	if not srcID or not viewID or srcID == viewID then return nil end
	local key = srcID * 4096 + viewID
	local cached = rectCache[key]
	if cached ~= nil then return cached[1], cached[2], cached[3], cached[4] end
	local n, minX, maxX, minY, maxY = CornerSpan(srcID, viewID, 0)
	if n < 3 then
		n, minX, maxX, minY, maxY = CornerSpan(srcID, viewID, 0.12)
	end
	if n < 3 or not minX or (maxX - minX) < 0.012 or (maxY - minY) < 0.012 then
		rectCache[key] = {}
		return nil
	end
	if (maxX - minX) > 0.88 and (maxY - minY) > 0.88 then
		rectCache[key] = {}
		return nil
	end
	if minX < 0 then minX = 0 end
	if minY < 0 then minY = 0 end
	if maxX > 1 then maxX = 1 end
	if maxY > 1 then maxY = 1 end
	rectCache[key] = { minX, maxX, minY, maxY }
	return minX, maxX, minY, maxY
end

local function ZoneCatalog()
	if zoneCatalog then return zoneCatalog end
	zoneCatalog = {}
	if not C_Map or not C_Map.GetMapInfo then return zoneCatalog end
	local best = {}
	for id = 1, 3000 do
		local ok, info = pcall(C_Map.GetMapInfo, id)
		if ok and type(info) == "table" then
			local minL, maxL = LevelsFor(id)
			local key = NormName(info.name or info.mapName or "")
			if minL and key and BY_NORM[key] then
				if key and key ~= "" then
					local row = best[key]
					local zoned = info.mapType == ZoneType() or info.mapType == MAP_ZONE
					if not row then
						row = { ids = {}, minL = minL, maxL = maxL, zoned = false }
						best[key] = row
					end
					if zoned and not row.zoned then
						table.insert(row.ids, 1, id)
						row.zoned = true
						row.minL, row.maxL = minL, maxL
					elseif #row.ids < 4 then
						row.ids[#row.ids + 1] = id
					end
				end
			end
		end
	end
	for _, row in pairs(best) do
		if #row.ids > 0 then zoneCatalog[#zoneCatalog + 1] = row end
	end
	return zoneCatalog
end

local function DrawPlaced(viewID, canvas)
	local list = ZoneCatalog()
	if not list then return false end
	local player = PlayerLevel()
	local drew = false
	for i = 1, #list do
		local zone = list[i]
		local minX, maxX, minY, maxY
		for j = 1, #zone.ids do
			if zone.ids[j] ~= viewID then
				minX, maxX, minY, maxY = ProjectedRect(zone.ids[j], viewID)
				if minX then break end
			end
		end
		if minX then
			local r, g, b = RangeColor(zone.minL, zone.maxL, player)
			AddSpan(canvas, minX, maxX, minY, maxY, r, g, b, 0.36)
			AddLabel(
				canvas,
				(minX + maxX) / 2,
				(minY + maxY) / 2,
				RangeText(zone.minL, zone.maxL),
				0.3 + r * 0.7,
				0.3 + g * 0.7,
				0.3 + b * 0.7,
				(maxX - minX) > 0.08 and 14 or 11
			)
			drew = true
		end
	end
	return drew
end

--- Levels for the map on screen. A zone uses its own range. An unnamed map
--- still matches when a known zone fills the view.
local function LevelsCovering(viewID)
	local minL, maxL = LevelsFor(viewID)
	if minL then return minL, maxL end
	local list = ZoneCatalog()
	if not list then return nil end
	for i = 1, #list do
		local zone = list[i]
		for j = 1, #zone.ids do
			if zone.ids[j] ~= viewID then
				local a, b, c, d = ProjectedRect(zone.ids[j], viewID)
				if a and (b - a) > 0.65 and (d - c) > 0.65 then
					return zone.minL, zone.maxL
				end
			end
		end
	end
end

--- Zone highlight box as fractions of the map it was measured on.
local function NormRect(group)
	local tX, tY = group.tX, group.tY
	local sX, sY = group.cX, group.cY
	local mx = group.mx or 0.5
	local my = group.my or 0.5
	if type(tX) ~= "number" or type(tY) ~= "number" or type(sX) ~= "number" or type(sY) ~= "number" then
		return nil
	end
	if not (tX > 0 and tX <= 1.5 and tY > 0 and tY <= 1.5) then
		return nil
	end
	local loose
	local function pack(left, top, w, h)
		if w < 0.015 or h < 0.015 or w > 0.95 or h > 0.95 then return nil end
		if left < -0.08 or top < -0.08 or left + w > 1.08 or top + h > 1.08 then return nil end
		local hit = mx >= left - 0.04 and mx <= left + w + 0.04 and my >= top - 0.04 and my <= top + h + 0.04
		if hit then return left, top, w, h end
		if not loose then loose = { left, top, w, h } end
	end
	local left, top, w, h = pack(sX, sY, tX, tY)
	if left then return left, top, w, h end
	left, top, w, h = pack(sX - tX * 0.5, sY - tY * 0.5, tX, tY)
	if left then return left, top, w, h end
	if loose then return loose[1], loose[2], loose[3], loose[4] end
end

--- The client already stores each zone as a shaped highlight. textureX/scrollChildX are
--- fractions of the canvas (the same numbers UpdateMapHighlight uses). The art's own
--- alpha is the coastline, so the quad must be that size and not the zone's rectangle.
local function OfficialRect(group, cw, ch)
	local nx, ny, nw, nh = NormRect(group)
	if nx then
		return nx * cw, ny * ch, nw * cw, nh * ch
	end
	local tX, tY = group.tX, group.tY
	local sX, sY = group.cX, group.cY
	local mx = group.mx or 0.5
	local my = group.my or 0.5
	if type(tX) ~= "number" or type(tY) ~= "number" or type(sX) ~= "number" or type(sY) ~= "number" then
		return nil
	end
	local loose
	local function pack(left, top, w, h)
		if not left or w < cw * 0.015 or h < ch * 0.015 or w > cw * 0.95 or h > ch * 0.95 then
			return nil
		end
		local nx0, ny0 = left / cw, top / ch
		local hit = mx >= nx0 - 0.04 and mx <= nx0 + w / cw + 0.04 and my >= ny0 - 0.04 and my <= ny0 + h / ch + 0.04
		if hit then
			return left, top, w, h
		end
		if not loose then
			loose = { left, top, w, h }
		end
	end
	if tX > 8 and tY > 8 then
		local left, top, w, h = pack(sX, math.abs(sY), tX, tY)
		if left then return left, top, w, h end
		left, top, w, h = pack(sX - tX * 0.5, math.abs(sY) - tY * 0.5, tX, tY)
		if left then return left, top, w, h end
	end
	if loose then
		return loose[1], loose[2], loose[3], loose[4]
	end
end

local function AddArt(canvas, group, left, top, w, h, r, g, b)
	local parent = OverlayHost(canvas)
	if not parent then return false end
	local slot = usedArts + 1
	local tex = arts[slot]
	if not tex then
		tex = parent:CreateTexture(nil, "ARTWORK")
		arts[slot] = tex
	elseif tex:GetParent() ~= parent then
		tex:SetParent(parent)
	end
	-- The highlight art is a light zone shape on black, authored for additive blending.
	-- BLEND draws that black as a solid block. ADD keeps the shape and drops the black.
	tex:SetBlendMode("ADD")
	tex:SetAlpha(1)
	if type(group.file) == "number" and group.file > 0 then
		tex:SetTexture(group.file)
	elseif type(group.atlas) == "string" and group.atlas ~= "" and tex.SetAtlas then
		local ok = pcall(tex.SetAtlas, tex, group.atlas)
		if not ok then
			tex:Hide()
			return false
		end
	else
		tex:Hide()
		return false
	end
	local pX, pY = group.pX, group.pY
	if type(pX) == "number" and type(pY) == "number" and pX > 0 and pX <= 1 and pY > 0 and pY <= 1 then
		tex:SetTexCoord(0, pX, 0, pY)
	else
		tex:SetTexCoord(0, 1, 0, 1)
	end
	tex:SetVertexColor(r, g, b, 1)
	tex:ClearAllPoints()
	tex:SetSize(math.max(4, w), math.max(4, h))
	tex:SetPoint("TOPLEFT", canvas, "TOPLEFT", left, -top)
	tex:Show()
	usedArts = slot
	return true
end

--- Walk the open map. A highlight hit is land; the zone rectangle includes ocean, so it is not used.
local function PumpLand(mapID)
	if landCache[mapID] ~= nil then return landCache[mapID] end
	if not C_Map or not C_Map.GetMapHighlightInfoAtPosition then
		landCache[mapID] = false
		return false
	end
	local job = landJobs[mapID]
	if not job then
		job = { ix = 1, iy = 1, groups = {}, hits = 0 }
		landJobs[mapID] = job
	end
	local n = LAND_N
	local budget = 400
	while budget > 0 and job.iy <= n do
		local x = (job.ix - 0.5) / n
		local y = (job.iy - 0.5) / n
		local ok, file, atlas, pX, pY, tX, tY, cX, cY = pcall(C_Map.GetMapHighlightInfoAtPosition, mapID, x, y)
		if not ok then
			landJobs[mapID] = nil
			landCache[mapID] = false
			return false
		end
		local key
		if type(file) == "number" and file > 0 then
			key = "f" .. file
		elseif type(atlas) == "string" and atlas ~= "" then
			key = "a" .. atlas
		end
		if key then
			job.hits = job.hits + 1
			local group = job.groups[key]
			if not group then
				group = {
					file = type(file) == "number" and file or 0,
					atlas = type(atlas) == "string" and atlas or nil,
					pX = pX, pY = pY, tX = tX, tY = tY, cX = cX, cY = cY,
					cells = {}, sx = 0, sy = 0, count = 0,
				}
				job.groups[key] = group
			end
			local zone = ZoneAt(mapID, x, y)
			if zone then
				if not group.zone then group.zone = zone end
				group.cells[#group.cells + 1] = { job.ix, job.iy }
				group.sx = group.sx + x
				group.sy = group.sy + y
				group.count = group.count + 1
				if not group.minX or x < group.minX then group.minX = x end
				if not group.maxX or x > group.maxX then group.maxX = x end
				if not group.minY or y < group.minY then group.minY = y end
				if not group.maxY or y > group.maxY then group.maxY = y end
			end
		end
		job.ix = job.ix + 1
		if job.ix > n then
			job.ix = 1
			job.iy = job.iy + 1
		end
		budget = budget - 1
	end
	if job.iy <= n then
		return "pending"
	end
	landJobs[mapID] = nil
	if job.hits < 8 then
		landCache[mapID] = false
		return false
	end
	local list = {}
	for _, group in pairs(job.groups) do
		if group.zone and group.count >= 2 then
			group.mx = group.sx / group.count
			group.my = group.sy / group.count
			list[#list + 1] = group
		end
	end
	if #list < 3 then
		landCache[mapID] = false
		return false
	end
	landCache[mapID] = list
	return list
end

local function PaintLand(canvas, list)
	local cw, ch = CanvasWH(canvas)
	if not cw then return "drawn" end
	local player = PlayerLevel()
	local bestCount, bestGroup = {}, {}
	for i = 1, #list do
		local group = list[i]
		local prev = bestCount[group.zone]
		if not prev or group.count > prev then
			bestCount[group.zone] = group.count
			bestGroup[group.zone] = group
		end
	end
	local placedZone = {}
	for i = 1, #list do
		local group = list[i]
		local left, top, w, h = OfficialRect(group, cw, ch)
		if left then
			local minL, maxL = LevelsFor(group.zone)
			if minL then
				local r, g, b = RangeColor(minL, maxL, player)
				if AddArt(canvas, group, left, top, w, h, r, g, b) then
					placedZone[group.zone] = true
				end
			end
		end
	end
	for zone, group in pairs(bestGroup) do
		if placedZone[zone] then
			local minL, maxL = LevelsFor(zone)
			if minL then
				local r, g, b = RangeColor(minL, maxL, player)
				AddLabel(canvas, group.mx, group.my, RangeText(minL, maxL), r, g, b, 13)
			end
		end
	end
	-- A miss stays blank. Filling the zone rectangle is what made the overlay a stack of squares.
	return "drawn"
end

--- "pending" while the land scan is still walking, "drawn" once the shapes are up, nil to use the old grid.
local function TryLand(mapID, canvas)
	local ready = PumpLand(mapID)
	if ready == "pending" then return "pending" end
	if type(ready) ~= "table" then return nil end
	return PaintLand(canvas, ready)
end

local function DrawChildren(mapID, canvas)
	if shapeCache[mapID] == nil and not shapeJobs[mapID] then
		StartShapes(mapID)
	end
	if shapeJobs[mapID] then
		StepShapes(mapID)
	end
	local zones = shapeCache[mapID]
	if type(zones) ~= "table" and shapeJobs[mapID] then
		zones = shapeJobs[mapID].zones
	end
	if type(zones) == "table" then
		return DrawZonesFromCells(canvas, zones, SAMPLE)
	end
	return false
end

--- A continent's rectangle on the world map. Large on purpose: Kalimdor is not a zone.
local function ChildRect(childID, parentID)
	if not C_Map or not C_Map.GetMapRectOnMap then return nil end
	local ok, minX, maxX, minY, maxY = pcall(C_Map.GetMapRectOnMap, childID, parentID)
	if not ok or type(minX) ~= "number" or type(maxX) ~= "number" or type(minY) ~= "number" or type(maxY) ~= "number" then
		return nil
	end
	if maxX - minX < 0.04 or maxY - minY < 0.04 then return nil end
	return minX, maxX, minY, maxY
end

local function HasLeveledChild(mapID)
	if not C_Map or not C_Map.GetMapChildrenInfo then return false end
	local ok, children = pcall(C_Map.GetMapChildrenInfo, mapID, nil, false)
	if not ok or type(children) ~= "table" then return false end
	for i = 1, #children do
		local id = children[i] and (children[i].mapID or children[i].mapId)
		if id and id ~= mapID and LevelsFor(id) then return true end
	end
	return false
end

local function Continents(worldID)
	local list = {}
	if not C_Map or not C_Map.GetMapChildrenInfo then return list end
	local ok, children = pcall(C_Map.GetMapChildrenInfo, worldID, nil, false)
	if not ok or type(children) ~= "table" then return list end
	for i = 1, #children do
		local child = children[i]
		local id = child and (child.mapID or child.mapId)
		if id and id ~= worldID and (IsContinent(child.mapType) or HasLeveledChild(id)) then
			list[#list + 1] = id
		end
	end
	return list
end

local WORLD_N = 96

--- Stamp continent-grid cells into the world-map grid through the continent's rectangle.
local function ProjectCells(cells, n, minX, maxX, minY, maxY)
	local out, seen = {}, {}
	local dx, dy = maxX - minX, maxY - minY
	for i = 1, #cells do
		local ix, iy = cells[i][1], cells[i][2]
		local x0 = minX + (ix - 1) / n * dx
		local x1 = minX + ix / n * dx
		local y0 = minY + (iy - 1) / n * dy
		local y1 = minY + iy / n * dy
		local gx0 = math.max(1, math.floor(x0 * WORLD_N) + 1)
		local gx1 = math.min(WORLD_N, math.ceil(x1 * WORLD_N))
		local gy0 = math.max(1, math.floor(y0 * WORLD_N) + 1)
		local gy1 = math.min(WORLD_N, math.ceil(y1 * WORLD_N))
		if gx1 < gx0 then gx1 = gx0 end
		if gy1 < gy0 then gy1 = gy0 end
		for gx = gx0, gx1 do
			for gy = gy0, gy1 do
				local key = gx * 256 + gy
				if not seen[key] then
					seen[key] = true
					out[#out + 1] = { gx, gy }
				end
			end
		end
	end
	return out
end

local projectedCache = {}

--- Move a finished continent shape onto the world map, one cell at a time.
local function ProjectZoneToView(cells, n, srcMap, viewMap)
	local out, seen = {}, {}
	for i = 1, #cells do
		local x = (cells[i][1] - 0.5) / n
		local y = (cells[i][2] - 0.5) / n
		local vx, vy = ProjectPoint(srcMap, x, y, viewMap)
		if vx then
			local gx = math.floor(vx * WORLD_N) + 1
			local gy = math.floor(vy * WORLD_N) + 1
			if gx < 1 then gx = 1 elseif gx > WORLD_N then gx = WORLD_N end
			if gy < 1 then gy = 1 elseif gy > WORLD_N then gy = WORLD_N end
			local key = gx * 256 + gy
			if not seen[key] then
				seen[key] = true
				out[#out + 1] = { gx, gy }
			end
		end
	end
	if #out >= 4 then return out end
	local minX, maxX, minY, maxY = ChildRect(srcMap, viewMap)
	if not minX then return nil end
	return ProjectCells(cells, n, minX, maxX, minY, maxY)
end

local function DrawWorld(worldID, canvas)
	local continents = Continents(worldID)
	if #continents == 0 then
		return DrawChildren(worldID, canvas)
	end
	local stepped = false
	local drew = false
	local player = PlayerLevel()
	for i = 1, #continents do
		local cid = continents[i]
		if shapeCache[cid] == nil and not shapeJobs[cid] then
			StartShapes(cid)
		end
		if shapeJobs[cid] and not stepped then
			StepShapes(cid)
			stepped = true
		end
		local zones = shapeCache[cid]
		if type(zones) == "table" then
			local key = tostring(cid) .. ":" .. tostring(worldID)
			local cached = projectedCache[key]
			if not cached then
				cached = {}
				for id, cells in pairs(zones) do
					if cells and #cells >= 4 then
						local projected = ProjectZoneToView(cells, SAMPLE, cid, worldID)
						if projected and #projected >= 4 then
							cached[id] = projected
						end
					end
				end
				projectedCache[key] = cached
			end
			for id, projected in pairs(cached) do
				local minL, maxL = LevelsFor(id)
				if minL then
					local r, g, b = RangeColor(minL, maxL, player)
					local cx, cy = DrawMask(canvas, projected, WORLD_N, r, g, b, 0.30)
					if cx then
						AddLabel(canvas, cx, cy, RangeText(minL, maxL), r, g, b, 11)
						drew = true
					end
				end
			end
		end
	end
	return drew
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
	-- Keep the zone color. Mob pockets used to replace it, then vanish once the scan finished.
	local minL, maxL = LevelsCovering(mapID)
	if not minL then
		minL, maxL = LevelsFor(mapID)
	end
	if not minL then return end
	local r, g, b = RangeColor(minL, maxL, PlayerLevel())
	AddSpan(canvas, 0, 1, 0, 1, r, g, b, 0.32)
	AddLabel(canvas, 0.5, 0.14, RangeText(minL, maxL), 0.3 + r * 0.7, 0.3 + g * 0.7, 0.3 + b * 0.7, 18)
end

--- Drop a continent's zone art into that continent's rectangle on the world map.
local function PaintListInRect(canvas, list, minX, maxX, minY, maxY, fontSize)
	local cw, ch = CanvasWH(canvas)
	if not cw or type(list) ~= "table" then return false end
	local dx, dy = maxX - minX, maxY - minY
	if dx < 0.02 or dy < 0.02 then return false end
	local player = PlayerLevel()
	local bestCount, bestGroup, placed = {}, {}, {}
	for i = 1, #list do
		local group = list[i]
		if not bestCount[group.zone] or group.count > bestCount[group.zone] then
			bestCount[group.zone] = group.count
			bestGroup[group.zone] = group
		end
	end
	local any = false
	for i = 1, #list do
		local group = list[i]
		local nx, ny, nw, nh = NormRect(group)
		local minL, maxL = nx and LevelsFor(group.zone)
		if minL then
			local r, g, b = RangeColor(minL, maxL, player)
			local left = (minX + nx * dx) * cw
			local top = (minY + ny * dy) * ch
			local w, h = nw * dx * cw, nh * dy * ch
			if w >= 4 and h >= 4 and AddArt(canvas, group, left, top, w, h, r, g, b) then
				placed[group.zone] = true
				any = true
			end
		end
	end
	for zone, group in pairs(bestGroup) do
		if placed[zone] then
			local minL, maxL = LevelsFor(zone)
			if minL then
				local r, g, b = RangeColor(minL, maxL, player)
				AddLabel(canvas, minX + (group.mx or 0.5) * dx, minY + (group.my or 0.5) * dy, RangeText(minL, maxL), r, g, b, fontSize or 10)
			end
		end
	end
	return any
end

--- The world map's own highlights are whole continents. Zone shapes are measured on each
--- continent, then laid into that continent's rectangle here.
local function DrawWorldZones(worldID, canvas)
	local continents = Continents(worldID)
	if #continents == 0 then
		return TryLand(worldID, canvas)
	end
	local pending = false
	local stepped = false
	for i = 1, #continents do
		local cid = continents[i]
		local ready = landCache[cid]
		if ready == nil then
			if not stepped then
				ready = PumpLand(cid)
				stepped = true
			else
				pending = true
			end
		end
		if ready == "pending" then
			pending = true
		elseif type(ready) == "table" then
			local minX, maxX, minY, maxY = ChildRect(cid, worldID)
			if minX then
				PaintListInRect(canvas, ready, minX, maxX, minY, maxY, 10)
			end
		end
	end
	if pending then return "pending" end
	return "drawn"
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
	-- A region is whatever map holds the continents, even when its type is not World.
	local kind = IsWorld(mapType) and "world" or (IsContinent(mapType) and "continent" or nil)
	if not kind then
		local continents = Continents(mapID)
		if #continents > 0 then
			kind = "world"
		elseif HasLeveledChild(mapID) then
			kind = "continent"
		end
	end
	local pending = false
	local drewLand = false
	if kind == "world" or kind == "continent" then
		local landState = kind == "world" and DrawWorldZones(mapID, canvas) or TryLand(mapID, canvas)
		if landState == "pending" then
			HideUnused()
			return true
		elseif landState == "drawn" then
			drewLand = true
		end
	end
	if not drewLand then
		if kind == "world" then
			DrawWorld(mapID, canvas)
		elseif kind == "continent" then
			DrawChildren(mapID, canvas)
			if shapeJobs[mapID] then pending = true end
		else
			DrawZone(mapID, canvas)
		end
	end
	HideUnused()
	return pending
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
		paintedCanvas = nil
		return
	end
	local canvas = Canvas()
	if canvas ~= paintedCanvas then
		lastSig = nil
	end
	local sig = Signature()
	if sig == lastSig then return end
	if failSig == sig and failN >= 4 then return end
	local ok, pending = pcall(Draw)
	if not ok then
		if failSig ~= sig then failN = 1 else failN = failN + 1 end
		failSig = sig
		lastSig = nil
		return
	end
	failN = 0
	paintedCanvas = canvas
	-- A land scan still walking must be allowed to draw again. Locking the
	-- signature here is what used to freeze a half-finished grid.
	if pending then
		lastSig = nil
		if C_Timer and C_Timer.After then
			C_Timer.After(0, QuestRouteMapLevels.Pump)
		end
		return
	end
	lastSig = sig
end

function QuestRouteMapLevels.Refresh()
	wipe(bandCache)
	wipe(scanning)
	wipe(areaToMap)
	wipe(landCache)
	wipe(landJobs)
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
