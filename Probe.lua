-- EverCalendar: /evc probe - checks which game APIs Forever has for things we may use later
-- (Blizzard calendar, dual spec, encounter events). Results go to chat and EverCalendarDB.probe.
local _, ns = ...
local EVC = ns.EVC

local function Has(path)
	local t = _G
	for part in path:gmatch("[^%.]+") do
		if type(t) ~= "table" then return false end
		t = t[part]
	end
	return t ~= nil
end

local CHECKS = {
	"C_Calendar", "C_Calendar.OpenCalendar", "C_Calendar.GetNumDayEvents", "C_Calendar.GetDayEvent",
	"C_Calendar.CreateGuildSignUpEvent", "C_Calendar.CreatePlayerEvent", "C_Calendar.AddEvent", "C_Calendar.EventInvite",
	"C_Calendar.GetNumGuildEvents", "C_Calendar.GetGuildEventInfo", "C_Calendar.CanAddEvent",
	"C_GuildInfo.GuildRoster", "GuildControlGetNumRanks", "GuildControlGetRankName", "GetGuildRosterInfo",
	"C_ChatInfo.SendAddonMessage", "C_ChatInfo.SendChatMessage", "C_PartyInfo.InviteUnit", "C_PartyInfo.ConvertToRaid",
	"InviteUnit", "ConvertToRaid", "GetServerTime", "GetGameTime", "C_DateAndTime.GetCurrentCalendarTime",
	"C_SpecializationInfo.GetActiveSpecGroup", "GetNumTalentGroups", "GetActiveTalentGroup", "C_ClassTalents.GetActiveConfigID",
	"MenuUtil.CreateContextMenu", "UnitFullName",
}

function EVC.RunProbe()
	local res = { t = time(), apis = {}, events = {} }
	local missing, found = {}, 0
	for _, path in ipairs(CHECKS) do
		local ok = Has(path)
		res.apis[path] = ok
		if ok then found = found + 1 else missing[#missing + 1] = path end
	end
	-- can the calendar actually be read? (opening it fills it in a moment later)
	if C_Calendar and C_Calendar.OpenCalendar then
		pcall(C_Calendar.OpenCalendar)
		C_Timer.After(3, function()
			local info = {}
			if C_Calendar.GetDate then
				local ok, d = pcall(C_Calendar.GetDate)
				info.date = ok and type(d) == "table" and string.format("%s-%s-%s", tostring(d.year), tostring(d.month), tostring(d.monthDay)) or tostring(ok)
			end
			if C_Calendar.GetNumDayEvents then
				local total = 0
				for day = 1, 31 do
					local ok, n = pcall(C_Calendar.GetNumDayEvents, 0, day)
					if ok and type(n) == "number" then total = total + n end
				end
				info.eventsThisMonth = total
			end
			if C_Calendar.CanAddEvent then
				local ok, v = pcall(C_Calendar.CanAddEvent)
				info.canAddEvent = ok and tostring(v) or "error"
			end
			res.calendar = info
			EVC.Print(string.format("calendar: date %s, %s events this month, can add events: %s",
				tostring(info.date), tostring(info.eventsThisMonth), tostring(info.canAddEvent)))
		end)
	end
	local h, m = GetGameTime()
	res.realmTime = string.format("%02d:%02d", h or -1, m or -1)
	res.offsetMin = EVC.RealmOffset() / 60
	res.ranks = {}
	if GuildControlGetNumRanks then
		local ok, n = pcall(GuildControlGetNumRanks)
		if ok and type(n) == "number" then
			for i = 1, n do
				local okN, name = pcall(GuildControlGetRankName, i)
				res.ranks[i - 1] = okN and name or "?"
			end
		end
	end
	local me = EVC.Member(EVC.Me())
	res.myRank = me and me.rank
	res.talent = EVC.TalentRole and EVC.TalentRole()
	res.me = EVC.Me()
	EVC.db.probe = res
	EVC.Print(string.format("probe: %d/%d APIs present. Missing: %s", found, #CHECKS, #missing > 0 and table.concat(missing, ", ") or "none"))
	EVC.Print(string.format("realm time %s (offset %+d min from UTC), your rank index %s, talent role %s",
		res.realmTime, res.offsetMin, tostring(res.myRank), res.talent and res.talent.role or "?"))
	EVC.Print("saved to EverCalendarDB.probe - /reload to write it to disk.")
end

-- ---------- /evc calprobe: deeper (read-only) look at the game calendar ----------
-- Lists which calendar functions exist, what kinds of events are on the calendar this month and
-- next, and opens the first guild event it finds to read its signup list (name, class, status and
-- every other field the game gives). Nothing is created or changed.
local CAL_FUNCS = {
	"OpenCalendar", "SetAbsMonth", "GetMonthInfo", "GetNumDayEvents", "GetDayEvent", "OpenEvent", "CloseEvent",
	"GetEventInfo", "GetNumInvites", "EventGetInvite", "EventGetInviteResponseTime", "EventCanEdit", "IsEventOpen",
	"CreateGuildSignUpEvent", "CreateGuildAnnouncementEvent", "CreatePlayerEvent", "CreateCommunitySignUpEvent",
	"EventSetTitle", "EventSetDescription", "EventSetDate", "EventSetTime", "EventSetType", "AddEvent", "UpdateEvent",
	"EventSignUp", "EventAvailable", "EventDecline", "EventTentative", "EventRemoveInvite", "EventSetInviteStatus",
	"EventSetModerator", "EventInvite", "CanAddEvent", "CanSendInvite", "ContextMenuEventSignUp", "GetGuildEventInfo",
	"GetNumGuildEvents", "GetGuildEventSelectionInfo",
}

local function Keys(t)
	local list = {}
	if type(t) ~= "table" then return tostring(t) end
	for k, v in pairs(t) do
		local val = type(v) == "table" and "{...}" or tostring(v)
		list[#list + 1] = tostring(k) .. "=" .. val
	end
	table.sort(list)
	return table.concat(list, ", ")
end

function EVC.RunCalendarProbe()
	if not C_Calendar then EVC.Print("no C_Calendar on this client.") return end
	local res = { t = time(), funcs = {}, types = {}, guildEvents = {} }
	EVC.db.calprobe = res
	local missing = {}
	for _, f in ipairs(CAL_FUNCS) do
		res.funcs[f] = C_Calendar[f] ~= nil
		if not C_Calendar[f] then missing[#missing + 1] = f end
	end
	EVC.Print("calendar functions missing: " .. (#missing > 0 and table.concat(missing, ", ") or "none"))
	pcall(C_Calendar.OpenCalendar)
	C_Timer.After(2, function()
		local found
		for offset = 0, 1 do
			for day = 1, 31 do
				local okN, n = pcall(C_Calendar.GetNumDayEvents, offset, day)
				if okN and type(n) == "number" then
					for i = 1, n do
						local okE, ev = pcall(C_Calendar.GetDayEvent, offset, day, i)
						if okE and type(ev) == "table" then
							local ct = tostring(ev.calendarType)
							res.types[ct] = (res.types[ct] or 0) + 1
							if not res.sampleKeys then res.sampleKeys = Keys(ev) end
							if ct == "GUILD_EVENT" or ct == "GUILD_ANNOUNCEMENT" or ct == "COMMUNITY_EVENT" or ct == "PLAYER" then
								local st = ev.startTime or {}
								table.insert(res.guildEvents, { offset = offset, day = day, index = i, title = ev.title, type = ct,
									when = string.format("%s/%s %s:%02d", tostring(st.month), tostring(st.monthDay), tostring(st.hour), tonumber(st.minute) or 0),
									invite = ev.inviteStatus, mod = ev.modStatus, keys = Keys(ev) })
								if not found and ct == "GUILD_EVENT" then found = { offset = offset, day = day, index = i, title = ev.title } end
							end
						end
					end
				end
			end
		end
		local parts = {}
		for k, v in pairs(res.types) do parts[#parts + 1] = k .. " " .. v end
		EVC.Print("event types (this + next month): " .. table.concat(parts, ", "))
		for i = 1, math.min(5, #res.guildEvents) do
			local g = res.guildEvents[i]
			EVC.Print(string.format("  %s: \"%s\" %s (your status %s)", g.type, tostring(g.title), g.when, tostring(g.invite)))
		end
		if not found then
			EVC.Print("no guild sign-up event found to open. If someone can create a test guild event, run /evc calprobe again.")
			EVC.Print("saved to EverCalendarDB.calprobe - /reload to write it to disk.")
			return
		end
		-- open the guild event and read its signup list
		local done = false
		local f = CreateFrame("Frame")
		pcall(f.RegisterEvent, f, "CALENDAR_OPEN_EVENT")
		local function read()
			if done then return end
			done = true
			f:UnregisterAllEvents()
			local okI, info = pcall(C_Calendar.GetEventInfo)
			res.eventInfo = okI and Keys(info) or ("error: " .. tostring(info))
			local okC, n = pcall(C_Calendar.GetNumInvites)
			res.numInvites = okC and n or ("error: " .. tostring(n))
			local okEd, canEdit = pcall(C_Calendar.EventCanEdit)
			res.canEdit = okEd and tostring(canEdit) or "error"
			res.invites = {}
			if okC and type(n) == "number" then
				for i = 1, math.min(n, 8) do
					local okV, inv = pcall(C_Calendar.EventGetInvite, i)
					res.invites[i] = okV and Keys(inv) or ("error: " .. tostring(inv))
				end
			end
			EVC.Print(string.format("opened \"%s\": %s signups, you can edit: %s", tostring(found.title), tostring(res.numInvites), res.canEdit))
			if res.invites[1] then EVC.Print("  first signup: " .. res.invites[1]) end
			pcall(C_Calendar.CloseEvent)
			EVC.Print("saved to EverCalendarDB.calprobe - /reload to write it to disk.")
		end
		f:SetScript("OnEvent", read)
		local ok, err = pcall(C_Calendar.OpenEvent, found.offset, found.day, found.index)
		if not ok then
			res.openError = tostring(err)
			EVC.Print("couldn't open the event: " .. tostring(err))
			return
		end
		C_Timer.After(3, function() if not done then read() end end)
	end)
end

-- ---------- /evc calprobe notes: which calendar functions mention notes / status (read-only) ----------
function EVC.CalendarNoteFuncs()
	if not C_Calendar then return end
	local hits = {}
	for k, v in pairs(C_Calendar) do
		if type(v) == "function" then
			local l = k:lower()
			if l:find("note") or l:find("signup") or l:find("status") or l:find("moderator") then hits[#hits + 1] = k end
		end
	end
	table.sort(hits)
	EVC.db.calprobe = EVC.db.calprobe or {}
	EVC.db.calprobe.noteFuncs = hits
	EVC.Print("calendar functions about notes / signup / status: " .. (#hits > 0 and table.concat(hits, ", ") or "none"))
end

-- ---------- /evc calprobe write: can an addon sign you up? (changes your calendar!) ----------
-- The game may only allow sign-ups straight from a click, so this opens the first unanswered guild
-- event and shows a small "Sign Up (test)" button; the sign-up happens when you click it.
-- Undo it in the game calendar afterwards.
local testFrame
function EVC.CalendarWriteTest()
	if not C_Calendar then return end
	pcall(C_Calendar.OpenCalendar)
	C_Timer.After(2, function()
		local target
		for offset = 0, 1 do
			for day = 1, 31 do
				local okN, n = pcall(C_Calendar.GetNumDayEvents, offset, day)
				if okN and type(n) == "number" then
					for i = 1, n do
						local okE, ev = pcall(C_Calendar.GetDayEvent, offset, day, i)
						-- skip events that have already started (you can't sign up for those)
						local st = okE and type(ev) == "table" and ev.startTime
						local future = false
						if type(st) == "table" and st.year and st.month and st.monthDay then
							future = EVC.RealmEpoch(st.year, st.month, st.monthDay, st.hour or 0, st.minute or 0) > EVC.Now()
						end
						if okE and type(ev) == "table" and ev.calendarType == "GUILD_EVENT" and ev.inviteStatus == 7 and future and not target then
							target = { offset = offset, day = day, index = i, title = ev.title }
						end
					end
				end
			end
		end
		if not target then EVC.Print("no upcoming guild event you haven't answered - nothing to test with.") return end
		local blocked
		local watch = CreateFrame("Frame")
		for _, e in ipairs({ "ADDON_ACTION_BLOCKED", "ADDON_ACTION_FORBIDDEN", "CALENDAR_OPEN_EVENT", "CALENDAR_UPDATE_INVITE_LIST",
			"CALENDAR_UPDATE_EVENT", "CALENDAR_UPDATE_EVENT_LIST", "CALENDAR_UPDATE_ERROR" }) do
			pcall(watch.RegisterEvent, watch, e)
		end
		local log = {}
		local function status()
			local okE, ev = pcall(C_Calendar.GetDayEvent, target.offset, target.day, target.index)
			return okE and type(ev) == "table" and ev.inviteStatus
		end
		local function showButton()
			if not testFrame then
				testFrame = CreateFrame("Frame", nil, UIParent, "BackdropTemplate")
				testFrame:SetSize(320, 90)
				testFrame:SetPoint("CENTER", 0, 120)
				testFrame:SetFrameStrata("DIALOG")
				testFrame:SetBackdrop({ bgFile = "Interface\\Buttons\\WHITE8x8", edgeFile = "Interface\\Tooltips\\UI-Tooltip-Border", edgeSize = 14,
					insets = { left = 3, right = 3, top = 3, bottom = 3 } })
				testFrame:SetBackdropColor(0.06, 0.05, 0.04, 0.97)
				testFrame.text = testFrame:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
				testFrame.text:SetPoint("TOP", 0, -14)
				testFrame.text:SetWidth(296)
				local ok, b = pcall(CreateFrame, "Button", nil, testFrame, "UIPanelButtonTemplate")
				if not ok then b = CreateFrame("Button", nil, testFrame) end
				b:SetSize(140, 24)
				b:SetPoint("BOTTOMLEFT", 20, 14)
				b:SetText("Sign Up (test)")
				testFrame.go = b
				local ok2, c = pcall(CreateFrame, "Button", nil, testFrame, "UIPanelButtonTemplate")
				if not ok2 then c = CreateFrame("Button", nil, testFrame) end
				c:SetSize(100, 24)
				c:SetPoint("BOTTOMRIGHT", -20, 14)
				c:SetText("Cancel")
				c:SetScript("OnClick", function() testFrame:Hide(); pcall(C_Calendar.CloseEvent) end)
			end
			testFrame.text:SetText("EverCalendar test: sign up for\n\"" .. tostring(target.title) .. "\"?")
			testFrame.go:SetScript("OnClick", function()
				testFrame:Hide()
				-- straight from your click, so the game sees a real button press
				local okOpt, opts = pcall(C_Calendar.EventGetStatusOptions, target.index)
				if okOpt and type(opts) == "table" then
					local t = {}
					for _, o in ipairs(opts) do t[#t + 1] = tostring(o.status) .. "=" .. tostring(o.statusString) end
					EVC.Print("status options: " .. table.concat(t, ", "))
				end
				local ok, err = pcall(C_Calendar.EventSignUp)
				EVC.Print("EventSignUp (from your click): " .. (ok and "no error" or ("error: " .. tostring(err))))
				C_Timer.After(6, function()
					local st = status()
					EVC.Print(string.format("result after 6s: your status is %s (6 = signed up, 7 = not signed up)%s",
						tostring(st), blocked and (" - BLOCKED: " .. blocked) or ""))
					if #log > 0 then EVC.Print("calendar events seen: " .. table.concat(log, ", ")) end
					EVC.db.calprobe = EVC.db.calprobe or {}
					EVC.db.calprobe.writeTest = { title = target.title, status = st, blocked = blocked, events = log, fromClick = true }
					watch:UnregisterAllEvents()
					pcall(C_Calendar.CloseEvent)
					EVC.Print("undo it in the game calendar if you don't want to be signed up. /reload to save the result.")
				end)
			end)
			EVC.calTestFrame = testFrame
			testFrame:Show()
		end
		local opened = false
		watch:SetScript("OnEvent", function(_, event, a1, a2)
			if event == "CALENDAR_OPEN_EVENT" then
				if not opened then opened = true; showButton() end
			elseif event == "ADDON_ACTION_BLOCKED" or event == "ADDON_ACTION_FORBIDDEN" then
				blocked = event .. " " .. tostring(a2)
			else
				log[#log + 1] = event .. (a1 and (" " .. tostring(a1)) or "")
			end
		end)
		local ok, err = pcall(C_Calendar.OpenEvent, target.offset, target.day, target.index)
		if not ok then EVC.Print("couldn't open the event: " .. tostring(err)) end
	end)
end

-- ---------- /evc calprobe create: officer test (changes the guild calendar!) ----------
-- For someone with guild calendar permission. Step by step, each from a button click:
--   1. Create a guild sign-up event "EverCalendar Test - delete me" tomorrow at 11:00 PM server time
--   2. Open it, 3. set your own signup to Confirmed, 4. then to Standby, 5. try to delete it.
-- Every step reports what the game did. Results go to EverCalendarDB.calprobe.create.
local cDlg
local function Dialog()
	if cDlg then return cDlg end
	cDlg = CreateFrame("Frame", nil, UIParent, "BackdropTemplate")
	cDlg:SetSize(360, 110)
	cDlg:SetPoint("CENTER", 0, 140)
	cDlg:SetFrameStrata("DIALOG")
	cDlg:SetBackdrop({ bgFile = "Interface\\Buttons\\WHITE8x8", edgeFile = "Interface\\Tooltips\\UI-Tooltip-Border", edgeSize = 14,
		insets = { left = 3, right = 3, top = 3, bottom = 3 } })
	cDlg:SetBackdropColor(0.06, 0.05, 0.04, 0.97)
	cDlg.text = cDlg:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
	cDlg.text:SetPoint("TOP", 0, -14)
	cDlg.text:SetWidth(330)
	local function btn(w, point, x)
		local ok, b = pcall(CreateFrame, "Button", nil, cDlg, "UIPanelButtonTemplate")
		if not ok then b = CreateFrame("Button", nil, cDlg) end
		b:SetSize(w, 24)
		b:SetPoint(point, x, 14)
		return b
	end
	cDlg.go = btn(170, "BOTTOMLEFT", 20)
	cDlg.stop = btn(110, "BOTTOMRIGHT", -20)
	cDlg.stop:SetText("Stop")
	cDlg.stop:SetScript("OnClick", function() cDlg:Hide(); pcall(C_Calendar.CloseEvent) end)
	EVC.calCreateDialog = cDlg
	return cDlg
end

local TEST_TITLE = "EverCalendar Test - delete me"
local ST = { CONFIRMED = 3, STANDBY = 5 }

function EVC.CalendarCreateTest()
	if not C_Calendar then return end
	if Enum and Enum.CalendarStatus then
		ST.CONFIRMED = Enum.CalendarStatus.Confirmed or 3
		ST.STANDBY = Enum.CalendarStatus.Standby or 5
	end
	local res = { steps = {} }
	EVC.db.calprobe = EVC.db.calprobe or {}
	EVC.db.calprobe.create = res
	local function note(msg)
		res.steps[#res.steps + 1] = msg
		EVC.Print(msg)
	end
	-- watch for errors / blocks for the whole test
	local watch = CreateFrame("Frame")
	local lastErr
	for _, e in ipairs({ "ADDON_ACTION_BLOCKED", "ADDON_ACTION_FORBIDDEN", "CALENDAR_UPDATE_ERROR", "CALENDAR_UPDATE_ERROR_WITH_COUNT",
		"CALENDAR_UPDATE_ERROR_WITH_PLAYER_NAME", "CALENDAR_ERROR_PERMISSIONS", "CALENDAR_NEW_EVENT", "CALENDAR_OPEN_EVENT",
		"CALENDAR_UPDATE_INVITE_LIST", "CALENDAR_CLOSE_EVENT", "CALENDAR_EVENT_ALARM" }) do
		pcall(watch.RegisterEvent, watch, e)
	end
	local onOpen
	watch:SetScript("OnEvent", function(_, event, a1, a2)
		if event == "CALENDAR_OPEN_EVENT" then
			if onOpen then local f = onOpen; onOpen = nil; f() end
		elseif event:find("ERROR") or event:find("BLOCKED") or event:find("FORBIDDEN") then
			lastErr = event .. (a1 and (" " .. tostring(a1)) or "") .. (a2 and (" " .. tostring(a2)) or "")
			note("  game said: " .. lastErr)
		end
	end)
	pcall(C_Calendar.OpenCalendar)

	-- find our test event on the calendar (this month and next)
	local function findTest()
		for offset = 0, 1 do
			for day = 1, 31 do
				local okN, n = pcall(C_Calendar.GetNumDayEvents, offset, day)
				if okN and type(n) == "number" then
					for i = 1, n do
						local okE, ev = pcall(C_Calendar.GetDayEvent, offset, day, i)
						if okE and type(ev) == "table" and ev.title == TEST_TITLE then return offset, day, i, ev end
					end
				end
			end
		end
	end
	local function myInvite()
		local okC, n = pcall(C_Calendar.GetNumInvites)
		if not okC or type(n) ~= "number" then return nil end
		local me = UnitName("player")
		for i = 1, n do
			local okV, inv = pcall(C_Calendar.EventGetInvite, i)
			if okV and type(inv) == "table" and (inv.inviteIsMine or (inv.name and EVC.Short(inv.name) == me)) then return i, inv end
		end
		return nil
	end

	local d = Dialog()
	local function step(text, label, fn)
		d.text:SetText("EverCalendar officer test\n" .. text)
		d.go:SetText(label)
		d.go:SetScript("OnClick", fn)
		d:Show()
	end

	local function stepDelete()
		step("Last step: delete the test event.", "Delete Test Event", function()
			local fn = C_Calendar.EventRemove or C_Calendar.RemoveEvent or C_Calendar.ContextMenuEventRemove
			if not fn then
				note("no delete function found - please delete \"" .. TEST_TITLE .. "\" in the game calendar.")
			else
				local ok, err = pcall(fn)
				note("delete: " .. (ok and "no error" or ("error: " .. tostring(err))))
			end
			C_Timer.After(4, function()
				note(findTest() and "test event is still on the calendar - delete it by hand." or "test event is gone.")
				d:Hide()
				watch:UnregisterAllEvents()
				EVC.Print("officer test done. /reload to save the results, then send me what it printed.")
			end)
		end)
	end

	local function stepStatus(status, name, nextStep)
		step("Set your own signup on the test event to " .. name .. ".", "Set " .. name, function()
			local idx = myInvite()
			if not idx then note("couldn't find your own signup on the event."); nextStep() return end
			lastErr = nil
			local ok, err = pcall(C_Calendar.EventSetInviteStatus, idx, status)
			note("EventSetInviteStatus(" .. name .. "): " .. (ok and "no error" or ("error: " .. tostring(err))))
			C_Timer.After(4, function()
				local _, inv = myInvite()
				local got = inv and inv.inviteStatus
				res[name] = got
				note(string.format("  your status is now %s (want %d)%s", tostring(got), status, got == status and " - WORKS" or ""))
				nextStep()
			end)
		end)
	end

	local function stepOpen()
		step("Open the test event to change signups.", "Open Test Event", function()
			local o, day, i = findTest()
			if not o then note("can't find the test event on the calendar."); stepDelete() return end
			onOpen = function()
				local okEd, canEdit = pcall(C_Calendar.EventCanEdit)
				res.canEdit = okEd and canEdit
				note("opened. You can edit it: " .. tostring(res.canEdit))
				stepStatus(ST.CONFIRMED, "Confirmed", function() stepStatus(ST.STANDBY, "Standby", stepDelete) end)
			end
			local ok, err = pcall(C_Calendar.OpenEvent, o, day, i)
			if not ok then note("couldn't open: " .. tostring(err)) end
		end)
	end

	step("Create a guild sign-up event \"" .. TEST_TITLE .. "\" tomorrow at 11:00 PM server time?", "Create Test Event", function()
		if findTest() then note("a test event already exists - using it."); stepOpen() return end
		local r = EVC.RealmDate(EVC.Now() + 86400)
		lastErr = nil
		local calls = {
			{ "CreateGuildSignUpEvent" },
			{ "EventSetTitle", TEST_TITLE },
			{ "EventSetDescription", "Created by the EverCalendar test. Safe to delete." },
			{ "EventSetType", (Enum and Enum.CalendarEventType and Enum.CalendarEventType.Other) or 4 },
			{ "EventSetDate", r.month, r.day, r.year },
			{ "EventSetTime", 23, 0 },
			{ "AddEvent" },
		}
		local failed
		for _, c in ipairs(calls) do
			local fn = C_Calendar[c[1]]
			if not fn then note("missing: " .. c[1]); failed = true break end
			local ok, err = pcall(fn, select(2, unpack(c)))
			if not ok then note(c[1] .. " error: " .. tostring(err)); failed = true break end
		end
		if not failed then note("create calls: no errors. Checking the calendar...") end
		C_Timer.After(4, function()
			local o = findTest()
			res.created = o ~= nil
			note(o and "test event is on the calendar - CREATE WORKS" or "test event did NOT appear on the calendar.")
			if o then stepOpen() else d:Hide(); watch:UnregisterAllEvents() end
		end)
	end)
end

-- ===================================================================================
-- /evc artprobe - which instance paintings the client has (for the tavern look's event cards)
-- 1) the dungeon journal: every tier's dungeons and raids with their background / lore / button art
-- 2) known file names: loading screens, journal paintings and LFG art for classic-era instances
-- Results go to EverCalendarDB.artProbe (saved on /reload or logout). /evc artprobe show opens a
-- gallery of what was found.
-- ===================================================================================
local artTex
local function FileExists(path)
	if GetFileIDFromPath then
		local ok, id = pcall(GetFileIDFromPath, path)
		if ok then return id ~= nil and id ~= 0, id, "fileid" end
	end
	artTex = artTex or UIParent:CreateTexture(nil, "BACKGROUND")
	local ok, res = pcall(artTex.SetTexture, artTex, path)
	if ok and res ~= nil then return res and true or false, nil, "settexture" end
	return nil, nil, "unknown"
end

-- compact instance names as Blizzard spells them in file names (several spellings each)
local ART_NAMES = {
	"RagefireChasm", "Ragefire", "WailingCaverns", "Deadmines", "TheDeadmines", "ShadowfangKeep", "Shadowfang",
	"BlackfathomDeeps", "Blackfathom", "StormwindStockade", "Stockade", "TheStockade", "Stockades", "Gnomeregan",
	"RazorfenKraul", "ScarletMonastery", "ScarletHalls", "ScarletCathedral", "ScarletMonasteryGraveyard", "ScarletMonasteryLibrary",
	"ScarletMonasteryArmory", "ScarletMonasteryCathedral", "RazorfenDowns", "Uldaman", "ZulFarrak", "Zulfarrak", "Maraudon",
	"SunkenTemple", "TempleOfAtalHakkar", "TempleofAtalhakkar", "BlackrockDepths", "BlackrockSpire", "LowerBlackrockSpire",
	"UpperBlackrockSpire", "DireMaul", "Stratholme", "Scholomance", "MoltenCore", "OnyxiasLair", "Onyxia", "OnyxiaLair",
	"BlackwingLair", "ZulGurub", "Zulgurub", "RuinsofAhnQiraj", "RuinsOfAhnQiraj", "AhnQiraj", "TempleofAhnQiraj",
	"TempleOfAhnQiraj", "AhnQirajTemple", "Naxxramas", "HyjalSummit", "MountHyjal", "Hyjal", "CavernsOfTime", "CavernsofTime",
	"BattleForMountHyjal", "TheBattleForMountHyjal", "Karazhan", "BarrowDeeps", "Barrow", "TheBarrowDeeps",
	"Kalimdor", "EasternKingdom", "EasternKingdoms", "Northrend", "Outland", "Azeroth",
}
local ART_PATTERNS = {
	{ "loading", "Interface\\Glues\\LoadingScreens\\LoadScreen%s" },
	{ "loading2", "Interface\\Glues\\LoadingScreens\\LoadingScreen_%s" },
	{ "ejbg", "Interface\\EncounterJournal\\UI-EJ-BACKGROUND-%s" },
	{ "ejlore", "Interface\\EncounterJournal\\UI-EJ-LOREBG-%s" },
	{ "ejbtn", "Interface\\EncounterJournal\\UI-EJ-DUNGEONBUTTON-%s" },
	{ "lfgicon", "Interface\\LFGFrame\\LFGIcon-%s" },
	{ "lfgbg", "Interface\\LFGFrame\\UI-LFG-BACKGROUND-%s" },
}

local function Norm(s) return (tostring(s or ""):lower():gsub("^the ", ""):gsub("[^%a]", "")) end

local function JournalScan()
	local ej = { api = {}, instances = {}, tiers = {} }
	for _, n in ipairs({ "EJ_GetNumTiers", "EJ_SelectTier", "EJ_GetTierInfo", "EJ_GetInstanceByIndex", "EJ_GetInstanceInfo" }) do
		ej.api[n] = _G[n] ~= nil
	end
	ej.api.C_EncounterJournal = C_EncounterJournal ~= nil
	if not (EJ_GetNumTiers and EJ_SelectTier and EJ_GetInstanceByIndex) then return ej end
	local okN, nT = pcall(EJ_GetNumTiers)
	if not okN or type(nT) ~= "number" then ej.error = "EJ_GetNumTiers failed"; return ej end
	ej.numTiers = nT
	for tier = 1, math.min(nT, 30) do
		if pcall(EJ_SelectTier, tier) then
			local tierName = EJ_GetTierInfo and select(2, pcall(EJ_GetTierInfo, tier)) or nil
			ej.tiers[tier] = tostring(tierName or tier)
			for _, raid in ipairs({ false, true }) do
				for i = 1, 200 do
					local ok, id, name, _, bg, btn1, lore, btn2, areaMap = pcall(EJ_GetInstanceByIndex, i, raid)
					if not ok or not id then break end
					ej.instances[#ej.instances + 1] = { tier = tier, raid = raid, id = id, name = name, bg = bg, lore = lore,
						btn1 = btn1, btn2 = btn2, areaMap = areaMap }
				end
			end
		end
	end
	return ej
end

function EVC.RunArtProbe()
	local res = { when = time(), files = {}, method = nil, ej = nil, matches = {} }
	-- 1) dungeon journal
	local okJ, ej = pcall(JournalScan)
	res.ej = okJ and ej or { error = tostring(ej) }
	-- 2) known file names
	local found, tried = 0, 0
	for _, pat in ipairs(ART_PATTERNS) do
		for _, n in ipairs(ART_NAMES) do
			local path = pat[2]:format(n)
			tried = tried + 1
			local ok, id, how = FileExists(path)
			res.method = res.method or how
			if ok then res.files[path] = id or true; found = found + 1 end
		end
	end
	-- 3) which of the guild's events would find their own journal painting by name
	local byName = {}
	for _, inst in ipairs((res.ej and res.ej.instances) or {}) do byName[Norm(inst.name)] = inst end
	local names = {}
	for _, t in ipairs(EVC.DEFAULT_TEMPLATES or {}) do names[t.name] = true end
	local st = EVC.Store and EVC.Store()
	if st and EVC.Templates then
		local ok, list = pcall(EVC.Templates)
		if ok and type(list) == "table" then for _, t in pairs(list) do if type(t) == "table" and t.name then names[t.name] = true end end end
	end
	for name in pairs(names) do
		local inst = byName[Norm(name)]
		res.matches[name] = inst and { id = inst.id, name = inst.name, bg = inst.bg, lore = inst.lore } or false
	end
	EverCalendarDB.artProbe = res
	EVC.artProbe = res
	local nInst, nArt, nRaid = 0, 0, 0
	for _, inst in ipairs((res.ej and res.ej.instances) or {}) do
		nInst = nInst + 1
		if inst.raid then nRaid = nRaid + 1 end
		if inst.bg or inst.lore then nArt = nArt + 1 end
	end
	if res.ej and res.ej.api and not res.ej.api.EJ_GetInstanceByIndex then
		EVC.Print("art probe: the dungeon journal isn't available to addons in this client.")
	else
		EVC.Print(string.format("art probe: dungeon journal lists %d instances (%d raids), %d with paintings.", nInst, nRaid, nArt))
	end
	EVC.Print(string.format("art probe: %d of %d known art files found (check: %s).", found, tried, tostring(res.method)))
	local hit = {}
	for name, m in pairs(res.matches) do if m then hit[#hit + 1] = name end end
	table.sort(hit)
	EVC.Print("art probe: events with their own journal painting: " .. (hit[1] and table.concat(hit, ", ") or "none"))
	EVC.Print("Type |cffe8b04b/evc artprobe show|r to see them, then |cffe8b04b/reload|r so the results are saved.")
end

-- gallery: every journal painting found, plus the art files, 3 x 3 per page
local gallery
function EVC.ShowArtGallery()
	local res = EVC.artProbe or EverCalendarDB.artProbe
	if not res then EVC.RunArtProbe(); res = EVC.artProbe end
	local items = {}
	for _, inst in ipairs((res.ej and res.ej.instances) or {}) do
		local art = inst.bg or inst.lore
		if art then items[#items + 1] = { tex = art, label = (inst.raid and "[Raid] " or "") .. tostring(inst.name), sub = "journal" } end
	end
	local paths = {}
	for path in pairs(res.files or {}) do paths[#paths + 1] = path end
	table.sort(paths)
	for _, path in ipairs(paths) do
		items[#items + 1] = { tex = path, label = path:match("([^\\]+)$"), sub = path:match("Interface\\(%a+)") }
	end
	if not gallery then
		local f = CreateFrame("Frame", "EverCalendarArtGallery", UIParent, "BackdropTemplate")
		f:SetSize(760, 560); f:SetPoint("CENTER"); f:SetFrameStrata("DIALOG")
		f:SetBackdrop({ bgFile = "Interface\\Buttons\\WHITE8x8", edgeFile = "Interface\\Buttons\\WHITE8x8", edgeSize = 1 })
		f:SetBackdropColor(0.05, 0.04, 0.03, 0.97); f:SetBackdropBorderColor(0.6, 0.48, 0.25, 1)
		f:EnableMouse(true); f:SetMovable(true); f:RegisterForDrag("LeftButton")
		f:SetScript("OnDragStart", f.StartMoving); f:SetScript("OnDragStop", f.StopMovingOrSizing)
		f.title = f:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge"); f.title:SetPoint("TOP", 0, -10)
		local close = CreateFrame("Button", nil, f, "UIPanelCloseButton"); close:SetPoint("TOPRIGHT", 2, 2)
		f.cells = {}
		for i = 1, 9 do
			local c = CreateFrame("Frame", nil, f)
			c:SetSize(236, 150)
			c:SetPoint("TOPLEFT", 14 + ((i - 1) % 3) * 246, -40 - math.floor((i - 1) / 3) * 166)
			c.tex = c:CreateTexture(nil, "ARTWORK"); c.tex:SetPoint("TOPLEFT"); c.tex:SetSize(236, 118)
			c.label = c:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall"); c.label:SetPoint("TOPLEFT", c.tex, "BOTTOMLEFT", 0, -3)
			c.label:SetWidth(236); c.label:SetJustifyH("LEFT"); c.label:SetWordWrap(false)
			c.sub = c:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall"); c.sub:SetPoint("TOPLEFT", c.label, "BOTTOMLEFT", 0, -1)
			f.cells[i] = c
		end
		f.page = 1
		f:EnableMouseWheel(true)
		f:SetScript("OnMouseWheel", function(self, d) self.page = math.max(1, math.min(self.pages or 1, self.page - d)); self:Fill() end)
		f.prev = CreateFrame("Button", nil, f, "UIPanelButtonTemplate"); f.prev:SetSize(80, 22); f.prev:SetPoint("BOTTOMLEFT", 14, 10); f.prev:SetText("< Prev")
		f.next = CreateFrame("Button", nil, f, "UIPanelButtonTemplate"); f.next:SetSize(80, 22); f.next:SetPoint("BOTTOMRIGHT", -14, 10); f.next:SetText("Next >")
		f.prev:SetScript("OnClick", function() f.page = math.max(1, f.page - 1); f:Fill() end)
		f.next:SetScript("OnClick", function() f.page = math.min(f.pages or 1, f.page + 1); f:Fill() end)
		function f:Fill()
			self.pages = math.max(1, math.ceil(#self.items / 9))
			self.title:SetText(string.format("EverCalendar art probe  -  %d found  -  page %d / %d", #self.items, self.page, self.pages))
			for i, c in ipairs(self.cells) do
				local it = self.items[(self.page - 1) * 9 + i]
				if it then
					pcall(c.tex.SetTexture, c.tex, it.tex)
					c.label:SetText(it.label or ""); c.sub:SetText(it.sub or "")
					c:Show()
				else
					c:Hide()
				end
			end
		end
		tinsert(UISpecialFrames, "EverCalendarArtGallery")
		gallery = f
	end
	gallery.items = items
	gallery.page = 1
	gallery:Fill()
	gallery:Show()
end

-- /evc artprobe banner - does this client have the Guild & Communities guild banner and the blue
-- "unread" diamond? Builds them the way Blizzard's list does (CommunitiesList.xml / .lua):
--   background atlas communities-guildbanner-background 52x51 (BACKGROUND)
--   emblem Interface\GuildFrame\GuildEmblemsLG_01 36x42 (BORDER)
--   border atlas communities-guildbanner-border 52x51 (OVERLAY)
--   filled + tinted by SetLargeGuildTabardTextures("player", emblem, background, border)
--   diamond atlas communities-icon-notification 17x17; row art communities-nav-button-green-normal
-- Results go to EverCalendarDB.bannerProbe and print in chat; a window shows them at 1x / 2x / 3x.
local BANNER_ATLASES = { "communities-guildbanner-background", "communities-guildbanner-border", "communities-icon-notification",
	"communities-nav-button-green-normal", "communities-nav-button-green-pressed" }
local bannerWin
function EVC.BannerProbe()
	local res = { atlases = {} }
	for _, a in ipairs(BANNER_ATLASES) do
		local info = C_Texture and C_Texture.GetAtlasInfo and C_Texture.GetAtlasInfo(a)
		res.atlases[a] = info and string.format("%dx%d %s", info.width or 0, info.height or 0, tostring(info.file or info.filename or "")) or false
		EVC.Print(string.format("%s: %s", a, res.atlases[a] and ("|cff40ff40yes|r " .. res.atlases[a]) or "|cffff6060missing|r"))
	end
	res.tabardFunc = type(SetLargeGuildTabardTextures) == "function"
	res.logoInfo = type(GetGuildLogoInfo) == "function"
	res.tabardInfo = C_GuildInfo and type(C_GuildInfo.GetGuildTabardInfo) == "function" or false
	EVC.Print(string.format("SetLargeGuildTabardTextures %s, GetGuildLogoInfo %s, C_GuildInfo.GetGuildTabardInfo %s",
		tostring(res.tabardFunc), tostring(res.logoInfo), tostring(res.tabardInfo)))
	EverCalendarDB.bannerProbe = res

	if not bannerWin then
		local f = CreateFrame("Frame", "EverCalendarBannerProbe", UIParent, "BackdropTemplate")
		f:SetSize(460, 300); f:SetPoint("CENTER"); f:SetFrameStrata("DIALOG")
		f:SetBackdrop({ bgFile = "Interface\\Buttons\\WHITE8X8", edgeFile = "Interface\\Buttons\\WHITE8X8", edgeSize = 1 })
		f:SetBackdropColor(0.05, 0.05, 0.05, 0.95); f:SetBackdropBorderColor(0.5, 0.4, 0.2, 1)
		f:EnableMouse(true); f:SetMovable(true); f:RegisterForDrag("LeftButton")
		f:SetScript("OnDragStart", f.StartMoving); f:SetScript("OnDragStop", f.StopMovingOrSizing)
		local t = f:CreateFontString(nil, "OVERLAY", "GameFontNormal")
		t:SetPoint("TOPLEFT", 12, -10); t:SetText("Guild banner + diamond probe (drag to move, Esc to close)")
		local x = 16
		for _, scale in ipairs({ 1, 2, 3 }) do
			local holder = CreateFrame("Frame", nil, f)
			holder:SetSize(52 * scale, 51 * scale); holder:SetPoint("TOPLEFT", x, -40)
			local bg = holder:CreateTexture(nil, "BACKGROUND", nil, 2); bg:SetAllPoints()
			local em = holder:CreateTexture(nil, "BORDER", nil, 1); em:SetSize(36 * scale, 42 * scale); em:SetPoint("CENTER", 0, 2 * scale)
			local bd = holder:CreateTexture(nil, "OVERLAY"); bd:SetAllPoints()
			pcall(bg.SetAtlas, bg, "communities-guildbanner-background")
			pcall(bd.SetAtlas, bd, "communities-guildbanner-border")
			em:SetTexture("Interface\\GuildFrame\\GuildEmblemsLG_01")
			if res.tabardFunc then pcall(SetLargeGuildTabardTextures, "player", em, bg, bd) end
			local lbl = holder:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
			lbl:SetPoint("TOP", holder, "BOTTOM", 0, -4); lbl:SetText(scale .. "x")
			x = x + 52 * scale + 24
		end
		-- the diamond at 1x / 2x / 3x, and on the green row art
		local dx = 16
		for _, scale in ipairs({ 1, 2, 3 }) do
			local d = f:CreateTexture(nil, "OVERLAY")
			d:SetSize(17 * scale, 17 * scale); d:SetPoint("TOPLEFT", dx, -220)
			pcall(d.SetAtlas, d, "communities-icon-notification")
			dx = dx + 17 * scale + 20
		end
		local row = f:CreateTexture(nil, "ARTWORK")
		row:SetSize(180, 60); row:SetPoint("TOPLEFT", 200, -210)
		pcall(row.SetAtlas, row, "communities-nav-button-green-normal")
		local rd = f:CreateTexture(nil, "OVERLAY")
		rd:SetSize(17, 17); rd:SetPoint("RIGHT", row, "RIGHT", -10, 0)
		pcall(rd.SetAtlas, rd, "communities-icon-notification")
		tinsert(UISpecialFrames, "EverCalendarBannerProbe")
		bannerWin = f
	end
	bannerWin:Show()
	EVC.Print("Screenshot the window, then |cffe8b04b/reload|r so the results are saved.")
end
