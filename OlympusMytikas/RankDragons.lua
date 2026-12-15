-- ===========================================================================
-- Olympus Mytikas 2.0 - RankDragons.lua
-- The guild's rank dragons, the same idea the main Olympus addon uses:
--   * the game's own elite-dragon art round the portrait on the target,
--     focus, player and party frames,
--   * a beast wreath (hunter) or fel flame ring (warlock) round the pet
--     portrait on the pet frame,
--   * the game's small elite-dragon mark before the name on nameplates, and
--   * the same mark before a guildmate's name in the game's chat.
-- The rank decides the dragon:
--   Eru Iluvatar (the guild master)   gold
--   Valar (the officers)              silver
--   Maiar                             bronze
--   Eonwe                             red
--   Chode (the entry rank)            none - a plain member
-- Only members of our own guild get one; nobody else is touched. Nothing is
-- sent, nothing is saved but the on/off switch.
--
-- One coiled dragon for every portrait, baked in the four tier colours
-- (Media\rank-dragon-gold / -silver / -bronze / -red, recoloured from the
-- one grey shading map Olympus ships for its bronze frames, mirrored in
-- the file). The game's winged atlases are only a fallback for a client
-- that cannot load a file. No texture coordinates anywhere.
--
-- Commands: /mytikas dragons on|off   (or /omg dragons)
-- ===========================================================================
local OM = _G.OlympusMytikas
if type(OM) ~= "table" then return end

local RD = {}
OM.RankDragons = RD

local MEDIA_SILVER = "Interface\\AddOns\\OlympusMytikas\\Media\\rank-dragon-silver"
local MEDIA_GOLD = "Interface\\AddOns\\OlympusMytikas\\Media\\rank-dragon-gold"
local MEDIA_BRONZE = "Interface\\AddOns\\OlympusMytikas\\Media\\rank-dragon-bronze"
local MEDIA_RED = "Interface\\AddOns\\OlympusMytikas\\Media\\rank-dragon-red"
local MEDIA_GOLD_R = "Interface\\AddOns\\OlympusMytikas\\Media\\rank-dragon-gold-r"
local MEDIA_SILVER_R = "Interface\\AddOns\\OlympusMytikas\\Media\\rank-dragon-silver-r"
local MEDIA_BRONZE_R = "Interface\\AddOns\\OlympusMytikas\\Media\\rank-dragon-bronze-r"
local MEDIA_RED_R = "Interface\\AddOns\\OlympusMytikas\\Media\\rank-dragon-red-r"

-- the game's own art (the target frame's gold and silver winged atlases)
local GOLD_ATLAS = "UI-HUD-UnitFrame-Target-PortraitOn-Boss-Gold-Winged"
local SILVER_ATLAS = "UI-HUD-UnitFrame-Target-PortraitOn-Boss-Rare-Silver-Winged"
local NP_GOLD = "nameplates-icon-elite-gold"
local NP_SILVER = "nameplates-icon-elite-silver"

-- x, y are the game's own offsets for its elite art: from the container's
-- top right (the target and focus frames) or turned round from the top left
-- (your own portrait and the party's). The silver atlas sits 3 px higher and
-- 3 px further out than the gold; a client without it gets the gold art,
-- stripped of colour and tinted steel.
local TIERS = {
	gold   = { atlas = GOLD_ATLAS,   x = 11, y = -4, r = 1, g = 1, b = 1, fallback = { atlas = SILVER_ATLAS, x = 11, y = -4, r = 1, g = 0.86, b = 0.30 },
	           path = MEDIA_GOLD, pathR = MEDIA_GOLD_R, file = { r = 1, g = 1, b = 1 } },
	silver = { atlas = SILVER_ATLAS, x = 8,  y = -7, r = 1, g = 1, b = 1,
	           path = MEDIA_SILVER, pathR = MEDIA_SILVER_R, file = { r = 1, g = 1, b = 1 },
	           fallback = { atlas = GOLD_ATLAS, x = 11, y = -4, desat = true,
	                        r = 0.86, g = 0.88, b = 0.92 } },
	bronze = { atlas = SILVER_ATLAS, x = 11, y = -4, desat = true, fallback = { atlas = GOLD_ATLAS, x = 11, y = -4, desat = true, r = 158 / 255, g = 118 / 255, b = 86 / 255 },
	           r = 158 / 255, g = 118 / 255, b = 86 / 255,
	           path = MEDIA_BRONZE, pathR = MEDIA_BRONZE_R, file = { r = 1, g = 1, b = 1 } },
	red    = { atlas = SILVER_ATLAS, x = 11, y = -4, desat = true, fallback = { atlas = GOLD_ATLAS, x = 11, y = -4, desat = true, r = 0.90, g = 0.16, b = 0.13 },
	           r = 0.90, g = 0.16, b = 0.13,
	           path = MEDIA_RED, pathR = MEDIA_RED_R, file = { r = 1, g = 1, b = 1 } },
}
local ORDER = { "gold", "silver", "bronze", "red" }

-- The rank names are the guild's own. Rank 0 is the guild master whatever the
-- client calls that rank, so it always gets the gold dragon. Chode is the entry
-- rank: its members wear no dragon at all, like a plain member in the guild
-- addon.
local RANK_TIER = {
	["eru iluvatar"] = "gold",
	["guild master"] = "gold",
	["valar"] = "silver",
	["maiar"] = "bronze",
	["eonwe"] = "red",
}

-- The left-hand art: the 220 x 180 art area of a 256 x 256 file, drawn on
-- screen at 110 x 90 - so the whole file is drawn at 128 (0.5 scale).
local MEDIA_LEFT, MEDIA_TOP = 7, 6
local TARGET_RIGHT, TARGET_TOP = 26, 19
local TARGET_PORTRAIT, PARTY_PORTRAIT = 58, 37
local PARTY_SCALE = PARTY_PORTRAIT / TARGET_PORTRAIT
local FILE_SIZE = 128
local NP_SIZE = 16

local rigs = {}
local partyRigs = {}
local marks = {}
local rankCache = {}
local cacheStamp = 0
local installed = false
local nameplatesHooked = false
local waiting = false

local function Secret(...)
	if type(issecretvalue) ~= "function" then return false end
	for i = 1, select("#", ...) do
		if issecretvalue((select(i, ...))) then return true end
	end
	return false
end

local function InCombat()
	return type(InCombatLockdown) == "function" and InCombatLockdown() == true
end

-- The timing source, or nil when the client has none (the tests). Every
-- throttle in this file waits on this instead of trusting GetTime blindly.
local function Now()
	if type(GetTime) ~= "function" then return nil end
	local ok, t = pcall(GetTime)
	if ok and type(t) == "number" then return t end
	return nil
end

-- May we make a texture on this frame, or move one, right now? Out of combat,
-- or where the client says the frame is not protected.
local function CanTouch(region)
	if not InCombat() then return true end
	local isProtected = type(region) == "table" and region.IsProtected
	if type(isProtected) ~= "function" then return false end
	local ok, protected = pcall(isProtected, region)
	return ok and not Secret(protected) and protected == false
end

local function AtlasExists(atlas)
	if type(atlas) ~= "string" or atlas == "" then return false end
	local info = C_Texture and C_Texture.GetAtlasInfo
	if type(info) ~= "function" then return true end
	local ok, v = pcall(info, atlas)
	return ok and v ~= nil
end

function RD.Enabled()
	local db = _G.OlympusMytikasDB
	return not (type(db) == "table" and db.rankDragons == false)
end

local function OurGuild()
	if type(GetGuildInfo) ~= "function" then return nil end
	local ok, guild = pcall(GetGuildInfo, "player")
	if not ok or Secret(guild) then return nil end
	if type(guild) ~= "string" or guild == "" then return nil end
	return guild
end

-- Our guild's name, asked once per roster generation (cacheStamp): the
-- portrait refresh and every nameplate mark ask for it, and a pcall of
-- GetGuildInfo each time is waste. The stamp moves exactly when guild
-- membership can have changed, so the cache lives one generation.
local ourGuildCache = { stamp = -1, name = nil }
local function OurGuildCached()
	if ourGuildCache.stamp ~= cacheStamp then
		ourGuildCache.name = OurGuild()
		ourGuildCache.stamp = cacheStamp
	end
	return ourGuildCache.name
end

-- "Eru Ilúvatar" and "Eru Iluvatar" are the same rank; so are "Eonwë" and
-- "Eonwe", "Valar" and "valar". Punctuation, accents and extra spaces are
-- ignored.
local function RankKey(name)
	if type(name) ~= "string" then return "" end
	-- Fold every Latin-1 accented letter (UTF-8 C3 xx) to its base letter
	-- BEFORE lowercasing: Lua's lower() turns the UTF-8 lead byte C3 into
	-- E3, which would hide the sequence. So "Eonwë", "Eönwe", "EÔnwe" and
	-- "Eonwe" are all the same rank. Any other non-letter bytes (combining
	-- marks included) are stripped below.
	local out = {}
	local i = 1
	while i <= #name do
		local b = name:byte(i)
		local b2 = name:byte(i + 1)
		local rep = nil
		if b == 195 and b2 then
			if b2 >= 128 and b2 <= 133 then rep = "a"
			elseif b2 == 134 then rep = "ae"
			elseif b2 >= 136 and b2 <= 139 then rep = "e"
			elseif b2 >= 140 and b2 <= 143 then rep = "i"
			elseif b2 == 144 then rep = "d"
			elseif b2 == 145 then rep = "n"
			elseif b2 >= 146 and b2 <= 150 then rep = "o"
			elseif b2 == 152 then rep = "o"
			elseif b2 >= 153 and b2 <= 156 then rep = "u"
			elseif b2 == 157 then rep = "y"
			elseif b2 >= 160 and b2 <= 165 then rep = "a"
			elseif b2 == 166 then rep = "ae"
			elseif b2 == 167 then rep = "c"
			elseif b2 >= 168 and b2 <= 171 then rep = "e"
			elseif b2 >= 172 and b2 <= 175 then rep = "i"
			elseif b2 == 176 then rep = "d"
			elseif b2 == 177 then rep = "n"
			elseif b2 >= 178 and b2 <= 182 then rep = "o"
			elseif b2 == 184 then rep = "o"
			elseif b2 >= 185 and b2 <= 188 then rep = "u"
			elseif b2 == 189 or b2 == 191 then rep = "y" end
		end
		if rep then
			out[#out + 1] = rep
			i = i + 2
		else
			out[#out + 1] = string.sub(name, i, i)
			i = i + 1
		end
	end
	local s = table.concat(out)
	s = s:lower()
	s = s:gsub("[^%a%s]", "")
	s = s:gsub("%s+", " ")
	s = s:gsub("^%s+", ""):gsub("%s+$", "")
	if s == "eru ilvatar" then s = "eru iluvatar" end -- (an accent the client wrote odd)
	return s
end
RD.RankKey = RankKey

-- The pure rule, so it can be checked without a game client.
function RD.TierFor(guild, rankName, rankIndex, ourGuild)
	if type(ourGuild) ~= "string" or ourGuild == "" then return nil end
	if type(guild) ~= "string" or guild == "" then return nil end
	if guild:lower() ~= ourGuild:lower() then return nil end
	if tonumber(rankIndex) == 0 then return "gold" end
	return RANK_TIER[RankKey(rankName)] or nil
end

-- The dragon a unit wears right now, or nil.
function RD.TierOf(unit)
	if not RD.Enabled() then return nil end
	if type(unit) ~= "string" or unit == "" then return nil end
	local guildKnown = false
	if type(GetGuildInfo) == "function" then
		local our = OurGuildCached()
		if our then
			local ok, guild, rankName, rankIndex = pcall(GetGuildInfo, unit)
			-- Only a real guild NAME means the client knows this unit's
			-- guild. An empty answer (a groupmate in another zone, whose
			-- guild data the client has not loaded) must fall through to
			-- the roster below - marking it "known" here left those
			-- targets with no dragon and no fallback, which is exactly
			-- the grouped-but-far-away bug.
			if ok and type(guild) == "string" and guild ~= "" and not Secret(guild, rankName, rankIndex) then
				guildKnown = true
				local tier = RD.TierFor(guild, rankName, rankIndex, our)
				if tier then return tier end
			end
		end
	end
	-- a unit definitively in another guild gets nothing, roster or not
	if guildKnown then return nil end
	-- GetGuildInfo can hand back secret values on this client, which would
	-- hide every portrait dragon; the roster (the same source guild chat
	-- uses, and our guild only) still knows the rank
	if type(UnitName) == "function" then
		local ok, name = pcall(UnitName, unit)
		if ok and not Secret(name) then
			-- full name first (chat lines carry full names); then the
			-- first name, because UnitName on this client often gives
			-- targets and party members by their first name only
			local tier = RD.ChatTier(name)
			if tier then return tier end
			return RD.TierFromFirstName(name)
		end
	end
	return nil
end

-- ---------------------------------------------------------------- portrait art
local function AtlasSpec(key)
	local t = TIERS[key]
	if type(t) ~= "table" then return nil end
	if AtlasExists(t.atlas) then return t end
	local f = t.fallback
	if type(f) == "table" and AtlasExists(f.atlas) then return f end
	return nil
end

-- Place the dragon on a right-hand portrait (target, focus): Olympus's
-- own anchoring from the container's top-right corner at the file size,
-- the mirrored file flipped so the coil lands round the portrait the
-- same way on both frames. The baked coiled files frame every tier in
-- its own colour; the game's winged atlases are only the fallback when
-- a file cannot load.
local function PlaceAtlas(rig, key)
	local tex = rig.tex[key]
	if not tex then return end
	local p = rig.portrait
	local pw, ph = TARGET_PORTRAIT, TARGET_PORTRAIT
	if type(p) == "table" and type(p.GetSize) == "function" then
		local ok, w, h = pcall(p.GetSize, p)
		if ok and type(w) == "number" and w >= 40 and w <= 80 then pw = w end
		if ok and type(h) == "number" and h >= 40 and h <= 80 then ph = h end
	end
	tex:ClearAllPoints()
	if rig.rightSide and rig.container then
		-- right-hand frames (target, focus): Olympus's own anchoring,
		-- the same on both - the mirrored file at file size, its
		-- top-right corner 11px right and 4px up from the container's
		-- corner, so the coil lands round the portrait either way
		tex:SetSize(FILE_SIZE, FILE_SIZE)
		tex:SetPoint("TOPRIGHT", rig.container, "TOPRIGHT", 11, -4)
	elseif type(p) == "table" and type(p.SetPoint) == "function" then
		local spec = rig.spec and rig.spec[key]
		if rig.fileTex and rig.fileTex[key] then
			-- the coiled file art's hole sits at about (0.42, 0.36) of the
			-- file (0.58, 0.36 on the mirrored right-hand copies); put
			-- that point on the portrait centre
			local holeX = rig.rightSide and 0.58 or 0.42
			local holeY = 0.36
			local size = math.max(pw, ph) * 2.21
			tex:SetSize(size, size)
			tex:SetPoint("TOPLEFT", p, "CENTER", -holeX * size, holeY * size)
		else
			local factor = (spec and spec.atlas == GOLD_ATLAS) and 2.1 or 1.6
			local size = math.max(pw, ph) * factor
			tex:SetSize(size, size)
			local dx, dy = 0, 0
			if spec and spec.atlas == SILVER_ATLAS then dx, dy = 3, 3 end
			tex:SetPoint("CENTER", p, "CENTER", dx, dy)
		end
	elseif rig.container and rig.spec and rig.spec[key] then
		tex:SetSize(FILE_SIZE, FILE_SIZE)
		tex:SetPoint("TOPRIGHT", rig.container, "TOPRIGHT", 11, -4)
	end
end

local function NewAtlasRig(container, portraitEl)
	local rig = { tex = {}, spec = {}, container = container, portrait = portraitEl, rightSide = true }
	for i = 1, #ORDER do
		local key = ORDER[i]
		local spec = AtlasSpec(key)
		if spec then
			local ok, tex = pcall(container.CreateTexture, container, nil, "ARTWORK", nil, 3)
			if ok and tex then
				tex:Hide()
				local dressed = false
				local fpath = spec.pathR or spec.path
				if fpath then
					dressed = pcall(tex.SetTexture, tex, fpath)
					if dressed then
						rig.fileTex = rig.fileTex or {}
						rig.fileTex[key] = true
						pcall(tex.SetVertexColor, tex, 1, 1, 1)
					end
				end
				if not dressed then
					dressed = pcall(tex.SetAtlas, tex, spec.atlas, true, nil, true)
					if dressed then
						if type(tex.SetDesaturated) == "function" then
							pcall(tex.SetDesaturated, tex, spec.desat == true)
						end
						pcall(tex.SetVertexColor, tex, spec.r or 1, spec.g or 1, spec.b or 1)
					end
				end
				if dressed then
					rig.tex[key] = tex
					rig.spec[key] = spec
					PlaceAtlas(rig, key)
				end
			end
		end
	end
	rig.atlas = true
	return rig
end

-- One texture per tier from the addon's own mirrored dragon, sized and placed
-- by the caller (the left-hand portraits). Every tier is its baked colour
-- file (gold, silver, bronze, red) - no tinting, no desaturation and no
-- texture coordinates.
local function NewFileRig(owner, place, scale, sublevel)
	local rig = { tex = {} }
	for i = 1, #ORDER do
		local key = ORDER[i]
		local spec = TIERS[key]
		local tint = spec.file
		local ok, tex = pcall(owner.CreateTexture, owner, nil, "ARTWORK", nil, sublevel or 3)
		if ok and tex then
			tex:Hide()
			local dressed = pcall(tex.SetTexture, tex, spec.path)
			if dressed then
				pcall(tex.SetVertexColor, tex, tint.r, tint.g, tint.b)
				place(tex, FILE_SIZE * scale)
				rig.tex[key] = tex
			end
		end
	end
	return rig
end

local function Show(rig, key)
	if type(rig) ~= "table" then return end
	if not rig.tex[key] then key = nil end
	for i = 1, #ORDER do
		local tex = rig.tex[ORDER[i]]
		if tex then
			if ORDER[i] == key then tex:Show() else tex:Hide() end
		end
	end
	if rig.atlas and key then PlaceAtlas(rig, key) end
	rig.shown = key
end

local function Refresh(unit)
	if unit == "target" and RD.RefreshPetBorder then pcall(RD.RefreshPetBorder) end
	local rig = rigs[unit]
	if not rig then return end
	if not RD.Enabled() then return Show(rig, nil) end
	local tier = RD.TierOf(unit)
	Show(rig, tier)
	-- Unit data (guild info, names) resolves a beat or two AFTER the
	-- target changes on this client - a nil tier for a grouped unit is
	-- re-probed a few times instead of waiting for the next event.
	if not tier and (unit == "target" or unit == "focus" or unit:match("^party%d+$")) then
		local tries = 0
		local function reprobe()
			tries = tries + 1
			if rigs[unit] ~= rig or not RD.Enabled() then return end
			local t2 = RD.TierOf(unit)
			if t2 and t2 ~= rig.shown then Show(rig, t2) return end
			if not t2 and tries < 4 and type(C_Timer) == "table" and type(C_Timer.After) == "function" then
				C_Timer.After(tries * 0.5, reprobe)
			end
		end
		if type(C_Timer) == "table" and type(C_Timer.After) == "function" then
			C_Timer.After(0.5, reprobe)
		end
	end
end

-- ---------------------------------------------------------------- portrait rigs
local RIGS = {
	{ unit = "target", frame = "TargetFrame", container = "TargetFrameContainer", hook = "CheckClassification", left = false },
	{ unit = "focus",  frame = "FocusFrame",  container = "TargetFrameContainer", hook = "CheckClassification", left = false },
	{ unit = "player", frame = "PlayerFrame",  container = "PlayerFrameContainer", left = true },
}

local function Install()
	if installed then return true end
	if InCombat() then
		waiting = true
		return false
	end
	local made = 0
	for i = 1, #RIGS do
		local spec = RIGS[i]
		local frame = _G[spec.frame]
		local container = type(frame) == "table" and frame[spec.container] or nil
		if type(container) == "table" and type(container.CreateTexture) == "function" then
			local rig
			if spec.left then
				local x, y = 11, -4
				rig = NewFileRig(container, function(tex, size)
					tex:SetSize(size, size)
					tex:SetPoint("TOPLEFT", container, "TOPLEFT", -(x + 2), y)
				end, 1, 3)
			else
				local portraitEl = type(frame) == "table" and (frame.Portrait or frame.portrait) or nil
				if type(portraitEl) ~= "table" then portraitEl = nil end
				rig = NewAtlasRig(container, portraitEl)
			end
			rigs[spec.unit] = rig
			made = made + 1
			if spec.hook and type(frame[spec.hook]) == "function" and type(hooksecurefunc) == "function" then
				local unit = spec.unit
				hooksecurefunc(frame, spec.hook, function()
					if RD.Enabled() then pcall(Refresh, unit) end
				end)
			end
		end
	end
	pcall(RD.InstallPetBorder)
	if made > 0 then installed = true end
	return installed
end

-- ---------------------------------------------------------------- pet portrait border
-- Hunters only for now (warlock later): one wreath round the pet portrait
-- on the pet frame (and on the target frame when your pet is the target),
-- chosen by the player's class (no species matching, no dragons).
-- Centred on the portrait texture itself when it can be found, so the
-- border hugs the pet portrait and never sprawls over neighbouring
-- frames; the frame corner is only the fallback anchor. The own-pet
-- copy is mirrored (its portrait sits on the left, like your own
-- frame); the target-of-pet copy keeps the original facing.
RD.PetBorderKey = function()
	if not RD.Enabled() then return nil end
	-- pet present? (UnitExists through Ask() comes back secret-filtered
	-- on this client, so read the pet GUID/name directly instead)
	local petHere = false
	if type(UnitGUID) == "function" then
		local okG, pg = pcall(UnitGUID, "pet")
		petHere = petHere or (okG and type(pg) == "string")
	end
	if not petHere and type(UnitName) == "function" then
		local okN, pn = pcall(UnitName, "pet")
		petHere = okN and type(pn) == "string"
	end
	if not petHere then return nil end
	if type(UnitClass) ~= "function" then return nil end
	-- the player's class never changes: settle it once (this runs on
	-- every target refresh and up to once a second, and UnitClass is one
	-- more protected call each time)
	if RD.petClassKnown then return RD.petClassKey end
	local ok, className, classFile = pcall(UnitClass, "player")
	if not ok then return nil end
	RD.petClassKnown = true
	if classFile == "HUNTER" or className == "Hunter" then
		RD.petClassKey = "hunter"
		return "hunter"
	end
	-- warlock pet border comes later
	RD.petClassKey = nil
	return nil
end

RD.RefreshPetBorder = function()
	-- the pet frame may not exist yet at login (it appears with the
	-- first summon): retry the install whenever we are asked to refresh
	if type(RD.petTex) ~= "table" and not RD.petInstalling then pcall(RD.InstallPetBorder) end
	if type(RD.petTex) ~= "table" and type(RD.petTargetTex) ~= "table" then return end
	local key = RD.PetBorderKey()
	-- This runs on every target refresh and up to once a second; the
	-- textures are only touched when the answer moved, so a steady
	-- refresh costs two table reads instead of the Show/Hide loops and
	-- the target-versus-pet GUID probes (the old copy wrote petShown
	-- but never compared it).
	if key ~= RD.petShown then
		RD.petShown = key
		if type(RD.petTex) == "table" then
			for k, tex in pairs(RD.petTex) do
				if k == key then tex:Show() else tex:Hide() end
			end
		end
	end
	if type(RD.petTargetTex) ~= "table" then return end
	local tkey = nil
	if key then
		local okU, isPet = pcall(UnitIsUnit, "target", "pet")
		if okU and isPet == true then
			tkey = key
		elseif type(UnitGUID) == "function" then
			local ok1, g1 = pcall(UnitGUID, "target")
			local ok2, g2 = pcall(UnitGUID, "pet")
			if ok1 and ok2 and type(g1) == "string" and type(g2) == "string" and g1 == g2 then
				tkey = key
			end
		end
	end
	if tkey ~= RD.petTargetShown then
		RD.petTargetShown = tkey
		for k, tex in pairs(RD.petTargetTex) do
			if k == tkey then tex:Show() else tex:Hide() end
		end
	end
end

RD.InstallPetBorder = function()
	RD.petInstalling = true
	local made = false
	local ownPath = {
		hunter = "Interface\\AddOns\\OlympusMytikas\\Media\\pet-hunter-r",
		warlock = "Interface\\AddOns\\OlympusMytikas\\Media\\pet-warlock-r",
	}
	local tgtPath = {
		hunter = "Interface\\AddOns\\OlympusMytikas\\Media\\pet-hunter",
		warlock = "Interface\\AddOns\\OlympusMytikas\\Media\\pet-warlock",
	}
	-- centre the border on a portrait texture, sized from it (the pet
	-- portrait is much smaller than the player/target portraits, so a
	-- fixed 128px slab anchored to a frame corner would sprawl)
	local function place(tex, pk, el, defSize, mirrored)
		local pw, ph = defSize, defSize
		if type(el) == "table" and type(el.GetSize) == "function" then
			local ok, w, h = pcall(el.GetSize, el)
			if ok and type(w) == "number" and w >= 24 and w <= 80 then pw = w end
			if ok and type(h) == "number" and h >= 24 and h <= 80 then ph = h end
		end
		local size = math.max(pw, ph) * 2.21
		tex:SetSize(size, size)
		if type(el) == "table" and type(el.SetPoint) == "function" then
			if pk == "warlock" then
				tex:SetPoint("CENTER", el, "CENTER", 0, 0)
			else
				local holeX = mirrored and 0.58 or 0.42
				tex:SetPoint("TOPLEFT", el, "CENTER", -holeX * size, 0.36 * size)
			end
			return true
		end
		return false
	end
	local frame = _G.PetFrame
	if type(frame) == "table" and type(frame.CreateTexture) == "function" and type(RD.petTex) ~= "table" then
		local pel = frame.Portrait or frame.portrait or frame.PortraitTexture
		if type(pel) ~= "table" then pel = rawget(_G, "PetFramePortraitTexture") or rawget(_G, "PetFramePortrait") end
		if type(pel) ~= "table" then pel = nil end
		for _, pk in ipairs({ "hunter", "warlock" }) do
			local ok, tex = pcall(frame.CreateTexture, frame, nil, "ARTWORK", nil, 7)
			if ok and tex and pcall(tex.SetTexture, tex, ownPath[pk]) then
				tex:Hide()
				if not place(tex, pk, pel, 32, true) then
					tex:SetSize(128, 128)
					tex:SetPoint("TOPLEFT", frame, "TOPLEFT", -13, -4)
				end
				RD.petTex = RD.petTex or {}
				RD.petTex[pk] = tex
				made = true
			end
		end
	end
	local tf = _G.TargetFrame
	local tcont = type(tf) == "table" and tf.TargetFrameContainer or nil
	if type(tcont) == "table" and type(tcont.CreateTexture) == "function" and type(RD.petTargetTex) ~= "table" then
		local pel = tf.Portrait or tf.portrait
		if type(pel) ~= "table" then pel = nil end
		for _, pk in ipairs({ "hunter", "warlock" }) do
			local ok, tex = pcall(tcont.CreateTexture, tcont, nil, "ARTWORK", nil, 7)
			if ok and tex and pcall(tex.SetTexture, tex, tgtPath[pk]) then
				tex:Hide()
				if not place(tex, pk, pel, 58, false) then
					tex:SetSize(128, 128)
					tex:SetPoint("TOPRIGHT", tcont, "TOPRIGHT", 11, -4)
				end
				RD.petTargetTex = RD.petTargetTex or {}
				RD.petTargetTex[pk] = tex
				made = true
			end
		end
	end
	RD.petInstalling = nil
	if RD.RefreshPetBorder then pcall(RD.RefreshPetBorder) end
	return made
end

-- Which member frame shows which party member now. Forever hands its frames
-- out from a pool, so this runs again whenever the pool is filled.
local function MapParty()
	if InCombat() then
		waiting = true
		return
	end
	local party = _G.PartyFrame
	if type(party) ~= "table" or type(party.PartyMemberFramePool) ~= "table" then return end
	local mapped = {}
	for i = 1, 4 do
		local frame = party["MemberFrame" .. i]
		local unit = "party" .. i
		local rig
		if type(frame) == "table" and frame.layoutIndex == i and type(frame.CreateTexture) == "function" then
			rig = partyRigs[frame]
			if not rig then
				-- the wings' tips reach the first letters of the name: the
				-- game's name and aggro glow go one level over the dragon, as
				-- Olympus raises them on these frames
				for _, key in ipairs({ "Name", "Flash" }) do
					local region = frame[key]
					if type(region) == "table" and type(region.SetDrawLayer) == "function" then
						pcall(region.SetDrawLayer, region, "ARTWORK", 2)
					end
				end
				local s = PARTY_SCALE
				rig = NewFileRig(frame, function(tex, size)
					tex:SetSize(size, size)
					tex:SetPoint("TOPLEFT", frame, "TOPLEFT",
						MEDIA_LEFT - (11 + TARGET_RIGHT) * s,
						(-4 + TARGET_TOP) * s - MEDIA_TOP)
				end, s, 1)
				partyRigs[frame] = rig
			end
		end
		rigs[unit] = rig
		if rig then mapped[rig] = true end
	end
	for _, rig in pairs(partyRigs) do
		if not mapped[rig] then Show(rig, nil) end
	end
end

-- ---------------------------------------------------------------- ElvUI unit frames
-- ElvUI replaces the Blizzard frames, so the portrait rigs above never show
-- for its users. The box dragon (Media\\box-dragon, drawn to the shape of a
-- unit frame: solid patterned top, scaled sides, open bottom) is anchored to
-- the ElvUI frame box itself - one texture per frame, tinted to the rank.
-- The pet frame is never dressed (pets hold no guild rank) and nothing is
-- drawn below the box, so a pet frame under it is never covered.
local ELV_ART = "Interface\\AddOns\\OlympusMytikas\\Media\\box-dragon"
local ELV_TINT = {
	gold = { 1.0, 0.82, 0.35 },
	silver = { 1.0, 1.0, 1.0 },
	bronze = { 0.80, 0.62, 0.38 },
	red = { 0.95, 0.34, 0.28 },
}
local elvRigs = {}

-- The frames ElvUI names, and the scratch list they are read into (kept
-- and refilled in place, so a refresh allocates nothing).
local ELV_NAMES = {
	"ElvUF_Player", "ElvUF_Target", "ElvUF_Focus",
	"ElvUF_PartyUnitButton1", "ElvUF_PartyUnitButton2", "ElvUF_PartyUnitButton3",
	"ElvUF_PartyUnitButton4", "ElvUF_PartyUnitButton5",
}
local elvList = {}

function RD.ElvFrames()
	local out, n = elvList, 0
	for i = 1, #ELV_NAMES do
		local nm = ELV_NAMES[i]
		local f = rawget(_G, nm)
		if type(f) == "table" and type(f.CreateTexture) == "function" then
			n = n + 1
			local unit = (nm == "ElvUF_Player" and "player")
				or (nm == "ElvUF_Target" and "target")
				or (nm == "ElvUF_Focus" and "focus")
			if not unit then
				local idx = nm:match("PartyUnitButton(%d)")
				unit = idx and ("party" .. idx) or nil
			end
			local e = out[n]
			if e then e.frame = f e.unit = unit
			else e = { frame = f, unit = unit } out[n] = e end
		end
	end
	for i = n + 1, #out do out[i] = nil end
	return out, n
end

local function ElvDress(entry)
	local f = entry.frame
	local w, h = 0, 0
	if type(f.GetWidth) == "function" then
		local okW, vW = pcall(f.GetWidth, f)
		if okW and type(vW) == "number" then w = vW end
	end
	if type(f.GetHeight) == "function" then
		local okH, vH = pcall(f.GetHeight, f)
		if okH and type(vH) == "number" then h = vH end
	end
	if w < 20 or h < 10 or w > 800 or h > 400 then return nil end
	local rig = elvRigs[f]
	if not rig then
		-- The dragon lives on its own holder frame parked well above the
		-- ElvUI frame's other children: ElvUI's background and health bar
		-- are child frames of their own, and a bare texture on the unit
		-- frame lost to them (the head vanished behind the frame).
		local okH, holder = pcall(CreateFrame, "Frame", nil, f)
		if not okH or type(holder) ~= "table" then return nil end
		local lvl = 0
		if type(f.GetFrameLevel) == "function" then
			local okL, vL = pcall(f.GetFrameLevel, f)
			if okL and type(vL) == "number" then lvl = vL end
		end
		pcall(holder.SetFrameLevel, holder, lvl + 100)
		pcall(holder.SetAllPoints, holder, f)
		local okT, tex = pcall(holder.CreateTexture, holder, nil, "OVERLAY", nil, 7)
		if not okT or type(tex) ~= "table" then return nil end
		pcall(tex.SetDrawLayer, tex, "OVERLAY", 7)
		rig = { tex = tex, holder = holder }
		elvRigs[f] = rig
	end
	if not rig.dressed then
		local okS = pcall(rig.tex.SetTexture, rig.tex, ELV_ART)
		if not okS then return nil end
		rig.dressed = true
	end
	rig.unit = entry.unit
	-- ElvUI raises its own children (health bar, portrait, backdrops) and
	-- even this frame's own level AFTER login - the holder was parked at
	-- the login-time level, so it could end up BELOW ElvUI's late-raised
	-- children and the dragon drew behind the frame's background. Re-read
	-- the level fresh on every dress (each refresh, each target/focus
	-- redress) and re-park the holder 100 over it.
	if type(f.GetFrameLevel) == "function" and type(rig.holder.SetFrameLevel) == "function" then
		local okL, vL = pcall(f.GetFrameLevel, f)
		if okL and type(vL) == "number" and vL >= 0 then
			pcall(rig.holder.SetFrameLevel, rig.holder, vL + 100)
		end
	end
	-- ElvUI resizes frames on profile and scale changes: keep current.
	-- The point is the frame's own bottom-left corner, so it only needs
	-- setting when the size changed (or once, on the first dress) - the
	-- old copy cleared and re-pointed the texture on every refresh even
	-- when nothing had moved.
	if rig.fw ~= w or rig.fh ~= h then
		local okW2 = pcall(rig.tex.SetWidth, rig.tex, w + 30)
		pcall(rig.tex.SetHeight, rig.tex, h + 16)
		pcall(rig.tex.ClearAllPoints, rig.tex)
		pcall(rig.tex.SetPoint, rig.tex, "BOTTOMLEFT", f, "BOTTOMLEFT", -15, 2)
		if okW2 ~= false then rig.fw, rig.fh = w, h end
	end
	-- The tier is pure from (guild, rank) and the roster: keep the last
	-- answer while the unit, its guid and the roster generation are all
	-- the same, and keep asking while there is no answer yet (a rank that
	-- resolves late must still land). Without this, every refresh asks
	-- TierOf again for every ElvUI frame - a guild-info call plus a
	-- roster walk, once a second per frame.
	local guid = nil
	if type(UnitGUID) == "function" then
		local okG, vG = pcall(UnitGUID, entry.unit)
		guid = okG and type(vG) == "string" and (not Secret(vG)) and vG or nil
	end
	local tier
	if rig.tier ~= nil and rig.tunit == entry.unit and rig.tguid == guid and rig.tstamp == cacheStamp then
		tier = rig.tier
	else
		tier = RD.TierOf(entry.unit)
		rig.tunit, rig.tguid, rig.tstamp, rig.tier = entry.unit, guid, cacheStamp, tier
	end
	local tint = tier and ELV_TINT[tier] or nil
	-- shownTier is false when the dragon is known hidden, the tier string
	-- when it is shown in that colour, and nil before the first touch.
	-- BOTH branches must be reachable from every state: the old copy put
	-- the whole block behind "shownTier ~= false", which made a hidden
	-- rig terminal - a rig dressed first with no target (login) or with a
	-- non-guild target could never show again when a guildmate arrived,
	-- which is exactly the ElvUI target-frame bug report. Now the state
	-- only moves when it genuinely changes, so a steady refresh costs
	-- nothing, but hidden -> shown always lands.
	if tint then
		if rig.shownTier ~= tier then
			pcall(rig.tex.SetVertexColor, rig.tex, tint[1], tint[2], tint[3])
			pcall(rig.tex.Show, rig.tex)
			rig.shownTier = tier
		end
	else
		if rig.shownTier ~= false then
			pcall(rig.tex.Hide, rig.tex)
			rig.shownTier = false
		end
	end
	return tier
end

function RD.InstallElv()
	if rawget(_G, "ElvUI") == nil then return false end
	local list, n = RD.ElvFrames()
	if not n or n == 0 then return false end
	for i = 1, #list do
		pcall(ElvDress, list[i])
	end
	return true
end
RD.InstallElv = RD.InstallElv

-- Re-dress just one unit's ElvUI rig (target/focus changes do not fire a
-- full refresh, so the target dragon would sit in its login state)
RD.ElvRedress = function(unit)
	for frame, rig in pairs(elvRigs) do
		if rig.unit == unit then
			pcall(ElvDress, { frame = frame, unit = unit })
		end
	end
end

-- ---------------------------------------------------------------- nameplates
local function Scale()
	local opt = NamePlateSetupOptions
	local scale = type(opt) == "table" and tonumber(opt.classificationScale) or nil
	if not scale or scale <= 0 or scale > 4 then scale = 1 end
	return scale
end

-- A friendly player's plate, as the game decides it, and never our own (the
-- personal resource display is a nameplate unit too).
local function FriendlyPlayer(unit)
	if type(UnitExists) ~= "function" then return false end
	local ok, exists = pcall(UnitExists, unit)
	if not ok or Secret(exists) or exists ~= true then return false end
	if type(UnitIsPlayer) ~= "function" then return false end
	local ok2, player = pcall(UnitIsPlayer, unit)
	if not ok2 or Secret(player) or player ~= true then return false end
	local me = UnitIsUnit and UnitIsUnit(unit, "player")
	local friend = UnitIsFriend and UnitIsFriend("player", unit)
	local attack = UnitCanAttack and UnitCanAttack("player", unit)
	if Secret(me, friend, attack) then return false end
	return me ~= true and friend == true and attack ~= true
end

-- Where the mark's right edge goes on the name: just left of its first letter.
local function Spot(name)
	local justify = type(name.GetJustifyH) == "function" and name:GetJustifyH() or "CENTER"
	local width = name:GetStringWidth()
	local box = type(name.GetWidth) == "function" and name:GetWidth() or nil
	if Secret(justify, width, box) or type(width) ~= "number" or width <= 0 then return nil end
	if type(box) == "number" and box > 0 and width > box then width = box end
	local gap = 2
	if justify == "LEFT" then return "LEFT", -gap end
	if justify == "RIGHT" then return "RIGHT", -math.floor(width + gap + 0.5) end
	return "CENTER", -math.floor(width / 2 + gap + 0.5)
end

local function MarkAtlas(key)
	local t = TIERS[key]
	if type(t) ~= "table" then return nil end
	if key == "gold" then return NP_GOLD, false, 1, 1, 1 end
	if key == "silver" then
		if AtlasExists(NP_SILVER) then return NP_SILVER, false, 1, 1, 1 end
		return NP_GOLD, true, 0.86, 0.88, 0.92
	end
	if key == "bronze" then return NP_GOLD, true, 158 / 255, 118 / 255, 86 / 255 end
	if key == "red" then return NP_GOLD, true, 0.90, 0.16, 0.13 end
	return NP_GOLD, true, t.r or 1, t.g or 1, t.b or 1
end

local function DressMark(tex, key)
	local atlas, desat, r, g, b = MarkAtlas(key)
	if not atlas or not AtlasExists(atlas) then return false end
	local ok = pcall(tex.SetAtlas, tex, atlas)
	if not ok then return false end
	if type(tex.SetDesaturated) == "function" then pcall(tex.SetDesaturated, tex, desat == true) end
	pcall(tex.SetVertexColor, tex, r, g, b)
	return true
end

local function MarkHide(frame)
	local m = marks[frame]
	-- m.key says a mark was placed on this plate; without it the texture
	-- was never shown, so there is nothing to hide (the game rewrites the
	-- plate name many times a second - do not call Hide on every one)
	if m and m.key then
		if m.tex then m.tex:Hide() end
		m.key = nil
		m.shown = nil
		m.point, m.x, m.size = nil, nil, nil
	end
end

local function MarkFrame(frame)
	local m = marks[frame]
	if m then return m end
	if not CanTouch(frame) then return nil end
	local ok, tex = pcall(frame.CreateTexture, frame, nil, "OVERLAY", nil, 1)
	if not ok or not tex then return nil end
	tex:Hide()
	m = { tex = tex }
	marks[frame] = m
	return m
end

local function CachedTier(unit)
	local guid = type(UnitGUID) == "function" and UnitGUID(unit) or nil
	if Secret(guid) then guid = nil end
	local c = rankCache[unit]
	if c and c.guid == guid and c.stamp == cacheStamp then return c.key end
	c = { guid = guid, key = RD.TierOf(unit), stamp = cacheStamp }
	rankCache[unit] = c
	return c.key
end

-- A plate's unit frame: the game writes its name over and over, so this runs
-- on each of those updates and only looks again when the plate's unit, its
-- guid, the name text or the roster changed.
local function MarkUpdate(frame)
	if type(frame) ~= "table" then return end
	if not RD.Enabled() then return MarkHide(frame) end
	local unit = frame.unit
	if type(unit) ~= "string" or not unit:match("^nameplate%d+$") then return MarkHide(frame) end
	local name = frame.name
	if type(name) ~= "table" or type(name.GetStringWidth) ~= "function" then return MarkHide(frame) end
	if type(name.IsShown) == "function" then
		local shown = name:IsShown()
		if not Secret(shown) and shown == false then return MarkHide(frame) end
	end
	local m = marks[frame]
	-- The steady-state shortcut: the mark sits on this very unit (same
	-- guid), the roster has not moved, the name text is the one it was
	-- placed for and the check is recent - then the only thing that can
	-- have moved is where the name's letters sit, so skip the five
	-- unit-flag probes (FriendlyPlayer) and the tier walk and fall
	-- straight through to the spot re-check below. Re-probed at least
	-- every other second, so a friend flag that turns mid-fight is
	-- caught again quickly.
	local guid = type(UnitGUID) == "function" and UnitGUID(unit) or nil
	if Secret(guid) then guid = nil end
	local txt = nil
	if m and m.shown and type(name.GetText) == "function" then
		local okT, vT = pcall(name.GetText, name)
		if okT and type(vT) == "string" and not Secret(vT) then txt = vT end
	end
	local fresh = true
	local now = Now()
	if now and m and m.at and (now - m.at) < 2 then
		fresh = true
	elseif now then
		fresh = false
	end
	if not (m and m.shown and fresh and txt ~= nil and txt == m.txt
		and m.unit == unit and m.guid == guid and m.stamp == cacheStamp) then
		if not FriendlyPlayer(unit) then return MarkHide(frame) end
		local key = CachedTier(unit)
		if not key then return MarkHide(frame) end
		m = MarkFrame(frame)
		if not m or not m.tex then return end
		if m.key ~= key then
			if not DressMark(m.tex, key) then return MarkHide(frame) end
			m.key = key
			m.shown = nil -- the atlas changed, the mark must be placed again
		end
		m.unit, m.guid, m.txt, m.stamp = unit, guid, txt, cacheStamp
		m.at = now
	end
	local point, x = Spot(name)
	if not point then return MarkHide(frame) end
	local size = NP_SIZE * Scale()
	-- The mark already sits exactly here: leave it alone. The game calls
	-- this hook every time it rewrites a plate's name, and repeating
	-- ClearAllPoints / SetSize / SetPoint on each of those calls is pure
	-- churn (each one dirties the layout for nothing).
	if m.shown and m.point == point and m.x == x and m.size == size then return end
	if not CanTouch(m.tex) then return MarkHide(frame) end
	m.tex:ClearAllPoints()
	m.tex:SetSize(size, size)
	m.tex:SetPoint("RIGHT", name, point, x, 0)
	m.tex:Show()
	m.point, m.x, m.size, m.shown = point, x, size, true
end

local function InstallNameplates()
	if nameplatesHooked then return true end
	if type(hooksecurefunc) ~= "function" then return false end
	if type(CompactUnitFrame_UpdateName) ~= "function" then return false end
	nameplatesHooked = true
	hooksecurefunc("CompactUnitFrame_UpdateName", function(frame)
		if type(frame) ~= "table" then return end
		pcall(MarkUpdate, frame)
	end)
	return true
end

-- ---------------------------------------------------------------- guild chat
-- A dragon before the speaker's name in the game's chat, as the guild addon
-- does it: the game calls ChatFrameUtil.AddSenderNameFilter for every chat
-- line with the event, the name it decorated and the sender. A chat line
-- names no unit, so the rank comes from our own guild roster
-- (GetGuildRosterInfo gives the member's rank name and rank index). Everyone
-- the roster has is a guildmate of ours; anyone it has not gets nothing.
-- The mark itself is a dragon-head icon in the client's |T...|t form, one
-- baked colour per rank: the game's dragon head in profile (horns, open jaw),
-- which still reads as a dragon at 14 px - the coiled portrait dragon shrinks
-- to a swirl. The game's |A...|a tint does not show on this client (gold and
-- bronze came out the very same colour there), so the chat colours are baked
-- into the art: bright yellow gold, deep copper bronze, steel silver, red.
local CHAT_EVENTS = {
	CHAT_MSG_GUILD = true, CHAT_MSG_OFFICER = true,
	CHAT_MSG_SAY = true, CHAT_MSG_YELL = true, CHAT_MSG_EMOTE = true,
	CHAT_MSG_PARTY = true, CHAT_MSG_PARTY_LEADER = true,
	CHAT_MSG_RAID = true, CHAT_MSG_RAID_LEADER = true, CHAT_MSG_RAID_WARNING = true,
	CHAT_MSG_INSTANCE_CHAT = true, CHAT_MSG_INSTANCE_CHAT_LEADER = true,
	CHAT_MSG_CHANNEL = true, CHAT_MSG_WHISPER = true, CHAT_MSG_WHISPER_INFORM = true,
}
local CHAT_SIZE = 14
-- one baked-colour dragon-head file per rank
local CHAT_ART = {
	gold   = "Interface\\AddOns\\OlympusMytikas\\Media\\chatdragongold",
	silver = "Interface\\AddOns\\OlympusMytikas\\Media\\chatdragonsilver",
	bronze = "Interface\\AddOns\\OlympusMytikas\\Media\\chatdragonbronze",
	red    = "Interface\\AddOns\\OlympusMytikas\\Media\\chatdragonred",
}

-- A member's name as the roster and the chat line agree on it: lower case, no
-- realm suffix, one space between words.
local function NameKey(value)
	if type(value) ~= "string" or value == "" then return nil end
	local s = value:gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", "")
	s = s:gsub("%-.*$", ""):lower()
	s = s:gsub("^%s+", ""):gsub("%s+$", "")
	return s ~= "" and s or nil
end

-- Our guild's members by name: the rank name and index the roster gives.
local roster = {}
-- How many members the roster holds, kept by RefreshRoster so ChatFilter
-- (which asks "is the roster empty?" for every stranger's line) does not
-- walk the whole table per chat line.
local rosterCount = 0
-- First-name index, rebuilt with every roster scan (same lifetime as the
-- roster table itself).
local firstNames = {}
local rosterAskedAt
local rosterScanAt

function RD.RosterCount()
	return rosterCount
end

function RD.RefreshRoster()
	local map = {}
	if type(GetNumGuildMembers) == "function" and type(GetGuildRosterInfo) == "function" then
		local ok, total = pcall(GetNumGuildMembers)
		if ok and not Secret(total) then total = tonumber(total) else total = nil end
		if total and total > 0 and total <= 5000 then
			for i = 1, total do
				local good, name, rankName, rankIndex = pcall(GetGuildRosterInfo, i)
				if good and not Secret(name, rankName, rankIndex) then
					local key = NameKey(name)
					if key then
						map[key] = { rank = rankName, index = tonumber(rankIndex) }
						-- UnitName() hands back FIRST NAME ONLY on this
						-- client, so targets, party frames and nameplates
						-- can only offer "vaelik" where the roster holds
						-- "vaelik deathtorque". Index the first word too.
						local first = key:match("^(%S+)")
						if first and first ~= key then
							local list = firstNames[first]
							if not list then list = {} firstNames[first] = list end
							list[#list + 1] = key
						end
					end
				end
			end
		end
	end
	roster = map
	local n = 0
	for _ in pairs(map) do n = n + 1 end
	rosterCount = n
	return n
end

-- The tier a FIRST-NAME-ONLY unit wears: exact when just one guildmate
-- carries that first name, agreed when several share it and the same
-- rank, and nil when it is genuinely ambiguous.
function RD.TierFromFirstName(first)
	if not RD.Enabled() then return nil end
	local list = firstNames[NameKey(first) or ""]
	if not list then return nil end
	if #list == 1 then
		return RD.ChatTier(list[1])
	end
	local tier = nil
	for i = 1, #list do
		local t = RD.ChatTier(list[i])
		if t == nil then return nil end -- one ambiguous member with no tier: no safe answer
		if tier == nil then tier = t elseif tier ~= t then return nil end
	end
	return tier
end

-- The rank alone, with no guild to compare: gold for whoever holds rank 0.
function RD.TierForRank(rankName, rankIndex)
	if tonumber(rankIndex) == 0 then return "gold" end
	return RANK_TIER[RankKey(rankName)] or nil
end

-- The dragon a name in the chat wears, or nil.
function RD.ChatTier(sender)
	if not RD.Enabled() then return nil end
	local key = NameKey(sender)
	if not key then return nil end
	local row = roster[key]
	if not row then return nil end
	-- The tier is pure from (rank name, rank index): work it out once per
	-- roster row and keep it on the row, instead of folding the rank name
	-- again for every chat line. The row table is rebuilt by RefreshRoster,
	-- so a fresh roster scan forgets the old answers.
	if row.tier == nil then
		row.tier = RD.TierForRank(row.rank, row.index) or false
	end
	if row.tier == false then return nil end
	return row.tier
end

-- The mark as chat text: the dragon head at 14 px in the rank's baked
-- colour (the whole 256 canvas is the icon). nil for a word that is not a
-- tier.
local chatArtCache = {}

function RD.ChatArt(tier)
	if type(tier) ~= "string" then return nil end
	local cached = chatArtCache[tier]
	if cached then return cached end
	local path = CHAT_ART[tier]
	if not path then return nil end
	local art = ("|T%s:%d:%d|t"):format(path, CHAT_SIZE, CHAT_SIZE)
	chatArtCache[tier] = art
	return art
end

local function AskRoster()
	if type(GetTime) == "function" then
		local ok, now = pcall(GetTime)
		now = ok and tonumber(now) or nil
		if now and rosterAskedAt and (now - rosterAskedAt) < 60 then return end
		if now then rosterAskedAt = now end
	else
		if rosterAskedAt then return end
		rosterAskedAt = true
	end
	pcall(function()
		if type(C_GuildInfo) == "table" and type(C_GuildInfo.GuildRoster) == "function" then
			C_GuildInfo.GuildRoster()
		elseif type(GuildRoster) == "function" then
			GuildRoster()
		end
	end)
end

-- Blizzard's callback: the name to show, or nil for the name as it was.
local function ChatFilter(event, name, text, sender)
	if not CHAT_EVENTS[event] then return nil end
	if not RD.Enabled() then return nil end
	if Secret(name, sender) then return nil end
	if type(name) ~= "string" or type(sender) ~= "string" or sender == "" then return nil end
	if name == "" then return nil end
	local ok, tier = pcall(RD.ChatTier, sender)
	if not ok or not tier then
		-- the roster has not reached this client yet: ask for it once more
		if not ok or RD.RosterCount() == 0 then pcall(AskRoster) end
		return nil
	end
	local art = RD.ChatArt(tier)
	if not art then return nil end
	-- a mark another addon already put there (the guild addon's own dragon,
	-- whose atlas tint this client does not show) gives way to this rank's
	-- baked dragon: never two dragons on one name
	local clean = name:gsub("^|A:[^|]*|a", ""):gsub("^|T[^|]*|t", "")
	return art .. clean
end

-- ElvUI's chat handler never runs sender-name filters (it builds the line
-- itself), and it puts the sender into the player hyperlink's target - so
-- the mark must never go into the sender there, or the link garbles. Instead
-- its link builder is wrapped: the dragon joins the DISPLAY text only, and
-- the link target stays the plain name.
local elvuiChatHooked = false
local function InstallElvUIChat()
	if elvuiChatHooked then return true end
	local E = rawget(_G, "ElvUI")
	if type(E) ~= "table" or type(E[1]) ~= "table" then return false end
	local getModule = E[1].GetModule
	if type(getModule) ~= "function" then return false end
	local ok, chat = pcall(getModule, E[1], "Chat")
	if not ok or type(chat) ~= "table" or type(chat.GetPlayerLink) ~= "function" then return false end
	local orig = chat.GetPlayerLink
	chat.GetPlayerLink = function(self, characterName, displayText, ...)
		if RD.Enabled() and type(characterName) == "string" and type(displayText) == "string" then
			local okTier, tier = pcall(RD.ChatTier, characterName)
			local art = okTier and tier and RD.ChatArt(tier) or nil
			if art and displayText:sub(1, #art) ~= art then
				displayText = art .. displayText
			end
		end
		return orig(self, characterName, displayText, ...)
	end
	elvuiChatHooked = true
	return true
end

local chatHooked = false
local function InstallChat()
	if chatHooked and elvuiChatHooked then return true end
	local CFU = rawget(_G, "ChatFrameUtil")
	if type(CFU) == "table" and not chatHooked and type(CFU.AddSenderNameFilter) == "function" then
		chatHooked = pcall(CFU.AddSenderNameFilter, ChatFilter) == true
	end
	pcall(InstallElvUIChat)
	return chatHooked or elvuiChatHooked
end
RD.ChatFilter = ChatFilter
RD.InstallChat = InstallChat

-- ---------------------------------------------------------------- events
local function HideAll()
	for _, rig in pairs(rigs) do Show(rig, nil) end
	for frame in pairs(marks) do MarkHide(frame) end
	-- the ElvUI box dragons hide with everything else (shownTier reset so
	-- the next dress Shows again instead of trusting the stale state)
	for _, rig in pairs(elvRigs) do
		if type(rig.tex.Hide) == "function" then pcall(rig.tex.Hide, rig.tex) end
		rig.shownTier = nil
	end
end

-- The full refresh walks every portrait, party frame and nameplate mark.
-- GROUP_ROSTER_UPDATE fires constantly in game, so it runs at most once a
-- second: a call inside the window queues one trailing refresh, so the last
-- change always lands. Toggling off hides everything at once (below), and a
-- forced call - the on-switch, and that trailing one - skips the wait.
local refreshLast = -1
local refreshQueued = false

local function DoRefreshAll()
	pcall(Install)
	pcall(MapParty)
	pcall(InstallNameplates)
	pcall(InstallChat)
	pcall(RD.InstallElv)
	pcall(RD.RefreshPetBorder)
	for i = 1, #RIGS do Refresh(RIGS[i].unit) end
	for i = 1, 4 do Refresh("party" .. i) end
	-- no scratch list: nothing in MarkUpdate removes from marks (MarkFrame
	-- only inserts, and only for the frame already in hand), so the pairs
	-- walk is safe - the same walk the out-of-combat handler does
	for frame in pairs(marks) do pcall(MarkUpdate, frame) end
end

function RD.RefreshAll(force)
	if not RD.Enabled() then
		HideAll()
		return
	end
	local now = Now()
	if not force and now then
		if (now - refreshLast) < 1 then
			if not refreshQueued and type(C_Timer) == "table" and type(C_Timer.After) == "function" then
				refreshQueued = true
				C_Timer.After(1, function()
					refreshQueued = false
					pcall(RD.RefreshAll, true)
				end)
			end
			return
		end
	end
	refreshLast = now or refreshLast
	DoRefreshAll()
end

function RD.SetEnabled(on)
	if type(_G.OlympusMytikasDB) ~= "table" then _G.OlympusMytikasDB = {} end
	_G.OlympusMytikasDB.rankDragons = on and true or false
	-- forced: the switch must feel instant both ways (off hides everything
	-- right inside RefreshAll, on must not sit behind the throttle)
	RD.RefreshAll(true)
	RD.Report()
end

function RD.Report()
	pcall(RD.RefreshRoster)
	OM.Say("rank dragons " .. (RD.Enabled() and "ON" or "OFF") ..
		" - gold Eru Iluvatar, silver Valar, bronze Maiar, red Eonwe")
	OM.Say("  round the portrait on target, focus, your own frame and the party,")
	OM.Say("  before the name on nameplates and before the speaker in guild chat")
	OM.Say("  and a wreath round your pet's portrait (hunters and warlocks)")
	-- what a bug report needs: is the chat hook there, and does the roster
	-- hold our guild yet
	local CFU = rawget(_G, "ChatFrameUtil")
	local api = type(CFU) == "table" and (type(CFU.AddSenderNameFilter) == "function" or type(CFU.AddMessageEventFilter) == "function")
	local chat = api and ((chatHooked or elvuiChatHooked) and "hooked" or "not hooked yet") or "no name filter on this client"
	OM.Say("  chat marks " .. chat .. " - guild roster knows " .. RD.RosterCount() .. " member(s)")
	local _, elvN = RD.ElvFrames()
	-- what every dressed ElvUI rig is doing right now: its unit, shown or
	-- hidden (and in which tier), the tier the cache holds, and the
	-- holder's frame level against the frame's own - a dragon that slid
	-- behind the frame's background shows up here as a holder level at or
	-- below the frame level
	local elvRows = {}
	for frame, rig in pairs(elvRigs) do
		local shown = "?"
		if rig.shownTier == false then shown = "hidden"
		elseif rig.shownTier == nil then shown = "never shown"
		else shown = tostring(rig.shownTier) end
		local fl, hl = "?", "?"
		if type(frame.GetFrameLevel) == "function" then
			local okF, vF = pcall(frame.GetFrameLevel, frame)
			if okF and type(vF) == "number" then fl = tostring(math.floor(vF)) end
		end
		if type(rig.holder) == "table" and type(rig.holder.GetFrameLevel) == "function" then
			local okH, vH = pcall(rig.holder.GetFrameLevel, rig.holder)
			if okH and type(vH) == "number" then hl = tostring(math.floor(vH)) end
		end
		elvRows[#elvRows + 1] = tostring(rig.unit or "?") .. " " .. shown
			.. " tier=" .. tostring(rig.tier or "none")
			.. " holder=" .. hl .. " frame=" .. fl
	end
	table.sort(elvRows)
	OM.Say("  ElvUI frames found: " .. tostring(elvN) .. " - box dragons dressed: " .. tostring(#elvRows))
	for i = 1, #elvRows do
		OM.Say("    ElvUI " .. elvRows[i])
	end
	local seen, rlist = {}, {}
	for _, row in pairs(roster) do
		local rn = row.rank
		if type(rn) == "string" and rn ~= "" and not seen[rn] then
			seen[rn] = true
			rlist[#rlist + 1] = rn .. "=" .. tostring(RD.TierForRank(rn, row.index))
		end
	end
	table.sort(rlist)
	OM.Say("  ranks in roster: " .. (rlist[1] and table.concat(rlist, ", ") or "none"))
	local function safeStr2(v)
		local okS, s = pcall(tostring, v)
		return okS and s or "?"
	end
	-- what the target frame is doing right now: every step of the tier
	-- resolution for whatever the target/focus is, so a missing dragon
	-- report names the exact step that failed
	for _, u in ipairs({ "target", "focus" }) do
		local here = "?"
		if type(UnitExists) == "function" then
			local okU, vU = pcall(UnitExists, u)
			here = okU and safeStr2(vU) or "err"
		end
		if here == "true" or here == "1" then
			local nm = "?"
			if type(UnitName) == "function" then
				local okN, vN = pcall(UnitName, u)
				nm = okN and safeStr2(vN) or "?"
			end
			local g1, g2, g3 = "?", "?", "?"
			if type(GetGuildInfo) == "function" then
				local okG, gg, gr, gi = pcall(GetGuildInfo, u)
				if okG then g1, g2, g3 = safeStr2(gg), safeStr2(gr), safeStr2(gi) end
			end
			local ourG = OurGuildCached() or "nil"
			local tier = "?"
			local okT, tv = pcall(RD.TierOf, u)
			if okT then tier = safeStr2(tv) end
			local firstTier = "?"
			local okF, fv = pcall(RD.TierFromFirstName, nm)
			if okF then firstTier = safeStr2(fv) end
			local rigThere = tostring(rigs[u] ~= nil)
			OM.Say("  " .. u .. ": exists=" .. here .. " name=" .. nm
				.. " guildInfo=" .. g1 .. "/" .. g2 .. "/" .. g3
				.. " ourGuild=" .. ourG .. " tier=" .. tier .. " firstTier=" .. firstTier .. " rig=" .. rigThere)
		end
	end
	local petKey = nil
	if RD.PetBorderKey then
		local okP, k = pcall(RD.PetBorderKey)
		if okP then petKey = k end
	end
	local function safeStr(v)
		local okS, s = pcall(tostring, v)
		return okS and s or "?"
	end
	local petEx, clsName, clsFile, clsBase = "?", "?", "?", "?"
	if type(UnitExists) == "function" then
		local okE, vE = pcall(UnitExists, "pet")
		petEx = okE and safeStr(vE) or "err"
	end
	if type(UnitClass) == "function" then
		local okC, n1, n2 = pcall(UnitClass, "player")
		if okC then clsName, clsFile = safeStr(n1), safeStr(n2) end
	end
	if type(UnitClassBase) == "function" then
		local okB, vB = pcall(UnitClassBase, "player")
		if okB then clsBase = safeStr(vB) end
	end
	OM.Say("  pet border: key=" .. tostring(petKey)
		.. " petEx=" .. petEx .. " class=" .. clsName .. "/" .. clsFile .. "/" .. clsBase
		.. " petTex=" .. tostring(type(RD.petTex) == "table")
		.. " targetTex=" .. tostring(type(RD.petTargetTex) == "table")
		.. " PetFrame=" .. tostring(rawget(_G, "PetFrame") ~= nil))
	OM.Say("  /mytikas dragons on|off")
end

function RD.Command(msg)
	local arg = tostring(msg or ""):lower():match("^%s*(%S*)") or ""
	if arg == "on" then
		RD.SetEnabled(true)
	elseif arg == "off" then
		RD.SetEnabled(false)
	else
		RD.Report()
	end
end

local ev = CreateFrame("Frame", nil, UIParent)
local function Reg(event)
	pcall(ev.RegisterEvent, ev, event)
end
Reg("PLAYER_LOGIN")
Reg("PLAYER_ENTERING_WORLD")
Reg("PLAYER_REGEN_ENABLED")
Reg("GUILD_ROSTER_UPDATE")
Reg("PLAYER_GUILD_UPDATE")
Reg("GROUP_ROSTER_UPDATE")
Reg("UNIT_NAME_UPDATE")
Reg("UNIT_PORTRAIT_UPDATE")
Reg("PLAYER_TARGET_CHANGED")
Reg("PLAYER_FOCUS_CHANGED")
Reg("UNIT_PET")
Reg("NAME_PLATE_UNIT_ADDED")
Reg("NAME_PLATE_UNIT_REMOVED")

ev:SetScript("OnEvent", function(_, event, arg1)
	if event == "PLAYER_LOGIN" or event == "PLAYER_ENTERING_WORLD" then
		RD.RefreshAll()
		if RD.Enabled() then
			pcall(RD.RefreshRoster)
			pcall(AskRoster)
			pcall(InstallChat)
		end
		if not installed and type(C_Timer) == "table" and type(C_Timer.After) == "function" then
			C_Timer.After(3, function() pcall(RD.RefreshAll) end)
		end
		-- ElvUI builds its unit frames after both of us: dress them when
		-- they appear (guarded no-ops until ElvUF_Player exists)
		if type(C_Timer) == "table" and type(C_Timer.After) == "function" then
			C_Timer.After(2, function() pcall(RD.InstallElv) end)
			C_Timer.After(6, function() pcall(RD.InstallElv) end)
			C_Timer.After(12, function() pcall(RD.InstallElv) end)
		end
		return
	end
	if event == "PLAYER_REGEN_ENABLED" then
		if waiting then
			waiting = false
			RD.RefreshAll()
		end
		-- a nameplate that could not be moved in the fight gets placed now
		for frame in pairs(marks) do pcall(MarkUpdate, frame) end
		return
	end
	if event == "GUILD_ROSTER_UPDATE" or event == "PLAYER_GUILD_UPDATE" or event == "GROUP_ROSTER_UPDATE" then
		if event ~= "GROUP_ROSTER_UPDATE" then
			-- The roster scan loops every member; the client can fire this
			-- event several times in a burst, so scan at most once a second.
			-- The cache stamp below still moves on every event, so the
			-- per-unit ranks recomputed at the next refresh are never stale.
			local now = Now()
			if not now or not rosterScanAt or (now - rosterScanAt) >= 1 then
				rosterScanAt = now
				pcall(RD.RefreshRoster)
			end
		end
		cacheStamp = cacheStamp + 1
		rankCache = {}
		RD.RefreshAll()
		return
	end
	if event == "PLAYER_TARGET_CHANGED" then
		Refresh("target")
		if RD.ElvRedress then pcall(RD.ElvRedress, "target") end
		return
	end
	if event == "PLAYER_FOCUS_CHANGED" then
		Refresh("focus")
		if RD.ElvRedress then pcall(RD.ElvRedress, "focus") end
		return
	end
	if event == "UNIT_PORTRAIT_UPDATE" then
		local unit = type(arg1) == "string" and arg1 or ""
		if unit == "player" or unit == "target" or unit == "focus" or unit:match("^party%d+$") then
			Refresh(unit)
		end
		return
	end
	if event == "UNIT_PET" then
		if RD.RefreshPetBorder then pcall(RD.RefreshPetBorder) end
		return
	end
	if event == "UNIT_NAME_UPDATE" then
		local unit = type(arg1) == "string" and arg1 or ""
		if unit == "player" or unit == "target" or unit == "focus" or unit:match("^party%d+$") then
			Refresh(unit)
		end
		if unit:match("^nameplate") then
			-- one plate's name moved: forget that plate's cached rank
			-- only. The old global stamp bump threw away EVERY cached
			-- rank - portraits and ElvUI frames included - on each plate
			-- rewrite, which is most of the churn in a busy fight; the
			-- mark's own spot re-check catches a changed name text.
			rankCache[unit] = nil
		end
		return
	end
	if event == "NAME_PLATE_UNIT_REMOVED" then
		if type(arg1) == "string" then rankCache[arg1] = nil end
		return
	end
end)
