-- EverCalendar: /evc demo - a made-up guild with weekly raids, signups (flex roles, tentatives,
-- declines, game calendar signups), leader moves, a custom-slot night, a cancelled night and past attendance.
-- Nothing in demo mode is saved or sent to the guild.
local _, ns = ...
local EVC = ns.EVC

-- small seeded random generator so the demo looks the same every time
local function RNG(seed)
	local s = seed % 2147483647
	if s <= 0 then s = s + 2147483646 end
	return function(a, b)
		s = (s * 16807) % 2147483647
		local f = (s - 1) / 2147483646
		if a then return a + math.floor(f * (b - a + 1)) end
		return f
	end
end

local function Seed(str)
	local h = 7
	for i = 1, #str do h = (h * 31 + str:byte(i)) % 2147483647 end
	return h
end

-- name, class, roles (in preference order), rank
local MEMBERS = {
	{ "Brannoc-Ironvale", "WARRIOR", { "T", "D" }, 1 },
	{ "Kethra-Duskhollow", "PRIEST", { "H" }, 1 },
	{ "Thalor-Brightmere", "PALADIN", { "H", "T" }, 2 },
	{ "Morwen-Ashgrove", "DRUID", { "T", "D", "H" }, 3 },
	{ "Gristle-Copperjaw", "WARRIOR", { "D", "T" }, 3 },
	{ "Seliah-Moonfen", "DRUID", { "H", "D" }, 3 },
	{ "Varric-Stonebrook", "WARRIOR", { "D" }, 3 },
	{ "Elowen-Thistledown", "MAGE", { "D" }, 3 },
	{ "Dakkar-Emberfall", "WARLOCK", { "D" }, 3 },
	{ "Fennick-Gearloose", "ROGUE", { "D" }, 3 },
	{ "Ysolde-Frostweave", "MAGE", { "D" }, 3 },
	{ "Orrin-Blackmoor", "HUNTER", { "D" }, 3 },
	{ "Tamsin-Rivenwood", "PRIEST", { "H", "D" }, 3 },
	{ "Hadrik-Deepforge", "PALADIN", { "T", "H", "D" }, 2 },
	{ "Lunara-Silverbough", "DRUID", { "D", "H" }, 4 },
	{ "Corwin-Highcrest", "SHAMAN", { "H", "D" }, 3 },
	{ "Nyx-Shadowhallow", "ROGUE", { "D" }, 4 },
	{ "Pell-Quickfuse", "MAGE", { "D" }, 4 },
	{ "Ruusk-Grimtusk", "SHAMAN", { "D", "H" }, 3 },
	{ "Ivara-Dawnwhisper", "PRIEST", { "D", "H" }, 4 },
	{ "Bramm-Oakenshield", "WARRIOR", { "T" }, 3 },
	{ "Sable-Nightbloom", "WARLOCK", { "D" }, 4 },
	{ "Quill-Hollowpine", "HUNTER", { "D" }, 4 },
	{ "Maelis-Starfall", "PALADIN", { "H" }, 3 },
	{ "Torvin-Coldridge", "HUNTER", { "D" }, 4 },
	{ "Wrenna-Briarfield", "SHAMAN", { "H" }, 4 },
	{ "Ozric-Saltmarsh", "WARLOCK", { "D" }, 4 },
	{ "Juniper-Fairwind", "ROGUE", { "D" }, 4 },
	{ "Aldous-Greymantle", "PRIEST", { "H" }, 3 },
}
-- members 1-20 run the addon; the rest sign up on the game calendar
local ADDON_USERS = 20
local RANK_NAMES = { [0] = "Guild Master", [1] = "Officer", [2] = "Raid Leader", [3] = "Raider", [4] = "Member" }

local function Build()
	local now = (GetServerTime and GetServerTime()) or time()
	local d = {
		guild = "The EverGuard",
		store = { recs = {}, log = {}, maxMod = now, demo = true },
		roster = {},
		offset = EVC.RealmOffset(),
		myPid = "pme",
	}
	-- you: your real character (Guild Master, so every setting can be tried) plus a made-up alt
	local realMe = EVC.Me() or "You-Realm"
	local myClass = EVC.MyClass() or "WARRIOR"
	d.me = realMe
	local realm = realMe:match("%-(.+)$") or "Realm"
	local alt = "Elsbeth-" .. realm
	d.myChars = { { name = realMe, class = myClass, level = UnitLevel("player") or 60 }, { name = alt, class = "PRIEST", level = 60 } }
	EVC.demo = d -- so Now/Me/RealmOffset use demo values while building

	local recs = d.store.recs
	local function put(r, by, t)
		r.rev, r.mod, r.by = 1, t or now, by or realMe
		recs[r.id] = r
	end
	local r = RNG(Seed(realMe))

	d.roster[EVC.Key(realMe)] = { name = realMe, rank = 0, rankName = "Guild Master", class = myClass, level = 60, online = true }
	d.roster[EVC.Key(alt)] = { name = alt, rank = 4, rankName = "Member", class = "PRIEST", level = 60, online = false }
	put({ k = "set", id = "set", ranks = { [0] = true, [1] = true }, rl = { [2] = true } }, MEMBERS[1][1], now - 10 * 86400)
	put({ k = "pl", id = "pl:pme", chars = { [realMe] = myClass, [alt] = "PRIEST" } })
	local members = {}
	for i, m in ipairs(MEMBERS) do
		local name, class, roles, rank = m[1], m[2], m[3], m[4]
		d.roster[EVC.Key(name)] = { name = name, rank = rank, rankName = RANK_NAMES[rank], class = class, level = 60, online = r() < 0.55 }
		local pid = i <= ADDON_USERS and ("pd" .. i) or ("c:" .. EVC.Key(name))
		members[i] = { name = name, class = class, roles = roles, pid = pid, chat = i > ADDON_USERS }
		if i <= ADDON_USERS then put({ k = "pl", id = "pl:pd" .. i, chars = { [name] = class } }, name) end
	end
	d.members = members

	-- weekly raids, placed relative to now so the chat demo always has two raids in the next 24 hours
	local function slot(epoch)
		local rd = EVC.RealmDate(epoch)
		return rd.wday, rd.hour, rd.min >= 30 and 30 or 0
	end
	local today = EVC.RealmDate(now).wday
	local function wd(plus) return ((today - 1 + plus) % 7) + 1 end
	local w1, h1, m1 = slot(now + 3 * 3600)
	local w2, h2, m2 = slot(now + 5.5 * 3600)
	put({ k = "rule", id = "rdemo1", tpl = "tpl:BD", wd = w1, hr = h1, mi = m1, weeks = 4, on = true,
		note = "Summons start 15 min before. Bring flasks and food buffs.\nLoot: master looter, one main-spec item per night." })
	put({ k = "rule", id = "rdemo2", tpl = "tpl:BD", wd = w2, hr = h2, mi = m2, weeks = 4, on = true, leader = MEMBERS[3][1], len = 120 })
	put({ k = "rule", id = "rdemo3", note = "Learning night - watch the boss guide on the guild Discord first. Be patient!", tpl = "tpl:HS", wd = wd(3), hr = 20, mi = 0, weeks = 4, on = true, t = { T = 2, H = 6, D = 12 } })
	put({ k = "rule", id = "rdemo4", tpl = "tpl:ONY", wd = wd(5), hr = 19, mi = 0, weeks = 3, on = true })
	-- a one-time raid (not weekly) about a week and a half out
	do
		local r = EVC.RealmDate(now + 10 * 86400)
		put({ k = "rule", id = "rdemo5", tpl = "tpl:HS", date = EVC.DateKey(r.year, r.month, r.day), wd = r.wday, hr = 19, mi = 30, on = true })
	end
	-- other event types: a weekly dungeon night (splits into groups of 5), a PvP night, and a one-time social event
	put({ k = "rule", id = "rdemo6", tpl = "tpl:DN", wd = wd(1), hr = 19, mi = 0, weeks = 4, on = true, zone = "Scarlet Monastery",
		note = "Heroics and alt runs. We'll sort groups at the summoning stone." })
	put({ k = "rule", id = "rdemo7", tpl = "tpl:PVP", wd = wd(2), hr = 21, mi = 0, weeks = 3, on = true, leader = MEMBERS[4][1], zone = "Hillsbrad Foothills" })
	do
		local r = EVC.RealmDate(now + 6 * 86400)
		put({ k = "rule", id = "rdemo8", tpl = "tpl:GM", date = EVC.DateKey(r.year, r.month, r.day), wd = r.wday, hr = 20, mi = 0, on = true,
			zone = "Stormwind City", note = "Meet at the Pig and Whistle tavern in Old Town. Fishing contest after!" })
		local f = EVC.RealmDate(now + 9 * 86400)
		put({ k = "rule", id = "rdemo9", tpl = "tpl:FISH", date = EVC.DateKey(f.year, f.month, f.day), wd = f.wday, hr = 19, mi = 0, on = true,
			zone = "Stranglethorn Vale", note = "Booty Bay docks. Biggest fish wins a pet." })
		-- a busy day (same day as the fishing event): 5 events, so the Calendar shows two lines + "+3 more"
		local ds = EVC.DateKey(f.year, f.month, f.day)
		put({ k = "rule", id = "rdemo11", tpl = "tpl:EV", date = ds, wd = f.wday, hr = 13, mi = 0, on = true, title = "Guild Photo Day",
			zone = "Stormwind City", note = "Wear your best tabard. Group photo by the fountain." })
		put({ k = "rule", id = "rdemo12", tpl = "tpl:DN", date = ds, wd = f.wday, hr = 15, mi = 0, on = true, zone = "The Deadmines",
			note = "Alt run for the new members." })
		put({ k = "rule", id = "rdemo13", tpl = "tpl:WSG", date = ds, wd = f.wday, hr = 17, mi = 0, on = true })
		put({ k = "rule", id = "rdemo14", tpl = "tpl:GM", date = ds, wd = f.wday, hr = 22, mi = 0, on = true, title = "Officer Huddle",
			note = "Quick check-in after fishing." })
		local g = EVC.RealmDate(now + 12 * 86400)
		put({ k = "rule", id = "rdemo10", tpl = "tpl:RP", date = EVC.DateKey(g.year, g.month, g.day), wd = g.wday, hr = 21, mi = 0, on = true,
			zone = "Goldshire", note = "Lion's Pride Inn. In character from 9." })
	end
	-- an officer-edited preset, to show the edit marker
	put({ k = "tpl", id = "tpl:BD", name = "Barrow Deeps", code = "BD", size = 10, t = { T = 2, H = 2, D = 6 }, len = 180 }, MEMBERS[1][1], now - 5 * 86400)

	EVC.indexDirty = true
	local events = EVC.Events(now - EVC.WEEKS_BACK * EVC.WEEK, now + 5 * EVC.WEEK)
	local firstBD, firstHS, onyCount = nil, nil, 0
	for _, ev in ipairs(events) do
		local er = RNG(Seed(ev.id))
		local past = ev.finish < now
		local daysOut = (ev.start - now) / 86400
		local respond = past and 0.9 or math.max(0.25, 0.85 - daysOut * 0.03)
		local size = ev.size
		-- bigger raids pull in more people
		local acceptP = (size == 0 or size >= 40) and 0.75 or size >= 20 and 0.62 or 0.5
		for i, m in ipairs(members) do
			if er() < respond then
				local x = er()
				local st = x < acceptP and "A" or x < acceptP + 0.12 and "T" or "D"
				local signed = ev.start - math.floor((1 + er() * 6) * 86400)
				if signed > now then signed = now - er(60, 3600) end
				-- members without the addon sign up on the game calendar;
				-- a multi-role class signing up there has no role picked yet
				local cal = m.chat
				local noRole = cal and #EVC.ClassRoles(m.class) > 1
				put({ k = "su", id = "su:" .. ev.id .. ":" .. m.pid, ev = ev.id, pl = m.pid, ch = m.name, cl = m.class,
					roles = noRole and {} or EVC.Copy(m.roles), st = st, st0 = signed, at = st == "A" and signed or false,
					src = cal and "cal" or m.chat and "chat" or "addon", noRole = noRole or nil }, m.chat and realMe or m.name, signed)
			end
		end
		if not past and ev.tplId == "tpl:BD" and not firstBD then firstBD = ev end
		if not past and ev.tplId == "tpl:HS" and not firstHS then firstHS = ev end
		-- you: signed up for some raids, left open on the first one so you can try it
		if ev ~= firstBD and er() < 0.6 then
			local st = er() < 0.8 and "A" or "T"
			put({ k = "su", id = "su:" .. ev.id .. ":pme", ev = ev.id, pl = "pme", ch = realMe, cl = myClass,
				roles = EVC.Copy(EVC.ClassRoles(myClass)), st = st, st0 = ev.start - 3 * 86400, at = st == "A" and ev.start - 3 * 86400 or false, src = "addon" },
				realMe, ev.start - 3 * 86400)
		end
		-- attendance for past raids
		if past and EVC.ATTENDANCE then
			EVC.indexDirty = true
			local roster = EVC.RosterFor(ev)
			local list, chars = {}, {}
			for pl, p in pairs(roster.byPl) do
				local y = er()
				list[pl] = p.slot == "B" and "B" or (y < 0.82 and "P" or y < 0.92 and "L" or "A")
				chars[pl] = p.ch
			end
			put({ k = "att", id = "att:" .. ev.id, ev = ev.id, list = list, chars = chars, snaps = 150, bosses = 8 }, MEMBERS[1][1], ev.finish)
		end
		if not past and ev.tplId == "tpl:ONY" then
			onyCount = onyCount + 1
			if onyCount == 2 then put({ k = "ev", id = "ev:" .. ev.id, cancel = true }, MEMBERS[1][1], now - 86400) end
		end
	end
	-- leader moves on the first Barrow Deeps: someone benched, someone pulled in as tank
	local benchName, tankName
	if firstBD then
		EVC.indexDirty = true
		local ro = EVC.RosterFor(firstBD)
		local benchMe, tankMe
		for _, p in ipairs(ro.raid.D) do if not p.manual then benchMe = p break end end
		for _, p in ipairs(ro.bench) do if EVC.CanPlay(p.cl, "T") then tankMe = p break end end
		benchName = benchMe and benchMe.ch:match("^[^%-]+")
		tankName = tankMe and tankMe.ch:match("^[^%-]+")
		if benchMe then put({ k = "pin", id = "pin:" .. firstBD.id .. ":" .. benchMe.pl, ev = firstBD.id, pl = benchMe.pl, ch = benchMe.ch, slot = "B", role = false }, MEMBERS[1][1], now - 7200) end
		if tankMe then put({ k = "pin", id = "pin:" .. firstBD.id .. ":" .. tankMe.pl, ev = firstBD.id, pl = tankMe.pl, ch = tankMe.ch, slot = "R", role = "T" }, MEMBERS[1][1], now - 7000) end
	end
	-- two guests from a partner guild on the first Barrow Deeps (added by hand, 2026-12-09):
	-- a Mage (one role: takes a DPS slot or waits) and a Druid (several roles: benched for the leader to place)
	if firstBD then
		local gby = MEMBERS[1][1]
		local function guest(name, cl, roles, pin, ago, note)
			local pid = "g:" .. EVC.Key(name)
			put({ k = "su", id = "su:" .. firstBD.id .. ":" .. pid, ev = firstBD.id, pl = pid, ch = name, cl = cl, roles = roles,
				st = "A", st0 = now - ago, at = now - ago, src = "guest", guest = true, addedBy = gby, note = note }, gby, now - ago)
			if pin then put({ k = "pin", id = "pin:" .. firstBD.id .. ":" .. pid, ev = firstBD.id, pl = pid, ch = name, slot = "B", role = false }, gby, now - ago) end
			put({ k = "gst", id = "gst:" .. EVC.Key(name), name = name, cl = cl, pref = roles[1] or "?", note = note, last = now - ago }, gby, now - ago)
		end
		guest("Corvin-Ironvale", "MAGE", { "D" }, false, 5400, "from Iron Vigil")
		guest("Lysa-Ironvale", "DRUID", { "H", "T", "D" }, true, 5000, "from Iron Vigil")
		put({ k = "gst", id = "gst:" .. EVC.Key("Bram-Ironvale"), name = "Bram-Ironvale", cl = "WARRIOR", pref = "T", note = "pug", last = now - 8 * 86400 }, gby, now - 8 * 86400)
	end
	-- pretend you've started inviting for the first Barrow Deeps: most of its raid has joined your group
	d.inGroup = { [EVC.Key(realMe)] = true }
	if firstBD then
		EVC.indexDirty = true
		local ro = EVC.RosterFor(firstBD)
		local n = 0
		for _, R in ipairs(EVC.ROLES) do
			for _, p in ipairs(ro.raid[R]) do
				n = n + 1
				if n % 4 ~= 0 then d.inGroup[EVC.Key(p.ch)] = true end
			end
		end
	end
	-- a one-night slot change on the first Hyjal
	if firstHS then put({ k = "ev", id = "ev:" .. firstHS.id, t = { T = 3, H = 6, D = 11 },
		note = "Extra tank tonight - we're trying the double-tank strat on the last boss." }, MEMBERS[2][1], now - 3600) end

	local log = d.store.log
	local function L(ago, by, what) log[#log + 1] = { t = now - ago, by = by, what = what } end
	L(3600, MEMBERS[2][1], "changed role slots on HS")
	if tankName then L(7000, MEMBERS[1][1], "moved " .. tankName .. " to Tanks (BD)") end
	if benchName then L(7200, MEMBERS[1][1], "moved " .. benchName .. " to the bench (BD)") end
	L(86400, MEMBERS[1][1], "cancelled ONY")
	L(5 * 86400, MEMBERS[1][1], "edited raid preset Barrow Deeps")
	EVC.indexDirty = true
	return d
end

function EVC.ToggleDemo(noShow)
	if EVC.demo then
		EVC.demo = nil
		EVC.demoSeen = nil
		EVC.indexDirty = true
		EVC.rosterCache = {}
		EVC.Print("demo off - back to your guild's data.")
		if EVC.ReplayHeld then EVC.ReplayHeld() end
	else
		local ok, d = pcall(Build)
		if not ok then
			EVC.demo = nil
			EVC.Print("|cffff6060demo failed: " .. tostring(d) .. "|r")
			return
		end
		EVC.demo = d
		EVC.indexDirty = true
		EVC.rosterCache = {}
		EVC.Print("demo on: made-up guild, nothing is saved or sent. /evc demo again to exit.")
		if EVC.SeenDemoSeed then pcall(EVC.SeenDemoSeed) end
		if not noShow then EVC.Show() end
	end
	EVC.Changed()
end

