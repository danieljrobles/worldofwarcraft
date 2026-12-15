-- Catalogs turn an All The Things slice into flat rows.
-- A row is a leaf: a name, a done flag, the ATT object, and one field per pivot.
-- The next catalog calls Pivot.AddCatalog. The next done-check is another source
-- on that catalog (ATT's flag today, an achievement checklist later).

local SKIP_NAME = {
	Exploration = true,
	["All The Things"] = true,
	["AllTheThings"] = true,
}

local function App()
	return _G.AllTheThings
end

local function Plain(text)
	if type(text) ~= "string" then return nil end
	text = text:gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", "")
	text = text:gsub("^%s+", ""):gsub("%s+$", "")
	if text == "" or SKIP_NAME[text] then return nil end
	return text
end

local function Field(group, key)
	if type(group) ~= "table" then return nil end
	local ok, value = pcall(function() return group[key] end)
	if ok then return value end
end

local function MapKind(mapID)
	if not mapID or not C_Map or not C_Map.GetMapInfo then return nil end
	local ok, info = pcall(C_Map.GetMapInfo, mapID)
	if not ok or type(info) ~= "table" then return nil end
	local kind = info.mapType
	if kind == 1 then return "world" end
	if kind == 2 then return "continent" end
	if Enum and Enum.UIMapType then
		if kind == Enum.UIMapType.World then return "world" end
		if kind == Enum.UIMapType.Continent then return "continent" end
	end
	return "zone"
end

local function PlaceName(node)
	local name = Plain(Field(node, "text")) or Plain(Field(node, "name"))
	if name then return name end
	local mapID = Field(node, "mapID")
	if type(mapID) == "number" and C_Map and C_Map.GetMapInfo then
		local ok, info = pcall(C_Map.GetMapInfo, mapID)
		if ok and type(info) == "table" then return Plain(info.name) end
	end
end

-- Nearest real map is the zone. The continent is the next map of that kind.
-- A header that is only the catalog folder is skipped. If a node has no
-- continent, the next named group above the zone stands in for it.
local function Place(ancestors)
	local zone, continent
	for i = #ancestors, 1, -1 do
		local node = ancestors[i]
		if Field(node, "headerID") ~= -30 then
			local name = PlaceName(node)
			local mapID = Field(node, "mapID")
			if type(mapID) ~= "number" then mapID = nil end
			local kind = mapID and MapKind(mapID) or nil
			if name and not zone and kind == "zone" then
				zone = name
			elseif name and not continent and kind == "continent" then
				continent = name
			elseif name and not zone and kind ~= "world" and kind ~= "continent" and (mapID or Field(node, "headerID")) then
				zone = name
			elseif name and zone and not continent and kind ~= "world" then
				continent = name
			end
		end
		if zone and continent then break end
	end
	return zone or "Unknown", continent or "Unknown"
end

local function AreaName(group, id)
	local name = Plain(Field(group, "text")) or Plain(Field(group, "name"))
	if not name and C_Map and C_Map.GetAreaInfo then
		local ok, info = pcall(C_Map.GetAreaInfo, id)
		if ok then name = Plain(info) end
	end
	return name or ("Area " .. tostring(id))
end

-- ATT's collected flag is the map-exploration cache. On this client that cache
-- often stays empty after you discover a place. The explore achievement
-- criteria nested under the area is the flag the game actually flips.
local function CriteriaDone(group)
	if not GetAchievementCriteriaInfoByID then return false end
	local kids = Field(group, "g")
	if type(kids) ~= "table" then return false end
	for i = 1, #kids do
		local child = kids[i]
		if type(child) == "table" then
			local criteriaID = Field(child, "criteriaID")
			local achID = Field(child, "achID") or Field(child, "achievementID")
			if type(criteriaID) == "number" and type(achID) == "number" then
				local ok, _, _, completed = pcall(GetAchievementCriteriaInfoByID, achID, criteriaID)
				if ok and completed then return true end
			end
		end
	end
	return false
end

local function IsDone(group)
	if Field(group, "collected") then return true end
	return CriteriaDone(group)
end

local function Touch(rows, onlyName)
	if type(rows) ~= "table" then return end
	local want
	if type(onlyName) == "string" and onlyName ~= "" then
		want = string.lower(onlyName)
	end
	for i = 1, #rows do
		local row = rows[i]
		if row and not row.done and row.ref then
			local name = string.lower(row.area or row.name or "")
			if not want or name == want then
				row.done = IsDone(row.ref)
			end
		end
	end
end

local function Score(zone, continent)
	local score = 0
	if zone ~= "Unknown" then score = score + 2 end
	if continent ~= "Unknown" then score = score + 1 end
	return score
end

local function LoadExploration(done)
	local app = App()
	if not app or not app.GetDatabaseRoot then
		done(nil, "waiting")
		return
	end
	local root = app:GetDatabaseRoot()
	if type(root) ~= "table" or type(root.g) ~= "table" then
		done(nil, "waiting")
		return
	end
	local job = {
		stack = { { group = root, kids = root.g, i = 1 } },
		best = {},
	}
	local function finish()
		local rows = {}
		for _, row in pairs(job.best) do
			rows[#rows + 1] = row
		end
		done(rows, "ready")
	end
	local function step()
		local budget = 4000
		while budget > 0 and #job.stack > 0 do
			local frame = job.stack[#job.stack]
			local kids = frame.kids
			if frame.i > #kids then
				job.stack[#job.stack] = nil
			else
				local child = kids[frame.i]
				frame.i = frame.i + 1
				budget = budget - 1
				if type(child) == "table" and not Field(child, "IgnoreBuildRequests") then
					local seen = false
					for s = 1, #job.stack do
						if job.stack[s].group == child then
							seen = true
							break
						end
					end
					if not seen then
						local id = Field(child, "explorationID")
						if type(id) == "number" then
							local ancestors = {}
							for s = 1, #job.stack do
								ancestors[#ancestors + 1] = job.stack[s].group
							end
							local zone, continent = Place(ancestors)
							local rank = Score(zone, continent)
							local prev = job.best[id]
							if not prev or rank > prev.rank then
								local area = AreaName(child, id)
								job.best[id] = {
									id = id,
									name = area,
									area = area,
									zone = zone,
									continent = continent,
									done = IsDone(child),
									ref = child,
									rank = rank,
								}
							end
						end
						local kidsOf = Field(child, "g")
						if type(kidsOf) == "table" and #kidsOf > 0 and #job.stack < 24 then
							job.stack[#job.stack + 1] = { group = child, kids = kidsOf, i = 1 }
						end
					end
				end
			end
		end
		if #job.stack > 0 then
			if C_Timer and C_Timer.After then
				C_Timer.After(0, step)
			else
				finish()
			end
		else
			finish()
		end
	end
	step()
end

Pivot.AddCatalog({
	key = "exploration",
	label = "Exploration",
	-- Who marks a leaf done. The explore achievement criteria, then ATT's cache.
	source = "criteria",
	refresh = Touch,
	pivots = {
		{ key = "continent", label = "Continent" },
		{ key = "zone", label = "Zone" },
		{ key = "area", label = "Area" },
	},
	load = LoadExploration,
})

-- A vendor that sells an item is the NPC whose symlink selects that itemID.
-- The search box names the item. The rows are the stalls that stock it, nearest first.

local function Dragons()
	if not LibStub then return end
	local ok, lib = pcall(LibStub, "HereBeDragons-2.0", true)
	if ok then return lib end
end

local function MapName(mapID)
	if not mapID or not C_Map or not C_Map.GetMapInfo then return "Unknown" end
	local ok, info = pcall(C_Map.GetMapInfo, mapID)
	if ok and type(info) == "table" then return Plain(info.name) or "Unknown" end
	return "Unknown"
end

local function ContinentOf(mapID)
	if not mapID or not C_Map or not C_Map.GetMapInfo then return "Unknown" end
	local ok, info = pcall(C_Map.GetMapInfo, mapID)
	if not ok or type(info) ~= "table" then return "Unknown" end
	local parent = info.parentMapID
	if type(parent) == "number" then
		local okParent, up = pcall(C_Map.GetMapInfo, parent)
		if okParent and type(up) == "table" then return Plain(up.name) or "Unknown" end
	end
	return "Unknown"
end

local function Friendly(faction)
	if faction ~= 1 and faction ~= 2 then return true end
	local side = UnitFactionGroup and UnitFactionGroup("player")
	if side == "Horde" then return faction == 1 end
	if side == "Alliance" then return faction == 2 end
	return true
end

local function NpcName(group, npcID)
	local name = Plain(Field(group, "name")) or Plain(Field(group, "text"))
	if name then return name end
	local tree = _G.ItemTree
	local graph = tree and tree.Graph
	if graph and type(graph.Name) == "function" and type(npcID) == "number" then
		local ok, got = pcall(graph.Name, "npc:" .. npcID)
		if ok and type(got) == "string" and got ~= "" then return got end
	end
	if type(npcID) == "number" then return "NPC " .. npcID end
	return "Vendor"
end

local function CoordsOf(group)
	local here = group
	local guard = 0
	while type(here) == "table" and guard < 8 do
		local coords = Field(here, "coords")
		if type(coords) == "table" then return coords, here end
		here = Field(here, "parent")
		guard = guard + 1
	end
end

local function Centroid(list)
	if type(list) ~= "table" then return end
	local n, sx, sy = 0, 0, 0
	for i = 1, #list do
		local spot = list[i]
		if type(spot) == "table" then
			local x, y = tonumber(spot[1]), tonumber(spot[2])
			if x and y then
				sx, sy, n = sx + x, sy + y, n + 1
			end
		end
	end
	if n == 0 then return end
	return sx / n, sy / n
end

local function Yards(map, x, y, hbd, px, py, instance)
	if not hbd or not px or not x or not y then return end
	if x > 1 then x = x / 100 end
	if y > 1 then y = y / 100 end
	local wx, wy, inst = hbd:GetWorldCoordinatesFromZone(x, y, map)
	if not wx then return end
	if instance and inst and inst ~= instance then return end
	local dx, dy = wx - px, wy - py
	return (dx * dx + dy * dy) ^ 0.5
end

local function NameHit(lower, query)
	local any = false
	for word in string.gmatch(string.lower(query), "%S+") do
		any = true
		local stem = word
		if stem:sub(-1) == "s" and #stem > 3 then stem = stem:sub(1, -2) end
		if not string.find(lower, word, 1, true) and not string.find(lower, stem, 1, true) then
			return false
		end
	end
	return any
end

local function ItemHits(query)
	local tree = _G.ItemTree
	local data = tree and tree.Data
	if not data or type(data.NameIndex) ~= "function" then return nil, "names" end
	local ok, entries = pcall(data.NameIndex, data)
	if not ok or type(entries) ~= "table" then return nil, "names" end
	local hits = {}
	for i = 1, #entries do
		local row = entries[i]
		local lower = row and (row.lower or (type(row.name) == "string" and string.lower(row.name)))
		if type(row) == "table" and type(row.id) == "number" and type(lower) == "string" and NameHit(lower, query) then
			hits[row.id] = row.name
		end
	end
	return hits
end

local function Sellers(app, itemID)
	if app.GetRawFieldContainer and not app.GetRawFieldContainer("itemIDRef") then
		return nil
	end
	if app.GetRawField then
		return app.GetRawField("itemIDRef", itemID) or {}
	end
	if app.SearchForField then
		return app.SearchForField("itemIDRef", itemID) or {}
	end
	return {}
end

local function LoadItems(done, query)
	if type(query) ~= "string" or #query:gsub("%s", "") < 2 then
		done({}, "prompt")
		return
	end
	local app = App()
	if not app or not app.GetDatabaseRoot then
		done(nil, "waiting")
		return
	end
	local hits, why = ItemHits(query)
	if not hits then
		done(nil, why or "names")
		return
	end
	local hbd = Dragons()
	local px, py, instance
	if hbd and hbd.GetPlayerWorldPosition then
		px, py, instance = hbd:GetPlayerWorldPosition()
	end
	local rows, seen = {}, {}
	local waiting = false
	for itemID, itemName in pairs(hits) do
		local groups = Sellers(app, itemID)
		if groups == nil then
			waiting = true
			break
		end
		for i = 1, #groups do
			local group = groups[i]
			local faction = Field(group, "r")
			if Friendly(faction) then
				local coords, owner = CoordsOf(group)
				if coords and owner then
					local npcID = Field(owner, "npcID") or Field(owner, "creatureID") or Field(group, "npcID")
					local vendor = NpcName(owner, npcID)
					for map, list in pairs(coords) do
						map = tonumber(map) or map
						if type(map) == "number" and type(list) == "table" then
							local key = tostring(npcID or vendor) .. ":" .. map .. ":" .. itemID
							if not seen[key] then
								seen[key] = true
								local x, y = Centroid(list)
								local zone = MapName(map)
								local yards = Yards(map, x, y, hbd, px, py, instance) or 999999
								local spot = itemName .. " · " .. vendor .. " · " .. zone
								rows[#rows + 1] = {
									id = key,
									name = spot,
									item = itemName,
									zone = zone,
									continent = ContinentOf(map),
									spot = spot,
									area = vendor,
									yards = yards,
									done = false,
									ref = {
										coords = { [map] = list },
										mapID = map,
										npcID = npcID,
										text = spot,
									},
								}
							end
						end
					end
				end
			end
		end
	end
	if waiting then
		done(nil, "waiting")
		return
	end
	table.sort(rows, function(a, b)
		if a.yards ~= b.yards then return a.yards < b.yards end
		return a.spot < b.spot
	end)
	if #rows > 30 then
		for i = #rows, 31, -1 do rows[i] = nil end
	end
	done(rows, "ready")
end

Pivot.AddCatalog({
	key = "items",
	label = "Items",
	searched = true,
	near = true,
	open = "spot",
	openSort = "yards",
	openDir = "asc",
	pivots = {
		{ key = "item", label = "Item" },
		{ key = "zone", label = "Zone" },
		{ key = "spot", label = "Spot" },
	},
	load = LoadItems,
})
