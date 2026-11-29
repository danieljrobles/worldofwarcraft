--[[
  Walk vs fly travel estimator for Quest Route.
  Learns flight points when you open a flight master's map; uses static
  coords (refined when you stand at a node). Picks min(walk, fly+overhead).
]]

local Flight = {}
QuestRouteFlight = Flight

-- Tunables (yards / time-equivalent yards)
local HUB_RADIUS = 900          -- soft preference: prefer hubs near the objective
local HUB_MAX = 12000           -- still consider a far hub if it's the closest learned one
local FLY_SPEED = 3.2           -- flight yards count as walkYards / FLY_SPEED
local FLY_OVERHEAD = 200        -- jog to FP + takeoff/landing tax
local SAME_NODE_SLACK = 120     -- treat "already at hub" if this close

local function EnsureLearned()
	QuestRouteDB = QuestRouteDB or {}
	QuestRouteDB.learned = QuestRouteDB.learned or {}
	QuestRouteDB.nodePos = QuestRouteDB.nodePos or {}
end

local function PlayerFaction()
	local f = UnitFactionGroup("player")
	if f == "Alliance" then return "A" end
	if f == "Horde" then return "H" end
	return "B"
end

local function FactionOk(node)
	local pf = PlayerFaction()
	return node.faction == "B" or node.faction == pf
end

function Flight.GetHBD()
	if LibStub then
		local hbd = LibStub("HereBeDragons-2.0", true)
		if hbd then return hbd end
	end
	-- Questie embeds HBD as a loader module sometimes
	if QuestieLoader then
		local ok, hbd = pcall(function() return QuestieLoader:ImportModule("HBD") end)
		if ok and hbd then return hbd end
	end
	return nil
end

local function SafeNum(v)
	if type(v) ~= "number" then return nil end
	if issecretvalue and issecretvalue(v) then return nil end
	return v
end

--- World position from uiMapId + percent coords (0–100).
function Flight.WorldFromMap(mapId, x, y)
	local HBD = Flight.GetHBD()
	if not HBD or not mapId or not x or not y then return nil end
	local wx, wy, instance = HBD:GetWorldCoordinatesFromZone(x / 100, y / 100, mapId)
	wx, wy = SafeNum(wx), SafeNum(wy)
	if not wx or not wy then return nil end
	return { x = wx, y = wy, instance = instance, map = mapId, mx = x, my = y }
end

function Flight.PlayerWorld()
	local HBD = Flight.GetHBD()
	if HBD then
		local x, y, instance = HBD:GetPlayerWorldPosition()
		x, y = SafeNum(x), SafeNum(y)
		if x and y then
			return { x = x, y = y, instance = instance }
		end
	end
	-- Fallback: current map position
	if C_Map and C_Map.GetBestMapForUnit and C_Map.GetPlayerMapPosition then
		local map = C_Map.GetBestMapForUnit("player")
		local pos = map and C_Map.GetPlayerMapPosition(map, "player")
		if map and pos then
			local px, py = pos:GetXY()
			px, py = SafeNum(px), SafeNum(py)
			if px and py then
				return Flight.WorldFromMap(map, px * 100, py * 100)
			end
		end
	end
	return nil
end

function Flight.Distance(a, b)
	if not a or not b then return nil end
	if a.instance and b.instance and a.instance ~= b.instance then
		return nil -- different continent / instance: no taxi bridge here
	end
	local HBD = Flight.GetHBD()
	if HBD and HBD.GetWorldDistance and a.instance then
		local d = HBD:GetWorldDistance(a.instance, a.x, a.y, b.x, b.y)
		return SafeNum(d)
	end
	local dx, dy = a.x - b.x, a.y - b.y
	return math.sqrt(dx * dx + dy * dy)
end

local function NodeWorld(node)
	EnsureLearned()
	local ov = QuestRouteDB.nodePos[node.id]
	if ov and ov.map and ov.x and ov.y then
		return Flight.WorldFromMap(ov.map, ov.x, ov.y)
	end
	return Flight.WorldFromMap(node.map, node.x, node.y)
end

local function MatchTaxiName(taxiName, node)
	if not taxiName or not node.taxi then return false end
	return taxiName:lower():find(node.taxi:lower(), 1, true) ~= nil
end

function Flight.FindNodeByTaxiName(taxiName)
	for _, node in ipairs(QuestRouteFlightData or {}) do
		if FactionOk(node) and MatchTaxiName(taxiName, node) then
			return node
		end
	end
	return nil
end

function Flight.IsLearned(nodeId)
	EnsureLearned()
	return QuestRouteDB.learned[nodeId] == true
end

function Flight.MarkLearned(nodeId)
	EnsureLearned()
	QuestRouteDB.learned[nodeId] = true
end

function Flight.SaveNodePos(nodeId, mapId, x, y)
	EnsureLearned()
	QuestRouteDB.nodePos[nodeId] = { map = mapId, x = x, y = y }
end

--- Call while the taxi map is open.
--- Returns newlyLearned count (0 if everything was already known) + current node.
function Flight.LearnFromTaxiMap()
	EnsureLearned()
	if not NumTaxiNodes then return 0 end
	local n = NumTaxiNodes() or 0
	local newly = 0
	local player = Flight.PlayerWorld()
	local bestCurrent

	for i = 1, n do
		local name = TaxiNodeName and TaxiNodeName(i)
		local node = name and Flight.FindNodeByTaxiName(name)
		local typ = TaxiNodeGetType and TaxiNodeGetType(i)
		if node then
			local was = Flight.IsLearned(node.id)
			Flight.MarkLearned(node.id)
			if not was then newly = newly + 1 end
			if typ == "CURRENT" and player then
				-- Prefer live standing position for the FP you're at.
				if C_Map and C_Map.GetBestMapForUnit then
					local map = C_Map.GetBestMapForUnit("player")
					local pos = map and C_Map.GetPlayerMapPosition(map, "player")
					if map and pos then
						local px, py = pos:GetXY()
						px, py = SafeNum(px), SafeNum(py)
						if px and py then
							Flight.SaveNodePos(node.id, map, px * 100, py * 100)
						end
					end
				end
				bestCurrent = node
			end
		elseif typ == "CURRENT" and player and name then
			-- Unknown Forever FP: synthesize a dynamic node slot by name hash
			local id = "dyn:" .. name:gsub("%s+", "_"):lower()
			QuestRouteFlightData = QuestRouteFlightData or {}
			local exists
			for _, n2 in ipairs(QuestRouteFlightData) do
				if n2.id == id then exists = n2 break end
			end
			if not exists then
				exists = { id = id, taxi = name, faction = PlayerFaction(), map = 0, x = 0, y = 0, dynamic = true }
				QuestRouteFlightData[#QuestRouteFlightData + 1] = exists
			end
			local was = Flight.IsLearned(id)
			Flight.MarkLearned(id)
			if not was then newly = newly + 1 end
			if C_Map and C_Map.GetBestMapForUnit then
				local map = C_Map.GetBestMapForUnit("player")
				local pos = map and C_Map.GetPlayerMapPosition(map, "player")
				if map and pos then
					local px, py = pos:GetXY()
					px, py = SafeNum(px), SafeNum(py)
					if px and py then
						exists.map, exists.x, exists.y = map, px * 100, py * 100
						Flight.SaveNodePos(id, map, px * 100, py * 100)
					end
				end
			end
			bestCurrent = exists
		end
	end
	return newly, bestCurrent
end

local function IterLearnedNodes()
	EnsureLearned()
	local list = {}
	for _, node in ipairs(QuestRouteFlightData or {}) do
		if FactionOk(node) and Flight.IsLearned(node.id) then
			local w = NodeWorld(node)
			if w then
				list[#list + 1] = { node = node, world = w }
			end
		end
	end
	return list
end

local function NearestLearned(world, maxDist)
	local best, bestD
	for _, entry in ipairs(IterLearnedNodes()) do
		local d = Flight.Distance(world, entry.world)
		if d and (not maxDist or d <= maxDist) and (not bestD or d < bestD) then
			bestD = d
			best = entry
		end
	end
	return best, bestD
end

--- Compare walk vs fly for playerWorld → objectiveWorld.
--- Returns { mode="walk"|"fly", yards=, via=, departName=, arriveName=, walkYards=, flyYards=,
---   usefulFly=, plan=, arriveYards=, departYards=, sameHub= }
function Flight.Estimate(playerWorld, objectiveWorld)
	if not playerWorld or not objectiveWorld then
		return { mode = "walk", yards = nil }
	end

	local walk = Flight.Distance(playerWorld, objectiveWorld)
	local result = {
		mode = "walk",
		yards = walk,
		walkYards = walk,
		usefulFly = false,
	}

	local learned = IterLearnedNodes()
	if #learned == 0 or not walk then
		return result
	end

	local depart, departD = NearestLearned(playerWorld, nil)
	-- Prefer a hub near the objective (e.g. Rebel Camp for north STV, not Stormwind).
	local arrive, arriveD = NearestLearned(objectiveWorld, HUB_RADIUS)
	if not arrive then
		arrive, arriveD = NearestLearned(objectiveWorld, HUB_MAX)
	end
	if not depart or not arrive or not departD or not arriveD then
		return result
	end

	-- Landing pad farther from the objective than you already are = useless hub
	if arriveD >= walk then
		return result
	end

	result.departName = depart.node.taxi
	result.arriveName = arrive.node.taxi
	result.departYards = departD
	result.arriveYards = arriveD
	result.sameHub = depart.node.id == arrive.node.id

	-- Same hub is never a flight shortcut (e.g. "via Stormwind" while you're in Darkshire
	-- going to north STV). Just note the nearest FP; walk straight.
	if result.sameHub then
		result.nearestHubName = arrive.node.taxi
		result.nearestHubYards = arriveD
		return result
	end

	local air = Flight.Distance(depart.world, arrive.world)
	if not air then
		return result
	end

	local fly = departD + FLY_OVERHEAD + (air / FLY_SPEED) + arriveD
	result.flyYards = fly
	result.plan = string.format(
		"Fly %s → %s, then walk %.0f yd",
		depart.node.taxi,
		arrive.node.taxi,
		arriveD
	)

	-- Real multi-hub fly only — and only when it beats walking.
	-- Don't advertise a landing that still leaves a huge walk vs just hoofing it.
	local landingOk = arriveD <= math.max(1800, walk * 0.55)
	local preferFly = landingOk and fly < walk * 0.95
	if not preferFly and landingOk and walk > 3500 and arriveD < walk * 0.4 and fly < walk then
		preferFly = true
	end

	if preferFly then
		result.mode = "fly"
		result.yards = fly
		result.via = result.plan
		result.usefulFly = true
	elseif landingOk and fly < walk then
		-- Slightly worse or close: still a valid alternative to show
		result.usefulFly = true
	end

	return result
end

function Flight.LearnedCount()
	EnsureLearned()
	local n = 0
	for _ in pairs(QuestRouteDB.learned) do n = n + 1 end
	return n
end

--- Closest learned flight hub to a world point (optional maxDist).
function Flight.NearestHub(world, maxDist)
	return NearestLearned(world, maxDist)
end

--- True when standing at / next to a learned flight master.
function Flight.AtHub(world, radius)
	radius = radius or 700
	local hub, dist = NearestLearned(world, radius)
	if hub and dist then
		return true, hub, dist
	end
	return false, nil, nil
end

function Flight.HUB_RADIUS() return HUB_RADIUS end
function Flight.HUB_MAX() return HUB_MAX end
