-- EverCalendar: "new / updated" diamond.
-- Each character remembers what it last saw of every upcoming event: start time, notes, cancelled,
-- and its own spot (placement + game calendar Confirmed / Standby). The window shows Blizzard's blue
-- "unread" diamond on events that are new, cancelled / restored, or - for events you answered - moved
-- to another time or date, have new notes, or where someone changed your spot.
-- Changes you make yourself don't count. Opening an event's page clears its diamond; closing the
-- window (or logging out) takes a fresh snapshot of everything.
local _, ns = ...
local EVC = ns.EVC

EVC.DIAMOND = "communities-icon-notification"
EVC.DIAMOND_TEXT = "|A:communities-icon-notification:14:14|a"

local function Bucket()
	if EVC.demo then
		EVC.demoSeen = EVC.demoSeen or { ev = {}, rules = {} }
		return EVC.demoSeen
	end
	if not EVC.db or not EVC.Me then return nil end
	EVC.db.seen = EVC.db.seen or {}
	local key = EVC.Me()
	if not key then return nil end
	EVC.db.seen[key] = EVC.db.seen[key] or { ev = {}, rules = {} }
	return EVC.db.seen[key]
end

-- your spot on an event, as a short key: "" not signed up, T / D, "R" .. role (in the raid) or "B"
-- (bench), then "|" and C / S for the game calendar's Confirmed / Standby
local function MySpot(ev)
	local mine = EVC.MySignup(ev.id)
	if not mine then return "" end
	local place = mine.st
	if mine.st == "A" then
		local r = EVC.RosterFor(ev)
		local p = r and r.byPl and r.byPl[mine.pl]
		place = (p and p.slot == "R") and ("R" .. (p.role or "")) or "B"
	end
	local game = EVC.GameMyStatus and EVC.GameMyStatus(ev) or ""
	return place .. "|" .. game
end

local function Snap(ev)
	return { s = ev.start, n = ev.note or "", c = ev.cancelled and 1 or 0, sp = MySpot(ev) }
end

local function RuleState(rule)
	return rule.on == false and "draft" or "on"
end

local ROLE_WORD = { T = "tank", H = "healer", D = "DPS" }
local function SpotWords(key)
	local place, game = key:match("^([^|]*)|?(.*)$")
	local w
	if place == nil or place == "" then w = "not signed up"
	elseif place == "T" then w = "tentative"
	elseif place == "D" then w = "declined"
	elseif place == "B" then w = "on the bench"
	else w = "in the raid" .. (ROLE_WORD[place:sub(2)] and (" as " .. ROLE_WORD[place:sub(2)]) or "") end
	return w, game
end

-- what changed on this event since you last looked: a list of lines, or nil
function EVC.SeenChanges(ev)
	if not ev then return nil end
	local b = Bucket()
	if not b or not b.init then return nil end
	local rs = ev.ruleId and b.rules[ev.ruleId]
	local old = b.ev[ev.id]
	if not rs or (rs == "draft" and ev.rule and ev.rule.on ~= false) then return { "New event" } end
	if not old then return nil end -- a new night of a weekly event you already knew about
	local out = {}
	local cancelled = ev.cancelled and 1 or 0
	if old.c ~= cancelled then out[#out + 1] = cancelled == 1 and "Cancelled" or "Back on (no longer cancelled)" end
	local mine = EVC.MySignup(ev.id)
	if mine and cancelled == 0 then
		if old.s ~= ev.start then
			local sameDay = EVC.T(old.s).days == EVC.T(ev.start).days
			if sameDay then
				out[#out + 1] = "Time changed: " .. EVC.FmtTime(old.s) .. " to " .. EVC.FmtTime(ev.start)
			else
				out[#out + 1] = "Moved: " .. EVC.FmtDay(old.s) .. " " .. EVC.FmtTime(old.s) .. " to " .. EVC.FmtDay(ev.start) .. " " .. EVC.FmtTime(ev.start)
			end
		end
		if old.n ~= (ev.note or "") then out[#out + 1] = (ev.note and old.n ~= "") and "Notes updated" or ev.note and "Notes added" or "Notes removed" end
		local sp = MySpot(ev)
		if old.sp ~= sp then
			local ow, og = SpotWords(old.sp or "")
			local nw, ng = SpotWords(sp)
			if ow ~= nw then out[#out + 1] = "You're now " .. nw .. " (was " .. ow .. ")" end
			if og ~= ng and ng ~= "" then out[#out + 1] = "Game calendar: " .. (ng == "C" and "Confirmed" or "Standby") end
		end
	end
	return #out > 0 and out or nil
end

-- you've seen this event now (opened its page, or changed it yourself)
function EVC.SeenMark(ev)
	local b = Bucket()
	if not b or not b.init or not ev then return end
	b.ev[ev.id] = Snap(ev)
	if ev.rule then b.rules[ev.ruleId] = RuleState(ev.rule) end
end

-- snapshot everything (window closed / logout / first time)
function EVC.SeenAll()
	local b = Bucket()
	if not b or not EVC.Store() then return end
	b.init = true
	b.rules = {}
	for _, rule in ipairs(EVC.Rules()) do b.rules[rule.id] = RuleState(rule) end
	b.ev = {}
	for _, ev in ipairs(EVC.Upcoming(35, true)) do b.ev[ev.id] = Snap(ev) end
	b.t = EVC.Now()
end

-- first time on this character: start from what's there now, so nothing shows as new
function EVC.SeenInit()
	local b = Bucket()
	if b and not b.init then EVC.SeenAll() end
end

function EVC.SeenCount()
	local b = Bucket()
	if not b or not b.init or not EVC.Store() then return 0 end
	local n = 0
	for _, ev in ipairs(EVC.Upcoming(35)) do if EVC.SeenChanges(ev) then n = n + 1 end end
	return n
end

-- tooltip lines for the diamond
function EVC.SeenTooltip(tt, ev, changes)
	changes = changes or EVC.SeenChanges(ev)
	if not changes then return end
	tt:AddLine("What's New", 0.4, 0.85, 1)
	-- each change on its own line behind a blue bullet
	for _, line in ipairs(changes) do tt:AddLine("|cff66d9ff\226\128\162|r " .. line, 1, 1, 1) end
end

-- your own changes don't light the diamond: after you write something, mark what it touched as seen
-- (a moment later, once the data has been rebuilt)
local pending = {}
local function Flush()
	local b = Bucket()
	if not b or not b.init then pending = {} return end
	for evId in pairs(pending) do
		if evId:sub(1, 5) == "rule:" then
			local ruleId = evId:sub(6)
			local rule = EVC.Get(ruleId)
			if rule then b.rules[ruleId] = RuleState(rule) end
			for _, ev in ipairs(EVC.Upcoming(35, true)) do if ev.ruleId == ruleId then b.ev[ev.id] = Snap(ev) end end
		else
			local ev = EVC.EventById(evId)
			if ev then b.ev[ev.id] = Snap(ev) end
		end
	end
	pending = {}
end
local origWrite = EVC.Write
EVC.Write = function(kind, id, fields, noSync)
	local r = origWrite(kind, id, fields, noSync)
	if r then
		local key
		if kind == "su" or kind == "pin" then key = r.ev
		elseif kind == "ev" then key = id:sub(4)
		elseif kind == "rule" then key = "rule:" .. id end
		if key then
			pending[key] = true
			C_Timer.After(0, Flush)
		end
	end
	return r
end

-- demo: pretend you last looked a while ago, so a few events show the diamond
function EVC.SeenDemoSeed()
	EVC.demoSeen = nil
	local b = Bucket()
	EVC.indexDirty = true
	EVC.SeenAll()
	local list = EVC.Upcoming(35)
	local did = { time = false, notes = false, spot = false }
	for _, ev in ipairs(list) do
		local old = b.ev[ev.id]
		if old and not ev.cancelled and EVC.MySignup(ev.id) then
			if not did.time then
				-- the first one gets several changes at once
				old.s = ev.start - 1800; old.n = "Bring flasks."; did.time = true
				if old.sp:sub(1, 1) == "R" then old.sp = "B|" else old.sp = "T|" end
			elseif not did.notes and ev.note then old.n = "Bring flasks."; did.notes = true
			elseif not did.spot and old.sp ~= "" and old.sp:sub(1, 1) == "R" then old.sp = "B|"; did.spot = true end
		end
	end
	-- the newest one-time event counts as new
	local newest
	for _, rule in ipairs(EVC.Rules()) do if rule.date and (not newest or rule.date > newest.date) then newest = rule end end
	if newest then b.rules[newest.id] = nil end
end

-- logging out / reloading with the window open counts as closing it
local f = CreateFrame("Frame")
f:RegisterEvent("PLAYER_LOGOUT")
f:SetScript("OnEvent", function()
	if EverCalendarFrame and EverCalendarFrame:IsShown() then pcall(EVC.SeenAll) end
end)
