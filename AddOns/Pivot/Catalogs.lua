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
