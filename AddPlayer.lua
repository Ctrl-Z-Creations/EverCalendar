-- EverCalendar: Add Player window (2026-12-09). Officers, Raid Leader ranks and the night's leader can
-- put a guild member on one night by hand, or add a guest from outside the guild. This night only.
--   Guild tab: search the guild roster, pick a role (or "? Not sure"), Add.
--   Guest tab: recent guests (shared with the guild's officers), or a new guest: name, class, note, role.
-- Data lives in Data.lua (EVC.AddMember, EVC.AddGuest, EVC.RecentGuests). Built from UI.lua's helpers
-- (EVC.UIKit), since UI.lua is close to Lua's 200 file-level locals.
local _, ns = ...
local EVC = ns.EVC

local ROWS, ROW_H = 10, 22
local CLASSES = { "WARRIOR", "PALADIN", "DRUID", "PRIEST", "SHAMAN", "ROGUE", "MAGE", "WARLOCK", "HUNTER" }
local STATUS = { raid = "Going", bench = "On the bench", tent = "Tentative", decl = "Declined" }

local P -- the window

local function ClassName(cl)
	return (LOCALIZED_CLASS_NAMES_MALE and LOCALIZED_CLASS_NAMES_MALE[cl]) or (cl and (cl:sub(1, 1) .. cl:sub(2):lower())) or "?"
end

-- who already has an answer for this night (addon or game calendar), by player id and character
local function Answered(ev)
	local byPl, byCh = {}, {}
	local r = EVC.RosterFor(ev)
	local function mark(list, what)
		for _, p in ipairs(list or {}) do
			if p.pl then byPl[p.pl] = what end
			if p.ch then byCh[EVC.Key(p.ch)] = what end
		end
	end
	for _, R in ipairs(EVC.ROLES) do mark(r.raid[R], STATUS.raid) end
	mark(r.going, STATUS.raid)
	mark(r.bench, STATUS.bench)
	mark(r.tent, STATUS.tent)
	mark(r.decl, STATUS.decl)
	return byPl, byCh
end

-- role pills: the class's roles, plus "? Not sure" when it has more than one
local function SetRoles(row, class, pick)
	local roles = class and EVC.ClassRoles(class) or {}
	local opts = {}
	for _, R in ipairs(roles) do opts[#opts + 1] = R end
	if #roles > 1 then opts[#opts + 1] = "?" end
	if #roles == 1 then pick = roles[1] end
	row.pick = pick
	local x = 0
	for i, b in ipairs(row.btns) do
		local v = opts[i]
		b.value = v
		if v then
			b.text:SetText(v == "?" and "? Not sure" or EVC.ROLE_NAME[v])
			b:SetWidth(v == "?" and 92 or 68)
			b:ClearAllPoints()
			b:SetPoint("LEFT", row.label, "RIGHT", 10 + x, 0)
			x = x + b:GetWidth() + 6
			b:SetActive(pick == v)
			b:Show()
		else
			b:Hide()
		end
	end
	row.label:SetShown(#opts > 0)
end

local function RoleRow(parent, K, x, y, onPick)
	local row = { btns = {} }
	row.label = K.Text(parent, "GameFontHighlightSmall", K.DIM[1], K.DIM[2], K.DIM[3])
	row.label:SetPoint("TOPLEFT", x, y)
	row.label:SetText("Plays")
	for i = 1, 4 do
		local b = K.FilterButton(parent, "", 72, 22)
		b:SetScript("OnClick", function(self)
			row.pick = self.value
			for _, o in ipairs(row.btns) do o:SetActive(o.value == row.pick) end
			if onPick then onPick() end
		end)
		b:Hide()
		row.btns[i] = b
	end
	return row
end

-- ---------- Guild tab ----------
local function GuildList()
	local ev = P.ev
	local byPl, byCh = Answered(ev)
	local q = (P.search:GetText() or ""):lower():gsub("^%s+", ""):gsub("%s+$", "")
	-- a level ("60") or a level range ("50-60", "50+") searches by level
	local lvlLo, lvlHi
	local a, b = q:match("^(%d+)%s*%-%s*(%d+)$")
	if a then lvlLo, lvlHi = math.min(tonumber(a), tonumber(b)), math.max(tonumber(a), tonumber(b))
	elseif q:match("^%d+%+$") then lvlLo, lvlHi = tonumber(q:match("^(%d+)")), 1000
	elseif q:match("^%d+$") then lvlLo = tonumber(q); lvlHi = lvlLo end
	local list = {}
	for _, m in pairs(EVC.Roster() or {}) do
		if type(m) == "table" and m.name then
			local cname = ClassName(m.class):lower()
			local hit
			if q == "" then hit = true
			elseif lvlLo then hit = type(m.level) == "number" and m.level >= lvlLo and m.level <= lvlHi
			else hit = m.name:lower():find(q, 1, true) or cname:find(q, 1, true) or (m.rankName or ""):lower():find(q, 1, true) end
			if hit then
				local st = byCh[EVC.Key(m.name)] or byPl[EVC.PlayerOf(m.name)]
				list[#list + 1] = { name = m.name, class = m.class, level = m.level, rank = m.rankName, online = m.online, status = st }
			end
		end
	end
	-- not answered first, online first, then by name
	table.sort(list, function(a, b)
		if (a.status and 1 or 0) ~= (b.status and 1 or 0) then return not a.status end
		if (a.online and 1 or 0) ~= (b.online and 1 or 0) then return a.online end
		return a.name:lower() < b.name:lower()
	end)
	return list
end

local function RefreshGuild()
	local list = GuildList()
	P.glist = list
	P.goffset = math.max(0, math.min(P.goffset or 0, #list - ROWS))
	P.gbar:Update(P.goffset, #list, ROWS)
	for i, row in ipairs(P.grows) do
		local m = list[i + P.goffset]
		row.m = m
		if m then
			row.name:SetText(EVC.ClassText(m.class, EVC.Display(m.name)))
			row.level:SetText(m.level and tostring(m.level) or "")
			row.rank:SetText(m.rank or "")
			row.st:SetText(m.status or "-")
			if m.online then row.dot:SetColorTexture(0.3, 0.9, 0.35, 1) else row.dot:SetColorTexture(0.4, 0.38, 0.35, 1) end
			row:SetAlpha(m.status and 0.45 or 1)
			row.sel:SetShown(P.gsel and P.gsel.name == m.name)
			row:Show()
		else
			row:Hide()
		end
	end
	P.gempty:SetShown(#list == 0)
	local m = P.gsel
	if m then
		P.gpick:SetText(EVC.ClassText(m.class, EVC.Display(m.name)) .. "   |cff999999" .. ClassName(m.class) .. " - level " .. (m.level or "?") .. "|r")
	else
		P.gpick:SetText("|cff999999Click a name in the list above.|r")
	end
	SetRoles(P.groles, m and m.class, P.groles.pick)
	P.gadd:SetEnabledLook(m and P.groles.pick and true or false)
end

local function AddSelectedMember()
	local m = P.gsel
	if not (m and P.groles.pick) then return end
	local r, why = EVC.AddMember(P.ev, m.name, m.class, P.groles.pick)
	if r then
		EVC.Print("added " .. EVC.Display(m.name) .. " to " .. EVC.EvName(P.ev) .. " (" .. EVC.FmtDay(P.ev.start) .. ").")
		P.gsel = nil
		P.groles.pick = nil
	else
		EVC.Print("couldn't add " .. EVC.Display(m.name) .. (why and (": " .. why) or "") .. ".")
	end
	RefreshGuild()
end

-- ---------- Guest tab ----------
-- where a new guest will land, in words
local function GuestHint(class, pick)
	if not class then return "" end
	local roles = EVC.ClassRoles(class)
	local ev = P.ev
	if not ev.roles then return "Guests count as going, like anyone who signs up." end
	local r = EVC.RosterFor(ev)
	local function room(R)
		local n = math.max(0, (r.targets[R] or 0) - (r.count[R] or 0))
		if r.total >= r.size then n = 0 end
		return n
	end
	local function slotLine(R)
		local n = room(R)
		local name = EVC.ROLE_NAME[R]
		if n > 0 then return "Goes into " .. EVC.ROLE_PLURAL[R] .. " (" .. n .. " " .. name .. " slot" .. (n == 1 and "" or "s") .. " open)." end
		return EVC.ROLE_PLURAL[R] .. " are full, so they go on the bench."
	end
	if #roles == 1 then
		return ClassName(class) .. "s only play " .. EVC.ROLE_NAME[roles[1]] .. ". " .. slotLine(roles[1])
	end
	if pick == "?" then return "Not sure: they go on the bench. Right-click them there to move them into a role." end
	if pick then return slotLine(pick) end
	return "Pick their role: they go into it if a slot is open, otherwise on the bench. ? Not sure puts them on the bench."
end

local function RefreshGuest()
	local recent = EVC.RecentGuests()
	local byPl = Answered(P.ev)
	P.recent = recent
	for i, row in ipairs(P.rrows) do
		local g = recent[i]
		row.g = g
		if g then
			row.name:SetText(EVC.ClassText(g.cl, EVC.Display(g.name)))
			row.info:SetText(ClassName(g.cl) .. (g.note and ("  -  " .. g.note) or ""))
			local on = byPl["g:" .. EVC.Key(g.name)]
			row.add:SetText(on and "Added" or "Add")
			row.add:SetEnabledLook(not on)
			row:Show()
		else
			row:Hide()
		end
	end
	P.rempty:SetShown(#recent == 0)
	-- no guests saved yet: no Recent guests box, New guest moves up
	local has = #recent > 0
	P.rlabel:SetShown(has); P.rbox:SetShown(has)
	P.nlabel:ClearAllPoints(); P.nlabel:SetPoint("TOPLEFT", 24, has and -146 or -2)
	P.form:ClearAllPoints(); P.form:SetPoint("TOPLEFT", 18, has and -162 or -18)
	local cl = P.class
	P.classBtn.text:SetText(cl and EVC.ClassText(cl, ClassName(cl)) or "Pick a class")
	SetRoles(P.uroles, cl, P.uroles.pick)
	P.uhint:SetText(GuestHint(cl, P.uroles.pick))
	local name = (P.uname:GetText() or ""):gsub("^%s+", "")
	P.uadd:SetEnabledLook(name ~= "" and cl and (P.uroles.pick or #EVC.ClassRoles(cl) == 1) and true or false)
end

local function AddGuest(name, class, pref, note)
	local r, why = EVC.AddGuest(P.ev, name, class, pref, note)
	if r then
		EVC.Print("added guest " .. EVC.Display(r.ch) .. " to " .. EVC.EvName(P.ev) .. " (" .. EVC.FmtDay(P.ev.start) .. ").")
		P.uerr:SetText("")
		return true
	end
	if why == "member" then
		P.uerr:SetText(EVC.Display(name) .. " is in the guild - use the Guild tab.")
	else
		P.uerr:SetText("Couldn't add the guest" .. (why and (": " .. why) or "") .. ".")
	end
	return false
end

-- ---------- the window ----------
local function ShowTab(which)
	P.tab = which
	P.tabGuild:SetActive(which == "guild")
	P.tabGuest:SetActive(which == "guest")
	P.guild:SetShown(which == "guild")
	P.guest:SetShown(which == "guest")
	if which == "guild" then RefreshGuild() else RefreshGuest() end
end

-- an edit box without the "0 / 40" letter counter
local function Box(K, parent, w, maxLetters, hint)
	local e = K.HintBox(parent, w, nil, hint)
	e:SetMaxLetters(maxLetters)
	return e
end

local function Label(K, parent, text, x, y, small)
	local f = K.Text(parent, "GameFontHighlightSmall", K.DIM[1], K.DIM[2], K.DIM[3])
	f:SetPoint("TOPLEFT", x, y)
	f:SetText(small and text:upper() or text)
	return f
end

local function Build()
	local K = EVC.UIKit
	local main = K.Main()
	P = K.Card(main)
	P:SetSize(540, 580)
	P:SetPoint("CENTER", main, "CENTER", 0, 0)
	P:SetFrameLevel(main:GetFrameLevel() + 30)
	P:EnableMouse(true)
	P:SetBackdropColor(0.06, 0.05, 0.04, 1)
	P.title = K.Text(P, "GameFontNormalLarge", K.GOLD[1], K.GOLD[2], K.GOLD[3])
	P.title:SetPoint("TOPLEFT", 18, -16)
	P.title:SetWidth(470); P.title:SetJustifyH("LEFT"); P.title:SetWordWrap(false)
	P.sub = K.Text(P, "GameFontHighlightSmall", K.DIM[1], K.DIM[2], K.DIM[3])
	P.sub:SetPoint("TOPLEFT", 18, -40)
	-- the game's red X (its own click handler, so it also works in combat)
	local ok, close = pcall(CreateFrame, "Button", nil, P, "UIPanelCloseButton")
	if not ok or not close then close = K.ActionButton(P, "X", 26, 22) end
	close:SetPoint("TOPRIGHT", -4, -4)
	close:SetScript("OnClick", function() P:Hide() end)

	P.tabGuild = K.FilterButton(P, "Guild", 110, 24)
	P.tabGuild:SetPoint("TOPLEFT", 18, -62)
	P.tabGuild:SetScript("OnClick", function() ShowTab("guild") end)
	P.tabGuest = K.FilterButton(P, "Guest", 110, 24)
	P.tabGuest:SetPoint("LEFT", P.tabGuild, "RIGHT", 6, 0)
	P.tabGuest:SetScript("OnClick", function() ShowTab("guest") end)
	K.Tip(P.tabGuest, function(tt) tt:AddLine("Guest") tt:AddLine("Someone outside the guild: a pug, or a player from another guild joining a bigger raid.", 1, 1, 1, true) end)

	-- Guild tab
	local g = CreateFrame("Frame", nil, P)
	g:SetPoint("TOPLEFT", 0, -96); g:SetPoint("BOTTOMRIGHT", 0, 0)
	P.guild = g
	Label(K, g, "Search the guild", 24, -2)
	P.search = Box(K, g, 492, 30, "Name, class, rank or level (60, 50-60, 55+)")
	P.search:SetPoint("TOPLEFT", 26, -16)
	P.search:HookScript("OnTextChanged", function() P.goffset = 0; RefreshGuild() end)
	Label(K, g, "Name", 42, -48); Label(K, g, "Level", 252, -48); Label(K, g, "Rank", 302, -48); Label(K, g, "This night", 414, -48)
	local listBox = K.Card(g)
	listBox:SetPoint("TOPLEFT", 18, -62)
	listBox:SetSize(504, ROWS * ROW_H + 12)
	P.grows = {}
	for i = 1, ROWS do
		local row = CreateFrame("Button", nil, listBox)
		row:SetHeight(ROW_H)
		row:SetPoint("TOPLEFT", 6, -6 - (i - 1) * ROW_H)
		row:SetPoint("RIGHT", -14, 0)
		local hl = row:CreateTexture(nil, "HIGHLIGHT")
		hl:SetAllPoints(); hl:SetColorTexture(K.GOLD[1], K.GOLD[2], K.GOLD[3], 0.12)
		row.sel = row:CreateTexture(nil, "BACKGROUND")
		row.sel:SetAllPoints(); row.sel:SetColorTexture(K.GOLD[1], K.GOLD[2], K.GOLD[3], 0.22)
		row.sel:Hide()
		-- online dot: a plain color, made round with the game's portrait mask (square if masks aren't there)
		row.dot = row:CreateTexture(nil, "OVERLAY")
		row.dot:SetSize(8, 8); row.dot:SetPoint("LEFT", 6, 0)
		row.dot:SetColorTexture(1, 1, 1, 1)
		if row.CreateMaskTexture then
			pcall(function()
				local mask = row:CreateMaskTexture()
				mask:SetTexture("Interface\\CharacterFrame\\TempPortraitAlphaMask", "CLAMPTOBLACKADDITIVE", "CLAMPTOBLACKADDITIVE")
				mask:SetAllPoints(row.dot)
				row.dot:AddMaskTexture(mask)
			end)
		end
		row.name = K.Text(row, "GameFontHighlightSmall")
		row.name:SetPoint("LEFT", 20, 0); row.name:SetWidth(200); row.name:SetJustifyH("LEFT"); row.name:SetWordWrap(false)
		row.level = K.Text(row, "GameFontHighlightSmall", 0.85, 0.85, 0.85)
		row.level:SetPoint("LEFT", 228, 0)
		row.rank = K.Text(row, "GameFontHighlightSmall", 0.85, 0.85, 0.85)
		row.rank:SetPoint("LEFT", 278, 0); row.rank:SetWidth(108); row.rank:SetJustifyH("LEFT"); row.rank:SetWordWrap(false)
		row.st = K.Text(row, "GameFontHighlightSmall", K.DIM[1], K.DIM[2], K.DIM[3])
		row.st:SetPoint("LEFT", 390, 0)
		row:SetScript("OnClick", function(self)
			local m = self.m
			if not m then return end
			if m.status then EVC.Print(EVC.Display(m.name) .. " already answered for this night (" .. m.status .. ").") return end
			P.gsel = m
			P.groles.pick = nil
			RefreshGuild()
		end)
		P.grows[i] = row
	end
	P.gempty = K.Text(listBox, "GameFontHighlightSmall", K.DIM[1], K.DIM[2], K.DIM[3])
	P.gempty:SetPoint("CENTER")
	P.gempty:SetText("Nobody matches.")
	P.gbar = K.ScrollBar(listBox, -6, -6, ROWS * ROW_H, function(o) P.goffset = o; RefreshGuild() end)
	listBox:EnableMouseWheel(true)
	listBox:SetScript("OnMouseWheel", function(_, delta)
		P.goffset = math.max(0, math.min(#(P.glist or {}) - ROWS, (P.goffset or 0) - delta * 3))
		RefreshGuild()
	end)
	-- the picked member: name and class, the role they'll play, Add
	local pick = K.Card(g)
	pick:SetPoint("TOPLEFT", listBox, "BOTTOMLEFT", 0, -10)
	pick:SetSize(504, 72)
	P.gpick = K.Text(pick, "GameFontHighlight")
	P.gpick:SetPoint("TOPLEFT", 14, -12)
	P.groles = RoleRow(pick, K, 14, -44, RefreshGuild)
	P.gadd = K.ActionButton(pick, "Add", 90, 24)
	P.gadd:SetPoint("BOTTOMRIGHT", -12, 12)
	P.gadd:SetScript("OnClick", AddSelectedMember)
	K.Tip(P.gadd, function(tt) tt:AddLine("Add to this night") tt:AddLine("If they answer themselves later, their own answer replaces this.", 1, 1, 1, true) end)

	-- Guest tab
	local u = CreateFrame("Frame", nil, P)
	u:SetPoint("TOPLEFT", 0, -96); u:SetPoint("BOTTOMRIGHT", 0, 0)
	P.guest = u
	P.rlabel = Label(K, u, "Recent guests (shared with officers and raid leaders)", 24, -2, true)
	local rbox = K.Card(u)
	P.rbox = rbox
	rbox:SetPoint("TOPLEFT", 18, -18)
	rbox:SetSize(504, 4 * 26 + 12)
	P.rrows = {}
	for i = 1, 4 do
		local row = CreateFrame("Frame", nil, rbox)
		row:SetHeight(26)
		row:SetPoint("TOPLEFT", 12, -6 - (i - 1) * 26)
		row:SetPoint("RIGHT", -10, 0)
		row.name = K.Text(row, "GameFontHighlightSmall")
		row.name:SetPoint("LEFT", 0, 0); row.name:SetWidth(160); row.name:SetJustifyH("LEFT"); row.name:SetWordWrap(false)
		row.info = K.Text(row, "GameFontHighlightSmall", 0.8, 0.8, 0.8)
		row.info:SetPoint("LEFT", 166, 0); row.info:SetWidth(230); row.info:SetJustifyH("LEFT"); row.info:SetWordWrap(false)
		row.add = K.ActionButton(row, "Add", 70, 20)
		row.add:SetPoint("RIGHT", 0, 0)
		row.add:SetScript("OnClick", function()
			local gg = row.g
			if gg and AddGuest(gg.name, gg.cl, gg.pref or "?", gg.note) then RefreshGuest() end
		end)
		P.rrows[i] = row
	end
	P.rempty = K.Text(rbox, "GameFontHighlightSmall", K.DIM[1], K.DIM[2], K.DIM[3])
	P.rempty:SetPoint("CENTER")
	P.rempty:SetText("No guests yet. Guests you add are saved here for next time.")

	P.nlabel = Label(K, u, "New guest", 24, -146, true)
	local form = K.Card(u)
	P.form = form
	form:SetPoint("TOPLEFT", 18, -162)
	form:SetSize(504, 196)
	Label(K, form, "Full name", 14, -12)
	P.uname = Box(K, form, 468, 40, "e.g. Lysa Thornwell")
	P.uname:SetPoint("TOPLEFT", 20, -28)
	P.uname:HookScript("OnTextChanged", function() P.uerr:SetText(""); RefreshGuest() end)
	Label(K, form, "Class", 14, -60)
	P.classBtn = K.FilterButton(form, "Pick a class", 150, 24, true)
	P.classBtn:SetPoint("TOPLEFT", 14, -76)
	P.classBtn:SetScript("OnClick", function(self)
		local entries = {}
		for _, cl in ipairs(CLASSES) do entries[#entries + 1] = { text = EVC.ClassText(cl, ClassName(cl)), value = cl, checked = P.class == cl } end
		K.ShowPick(self, entries, function(v) P.class = v; P.uroles.pick = nil; RefreshGuest() end, 150)
	end)
	Label(K, form, "Note (optional)", 180, -60)
	P.unote = Box(K, form, 302, 40, "e.g. from <their guild>")
	P.unote:SetPoint("TOPLEFT", 186, -77)
	P.uroles = RoleRow(form, K, 14, -120, RefreshGuest)
	P.uroles.label:SetText("Preferred role")
	P.uhint = K.Text(form, "GameFontHighlightSmall", 1, 0.8, 0.5)
	P.uhint:SetPoint("TOPLEFT", 14, -148)
	P.uhint:SetWidth(476); P.uhint:SetJustifyH("LEFT")
	P.uerr = K.Text(u, "GameFontHighlightSmall", 1, 0.4, 0.35)
	P.uerr:SetPoint("BOTTOMLEFT", 24, 22)
	P.uerr:SetWidth(280); P.uerr:SetJustifyH("LEFT")
	P.uadd = K.ActionButton(u, "Add Guest", 110, 24)
	P.uadd:SetPoint("BOTTOMRIGHT", -18, 16)
	P.uadd:SetScript("OnClick", function()
		local cl = P.class
		if not cl then return end
		local pref = P.uroles.pick or EVC.ClassRoles(cl)[1]
		if AddGuest(P.uname:GetText(), cl, pref, P.unote:GetText()) then
			P.uname:SetText(""); P.unote:SetText(""); P.class = nil; P.uroles.pick = nil
			P.uname:ClearFocus(); P.unote:ClearFocus()
			RefreshGuest()
		end
	end)
	local cancel = K.ActionButton(u, "Cancel", 90, 24)
	cancel:SetPoint("RIGHT", P.uadd, "LEFT", -8, 0)
	cancel:SetScript("OnClick", function() P:Hide() end)

	main:HookScript("OnHide", function() P:Hide() end)
	P:Hide()
end

function EVC.AddPlayerPop(ev)
	if not (ev and EVC.CanManage(ev)) or ev.cancelled then return end
	if not EVC.UIKit then return end
	if not P then Build() end
	P.ev = ev
	P.gsel, P.class = nil, nil
	P.groles.pick, P.uroles.pick = nil, nil
	P.search:SetText(""); P.uname:SetText(""); P.unote:SetText(""); P.uerr:SetText("")
	P.goffset = 0
	P.title:SetText("Add Player")
	P.sub:SetText((ev.title or ev.name) .. "  -  " .. EVC.FmtDay(ev.start) .. ", " .. EVC.FmtTime(ev.start) .. "  -  this night only")
	EVC.RequestRoster()
	ShowTab(P.tab or "guild")
	P:Show()
end

-- keep it current while open (signups arriving, roster changes)
function EVC.AddPlayerPopRefresh()
	if not (P and P:IsShown() and P.ev) then return end
	local ev = EVC.EventById(P.ev.id)
	if not ev or ev.cancelled then P:Hide() return end
	P.ev = ev
	if P.tab == "guest" then RefreshGuest() else RefreshGuild() end
end
