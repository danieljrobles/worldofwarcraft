--[[
  Resource Tracker. One filter at a time: Region, Profession, or Cloth.
  Profession shows the nodes for a gathering skill you know. Click a row to track it.
  /resources hides or shows the window. Drag the title to move it.
  The icon stays on screen. Click it to open or close the table. Drag it to move it.
]]

local COLS = {
	{ key = "item", head = "Item", w = 108, lock = true, justify = "LEFT" },
	{ key = "n", head = "#", w = 28, lock = true, justify = "RIGHT", tip = "In your bags and bank" },
	{ key = "got", head = "Got", w = 36, justify = "RIGHT", tip = "Picked up this sitting. Selling does not lower it." },
	{ key = "hr", head = "Hr", w = 40, justify = "RIGHT", tip = "Average picked up per hour this sitting." },
	{ key = "each", head = "Ea", w = 44, justify = "RIGHT", tip = "Vendor price for one" },
	{ key = "vend", head = "Vend", w = 48, justify = "RIGHT", tip = "Total if sold to a vendor" },
	{ key = "ah", head = "AH", w = 48, justify = "RIGHT", tip = "Total at the auction price" },
	{ key = "turn", head = "Turn", w = 40, justify = "RIGHT", tip = "Repeatable turn-ins this stack covers" },
}

local function Crystal(id, name, short, r, g, b, icon, order)
	return {
		id = id, name = name, short = short, r = r, g = g, b = b, icon = icon,
		order = order, turn = 10, turnTip = "Each pylon use takes 10 of this color.",
	}
end

-- optional rows are profession nodes. Click one to track it. Off skips Got and Hr.
local function Node(id, name, short, icon, r, g, b)
	return {
		id = id, name = name, short = short,
		r = r or 0.62, g = g or 0.78, b = b or 0.45,
		icon = icon,
		optional = true,
	}
end

local function Herb(id, name, icon)
	return Node(id, name, name, "Interface\\Icons\\" .. icon)
end

-- Same order as the herbalism skill list: highest skill first.
local PROFESSIONS = {
	Herbalism = {
		title = "Herbalism",
		items = {
			Herb(13468, "Black Lotus", "INV_Misc_Herb_BlackLotus"),
			Herb(13467, "Icecap", "INV_Misc_Herb_IceCap"),
			Herb(13466, "Plaguebloom", "INV_Misc_Herb_PlagueBloom"),
			Herb(13465, "Mountain Silversage", "INV_Misc_Herb_MountainSilverSage"),
			Herb(13463, "Dreamfoil", "INV_Misc_Herb_DreamFoil"),
			Herb(13464, "Golden Sansam", "INV_Misc_Herb_SansamRoot"),
			Herb(8846, "Gromsblood", "INV_Misc_Herb_16"),
			Herb(8845, "Ghost Mushroom", "INV_Mushroom_08"),
			Herb(8839, "Blindweed", "INV_Misc_Herb_14"),
			Herb(8838, "Sungrass", "INV_Misc_Herb_18"),
			Herb(8836, "Arthas' Tears", "INV_Misc_Herb_13"),
			Herb(8831, "Purple Lotus", "INV_Misc_Herb_17"),
			Herb(4625, "Firebloom", "INV_Misc_Herb_19"),
			Herb(3819, "Wintersbite", "INV_Misc_Flower_03"),
			Herb(3358, "Khadgar's Whisker", "INV_Misc_Herb_08"),
			Herb(3821, "Goldthorn", "INV_Misc_Herb_15"),
			Herb(3818, "Fadeleaf", "INV_Misc_Herb_12"),
			Herb(3357, "Liferoot", "INV_Misc_Root_02"),
			Herb(3356, "Kingsblood", "INV_Misc_Herb_03"),
			Herb(3369, "Grave Moss", "INV_Misc_Dust_02"),
			Herb(3355, "Wild Steelbloom", "INV_Misc_Flower_01"),
			Herb(2453, "Bruiseweed", "INV_Misc_Herb_01"),
			Herb(3820, "Stranglekelp", "INV_Misc_Herb_11"),
			Herb(2450, "Briarthorn", "INV_Misc_Root_01"),
			Herb(785, "Mageroyal", "INV_Jewelry_Talisman_03"),
			Herb(2449, "Earthroot", "INV_Misc_Herb_07"),
			Herb(2447, "Peacebloom", "INV_Misc_Flower_02"),
			Herb(765, "Silverleaf", "INV_Misc_Herb_10"),
		},
	},
	Mining = {
		title = "Mining",
		items = {
			Node(10620, "Thorium Ore", "Thorium", "Interface\\Icons\\INV_Ore_Thorium_02", 0.55, 0.62, 0.58),
			Node(7911, "Truesilver Ore", "Truesilver", "Interface\\Icons\\INV_Ore_TrueSilver_01", 0.75, 0.84, 0.92),
			Node(3858, "Mithril Ore", "Mithril", "Interface\\Icons\\INV_Ore_Mithril_02", 0.5, 0.7, 0.85),
			Node(2776, "Gold Ore", "Gold", "Interface\\Icons\\INV_Ore_Gold_01", 0.95, 0.78, 0.32),
			Node(2772, "Iron Ore", "Iron", "Interface\\Icons\\INV_Ore_Iron_01", 0.55, 0.5, 0.45),
			Node(2775, "Silver Ore", "Silver", "Interface\\Icons\\INV_Ore_Silver_01", 0.75, 0.78, 0.82),
			Node(2771, "Tin Ore", "Tin", "Interface\\Icons\\INV_Ore_Tin_01", 0.62, 0.64, 0.66),
			Node(2770, "Copper Ore", "Copper", "Interface\\Icons\\INV_Ore_Copper_01", 0.72, 0.48, 0.32),
		},
	},
	Skinning = {
		title = "Skinning",
		items = {
			Node(15417, "Devilsaur Leather", "Devilsaur", "Interface\\Icons\\INV_Misc_Pelt_GreatWhiteBear_01", 0.42, 0.62, 0.34),
			Node(8170, "Rugged Leather", "Rugged", "Interface\\Icons\\INV_Misc_LeatherScrap_02", 0.72, 0.55, 0.32),
			Node(4304, "Thick Leather", "Thick", "Interface\\Icons\\INV_Misc_LeatherScrap_08", 0.62, 0.48, 0.28),
			Node(4234, "Heavy Leather", "Heavy", "Interface\\Icons\\INV_Misc_LeatherScrap_07", 0.58, 0.42, 0.26),
			Node(2319, "Medium Leather", "Medium", "Interface\\Icons\\INV_Misc_LeatherScrap_05", 0.64, 0.5, 0.32),
			Node(2318, "Light Leather", "Light", "Interface\\Icons\\INV_Misc_LeatherScrap_03", 0.72, 0.6, 0.4),
		},
	},
	-- Highest skill first. Same catches as the Forever Fishing journal, plus weight trophies.
	Fishing = {
		title = "Fishing",
		items = {
			Node(13889, "Raw Whitescale Salmon", "Whitescale", "Interface\\Icons\\INV_Misc_Fish_20", 0.72, 0.78, 0.82),
			Node(13891, "Bloated Whitescale Salmon", "Bloated White", "Interface\\Icons\\INV_Misc_Fish_20", 0.62, 0.68, 0.72),
			Node(13902, "18 Pound Salmon", "18lb Salmon", "Interface\\Icons\\INV_Misc_Fish_20", 0.78, 0.82, 0.86),
			Node(13904, "25 Pound Salmon", "25lb Salmon", "Interface\\Icons\\INV_Misc_Fish_20", 0.78, 0.82, 0.86),
			Node(13905, "29 Pound Salmon", "29lb Salmon", "Interface\\Icons\\INV_Misc_Fish_20", 0.78, 0.82, 0.86),
			Node(13888, "Darkclaw Lobster", "Lobster", "Interface\\Icons\\INV_Misc_Fish_14", 0.72, 0.28, 0.22),
			Node(13893, "Large Raw Mightfish", "Mightfish", "Interface\\Icons\\INV_Misc_Fish_04", 0.42, 0.62, 0.72),
			Node(13914, "70 Pound Mightfish", "70lb Might", "Interface\\Icons\\INV_Misc_Fish_04", 0.38, 0.55, 0.65),
			Node(13915, "85 Pound Mightfish", "85lb Might", "Interface\\Icons\\INV_Misc_Fish_04", 0.38, 0.55, 0.65),
			Node(13916, "92 Pound Mightfish", "92lb Might", "Interface\\Icons\\INV_Misc_Fish_04", 0.38, 0.55, 0.65),
			Node(13917, "103 Pound Mightfish", "103lb Might", "Interface\\Icons\\INV_Misc_Fish_04", 0.38, 0.55, 0.65),
			Node(19975, "Zulian Mudskunk", "Mudskunk", "Interface\\Icons\\INV_Misc_Fish_32", 0.42, 0.55, 0.32),
			Node(13890, "Raw Plated Armorfish", "Armorfish", "Interface\\Icons\\INV_Misc_Fish_14", 0.55, 0.58, 0.62),
			Node(4603, "Raw Spotted Yellowtail", "Yellowtail", "Interface\\Icons\\INV_Misc_Fish_01", 0.92, 0.78, 0.28),
			Node(13876, "40 Pound Yellowtail", "40lb Tail", "Interface\\Icons\\INV_Misc_Fish_01", 0.85, 0.7, 0.28),
			Node(13877, "47 Pound Yellowtail", "47lb Tail", "Interface\\Icons\\INV_Misc_Fish_01", 0.85, 0.7, 0.28),
			Node(13878, "53 Pound Yellowtail", "53lb Tail", "Interface\\Icons\\INV_Misc_Fish_01", 0.85, 0.7, 0.28),
			Node(13879, "59 Pound Yellowtail", "59lb Tail", "Interface\\Icons\\INV_Misc_Fish_01", 0.85, 0.7, 0.28),
			Node(13880, "68 Pound Yellowtail", "68lb Tail", "Interface\\Icons\\INV_Misc_Fish_01", 0.85, 0.7, 0.28),
			Node(13422, "Stonescale Eel", "Stonescale", "Interface\\Icons\\INV_Misc_Fish_31", 0.45, 0.55, 0.62),
			Node(13754, "Raw Glossy Mightfish", "Glossy", "Interface\\Icons\\INV_Misc_Fish_06", 0.55, 0.72, 0.78),
			Node(13755, "Raw Winter Squid", "Winter Squid", "Interface\\Icons\\INV_Misc_Fish_13", 0.72, 0.78, 0.88),
			Node(13756, "Raw Summer Bass", "Summer Bass", "Interface\\Icons\\INV_Misc_Fish_06", 0.55, 0.72, 0.42),
			Node(13757, "Lightning Eel", "Lightning Eel", "Interface\\Icons\\INV_Misc_Fish_11", 0.72, 0.82, 0.95),
			Node(13758, "Raw Redgill", "Redgill", "Interface\\Icons\\INV_Misc_Fish_06", 0.82, 0.32, 0.28),
			Node(13881, "Bloated Redgill", "Bloated Gill", "Interface\\Icons\\INV_Misc_Fish_06", 0.7, 0.28, 0.24),
			Node(13882, "42 Pound Redgill", "42lb Gill", "Interface\\Icons\\INV_Misc_Fish_06", 0.75, 0.32, 0.28),
			Node(13883, "45 Pound Redgill", "45lb Gill", "Interface\\Icons\\INV_Misc_Fish_06", 0.75, 0.32, 0.28),
			Node(13884, "49 Pound Redgill", "49lb Gill", "Interface\\Icons\\INV_Misc_Fish_06", 0.75, 0.32, 0.28),
			Node(13885, "34 Pound Redgill", "34lb Gill", "Interface\\Icons\\INV_Misc_Fish_06", 0.75, 0.32, 0.28),
			Node(13886, "37 Pound Redgill", "37lb Gill", "Interface\\Icons\\INV_Misc_Fish_06", 0.75, 0.32, 0.28),
			Node(13887, "52 Pound Redgill", "52lb Gill", "Interface\\Icons\\INV_Misc_Fish_06", 0.75, 0.32, 0.28),
			Node(13759, "Raw Nightfin Snapper", "Nightfin", "Interface\\Icons\\INV_Misc_Fish_05", 0.35, 0.42, 0.62),
			Node(13760, "Raw Sunscale Salmon", "Sunscale", "Interface\\Icons\\INV_Misc_Fish_21", 0.92, 0.62, 0.28),
			Node(16967, "Feralas Ahi", "Ahi", "Interface\\Icons\\INV_Misc_Fish_21", 0.42, 0.62, 0.55),
			Node(16968, "Sar'theris Striker", "Striker", "Interface\\Icons\\INV_Misc_Fish_21", 0.35, 0.55, 0.72),
			Node(16969, "Savage Coast Blue Sailfin", "Sailfin", "Interface\\Icons\\INV_Misc_Fish_21", 0.32, 0.48, 0.82),
			Node(16970, "Misty Reed Mahi Mahi", "Mahi Mahi", "Interface\\Icons\\INV_Misc_Fish_21", 0.42, 0.68, 0.55),
			Node(6362, "Raw Rockscale Cod", "Rockscale", "Interface\\Icons\\INV_Misc_Fish_04", 0.55, 0.58, 0.52),
			Node(21164, "Bloated Rockscale Cod", "Bloated Rock", "Interface\\Icons\\INV_Misc_Fish_04", 0.48, 0.5, 0.45),
			Node(21153, "Raw Greater Sagefish", "Greater Sage", "Interface\\Icons\\INV_Misc_Fish_21", 0.42, 0.62, 0.48),
			Node(8365, "Raw Mithril Head Trout", "Mithril Head", "Interface\\Icons\\INV_Misc_Fish_02", 0.45, 0.7, 0.78),
			Node(8366, "Bloated Trout", "Bloated Trout", "Interface\\Icons\\INV_Misc_Fish_02", 0.4, 0.58, 0.65),
			Node(19807, "Speckled Tastyfish", "Tastyfish", "Interface\\Icons\\INV_Misc_Fish_22", 0.92, 0.72, 0.35),
			Node(19803, "Brownell's Blue Striped Racer", "Racer", "Interface\\Icons\\INV_Misc_Fish_22", 0.35, 0.55, 0.85),
			Node(19805, "Keefer's Angelfish", "Angelfish", "Interface\\Icons\\INV_Misc_Fish_22", 0.95, 0.85, 0.45),
			Node(19806, "Dezian Queenfish", "Queenfish", "Interface\\Icons\\INV_Misc_Fish_22", 0.72, 0.45, 0.72),
			Node(19808, "Rockhide Strongfish", "Strongfish", "Interface\\Icons\\INV_Misc_Fish_22", 0.55, 0.48, 0.38),
			Node(6308, "Raw Bristle Whisker Catfish", "Catfish", "Interface\\Icons\\INV_Misc_Fish_30", 0.62, 0.55, 0.38),
			Node(6647, "Bloated Catfish", "Bloated Cat", "Interface\\Icons\\INV_Misc_Fish_30", 0.52, 0.45, 0.32),
			Node(6309, "17 Pound Catfish", "17lb Cat", "Interface\\Icons\\INV_Misc_Fish_30", 0.58, 0.5, 0.35),
			Node(6310, "19 Pound Catfish", "19lb Cat", "Interface\\Icons\\INV_Misc_Fish_30", 0.58, 0.5, 0.35),
			Node(6311, "22 Pound Catfish", "22lb Cat", "Interface\\Icons\\INV_Misc_Fish_30", 0.58, 0.5, 0.35),
			Node(6363, "26 Pound Catfish", "26lb Cat", "Interface\\Icons\\INV_Misc_Fish_30", 0.58, 0.5, 0.35),
			Node(6364, "32 Pound Catfish", "32lb Cat", "Interface\\Icons\\INV_Misc_Fish_30", 0.58, 0.5, 0.35),
			Node(6359, "Firefin Snapper", "Firefin", "Interface\\Icons\\INV_Misc_Fish_18", 0.92, 0.42, 0.18),
			Node(21163, "Bloated Firefin Snapper", "Bloated Fire", "Interface\\Icons\\INV_Misc_Fish_18", 0.78, 0.35, 0.16),
			Node(21071, "Raw Sagefish", "Sagefish", "Interface\\Icons\\INV_Misc_Fish_20", 0.48, 0.68, 0.42),
			Node(6360, "Steelscale Crushfish", "Crushfish", "Interface\\Icons\\INV_Misc_Fish_14", 0.62, 0.65, 0.68),
			Node(6458, "Oil Covered Fish", "Oil Fish", "Interface\\Icons\\INV_Misc_Fish_11", 0.25, 0.25, 0.22),
			Node(251524, "Whimsyfin", "Whimsyfin", "Interface\\Icons\\INV_Misc_Fish_22", 0.85, 0.55, 0.9),
			Node(6289, "Raw Longjaw Mud Snapper", "Mud Snapper", "Interface\\Icons\\INV_Misc_Fish_32", 0.55, 0.48, 0.32),
			Node(6645, "Bloated Mud Snapper", "Bloated Mud", "Interface\\Icons\\INV_Misc_Fish_32", 0.48, 0.4, 0.28),
			Node(6292, "10 Pound Mud Snapper", "10lb Mud", "Interface\\Icons\\INV_Misc_Fish_32", 0.52, 0.44, 0.3),
			Node(6294, "12 Pound Mud Snapper", "12lb Mud", "Interface\\Icons\\INV_Misc_Fish_32", 0.52, 0.44, 0.3),
			Node(6295, "15 Pound Mud Snapper", "15lb Mud", "Interface\\Icons\\INV_Misc_Fish_32", 0.52, 0.44, 0.3),
			Node(6317, "Raw Loch Frenzy", "Loch Frenzy", "Interface\\Icons\\INV_Misc_Fish_27", 0.38, 0.55, 0.72),
			Node(6522, "Deviate Fish", "Deviate", "Interface\\Icons\\INV_Misc_Fish_03", 0.55, 0.42, 0.72),
			Node(6358, "Oily Blackmouth", "Blackmouth", "Interface\\Icons\\INV_Misc_Fish_11", 0.28, 0.3, 0.32),
			Node(6361, "Raw Rainbow Fin Albacore", "Albacore", "Interface\\Icons\\INV_Misc_Fish_19", 0.85, 0.55, 0.42),
			Node(12238, "Darkshore Grouper", "Grouper", "Interface\\Icons\\INV_Misc_Fish_27", 0.35, 0.5, 0.42),
			Node(6299, "Sickly Looking Fish", "Sickly", "Interface\\Icons\\INV_Misc_Fish_11", 0.45, 0.55, 0.35),
			Node(6717, "Gaffer Jack", "Gaffer Jack", "Interface\\Icons\\INV_Misc_Fish_11", 0.55, 0.62, 0.4),
			Node(6718, "Electropeller", "Electropeller", "Interface\\Icons\\INV_Misc_Fish_11", 0.7, 0.75, 0.4),
			Node(6303, "Raw Slitherskin Mackerel", "Mackerel", "Interface\\Icons\\INV_Misc_Fish_24", 0.62, 0.68, 0.55),
			Node(6291, "Raw Brilliant Smallfish", "Smallfish", "Interface\\Icons\\INV_Misc_Fish_07", 0.72, 0.82, 0.88),
			Node(6643, "Bloated Brilliant Smallfish", "Bloated Small", "Interface\\Icons\\INV_Misc_Fish_07", 0.62, 0.72, 0.78),
		},
	},
}

local REGION_ORDER = { "ungoro", "plaguelands" }
local GATHER_ORDER = { "Herbalism", "Mining", "Skinning", "Fishing" }

local REGIONS = {
	ungoro = {
		name = "Un'Goro",
		zones = { ["Un'Goro Crater"] = true, ["Un'Goro"] = true },
		sections = {
			{
				title = "Crystals",
				sort = "count",
				items = {
					Crystal(11186, "Red Power Crystal", "Red", 1, 0.35, 0.3, "Interface\\Icons\\INV_Misc_Gem_Ruby_03", 1),
					Crystal(11184, "Blue Power Crystal", "Blue", 0.4, 0.65, 1, "Interface\\Icons\\INV_Misc_Gem_Sapphire_03", 2),
					Crystal(11188, "Yellow Power Crystal", "Yellow", 1, 0.85, 0.25, "Interface\\Icons\\INV_Misc_Gem_Topaz_03", 3),
					Crystal(11185, "Green Power Crystal", "Green", 0.4, 0.9, 0.4, "Interface\\Icons\\INV_Misc_Gem_Emerald_03", 4),
				},
			},
			{
				title = "Other",
				items = {
					{
						id = 11315, name = "Bloodpetal Sprout", short = "Sprout",
						r = 0.95, g = 0.45, b = 0.5, icon = "Interface\\Icons\\INV_Misc_Food_45",
						turn = 15, turnTip = "Dadanga wants 15 sprouts each time.",
					},
					{
						id = 11018, name = "Un'Goro Soil", short = "Soil",
						r = 0.76, g = 0.62, b = 0.38, icon = "Interface\\Icons\\INV_Misc_Dust_02",
						turn = 20, turnTip = "Two soil and one Tharlendris seed packet grow one Morrowgrain. A repeatable turn-in is 10 Morrowgrain, so 20 soil.",
					},
				},
			},
		},
	},
	plaguelands = {
		name = "Plaguelands",
		zones = {
			["Western Plaguelands"] = true,
			["Eastern Plaguelands"] = true,
			["The Western Plaguelands"] = true,
			["The Eastern Plaguelands"] = true,
		},
		sections = {
			{
				title = "Stones",
				sort = "count",
				items = {
					{
						id = 12840, name = "Minion's Scourgestone", short = "Minion",
						r = 0.62, g = 0.78, b = 0.48, icon = 133447, order = 1,
						turn = 20, turnTip = "Argent Dawn takes 20 minion stones.",
					},
					{
						id = 12841, name = "Invader's Scourgestone", short = "Invader",
						r = 0.62, g = 0.48, b = 0.9, icon = 133446, order = 2,
						turn = 10, turnTip = "Argent Dawn takes 10 invader stones.",
					},
					{
						id = 12843, name = "Corruptor's Scourgestone", short = "Corruptor",
						r = 0.92, g = 0.42, b = 0.32, icon = 133445, order = 3,
						turn = 1, turnTip = "Argent Dawn takes 1 corruptor stone.",
					},
				},
			},
		},
	},
}

-- Tailoring materials. Highest tier first. Click a row to stop tracking it.
local CLOTH = {
	{
		title = "Cloth",
		items = {
			Node(14342, "Mooncloth", "Mooncloth", 132895, 0.82, 0.78, 1),
			Node(14256, "Felcloth", "Felcloth", 132888, 0.55, 0.9, 0.4),
			Node(14047, "Runecloth", "Runecloth", 132903, 0.95, 0.72, 0.45),
			Node(4338, "Mageweave Cloth", "Mageweave", 132892, 0.75, 0.82, 0.95),
			Node(4306, "Silk Cloth", "Silk", 132905, 0.92, 0.6, 0.6),
			Node(2592, "Wool Cloth", "Wool", 132911, 0.9, 0.9, 0.88),
			Node(2589, "Linen Cloth", "Linen", 132889, 0.85, 0.78, 0.62),
		},
	},
	{
		title = "Spider Silk",
		items = {
			Node(14227, "Ironweb Spider Silk", "Ironweb", 136113, 0.7, 0.78, 0.85),
			Node(10285, "Shadow Silk", "Shadow Silk", 136113, 0.72, 0.58, 0.92),
			Node(4337, "Thick Spider's Silk", "Thick Spider", 136113, 0.85, 0.85, 0.8),
			Node(3182, "Spider's Silk", "Spider's Silk", 136113, 0.9, 0.9, 0.88),
		},
	},
}
for _, section in ipairs(CLOTH) do
	for i, item in ipairs(section.items) do item.order = i end
end

local ROW_H = 22
local GAP = 6
local PAD = 8
local SKIN = BurroSkin
local frame
local icon
local Build

local function DB()
	if type(RegionsDB) ~= "table" then RegionsDB = {} end
	if type(RegionsDB.columns) ~= "table" then RegionsDB.columns = {} end
	return RegionsDB
end

local function ColOn(key)
	return DB().columns[key] ~= false
end

local function ZoneName()
	local z = GetRealZoneText and GetRealZoneText()
	if type(z) == "string" and z ~= "" then return z end
	z = GetZoneText and GetZoneText()
	if type(z) == "string" then return z end
	return ""
end

local function RegionByZone(zone)
	for id, region in pairs(REGIONS) do
		if region.zones[zone] then return id, region end
	end
end

local function ActiveRegion()
	local db = DB()
	local zoneId = RegionByZone(ZoneName())
	local pick = db.pick or "auto"
	if pick == "auto" then
		if zoneId then db.region = zoneId end
		local id = db.region or "ungoro"
		return REGIONS[id] or REGIONS.ungoro
	end
	return REGIONS[pick] or REGIONS.ungoro
end

local function KnownGathering()
	local known = {}
	local saw = false
	local function note(name)
		if type(name) ~= "string" or name == "" then return end
		saw = true
		known[name] = true
	end
	if type(GetProfessions) == "function" and type(GetProfessionInfo) == "function" then
		local p1, p2, arch, fish, cook = GetProfessions()
		if p1 then note(GetProfessionInfo(p1)) end
		if p2 then note(GetProfessionInfo(p2)) end
		if arch then note(GetProfessionInfo(arch)) end
		if fish then
			note(GetProfessionInfo(fish))
			known.Fishing = true
		end
		if cook then note(GetProfessionInfo(cook)) end
	end
	if not saw and type(GetNumSkillLines) == "function" and type(GetSkillLineInfo) == "function" then
		for i = 1, GetNumSkillLines() do
			local name, isHeader = GetSkillLineInfo(i)
			if not isHeader then note(name) end
		end
	end
	if not saw then
		known.Herbalism = true
		known.Mining = true
		known.Skinning = true
		known.Fishing = true
	end
	return known
end

local function Tracked(itemID)
	local t = DB().track
	if type(t) ~= "table" then return true end
	local v = t[tostring(itemID)]
	if v == nil then return true end
	return v == true
end

local function SetTracked(itemID, on)
	local db = DB()
	if type(db.track) ~= "table" then db.track = {} end
	db.track[tostring(itemID)] = on and true or false
end

local function BagCount(itemID)
	local total = 0
	-- 0-4 bags, -1 bank, 5-11 bank bags, -3 reagent bank.
	local bags = { 0, 1, 2, 3, 4, -1, 5, 6, 7, 8, 9, 10, 11, -3 }
	for b = 1, #bags do
		local bag = bags[b]
		local slots = 0
		if C_Container and C_Container.GetContainerNumSlots then
			slots = C_Container.GetContainerNumSlots(bag) or 0
		elseif GetContainerNumSlots then
			slots = GetContainerNumSlots(bag) or 0
		end
		for slot = 1, slots do
			local id, count
			if C_Container and C_Container.GetContainerItemInfo then
				local info = C_Container.GetContainerItemInfo(bag, slot)
				if type(info) == "table" then
					id = info.itemID
					count = info.stackCount
				end
			end
			if not id and GetContainerItemInfo then
				local _, stack, _, _, _, _, link = GetContainerItemInfo(bag, slot)
				count = stack
				if link then
					id = tonumber(string.match(link, "item:(%d+)"))
				elseif GetContainerItemID then
					id = GetContainerItemID(bag, slot)
				end
			end
			if id == itemID then
				total = total + (tonumber(count) or 1)
			end
		end
	end
	return total
end

local function PlainNumber(n)
	if type(n) ~= "number" then return nil end
	if type(issecretvalue) == "function" then
		local ok, secret = pcall(issecretvalue, n)
		if ok and secret == true then return nil end
	end
	return n
end

local function CountItem(itemID)
	if C_Item and C_Item.GetItemCount then
		local ok, n = pcall(C_Item.GetItemCount, itemID, true, false, true)
		if ok then
			n = PlainNumber(n)
			if n then return n end
		end
	end
	if GetItemCount then
		local ok, n = pcall(GetItemCount, itemID, true)
		if ok then
			n = PlainNumber(n)
			if n then return n end
		end
	end
	return BagCount(itemID)
end

-- Bag count can fall when you sell. Got only moves up. A gap longer than
-- 10 minutes starts a new sitting so yesterday's farm does not dilute Hr.
local function Watch(itemID, count)
	count = PlainNumber(count) or 0
	local db = DB()
	if type(db.watch) ~= "table" then db.watch = {} end
	local now = time and time() or 0
	local key = tostring(itemID)
	local w = db.watch[key]
	if type(w) ~= "table" then
		db.watch[key] = { base = count, got = 0, span = 0, last = now, bank = true }
		return 0, nil
	end
	if type(w.last) == "number" and now > w.last and (now - w.last) > 600 then
		w.got = 0
		w.span = 0
		w.base = count
		w.bank = true
		w.last = now
		return 0, nil
	end
	if type(w.base) ~= "number" then w.base = count end
	-- First count that includes the bank rebases. That stack was already yours.
	if not w.bank then
		w.base = count
		w.bank = true
	elseif count > w.base then
		w.got = (tonumber(w.got) or 0) + (count - w.base)
		w.base = count
	else
		w.base = count
	end
	if type(w.last) == "number" and now > w.last then
		local gap = now - w.last
		if gap > 0 and gap <= 600 then
			w.span = (tonumber(w.span) or 0) + gap
		end
	end
	w.last = now
	local got = tonumber(w.got) or 0
	local span = tonumber(w.span) or 0
	if got <= 0 or span < 60 then return got, nil end
	return got, got / (span / 3600)
end

local function VendorCopper(itemID)
	if GetItemInfo then
		local ok, sell = pcall(function() return select(11, GetItemInfo(itemID)) end)
		if ok and type(sell) == "number" and sell > 0 then return sell end
	end
	if Auctionator and Auctionator.API and Auctionator.API.v1
		and Auctionator.API.v1.GetVendorPriceByItemID then
		local ok, price = pcall(Auctionator.API.v1.GetVendorPriceByItemID, "Regions", itemID)
		if ok and type(price) == "number" and price > 0 then return price end
	end
	return 0
end

local function AuctionCopper(itemID)
	if not (Auctionator and Auctionator.API and Auctionator.API.v1) then return 0 end
	local api = Auctionator.API.v1
	if not api.GetAuctionPriceByItemID then return 0 end
	local ok, price = pcall(api.GetAuctionPriceByItemID, "Regions", itemID)
	if ok and type(price) == "number" and price > 0 then return price end
	return 0
end

local function Money(copper)
	copper = math.floor(tonumber(copper) or 0)
	if copper <= 0 then return "—" end
	local g = math.floor(copper / 10000)
	local s = math.floor((copper % 10000) / 100)
	if g >= 100 then return tostring(g) .. "g" end
	if g >= 1 then
		if s > 0 then return string.format("%d.%dg", g, math.floor(s / 10)) end
		return tostring(g) .. "g"
	end
	if s >= 1 then return tostring(s) .. "s" end
	return tostring(copper % 100) .. "c"
end

local function Font(fs)
	fs:SetFontObject(GameFontHighlightSmall)
end

local function Skin(frame, alpha)
	if not frame or not frame.SetBackdrop then return end
	frame:SetBackdrop({
		bgFile = "Interface\\Buttons\\WHITE8X8",
		edgeFile = "Interface\\Tooltips\\UI-Tooltip-Border",
		edgeSize = 14,
		insets = { left = 3, right = 3, top = 3, bottom = 3 },
	})
	frame:SetBackdropColor(SKIN.bg[1], SKIN.bg[2], SKIN.bg[3], alpha or SKIN.bg[4])
	frame:SetBackdropBorderColor(SKIN.edge[1], SKIN.edge[2], SKIN.edge[3], 1)
end

local function Chip(b)
	if not b or not b.SetBackdrop then return end
	b:SetBackdrop({
		bgFile = "Interface\\Buttons\\WHITE8X8",
		edgeFile = "Interface\\Buttons\\WHITE8X8",
		edgeSize = 1,
	})
	b:SetBackdropColor(SKIN.chip[1], SKIN.chip[2], SKIN.chip[3], 1)
	b:SetBackdropBorderColor(SKIN.line[1], SKIN.line[2], SKIN.line[3], 1)
	if b.label then
		b.label:SetTextColor(SKIN.text[1], SKIN.text[2], SKIN.text[3])
	end
end

local function HoverChip(b, on)
	if not b or not b.SetBackdropBorderColor then return end
	local e = on and SKIN.accent or SKIN.line
	local ink = on and SKIN.accent or SKIN.text
	b:SetBackdropBorderColor(e[1], e[2], e[3], 1)
	if b.label then b.label:SetTextColor(ink[1], ink[2], ink[3]) end
end

local function IconOf(item)
	if type(GetItemIcon) == "function" then
		local ok, icon = pcall(GetItemIcon, item.id)
		if ok and (type(icon) == "string" or type(icon) == "number") and icon ~= "" and icon ~= 0 then
			return icon
		end
	end
	if GetItemInfo then
		local _, _, _, _, _, _, _, _, _, icon = GetItemInfo(item.id)
		if type(icon) == "string" and icon ~= "" then return icon end
		if type(icon) == "number" and icon > 0 then return icon end
	end
	return item.icon
end

local function VisibleCols()
	local list = {}
	for i = 1, #COLS do
		local col = COLS[i]
		if col.lock or ColOn(col.key) then
			list[#list + 1] = col
		end
	end
	return list
end

local function SavePlace()
	local db = DB()
	local point, _, relative, x, y = frame:GetPoint(1)
	db.point, db.relative, db.x, db.y = point, relative, x, y
end

local function MakeButton(parent, text, tip)
	local b = CreateFrame("Button", nil, parent, "BackdropTemplate")
	b:SetSize(22, 22)
	b:RegisterForClicks("LeftButtonUp")
	local fs = b:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
	fs:SetPoint("CENTER", 0, 1)
	fs:SetText(text)
	b.label = fs
	b:SetFontString(fs)
	Chip(b)
	local hi = b:CreateTexture(nil, "HIGHLIGHT")
	hi:SetAllPoints()
	hi:SetColorTexture(SKIN.accent[1], SKIN.accent[2], SKIN.accent[3], 0.12)
	b:SetScript("OnEnter", function(self)
		HoverChip(self, true)
		if tip then
			GameTooltip:SetOwner(self, "ANCHOR_BOTTOM")
			GameTooltip:SetText(tip, 1, 1, 1)
			GameTooltip:Show()
		end
	end)
	b:SetScript("OnLeave", function(self)
		HoverChip(self, false)
		GameTooltip:Hide()
	end)
	return b
end

local function BindTip(widget, text)
	widget:EnableMouse(true)
	widget:SetScript("OnEnter", function(self)
		GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
		GameTooltip:SetText(text, 1, 0.95, 0.8)
		GameTooltip:Show()
	end)
	widget:SetScript("OnLeave", function() GameTooltip:Hide() end)
end

local function PlaceIcon()
	if not icon then return end
	local db = DB()
	icon:ClearAllPoints()
	if db.iconPoint and db.iconX and db.iconY then
		icon:SetPoint(db.iconPoint, UIParent, db.iconRelative or db.iconPoint, db.iconX, db.iconY)
	elseif Minimap then
		icon:SetPoint("TOPRIGHT", Minimap, "BOTTOMRIGHT", 0, -8)
	else
		icon:SetPoint("TOPRIGHT", UIParent, "TOPRIGHT", -16, -160)
	end
	icon:Show()
end

local function TableOpen(f)
	return f and f:IsShown() and (f:GetWidth() or 0) > 40 and (f:GetHeight() or 0) > 40
end

local function ToggleFromIcon()
	local f = Build()
	if TableOpen(f) then
		f:Hide()
		if f.panel then f.panel:Hide() end
	else
		f:Show()
		pcall(f.Layout, f)
		if f.Raise then f:Raise() end
	end
	DB().shown = TableOpen(f) and true or false
end

local function BuildIcon()
	if icon then
		return icon
	end
	icon = CreateFrame("Button", "ResourceTrackerIcon", UIParent, "BackdropTemplate")
	icon:SetSize(46, 46)
	icon:SetFrameStrata("HIGH")
	icon:SetFrameLevel(50)
	icon:SetClampedToScreen(true)
	icon:SetMovable(true)
	icon:EnableMouse(true)
	icon:RegisterForClicks("LeftButtonUp")
	Chip(icon)
	icon:SetBackdropBorderColor(SKIN.accent[1], SKIN.accent[2], SKIN.accent[3], 1)
	local tex = icon:CreateTexture(nil, "ARTWORK")
	tex:SetPoint("TOPLEFT", 5, -5)
	tex:SetPoint("BOTTOMRIGHT", -5, 5)
	tex:SetTexture("Interface\\Icons\\INV_Misc_Bag_08")
	tex:SetTexCoord(0.08, 0.92, 0.08, 0.92)
	icon.tex = tex
	local mark = icon:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge")
	mark:SetPoint("CENTER", 0, 1)
	mark:SetText("R")
	mark:SetTextColor(SKIN.accent[1], SKIN.accent[2], SKIN.accent[3])
	icon.mark = mark
	icon:SetScript("OnMouseDown", function(self, button)
		if button ~= "LeftButton" then return end
		self.dragged = false
		self.dragging = false
		self.downX, self.downY = GetCursorPosition()
		self:SetScript("OnUpdate", function(btn)
			if not IsMouseButtonDown("LeftButton") then
				btn:SetScript("OnUpdate", nil)
				return
			end
			local x, y = GetCursorPosition()
			local dx = (x or 0) - (btn.downX or 0)
			local dy = (y or 0) - (btn.downY or 0)
			if not btn.dragging and (dx * dx + dy * dy) >= 36 then
				btn.dragging = true
				btn.dragged = true
				btn:StartMoving()
			end
		end)
	end)
	icon:SetScript("OnMouseUp", function(self, button)
		if button ~= "LeftButton" then return end
		self:SetScript("OnUpdate", nil)
		if not self.dragging then return end
		self:StopMovingOrSizing()
		self.dragging = false
		local point, _, relative, x, y = self:GetPoint(1)
		local db = DB()
		db.iconPoint, db.iconRelative, db.iconX, db.iconY = point, relative, x, y
	end)
	icon:SetScript("OnClick", function(self)
		if self.dragged then
			self.dragged = false
			return
		end
		ToggleFromIcon()
	end)
	icon:SetScript("OnEnter", function(self)
		HoverChip(self, true)
		GameTooltip:SetOwner(self, "ANCHOR_LEFT")
		GameTooltip:SetText("Resource Tracker", 1, 1, 1)
		GameTooltip:AddLine("Click to open or close the table.", 0.84, 0.83, 0.79)
		GameTooltip:AddLine("Drag to move this icon.", 0.56, 0.55, 0.51)
		GameTooltip:Show()
	end)
	icon:SetScript("OnLeave", function(self)
		HoverChip(self, false)
		self:SetBackdropBorderColor(SKIN.accent[1], SKIN.accent[2], SKIN.accent[3], 1)
		GameTooltip:Hide()
	end)
	PlaceIcon()
	return icon
end

Build = function()
	if frame then
		BuildIcon()
		return frame
	end
	frame = CreateFrame("Frame", "ResourceTrackerFrame", UIParent, "BackdropTemplate")
	frame:SetFrameStrata("MEDIUM")
	frame:SetClampedToScreen(true)
	frame:SetMovable(true)
	frame:EnableMouse(true)
	frame:RegisterForDrag("LeftButton")
	if frame.SetToplevel then frame:SetToplevel(true) end
	Skin(frame)

	frame.title = frame:CreateFontString(nil, "OVERLAY", "GameFontNormal")
	frame.title:SetPoint("TOPLEFT", 12, -8)
	frame.title:SetText("Resource Tracker")
	frame.title:SetTextColor(SKIN.accent[1], SKIN.accent[2], SKIN.accent[3])

	frame.closeBtn = MakeButton(frame, "x", "Close")
	frame.closeBtn:SetPoint("TOPRIGHT", -8, -8)
	frame.closeBtn:SetScript("OnClick", function()
		frame:Hide()
		if frame.panel then frame.panel:Hide() end
		DB().shown = false
	end)

	frame.gearBtn = MakeButton(frame, "\226\154\153", "Columns")
	frame.gearBtn:SetPoint("RIGHT", frame.closeBtn, "LEFT", -6, 0)
	BurroSkin.FitHeader(frame, {
		title = frame.title,
		close = frame.closeBtn,
		options = frame.gearBtn,
		titleY = -8,
		titleMin = 120,
	})

	frame.viewChips = {}
	frame.subChips = {}
	local function EnsureChip(pool, i)
		local b = pool[i]
		if b then return b end
		b = MakeButton(frame, "", nil)
		b.label:SetFontObject(GameFontHighlightSmall)
		b:SetHeight(18)
		b:SetScript("OnClick", function(self)
			if self.apply then self.apply(self.pick) end
			frame:Layout()
		end)
		b:SetScript("OnEnter", function(self)
			HoverChip(self, true)
			if self.tip then
				GameTooltip:SetOwner(self, "ANCHOR_BOTTOM")
				GameTooltip:SetText(self.tip, 1, 1, 1)
				GameTooltip:Show()
			end
		end)
		b:SetScript("OnLeave", function(self)
			HoverChip(self, false)
			frame:PaintChips()
			GameTooltip:Hide()
		end)
		pool[i] = b
		return b
	end
	local function PlaceChips(pool, specs, y)
		local x = 8
		for i = 1, #specs do
			local spec = specs[i]
			local b = EnsureChip(pool, i)
			b.pick = spec.pick
			b.tip = spec.tip
			b.apply = spec.apply
			b.label:SetText(spec.text)
			local w = b.label:GetStringWidth() or 0
			if w < 8 then w = string.len(spec.text) * 6 end
			b:SetWidth(math.floor(w + 14))
			b:ClearAllPoints()
			b:SetPoint("TOPLEFT", x, y)
			b:Show()
			x = x + b:GetWidth() + 4
		end
		for i = #specs + 1, #pool do
			pool[i]:Hide()
		end
	end
	frame.PlaceChips = PlaceChips
	function frame:PaintChips()
		local function paint(pool, selected)
			for i = 1, #pool do
				local b = pool[i]
				if b:IsShown() then
					local on = b.pick == selected
					local edge = on and SKIN.accent or SKIN.line
					local ink = on and SKIN.accent or SKIN.muted
					b:SetBackdropBorderColor(edge[1], edge[2], edge[3], 1)
					b.label:SetTextColor(ink[1], ink[2], ink[3])
				end
			end
		end
		local db = DB()
		paint(self.viewChips, db.view or "profession")
		local sub = "Herbalism"
		if db.view == "region" then
			sub = db.pick or "auto"
		elseif db.prof then
			sub = db.prof
		end
		paint(self.subChips, sub)
	end

	frame.heads = {}
	local function ClickSort(key)
		local db = DB()
		if db.sort == key then
			db.sortDir = db.sortDir == "desc" and "asc" or "desc"
		else
			db.sort = key
			db.sortDir = "asc"
		end
		frame:Layout()
	end
	for i = 1, #COLS do
		local col = COLS[i]
		local fs = frame:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
		Font(fs)
		fs:SetText(col.head)
		fs:SetTextColor(SKIN.muted[1], SKIN.muted[2], SKIN.muted[3])
		fs:SetJustifyH(col.justify or "RIGHT")
		if col.tip then BindTip(fs, col.head .. "  " .. col.tip) end
		fs:EnableMouse(true)
		fs:SetScript("OnMouseDown", function() ClickSort(col.key) end)
		frame.heads[col.key] = fs
	end

	frame.scroll = CreateFrame("ScrollFrame", nil, frame)
	frame.scroll:EnableMouseWheel(true)
	frame.body = CreateFrame("Frame", nil, frame.scroll)
	frame.body:SetSize(200, 40)
	frame.scroll:SetScrollChild(frame.body)
	local function Wheel(self, delta)
		local cur = self:GetVerticalScroll() or 0
		local maxScroll = 0
		if self.GetVerticalScrollRange then
			maxScroll = self:GetVerticalScrollRange() or 0
		end
		local nextScroll = cur - delta * ROW_H * 3
		if nextScroll < 0 then nextScroll = 0 end
		if nextScroll > maxScroll then nextScroll = maxScroll end
		self:SetVerticalScroll(nextScroll)
	end
	frame.scroll:SetScript("OnMouseWheel", Wheel)
	frame:EnableMouseWheel(true)
	frame:SetScript("OnMouseWheel", function(_, delta) Wheel(frame.scroll, delta) end)

	frame.sectionLabels = {}
	frame.rows = {}
	local function EnsureRow(item)
		local row = frame.rows[item.id]
		if row then return row end
		row = CreateFrame("Frame", nil, frame.body)
		row:SetHeight(ROW_H)
		row.item = item
		row.bg = row:CreateTexture(nil, "BACKGROUND")
		row.bg:SetAllPoints()
		row.icon = row:CreateTexture(nil, "ARTWORK")
		row.icon:SetSize(16, 16)
		row.label = row:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
		Font(row.label)
		row.label:SetText(item.short)
		row.label:SetTextColor(item.r, item.g, item.b)
		row.cells = {}
		for i = 1, #COLS do
			local key = COLS[i].key
			if key ~= "item" then
				local fs = row:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
				Font(fs)
				fs:SetJustifyH("RIGHT")
				row.cells[key] = fs
			end
		end
		row:EnableMouse(true)
		row:EnableMouseWheel(true)
		row:SetScript("OnMouseWheel", function(_, delta) Wheel(frame.scroll, delta) end)
		row:SetScript("OnEnter", function(self)
			GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
			if GameTooltip.SetItemByID then
				GameTooltip:SetItemByID(self.item.id)
			else
				GameTooltip:SetText(self.item.name, 1, 1, 1)
			end
			if self.item.turnTip then
				GameTooltip:AddLine(self.item.turnTip, 0.8, 0.8, 0.7, true)
			end
			if self.item.optional then
				if Tracked(self.item.id) then
					GameTooltip:AddLine("Click to stop tracking.", 0.8, 0.8, 0.7, true)
				else
					GameTooltip:AddLine("Click to track this.", 0.8, 0.8, 0.7, true)
				end
			end
			GameTooltip:Show()
		end)
		row:SetScript("OnLeave", function() GameTooltip:Hide() end)
		row:SetScript("OnMouseUp", function(self, button)
			if button ~= "LeftButton" then return end
			local item = self.item
			if not item or not item.optional then return end
			SetTracked(item.id, not Tracked(item.id))
			frame:Layout()
		end)
		frame.rows[item.id] = row
		return row
	end
	frame.EnsureRow = EnsureRow

	local panel = CreateFrame("Frame", nil, frame, "BackdropTemplate")
	panel:SetSize(228, 200)
	panel:SetPoint("TOPLEFT", frame, "TOPRIGHT", 6, 0)
	panel:SetFrameLevel((frame:GetFrameLevel() or 1) + 5)
	panel:Hide()
	Skin(panel)
	local ptitle = panel:CreateFontString(nil, "OVERLAY", "GameFontNormal")
	ptitle:SetPoint("TOPLEFT", 12, -10)
	ptitle:SetText("Columns")
	ptitle:SetTextColor(SKIN.heading[1], SKIN.heading[2], SKIN.heading[3])
	local pline = panel:CreateTexture(nil, "ARTWORK")
	pline:SetHeight(1)
	pline:SetPoint("TOPLEFT", 12, -28)
	pline:SetPoint("TOPRIGHT", -12, -28)
	pline:SetColorTexture(SKIN.line[1], SKIN.line[2], SKIN.line[3], 1)
	local checks = {
		{ key = "got", label = "Got", help = "Kept after you sell" },
		{ key = "hr", label = "Hr", help = "Gained per hour" },
		{ key = "each", label = "Ea", help = "Vendor price for one" },
		{ key = "vend", label = "Vend", help = "Total if sold to a vendor" },
		{ key = "ah", label = "AH", help = "Total at the auction price" },
		{ key = "turn", label = "Turn", help = "Repeatable turn-ins this stack covers" },
	}
	for i = 1, #checks do
		local spec = checks[i]
		local row = CreateFrame("Frame", nil, panel)
		row:SetPoint("TOPLEFT", 12, -34 - (i - 1) * 26)
		row:SetPoint("RIGHT", -10, 0)
		row:SetHeight(24)
		local name = row:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
		name:SetPoint("LEFT", 0, 0)
		name:SetText(spec.label)
		name:SetTextColor(SKIN.text[1], SKIN.text[2], SKIN.text[3])
		local help = row:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
		help:SetPoint("LEFT", 36, 0)
		help:SetText(spec.help)
		help:SetTextColor(SKIN.muted[1], SKIN.muted[2], SKIN.muted[3])
		local box = CreateFrame("Button", nil, row)
		box:SetSize(14, 14)
		box:SetPoint("RIGHT", 0, 0)
		local edge = box:CreateTexture(nil, "BACKGROUND")
		edge:SetAllPoints()
		edge:SetColorTexture(SKIN.line[1], SKIN.line[2], SKIN.line[3], 1)
		local fill = box:CreateTexture(nil, "BORDER")
		fill:SetPoint("TOPLEFT", 1, -1)
		fill:SetPoint("BOTTOMRIGHT", -1, 1)
		fill:SetColorTexture(SKIN.chip[1], SKIN.chip[2], SKIN.chip[3], 1)
		local mark = box:CreateTexture(nil, "ARTWORK")
		mark:SetPoint("TOPLEFT", 3, -3)
		mark:SetPoint("BOTTOMRIGHT", -3, 3)
		mark:SetColorTexture(SKIN.accent[1], SKIN.accent[2], SKIN.accent[3], 1)
		local function sync()
			local on = ColOn(spec.key)
			if on then
				edge:SetVertexColor(SKIN.accent[1], SKIN.accent[2], SKIN.accent[3], 1)
				mark:Show()
			else
				edge:SetVertexColor(SKIN.line[1], SKIN.line[2], SKIN.line[3], 1)
				mark:Hide()
			end
		end
		box:SetScript("OnClick", function()
			DB().columns[spec.key] = not ColOn(spec.key)
			sync()
			frame:Layout()
		end)
		row:EnableMouse(true)
		row:SetScript("OnMouseDown", function() box:Click() end)
		sync()
	end
	frame.panel = panel
	frame.gearBtn:SetScript("OnClick", function()
		if panel:IsShown() then panel:Hide() else panel:Show() end
	end)

	frame:SetScript("OnDragStart", function(self) self:StartMoving() end)
	frame:SetScript("OnDragStop", function(self)
		self:StopMovingOrSizing()
		SavePlace()
	end)

	function frame:Layout()
		local db = DB()
		local view = db.view or "profession"
		if view == "profession" and not PROFESSIONS[db.prof or ""] then
			db.prof = "Herbalism"
		end
		local region = ActiveRegion()
		self.title:SetText("Resource Tracker")
		local viewSpecs = {
			{ pick = "region", text = "Region", tip = "Zone items such as crystals and stones.", apply = function(id) DB().view = id end },
			{ pick = "profession", text = "Profession", tip = "Nodes from a gathering skill you know.", apply = function(id) DB().view = id end },
			{ pick = "cloth", text = "Cloth", tip = "Cloth and spider silk for Tailoring.", apply = function(id) DB().view = id end },
		}
		self.PlaceChips(self.viewChips, viewSpecs, -28)
		local subSpecs = {}
		if view == "region" then
			subSpecs[1] = { pick = "auto", text = "Auto", tip = "Follow the zone you are in.", apply = function(id) DB().pick = id end }
			for i = 1, #REGION_ORDER do
				local id = REGION_ORDER[i]
				subSpecs[#subSpecs + 1] = {
					pick = id, text = REGIONS[id].name,
					tip = "Show this region until you pick Auto.",
					apply = function(pick) DB().pick = pick end,
				}
			end
		elseif view == "profession" then
			local known = KnownGathering()
			for i = 1, #GATHER_ORDER do
				local key = GATHER_ORDER[i]
				if known[key] and PROFESSIONS[key] then
					subSpecs[#subSpecs + 1] = {
						pick = key, text = key,
						tip = "Show " .. key .. " nodes.",
						apply = function(id) DB().prof = id end,
					}
				end
			end
			if #subSpecs == 0 then
				subSpecs[1] = { pick = "Herbalism", text = "Herbalism", tip = "Show herbalism nodes.", apply = function(id) DB().prof = id end }
			end
		end
		self.PlaceChips(self.subChips, subSpecs, -50)
		self:PaintChips()
		local cols = VisibleCols()
		local numbers = 0
		for i = 1, #cols do
			if cols[i].key ~= "item" then
				numbers = numbers + cols[i].w + GAP
			end
		end
		local width = PAD + 156 + numbers + PAD
		if width < 280 then width = 280 end
		local headY = -52
		if #subSpecs > 0 then headY = -74 end
		local function MarkHead(head, col)
			local mark = ""
			if db.sort == col.key then
				mark = db.sortDir == "desc" and " v" or " ^"
				head:SetTextColor(SKIN.accent[1], SKIN.accent[2], SKIN.accent[3])
			else
				head:SetTextColor(SKIN.muted[1], SKIN.muted[2], SKIN.muted[3])
			end
			head:SetText(col.head .. mark)
		end
		local right = -PAD
		for i = #cols, 1, -1 do
			local col = cols[i]
			if col.key ~= "item" then
				local head = self.heads[col.key]
				head:ClearAllPoints()
				head:SetWidth(col.w)
				head:SetJustifyH("RIGHT")
				head:SetPoint("TOPRIGHT", right, headY)
				MarkHead(head, col)
				head:Show()
				right = right - col.w - GAP
			end
		end
		local itemHead = self.heads.item
		itemHead:ClearAllPoints()
		itemHead:SetPoint("TOPLEFT", PAD + 4, headY)
		itemHead:SetJustifyH("LEFT")
		MarkHead(itemHead, COLS[1])
		itemHead:Show()
		for i = 1, #COLS do
			local key = COLS[i].key
			local shown = false
			for c = 1, #cols do
				if cols[c].key == key then shown = true end
			end
			if not shown then self.heads[key]:Hide() end
		end
		for _, row in pairs(self.rows) do
			row:Hide()
		end
		local y = 0
		local stripe = 0
		local sIndex = 0
		self.sectionBars = self.sectionBars or {}
		local sections = {}
		if view == "region" then
			for s = 1, #region.sections do
				sections[#sections + 1] = region.sections[s]
			end
		elseif view == "cloth" then
			sections = CLOTH
		else
			local prof = db.prof or "Herbalism"
			if not PROFESSIONS[prof] then prof = "Herbalism" end
			local known = KnownGathering()
			if not known[prof] then
				for i = 1, #GATHER_ORDER do
					if known[GATHER_ORDER[i]] then prof = GATHER_ORDER[i] end
				end
			end
			db.prof = prof
			sections[1] = PROFESSIONS[prof]
		end
		for s = 1, #sections do
			local section = sections[s]
			sIndex = sIndex + 1
			local bar = self.sectionBars[sIndex]
			if not bar then
				bar = CreateFrame("Frame", nil, self.body)
				bar:SetHeight(ROW_H)
				bar.bg = bar:CreateTexture(nil, "BACKGROUND")
				bar.bg:SetAllPoints()
				bar.bg:SetColorTexture(0.16, 0.15, 0.13, 1)
				bar.text = bar:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
				bar.text:SetPoint("LEFT", 8, 0)
				bar:EnableMouseWheel(true)
				bar:SetScript("OnMouseWheel", function(_, delta) Wheel(frame.scroll, delta) end)
				self.sectionBars[sIndex] = bar
			end
			bar:ClearAllPoints()
			bar:SetPoint("TOPLEFT", 4, y)
			bar:SetPoint("TOPRIGHT", -4, y)
			bar.text:SetText(section.title)
			bar.text:SetTextColor(SKIN.heading[1], SKIN.heading[2], SKIN.heading[3])
			bar:Show()
			y = y - ROW_H
			local items = {}
			for i = 1, #section.items do
				local item = section.items[i]
				item.n = CountItem(item.id)
				if item.optional then item.on = Tracked(item.id) end
				if item.optional and not item.on then
					item.got, item.hr = 0, nil
				else
					item.got, item.hr = Watch(item.id, item.n)
				end
				items[i] = item
			end
			local function SortValue(item, key)
				if key == "item" then return string.lower(item.short or item.name or "") end
				if key == "n" then return item.n or 0 end
				if key == "got" then return item.got or 0 end
				if key == "hr" then return item.hr or 0 end
				if key == "each" then return VendorCopper(item.id) end
				if key == "vend" then return VendorCopper(item.id) * (item.n or 0) end
				if key == "ah" then return AuctionCopper(item.id) * (item.n or 0) end
				if key == "turn" then
					if item.turn and item.turn > 0 then return math.floor((item.n or 0) / item.turn) end
					return 0
				end
				return 0
			end
			if db.sort then
				local desc = db.sortDir == "desc"
				local key = db.sort
				table.sort(items, function(a, b)
					local va, vb = SortValue(a, key), SortValue(b, key)
					if va ~= vb then
						if desc then return va > vb end
						return va < vb
					end
					return (a.order or 0) < (b.order or 0)
				end)
			elseif section.sort == "count" then
				table.sort(items, function(a, b)
					if a.n ~= b.n then return a.n < b.n end
					return (a.order or 0) < (b.order or 0)
				end)
			end
			for i = 1, #items do
				local item = items[i]
				stripe = stripe + 1
				local row = self.EnsureRow(item)
				row.item = item
				row:ClearAllPoints()
				row:SetPoint("TOPLEFT", 4, y)
				row:SetPoint("TOPRIGHT", -4, y)
				row:Show()
				if stripe % 2 == 0 then
					row.bg:SetColorTexture(0.12, 0.115, 0.10, 0.72)
				else
					row.bg:SetColorTexture(0.12, 0.115, 0.10, 0.35)
				end
				local each = VendorCopper(item.id)
				local turnN = item.turn and item.turn > 0 and math.floor(item.n / item.turn) or 0
				local tracking = not item.optional or item.on
				local hrText = "—"
				if tracking and type(item.hr) == "number" and item.hr > 0 then
					hrText = tostring(math.floor(item.hr + 0.5))
				end
				local values = {
					n = tostring(item.n),
					got = tracking and tostring(item.got or 0) or "—",
					hr = hrText,
					each = Money(each),
					vend = Money(each * item.n),
					ah = Money(AuctionCopper(item.id) * item.n),
					turn = tostring(turnN),
				}
				local edge = -PAD
				for c = #cols, 1, -1 do
					local col = cols[c]
					if col.key ~= "item" then
						local fs = row.cells[col.key]
						fs:ClearAllPoints()
						fs:SetWidth(col.w)
						fs:SetJustifyH("RIGHT")
						fs:SetPoint("RIGHT", edge, 0)
						fs:SetText(values[col.key] or "")
						local blank = values[col.key] == "—" or values[col.key] == "0"
						if blank then
							fs:SetTextColor(SKIN.muted[1], SKIN.muted[2], SKIN.muted[3])
						elseif col.key == "turn" or col.key == "n" or col.key == "got" or col.key == "hr" then
							fs:SetTextColor(SKIN.text[1], SKIN.text[2], SKIN.text[3])
						else
							fs:SetTextColor(SKIN.accent[1], SKIN.accent[2], SKIN.accent[3])
						end
						fs:Show()
						edge = edge - col.w - GAP
					end
				end
				row.icon:ClearAllPoints()
				row.icon:SetPoint("LEFT", PAD, 0)
				row.icon:SetTexture(IconOf(item))
				if item.optional and not item.on then
					row.icon:SetVertexColor(0.45, 0.45, 0.45)
				else
					row.icon:SetVertexColor(1, 1, 1)
				end
				row.icon:Show()
				row.label:ClearAllPoints()
				row.label:SetPoint("LEFT", row.icon, "RIGHT", 6, 0)
				row.label:SetPoint("RIGHT", row, "RIGHT", edge, 0)
				row.label:SetJustifyH("LEFT")
				row.label:SetText(item.short)
				if item.optional and not item.on then
					row.label:SetTextColor(SKIN.muted[1], SKIN.muted[2], SKIN.muted[3])
				else
					row.label:SetTextColor(item.r, item.g, item.b)
				end
				row.label:Show()
				for c = 1, #COLS do
					local key = COLS[c].key
					if key ~= "item" then
						local shown = false
						for v = 1, #cols do
							if cols[v].key == key then shown = true end
						end
						if not shown then row.cells[key]:Hide() end
					end
				end
				y = y - ROW_H
			end
		end
		for i = sIndex + 1, #self.sectionBars do
			self.sectionBars[i]:Hide()
		end
		local contentH = -y
		if contentH < ROW_H then contentH = ROW_H end
		local viewH = contentH
		if viewH > 360 then viewH = 360 end
		self.body:SetSize(width, contentH)
		self.scroll:ClearAllPoints()
		self.scroll:SetPoint("TOPLEFT", 0, headY - 16)
		self.scroll:SetSize(width, viewH)
		local sig = view .. ":" .. tostring(db.prof) .. ":" .. tostring(db.pick)
		if self.scrollSig ~= sig then
			self.scroll:SetVerticalScroll(0)
			self.scrollSig = sig
		else
			local maxScroll = 0
			if self.scroll.GetVerticalScrollRange then
				maxScroll = self.scroll:GetVerticalScrollRange() or 0
			end
			if (self.scroll:GetVerticalScroll() or 0) > maxScroll then
				self.scroll:SetVerticalScroll(maxScroll)
			end
		end
		local tall = -headY + 16 + viewH + 10
		local dbw, dbh = DB().w, DB().h
		if type(dbw) == "number" and dbw > width then width = dbw end
		if type(dbh) == "number" and dbh > tall then tall = dbh end
		self:SetSize(width, tall)
		self.scroll:SetSize(width, math.max(ROW_H, tall - (-headY + 16) - 10))
	end

	local db = DB()
	frame:ClearAllPoints()
	if db.point and db.x and db.y then
		frame:SetPoint(db.point, UIParent, db.relative or db.point, db.x, db.y)
	else
		frame:SetPoint("BOTTOM", UIParent, "BOTTOM", 0, 160)
	end
	if db.shown == false then frame:Hide() else frame:Show() end
	BurroSkin.Resize(frame, {
		minW = 280,
		minH = 160,
		resetW = 280,
		resetH = 220,
		onStop = function(host, w, h)
			local saved = DB()
			saved.w, saved.h = w, h
			local point, _, rel, x, y = host:GetPoint(1)
			if point then saved.point, saved.relative, saved.x, saved.y = point, rel, x, y end
			host:Layout()
		end,
		onReset = function()
			local saved = DB()
			saved.w, saved.h = nil, nil
		end,
	})
	frame:Layout()
	BuildIcon()
	return frame
end

local events = CreateFrame("Frame")
events:RegisterEvent("PLAYER_LOGIN")
events:RegisterEvent("PLAYER_ENTERING_WORLD")
events:RegisterEvent("ZONE_CHANGED_NEW_AREA")
events:RegisterEvent("BAG_UPDATE")
events:RegisterEvent("BANKFRAME_OPENED")
events:RegisterEvent("PLAYERBANKSLOTS_CHANGED")
events:RegisterEvent("GET_ITEM_INFO_RECEIVED")
events:SetScript("OnEvent", function(_, event)
	if event == "PLAYER_LOGIN" or not frame then
		Build()
		BuildIcon()
		return
	end
	if frame:IsShown() then frame:Layout() end
end)

local function ToggleTracker()
	local f = Build()
	if f:IsShown() then
		f:Hide()
	else
		f:Show()
		f:Layout()
	end
	DB().shown = f:IsShown() and true or false
end

SLASH_RESOURCES1 = "/resources"
SLASH_RESOURCES2 = "/regions"
SlashCmdList["RESOURCES"] = ToggleTracker
