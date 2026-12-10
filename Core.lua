-- EverCalendar: core namespace, saved data, names, time math, events and slash commands.
local ADDON, ns = ...
local EVC = {}
ns.EVC = EVC
_G.EverCalendar = EVC

EVC.ADDON = ADDON
EVC.PREFIX = "EVC1"      -- addon message prefix (bump the number if the wire format ever breaks)
EVC.WEEK = 7 * 86400
EVC.DAY = 86400
-- Attendance tracking is built but switched off for now (the guild doesn't need it yet).
-- Set to true to turn recording + the P/L/A/B letters back on.
EVC.ATTENDANCE = false

local DEFAULTS = {
	accountId = nil,     -- one id per account: links all your characters to one player
	chars = {},          -- [fullName] = { class, level, guild, specRoles = { [group] = role } }
	guilds = {},         -- [guildKey] = { recs = {}, log = {}, maxMod = 0 }
	minimap = { angle = 160, hide = false },
	timeMode = "server", -- times on screen: "server" (realm clock, the default) or "local" (your computer's clock)
	skin = "tavern",     -- window look: "tavern" (default), "simple" or "classic" (/evc skin <look>, then /reload)
	seenRoles = {},      -- [evId] = "R:H" last slot/role you were told about (move notices)
	attWork = {},        -- attendance being recorded: [evId] = { ... }
	realmOffset = nil,   -- last known realm time offset (seconds), fallback when GetGameTime is odd
	point = nil,
}

local function Merge(dst, src)
	for k, v in pairs(src) do
		if dst[k] == nil then
			if type(v) == "table" then dst[k] = {}; Merge(dst[k], v) else dst[k] = v end
		elseif type(v) == "table" and type(dst[k]) == "table" then
			Merge(dst[k], v)
		end
	end
end

-- ---------- data version + migrations (same rules as EverBGStats) ----------
-- Bump DATA_VERSION whenever stored data changes shape and add MIGRATIONS[n].
-- Never rename the addon folder or EverCalendarDB.
EVC.DATA_VERSION = 1
local MIGRATIONS = {
	[1] = function(db) end, -- first versioned format
}

local function Migrate(db)
	local from = db.version or 0
	if from > EVC.DATA_VERSION then
		EVC.Print("|cffff6060your saved data is from a newer version of EverCalendar - please update the addon.|r")
		return
	end
	for v = from + 1, EVC.DATA_VERSION do
		local fn = MIGRATIONS[v]
		if fn then
			local ok, err = pcall(fn, db)
			if not ok then
				EVC.Print("|cffff6060data upgrade to version " .. v .. " failed: " .. tostring(err) .. "|r")
				return
			end
		end
		db.version = v
	end
end

function EVC.InitDB()
	EverCalendarDB = EverCalendarDB or {}
	Merge(EverCalendarDB, DEFAULTS)
	EVC.db = EverCalendarDB
	Migrate(EverCalendarDB)
	-- tavern became the default look (2026-12-03): move everyone still on the old default over, once
	if not EVC.db.skinV then
		if EVC.db.skin == "classic" then EVC.db.skin = "tavern" end
		EVC.db.skinV = 2
	end
	if not EVC.db.accountId then
		EVC.db.accountId = string.format("p%04x%04x%04x", math.random(0, 65535), math.random(0, 65535), math.random(0, 65535))
	end
end

-- ---------- printing / helpers ----------
local PREFIX = "|cffe8b04bEverCalendar|r: "
function EVC.Print(msg) print(PREFIX .. tostring(msg)) end
function EVC.Debug(msg) if EVC.debug then EVC.Print("|cff8080ff" .. tostring(msg) .. "|r") end end

function EVC.IsSecret(v)
	if not issecretvalue then return false end
	local ok, s = pcall(issecretvalue, v)
	return ok and s or false
end

function EVC.Copy(t)
	if type(t) ~= "table" then return t end
	local c = {}
	for k, v in pairs(t) do c[k] = EVC.Copy(v) end
	return c
end

-- strip characters that would break chat or our own text ("|" starts WoW escape codes)
-- raid notes: keep line breaks, drop "|" (chat escape codes) and other control characters
EVC.NOTE_MAX = 400
function EVC.CleanNote(s)
	if type(s) ~= "string" then return "" end
	s = s:gsub("|", "/"):gsub("\r", ""):gsub("[%z\1-\9\11-\31]", ""):gsub("\n\n\n+", "\n\n")
	s = s:gsub("^%s+", ""):gsub("%s+$", "")
	if #s > EVC.NOTE_MAX then s = s:sub(1, EVC.NOTE_MAX) end
	return s
end

function EVC.Clean(s, max)
	if type(s) ~= "string" then return "" end
	s = s:gsub("|", "/"):gsub("[%c]", ""):gsub("^%s+", ""):gsub("%s+$", "")
	if max and #s > max then s = s:sub(1, max) end
	return s
end

-- ---------- names ----------
-- Canonical character name is "Name-Realm". Forever shows the realm like a surname
-- ("Neving Flintspring"), so for display the hyphen becomes a space.
function EVC.MyRealm()
	local r = GetNormalizedRealmName and GetNormalizedRealmName()
	if not r or r == "" then r = GetRealmName and GetRealmName() or "" end
	return (r:gsub("%s", ""))
end

function EVC.Full(name, realm)
	if type(name) ~= "string" or name == "" or EVC.IsSecret(name) then return nil end
	if realm and realm ~= "" then return name .. "-" .. realm:gsub("%s", "") end
	if name:find("-", 1, true) then return name end
	if name:find(" ", 1, true) then return (name:gsub(" ", "-", 1)) end
	local my = EVC.MyRealm()
	if my ~= "" then return name .. "-" .. my end
	return name
end

function EVC.Key(name)
	if not name then return "" end
	return (EVC.Full(name) or name):lower()
end

function EVC.Short(name)
	if not name then return "?" end
	return name:match("^([^%-%s]+)") or name
end

function EVC.Display(name)
	if not name then return "?" end
	return (name:gsub("%-", " ", 1))
end

function EVC.Me()
	if EVC.demo then return EVC.demo.me end
	if not EVC.meName then
		local n, r
		if UnitFullName then n, r = UnitFullName("player") end
		if not n then n = UnitName("player") end
		EVC.meName = EVC.Full(n, r)
	end
	return EVC.meName
end

function EVC.MyClass()
	local _, token = UnitClass("player")
	return token
end

-- ---------- colors ----------
function EVC.ClassColor(token)
	local c = token and RAID_CLASS_COLORS and RAID_CLASS_COLORS[token]
	if c then return c.r, c.g, c.b end
	return 0.8, 0.8, 0.8
end

function EVC.ClassText(token, text)
	local r, g, b = EVC.ClassColor(token)
	return string.format("|cff%02x%02x%02x%s|r", r * 255, g * 255, b * 255, text or token or "?")
end

-- ---------- time ----------
-- Everyone agrees on epoch seconds (GetServerTime). Raids are scheduled in realm ("server") time,
-- shown to each player in their own computer's time zone.
function EVC.Now()
	if EVC.demo and EVC.demo.now then return EVC.demo.now end
	return (GetServerTime and GetServerTime()) or time()
end

-- civil date <-> day number (days since 1970-01-01), no time zones involved
function EVC.DaysFromCivil(y, m, d)
	if m <= 2 then y = y - 1 end
	local era = math.floor(y / 400)
	local yoe = y - era * 400
	local mp = (m + 9) % 12
	local doy = math.floor((153 * mp + 2) / 5) + d - 1
	local doe = yoe * 365 + math.floor(yoe / 4) - math.floor(yoe / 100) + doy
	return era * 146097 + doe - 719468
end

function EVC.CivilFromDays(z)
	z = z + 719468
	local era = math.floor(z / 146097)
	local doe = z - era * 146097
	local yoe = math.floor((doe - math.floor(doe / 1460) + math.floor(doe / 36524) - math.floor(doe / 146096)) / 365)
	local y = yoe + era * 400
	local doy = doe - (365 * yoe + math.floor(yoe / 4) - math.floor(yoe / 100))
	local mp = math.floor((5 * doy + 2) / 153)
	local d = doy - math.floor((153 * mp + 2) / 5) + 1
	local m = mp < 10 and mp + 3 or mp - 9
	if m <= 2 then y = y + 1 end
	return y, m, d
end

-- 1 = Sunday ... 7 = Saturday (same as date("*t").wday)
function EVC.WeekdayOfDays(z) return ((z + 4) % 7) + 1 end

-- Realm time offset from UTC in seconds, from the realm clock (GetGameTime), rounded to 15 minutes.
function EVC.RealmOffset()
	if EVC.demo then return EVC.demo.offset or 0 end
	local h, m
	if GetGameTime then h, m = GetGameTime() end
	if type(h) == "number" and type(m) == "number" and not EVC.IsSecret(h) then
		local utcMin = math.floor(EVC.Now() / 60) % 1440
		local diff = (h * 60 + m) - utcMin
		if diff >= 720 then diff = diff - 1440 elseif diff < -720 then diff = diff + 1440 end
		local off = math.floor(diff / 15 + 0.5) * 15 * 60
		if EVC.db then EVC.db.realmOffset = off end
		return off
	end
	return (EVC.db and EVC.db.realmOffset) or 0
end

-- epoch -> realm date parts
function EVC.RealmDate(epoch)
	local t = epoch + EVC.RealmOffset()
	local days = math.floor(t / 86400)
	local y, m, d = EVC.CivilFromDays(days)
	local sec = t - days * 86400
	return { year = y, month = m, day = d, hour = math.floor(sec / 3600), min = math.floor((sec % 3600) / 60),
		wday = EVC.WeekdayOfDays(days), days = days }
end

-- realm wall clock -> epoch
function EVC.RealmEpoch(y, m, d, h, mi)
	return EVC.DaysFromCivil(y, m, d) * 86400 + (h or 0) * 3600 + (mi or 0) * 60 - EVC.RealmOffset()
end

function EVC.DateKey(y, m, d) return string.format("%04d%02d%02d", y, m, d) end

local function Clock(h, m)
	-- Settings > Clock: 24-hour times (db.clock24)
	if EVC.db and EVC.db.clock24 then return string.format("%d:%02d", h, m) end
	local ap = h >= 12 and "PM" or "AM"
	local hh = h % 12
	if hh == 0 then hh = 12 end
	return string.format("%d:%02d %s", hh, m, ap)
end
EVC.Clock = Clock

local WDAY = { "Sun", "Mon", "Tue", "Wed", "Thu", "Fri", "Sat" }
EVC.WDAY = WDAY
EVC.WDAY_LONG = { "Sunday", "Monday", "Tuesday", "Wednesday", "Thursday", "Friday", "Saturday" }
EVC.MONTH = { "Jan", "Feb", "Mar", "Apr", "May", "Jun", "Jul", "Aug", "Sep", "Oct", "Nov", "Dec" }
EVC.MONTH_LONG = { "January", "February", "March", "April", "May", "June", "July", "August", "September", "October", "November", "December" }

-- Everything on screen uses one clock: server time by default, or your own computer's clock
-- if you pick "local" (/evc time). Chat replies always use server time.
function EVC.LocalMode() return EVC.db and EVC.db.timeMode == "local" end
function EVC.TimeLabel() return EVC.LocalMode() and "your time" or "server time" end

-- date parts in the chosen clock: year, month, day, hour, min, wday (1 = Sun), days (day number)
function EVC.T(epoch)
	if EVC.LocalMode() then
		local t = date("*t", epoch)
		return { year = t.year, month = t.month, day = t.day, hour = t.hour, min = t.min, wday = t.wday,
			days = EVC.DaysFromCivil(t.year, t.month, t.day) }
	end
	return EVC.RealmDate(epoch)
end

function EVC.FmtTime(epoch)
	local t = EVC.T(epoch)
	return Clock(t.hour, t.min)
end
function EVC.FmtDay(epoch)
	local t = EVC.T(epoch)
	return WDAY[t.wday] .. " " .. EVC.MONTH[t.month] .. " " .. t.day
end
function EVC.FmtDayLong(epoch)
	local t = EVC.T(epoch)
	return EVC.WDAY_LONG[t.wday] .. ", " .. EVC.MONTH_LONG[t.month] .. " " .. t.day
end
-- the other clock, for "(your time 8:00 PM)" hints; nil when both clocks agree
function EVC.OtherClock(epoch)
	local s = EVC.RealmDate(epoch)
	local l = date("*t", epoch)
	if s.hour == l.hour and s.min == l.min then return nil end
	if EVC.LocalMode() then return "server " .. WDAY[s.wday] .. " " .. Clock(s.hour, s.min) end
	return "your time " .. WDAY[l.wday] .. " " .. Clock(l.hour, l.min)
end

-- realm time, used in chat replies so everyone reads the same clock
local MON = { "Jan", "Feb", "Mar", "Apr", "May", "Jun", "Jul", "Aug", "Sep", "Oct", "Nov", "Dec" }
-- realm (server) calendar date as "Fri Nov 27"
function EVC.FmtRealmDate(epoch)
	local r = EVC.RealmDate(epoch)
	return WDAY[r.wday] .. " " .. MON[r.month] .. " " .. r.day
end

function EVC.FmtServer(epoch)
	local r = EVC.RealmDate(epoch)
	return WDAY[r.wday] .. " " .. Clock(r.hour, r.min)
end

function EVC.Dur(min)
	if not min then return "-" end
	local h, m = math.floor(min / 60), min % 60
	if h > 0 and m > 0 then return string.format("%dh %dm", h, m) end
	if h > 0 then return h .. "h" end
	return m .. "m"
end

-- ---------- events ----------
local frame = CreateFrame("Frame")
EVC.frame = frame
local handlers = {}
function EVC.On(event, fn)
	if not handlers[event] then
		handlers[event] = {}
		pcall(frame.RegisterEvent, frame, event) -- some events don't exist on every client
	end
	table.insert(handlers[event], fn)
end
frame:SetScript("OnEvent", function(_, event, ...)
	for _, fn in ipairs(handlers[event] or {}) do
		local ok, err = pcall(fn, event, ...)
		if not ok and EVC.debug then EVC.Print("|cffff6060" .. event .. ": " .. tostring(err) .. "|r") end
	end
end)

-- something changed: refresh what's on screen (debounced)
local refreshQueued = false
function EVC.Changed()
	EVC.indexDirty = true
	if refreshQueued then return end
	refreshQueued = true
	C_Timer.After(0.15, function()
		refreshQueued = false
		if EVC.Refresh then EVC.Refresh() end
		if EVC.UpdateMinimap then EVC.UpdateMinimap() end
		if EVC.CheckMoves then EVC.CheckMoves() end
		if EVC.AddPlayerPopRefresh then EVC.AddPlayerPopRefresh() end
	end)
end

-- each startup step runs on its own, so one failing step can't stop the rest (e.g. the minimap button),
-- and any failure is always printed
EVC.On("PLAYER_LOGIN", function()
	local steps = {
		{ "saved data", EVC.InitDB }, { "data", EVC.DataInit }, { "sync", EVC.SyncInit },
		{ "raid", EVC.RaidInit }, { "game calendar", EVC.GameInit }, { "minimap button", EVC.BuildMinimap },
	}
	for _, s in ipairs(steps) do
		if s[2] then
			local ok, err = pcall(s[2])
			if not ok then EVC.Print("|cffff6060startup problem (" .. s[1] .. "): " .. tostring(err) .. "|r") end
		end
	end
	if not (EVC.db and EVC.db.chatNotices == false) then EVC.Print("loaded. Type |cffe8b04b/evc|r to open, |cffe8b04b/evc demo|r to try it with made-up data.") end
end)

-- ---------- slash ----------
SLASH_EVERCALENDAR1 = "/evc"
SLASH_EVERCALENDAR2 = "/evercalendar"
SlashCmdList.EVERCALENDAR = function(msg)
	msg = msg or ""
	local cmd, arg = msg:match("^(%S*)%s*(.-)$")
	cmd = (cmd or ""):lower()
	if cmd == "" then EVC.Toggle()
	elseif cmd == "upcoming" or cmd == "list" then EVC.Show("upcoming")
	elseif cmd == "calendar" or cmd == "cal" then EVC.Show("calendar")
	elseif cmd == "officer" then EVC.Show("officer")
	elseif cmd == "demo" then
		if arg:lower() == "news" then
			-- demo on (without opening the window) if it isn't already
			if not EVC.demo then EVC.ToggleDemo(true) end
			-- flag a few demo events again without opening the window (to see the minimap diamond)
			if EVC.SeenDemoSeed then EVC.SeenDemoSeed() end
			if EVC.UpdateMinimap then EVC.UpdateMinimap() end
			EVC.Print(string.format("demo: %d events flagged as new / changed again - %s.", EVC.SeenCount and EVC.SeenCount() or 0,
				EVC.MinimapDiamondState and EVC.MinimapDiamondState() or "check the minimap button"))
		else
			EVC.ToggleDemo()
		end
	elseif cmd == "sync" then
		if EVC.SendHello then EVC.SendHello(true) end
	elseif cmd == "settings" or cmd == "options" or cmd == "config" then
		if EVC.Show then EVC.Show("settings") end
	elseif cmd == "help" or cmd == "commands" then
		EVC.Print("commands: /evc (open), upcoming, calendar, officer, settings, demo, sync, holidays, time server|local, skin tavern|simple|classic, banner, wall, decor, margins, minimap, calstatus, status, debug")
	elseif cmd == "holidays" or cmd == "holiday" then
		if EVC.HolCommand then EVC.HolCommand(arg) end
	elseif cmd == "time" then
		local v = arg:lower()
		if v == "server" or v == "local" then EVC.db.timeMode = v end
		EVC.Print("times are shown in " .. EVC.TimeLabel() .. " (/evc time server|local)")
		if EVC.Refresh then EVC.Refresh() end
	elseif cmd == "skin" or cmd == "look" then
		local v = arg:lower()
		if v == "tavern" or v == "simple" or v == "classic" then
			if EVC.db.skin == v then
				EVC.Print("already using the " .. v .. " look.")
			else
				EVC.db.skin = v
				EVC.Print("switched to the " .. v .. " look. Type |cffe8b04b/reload|r to see it.")
			end
		else
			EVC.Print("window look: " .. (EVC.db.skin or "tavern") .. "  (/evc skin tavern | simple | classic, then /reload)")
		end
	elseif cmd == "banner" then
		-- tavern look: Seth's banner art (default) or Blizzard's Guild & Communities banner
		local v = arg:lower()
		local sz, ex, ey = v:match("^emblem%s+(%d+)%s*(%d*)%s*(%d*)$")
		local bsz = v:match("^size%s+(%d+)$")
		if v == "size reset" then
			EVC.db.bannerWidth = nil
			if EVC.ApplyLayout then EVC.ApplyLayout() end
			EVC.Print("banner back to the default size.")
			return
		elseif bsz then
			-- on-screen width of the banner art in pixels (height follows)
			EVC.db.bannerWidth = math.max(80, math.min(400, tonumber(bsz)))
			if EVC.ApplyLayout then EVC.ApplyLayout() end
			EVC.Print("banner width: " .. EVC.db.bannerWidth .. "  (/evc banner size <width> | size reset)")
			return
		end
		if v == "emblem reset" then
			EVC.db.bannerEmb = nil
			if EVC.ApplyLayout then EVC.ApplyLayout() end
			EVC.Print("banner emblem back to the default size and spot.")
			return
		elseif sz then
			-- size = % of the banner's width; x / y = % from the banner's left / top (center of the emblem)
			local cur = EVC.db.bannerEmb or (EVC.BAN and EVC.BAN.EMB) or { 0.5, 0.39, 0.53 }
			EVC.db.bannerEmb = { ex ~= "" and tonumber(ex) / 100 or cur[1], ey ~= "" and tonumber(ey) / 100 or cur[2], tonumber(sz) / 100 }
			if EVC.ApplyLayout then EVC.ApplyLayout() end
			local e = EVC.db.bannerEmb
			EVC.Print(string.format("banner emblem: size %d%%, x %d%%, y %d%%  (/evc banner emblem <size> [x] [y] | emblem reset)", e[3] * 100, e[1] * 100, e[2] * 100))
			return
		end
		if v == "blizzard" or v == "custom" then
			EVC.db.bannerStyle = v
			if EVC.ApplyLayout then EVC.ApplyLayout() end
			if EVC.Refresh then EVC.Refresh() end
		end
		EVC.Print("guild banner: " .. (EVC.db.bannerStyle == "blizzard" and "blizzard" or "custom") .. "  (/evc banner custom | blizzard | size <width> | emblem <size> [x] [y])")
	elseif cmd == "decor" then
		-- tavern props around the window (Decor.lua)
		local a, b = arg:lower():match("^(%S*)%s*(%S*)")
		if a == "on" or a == "off" then
			EVC.db.decor = (a == "on")
		elseif a == "still" or a == "moving" then
			EVC.db.decorStill = (a == "still") or nil
			if EVC.DecorMotion then EVC.DecorMotion() end
		elseif a == "front" or a == "back" then
			EVC.db.decorFront = (a == "front")
		elseif a == "window" then
			if b == "day" or b == "night" then EVC.db.decorWindow = b
			elseif b == "auto" then EVC.db.decorWindow = nil end
			local day = EVC.DecorWindowNow and EVC.DecorWindowNow()
			local h, m = GetGameTime()
			EVC.Print(string.format("window: %s (%s; game time %d:%02d)  (/evc decor window day | night | auto)", day and "day" or "night", EVC.db.decorWindow or "auto", h, m))
		end
		if EVC.ApplyLayout then EVC.ApplyLayout() end
		if a ~= "window" then
			EVC.Print("tavern decor: " .. (EVC.db.decor ~= false and "on" or "off") .. ", " .. (EVC.db.decorFront and "sword in front of the cards too" or "sword behind the cards") .. ", animations " .. (EVC.db.decorStill and "off" or "on") .. "  (/evc decor on | off | still | moving | front | back | window day|night|auto)")
			if EVC.zzzInfo then EVC.Print(EVC.zzzInfo) end
		end
	elseif cmd == "wall" then
		-- tavern look: Seth's plank wall background (default) or the older wood grid
		local v = arg:lower()
		local pct = tonumber(v)
		if v == "on" or v == "off" then
			EVC.db.wall = (v == "on")
		elseif pct then
			-- brightness of the planks, 10-100 (default 45)
			EVC.db.wallBright = math.max(10, math.min(100, pct))
		elseif v == "reset" then
			EVC.db.wallBright = nil
		end
		if EVC.ApplyLayout then EVC.ApplyLayout() end
		EVC.Print("plank wall background: " .. (EVC.db.wall ~= false and "on" or "off") .. ", brightness " .. (EVC.db.wallBright or 45) .. "%  (/evc wall on | off | <10-100> | reset)")
	elseif cmd == "margins" or cmd == "margin" then
		-- tavern look: room around the content for art (left, right, bottom), live
		local a = arg:lower()
		local m = EVC.db.margins or { l = EVC.MARGIN_DEFAULT.l, r = EVC.MARGIN_DEFAULT.r, b = EVC.MARGIN_DEFAULT.b }
		if a == "guide" then
			EVC.db.marginGuide = not EVC.db.marginGuide
			EVC.Print("margin guide " .. (EVC.db.marginGuide and "on" or "off") .. ".")
		elseif a == "reset" then
			EVC.db.margins = nil
			m = EVC.MARGIN_DEFAULT
			EVC.Print("margins back to the default.")
		elseif a ~= "" then
			local l, r, b = a:match("^(%d+)%s+(%d+)%s+(%d+)$")
			local one = a:match("^(%d+)$")
			if one then l, r, b = one, one, one end
			if l then
				m = { l = math.min(tonumber(l), 400), r = math.min(tonumber(r), 400), b = math.min(tonumber(b), 400) }
				EVC.db.margins = m
			else
				EVC.Print("use: /evc margins <left> <right> <bottom>  (or one number for all, reset, guide)")
				return
			end
		end
		if EVC.db.skin ~= "tavern" then EVC.Print("margins only apply to the tavern look (/evc skin tavern).") end
		EVC.Print(string.format("margins: left %d, right %d, bottom %d.  /evc margins <left> <right> <bottom> | reset | guide", m.l, m.r, m.b))
		if EVC.ApplyLayout then EVC.ApplyLayout() end
		if EVC.Refresh then EVC.Refresh() end
	elseif cmd == "minimap" then
		if EVC.ToggleMinimap then
			EVC.Print(EVC.ToggleMinimap() and "minimap button hidden (/evc minimap shows it again)." or "minimap button shown.")
		end
	elseif cmd == "calstatus" then
		if EVC.GameStatusReport then EVC.GameStatusReport() end
	elseif cmd == "status" then
		if EVC.Status then EVC.Status() end
	elseif cmd == "debug" then
		EVC.debug = not EVC.debug
		EVC.Print("debug " .. (EVC.debug and "on" or "off"))
	else
		EVC.Print("commands: /evc (open), upcoming, calendar, officer, demo, sync, time server|local, skin tavern|simple|classic, banner, wall, decor, margins, minimap, calstatus, status, debug")
	end
end
