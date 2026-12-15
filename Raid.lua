-- EverCalendar: raid night - one-click invites, automatic attendance, and "you were moved" notices.
local _, ns = ...
local EVC = ns.EVC

-- ---------- group helpers ----------
local function InGroupNames()
	local set = {}
	local n = GetNumGroupMembers and GetNumGroupMembers() or 0
	local raid = IsInRaid and IsInRaid()
	for i = 1, n do
		local unit = raid and ("raid" .. i) or (i == 1 and "player" or ("party" .. (i - 1)))
		local name, realm = UnitName(unit)
		local full = EVC.Full(name, realm)
		if full then set[EVC.Key(full)] = full end
	end
	set[EVC.Key(EVC.Me())] = EVC.Me()
	return set, n, raid
end
EVC.InGroupNames = InGroupNames

local function Invite(name)
	if C_PartyInfo and C_PartyInfo.InviteUnit then return pcall(C_PartyInfo.InviteUnit, name) end
	if InviteUnit then return pcall(InviteUnit, name) end
	return false
end

local function ConvertToRaidSafe()
	if C_PartyInfo and C_PartyInfo.ConvertToRaid then return pcall(C_PartyInfo.ConvertToRaid) end
	if ConvertToRaid then return pcall(ConvertToRaid) end
end

-- ---------- invites ----------
local inviting -- { names = {}, i = 1 }

-- which = "raid" (confirmed roster) or "bench"
-- invite one signup (right-click menu on a name)
function EVC.InviteOne(name)
	if not name then return end
	if EVC.demo then EVC.Print("demo: would invite " .. EVC.Display(name) .. ".") return end
	local inGroup, count, raid = InGroupNames()
	if inGroup[EVC.Key(name)] then EVC.Print(EVC.Display(name) .. " is already in your group.") return end
	-- a full party has to become a raid first
	if not raid and count >= 5 and UnitIsGroupLeader and UnitIsGroupLeader("player") then ConvertToRaidSafe() end
	local ok = Invite(name)
	EVC.Print((ok and "invited " or "couldn't invite ") .. EVC.Display(name) .. ".")
end

function EVC.InviteRoster(ev, which)
	if EVC.demo then
		local r = EVC.RosterFor(ev)
		local n = 0
		if which == "bench" then n = #r.bench else n = r.total end
		EVC.Print(string.format("demo: would invite %d %s for %s.", n, which == "bench" and "bench players" or "raiders", EVC.EvName(ev)))
		return
	end
	local r = EVC.RosterFor(ev)
	local inGroup = InGroupNames()
	local names = {}
	local skipped = 0
	local function add(p)
		if not p.ch then return end
		local who, how = EVC.OnlineAs(p.pl, p.ch)
		if how == "off" then skipped = skipped + 1 return end -- offline: an invite would just fail
		who = who or p.ch
		if not inGroup[EVC.Key(who)] and not inGroup[EVC.Key(p.ch)] then names[#names + 1] = who end
	end
	if which == "bench" then
		for _, p in ipairs(r.bench) do add(p) end
	else
		for _, R in ipairs(EVC.ROLES) do for _, p in ipairs(r.raid[R]) do add(p) end end
	end
	if skipped > 0 then EVC.Print(skipped .. " offline - not invited.") end
	if #names == 0 then EVC.Print("everyone online is already in your group.") return end
	inviting = { names = names, i = 1, wantRaid = true }
	EVC.Print(string.format("inviting %d %s...", #names, which == "bench" and "bench players" or "raiders"))
	local function step()
		if not inviting then return end
		local _, count, raid = InGroupNames()
		-- a party holds 5: turn it into a raid as soon as someone has joined
		if not raid then
			if count > 1 and UnitIsGroupLeader and UnitIsGroupLeader("player") then ConvertToRaidSafe() end
			-- a party only takes 4 invites: wait until someone joins and it becomes a raid
			if inviting.i > 4 then
				inviting.waited = (inviting.waited or 0) + 1
				if inviting.waited > 90 then
					EVC.Print("nobody accepted yet - press Invite again once someone joins.")
					inviting = nil
					return
				end
				C_Timer.After(1, step)
				return
			end
		end
		local name = inviting.names[inviting.i]
		if not name then inviting = nil return end
		Invite(name)
		inviting.i = inviting.i + 1
		C_Timer.After(0.4, step)
	end
	step()
end

-- ---------- attendance ----------
-- Recorded by the raid leader's addon (if they're an officer or the event's raid leader).
-- Present = in the raid for half the snapshots or half the boss pulls; late = first seen 15+ min after start.
local function ActiveEvent()
	local now = EVC.Now()
	for _, ev in ipairs(EVC.Events(now - 8 * 3600, now + 3600)) do
		if not ev.cancelled and now >= ev.start - 15 * 60 and now <= ev.finish then return ev end
	end
end

local function Recording(ev)
	if not (IsInRaid and IsInRaid()) then return false end
	if not (UnitIsGroupLeader and UnitIsGroupLeader("player")) then return false end
	return EVC.CanManage(ev)
end

function EVC.AttendanceSnapshot(boss)
	if EVC.demo then return end
	local ev = ActiveEvent()
	if not ev or not Recording(ev) then return end
	local w = EVC.db.attWork[ev.id] or { snaps = 0, bosses = 0, seen = {}, boss = {}, first = {}, names = {} }
	EVC.db.attWork[ev.id] = w
	local set = InGroupNames()
	local now = EVC.Now()
	if boss then w.bosses = w.bosses + 1 else w.snaps = w.snaps + 1 end
	for key, full in pairs(set) do
		w.names[key] = full
		if boss then w.boss[key] = (w.boss[key] or 0) + 1 else w.seen[key] = (w.seen[key] or 0) + 1 end
		if not w.first[key] then w.first[key] = now end
	end
	w.ev = ev.id
	w.last = now
	if not boss and w.snaps % 5 == 0 then EVC.SaveAttendance(ev, w) end
end

function EVC.ComputeAttendance(ev, w)
	local r = EVC.RosterFor(ev)
	local list, chars = {}, {}
	local function status(key)
		local seenPct = w.snaps > 0 and (w.seen[key] or 0) / w.snaps or 0
		local bossPct = w.bosses > 0 and (w.boss[key] or 0) / w.bosses or 0
		if seenPct >= 0.5 or (w.bosses > 0 and bossPct >= 0.5) then
			if (w.first[key] or 0) > ev.start + 15 * 60 then return "L" end
			return "P"
		end
		return nil
	end
	local done = {}
	for _, p in pairs(r.byPl) do
		local key = EVC.Key(p.ch)
		local st = status(key)
		if not st then st = (p.slot == "B") and "B" or "A" end
		list[p.pl] = st
		chars[p.pl] = p.ch
		done[key] = true
	end
	-- people who came without signing up
	for key, full in pairs(w.names) do
		if not done[key] then
			local st = status(key)
			if st then
				local pl = EVC.PlayerOf(full)
				list[pl] = st
				chars[pl] = full
			end
		end
	end
	return list, chars
end

function EVC.SaveAttendance(ev, w)
	local list, chars = EVC.ComputeAttendance(ev, w)
	local old = EVC.Attendance(ev.id)
	if old and type(old.list) == "table" then
		local same = true
		for k, v in pairs(list) do if old.list[k] ~= v then same = false end end
		for k in pairs(old.list) do if list[k] == nil then same = false end end
		if same then return end
	end
	EVC.Write("att", "att:" .. ev.id, { ev = ev.id, list = list, chars = chars, snaps = w.snaps, bosses = w.bosses })
end

local function FinishOld()
	local now = EVC.Now()
	for id, w in pairs(EVC.db.attWork) do
		local ev = EVC.EventById(id)
		if not ev then EVC.db.attWork[id] = nil
		elseif now > ev.finish then
			if w.snaps > 0 and EVC.Store() then pcall(EVC.SaveAttendance, ev, w) end
			EVC.db.attWork[id] = nil
		end
	end
end

-- ---------- "you were moved" notices ----------
function EVC.CheckMoves()
	if EVC.demo or not EVC.Store() or not EVC.rosterReady then return end
	local now = EVC.Now()
	local pid = EVC.MyPlayerId()
	for _, ev in ipairs(EVC.Events(now, now + 8 * EVC.DAY)) do
		local mine = EVC.MySignup(ev.id)
		if mine and mine.st == "A" and not ev.cancelled then
			local p = EVC.RosterFor(ev).byPl[pid]
			-- events without roles (most social events) have no raid/bench placement to report
			if p and ev.roles and (p.slot ~= "R" or p.role) then
				local cur = p.slot == "R" and ("R:" .. p.role) or "B"
				local was = EVC.db.seenRoles[ev.id]
				if was and was ~= cur and EVC.db.chatNotices ~= false then
					local where = p.slot == "R" and ("raiding as " .. (EVC.ROLE_NAME[p.role] or p.role)) or "on the bench"
					EVC.Print(string.format("you're now %s for %s %s (%s).", where, EVC.EvName(ev), EVC.FmtDay(ev.start) .. " " .. EVC.FmtTime(ev.start), EVC.Short(p.ch)))
				end
				EVC.db.seenRoles[ev.id] = cur
			end
		end
	end
	for id in pairs(EVC.db.seenRoles) do
		local dk = id:match(":(%d+)$")
		if dk and dk < EVC.DateKey(EVC.CivilFromDays(math.floor(now / 86400) - 14)) then EVC.db.seenRoles[id] = nil end
	end
end

-- characters in your party/raid right now (nil when you're not in a group), keyed by EVC.Key
function EVC.GroupSet()
	if EVC.demo then return EVC.demo.inGroup end
	if not GetNumGroupMembers or (GetNumGroupMembers() or 0) == 0 then return nil end
	return (InGroupNames())
end

function EVC.RaidInit()
	EVC.On("GROUP_ROSTER_UPDATE", function()
		if inviting and not (IsInRaid and IsInRaid()) and (GetNumGroupMembers() or 0) > 1 then ConvertToRaidSafe() end
		if EVC.Refresh then EVC.Refresh() end -- update the "in your group" checks
	end)
	if not EVC.ATTENDANCE then return end
	EVC.On("ENCOUNTER_START", function() EVC.AttendanceSnapshot(true) end)
	if C_Timer.NewTicker then
		C_Timer.NewTicker(60, function()
			if not EVC.db or not EVC.rosterReady then return end
			pcall(EVC.AttendanceSnapshot)
			pcall(FinishOld)
		end)
	end
end
