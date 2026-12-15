-- EverCalendar: game calendar hybrid. EverCalendar raids are published as guild sign-up events on
-- the game's own calendar (stored on Blizzard's servers), and the signups people make there are read
-- back into the roster. Roles, flex, bench, notes and leader moves stay in EverCalendar.
--
-- Game rules learned from /evc calprobe:
--   * reading events and signups works any time
--   * creating events, signing up and changing statuses only work straight from a click
--   * no way to store notes per signup, so roles can't live on Blizzard's side
local _, ns = ...
local EVC = ns.EVC

local gc = { events = {}, invites = {}, openId = nil, opening = nil, queue = {}, lastScan = 0 }
EVC.gc = gc

-- game status numbers (Enum.CalendarStatus on retail)
local S = { INVITED = 0, AVAILABLE = 1, DECLINED = 2, CONFIRMED = 3, OUT = 4, STANDBY = 5, SIGNEDUP = 6, NOTSIGNED = 7, TENTATIVE = 8 }
if Enum and Enum.CalendarStatus then
	for k, v in pairs({ AVAILABLE = "Available", DECLINED = "Declined", CONFIRMED = "Confirmed", OUT = "Out", STANDBY = "Standby",
		SIGNEDUP = "Signedup", NOTSIGNED = "NotSignedup", TENTATIVE = "Tentative" }) do
		if Enum.CalendarStatus[v] then S[k] = Enum.CalendarStatus[v] end
	end
end
EVC.GC_STATUS = S
-- game status -> EverCalendar status (nil = hasn't answered)
local MAP = { [S.AVAILABLE] = "A", [S.CONFIRMED] = "A", [S.STANDBY] = "A", [S.SIGNEDUP] = "A",
	[S.TENTATIVE] = "T", [S.DECLINED] = "D", [S.OUT] = "D" }

function EVC.GameAvailable()
	return C_Calendar and C_Calendar.GetDayEvent and C_Calendar.OpenEvent and not EVC.demo and EVC.Store() ~= nil
end

-- don't touch the calendar while the player has the game's calendar window open (we'd move it around)
local function BlizzardCalendarOpen()
	return CalendarFrame and CalendarFrame.IsShown and CalendarFrame:IsShown()
end

-- the title an EverCalendar event gets on the game calendar (31 letters at most). A custom name keeps the
-- preset's code on the end ("Deadmines Speed Run (DUN)"): older versions find the event by that code, so
-- they don't show it as missing or post a second copy (v0.7.0, Seth 2026-12-14). No custom name: as before.
function EVC.GameTitle(ev)
	local code = ev.code or "?"
	local custom = EVC.StripCode(ev.title, ev.code)
	if type(custom) == "string" and custom ~= "" then
		local suffix = " (" .. code .. ")"
		local room = EVC.GAME_TITLE_MAX - #suffix
		if room >= 4 then return (EVC.CutText(custom, room):gsub("%s+$", "")) .. suffix end
	end
	local t = (ev.name or "Raid") .. " (" .. code .. ")"
	if #t > EVC.GAME_TITLE_MAX then t = (ev.code or "Raid") .. " raid" end
	return t
end

local function GameDescription(ev)
	local d = (ev.note and (ev.note .. "\n\n") or "") .. "Sign up here or in the EverCalendar addon."
	d = d:gsub("|", "/")
	if #d > 250 then d = d:sub(1, 247) .. "..." end
	return d
end

-- ---------- scanning the calendar ----------
-- key for matching: realm date + start time
local function Key(y, m, d, h, mi) return string.format("%04d%02d%02d-%02d%02d", y, m, d, h or 0, mi or 0) end
local function EvKey(ev)
	local r = EVC.RealmDate(ev.start)
	return Key(r.year, r.month, r.day, r.hour, r.min)
end

-- the game can hand addons "secret" values (in combat, instances, or after taint): they can't be
-- compared or used as keys, so any secret field means "can't read the calendar right now"
local Secret = EVC.IsSecret
local function AnySecret(...)
	for i = 1, select("#", ...) do if Secret((select(i, ...))) then return true end end
	return false
end

-- The game reads "this month and next" counted from the month its calendar is set to, and that month is
-- shared with Blizzard's calendar window and every other addon. If it was left on another month (paged
-- in the game's window, or set by another addon), the scan read the wrong months and every posted event
-- looked "not on the game calendar" (Thilyl, 2026-12-12). So set it to the realm's current month first.
-- With the game's window open we leave the player's view alone: if it shows another month, skip the scan
-- and keep the last good one. Returns false = don't scan now.
local function PinMonth()
	if not (C_Calendar.GetMonthInfo and C_Calendar.SetAbsMonth) then return true end
	local ok, mi = pcall(C_Calendar.GetMonthInfo, 0)
	if not ok or type(mi) ~= "table" or Secret(mi.month) or Secret(mi.year) then return true end
	local now = EVC.RealmDate(EVC.Now())
	if mi.month == now.month and mi.year == now.year then
		gc.scanMonth = mi.month .. "/" .. mi.year
		return true
	end
	if BlizzardCalendarOpen() then return false end
	if not pcall(C_Calendar.SetAbsMonth, now.month, now.year) then return true end
	gc.monthFixed = (gc.monthFixed or 0) + 1
	gc.monthWas = tostring(mi.month) .. "/" .. tostring(mi.year)
	gc.scanMonth = now.month .. "/" .. now.year
	return true
end

function EVC.GameScan()
	if not EVC.GameAvailable() then return end
	if not PinMonth() then return end
	local list = {}
	for offset = 0, 1 do
		for day = 1, 31 do
			local okN, n = pcall(C_Calendar.GetNumDayEvents, offset, day)
			if okN and type(n) == "number" then
				for i = 1, n do
					local okE, e = pcall(C_Calendar.GetDayEvent, offset, day, i)
					if okE and type(e) == "table" and AnySecret(e.calendarType, e.title, e.startTime, e.inviteStatus) then
						gc.secret = GetTime()
						return -- keep the last good scan
					end
					local st = okE and type(e) == "table" and e.startTime
					if st and AnySecret(st.year, st.month, st.monthDay, st.hour, st.minute) then
						gc.secret = GetTime()
						return
					end
					if okE and type(e) == "table" and e.calendarType == "GUILD_EVENT" and type(st) == "table" then
						list[#list + 1] = { offset = offset, day = day, index = i, title = e.title or "",
							key = Key(st.year or 0, st.month or 0, st.monthDay or 0, st.hour, st.minute),
							myStatus = e.inviteStatus }
					end
				end
			end
		end
	end
	gc.events = list
	gc.lastScan = GetTime()
end

-- is game title t (lower case) this event's? Its current title, starting with the preset name, or holding
-- "(CODE)". Since v0.7.0 also the preset's earlier names / codes (an officer renamed the preset or changed
-- its code after events were posted: those events keep their old titles on the game calendar).
local function TitleIs(ev, t)
	if t == EVC.GameTitle(ev):lower() then return true end
	local function name(n) n = type(n) == "string" and n:lower() or "" return n ~= "" and t:sub(1, #n) == n end
	local function code(c) return type(c) == "string" and c ~= "" and t:find("(" .. c:lower() .. ")", 1, true) ~= nil end
	if name(ev.name) or code(ev.code) then return true end
	for _, n in ipairs(type(ev.wasNames) == "table" and ev.wasNames or {}) do if name(n) then return true end end
	for _, c in ipairs(type(ev.wasCodes) == "table" and ev.wasCodes or {}) do if code(c) then return true end end
	return false
end

-- the game calendar event for an EverCalendar raid night (same date + time, and its title, see TitleIs)
function EVC.GameFind(ev)
	local key = EvKey(ev)
	for _, g in ipairs(gc.events) do
		if g.key == key and TitleIs(ev, g.title:lower()) then return g end
	end
end

-- what we know about an event's game calendar side: nil (not published) or { signups = n, read = bool }
function EVC.GameInfo(ev)
	if not EVC.GameAvailable() then return nil end
	local g = EVC.GameFind(ev)
	if not g then return nil end
	local inv = gc.invites[ev.id]
	local n = 0
	if inv then for _, x in ipairs(inv.list) do if MAP[x.status] and x.mod ~= "CREATOR" then n = n + 1 end end end
	return { g = g, signups = n, read = inv ~= nil, canEdit = inv and inv.canEdit }
end

-- ---------- reading signups (open each event in turn, quietly) ----------
-- is the event the game has open really this raid night? (opening is slow, and the game can still be
-- showing the previous event's data for a moment)
local function OpenIs(evId)
	local ev = EVC.EventById(evId)
	if not ev then return false end
	local ok, info = pcall(C_Calendar.GetEventInfo)
	if not ok or type(info) ~= "table" then return true end -- can't tell; trust it
	if AnySecret(info.title, info.time, info.startTime) then return false end
	local t = info.time or info.startTime
	if type(t) == "table" and AnySecret(t.year, t.month, t.monthDay, t.hour, t.minute) then return false end
	if type(t) == "table" and t.year then
		if Key(t.year, t.month, t.monthDay, t.hour, t.minute) ~= EvKey(ev) then return false end
	end
	if type(info.title) == "string" and info.title ~= "" then
		if not TitleIs(ev, info.title:lower()) then return false end
	end
	return true
end

-- ---------- sharing game calendar signups between addon users (v0.6.3) ----------
-- Game calendar signups aren't saved or synced: each client reads them from the game event. When one
-- client can't find the game event (Thilyl, 2026-12-12: "not on the game calendar" while the guild saw
-- it), its roster missed everyone who signed up only there. Now addon users who can read the game event
-- share that list (who answered, class, answer, when), never saved, used only while your own game
-- calendar can't show the event. Traffic stays small:
--   Q (ask)    { "Q", { [evId] = fingerprint of the list I have, or 0 } }: sent while you look at an
--              event your game calendar can't find (once a minute), and every 15 min for the next 7 days'
--              events when your own scan looks broken (found nothing, or the game hid its data)
--   G (shared) { "G", evId, matchKey, readAt, fingerprint, { { name, class, "A"/"T"/"D", answeredAt }, ... } }
--              sent to answer a Q whose fingerprint differs, or when a list someone already shared changes.
--              Whoever answers first wins; others drop their copy when they hear the same list.
--              fingerprint -1 = the game event is gone.
-- Anyone in the guild can send one, so it only fills in names for display (marked as read from someone
-- else's game calendar); your own reading always wins.
local GONE, ASK_VIEW, ASK_BG, SHARE_GAP = -1, 60, 900, 30
local share = { known = {}, pending = {}, lastSent = {}, asked = {} }
gc.shared = {} -- [evId] = { key, t, by, list, fp }

local function Hash(s)
	local h = 0
	for i = 1, #s do h = (h * 31 + s:byte(i)) % 2147483647 end
	return h + 1 -- never 0 ("I have none") or -1 (gone)
end

local function SnapOf(inv)
	local list, keys = {}, {}
	for _, x in ipairs(inv and inv.list or {}) do
		local st = MAP[x.status]
		if st and x.mod ~= "CREATOR" and x.name then list[#list + 1] = { x.name, x.class or "", st, x.t or 0 } end
	end
	table.sort(list, function(a, b) return EVC.Key(a[1]) < EVC.Key(b[1]) end)
	for i, e in ipairs(list) do keys[i] = EVC.Key(e[1]) .. ":" .. e[3] end
	return list, Hash(table.concat(keys, ","))
end

-- a shared list that still fits this night (same date + time, not long over)
local function SharedFor(ev)
	local sh = gc.shared[ev.id]
	if not sh or sh.key ~= EvKey(ev) then return nil end
	if EVC.Now() > ev.start + 12 * 3600 then return nil end
	return sh
end
EVC.GameSharedFor = SharedFor

local function SendShare(evId)
	local p = share.pending[evId]
	share.pending[evId] = nil
	if not p or p.heard then return end
	local ev = EVC.EventById(evId)
	local g = ev and EVC.GameFind(ev)
	local inv = gc.invites[evId]
	if not (g and inv) then return end
	local list, fp = SnapOf(inv)
	if not p.force and share.known[evId] == fp then return end
	share.known[evId] = fp
	share.lastSent[evId] = GetTime()
	EVC.Send({ "G", evId, g.key, inv.at or EVC.Now(), fp, list })
	EVC.Debug("shared " .. #list .. " game calendar signups for " .. evId)
end

-- send my list for this night soon (at most one every 30 s from me); force = answering someone's ask
local function QueueShare(evId, force)
	local p = share.pending[evId]
	if p then p.force = p.force or force; return end
	p = { force = force }
	share.pending[evId] = p
	local wait = math.max(1, SHARE_GAP - (GetTime() - (share.lastSent[evId] or -1e9)))
	C_Timer.After(wait + math.random() * 3, function() if share.pending[evId] == p then SendShare(evId) end end)
end

-- after each full read of a game event: if someone shared this night's list before and mine is now
-- different (a new signup there), pass the change on; nobody asked = stay quiet
local function ShareRead(evId)
	local known = share.known[evId]
	if not known then return end
	local _, fp = SnapOf(gc.invites[evId])
	if fp ~= known then QueueShare(evId, false) end
end

-- ask for the lists of nights my game calendar can't show (gap = seconds between asks per night)
local function AskShared(list, gap)
	if EVC.demo or not EVC.GuildKey() then return end
	local now, nowT = GetTime(), EVC.Now()
	local req, n = {}, 0
	for _, ev in ipairs(list) do
		if n < 12 and not ev.cancelled and nowT < ev.start + 6 * 3600 and now - (share.asked[ev.id] or -1e9) >= gap then
			share.asked[ev.id] = now
			local sh = SharedFor(ev)
			req[ev.id] = sh and sh.fp or 0
			n = n + 1
		end
	end
	if n > 0 then EVC.Send({ "Q", req }) end
end

function EVC.GameOnAsk(msg, sender)
	local req = msg[2]
	if type(req) ~= "table" or not EVC.Member(sender) then return end
	local n = 0
	for evId, theirs in pairs(req) do
		n = n + 1
		if n > 12 then return end
		local ev = type(evId) == "string" and EVC.EventById(evId)
		local inv = ev and gc.invites[evId]
		if inv and EVC.GameFind(ev) then
			local _, fp = SnapOf(inv)
			if fp ~= theirs then QueueShare(evId, true) end
		end
	end
end

function EVC.GameOnShared(msg, sender)
	local evId, key, t, fp, list = msg[2], msg[3], msg[4], msg[5], msg[6]
	if type(evId) ~= "string" or type(key) ~= "string" or type(t) ~= "number" or type(fp) ~= "number" or type(list) ~= "table" then return end
	if not EVC.Member(sender) or t > EVC.Now() + 3600 then return end
	share.known[evId] = fp
	local p = share.pending[evId]
	if p and fp ~= GONE then
		local _, mine = SnapOf(gc.invites[evId])
		if mine == fp then p.heard = true end -- someone answered with the same list first
	end
	local old = gc.shared[evId]
	if old and old.t > t then return end
	if fp == GONE then
		if old and old.key == key then gc.shared[evId] = nil; EVC.Changed() end
		return
	end
	local clean = {}
	for i, e in ipairs(list) do
		if i > 80 then break end
		if type(e) == "table" and type(e[1]) == "string" and #e[1] < 64 and not e[1]:find("|", 1, true)
			and (e[3] == "A" or e[3] == "T" or e[3] == "D") then
			local cl = type(e[2]) == "string" and e[2]:match("^%u+$") or ""
			clean[#clean + 1] = { e[1], cl, e[3], type(e[4]) == "number" and e[4] or 0 }
		end
	end
	gc.shared[evId] = { key = key, t = t, by = EVC.Full(sender) or sender, list = clean, fp = fp }
	-- my own reading is newer and different: correct it
	local ev = EVC.EventById(evId)
	local inv = gc.invites[evId]
	if ev and inv and EVC.GameFind(ev) and (inv.at or 0) > t then
		local _, mine = SnapOf(inv)
		if mine ~= fp then QueueShare(evId, false) end
	end
	EVC.Changed()
end

-- what the event page shows when only someone else's game calendar has the event
function EVC.GameSharedInfo(ev)
	if not EVC.GameAvailable() or EVC.GameFind(ev) then return nil end
	local sh = SharedFor(ev)
	if not sh then return nil end
	return { by = sh.by, n = #sh.list, t = sh.t }
end

-- partial = right after opening, when the game may not have the whole list yet: only add or
-- update people then, never drop anyone; a full read a moment later settles removals
local function ReadOpenEvent(partial)
	local evId = gc.opening or gc.openId
	if not evId then return end
	if not OpenIs(evId) then return end
	local okC, n = pcall(C_Calendar.GetNumInvites)
	if not okC or Secret(n) or type(n) ~= "number" then return end
	-- a guild event always lists at least its creator: 0 means the list hasn't loaded yet, so keep
	-- what we had instead of making everyone vanish for a moment
	if n == 0 then return end
	local list = {}
	for i = 1, n do
		local okV, inv = pcall(C_Calendar.EventGetInvite, i)
		if okV and type(inv) == "table" and inv.name and not AnySecret(inv.name, inv.inviteStatus, inv.modStatus, inv.classFilename, inv.inviteIsMine) then
			local t
			local okT, rt = pcall(C_Calendar.EventGetInviteResponseTime, i)
			if okT and type(rt) == "table" and not AnySecret(rt.year, rt.month, rt.monthDay, rt.hour, rt.minute) and (rt.year or 0) > 2000 then
				t = EVC.RealmEpoch(rt.year, rt.month, rt.monthDay, rt.hour or 0, rt.minute or 0)
			end
			list[#list + 1] = { index = i, name = EVC.Full(inv.name), class = inv.classFilename, status = inv.inviteStatus,
				mine = inv.inviteIsMine, mod = inv.modStatus, t = t }
		end
	end
	local old = gc.invites[evId]
	-- The creator's own client often gets a list with only the creator for a while after opening (the
	-- rest loads later; seen 2026-11-21 and in Misty's v0.5.0 reports, 2026-12-06). If we already know
	-- other people, keep them unless 3 reads in a row (about a minute and a half) agree they're gone.
	local others = 0
	for _, x in ipairs(list) do if x.mod ~= "CREATOR" then others = others + 1 end end
	local oldOthers = 0
	for _, x in ipairs(old and old.list or {}) do if x.mod ~= "CREATOR" then oldOthers = oldOthers + 1 end end
	gc.creatorOnly = gc.creatorOnly or {}
	if others == 0 and oldOthers > 0 then
		gc.creatorOnly[evId] = (gc.creatorOnly[evId] or 0) + (partial and 0 or 1)
		if gc.creatorOnly[evId] < 3 then return end
	else
		gc.creatorOnly[evId] = nil
	end
	if partial and old then
		local have = {}
		for _, x in ipairs(list) do have[EVC.Key(x.name)] = true end
		for _, x in ipairs(old.list) do
			if not have[EVC.Key(x.name)] then
				local keep = EVC.Copy(x); keep.index = nil -- index unknown until the full read
				list[#list + 1] = keep
			end
		end
	end
	local okE, canEdit = pcall(C_Calendar.EventCanEdit)
	if okE and Secret(canEdit) then canEdit = false end
	gc.invites[evId] = { list = list, t = GetTime(), at = EVC.Now(), canEdit = okE and canEdit or false }
	EVC.Changed()
	if not partial then ShareRead(evId) end
end

-- open the game event for a raid night (no click needed); cb() runs once it's open
function EVC.GameOpen(ev, cb)
	if not EVC.GameAvailable() or BlizzardCalendarOpen() then return false end
	if gc.openId == ev.id and not gc.opening then
		if cb then cb() end
		return true
	end
	EVC.GameScan()
	local g = EVC.GameFind(ev)
	if not g then return false end
	gc.opening = ev.id
	gc.openCb = cb
	local ok = pcall(C_Calendar.OpenEvent, g.offset, g.day, g.index)
	if not ok then gc.opening = nil return false end
	-- in case the open event never arrives
	C_Timer.After(4, function() if gc.opening == ev.id then gc.opening = nil end end)
	return true
end

local function OnOpened()
	if not gc.opening then return end
	gc.openId = gc.opening
	ReadOpenEvent(true)
	gc.opening = nil
	local id = gc.openId
	C_Timer.After(2, function() if gc.openId == id and not gc.opening then ReadOpenEvent() end end)
	local cb = gc.openCb
	gc.openCb = nil
	if cb then pcall(cb) end
end

-- background: read every published raid in the next 2 weeks, one at a time
local function Pump()
	if not EVC.GameAvailable() or BlizzardCalendarOpen() or gc.opening then return end
	if InCombatLockdown and InCombatLockdown() then return end -- calendar data can come back secret in combat
	-- keep the raid you're looking at open, so Accept can sign you up on the game calendar
	local view = EVC.viewEvent
	local panel = EVC.panels and EVC.panels.detail
	if view and panel and panel:IsVisible() then
		-- can't find it on my game calendar: ask whether someone else's shows it (once a minute)
		if gc.openId ~= view.id and not EVC.GameOpen(view) and not gc.opening then AskShared({ view }, ASK_VIEW) end
		return
	end
	local ev = table.remove(gc.queue, 1)
	if ev then EVC.GameOpen(ev) end
end

function EVC.GameRefresh()
	if not EVC.GameAvailable() then return end
	if InCombatLockdown and InCombatLockdown() then return end
	pcall(C_Calendar.OpenCalendar)
	EVC.GameScan()
	gc.queue = {}
	local now = EVC.Now()
	local missing = {}
	for _, ev in ipairs(EVC.Events(now - 6 * 3600, now + 14 * EVC.DAY)) do
		if EVC.GameFind(ev) then
			gc.queue[#gc.queue + 1] = ev
		elseif ev.start < now + 7 * EVC.DAY then
			missing[#missing + 1] = ev
			-- I read this night's game event earlier and shared its list, and now a good scan doesn't find it:
			-- tell the others it's gone (deleted or moved by hand in the game's calendar)
			if gc.invites[ev.id] and share.known[ev.id] and share.known[ev.id] ~= GONE and #gc.events > 0
				and not (gc.secret and GetTime() - gc.secret < 60) then
				share.known[ev.id] = GONE
				gc.invites[ev.id] = nil
				EVC.Send({ "G", ev.id, EvKey(ev), EVC.Now(), GONE, {} })
			end
		end
	end
	-- my scan looks broken (found no guild events at all, or the game hid its data): ask the guild
	if #missing > 0 and (#gc.events == 0 or (gc.secret and GetTime() - gc.secret < 600)) then AskShared(missing, ASK_BG) end
	EVC.Changed()
end

-- ---------- signups from the game calendar, for the roster ----------
-- returns { pl = signup } of game-calendar answers, merged by Data.RosterFor
function EVC.GameSignups(ev)
	if EVC.demo then return nil end
	-- only while the game event exists: a deleted one's list can still be in memory this session
	local inv = EVC.GameFind(ev) and gc.invites[ev.id]
	if not inv then
		-- not on (or not read yet from) my game calendar: use the list another addon user's shows
		local sh = SharedFor(ev)
		if not sh then return nil end
		local out = {}
		for _, e in ipairs(sh.list) do
			out[#out + 1] = { ch = e[1], cl = e[2] ~= "" and e[2] or nil, st = e[3], t = e[4] > 0 and e[4] or nil, shared = sh.by }
		end
		return out
	end
	local out = {}
	for _, x in ipairs(inv.list) do
		local st = MAP[x.status]
		-- the officer who published an event is put on it automatically by the game; that isn't a signup
		if x.mod == "CREATOR" then st = nil end
		if st and x.name then out[#out + 1] = { ch = x.name, cl = x.class, st = st, t = x.t, game = x.status } end
	end
	return out
end

-- your own game calendar status on an event, if a leader set it: "C" Confirmed, "S" Standby, else ""
function EVC.GameMyStatus(ev)
	if EVC.demo or not EVC.GameAvailable() then return "" end
	local inv = gc.invites[ev.id]
	for _, x in ipairs(inv and inv.list or {}) do
		if x.mine then return x.status == S.CONFIRMED and "C" or x.status == S.STANDBY and "S" or "" end
	end
	return ""
end

-- ---------- writes (each must run straight from a click) ----------
-- after you Accept / Tentative / Decline in EverCalendar: same answer on the game calendar
function EVC.GameSignUp(ev, status)
	if not EVC.GameAvailable() then return false end
	if BlizzardCalendarOpen() then
		EVC.Print("saved in EverCalendar. Close the game's calendar window to update the game calendar too.")
		return false
	end
	if gc.openId ~= ev.id or gc.opening then
		EVC.Print("saved in EverCalendar. The game calendar was still loading - click again to update it there too.")
		EVC.GameOpen(ev)
		return false
	end
	-- the officer who created the event can't "sign up" to it; set their own status directly instead
	local inv = gc.invites[ev.id]
	local mine
	for _, x in ipairs(inv and inv.list or {}) do if x.mine then mine = x end end
	local ok
	if mine and mine.mod == "CREATOR" and mine.index then
		local want = status == "A" and S.CONFIRMED or status == "T" and S.TENTATIVE or S.DECLINED
		ok = pcall(C_Calendar.EventSetInviteStatus, mine.index, want)
	else
		local fn = status == "A" and C_Calendar.EventSignUp or status == "T" and C_Calendar.EventTentative or status == "D" and C_Calendar.EventDecline
		if not fn then return false end
		ok = pcall(fn)
	end
	-- read it back a moment later
	C_Timer.After(2.5, function() if gc.openId == ev.id then ReadOpenEvent() end end)
	return ok
end

-- raid nights in the next 2 weeks that aren't on the game calendar yet
function EVC.GameUnpublished()
	local list = {}
	if not EVC.GameAvailable() then return list end
	local now = EVC.Now()
	for _, ev in ipairs(EVC.Events(now, now + 14 * EVC.DAY)) do
		-- (someone else's game calendar shows it: posting would make a second copy)
		if not ev.cancelled and ev.start > now + 600 and not EVC.GameFind(ev) and not SharedFor(ev) then list[#list + 1] = ev end
	end
	return list
end

local function Create(ev)
	local r = EVC.RealmDate(ev.start)
	local calls = {
		{ "CreateGuildSignUpEvent" },
		{ "EventSetTitle", EVC.GameTitle(ev) },
		{ "EventSetDescription", GameDescription(ev) },
		{ "EventSetType", (Enum and Enum.CalendarEventType and Enum.CalendarEventType.Other) or 4 },
		{ "EventSetDate", r.month, r.day, r.year },
		{ "EventSetTime", r.hour, r.min },
		{ "AddEvent" },
	}
	for _, c in ipairs(calls) do
		local fn = C_Calendar[c[1]]
		if not fn then return false, "missing " .. c[1] end
		local ok, err = pcall(fn, select(2, unpack(c)))
		if not ok then return false, c[1] .. ": " .. tostring(err) end
	end
	return true
end

-- create one event on the game calendar (straight from a click) and check 3 s later that it's there
local function PublishOne(ev, fromList)
	pcall(C_Calendar.CloseEvent)
	gc.openId = nil
	local ok, err = Create(ev)
	if not ok then EVC.Print("|cffff6060couldn't publish: " .. tostring(err) .. "|r") return end
	gc.publishing = ev.id
	EVC.Changed()
	C_Timer.After(3, function()
		gc.publishing = nil
		EVC.GameScan()
		if EVC.GameFind(ev) then
			local more = ""
			if fromList then
				local left = #EVC.GameUnpublished()
				more = left > 0 and string.format(" %d more to go - click Publish again.", left) or " All raids for the next 2 weeks are on it."
			end
			EVC.Print(string.format("published %s %s to the game calendar.%s", EVC.EvName(ev), EVC.FmtDay(ev.start), more))
		else
			EVC.Print("|cffff6060it didn't appear on the game calendar.|r Check that your rank may create guild events (guild settings).")
		end
		EVC.GameRefresh()
	end)
end

-- officer click: publish the next unpublished raid night (the game takes one new event per click)
function EVC.GamePublish()
	if not EVC.GameAvailable() then EVC.Print("the game calendar isn't available.") return end
	if not EVC.CanRunNights() then EVC.Print("only officers and Raid Leaders can publish events to the game calendar.") return end
	EVC.GameScan()
	local list = EVC.GameUnpublished()
	if #list == 0 then EVC.Print("every raid in the next 2 weeks is already on the game calendar.") return end
	PublishOne(list[1], true)
end

-- can this event be posted from its own page? The scan reads this month and next on the game
-- calendar, so later events can't be checked yet. Returns true, or false + the reason.
function EVC.GameCanPost(ev)
	if ev.cancelled then return false, "This night is cancelled." end
	if ev.start <= EVC.Now() + 600 then return false, "It starts too soon (or has passed)." end
	local now, r = EVC.RealmDate(EVC.Now()), EVC.RealmDate(ev.start)
	local months = (r.year - now.year) * 12 + (r.month - now.month)
	if months > 1 then return false, "It can be posted from the 1st of the month before it (the game calendar is read this month and next)." end
	if not EVC.CanRunNights() then return false, "Only officers and Raid Leaders can post events to the game calendar." end
	local sh = SharedFor(ev)
	if sh then
		return false, EVC.Display(sh.by) .. "'s game calendar already shows this event, but yours doesn't. Open and close the game's calendar window, wait a moment and look again (/evc calstatus shows what yours reads). Posting now would make a second copy."
	end
	return true
end

-- event page click (Post to Calendar): put just this event on the game calendar
function EVC.GamePostEvent(ev)
	if not EVC.GameAvailable() then EVC.Print("the game calendar isn't available.") return end
	if BlizzardCalendarOpen() then EVC.Print("close the game's calendar window first, then click Post to Calendar again.") return end
	local ok, why = EVC.GameCanPost(ev)
	if not ok then EVC.Print(why) return end
	EVC.GameScan()
	if EVC.GameFind(ev) then EVC.Print("it's already on the game calendar.") EVC.Changed() return end
	PublishOne(ev, false)
end

-- the event page button's state:
--   "unposted"  not on the game calendar yet (button: Post to Calendar)
--   "loading"   on it, but its signups haven't been read yet
--   "update"    some Confirmed / Standby statuses don't match the raid / bench yet (button: Update Roster)
--   "posted"    they match (button: Roster Posted)
-- info = { pending = statuses to change, missing = roster names not on the game event who signed up in
-- EverCalendar (they get a prompt there), missingGame = ones who signed up on an earlier game event that
-- was deleted (cancel / move); they need to sign up on the game calendar again }
-- People who answered Tentative / Declined on the game calendar are left alone, as GamePostRoster does.
function EVC.GameRosterState(ev)
	if not EVC.GameAvailable() then return nil end
	local info = { pending = 0, missing = {}, missingGame = {} }
	if not EVC.GameFind(ev) then return "unposted", info end
	local inv = gc.invites[ev.id]
	if not inv then return "loading", info end
	-- custom name not on the game event yet (v0.7.0): Update Roster renames it, if this client can edit it
	local ren = EVC.GameRenameInfo(ev)
	if ren then
		if inv.canEdit then info.rename = ren else info.renameStuck = ren end
	end
	local byName = {}
	for _, x in ipairs(inv.list) do byName[EVC.Key(x.name)] = x end
	local r = EVC.RosterFor(ev)
	local function check(p, want)
		if EVC.IsGuest(p) then return end -- guests can't be on a guild event
		local x = p.ch and byName[EVC.Key(p.ch)]
		if not x then
			local t = (p.src == "cal") and info.missingGame or info.missing
			t[#t + 1] = p.ch or "?"
			return
		end
		if MAP[x.status] ~= "A" then return end
		if x.status ~= want then info.pending = info.pending + 1 end
	end
	for _, R in ipairs(EVC.ROLES) do for _, p in ipairs(r.raid[R] or {}) do check(p, S.CONFIRMED) end end
	for _, p in ipairs(r.bench or {}) do check(p, S.STANDBY) end
	return (info.pending > 0 or info.rename) and "update" or "posted", info
end

-- your own EverCalendar answer vs the game event, for the character you're logged in on (only that
-- character can sign up there): "missing" (not on the game event, e.g. you signed up before it was
-- posted), "differs" (a different answer there), or nil (fine / nothing to do)
function EVC.GameMySync(ev)
	if not EVC.GameAvailable() or ev.cancelled or ev.start <= EVC.Now() then return nil end
	local mine = EVC.MySignup(ev.id)
	if not (mine and mine.st and mine.ch) or EVC.Key(mine.ch) ~= EVC.Key(EVC.Me()) then return nil end
	if not EVC.GameFind(ev) then return nil end
	local inv = gc.invites[ev.id]
	if not inv then return nil end
	for _, x in ipairs(inv.list) do
		if x.mine then
			local st = MAP[x.status]
			if not st then return "missing" end
			if st ~= mine.st then return "differs" end
			return nil
		end
	end
	return "missing"
end

-- raid leader click: Confirmed for everyone placed in the raid, Standby for the bench
function EVC.GamePostRoster(ev)
	if not EVC.GameAvailable() then return end
	if BlizzardCalendarOpen() then
		EVC.Print("close the game's calendar window first, then click Post to Calendar again.")
		return
	end
	if gc.openId ~= ev.id or gc.opening then
		EVC.Print("still loading this raid from the game calendar - try again in a moment.")
		EVC.GameOpen(ev)
		return
	end
	local inv = gc.invites[ev.id]
	if not inv then return end
	local okE, canEdit = pcall(C_Calendar.EventCanEdit)
	if okE and not Secret(canEdit) then inv.canEdit = canEdit and true or false end
	if not inv.canEdit then EVC.Print("the game says you can't edit this calendar event (needs guild calendar permission, or being its creator or a moderator).") return end
	-- the custom name first, on its own click (one change per click is the safe pattern with the game calendar)
	local ren = EVC.GameRenameInfo(ev)
	if ren then
		if EVC.GameRename(ev, ren.to) then
			EVC.Print("renaming \"" .. ren.from .. "\" to \"" .. ren.to .. "\" on the game calendar... click Update Roster again afterwards if the roster still needs updating.")
		else
			EVC.Print("couldn't rename it on the game calendar. " .. EVC.GameRenameWhy(ev) .. " It stays linked under \"" .. ren.from .. "\".")
		end
		return
	end
	local r = EVC.RosterFor(ev)
	local byName = {}
	for _, x in ipairs(inv.list) do byName[EVC.Key(x.name)] = x end
	local set, missing, errs = 0, 0, 0
	local function apply(p, want)
		if EVC.IsGuest(p) then return end
		local x = p.ch and byName[EVC.Key(p.ch)]
		if not x then missing = missing + 1 return end
		if not x.index then return end
		if MAP[x.status] ~= "A" or x.status == want then return end -- leave tentative / declined alone
		local ok = pcall(C_Calendar.EventSetInviteStatus, x.index, want)
		if ok then set = set + 1 else errs = errs + 1 end
	end
	for _, R in ipairs(EVC.ROLES) do for _, p in ipairs(r.raid[R]) do apply(p, S.CONFIRMED) end end
	for _, p in ipairs(r.bench) do apply(p, S.STANDBY) end
	EVC.Print(string.format("updating %d game calendar signup%s (raid = Confirmed, bench = Standby)%s...", set, set == 1 and "" or "s",
		missing > 0 and string.format("; %d signed up only in EverCalendar, so they're not on the game event", missing) or ""))
	C_Timer.After(3, function()
		if gc.openId ~= ev.id then return end
		ReadOpenEvent()
		local inv2 = gc.invites[ev.id]
		local okCount = 0
		local now = {}
		for _, x in ipairs(inv2 and inv2.list or {}) do now[EVC.Key(x.name)] = x.status end
		for _, R in ipairs(EVC.ROLES) do for _, p in ipairs(r.raid[R]) do if now[EVC.Key(p.ch or "")] == S.CONFIRMED then okCount = okCount + 1 end end end
		for _, p in ipairs(r.bench) do if now[EVC.Key(p.ch or "")] == S.STANDBY then okCount = okCount + 1 end end
		EVC.Print(string.format("game calendar now shows %d of them correctly.%s", okCount,
			(set > 1 and okCount <= 1) and " The game may only take one change per click - click again to continue." or ""))
	end)
end

-- before a game event is deleted (cancel / move): copy the signups that exist only on the game calendar
-- into EverCalendar (marked "from the game calendar", original answer time kept), so a restored or moved
-- night keeps those people in its roster. The new game event can't get them back: they sign up there again.
local function KeepGameSignups(ev)
	local game = EVC.GameSignups(ev)
	if not game or #game == 0 then return 0 end
	local have = {}
	for pl in pairs(EVC.Signups(ev.id)) do have[pl] = true end
	local n = 0
	for _, s in ipairs(game) do
		local pl = EVC.PlayerOf(s.ch)
		if pl and not have[pl] then
			local roles = EVC.SuggestRoles(s.ch, s.cl) or {}
			if EVC.SignUp(ev, s.st, s.ch, s.cl, roles, "cal", pl, s.t) then n = n + 1 end
			have[pl] = true
		end
	end
	return n
end

-- can this client remove the game event, and who created it? Removing is not the same as editing:
-- the Guild Master can remove someone else's guild event but not edit it (Misty, 2026-12-06).
-- canRemove: true / false from the game's own check, nil if unknown (then the removal is just tried).
function EVC.GameEditInfo(ev)
	local creator
	local inv = gc.invites[ev.id]
	for _, x in ipairs(inv and inv.list or {}) do if x.mod == "CREATOR" then creator = x.name end end
	local canRemove
	local g = EVC.GameFind(ev)
	if g and C_Calendar.ContextMenuEventCanRemove then
		local ok, v = pcall(C_Calendar.ContextMenuEventCanRemove, g.offset, g.day, g.index)
		if ok and type(v) == "boolean" and not Secret(v) then canRemove = v end
	end
	return canRemove, creator
end

-- ---------- moving a game event in place (v0.5.2) ----------
-- The game lets whoever can edit an event (its creator) change its date / time and save it, and
-- everyone signed up there stays signed up. Only the open event can be changed, so this works when
-- the game has this night open (it does while you're on its page) and you have edit rights.
-- Untested on Forever until Misty's test (2026-12-06); if the game doesn't take it, the old event
-- stays at the old time and we say so.
function EVC.GameCanMove(ev)
	if not EVC.GameAvailable() or BlizzardCalendarOpen() then return false end
	if not (C_Calendar.UpdateEvent and C_Calendar.EventSetDate and C_Calendar.EventSetTime) then return false end
	if gc.openId ~= ev.id or gc.opening or gc.refreshing or gc.moving then return false end
	if not OpenIs(ev.id) then return false end
	local ok, canEdit = pcall(C_Calendar.EventCanEdit)
	if not ok or Secret(canEdit) then return false end
	return canEdit == true
end

-- officer click: move this night's game event to newStart. Returns true if the change was sent (the
-- caller then skips removing it), false if this client can't move it (the caller falls back).
-- newTitle (v0.7.0, optional): rename it in the same change (the name was edited on the same Save).
function EVC.GameMove(ev, newStart, newTitle)
	if not EVC.GameCanMove(ev) then return false end
	if newTitle and not C_Calendar.EventSetTitle then newTitle = nil end
	local r = EVC.RealmDate(newStart)
	local okD = pcall(C_Calendar.EventSetDate, r.month, r.day, r.year)
	local okT = okD and pcall(C_Calendar.EventSetTime, r.hour, r.min)
	if okT and newTitle then okT = pcall(C_Calendar.EventSetTitle, newTitle) end
	local okU = okT and pcall(C_Calendar.UpdateEvent)
	if not okU then
		-- drop the half-made change so it can't be saved by something else later
		pcall(C_Calendar.CloseEvent)
		gc.openId = nil
		return false
	end
	local want = { name = ev.name, code = ev.code, start = newStart, title = ev.title, wasNames = ev.wasNames, wasCodes = ev.wasCodes }
	local oldTitle = (EVC.GameFind(ev) or {}).title or EVC.GameTitle(ev)
	gc.moving = ev.id
	C_Timer.After(3, function()
		gc.moving = nil
		EVC.GameScan()
		local found = EVC.GameFind(want)
		if found then
			EVC.Print("moved it on the game calendar too. Everyone signed up there stays signed up.")
			if newTitle and found.title ~= newTitle then
				EVC.Print("|cffff9933the game calendar kept the old name|r \"" .. found.title .. "\". It stays linked; click Update Roster on the event page to try the new name again.")
			end
		else
			EVC.Print("|cffff6060the game calendar didn't take the new time.|r \"" .. oldTitle .. "\" may still be at the old time: delete it in the game calendar, then click Post to Calendar.")
		end
		-- reopen it fresh so its signups are read at the new time
		if gc.openId == ev.id then pcall(C_Calendar.CloseEvent); gc.openId = nil end
		EVC.GameRefresh()
	end)
	return true
end

-- officer click (Edit Event Save / Use Weekly Time and Place): the night moved, so make its game event
-- follow. In place if this client can edit it; else remove it (Guild Master / creator) so it can be
-- posted again; else keep its signups and say who can fix it.
function EVC.GameFollowMove(ev, newStart, newTitle)
	if EVC.GameMove(ev, newStart, newTitle) then return "moved" end
	local canRemove, creator = EVC.GameEditInfo(ev)
	if canRemove == false then
		local kept = KeepGameSignups(ev)
		EVC.Print("moved here. " .. (creator and EVC.Short(creator) or "Someone else") .. " put it on the game calendar, so only they can move it there (open it in the game calendar and change the time), or the Guild Master can remove it so you can post it again." .. (kept > 0 and string.format(" %d game calendar signup%s kept in EverCalendar.", kept, kept == 1 and "" or "s") or ""))
		return "stuck"
	end
	EVC.GameDelete(ev)
	EVC.Print("moved - post it to the game calendar again with Post to Calendar. Anyone who signed up only on the game calendar stays in the roster, but needs to sign up there again.")
	return "removed"
end

-- copy game-only signups into EverCalendar without touching the game event (for officers who can't
-- remove it themselves)
function EVC.GameKeepSignups(ev) return KeepGameSignups(ev) end

-- ---------- renaming a game event (v0.7.0) ----------
-- Custom names go on the game calendar as "<name> (<CODE>)". A posted event keeps its old title until
-- someone who can edit it there (its creator) saves the new one: from Edit Event's Save, the event form's
-- Save, or Update Roster on the event page. The code stays on both titles, so the two stay linked.

-- the posted game event's title, and the one EverCalendar would post now, when they differ and the night
-- has a custom name. Nights with only the preset name are left alone, so titles changed by hand in the
-- game calendar aren't turned back. Returns nil when there's nothing to rename.
function EVC.GameRenameInfo(ev)
	if not ev.title or ev.cancelled then return nil end
	local g = EVC.GameFind(ev)
	if not g or AnySecret(g.title) then return nil end
	local want = EVC.GameTitle(ev)
	if g.title == want then return nil end
	return { from = g.title, to = want }
end

-- officer click: give the open game event a new title. Returns true if the change was sent, false if
-- this client can't edit it (only the creator can; the caller says who to ask).
function EVC.GameRename(ev, newTitle)
	if not C_Calendar.EventSetTitle or not EVC.GameCanMove(ev) then return false end
	local okT = pcall(C_Calendar.EventSetTitle, newTitle)
	local okU = okT and pcall(C_Calendar.UpdateEvent)
	if not okU then
		pcall(C_Calendar.CloseEvent)
		gc.openId = nil
		return false
	end
	gc.moving = ev.id
	C_Timer.After(3, function()
		gc.moving = nil
		EVC.GameScan()
		local g = EVC.GameFind(ev)
		if g and g.title == newTitle then
			EVC.Print("renamed it on the game calendar too: \"" .. newTitle .. "\".")
		else
			EVC.Print("|cffff6060the game calendar didn't take the new name.|r It stays linked under its old name" .. (g and (" \"" .. g.title .. "\"") or "") .. "; click Update Roster on the event page to try again.")
		end
		if gc.openId == ev.id then pcall(C_Calendar.CloseEvent); gc.openId = nil end
		EVC.GameRefresh()
		EVC.Changed()
	end)
	return true
end

-- why this client can't rename the game event right now, as a chat sentence: the game's calendar window
-- is open, the event is still loading, or someone else posted it (only they can). Seth's test 2026-12-14:
-- the window was open and the message blamed "Indobarb" (his own character).
function EVC.GameRenameWhy(ev)
	if BlizzardCalendarOpen() then return "Close the game's calendar window, then click Update Roster on the event page to rename it." end
	local _, creator = EVC.GameEditInfo(ev)
	if creator and EVC.Key(creator) ~= EVC.Key(EVC.Me()) then
		return EVC.Short(creator) .. " put it there, so only they can rename it (Update Roster on the event page)."
	end
	if creator then return "Couldn't rename it right now: open the event page and click Update Roster." end
	return "Whoever posted it can rename it with Update Roster on the event page."
end

-- officer click after the name changed (Edit Event / event form Save): rename the game event if this
-- client can, else say why. Nothing to do when it isn't posted or already has that title.
function EVC.GameFollowRename(ev, newTitle)
	local g = EVC.GameFind(ev)
	if not g or g.title == newTitle then return nil end
	if EVC.GameRename(ev, newTitle) then return "renamed" end
	EVC.Print(EVC.FmtDay(ev.start) .. ": the game calendar still shows \"" .. g.title .. "\". " .. EVC.GameRenameWhy(ev) .. " It stays linked either way.")
	return "stuck"
end

-- officer click when cancelling a raid (or moving / deleting it): try to delete its game calendar event.
-- drop = true for Delete Event (the night is going away, nothing to keep)
function EVC.GameDelete(ev, drop)
	if not EVC.GameAvailable() then return end
	EVC.GameScan()
	local g = EVC.GameFind(ev)
	if not g then return end
	local kept = (not drop) and KeepGameSignups(ev) or 0
	local sel = C_Calendar.ContextMenuSelectEvent
	local rem = C_Calendar.ContextMenuEventRemove
	if not (sel and rem) then
		EVC.Print("please delete \"" .. g.title .. "\" in the game calendar too.")
		return
	end
	pcall(sel, g.offset, g.day, g.index)
	local ok, err = pcall(rem)
	C_Timer.After(3, function()
		EVC.GameScan()
		if EVC.GameFind(ev) then
			EVC.Print("couldn't remove it from the game calendar" .. (ok and "" or (": " .. tostring(err))) .. " - please delete \"" .. g.title .. "\" there by hand.")
		else
			-- forget the deleted event's signup list (it stays in memory otherwise until a reload)
			gc.invites[ev.id] = nil
			if gc.openId == ev.id then gc.openId = nil end
			EVC.Print("removed it from the game calendar too." .. (kept > 0 and string.format(" %d game calendar signup%s kept in EverCalendar.", kept, kept == 1 and "" or "s") or ""))
		end
		EVC.Changed()
	end)
end

-- ---------- startup ----------
function EVC.GameInit()
	if not C_Calendar then return end
	local f = CreateFrame("Frame")
	for _, e in ipairs({ "CALENDAR_OPEN_EVENT", "CALENDAR_UPDATE_EVENT_LIST", "CALENDAR_UPDATE_INVITE_LIST", "CALENDAR_CLOSE_EVENT" }) do
		pcall(f.RegisterEvent, f, e)
	end
	f:SetScript("OnEvent", function(_, event)
		if EVC.demo then return end
		if event == "CALENDAR_OPEN_EVENT" then
			if gc.opening then
				OnOpened()
			elseif gc.refreshing then
				-- we reopened the same raid to fetch its latest signups; it stays usable throughout
				gc.refreshing = nil
				ReadOpenEvent(true)
				local id = gc.openId
				C_Timer.After(2, function() if gc.openId == id and not gc.opening then ReadOpenEvent() end end)
			else
				gc.openId = nil -- the player opened something in the game's calendar window
			end
		elseif event == "CALENDAR_UPDATE_INVITE_LIST" then
			if gc.openId and not gc.opening then ReadOpenEvent() end
		elseif event == "CALENDAR_CLOSE_EVENT" then
			gc.openId = nil
		elseif event == "CALENDAR_UPDATE_EVENT_LIST" then
			if GetTime() - gc.lastScan > 2 then EVC.GameScan(); EVC.Changed() end
		end
	end)
	C_Timer.After(15, function() if EVC.rosterReady then EVC.GameRefresh() end end)
	if C_Timer.NewTicker then
		C_Timer.NewTicker(1.5, Pump)
		C_Timer.NewTicker(300, function() if EVC.rosterReady then EVC.GameRefresh() end end)
		-- while the EverCalendar window is open, re-read the game calendar every 30 s so new signups
		-- made there show up without closing and reopening the window
		C_Timer.NewTicker(30, function()
			if not (EVC.rosterReady and EverCalendarFrame and EverCalendarFrame:IsShown()) then return end
			if gc.opening or gc.publishing or gc.moving then return end
			EVC.GameRefresh()
			-- refetch the raid you're viewing in place, so its buttons keep working meanwhile
			local view = EVC.viewEvent
			if gc.openId and view and gc.openId == view.id and not BlizzardCalendarOpen() then
				local g = EVC.GameFind(view)
				if g then
					gc.refreshing = view.id
					pcall(C_Calendar.OpenEvent, g.offset, g.day, g.index)
					C_Timer.After(4, function() gc.refreshing = nil end)
				end
			end
		end)
	end
end

-- /evc calstatus: what the addon knows about the raid you're viewing on the game calendar
function EVC.GameStatusReport()
	local ev = EVC.viewEvent
	if not ev then EVC.Print("open a raid in EverCalendar first.") return end
	EVC.GameScan()
	local g = EVC.GameFind(ev)
	EVC.Print(string.format("%s %s: on game calendar: %s, open now: %s, opening: %s", EVC.EvName(ev), EVC.FmtDay(ev.start),
		g and ("yes (\"" .. g.title .. "\" " .. g.key .. ")") or ("no, looking for " .. EvKey(ev)), tostring(gc.openId == ev.id), tostring(gc.opening)))
	-- what the scan itself read (v0.6.3)
	local titles = {}
	for i, e in ipairs(gc.events) do if i <= 6 then titles[#titles + 1] = e.title .. " " .. e.key end end
	EVC.Print(string.format("scan: month %s + next, %d guild events%s, %ds ago%s%s", tostring(gc.scanMonth or "?"), #gc.events,
		#titles > 0 and (" (" .. table.concat(titles, ", ") .. (#gc.events > 6 and ", ..." or "") .. ")") or "",
		math.floor(GetTime() - (gc.lastScan or 0)),
		gc.monthFixed and string.format("; the calendar was set to %s, put back on this month %d time%s", gc.monthWas or "?", gc.monthFixed, gc.monthFixed == 1 and "" or "s") or "",
		gc.secret and string.format("; the game hid calendar data %ds ago", math.floor(GetTime() - gc.secret)) or ""))
	local sh = SharedFor(ev)
	if sh then
		EVC.Print(string.format("shared list from %s (read %d min ago): %d answered there%s", EVC.Display(sh.by), math.floor((EVC.Now() - sh.t) / 60), #sh.list,
			g and " (not used: your own game calendar has it)" or ""))
	end
	EVC.Print("can move it in place now: " .. tostring(EVC.GameCanMove(ev)) .. (C_Calendar.UpdateEvent and "" or " (no UpdateEvent)"))
	local inv = gc.invites[ev.id]
	if inv then
		local t = {}
		for _, x in ipairs(inv.list) do t[#t + 1] = EVC.Short(x.name) .. "=" .. tostring(x.status) .. (x.mod and x.mod ~= "" and ("/" .. x.mod) or "") .. (x.mine and "*" or "") end
		EVC.Print(string.format("read %ds ago, can edit: %s, signups: %s", math.floor(GetTime() - inv.t), tostring(inv.canEdit), table.concat(t, ", ")))
	else
		EVC.Print("signups not read yet.")
	end
	if gc.openId then
		local ok, info = pcall(C_Calendar.GetEventInfo)
		if ok and type(info) == "table" then
			local tm = info.time or info.startTime or {}
			EVC.Print(string.format("game has open: \"%s\" %s/%s %s:%s, matches: %s", tostring(info.title), tostring(tm.month), tostring(tm.monthDay),
				tostring(tm.hour), tostring(tm.minute), tostring(OpenIs(gc.openId))))
		end
		local okE, ce = pcall(C_Calendar.EventCanEdit)
		EVC.Print("EventCanEdit now: " .. tostring(okE and ce))
	end
end
