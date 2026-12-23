--[[
  Quest Route Extra — fishing skill requirements on the world map.
  Continent: each zone labeled with the minimum skill to cast.
  Zone: a banner with min / no-escape / your skill.
  Color vs you: red below min, yellow until no-escape, green at/above no-escape.
  Classic / Forever waters. Off until QuestRouteDB.fishLevels is enabled.
]]

QuestRouteFishLevels = QuestRouteFishLevels or {}

local MAP_WORLD = 1
local MAP_CONTINENT = 2
local MAP_ZONE = 3

-- { minCast, noEscape }. noEscape ≈ min + 95 (Classic).
-- Keys cover Forever retail-style ids and Classic Era 14xx ids.
local FISH = {
	-- Cities
	[84] = { 1, 96 }, [87] = { 1, 96 }, [85] = { 1, 96 }, [88] = { 1, 96 },
	[89] = { 1, 96 }, [90] = { 1, 96 },
	[1453] = { 1, 96 }, [1455] = { 1, 96 }, [1454] = { 1, 96 },
	[1456] = { 1, 96 }, [1457] = { 1, 96 }, [1458] = { 1, 96 },

	-- Tier 1 — min 1
	[1] = { 1, 96 }, -- Durotar
	[7] = { 1, 96 }, -- Mulgore
	[37] = { 1, 96 }, -- Elwynn
	[27] = { 1, 96 }, -- Dun Morogh
	[57] = { 1, 96 }, -- Teldrassil
	[18] = { 1, 96 }, -- Tirisfal
	[10] = { 1, 96 }, -- Barrens / N. Barrens
	[199] = { 1, 96 }, -- S. Barrens
	[62] = { 1, 96 }, -- Darkshore
	[48] = { 1, 96 }, -- Loch Modan
	[21] = { 1, 96 }, -- Silverpine
	[52] = { 1, 96 }, -- Westfall
	[1411] = { 1, 96 }, [1412] = { 1, 96 }, [1413] = { 1, 96 },
	[1420] = { 1, 96 }, [1421] = { 1, 96 }, [1426] = { 1, 96 },
	[1429] = { 1, 96 }, [1432] = { 1, 96 }, [1436] = { 1, 96 },
	[1438] = { 1, 96 }, [1439] = { 1, 96 },

	-- Tier 2 — min 55
	[63] = { 55, 150 }, -- Ashenvale
	[47] = { 55, 150 }, -- Duskwood
	[25] = { 55, 150 }, -- Hillsbrad
	[49] = { 55, 150 }, -- Redridge
	[65] = { 55, 150 }, -- Stonetalon
	[56] = { 55, 150 }, -- Wetlands
	[1440] = { 55, 150 }, [1431] = { 55, 150 }, [1424] = { 55, 150 },
	[1433] = { 55, 150 }, [1442] = { 55, 150 }, [1437] = { 55, 150 },

	-- Tier 3 — min 130
	[1416] = { 130, 225 }, -- Alterac (classic)
	[14] = { 130, 225 }, -- Arathi
	[66] = { 130, 225 }, -- Desolace
	[70] = { 130, 225 }, -- Dustwallow
	[50] = { 130, 225 }, -- N. Stranglethorn
	[210] = { 130, 225 }, -- Cape of Stranglethorn
	[224] = { 130, 225 }, -- Stranglethorn Vale
	[51] = { 130, 225 }, -- Swamp of Sorrows
	[64] = { 130, 225 }, -- Thousand Needles
	[1417] = { 130, 225 }, [1443] = { 130, 225 }, [1445] = { 130, 225 },
	[1434] = { 130, 225 }, [1435] = { 130, 225 }, [1441] = { 130, 225 },

	-- Tier 4 — min 205
	[76] = { 205, 300 }, -- Azshara (main)
	[77] = { 205, 300 }, -- Felwood
	[69] = { 205, 300 }, -- Feralas (main)
	[80] = { 205, 300 }, -- Moonglade
	[71] = { 205, 300 }, -- Tanaris
	[26] = { 205, 300 }, -- Hinterlands
	[78] = { 205, 300 }, -- Un'Goro
	[22] = { 205, 300 }, -- Western Plaguelands
	[1447] = { 205, 300 }, [1448] = { 205, 300 }, [1444] = { 205, 300 },
	[1450] = { 205, 300 }, [1446] = { 205, 300 }, [1425] = { 205, 300 },
	[1449] = { 205, 300 }, [1422] = { 205, 300 },

	-- Tier 5 — min 330
	[36] = { 330, 425 }, -- Burning Steppes
	[42] = { 330, 425 }, -- Deadwind
	[23] = { 330, 425 }, -- Eastern Plaguelands
	[81] = { 330, 425 }, -- Silithus
	[83] = { 330, 425 }, -- Winterspring
	[1428] = { 330, 425 }, [1430] = { 330, 425 }, [1423] = { 330, 425 },
	[1451] = { 330, 425 }, [1452] = { 330, 425 },

	-- Forever zones (uiMapId from QuestieDB)
	[2521] = { 1, 96 }, -- Zephras Isle
	[2524] = { 1, 96 }, -- Darkspear Islands
	[2548] = { 130, 225 }, -- Riverglades (Tavern: cast ~126 / no-escape 225)
	[2482] = { 330, 425 }, -- Mount Hyjal
	[2652] = { 205, 300 }, -- Shen'dralas (mid–high; unverified)
}

-- Name fallback when Forever assigns a map id we have not listed yet.
local FISH_NAME = {
	["zephras isle"] = { 1, 96 },
	["darkspear islands"] = { 1, 96 },
	["riverglades"] = { 130, 225 },
	["mount hyjal"] = { 330, 425 },
	["hyjal"] = { 330, 425 },
	["shen'dralas"] = { 205, 300 },
	["shendralas"] = { 205, 300 },
}

local labels = {}
local usedLabels = 0
local banner
local lastSig
local watch
local acc = 0
local nameCache = {} -- [mapID] = fish table or false

local function Enabled()
	return type(QuestRouteDB) == "table" and QuestRouteDB.fishLevels == true
end

local function Canvas()
	if not WorldMapFrame then return nil end
	if WorldMapFrame.ScrollContainer and WorldMapFrame.ScrollContainer.GetCanvas then
		local c = WorldMapFrame.ScrollContainer:GetCanvas()
		if c then return c end
	end
	if WorldMapFrame.GetCanvas then
		return WorldMapFrame:GetCanvas()
	end
	return nil
end

local function FishFor(mapID)
	mapID = tonumber(mapID)
	if not mapID then return nil end
	local hit = FISH[mapID]
	if hit then return hit end
	if nameCache[mapID] ~= nil then
		return nameCache[mapID] or nil
	end
	local name
	if C_Map and C_Map.GetMapInfo then
		local ok, info = pcall(C_Map.GetMapInfo, mapID)
		if ok and type(info) == "table" and type(info.name) == "string" then
			name = info.name:lower()
		end
	end
	local byName = name and FISH_NAME[name]
	nameCache[mapID] = byName or false
	if byName then
		FISH[mapID] = byName -- remember for continent labels
	end
	return byName
end

local function GetFishingSkill()
	if GetProfessions and GetProfessionInfo then
		local ok, _p1, _p2, _arch, fishing = pcall(GetProfessions)
		if ok and type(fishing) == "number" and fishing > 0 then
			local okInfo, _name, _icon, rank, _max, _num, _offset, _skillLine, _rankMod, skillModifier =
				pcall(GetProfessionInfo, fishing)
			if okInfo and type(rank) == "number" then
				return rank + (tonumber(skillModifier) or tonumber(_rankMod) or 0), rank
			end
		end
	end
	if GetNumSkillLines and GetSkillLineInfo then
		local want = PROFESSIONS_FISHING or "Fishing"
		local n = GetNumSkillLines() or 0
		for i = 1, n do
			local ok, name, header, _t, rank, _temp, modifier = pcall(GetSkillLineInfo, i)
			if ok and not header and type(name) == "string" and type(rank) == "number" then
				if name == want or name:lower():find("fish", 1, true) then
					return rank + (tonumber(modifier) or 0), rank
				end
			end
		end
	end
	return 0, 0
end

local function FishColor(minCast, noEscape, skill)
	if skill < minCast then return 1, 0.25, 0.25 end
	if skill < noEscape then return 1, 0.85, 0.20 end
	return 0.30, 0.85, 0.40
end

local function Clear()
	for i = 1, usedLabels do
		local f = labels[i]
		if f then f:Hide() end
	end
	usedLabels = 0
	if banner then banner:Hide() end
end

local function AddLabel(canvas, x, y, text, r, g, b, size)
	usedLabels = usedLabels + 1
	local frame = labels[usedLabels]
	if not frame then
		frame = CreateFrame("Frame", nil, canvas)
		frame:SetSize(80, 18)
		local fs = frame:CreateFontString(nil, "OVERLAY")
		frame.fs = fs
		labels[usedLabels] = frame
	elseif frame:GetParent() ~= canvas then
		frame:SetParent(canvas)
	end
	local fs = frame.fs
	local fontOk = pcall(fs.SetFont, fs, "Fonts\\FRIZQT__.TTF", size or 12, "OUTLINE")
	if not fontOk then
		fs:SetFontObject(GameFontHighlightSmall)
	end
	fs:ClearAllPoints()
	fs:SetPoint("CENTER")
	fs:SetText(text)
	fs:SetTextColor(r, g, b)
	local cw, ch = canvas:GetWidth(), canvas:GetHeight()
	frame:ClearAllPoints()
	frame:SetPoint("CENTER", canvas, "TOPLEFT", x * cw, -y * ch)
	frame:Show()
end

local function MapRect(childID, parentID)
	if not C_Map or not C_Map.GetMapRectOnMap then return nil end
	local ok, minX, maxX, minY, maxY = pcall(C_Map.GetMapRectOnMap, childID, parentID)
	if not ok or type(minX) ~= "number" then return nil end
	if maxX - minX < 0.012 or maxY - minY < 0.012 then return nil end
	local area = (maxX - minX) * (maxY - minY)
	if area > 0.72 then return nil end
	return minX, maxX, minY, maxY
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

local function MapAnchor()
	local canvas = Canvas()
	if canvas then return canvas end
	if WorldMapFrame and WorldMapFrame.ScrollContainer then
		return WorldMapFrame.ScrollContainer
	end
	return WorldMapFrame
end

local function EnsureBanner(parent)
	if banner and banner:GetParent() == parent then return banner end
	if banner then banner:Hide() end
	banner = CreateFrame("Frame", nil, parent)
	banner:SetSize(280, 22)
	banner:SetFrameLevel((parent.GetFrameLevel and parent:GetFrameLevel() or 1) + 50)
	local bg = banner:CreateTexture(nil, "BACKGROUND")
	bg:SetAllPoints()
	bg:SetColorTexture(BurroSkin.bg[1], BurroSkin.bg[2], BurroSkin.bg[3], 0.92)
	banner.bg = bg
	local fs = banner:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
	fs:SetPoint("RIGHT", -6, 0)
	fs:SetJustifyH("RIGHT")
	BurroSkin.Ink(fs, "text")
	banner.fs = fs
	banner:Hide()
	return banner
end

local function ShowZoneBanner(mapID)
	local fish = FishFor(mapID)
	local anchor = MapAnchor()
	if not fish or not anchor then
		if banner then banner:Hide() end
		return
	end
	local b = EnsureBanner(anchor)
	b:ClearAllPoints()
	b:SetPoint("BOTTOMRIGHT", anchor, "BOTTOMRIGHT", -10, 10)
	local skill = GetFishingSkill()
	local minCast, noEscape = fish[1], fish[2]
	local r, g, colB = FishColor(minCast, noEscape, skill)
	b.fs:SetTextColor(r, g, colB)
	if skill <= 0 then
		b.fs:SetText(string.format("Fishing  min %d  ·  no escape %d  ·  you —", minCast, noEscape))
	else
		b.fs:SetText(string.format("Fishing  min %d  ·  no escape %d  ·  you %d", minCast, noEscape, skill))
	end
	b:SetWidth(math.max(200, (b.fs:GetStringWidth() or 180) + 16))
	b:Show()
end

local function DrawContinent(mapID, canvas)
	if not C_Map.GetMapChildrenInfo then return false end
	local ok, children = pcall(C_Map.GetMapChildrenInfo, mapID, ZoneType(), true)
	if not ok or type(children) ~= "table" then return false end
	local skill = GetFishingSkill()
	local drew = false
	for i = 1, #children do
		local child = children[i]
		local childID = child and (child.mapID or child.mapId)
		local childType = child and child.mapType
		if childID and childID ~= mapID and (childType == nil or childType == ZoneType() or childType == MAP_ZONE) then
			local fish = FishFor(childID)
			local minX, maxX, minY, maxY = MapRect(childID, mapID)
			if fish and minX then
				local r, g, b = FishColor(fish[1], fish[2], skill)
				AddLabel(canvas, (minX + maxX) / 2, (minY + maxY) / 2, tostring(fish[1]), r, g, b, 13)
				drew = true
			end
		end
	end
	return drew
end

function QuestRouteFishLevels.Pump()
	if not WorldMapFrame or not WorldMapFrame:IsShown() or not Enabled() then
		Clear()
		return
	end
	local mapID = WorldMapFrame.GetMapID and WorldMapFrame:GetMapID()
	local canvas = Canvas()
	if not mapID or not canvas then
		Clear()
		return
	end
	local info = C_Map and C_Map.GetMapInfo and C_Map.GetMapInfo(mapID)
	local mapType = info and info.mapType
	local skill = GetFishingSkill()
	local sig = table.concat({ tostring(mapID), tostring(skill), "fish" }, ":")
	if sig == lastSig then return end
	lastSig = sig
	Clear()
	if IsBroad(mapType) then
		DrawContinent(mapID, canvas)
	else
		ShowZoneBanner(mapID)
	end
end

function QuestRouteFishLevels.Refresh()
	lastSig = nil
	QuestRouteFishLevels.Pump()
end

local function EnsureWatch()
	if watch or not WorldMapFrame then return end
	watch = CreateFrame("Frame", nil, WorldMapFrame)
	watch:SetScript("OnUpdate", function(_, elapsed)
		acc = acc + (elapsed or 0)
		if acc < 0.35 then return end
		acc = 0
		QuestRouteFishLevels.Pump()
	end)
	if WorldMapFrame.HookScript then
		WorldMapFrame:HookScript("OnShow", function()
			lastSig = nil
		end)
		WorldMapFrame:HookScript("OnHide", function()
			Clear()
			lastSig = nil
		end)
	end
end

local events = CreateFrame("Frame")
events:RegisterEvent("PLAYER_LOGIN")
events:RegisterEvent("ADDON_LOADED")
events:RegisterEvent("SKILL_LINES_CHANGED")
pcall(function() events:RegisterEvent("CHAT_MSG_SKILL") end)

events:SetScript("OnEvent", function(_, event, name)
	if event == "ADDON_LOADED" and name ~= "Blizzard_WorldMap" then return end
	EnsureWatch()
	if event == "SKILL_LINES_CHANGED" or event == "CHAT_MSG_SKILL" then
		QuestRouteFishLevels.Refresh()
	end
end)
