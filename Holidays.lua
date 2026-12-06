-- EverCalendar: the game calendar's holidays and raid resets on the Calendar tab (v0.5 work in progress).
-- Read straight from the game calendar on each client (nothing is synced). Works in demo mode and without a guild.
--
-- What the probes found on Forever (2026-12-05, claude/evercalendar-holidays-plan.md):
--  * C_Calendar.SetAbsMonth(month, year) makes that month readable at offset 0 straight away (a whole year is there).
--  * Blizzard's calendar filters (calendarShow* CVars) hide holidays from addons too, so the scan switches them
--    on for the moment it reads and puts them back right after. Reading with one filter on at a time tells
--    which filter group each holiday belongs to.
--  * Each day's event carries the right painting for that day in iconTexture: the start / end / one-day
--    painting, or the "ongoing" banner (Winter Veil lights, Darkmoon bunting). The game draws them on 91x91
--    day squares using texcoords 0..0.711 (the art fills the top-left 91 px of a 128 px texture).
--  * Holiday times are realm (server) time. Call to Arms has no icon of its own.
local _, ns = ...
local EVC = ns.EVC

local HOL = { items = {}, days = {}, months = {}, stamp = 0 }
EVC.hol = HOL

local FILTER_CVARS = {
	"calendarShowHolidays", "calendarShowDarkmoon", "calendarShowWeeklyHolidays",
	"calendarShowBattlegrounds", "calendarShowResets", "calendarShowLockouts",
}
-- holiday groups found by reading with only that filter on (anything else is a plain "holiday")
local GROUP_CVAR = { darkmoon = "calendarShowDarkmoon", weekly = "calendarShowWeeklyHolidays", cta = "calendarShowBattlegrounds" }
local STALE = 6 * 3600 -- rescan a month after 6 hours
local ART_TC = 0.711   -- art part of the game's holiday textures

-- the Filters list: same order and wording as the game calendar's, plus our guild events first
local FILTERS = {
	{ "guild", "Guild Events" }, { "holiday", "Holidays" }, { "darkmoon", "Darkmoon Faire" },
	{ "lockout", "Active Raid Lockouts" }, { "reset", "Raid Resets" }, { "weekly", "Weekly Holidays" },
	{ "cta", "Battleground Call to Arms" },
}
-- which holiday wins the painting / banner on a busy day
local PRIORITY = { holiday = 3, darkmoon = 2, weekly = 1 }

-- Call to Arms: our own icons (the game gives none), kept different from the guild PvP banner icons
local CTA = {
	["warsong gulch"] = "Interface\\Icons\\INV_Misc_Rune_07",
	["arathi basin"] = "Interface\\Icons\\INV_Jewelry_Amulet_07",
	["darkspear islands"] = "Interface\\Icons\\INV_Misc_Head_Troll_01",
	["alterac valley"] = "Interface\\Icons\\INV_Jewelry_Necklace_21",
}
local CTA_DEFAULT = "Interface\\Icons\\INV_Misc_Rune_01"
local RESET_ICON = "Interface\\Icons\\INV_Misc_PocketWatch_01"
-- weekly holidays get a small icon in the bottom-left corner instead of a painting (Seth, 2026-12-06:
-- the Fishing Extravaganza is every Sunday, so its painting repeated down the whole column)
local WEEKLY_ICON = { ["stranglethorn fishing extravaganza"] = "Interface\\Icons\\Trade_Fishing" }
local QUESTION = "Interface\\Icons\\INV_Misc_QuestionMark"
-- short names for the label on a day square (the full name stays in the hover)
local SHORT = {
	["feast of winter veil"] = "Winter Veil", ["darkmoon faire"] = "Darkmoon Faire", ["lunar festival"] = "Lunar Festival",
	["love is in the air"] = "Love is in the Air", ["noblegarden"] = "Noblegarden", ["midsummer fire festival"] = "Midsummer",
	["fireworks spectacular"] = "Fireworks", ["harvest festival"] = "Harvest Festival", ["hallow's end"] = "Hallow's End",
}
local GOLD = { 0.91, 0.69, 0.29 }

-- ---------- settings ----------
local function DB()
	local db = EVC.db
	if not db then return { calShow = {} } end
	db.calShow = db.calShow or {}
	if db.holArt == nil then db.holArt = true end -- Settings "Holiday art"
	db.holArtAlpha = db.holArtAlpha or 0.55          -- paintings, dimmed so event lines stay readable
	db.holBannerAlpha = db.holBannerAlpha or 0.85    -- lights / bunting along the top
	db.holBannerTiles = db.holBannerTiles or 2       -- banner repeated this many times across a day (smaller = more)
	return db
end
-- every kind starts shown; only an explicit false hides it
function EVC.CalShows(kind) return DB().calShow[kind] ~= false end

-- ---------- reading the game calendar ----------
local function Secret(v) return EVC.IsSecret and EVC.IsSecret(v) end
local function Lower(s) return tostring(s or ""):lower() end

local function CanScan()
	if not (C_Calendar and C_Calendar.SetAbsMonth and C_Calendar.GetMonthInfo and C_Calendar.GetDayEvent) then return false end
	if InCombatLockdown and InCombatLockdown() then return false end
	if CalendarFrame and CalendarFrame:IsShown() then return false end -- never move the player's calendar view
	return true
end

local function CtaIcon(title)
	local l = Lower(title)
	for k, v in pairs(CTA) do if l:find(k, 1, true) then return v end end
	return CTA_DEFAULT
end

local function Epoch(t)
	if type(t) ~= "table" or not t.year then return nil end
	return EVC.RealmEpoch(t.year, t.month, t.monthDay, t.hour or 0, t.minute or 0)
end

-- read the month the calendar points at; fn(day, index, event) for every holiday / reset entry
local function EachEntry(fn)
	local C = C_Calendar
	local mi = C.GetMonthInfo(0)
	if type(mi) ~= "table" or not mi.numDays then return nil end
	for day = 1, mi.numDays do
		local ok, n = pcall(C.GetNumDayEvents, 0, day)
		if ok and type(n) == "number" and not Secret(n) then
			for i = 1, n do
				local okE, e = pcall(C.GetDayEvent, 0, day, i)
				if okE and type(e) == "table" and not Secret(e.calendarType) and not Secret(e.title) then
					local ct = e.calendarType
					if ct == "HOLIDAY" or ct == "RAID_RESET" or ct == "RAID_LOCKOUT" then fn(mi, day, i, e) end
				end
			end
		end
	end
	return mi
end

local function ItemId(e)
	local s = Epoch(e.startTime)
	if not s then return nil end
	return e.calendarType .. "|" .. tostring(e.title or "?") .. "|" .. s, s
end

local function ReadAll()
	local C = C_Calendar
	local cleared = false
	return EachEntry(function(mi, day, i, e)
		local dn = EVC.DaysFromCivil(mi.year, mi.month, day)
		if not cleared then
			-- forget this month's day entries before filling them again
			local first = EVC.DaysFromCivil(mi.year, mi.month, 1)
			for k = first, first + mi.numDays - 1 do HOL.days[k] = nil end
			cleared = true
		end
		local id, s = ItemId(e)
		if not id then return end
		local ct = e.calendarType
		local it = HOL.items[id]
		if not it then
			local title = tostring(e.title or "?")
			it = { id = id, title = title, s = s, e = Epoch(e.endTime) or s }
			if ct == "HOLIDAY" then
				it.kind, it.group = "holiday", "holiday"
				local okH, h = pcall(C.GetHolidayInfo, 0, day, i)
				if okH and type(h) == "table" then
					if type(h.description) == "string" then it.desc = h.description:gsub("\r", "") end
					it.icon = h.texture
				end
			else
				it.kind = "reset"
				it.group = (ct == "RAID_LOCKOUT") and "lockout" or "reset"
				local okR, r = pcall(C.GetRaidInfo, 0, day, i)
				if okR and type(r) == "table" and type(r.name) == "string" then it.raid = r.name end
				it.icon = RESET_ICON
			end
			HOL.items[id] = it
		end
		HOL.days[dn] = HOL.days[dn] or {}
		table.insert(HOL.days[dn], { it = it, seq = e.sequenceType or "", tex = e.iconTexture })
		if not it.icon and e.iconTexture then it.icon = e.iconTexture end
	end)
end

-- read one month (realm calendar month): once with every filter on, then once per filter group to sort
-- holidays into Darkmoon / Weekly / Call to Arms. Filters and the calendar's month are put back after.
function EVC.HolScanMonth(y, m)
	if not CanScan() then return false end
	local C = C_Calendar
	local okB, before = pcall(C.GetMonthInfo, 0)
	local saved = {}
	for _, cv in ipairs(FILTER_CVARS) do
		local okG, v = pcall(GetCVar, cv)
		if okG and v ~= nil then saved[cv] = v end
	end
	local function SetAll(only)
		for _, cv in ipairs(FILTER_CVARS) do pcall(SetCVar, cv, (not only or cv == only) and "1" or "0") end
	end
	local ok = pcall(function()
		SetAll(nil)
		C.SetAbsMonth(m, y)
		if not ReadAll() then error("no month") end
		for group, cv in pairs(GROUP_CVAR) do
			SetAll(cv)
			C.SetAbsMonth(m, y) -- read again with the new filters
			EachEntry(function(_, _, _, e)
				local id = ItemId(e)
				local it = id and HOL.items[id]
				if it and it.kind == "holiday" then it.group = group end
			end)
		end
	end)
	for cv, v in pairs(saved) do pcall(SetCVar, cv, v) end
	if okB and type(before) == "table" and before.month and before.year then pcall(C.SetAbsMonth, before.month, before.year) end
	-- Call to Arms icons once the group is known
	for _, it in pairs(HOL.items) do
		if it.group == "cta" and not it.ctaIcon then it.ctaIcon = CtaIcon(it.title); it.icon = it.ctaIcon end
		if it.kind == "holiday" and not it.icon then it.icon = QUESTION end
	end
	if ok then
		HOL.months[y * 100 + m] = GetTime()
		HOL.stamp = HOL.stamp + 1
		return true
	end
	return false
end

-- make sure the realm months around a range of day numbers are read (called by the Calendar tab)
function EVC.HolPrepare(firstDays, lastDays)
	local y, m = EVC.CivilFromDays(firstDays - 1)
	local y2, m2 = EVC.CivilFromDays(lastDays + 1)
	local n = 0
	while (y < y2 or (y == y2 and m <= m2)) and n < 4 do
		local t = HOL.months[y * 100 + m]
		if not t or GetTime() - t > STALE then EVC.HolScanMonth(y, m) end
		m = m + 1
		if m > 12 then m = 1; y = y + 1 end
		n = n + 1
	end
end

-- the entries on day k (realm calendar day), filtered by the Filters list
function EVC.HolidaysOn(k)
	local out = {}
	for _, x in ipairs(HOL.days[k] or {}) do
		if EVC.CalShows(x.it.group) then out[#out + 1] = x end
	end
	table.sort(out, function(a, b)
		local pa, pb = PRIORITY[a.it.group] or 0, PRIORITY[b.it.group] or 0
		if pa ~= pb then return pa > pb end
		if a.it.kind ~= b.it.kind then return a.it.kind == "holiday" end
		if a.it.s ~= b.it.s then return a.it.s > b.it.s end -- the newer Call to Arms first on changeover day
		return a.it.title < b.it.title
	end)
	return out
end

local function RangeText(it)
	if it.kind == "reset" then return EVC.FmtDayLong(it.s) .. ", " .. EVC.FmtTime(it.s) end
	local a, b = EVC.T(it.s), EVC.T(it.e)
	if a.days == b.days then return EVC.FmtDayLong(it.s) .. ", " .. EVC.FmtTime(it.s) .. " - " .. EVC.FmtTime(it.e) end
	return EVC.FmtDay(it.s) .. " " .. EVC.FmtTime(it.s) .. "  to  " .. EVC.FmtDay(it.e) .. " " .. EVC.FmtTime(it.e)
end

local function ItemTitle(it)
	if it.kind == "reset" then return (it.raid or it.title) .. (it.group == "lockout" and " - your lockout ends" or " resets") end
	return it.title
end

-- "Where" from the game's description text (Darkmoon Faire moves between Thunder Bluff and Elwynn Forest)
local WHERE = {
	"this time at the foot of ([^%.!,]+)", "this time in idyllic ([^%.!,]+)", "this time in ([^%.!,]+)",
	"this time at ([^%.!,]+)", "along the coasts of ([^%.!,]+)", "visiting the cities of ([^%.!,]+)",
}
local function Where(it)
	if it.where ~= nil then return it.where or nil end
	it.where = false
	for _, pat in ipairs(WHERE) do
		local w = it.desc and it.desc:match(pat)
		if w then it.where = w:gsub("%s+$", ""); break end
	end
	return it.where or nil
end

-- short = several items in one tooltip: first paragraph of the description only.
-- Call to Arms, weekly holidays and resets skip the description (it's generic); the "Where" line stays.
function EVC.HolTooltip(tt, it, short)
	tt:AddLine(ItemTitle(it), GOLD[1], GOLD[2], GOLD[3])
	tt:AddLine(RangeText(it) .. " (" .. EVC.TimeLabel() .. ")", 1, 1, 1)
	local w = Where(it)
	if w then tt:AddLine("Where: " .. w, 0.6, 0.85, 1) end
	-- general wording on purpose: no hard numbers until there's more match data (Seth, 2026-12-06)
	if it.group == "cta" then tt:AddLine("Bonus honor and rank points in this battleground this week.", 0.6, 0.85, 1, true) end
	local d = it.desc
	if d and d ~= "" and (it.group == "holiday" or it.group == "darkmoon") then
		if short then d = d:match("^(.-)\n%s*\n") or d end
		tt:AddLine(d, 0.9, 0.82, 0.6, true)
	end
end

-- the day square's hover: every holiday and reset that day (descriptions only when there's just one)
function EVC.HolHasDay(k) return #EVC.HolidaysOn(k) > 0 end
function EVC.HolDayTooltip(tt, k)
	local list = EVC.HolidaysOn(k)
	for i, x in ipairs(list) do
		if i > 1 then tt:AddLine(" ") end
		EVC.HolTooltip(tt, x.it, #list > 1)
	end
	return #list > 0
end

-- ---------- Calendar tab pieces (called from UI.lua's BuildCalendar / RefreshCalendar) ----------
local BADGE = 14
local BANNER_KEEP = 0.36 -- top part of the game's square art that holds the lights / bunting

local function FilterLabel()
	local s = DB().calShow
	local off = 0
	for _, f in ipairs(FILTERS) do if s[f[1]] == false then off = off + 1 end end
	return off == 0 and "Filters" or ("Filters (" .. (#FILTERS - off) .. "/" .. #FILTERS .. ")")
end
EVC.HolFilterLabel = FilterLabel

local function Toggle(kind, btn)
	local s = DB().calShow
	s[kind] = not EVC.CalShows(kind)
	if btn then btn:SetText(FilterLabel()) end
	if EVC.Refresh then EVC.Refresh() end
end

-- the game's own menu (same check boxes as its calendar Filters) when the client has it; our pick list otherwise
local function OpenFilters(btn)
	if MenuUtil and MenuUtil.CreateContextMenu then
		local ok = pcall(MenuUtil.CreateContextMenu, btn, function(_, root)
			for _, f in ipairs(FILTERS) do
				local kind = f[1]
				root:CreateCheckbox(f[2], function() return EVC.CalShows(kind) end, function() Toggle(kind, btn) end)
			end
		end)
		if ok then return end
	end
	local entries = {}
	for _, f in ipairs(FILTERS) do
		entries[#entries + 1] = { text = f[2], value = f[1], checked = EVC.CalShows(f[1]) }
	end
	EVC.ShowPick(btn, entries, function(kind)
		Toggle(kind, btn)
		C_Timer.After(0, function() OpenFilters(btn) end) -- keep the list open to tick more
	end, 190)
end

local function Gradient(t, a1, a2)
	t:SetColorTexture(1, 1, 1, 1)
	local ok = pcall(function() t:SetGradient("VERTICAL", CreateColor(0, 0, 0, a1), CreateColor(0, 0, 0, a2)) end)
	if not ok then t:SetColorTexture(0, 0, 0, (a1 + a2) / 2) end
end

function EVC.HolBuildCalendar(p)
	local K = EVC.UIK
	if not K then return end
	p.showBtn = K.ActionButton(p, "Filters", 110, 24)
	p.showBtn:SetPoint("LEFT", p.today, "RIGHT", 10, 0)
	p.showBtn:SetScript("OnClick", function(self) OpenFilters(self) end)
	-- HookScript keeps the button's own hover look
	p.showBtn:HookScript("OnEnter", function(self)
		GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
		GameTooltip:AddLine("Filters")
		GameTooltip:AddLine("Choose what the calendar shows: guild events, the game's holidays and raid resets.", 1, 1, 1, true)
		GameTooltip:Show()
	end)
	p.showBtn:HookScript("OnLeave", function() GameTooltip:Hide() end)
	for _, cell in ipairs(p.cells) do
		-- painting (start / end / one-day holidays), then a dark wash so the event lines stay readable,
		-- then the banner along the top (lights, bunting). All inside the card's 3 px border.
		cell.hart = cell:CreateTexture(nil, "BACKGROUND", nil, 2)
		cell.hart:SetPoint("TOPLEFT", 3, -3); cell.hart:SetPoint("BOTTOMRIGHT", -3, 3)
		cell.hart:Hide()
		cell.hwash = cell:CreateTexture(nil, "BACKGROUND", nil, 3)
		cell.hwash:SetPoint("TOPLEFT", 3, -3); cell.hwash:SetPoint("BOTTOMRIGHT", -3, 3)
		Gradient(cell.hwash, 0.85, 0.15)
		cell.hwash:Hide()
		-- the banner is the game's piece repeated across the day (2 by default), so it's smaller than the
		-- game's own (Seth, 2026-12-05: full-size lights were too busy). Only its top strip is drawn.
		cell.hbanners = {}
		for i = 1, 4 do
			local t = cell:CreateTexture(nil, "BACKGROUND", nil, 4)
			t:Hide()
			cell.hbanners[i] = t
		end
		-- holiday name on painting days with no guild events (like the game's)
		cell.hname = cell:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
		cell.hname:SetPoint("BOTTOMLEFT", 7, 6) -- right edge set on refresh, left of the day number
		cell.hname:SetJustifyH("LEFT"); cell.hname:SetWordWrap(true)
		cell.hname:SetTextColor(1, 0.92, 0.75)
		cell.hname:Hide()
		-- bottom-left corner icons: weekly holidays (Fishing) and Call to Arms on its first day
		cell.hcorner = {}
		for ci = 1, 2 do
			local b = CreateFrame("Button", nil, cell)
			b:SetSize(16, 16)
			b:SetPoint("BOTTOMLEFT", 6 + (ci - 1) * 19, 5)
			b.tex = b:CreateTexture(nil, "ARTWORK")
			b.tex:SetAllPoints()
			b.tex:SetTexCoord(0.08, 0.92, 0.08, 0.92)
			b:SetScript("OnEnter", function(self)
				if not self.it then return end
				GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
				EVC.HolTooltip(GameTooltip, self.it)
				GameTooltip:Show()
			end)
			b:SetScript("OnLeave", function() GameTooltip:Hide() end)
			b:SetScript("OnMouseUp", function() local f = cell:GetScript("OnMouseUp"); if f then f(cell) end end)
			b:Hide()
			cell.hcorner[ci] = b
		end
		-- small badges left of the day number: Call to Arms on its first day, raid resets
		cell.hbadges = {}
		for i = 1, 2 do
			local b = CreateFrame("Button", nil, cell)
			b:SetSize(BADGE, BADGE)
			b.tex = b:CreateTexture(nil, "ARTWORK")
			b.tex:SetAllPoints()
			b.tex:SetTexCoord(0.08, 0.92, 0.08, 0.92)
			b:SetScript("OnEnter", function(self)
				if not self.it then return end
				GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
				EVC.HolTooltip(GameTooltip, self.it)
				GameTooltip:Show()
			end)
			b:SetScript("OnLeave", function() GameTooltip:Hide() end)
			b:SetScript("OnMouseUp", function() local f = cell:GetScript("OnMouseUp"); if f then f(cell) end end)
			b:Hide()
			cell.hbadges[i] = b
		end
	end
end

-- the game's square art on our wider day squares: full width, a horizontal slice of the height.
-- Banners keep the top (where the lights are); paintings keep the middle.
local function Fit(tex, cell, top)
	local w, h = (cell:GetWidth() or 135) - 6, (cell:GetHeight() or 80) - 6
	local span = ART_TC * math.min(1, h / math.max(1, w))
	local y0 = top and 0 or (ART_TC - span) / 2
	tex:SetTexCoord(0, ART_TC, y0, y0 + span)
end

-- what a day shows: one painting (start / end / one-day), one banner (ongoing), up to 2 badges
local function PickArt(k)
	local paint, banner, badges, corner = nil, nil, {}, {}
	for _, x in ipairs(EVC.HolidaysOn(k)) do
		local g = x.it.group
		if g == "weekly" then
			if #corner < 2 then table.insert(corner, 1, x) end -- weekly first in the corner
		elseif g == "cta" then
			-- bottom-left corner, only on the day it starts (the new one wins on changeover Tuesday)
			if x.seq == "START" and #corner < 2 then corner[#corner + 1] = x end
		elseif x.it.kind == "reset" then
			if #badges < 2 then badges[#badges + 1] = x end
		elseif x.tex then
			if x.seq == "ONGOING" then banner = banner or x else paint = paint or x end
		end
	end
	return paint, banner, badges, corner
end

-- fill a day square's holidays and place its guild event lines; returns how many lines fit
function EVC.HolRefreshCell(cell, k, col, firstDays, lastDays, nEvents)
	cell.hk = k
	if not cell.hart then return 3 end
	local db = DB()
	local paint, banner, badges, corner = PickArt(k)
	local art = db.holArt
	if art and paint then
		cell.hart:SetTexture(paint.tex)
		Fit(cell.hart, cell, false)
		cell.hart:SetAlpha(db.holArtAlpha)
		cell.hart:Show()
		cell.hwash:Show()
	else
		cell.hart:Hide()
		cell.hwash:Hide()
	end
	local tiles = (art and banner) and math.max(1, math.min(4, db.holBannerTiles)) or 0
	local tw = ((cell:GetWidth() or 135) - 6) / math.max(1, tiles)
	for i, t in ipairs(cell.hbanners) do
		if i <= tiles then
			t:SetTexture(banner.tex)
			t:ClearAllPoints()
			t:SetPoint("TOPLEFT", cell, "TOPLEFT", 3 + (i - 1) * tw, -3)
			t:SetSize(tw, tw * BANNER_KEEP)
			t:SetTexCoord(0, ART_TC, 0, ART_TC * BANNER_KEEP)
			t:SetAlpha(db.holBannerAlpha)
			t:Show()
		else
			t:Hide()
		end
	end
	local lastCorner
	for ci, b in ipairs(cell.hcorner) do
		local x = corner[ci]
		if x then
			b.it = x.it
			b.tex:SetTexture(WEEKLY_ICON[Lower(x.it.title)] or x.it.icon or QUESTION)
			b:Show()
			lastCorner = b
		else
			b.it = nil
			b:Hide()
		end
	end
	-- label on painting days with no guild events: "Winter Veil Begins" / "Winter Veil Ends", or the short
	-- name on a one-day holiday (Seth, 2026-12-06: first no text on start days, then "Begins" like "Ends")
	if paint and (nEvents or 0) == 0 then
		if lastCorner then cell.hname:SetPoint("BOTTOMLEFT", lastCorner, "BOTTOMRIGHT", 4, 1) else cell.hname:SetPoint("BOTTOMLEFT", 7, 6) end
		cell.hname:SetPoint("BOTTOMRIGHT", (cell.isToday and cell.todayTag) or cell.num, "BOTTOMLEFT", -4, 0)
		-- "Winter Veil Ends" on the last day, the short name on a one-day holiday (Seth, 2026-12-06)
		local short = SHORT[Lower(paint.it.title)] or paint.it.title
		cell.hname:SetText((paint.seq == "END" and (short .. " Ends")) or (paint.seq == "START" and (short .. " Begins")) or short)
		cell.hname:Show()
	else
		cell.hname:Hide()
	end
	-- badges in the top-right corner (where the day number used to be): raid resets
	local prev
	for i, b in ipairs(cell.hbadges) do
		local x = badges[i]
		if x then
			b.it = x.it
			b.tex:SetTexture(x.it.icon or QUESTION)
			b:ClearAllPoints()
			if prev then b:SetPoint("RIGHT", prev, "LEFT", -2, 0) else b:SetPoint("TOPRIGHT", cell, "TOPRIGHT", -6, -6) end
			prev = b
			b:Show()
		else
			b.it = nil
			b:Hide()
		end
	end
	-- guild event lines start at the top now (the day number moved to the bottom), or just under a banner
	local top = (tiles > 0) and -(3 + tw * BANNER_KEEP + 1) or -6
	for j, b in ipairs(cell.lines or {}) do b:SetPoint("TOPLEFT", 6, top - (j - 1) * 17) end
	local h = cell:GetHeight() or 72
	local fit = math.max(1, math.min(3, math.floor((h + top - 4) / 17)))
	-- a busy day's event lines reach the bottom-left corner: hide the corner icons there (the day's
	-- hover still lists those holidays)
	local shown = math.min(nEvents or 0, fit)
	if shown > 0 and (-top + (shown - 1) * 17 + 16) > (h - 22) then
		for _, b in ipairs(cell.hcorner) do b:Hide() end
	end
	return fit
end

-- ---------- slash: /evc holidays ... ----------
function EVC.HolCommand(arg)
	local db = DB()
	local v = Lower(arg)
	local n = tonumber(v:match("^art%s+(%d+)$") or "")
	local bn = tonumber(v:match("^banner%s+(%d+)$") or "")
	local bt = tonumber(v:match("^banner%s+size%s+(%d)$") or "")
	if v == "art on" or v == "art off" then
		db.holArt = v == "art on"
		EVC.Print("holiday art " .. (db.holArt and "on" or "off") .. ".")
	elseif n then
		db.holArtAlpha = math.max(0.1, math.min(1, n / 100))
		EVC.Print("holiday paintings at " .. math.floor(db.holArtAlpha * 100 + 0.5) .. "%.")
	elseif bt then
		db.holBannerTiles = math.max(1, math.min(4, bt))
		EVC.Print("holiday banners: " .. db.holBannerTiles .. " per day (1 = game size, more = smaller).")
	elseif bn then
		db.holBannerAlpha = math.max(0.1, math.min(1, bn / 100))
		EVC.Print("holiday banners at " .. math.floor(db.holBannerAlpha * 100 + 0.5) .. "%.")
	elseif v == "rescan" then
		HOL.items, HOL.days, HOL.months = {}, {}, {}
		HOL.stamp = HOL.stamp + 1
		EVC.Print("holidays: cleared, they're read again the next time the Calendar tab draws.")
	else
		local count, months = 0, 0
		for _ in pairs(HOL.items) do count = count + 1 end
		for _ in pairs(HOL.months) do months = months + 1 end
		EVC.Print(string.format("holidays: %d read from %d months; art %s, paintings %d%%, banners %d%% x%d. (/evc holidays art on|off|<10-100>, banner <10-100>, banner size 1-4, rescan)",
			count, months, db.holArt and "on" or "off", math.floor(db.holArtAlpha * 100 + 0.5), math.floor(db.holBannerAlpha * 100 + 0.5), db.holBannerTiles))
	end
	if EVC.Refresh then EVC.Refresh() end
end
