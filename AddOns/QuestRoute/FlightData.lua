--[[
  Static flight masters for Quest Route (Classic + Forever extras).
  coords: uiMapId + x/y in 0–100 (zone map %). Names should match TaxiNodeName
  closely (often "Town, Zone"). Faction: A / H / B.
  Positions are approximate; standing at a FP while the taxi map is open
  overwrites coords in SavedVariables for accuracy.
]]

QuestRouteFlightData = {
	-- Alliance Eastern Kingdoms
	{ id = "sw", taxi = "Stormwind", faction = "A", map = 84, x = 71, y = 73 },
	{ id = "if", taxi = "Ironforge", faction = "A", map = 87, x = 55, y = 47 },
	{ id = "sentinel", taxi = "Sentinel Hill", faction = "A", map = 52, x = 56, y = 52 },
	{ id = "lakeshire", taxi = "Lakeshire", faction = "A", map = 49, x = 30, y = 59 },
	{ id = "darkshire", taxi = "Darkshire", faction = "A", map = 47, x = 77, y = 44 },
	{ id = "booty", taxi = "Booty Bay", faction = "B", map = 210, x = 52, y = 55 },
	{ id = "rebel", taxi = "Rebel Camp", faction = "A", map = 50, x = 38, y = 4 },
	{ id = "nethergarde", taxi = "Nethergarde", faction = "A", map = 17, x = 65, y = 24 },
	{ id = "morgan", taxi = "Morgan's Vigil", faction = "A", map = 36, x = 84, y = 68 },
	{ id = "thorium_a", taxi = "Thorium Point", faction = "B", map = 32, x = 38, y = 31 },
	{ id = "thelsamar", taxi = "Thelsamar", faction = "A", map = 48, x = 34, y = 51 },
	{ id = "menethil", taxi = "Menethil", faction = "A", map = 56, x = 9, y = 59 },
	{ id = "refuge", taxi = "Refuge Pointe", faction = "A", map = 14, x = 46, y = 46 },
	{ id = "southshore", taxi = "Southshore", faction = "A", map = 25, x = 49, y = 52 },
	{ id = "aerie", taxi = "Aerie Peak", faction = "A", map = 26, x = 11, y = 46 },
	{ id = "chillwind", taxi = "Chillwind", faction = "A", map = 22, x = 43, y = 85 },
	{ id = "lh_a", taxi = "Light's Hope", faction = "B", map = 23, x = 81, y = 59 },
	{ id = "farholde", taxi = "Farholde", faction = "A", map = 49, x = 90, y = 70 }, -- Riverglades (approx; refined on visit)

	-- Alliance Kalimdor
	{ id = "auberdine", taxi = "Auberdine", faction = "A", map = 62, x = 36, y = 45 },
	{ id = "ruttheran", taxi = "Rut'theran", faction = "A", map = 57, x = 55, y = 94 },
	{ id = "astranaar", taxi = "Astranaar", faction = "A", map = 63, x = 34, y = 48 },
	{ id = "stontalon_a", taxi = "Stonetalon Peak", faction = "A", map = 65, x = 37, y = 14 },
	{ id = "nijel", taxi = "Nijel's Point", faction = "A", map = 66, x = 65, y = 10 },
	{ id = "thalanaar", taxi = "Thalanaar", faction = "A", map = 69, x = 89, y = 46 },
	{ id = "feathermoon", taxi = "Feathermoon", faction = "A", map = 69, x = 30, y = 43 },
	{ id = "theramore", taxi = "Theramore", faction = "A", map = 70, x = 67, y = 51 },
	{ id = "gadget_a", taxi = "Gadgetzan", faction = "B", map = 71, x = 51, y = 29 },
	{ id = "cenarion_a", taxi = "Cenarion Hold", faction = "B", map = 81, x = 51, y = 34 },
	{ id = "marshall", taxi = "Marshal's Refuge", faction = "B", map = 78, x = 45, y = 6 },
	{ id = "everlook_a", taxi = "Everlook", faction = "B", map = 83, x = 62, y = 37 },
	{ id = "moonglade_a", taxi = "Moonglade", faction = "B", map = 80, x = 48, y = 67 },
	{ id = "hyjal_summit", taxi = "Summit of Eternity", faction = "B", map = 83, x = 50, y = 50 },
	{ id = "hyjal_tainted", taxi = "Tainted Foothills", faction = "B", map = 83, x = 40, y = 60 },

	-- Horde Eastern Kingdoms
	{ id = "uc", taxi = "Undercity", faction = "H", map = 90, x = 63, y = 48 },
	{ id = "brill", taxi = "Brill", faction = "H", map = 18, x = 60, y = 52 },
	{ id = "sepulcher", taxi = "The Sepulcher", faction = "H", map = 21, x = 45, y = 42 },
	{ id = "tarren", taxi = "Tarren Mill", faction = "H", map = 25, x = 60, y = 19 },
	{ id = "hammerfall", taxi = "Hammerfall", faction = "H", map = 14, x = 73, y = 37 },
	{ id = "revantusk", taxi = "Revantusk", faction = "H", map = 26, x = 82, y = 82 },
	{ id = "gromgol", taxi = "Grom'gol", faction = "H", map = 50, x = 32, y = 29 },
	{ id = "stondard", taxi = "Stonard", faction = "H", map = 51, x = 46, y = 55 },
	{ id = "kargath", taxi = "Kargath", faction = "H", map = 15, x = 4, y = 45 },
	{ id = "flamecrest", taxi = "Flame Crest", faction = "H", map = 36, x = 66, y = 24 },
	{ id = "rogmar", taxi = "Rog'mar", faction = "H", map = 49, x = 90, y = 70 },

	-- Horde Kalimdor
	{ id = "orgrimmar", taxi = "Orgrimmar", faction = "H", map = 85, x = 45, y = 64 },
	{ id = "tb", taxi = "Thunder Bluff", faction = "H", map = 88, x = 47, y = 50 },
	{ id = "xc", taxi = "Crossroads", faction = "H", map = 10, x = 51, y = 30 },
	{ id = "camp_t", taxi = "Camp Taurajo", faction = "H", map = 10, x = 44, y = 59 },
	{ id = "splintertree", taxi = "Splintertree", faction = "H", map = 63, x = 73, y = 62 },
	{ id = "zort", taxi = "Zoram'gar", faction = "H", map = 63, x = 12, y = 34 },
	{ id = "sunrock", taxi = "Sun Rock", faction = "H", map = 65, x = 45, y = 60 },
	{ id = "shadowprey", taxi = "Shadowprey", faction = "H", map = 66, x = 21, y = 74 },
	{ id = "freewind", taxi = "Freewind", faction = "H", map = 64, x = 45, y = 49 },
	{ id = "camp_m", taxi = "Camp Mojache", faction = "H", map = 69, x = 75, y = 44 },
	{ id = "brackenwall", taxi = "Brackenwall", faction = "H", map = 70, x = 36, y = 32 },
}
