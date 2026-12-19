-- EverCalendar: records (templates, weekly raids, events, signups...), permissions, guild roster,
-- event generation and the signup API. Every change is a record with rev / mod / by, so any
-- client can merge what it hears (see Sync.lua).
local _, ns = ...
local EVC = ns.EVC

-- ---------- roles ----------
EVC.ROLES = { "T", "H", "D" }
EVC.ROLE_NAME = { T = "Tank", H = "Healer", D = "DPS" }
EVC.ROLE_PLURAL = { T = "Tanks", H = "Healers", D = "DPS" }
EVC.ROLE_WORD = { T = "tank", H = "heal", D = "DPS" }

-- Which roles each class can play (checked against Forever's talent trees; adjust here if needed).
EVC.CLASS_ROLES = {
	WARRIOR = { "T", "D" },
	DRUID = { "T", "H", "D" },
	PALADIN = { "T", "H", "D" },
	PRIEST = { "H", "D" },
	SHAMAN = { "H", "D" },
	ROGUE = { "D" }, MAGE = { "D" }, WARLOCK = { "D" }, HUNTER = { "D" },
}
function EVC.ClassRoles(class) return EVC.CLASS_ROLES[class or ""] or { "T", "H", "D" } end
function EVC.CanPlay(class, role)
	for _, r in ipairs(EVC.ClassRoles(class)) do if r == role then return true end end
	return false
end

-- ---------- default raid presets (Forever tier 1, Dec 9 2026) ----------
-- event types: what each one uses
--   raid     roles + size cap + bench
--   dungeon  roles per group of 5, split into up to `groups` groups automatically
--   pvp      roles (tanks/healers tracked), size optional (0 = no limit)
--   social   no roles, no limit, zone
--   other    roles optional (`roles`), size optional, zone
-- "other" was folded into Social (2026-11-30); old records with type "other" read as social (EVC.TypeOf)
EVC.TYPES = { "raid", "dungeon", "pvp", "social" }
EVC.TYPE_NAME = { raid = "Raid", dungeon = "Dungeon", pvp = "PvP", social = "Social", other = "Social" }
EVC.TYPE_ICON = {
	raid = "Interface\\Icons\\INV_Misc_Head_Dragon_01", dungeon = "Interface\\Icons\\INV_Misc_Key_03",
	social = "Interface\\Icons\\INV_Drink_05", other = "Interface\\Icons\\INV_Misc_Note_01",
}
-- PvP shows your own faction's banner: Horde (INV_BannerPVP_01) or Alliance (INV_BannerPVP_02).
-- Looked up each time, since the faction isn't always known when the addon loads.
setmetatable(EVC.TYPE_ICON, { __index = function(_, k)
	if k ~= "pvp" then return nil end
	local f = UnitFactionGroup and UnitFactionGroup("player")
	return f == "Horde" and "Interface\\Icons\\INV_BannerPVP_01" or "Interface\\Icons\\INV_BannerPVP_02"
end })

EVC.DEFAULT_TEMPLATES = {
	{ id = "tpl:BD", type = "raid", name = "Barrow Deeps", code = "BD", size = 10, t = { T = 2, H = 2, D = 6 }, len = 180, order = 1 },
	{ id = "tpl:HS", type = "raid", name = "Hyjal Summit", code = "HS", size = 20, t = { T = 2, H = 5, D = 13 }, len = 180, order = 2 },
	{ id = "tpl:ONY", type = "raid", name = "Onyxia's Lair", code = "ONY", size = 40, t = { T = 3, H = 9, D = 28 }, len = 180, order = 3 },
	{ id = "tpl:DN", type = "dungeon", name = "Dungeon Event", code = "DUN", size = 5, groups = 6, t = { T = 1, H = 1, D = 3 }, len = 120, order = 4 },
	{ id = "tpl:PVP", type = "pvp", name = "World PvP", code = "WPVP", size = 0, t = { T = 1, H = 3, D = 6 }, len = 120, order = 5 },
	-- any battleground: for multi-queue nights (Misty, 2026-12-02); no limit, no zone
	{ id = "tpl:BGS", type = "pvp", name = "Battlegrounds", code = "BG", size = 0, t = { T = 1, H = 3, D = 6 }, len = 120, order = 5.5 },
	{ id = "tpl:WSG", type = "pvp", name = "Warsong Gulch", code = "WSG", size = 10, t = { T = 1, H = 3, D = 6 }, len = 120, order = 6 },
	{ id = "tpl:AB", type = "pvp", name = "Arathi Basin", code = "AB", size = 15, t = { T = 1, H = 4, D = 10 }, len = 120, order = 7 },
	{ id = "tpl:DI", type = "pvp", name = "Darkspear Islands", code = "DI", size = 15, t = { T = 1, H = 4, D = 10 }, len = 120, order = 8 },
	{ id = "tpl:AV", type = "pvp", name = "Alterac Valley", code = "AV", size = 40, t = { T = 2, H = 10, D = 28 }, len = 180, order = 9 },
	{ id = "tpl:GM", type = "social", name = "Guild Meeting", code = "GM", size = 0, roles = false, len = 60, order = 10 },
	{ id = "tpl:FISH", type = "social", name = "Fishing Event", code = "FISH", size = 0, roles = false, len = 60, order = 11 },
	{ id = "tpl:RP", type = "social", name = "Roleplay Event", code = "RP", size = 0, roles = false, len = 120, order = 12 },
	{ id = "tpl:EV", type = "social", name = "Other", code = "EV", size = 0, roles = false, len = 120, order = 13 },
}

-- Social events get their own icons (other types keep one icon per type): ale for Guild Meeting,
-- fishing for Fishing, a mask for Roleplay, a note for anything else. Custom social presets are
-- matched by name / code. Each entry lists icons to try in order; the first the client has wins.
local SOCIAL_ICONS = {
	meeting = { "Interface\\Icons\\INV_Drink_05" },
	fishing = { "Interface\\Icons\\Trade_Fishing", "Interface\\Icons\\INV_Fishingpole_02" },
	roleplay = { "Interface\\Icons\\Ability_Rogue_Disguise", "Interface\\Icons\\INV_Misc_Book_07", "Interface\\Icons\\INV_Misc_Book_09" },
	other = { "Interface\\Icons\\INV_Misc_Note_01" },
}
local SOCIAL_BY_TPL = { ["tpl:GM"] = "meeting", ["tpl:FISH"] = "fishing", ["tpl:RP"] = "roleplay", ["tpl:EV"] = "other" }
local iconCache = {}
local function FirstIcon(list)
	if iconCache[list] then return iconCache[list] end
	local pick = list[#list]
	if GetFileIDFromPath then
		for _, path in ipairs(list) do
			local ok, id = pcall(GetFileIDFromPath, path)
			if ok and id and id ~= 0 then pick = path break end
		end
	end
	iconCache[list] = pick
	return pick
end
-- icon for an event or a preset
function EVC.EventIcon(x)
	local kind = EVC.TypeOf(x)
	if kind ~= "social" then return EVC.TYPE_ICON[kind] end
	local key = SOCIAL_BY_TPL[x.tplId or x.id]
	if not key then
		local name, code = tostring(x.name or ""):lower(), tostring(x.code or ""):lower()
		key = (name:find("fish", 1, true) and "fishing")
			or ((name:find("roleplay", 1, true) or name:find("role play", 1, true) or code == "rp") and "roleplay")
			or (name:find("meeting", 1, true) and "meeting") or "other"
	end
	return FirstIcon(SOCIAL_ICONS[key])
end

function EVC.TypeOf(x)
	local t = (x and x.type) or "raid"
	return t == "other" and "social" or t
end
function EVC.UsesRoles(x)
	local t = EVC.TypeOf(x)
	-- Social: no roles unless the preset turns them on ("Tracks roles")
	if t == "social" then return x.roles and true or false end
	return true
end
-- "where": a zone for Social / Other, which dungeon for Dungeon events (stored in rule.zone either way)
-- PvP: only no-limit presets (World PvP) get a zone; a battleground is its own location
function EVC.UsesZone(x)
	local t = EVC.TypeOf(x)
	if t == "pvp" then return (x.size or 0) == 0 and (x.tplId or x.id) ~= "tpl:BGS" end
	return t == "social" or t == "dungeon"
end

-- Any event can carry a custom name ("Darkshore Fishing Derby", "Deadmines Speed Run"); social only until
-- v0.7.0. It replaces the preset name everywhere: lists, the calendar, the event page and the game calendar,
-- where it's posted as "<name> (<CODE>)" so older EverCalendar versions still recognise the event by its
-- code (Seth, 2026-12-14). The game allows 31 letters, so the room for the name depends on the code.
EVC.TITLE_MAX = 32 -- names saved before v0.7.0 (social) could be this long
EVC.GAME_TITLE_MAX = 31
-- cut a string to n bytes without leaving half a UTF-8 letter at the end
function EVC.CutText(s, n)
	if #s <= n then return s end
	s = s:sub(1, n)
	local last = s:find("[\192-\255][\128-\191]*$")
	if last then
		local lead = s:byte(last)
		local need = lead >= 240 and 4 or lead >= 224 and 3 or 2
		if #s - last + 1 < need then s = s:sub(1, last - 1) end
	end
	return s
end
-- how long a custom name can be for this preset / event (its code goes on the end on the game calendar)
function EVC.TitleMax(x)
	local code = (x and x.code) or "?"
	return math.max(8, math.min(EVC.TITLE_MAX, EVC.GAME_TITLE_MAX - #code - 3))
end
-- a custom name typed with the code on the end ("Speed Run (DUN)"): drop the code, the game calendar
-- title adds it (Seth's test 2026-12-14 gave "Speed Run (DUN) (DUN)")
function EVC.StripCode(name, code)
	if type(name) ~= "string" or type(code) ~= "string" or code == "" then return name end
	local suffix = "(" .. code:lower() .. ")"
	local n = name
	while #n > #suffix and n:lower():sub(-#suffix) == suffix do n = n:sub(1, -#suffix - 1):gsub("%s+$", "") end
	return n ~= "" and n or nil
end
-- a preset being saved with a new name or code: remember the old ones (up to 5 each), so events already on
-- the game calendar under the old title stay linked (v0.7.0). Returns wasNames, wasCodes for EVC.Write.
function EVC.PresetHistory(old, name, code)
	local function add(list, v, now)
		local out = {}
		for _, x in ipairs(type(list) == "table" and list or {}) do
			if type(x) == "string" and x:lower() ~= now:lower() and x:lower() ~= v:lower() then out[#out + 1] = x end
		end
		if v:lower() ~= now:lower() then out[#out + 1] = v end
		while #out > 5 do table.remove(out, 1) end
		return #out > 0 and out or false
	end
	if not old then return false, false end
	return add(old.wasNames, old.name or "", name), add(old.wasCodes, old.code or "", code)
end
-- the name to show for an event: its custom name, else the preset name
function EVC.EvName(ev)
	return ev and (ev.title or ev.name) or "?"
end
function EVC.CleanTitle(s, max)
	if type(s) ~= "string" then return nil end
	s = s:gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", ""):gsub("|", ""):gsub("[%c]", " "):gsub("^%s+", ""):gsub("%s+$", ""):gsub("%s%s+", " ")
	max = max or EVC.TITLE_MAX
	if #s > max then s = EVC.CutText(s, max):gsub("%s+$", "") end
	return s ~= "" and s or nil
end

EVC.DUNGEONS = {
	"Ragefire Chasm", "Wailing Caverns", "The Deadmines", "Shadowfang Keep", "Blackfathom Deeps", "The Stockade",
	"Gnomeregan", "Razorfen Kraul", "Scarlet Monastery", "Razorfen Downs", "Uldaman", "Zul'Farrak", "Maraudon",
	"Temple of Atal'Hakkar", "Blackrock Depths", "Lower Blackrock Spire", "Upper Blackrock Spire", "Dire Maul",
	"Scholomance", "Stratholme",
}

-- ---------- guild + store ----------
-- The key is the guild name only ("The Mystic Keg-"). Forever reports a guild's realm inconsistently:
-- internal server names like "CAMWOWUS1Realm10RP" in mid-November 2026, blank from Nov 21, and both
-- again on Dec 6, which switched players back and forth between separate saved calendars (Seth and
-- Misty saw an old November copy). "Name-" is the label the real calendars already used.
function EVC.GuildKey()
	if EVC.demo then return "demo" end
	if not IsInGuild or not IsInGuild() then return nil end
	local name = GetGuildInfo("player")
	if not name or EVC.IsSecret(name) then return nil end
	return name .. "-"
end

-- once per account: fold realm-labelled guild calendars into the "Name-" one. Records written to them
-- since the main calendar began (e.g. during the Dec 6 flips) are merged in, newest version winning;
-- older ones (stale November data) are not, so old events don't come back. The old calendars are kept
-- in db.oldGuilds as a backup.
local function GuildOfKey(key) return (key:match("^(.*)%-[^%-]*$") or key) end
function EVC.FixGuildKeys()
	local db = EVC.db
	if not db or not db.guilds or db.guildKeyV == 2 then return end
	db.oldGuilds = db.oldGuilds or {}
	local byName = {}
	for key in pairs(db.guilds) do
		if key ~= "demo" then
			local name = GuildOfKey(key)
			byName[name] = byName[name] or {}
			table.insert(byName[name], key)
		end
	end
	for name, keys in pairs(byName) do
		local main = name .. "-"
		if not db.guilds[main] then
			-- only realm-labelled calendars: the one with the newest data becomes the main one
			table.sort(keys, function(a, b) return (db.guilds[a].maxMod or 0) > (db.guilds[b].maxMod or 0) end)
			db.guilds[main] = db.guilds[keys[1]]
			db.oldGuilds[keys[1]] = { movedTo = main }
			db.guilds[keys[1]] = nil
		end
		local m = db.guilds[main]
		m.recs = m.recs or {}
		local since
		for _, r in pairs(m.recs) do if r.mod and (not since or r.mod < since) then since = r.mod end end
		since = since or 0
		for _, key in ipairs(keys) do
			local g = key ~= main and db.guilds[key]
			if g then
				for id, r in pairs(g.recs or {}) do
					if (r.mod or 0) >= since then
						local cur = m.recs[id]
						if not cur or (r.rev or 0) > (cur.rev or 0) or ((r.rev or 0) == (cur.rev or 0) and (r.mod or 0) > (cur.mod or 0)) then
							m.recs[id] = r
							if (r.mod or 0) > (m.maxMod or 0) then m.maxMod = r.mod end
						end
					end
				end
				db.oldGuilds[key] = g
				db.guilds[key] = nil
			end
		end
	end
	for _, c in pairs(db.chars or {}) do
		if type(c.guild) == "string" and c.guild ~= "demo" then c.guild = GuildOfKey(c.guild) .. "-" end
	end
	db.guildKeyV = 2
end

function EVC.GuildName()
	if EVC.demo then return EVC.demo.guild end
	local name = GetGuildInfo and GetGuildInfo("player")
	return name
end

-- the record store for the current guild (or the demo store)
function EVC.Store()
	if EVC.demo then return EVC.demo.store end
	local key = EVC.GuildKey()
	if not key or not EVC.db then return nil end
	if EVC.db.guildKeyV ~= 2 then EVC.FixGuildKeys() end
	local g = EVC.db.guilds[key]
	if not g then
		g = { recs = {}, log = {}, maxMod = 0 }
		EVC.db.guilds[key] = g
	end
	return g
end

function EVC.Get(id)
	local s = EVC.Store()
	local r = s and s.recs[id]
	if r and r.del then return nil end
	return r
end

function EVC.Each(kind)
	local s = EVC.Store()
	local list = {}
	if s then
		for _, r in pairs(s.recs) do
			if r.k == kind and not r.del then list[#list + 1] = r end
		end
	end
	return list
end

-- ---------- guild roster (ranks, classes, online) ----------
EVC.roster = {}      -- [key] = { name, rank, rankName, class, level, online }
EVC.rosterReady = false

function EVC.Roster()
	if EVC.demo then return EVC.demo.roster end
	return EVC.roster
end

function EVC.ReadRoster()
	if not GetNumGuildMembers then return end
	local n = GetNumGuildMembers()
	if type(n) ~= "number" or EVC.IsSecret(n) or n == 0 then return end
	local roster = {}
	for i = 1, n do
		local name, rankName, rankIndex, level, _, _, _, _, online, _, class = GetGuildRosterInfo(i)
		local full = EVC.Full(name)
		if full then
			roster[full:lower()] = { name = full, rank = rankIndex, rankName = rankName, class = class, level = level, online = online and true or false }
		end
	end
	EVC.roster = roster
	-- right after login the member list can arrive before the guild's name does. Without the name there
	-- is no calendar to open yet, so wait for it (each roster read and this timer try again).
	if not EVC.GuildKey() then
		if not EVC.rosterRetry then
			EVC.rosterRetry = true
			C_Timer.After(2, function() EVC.rosterRetry = nil; EVC.ReadRoster() end)
		end
		return
	end
	local first = not EVC.rosterReady
	EVC.rosterReady = true
	if first and EVC.OnRosterReady then EVC.OnRosterReady()
	elseif EVC.FixCharGuilds() then EVC.UpdateMyChar(); EVC.Changed() end
end

-- my characters that lost their guild tag (before v0.7.1 a moment without a guild name wiped it) get it
-- back when they're on this guild's member list. Returns true if any changed.
function EVC.FixCharGuilds()
	local gk, fixed = EVC.GuildKey(), false
	if EVC.demo or not gk or not EVC.db then return false end
	for name, c in pairs(EVC.db.chars) do
		if (not c.guild or c.guild == "demo") and EVC.roster[EVC.Key(name)] then c.guild = gk; fixed = true end
	end
	return fixed
end

function EVC.Member(name)
	if not name then return nil end
	return EVC.Roster()[EVC.Key(name)]
end

-- who's online for a signup: returns (name to invite, "main" | "alt" | "off" | "unknown")
-- "alt" = the signed-up character is offline but one of the player's linked characters is on
function EVC.OnlineAs(pl, ch)
	local roster = EVC.Roster()
	local m = ch and roster[EVC.Key(ch)]
	if m and m.online then return ch, "main" end
	local rec = pl and EVC.Get("pl:" .. tostring(pl))
	if rec and type(rec.chars) == "table" then
		for n in pairs(rec.chars) do
			local a = roster[EVC.Key(n)]
			if a and a.online and EVC.Key(n) ~= EVC.Key(ch or "") then return a.name or n, "alt" end
		end
	end
	if m then return nil, "off" end
	return nil, "unknown"
end

function EVC.RequestRoster()
	if C_GuildInfo and C_GuildInfo.GuildRoster then pcall(C_GuildInfo.GuildRoster)
	elseif GuildRoster then pcall(GuildRoster) end
end

-- ---------- permissions ----------
-- Ranks are indexes: 0 = Guild Master. Until the GM picks, ranks 0 and 1 count as officers.
function EVC.OfficerRanks()
	local set = EVC.Get("set")
	if set and type(set.ranks) == "table" then return set.ranks end
	return { [0] = true, [1] = true }
end

function EVC.IsGM(name)
	local m = EVC.Member(name or EVC.Me())
	return m and m.rank == 0 or false
end

function EVC.IsOfficer(name)
	name = name or EVC.Me()
	local m = EVC.Member(name)
	if not m then return false end
	if m.rank == 0 then return true end
	return EVC.OfficerRanks()[m.rank] and true or false
end

-- Raid Leader ranks (picked by the GM): run any raid night - slots, moves, invites, length,
-- leader, cancelling, attendance - but can't edit presets, weekly raids or ranks.
function EVC.RaidLeaderRanks()
	local set = EVC.Get("set")
	if set and type(set.rl) == "table" then return set.rl end
	return {}
end

function EVC.IsRaidLeaderRank(name)
	local m = EVC.Member(name or EVC.Me())
	if not m then return false end
	return EVC.RaidLeaderRanks()[m.rank] and true or false
end

-- officers and Raid Leader ranks can run every raid night
function EVC.CanRunNights(name)
	name = name or EVC.Me()
	return EVC.IsOfficer(name) or EVC.IsRaidLeaderRank(name)
end

-- officers, Raid Leader ranks, or the named raid leader for that one event
function EVC.CanManage(ev, name)
	name = name or EVC.Me()
	if EVC.CanRunNights(name) then return true end
	return ev and ev.leader and EVC.Key(ev.leader) == EVC.Key(name) or false
end

-- ---------- players (an account's characters) ----------
function EVC.MyPlayerId()
	if EVC.demo then return EVC.demo.myPid end
	return EVC.db.accountId
end

-- the player id that owns a character (from players' "pl" records), else a chat-only id
function EVC.PlayerOf(char)
	local key = EVC.Key(char)
	if EVC.Key(EVC.Me()) == key then return EVC.MyPlayerId() end
	EVC.BuildIndex()
	return EVC.index.charToPl[key] or ("c:" .. key)
end

-- my characters in this guild (account-wide saved data)
function EVC.MyChars()
	if EVC.demo then return EVC.demo.myChars end
	local gk, list = EVC.GuildKey(), {}
	if not gk then return list end
	local me = EVC.Me()
	for name, c in pairs(EVC.db.chars) do
		-- the character you're on is in this guild by definition, whatever was saved
		if c.guild == gk or name == me then list[#list + 1] = { name = name, class = c.class, level = c.level, specRoles = c.specRoles } end
	end
	table.sort(list, function(a, b) return a.name < b.name end)
	return list
end

-- remember this character (class, level, guild) and publish my character list
function EVC.UpdateMyChar()
	if EVC.demo then return end
	local me = EVC.Me()
	if not me then return end
	local c = EVC.db.chars[me] or {}
	c.class = EVC.MyClass()
	c.level = UnitLevel("player")
	-- no guild name doesn't mean no guild: the game leaves it blank for a moment after login. Keep the
	-- saved guild then, and only clear it when the game still says "no guild" a while later.
	local gk = EVC.GuildKey()
	if gk then c.guild = gk
	elseif c.guild and not EVC.leftCheck and not (IsInGuild and IsInGuild()) then
		EVC.leftCheck = true
		C_Timer.After(15, function()
			EVC.leftCheck = nil
			if not (IsInGuild and IsInGuild()) then c.guild = nil end
		end)
	end
	c.specRoles = c.specRoles or {}
	local talents = EVC.TalentRole and EVC.TalentRole()
	if talents and talents.role then c.specRoles[talents.group or 1] = talents.role end
	EVC.db.chars[me] = c
	if not gk or not EVC.rosterReady then return end -- (runs again once the member list is in)
	-- publish { char = class } for my characters in this guild, if it changed
	local chars = {}
	for _, ch in ipairs(EVC.MyChars()) do chars[ch.name] = ch.class or "?" end
	local id = "pl:" .. EVC.MyPlayerId()
	local old = EVC.Get(id)
	local same = old and type(old.chars) == "table"
	if same then
		for n, cl in pairs(chars) do if old.chars[n] ~= cl then same = false end end
		for n in pairs(old.chars) do if chars[n] == nil then same = false end end
	end
	if not same then EVC.Write("pl", id, { chars = chars }) end
end

-- ---------- talents -> role (your active spec; the other spec is remembered when you switch) ----------
local TANK_TREES = { Protection = true }
local HEAL_TREES = { Restoration = true, Holy = true, Discipline = true }
function EVC.TalentRole()
	if not (C_ClassTalents and C_ClassTalents.GetActiveConfigID and C_Traits and C_Traits.GetConfigInfo) then return end
	local ok, configID = pcall(C_ClassTalents.GetActiveConfigID)
	if not ok or not configID then return end
	local okC, cfg = pcall(C_Traits.GetConfigInfo, configID)
	local treeID = okC and type(cfg) == "table" and cfg.treeIDs and cfg.treeIDs[1]
	if not treeID then return end
	local okG, groups = pcall(C_Traits.GetGroupDisplayInfoByTreeID, treeID)
	if not okG or type(groups) ~= "table" then return end
	local byGroup = {}
	for _, g in ipairs(groups) do byGroup[g.groupID] = { name = g.displayName, points = 0 } end
	local okN, nodes = pcall(C_Traits.GetTreeNodes, treeID)
	if okN and type(nodes) == "table" then
		for _, nodeID in ipairs(nodes) do
			local okI, info = pcall(C_Traits.GetNodeInfo, configID, nodeID)
			if okI and type(info) == "table" and (info.ranksPurchased or 0) > 0 then
				for _, gid in ipairs(info.groupIDs or {}) do
					if byGroup[gid] then byGroup[gid].points = byGroup[gid].points + info.ranksPurchased break end
				end
			end
		end
	end
	local top
	for _, t in pairs(byGroup) do if t.points >= 5 and (not top or t.points > top.points) then top = t end end
	if not top then return end
	local group = 1
	if C_SpecializationInfo and C_SpecializationInfo.GetActiveSpecGroup then
		local okS, g = pcall(C_SpecializationInfo.GetActiveSpecGroup)
		if okS and type(g) == "number" then group = g end
	end
	local role = TANK_TREES[top.name] and "T" or HEAL_TREES[top.name] and "H" or "D"
	return { role = role, tree = top.name, group = group }
end

-- suggested roles for a character: the last roles it signed up with, else its two specs, else its class
function EVC.SuggestRoles(char, class)
	EVC.BuildIndex()
	local last = EVC.index.lastRoles[EVC.Key(char)]
	if last then return EVC.Copy(last) end
	local list, seen = {}, {}
	local c = EVC.db and EVC.db.chars[char]
	if c and c.specRoles then
		local g = 1
		if C_SpecializationInfo and C_SpecializationInfo.GetActiveSpecGroup and char == EVC.Me() then
			local ok, v = pcall(C_SpecializationInfo.GetActiveSpecGroup)
			if ok and type(v) == "number" then g = v end
		end
		for _, grp in ipairs({ g, g == 1 and 2 or 1 }) do
			local r = c.specRoles[grp]
			if r and not seen[r] then list[#list + 1] = r; seen[r] = true end
		end
	end
	if #list == 0 then
		local roles = EVC.ClassRoles(class)
		if #roles == 1 then list[1] = roles[1] end
	end
	return list
end

-- ---------- writing records ----------
-- fields: values to set; false = clear an override (inherit from the level above)
function EVC.Write(kind, id, fields, noSync)
	local s = EVC.Store()
	if not s then return nil end
	local old = s.recs[id]
	local r = old and EVC.Copy(old) or {}
	for k, v in pairs(fields or {}) do r[k] = v end
	r.k, r.id = kind, id
	r.rev = ((old and old.rev) or 0) + 1
	r.mod = EVC.Now()
	r.by = EVC.Me()
	if not EVC.demo and not EVC.Authorized(r, old) then
		EVC.Print("|cffff6060you don't have permission to change that.|r")
		return nil
	end
	r._unsent = (not EVC.demo) and true or nil
	s.recs[id] = r
	if r.mod > (s.maxMod or 0) then s.maxMod = r.mod end
	EVC.Log(r, old)
	if not noSync and not EVC.demo and EVC.Push then EVC.Push(r) end
	EVC.Changed()
	return r
end

-- is this record allowed, judging by its author's guild rank?
function EVC.Authorized(r, old)
	local by = r.by
	if type(by) ~= "string" then return false end
	if not EVC.Member(by) then return false end
	local k = r.k
	if k == "set" then return EVC.IsGM(by) end
	if k == "tpl" then return EVC.IsOfficer(by) end
	if k == "rule" then return EVC.CanRunNights(by) end -- Raid Leaders can schedule events too
	if k == "pl" then
		return type(r.chars) == "table" and r.chars[by] ~= nil
	end
	if k == "ev" or k == "pin" or k == "att" then
		if EVC.CanRunNights(by) then return true end
		local evId = r.ev or (k == "ev" and r.id:sub(4))
		local leader = EVC.EventLeader(evId)
		if not (leader and EVC.Key(leader) == EVC.Key(by)) then return false end
		-- a raid leader can't hand the event to someone else or cancel it
		if k == "ev" then
			local was = old or {}
			if r.leader ~= was.leader or r.cancel ~= was.cancel or r.mv ~= was.mv then return false end
		end
		return true
	end
	if k == "gst" then -- shared recent guests: officers, Raid Leader ranks, or a night's leader
		return EVC.CanRunNights(by) or EVC.LeadsANight(by)
	end
	if k == "su" then
		if EVC.Key(r.ch) == EVC.Key(by) then return true end
		local pl = EVC.Get("pl:" .. tostring(r.pl))
		if pl and type(pl.chars) == "table" then
			for n in pairs(pl.chars) do if EVC.Key(n) == EVC.Key(by) then return true end end
		end
		if EVC.CanRunNights(by) then return true end
		local leader = EVC.EventLeader(r.ev)
		return leader and EVC.Key(leader) == EVC.Key(by) or false
	end
	return false
end

-- ---------- edit log ----------
function EVC.Describe(r, old)
	local k = r.k
	if k == "su" then
		local st = r.st == "A" and "accepted" or r.st == "T" and "is tentative for" or "declined"
		local ev = EVC.EventById(r.ev)
		local where = ev and (ev.code .. " " .. EVC.FmtDay(ev.start)) or "a raid"
		if r.del then return string.format("removed %s from %s", EVC.Short(r.ch), where) end
		if r.addedBy and not (old and not old.del) then
			return string.format("added %s%s to %s", r.guest and "guest " or "", EVC.Short(r.ch), where)
		end
		return string.format("%s %s %s", EVC.Short(r.ch), st, where)
	elseif k == "gst" then
		return nil -- the recent guests list isn't worth logging
	elseif k == "pin" then
		local ev = EVC.EventById(r.ev)
		local where = r.slot == "B" and "the bench" or EVC.ROLE_PLURAL[r.role or "D"]
		if r.slot == "auto" then where = "auto placement" end
		return string.format("moved %s to %s%s", EVC.Short(r.ch), where, ev and (" (" .. ev.code .. " " .. EVC.FmtDay(ev.start) .. ")") or "")
	elseif k == "ev" then
		local ev = EVC.EventById(r.id:sub(4))
		local what = {}
		old = old or {}
		if r.cancel ~= old.cancel then what[#what + 1] = r.cancel and "cancelled" or "restored" end
		if r.leader ~= old.leader then what[#what + 1] = r.leader and ("set leader " .. EVC.Short(r.leader)) or "cleared the leader" end
		if r.len ~= old.len then what[#what + 1] = "changed length" end
		if r.title ~= old.title then what[#what + 1] = (type(r.title) == "string" and r.title ~= "") and ('renamed it "' .. r.title .. '"') or r.title == "" and "removed the custom name" or "reset the custom name" end
		if r.note ~= old.note then what[#what + 1] = "edited the raid notes" end
		if not EVC.SameTargets(r.t, old.t) then what[#what + 1] = r.t and "changed role slots" or "reset role slots" end
		if #what == 0 then what[1] = "edited" end
		return table.concat(what, ", ") .. (ev and (" on " .. ev.code .. " " .. EVC.FmtDay(ev.start)) or "")
	elseif k == "rule" then
		local tpl = EVC.Template(r.tpl)
		local verb = r.del and "deleted" or old and "edited" or "added"
		if not r.del and not r.date and old and r.last ~= old.last then
			local lt = type(r.last) == "string" and r.last
			return string.format("%s weekly %s (%ss)%s", lt and "ended" or "resumed", tpl and tpl.name or "raid", EVC.WDAY_LONG[r.wd or 1] or "?",
				lt and string.format(" after %s/%s", tonumber(lt:sub(5, 6)) or "?", tonumber(lt:sub(7, 8)) or "?") or "")
		end
		if r.date then
			local dt = tostring(r.date)
			return string.format("%s one-time %s (%s/%s)", verb, tpl and tpl.name or "raid", tonumber(dt:sub(5, 6)) or "?", tonumber(dt:sub(7, 8)) or "?")
		end
		return string.format("%s weekly %s (%ss)", verb, tpl and tpl.name or "raid", EVC.WDAY_LONG[r.wd or 1] or "?")
	elseif k == "tpl" then
		return string.format("%s raid preset %s", r.del and "deleted" or "edited", r.name or r.id)
	elseif k == "set" then
		return "changed officer / raid leader ranks"
	elseif k == "att" then
		local ev = EVC.EventById(r.ev)
		return "recorded attendance" .. (ev and (" for " .. ev.code .. " " .. EVC.FmtDay(ev.start)) or "")
	elseif k == "pl" then
		return nil -- character lists aren't worth logging
	end
end

function EVC.Log(r, old)
	local s = EVC.Store()
	if not s then return end
	local ok, what = pcall(EVC.Describe, r, old)
	if not ok or not what then return end
	table.insert(s.log, 1, { t = r.mod, by = r.by, what = what })
	while #s.log > 200 do table.remove(s.log) end
end

function EVC.SameTargets(a, b)
	if not a or not b then return (not a) == (not b) end
	return a.T == b.T and a.H == b.H and a.D == b.D
end

-- ---------- templates ----------
function EVC.Templates()
	local list, byId = {}, {}
	for _, d in ipairs(EVC.DEFAULT_TEMPLATES) do
		local t = EVC.Copy(d)
		t.default = true
		byId[t.id] = t
		list[#list + 1] = t
	end
	local s = EVC.Store()
	if s then
		for id, r in pairs(s.recs) do
			if r.k == "tpl" then
				local t = byId[id]
				if not t then
					t = { id = id, order = 100 + (r.mod or 0) / 1e10 }
					byId[id] = t
					list[#list + 1] = t
				end
				for _, f in ipairs({ "name", "code", "size", "len", "del", "type", "groups", "roles" }) do
					if r[f] ~= nil then t[f] = r[f] end
				end
				if type(r.t) == "table" then t.t = EVC.Copy(r.t) end
				-- earlier names / codes (v0.7.0; false = none)
				t.wasNames = type(r.wasNames) == "table" and r.wasNames or nil
				t.wasCodes = type(r.wasCodes) == "table" and r.wasCodes or nil
				t.edited = true
			end
		end
	end
	local out = {}
	for _, t in ipairs(list) do if not t.del then out[#out + 1] = t end end
	table.sort(out, function(a, b) return (a.order or 99) < (b.order or 99) end)
	return out, byId
end

function EVC.Template(id)
	local _, byId = EVC.Templates()
	local t = byId[id]
	if t and t.del then return nil end
	return t
end

-- ---------- events (generated from weekly raids) ----------
EVC.WEEKS_BACK = 6

-- weekly raids first (by weekday and time), then one-time raids by date
function EVC.Rules()
	local list = EVC.Each("rule")
	table.sort(list, function(a, b)
		if (a.date and 1 or 0) ~= (b.date and 1 or 0) then return not a.date end
		if a.date and b.date and a.date ~= b.date then return a.date < b.date end
		if (a.wd or 0) ~= (b.wd or 0) then return (a.wd or 0) < (b.wd or 0) end
		return (a.hr or 0) * 60 + (a.mi or 0) < (b.hr or 0) * 60 + (b.mi or 0)
	end)
	return list
end

local function BuildEvent(rule, tpl, y, m, d)
	local dk = EVC.DateKey(y, m, d)
	local id = rule.id .. ":" .. dk
	local ev = {
		id = id, ruleId = rule.id, dateKey = dk, tplId = tpl.id,
		name = tpl.name, code = tpl.code, size = tpl.size or 10,
		wasNames = tpl.wasNames, wasCodes = tpl.wasCodes, -- earlier preset names / codes (game calendar matching)
		type = EVC.TypeOf(tpl), roles = EVC.UsesRoles(tpl), groups = tpl.groups or 1,
		zone = (EVC.UsesZone(tpl) and type(rule.zone) == "string" and rule.zone ~= "") and rule.zone or nil,
		start = EVC.RealmEpoch(y, m, d, rule.hr or 20, rule.mi or 0),
		len = rule.len or tpl.len or 180,
		t = EVC.Copy(rule.t or tpl.t), tLevel = rule.t and "rule" or "preset",
		leader = rule.leader, rule = rule,
		note = (type(rule.note) == "string" and rule.note ~= "") and rule.note or nil,
	}
	ev.title = EVC.StripCode(EVC.CleanTitle(rule.title), tpl.code) -- custom name (any type since v0.7.0)
	ev.baseStart, ev.baseZone, ev.baseTitle = ev.start, ev.zone, ev.title
	local o = EVC.Get("ev:" .. id)
	if o then
		if o.len then ev.len = o.len end
		-- this night moved to another date / time (signups stay with it)
		if type(o.mv) == "number" then ev.start = o.mv; ev.moved = true end
		-- this night held somewhere else ("" = no location tonight)
		if type(o.zone) == "string" then ev.zone = o.zone ~= "" and o.zone or nil; ev.zoneCustom = true end
		if type(o.t) == "table" then ev.t = EVC.Copy(o.t); ev.tLevel = "event" end
		if o.leader ~= nil then ev.leader = o.leader or nil end
		ev.cancelled = o.cancel and true or nil
		-- a custom name for just this night ("" = no custom name tonight)
		if type(o.title) == "string" then ev.title = EVC.StripCode(EVC.CleanTitle(o.title), tpl.code); ev.titleCustom = true end
		-- a note set for just this night replaces the weekly note ("" = no note tonight)
		if type(o.note) == "string" then
			ev.note = o.note ~= "" and o.note or nil
			ev.noteCustom = true
		end
		ev.override = o
	end
	ev.finish = ev.start + ev.len * 60
	return ev
end

-- a weekly event that was ended (End Event) has rule.last = "YYYYMMDD": its last day. Nights up to that
-- day stay on the calendar with their signups; nothing is generated after it.
function EVC.RuleEndDays(rule)
	local last = type(rule) == "table" and not rule.date and type(rule.last) == "string" and rule.last:match("^(%d%d%d%d)(%d%d)(%d%d)$")
	if not last then return nil end
	local y, m, d = rule.last:match("^(%d%d%d%d)(%d%d)(%d%d)$")
	return EVC.DaysFromCivil(tonumber(y), tonumber(m), tonumber(d))
end

-- a weekly event's first day: rule.first = "YYYYMMDD" (saved by the schedule form since v0.4.1); no nights
-- before it. Older weekly events have none: their creation day is read from the rule id ("r" + low 24 bits of
-- the creation time in hex + 2 random hex digits, so it's only right for ~194 days) and kept in the store's
-- local firstGuess table, so the guess is made once while it's still right. Demo rules ("rdemo1") don't match.
function EVC.RuleStartKey(rule)
	if type(rule) ~= "table" or rule.date then return nil end
	if type(rule.first) == "string" and rule.first:match("^%d%d%d%d%d%d%d%d$") then return rule.first end
	if EVC.demo then return nil end
	local s = EVC.Store()
	if s and type(s.firstGuess) == "table" and s.firstGuess[rule.id] then return s.firstGuess[rule.id] end
	local hex = type(rule.id) == "string" and rule.id:match("^r(%x+)%x%x$")
	local low = hex and tonumber(hex, 16)
	if not low or low >= 16777216 then return nil end
	local now = EVC.Now()
	local r = EVC.RealmDate(now - ((now % 16777216 - low) % 16777216))
	local key = EVC.DateKey(r.year, r.month, r.day)
	if s then s.firstGuess = type(s.firstGuess) == "table" and s.firstGuess or {}; s.firstGuess[rule.id] = key end
	return key
end

function EVC.RuleStartDays(rule)
	local k = EVC.RuleStartKey(rule)
	if not k then return nil end
	return EVC.DaysFromCivil(tonumber(k:sub(1, 4)), tonumber(k:sub(5, 6)), tonumber(k:sub(7, 8)))
end

-- the first night of weekday wd on or after day number z (today when z is nil) that hasn't ended yet
function EVC.NextNightKey(wd, hr, mi, len, z)
	local today = EVC.RealmDate(EVC.Now()).days
	z = math.max(z or today, today)
	z = z + (((wd or 1) - EVC.WeekdayOfDays(z)) % 7)
	local y, m, d = EVC.CivilFromDays(z)
	if EVC.RealmEpoch(y, m, d, hr or 20, mi or 0) + (len or 180) * 60 < EVC.Now() then y, m, d = EVC.CivilFromDays(z + 7) end
	return EVC.DateKey(y, m, d)
end

-- Hidden events (on = false: a one-time draft, or a weekly event paused before pausing was replaced
-- by End Event) add no new nights, but nights that already started and nights already posted to
-- the game calendar stay visible (cancel those if they're off).
local function KeepPaused(ev, now)
	if ev.start <= now then return true end
	return EVC.GameFind and EVC.GameAvailable and EVC.GameAvailable() and EVC.GameFind(ev) and true or false
end

-- all raid nights between two epochs (sorted by start time)
function EVC.Events(fromT, toT)
	local list = {}
	local nowT = EVC.Now()
	for _, rule in ipairs(EVC.Rules()) do
		local paused = rule.on == false
		local tpl = EVC.Template(rule.tpl)
		local once = type(rule.date) == "string" and rule.date:match("^%d%d%d%d%d%d%d%d$") and rule.date
		if tpl and once then
			-- one-time raid: just that date
			local ev = BuildEvent(rule, tpl, tonumber(once:sub(1, 4)), tonumber(once:sub(5, 6)), tonumber(once:sub(7, 8)))
			if ev.finish >= fromT and ev.start <= toT and (not paused or KeepPaused(ev, nowT)) then ev.paused = paused or nil; list[#list + 1] = ev end
		elseif tpl then
			local weeks = rule.weeks or 4
			local now = EVC.Now()
			local lastT = math.min(toT, now + weeks * EVC.WEEK)
			local first = EVC.RealmDate(fromT)
			local base, bwd = first.days, first.wday
			local startZ = EVC.RuleStartDays(rule) -- no nights before the weekly event's start date
			if startZ and startZ > base then base, bwd = startZ, EVC.WeekdayOfDays(startZ) end
			local z = base + ((rule.wd - bwd) % 7)
			local endZ = EVC.RuleEndDays(rule)
			while true do
				if endZ and z > endZ then break end -- ended: no nights after its last day
				local y, m, d = EVC.CivilFromDays(z)
				local ev = BuildEvent(rule, tpl, y, m, d)
				if ev.start > lastT then break end
				if ev.finish >= fromT and (not paused or KeepPaused(ev, nowT)) then ev.paused = paused or nil; list[#list + 1] = ev end
				z = z + 7
			end
		end
	end
	table.sort(list, function(a, b) if a.start ~= b.start then return a.start < b.start end return a.id < b.id end)
	return list
end

-- Upcoming hides cancelled nights more than 7 days out (they stay on the Calendar tab as "off"),
-- so a last-minute cancellation is still seen but far-off ones don't clutter the list. all = keep them.
EVC.CANCEL_SHOW_DAYS = 7
function EVC.Upcoming(days, all)
	local now = EVC.Now()
	local list = EVC.Events(now, now + (days or 35) * EVC.DAY)
	if all then return list end
	local out, cut = {}, now + EVC.CANCEL_SHOW_DAYS * EVC.DAY
	for _, ev in ipairs(list) do
		if not ev.cancelled or ev.start <= cut then out[#out + 1] = ev end
	end
	return out
end

-- find one event by id ("<ruleId>:YYYYMMDD")
function EVC.EventById(evId)
	if type(evId) ~= "string" then return nil end
	local ruleId, dk = evId:match("^(.+):(%d%d%d%d%d%d%d%d)$")
	if not ruleId then return nil end
	local rule = EVC.Get(ruleId)
	if not rule then return nil end
	local tpl = EVC.Template(rule.tpl)
	if not tpl then return nil end
	local endZ, startZ = EVC.RuleEndDays(rule), EVC.RuleStartDays(rule)
	local dz = EVC.DaysFromCivil(tonumber(dk:sub(1, 4)), tonumber(dk:sub(5, 6)), tonumber(dk:sub(7, 8)))
	if (endZ and dz > endZ) or (startZ and dz < startZ) then return nil end
	return BuildEvent(rule, tpl, tonumber(dk:sub(1, 4)), tonumber(dk:sub(5, 6)), tonumber(dk:sub(7, 8)))
end

function EVC.EventLeader(evId)
	local ev = EVC.EventById(evId)
	return ev and ev.leader
end

-- ---------- index: signups / pins / attendance per event ----------
EVC.index = { su = {}, pin = {}, att = {}, charToPl = {}, lastRoles = {} }
EVC.indexDirty = true

function EVC.BuildIndex()
	if not EVC.indexDirty then return end
	local idx = { su = {}, pin = {}, att = {}, charToPl = {}, lastRoles = {} }
	local s = EVC.Store()
	if s then
		local lastAt = {}
		for _, r in pairs(s.recs) do
			if not r.del then
				if r.k == "pl" and type(r.chars) == "table" then
					for n in pairs(r.chars) do idx.charToPl[EVC.Key(n)] = r.id:sub(4) end
				end
			end
		end
		for _, r in pairs(s.recs) do
			if not r.del then
				if r.k == "su" and r.ev then
					idx.su[r.ev] = idx.su[r.ev] or {}
					idx.su[r.ev][r.pl] = r
					local ck = EVC.Key(r.ch)
					if type(r.roles) == "table" and #r.roles > 0 and (r.mod or 0) > (lastAt[ck] or 0) then
						lastAt[ck] = r.mod or 0
						idx.lastRoles[ck] = r.roles
					end
				elseif r.k == "pin" and r.ev then
					idx.pin[r.ev] = idx.pin[r.ev] or {}
					idx.pin[r.ev][r.pl] = r
				elseif r.k == "att" and r.ev then
					idx.att[r.ev] = r
				end
			end
		end
		-- a character with no "pl" record here yet (its character list hasn't synced): use the player id
		-- on its own addon signups, so its game calendar answer isn't counted as a second person
		-- (Thau on the Dec 9 BD, 2026-12-08)
		for _, r in pairs(s.recs) do
			if not r.del and r.k == "su" and type(r.pl) == "string" and r.pl:sub(1, 2) ~= "c:" and r.ch then
				local ck = EVC.Key(r.ch)
				if not idx.charToPl[ck] then idx.charToPl[ck] = r.pl end
			end
		end
		-- a character that signed up by chat and later with the addon: keep the addon signup
		for _, bucket in pairs(idx.su) do
			local chatIds = {}
			for pl in pairs(bucket) do
				local pre = type(pl) == "string" and pl:sub(1, 2)
				if pre == "c:" or pre == "g:" then chatIds[#chatIds + 1] = pl end
			end
			-- also a guest who has since joined the guild and has a character list ("pl" record)
			for _, pl in ipairs(chatIds) do
				local r = bucket[pl]
				do
					local owner = idx.charToPl[pl:sub(3)]
					if owner == pl or (owner and owner:sub(1, 2) == "g:") then owner = nil end
					if owner then
						local real = bucket[owner]
						bucket[pl] = nil
						-- the newer of the two counts, filed under the owner's player id
						if not real or (r.mod or 0) > (real.mod or 0) then
							local c = EVC.Copy(r); c.pl = owner; c.chatId = pl
							bucket[owner] = c
						end
					end
				end
			end
		end
	end
	EVC.index = idx
	EVC.indexDirty = false
	EVC.rosterCache = {}
end

function EVC.Signups(evId)
	EVC.BuildIndex()
	return EVC.index.su[evId] or {}
end

function EVC.Pins(evId)
	EVC.BuildIndex()
	return EVC.index.pin[evId] or {}
end

function EVC.Attendance(evId)
	EVC.BuildIndex()
	return EVC.index.att[evId]
end

function EVC.MySignup(evId)
	return EVC.Signups(evId)[EVC.MyPlayerId()]
end

-- the filled roster for an event (cached until data changes)
EVC.rosterCache = {}
function EVC.RosterFor(ev)
	EVC.BuildIndex()
	local c = EVC.rosterCache[ev.id]
	if c then return c end
	local byPl = {}
	for pl, r in pairs(EVC.Signups(ev.id)) do byPl[pl] = r end
	-- signups made on the game calendar (members without the addon, or anyone who used it there)
	local game = EVC.GameSignups and EVC.GameSignups(ev)
	for _, g in ipairs(game or {}) do
		local pl = EVC.PlayerOf(g.ch)
		local r = byPl[pl]
		if r then
			-- both: the game calendar answer wins if it's different and newer (or has no time)
			if g.st ~= r.st and (not g.t or g.t >= (r.mod or 0) - 60) then
				local c2 = EVC.Copy(r)
				c2.st = g.st
				c2.at = g.st == "A" and (r.at or g.t or r.st0) or false
				byPl[pl] = c2
			end
		else
			local roles = EVC.SuggestRoles(g.ch, g.cl)
			byPl[pl] = { pl = pl, ch = g.ch, cl = g.cl, roles = roles, st = g.st, st0 = g.t or 0,
				at = g.st == "A" and (g.t or EVC.Now()) or false, src = "cal", noRole = #roles == 0 or nil,
				sharedBy = g.shared } -- read from another addon user's game calendar (v0.6.3)
		end
	end
	local list = {}
	for _, r in pairs(byPl) do list[#list + 1] = r end
	c = EVC.FillEvent(ev, list, EVC.Pins(ev.id))
	EVC.rosterCache[ev.id] = c
	return c
end

-- ---------- signup API ----------
-- status: "A" accept, "T" tentative, "D" decline
-- at0 (optional): when they first answered, e.g. a game calendar signup copied into EverCalendar keeps its place in line
function EVC.SignUp(ev, status, char, class, roles, src, pid, at0, extra)
	pid = pid or EVC.MyPlayerId()
	local id = "su:" .. ev.id .. ":" .. pid
	local old = EVC.Get(id)
	local now = EVC.Now()
	local clean = {}
	local seen = {}
	for _, r in ipairs(roles or {}) do
		if EVC.CanPlay(class, r) and not seen[r] then clean[#clean + 1] = r; seen[r] = true end
	end
	local f = {
		ev = ev.id, pl = pid, ch = char, cl = class, roles = clean, st = status,
		st0 = (old and old.st0) or at0 or now,
		src = src or "addon",
	}
	-- extra fields (guests / added by hand): note, addedBy, noRole, guest; a normal answer clears them
	if extra then
		for k, v in pairs(extra) do f[k] = v end
	elseif old and (old.addedBy or old.noRole) then
		f.addedBy, f.noRole = false, false
	end
	if status == "A" then
		f.at = (old and old.st == "A" and old.at) or at0 or now -- place in line = when you accepted
	else
		f.at = false
	end
	return EVC.Write("su", id, f)
end

-- leader moves someone: slot "R" (raid, with role), "B" (bench) or "auto" (back to auto placement)
function EVC.Pin(ev, pl, char, slot, role, grp)
	local id = "pin:" .. ev.id .. ":" .. pl
	if slot == "auto" then
		if EVC.Get(id) then return EVC.Write("pin", id, { ev = ev.id, pl = pl, ch = char, slot = "auto", role = false, del = true }) end
		return
	end
	return EVC.Write("pin", id, { ev = ev.id, pl = pl, ch = char, slot = slot, role = role or false, grp = grp or false, del = false })
end

function EVC.EditEvent(ev, fields)
	return EVC.Write("ev", "ev:" .. ev.id, fields)
end

-- ---------- adding players by hand (officers, Raid Leader ranks, the night's leader) ----------
-- Guild members are added under their own player id (PlayerOf), so their own answer later replaces it.
-- Guests (not in the guild) get "g:<name-realm>" ids. Both are ordinary signups ("su"), which older
-- versions already accept from these ranks; "addedBy", "note", "guest" and "noRole" ride along.
EVC.GUEST_KEEP_DAYS = 90

function EVC.IsGuestId(pl) return type(pl) == "string" and pl:sub(1, 2) == "g:" end
function EVC.IsGuest(p) return p and (EVC.IsGuestId(p.pl) or (p.rec and p.rec.guest)) and true or false end

-- is this player the named leader of any event from yesterday to 60 days out?
function EVC.LeadsANight(name)
	local key = EVC.Key(name)
	local now = EVC.Now()
	for _, ev in ipairs(EVC.Events(now - 86400, now + 60 * 86400)) do
		if ev.leader and EVC.Key(ev.leader) == key then return true end
	end
	return false
end

-- role list for someone added by hand: the picked role first, then the class's others;
-- pref "?" (not sure) = no roles yet, shown with a ? like game calendar signups
local function HandRoles(class, pref, others)
	if pref == "?" or not pref then return {}, true end
	local list = { pref }
	if others then
		for _, r in ipairs(EVC.ClassRoles(class)) do if r ~= pref then list[#list + 1] = r end end
	end
	return list, false
end

-- a guild member: name as in the guild roster, class token, pref "T" / "H" / "D" / "?"
function EVC.AddMember(ev, name, class, pref)
	if not (ev and name and EVC.CanManage(ev)) then return nil end
	local pid = EVC.PlayerOf(name)
	local have = EVC.Signups(ev.id)[pid]
	if have and have.st then return nil, "already answered" end
	local roles, noRole = HandRoles(class, pref, false)
	if noRole then
		local last = EVC.SuggestRoles(name, class)
		if last and #last > 0 then roles, noRole = last, false end
	end
	return EVC.SignUp(ev, "A", EVC.Full(name), class, roles, "staff", pid, nil,
		{ addedBy = EVC.Me(), noRole = noRole or false, guest = false, note = false })
end

-- a guest: "Name Realm", "Name-Realm" or just "Name" (= your realm)
-- one-role classes take an open slot in that role (else wait on the bench like anyone);
-- classes with several roles take an open slot in the picked role, else (or "? Not sure") the bench
function EVC.AddGuest(ev, name, class, pref, note)
	if not (ev and EVC.CanManage(ev)) then return nil end
	name = type(name) == "string" and name:gsub("^%s+", ""):gsub("%s+$", "") or ""
	if name == "" or not class or not EVC.CLASS_ROLES[class] then return nil, "needs a name and a class" end
	local full = EVC.Full(name)
	if not full then return nil, "needs a name" end
	full = full:gsub("^%l", string.upper)
	if EVC.Member(full) then return nil, "member" end
	local pid = "g:" .. EVC.Key(full)
	local classRoles = EVC.ClassRoles(class)
	-- is a slot open in the role they'll play? (checked before they're added)
	local want = #classRoles == 1 and classRoles[1] or pref
	local open = false
	if ev.roles and want and want ~= "?" then
		local ro = EVC.RosterFor(ev)
		open = ro.targets and ro.targets[want] and ro.count[want] < ro.targets[want] and ro.total < ro.size or false
	end
	local roles, noRole = HandRoles(class, #classRoles == 1 and classRoles[1] or pref, true)
	note = EVC.CleanNote and EVC.CleanNote(note or ""):gsub("\n", " "):sub(1, 40) or ""
	local r = EVC.SignUp(ev, "A", full, class, roles, "guest", pid, nil,
		{ addedBy = EVC.Me(), guest = true, noRole = noRole or false, note = note ~= "" and note or false })
	if not r then return nil end
	-- several roles: the picked role if a slot is open there, else the bench ("? Not sure" = bench);
	-- one role: no pin, so they take an open slot or wait on the bench like anyone (Seth, 2026-12-09)
	if ev.roles and #classRoles > 1 and not open then EVC.Pin(ev, pid, full, "B") end
	EVC.SaveGuest(full, class, pref, note)
	return r
end

-- take someone off one night (guests and people added by hand; staff can remove anyone's signup)
function EVC.RemoveFromEvent(ev, p)
	if not (ev and p and p.pl and EVC.CanManage(ev)) then return nil end
	local id = "su:" .. ev.id .. ":" .. p.pl
	local rec = EVC.Get(id)
	if not rec then return nil end
	local r = EVC.Write("su", id, { del = true })
	if r and EVC.Pins(ev.id)[p.pl] then EVC.Pin(ev, p.pl, p.ch, "auto") end
	return r
end

-- shared recent guests ("gst:<name-realm key>")
function EVC.SaveGuest(full, class, pref, note)
	local id = "gst:" .. EVC.Key(full)
	return EVC.Write("gst", id, { name = full, cl = class, pref = pref or false, note = (note and note ~= "") and note or false, last = EVC.Now() })
end

function EVC.RecentGuests()
	local list = {}
	for _, r in ipairs(EVC.Each("gst")) do
		if type(r.name) == "string" and not EVC.Member(r.name) then list[#list + 1] = r end
	end
	table.sort(list, function(a, b) return (a.last or 0) > (b.last or 0) end)
	return list
end

function EVC.ForgetGuest(id)
	if EVC.Get(id) then return EVC.Write("gst", id, { del = true }) end
end

-- ---------- housekeeping ----------
-- drop signups / pins / overrides of raids more than 60 days old (attendance kept 180 days)
function EVC.Prune()
	local s = EVC.Store()
	if not s then return end
	local now = EVC.Now()
	local function old(evId, days)
		local dk = type(evId) == "string" and evId:match(":(%d%d%d%d%d%d%d%d)$")
		if not dk then return false end
		local z = EVC.DaysFromCivil(tonumber(dk:sub(1, 4)), tonumber(dk:sub(5, 6)), tonumber(dk:sub(7, 8)))
		return z * 86400 < now - days * 86400
	end
	local n = 0
	for id, r in pairs(s.recs) do
		local evId = r.ev or (r.k == "ev" and id:sub(4))
		if (r.k == "su" or r.k == "pin" or r.k == "ev") and old(evId, 60) then s.recs[id] = nil; n = n + 1
		elseif r.k == "att" and old(evId, 180) then s.recs[id] = nil; n = n + 1
		elseif r.k == "gst" and (r.last or r.mod or 0) < now - EVC.GUEST_KEEP_DAYS * 86400 then s.recs[id] = nil; n = n + 1
		elseif r.k == "rule" and type(r.date) == "string" and old(id .. ":" .. r.date, 60) then s.recs[id] = nil; n = n + 1
		elseif r.k == "rule" and not r.date and type(r.last) == "string" and old(id .. ":" .. r.last, 180) then s.recs[id] = nil; n = n + 1 end
	end
	if n > 0 then EVC.Changed() end
end

function EVC.DataInit()
	EVC.On("GUILD_ROSTER_UPDATE", function()
		EVC.ReadRoster()
		-- online / offline changed: redraw if the window is open
		if EverCalendarFrame and EverCalendarFrame:IsShown() and EVC.Refresh then EVC.Refresh() end
	end)
	EVC.On("PLAYER_GUILD_UPDATE", function()
		EVC.indexDirty = true
		EVC.RequestRoster()
		if EVC.db then EVC.UpdateMyChar() end -- joined or left a guild
	end)
	local function talents()
		C_Timer.After(1, function() if EVC.db then EVC.UpdateMyChar() end end)
	end
	EVC.On("ACTIVE_TALENT_GROUP_CHANGED", talents)
	EVC.On("TRAIT_CONFIG_UPDATED", talents)
	EVC.On("PLAYER_LEVEL_UP", talents)
	EVC.RequestRoster()
	C_Timer.After(3, EVC.RequestRoster)
	if C_Timer.NewTicker then
		C_Timer.NewTicker(120, function() EVC.RequestRoster() end)
	end
end

-- called once the guild roster has loaded (ranks are needed to check incoming changes)
function EVC.OnRosterReady()
	EVC.FixCharGuilds()
	EVC.UpdateMyChar()
	EVC.Prune()
	EVC.indexDirty = true
	if EVC.SyncReady then EVC.SyncReady() end
	EVC.Changed()
end
