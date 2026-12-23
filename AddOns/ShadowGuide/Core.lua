--[[
  Shadow Guide — Forever Shadow Priest leveling companion.
  Talent order matches the in-game Forever "Talent Order" guide.
  Next point is computed from spent ranks (C_Traits), not only level.
]]

local ADDON = ...
local PREFIX = "|cffb266ffShadow Guide|r: "

ShadowGuideDB = ShadowGuideDB or {}

local db
local main
local page = 1
local talentUI

local PAGES
-- Forward decls (Lua 5.1) — ding toast calls these before BuildMain is assigned
local BuildMain, ShowMain, RefreshPage

local function Print(msg)
	DEFAULT_CHAT_FRAME:AddMessage(PREFIX .. tostring(msg))
end

local function EnsureDB()
	if type(ShadowGuideDB) ~= "table" then ShadowGuideDB = {} end
	db = ShadowGuideDB
	db.point = db.point or "CENTER"
	db.rel = db.rel or "CENTER"
	db.x = db.x or 0
	db.y = db.y or 120
	db.wandCue = false
	db.manaPct = tonumber(db.manaPct) or 35
	db.shown = db.shown ~= false
	db.dingToast = db.dingToast ~= false -- popup next talent on level-up
	db.dingOpen = db.dingOpen ~= false -- also open the guide to Talent tab
end

local function SafeNumber(v)
	if type(v) ~= "number" then return nil end
	if issecretvalue and issecretvalue(v) then return nil end
	return v
end

local function SafeString(v)
	if type(v) ~= "string" then return nil end
	if issecretvalue and issecretvalue(v) then return nil end
	return v
end

local function PlayerLevel()
	return SafeNumber(UnitLevel("player")) or 1
end

local function IsPriest()
	local _, class = UnitClass("player")
	return class == "PRIEST"
end

-- ---------------------------------------------------------------------------
-- Forever Shadow leveling order (topbuilds / Forever Talent Order)
-- Matches: Focus → Reach → Flay → Weaving → Imp Mind Blast 31–35 → …
-- ---------------------------------------------------------------------------

local PATH = {
	{ level = 10, name = "Wand Specialization", rank = 1, max = 2, tree = "Discipline", why = "early damage is mostly wand" },
	{ level = 11, name = "Wand Specialization", rank = 2, max = 2, tree = "Discipline", why = "+25% wand damage" },
	{ level = 12, name = "Spirit Tap", rank = 1, max = 5, tree = "Shadow", why = "killing blows fuel mana" },
	{ level = 13, name = "Spirit Tap", rank = 2, max = 5, tree = "Shadow", why = "higher Spirit Tap chance" },
	{ level = 14, name = "Spirit Tap", rank = 3, max = 5, tree = "Shadow", why = "higher Spirit Tap chance" },
	{ level = 15, name = "Spirit Tap", rank = 4, max = 5, tree = "Shadow", why = "higher Spirit Tap chance" },
	{ level = 16, name = "Spirit Tap", rank = 5, max = 5, tree = "Shadow", why = "100% Spirit Tap on kill" },
	{ level = 17, name = "Improved Shadow Word: Pain", rank = 1, max = 2, tree = "Shadow", why = "longer SW:P" },
	{ level = 18, name = "Improved Shadow Word: Pain", rank = 2, max = 2, tree = "Shadow", why = "+6s SW:P" },
	{ level = 19, name = "Shadow Focus", rank = 1, max = 5, tree = "Shadow", why = "+Shadow hit" },
	{ level = 20, name = "Shadow Focus", rank = 2, max = 5, tree = "Shadow", why = "+Shadow hit" },
	{ level = 21, name = "Shadow Focus", rank = 3, max = 5, tree = "Shadow", why = "+Shadow hit" },
	{ level = 22, name = "Shadow Reach", rank = 1, max = 2, tree = "Shadow", why = "+10% Shadow range" },
	{ level = 23, name = "Shadow Reach", rank = 2, max = 2, tree = "Shadow", why = "+20% Shadow range" },
	{ level = 24, name = "Mind Flay", rank = 1, max = 1, tree = "Shadow", why = "replaces Smite as filler" },
	{ level = 25, name = "Improved Mind Flay", rank = 1, max = 2, tree = "Shadow", why = "Flay ticks ramp up" },
	{ level = 26, name = "Improved Mind Flay", rank = 2, max = 2, tree = "Shadow", why = "stronger Flay channel" },
	{ level = 27, name = "Vampiric Embrace", rank = 1, max = 1, tree = "Shadow", why = "sustain + Spirit Tap on VE kills" },
	{ level = 28, name = "Shadow Weaving", rank = 1, max = 3, tree = "Shadow", why = "stack Shadow damage taken" },
	{ level = 29, name = "Shadow Weaving", rank = 2, max = 3, tree = "Shadow", why = "stronger Weaving stacks" },
	{ level = 30, name = "Shadow Weaving", rank = 3, max = 3, tree = "Shadow", why = "100% Weaving chance" },
	{ level = 31, name = "Improved Mind Blast", rank = 1, max = 5, tree = "Shadow", why = "shorter MB cooldown" },
	{ level = 32, name = "Improved Mind Blast", rank = 2, max = 5, tree = "Shadow", why = "shorter MB cooldown" },
	{ level = 33, name = "Improved Mind Blast", rank = 3, max = 5, tree = "Shadow", why = "MB more often" },
	{ level = 34, name = "Improved Mind Blast", rank = 4, max = 5, tree = "Shadow", why = "even shorter MB CD" },
	{ level = 35, name = "Improved Mind Blast", rank = 5, max = 5, tree = "Shadow", why = "Mind Blast −2.5s cooldown" },
	{ level = 36, name = "Dark Inspiration", rank = 1, max = 5, tree = "Shadow", why = "MB/Flay buff party Spirit" },
	{ level = 37, name = "Dark Inspiration", rank = 2, max = 5, tree = "Shadow", why = "stronger Spirit buff" },
	{ level = 38, name = "Silence", rank = 1, max = 1, tree = "Shadow", why = "interrupt casters" },
	{ level = 39, name = "Darkness", rank = 1, max = 5, tree = "Shadow", why = "+Shadow damage" },
	{ level = 40, name = "Darkness", rank = 2, max = 5, tree = "Shadow", why = "+Shadow damage" },
	{ level = 41, name = "Darkness", rank = 3, max = 5, tree = "Shadow", why = "+Shadow damage" },
	{ level = 42, name = "Shadowform", rank = 1, max = 1, tree = "Shadow", why = "half Shadow mana cost" },
	{ level = 43, name = "Darkness", rank = 4, max = 5, tree = "Shadow", why = "+Shadow damage" },
	{ level = 44, name = "Darkness", rank = 5, max = 5, tree = "Shadow", why = "+10% Shadow damage" },
	{ level = 45, name = "Twin Disciplines", rank = 1, max = 5, tree = "Discipline", why = "instant spell power" },
	{ level = 46, name = "Twin Disciplines", rank = 2, max = 5, tree = "Discipline", why = "instant spell power" },
	{ level = 47, name = "Twin Disciplines", rank = 3, max = 5, tree = "Discipline", why = "instant spell power" },
	{ level = 48, name = "Twin Disciplines", rank = 4, max = 5, tree = "Discipline", why = "instant spell power" },
	{ level = 49, name = "Twin Disciplines", rank = 5, max = 5, tree = "Discipline", why = "+5% instant spells" },
	{ level = 50, name = "Mental Strength", rank = 1, max = 5, tree = "Discipline", why = "+Intellect" },
	{ level = 51, name = "Mental Strength", rank = 2, max = 5, tree = "Discipline", why = "+Intellect" },
	{ level = 52, name = "Mental Strength", rank = 3, max = 5, tree = "Discipline", why = "+Intellect" },
	{ level = 53, name = "Mental Strength", rank = 4, max = 5, tree = "Discipline", why = "+Intellect" },
	{ level = 54, name = "Mental Strength", rank = 5, max = 5, tree = "Discipline", why = "max Intellect" },
	{ level = 55, name = "Inner Focus", rank = 1, max = 1, tree = "Discipline", why = "next spell free + crit" },
	{ level = 56, name = "Meditation", rank = 1, max = 3, tree = "Discipline", why = "mana regen while casting" },
	{ level = 57, name = "Meditation", rank = 2, max = 3, tree = "Discipline", why = "more regen while casting" },
	{ level = 58, name = "Meditation", rank = 3, max = 3, tree = "Discipline", why = "max casting regen" },
	{ level = 59, name = "Mental Agility", rank = 1, max = 3, tree = "Discipline", why = "cheaper instants" },
	{ level = 60, name = "Mental Agility", rank = 2, max = 3, tree = "Discipline", why = "cheaper instants" },
}

local ICON_FALLBACK = {
	["Wand Specialization"] = "Interface\\Icons\\INV_Wand_02",
	["Spirit Tap"] = "Interface\\Icons\\Spell_Shadow_Requiem",
	["Improved Shadow Word: Pain"] = "Interface\\Icons\\Spell_Shadow_ShadowWordPain",
	["Improved Mind Blast"] = "Interface\\Icons\\Spell_Shadow_UnholyFrenzy",
	["Mind Flay"] = "Interface\\Icons\\Spell_Shadow_SiphonMana",
	["Improved Mind Flay"] = "Interface\\Icons\\Spell_Shadow_SiphonMana",
	["Shadow Reach"] = "Interface\\Icons\\Spell_Shadow_ChillTouch",
	["Shadow Focus"] = "Interface\\Icons\\Spell_Shadow_AntiShadow",
	["Vampiric Embrace"] = "Interface\\Icons\\Spell_Shadow_UnsummonBuilding",
	["Dark Inspiration"] = "Interface\\Icons\\Spell_Shadow_ManaBurn",
	["Devouring Contagion"] = "Interface\\Icons\\Spell_Shadow_BlackPlague",
	["Silence"] = "Interface\\Icons\\Spell_Shadow_ImpPhaseShift",
	["Shadow Weaving"] = "Interface\\Icons\\Spell_Shadow_ShadowBolt",
	["Darkness"] = "Interface\\Icons\\Spell_Shadow_Twilight",
	["Shadowform"] = "Interface\\Icons\\Spell_Shadow_Shadowform",
	["Blackout"] = "Interface\\Icons\\Spell_Shadow_GatherShadows",
	["Improved Psychic Scream"] = "Interface\\Icons\\Spell_Shadow_PsychicScream",
	["Twin Disciplines"] = "Interface\\Icons\\Spell_Holy_SealOfWisdom",
	["Mental Strength"] = "Interface\\Icons\\Spell_Nature_EnchantArmor",
	["Inner Focus"] = "Interface\\Icons\\Spell_Frost_WindWalkOn",
	["Mental Agility"] = "Interface\\Icons\\Ability_Hibernation",
	["Improved Power Word: Shield"] = "Interface\\Icons\\Spell_Holy_PowerWordShield",
	["Meditation"] = "Interface\\Icons\\Spell_Nature_Sleep",
	["Early Demise"] = "Interface\\Icons\\Spell_Shadow_ChillTouch",
}

local TREE_COLOR = {
	Discipline = { 0.95, 0.82, 0.40 },
	Shadow = { 0.78, 0.58, 1.0 },
	Holy = { 1.0, 0.92, 0.55 },
}

local iconCache = {}
local spentCache = {}
local spentCacheAt = 0
local iconFromTraits = {} -- name -> texture from C_Traits defs

local function ResolveIcon(name)
	if not name then return 134400 end
	if iconCache[name] then return iconCache[name] end
	local tex = iconFromTraits[name]

	if not tex and C_Spell and C_Spell.GetSpellInfo then
		local ok, info = pcall(C_Spell.GetSpellInfo, name)
		if ok and info and info.iconID then tex = info.iconID end
	end
	if not tex and GetSpellInfo then
		local ok, _, _, icon = pcall(GetSpellInfo, name)
		if ok and icon then tex = icon end
	end

	tex = tex or ICON_FALLBACK[name] or 134400
	iconCache[name] = tex
	return tex
end

local function SetIcon(tex, name)
	if not tex then return end
	local icon = ResolveIcon(name)
	tex:SetTexture(icon)
	if type(icon) == "string" then
		tex:SetTexCoord(0.07, 0.93, 0.07, 0.93)
	else
		tex:SetTexCoord(0.08, 0.92, 0.08, 0.92)
	end
end

-- Scan spent talent ranks via C_Traits (Forever)
local function ScanSpentRanks(force)
	local now = GetTime and GetTime() or 0
	if not force and spentCacheAt > 0 and (now - spentCacheAt) < 1.5 then
		return spentCache
	end
	wipe(spentCache)

	local configID
	if C_ClassTalents and C_ClassTalents.GetActiveConfigID then
		local ok, id = pcall(C_ClassTalents.GetActiveConfigID)
		if ok then configID = SafeNumber(id) end
	end
	if not configID and C_Traits and C_Traits.GetConfigsByType and Enum and Enum.TraitConfigType then
		local kind = Enum.TraitConfigType.CamelotCombat or Enum.TraitConfigType.Combat
		local ok, ids = pcall(C_Traits.GetConfigsByType, kind)
		if ok and type(ids) == "table" then
			for _, id in ipairs(ids) do
				local n = SafeNumber(id)
				if n and n > 0 then configID = n break end
			end
		end
	end

	if configID and C_Traits and C_Traits.GetConfigInfo and C_Traits.GetTreeNodes and C_Traits.GetNodeInfo then
		local ok, config = pcall(C_Traits.GetConfigInfo, configID)
		if ok and type(config) == "table" and type(config.treeIDs) == "table" then
			local visited = {}
			for _, treeID in ipairs(config.treeIDs) do
				local okNodes, nodes = pcall(C_Traits.GetTreeNodes, treeID)
				if okNodes and type(nodes) == "table" then
					for _, nodeID in ipairs(nodes) do
						if not visited[nodeID] then
							visited[nodeID] = true
							local okNode, node = pcall(C_Traits.GetNodeInfo, configID, nodeID)
							if okNode and type(node) == "table" then
								local rank = SafeNumber(node.currentRank) or SafeNumber(node.activeRank) or 0
								if rank > 0 then
									local entryID = node.activeEntry and SafeNumber(node.activeEntry.entryID)
									if not entryID and type(node.entryIDsWithCommittedRanks) == "table" then
										entryID = SafeNumber(node.entryIDsWithCommittedRanks[1])
									end
									if entryID and C_Traits.GetEntryInfo and C_Traits.GetDefinitionInfo then
										local okEntry, entry = pcall(C_Traits.GetEntryInfo, configID, entryID)
										if okEntry and type(entry) == "table" and entry.definitionID then
											local okDef, def = pcall(C_Traits.GetDefinitionInfo, entry.definitionID)
											if okDef and type(def) == "table" then
												local name = SafeString(def.overrideName)
												if not name and def.spellID and C_Spell and C_Spell.GetSpellInfo then
													local okS, si = pcall(C_Spell.GetSpellInfo, def.spellID)
													if okS and si then name = SafeString(si.name) end
												end
												if name then
													spentCache[name] = math.max(spentCache[name] or 0, rank)
													local icon = SafeNumber(def.overrideIcon)
													if not icon and def.spellID and C_Spell and C_Spell.GetSpellTexture then
														local okT, t = pcall(C_Spell.GetSpellTexture, def.spellID)
														if okT then icon = t end
													end
													if icon then
														iconFromTraits[name] = icon
														iconCache[name] = nil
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
			end
		end
	end

	-- Also pull ForeCast's live ranks if present
	if ForeCastDB and type(ForeCastDB.talentRanks) == "table" then
		for name, rank in pairs(ForeCastDB.talentRanks) do
			local r = SafeNumber(rank)
			if type(name) == "string" and r and r > 0 then
				spentCache[name] = math.max(spentCache[name] or 0, r)
			end
		end
	end

	spentCacheAt = now
	return spentCache
end

local function SpentRank(name)
	local ranks = ScanSpentRanks(false)
	return ranks[name] or 0
end

--- Forever Talent Order is one point per level from 10.
--- Prefer first unspent step on the path (matches what you actually took).
--- Fall back to the step for your current level if ranks are unknown.
--- levelOverride: use on PLAYER_LEVEL_UP — UnitLevel can lag one frame behind the ding.
local function FindNextStep(levelOverride)
	local level = SafeNumber(levelOverride) or PlayerLevel()
	if level < 10 then return PATH[1], 1, "level" end

	local ranks = ScanSpentRanks(true)
	local hasAny = false
	for _ in pairs(ranks) do hasAny = true break end
	if hasAny then
		for i, step in ipairs(PATH) do
			local have = ranks[step.name] or 0
			if have < step.rank then
				return step, i, "spent"
			end
		end
		return nil, #PATH + 1, "done"
	end

	for i, step in ipairs(PATH) do
		if step.level == level then
			return step, i, "level"
		end
	end
	for i, step in ipairs(PATH) do
		if step.level > level then
			return step, i, "level"
		end
	end
	return nil, #PATH + 1, "done"
end

local function FormatStep(step)
	if not step then return "?" end
	if step.max == 1 then
		return step.name
	end
	return string.format("%s  %d/%d", step.name, step.rank, step.max)
end

local function AnnounceNextTalent(levelOverride)
	local step = FindNextStep(levelOverride)
	if step then
		Print(string.format("Spend: %s (%s) — %s", FormatStep(step), step.tree, step.why or ""))
	else
		Print("Talent path complete through 60.")
	end
	return step
end

-- ---------------------------------------------------------------------------
-- Level-up toast (visible prompt — chat alone is easy to miss)
-- ---------------------------------------------------------------------------

local dingToast

local function HideDingToast()
	if dingToast then dingToast:Hide() end
end

local function BuildDingToast()
	if dingToast then return dingToast end
	local f = CreateFrame("Frame", "ShadowGuideDingToast", UIParent, "BackdropTemplate")
	f:SetSize(340, 110)
	f:SetPoint("BOTTOM", UIParent, "BOTTOM", 0, 120)
	BurroSkin.Paint(f, 0.97)
	f:SetFrameStrata("FULLSCREEN_DIALOG")
	f:SetFrameLevel(500)
	f:SetClampedToScreen(true)
	f:EnableMouse(true)
	f:Hide()

	local close = BurroSkin.Mark(f, "x")
	close:SetPoint("TOPRIGHT", -8, -8)
	close:SetScript("OnClick", HideDingToast)

	local eyebrow = f:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
	eyebrow:SetPoint("TOPLEFT", 14, -12)
	eyebrow:SetPoint("RIGHT", -28, 0)
	eyebrow:SetJustifyH("LEFT")
	BurroSkin.Ink(eyebrow, "accent")
	f.eyebrow = eyebrow

	local title = f:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge")
	title:SetPoint("TOPLEFT", eyebrow, "BOTTOMLEFT", 0, -4)
	title:SetPoint("RIGHT", -14, 0)
	title:SetJustifyH("LEFT")
	BurroSkin.Ink(title, "heading")
	f.title = title

	local why = f:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
	why:SetPoint("TOPLEFT", title, "BOTTOMLEFT", 0, -4)
	why:SetPoint("RIGHT", -14, 0)
	why:SetJustifyH("LEFT")
	why:SetWordWrap(true)
	f.why = why

	local openBtn = BurroSkin.Button(f)
	openBtn:SetSize(110, 22)
	openBtn:SetPoint("BOTTOMLEFT", 12, 10)
	openBtn:SetText("Open Guide")
	openBtn:SetScript("OnClick", function()
		HideDingToast()
		for i, p in ipairs(PAGES) do
			if p.key == "talents" then page = i break end
		end
		BuildMain()
		ShowMain(true)
	end)
	f.openBtn = openBtn

	local okBtn = BurroSkin.Button(f)
	okBtn:SetSize(70, 22)
	okBtn:SetPoint("LEFT", openBtn, "RIGHT", 6, 0)
	okBtn:SetText("Got it")
	okBtn:SetScript("OnClick", HideDingToast)

	dingToast = f
	return f
end

local function ShowDingToast(newLevel, step)
	EnsureDB()
	if db.dingToast == false then return end
	BuildMain()
	local f = BuildDingToast()
	local lv = SafeNumber(newLevel) or PlayerLevel()
	if step then
		f.eyebrow:SetText(string.format("Level %d — spend your talent point", lv))
		f.title:SetText(FormatStep(step))
		f.why:SetText(string.format("%s  ·  %s", step.tree or "Shadow", step.why or "next on the Forever path"))
	else
		f.eyebrow:SetText(string.format("Level %d", lv))
		f.title:SetText("Talent path complete")
		f.why:SetText("No more points on the Forever Shadow order through 60.")
	end
	f:Show()
	f:Raise()
	-- Auto-hide after a while so it doesn't stick forever
	if C_Timer and C_Timer.After then
		local token = (f.token or 0) + 1
		f.token = token
		C_Timer.After(45, function()
			if dingToast and dingToast.token == token and dingToast:IsShown() then
				dingToast:Hide()
			end
		end)
	end
end

local function OnPlayerLevelUp(newLevel)
	EnsureDB()
	if not IsPriest() then return end
	spentCacheAt = 0
	local level = SafeNumber(newLevel) or PlayerLevel()
	local step = FindNextStep(level)
	AnnounceNextTalent(level)
	ShowDingToast(level, step)

	for i, p in ipairs(PAGES) do
		if p.key == "talents" then page = i break end
	end
	if db.dingOpen then
		BuildMain()
		ShowMain(true)
	elseif main and main:IsShown() then
		RefreshPage()
	end
end

-- ---------------------------------------------------------------------------
-- Tip bands
-- ---------------------------------------------------------------------------

local function BandFor(level)
	if level < 10 then return 1
	elseif level < 20 then return 2
	elseif level < 30 then return 3
	elseif level < 40 then return 4
	elseif level < 50 then return 5
	else return 6
	end
end

local CONTENT = {
	{
		key = "now",
		title = "Right now",
		bands = {
			[1] = { "Get a wand ASAP. Pull, SW:P when known, then wand.", "Shield before ugly pulls. Drink between packs." },
			[2] = { "Wand Spec then Spirit Tap. Mind Blast > SW:P > wand.", "Skip Holy nuke ranks if gold is tight." },
			[3] = { "Mind Flay is filler. Still wand-finish for mana.", "VE helps sustain and Spirit Tap in groups." },
			[4] = { "Short openers; wand earlier when mana slides.", "Finish Improved Mind Blast 31–35; Silence at 38." },
			[5] = { "Shadowform is the mana break — keep it up.", "MB > SW:P > Plague > Flay* > wand (*drop if OOM)." },
			[6] = { "Same script, more ranks. Wand finish on trash.", "Use /fc for the live next-spell icon." },
		},
	},
	{
		key = "rotation",
		title = "Rotation",
		bands = {
			[1] = { "1) Smite/MB  2) SW:P  3) Wand", "Cast once each, then free wand damage." },
			[2] = { "1) Mind Blast  2) SW:P  3) Wand", "Extra MB only if mana is high." },
			[3] = { "1) MB  2) SW:P  3) Mind Flay if mana ok  4) Wand", "Wand finish saves you from OOM." },
			[4] = { "Skip Flay/Plague first under ~35% mana.", "AoE = SW:P several, then focus one." },
			[5] = { "Shadowform > MB > SW:P > Plague > Flay* > Wand", "SW:Death only when they will die." },
			[6] = { "Keep DoTs up; MB on CD when mana allows.", "Wand trash so Spirit Tap matters." },
		},
	},
	{
		key = "mana",
		title = "Mana & 5SR",
		bands = {
			[1] = { "Casting pauses spirit regen for 5s.", "Wand spends no mana — regen starts sooner." },
			[2] = { "Spirit Tap on killing blows is the engine.", "Land the last hit yourself." },
			[3] = { "OOM often? Cut Flay first, then Plague.", "Keep SW:P + MB + wand." },
			[4] = { "Pre-40 is painful. Shorter openers.", "Wand earlier — don't wait until empty." },
			[5] = { "Shadowform halves Shadow costs.", "Heals cancel it — re-enter after." },
			[6] = { "Same rules, bigger numbers.", "Kill speed often saves more mana than mp5." },
		},
	},
	{
		key = "talents",
		title = "Next talent",
		dynamic = "talents",
		bands = { [1] = {}, [2] = {}, [3] = {}, [4] = {}, [5] = {}, [6] = {} },
	},
	{
		key = "train",
		title = "Train / skip",
		bands = {
			[1] = { "Train SW:P, Mind Blast, shield, heals you use.", "Delay utility you never press." },
			[2] = { "Keep SW:P and Mind Blast current.", "Holy damage ranks are low priority." },
			[3] = { "Mind Flay ranks matter once it's filler.", "MC / Shackle / Fade can wait." },
			[4] = { "Shield/Fade > niche PvP ranks.", "Heal ranks only if you heal dungeons." },
			[5] = { "After Shadowform, Shadow ranks first.", "SW:Death = execute, not spam." },
			[6] = { "Near 60: SW:P, MB, Shield, Fort, Inner Fire.", "Optional ranks after core." },
		},
	},
}
PAGES = CONTENT

-- ---------------------------------------------------------------------------
-- Talent panel UI
-- ---------------------------------------------------------------------------

local ROW_H = 26
-- Column layout: Lv | Icon | Talent | Rank
local COL = { lv = 8, icon = 44, name = 70, rankRight = 10 }

local function MakePathRow(parent)
	local row = CreateFrame("Button", nil, parent)
	row:SetHeight(ROW_H)
	row:RegisterForClicks("LeftButtonUp")

	local bg = row:CreateTexture(nil, "BACKGROUND")
	bg:SetAllPoints()
	bg:SetColorTexture(1, 1, 1, 0)
	row.bg = bg

	local lv = row:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
	lv:SetPoint("LEFT", COL.lv, 0)
	lv:SetWidth(28)
	lv:SetJustifyH("LEFT")
	row.lv = lv

	local icon = row:CreateTexture(nil, "ARTWORK")
	icon:SetSize(18, 18)
	icon:SetPoint("LEFT", COL.icon, 0)
	row.icon = icon

	local name = row:CreateFontString(nil, "OVERLAY", "GameFontNormal")
	name:SetPoint("LEFT", COL.name, 0)
	name:SetJustifyH("LEFT")
	name:SetWordWrap(false)
	row.name = name

	local rank = row:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
	rank:SetPoint("RIGHT", -COL.rankRight, 0)
	rank:SetWidth(40)
	rank:SetJustifyH("RIGHT")
	row.rank = rank

	-- Name ends before rank column
	name:SetPoint("RIGHT", rank, "LEFT", -8, 0)

	row:SetScript("OnEnter", function(self)
		if self.step then
			GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
			GameTooltip:SetText(self.step.name, 1, 0.9, 1)
			local tipLv = self.lv and self.lv:GetText() or tostring(self.step.level)
			GameTooltip:AddLine(string.format("Spend at Lv %s  ·  %s", tipLv, self.step.tree), 0.7, 0.7, 0.8)
			if self.step.max > 1 then
				GameTooltip:AddLine(string.format("Rank %d / %d", self.step.rank, self.step.max), 0.75, 0.75, 0.8)
			end
			if self.step.why then GameTooltip:AddLine(self.step.why, 0.85, 0.85, 0.9, true) end
			GameTooltip:AddLine("Click: open Talents", 0.6, 0.8, 1)
			GameTooltip:Show()
		end
		if not self.isCurrent then
			self.bg:SetColorTexture(1, 1, 1, 0.07)
		end
	end)
	row:SetScript("OnLeave", function(self)
		GameTooltip:Hide()
		if self.isCurrent then
			self.bg:SetColorTexture(0.45, 0.28, 0.75, 0.50)
		elseif self.isDone then
			self.bg:SetColorTexture(1, 1, 1, 0.025)
		else
			self.bg:SetColorTexture(1, 1, 1, 0)
		end
	end)
	row:SetScript("OnClick", function()
		if ToggleTalentFrame then
			ToggleTalentFrame()
		elseif PlayerSpellsFrame_ToggleFrame then
			PlayerSpellsFrame_ToggleFrame("TalentsFrame")
		end
	end)

	return row
end

local function PaintPathRow(row, step, index, currentIndex, playerLevel)
	if not step then
		row:Hide()
		return
	end
	row:Show()
	row.step = step
	row.isCurrent = (index == currentIndex)
	row.isDone = (index < currentIndex)

	-- Lv column = when you spend it. Current row uses your real level when
	-- you're catching up (path slot 34 while you're 36 should show 36).
	local showLv = step.level
	if row.isCurrent and playerLevel and playerLevel > 0 then
		showLv = playerLevel
	elseif (not row.isDone) and playerLevel and currentIndex and currentIndex >= 1 and index > currentIndex then
		showLv = playerLevel + (index - currentIndex)
	end
	row.lv:SetText(tostring(showLv))
	SetIcon(row.icon, step.name)
	row.name:SetText(step.name)

	if step.max > 1 then
		row.rank:SetText(string.format("%d/%d", step.rank, step.max))
	else
		row.rank:SetText("—")
	end

	local tc = TREE_COLOR[step.tree] or { 0.9, 0.9, 0.9 }
	if row.isCurrent then
		row.bg:SetColorTexture(0.45, 0.28, 0.75, 0.50)
		row.name:SetTextColor(1, 0.95, 1)
		row.lv:SetTextColor(1, 0.9, 1)
		row.rank:SetTextColor(0.95, 0.85, 1)
		row.icon:SetDesaturated(false)
		row.icon:SetAlpha(1)
	elseif row.isDone then
		row.bg:SetColorTexture(1, 1, 1, 0.025)
		row.name:SetTextColor(0.48, 0.48, 0.52)
		row.lv:SetTextColor(0.42, 0.42, 0.48)
		row.rank:SetTextColor(0.4, 0.4, 0.45)
		row.icon:SetDesaturated(true)
		row.icon:SetAlpha(0.5)
	else
		row.bg:SetColorTexture(1, 1, 1, 0)
		row.name:SetTextColor(tc[1], tc[2], tc[3])
		row.lv:SetTextColor(0.75, 0.75, 0.8)
		row.rank:SetTextColor(0.6, 0.6, 0.65)
		row.icon:SetDesaturated(false)
		row.icon:SetAlpha(0.9)
	end
end

local function BuildTalentPanel(parent)
	local panel = CreateFrame("Frame", nil, parent)
	panel:SetPoint("TOPLEFT", 10, -58)
	panel:SetPoint("BOTTOMRIGHT", -10, 28)

	-- Hero
	local hero = CreateFrame("Button", nil, panel, "BackdropTemplate")
	hero:SetPoint("TOPLEFT", 0, 0)
	hero:SetPoint("TOPRIGHT", 0, 0)
	hero:SetHeight(78)
	hero:SetBackdrop({
		bgFile = "Interface\\Buttons\\WHITE8X8",
		edgeFile = "Interface\\Tooltips\\UI-Tooltip-Border",
		edgeSize = 10,
		insets = { left = 2, right = 2, top = 2, bottom = 2 },
	})
	hero:SetBackdropColor(BurroSkin.chip[1], BurroSkin.chip[2], BurroSkin.chip[3], 0.98)
	hero:SetBackdropBorderColor(BurroSkin.line[1], BurroSkin.line[2], BurroSkin.line[3], 1)
	hero:RegisterForClicks("LeftButtonUp")
	hero:SetScript("OnClick", function()
		if ToggleTalentFrame then ToggleTalentFrame() end
	end)
	hero:SetScript("OnEnter", function(self)
		GameTooltip:SetOwner(self, "ANCHOR_BOTTOM")
		GameTooltip:SetText("Open Talents to spend this point", 1, 1, 1)
		GameTooltip:Show()
		self:SetBackdropBorderColor(BurroSkin.accent[1], BurroSkin.accent[2], BurroSkin.accent[3], 1)
	end)
	hero:SetScript("OnLeave", function(self)
		GameTooltip:Hide()
		self:SetBackdropBorderColor(BurroSkin.line[1], BurroSkin.line[2], BurroSkin.line[3], 1)
	end)

	local badge = hero:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
	badge:SetPoint("TOPLEFT", 12, -8)
	BurroSkin.Ink(badge, "accent")
	hero.badge = badge

	local iconBorder = hero:CreateTexture(nil, "ARTWORK")
	iconBorder:SetSize(48, 48)
	iconBorder:SetPoint("LEFT", 12, -8)
	iconBorder:SetColorTexture(0.6, 0.4, 0.95, 1)

	local icon = hero:CreateTexture(nil, "OVERLAY")
	icon:SetSize(44, 44)
	icon:SetPoint("CENTER", iconBorder, "CENTER")
	hero.icon = icon
	hero.iconBorder = iconBorder

	local name = hero:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge")
	name:SetPoint("TOPLEFT", iconBorder, "TOPRIGHT", 12, 2)
	name:SetPoint("RIGHT", -12, 0)
	name:SetJustifyH("LEFT")
	hero.name = name

	local meta = hero:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
	meta:SetPoint("TOPLEFT", name, "BOTTOMLEFT", 0, -3)
	meta:SetPoint("RIGHT", -12, 0)
	meta:SetJustifyH("LEFT")
	meta:SetTextColor(0.8, 0.72, 0.95)
	hero.meta = meta

	local why = hero:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
	why:SetPoint("TOPLEFT", meta, "BOTTOMLEFT", 0, -3)
	why:SetPoint("RIGHT", -12, 0)
	why:SetJustifyH("LEFT")
	hero.why = why

	local cta = hero:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
	cta:SetPoint("BOTTOMRIGHT", -12, 8)
	cta:SetTextColor(0.55, 0.75, 1)
	cta:SetText("Click to open Talents")
	hero.cta = cta

	-- Column header (table)
	local header = CreateFrame("Frame", nil, panel)
	header:SetPoint("TOPLEFT", hero, "BOTTOMLEFT", 0, -8)
	header:SetPoint("TOPRIGHT", hero, "BOTTOMRIGHT", 0, -8)
	header:SetHeight(18)

	local hBg = header:CreateTexture(nil, "BACKGROUND")
	hBg:SetAllPoints()
	hBg:SetColorTexture(0.2, 0.12, 0.32, 0.85)

	local hLv = header:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
	hLv:SetPoint("LEFT", COL.lv, 0)
	hLv:SetTextColor(0.7, 0.65, 0.85)
	hLv:SetText("Lv")

	local hName = header:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
	hName:SetPoint("LEFT", COL.name, 0)
	hName:SetTextColor(0.7, 0.65, 0.85)
	hName:SetText("Talent")

	local hRank = header:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
	hRank:SetPoint("RIGHT", -COL.rankRight, 0)
	hRank:SetTextColor(0.7, 0.65, 0.85)
	hRank:SetText("Rank")

	panel.header = header

	-- Scroll list
	local list = CreateFrame("Frame", nil, panel, "BackdropTemplate")
	list:SetPoint("TOPLEFT", header, "BOTTOMLEFT", 0, -2)
	list:SetPoint("BOTTOMRIGHT", 0, 0)
	list:SetBackdrop({
		bgFile = "Interface\\Buttons\\WHITE8X8",
		edgeFile = "Interface\\Tooltips\\UI-Tooltip-Border",
		edgeSize = 8,
		insets = { left = 2, right = 2, top = 2, bottom = 2 },
	})
	list:SetBackdropColor(BurroSkin.bg[1], BurroSkin.bg[2], BurroSkin.bg[3], 0.9)
	list:SetBackdropBorderColor(BurroSkin.line[1], BurroSkin.line[2], BurroSkin.line[3], 1)

	local scroll = CreateFrame("ScrollFrame", nil, list)
	scroll:SetPoint("TOPLEFT", 4, -4)
	scroll:SetPoint("BOTTOMRIGHT", -4, 4)

	local content = CreateFrame("Frame", nil, scroll)
	content:SetHeight(#PATH * ROW_H)
	scroll:SetScrollChild(content)

	local function LayoutContent()
		local w = scroll:GetWidth()
		if not w or w < 50 then w = 400 end
		content:SetWidth(w)
		for _, row in ipairs(list.rows or {}) do
			row:SetWidth(w)
		end
	end

	local rows = {}
	for i = 1, #PATH do
		local row = MakePathRow(content)
		row:SetPoint("TOPLEFT", 0, -(i - 1) * ROW_H)
		rows[i] = row
	end
	list.rows = rows
	list.scroll = scroll
	list.content = content
	list.LayoutContent = LayoutContent

	scroll:SetScript("OnSizeChanged", LayoutContent)
	list:SetScript("OnShow", function()
		LayoutContent()
	end)

	list:EnableMouseWheel(true)
	list:SetScript("OnMouseWheel", function(_, delta)
		local cur = scroll:GetVerticalScroll() or 0
		local max = math.max(0, content:GetHeight() - (scroll:GetHeight() or 0))
		scroll:SetVerticalScroll(math.min(max, math.max(0, cur - delta * ROW_H * 3)))
	end)

	panel.hero = hero
	panel.list = list
	panel:Hide()
	return panel
end

local function RefreshTalentPanel()
	if not talentUI then return end
	local step, index = FindNextStep()
	local hero = talentUI.hero
	local level = PlayerLevel()

	if not step then
		hero.badge:SetText("PATH COMPLETE")
		hero.name:SetText("All points planned")
		hero.meta:SetText("Through level 60")
		hero.why:SetText("")
		hero.icon:Hide()
		hero.iconBorder:Hide()
	else
		hero.icon:Show()
		hero.iconBorder:Show()
		SetIcon(hero.icon, step.name)
		hero.badge:SetText(string.format("SPEND AT LEVEL %d", level))
		hero.name:SetText(step.name)
		local tc = TREE_COLOR[step.tree] or { 0.9, 0.9, 0.9 }
		hero.name:SetTextColor(tc[1], tc[2], tc[3])
		if step.max > 1 then
			hero.meta:SetText(string.format("Rank %d/%d  ·  %s", step.rank, step.max, step.tree))
		else
			hero.meta:SetText(step.tree)
		end
		hero.why:SetText(step.why or "")
	end

	if talentUI.list.LayoutContent then
		talentUI.list.LayoutContent()
	end

	local currentIndex = index or (#PATH + 1)
	for i, row in ipairs(talentUI.list.rows) do
		PaintPathRow(row, PATH[i], i, currentIndex, level)
	end

	-- Scroll so current row is visible near the top
	local scroll = talentUI.list.scroll
	local content = talentUI.list.content
	if scroll and content and currentIndex >= 1 then
		local viewH = scroll:GetHeight() or (8 * ROW_H)
		local target = math.max(0, (currentIndex - 2) * ROW_H)
		local max = math.max(0, content:GetHeight() - viewH)
		scroll:SetVerticalScroll(math.min(max, target))
	end
end

-- ---------------------------------------------------------------------------
-- Main window
-- ---------------------------------------------------------------------------

local function SetLines(container, lines)
	container.text:SetText(table.concat(lines, "\n\n"))
end

local function UpdateTabHilite()
	if not main or not main.tabs then return end
	for i, btn in ipairs(main.tabs) do
		if i == page then
			btn:GetFontString():SetTextColor(BurroSkin.heading[1], BurroSkin.heading[2], BurroSkin.heading[3])
			btn.bg:SetColorTexture(BurroSkin.accent[1], BurroSkin.accent[2], BurroSkin.accent[3], 0.35)
		else
			btn:GetFontString():SetTextColor(BurroSkin.muted[1], BurroSkin.muted[2], BurroSkin.muted[3])
			btn.bg:SetColorTexture(BurroSkin.chip[1], BurroSkin.chip[2], BurroSkin.chip[3], 0.95)
		end
	end
end

RefreshPage = function()
	if not main then return end
	local level = PlayerLevel()
	local band = BandFor(level)
	local p = PAGES[page]
	main.title:SetText("Shadow Guide")
	UpdateTabHilite()

	if p.dynamic == "talents" then
		local step = FindNextStep()
		if step then
			main.sub:SetText(string.format("Next: %s  ·  You Lv %d", FormatStep(step), level))
		else
			main.sub:SetText(string.format("Path complete  ·  You Lv %d", level))
		end
		main.text:Hide()
		if talentUI then
			talentUI:Show()
			RefreshTalentPanel()
		end
		return
	end

	if talentUI then talentUI:Hide() end
	main.text:Show()
	main.sub:SetText(string.format("%s  ·  Lv %d", p.title, level))

	local lines = {}
	if p.key == "now" then
		local step = FindNextStep()
		if step then
			lines[#lines + 1] = string.format("NEXT TALENT: %s — %s", FormatStep(step), step.why or "")
		end
	end
	for _, line in ipairs(p.bands[band] or p.bands[1] or {}) do
		lines[#lines + 1] = line
	end
	SetLines(main, lines)
end

ShowMain = function(show)
	EnsureDB()
	BuildMain()
	if show == nil then show = not main:IsShown() end
	db.shown = show and true or false
	main:SetShown(show)
	if show then
		ScanSpentRanks(true)
		RefreshPage()
	end
end

BuildMain = function()
	if main then return end
	local f = CreateFrame("Frame", "ShadowGuideFrame", UIParent, "BackdropTemplate")
	f:SetSize(db.w or 440, db.h or 420)
	f:SetPoint(db.point, UIParent, db.rel, db.x, db.y)
	BurroSkin.Paint(f, 0.97)
	f:EnableMouse(true)
	f:SetMovable(true)
	f:RegisterForDrag("LeftButton")
	f:SetScript("OnDragStart", f.StartMoving)
	f:SetScript("OnDragStop", function(self)
		self:StopMovingOrSizing()
		local point, _, rel, x, y = self:GetPoint(1)
		db.point, db.rel, db.x, db.y = point, rel, x, y
	end)
	f:SetFrameStrata("HIGH")
	f:SetFrameLevel(120)
	f:SetClampedToScreen(true)

	local title = f:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge")
	title:SetPoint("TOPLEFT", 14, -10)
	BurroSkin.Ink(title, "heading")
	f.title = title

	local sub = f:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
	sub:SetPoint("TOPLEFT", title, "BOTTOMLEFT", 0, -2)
	sub:SetPoint("RIGHT", -36, 0)
	sub:SetJustifyH("LEFT")
	f.sub = sub

	local close = BurroSkin.Mark(f, "x")
	close:SetPoint("TOPRIGHT", -8, -8)
	close:SetScript("OnClick", function() ShowMain(false) end)
	BurroSkin.FitHeader(f, { title = title, close = close, titleX = 14, titleY = -10, titleMin = 120 })

	local tabs = {}
	local tabLabels = { "Now", "Rot", "Mana", "Talent", "Train" }
	local tabX = 12
	for i, label in ipairs(tabLabels) do
		local btn = CreateFrame("Button", nil, f)
		btn:SetSize(78, 22)
		btn:SetPoint("TOPLEFT", tabX, -40)
		tabX = tabX + 82
		local bg = btn:CreateTexture(nil, "BACKGROUND")
		bg:SetAllPoints()
		bg:SetColorTexture(BurroSkin.chip[1], BurroSkin.chip[2], BurroSkin.chip[3], 0.95)
		btn.bg = bg
		local fs = btn:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
		fs:SetPoint("CENTER")
		fs:SetText(label)
		btn:SetFontString(fs)
		btn:SetScript("OnClick", function()
			page = i
			RefreshPage()
		end)
		btn:SetScript("OnEnter", function(self)
			if page ~= i then self.bg:SetColorTexture(BurroSkin.accent[1], BurroSkin.accent[2], BurroSkin.accent[3], 0.28) end
		end)
		btn:SetScript("OnLeave", function(self)
			UpdateTabHilite()
		end)
		tabs[i] = btn
	end
	f.tabs = tabs

	local text = f:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
	text:SetPoint("TOPLEFT", 16, -72)
	text:SetPoint("BOTTOMRIGHT", -16, 28)
	text:SetJustifyH("LEFT")
	text:SetJustifyV("TOP")
	text:SetWordWrap(true)
	text:SetSpacing(3)
	f.text = text

	talentUI = BuildTalentPanel(f)

	local mid = f:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
	mid:SetPoint("BOTTOM", 0, 8)
	mid:SetText("Drag to move  ·  scroll the list  ·  click a row to open Talents")

	BurroSkin.Resize(f, {
		minW = 360,
		minH = 280,
		resetW = 440,
		resetH = 420,
		onStop = function(frame, w, h)
			EnsureDB()
			db.w, db.h = w, h
			local point, _, rel, x, y = frame:GetPoint(1)
			if point then db.point, db.rel, db.x, db.y = point, rel, x, y end
		end,
	})

	main = f
	if db.shown then
		f:Show()
		RefreshPage()
	else
		f:Hide()
	end
end

-- ---------------------------------------------------------------------------
-- Events / slash
-- ---------------------------------------------------------------------------

local frame = CreateFrame("Frame")
frame:RegisterEvent("ADDON_LOADED")
frame:RegisterEvent("PLAYER_LOGIN")
frame:RegisterEvent("PLAYER_LEVEL_UP")
frame:RegisterEvent("TRAIT_CONFIG_UPDATED")
pcall(function() frame:RegisterEvent("ACTIVE_COMBAT_CONFIG_CHANGED") end)
pcall(function() frame:RegisterEvent("CHARACTER_POINTS_CHANGED") end)

frame:SetScript("OnEvent", function(_, event, arg1)
	if event == "ADDON_LOADED" and arg1 == ADDON then
		EnsureDB()
		return
	end
	if event == "PLAYER_LOGIN" then
		EnsureDB()
		if IsPriest() then
			Print("loaded · /sg · Forever Shadow talent path")
		else
			Print("loaded · /sg")
		end
		BuildMain()
		return
	end
	if event == "PLAYER_LEVEL_UP" then
		-- UnitLevel can lag; arg1 is the new level. Retry next frame if needed.
		local newLevel = SafeNumber(arg1)
		OnPlayerLevelUp(newLevel)
		if C_Timer and C_Timer.After then
			C_Timer.After(0.5, function()
				-- Re-resolve after UnitLevel / C_Traits catch up
				if IsPriest() and db.dingToast ~= false then
					local lv = math.max(PlayerLevel(), newLevel or 0)
					local step = FindNextStep(lv)
					ShowDingToast(lv, step)
					if main and main:IsShown() then RefreshPage() end
				end
			end)
		end
		return
	end
	if event == "TRAIT_CONFIG_UPDATED" or event == "ACTIVE_COMBAT_CONFIG_CHANGED" then
		spentCacheAt = 0
		HideDingToast() -- spent the point
		if main and main:IsShown() then RefreshPage() end
		return
	end
	if event == "CHARACTER_POINTS_CHANGED" then
		spentCacheAt = 0
		local delta = SafeNumber(arg1)
		-- Positive delta = gained a point (ding); negative = spent
		if delta and delta > 0 and IsPriest() then
			OnPlayerLevelUp(PlayerLevel())
		elseif delta and delta < 0 then
			HideDingToast()
		end
		if main and main:IsShown() then RefreshPage() end
	end
end)

local function Help()
	Print("/sg — toggle guide")
	Print("/sg talent — next unspent point (Forever path)")
	Print("/sg page <now|rotation|mana|talents|train>")
	Print("/sg ding on|off — popup next talent when you level")
	Print("/sg reset — reset window position")
end

SLASH_SHADOWGUIDE1 = "/sg"
SLASH_SHADOWGUIDE2 = "/shadowguide"
SLASH_SHADOWGUIDE3 = "/spguide"
SlashCmdList.SHADOWGUIDE = function(msg)
	EnsureDB()
	BuildMain()
	msg = (msg or ""):gsub("^%s+", ""):gsub("%s+$", "")
	local cmd, rest = msg:match("^(%S+)%s*(.*)$")
	cmd = cmd and cmd:lower() or ""

	if cmd == "" then
		ShowMain(not main:IsShown())
	elseif cmd == "help" or cmd == "?" then
		Help()
	elseif cmd == "talent" or cmd == "talents" or cmd == "next" then
		AnnounceNextTalent()
		for i, p in ipairs(PAGES) do
			if p.key == "talents" then page = i break end
		end
		ShowMain(true)
	elseif cmd == "page" then
		local key = (rest or ""):lower()
		local n = tonumber(key)
		if n and PAGES[n] then
			page = n
		else
			for i, p in ipairs(PAGES) do
				if p.key == key or p.title:lower():find(key, 1, true) then
					page = i
					break
				end
			end
		end
		ShowMain(true)
	elseif cmd == "ding" or cmd == "toast" then
		local sub = (rest or ""):lower()
		if sub == "on" then db.dingToast = true
		elseif sub == "off" then db.dingToast = false
		elseif sub == "test" then
			OnPlayerLevelUp(PlayerLevel())
			return
		else
			db.dingToast = not db.dingToast
		end
		Print("level-up toast " .. (db.dingToast and "on" or "off"))
	elseif cmd == "reset" then
		db.point, db.rel, db.x, db.y = "CENTER", "CENTER", 0, 120
		BuildMain()
		main:ClearAllPoints()
		main:SetPoint(db.point, UIParent, db.rel, db.x, db.y)
		Print("window position reset")
	else
		Help()
	end
end
