-- Pivot: one table for every All The Things catalog.
-- A catalog supplies leaves. A pivot is which leaf field becomes one row.
-- Exploration is the first catalog. The window does not care which one it is.

Pivot = Pivot or {}

local catalogs = {}
local byKey = {}
local token = 0
local ui
local hooked

local INK = {
	bg = BurroSkin.bg,
	edge = BurroSkin.edge,
	text = BurroSkin.text,
	muted = BurroSkin.muted,
	heading = BurroSkin.heading,
	accent = BurroSkin.accent,
	line = BurroSkin.line,
	chip = BurroSkin.chip,
	green = BurroSkin.green,
}

local function EnsureDB()
	if type(PivotDB) ~= "table" then PivotDB = {} end
	local db = PivotDB
	if type(db.point) ~= "string" then db.point = "CENTER" end
	if type(db.rel) ~= "string" then db.rel = "CENTER" end
	if type(db.x) ~= "number" then db.x = 0 end
	if type(db.y) ~= "number" then db.y = 80 end
	if type(db.w) ~= "number" then db.w = 680 end
	if type(db.h) ~= "number" then db.h = 520 end
	if db.w < 480 then db.w = 480 end
	if db.h < 280 then db.h = 280 end
	if type(db.catalog) ~= "string" then db.catalog = "exploration" end
	if type(db.pivot) ~= "string" then db.pivot = "zone" end
	if type(db.sort) ~= "string" then db.sort = "pct" end
	if db.dir ~= "desc" then db.dir = "asc" end
	if type(db.filters) ~= "table" then db.filters = {} end
	db.hideDone = db.hideDone and true or false
	return db
end

function Pivot.AddCatalog(def)
	if type(def) ~= "table" or type(def.key) ~= "string" then return end
	if byKey[def.key] then return end
	byKey[def.key] = def
	catalogs[#catalogs + 1] = def
end

local function Current()
	local db = EnsureDB()
	return byKey[db.catalog] or catalogs[1]
end

local function PivotIndex(cat)
	local db = EnsureDB()
	local pivots = cat and cat.pivots or {}
	for i = 1, #pivots do
		if pivots[i].key == db.pivot then return i end
	end
	return 1
end

local function Invalidate()
	token = token + 1
	for i = 1, #catalogs do
		catalogs[i].cache = nil
		catalogs[i].loading = nil
	end
	if ui and ui:IsShown() and ui.Refresh then ui.Refresh() end
end

local function TryHook()
	local app = _G.AllTheThings
	if not app or hooked or not app.AddEventHandler then return end
	hooked = true
	app.AddEventHandler("OnRefreshCollections", Invalidate)
	app.AddEventHandler("OnReady", Invalidate)
	app.AddEventHandler("OnStartup", Invalidate)
end

local function Chip(parent, text, width)
	local b = CreateFrame("Button", nil, parent, "BackdropTemplate")
	b:SetSize(width or 72, 20)
	b:SetBackdrop({
		bgFile = "Interface\\Buttons\\WHITE8X8",
		edgeFile = "Interface\\Buttons\\WHITE8X8",
		edgeSize = 1,
	})
	b:SetBackdropColor(INK.chip[1], INK.chip[2], INK.chip[3], 1)
	b:SetBackdropBorderColor(INK.line[1], INK.line[2], INK.line[3], 1)
	local lab = b:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
	lab:SetPoint("CENTER", 0, 0)
	lab:SetText(text or "")
	lab:SetTextColor(INK.text[1], INK.text[2], INK.text[3])
	b.label = lab
	b:SetScript("OnEnter", function(self)
		self:SetBackdropBorderColor(INK.accent[1], INK.accent[2], INK.accent[3], 1)
	end)
	b:SetScript("OnLeave", function(self)
		if self.lit then
			self:SetBackdropBorderColor(INK.accent[1], INK.accent[2], INK.accent[3], 1)
			self.label:SetTextColor(INK.accent[1], INK.accent[2], INK.accent[3])
		else
			self:SetBackdropBorderColor(INK.line[1], INK.line[2], INK.line[3], 1)
			self.label:SetTextColor(INK.muted[1], INK.muted[2], INK.muted[3])
		end
	end)
	return b
end

local function PaintChip(b, on)
	if not b then return end
	b.lit = on and true or false
	if on then
		b:SetBackdropBorderColor(INK.accent[1], INK.accent[2], INK.accent[3], 1)
		b.label:SetTextColor(INK.accent[1], INK.accent[2], INK.accent[3])
	else
		b:SetBackdropBorderColor(INK.line[1], INK.line[2], INK.line[3], 1)
		b.label:SetTextColor(INK.muted[1], INK.muted[2], INK.muted[3])
	end
end

local function OpenInATT(group)
	local app = _G.AllTheThings
	if app and group and app.CreateMiniListForGroup then
		app:CreateMiniListForGroup(group)
	end
end

local function Pass(leaf, query)
	local filters = EnsureDB().filters
	for key, value in pairs(filters) do
		if type(value) == "string" and value ~= "" and leaf[key] ~= value then return false end
	end
	local cat = Current()
	if query and query ~= "" and not (cat and cat.searched) then
		local blob = string.lower((leaf.area or "") .. " " .. (leaf.zone or "") .. " " .. (leaf.continent or "") .. " " .. (leaf.item or "") .. " " .. (leaf.name or ""))
		for word in string.gmatch(string.lower(query), "%S+") do
			if not string.find(blob, word, 1, true) then return false end
		end
	end
	return true
end

local function Before(a, b)
	local db = EnsureDB()
	local key = db.sort
	local desc = db.dir == "desc"
	local function tie()
		if a.name == "Unknown" then return false end
		if b.name == "Unknown" then return true end
		return tostring(a.name) < tostring(b.name)
	end
	if key == "name" or key == nil then
		if a.name == "Unknown" then return false end
		if b.name == "Unknown" then return true end
		if desc then return tostring(a.name) > tostring(b.name) end
		return tostring(a.name) < tostring(b.name)
	end
	local na, nb = tonumber(a[key]) or 0, tonumber(b[key]) or 0
	if na ~= nb then
		if desc then return na > nb end
		return na < nb
	end
	return tie()
end

local function Aggregate(leaves, pivotKey, query)
	local db = EnsureDB()
	local buckets, order = {}, {}
	local doneSum, totalSum = 0, 0
	for i = 1, #leaves do
		local leaf = leaves[i]
		if Pass(leaf, query) then
			totalSum = totalSum + 1
			if leaf.done then doneSum = doneSum + 1 end
			local name = leaf[pivotKey]
			if type(name) ~= "string" or name == "" then name = "Unknown" end
			local bucket = buckets[name]
			if not bucket then
				bucket = { name = name, done = 0, total = 0, ref = leaf.ref, id = leaf.id }
				buckets[name] = bucket
				order[#order + 1] = bucket
			end
			bucket.total = bucket.total + 1
			if leaf.done then bucket.done = bucket.done + 1 end
			if type(leaf.yards) == "number" and (not bucket.yards or leaf.yards < bucket.yards) then
				bucket.yards = leaf.yards
			end
		end
	end
	local shown = {}
	for i = 1, #order do
		local bucket = order[i]
		bucket.pct = bucket.total > 0 and (bucket.done / bucket.total) or 0
		if not db.hideDone or bucket.done < bucket.total then
			shown[#shown + 1] = bucket
		end
	end
	table.sort(shown, Before)
	return shown, doneSum, totalSum
end

local routePins = {}
local routeAt = 0
local soloPins = {}

local function ZoneOpen()
	local zone = EnsureDB().filters.zone
	return type(zone) == "string" and zone ~= "" and zone ~= "Unknown"
end

local function Say(text)
	if DEFAULT_CHAT_FRAME then
		DEFAULT_CHAT_FRAME:AddMessage("|cffffc86ePivot:|r " .. text)
	end
end

local function Dragons()
	if not LibStub then return end
	local ok, lib = pcall(LibStub, "HereBeDragons-2.0", true)
	if ok then return lib end
end

local function Norm(v)
	if type(v) ~= "number" then return end
	if v > 1 then return v / 100 end
	if v < 0 then return end
	return v
end

local function Centroid(list)
	if type(list) ~= "table" then return end
	local n, sx, sy = 0, 0, 0
	for i = 1, #list do
		local spot = list[i]
		if type(spot) == "table" then
			local x, y = Norm(spot[1]), Norm(spot[2])
			if x and y then
				sx, sy, n = sx + x, sy + y, n + 1
			end
		end
	end
	if n == 0 then return end
	return sx / n, sy / n
end

local function PointOf(leaf, hbd)
	local ref = leaf and leaf.ref
	if type(ref) ~= "table" or not hbd then return end
	local ok, coords = pcall(function() return ref.coords end)
	if not ok or type(coords) ~= "table" then return end
	local prefer
	local okMap, mapID = pcall(function() return ref.mapID end)
	if okMap and type(mapID) == "number" then prefer = mapID end
	local function place(map, list)
		local x, y = Centroid(list)
		if not x then return end
		local wx, wy, instance = hbd:GetWorldCoordinatesFromZone(x, y, map)
		if not wx then return end
		return { map = map, x = x, y = y, wx = wx, wy = wy, instance = instance }
	end
	if prefer and type(coords[prefer]) == "table" then
		local hit = place(prefer, coords[prefer])
		if hit then return hit end
	end
	local best, bestSpan
	for map, list in pairs(coords) do
		map = tonumber(map) or map
		if type(map) == "number" and type(list) == "table" then
			local hit = place(map, list)
			if hit then
				local data = hbd.mapData and hbd.mapData[map]
				local span = data and data[1] or 1e12
				if not bestSpan or span < bestSpan then
					best, bestSpan = hit, span
				end
			end
		end
	end
	return best
end

local function Yards(a, b)
	local dx, dy = a.wx - b.wx, a.wy - b.wy
	return (dx * dx + dy * dy) ^ 0.5
end

local function Nearest(points, origin)
	local n = #points
	local used, order = {}, {}
	local cx, cy = origin.wx, origin.wy
	for _ = 1, n do
		local best, bestD
		for i = 1, n do
			if not used[i] then
				local dx, dy = points[i].wx - cx, points[i].wy - cy
				local d = dx * dx + dy * dy
				if not bestD or d < bestD then
					best, bestD = i, d
				end
			end
		end
		used[best] = true
		order[#order + 1] = points[best]
		cx, cy = points[best].wx, points[best].wy
	end
	return order
end

local function TwoOpt(order, origin)
	local n = #order
	local guard = 0
	while guard < 6 do
		guard = guard + 1
		local improved = false
		for i = 1, n - 1 do
			local pred = i == 1 and origin or order[i - 1]
			for k = i + 1, n do
				local succ = order[k + 1]
				local before = Yards(pred, order[i]) + (succ and Yards(order[k], succ) or 0)
				local after = Yards(pred, order[k]) + (succ and Yards(order[i], succ) or 0)
				if after + 1 < before then
					local a, b = i, k
					while a < b do
						order[a], order[b] = order[b], order[a]
						a, b = a + 1, b - 1
					end
					improved = true
					break
				end
			end
			if improved then break end
		end
		if not improved then break end
	end
	return order
end

-- Shortest path from where you are through every stop. Exact when the
-- list is small enough to solve, otherwise nearest-neighbor plus 2-opt.
local function Shortest(points, origin)
	local n = #points
	local band = bit and bit.band
	local bor = bit and bit.bor
	local bxor = bit and bit.bxor
	local lshift = bit and bit.lshift
	if not (band and bor and bxor and lshift) or n > 12 or n < 2 then
		return TwoOpt(Nearest(points, origin), origin)
	end
	local dp, prev = {}, {}
	for j = 1, n do
		local mask = lshift(1, j - 1)
		dp[mask * n + (j - 1)] = Yards(origin, points[j])
	end
	local maxMask = lshift(1, n) - 1
	for mask = 1, maxMask do
		for j = 1, n do
			local bitj = lshift(1, j - 1)
			if band(mask, bitj) ~= 0 then
				local base = dp[mask * n + (j - 1)]
				if base then
					for k = 1, n do
						local bitk = lshift(1, k - 1)
						if band(mask, bitk) == 0 then
							local nmask = bor(mask, bitk)
							local nkey = nmask * n + (k - 1)
							local cost = base + Yards(points[j], points[k])
							local old = dp[nkey]
							if not old or cost < old then
								dp[nkey] = cost
								prev[nkey] = j
							end
						end
					end
				end
			end
		end
	end
	local best, bestJ
	for j = 1, n do
		local cost = dp[maxMask * n + (j - 1)]
		if cost and (not best or cost < best) then
			best, bestJ = cost, j
		end
	end
	if not bestJ then
		return TwoOpt(Nearest(points, origin), origin)
	end
	local order = {}
	local mask, j = maxMask, bestJ
	for step = n, 1, -1 do
		order[step] = points[j]
		local prior = prev[mask * n + (j - 1)]
		mask = bxor(mask, lshift(1, j - 1))
		j = prior
	end
	return order
end

local function ClearRoute()
	routeAt = 0
	if TomTom and TomTom.RemoveWaypoint then
		for i = 1, #routePins do
			local uid = routePins[i]
			if uid then
				pcall(function()
					if not TomTom.IsValidWaypoint or TomTom:IsValidWaypoint(uid) then
						TomTom:RemoveWaypoint(uid)
					end
				end)
			end
		end
	end
	for i = #routePins, 1, -1 do
		routePins[i] = nil
	end
	if ui and ui.routeBtn then PaintChip(ui.routeBtn, false) end
end

local function Advance(uid)
	if routeAt < 1 or routePins[routeAt] ~= uid then return end
	routeAt = routeAt + 1
	local nxt = routePins[routeAt]
	if nxt and TomTom and TomTom.SetCrazyArrow then
		TomTom:SetCrazyArrow(nxt, 35, nxt.title)
	end
end

local function LayRoute()
	if not (TomTom and TomTom.AddWaypoint) then
		Say("TomTom is not loaded. Enable it to drop the route.")
		return
	end
	local hbd = Dragons()
	if not hbd then
		Say("TomTom's map library is not ready yet.")
		return
	end
	local cat = Current()
	if not cat or type(cat.cache) ~= "table" then
		Say("The list is still loading.")
		return
	end
	if #routePins > 0 then
		ClearRoute()
		Say("Route cleared.")
		return
	end
	if not ZoneOpen() and not cat.near then
		Say("Open one zone first. Marking a whole continent is too many pins.")
		return
	end
	local query = ""
	if ui and ui.search and ui.search.GetText then
		query = ui.search:GetText() or ""
	end
	local db = EnsureDB()
	local px, py, instance = hbd:GetPlayerWorldPosition()
	local pool, skipped = {}, 0
	for i = 1, #cat.cache do
		local leaf = cat.cache[i]
		if Pass(leaf, query) and not (db.hideDone and leaf.done) then
			local point = PointOf(leaf, hbd)
			if point and (not instance or point.instance == instance) then
				point.name = (cat.near and leaf.name) or leaf.area or leaf.name or "Area"
				point.yards = leaf.yards
				pool[#pool + 1] = point
			else
				skipped = skipped + 1
			end
		end
	end
	if cat.near and #pool > 12 then
		table.sort(pool, function(a, b)
			return (a.yards or 999999) < (b.yards or 999999)
		end)
		for i = #pool, 13, -1 do pool[i] = nil end
	end
	if #pool == 0 then
		if skipped > 0 then
			Say("None of these areas have a map point from here.")
		else
			Say("Nothing in this view to route.")
		end
		return
	end
	local origin
	if px and py then
		origin = { wx = px, wy = py }
	else
		origin = { wx = pool[1].wx, wy = pool[1].wy }
	end
	local order = Shortest(pool, origin)
	local callbacks = TomTom:DefaultCallbacks({ cleardistance = 0, arrivaldistance = 0 })
	callbacks.distance[35] = function(_, uid, _, dist, lastdist)
		if UnitOnTaxi and UnitOnTaxi("player") then return end
		if not lastdist then
			if uid == routePins[routeAt] and dist and dist <= 35 then
				Advance(uid)
			end
			return
		end
		Advance(uid)
	end
	for i = 1, #order do
		local stop = order[i]
		local title = i .. ". " .. stop.name
		local ok, uid = pcall(function()
			return TomTom:AddWaypoint(stop.map, stop.x, stop.y, {
				title = title,
				crazy = false,
				persistent = false,
				minimap = true,
				world = true,
				silent = true,
				from = "Pivot",
				callbacks = callbacks,
			})
		end)
		if ok and uid then
			uid.title = title
			routePins[#routePins + 1] = uid
		end
	end
	if #routePins == 0 then
		Say("TomTom did not take the waypoints.")
		return
	end
	routeAt = 1
	if TomTom.SetCrazyArrow then
		TomTom:SetCrazyArrow(routePins[1], 35, routePins[1].title)
	end
	if ui and ui.routeBtn then PaintChip(ui.routeBtn, true) end
	local msg = #routePins .. " waypoints, shortest trip from where you are."
	if skipped > 0 then
		msg = msg .. " " .. skipped .. " had no map point."
	end
	Say(msg)
end

local function DropPin(point, title, callbacks)
	local ok, uid = pcall(function()
		return TomTom:AddWaypoint(point.map, point.x, point.y, {
			title = title,
			crazy = false,
			persistent = false,
			minimap = true,
			world = true,
			silent = true,
			from = "Pivot",
			callbacks = callbacks,
		})
	end)
	if ok and uid then
		uid.title = title
		return uid
	end
end

local function ToggleSolo(bucket)
	if not (TomTom and TomTom.AddWaypoint) then
		Say("TomTom is not loaded. Enable it to drop a pin.")
		return
	end
	local hbd = Dragons()
	if not hbd then
		Say("TomTom's map library is not ready yet.")
		return
	end
	local key = bucket.id or bucket.name
	local existing = soloPins[key]
	if existing then
		pcall(function()
			if not TomTom.IsValidWaypoint or TomTom:IsValidWaypoint(existing) then
				TomTom:RemoveWaypoint(existing)
			end
		end)
		soloPins[key] = nil
		Say("Removed " .. (bucket.name or "pin"))
		if ui and ui.Refresh then ui.Refresh() end
		return
	end
	local point = PointOf({ ref = bucket.ref, area = bucket.name, name = bucket.name }, hbd)
	if not point then
		Say("No map point for " .. (bucket.name or "that place"))
		return
	end
	local title = bucket.name or "Area"
	local uid = DropPin(point, title)
	if not uid then
		Say("TomTom did not take the pin.")
		return
	end
	soloPins[key] = uid
	if TomTom.SetCrazyArrow then
		TomTom:SetCrazyArrow(uid, 35, title)
	end
	Say("Added " .. title)
	if ui and ui.Refresh then ui.Refresh() end
end

local function SoloOn(bucket)
	local uid = bucket and soloPins[bucket.id or bucket.name]
	if not uid or not TomTom or not TomTom.IsValidWaypoint then return uid and true or false end
	local ok, live = pcall(function() return TomTom:IsValidWaypoint(uid) end)
	return ok and live and true or false
end

-- Map dots are drawn by Pivot itself. They never enter TomTom's waypoint
-- list, so the arrow keeps its target even when TomTom picks the closest one.
local Dots = { live = {}, spare = {}, count = 0, color = { 0.35, 0.75, 1 } }

function Dots.Lib()
	if not LibStub then return end
	local ok, lib = pcall(LibStub, "HereBeDragons-Pins-2.0", true)
	if ok then return lib end
end

function Dots.Key(cat, bucket)
	return tostring(cat and cat.key) .. ":" .. tostring(bucket.id or bucket.name)
end

function Dots.Disc(parent, layer, size)
	local tex = parent:CreateTexture(nil, layer)
	tex:SetSize(size, size)
	tex:SetPoint("CENTER", 0, 0)
	tex:SetTexture("Interface\\Buttons\\WHITE8X8")
	local mask = "Interface\\CharacterFrame\\TempPortraitAlphaMask"
	if parent.CreateMaskTexture and tex.AddMaskTexture then
		local m = parent:CreateMaskTexture()
		m:SetTexture(mask, "CLAMPTOBLACKADDITIVE", "CLAMPTOBLACKADDITIVE")
		m:SetAllPoints(tex)
		tex:AddMaskTexture(m)
	elseif tex.SetMask then
		tex:SetMask(mask)
	end
	return tex
end

function Dots.Repaint()
	if ui and ui.Refresh then ui.Refresh() end
end

function Dots.Remove(key)
	local dot = Dots.live[key]
	if not dot then return end
	Dots.live[key] = nil
	Dots.count = Dots.count - 1
	local lib = Dots.Lib()
	if lib then
		pcall(lib.RemoveWorldMapIcon, lib, "Pivot", dot.world)
		pcall(lib.RemoveMinimapIcon, lib, "Pivot", dot.mini)
	end
	dot.world:Hide()
	dot.mini:Hide()
	dot.world.dot, dot.mini.dot = nil, nil
	dot.ref, dot.cat = nil, nil
	Dots.spare[#Dots.spare + 1] = dot
end

function Dots.Icon(size)
	local icon = CreateFrame("Button", nil, UIParent)
	icon:Hide()
	icon:SetSize(size, size)
	icon:RegisterForClicks("RightButtonUp")
	Dots.Disc(icon, "ARTWORK", size):SetVertexColor(0, 0, 0, 0.9)
	local c = Dots.color
	Dots.Disc(icon, "OVERLAY", size - 4):SetVertexColor(c[1], c[2], c[3], 1)
	icon:SetScript("OnEnter", function(self)
		if not self.dot then return end
		GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
		GameTooltip:SetText(self.dot.name, 1, 1, 1)
		GameTooltip:AddLine("Right-click to remove this dot.", 0.8, 0.8, 0.8, true)
		GameTooltip:Show()
	end)
	icon:SetScript("OnLeave", function() GameTooltip:Hide() end)
	icon:SetScript("OnClick", function(self)
		if not self.dot then return end
		GameTooltip:Hide()
		Dots.Remove(self.dot.key)
		Dots.Repaint()
	end)
	return icon
end

function Dots.Add(cat, bucket, point)
	local lib = Dots.Lib()
	local key = Dots.Key(cat, bucket)
	if not lib or Dots.live[key] then return false end
	local dot = table.remove(Dots.spare) or { world = Dots.Icon(14), mini = Dots.Icon(12) }
	dot.key, dot.name = key, bucket.name or "Area"
	dot.cat, dot.ref = cat, bucket.ref
	dot.pending = cat.refresh and bucket.done < bucket.total or false
	dot.world.dot, dot.mini.dot = dot, dot
	local ok, added = pcall(lib.AddWorldMapIconMap, lib, "Pivot", dot.world, point.map, point.x, point.y, 3)
	if not ok or not added then
		dot.world.dot, dot.mini.dot = nil, nil
		Dots.spare[#Dots.spare + 1] = dot
		return false
	end
	pcall(lib.AddMinimapIconWorld, lib, "Pivot", dot.mini, point.instance, point.wx, point.wy, false)
	Dots.live[key] = dot
	Dots.count = Dots.count + 1
	return true
end

function Dots.Ready()
	local hbd = Dragons()
	if hbd and Dots.Lib() then return hbd end
	Say("The map library is not loaded. Enable TomTom to place dots.")
end

function Dots.Toggle(bucket)
	local cat = Current()
	local key = Dots.Key(cat, bucket)
	if Dots.live[key] then
		Dots.Remove(key)
		Dots.Repaint()
		return
	end
	local hbd = Dots.Ready()
	if not hbd then return end
	local point = PointOf(bucket, hbd)
	if not point or not Dots.Add(cat, bucket, point) then
		Say("No map point for " .. (bucket.name or "that place"))
		return
	end
	Dots.Repaint()
end

function Dots.ToggleAll()
	if Dots.count > 0 then
		for key in pairs(Dots.live) do Dots.Remove(key) end
		Say("Map dots cleared.")
		Dots.Repaint()
		return
	end
	local hbd = Dots.Ready()
	if not hbd then return end
	local cat = Current()
	if not cat or type(cat.cache) ~= "table" then
		Say(cat and cat.near and "Search for an item first." or "The list is still loading.")
		return
	end
	if not ZoneOpen() and not cat.near then
		Say("Open one zone first. Marking a whole continent is too many dots.")
		return
	end
	local query = ui and ui.search and ui.search:GetText() or ""
	local rows = Aggregate(cat.cache, cat.pivots[#cat.pivots].key, query)
	local pool = {}
	for i = 1, #rows do
		local bucket = rows[i]
		if bucket.done < bucket.total then
			local point = PointOf(bucket, hbd)
			if point then pool[#pool + 1] = { bucket = bucket, point = point } end
		end
	end
	local limit = #pool
	if cat.near and limit > 12 then
		table.sort(pool, function(a, b)
			return (a.bucket.yards or 999999) < (b.bucket.yards or 999999)
		end)
		limit = 12
	end
	for i = 1, limit do Dots.Add(cat, pool[i].bucket, pool[i].point) end
	if Dots.count == 0 then
		Say("No unfinished places with a map point in this view.")
		return
	end
	Say(Dots.count .. (Dots.count == 1 and " dot" or " dots") .. " on the map. Your TomTom arrow stays where it is.")
	Dots.Repaint()
end

-- Drop a dot once its place is finished.
function Dots.Sweep()
	for key, dot in pairs(Dots.live) do
		if dot.pending and dot.cat.refresh then
			local leaf = { ref = dot.ref, area = dot.name, done = false }
			dot.cat.refresh({ leaf })
			if leaf.done then Dots.Remove(key) end
		end
	end
end

local function Build()
	if ui then return ui end
	local db = EnsureDB()
	local f = CreateFrame("Frame", "PivotFrame", UIParent, "BackdropTemplate")
	f:SetSize(db.w, db.h)
	f:SetPoint(db.point, UIParent, db.rel, db.x, db.y)
	f:SetBackdrop({
		bgFile = "Interface\\Buttons\\WHITE8X8",
		edgeFile = "Interface\\Tooltips\\UI-Tooltip-Border",
		edgeSize = 14,
		insets = { left = 3, right = 3, top = 3, bottom = 3 },
	})
	f:SetBackdropColor(INK.bg[1], INK.bg[2], INK.bg[3], INK.bg[4])
	f:SetBackdropBorderColor(INK.edge[1], INK.edge[2], INK.edge[3], 1)
	f:SetFrameStrata("MEDIUM")
	f:SetToplevel(true)
	f:SetClampedToScreen(true)
	local function Raise()
		if f.SetToplevel then f:SetToplevel(true) end
		if f.Raise then f:Raise() end
	end
	local function Arm(root)
		if not root or root._pivotArm or not root.HookScript then return end
		root._pivotArm = true
		root:HookScript("OnMouseDown", function() Raise() end)
		if not root.GetChildren then return end
		local kids = { root:GetChildren() }
		for i = 1, #kids do Arm(kids[i]) end
	end
	f.RaisePod = Raise
	f.ArmPod = Arm
	f:EnableMouse(true)
	f:SetMovable(true)
	f:RegisterForDrag("LeftButton")
	f:SetScript("OnDragStart", f.StartMoving)
	f:SetScript("OnDragStop", function(self)
		self:StopMovingOrSizing()
		local point, _, rel, x, y = self:GetPoint(1)
		if point then
			db.point, db.rel, db.x, db.y = point, rel or "CENTER", x or 0, y or 0
		end
	end)
	f:Hide()

	local title = f:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge")
	title:SetPoint("TOPLEFT", 14, -10)
	title:SetText("Pivot")
	title:SetTextColor(INK.accent[1], INK.accent[2], INK.accent[3])
	f.title = title

	local sub = f:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
	sub:SetPoint("TOPLEFT", title, "BOTTOMLEFT", 0, -1)
	sub:SetPoint("RIGHT", -28, 0)
	sub:SetJustifyH("LEFT")
	sub:SetTextColor(INK.muted[1], INK.muted[2], INK.muted[3])
	f.sub = sub

	local close = CreateFrame("Button", nil, f, "BackdropTemplate")
	close:SetSize(22, 22)
	close:SetPoint("TOPRIGHT", -8, -8)
	close:SetBackdrop({
		bgFile = "Interface\\Buttons\\WHITE8X8",
		edgeFile = "Interface\\Buttons\\WHITE8X8",
		edgeSize = 1,
	})
	close:SetBackdropColor(INK.chip[1], INK.chip[2], INK.chip[3], 1)
	close:SetBackdropBorderColor(INK.line[1], INK.line[2], INK.line[3], 1)
	local closeLab = close:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
	closeLab:SetPoint("CENTER", 0, 0)
	closeLab:SetText("x")
	closeLab:SetTextColor(INK.text[1], INK.text[2], INK.text[3])
	close:SetScript("OnClick", function() f:Hide() end)

	local dotsBtn = BurroSkin.Button(f)
	dotsBtn:SetSize(84, 20)
	dotsBtn:SetPoint("RIGHT", close, "LEFT", -6, 0)
	dotsBtn:SetText("Map dots")
	dotsBtn:SetScript("OnClick", function() Dots.ToggleAll() end)
	dotsBtn:SetScript("OnEnter", function(self)
		self:SetBackdropBorderColor(INK.accent[1], INK.accent[2], INK.accent[3], 1)
		GameTooltip:SetOwner(self, "ANCHOR_BOTTOM")
		GameTooltip:SetText("Map dots", 1, 1, 1)
		if Dots.count > 0 then
			GameTooltip:AddLine("Clear all " .. Dots.count .. " map dots.", 0.8, 0.8, 0.8, true)
		else
			GameTooltip:AddLine("Put a dot on the map for every unfinished place in this zone. Your TomTom arrow stays where it is.", 0.8, 0.8, 0.8, true)
		end
		GameTooltip:Show()
	end)
	dotsBtn:SetScript("OnLeave", function(self)
		GameTooltip:Hide()
		PaintChip(self, Dots.count > 0)
	end)
	f.dotsBtn = dotsBtn
	sub:SetPoint("RIGHT", -(8 + 22 + 6 + 84 + 8), 0)
	sub:SetWordWrap(false)
	if BurroSkin.FitHeader then
		BurroSkin.FitHeader(f, { title = title, close = close, buttons = { dotsBtn }, titleX = 14, titleY = -10, titleMin = 80 })
	end

	local bar = CreateFrame("Frame", nil, f)
	bar:SetPoint("TOPLEFT", 10, -46)
	bar:SetPoint("TOPRIGHT", -10, -46)
	bar:SetHeight(22)
	f.bar = bar

	local catalogBtn = Chip(bar, "Catalog", 110)
	catalogBtn:SetPoint("LEFT", 0, 0)
	f.catalogBtn = catalogBtn

	local menu = CreateFrame("Frame", nil, UIParent, "BackdropTemplate")
	menu:SetFrameStrata("TOOLTIP")
	menu:SetClampedToScreen(true)
	menu:EnableMouse(true)
	menu:SetBackdrop({
		bgFile = "Interface\\Buttons\\WHITE8X8",
		edgeFile = "Interface\\Buttons\\WHITE8X8",
		edgeSize = 1,
	})
	menu:SetBackdropColor(INK.bg[1], INK.bg[2], INK.bg[3], 0.98)
	menu:SetBackdropBorderColor(INK.line[1], INK.line[2], INK.line[3], 1)
	menu:Hide()
	menu.rows = {}
	f.menu = menu
	catalogBtn:SetScript("OnClick", function()
		if #catalogs < 2 then return end
		if menu:IsShown() then
			menu:Hide()
			return
		end
		local y = -6
		for i = 1, #catalogs do
			local row = menu.rows[i]
			if not row then
				row = CreateFrame("Button", nil, menu)
				row:SetHeight(20)
				local lab = row:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
				lab:SetPoint("LEFT", 8, 0)
				lab:SetTextColor(INK.text[1], INK.text[2], INK.text[3])
				row.label = lab
				row:SetScript("OnEnter", function(self)
					self.label:SetTextColor(INK.accent[1], INK.accent[2], INK.accent[3])
				end)
				row:SetScript("OnLeave", function(self)
					self.label:SetTextColor(INK.text[1], INK.text[2], INK.text[3])
				end)
				menu.rows[i] = row
			end
			local cat = catalogs[i]
			row:ClearAllPoints()
			row:SetPoint("TOPLEFT", 4, y)
			row:SetPoint("RIGHT", -4, 0)
			row.label:SetText(cat.label or cat.key)
			row:SetScript("OnClick", function()
				menu:Hide()
				local prev = Current()
				db.catalog = cat.key
				db.filters = {}
				db.pivot = cat.open or (cat.pivots[1] and cat.pivots[1].key) or "zone"
				if cat.openSort then
					db.sort = cat.openSort
					db.dir = cat.openDir or "asc"
				elseif prev and prev.near and db.sort == "yards" then
					db.sort = "pct"
					db.dir = "desc"
				end
				f.here = nil
				f.snapHere = nil
				if f.search then
					f.search._quiet = true
					f.search:SetText("")
					f.search._quiet = nil
				end
				f.Refresh()
			end)
			row:Show()
			y = y - 20
		end
		for i = #catalogs + 1, #menu.rows do menu.rows[i]:Hide() end
		menu:SetSize(160, -y + 6)
		menu:ClearAllPoints()
		menu:SetPoint("TOPLEFT", catalogBtn, "BOTTOMLEFT", 0, -4)
		menu:Show()
	end)

	f.pivotHost = CreateFrame("Frame", nil, bar)
	f.pivotHost:SetPoint("LEFT", catalogBtn, "RIGHT", 8, 0)
	f.pivotHost:SetHeight(20)
	if f.pivotHost.SetClipsChildren then f.pivotHost:SetClipsChildren(true) end
	f.pivotButtons = {}

	local hideBtn = Chip(bar, "Hide done", 78)
	hideBtn:SetPoint("RIGHT", -4, 0)
	hideBtn:SetScript("OnClick", function()
		db.hideDone = not db.hideDone
		f.Refresh()
	end)
	f.hideBtn = hideBtn

	local routeBtn = Chip(bar, "Route", 52)
	routeBtn:SetPoint("RIGHT", hideBtn, "LEFT", -6, 0)
	routeBtn:SetFrameLevel((bar:GetFrameLevel() or 1) + 4)
	routeBtn:SetScript("OnClick", function()
		LayRoute()
	end)
	routeBtn:SetScript("OnEnter", function(self)
		self:SetBackdropBorderColor(INK.accent[1], INK.accent[2], INK.accent[3], 1)
		GameTooltip:SetOwner(self, "ANCHOR_BOTTOM")
		GameTooltip:SetText("Route", 1, 1, 1)
		GameTooltip:AddLine("Mark every unfinished place in this zone, shortest trip from where you are. Only inside one zone. Click again to clear.", 0.8, 0.8, 0.8, true)
		GameTooltip:Show()
	end)
	routeBtn:SetScript("OnLeave", function(self)
		GameTooltip:Hide()
		if self.lit then
			self:SetBackdropBorderColor(INK.accent[1], INK.accent[2], INK.accent[3], 1)
			self.label:SetTextColor(INK.accent[1], INK.accent[2], INK.accent[3])
		else
			self:SetBackdropBorderColor(INK.line[1], INK.line[2], INK.line[3], 1)
			self.label:SetTextColor(INK.muted[1], INK.muted[2], INK.muted[3])
		end
	end)
	f.routeBtn = routeBtn

	local gps = Chip(bar, "GPS", 44)
	gps:SetPoint("RIGHT", routeBtn, "LEFT", -6, 0)
	gps:SetFrameLevel((bar:GetFrameLevel() or 1) + 4)
	function f.Locate()
		local cat = Current()
		if not cat or type(cat.cache) ~= "table" then
			f.locateWhenReady = true
			f.Refresh()
			return
		end
		f.locateWhenReady = nil
		local names = {}
		local function add(text)
			if type(text) == "string" and text ~= "" then
				names[#names + 1] = text
			end
		end
		if GetRealZoneText then add(GetRealZoneText()) end
		if GetZoneText then add(GetZoneText()) end
		if GetSubZoneText then add(GetSubZoneText()) end
		if GetMinimapZoneText then add(GetMinimapZoneText()) end
		local mapID
		if C_Map and C_Map.GetBestMapForUnit then
			local ok, id = pcall(C_Map.GetBestMapForUnit, "player")
			if ok then mapID = id end
		end
		local guard = 0
		while mapID and C_Map and C_Map.GetMapInfo and guard < 8 do
			guard = guard + 1
			local ok, info = pcall(C_Map.GetMapInfo, mapID)
			if not ok or type(info) ~= "table" then break end
			add(info.name)
			mapID = info.parentMapID
			if not mapID or mapID == 0 then break end
		end
		local function low(text)
			if type(text) ~= "string" then return "" end
			return string.lower(text)
		end
		local want = {}
		for i = 1, #names do
			want[low(names[i])] = true
		end
		local zoneLeaf, areaLeaf
		for i = 1, #cat.cache do
			local leaf = cat.cache[i]
			if want[low(leaf.zone)] then
				zoneLeaf = zoneLeaf or leaf
				if want[low(leaf.area)] then
					areaLeaf = leaf
					zoneLeaf = leaf
					break
				end
			end
		end
		if not zoneLeaf then
			for i = 1, #cat.cache do
				local leaf = cat.cache[i]
				local z = low(leaf.zone)
				if z ~= "" and z ~= "unknown" then
					for n = 1, #names do
						local q = low(names[n])
						if q ~= "" and q ~= z and (string.find(z, q, 1, true) or string.find(q, z, 1, true)) then
							zoneLeaf = leaf
							break
						end
					end
				end
				if zoneLeaf then break end
			end
		end
		if not zoneLeaf then
			f.here = nil
			f.sub:SetText("No rows for where you are")
			return
		end
		db.filters = {}
		local showKey = "zone"
		if cat.pivots and cat.pivots[#cat.pivots] then
			showKey = cat.pivots[#cat.pivots].key
		end
		for i = 1, #(cat.pivots or {}) do
			local key = cat.pivots[i].key
			if key == showKey then break end
			local value = zoneLeaf[key]
			if type(value) == "string" and value ~= "" and value ~= "Unknown" then
				db.filters[key] = value
			end
		end
		db.pivot = showKey
		f.here = areaLeaf and areaLeaf[showKey] or nil
		f.snapHere = f.here and true or false
		if f.search then
			f.search._quiet = true
			f.search:SetText("")
			f.search._quiet = nil
		end
		f.Refresh()
	end
	gps:SetScript("OnClick", function()
		f.Locate()
	end)
	gps:SetScript("OnEnter", function(self)
		self:SetBackdropBorderColor(INK.accent[1], INK.accent[2], INK.accent[3], 1)
		GameTooltip:SetOwner(self, "ANCHOR_BOTTOM")
		GameTooltip:SetText("GPS", 1, 1, 1)
		GameTooltip:AddLine("Show this table for the area you are standing in.", 0.8, 0.8, 0.8, true)
		GameTooltip:Show()
	end)
	gps:SetScript("OnLeave", function(self)
		GameTooltip:Hide()
		if self.lit then
			self:SetBackdropBorderColor(INK.accent[1], INK.accent[2], INK.accent[3], 1)
			self.label:SetTextColor(INK.accent[1], INK.accent[2], INK.accent[3])
		else
			self:SetBackdropBorderColor(INK.line[1], INK.line[2], INK.line[3], 1)
			self.label:SetTextColor(INK.muted[1], INK.muted[2], INK.muted[3])
		end
	end)
	f.gpsBtn = gps

	local search = CreateFrame("EditBox", nil, bar, "BackdropTemplate")
	search:SetSize(128, 20)
	search:SetFrameLevel((bar:GetFrameLevel() or 1) + 2)
	search:SetAutoFocus(false)
	search:SetFontObject(GameFontHighlightSmall)
	search:SetTextInsets(8, 8, 0, 0)
	search:SetBackdrop({
		bgFile = "Interface\\Buttons\\WHITE8X8",
		edgeFile = "Interface\\Buttons\\WHITE8X8",
		edgeSize = 1,
	})
	search:SetBackdropColor(INK.chip[1], INK.chip[2], INK.chip[3], 1)
	search:SetBackdropBorderColor(INK.line[1], INK.line[2], INK.line[3], 1)
	search:SetPoint("RIGHT", gps, "LEFT", -8, 0)
	f.pivotHost:SetPoint("RIGHT", search, "LEFT", -8, 0)
	local hint = search:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
	hint:SetPoint("LEFT", 8, 0)
	hint:SetPoint("RIGHT", -8, 0)
	hint:SetJustifyH("LEFT")
	hint:SetWordWrap(false)
	hint:SetText("Search")
	hint:SetTextColor(INK.muted[1], INK.muted[2], INK.muted[3])
	search:SetScript("OnTextChanged", function(box)
		hint:SetShown(box:GetText() == "")
		if box._quiet then return end
		f.Refresh()
	end)
	search:SetScript("OnEscapePressed", function(box)
		box:SetText("")
		box:ClearFocus()
	end)
	search:SetScript("OnEnterPressed", function(box) box:ClearFocus() end)
	f.search = search
	f.searchHint = hint

	local crumbs = CreateFrame("Frame", nil, f)
	crumbs:SetPoint("TOPLEFT", bar, "BOTTOMLEFT", 0, -6)
	crumbs:SetPoint("TOPRIGHT", bar, "BOTTOMRIGHT", 0, -6)
	crumbs:SetHeight(20)
	crumbs:Hide()
	f.crumbs = crumbs
	f.crumbButtons = {}

	local head = CreateFrame("Frame", nil, f)
	head:SetHeight(18)
	f.head = head
	local headBg = head:CreateTexture(nil, "BACKGROUND")
	headBg:SetAllPoints()
	headBg:SetColorTexture(INK.chip[1], INK.chip[2], INK.chip[3], 1)

	local function Header(key, label, width, justify)
		local b = CreateFrame("Button", nil, head)
		b:SetHeight(18)
		if width then b:SetWidth(width) end
		local lab = b:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
		lab:SetAllPoints()
		lab:SetJustifyH(justify)
		lab:SetText(label)
		lab:SetTextColor(INK.muted[1], INK.muted[2], INK.muted[3])
		b.label = lab
		b.base = label
		b.key = key
		b:SetScript("OnClick", function()
			if db.sort == key then
				db.dir = db.dir == "desc" and "asc" or "desc"
			else
				db.sort = key
				db.dir = "asc"
			end
			f.Refresh()
		end)
		return b
	end
	f.colPct = Header("pct", "%", 52, "RIGHT")
	f.colPct:SetPoint("RIGHT", head, "RIGHT", -8, 0)
	f.colTotal = Header("total", "Total", 56, "RIGHT")
	f.colTotal:SetPoint("RIGHT", f.colPct, "LEFT", -8, 0)
	f.colDone = Header("done", "Done", 52, "RIGHT")
	f.colDone:SetPoint("RIGHT", f.colTotal, "LEFT", -8, 0)
	f.colName = Header("name", "Name", nil, "LEFT")
	f.colName:SetPoint("LEFT", head, "LEFT", 8, 0)
	f.colName:SetPoint("RIGHT", f.colDone, "LEFT", -8, 0)
	f.colName.label:ClearAllPoints()
	f.colName.label:SetPoint("LEFT", 0, 0)
	f.colName.label:SetPoint("RIGHT", -4, 0)
	f.colName.label:SetJustifyH("LEFT")

	local scroll = CreateFrame("ScrollFrame", nil, f)
	scroll:SetPoint("TOPLEFT", head, "BOTTOMLEFT", 0, -2)
	scroll:SetPoint("BOTTOMRIGHT", -14, 16)
	scroll:EnableMouseWheel(true)
	local child = CreateFrame("Frame", nil, scroll)
	child:SetSize(400, 40)
	scroll:SetScrollChild(child)
	scroll:SetScript("OnMouseWheel", function(_, delta)
		local cur = scroll:GetVerticalScroll() or 0
		local maxv = 0
		if scroll.GetVerticalScrollRange then
			maxv = scroll:GetVerticalScrollRange() or 0
		end
		local nxt = cur - delta * 48
		if nxt < 0 then nxt = 0 end
		if nxt > maxv then nxt = maxv end
		scroll:SetVerticalScroll(nxt)
	end)
	scroll:SetScript("OnSizeChanged", function(_, w)
		if w and w > 0 then child:SetWidth(w) end
	end)
	f.scroll = scroll
	f.child = child
	f.pool = {}

	local empty = f:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
	empty:SetPoint("TOP", scroll, "TOP", 0, -24)
	empty:SetText("")
	empty:Hide()
	f.empty = empty

	local grip = CreateFrame("Button", nil, f)
	grip:SetSize(16, 16)
	grip:SetPoint("BOTTOMRIGHT", -2, 2)
	grip:SetFrameLevel(f:GetFrameLevel() + 8)
	grip:EnableMouse(true)
	grip:RegisterForClicks("LeftButtonUp", "RightButtonUp")
	local gripMark = grip:CreateTexture(nil, "OVERLAY")
	gripMark:SetSize(10, 10)
	gripMark:SetPoint("BOTTOMRIGHT", -2, 2)
	gripMark:SetColorTexture(INK.accent[1], INK.accent[2], INK.accent[3], 0.7)
	grip:SetScript("OnMouseDown", function(self, button)
		if button == "RightButton" then return end
		self.drag = true
		local scale = UIParent:GetEffectiveScale() or 1
		local cx, cy = GetCursorPosition()
		self.cx, self.cy = cx / scale, cy / scale
		self.sw, self.sh = f:GetWidth(), f:GetHeight()
	end)
	grip:SetScript("OnMouseUp", function(self, button)
		if button == "RightButton" then
			db.w, db.h = 680, 520
			f:SetSize(db.w, db.h)
			return
		end
		self.drag = false
		db.w, db.h = f:GetWidth(), f:GetHeight()
	end)
	grip:SetScript("OnUpdate", function(self)
		if not self.drag then return end
		local scale = UIParent:GetEffectiveScale() or 1
		local cx, cy = GetCursorPosition()
		cx, cy = cx / scale, cy / scale
		local w = self.sw + (cx - self.cx)
		local h = self.sh + (self.cy - cy)
		if w < 480 then w = 480 end
		if h < 280 then h = 280 end
		f:SetSize(w, h)
	end)

	local function Acquire(index)
		local row = f.pool[index]
		if row then return row end
		row = CreateFrame("Button", nil, child)
		row:SetHeight(22)
		row:RegisterForClicks("LeftButtonUp", "RightButtonUp")
		row:EnableMouseWheel(true)
		local bg = row:CreateTexture(nil, "BACKGROUND")
		bg:SetAllPoints()
		row.bg = bg
		row.name = row:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
		row.name:SetPoint("LEFT", 8, 0)
		row.name:SetJustifyH("LEFT")
		row.name:SetWordWrap(false)
		row.done = row:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
		row.done:SetWidth(52)
		row.done:SetJustifyH("RIGHT")
		row.total = row:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
		row.total:SetWidth(56)
		row.total:SetJustifyH("RIGHT")
		row.pct = row:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
		row.pct:SetWidth(52)
		row.pct:SetJustifyH("RIGHT")
		row.pct:SetPoint("RIGHT", -8, 0)
		row.total:SetPoint("RIGHT", row.pct, "LEFT", -4, 0)
		row.done:SetPoint("RIGHT", row.total, "LEFT", -4, 0)
		row.addBtn = CreateFrame("Button", nil, row)
		row.addBtn:SetSize(18, 18)
		row.addBtn:SetPoint("RIGHT", row.done, "LEFT", -4, 0)
		row.addBtn:SetFrameLevel((row:GetFrameLevel() or 1) + 2)
		row.addBtn:RegisterForClicks("LeftButtonUp")
		local mark = row.addBtn:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
		mark:SetPoint("CENTER", 0, 0)
		mark:SetText("+")
		row.addBtn.label = mark
		row.addBtn:SetScript("OnEnter", function(self)
			GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
			GameTooltip:SetText(self.lit and "Remove this pin" or "Add this place", 1, 1, 1)
			GameTooltip:Show()
		end)
		row.addBtn:SetScript("OnLeave", function() GameTooltip:Hide() end)
		local dotBtn = CreateFrame("Button", nil, row)
		dotBtn:SetSize(18, 18)
		dotBtn:SetPoint("RIGHT", row.addBtn, "LEFT", -2, 0)
		dotBtn:SetFrameLevel((row:GetFrameLevel() or 1) + 2)
		dotBtn:RegisterForClicks("LeftButtonUp")
		dotBtn.ring = Dots.Disc(dotBtn, "ARTWORK", 10)
		dotBtn.fill = Dots.Disc(dotBtn, "OVERLAY", 6)
		function dotBtn:Paint(hover)
			local c = (self.lit or hover) and Dots.color or INK.muted
			self.ring:SetVertexColor(c[1], c[2], c[3], 1)
			if self.lit then
				self.fill:SetVertexColor(c[1], c[2], c[3], 1)
			else
				self.fill:SetVertexColor(INK.bg[1], INK.bg[2], INK.bg[3], 1)
			end
		end
		dotBtn:SetScript("OnEnter", function(self)
			self:Paint(true)
			GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
			GameTooltip:SetText(self.lit and "Remove map dot" or "Add map dot", 1, 1, 1)
			GameTooltip:AddLine("Marks this place on the map. Your TomTom arrow stays where it is.", 0.8, 0.8, 0.8, true)
			GameTooltip:Show()
		end)
		dotBtn:SetScript("OnLeave", function(self)
			self:Paint(false)
			GameTooltip:Hide()
		end)
		row.dotBtn = dotBtn
		row.name:SetPoint("RIGHT", dotBtn, "LEFT", -4, 0)
		row:SetScript("OnMouseWheel", function(_, delta)
			local cur = scroll:GetVerticalScroll() or 0
			local maxv = 0
			if scroll.GetVerticalScrollRange then
				maxv = scroll:GetVerticalScrollRange() or 0
			end
			local nxt = cur - delta * 48
			if nxt < 0 then nxt = 0 end
			if nxt > maxv then nxt = maxv end
			scroll:SetVerticalScroll(nxt)
		end)
		f.pool[index] = row
		return row
	end

	function f.Refresh()
		if not f:IsShown() then return end
		TryHook()
		local cat = Current()
		if not cat then
			f.sub:SetText("No catalogs")
			f.empty:SetText("No catalogs are registered.")
			f.empty:Show()
			return
		end
		db.catalog = cat.key
		local pIndex = PivotIndex(cat)
		local pivot = cat.pivots[pIndex]
		db.pivot = pivot.key
		f.catalogBtn.label:SetText(cat.label or cat.key)
		f.catalogBtn:SetWidth(math.max(96, f.catalogBtn.label:GetStringWidth() + 18))
		PaintChip(f.catalogBtn, true)

		local host = f.pivotHost
		local widths = {}
		local total = 0
		local nPiv = #cat.pivots
		for i = 1, nPiv do
			local spec = cat.pivots[i]
			local b = f.pivotButtons[i]
			if not b then
				b = Chip(host, spec.label, 84)
				f.pivotButtons[i] = b
			end
			b.label:SetText(spec.label)
			local w = math.max(52, (b.label:GetStringWidth() or 0) + 16)
			widths[i] = w
			total = total + w
		end
		local gaps = math.max(0, nPiv - 1) * 4
		local barW = f.bar:GetWidth() or 0
		if barW < 40 then barW = (f:GetWidth() or 680) - 20 end
		local reserved = (f.catalogBtn:GetWidth() or 96) + (f.search:GetWidth() or 128) + (f.gpsBtn:GetWidth() or 44) + (f.routeBtn:GetWidth() or 52) + (f.hideBtn:GetWidth() or 78) + 40
		local avail = barW - reserved
		if avail < 40 then avail = 40 end
		if total + gaps > avail and total > 0 then
			local scale = math.max(0.4, (avail - gaps) / total)
			for i = 1, nPiv do
				widths[i] = math.max(36, math.floor(widths[i] * scale + 0.5))
			end
		end
		local x = 0
		for i = 1, nPiv do
			local spec = cat.pivots[i]
			local b = f.pivotButtons[i]
			b:ClearAllPoints()
			b:SetPoint("LEFT", host, "LEFT", x, 0)
			b:SetWidth(widths[i])
			b:SetScript("OnClick", function()
				local finer = cat.pivots
				for n = i + 1, #finer do
					db.filters[finer[n].key] = nil
				end
				db.pivot = spec.key
				f.here = nil
				f.snapHere = nil
				f.Refresh()
			end)
			b:Show()
			PaintChip(b, i == pIndex)
			x = x + widths[i] + 4
		end
		for i = #cat.pivots + 1, #f.pivotButtons do
			f.pivotButtons[i]:Hide()
		end
		PaintChip(f.hideBtn, db.hideDone)
		PaintChip(f.routeBtn, #routePins > 0)
		f.dotsBtn:SetText(Dots.count > 0 and "Clear dots" or "Map dots")
		PaintChip(f.dotsBtn, Dots.count > 0)
		if #routePins == 0 and not ZoneOpen() and not cat.near and f.routeBtn.label then
			f.routeBtn.label:SetTextColor(INK.muted[1], INK.muted[2], INK.muted[3])
		end

		if cat.near then
			f.colDone.base = ""
			f.colTotal.base = ""
			f.colPct.base = "Yd"
			f.colPct.key = "yards"
		else
			f.colDone.base = "Done"
			f.colTotal.base = "Total"
			f.colPct.base = "%"
			f.colPct.key = "pct"
		end
		if f.searchHint then
			f.searchHint:SetText(cat.near and "Item" or "Search")
		end
		local cols = { f.colName, f.colDone, f.colTotal, f.colPct }
		for i = 1, #cols do
			local col = cols[i]
			local on = db.sort == col.key
			local mark = ""
			if on then mark = db.dir == "desc" and " v" or " ^" end
			col.label:SetText(col.base .. mark)
			if on then
				col.label:SetTextColor(INK.accent[1], INK.accent[2], INK.accent[3])
			else
				col.label:SetTextColor(INK.muted[1], INK.muted[2], INK.muted[3])
			end
		end

		local crumbList = {}
		if next(db.filters) then
			crumbList[#crumbList + 1] = { label = "All", clear = true }
		end
		for i = 1, pIndex do
			local spec = cat.pivots[i]
			local value = db.filters[spec.key]
			if value then
				crumbList[#crumbList + 1] = { label = value, pivot = spec.key, index = i }
			end
		end
		local showCrumbs = #crumbList > 0
		f.crumbs:SetShown(showCrumbs)
		local cx = 0
		for i = 1, #crumbList do
			local info = crumbList[i]
			local b = f.crumbButtons[i]
			if not b or not b.sep then
				if b then b:Hide() end
				b = CreateFrame("Button", nil, f.crumbs)
				b:SetHeight(16)
				local lab = b:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
				lab:SetPoint("LEFT", 0, 0)
				lab:SetJustifyH("LEFT")
				b.label = lab
				local sep = f.crumbs:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
				sep:SetText("›")
				sep:SetTextColor(INK.muted[1], INK.muted[2], INK.muted[3])
				b.sep = sep
				b:SetScript("OnEnter", function(self)
					if not self.current then
						self.label:SetTextColor(INK.accent[1], INK.accent[2], INK.accent[3])
					end
					if self.tip then
						GameTooltip:SetOwner(self, "ANCHOR_BOTTOM")
						GameTooltip:SetText(self.tip, 1, 1, 1)
						GameTooltip:Show()
					end
				end)
				b:SetScript("OnLeave", function(self)
					GameTooltip:Hide()
					if self.current then
						self.label:SetTextColor(INK.heading[1], INK.heading[2], INK.heading[3])
					else
						self.label:SetTextColor(INK.muted[1], INK.muted[2], INK.muted[3])
					end
				end)
				f.crumbButtons[i] = b
			end
			local last = i == #crumbList
			b.current = last
			b.tip = last and nil or ("Back to " .. info.label)
			b.label:SetText(info.label)
			b:SetWidth(math.max(8, math.ceil((b.label:GetStringWidth() or 8) + 1)))
			b:ClearAllPoints()
			b:SetPoint("LEFT", cx, 0)
			if last then
				b.label:SetTextColor(INK.heading[1], INK.heading[2], INK.heading[3])
				b.sep:Hide()
			else
				b.label:SetTextColor(INK.muted[1], INK.muted[2], INK.muted[3])
				b.sep:ClearAllPoints()
				b.sep:SetPoint("LEFT", b, "RIGHT", 5, 0)
				b.sep:Show()
			end
			b:SetScript("OnClick", function()
				if b.current then return end
				if info.clear then
					db.filters = {}
					db.pivot = cat.pivots[1].key
				else
					for n = info.index + 1, #cat.pivots do
						db.filters[cat.pivots[n].key] = nil
					end
					local nxt = cat.pivots[info.index + 1]
					db.pivot = nxt and nxt.key or cat.pivots[info.index].key
				end
				f.here = nil
				f.snapHere = nil
				f.Refresh()
			end)
			b:Show()
			cx = cx + b:GetWidth() + (last and 0 or 16)
		end
		for i = #crumbList + 1, #f.crumbButtons do
			local extra = f.crumbButtons[i]
			extra:Hide()
			if extra.sep then extra.sep:Hide() end
		end

		f.head:ClearAllPoints()
		if showCrumbs then
			f.head:SetPoint("TOPLEFT", f.crumbs, "BOTTOMLEFT", 0, -4)
			f.head:SetPoint("TOPRIGHT", f.crumbs, "BOTTOMRIGHT", 0, -4)
		else
			f.head:SetPoint("TOPLEFT", f.bar, "BOTTOMLEFT", 0, -6)
			f.head:SetPoint("TOPRIGHT", f.bar, "BOTTOMRIGHT", 0, -6)
		end

		local function paint(rows, doneSum, totalSum, note)
			local pct = totalSum > 0 and math.floor((doneSum / totalSum) * 100 + 0.5) or 0
			local by = string.lower(pivot.label or pivot.key)
			if note then
				f.sub:SetText(note)
			elseif cat.near then
				f.sub:SetText(string.format("Items · %d nearby", #rows))
			else
				f.sub:SetText(string.format("%s · by %s · %d/%d · %d%%", cat.label or cat.key, by, doneSum, totalSum, pct))
			end
			local finest = pIndex == #cat.pivots
			local y = 0
			local hereAt
			for i = 1, #rows do
				local bucket = rows[i]
				local row = Acquire(i)
				row:ClearAllPoints()
				row:SetPoint("TOPLEFT", child, "TOPLEFT", 0, -y)
				row:SetPoint("TOPRIGHT", child, "TOPRIGHT", 0, -y)
				local here = f.here and bucket.name == f.here
				row.here = here or nil
				if here then hereAt = y end
				row.name:ClearAllPoints()
				row.name:SetPoint("LEFT", 8, 0)
				row.name:SetText(bucket.name)
				if finest then
					row.addBtn:Show()
					row.dotBtn:Show()
					row.dotBtn.lit = Dots.live[Dots.Key(cat, bucket)] and true or false
					row.dotBtn:Paint(false)
					row.dotBtn:SetScript("OnClick", function()
						GameTooltip:Hide()
						Dots.Toggle(bucket)
					end)
					row.name:SetPoint("RIGHT", row.dotBtn, "LEFT", -4, 0)
					local on = SoloOn(bucket)
					row.addBtn.lit = on
					row.addBtn.label:SetText(on and "-" or "+")
					if on then
						row.addBtn.label:SetTextColor(INK.accent[1], INK.accent[2], INK.accent[3])
					else
						row.addBtn.label:SetTextColor(INK.muted[1], INK.muted[2], INK.muted[3])
					end
					row.addBtn:SetScript("OnClick", function()
						ToggleSolo(bucket)
					end)
				else
					row.addBtn:Hide()
					row.dotBtn:Hide()
					row.name:SetPoint("RIGHT", row.done, "LEFT", -8, 0)
				end
				if cat.near then
					row.done:SetText("")
					row.total:SetText("")
				else
					row.done:SetText(tostring(bucket.done))
					row.total:SetText(tostring(bucket.total))
				end
				if cat.near then
					local yd = tonumber(bucket.yards)
					if yd and yd < 900000 then
						row.pct:SetText(tostring(math.floor(yd + 0.5)))
					else
						row.pct:SetText("—")
					end
				else
					local shownPct = math.floor(bucket.pct * 100 + 0.5)
					row.pct:SetText(tostring(shownPct) .. "%")
				end
				local complete = bucket.total > 0 and bucket.done >= bucket.total
				if complete then
					row.name:SetTextColor(INK.muted[1], INK.muted[2], INK.muted[3])
					row.pct:SetTextColor(INK.green[1], INK.green[2], INK.green[3])
				else
					row.name:SetTextColor(INK.text[1], INK.text[2], INK.text[3])
					row.pct:SetTextColor(INK.accent[1], INK.accent[2], INK.accent[3])
				end
				row.done:SetTextColor(INK.text[1], INK.text[2], INK.text[3])
				row.total:SetTextColor(INK.muted[1], INK.muted[2], INK.muted[3])
				local stripe = i % 2 == 0
				if here then
					row.bg:SetColorTexture(0.29, 0.24, 0.16, 0.95)
					row.name:SetTextColor(INK.accent[1], INK.accent[2], INK.accent[3])
				elseif stripe then
					row.bg:SetColorTexture(0.12, 0.115, 0.10, 0.72)
				else
					row.bg:SetColorTexture(0.12, 0.115, 0.10, 0.35)
				end
				row:SetScript("OnClick", function(_, button)
					if button == "RightButton" then
						if finest then OpenInATT(bucket.ref) end
						return
					end
					if finest then
						OpenInATT(bucket.ref)
						return
					end
					db.filters[pivot.key] = bucket.name
					local nxt = cat.pivots[pIndex + 1]
					if nxt then db.pivot = nxt.key end
					f.here = nil
					f.snapHere = nil
					f.Refresh()
				end)
				row:SetScript("OnEnter", function(self)
					self.bg:SetColorTexture(0.28, 0.22, 0.12, 0.95)
				end)
				row:SetScript("OnLeave", function(self)
					if self.here then
						self.bg:SetColorTexture(0.29, 0.24, 0.16, 0.95)
					elseif stripe then
						self.bg:SetColorTexture(0.12, 0.115, 0.10, 0.72)
					else
						self.bg:SetColorTexture(0.12, 0.115, 0.10, 0.35)
					end
				end)
				row:Show()
				y = y + 23
			end
			for i = #rows + 1, #f.pool do f.pool[i]:Hide() end
			if y < 20 then y = 20 end
			child:SetHeight(y)
			child:SetWidth(scroll:GetWidth() or 400)
			if #rows == 0 then
				if cat.near then
					f.empty:SetText("No vendor nearby sells that.")
				else
					f.empty:SetText(note or "Nothing in this view.")
				end
				f.empty:Show()
			else
				f.empty:Hide()
			end
			if f.snapHere and hereAt and scroll then
				f.snapHere = nil
				local function snap()
					local maxv = 0
					if scroll.GetVerticalScrollRange then
						maxv = scroll:GetVerticalScrollRange() or 0
					end
					local dest = hereAt - 30
					if dest < 0 then dest = 0 end
					if dest > maxv then dest = maxv end
					scroll:SetVerticalScroll(dest)
				end
				snap()
				if C_Timer and C_Timer.After then C_Timer.After(0, snap) end
			end
			if f.ArmPod then f.ArmPod(f) end
		end

		if cat.near then
			local typed = f.search and f.search:GetText() or ""
			if cat._query ~= typed then
				cat._query = typed
				cat.cache = nil
				cat.loading = false
			end
			local trimmed = typed:match("^%s*(.-)%s*$") or ""
			if #trimmed < 2 then
				for i = 1, #f.pool do f.pool[i]:Hide() end
				f.sub:SetText("Items · who sells it")
				f.empty:SetText("Type an item, such as vial.")
				f.empty:Show()
				if f.ArmPod then f.ArmPod(f) end
				return
			end
		end
		if cat.cache then
			local query = f.search:GetText() or ""
			local rows, doneSum, totalSum = Aggregate(cat.cache, pivot.key, query)
			paint(rows, doneSum, totalSum)
			return
		end
		for i = 1, #f.pool do f.pool[i]:Hide() end
		if cat.loading then
			f.sub:SetText((cat.label or cat.key) .. " · reading")
			f.empty:SetText("Reading All The Things…")
			f.empty:Show()
			if f.ArmPod then f.ArmPod(f) end
			return
		end
		if not cat.load then
			f.empty:SetText("This catalog has no rows.")
			f.empty:Show()
			return
		end
		cat.loading = true
		local mine = token
		f.sub:SetText((cat.label or cat.key) .. " · reading")
		f.empty:SetText("Reading All The Things…")
		f.empty:Show()
		local asked = f.search and f.search:GetText() or ""
		cat.load(function(rows, why)
			if mine ~= token then return end
			if cat.near and (f.search and f.search:GetText() or "") ~= asked then
				cat.loading = false
				if f:IsShown() then f.Refresh() end
				return
			end
			cat.loading = false
			if type(rows) == "table" then
				cat.cache = rows
			end
			if not f:IsShown() then return end
			if why == "waiting" then
				f.sub:SetText("Waiting for All The Things")
				f.empty:SetText("Waiting for All The Things.")
				f.empty:Show()
				if C_Timer and C_Timer.After then
					C_Timer.After(1, function()
						if f:IsShown() then f.Refresh() end
					end)
				end
				return
			end
			if why == "names" then
				f.sub:SetText("Items · item names")
				f.empty:SetText("ItemTree is not loaded, so item names cannot be searched.")
				f.empty:Show()
				return
			end
			if why == "prompt" then
				f.sub:SetText("Items · who sells it")
				f.empty:SetText("Type an item, such as vial.")
				f.empty:Show()
				return
			end
			f.Refresh()
			if f.locateWhenReady and f.Locate then f.Locate() end
		end, asked)
	end

	f:SetScript("OnShow", function()
		if f.ArmPod then f.ArmPod(f) end
		if f.RaisePod then f.RaisePod() end
		f.Refresh()
	end)
	if f.ArmPod then f.ArmPod(f) end
	ui = f
	return f
end

local function Toggle()
	TryHook()
	local f = Build()
	if f:IsShown() then
		f:Hide()
	else
		f:Show()
	end
end

SLASH_PIVOT1 = "/pivot"
SlashCmdList.PIVOT = function()
	Toggle()
end

local function TouchShown(onlyName)
	local cat = Current()
	if cat and cat.refresh and cat.cache then
		cat.refresh(cat.cache, onlyName)
	end
	Dots.Sweep()
	if ui and ui:IsShown() and ui.Refresh then ui.Refresh() end
end

local function Soon(onlyName)
	local function run()
		TouchShown(onlyName)
	end
	if C_Timer and C_Timer.After then
		C_Timer.After(0, run)
		C_Timer.After(0.4, run)
	else
		run()
	end
end

local events = CreateFrame("Frame")
events:RegisterEvent("ADDON_LOADED")
events:RegisterEvent("PLAYER_LOGIN")
local function Listen(event)
	pcall(events.RegisterEvent, events, event)
end
Listen("CRITERIA_EARNED")
Listen("MAP_EXPLORATION_UPDATED")
Listen("ZONE_CHANGED")
Listen("ZONE_CHANGED_INDOORS")
Listen("ZONE_CHANGED_NEW_AREA")
events:SetScript("OnEvent", function(_, event, name)
	if event == "CRITERIA_EARNED" or event == "MAP_EXPLORATION_UPDATED" then
		Soon()
		return
	end
	if event == "ZONE_CHANGED" or event == "ZONE_CHANGED_INDOORS" or event == "ZONE_CHANGED_NEW_AREA" then
		local here = GetSubZoneText and GetSubZoneText() or nil
		if type(here) ~= "string" or here == "" then
			here = GetMinimapZoneText and GetMinimapZoneText() or nil
		end
		Soon(here)
		return
	end
	if event == "ADDON_LOADED" and name ~= "AllTheThings" and name ~= "Pivot" then return end
	TryHook()
end)
