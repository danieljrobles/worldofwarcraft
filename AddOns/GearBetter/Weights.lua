-- Stat weights for the build you are playing.
-- Higher means the stat matters more for that build.
-- Level bands shift the same build: early levels lean on primary stats and stamina.

GearBetterWeights = GearBetterWeights or {}

local function W(t)
	return t
end

-- dps is weapon damage per second. armor is raw armor.
local BUILDS = {
	WARRIOR = {
		arms = W({ str = 2.2, agi = 1.0, sta = 0.7, ap = 1.0, hit = 2.2, crit = 1.6, haste = 1.1, armor = 0.03, dps = 3.4 }),
		fury = W({ str = 2.0, agi = 1.1, sta = 0.6, ap = 1.0, hit = 2.4, crit = 1.8, haste = 1.3, armor = 0.02, dps = 3.6 }),
		protection = W({ str = 1.1, agi = 0.8, sta = 2.0, defense = 1.6, dodge = 1.3, parry = 1.2, block = 1.0, armor = 0.12, hit = 1.0, dps = 1.2 }),
	},
	PALADIN = {
		retribution = W({ str = 2.1, agi = 0.8, sta = 0.7, int = 0.4, ap = 1.0, sp = 0.4, hit = 2.0, crit = 1.5, armor = 0.04, dps = 3.2 }),
		holy = W({ int = 1.6, spi = 1.1, sta = 0.7, heal = 1.0, sp = 0.8, mp5 = 1.2, crit = 0.8, armor = 0.03 }),
		protection = W({ str = 1.0, sta = 2.0, defense = 1.5, dodge = 1.1, parry = 1.1, block = 1.2, armor = 0.12, sp = 0.3, dps = 1.0 }),
	},
	HUNTER = {
		beast_mastery = W({ agi = 2.2, sta = 0.7, int = 0.5, ap = 1.0, rap = 1.0, hit = 2.2, crit = 1.6, haste = 1.1, armor = 0.03, dps = 3.0 }),
		marksmanship = W({ agi = 2.1, sta = 0.6, int = 0.4, ap = 0.9, rap = 1.1, hit = 2.3, crit = 1.7, haste = 1.2, armor = 0.02, dps = 3.1 }),
		survival = W({ agi = 2.0, sta = 0.8, int = 0.5, ap = 1.0, rap = 1.0, hit = 2.1, crit = 1.5, haste = 1.0, armor = 0.03, dps = 3.0 }),
	},
	ROGUE = {
		combat = W({ agi = 2.2, str = 1.1, sta = 0.6, ap = 1.0, hit = 2.4, crit = 1.7, haste = 1.2, armor = 0.02, dps = 3.5 }),
		assassination = W({ agi = 2.1, str = 1.0, sta = 0.6, ap = 1.0, hit = 2.3, crit = 1.8, haste = 1.1, armor = 0.02, dps = 3.4 }),
		subtlety = W({ agi = 2.2, str = 1.0, sta = 0.7, ap = 1.0, hit = 2.2, crit = 1.6, haste = 1.0, armor = 0.03, dps = 3.3 }),
	},
	PRIEST = {
		shadow = W({ int = 1.3, spi = 0.8, sta = 0.6, sp = 1.0, spellHit = 2.0, spellCrit = 1.4, haste = 1.1, armor = 0.02 }),
		discipline = W({ int = 1.5, spi = 1.2, sta = 0.7, heal = 1.0, sp = 0.7, mp5 = 1.1, spellCrit = 0.8, armor = 0.02 }),
		holy = W({ int = 1.5, spi = 1.3, sta = 0.7, heal = 1.0, sp = 0.7, mp5 = 1.2, spellCrit = 0.7, armor = 0.02 }),
	},
	SHAMAN = {
		elemental = W({ int = 1.3, sta = 0.6, sp = 1.0, spellHit = 2.0, spellCrit = 1.4, haste = 1.1, armor = 0.03 }),
		enhancement = W({ agi = 1.6, str = 1.5, sta = 0.7, int = 0.5, ap = 1.0, sp = 0.5, hit = 2.1, crit = 1.5, armor = 0.04, dps = 3.2 }),
		restoration = W({ int = 1.5, spi = 1.0, sta = 0.7, heal = 1.0, sp = 0.7, mp5 = 1.2, armor = 0.03 }),
	},
	MAGE = {
		frost = W({ int = 1.3, spi = 0.6, sta = 0.6, sp = 1.0, spellHit = 2.0, spellCrit = 1.3, haste = 1.1, armor = 0.01 }),
		fire = W({ int = 1.2, spi = 0.5, sta = 0.6, sp = 1.0, spellHit = 2.1, spellCrit = 1.6, haste = 1.2, armor = 0.01 }),
		arcane = W({ int = 1.5, spi = 0.7, sta = 0.6, sp = 1.0, spellHit = 2.0, spellCrit = 1.2, haste = 1.0, armor = 0.01 }),
	},
	WARLOCK = {
		affliction = W({ int = 1.2, sta = 0.8, spi = 0.4, sp = 1.0, spellHit = 2.0, spellCrit = 1.3, haste = 1.1, armor = 0.02 }),
		demonology = W({ int = 1.2, sta = 1.0, spi = 0.4, sp = 1.0, spellHit = 1.9, spellCrit = 1.2, haste = 1.0, armor = 0.03 }),
		destruction = W({ int = 1.2, sta = 0.7, sp = 1.0, spellHit = 2.1, spellCrit = 1.5, haste = 1.2, armor = 0.02 }),
	},
	DRUID = {
		feral = W({ agi = 2.2, str = 1.2, sta = 0.8, ap = 1.0, feralAp = 1.0, hit = 2.2, crit = 1.6, haste = 1.0, armor = 0.04, dps = 3.2 }),
		bear = W({ sta = 2.0, agi = 1.3, str = 0.8, armor = 0.14, dodge = 1.3, defense = 1.2, hit = 1.0, ap = 0.4, dps = 1.1 }),
		balance = W({ int = 1.3, spi = 0.7, sta = 0.6, sp = 1.0, spellHit = 2.0, spellCrit = 1.4, haste = 1.1, armor = 0.02 }),
		restoration = W({ int = 1.5, spi = 1.2, sta = 0.7, heal = 1.0, sp = 0.7, mp5 = 1.2, armor = 0.02 }),
	},
}

local DEFAULT_BUILD = {
	WARRIOR = "arms",
	PALADIN = "retribution",
	HUNTER = "beast_mastery",
	ROGUE = "combat",
	PRIEST = "shadow",
	SHAMAN = "elemental",
	MAGE = "frost",
	WARLOCK = "affliction",
	DRUID = "feral",
}

local BUILD_LABEL = {
	arms = "Arms", fury = "Fury", protection = "Protection",
	retribution = "Retribution", holy = "Holy",
	beast_mastery = "Beast Mastery", marksmanship = "Marksmanship", survival = "Survival",
	combat = "Combat", assassination = "Assassination", subtlety = "Subtlety",
	shadow = "Shadow", discipline = "Discipline",
	elemental = "Elemental", enhancement = "Enhancement", restoration = "Restoration",
	frost = "Frost", fire = "Fire", arcane = "Arcane",
	affliction = "Affliction", demonology = "Demonology", destruction = "Destruction",
	feral = "Feral", bear = "Bear", balance = "Balance",
}

-- Talent tab order on this client.
local TAB_BUILD = {
	WARRIOR = { "arms", "fury", "protection" },
	PALADIN = { "holy", "protection", "retribution" },
	HUNTER = { "beast_mastery", "marksmanship", "survival" },
	ROGUE = { "assassination", "combat", "subtlety" },
	PRIEST = { "discipline", "holy", "shadow" },
	SHAMAN = { "elemental", "enhancement", "restoration" },
	MAGE = { "arcane", "fire", "frost" },
	WARLOCK = { "affliction", "demonology", "destruction" },
	DRUID = { "balance", "feral", "restoration" },
}

function GearBetterWeights.Builds(classFile)
	return BUILDS[classFile]
end

function GearBetterWeights.DefaultBuild(classFile)
	return DEFAULT_BUILD[classFile]
end

function GearBetterWeights.Label(build)
	return BUILD_LABEL[build] or build
end

function GearBetterWeights.TabBuild(classFile, tab)
	local tabs = TAB_BUILD[classFile]
	return tabs and tabs[tab] or nil
end

function GearBetterWeights.For(classFile, build, level)
	local class = BUILDS[classFile]
	local base = class and (class[build] or class[DEFAULT_BUILD[classFile]])
	if not base then return nil end
	level = tonumber(level) or 1
	local out = {}
	for key, value in pairs(base) do
		out[key] = value
	end
	-- Early levels: stamina and the main stat carry more of the fight.
	if level < 20 then
		out.sta = (out.sta or 0) * 1.35
		out.armor = (out.armor or 0) * 1.2
		out.hit = (out.hit or 0) * 0.7
		out.crit = (out.crit or 0) * 0.75
		out.spellHit = (out.spellHit or 0) * 0.7
		out.spellCrit = (out.spellCrit or 0) * 0.75
	elseif level < 40 then
		out.sta = (out.sta or 0) * 1.15
		out.hit = (out.hit or 0) * 0.9
	end
	return out
end
