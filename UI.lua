-- EverCalendar: main window - Upcoming, Calendar and Officer tabs, plus the raid roster view.
-- Same look as EverBGStats: native portrait frame, gold top tabs, Professions-style cards.
local _, ns = ...
local EVC = ns.EVC

local W, H = 1020, 660
local PANEL_TOP = 72 -- where the tab content starts (the tavern look adds a taller header, like EverBGStats)
local GOLD = { 0.91, 0.69, 0.29 }
local GOOD, BAD, WARN, DIM = { 0.3, 0.9, 0.35 }, { 1, 0.35, 0.3 }, { 1, 0.8, 0.25 }, { 0.6, 0.6, 0.64 }
local BENCH_C = { 1, 0.6, 0.25 }
local WHITE8 = "Interface\\Buttons\\WHITE8x8"
local ROLE_TEX = "Interface\\LFGFrame\\UI-LFG-ICON-PORTRAITROLES"
local ROLE_TC = { T = { 0, 19 / 64, 22 / 64, 41 / 64 }, H = { 20 / 64, 39 / 64, 1 / 64, 20 / 64 }, D = { 20 / 64, 39 / 64, 22 / 64, 41 / 64 } }

local main, tabs, panels = nil, {}, {}
-- tavern look: the window can grow past the content on the left, right and bottom (room for art);
-- the content keeps its size and layout. The guild banner hangs from the top-left corner, and the
-- first row of each tab moves right by headIndent to clear it.
local MARGIN = { l = 0, r = 0, b = 0 }
EVC.MARGIN_DEFAULT = { l = 127, r = 127, b = 110 }
-- banner settings (one table: the file is near Lua's 200-locals limit)
-- S: scale of the Blizzard Guild & Communities banner (52x51 at 1x); X, Y: position from the window's top-left.
-- Seth's long banner (Art\banner-*.tga, 512x1024 canvases, art in the top 512x940): rod (full color),
-- cloth (gray, tinted with the tabard background), trim (filigree frame + bottom fringe) and cords (side
-- tassels, drawn over the rod) (gray, tinted with the border color);
-- W: default width, A: height / width, V: texcoord bottom, EMB: the emblem's box (center x, center y, width as
-- fractions of the art), CR: the cloth's right edge as a fraction of the width (the window's left margin
-- grows so the cloth clears the content).
local BAN = { S = 2.5, X = 12, Y = 2, GAP = -8, ART = "Interface\\AddOns\\EverCalendar\\Art\\banner-",
	W = 160, A = 1201 / 654, V = 940 / 1024, EMB = { 0.5015, 0.39, 0.53 }, CL = 0.211, CR = 0.79, PAD = 24,
	-- no guild (or no tabard): a faction banner instead (cloth + gold trim tints, crest size vs the emblem box width)
	FACTION = {
		Alliance = { cloth = { 0.13, 0.27, 0.66 }, trim = { 0.86, 0.70, 0.36 }, es = 0.75 },
		Horde = { cloth = { 0.62, 0.09, 0.07 }, trim = { 0.86, 0.70, 0.36 }, es = 0.75 },
	} }
EVC.BAN = BAN
local headIndent = 0
local headAnchors = {}
local function HeadPoint(region, x, y)
	headAnchors[#headAnchors + 1] = { region, x, y }
	region:ClearAllPoints()
	region:SetPoint("TOPLEFT", x + headIndent, y)
end
local current = "upcoming"
EVC.panels = panels
local menu -- the open pick list

-- ---------- small builders ----------
local function Box(parent, r, g, b, a, border)
	local f = CreateFrame("Frame", nil, parent, "BackdropTemplate")
	f:SetBackdrop({ bgFile = WHITE8, edgeFile = WHITE8, edgeSize = 1 })
	f:SetBackdropColor(r or 0.08, g or 0.09, b or 0.12, a or 0.95)
	local bc = border or 0.22
	f:SetBackdropBorderColor(bc, bc, bc + 0.03, 1)
	return f
end

local function Bump(fs)
	local ok, path, size, flags = pcall(fs.GetFont, fs)
	if not ok or not path or not size then return end
	if size <= 11 then fs:SetFont(path, 13, flags)
	elseif size <= 12.5 then fs:SetFont(path, 14, flags)
	elseif size <= 16.5 then fs:SetFont(path, 17, flags) end
end

local function Text(parent, font, r, g, b)
	local fs = parent:CreateFontString(nil, "OVERLAY", font or "GameFontHighlight")
	Bump(fs)
	if r then fs:SetTextColor(r, g, b) end
	return fs
end

local function SetRoleIcon(tex, role)
	tex:SetTexture(ROLE_TEX)
	local c = ROLE_TC[role] or ROLE_TC.D
	tex:SetTexCoord(c[1], c[2], c[3], c[4])
end

local function Tip(frame, fn)
	frame:SetScript("OnEnter", function(self)
		GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
		fn(GameTooltip, self)
		GameTooltip:Show()
	end)
	frame:SetScript("OnLeave", function() GameTooltip:Hide() end)
end

-- the tavern look (/evc skin tavern) is picked once when the window is built (BuildMain sets this)
local TAVERN = false

-- Professions-window style card: rounded dark-bronze edge, warm brown fill glowing toward the bottom.
-- In the tavern look: EverBGStats' War Table card (darker vellum, worn bronze edge, lighter toward the top).
local CARD_EDGE = { 0.40, 0.32, 0.22 }
local function Card(parent)
	local f = CreateFrame("Frame", nil, parent, "BackdropTemplate")
	f:SetBackdrop({ bgFile = WHITE8, edgeFile = "Interface\\Tooltips\\UI-Tooltip-Border", edgeSize = 14,
		insets = { left = 3, right = 3, top = 3, bottom = 3 } })
	local edge = TAVERN and { 0.36, 0.27, 0.16 } or CARD_EDGE
	if TAVERN then f:SetBackdropColor(0.085, 0.066, 0.05, 0.96) else f:SetBackdropColor(0.075, 0.062, 0.048, 0.97) end
	f:SetBackdropBorderColor(edge[1], edge[2], edge[3], 1)
	local glow = f:CreateTexture(nil, "BACKGROUND", nil, 1)
	glow:SetPoint("TOPLEFT", 3, -3); glow:SetPoint("BOTTOMRIGHT", -3, 3)
	glow:SetColorTexture(1, 1, 1, 1)
	local ok = pcall(function()
		if TAVERN then
			glow:SetGradient("VERTICAL", CreateColor(0.03, 0.02, 0.015, 0), CreateColor(0.22, 0.17, 0.12, 0.5))
		else
			glow:SetGradient("VERTICAL", CreateColor(0.24, 0.19, 0.13, 0.55), CreateColor(0.05, 0.04, 0.03, 0))
		end
	end)
	if not ok then glow:SetColorTexture(0.18, 0.14, 0.1, 0.25) end
	function f:SetEdge(r, g, b) self:SetBackdropBorderColor(r or edge[1], g or edge[2], b or edge[3], 1) end
	return f
end

-- ---------- Tavern look (/evc skin tavern) ----------
-- A second window style: tavern wood plus the EverBGStats War Table pieces (metal plates, rounded
-- tabs, cloth ribbons, ringed round icons, capsule pills), with the guild's tabard color where
-- Stats uses the faction color. Picked once when the window is built (needs /reload).
local METAL = { hi = { 0.79, 0.64, 0.31 }, lo = { 0.42, 0.33, 0.15 } } -- same gold trim as EverBGStats
local PLATE_EDGE, PLATE_EDGE_ON = METAL.lo, METAL.hi
local CARD_FILL, CARD_EDGE_T = { 0.085, 0.066, 0.05 }, { 0.36, 0.27, 0.16 }
local FALLBACK_GUILD = { 0.46, 0.17, 0.14 } -- deep burgundy when there's no guild color

local function HasAtlas(n) return C_Texture and C_Texture.GetAtlasInfo and C_Texture.GetAtlasInfo(n) ~= nil end
local function SetAtlasSafe(t, n)
	if not HasAtlas(n) then return false end
	return (pcall(t.SetAtlas, t, n))
end
-- vertical gradient (top color, bottom color), with a flat fallback
local function VGrad(t, top, bottom)
	t:SetColorTexture(1, 1, 1, 1)
	local ok = pcall(function()
		t:SetGradient("VERTICAL", CreateColor(bottom[1], bottom[2], bottom[3], bottom[4] or 1), CreateColor(top[1], top[2], top[3], top[4] or 1))
	end)
	if not ok then t:SetColorTexture((top[1] + bottom[1]) / 2, (top[2] + bottom[2]) / 2, (top[3] + bottom[3]) / 2, top[4] or 1) end
end
-- 1 px outline from four textures (so the edge color can change without a backdrop)
local function Outline(f, c, layer)
	local e = {}
	for i = 1, 4 do e[i] = f:CreateTexture(nil, layer or "BORDER") end
	e[1]:SetPoint("TOPLEFT"); e[1]:SetPoint("TOPRIGHT"); e[1]:SetHeight(1)
	e[2]:SetPoint("BOTTOMLEFT"); e[2]:SetPoint("BOTTOMRIGHT"); e[2]:SetHeight(1)
	e[3]:SetPoint("TOPLEFT"); e[3]:SetPoint("BOTTOMLEFT"); e[3]:SetWidth(1)
	e[4]:SetPoint("TOPRIGHT"); e[4]:SetPoint("BOTTOMRIGHT"); e[4]:SetWidth(1)
	function e:Color(r, g, b, a) for i = 1, 4 do self[i]:SetColorTexture(r, g, b, a or 1) end end
	e:Color(c[1], c[2], c[3], c[4])
	return e
end
-- a round dot: a color texture under a circular mask
local function Circle(parent, size, c, layer, sub)
	local t = parent:CreateTexture(nil, layer or "OVERLAY", nil, sub or 0)
	t:SetSize(size, size)
	t:SetColorTexture(c[1], c[2], c[3], c[4] or 1)
	pcall(function()
		local m = parent:CreateMaskTexture()
		m:SetTexture("Interface\\CharacterFrame\\TempPortraitAlphaMask", "CLAMPTOBLACKADDITIVE", "CLAMPTOBLACKADDITIVE")
		m:SetAllPoints(t)
		t:AddMaskTexture(m)
	end)
	return t
end

-- the outer half of a round end cap: the circular mask covers the whole cap, but the texture only
-- its outer half, so caps and the middle bar never overlap (no doubled color on see-through pills)
local function HalfCap(owner, h, side, c, layer, sub)
	local t = owner:CreateTexture(nil, layer or "ARTWORK", nil, sub or 1)
	t:SetSize(h / 2, h)
	t:SetPoint(side, owner, side, 0, 0)
	t:SetColorTexture(c[1], c[2], c[3], c[4] or 1)
	pcall(function()
		local m = owner:CreateMaskTexture()
		m:SetTexture("Interface\\CharacterFrame\\TempPortraitAlphaMask", "CLAMPTOBLACKADDITIVE", "CLAMPTOBLACKADDITIVE")
		m:SetSize(h, h)
		m:SetPoint(side, owner, side, 0, 0)
		t:AddMaskTexture(m)
	end)
	return t
end

-- The guild's tabard background color, made safe for white text: same hue, but brightness kept
-- in a readable range. Near-gray colors fall back to the border color, then to burgundy.
local guildColor
local function Readable(c)
	if type(c) ~= "table" or not c[1] then return nil end
	local r, g, b = c[1], c[2], c[3]
	local mx, mn = math.max(r, g, b), math.min(r, g, b)
	if mx <= 0.02 or (mx - mn) / mx < 0.18 then return nil end -- gray, black or white
	local lum = 0.2126 * r + 0.7152 * g + 0.0722 * b
	local target = math.min(0.32, math.max(0.16, lum))
	local k = target / math.max(0.001, lum)
	return { math.min(1, r * k), math.min(1, g * k), math.min(1, b * k) }
end
local function LogoColors()
	if not (IsInGuild and IsInGuild() and GetGuildLogoInfo) then return end
	local ok, bgc, borderc = pcall(GetGuildLogoInfo)
	if not ok then return end
	local function rgb(c)
		if type(c) == "table" and c.GetRGB then local r, g, b = c:GetRGB() return { r, g, b } end
		if type(c) == "table" and c.r then return { c.r, c.g, c.b } end
	end
	return rgb(bgc), rgb(borderc)
end
function EVC.GuildColor()
	if guildColor then return guildColor end
	local c
	-- the portrait seal is tinted by the game's own helper, so its color is the tabard's
	-- (tavern: the guild banner's background is tinted the same way and replaces the seal)
	for _, t in ipairs({ main and main.banner, main and main.tabard }) do
		if not c and t and t.bg and t.bg.GetVertexColor and (t == main.banner and t:IsShown() or t == main.tabard and t.hasTabard) then
			local r, g, b = t.bg:GetVertexColor()
			if r and not (r > 0.98 and g > 0.98 and b > 0.98) then c = Readable({ r, g, b }) end
		end
	end
	if not c then
		local bgc, borderc = LogoColors()
		c = Readable(bgc) or Readable(borderc)
	end
	guildColor = c or FALLBACK_GUILD
	return guildColor
end
function EVC.ResetGuildColor() guildColor = nil end
-- the selected fill, built like Stats' faction cloth (f1 on top, f2 below)
local function GuildF1() local c = EVC.GuildColor() return { c[1] * 0.80, c[2] * 0.80, c[3] * 0.80 } end
local function GuildF2() local c = EVC.GuildColor() return { c[1] * 0.38, c[2] * 0.38, c[3] * 0.38 } end
local function GuildGrad(t) VGrad(t, GuildF1(), GuildF2()) end

-- metal plate button: dark plate with a gold-bronze edge and gold text; when selected, the
-- guild color with a lit gold edge and white text (EverBGStats' WarPlate)
local function Plate(parent, text, w, h, withArrow)
	local b = CreateFrame("Button", nil, parent)
	b:SetSize(w, h)
	b.edge = Outline(b, PLATE_EDGE, "BORDER")
	b.fill = b:CreateTexture(nil, "BACKGROUND")
	b.fill:SetPoint("TOPLEFT", 1, -1); b.fill:SetPoint("BOTTOMRIGHT", -1, 1)
	local shine = b:CreateTexture(nil, "BORDER", nil, 2)
	shine:SetPoint("TOPLEFT", 1, -1); shine:SetPoint("TOPRIGHT", -1, -1); shine:SetHeight(1)
	shine:SetColorTexture(1, 1, 1, 0.14)
	local hover = b:CreateTexture(nil, "HIGHLIGHT")
	hover:SetPoint("TOPLEFT", 1, -1); hover:SetPoint("BOTTOMRIGHT", -1, 1)
	hover:SetColorTexture(GOLD[1], GOLD[2], GOLD[3], 0.10); hover:SetBlendMode("ADD")
	local fs = Text(b, "GameFontNormal", GOLD[1], GOLD[2], GOLD[3])
	fs:SetShadowColor(0, 0, 0, 1); fs:SetShadowOffset(1, -1)
	if withArrow then
		fs:SetPoint("LEFT", 10, 0); fs:SetPoint("RIGHT", -24, 0); fs:SetJustifyH("LEFT")
		local caret = b:CreateTexture(nil, "OVERLAY")
		caret:SetSize(14, 14); caret:SetPoint("RIGHT", -6, -3)
		caret:SetTexture("Interface\\Buttons\\Arrow-Down-Up"); caret:SetVertexColor(GOLD[1], GOLD[2], GOLD[3])
	else
		fs:SetPoint("LEFT", 6, 0); fs:SetPoint("RIGHT", -6, 0); fs:SetJustifyH("CENTER")
	end
	fs:SetWordWrap(false)
	fs:SetText(text or "")
	b.text = fs
	function b:SetText(t) fs:SetText(t) end
	function b:GetText() return fs:GetText() end
	function b:SetFormattedText(...) fs:SetFormattedText(...) end
	b:SetScript("OnMouseDown", function(self) if self:IsEnabled() then pcall(fs.AdjustPointsOffset, fs, 1, -1) end end)
	b:SetScript("OnMouseUp", function(self) if self:IsEnabled() then pcall(fs.AdjustPointsOffset, fs, -1, 1) end end)
	b:HookScript("OnDisable", function() fs:SetAlpha(0.4) end)
	b:HookScript("OnEnable", function() fs:SetAlpha(1) end)
	function b:SetActive(on)
		self.active = on
		if self.ring then for i = 1, 4 do self.ring[i]:Hide() end end
		if on then
			local ac = self.activeColor
			if ac and self.goldFill then
				-- raid view answers: gold fill, the answer's own color as a 2 px outline, dark text
				VGrad(self.fill, { 1, 0.84, 0.42 }, { 0.66, 0.47, 0.15 })
				local c = { math.min(1, ac[1] * 1.7 + 0.05), math.min(1, ac[2] * 1.7 + 0.05), math.min(1, ac[3] * 1.7 + 0.05) }
				self.edge:Color(c[1], c[2], c[3])
				if not self.ring then
					self.ring = Outline(self, c, "BORDER")
					self.ring[1]:SetPoint("TOPLEFT", 1, -1); self.ring[1]:SetPoint("TOPRIGHT", -1, -1)
					self.ring[2]:SetPoint("BOTTOMLEFT", 1, 1); self.ring[2]:SetPoint("BOTTOMRIGHT", -1, 1)
					self.ring[3]:SetPoint("TOPLEFT", 1, -1); self.ring[3]:SetPoint("BOTTOMLEFT", 1, 1)
					self.ring[4]:SetPoint("TOPRIGHT", -1, -1); self.ring[4]:SetPoint("BOTTOMRIGHT", -1, 1)
				end
				self.ring:Color(c[1], c[2], c[3])
				for i = 1, 4 do self.ring[i]:Show() end
				fs:SetTextColor(0.16, 0.09, 0.03)
				fs:SetShadowColor(1, 0.9, 0.6, 0.35)
				return
			end
			fs:SetShadowColor(0, 0, 0, 1)
			if ac then
				VGrad(self.fill, { math.min(1, ac[1] * 1.15 + 0.03), math.min(1, ac[2] * 1.15 + 0.03), math.min(1, ac[3] * 1.15 + 0.03) }, { ac[1] * 0.5, ac[2] * 0.5, ac[3] * 0.5 })
			else
				GuildGrad(self.fill)
			end
			self.edge:Color(PLATE_EDGE_ON[1], PLATE_EDGE_ON[2], PLATE_EDGE_ON[3])
			fs:SetTextColor(1, 1, 1)
		else
			fs:SetShadowColor(0, 0, 0, 1)
			VGrad(self.fill, { 0.17, 0.13, 0.10 }, { 0.08, 0.055, 0.035 })
			self.edge:Color(PLATE_EDGE[1], PLATE_EDGE[2], PLATE_EDGE[3])
			fs:SetTextColor(GOLD[1], GOLD[2], GOLD[3])
		end
	end
	function b:SetEnabledLook(on)
		self:SetEnabled(on)
		self:SetAlpha(on and 1 or 0.45)
	end
	b:SetActive(false)
	b.plate = true
	return b
end

-- answers keep their meaning in color: Accept green, Tentative amber, Decline red (like the status pills)
local ANSWER_COLOR = { A = { 0.20, 0.52, 0.20 }, T = { 0.62, 0.47, 0.10 }, D = { 0.58, 0.16, 0.12 } }
-- role chips (raid view "pick your roles"): rounded, in the role's own color, so they don't read as
-- buttons like Accept / Tentative / Decline
local ROLE_TINT = { T = { 0.24, 0.42, 0.70 }, H = { 0.20, 0.55, 0.26 }, D = { 0.64, 0.22, 0.16 } }

-- main tab with rounded top corners (EverBGStats' War Table tabs), sized to its text
local function TavernTab(parent, label)
	local b = CreateFrame("Button", nil, parent)
	b.text = b:CreateFontString(nil, "OVERLAY")
	b.text:SetFontObject(GameFontNormal); Bump(b.text)
	b.text:SetShadowColor(0, 0, 0, 1); b.text:SetShadowOffset(1, -1)
	b.text:SetPoint("CENTER", 0, -1)
	b.text:SetText(label)
	b:SetSize((b.text:GetStringWidth() or 80) + 34, 30)
	local R = 5
	b.edge = {}
	local function EdgeTex() local t = b:CreateTexture(nil, "BACKGROUND", nil, 0); b.edge[#b.edge + 1] = t; return t end
	local et = EdgeTex(); et:SetPoint("TOPLEFT", R, 0); et:SetPoint("TOPRIGHT", -R, 0); et:SetHeight(1)
	local el = EdgeTex(); el:SetPoint("TOPLEFT", 0, -R); el:SetPoint("BOTTOMLEFT", 0, 0); el:SetWidth(1)
	local er = EdgeTex(); er:SetPoint("TOPRIGHT", 0, -R); er:SetPoint("BOTTOMRIGHT", 0, 0); er:SetWidth(1)
	b.edgeBottom = b:CreateTexture(nil, "BORDER", nil, 1); b.edgeBottom:SetPoint("BOTTOMLEFT"); b.edgeBottom:SetPoint("BOTTOMRIGHT"); b.edgeBottom:SetHeight(1)
	b.edge[#b.edge + 1] = b.edgeBottom
	for _, side in ipairs({ "TOPLEFT", "TOPRIGHT" }) do
		local c = Circle(b, R * 2, { 1, 1, 1, 1 }, "BACKGROUND", 0)
		c:SetPoint("CENTER", b, side, side == "TOPLEFT" and R or -R, -R)
		b.edge[#b.edge + 1] = c
	end
	b.fill = b:CreateTexture(nil, "BACKGROUND", nil, 2); b.fill:SetPoint("TOPLEFT", 1, -R); b.fill:SetPoint("BOTTOMRIGHT", -1, 0)
	b.fillTop = {}
	local ft = b:CreateTexture(nil, "BACKGROUND", nil, 2); ft:SetPoint("TOPLEFT", R, -1); ft:SetPoint("TOPRIGHT", -R, -1); ft:SetHeight(R - 1)
	b.fillTop[1] = ft
	for _, side in ipairs({ "TOPLEFT", "TOPRIGHT" }) do
		local c = Circle(b, R * 2 - 2, { 1, 1, 1, 1 }, "BACKGROUND", 1)
		c:SetPoint("CENTER", b, side, side == "TOPLEFT" and R or -R, -R)
		b.fillTop[#b.fillTop + 1] = c
	end
	local shine = b:CreateTexture(nil, "BORDER", nil, 2); shine:SetPoint("TOPLEFT", R, -1); shine:SetPoint("TOPRIGHT", -R, -1); shine:SetHeight(1)
	shine:SetColorTexture(1, 1, 1, 0.2)
	local hl = b:CreateTexture(nil, "HIGHLIGHT"); hl:SetPoint("TOPLEFT", 1, -1); hl:SetPoint("BOTTOMRIGHT", -1, 0)
	hl:SetColorTexture(1, 0.85, 0.5, 0.08)
	function b:SetActive(on)
		if on then
			local f1 = GuildF1()
			GuildGrad(self.fill)
			for _, t in ipairs(self.fillTop) do t:SetColorTexture(f1[1], f1[2], f1[3], 1) end
			for _, e in ipairs(self.edge) do e:SetColorTexture(METAL.hi[1], METAL.hi[2], METAL.hi[3], 1) end
			self.edgeBottom:Hide()
			self.text:SetTextColor(1, 1, 1)
		else
			VGrad(self.fill, { 0.17, 0.13, 0.10 }, { 0.08, 0.055, 0.035 })
			for _, t in ipairs(self.fillTop) do t:SetColorTexture(0.17, 0.13, 0.10, 1) end
			for _, e in ipairs(self.edge) do e:SetColorTexture(METAL.lo[1], METAL.lo[2], METAL.lo[3], 1) end
			self.edgeBottom:Show()
			self.text:SetTextColor(0.80, 0.73, 0.58)
		end
	end
	b:SetActive(false)
	return b
end

-- card title ribbon: the plain middle of the Campaign banner cloth (as in EverBGStats), grayed and
-- tinted with the guild color, with the chevron end, bottom shading, drop shadow and fold
local function GuildRibbon(t, parent)
	local info = C_Texture and C_Texture.GetAtlasInfo and C_Texture.GetAtlasInfo("Campaign_Alliance")
	local ok = info and info.file and pcall(t.SetTexture, t, info.file)
	local u0, u1, v0, v1 = 0, 1, 0, 1
	if ok then
		local l, r, tp, b = info.leftTexCoord or 0, info.rightTexCoord or 1, info.topTexCoord or 0, info.bottomTexCoord or 1
		u0, u1, v0, v1 = l + (r - l) * 0.04, l + (r - l) * 0.52, tp, tp + (b - tp) * 0.80
		t:SetTexCoord(u0, u1, v0, v1)
		t:SetDesaturated(true)
	else
		t:SetColorTexture(1, 1, 1, 1)
	end
	local H, N = 20, 7
	t.notch = {}
	for i = 0, H - 1 do
		local d = math.abs(i + 0.5 - H / 2) / (H / 2)
		local ext = N * d
		if ext >= 0.5 then
			local row = parent:CreateTexture(nil, "ARTWORK", nil, 2)
			row:SetPoint("TOPLEFT", t, "TOPRIGHT", 0, -i); row:SetSize(ext, 1)
			if ok and pcall(row.SetTexture, row, info.file) then
				local vv = v0 + (v1 - v0) * (i + 0.5) / H
				row:SetTexCoord(u1 - (u1 - u0) * 0.04, u1, vv, vv)
				row:SetDesaturated(true)
			else
				row:SetColorTexture(1, 1, 1, 1)
			end
			row.dark = 0.38 * math.max(0, 1 - (H - i - 0.5) / 15)
			t.notch[#t.notch + 1] = row
		end
	end
	local sh = parent:CreateTexture(nil, "ARTWORK", nil, 3)
	sh:SetPoint("BOTTOMLEFT", t, "BOTTOMLEFT"); sh:SetPoint("BOTTOMRIGHT", t, "BOTTOMRIGHT"); sh:SetHeight(15)
	VGrad(sh, { 0, 0, 0, 0 }, { 0, 0, 0, 0.38 })
	local drop = parent:CreateTexture(nil, "ARTWORK", nil, 1)
	drop:SetPoint("TOPLEFT", t, "BOTTOMLEFT", 5, 0); drop:SetPoint("TOPRIGHT", t, "BOTTOMRIGHT", 7, 0); drop:SetHeight(3)
	VGrad(drop, { 0, 0, 0, 0.5 }, { 0, 0, 0, 0 })
	t.fold = {}
	for i = 0, 4 do
		local row = parent:CreateTexture(nil, "ARTWORK", nil, 1)
		row:SetSize(5 - i, 1)
		row:SetPoint("TOPRIGHT", t, "BOTTOMLEFT", 5, -i)
		t.fold[#t.fold + 1] = row
	end
	-- the gray cloth looks faded under a plain tint, so lift it a little
	function t:Tint()
		local c = EVC.GuildColor()
		local k = ok and 2.1 or 1
		local r, g, b = math.min(1, c[1] * k), math.min(1, c[2] * k), math.min(1, c[3] * k)
		self:SetVertexColor(r, g, b)
		for _, row in ipairs(self.notch) do local a = 1 - row.dark row:SetVertexColor(r * a, g * a, b * a) end
		for _, row in ipairs(self.fold) do row:SetColorTexture(c[1] * 0.25, c[2] * 0.25, c[3] * 0.25, 1) end
	end
	t:Tint()
	return t
end

-- round icon inside the gold metal ring (EverBGStats' cards); ring:Tint(color) or ring:Gold()
local function RingIcon(parent, size)
	local icon = parent:CreateTexture(nil, "ARTWORK", nil, 2)
	icon:SetSize(size, size)
	pcall(function()
		local m = parent:CreateMaskTexture()
		m:SetTexture("Interface\\CharacterFrame\\TempPortraitAlphaMask", "CLAMPTOBLACKADDITIVE", "CLAMPTOBLACKADDITIVE")
		m:SetAllPoints(icon); icon:AddMaskTexture(m)
	end)
	local ring = parent:CreateTexture(nil, "OVERLAY", nil, 6)
	ring:SetSize(size * 1.3, size * 1.3); ring:SetPoint("CENTER", icon, "CENTER")
	if not (SetAtlasSafe(ring, "Map_Faction_Ring") or SetAtlasSafe(ring, "pvpqueue-rewardring")) then
		ring:SetColorTexture(0, 0, 0, 0)
	end
	function ring:Tint(c, dim)
		self:SetDesaturated(true)
		self:SetVertexColor(math.min(1, c[1] * 1.25 + 0.1), math.min(1, c[2] * 1.25 + 0.1), math.min(1, c[3] * 1.25 + 0.1))
		self:SetAlpha(dim and 0.6 or 1)
	end
	icon.ring = ring
	return icon
end

local function RoleChip(parent, w, h, role)
	local b = CreateFrame("Button", nil, parent)
	b:SetSize(w, h)
	local tint = ROLE_TINT[role] or ROLE_TINT.D
	local outer = { HalfCap(b, h, "LEFT", { 1, 1, 1, 1 }, "BACKGROUND", 1), HalfCap(b, h, "RIGHT", { 1, 1, 1, 1 }, "BACKGROUND", 1) }
	local om = b:CreateTexture(nil, "BACKGROUND", nil, 1)
	om:SetPoint("TOPLEFT", h / 2, 0); om:SetPoint("BOTTOMRIGHT", -h / 2, 0)
	outer[3] = om
	local inner = CreateFrame("Frame", nil, b)
	inner:SetPoint("TOPLEFT", 1, -1); inner:SetPoint("BOTTOMRIGHT", -1, 1)
	inner:SetFrameLevel(b:GetFrameLevel())
	local ih = h - 2
	local fill = { HalfCap(inner, ih, "LEFT", { 1, 1, 1, 1 }, "BACKGROUND", 2), HalfCap(inner, ih, "RIGHT", { 1, 1, 1, 1 }, "BACKGROUND", 2) }
	local im = inner:CreateTexture(nil, "BACKGROUND", nil, 2)
	im:SetPoint("TOPLEFT", ih / 2, 0); im:SetPoint("BOTTOMRIGHT", -ih / 2, 0)
	fill[3] = im
	b.icon = b:CreateTexture(nil, "OVERLAY")
	b.icon:SetSize(16, 16); b.icon:SetPoint("LEFT", 9, 0)
	SetRoleIcon(b.icon, role)
	b.text = Text(b, "GameFontNormal")
	b.text:SetPoint("LEFT", b.icon, "RIGHT", 5, 0); b.text:SetPoint("RIGHT", -10, 0); b.text:SetJustifyH("LEFT")
	b.text:SetWordWrap(false)
	b.text:SetShadowColor(0, 0, 0, 1); b.text:SetShadowOffset(1, -1)
	b.chip = true
	local function Paint(self, hover)
		local on = self.active
		local e = on and { math.min(1, tint[1] * 1.6 + 0.1), math.min(1, tint[2] * 1.6 + 0.1), math.min(1, tint[3] * 1.6 + 0.1) } or (hover and METAL.hi or METAL.lo)
		for _, t in ipairs(outer) do t:SetColorTexture(e[1], e[2], e[3], 1) end
		local f = on and { tint[1] * (hover and 0.95 or 0.80), tint[2] * (hover and 0.95 or 0.80), tint[3] * (hover and 0.95 or 0.80) }
			or (hover and { 0.15, 0.11, 0.08 } or { 0.09, 0.065, 0.045 })
		for _, t in ipairs(fill) do t:SetColorTexture(f[1], f[2], f[3], 1) end
		if on then self.text:SetTextColor(1, 1, 1) else self.text:SetTextColor(0.80, 0.73, 0.58) end
		self.icon:SetAlpha(on and 1 or 0.65)
	end
	function b:SetActive(on) self.active = on; Paint(self, false) end
	function b:SetEnabledLook(on) self:SetEnabled(on); self:SetAlpha(on and 1 or 0.45) end
	b:SetScript("OnEnter", function(self) Paint(self, true) end)
	b:SetScript("OnLeave", function(self) Paint(self, false) end)
	b:SetActive(false)
	return b
end

-- tavern look: put a card's title (with an optional icon before it and a count after it) on a
-- guild-color cloth ribbon in the top-left corner, like the EverBGStats panel titles. The ribbon
-- resizes when the text changes and hides when the title is empty. Classic look: does nothing.
local CREAM = { 1, 0.94, 0.80 }
local RIBBONS = {} -- every title ribbon, re-tinted on each refresh (the guild color can load after the build)
local function RibbonTitle(card, icon, title, count, size)
	if not TAVERN then return end
	local rb = card:CreateTexture(nil, "ARTWORK", nil, 2)
	GuildRibbon(rb, card)
	RIBBONS[#RIBBONS + 1] = rb
	rb:SetPoint("TOPLEFT", -5, -8); rb:SetHeight(20)
	card.ribbon = rb
	if icon then
		icon:ClearAllPoints(); icon:SetSize(16, 16)
		icon:SetPoint("LEFT", rb, "LEFT", 10, 0)
		icon:SetDrawLayer("OVERLAY", 2)
	end
	title:ClearAllPoints()
	if icon then title:SetPoint("LEFT", icon, "RIGHT", 5, 0) else title:SetPoint("LEFT", rb, "LEFT", 13, 0) end
	do local fnt, _, fl = title:GetFont(); if fnt then title:SetFont(fnt, size or 12, fl) end end
	title:SetShadowColor(0, 0, 0, 1); title:SetShadowOffset(1, -1)
	if count then
		count:ClearAllPoints(); count:SetPoint("LEFT", title, "RIGHT", 7, 0)
		do local fnt, _, fl = count:GetFont(); if fnt then count:SetFont(fnt, size or 12, fl) end end
		count:SetShadowColor(0, 0, 0, 1); count:SetShadowOffset(1, -1)
	end
	local function Fit()
		local t = title:GetText() or ""
		local c = count and count:GetText() or ""
		local w = ((icon and icon:IsShown()) and 31 or 13) + (title:GetStringWidth() or 0)
		if c ~= "" then w = w + 7 + (count:GetStringWidth() or 0) end
		rb:SetWidth(math.max(40, w + 12))
		rb:SetShown(t ~= "" or c ~= "")
		rb:Tint()
	end
	local setT, setC = title.SetText, count and count.SetText
	title.SetText = function(self, v) setT(self, v); Fit() end
	if count then count.SetText = function(self, v) setC(self, v); Fit() end end
	-- refreshes paint titles gold; on the cloth they read cream (dim stays dim)
	local setColor = title.SetTextColor
	title.SetTextColor = function(self, r, g, b)
		if r == GOLD[1] and g == GOLD[2] and b == GOLD[3] then setColor(self, CREAM[1], CREAM[2], CREAM[3]) else setColor(self, r, g, b) end
	end
	title:SetTextColor(GOLD[1], GOLD[2], GOLD[3])
	if icon then hooksecurefunc(icon, "Show", Fit); hooksecurefunc(icon, "Hide", Fit) end
	Fit()
	return rb
end

-- a rounded capsule (Stats' pill): pill:Set(text, fillColor, textColor); plain text when fill is nil
local function Capsule(parent, h)
	local pill = CreateFrame("Frame", nil, parent)
	pill:SetHeight(h)
	local r = h / 2
	local parts = {}
	for _, side in ipairs({ "LEFT", "RIGHT" }) do
		parts[#parts + 1] = HalfCap(pill, h, side, { 1, 1, 1, 1 }, "ARTWORK", 1)
	end
	local mid = pill:CreateTexture(nil, "ARTWORK", nil, 1)
	mid:SetPoint("TOPLEFT", r, 0); mid:SetPoint("BOTTOMRIGHT", -r, 0)
	parts[#parts + 1] = mid
	pill.text = Text(pill, "GameFontHighlightSmall", 1, 1, 1)
	pill.text:SetPoint("CENTER", 0, 0)
	pill.text:SetShadowColor(0, 0, 0, 0.8); pill.text:SetShadowOffset(1, -1)
	pill.text:SetWordWrap(false)
	function pill:Set(text, fill, tc)
		self.text:SetText(text)
		tc = tc or { 1, 1, 1 }
		self.text:SetTextColor(tc[1], tc[2], tc[3])
		for _, t in ipairs(parts) do
			if fill then t:SetColorTexture(fill[1], fill[2], fill[3], fill[4] or 1); t:Show() else t:Hide() end
		end
		self:SetWidth(math.ceil(math.max(h * 2, (self.text:GetStringWidth() or 30) + (fill and h + 6 or 4))))
	end
	return pill
end

-- hand-drawn "Filter" style button (Friends window look): toggles and dropdowns
local FB_EDGE = { 0.50, 0.42, 0.29 }
local function FilterButton(parent, text, w, h, withArrow)
	if TAVERN then return Plate(parent, text, w, h, withArrow) end
	local b = CreateFrame("Button", nil, parent, "BackdropTemplate")
	b:SetSize(w, h)
	b:SetBackdrop({ bgFile = WHITE8, edgeFile = "Interface\\Tooltips\\UI-Tooltip-Border", edgeSize = 12,
		insets = { left = 3, right = 3, top = 3, bottom = 3 } })
	b:SetBackdropColor(0.10, 0.10, 0.11, 1)
	b:SetBackdropBorderColor(FB_EDGE[1], FB_EDGE[2], FB_EDGE[3], 1)
	local body = b:CreateTexture(nil, "BACKGROUND", nil, 1)
	body:SetPoint("TOPLEFT", 3, -3); body:SetPoint("BOTTOMRIGHT", -3, 3)
	body:SetColorTexture(1, 1, 1, 1)
	if not pcall(function() body:SetGradient("VERTICAL", CreateColor(0.06, 0.06, 0.065, 1), CreateColor(0.24, 0.235, 0.24, 1)) end) then
		body:SetColorTexture(0.15, 0.15, 0.16, 1)
	end
	local hover = b:CreateTexture(nil, "HIGHLIGHT")
	hover:SetPoint("TOPLEFT", 3, -3); hover:SetPoint("BOTTOMRIGHT", -3, 3)
	hover:SetColorTexture(GOLD[1], GOLD[2], GOLD[3], 0.12)
	hover:SetBlendMode("ADD")
	local fs = Text(b, "GameFontNormal", GOLD[1], GOLD[2], GOLD[3])
	if withArrow then
		fs:SetPoint("LEFT", 10, 0); fs:SetPoint("RIGHT", -24, 0); fs:SetJustifyH("LEFT")
		local caret = b:CreateTexture(nil, "OVERLAY")
		caret:SetSize(14, 14); caret:SetPoint("RIGHT", -7, -3)
		caret:SetTexture("Interface\\Buttons\\Arrow-Down-Up"); caret:SetVertexColor(GOLD[1], GOLD[2], GOLD[3])
	else
		fs:SetPoint("LEFT", 6, 0); fs:SetPoint("RIGHT", -6, 0); fs:SetJustifyH("CENTER")
	end
	fs:SetWordWrap(false)
	fs:SetText(text or "")
	b.text = fs
	function b:SetActive(on)
		self.active = on
		local e = on and GOLD or FB_EDGE
		self:SetBackdropBorderColor(e[1], e[2], e[3], 1)
		if on then fs:SetTextColor(1, 1, 1) else fs:SetTextColor(GOLD[1], GOLD[2], GOLD[3]) end
	end
	function b:SetEnabledLook(on)
		self:SetEnabled(on)
		self:SetAlpha(on and 1 or 0.45)
	end
	b:SetActive(false)
	return b
end

-- the game's red button, falling back to a plain one
local function ActionButton(parent, text, w, h)
	if TAVERN then return Plate(parent, text, w, h or 22) end
	local ok, b = pcall(CreateFrame, "Button", nil, parent, "UIPanelButtonTemplate")
	if ok and b then
		b:SetSize(w, h or 22)
		b:SetText(text)
		b.text = b:GetFontString()
		function b:SetEnabledLook(on) self:SetEnabled(on) end
		return b
	end
	return FilterButton(parent, text, w, h or 22)
end

local function EditBox(parent, w, maxLetters)
	local ok, e = pcall(CreateFrame, "EditBox", nil, parent, "InputBoxTemplate")
	if not ok or not e then
		e = CreateFrame("EditBox", nil, parent, "BackdropTemplate")
		e:SetBackdrop({ bgFile = WHITE8, edgeFile = WHITE8, edgeSize = 1 })
		e:SetBackdropColor(0, 0, 0, 0.6)
		e:SetBackdropBorderColor(0.4, 0.4, 0.4, 1)
		e:SetFontObject(ChatFontNormal)
		e:SetTextInsets(6, 6, 0, 0)
	end
	e:SetSize(w, 22)
	e:SetAutoFocus(false)
	if maxLetters then e:SetMaxLetters(maxLetters) end
	e:SetScript("OnEscapePressed", function(self) self:ClearFocus() end)
	e:SetScript("OnEnterPressed", function(self) self:ClearFocus() end)
	return e
end

-- the blue "new / updated" diamond (Blizzard's Guild & Communities unread mark). d:Set(ev) shows it
-- when the event changed since you last looked; hover lists what changed; a click goes to the parent.
local function NewsTip(owner, ev, lines, hint)
	GameTooltip:SetOwner(owner, "ANCHOR_RIGHT")
	EVC.SeenTooltip(GameTooltip, ev, lines)
	if hint then GameTooltip:AddLine(hint, 0.6, 0.6, 0.6) end
	-- one size for every line (the first tooltip line is normally the big header font); changing the
	-- font resets its color, so put the diamond blue back
	if GameTooltipTextLeft1 and GameTooltipText then
		GameTooltipTextLeft1:SetFontObject(GameTooltipText)
		GameTooltipTextLeft1:SetTextColor(0.4, 0.85, 1)
	end
	GameTooltip:Show()
end
local function NewsTipHide()
	if GameTooltipTextLeft1 and GameTooltipHeaderText then GameTooltipTextLeft1:SetFontObject(GameTooltipHeaderText) end
	GameTooltip:Hide()
end

local function Diamond(parent, size)
	local d = CreateFrame("Button", nil, parent)
	d:SetSize(size, size)
	d:SetFrameLevel(parent:GetFrameLevel() + 6)
	d.tex = d:CreateTexture(nil, "OVERLAY")
	d.tex:SetAllPoints()
	if not pcall(d.tex.SetAtlas, d.tex, EVC.DIAMOND) or not d.tex:GetAtlas() then
		d.tex:SetColorTexture(0.3, 0.8, 1, 1)
	end
	d:SetScript("OnEnter", function(self)
		if self.changes then NewsTip(self, self.ev, self.changes, "Open the event to clear it.") end
	end)
	d:SetScript("OnLeave", NewsTipHide)
	d:SetScript("OnClick", function(self)
		local fn = parent:GetScript("OnClick")
		if fn then fn(parent, "LeftButton") end
	end)
	function d:Set(ev)
		self.ev = ev
		self.changes = ev and EVC.SeenChanges and EVC.SeenChanges(ev) or nil
		self:SetShown(self.changes ~= nil)
	end
	d:Hide()
	return d
end

-- an EditBox with a grey hint shown while it's empty
local function HintBox(parent, w, maxLetters, hint)
	local e = EditBox(parent, w, maxLetters)
	local h = e:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
	h:SetPoint("LEFT", 6, 0); h:SetText(hint)
	if maxLetters then
		e.count = e:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
		e.count:SetPoint("LEFT", e, "RIGHT", 8, 0)
	end
	local function upd()
		local t = e:GetText() or ""
		h:SetShown(t == "" and not e:HasFocus())
		if e.count then
			e.count:SetText(#t .. " / " .. maxLetters)
			if #t >= maxLetters then e.count:SetTextColor(1, 0.6, 0.2) else e.count:SetTextColor(0.6, 0.6, 0.6) end
		end
	end
	e:HookScript("OnTextChanged", upd)
	e:HookScript("OnEditFocusGained", upd)
	e:HookScript("OnEditFocusLost", upd)
	e.Hint = upd
	-- new letter limit (text already longer stays until it's saved, then it's cut)
	function e.SetLimit(n)
		if not maxLetters or n == maxLetters then return end
		maxLetters = n
		e:SetMaxLetters(n)
		upd()
	end
	upd()
	return e
end

-- ---------- minimal scroll bar ----------
-- A thin track with a draggable gold thumb, only shown when a list has more rows than fit.
-- owner: the frame it sits on; x: offset from owner's right edge; top / height: track position.
-- onScroll(newOffset) is called while dragging. Call bar:Update(offset, total, visible) on refresh.
local function ScrollBar(owner, x, top, height, onScroll)
	local bar = CreateFrame("Frame", nil, owner)
	bar:SetSize(6, height)
	bar:SetPoint("TOPRIGHT", owner, "TOPRIGHT", x, top)
	bar:SetFrameLevel(owner:GetFrameLevel() + 5)
	local track = bar:CreateTexture(nil, "BACKGROUND")
	track:SetPoint("TOP"); track:SetPoint("BOTTOM"); track:SetWidth(3)
	track:SetColorTexture(1, 1, 1, 0.07)
	local thumb = CreateFrame("Button", nil, bar)
	thumb:SetWidth(6)
	local tex = thumb:CreateTexture(nil, "ARTWORK")
	tex:SetPoint("TOP"); tex:SetPoint("BOTTOM"); tex:SetWidth(4)
	tex:SetColorTexture(GOLD[1], GOLD[2], GOLD[3], 0.55)
	thumb:SetScript("OnEnter", function() tex:SetColorTexture(GOLD[1], GOLD[2], GOLD[3], 0.9) end)
	thumb:SetScript("OnLeave", function() if not bar.dragging then tex:SetColorTexture(GOLD[1], GOLD[2], GOLD[3], 0.55) end end)
	bar.offset, bar.total, bar.visible = 0, 0, 0
	local function room() return height - thumb:GetHeight() end
	thumb:SetScript("OnMouseDown", function()
		local _, y = GetCursorPosition()
		bar.dragging = { y = y / bar:GetEffectiveScale(), offset = bar.offset }
		thumb:SetScript("OnUpdate", function()
			local d = bar.dragging
			if not d then return end
			local _, cy = GetCursorPosition()
			local dy = d.y - cy / bar:GetEffectiveScale()
			local max = bar.total - bar.visible
			if room() <= 0 or max <= 0 then return end
			local new = math.max(0, math.min(max, math.floor(d.offset + dy / room() * max + 0.5)))
			if new ~= bar.offset then onScroll(new) end
		end)
	end)
	thumb:SetScript("OnMouseUp", function()
		bar.dragging = nil
		thumb:SetScript("OnUpdate", nil)
		tex:SetColorTexture(GOLD[1], GOLD[2], GOLD[3], 0.55)
	end)
	function bar:Update(offset, total, visible)
		self.offset, self.total, self.visible = offset, total, visible
		if total <= visible then self:Hide() return end
		self:Show()
		local h = math.max(18, math.floor(height * visible / total))
		thumb:SetHeight(h)
		thumb:ClearAllPoints()
		thumb:SetPoint("TOP", self, "TOP", 0, -math.floor((height - h) * offset / (total - visible) + 0.5))
	end
	bar:Hide()
	return bar
end

-- ---------- pick list (our own dropdown menu) ----------
-- entries: { text = , value = , checked = , disabled = , color = {r,g,b} }
local function ShowPick(anchor, entries, onPick, width)
	if menu and menu:IsShown() and menu.anchor == anchor then menu:Hide() return end
	if not menu then
		menu = Box(UIParent, 0.06, 0.055, 0.05, 0.98, 0.45)
		menu:SetFrameStrata("FULLSCREEN_DIALOG")
		menu:SetClampedToScreen(true)
		menu:EnableMouse(true)
		menu:EnableMouseWheel(true)
		menu.rows = {}
		menu:SetScript("OnMouseWheel", function(self, delta)
			self.offset = math.max(0, math.min(#self.entries - self.visible, self.offset - delta * 3))
			self:Fill()
		end)
		function menu:Fill()
			for i, row in ipairs(self.rows) do
				local e = self.entries[i + self.offset]
				if e then
					row.text:SetText((e.checked and "|cffffd100> |r" or "") .. e.text)
					local c = e.color or (e.disabled and DIM) or { 1, 1, 1 }
					row.text:SetTextColor(c[1], c[2], c[3])
					-- optional right-hand detail (e.g. a size), lined up on the right edge
					row.right:SetText(e.right or "")
					row.text:SetPoint("RIGHT", e.right and -62 or -6, 0)
					row.entry = e
					row:Show()
				else
					row:Hide()
				end
			end
			if self.bar then self.bar:Update(self.offset, #self.entries, self.visible) end
		end
		tinsert(UISpecialFrames, "EverCalendarMenu")
		_G.EverCalendarMenu = menu
		-- close when you click anywhere outside the menu (clicking its own button still toggles it)
		local okReg = pcall(menu.RegisterEvent, menu, "GLOBAL_MOUSE_DOWN")
		if okReg then
			menu:SetScript("OnEvent", function(self, event)
				if event ~= "GLOBAL_MOUSE_DOWN" or not self:IsShown() then return end
				if self:IsMouseOver() then return end
				if self.anchor and self.anchor.IsMouseOver and self.anchor:IsMouseOver() then return end
				self:Hide()
			end)
		else
			-- older clients: an invisible full-screen catcher behind the menu
			local catcher = CreateFrame("Button", nil, UIParent)
			catcher:SetAllPoints(UIParent)
			catcher:SetFrameStrata("FULLSCREEN")
			catcher:RegisterForClicks("AnyUp")
			catcher:SetScript("OnClick", function() menu:Hide() end)
			catcher:Hide()
			menu:HookScript("OnShow", function() catcher:Show() end)
			menu:HookScript("OnHide", function() catcher:Hide() end)
		end
	end
	menu.anchor = anchor
	menu.entries = entries
	menu.offset = 0
	width = width or math.max(160, anchor:GetWidth())
	-- grow to fit the longest entry so nothing wraps (capped)
	if not menu.measure then menu.measure = Text(menu, "GameFontHighlightSmall"); menu.measure:Hide() end
	local need = 0
	for _, e in ipairs(entries) do
		menu.measure:SetText("> " .. tostring(e.text or ""))
		local w = (menu.measure:GetStringWidth() or 0) + 34 + (e.right and 60 or 0)
		if w > need then need = w end
	end
	for _, e in ipairs(entries) do if e.right then need = math.max(need, 230) break end end
	width = math.min(360, math.max(width, math.ceil(need)))
	local visible = math.min(#entries, 16)
	menu.visible = visible
	if menu.bar then menu.bar:Hide() end
	menu.bar = nil
	if #entries > visible then
		menu.bar = menu.bars and menu.bars[visible]
		if not menu.bar then
			menu.bars = menu.bars or {}
			menu.bar = ScrollBar(menu, -3, -4, visible * 20, function(o) menu.offset = o; menu:Fill() end)
			menu.bars[visible] = menu.bar
		end
	end
	for i = #menu.rows + 1, visible do
		local row = CreateFrame("Button", nil, menu)
		row:SetHeight(20)
		row:SetPoint("TOPLEFT", 4, -4 - (i - 1) * 20)
		row:SetPoint("RIGHT", -10, 0)
		local hl = row:CreateTexture(nil, "HIGHLIGHT")
		hl:SetAllPoints(); hl:SetColorTexture(GOLD[1], GOLD[2], GOLD[3], 0.15)
		row.text = Text(row, "GameFontHighlightSmall")
		row.text:SetPoint("LEFT", 6, 0); row.text:SetPoint("RIGHT", -6, 0); row.text:SetJustifyH("LEFT")
		row.text:SetWordWrap(false)
		row.right = Text(row, "GameFontHighlightSmall", DIM[1], DIM[2], DIM[3])
		row.right:SetPoint("RIGHT", -6, 0)
		row.right:SetJustifyH("RIGHT")
		row:SetScript("OnClick", function(self)
			local e = self.entry
			if not e or e.disabled then return end
			menu:Hide()
			menu.onPick(e.value, e)
		end)
		menu.rows[i] = row
	end
	for i = visible + 1, #menu.rows do menu.rows[i]:Hide() end
	menu.onPick = onPick
	menu:SetSize(width, visible * 20 + 8)
	menu:ClearAllPoints()
	menu:SetPoint("TOPLEFT", anchor, "BOTTOMLEFT", 0, -2)
	menu:Fill()
	menu:Show()
end
EVC.ShowPick = ShowPick

-- ---------- status helpers ----------
local function MyStatus(ev)
	local mine = EVC.MySignup(ev.id)
	if not mine then
		-- maybe you answered on the game calendar only
		local r = EVC.RosterFor(ev)
		local pid = EVC.MyPlayerId()
		local p = r.byPl[pid]
		if p then return p.slot == "R" and "raid" or "bench", p end
		for _, x in ipairs(r.tent) do if x.pl == pid then return "tent" end end
		for _, x in ipairs(r.decl) do if x.pl == pid then return "decl" end end
		return "none"
	end
	if mine.st == "A" then
		local p = EVC.RosterFor(ev).byPl[mine.pl]
		if p and p.slot == "R" then return "raid", p end
		return "bench", p
	end
	return mine.st == "T" and "tent" or "decl"
end

local STATUS_TEXT = {
	raid = { "Accepted", GOOD }, bench = { "Bench", BENCH_C }, tent = { "Tentative", WARN },
	decl = { "Declined", BAD }, none = { "Not signed up", DIM },
}
-- role slot counts: green = full, yellow = partly filled, white = nobody yet
local function CountColor(have, want)
	if want > 0 and have >= want then return GOOD end
	if have > 0 then return WARN end
	return { 1, 1, 1 }
end
local function Hex(c) return string.format("|cff%02x%02x%02x", c[1] * 255, c[2] * 255, c[3] * 255) end
local function CountText(have, want) return Hex(CountColor(have, want)) .. have .. "/" .. want .. "|r" end

local function StatusLabel(ev)
	if ev.cancelled then return "Cancelled", BAD end
	local st, p = MyStatus(ev)
	local t = STATUS_TEXT[st]
	local s = t[1]
	if st == "raid" and p and p.role then s = s .. " - " .. EVC.ROLE_NAME[p.role] end
	if st == "raid" and p and p.grp then s = s .. " (G" .. p.grp .. ")" end
	if st == "raid" and not ev.roles then s = "Going" end
	return s, t[2], st
end

local function TimeRange(ev)
	return EVC.FmtTime(ev.start) .. " - " .. EVC.FmtTime(ev.finish) .. "  (" .. EVC.Dur(ev.len) .. ")"
end

-- the character you're signing up with (defaults to the one you're on)
EVC.signChar = nil
local function SignChar()
	local chars = EVC.MyChars()
	if EVC.signChar then
		for _, c in ipairs(chars) do if c.name == EVC.signChar then return c end end
	end
	local me = EVC.Me()
	for _, c in ipairs(chars) do if c.name == me then return c end end
	if chars[1] then return chars[1] end
	return { name = me, class = EVC.MyClass() }
end

-- roles picked in the roster view, in click order (per event)
local pickedRoles = {}
local function RolesFor(ev, char)
	local key = ev.id .. "|" .. char.name
	if pickedRoles[key] then return pickedRoles[key] end
	local mine = EVC.MySignup(ev.id)
	if mine and mine.ch == char.name and type(mine.roles) == "table" and #mine.roles > 0 then
		pickedRoles[key] = EVC.Copy(mine.roles)
	else
		pickedRoles[key] = EVC.SuggestRoles(char.name, char.class)
	end
	return pickedRoles[key]
end

-- quick sign-up from the list: needs roles; if we can't tell, open the raid instead
local function QuickSign(ev, status)
	if ev.cancelled then return end
	local char = SignChar()
	local roles = ev.roles and RolesFor(ev, char) or {}
	if ev.roles and status ~= "D" and #roles == 0 then
		EVC.Print("pick your role(s) first.")
		EVC.ShowEvent(ev)
		return
	end
	EVC.SignUp(ev, status, char.name, char.class, roles)
	if EVC.GameSignUp then EVC.GameSignUp(ev, status) end -- same click updates the game calendar
end

-- ===================================================================================
-- Upcoming
-- ===================================================================================
local ROW_H, ROWS = 50, 9

local function NoGuildText(p)
	if not EVC.Store() then
		p.empty:SetText("Join a guild to use EverCalendar.\n\nType |cffe8b04b/evc demo|r to try it with a made-up guild.")
		return true
	end
	return false
end

local function BuildUpcoming(p)
	p.head = Text(p, "GameFontNormal", GOLD[1], GOLD[2], GOLD[3])
	p.head:SetPoint("TOPLEFT", 4, 0)
	p.note = Text(p, "GameFontHighlightSmall", DIM[1], DIM[2], DIM[3])
	p.note:SetPoint("TOPRIGHT", -4, -2)
	p.note:SetText("")
	-- officers: put raid nights on the game calendar (must be a click)
	p.publish = ActionButton(p, "Publish to Game Calendar", 250, 22)
	p.publish:SetPoint("TOPRIGHT", -2, 3)
	p.publish:SetScript("OnClick", function() EVC.GamePublish() end)
	Tip(p.publish, function(tt)
		tt:AddLine("Publish to Game Calendar")
		tt:AddLine("Adds the next event to the game's calendar as a guild sign-up event, with its notes as the description. Members without the addon can then sign up there.", 1, 1, 1, true)
		tt:AddLine("The game allows one new event per click, so click once per event.", 1, 0.82, 0, true)
		local list = EVC.GameUnpublished and EVC.GameUnpublished() or {}
		if list[1] then
			tt:AddLine(" ")
			tt:AddLine("Not on the game calendar yet:", GOLD[1], GOLD[2], GOLD[3])
			for i = 1, math.min(6, #list) do tt:AddLine(EVC.FmtDay(list[i].start) .. " " .. EVC.FmtTime(list[i].start) .. "  " .. list[i].name, 1, 1, 1) end
		end
	end)
	p.empty = Text(p, "GameFontHighlight", DIM[1], DIM[2], DIM[3])
	p.empty:SetPoint("CENTER", 0, 30)
	p.empty:SetJustifyH("CENTER")
	p.setup = ActionButton(p, "Set Up Events", 180, 24)
	p.setup:SetPoint("TOP", p.empty, "BOTTOM", 0, -16)
	p.setup:SetScript("OnClick", function() EVC.officerSub = "rules"; EVC.Show("officer") end)
	p.offset = 0
	p:EnableMouseWheel(true)
	p:SetScript("OnMouseWheel", function(self, delta)
		self.offset = math.max(0, math.min((self.count or 0) - ROWS, self.offset - delta))
		EVC.Refresh()
	end)
	p.rows = {}
	for i = 1, ROWS do
		local row = CreateFrame("Button", nil, p)
		row:SetSize(W - 52, ROW_H)
		row:SetPoint("TOPLEFT", 0, -24 - (i - 1) * (ROW_H + 6))
		row.card = Card(row)
		row.card:SetAllPoints()
		row.card:SetFrameLevel(math.max(0, row:GetFrameLevel() - 1)) -- behind the row's text
		local hl = row:CreateTexture(nil, "HIGHLIGHT")
		hl:SetPoint("TOPLEFT", 3, -3); hl:SetPoint("BOTTOMRIGHT", -3, 3)
		hl:SetColorTexture(GOLD[1], GOLD[2], GOLD[3], 0.07)
		row.day = Text(row, "GameFontNormalLarge", GOLD[1], GOLD[2], GOLD[3])
		row.day:SetPoint("TOPLEFT", 14, -8); row.day:SetWidth(64); row.day:SetJustifyH("CENTER")
		row.date = Text(row, "GameFontHighlightSmall", DIM[1], DIM[2], DIM[3])
		row.date:SetPoint("TOP", row.day, "BOTTOM", 0, -2); row.date:SetWidth(64); row.date:SetJustifyH("CENTER")
		row.typeIcon = row:CreateTexture(nil, "ARTWORK")
		row.typeIcon:SetSize(30, 30)
		row.typeIcon:SetPoint("LEFT", row, "LEFT", 88, 0)
		row.typeIcon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
		row.name = Text(row, "GameFontNormalLarge", 1, 0.85, 0.5)
		row.name:SetPoint("TOPLEFT", 126, -8)
		row.name:SetWordWrap(false); row.name:SetJustifyH("LEFT")
		row.diamond = Diamond(row, 20)
		row.diamond:SetPoint("CENTER", row, "LEFT", 3, 0)
		row.code = Text(row, "GameFontHighlightSmall", DIM[1], DIM[2], DIM[3])
		row.code:SetPoint("LEFT", row.name, "RIGHT", 8, 0)
		-- small icons after the raid code: notes (hover to read) and "on the game calendar"
		local function Badge(tex, tip)
			local b = CreateFrame("Button", nil, row)
			b:SetSize(16, 16)
			local t = b:CreateTexture(nil, "ARTWORK")
			t:SetAllPoints()
			t:SetTexture(tex)
			b.tex = t
			b:SetScript("OnEnter", function(self)
				if row.ev and EVC.GameOpen then EVC.GameOpen(row.ev) end
				GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
				tip(GameTooltip, row.ev)
				GameTooltip:Show()
			end)
			b:SetScript("OnLeave", function() GameTooltip:Hide() end)
			b:SetScript("OnClick", function() if row.ev then EVC.ShowEvent(row.ev) end end)
			b:Hide()
			return b
		end
		row.noteIcon = Badge("Interface\\Icons\\INV_Scroll_03", function(tt, ev)
			tt:AddLine("Notes", GOLD[1], GOLD[2], GOLD[3])
			if ev and ev.zone then tt:AddLine("Where: " .. ev.zone, 1, 0.82, 0) end
			if ev and ev.note then tt:AddLine(ev.note, 1, 1, 1, true) end
		end)
		row.noteIcon.tex:SetTexCoord(0.08, 0.92, 0.08, 0.92)
		row.calIcon = Badge("Interface\\RaidFrame\\ReadyCheck-Ready", function(tt)
			tt:AddLine("On the game calendar")
			tt:AddLine("Guild members without the addon can sign up in the game's calendar.", 1, 1, 1, true)
		end)
		row.sub = Text(row, "GameFontHighlightSmall", 0.8, 0.8, 0.8)
		row.sub:SetPoint("TOPLEFT", row.name, "BOTTOMLEFT", 0, -3)
		-- layout (row is 968 wide): day 14-78 | name + time 88-375 | role counts 380-560 (bench under them)
		-- | your status 566-740 | Yes / Maybe / No 750-956
		row.sub:SetWidth(250); row.sub:SetWordWrap(false); row.sub:SetJustifyH("LEFT")
		row.roles = {}
		for j, R in ipairs(EVC.ROLES) do
			local ic = row:CreateTexture(nil, "OVERLAY")
			ic:SetSize(18, 18)
			ic:SetPoint("TOPLEFT", row, "TOPLEFT", 380 + (j - 1) * 62, -9)
			SetRoleIcon(ic, R)
			local t = Text(row, "GameFontHighlight")
			t:SetPoint("LEFT", ic, "RIGHT", 4, 0)
			row.roles[R] = t
			row.roleIcons = row.roleIcons or {}
			row.roleIcons[R] = ic
		end
		-- second line under the counts: where the event is (not shown for raids/battlegrounds)
		row.pin = row:CreateTexture(nil, "OVERLAY")
		row.pin:SetSize(14, 14)
		row.pin:SetPoint("TOPLEFT", row, "TOPLEFT", 381, -30)
		row.pin:SetTexture("Interface\\Icons\\INV_Misc_Map_01")
		row.pin:SetTexCoord(0.08, 0.92, 0.08, 0.92)
		row.bench = Text(row, "GameFontHighlightSmall", 1, 0.82, 0)
		row.bench:SetPoint("LEFT", row.pin, "RIGHT", 4, 0)
		row.bench:SetWidth(166); row.bench:SetJustifyH("LEFT"); row.bench:SetWordWrap(false)
		row.going = Text(row, "GameFontHighlight", 1, 1, 1)
		row.going:SetPoint("TOPLEFT", row, "TOPLEFT", 382, -10)
		row.status = Text(row, "GameFontHighlight")
		row.status:SetWidth(174)
		row.status:SetJustifyH("RIGHT")
		row.status:SetWordWrap(false)
		row.leader = Text(row, "GameFontHighlightSmall", DIM[1], DIM[2], DIM[3])
		row.leader:SetPoint("TOPLEFT", row, "TOPLEFT", 566, -30)
		row.leader:SetWidth(174)
		row.leader:SetJustifyH("RIGHT")
		row.leader:SetWordWrap(false)
		row.btn = {}
		local defs = { { "A", "Yes" }, { "T", "Maybe" }, { "D", "No" } }
		for j, d in ipairs(defs) do
			local b = FilterButton(row, d[2], 66, 24)
			b:SetPoint("RIGHT", row, "RIGHT", -12 - (3 - j) * 70, 0)
			b:SetScript("OnClick", function() if row.ev then QuickSign(row.ev, d[1]) end end)
			row.btn[d[1]] = b
		end
		row:SetScript("OnClick", function(self) if self.ev then EVC.ShowEvent(self.ev) end end)
		row:SetScript("OnEnter", function(self)
			if self.ev and EVC.GameOpen then EVC.GameOpen(self.ev) end
			if self.groups then
				GameTooltip:SetOwner(self, "ANCHOR_CURSOR")
				GameTooltip:AddLine(EVC.EvName(self.ev), GOLD[1], GOLD[2], GOLD[3])
				GameTooltip:AddLine(self.groups .. (self.groups == 1 and " group" or " groups") .. " of 5 so far", 1, 1, 1)
				if (self.maxGroups or 1) > self.groups then
					GameTooltip:AddLine("Room for up to " .. self.maxGroups .. " groups - more signups start another group.", 1, 0.86, 0.35, true)
				end
				GameTooltip:Show()
			end
		end)
		row:SetScript("OnLeave", function() GameTooltip:Hide() end)
		for _, b in pairs(row.btn) do
			b:HookScript("OnEnter", function() if row.ev and EVC.GameOpen then EVC.GameOpen(row.ev) end end)
		end
		p.rows[i] = row
	end
end

local function RefreshUpcoming(p)
	local events = EVC.Store() and EVC.Upcoming(35) or {}
	p.count = #events
	if p.offset > math.max(0, #events - ROWS) then p.offset = math.max(0, #events - ROWS) end
	if not p.bar then
		p.bar = ScrollBar(p, -1, -24, ROWS * (ROW_H + 6) - 6, function(o) p.offset = o; EVC.Refresh() end)
	end
	p.bar:Update(p.offset, #events, ROWS)
	local unpub = (EVC.GameUnpublished and EVC.CanRunNights()) and EVC.GameUnpublished() or {}
	p.publish:SetShown(#unpub > 0)
	local busy = EVC.gc and EVC.gc.publishing
	p.publish:SetText(busy and "Publishing..." or (unpub[1] and ("Publish " .. unpub[1].code .. " " .. EVC.FmtDay(unpub[1].start) .. "  (" .. #unpub .. " left)") or "Publish"))
	p.publish:SetEnabled(not busy)
	local guild = EVC.GuildName()
	p.head:SetText(guild and string.format("%s  -  %d event%s coming up", guild, #events, #events == 1 and "" or "s") or "")
	local empty = #events == 0
	p.empty:SetShown(empty)
	p.setup:Hide()
	if empty and not NoGuildText(p) then
		if EVC.CanRunNights() then
			p.empty:SetText("No events set up yet.")
			p.setup:Show()
		else
			p.empty:SetText("No events scheduled yet.\nAsk an officer or Raid Leader to set up the guild's events.")
		end
	end
	local today = EVC.T(EVC.Now()).days
	for i, row in ipairs(p.rows) do
		local ev = events[i + p.offset]
		row.ev = ev
		if ev then
			local t = EVC.T(ev.start)
			row.day:SetText(t.days == today and "TODAY" or t.days == today + 1 and "TMRW" or EVC.WDAY[t.wday]:upper())
			row.date:SetText(EVC.MONTH[t.month] .. " " .. t.day)
			row.name:SetText(EVC.EvName(ev))
			-- custom names can be long (v0.7.0): cap the width so the code and badges stay on the row
			row.name:SetWidth(0); row.name:SetWidth(math.min((row.name:GetStringWidth() or 100) + 2, 300))
			row.code:SetText(ev.code)
			row.diamond:Set(ev)
			row.typeIcon:SetTexture(EVC.EventIcon(ev))
			row.typeIcon:SetDesaturated(ev.cancelled and true or false)
			-- the "on the game calendar" check is a publishing status, so only staff see it
			local onCal = EVC.CanRunNights() and EVC.GameAvailable and EVC.GameAvailable() and EVC.GameFind(ev) and true or false
			local prev = row.code
			for _, ic in ipairs({ { row.noteIcon, ev.note ~= nil or ev.zone ~= nil }, { row.calIcon, onCal } }) do
				ic[1]:ClearAllPoints()
				if ic[2] then
					ic[1]:SetPoint("LEFT", prev, "RIGHT", 6, 0)
					ic[1]:Show()
					prev = ic[1]
				else
					ic[1]:Hide()
				end
			end
			-- status sits in the middle, or on top with the raid leader underneath
			row.leader:SetText(ev.leader and ("Leader: " .. EVC.Short(ev.leader)) or "")
			row.status:ClearAllPoints()
			if ev.leader then row.status:SetPoint("TOPLEFT", row, "TOPLEFT", 566, -10)
			else row.status:SetPoint("LEFT", row, "LEFT", 566, 0) end
			row.sub:SetText(TimeRange(ev))
			local r = EVC.RosterFor(ev)
			for _, R in ipairs(EVC.ROLES) do
				local have, want = r.count[R], r.targets[R]
				local t = row.roles[R]
				local grow = ev.type == "dungeon" and (r.groupCount or 1) < (r.maxGroups or 1)
				if (ev.size or 0) == 0 then
					-- no limit: the slots aren't a cap, so just the count (like the tavern list)
					t:SetText(have); t:SetTextColor(1, 1, 1)
				else
					t:SetText(have .. "/" .. want .. (grow and "+" or ""))
					local c = (grow and have >= want) and { 1, 1, 1 } or CountColor(have, want)
					t:SetTextColor(c[1], c[2], c[3])
				end
				t:SetShown(ev.roles); row.roleIcons[R]:SetShown(ev.roles)
			end
			row.going:SetShown(not ev.roles)
			row.going:SetText(not ev.roles and ((r.total or 0) .. " going" .. ((ev.size or 0) > 0 and (" of " .. ev.size) or "") .. (#r.tent > 0 and ("  |cffffcc33" .. #r.tent .. " maybe|r") or "")) or "")
			row.bench:SetText(ev.zone or "")
			row.pin:SetShown(ev.zone ~= nil)
			row.groups = (ev.type == "dungeon" and r.groupCount) or nil
			row.maxGroups = r.maxGroups
			local s, c, st = StatusLabel(ev)
			row.status:SetText(s)
			row.status:SetTextColor(c[1], c[2], c[3])
			row.btn.A:SetActive(st == "raid" or st == "bench")
			row.btn.T:SetActive(st == "tent")
			row.btn.D:SetActive(st == "decl")
			for _, b in pairs(row.btn) do b:SetEnabledLook(not ev.cancelled) end
			row.card:SetEdge()
			if ev.cancelled then row.name:SetTextColor(0.6, 0.6, 0.6) else row.name:SetTextColor(1, 0.85, 0.5) end
			row:Show()
		else
			row:Hide()
		end
	end
end

-- ===================================================================================
-- Upcoming, tavern look: the next three events as featured cards, the rest in a list
-- grouped by week
-- ===================================================================================
local FEAT_N, FEAT_H, FEAT_GAP, FEAT_TOP = 3, 194, 12, -46
local LROW_H, LDIV_H, LGAP = 44, 22, 4
local NEED_BG = { 1, 0.78, 0.25 }
-- status capsule fills (Stats-style dark pills with white text); "Not signed up" stays plain text
local PILL_FILL = { raid = { 0.14, 0.42, 0.14 }, bench = { 0.55, 0.30, 0.08 }, tent = { 0.50, 0.40, 0.08 }, decl = { 0.45, 0.11, 0.08 } }
local PILL_CANCEL = { 0.52, 0.12, 0.09 }
local NEED_TX = { 1, 0.86, 0.35 }

-- Instance paintings, all confirmed in the Forever client by /evc artprobe (2026-11-29).
-- Each event is matched by its name, zone or chat code. Its own loading screen comes first (the classic
-- ones carry the World of Warcraft logo across the top, so they're zoomed into the lower part);
-- instances without one use their dungeon journal lore painting.
local LS = "Interface\\Glues\\LoadingScreens\\LoadScreen"
local EJL = "Interface\\EncounterJournal\\UI-EJ-LOREBG-"
local EJB = "Interface\\EncounterJournal\\UI-EJ-BACKGROUND-"
local LSZ = { 4 / 3, 0.55, 0.66, 0.70, 0.75 }  -- classic loading screen: aspect, zoom, center x, center y, art height (4:3 art fills only the top 3/4 of its texture)
local LSW = { 2, 0.80, 0.55, 0.50 }      -- newer widescreen loading screen (no logo band)
local EJZ = { 1, 0.60, 0.40, 0.35 }      -- journal painting (art sits in the upper-left of its texture)
local TOAST = { 2, 1, 0.62, 0.45 }       -- battleground toast painting
local EVENT_ART = {
	-- { keys (name / zone words, or exact chat codes), file, crop }
	{ { "warsong", "wsg" }, "Interface\\PVPFrame\\PvpBg-WarsongGulch-ToastBG", TOAST },
	{ { "arathi", "ab" }, "Interface\\PVPFrame\\PvpBg-ArathiBasin-ToastBG", TOAST },
	{ { "alterac", "av" }, "Interface\\PVPFrame\\PvpBg-AlteracValley-ToastBG", TOAST },
	{ { "ragefire", "rfc" }, LS .. "RagefireChasm", LSZ },
	{ { "wailing", "wc" }, LS .. "WailingCaverns", LSZ },
	{ { "deadmines", "vc", "dm1" }, LS .. "Deadmines", LSZ },
	{ { "shadowfang", "sfk" }, LS .. "ShadowfangKeep", LSZ },
	{ { "blackfathom", "bfd" }, LS .. "BlackfathomDeeps", LSZ },
	{ { "stockade", "stocks" }, LS .. "StormwindStockade", LSZ },
	{ { "gnomeregan", "gnomer" }, LS .. "Gnomeregan", LSZ },
	{ { "razorfenkraul", "rfk" }, LS .. "RazorfenKraul", LSZ },
	{ { "razorfendowns", "rfd" }, LS .. "RazorfenDowns", LSZ },
	{ { "scarlethalls" }, LS .. "ScarletHalls", LSW },
	{ { "scarlet", "sm" }, EJL .. "ScarletMonastery", EJZ },
	{ { "uldaman", "ulda" }, LS .. "Uldaman", LSZ },
	{ { "zulfarrak", "zf" }, LS .. "ZulFarrak", LSZ },
	{ { "maraudon", "mara" }, LS .. "Maraudon", LSZ },
	{ { "sunkentemple", "atalhakkar", "st" }, LS .. "SunkenTemple", LSZ },
	{ { "blackrockdepths", "brd" }, LS .. "BlackrockDepths", LSZ },
	{ { "upperblackrock", "ubrs" }, LS .. "UpperBlackrockSpire", LSW },
	{ { "blackrockspire", "lbrs" }, LS .. "BlackrockSpire", LSZ },
	{ { "diremaul", "dm" }, LS .. "DireMaul", LSZ },
	{ { "stratholme", "strat" }, EJL .. "Stratholme", EJZ },
	{ { "scholomance", "scholo" }, LS .. "Scholomance", LSZ },
	{ { "moltencore", "mc" }, LS .. "MoltenCore", LSZ },
	{ { "onyxia", "ony" }, EJB .. "OnyxiasLair", EJZ },
	{ { "blackwing", "bwl" }, LS .. "BlackwingLair", LSZ },
	{ { "zulgurub", "zg" }, LS .. "ZulGurub", LSZ },
	{ { "ruinsofahnqiraj", "aq20" }, EJL .. "RuinsOfAhnQiraj", EJZ },
	{ { "ahnqiraj", "aq40", "aq" }, EJL .. "TempleOfAhnQiraj", EJZ },
	{ { "naxxramas", "naxx" }, LS .. "Naxxramas", LSZ },
	{ { "karazhan", "kara" }, LS .. "Karazhan", LSZ },
	{ { "hyjal", "hs", "mh" }, LS .. "Hyjal", LSZ },
	{ { "cavernsoftime", "cot" }, EJL .. "CavernsOfTime", EJZ },
}
-- no match: one stand-in per type, so raids and dungeons still look different
local TYPE_ART = {
	raid = { LS .. "MoltenCore", LSZ }, dungeon = { LS .. "BlackrockDepths", LSZ },
	pvp = { LS .. "PvPBattleground", LSZ },
}
local function Squash(s) return (tostring(s or ""):lower():gsub("[^%a%d]", "")) end
local function EventArt(ev)
	local text = Squash(ev.name) .. " " .. Squash(ev.zone)
	local code = Squash(ev.code)
	for _, a in ipairs(EVENT_ART) do
		for _, k in ipairs(a[1]) do
			-- short keys (chat codes) must match the code exactly; longer ones can appear in the name or zone
			if (#k <= 4 and code == k) or (#k > 4 and text:find(k, 1, true)) then return a[2], a[3] end
		end
	end
	local t = TYPE_ART[ev.type or "raid"]
	if t then return t[1], t[2] end
end
-- crop a painting to fill w x h without stretching (like CSS cover); ta = texture width / height
local function CoverCrop(tex, w, h, ta, cx, cy, zoom, vmax)
	ta, vmax = ta or 2, vmax or 1
	local ra = w / math.max(1, h)
	local us, vs = 1, 1
	if ra > ta then vs = ta / ra else us = ra / ta end
	us, vs = us * (zoom or 1), vs * (zoom or 1)
	cx, cy = cx or 0.5, cy or 0.5
	local u0 = math.max(0, math.min(1 - us, cx - us / 2))
	local v0 = math.max(0, math.min(1 - vs, cy - vs / 2))
	tex:SetTexCoord(u0, u0 + us, v0 * vmax, (v0 + vs) * vmax)
end
local function SetPainting(tex, ev, w, h, maxA)
	local file, a = EventArt(ev)
	if not file or not pcall(tex.SetTexture, tex, file) or not tex:GetTexture() then tex:Hide() return end
	CoverCrop(tex, w, h, a[1], a[3], a[4], a[2], a[5])
	-- fades in from the left by its own transparency, so there's no visible box edge
	if not pcall(function() tex:SetGradient("HORIZONTAL", CreateColor(1, 1, 1, 0), CreateColor(1, 1, 1, maxA)) end) then
		tex:SetAlpha(maxA * 0.6)
	end
	tex:SetDesaturated(ev.cancelled and true or false)
	tex:Show()
end

-- status capsule: dark colored pill with white text, plain dim text for "Not signed up"
local function SetStatusPill(pill, ev)
	local s, c, st = StatusLabel(ev)
	if ev.cancelled then pill:Set(s, PILL_CANCEL)
	elseif PILL_FILL[st] then pill:Set(s, PILL_FILL[st])
	else pill:Set(s, nil, c) end
end

-- placard: EverBGStats' War Table card - dark vellum, worn bronze rounded edge, lighter toward the top;
-- the edge brightens on hover
local function Placard(f, gold)
	f:SetBackdrop({ bgFile = WHITE8, edgeFile = "Interface\\Tooltips\\UI-Tooltip-Border", edgeSize = 14,
		insets = { left = 3, right = 3, top = 3, bottom = 3 } })
	f:SetBackdropColor(CARD_FILL[1], CARD_FILL[2], CARD_FILL[3], 0.96)
	local glow = f:CreateTexture(nil, "BACKGROUND", nil, 1)
	glow:SetPoint("TOPLEFT", 3, -3); glow:SetPoint("BOTTOMRIGHT", -3, 3)
	VGrad(glow, { 0.22, 0.17, 0.12, 0.5 }, { 0.03, 0.02, 0.015, 0 })
	function f:SetGold(on)
		self.gold = on
		local c = on and METAL.hi or CARD_EDGE_T
		self:SetBackdropBorderColor(c[1], c[2], c[3], 1)
	end
	f:HookScript("OnEnter", function(self) self:SetBackdropBorderColor(0.86, 0.70, 0.40, 1) end)
	f:HookScript("OnLeave", function(self) self:SetGold(self.gold) end)
	f:SetGold(gold)
end

-- the small notes / "on the game calendar" icons
local function Badge(parent, getEv, tex, tip)
	local b = CreateFrame("Button", nil, parent)
	b:SetSize(16, 16)
	local t = b:CreateTexture(nil, "ARTWORK")
	t:SetAllPoints()
	t:SetTexture(tex)
	b.tex = t
	b:SetScript("OnEnter", function(self)
		local ev = getEv()
		if ev and EVC.GameOpen then EVC.GameOpen(ev) end
		GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
		tip(GameTooltip, ev)
		GameTooltip:Show()
	end)
	b:SetScript("OnLeave", function() GameTooltip:Hide() end)
	b:SetScript("OnClick", function() local ev = getEv() if ev then EVC.ShowEvent(ev) end end)
	b:Hide()
	return b
end
local function NoteTip(tt, ev)
	tt:AddLine("Notes", GOLD[1], GOLD[2], GOLD[3])
	if ev and ev.zone then tt:AddLine("Where: " .. ev.zone, 1, 0.82, 0) end
	if ev and ev.note then tt:AddLine(ev.note, 1, 1, 1, true) end
end
local function CalTip(tt)
	tt:AddLine("On the game calendar")
	tt:AddLine("Guild members without the addon can sign up in the game's calendar.", 1, 1, 1, true)
end
local function PlaceBadges(after, list)
	local prev = after
	for _, ic in ipairs(list) do
		ic[1]:ClearAllPoints()
		if ic[2] then ic[1]:SetPoint("LEFT", prev, "RIGHT", 6, 0); ic[1]:Show(); prev = ic[1] else ic[1]:Hide() end
	end
end

-- role counts: "have/want", plain counts for no-limit events; a gold band when a role you play has room
local function RoleSet(parent, x, y, step, iconSize)
	local set = { icons = {}, texts = {}, bands = {}, x = x, y = y, step = step, parent = parent }
	for j, R in ipairs(EVC.ROLES) do
		-- a rounded gold band (capsule) behind the icon and count
		local band = CreateFrame("Frame", nil, parent)
		band:SetFrameLevel(parent:GetFrameLevel())
		local bh = iconSize + 4
		for _, side in ipairs({ "LEFT", "RIGHT" }) do
			HalfCap(band, bh, side, { NEED_BG[1], NEED_BG[2], NEED_BG[3], 0.20 }, "ARTWORK", 1)
		end
		local mid = band:CreateTexture(nil, "ARTWORK", nil, 1)
		mid:SetPoint("TOPLEFT", bh / 2, 0); mid:SetPoint("BOTTOMRIGHT", -bh / 2, 0)
		mid:SetColorTexture(NEED_BG[1], NEED_BG[2], NEED_BG[3], 0.20)
		band:Hide()
		local ic = parent:CreateTexture(nil, "OVERLAY")
		ic:SetSize(iconSize, iconSize)
		ic:SetPoint("TOPLEFT", parent, "TOPLEFT", x + (j - 1) * step, y)
		SetRoleIcon(ic, R)
		local t = Text(parent, "GameFontHighlight")
		t:SetPoint("LEFT", ic, "RIGHT", 4, 0)
		band:SetPoint("TOPLEFT", ic, "TOPLEFT", -4, 2)
		band:SetPoint("BOTTOMLEFT", ic, "BOTTOMLEFT", -4, -2)
		band:SetPoint("RIGHT", t, "RIGHT", 7, 0)
		set.icons[R], set.texts[R], set.bands[R] = ic, t, band
	end
	function set:Fill(ev, r, mine)
		local noLimit = (ev.size or 0) == 0
		-- dungeon events: more signups open another group of 5 (up to the event's limit), so a full
		-- role isn't really closed - shown as "1/1+", never green "full", and your roles keep the gold band
		local grow = ev.type == "dungeon" and (r.groupCount or 1) < (r.maxGroups or 1)
		-- the "+" makes each count wider: spread the three a little so their gold bands don't touch
		local st = self.step + (grow and 10 or 0)
		if self.curStep ~= st then
			self.curStep = st
			for j, R in ipairs(EVC.ROLES) do
				self.icons[R]:ClearAllPoints()
				self.icons[R]:SetPoint("TOPLEFT", self.parent, "TOPLEFT", self.x + (j - 1) * st, self.y)
			end
		end
		for _, R in ipairs(EVC.ROLES) do
			local have, want = r.count[R] or 0, r.targets[R] or 0
			local t = self.texts[R]
			local need = (not ev.cancelled) and (not noLimit) and want > 0 and (have < want or grow) and mine[R]
			if noLimit then
				t:SetText(have); t:SetTextColor(1, 1, 1)
			else
				t:SetText(have .. "/" .. want .. (grow and "+" or ""))
				local c = need and NEED_TX or (grow and have >= want) and { 1, 1, 1 } or CountColor(have, want)
				t:SetTextColor(c[1], c[2], c[3])
			end
			self.bands[R]:SetShown(need and true or false)
			t:SetShown(ev.roles and true or false); self.icons[R]:SetShown(ev.roles and true or false)
			if not ev.roles then self.bands[R]:Hide() end
		end
	end
	return set
end
local function MyRoleSet(ev)
	local set = {}
	if not ev.roles then return set end
	for _, R in ipairs(RolesFor(ev, SignChar()) or {}) do set[R] = true end
	return set
end
local function GoingText(ev, r)
	return (r.total or 0) .. " going" .. ((ev.size or 0) > 0 and (" of " .. ev.size) or "") .. (#r.tent > 0 and ("  |cffffcc33" .. #r.tent .. " maybe|r") or "")
end
-- "on the game calendar" mark: staff only, real game calendar only; demo marks every other day
-- so the layout can be checked
local function OnGameCal(ev)
	if EVC.demo then return EVC.CanRunNights() and EVC.T(ev.start).day % 2 == 0 end
	return EVC.CanRunNights() and EVC.GameAvailable and EVC.GameAvailable() and EVC.GameFind(ev) and true or false
end
local function DayWord(t, today)
	return t.days == today and "TODAY" or t.days == today + 1 and "TMRW" or EVC.WDAY[t.wday]:upper()
end
local function SubLine(ev)
	return TimeRange(ev) .. (ev.zone and ("   |cffd9b77a" .. ev.zone .. "|r") or "")
end
local function SetAnswers(btn, ev)
	local _, _, st = StatusLabel(ev)
	btn.A:SetActive(st == "raid" or st == "bench")
	btn.T:SetActive(st == "tent")
	btn.D:SetActive(st == "decl")
	for _, b in pairs(btn) do b:SetEnabledLook(not ev.cancelled) end
end
local function AnswerButtons(parent, getEv, widths, h)
	local btn, defs = {}, { { "A", "Yes" }, { "T", "Maybe" }, { "D", "No" } }
	for j, d in ipairs(defs) do
		local b = Plate(parent, d[2], widths[j], h)
		b.activeColor = ANSWER_COLOR[d[1]]
		b:SetScript("OnClick", function() local ev = getEv() if ev then QuickSign(ev, d[1]) end end)
		b:HookScript("OnEnter", function() local ev = getEv() if ev and EVC.GameOpen then EVC.GameOpen(ev) end end)
		btn[d[1]] = b
	end
	return btn
end

local FULL_DAY = { TODAY = "Today", TMRW = "Tomorrow" }
local function FeatureCard(p, i, fw)
	local c = CreateFrame("Button", nil, p, "BackdropTemplate")
	c:SetSize(fw, FEAT_H)
	c:SetPoint("TOPLEFT", (i - 1) * (fw + FEAT_GAP), FEAT_TOP)
	Placard(c, false)
	local function ev() return c.ev end
	-- painting faded in from the right, like the Stats Records cards
	c.art = c:CreateTexture(nil, "BACKGROUND", nil, 3)
	c.art:SetPoint("TOPRIGHT", -4, -4); c.art:SetPoint("BOTTOMRIGHT", -4, 4)
	c.art:SetWidth(math.floor(fw * 0.78))
	local foot = c:CreateTexture(nil, "BACKGROUND", nil, 4)
	foot:SetPoint("BOTTOMLEFT", 4, 4); foot:SetPoint("BOTTOMRIGHT", -4, 4); foot:SetHeight(44)
	VGrad(foot, { CARD_FILL[1], CARD_FILL[2], CARD_FILL[3], 0 }, { CARD_FILL[1], CARD_FILL[2], CARD_FILL[3], 0.9 })
	-- title ribbon: the day ("Tomorrow - Mon Nov 30")
	c.ribbon = c:CreateTexture(nil, "ARTWORK", nil, 2)
	GuildRibbon(c.ribbon, c)
	c.ribbon:SetPoint("TOPLEFT", -5, -8); c.ribbon:SetHeight(20); c.ribbon:SetWidth(150)
	c.title = Text(c, "GameFontNormal", 1, 0.94, 0.80)
	do local fnt, _, fl = c.title:GetFont(); if fnt then c.title:SetFont(fnt, 12, fl) end end
	c.title:SetPoint("LEFT", c.ribbon, "LEFT", 13, 0)
	c.title:SetShadowColor(0, 0, 0, 1); c.title:SetShadowOffset(1, -1)
	c.title:SetWordWrap(false)
	c.calIcon = Badge(c, ev, "Interface\\RaidFrame\\ReadyCheck-Ready", CalTip)
	c.noteIcon = Badge(c, ev, "Interface\\Icons\\INV_Scroll_03", NoteTip)
	c.noteIcon.tex:SetTexCoord(0.08, 0.92, 0.08, 0.92)
	-- round event icon in the gold ring, tinted by your answer
	c.icon = RingIcon(c, 44)
	c.icon:SetPoint("TOPLEFT", 18, -40)
	c.name = Text(c, "GameFontNormalLarge", 1, 1, 1)
	c.name:SetPoint("TOPLEFT", 78, -40)
	c.name:SetShadowColor(0, 0, 0, 1); c.name:SetShadowOffset(1, -2)
	c.name:SetWordWrap(false)
	c.code = Text(c, "GameFontHighlightSmall", DIM[1], DIM[2], DIM[3])
	c.code:SetPoint("LEFT", c.name, "RIGHT", 6, 0)
	c.sub = Text(c, "GameFontHighlightSmall", DIM[1], DIM[2], DIM[3])
	c.sub:SetPoint("TOPLEFT", c.name, "BOTTOMLEFT", 0, -5)
	c.sub:SetWidth(fw - 90); c.sub:SetJustifyH("LEFT"); c.sub:SetWordWrap(false)
	c.sub:SetShadowColor(0, 0, 0, 1); c.sub:SetShadowOffset(1, -1)
	-- where: the full dungeon / zone name on its own line under the time
	c.pin = c:CreateTexture(nil, "OVERLAY")
	c.pin:SetSize(14, 14)
	c.pin:SetPoint("TOPLEFT", c.sub, "BOTTOMLEFT", 0, -4)
	c.pin:SetTexture("Interface\\Icons\\INV_Misc_Map_01"); c.pin:SetTexCoord(0.08, 0.92, 0.08, 0.92)
	c.where = Text(c, "GameFontHighlightSmall", 0.85, 0.72, 0.48)
	c.where:SetPoint("LEFT", c.pin, "RIGHT", 4, 0)
	c.where:SetWidth(fw - 110); c.where:SetJustifyH("LEFT"); c.where:SetWordWrap(false)
	c.where:SetShadowColor(0, 0, 0, 1); c.where:SetShadowOffset(1, -1)
	c.roles = RoleSet(c, 14, -106, 72, 18)
	c.going = Text(c, "GameFontHighlight", 1, 1, 1)
	c.going:SetPoint("TOPLEFT", 14, -107)
	c.status = Text(c, "GameFontHighlight")
	c.status:SetPoint("TOPLEFT", 14, -135)
	c.status:SetWidth(fw - 130); c.status:SetJustifyH("LEFT"); c.status:SetWordWrap(false)
	c.leader = Text(c, "GameFontHighlightSmall", DIM[1], DIM[2], DIM[3])
	c.leader:SetPoint("TOPRIGHT", -14, -136)
	c.leader:SetJustifyH("RIGHT"); c.leader:SetWordWrap(false)
	local bw = math.floor((fw - 28 - 12) / 3)
	c.btn = AnswerButtons(c, ev, { bw, bw, bw }, 24)
	c.btn.A:SetPoint("BOTTOMLEFT", 14, 10)
	c.btn.T:SetPoint("LEFT", c.btn.A, "RIGHT", 6, 0)
	c.btn.D:SetPoint("LEFT", c.btn.T, "RIGHT", 6, 0)
	c:SetScript("OnClick", function(self) if self.ev then EVC.ShowEvent(self.ev) end end)
	c.diamond = Diamond(c, 16)
	c.diamond:SetPoint("LEFT", c.ribbon, "LEFT", 9, 0)
	c:HookScript("OnEnter", function(self) if self.ev and EVC.GameOpen then EVC.GameOpen(self.ev) end end)
	return c
end

local RING_FOR = { raid = GOOD, bench = BENCH_C, tent = WARN, decl = BAD }
local function FillFeature(c, ev, first, today, fw)
	c.ev = ev
	local t = EVC.T(ev.start)
	local d = DayWord(t, today)
	local date = EVC.WDAY[t.wday] .. " " .. EVC.MONTH[t.month] .. " " .. t.day
	c.title:SetText(FULL_DAY[d] and (FULL_DAY[d] .. "  -  " .. date) or date)
	c.ribbon:Tint()
	c.diamond:Set(ev)
	local dpad = c.diamond:IsShown() and 17 or 0
	c.title:ClearAllPoints(); c.title:SetPoint("LEFT", c.ribbon, "LEFT", 13 + dpad, 0)
	c.ribbon:SetWidth(math.min(fw - 60, (c.title:GetStringWidth() or 100) + 22 + dpad))
	c.name:SetText(EVC.EvName(ev))
	c.code:SetText(ev.code or "")
	c.name:SetWidth(math.min((c.name:GetStringWidth() or 100) + 2, fw - 120))
	local onCal = OnGameCal(ev)
	c.calIcon:ClearAllPoints(); c.noteIcon:ClearAllPoints()
	local right = -12
	for _, ic in ipairs({ { c.calIcon, onCal }, { c.noteIcon, ev.note ~= nil or ev.zone ~= nil } }) do
		if ic[2] then ic[1]:SetPoint("TOPRIGHT", right, -11); ic[1]:Show(); right = right - 20 else ic[1]:Hide() end
	end
	c.icon:SetTexture(EVC.EventIcon(ev))
	local s, col, st = StatusLabel(ev)
	local rc = RING_FOR[st]
	if rc then c.icon.ring:Tint(rc) else c.icon.ring:Tint({ 0.55, 0.50, 0.42 }, true) end
	c.sub:SetText(TimeRange(ev))
	c.where:SetText(ev.zone or "")
	c.pin:SetShown(ev.zone ~= nil)
	c.where:SetShown(ev.zone ~= nil)
	local r = EVC.RosterFor(ev)
	c.roles:Fill(ev, r, MyRoleSet(ev))
	c.going:SetShown(not ev.roles)
	c.going:SetText(not ev.roles and GoingText(ev, r) or "")
	c.status:SetText(s); c.status:SetTextColor(col[1], col[2], col[3])
	c.leader:SetText(ev.leader and ("Leader: " .. EVC.Short(ev.leader)) or "")
	SetAnswers(c.btn, ev)
	-- kept faint so the painting doesn't fight with the text on top
	SetPainting(c.art, ev, math.floor(fw * 0.78), FEAT_H - 8, 0.28)
	c:SetGold(first)
	c:Show()
end

local function ListRow(parent, rw)
	local row = CreateFrame("Button", nil, parent, "BackdropTemplate")
	row:SetSize(rw, LROW_H)
	Placard(row, false)
	local function ev() return row.ev end
	row.day = Text(row, "GameFontNormal", GOLD[1], GOLD[2], GOLD[3])
	row.day:SetPoint("TOPLEFT", 6, -7); row.day:SetWidth(58); row.day:SetJustifyH("CENTER")
	row.date = Text(row, "GameFontHighlightSmall", DIM[1], DIM[2], DIM[3])
	row.date:SetPoint("TOP", row.day, "BOTTOM", 0, -1); row.date:SetWidth(58); row.date:SetJustifyH("CENTER")
	row.icon = RingIcon(row, 28)
	row.icon:SetPoint("LEFT", 72, 0)
	row.name = Text(row, "GameFontNormal", 1, 1, 1)
	row.name:SetPoint("TOPLEFT", 110, -6)
	row.name:SetWordWrap(false); row.name:SetJustifyH("LEFT")
	row.code = Text(row, "GameFontHighlightSmall", DIM[1], DIM[2], DIM[3])
	row.code:SetPoint("LEFT", row.name, "RIGHT", 6, 0)
	row.noteIcon = Badge(row, ev, "Interface\\Icons\\INV_Scroll_03", NoteTip)
	row.noteIcon.tex:SetTexCoord(0.08, 0.92, 0.08, 0.92)
	row.calIcon = Badge(row, ev, "Interface\\RaidFrame\\ReadyCheck-Ready", CalTip)
	row.sub = Text(row, "GameFontHighlightSmall", DIM[1], DIM[2], DIM[3])
	row.sub:SetPoint("TOPLEFT", row.name, "BOTTOMLEFT", 0, -3)
	row.sub:SetWidth(262); row.sub:SetJustifyH("LEFT"); row.sub:SetWordWrap(false)
	row.roles = RoleSet(row, 386, -14, 64, 16)
	row.going = Text(row, "GameFontHighlight", 1, 1, 1)
	row.going:SetPoint("LEFT", 386, 0)
	row.chev = row:CreateTexture(nil, "OVERLAY")
	row.chev:SetSize(14, 14); row.chev:SetPoint("RIGHT", -8, 0)
	row.chev:SetTexture("Interface\\ChatFrame\\ChatFrameExpandArrow")
	row.chev:SetVertexColor(0.75, 0.6, 0.35)
	row.btn = AnswerButtons(row, ev, { 54, 62, 48 }, 22)
	row.btn.D:SetPoint("RIGHT", -28, 0)
	row.btn.T:SetPoint("RIGHT", row.btn.D, "LEFT", -4, 0)
	row.btn.A:SetPoint("RIGHT", row.btn.T, "LEFT", -4, 0)
	row.pill = Capsule(row, 18)
	-- hover the pill for your role / group (list rows only say "Accepted"); a click still opens the event
	row.pill:EnableMouse(true)
	row.pill:SetScript("OnEnter", function(self)
		if not self.detail then return end
		GameTooltip:SetOwner(self, "ANCHOR_TOP")
		GameTooltip:AddLine(self.detail, 1, 1, 1)
		GameTooltip:Show()
	end)
	row.pill:SetScript("OnLeave", function() GameTooltip:Hide() end)
	row.pill:SetScript("OnMouseUp", function() if row.ev then EVC.ShowEvent(row.ev) end end)
	row.leader = Text(row, "GameFontHighlightSmall", DIM[1], DIM[2], DIM[3])
	row.leader:SetJustifyH("RIGHT"); row.leader:SetWordWrap(false)
	row:SetScript("OnClick", function(self) if self.ev then EVC.ShowEvent(self.ev) end end)
	row.diamond = Diamond(row, 18)
	row.diamond:SetPoint("CENTER", row, "LEFT", 3, 0)
	row:HookScript("OnEnter", function(self) if self.ev and EVC.GameOpen then EVC.GameOpen(self.ev) end end)
	return row
end

local function FillRow(row, ev, today)
	row.ev = ev
	local t = EVC.T(ev.start)
	row.day:SetText(DayWord(t, today))
	row.date:SetText(EVC.MONTH[t.month] .. " " .. t.day)
	row.icon:SetTexture(EVC.EventIcon(ev))
	row.icon:SetDesaturated(ev.cancelled and true or false)
	do
		local _, _, st = StatusLabel(ev)
		local rc = not ev.cancelled and RING_FOR[st]
		if rc then row.icon.ring:Tint(rc) else row.icon.ring:Tint({ 0.55, 0.50, 0.42 }, true) end
	end
	row.name:SetText(EVC.EvName(ev))
	row.name:SetWidth(0); row.name:SetWidth(math.min((row.name:GetStringWidth() or 100) + 2, 190))
	row.code:SetText(ev.code or "")
	row.diamond:Set(ev)
	local onCal = OnGameCal(ev)
	PlaceBadges(row.code, { { row.noteIcon, ev.note ~= nil or ev.zone ~= nil }, { row.calIcon, onCal } })
	-- list rows show just the time; the place is in the notes tooltip (and on the featured cards)
	row.sub:SetText(TimeRange(ev))
	local r = EVC.RosterFor(ev)
	row.roles:Fill(ev, r, MyRoleSet(ev))
	row.going:SetShown(not ev.roles)
	row.going:SetText(not ev.roles and GoingText(ev, r) or "")
	SetStatusPill(row.pill, ev)
	-- list rows just say "Accepted" (the role + group ran into the role counts); they're in the tooltip
	do
		local full, _, st = StatusLabel(ev)
		local short = STATUS_TEXT.raid[1]
		row.pill.detail = nil
		if st == "raid" and ev.roles and not ev.cancelled then
			local detail = full:gsub("^" .. short .. "%s*%-?%s*", "")
			if detail ~= "" then row.pill.detail = detail end
			row.pill:Set(short, PILL_FILL.raid)
		end
	end
	-- status pill sits left of the buttons (left of the chevron when a cancelled night has none)
	local anchorX = ev.cancelled and -30 or -206
	row.pill:ClearAllPoints(); row.leader:ClearAllPoints()
	-- list rows don't show the leader (the featured cards and the raid view do)
	row.pill:SetPoint("RIGHT", anchorX, 0)
	row.leader:Hide()
	for _, b in pairs(row.btn) do b:SetShown(not ev.cancelled) end
	if not ev.cancelled then SetAnswers(row.btn, ev) end
	row:SetAlpha(ev.cancelled and 0.6 or 1)
	if ev.cancelled then row.name:SetTextColor(0.65, 0.62, 0.58) else row.name:SetTextColor(1, 1, 1) end
	row:Show()
end

-- week label for an event: This Week / Next Week · Dec 6 - 12 / Dec 13 - 19 (weeks start Sunday)
local function WeekStart(t) return t.days - (t.wday - 1) end
local function WeekLabel(ws, todayWs)
	local function md(days)
		local _, m, d = EVC.CivilFromDays(days)
		return m, d
	end
	local m1, d1 = md(ws)
	local m2, d2 = md(ws + 6)
	local span = EVC.MONTH[m1] .. " " .. d1 .. " - " .. (m2 ~= m1 and (EVC.MONTH[m2] .. " ") or "") .. d2
	if ws == todayWs then return "This Week" end
	if ws == todayWs + 7 then return "Next Week  -  " .. span end
	return span
end

local function BuildUpcomingTavern(p)
	local PW = W - 40
	p.head = Text(p, "GameFontNormalLarge", 1, 1, 1)
	HeadPoint(p.head, 4, -2)
	p.head:SetShadowColor(0, 0, 0, 1); p.head:SetShadowOffset(1, -1)
	p.headSub = Text(p, "GameFontNormal", GOLD[1], GOLD[2], GOLD[3])
	p.headSub:SetPoint("TOPLEFT", p.head, "BOTTOMLEFT", 0, -3)
	p.note = Text(p, "GameFontHighlightSmall", DIM[1], DIM[2], DIM[3]) -- kept for code that sets it
	p.note:SetPoint("TOPRIGHT", -4, -2); p.note:SetText(""); p.note:Hide()
	p.publish = Plate(p, "Publish to Game Calendar", 270, 22)
	p.publish:SetPoint("TOPRIGHT", -2, 1)
	p.publish:SetScript("OnClick", function() EVC.GamePublish() end)
	Tip(p.publish, function(tt)
		tt:AddLine("Publish to Game Calendar")
		tt:AddLine("Adds the next event to the game's calendar as a guild sign-up event, with its notes as the description. Members without the addon can then sign up there.", 1, 1, 1, true)
		tt:AddLine("The game allows one new event per click, so click once per event.", 1, 0.82, 0, true)
		local list = EVC.GameUnpublished and EVC.GameUnpublished() or {}
		if list[1] then
			tt:AddLine(" ")
			tt:AddLine("Not on the game calendar yet:", GOLD[1], GOLD[2], GOLD[3])
			for i = 1, math.min(6, #list) do tt:AddLine(EVC.FmtDay(list[i].start) .. " " .. EVC.FmtTime(list[i].start) .. "  " .. list[i].name, 1, 1, 1) end
		end
	end)
	-- legend for the gold band on role counts
	p.legend = CreateFrame("Frame", nil, p)
	p.legend:SetSize(230, 18)
	local sw = p.legend:CreateTexture(nil, "ARTWORK")
	sw:SetSize(14, 12); sw:SetPoint("LEFT", 0, 0)
	sw:SetColorTexture(NEED_BG[1], NEED_BG[2], NEED_BG[3], 0.35)
	local lt = Text(p.legend, "GameFontHighlightSmall", NEED_TX[1], NEED_TX[2], NEED_TX[3])
	lt:SetPoint("LEFT", sw, "RIGHT", 6, 0)
	lt:SetText("a role you play has room")
	p.legend.text = lt
	p.empty = Text(p, "GameFontHighlight", DIM[1], DIM[2], DIM[3])
	p.empty:SetPoint("CENTER", 0, 30)
	p.empty:SetJustifyH("CENTER")
	p.setup = Plate(p, "Set Up Events", 180, 24)
	p.setup:SetPoint("TOP", p.empty, "BOTTOM", 0, -16)
	p.setup:SetScript("OnClick", function() EVC.officerSub = "rules"; EVC.Show("officer") end)

	local fw = math.floor((PW - FEAT_GAP * (FEAT_N - 1)) / FEAT_N)
	p.fw = fw
	p.cards = {}
	for i = 1, FEAT_N do p.cards[i] = FeatureCard(p, i, fw) end

	-- the list sits on a dark cloth so it reads well over the wood
	local top = FEAT_TOP - FEAT_H - 12
	p.listTop = top
	p.list = CreateFrame("Frame", nil, p, "BackdropTemplate")
	p.list:SetPoint("TOPLEFT", 0, top)
	p.list:SetPoint("BOTTOMRIGHT", 0, 0)
	p.list:SetBackdrop({ bgFile = WHITE8 })
	p.list:SetBackdropColor(0.025, 0.018, 0.012, 0.55)
	p.listH = (H - PANEL_TOP - 14) + top
	p.offset = 0
	p:EnableMouseWheel(true)
	p:SetScript("OnMouseWheel", function(self, delta)
		self.offset = math.max(0, math.min((self.itemCount or 0) - (self.lastShown or 1), self.offset - delta))
		EVC.Refresh()
	end)
	local rw = PW - 22
	p.rows, p.divs = {}, {}
	for i = 1, 9 do
		local r = ListRow(p.list, rw)
		r:Hide()
		p.rows[i] = r
	end
	for i = 1, 6 do
		local d = CreateFrame("Frame", nil, p.list)
		d:SetSize(rw, LDIV_H)
		d.text = Text(d, "GameFontNormal", GOLD[1], GOLD[2], GOLD[3])
		d.text:SetPoint("LEFT", 2, 0)
		local line = d:CreateTexture(nil, "ARTWORK")
		line:SetHeight(1)
		line:SetPoint("LEFT", d.text, "RIGHT", 10, 0); line:SetPoint("RIGHT", 0, 0)
		line:SetColorTexture(1, 1, 1, 1)
		pcall(function() line:SetGradient("HORIZONTAL", CreateColor(0.55, 0.42, 0.22, 1), CreateColor(0.55, 0.42, 0.22, 0)) end)
		d:Hide()
		p.divs[i] = d
	end
	p.nothing = Text(p.list, "GameFontHighlightSmall", DIM[1], DIM[2], DIM[3])
	p.nothing:SetPoint("TOP", 0, -24)
	p.nothing:SetText("Nothing else scheduled.")
end

local function RefreshUpcomingTavern(p)
	local events = EVC.Store() and EVC.Upcoming(35) or {}
	local unpub = (EVC.GameUnpublished and EVC.CanRunNights()) and EVC.GameUnpublished() or {}
	p.publish:SetShown(#unpub > 0)
	local busy = EVC.gc and EVC.gc.publishing
	p.publish:SetText(busy and "Publishing..." or (unpub[1] and ("Publish " .. unpub[1].code .. " " .. EVC.FmtDay(unpub[1].start) .. "  (" .. #unpub .. " left)") or "Publish"))
	p.publish:SetEnabled(not busy)
	local guild = EVC.GuildName()
	p.head:SetText(guild or "")
	p.headSub:SetText(guild and string.format("%d event%s coming up  -  times in %s", #events, #events == 1 and "" or "s", EVC.TimeLabel()) or "")
	p.legend:ClearAllPoints()
	if p.publish:IsShown() then p.legend:SetPoint("TOPRIGHT", p.publish, "BOTTOMRIGHT", 0, -4) else p.legend:SetPoint("TOPRIGHT", p, "TOPRIGHT", 0, -22) end
	p.legend:SetWidth((p.legend.text:GetStringWidth() or 160) + 22)

	local empty = #events == 0
	p.empty:SetShown(empty)
	p.setup:Hide()
	p.legend:SetShown(not empty)
	p.list:SetShown(not empty)
	if empty then
		for _, c in ipairs(p.cards) do c:Hide() end
		if not NoGuildText(p) then
			if EVC.CanRunNights() then p.empty:SetText("No events set up yet."); p.setup:Show()
			else p.empty:SetText("No events scheduled yet.\nAsk an officer or Raid Leader to set up the guild's events.") end
		end
		return
	end

	-- featured: the next three events that aren't cancelled
	local today = EVC.T(EVC.Now()).days
	local featured, used = {}, {}
	for _, ev in ipairs(events) do
		if not ev.cancelled then featured[#featured + 1] = ev; used[ev] = true end
		if #featured == FEAT_N then break end
	end
	for i, c in ipairs(p.cards) do
		if featured[i] then FillFeature(c, featured[i], i == 1, today, p.fw) else c.ev = nil; c:Hide() end
	end

	-- the rest, grouped by week
	local items, lastWs = {}, nil
	local todayWs = WeekStart(EVC.T(EVC.Now()))
	for _, ev in ipairs(events) do
		if not used[ev] then
			local ws = WeekStart(EVC.T(ev.start))
			if ws ~= lastWs then items[#items + 1] = { div = WeekLabel(ws, todayWs) }; lastWs = ws end
			items[#items + 1] = { ev = ev }
		end
	end
	p.itemCount = #items
	if p.offset > math.max(0, #items - 1) then p.offset = math.max(0, #items - 1) end
	for _, r in ipairs(p.rows) do r:Hide(); r.ev = nil end
	for _, d in ipairs(p.divs) do d:Hide() end
	p.nothing:SetShown(#items == 0)
	local y, ri, di, shown = -6, 0, 0, 0
	local room = p.listH - 6
	for i = p.offset + 1, #items do
		local it = items[i]
		local h = it.div and LDIV_H or LROW_H
		if -y + h > room then break end
		if it.div then
			di = di + 1
			local d = p.divs[di]
			if not d then break end
			d:ClearAllPoints(); d:SetPoint("TOPLEFT", 8, y)
			d.text:SetText(it.div); d:Show()
		else
			ri = ri + 1
			local r = p.rows[ri]
			if not r then break end
			r:ClearAllPoints(); r:SetPoint("TOPLEFT", 8, y)
			FillRow(r, it.ev, today)
		end
		shown = shown + 1
		y = y - h - LGAP
	end
	if not p.bar then
		p.bar = ScrollBar(p.list, -4, -6, p.listH - 12, function(o) p.offset = o; EVC.Refresh() end)
	end
	p.lastShown = math.max(1, shown)
	p.bar:Update(p.offset, #items, shown)
end

-- ===================================================================================
-- Calendar (month grid, your local time)
-- ===================================================================================
local CELL_W, CELL_H = 139, 76
EVC.calMonth = nil -- { year, month }

local function BuildCalendar(p)
	p.prev = ActionButton(p, "<", 32, 24)
	HeadPoint(p.prev, 0, 0)
	p.title = Text(p, "GameFontNormalLarge", GOLD[1], GOLD[2], GOLD[3])
	p.title:SetPoint("LEFT", p.prev, "RIGHT", 12, 0)
	p.title:SetWidth(200)
	p.next = ActionButton(p, ">", 32, 24)
	p.next:SetPoint("LEFT", p.title, "RIGHT", 12, 0)
	p.today = ActionButton(p, "Today", 70, 24)
	p.today:SetPoint("LEFT", p.next, "RIGHT", 10, 0)
	p.note = Text(p, "GameFontHighlightSmall", DIM[1], DIM[2], DIM[3])
	p.note:SetPoint("TOPRIGHT", -4, -6)
	-- legend in the same colors the calendar uses
	local function key(c, word) return Hex(c) .. word .. "|r" end
	p.note:SetText(key(GOOD, "Going") .. "   " .. key(WARN, "Tentative") .. "   " .. key(BENCH_C, "Bench") .. "   " ..
		key(BAD, "Declined") .. "   " .. key({ 0.85, 0.85, 0.85 }, "Not Signed Up"))
	local function move(delta)
		local m = EVC.calMonth
		local mo = m.month + delta
		local y = m.year
		if mo < 1 then mo = 12; y = y - 1 elseif mo > 12 then mo = 1; y = y + 1 end
		EVC.calMonth = { year = y, month = mo }
		EVC.Refresh()
	end
	p.prev:SetScript("OnClick", function() move(-1) end)
	p.next:SetScript("OnClick", function() move(1) end)
	p.today:SetScript("OnClick", function() EVC.calMonth = nil; EVC.Refresh() end)
	p.heads = {}
	for c = 1, 7 do
		local t = Text(p, "GameFontNormalSmall", DIM[1], DIM[2], DIM[3])
		t:SetPoint("TOPLEFT", (c - 1) * CELL_W + 4, -32)
		t:SetWidth(CELL_W - 8)
		t:SetText(EVC.WDAY[c])
		p.heads[c] = t
	end
	p.cells = {}
	-- tavern: taller days so the grid ends level with the Upcoming list (Seth, 2026-12-02)
	local ch = TAVERN and CELL_H + 11 or CELL_H
	for i = 1, 42 do
		local col, rw = (i - 1) % 7, math.floor((i - 1) / 7)
		local cell = Card(p)
		cell:SetSize(CELL_W - 4, ch - 4)
		cell:SetPoint("TOPLEFT", col * CELL_W, -50 - rw * ch)
		cell.num = Text(cell, "GameFontNormalSmall")
		cell.num:SetPoint("BOTTOMRIGHT", -7, 6) -- bottom right since the holiday banners (Seth, 2026-12-05)
		-- today: a soft gold wash that slowly pulses, plus a brighter 2px outline
		cell.glow = cell:CreateTexture(nil, "BACKGROUND", nil, 7)
		cell.glow:SetPoint("TOPLEFT", 2, -2); cell.glow:SetPoint("BOTTOMRIGHT", -2, 2)
		cell.glow:SetColorTexture(GOLD[1], GOLD[2], GOLD[3], 1)
		cell.glow:SetBlendMode("ADD")
		cell.glow:SetAlpha(0.06)
		cell.glow:Hide()
		cell.ring = {}
		for _, side in ipairs({ "TOP", "BOTTOM", "LEFT", "RIGHT" }) do
			local t = cell:CreateTexture(nil, "OVERLAY")
			t:SetColorTexture(1, 0.85, 0.35, 1)
			if side == "TOP" or side == "BOTTOM" then
				t:SetPoint(side .. "LEFT", -1, side == "TOP" and 1 or -1); t:SetPoint(side .. "RIGHT", 1, side == "TOP" and 1 or -1); t:SetHeight(2)
			else
				t:SetPoint("TOP" .. side, side == "LEFT" and -1 or 1, 1); t:SetPoint("BOTTOM" .. side, side == "LEFT" and -1 or 1, -1); t:SetWidth(2)
			end
			t:Hide()
			cell.ring[#cell.ring + 1] = t
		end
		cell.todayTag = Text(cell, "GameFontNormalSmall", 1, 0.85, 0.35)
		cell.todayTag:SetPoint("RIGHT", cell.num, "LEFT", -4, 0)
		cell.todayTag:SetText("Today")
		cell.todayTag:Hide()
		if cell.glow.CreateAnimationGroup then
			local ag = cell.glow:CreateAnimationGroup()
			local a = ag and ag:CreateAnimation("Alpha")
			if a then
				ag:SetLooping("BOUNCE")
				a:SetFromAlpha(0.05); a:SetToAlpha(0.2)
				a:SetDuration(1.4)
				if a.SetSmoothing then a:SetSmoothing("IN_OUT") end
				cell.pulse = ag
			end
		end
		-- officers: click a day to add a one-time raid on it
		cell:EnableMouse(true)
		cell:SetScript("OnMouseUp", function(self)
			if not (self.dayKey and EVC.CanRunNights() and EVC.Store()) then return end
			EVC.officerSub = "rules"
			EVC.Show("officer")
			EVC.NewScheduleEntry(self.dayKey)
			EVC.Refresh()
		end)
		-- officers hovering a day they can add to: a soft gold wash (the old "+" sat where the day number is now)
		cell.plus = cell:CreateTexture(nil, "BACKGROUND", nil, 6)
		cell.plus:SetPoint("TOPLEFT", 3, -3); cell.plus:SetPoint("BOTTOMRIGHT", -3, 3)
		cell.plus:SetColorTexture(GOLD[1], GOLD[2], GOLD[3], 0.10)
		cell.plus:Hide()
		cell:SetScript("OnEnter", function(self)
			-- the day's holidays and raid resets (Holidays.lua), and for officers: add an event here
			local can = self.dayKey and EVC.CanRunNights() and EVC.Store()
			local hol = self.hk and EVC.HolHasDay and EVC.HolHasDay(self.hk)
			if not (can or hol) then return end
			GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
			if hol then EVC.HolDayTooltip(GameTooltip, self.hk) end
			if can then
				self.plus:Show()
				self:SetEdge(GOLD[1], GOLD[2], GOLD[3])
				if hol then GameTooltip:AddLine(" ") end
				GameTooltip:AddLine("Click to add a one-time event on this day", hol and 0.6 or 1, hol and 0.6 or 1, hol and 0.6 or 1)
			end
			GameTooltip:Show()
		end)
		cell:SetScript("OnLeave", function(self)
			self.plus:Hide()
			if not self.isToday then self:SetEdge() end
			GameTooltip:Hide()
		end)
		cell.lines = {}
		for j = 1, 3 do
			local b = CreateFrame("Button", nil, cell)
			b:SetHeight(16)
			b:SetPoint("TOPLEFT", 6, -6 - (j - 1) * 17 - (j == 1 and 0 or 0) - 12)
			b:SetPoint("RIGHT", -4, 0)
			b.text = Text(b, "GameFontHighlightSmall")
			b.text:SetPoint("LEFT"); b.text:SetPoint("RIGHT"); b.text:SetJustifyH("LEFT")
			b.text:SetWordWrap(false)
			local hl = b:CreateTexture(nil, "HIGHLIGHT")
			hl:SetAllPoints(); hl:SetColorTexture(GOLD[1], GOLD[2], GOLD[3], 0.15)
			b:SetScript("OnClick", function(self)
				if self.ev then EVC.ShowEvent(self.ev)
				elseif self.more then
					local entries = {}
					for _, ev in ipairs(self.more) do
						entries[#entries + 1] = { text = EVC.FmtTime(ev.start) .. "  " .. EVC.EvName(ev), value = ev }
					end
					ShowPick(self, entries, function(ev) EVC.ShowEvent(ev) end, 220)
				end
			end)
			Tip(b, function(tt, self)
				local ev = self.ev
				if not ev then tt:AddLine("More events this day") return end
				tt:AddLine(EVC.EvName(ev) .. " (" .. ev.code .. ")", GOLD[1], GOLD[2], GOLD[3])
				tt:AddLine(EVC.TYPE_NAME[ev.type or "raid"], DIM[1], DIM[2], DIM[3])
				if EVC.SeenChanges(ev) then tt:AddLine(" "); EVC.SeenTooltip(tt, ev); tt:AddLine(" ") end
				tt:AddLine(EVC.FmtDayLong(ev.start), 1, 1, 1)
				tt:AddLine(TimeRange(ev), 1, 1, 1)
				if ev.zone then tt:AddLine("Where: " .. ev.zone, 1, 0.82, 0) end
				if ev.note then
					tt:AddLine(" ")
					local short = ev.note:gsub("\n", " ")
					if #short > 120 then short = short:sub(1, 117) .. "..." end
					tt:AddLine(short, 0.9, 0.82, 0.6, true)
				end
				tt:AddLine(" ")
				local r = EVC.RosterFor(ev)
				if ev.roles then
					if (ev.size or 0) == 0 then
						tt:AddLine("Tanks " .. r.count.T .. "    Healers " .. r.count.H .. "    DPS " .. r.count.D, 0.9, 0.9, 0.9)
					else
						tt:AddLine("Tanks " .. CountText(r.count.T, r.targets.T) .. "    Healers " .. CountText(r.count.H, r.targets.H) ..
							"    DPS " .. CountText(r.count.D, r.targets.D), 0.9, 0.9, 0.9)
					end
					if r.groupCount then
						tt:AddLine(r.groupCount .. (r.groupCount == 1 and " group" or " groups") .. " of 5" ..
							((r.maxGroups or 1) > r.groupCount and ("  |cffffdb59(room for up to " .. r.maxGroups .. ")|r") or ""), 0.9, 0.9, 0.9)
					end
				else
					tt:AddLine(r.total .. " going" .. (#r.tent > 0 and (", " .. #r.tent .. " maybe") or ""), 0.9, 0.9, 0.9)
				end
				tt:AddLine(" ")
				local s, c = StatusLabel(ev)
				tt:AddLine("You: " .. s, c[1], c[2], c[3])
			end)
			cell.lines[j] = b
		end
		p.cells[i] = cell
	end
	-- game holidays + raid resets and the Show filter live in Holidays.lua (UI.lua is out of top-level locals)
	EVC.UIK = { Text = Text, ActionButton = ActionButton }
	if EVC.HolBuildCalendar then EVC.HolBuildCalendar(p) end
end

local STATUS_COLOR = { raid = GOOD, bench = BENCH_C, tent = WARN, decl = BAD, none = { 0.85, 0.85, 0.85 } }

local function RefreshCalendar(p)
	local now = EVC.Now()
	local today = EVC.T(now)
	if not EVC.calMonth then EVC.calMonth = { year = today.year, month = today.month } end
	local m = EVC.calMonth
	p.title:SetText(EVC.MONTH_LONG[m.month] .. " " .. m.year)
	-- the grid works in day numbers in the chosen clock (server or local)
	local firstDay = EVC.DaysFromCivil(m.year, m.month, 1)
	local gridStart = firstDay - (EVC.WeekdayOfDays(firstDay) - 1)
	local events = (EVC.Store() and not (EVC.CalShows and not EVC.CalShows("guild"))) and EVC.Events((gridStart - 2) * 86400, (gridStart + 44) * 86400) or {}
	if EVC.HolPrepare then EVC.HolPrepare(gridStart, gridStart + 41) end
	if p.showBtn and EVC.HolFilterLabel then p.showBtn:SetText(EVC.HolFilterLabel()) end
	local byDay = {}
	for _, ev in ipairs(events) do
		local k = EVC.T(ev.start).days
		byDay[k] = byDay[k] or {}
		table.insert(byDay[k], ev)
	end
	for i, cell in ipairs(p.cells) do
		local k = gridStart + (i - 1)
		local yy, mo, dd = EVC.CivilFromDays(k)
		cell.num:SetText(dd)
		cell.dayKey = (k >= today.days) and EVC.DateKey(yy, mo, dd) or nil -- no adding raids in the past
		local inMonth = mo == m.month
		cell:SetAlpha(k < today.days and 0.45 or 1)
		cell.isToday = k == today.days
		cell.plus:Hide()
		local isToday = k == today.days
		cell.glow:SetShown(isToday)
		if cell.pulse then
			if isToday and not cell.pulse:IsPlaying() then cell.pulse:Play() elseif not isToday then cell.pulse:Stop() end
		end
		if isToday then
			cell:SetEdge(GOLD[1], GOLD[2], GOLD[3])
			cell.num:SetTextColor(1, 1, 1)
		else
			cell:SetEdge()
			if inMonth then cell.num:SetTextColor(GOLD[1], GOLD[2], GOLD[3]) else cell.num:SetTextColor(DIM[1], DIM[2], DIM[3]) end
		end
		local list = byDay[k] or {}
		local fit = EVC.HolRefreshCell and EVC.HolRefreshCell(cell, k, ((i - 1) % 7) + 1, gridStart, gridStart + 41, #list) or 3
		for j, b in ipairs(cell.lines) do
			b.ev, b.more = nil, nil
			if j > fit then
				b:Hide()
			elseif j == fit and #list > fit then
				local rest = {}
				for x = fit, #list do rest[#rest + 1] = list[x] end
				b.more = rest
				b.text:SetText("+" .. (#list - fit + 1) .. " more")
				b.text:SetTextColor(DIM[1], DIM[2], DIM[3])
				b:Show()
			elseif list[j] then
				local ev = list[j]
				b.ev = ev
				local label = "|T" .. EVC.EventIcon(ev) .. ":11:11:0:0:64:64:6:58:6:58|t" .. EVC.FmtTime(ev.start):gsub(":00", ""):gsub(" ", ""):lower() .. " " .. ev.code
				local st = MyStatus(ev)
				local c = STATUS_COLOR[st] or STATUS_COLOR.none
				if ev.cancelled then label = label .. " (off)"; c = { 0.5, 0.5, 0.5 } end
				if EVC.SeenChanges(ev) then label = "|A:" .. EVC.DIAMOND .. ":11:11|a" .. label end
				b.text:SetText(label)
				b.text:SetTextColor(c[1], c[2], c[3])
				b:Show()
			else
				b:Hide()
			end
		end
	end
end

-- ===================================================================================
-- Raid roster (one event)
-- ===================================================================================
local COL_W, LINE_H, LINES = 236, 19, 13
local COL_TOP = -222 -- below the signup box and the raid notes strip
EVC.viewEvent = nil

local function RosterMenu(anchor, ev, p)
	local manage = EVC.CanManage(ev)
	-- dungeon nights have several group leaders, so anyone can invite from the list; moving people stays with managers
	if not manage and ev.type ~= "dungeon" then return end
	local entries = {}
	local inGroup = EVC.GroupSet and EVC.GroupSet()
	local who, how = EVC.OnlineAs(p.pl, p.ch)
	who = who or p.ch
	if p.ch and how ~= "off" and not (inGroup and (inGroup[EVC.Key(p.ch)] or inGroup[EVC.Key(who)])) and EVC.Key(who) ~= EVC.Key(EVC.Me and EVC.Me() or "") then
		entries[#entries + 1] = { text = how == "alt" and ("Invite " .. EVC.Short(who) .. " (alt)") or "Invite to Group", value = { "invite" } }
	end
	if not manage then
		if #entries > 0 then ShowPick(anchor, entries, function() EVC.InviteOne(who) end, 200) end
		return
	end
	if ev.type == "dungeon" and p.slot == "R" and p.role then
		local r = EVC.RosterFor(ev)
		for g = 1, (r.maxGroups or r.groupCount or 1) do
			if g ~= p.grp then entries[#entries + 1] = { text = "Move to Group " .. g, value = { "R", p.role, g } } end
		end
	end
	for _, R in ipairs(ev.roles and EVC.ROLES or {}) do
		local offered = false
		for _, x in ipairs(p.noRole and EVC.ClassRoles(p.cl) or p.roles) do if x == R then offered = true end end
		if offered then
			entries[#entries + 1] = { text = "Move to " .. EVC.ROLE_PLURAL[R], value = { "R", R }, checked = p.slot == "R" and p.role == R }
		end
	end
	entries[#entries + 1] = { text = "Move to Bench", value = { "B" }, checked = p.slot == "B" }
	if p.manual then entries[#entries + 1] = { text = "Back to Auto Placement", value = { "auto" } } end
	-- guests and people added by hand can be taken off this night
	local rec = p.rec or {}
	if EVC.IsGuest(p) or (rec.addedBy and p.src == "staff") then
		entries[#entries + 1] = { text = "|cffff8070Remove from Event|r", value = { "remove" } }
	end
	ShowPick(anchor, entries, function(v)
		if v[1] == "invite" then EVC.InviteOne(who) return end
		if v[1] == "remove" then EVC.RemoveFromEvent(ev, p) return end
		EVC.Pin(ev, p.pl, p.ch, v[1], v[2], v[3])
	end, 200)
end

local function NameLine(parent)
	local b = CreateFrame("Button", nil, parent)
	b:SetHeight(LINE_H)
	b:RegisterForClicks("LeftButtonUp", "RightButtonUp")
	local hl = b:CreateTexture(nil, "HIGHLIGHT")
	hl:SetAllPoints(); hl:SetColorTexture(GOLD[1], GOLD[2], GOLD[3], 0.12)
	-- green check = this character is in your group right now (accepted the invite)
	b.joined = b:CreateTexture(nil, "OVERLAY")
	b.joined:SetSize(13, 13)
	b.joined:SetPoint("LEFT", 1, 0)
	b.joined:SetTexture("Interface\\RaidFrame\\ReadyCheck-Ready")
	b.joined:Hide()
	b.att = Text(b, "GameFontHighlightSmall")
	b.att:SetPoint("LEFT", 2, 0); b.att:SetWidth(12)
	b.name = Text(b, "GameFontHighlightSmall")
	b.name:SetPoint("LEFT", 16, 0)
	b.name:SetWordWrap(false)
	b.name:SetJustifyH("LEFT")
	b.icons = {}
	for i = 1, 3 do
		local ic = b:CreateTexture(nil, "OVERLAY")
		ic:SetSize(13, 13)
		ic:SetPoint("RIGHT", b, "RIGHT", -2 - (3 - i) * 15, 0)
		b.icons[i] = ic
		local n = Text(b, "GameFontHighlightSmall", 1, 1, 1)
		n:SetFont((n:GetFont()), 9, "OUTLINE")
		n:SetPoint("BOTTOMRIGHT", ic, "BOTTOMRIGHT", 2, -2)
		ic.num = n
	end
	b.name:SetPoint("RIGHT", b, "RIGHT", -50, 0)
	-- section headers (Tentative, Declined, Maybe...) get a thin line after the text so they read as headers
	b.hdrLine = b:CreateTexture(nil, "ARTWORK")
	b.hdrLine:SetHeight(1)
	b.hdrLine:SetColorTexture(1, 1, 1, 1)
	b.hdrLine:Hide()
	b:SetScript("OnClick", function(self, button)
		if self.p and button == "RightButton" then RosterMenu(self, EVC.viewEvent, self.p) end
	end)
	Tip(b, function(tt, self)
		local p = self.p
		if not p then return end
		tt:AddLine(EVC.Display(p.ch), EVC.ClassColor(p.cl))
		local names = {}
		for i, r in ipairs(p.roles) do names[#names + 1] = i .. ". " .. EVC.ROLE_NAME[r] end
		if #names > 0 then tt:AddLine("Roles: " .. table.concat(names, "   "), 1, 1, 1) end
		if self.onlineHow == "main" then tt:AddLine("Online", 0.3, 0.9, 0.35)
		elseif self.onlineHow == "alt" then tt:AddLine("Online as " .. EVC.Display(self.onlineAs), 0.6, 0.9, 0.6)
		elseif self.onlineHow == "off" then tt:AddLine("Offline", 0.6, 0.6, 0.6) end
		if p.slot == "R" and not p.role then
			tt:AddLine("Going", GOOD[1], GOOD[2], GOOD[3])
		elseif p.slot == "R" then
			local s = (p.grp and ("Group " .. p.grp .. " as ") or "Playing ") .. EVC.ROLE_NAME[p.role]
			if p.pos and p.pos > 1 then s = s .. " (flex pick #" .. p.pos .. ")" elseif not p.pos then s = s .. " (off-role)" end
			tt:AddLine(s, GOOD[1], GOOD[2], GOOD[3])
		elseif p.slot == "B" then tt:AddLine("On the bench", BENCH_C[1], BENCH_C[2], BENCH_C[3]) end
		if p.manual then tt:AddLine("Placed by the leader", GOLD[1], GOLD[2], GOLD[3]) end
		if p.at and p.at > 0 and p.slot then tt:AddLine("Accepted " .. EVC.FmtDay(p.at) .. " " .. EVC.FmtTime(p.at), DIM[1], DIM[2], DIM[3]) end
		if p.src == "chat" then tt:AddLine("Signed up through guild chat", DIM[1], DIM[2], DIM[3]) end
		if p.src == "cal" then tt:AddLine("Signed up on the game calendar", DIM[1], DIM[2], DIM[3]) end
		if p.rec and p.rec.sharedBy then tt:AddLine("Read from " .. EVC.Display(p.rec.sharedBy) .. "'s game calendar (yours isn't showing this event)", 1, 0.69, 0.38, true) end
		-- guests and people added by hand
		local rec = p.rec or {}
		if EVC.IsGuest(p) then
			tt:AddLine("Guest (not in the guild)" .. (rec.note and (" - " .. rec.note) or ""), 0.5, 0.76, 1, true)
		end
		if rec.addedBy and (p.src == "guest" or p.src == "staff") then
			tt:AddLine("Added by " .. EVC.Display(rec.addedBy), DIM[1], DIM[2], DIM[3])
		end
		-- "?" players (game calendar signups with no known role): placing them in a role group is picking it
		if p.noRole and not (p.manual and p.slot == "R" and p.role) then
			local opts = {}
			for _, R in ipairs(EVC.ClassRoles(p.cl) or {}) do opts[#opts + 1] = EVC.ROLE_PLURAL[R] end
			tt:AddLine("Role not picked yet - right-click and choose " .. (#opts > 0 and ("Move to " .. table.concat(opts, " / ")) or "a role"), 1, 0.6, 0.2)
		end
		if self.attText then tt:AddLine("Attendance: " .. self.attText, 1, 1, 1) end
		if self.inGroup then tt:AddLine("In your group", GOOD[1], GOOD[2], GOOD[3]) end
		if EVC.CanManage(EVC.viewEvent) then tt:AddLine("Right-click to move", DIM[1], DIM[2], DIM[3]) end
	end)
	return b
end

local ATT = { P = { "P", GOOD, "present" }, L = { "L", WARN, "late" }, A = { "A", BAD, "absent" }, B = { "B", DIM, "benched" } }

local function FillLine(b, p, att, header, group)
	if header then
		b.p = nil
		b.inGroup = nil
		b.joined:Hide()
		b.att:SetText("")
		b.name:SetText(header)
		b:SetAlpha(1)
		local hc = group == "dim" and DIM or GOLD
		b.name:SetTextColor(hc[1], hc[2], hc[3])
		for _, ic in ipairs(b.icons) do ic:Hide(); ic.num:SetText("") end
		-- "needs a Tank" placeholders stay plain; real section headers get the divider
		if group ~= "dim" then
			b.hdrLine:ClearAllPoints()
			b.hdrLine:SetPoint("LEFT", b.name, "LEFT", (b.name:GetStringWidth() or 60) + 8, 0)
			b.hdrLine:SetPoint("RIGHT", b, "RIGHT", -2, 0)
			pcall(function() b.hdrLine:SetGradient("HORIZONTAL", CreateColor(GOLD[1], GOLD[2], GOLD[3], 0.55), CreateColor(GOLD[1], GOLD[2], GOLD[3], 0)) end)
			b.hdrLine:Show()
		else
			b.hdrLine:Hide()
		end
		b:Show()
		return
	end
	b.hdrLine:Hide()
	b.p = p
	local mark = ((p.noRole and not (p.manual and p.slot == "R" and p.role)) and "|cffff9933?|r" or "") .. (p.manual and "|cffe8b04b*|r" or "") .. ((p.slot == "R" and p.pos and p.pos > 1) and "|cff80c0ff~|r" or "")
	local r, g, bl = EVC.ClassColor(p.cl)
	-- online: bright; offline: dimmed; on an alt: bright with a small "alt" tag
	local who, how = EVC.OnlineAs(p.pl, p.ch)
	b.onlineAs, b.onlineHow = who, how
	if how == "alt" then mark = mark .. " |cff9fdf9falt|r" end
	if EVC.IsGuest(p) then mark = mark .. " |cff7fc3ffG|r" end
	b.name:SetText(EVC.Display(p.ch) .. (mark ~= "" and (" " .. mark) or ""))
	b.name:SetTextColor(r, g, bl)
	b:SetAlpha(how == "off" and 0.4 or 1)
	b.inGroup = group and p.ch and group[EVC.Key(p.ch)] and true or nil
	b.joined:SetShown(b.inGroup and true or false)
	local a = att and att[p.pl]
	if b.inGroup then a = nil end -- the check mark takes the same spot
	if a and ATT[a] then
		b.att:SetText(ATT[a][1]); b.att:SetTextColor(ATT[a][2][1], ATT[a][2][2], ATT[a][2][3])
		b.attText = ATT[a][3]
	else
		b.att:SetText(""); b.attText = nil
	end
	for i, ic in ipairs(b.icons) do
		local role = p.roles[i]
		if role then
			SetRoleIcon(ic, role)
			ic:Show()
			ic:SetAlpha((p.slot == "R" and role == p.role) and 1 or 0.55)
			ic.num:SetText(#p.roles > 1 and i or "")
		else
			ic:Hide(); ic.num:SetText("")
		end
	end
	b:Show()
end

local function Column(parent, x, w, title)
	local c = Card(parent)
	c:SetPoint("TOPLEFT", x, COL_TOP)
	c:SetSize(w, LINES * LINE_H + 52)
	c.icon = c:CreateTexture(nil, "OVERLAY")
	c.icon:SetSize(20, 20)
	c.icon:SetPoint("TOPLEFT", 10, -9)
	c.title = Text(c, "GameFontNormal", GOLD[1], GOLD[2], GOLD[3])
	c.title:SetPoint("LEFT", c.icon, "RIGHT", 6, 0)
	c.title:SetText(title)
	c.count = Text(c, "GameFontHighlight")
	c.count:SetPoint("LEFT", c.title, "RIGHT", 8, 0)
	c.sub = Text(c, "GameFontHighlightSmall", DIM[1], DIM[2], DIM[3])
	c.sub:SetPoint("TOPLEFT", 12, -32)
	RibbonTitle(c, c.icon, c.title, c.count)
	c.lines = {}
	for i = 1, LINES do
		local b = NameLine(c)
		b:SetPoint("TOPLEFT", 6, -48 - (i - 1) * LINE_H)
		b:SetPoint("RIGHT", -14, 0)
		c.lines[i] = b
	end
	c.offset = 0
	c.bar = ScrollBar(c, -6, -48, LINES * LINE_H, function(o) c.offset = o; EVC.Refresh() end)
	c:EnableMouseWheel(true)
	c:SetScript("OnMouseWheel", function(self, delta)
		self.offset = math.max(0, math.min((self.n or 0) - LINES, self.offset - delta * 2))
		EVC.Refresh()
	end)
	return c
end

local function Stepper(parent, label, onClick)
	local b = FilterButton(parent, label, 22, 20)
	b:SetScript("OnClick", onClick)
	return b
end

local function BuildDetail(p)
	p.back = ActionButton(p, "< Back", 80, 22)
	HeadPoint(p.back, 0, 0)
	p.back:SetScript("OnClick", function() EVC.Show(EVC.lastTab or "upcoming") end)
	p.title = Text(p, "GameFontNormalHuge", 1, 0.85, 0.5)
	HeadPoint(p.title, 96, 2)
	p.code = Text(p, "GameFontHighlight", DIM[1], DIM[2], DIM[3])
	p.code:SetPoint("BOTTOMLEFT", p.title, "BOTTOMRIGHT", 10, 2)
	p.cancelTag = Text(p, "GameFontNormalLarge", BAD[1], BAD[2], BAD[3])
	p.cancelTag:SetPoint("LEFT", p.code, "RIGHT", 14, 0)
	p.sub = Text(p, "GameFontHighlightSmall", 0.85, 0.85, 0.85)
	p.sub:SetPoint("TOPLEFT", p.title, "BOTTOMLEFT", 0, -4)
	p.sub2 = Text(p, "GameFontHighlightSmall", 0.85, 0.85, 0.85)
	p.sub2:SetPoint("TOPLEFT", p.sub, "BOTTOMLEFT", 0, -5)
	-- what changed since you last looked (this visit only): "N Changes", hover for the list
	p.news = CreateFrame("Button", nil, p)
	p.news:SetHeight(16)
	p.news.text = Text(p.news, "GameFontHighlightSmall", 0.4, 0.85, 1)
	p.news.text:SetPoint("LEFT")
	p.news:SetScript("OnEnter", function(self) if self.lines then NewsTip(self, self.ev, self.lines) end end)
	p.news:SetScript("OnLeave", NewsTipHide)
	p.news:Hide()
	-- what the marks next to names mean: always one hover away (the bottom legend only fits when
	-- there are no leader buttons)
	p.keyBtn = CreateFrame("Button", nil, p)
	p.keyBtn:SetSize(86, 20)
	p.keyBtn:SetPoint("TOPRIGHT", 0, 0)
	local ki = p.keyBtn:CreateTexture(nil, "ARTWORK")
	ki:SetSize(18, 18); ki:SetPoint("RIGHT", 0, 0)
	if not pcall(ki.SetTexture, ki, "Interface\\Common\\help-i") or not ki:GetTexture() then ki:SetTexture("Interface\\Icons\\INV_Misc_QuestionMark") end
	local kt = Text(p.keyBtn, "GameFontNormalSmall", GOLD[1], GOLD[2], GOLD[3])
	kt:SetPoint("RIGHT", ki, "LEFT", -4, 0)
	kt:SetText("Symbols")
	Tip(p.keyBtn, function(tt)
		tt:AddLine("What the marks mean")
		tt:AddLine("|TInterface\\RaidFrame\\ReadyCheck-Ready:14|t  In your group right now", 1, 1, 1)
		tt:AddLine("|cffe8b04b*|r  Placed by the leader (not automatic)", 1, 1, 1)
		tt:AddLine("|cff80c0ff~|r  Playing a flex role (not their first pick)", 1, 1, 1)
		tt:AddLine("|cffff9933?|r  Role not picked yet (right-click, Move to a role)", 1, 1, 1)
		tt:AddLine("|cff9fdf9falt|r  Online on another character", 1, 1, 1)
		tt:AddLine("|cff7fc3ffG|r  Guest (not in the guild)", 1, 1, 1)
		tt:AddLine("Dimmed name  Offline", 0.6, 0.6, 0.6)
		tt:AddLine("Role icons  The roles they'll play, numbered in order of preference; hover a name for details", 1, 1, 1, true)
	end)

	-- your signup (left half) and notes (right half), filling the space above the columns
	-- the split lines up with the gap between the 2nd and 3rd columns below
	local HALF = 2 * COL_W + 6
	local TOPH = -COL_TOP - 70 - 6
	local box = Card(p)
	box:SetPoint("TOPLEFT", 0, -70)
	box:SetSize(HALF, TOPH)
	p.box = box

	-- notes (everyone reads; officers, Raid Leaders and the night's leader edit)
	local nb = Card(p)
	nb:SetPoint("TOPLEFT", HALF + 6, -70)
	nb:SetSize(W - 40 - HALF - 6, TOPH)
	p.notesBox = nb
	local nl = Text(nb, "GameFontNormal", GOLD[1], GOLD[2], GOLD[3])
	nl:SetPoint("TOPLEFT", 14, -10)
	nl:SetText("Notes")
	p.notesTag = Text(nb, "GameFontHighlightSmall", 1, 0.6, 0.2)
	RibbonTitle(nb, nil, nl)
	p.notesTag:SetPoint("LEFT", nb.ribbon or nl, "RIGHT", nb.ribbon and 12 or 8, 0)
	p.notesEdit = ActionButton(nb, "Edit", 60, 20)
	p.notesEdit:SetPoint("TOPRIGHT", -10, -8)
	p.notesEdit:SetScript("OnClick", function() EVC.EditNotes(EVC.viewEvent) end)
	p.notesAll = ActionButton(nb, "View All", 80, 20)
	p.notesAll:SetScript("OnClick", function() EVC.ViewNotes(EVC.viewEvent) end)
	p.notesText = Text(nb, "GameFontHighlightSmall", 0.9, 0.9, 0.9)
	p.notesText:SetPoint("TOPLEFT", 14, -34)
	p.notesText:SetPoint("BOTTOMRIGHT", -14, 10)
	p.notesText:SetJustifyH("LEFT")
	p.notesText:SetJustifyV("TOP")
	p.notesText:SetWordWrap(true)
	nb:EnableMouse(true)
	nb:SetScript("OnMouseUp", function() if p.notesAll:IsShown() then EVC.ViewNotes(EVC.viewEvent) end end)

	local lbl = Text(box, "GameFontNormal", GOLD[1], GOLD[2], GOLD[3])
	lbl:SetPoint("TOPLEFT", 14, -10)
	lbl:SetText("Your Signup")
	RibbonTitle(box, nil, lbl)
	-- your status sits top-right (above Accept / Tentative / Decline), clear of the roles hint
	p.myStatus = Text(box, "GameFontHighlight")
	p.myStatus:SetPoint("TOPRIGHT", box, "TOPRIGHT", -14, -12)
	p.myStatus:SetWidth(HALF - 130)
	p.myStatus:SetJustifyH("RIGHT")
	p.myStatus:SetWordWrap(false)
	p.charBtn = FilterButton(box, "", 200, 24, true)
	p.charBtn:SetPoint("TOPLEFT", 12, -34)
	p.charBtn:SetScript("OnClick", function(self)
		local entries = {}
		for _, c in ipairs(EVC.MyChars()) do
			entries[#entries + 1] = { text = EVC.ClassText(c.class, EVC.Display(c.name)), value = c.name, checked = c.name == SignChar().name }
		end
		entries[#entries + 1] = { text = "Alt missing? Log into it once with EverCalendar on.", value = false, disabled = true }
		ShowPick(self, entries, function(v)
			if not v then return end
			EVC.signChar = v
			-- already signed up for this raid? switch the signup to that character right away
			local ev = EVC.viewEvent
			local mine = ev and EVC.MySignup(ev.id)
			if mine and mine.ch ~= v and not ev.cancelled then
				local char = SignChar()
				local roles = ev.roles and RolesFor(ev, char) or {}
				if mine.st == "D" or not ev.roles or #roles > 0 then
					EVC.SignUp(ev, mine.st, char.name, char.class, roles)
					EVC.Print(string.format("you're now bringing %s to %s %s.", EVC.Short(char.name), EVC.EvName(ev), EVC.FmtDay(ev.start)))
				else
					EVC.Print("pick " .. EVC.Short(char.name) .. "'s roles, then click Accept to switch to that character.")
				end
			end
			EVC.Refresh()
		end, 280)
	end)
	Tip(p.charBtn, function(tt)
		tt:AddLine("Which character you're bringing")
		tt:AddLine("All your characters count as one player. If you're already signed up, picking another character switches your signup to it.", 1, 1, 1, true)
		tt:AddLine("A character shows up here once you've logged into it with EverCalendar on, while it's in this guild.", 0.7, 0.7, 0.7, true)
	end)
	local roleLbl = Text(box, "GameFontHighlightSmall", DIM[1], DIM[2], DIM[3])
	roleLbl:SetPoint("LEFT", p.charBtn, "RIGHT", 12, 0)
	roleLbl:SetWidth(HALF - 238); roleLbl:SetJustifyH("LEFT"); roleLbl:SetWordWrap(true) -- wraps to 2 lines rather than cutting off
	roleLbl:SetText("Roles: click in order of preference")
	p.roleLbl = roleLbl
	p.roleBtns = {}
	for i, R in ipairs(EVC.ROLES) do
		local bw = math.floor((HALF - 24 - 12) / 3)
		local b
		if TAVERN then
			b = RoleChip(box, bw, 24, R)
		else
			b = FilterButton(box, "", bw, 24)
			b.icon = b:CreateTexture(nil, "OVERLAY")
			b.icon:SetSize(16, 16)
			b.icon:SetPoint("LEFT", 8, 0)
			SetRoleIcon(b.icon, R)
			b.text:ClearAllPoints(); b.text:SetPoint("LEFT", b.icon, "RIGHT", 4, 0); b.text:SetPoint("RIGHT", -6, 0); b.text:SetJustifyH("LEFT")
		end
		b:SetPoint("TOPLEFT", 12 + (i - 1) * (bw + 6), -70)
		b.role = R
		b:SetScript("OnClick", function(self)
			local ev = EVC.viewEvent
			if not ev then return end
			local char = SignChar()
			local list = RolesFor(ev, char)
			local found
			for x, r in ipairs(list) do if r == self.role then found = x end end
			if found then table.remove(list, found) else list[#list + 1] = self.role end
			-- already signed up? save the new order right away
			local mine = EVC.MySignup(ev.id)
			if mine and mine.ch == char.name and #list > 0 then EVC.SignUp(ev, mine.st, char.name, char.class, list) end
			EVC.Refresh()
		end)
		p.roleBtns[R] = b
	end
	p.stBtns = {}
	local defs = { { "A", "Accept" }, { "T", "Tentative" }, { "D", "Decline" } }
	for i, d in ipairs(defs) do
		local bw = math.floor((HALF - 24 - 12) / 3)
		local b = ActionButton(box, d[2], bw, 24)
		b:SetPoint("TOPLEFT", 12 + (i - 1) * (bw + 6), -108)
		b.activeColor = ANSWER_COLOR[d[1]] -- tavern: your answer fills gold, outlined green / amber / red
		b.goldFill = true
		b:SetScript("OnClick", function()
			local ev = EVC.viewEvent
			if not ev or ev.cancelled then return end
			local char = SignChar()
			local roles = ev.roles and RolesFor(ev, char) or {}
			if ev.roles and d[1] ~= "D" and #roles == 0 then EVC.Print("pick at least one role first.") return end
			EVC.SignUp(ev, d[1], char.name, char.class, roles)
			if EVC.GameSignUp then EVC.GameSignUp(ev, d[1]) end -- same click updates the game calendar
		end)
		-- pulsing glow when your answer isn't on the game calendar yet (signed up before it was posted)
		b.gcGlow = b:CreateTexture(nil, "OVERLAY")
		b.gcGlow:SetPoint("TOPLEFT", -2, 2); b.gcGlow:SetPoint("BOTTOMRIGHT", 2, -2)
		b.gcGlow:SetColorTexture(GOLD[1], GOLD[2], GOLD[3], 0.35)
		b.gcGlow:SetBlendMode("ADD")
		b.gcGlow:Hide()
		b.gcPulse = b.gcGlow:CreateAnimationGroup()
		b.gcPulse:SetLooping("BOUNCE")
		local fade = b.gcPulse:CreateAnimation("Alpha")
		fade:SetFromAlpha(1); fade:SetToAlpha(0.15); fade:SetDuration(0.9)
		b:HookScript("OnEnter", function(self)
			local ev = EVC.viewEvent
			if not (ev and self.gcGlow:IsShown()) then return end
			GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
			GameTooltip:AddLine("Add your answer to the game calendar")
			GameTooltip:AddLine("You answered before this event was on the game calendar, so it isn't there yet. Click to add it, so guild members without the addon see it too.", 1, 1, 1, true)
			GameTooltip:Show()
		end)
		b:HookScript("OnLeave", function() GameTooltip:Hide() end)
		p.stBtns[d[1]] = b
	end

	-- role columns
	p.cols = {}
	for i, R in ipairs(EVC.ROLES) do
		local c = Column(p, (i - 1) * (COL_W + 6), COL_W, EVC.ROLE_PLURAL[R])
		SetRoleIcon(c.icon, R)
		c.role = R
		c.minus = Stepper(c, "-", function()
			local ev = EVC.viewEvent
			local t = EVC.Copy(ev.t); t[R] = math.max(0, (t[R] or 0) - 1)
			EVC.EditEvent(ev, { t = t })
		end)
		c.plus = Stepper(c, "+", function()
			local ev = EVC.viewEvent
			local t = EVC.Copy(ev.t); t[R] = math.min((ev.size and ev.size > 0) and ev.size or 40, (t[R] or 0) + 1)
			EVC.EditEvent(ev, { t = t })
		end)
		c.plus:SetPoint("TOPRIGHT", -8, -8)
		c.minus:SetPoint("RIGHT", c.plus, "LEFT", -2, 0)
		Tip(c.plus, function(tt) tt:AddLine("One more " .. EVC.ROLE_NAME[R] .. " slot tonight") tt:AddLine("Only changes this night.", 1, 1, 1) end)
		Tip(c.minus, function(tt) tt:AddLine("One less " .. EVC.ROLE_NAME[R] .. " slot tonight") tt:AddLine("Only changes this night.", 1, 1, 1) end)
		p.cols[R] = c
	end
	-- dungeon nights: 6 half-height cards (3 across, 2 rows), one group of 5 each
	p.gcards = {}
	local fullH = LINES * LINE_H + 52
	local gh = math.floor((fullH - 6) / 2)
	for g = 1, 6 do
		local col, row = (g - 1) % 3, math.floor((g - 1) / 3)
		local c = Card(p)
		c:SetPoint("TOPLEFT", col * (COL_W + 6), COL_TOP - row * (gh + 6))
		c:SetSize(COL_W, gh)
		c.icon = c:CreateTexture(nil, "OVERLAY")
		c.icon:SetSize(18, 18)
		c.icon:SetPoint("TOPLEFT", 10, -8)
		c.icon:SetTexture(EVC.TYPE_ICON.dungeon)
		c.icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
		c.title = Text(c, "GameFontNormal", GOLD[1], GOLD[2], GOLD[3])
		c.title:SetPoint("LEFT", c.icon, "RIGHT", 6, 0)
		c.title:SetText("Group " .. g)
		c.count = Text(c, "GameFontHighlight")
		c.count:SetPoint("LEFT", c.title, "RIGHT", 8, 0)
		c.sub = Text(c, "GameFontHighlightSmall", DIM[1], DIM[2], DIM[3])
		c.sub:SetPoint("TOPLEFT", 14, -34)
		RibbonTitle(c, c.icon, c.title, c.count)
		c.lines = {}
		for i = 1, 6 do -- 5 per group, one spare for a leader-placed sixth
			local b = NameLine(c)
			b:SetPoint("TOPLEFT", 6, -30 - (i - 1) * LINE_H)
			b:SetPoint("RIGHT", -8, 0)
			c.lines[i] = b
		end
		c:Hide()
		p.gcards[g] = c
	end
	local x = 3 * (COL_W + 6)
	p.side = Column(p, x, W - 40 - x, "Bench")
	p.side.icon:SetTexture("Interface\\Icons\\INV_Misc_PocketWatch_01")
	p.side.icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)

	-- bottom bar
	p.comp = Text(p, "GameFontHighlightSmall", 0.85, 0.85, 0.85)
	p.comp:SetPoint("BOTTOMLEFT", 2, 34)
	p.comp:SetPoint("RIGHT", p, "RIGHT", -4, 0)
	p.comp:SetJustifyH("LEFT")
	p.comp:SetWordWrap(false)
	p.legend = Text(p, "GameFontHighlightSmall", DIM[1], DIM[2], DIM[3])
	p.legend:SetPoint("BOTTOMLEFT", 2, 6)
	p.legend:SetText("|TInterface\\RaidFrame\\ReadyCheck-Ready:13|t in your group   |cffe8b04b*|r placed by leader   |cff80c0ff~|r flex role   |cffff9933?|r role not picked   |cff7fc3ffG|r guest   numbers = role preference")
	p.actions = {}
	local function act(key, text, w, fn, tip)
		local b = ActionButton(p, text, w, 22)
		b:SetScript("OnClick", fn)
		if tip then Tip(b, function(tt) tt:AddLine(text) tt:AddLine(tip, 1, 1, 1, true) end) end
		p.actions[#p.actions + 1] = b
		p[key] = b
		return b
	end
	act("invite", "Invite Roster", 110, function() EVC.InviteRoster(EVC.viewEvent, "raid") end, "Invites everyone placed on the roster. The bench stays out.")
	-- add a guild member or a guest to this night by hand (AddPlayer.lua)
	act("addBtn", "+ Add Player", 116, function() if EVC.AddPlayerPop then EVC.AddPlayerPop(EVC.viewEvent) end end,
		"Put a guild member on this night by hand, or add a guest from outside the guild (pugs, a partner guild). This night only.")
	act("leaderBtn", "Leader", 80, function(self)
		local ev = EVC.viewEvent
		-- anyone in the guild (like the schedule form); people going tonight first, marked "going"
		local entries = { { text = "No leader", value = false, checked = not ev.leader } }
		local going, rest, seen = {}, {}, {}
		local function add(list, name, class, right)
			local key = EVC.Key(name)
			if seen[key] then return end
			seen[key] = true
			list[#list + 1] = { text = EVC.ClassText(class, EVC.Display(name)), value = name, right = right,
				checked = ev.leader and EVC.Key(ev.leader) == key, sort = tostring(name):lower() }
		end
		for _, s in pairs(EVC.Signups(ev.id)) do
			if s.st == "A" then add(going, s.ch, s.cl, "going") end
		end
		for _, x in pairs(EVC.Roster() or {}) do
			if type(x) == "table" and x.name then add(rest, x.name, x.class, x.rankName) end
		end
		table.sort(going, function(a, b) return a.sort < b.sort end)
		table.sort(rest, function(a, b) return a.sort < b.sort end)
		for _, it in ipairs(going) do entries[#entries + 1] = it end
		for _, it in ipairs(rest) do entries[#entries + 1] = it end
		ShowPick(self, entries, function(v) EVC.EditEvent(ev, { leader = v }) end, 200)
	end, "This night's leader can manage it (slots, moves, invites) even without an officer or Raid Leader rank. Pick anyone in the guild; people going tonight are listed first.")
	act("lenBtn", "Edit Event", 86, function() EVC.EditEventPop(EVC.viewEvent) end,
		"Change this night's date, start time, length or location.")
	act("resetBtn", "Reset Slots", 96, function()
		EVC.EditEvent(EVC.viewEvent, { t = false })
	end, "Go back to the weekly event's role slots for this night.")
	act("cancelBtn", "Cancel Event", 120, function()
		local ev = EVC.viewEvent
		local cancelling = not ev.cancelled
		EVC.EditEvent(ev, { cancel = cancelling })
		if cancelling and EVC.GameDelete then EVC.GameDelete(ev) end
	end)
	-- the tooltip follows the button: Cancel Event, or Restore Event on a cancelled night
	Tip(p.cancelBtn, function(tt)
		if EVC.viewEvent and EVC.viewEvent.cancelled then
			tt:AddLine("Restore Event")
			tt:AddLine("Puts this night back on. Signups from before the cancel are still here.", 1, 1, 1, true)
			tt:AddLine("It isn't put back on the game calendar: publish it again from the Upcoming tab if you want it there.", 1, 0.82, 0, true)
		else
			tt:AddLine("Cancel Event")
			tt:AddLine("Cancel this one night (signups are kept). Also removes it from the game calendar. Click again to restore it.", 1, 1, 1, true)
		end
	end)
	act("delBtn", "Delete Event", 130, function(self)
		local ev = EVC.viewEvent
		if not (ev and ev.rule and ev.rule.date) then return end
		if not self.armed then
			self.armed = true
			self:SetText("Click to Confirm")
			C_Timer.After(3, function() self.armed = nil; self:SetText("Delete Event") end)
			return
		end
		self.armed = nil
		-- also take it off the game calendar (only works straight from a click)
		if not ev.cancelled and EVC.GameInfo and EVC.GameInfo(ev) and EVC.GameDelete then EVC.GameDelete(ev, true) end
		if EVC.Write("rule", ev.rule.id, { del = true }) then
			EVC.viewEvent = nil
			EVC.Show("upcoming")
		end
	end, "Deletes this one-time event and its signups for everyone (and removes it from the game calendar). Click twice to confirm.")
	-- three states (Seth, 2026-12-06): Post to Calendar (not on the game calendar yet: puts just this event
	-- there) -> Update Roster (raid = Confirmed, bench = Standby there) -> Roster Posted (they match)
	act("postBtn", "Post to Calendar", 150, function()
		local ev = EVC.viewEvent
		if not ev then return end
		if EVC.GameRosterState(ev) == "unposted" then EVC.GamePostEvent(ev) else EVC.GamePostRoster(ev) end
	end)
	Tip(p.postBtn, function(tt)
		local ev = EVC.viewEvent
		if not ev then return end
		local state, info = EVC.GameRosterState(ev)
		if state == "unposted" then
			tt:AddLine("Post to Calendar")
			tt:AddLine("Puts this event on the game calendar, so guild members without the addon can sign up there too.", 1, 1, 1, true)
			local ok, why = EVC.GameCanPost(ev)
			if not ok then tt:AddLine(why, 1, 0.5, 0.5, true) end
		else
			tt:AddLine(state == "posted" and "Roster Posted" or state == "loading" and "Reading the game calendar..." or "Update Roster")
			tt:AddLine("Marks the roster as Confirmed and the bench as Standby on the game calendar, so members without the addon can see if they're in.", 1, 1, 1, true)
			if info and info.rename then
				tt:AddLine("The game calendar still shows \"" .. info.rename.from .. "\". Click to rename it \"" .. info.rename.to .. "\" (then click again for the roster).", 1, 0.82, 0, true)
			elseif info and info.renameStuck then
				tt:AddLine("The game calendar shows it as \"" .. info.renameStuck.from .. "\". Only whoever posted it can rename it there; it stays linked either way.", 0.75, 0.75, 0.75, true)
			end
			if state == "update" and info.pending > 0 then tt:AddLine(info.pending .. " to update.", 1, 0.82, 0) end
			if state == "posted" then tt:AddLine("The game calendar matches the roster. Click to push it again.", 0.6, 1, 0.6, true) end
			-- who's in the roster but not on the game event, in two groups (they don't hold up Roster Posted)
			local function Names(list)
				local names = {}
				for i = 1, math.min(3, #list) do names[i] = EVC.Short(list[i]) end
				return table.concat(names, ", ") .. (#list > 3 and (" and " .. (#list - 3) .. " more") or "")
			end
			if info and #info.missing > 0 then
				tt:AddLine(" ")
				tt:AddLine(Names(info.missing) .. " signed up in EverCalendar before the event was posted. They'll see a prompt in EverCalendar to add themselves.", 0.75, 0.75, 0.75, true)
			end
			if info and info.missingGame and #info.missingGame > 0 then
				tt:AddLine(" ")
				tt:AddLine(Names(info.missingGame) .. " signed up on the old game event (before it was cancelled or moved). They need to sign up on the game calendar again.", 1, 0.82, 0, true)
			end
		end
	end)
end

local function SetLines(col, items, att, group)
	col.n = #items
	if col.offset > math.max(0, #items - LINES) then col.offset = math.max(0, #items - LINES) end
	col.bar:Update(col.offset, #items, LINES)
	for i, b in ipairs(col.lines) do
		local it = items[i + col.offset]
		if it then
			if it.header then FillLine(b, nil, nil, it.header, it.dim and "dim" or nil) else FillLine(b, it, att, nil, group) end
		else
			b:Hide(); b.p = nil
		end
	end
end

local CLASS_ORDER = { "WARRIOR", "PALADIN", "DRUID", "PRIEST", "SHAMAN", "ROGUE", "MAGE", "WARLOCK", "HUNTER" }

local function RefreshDetail(p)
	local old = EVC.viewEvent
	if not old then return end
	local ev = EVC.EventById(old.id) or old -- pick up edits
	EVC.viewEvent = ev
	-- custom name (any type since v0.7.0): it's the title here, with the preset name next to it
	p.title:SetText(ev.title or ev.name)
	local slots = ""
	if ev.tLevel == "event" then slots = "   |cffff9933custom role slots tonight|r"
	elseif ev.tLevel == "rule" then slots = "   |cffff9933custom role slots (weekly)|r" end
	local cal = ""
	if EVC.GameAvailable and EVC.GameAvailable() then
		local gi = EVC.GameInfo(ev)
		local si = not gi and EVC.GameSharedInfo and EVC.GameSharedInfo(ev)
		if gi then
			cal = "   |cff80c0ffon the game calendar" .. (gi.read and (" (" .. gi.signups .. " answered there)") or "") .. "|r"
		elseif si then
			-- only someone else's game calendar shows it (v0.6.3): their list fills in the roster
			cal = "   |cffffb060on " .. EVC.Short(si.by) .. "'s game calendar, not yours (" .. si.n .. " answered there)|r"
		else
			cal = "   |cff999999not on the game calendar|r"
		end
	end
	local sizeText
	if ev.type == "dungeon" then sizeText = "up to " .. (ev.groups or 1) .. " groups of 5"
	elseif (ev.size or 0) == 0 then sizeText = "no limit"
	else sizeText = ev.size .. " players" end
	if not ev.roles then slots = "" end
	p.code:SetText((ev.title and (ev.name .. " (" .. ev.code .. ")") or ev.code) .. "  -  " .. EVC.TYPE_NAME[ev.type or "raid"] .. ", " .. sizeText .. slots .. cal)
	-- a long custom name pushes the game calendar note down to the Where / Leader line
	local calLow = false
	if cal ~= "" and (p:GetWidth() or 0) > 0 and p.title:GetStringWidth() + p.code:GetStringWidth() + 10 > p:GetWidth() - 96 - 100 - (EVC.CanManage(ev) and (ev.tLevel == "event" and 200 or 100) or 0) then
		p.code:SetText((ev.title and (ev.name .. " (" .. ev.code .. ")") or ev.code) .. "  -  " .. EVC.TYPE_NAME[ev.type or "raid"] .. ", " .. sizeText .. slots)
		calLow = true
	end
	p.cancelTag:SetText(ev.cancelled and "CANCELLED" or "")
	local other = EVC.OtherClock(ev.start)
	local sub = EVC.FmtDayLong(ev.start) .. ",  " .. TimeRange(ev) .. "  " .. EVC.TimeLabel() ..
		(other and ("   |cff999999(" .. other .. ")|r") or "")
	p.sub:SetText(sub)
	-- where and who, on their own line under the date
	local parts = {}
	if ev.zone then parts[#parts + 1] = "Where: |cffffffff" .. ev.zone .. "|r" end
	-- officers and Raid Leader ranks get a clickable "Leader: <name>" button on this line instead
	local leaderAsBtn = EVC.CanRunNights() and not ev.cancelled
	if ev.leader and not leaderAsBtn then parts[#parts + 1] = "Leader: |cffffffff" .. EVC.Display(ev.leader) .. "|r" end
	if calLow then parts[#parts + 1] = cal:gsub("^%s+", "") end
	p.sub2:SetText(table.concat(parts, "      "))
	p.leaderBtn.inLine = leaderAsBtn
	if leaderAsBtn then
		p.leaderBtn:SetText(ev.leader and ("Leader: " .. EVC.Display(ev.leader)) or "Set a Leader")
		p.leaderBtn:SetSize(math.max(90, (p.leaderBtn.text:GetStringWidth() or 80) + 26), 18)
		p.leaderBtn:ClearAllPoints()
		-- anchored by its top under the date line: an empty sub2 has no height, so centering on it
		-- pushed the button up into the date (2026-12-10)
		p.leaderBtn:SetPoint("TOPLEFT", p.sub, "BOTTOMLEFT", #parts > 0 and (p.sub2:GetStringWidth() or 0) + 16 or 0, -2)
	end
	local news = EVC.viewNews and EVC.viewNews.id == ev.id and EVC.viewNews.lines
	p.news.ev, p.news.lines = ev, news or nil
	if news then
		p.news.text:SetText(EVC.DIAMOND_TEXT .. " " .. #news .. (#news == 1 and " Change" or " Changes"))
		p.news:SetWidth((p.news.text:GetStringWidth() or 80) + 4)
		p.news:ClearAllPoints()
		local w = #parts > 0 and (p.sub2:GetStringWidth() or 0) + 24 or 0
		if leaderAsBtn then w = w + p.leaderBtn:GetWidth() + (#parts > 0 and 0 or 12) end
		p.news:SetPoint("TOPLEFT", p.sub, "BOTTOMLEFT", w, -3)
		p.news:Show()
	else
		p.news:Hide()
	end
	EVC.SeenMark(ev) -- you're looking at it

	-- notes
	if ev.note then
		p.notesText:SetText(EVC.Wrappable(ev.note))
		p.notesText:SetTextColor(0.9, 0.9, 0.9)
	else
		p.notesText:SetText("No notes.")
		p.notesText:SetTextColor(DIM[1], DIM[2], DIM[3])
	end
	p.notesTag:SetText(ev.noteCustom and "tonight only" or "")
	local canEdit = EVC.CanManage(ev)
	p.notesEdit:SetShown(canEdit)
	-- View All only when the note doesn't fit the card
	local cut = false
	if ev.note then
		if p.notesText.IsTruncated then
			local ok, t = pcall(p.notesText.IsTruncated, p.notesText)
			cut = ok and t and true or false
		else
			cut = #ev.note > 300
		end
	end
	p.notesAll:ClearAllPoints()
	if canEdit then p.notesAll:SetPoint("RIGHT", p.notesEdit, "LEFT", -6, 0) else p.notesAll:SetPoint("TOPRIGHT", -10, -8) end
	p.notesAll:SetShown(cut)

	-- your signup box
	local char = SignChar()
	p.charBtn.text:SetText(EVC.ClassText(char.class, EVC.Display(char.name)))
	local roles = RolesFor(ev, char)
	local slot = 0
	p.roleLbl:SetShown(ev.roles)
	for _, R in ipairs(EVC.ROLES) do
		local b = p.roleBtns[R]
		local can = ev.roles and EVC.CanPlay(char.class, R)
		local pos
		for i, r in ipairs(roles) do if r == R then pos = i end end
		b:SetShown(can)
		-- only the roles your class can play, side by side under the label
		if can then
			b:ClearAllPoints()
			b:SetPoint("TOPLEFT", 12 + slot * (b:GetWidth() + 6), -70)
			slot = slot + 1
		end
		b.text:SetText((pos and (pos .. ". ") or "") .. EVC.ROLE_NAME[R])
		b:SetActive(pos ~= nil)
	end
	local s, c, st = StatusLabel(ev)
	local mine = EVC.MySignup(ev.id)
	if mine and mine.ch ~= char.name then s = s .. "  (as " .. EVC.Short(mine.ch) .. ")" end
	if st == "bench" then s = s .. " - you'll move up if a spot opens" end
	if st == "tent" then s = s .. " - doesn't hold a spot" end
	-- your answer isn't on the game calendar (signed up before the event was posted): click it again
	local gsync = EVC.GameMySync and EVC.GameMySync(ev)
	if gsync then s = s .. " - not on the game calendar yet" end
	local glowKey = gsync and mine and mine.st
	for key, b in pairs(p.stBtns) do
		if b.gcGlow then
			b.gcGlow:SetShown(key == glowKey)
			if key == glowKey then if not b.gcPulse:IsPlaying() then b.gcPulse:Play() end else b.gcPulse:Stop() end
		end
	end
	p.myStatus:SetText(s)
	p.myStatus:SetTextColor(c[1], c[2], c[3])
	for _, b in pairs(p.stBtns) do b:SetEnabledLook(not ev.cancelled) end
	-- show which answer you gave: selected fill in the tavern look, a held highlight in the classic one
	local picked = { A = (st == "raid" or st == "bench"), T = st == "tent", D = st == "decl" }
	for key, b in pairs(p.stBtns) do
		local on = picked[key] and true or false
		if b.SetActive then b:SetActive(on)
		elseif b.LockHighlight then if on then b:LockHighlight() else b:UnlockHighlight() end end
	end

	-- columns
	local r = EVC.RosterFor(ev)
	local att = EVC.ATTENDANCE and EVC.Attendance(ev.id)
	att = att and att.list
	local manage = EVC.CanManage(ev)
	local group = EVC.GroupSet()
	local mode = (not ev.roles) and "list" or (ev.type == "dungeon") and "groups" or "roles"
	-- no roles and no cap (e.g. a guild meeting): no bench card; everyone flows across all four cards,
	-- with the maybes and can't-makes at the end
	-- social events (no roles, no cap): three clear columns - Going, Maybe, Can't Make It - each
	-- scrolling on its own; the bench card isn't needed
	local openList = mode == "list" and (ev.size or 0) == 0
	local SOCIAL = {
		{ "Going", "Interface\\RaidFrame\\ReadyCheck-Ready", r.going, "in the order they signed up", "Nobody yet" },
		{ "Maybe", "Interface\\RaidFrame\\ReadyCheck-Waiting", r.tent, "tentative", "" },
		{ "Can't Make It", "Interface\\RaidFrame\\ReadyCheck-NotReady", r.decl, "declined", "" },
	}
	if p.mode ~= mode then
		p.mode = mode
		for _, R in ipairs(EVC.ROLES) do p.cols[R].offset = 0 end
	end
	for i, R in ipairs(EVC.ROLES) do
		local col = p.cols[R]
		local steppers = mode == "roles" and manage and not ev.cancelled
		col.plus:SetShown(steppers)
		col.minus:SetShown(steppers)
		col.icon:SetTexCoord(0, 1, 0, 1)
		col.icon:SetDesaturated(false)
		col.title:SetTextColor(GOLD[1], GOLD[2], GOLD[3])
		if mode == "roles" then
			col.title:SetText(EVC.ROLE_PLURAL[R])
			SetRoleIcon(col.icon, R)
			col.icon:Show()
			local have, want = r.count[R], r.targets[R]
			col.count:SetText(have .. " / " .. want)
			local cc = CountColor(have, want)
			col.count:SetTextColor(cc[1], cc[2], cc[3])
			col.sub:SetText(r.cover[R] > 0 and ("+" .. r.cover[R] .. " can also play " .. EVC.ROLE_NAME[R]) or "")
			SetLines(col, r.raid[R], att, group)
		elseif mode == "groups" then
			SetLines(col, {}, att, group) -- the group cards below take over
		elseif openList then
			local def = SOCIAL[i]
			col.title:SetText(def[1])
			col.icon:SetTexture(def[2])
			col.icon:Show()
			col.count:SetText(tostring(#def[3]))
			col.count:SetTextColor(1, 1, 1)
			col.sub:SetText(#def[3] == 0 and def[5] or def[4])
			SetLines(col, def[3], att, group)
		else
			-- no roles but capped: everyone going, spread across the three columns
			local items = {}
			local per = math.max(LINES, math.ceil(#r.going / 3))
			for x = (i - 1) * per + 1, math.min(#r.going, i * per) do items[#items + 1] = r.going[x] end
			col.title:SetText(i == 1 and "Going" or "")
			col.icon:SetShown(i == 1)
			col.icon:SetTexture("Interface\\RaidFrame\\ReadyCheck-Ready")
			col.count:SetText(i == 1 and tostring(#r.going) or "")
			col.count:SetTextColor(1, 1, 1)
			col.sub:SetText(i == 1 and (#r.going == 0 and "Nobody yet" or "in the order they signed up") or "")
			SetLines(col, items, att, group)
		end
	end
	for _, R in ipairs(EVC.ROLES) do p.cols[R]:SetShown(mode ~= "groups") end
	-- open social lists (Going / Maybe / Can't Make It, no bench card): the three columns share the full
	-- width, so the last one lines up with the Notes card; everything else keeps the role-column width
	if p.colsWide ~= openList then
		p.colsWide = openList
		local full = W - 40
		local cw = openList and math.floor((full - 12) / 3) or COL_W
		for i, R in ipairs(EVC.ROLES) do
			local c = p.cols[R]
			local x = (i - 1) * (cw + 6)
			c:ClearAllPoints(); c:SetPoint("TOPLEFT", x, COL_TOP)
			c:SetWidth((openList and i == 3) and (full - x) or cw)
		end
	end
	local perSize = r.per and ((r.per.T or 0) + (r.per.H or 0) + (r.per.D or 0)) or 5
	for g, c in ipairs(p.gcards) do
		local exists = mode == "groups" and g <= (ev.groups or 1)
		c:SetShown(exists)
		if exists then
			local grp = r.groups and r.groups[g]
			-- an unused group past the automatic ones: shown empty, ready for a leader to place people in
			if grp and g > (r.autoGroups or 1) and grp.n == 0 then grp = nil end
			local items = {}
			if grp then
				for _, RR in ipairs(EVC.ROLES) do
					for _, x in ipairs(grp[RR]) do items[#items + 1] = x end
					for _ = #grp[RR] + 1, (r.per[RR] or 0) do items[#items + 1] = { header = "needs a " .. EVC.ROLE_NAME[RR], dim = true } end
				end
			end
			c.icon:SetDesaturated(not grp)
			c.title:SetTextColor(grp and GOLD[1] or DIM[1], grp and GOLD[2] or DIM[2], grp and GOLD[3] or DIM[3])
			if grp then
				c.count:SetText(grp.n .. " / " .. perSize)
				local cc = CountColor(grp.n, perSize)
				c.count:SetTextColor(cc[1], cc[2], cc[3])
				c.sub:SetText("")
			else
				c.count:SetText("")
				c.sub:SetText(manage and "Empty - right-click a name to\nmove someone here" or "Empty")
			end
			for i, b in ipairs(c.lines) do
				local it = items[i]
				if it then
					if it.header then FillLine(b, nil, nil, it.header, it.dim and "dim" or nil) else FillLine(b, it, att, nil, group) end
				else
					b:Hide(); b.p = nil
				end
			end
		end
	end
	local side = {}
	local extraSlots = math.max(0, ev.size - (r.targets.T + r.targets.H + r.targets.D))
	p.side.count:SetText(#r.bench > 0 and tostring(#r.bench) or "")
	-- how many of the placed raiders have joined your group
	local joined = 0
	if group then
		for _, R in ipairs(EVC.ROLES) do
			for _, x in ipairs(r.raid[R]) do if x.ch and group[EVC.Key(x.ch)] then joined = joined + 1 end end
		end
	end
	local subLine
	if mode == "groups" then subLine = string.format("%d in %d group%s", r.total, r.groupCount or 1, (r.groupCount or 1) == 1 and "" or "s")
	elseif (ev.size or 0) == 0 then subLine = r.total .. " going"
	else subLine = string.format("%d / %d going%s", r.total, ev.size, (mode == "roles" and extraSlots > 0) and ("  (" .. extraSlots .. " open)") or "") end
	if group then subLine = subLine .. string.format("   |cff4ce559%d in your group|r", joined) end
	p.side.sub:SetText(subLine)
	for _, x in ipairs(r.bench) do side[#side + 1] = x end
	if #r.tent > 0 then
		side[#side + 1] = { header = "Tentative (" .. #r.tent .. ")" }
		for _, x in ipairs(r.tent) do side[#side + 1] = x end
	end
	if #r.decl > 0 then
		side[#side + 1] = { header = "Declined (" .. #r.decl .. ")" }
		for _, x in ipairs(r.decl) do side[#side + 1] = x end
	end
	p.side.title:SetText("Bench")
	p.side.icon:Show()
	p.side:SetShown(not openList)
	SetLines(p.side, side, att, group)

	-- class breakdown
	local parts = {}
	for _, cl in ipairs(CLASS_ORDER) do
		local n = r.classes[cl]
		if n then
			local nm = (LOCALIZED_CLASS_NAMES_MALE and LOCALIZED_CLASS_NAMES_MALE[cl]) or cl
			parts[#parts + 1] = EVC.ClassText(cl, n .. " " .. nm)
		end
	end
	local attNote = ""
	if att then
		local n = { P = 0, L = 0, A = 0 }
		for _, v in pairs(att) do if n[v] then n[v] = n[v] + 1 end end
		attNote = string.format("   |cffe8b04bAttendance:|r %d present, %d late, %d absent", n.P, n.L, n.A)
	end
	p.comp:SetText((#parts > 0 and table.concat(parts, "  ") or "|cff999999Nobody going yet|r") .. attNote)

	-- leader buttons, right-aligned along the bottom
	-- right to left: Delete Event, Cancel Event, Post / Update Roster, Invite Roster, Add Player
	-- (Edit Event, Reset Slots and Leader sit in the header, 2026-12-09)
	local shown = {}
	local head = {}
	if manage then
		shown = { p.cancelBtn, p.invite, p.addBtn }
		head = { p.lenBtn }
		p.addBtn:SetEnabledLook(not ev.cancelled)
		local gstate = (not ev.cancelled) and EVC.GameRosterState and EVC.GameRosterState(ev)
		if gstate then
			table.insert(shown, 2, p.postBtn)
			p.postBtn:SetText(gstate == "unposted" and "Post to Calendar" or gstate == "posted" and "Roster Posted" or "Update Roster")
			if gstate == "unposted" then
				p.postBtn:SetEnabledLook(EVC.GameCanPost(ev) and true or false)
			else
				p.postBtn:SetEnabled(true)
				p.postBtn:SetAlpha(gstate == "posted" and 0.6 or 1) -- matches: quieter, still clickable
			end
		end
		if ev.tLevel == "event" and ev.roles then head[#head + 1] = p.resetBtn end
		-- one-time events can be deleted right here (officers and Raid Leaders)
		if ev.rule and ev.rule.date and EVC.CanRunNights() then table.insert(shown, 1, p.delBtn) end
		p.cancelBtn:SetText(ev.cancelled and "Restore Event" or "Cancel Event")
		p.lenBtn:SetEnabledLook(not ev.cancelled)
		-- only officers and Raid Leader ranks can hand over the raid or cancel it
		local officer = EVC.CanRunNights()
		p.cancelBtn:SetEnabledLook(officer)
		p.leaderBtn:SetEnabledLook(officer)
	end
	for _, b in ipairs(p.actions) do b:Hide() end
	-- header buttons, right to left from the Symbols key: Edit Event, then Reset Slots
	local hprev = p.keyBtn
	for _, b in ipairs(head) do
		b:SetHeight(20)
		b:ClearAllPoints()
		b:SetPoint("RIGHT", hprev, "LEFT", hprev == p.keyBtn and -12 or -6, 0)
		b:Show()
		hprev = b
	end
	if manage and p.leaderBtn.inLine then p.leaderBtn:Show() end
	local prev
	for _, b in ipairs(shown) do
		b:ClearAllPoints()
		if prev then b:SetPoint("RIGHT", prev, "LEFT", -6, 0) else b:SetPoint("BOTTOMRIGHT", p, "BOTTOMRIGHT", 0, 2) end
		b:Show()
		prev = b
	end
	p.legend:SetShown(#shown == 0)
end

function EVC.ShowEvent(ev)
	if current ~= "detail" then EVC.lastTab = current end
	EVC.viewEvent = ev
	-- what's new on it shows on its page for this visit; the diamond clears
	EVC.viewNews = { id = ev.id, lines = EVC.SeenChanges(ev) }
	EVC.SeenMark(ev)
	if panels.detail then
		for _, c in pairs(panels.detail.cols or {}) do c.offset = 0 end
		if panels.detail.side then panels.detail.side.offset = 0 end
	end
	EVC.Show("detail")
end

-- ===================================================================================
-- Officer
-- ===================================================================================
EVC.officerSub = "presets"
local SUBS = { { "presets", "Event Presets" }, { "rules", "Event Schedule" }, { "ranks", "Ranks" }, { "log", "Edit Log" } }

local function Label(parent, text, x, y)
	local fs = Text(parent, "GameFontNormalSmall", DIM[1], DIM[2], DIM[3])
	fs:SetPoint("TOPLEFT", x, y)
	fs:SetText(text)
	return fs
end

local function ListRows(parent, n, h, w)
	local rows = {}
	for i = 1, n do
		local b = CreateFrame("Button", nil, parent, "BackdropTemplate")
		b:SetSize(w, h)
		b:SetPoint("TOPLEFT", 8, -40 - (i - 1) * (h + 3))
		b:SetBackdrop({ bgFile = WHITE8 })
		b:SetBackdropColor(0.12, 0.10, 0.075, 0.6)
		local hl = b:CreateTexture(nil, "HIGHLIGHT")
		hl:SetAllPoints(); hl:SetColorTexture(GOLD[1], GOLD[2], GOLD[3], 0.12)
		b.t1 = Text(b, "GameFontNormal", 1, 0.85, 0.5)
		b.t1:SetPoint("TOPLEFT", 8, -5)
		b.t2 = Text(b, "GameFontHighlightSmall", 0.8, 0.8, 0.8)
		b.t2:SetPoint("TOPLEFT", b.t1, "BOTTOMLEFT", 0, -2)
		b.t2:SetPoint("RIGHT", b, "RIGHT", -8, 0) -- keep long lines inside the row (cut with "..." if needed)
		b.t2:SetJustifyH("LEFT"); b.t2:SetWordWrap(false)
		b.tag = Text(b, "GameFontHighlightSmall", 1, 0.6, 0.2)
		b.tag:SetPoint("TOPRIGHT", -8, -6)
		b.t1:SetPoint("RIGHT", b.tag, "LEFT", -8, 0)
		b.t1:SetJustifyH("LEFT"); b.t1:SetWordWrap(false)
		function b:SetSelected(on)
			self:SetBackdropColor(on and 0.28 or 0.12, on and 0.21 or 0.10, on and 0.1 or 0.075, on and 0.9 or 0.6)
		end
		rows[i] = b
	end
	-- scrolls when there are more entries than rows
	rows.offset = 0
	local holder = CreateFrame("Frame", nil, parent)
	holder:SetPoint("TOPLEFT", 8, -40)
	holder:SetSize(w + 10, n * (h + 3) - 3)
	holder:EnableMouseWheel(true)
	rows.bar = ScrollBar(holder, 0, 0, n * (h + 3) - 3, function(o) rows.offset = o; EVC.Refresh() end)
	holder:SetScript("OnMouseWheel", function(_, delta)
		rows.offset = math.max(0, math.min((rows.total or 0) - n, rows.offset - delta))
		EVC.Refresh()
	end)
	function rows:Sync(total)
		self.total = total
		self.offset = math.max(0, math.min(self.offset, total - n))
		self.bar:Update(self.offset, total, n)
	end
	return rows
end

-- three +/- slot steppers (Tanks / Healers / DPS) used by both forms
local function SlotSteppers(parent, x, y, get, set)
	local s = {}
	for i, R in ipairs(EVC.ROLES) do
		local ic = parent:CreateTexture(nil, "OVERLAY")
		ic:SetSize(18, 18)
		ic:SetPoint("TOPLEFT", x + (i - 1) * 120, y)
		SetRoleIcon(ic, R)
		local minus = FilterButton(parent, "-", 22, 20)
		minus:SetPoint("LEFT", ic, "RIGHT", 6, 0)
		local val = Text(parent, "GameFontHighlight")
		val:SetPoint("LEFT", minus, "RIGHT", 6, 0)
		val:SetWidth(24)
		local plus = FilterButton(parent, "+", 22, 20)
		plus:SetPoint("LEFT", val, "RIGHT", 4, 0)
		minus:SetScript("OnClick", function() local t = get(); t[R] = math.max(0, t[R] - 1); set(t) end)
		plus:SetScript("OnClick", function() local t = get(); t[R] = math.min(40, t[R] + 1); set(t) end)
		s[R] = { val = val, minus = minus, plus = plus, icon = ic }
	end
	function s:Update(t, enabled)
		for _, R in ipairs(EVC.ROLES) do
			self[R].val:SetText(t[R] or 0)
			self[R].minus:SetEnabledLook(enabled)
			self[R].plus:SetEnabledLook(enabled)
		end
	end
	return s
end

local function LenEntries(selected, withDefault, defaultLen)
	local e = {}
	if withDefault then e[1] = { text = "Preset default (" .. EVC.Dur(defaultLen or 180) .. ")", value = false, checked = selected == nil or selected == false } end
	for m = 60, 240, 30 do e[#e + 1] = { text = EVC.Dur(m), value = m, checked = selected == m } end
	return e
end

-- ----- presets form -----
-- what a preset's size means for its type
local function SizeOptions(kind)
	if kind == "raid" then return { 10, 20, 40 } end
	if kind == "pvp" or kind == "social" then return { 0, 10, 15, 20, 40 } end
	return {}
end
local function SizeText(n) return n == 0 and "No limit" or (n .. " players") end

local function PresetSummary(t)
	local kind = EVC.TypeOf(t)
	local parts = { EVC.TYPE_NAME[kind] }
	if kind == "dungeon" then
		parts[#parts + 1] = string.format("up to %d groups of 5", t.groups or 1)
		parts[#parts + 1] = string.format("%d/%d/%d per group", t.t.T, t.t.H, t.t.D)
	else
		if kind ~= "social" then parts[#parts + 1] = SizeText(t.size or 0) end
		if EVC.UsesRoles(t) and t.t then parts[#parts + 1] = string.format("%d tanks, %d healers, %d DPS", t.t.T, t.t.H, t.t.D) end
	end
	parts[#parts + 1] = EVC.Dur(t.len)
	return table.concat(parts, "  -  ")
end

local function BuildPresets(f)
	f.rows = ListRows(f, 9, 40, 400)
	f.new = ActionButton(f, "New Preset", 120, 22)
	f.new:SetPoint("TOPLEFT", 8, -40 - 9 * 43)
	f.new:SetScript("OnClick", function()
		f.sel = { id = "tpl:" .. string.format("%x", EVC.Now() % 1048576) .. math.random(10, 99), type = "raid", name = "New Event", code = "NEW",
			size = 10, groups = 2, t = { T = 2, H = 2, D = 6 }, len = 180, isNew = true }
		f.draft = nil
		EVC.Refresh()
	end)
	local form = Card(f)
	form:SetPoint("TOPLEFT", 424, -34)
	form:SetSize(W - 40 - 424, 470)
	f.form = form
	f.fTitle = Text(form, "GameFontNormalLarge", GOLD[1], GOLD[2], GOLD[3])
	f.fTitle:SetPoint("TOPLEFT", 16, -14)
	RibbonTitle(form, nil, f.fTitle, nil, 13)
	Label(form, "Name", 16, -50)
	f.name = EditBox(form, 220, 40)
	f.name:SetPoint("TOPLEFT", 20, -66)
	Label(form, "Short code (e.g. BD)", 260, -50)
	f.code = EditBox(form, 80, 6)
	f.code:SetPoint("TOPLEFT", 264, -66)
	-- event type
	Label(form, "Event type", 16, -100)
	f.type = FilterButton(form, "", 160, 24, true)
	f.type:SetPoint("TOPLEFT", 16, -116)
	f.type:SetScript("OnClick", function(self)
		local e = {}
		for _, k in ipairs(EVC.TYPES) do e[#e + 1] = { text = EVC.TYPE_NAME[k], value = k, checked = EVC.TypeOf(f.draft) == k } end
		ShowPick(self, e, function(v)
			local d = f.draft
			d.type = v
			-- sensible starting values for the new type
			if v == "raid" then d.size = (d.size == 10 or d.size == 20 or d.size == 40) and d.size or 10
			elseif v == "dungeon" then d.size = 5; d.groups = d.groups or 2; d.t = { T = 1, H = 1, D = 3 }
			elseif v == "social" then d.size = 0
			else if d.size ~= 0 and d.size ~= 10 and d.size ~= 15 and d.size ~= 20 and d.size ~= 40 then d.size = 0 end end
			if not d.t then d.t = { T = 1, H = 2, D = 7 } end
			EVC.Refresh()
		end, 160)
	end)
	f.useRoles = FilterButton(form, "", 150, 24)
	f.useRoles:SetPoint("LEFT", f.type, "RIGHT", 10, 0)
	f.useRoles:SetScript("OnClick", function()
		f.draft.roles = not f.draft.roles
		if f.draft.roles and not f.draft.t then f.draft.t = { T = 1, H = 2, D = 7 } end
		EVC.Refresh()
	end)
	-- size (raid / pvp / other) or groups (dungeon)
	f.sizeLabel = Label(form, "Size", 16, -150)
	f.sizes = {}
	for i = 1, 5 do
		local b = FilterButton(form, "", 70, 24)
		b:SetPoint("TOPLEFT", 16 + (i - 1) * 74, -166)
		b:SetScript("OnClick", function() f.draft.size = b.value; EVC.Refresh() end)
		f.sizes[i] = b
	end
	f.groupsBtn = FilterButton(form, "", 150, 24, true)
	f.groupsBtn:SetPoint("TOPLEFT", 16, -166)
	f.groupsBtn:SetScript("OnClick", function(self)
		local e = {}
		for n = 1, 6 do e[#e + 1] = { text = n .. (n == 1 and " group" or " groups") .. " (" .. n * 5 .. ")", value = n, checked = f.draft.groups == n } end
		ShowPick(self, e, function(v) f.draft.groups = v; EVC.Refresh() end, 150)
	end)
	f.slotLabel = Label(form, "", 16, -202)
	f.steps = SlotSteppers(form, 16, -222, function() return f.draft.t end, function(t) f.draft.t = t; EVC.Refresh() end)
	f.slotNote = Text(form, "GameFontHighlightSmall", DIM[1], DIM[2], DIM[3])
	f.slotNote:SetPoint("TOPLEFT", 16, -250)
	Label(form, "Default length", 16, -278)
	f.len = FilterButton(form, "", 140, 24, true)
	f.len:SetPoint("TOPLEFT", 16, -294)
	f.len:SetScript("OnClick", function(self)
		ShowPick(self, LenEntries(f.draft.len), function(v) f.draft.len = v; EVC.Refresh() end, 140)
	end)
	f.help = Text(form, "GameFontHighlightSmall", DIM[1], DIM[2], DIM[3])
	f.help:SetPoint("TOPLEFT", 16, -334)
	f.help:SetWidth(W - 40 - 424 - 32)
	f.help:SetJustifyH("LEFT")
	f.save = ActionButton(form, "Save", 100, 24)
	f.save:SetPoint("BOTTOMLEFT", 16, 16)
	f.save:SetScript("OnClick", function()
		local d = f.draft
		local name = EVC.Clean(f.name:GetText(), 40)
		local code = EVC.Clean(f.code:GetText(), 6):upper():gsub("[^%w]", "")
		if name == "" or code == "" then EVC.Print("a preset needs a name and a code.") return end
		-- renamed / new code: events already on the game calendar keep the old title there, so the old
		-- name and code are remembered and still match (v0.7.0)
		local wasN, wasC = EVC.PresetHistory(EVC.Template(d.id), name, code)
		EVC.Write("tpl", d.id, { name = name, code = code, type = EVC.TypeOf(d), size = d.size or 0, groups = d.groups or false,
			roles = d.roles and true or false, t = d.t and EVC.Copy(d.t) or false, len = d.len, del = false, wasNames = wasN, wasCodes = wasC })
		f.sel = EVC.Template(d.id)
		f.draft = nil
	end)
	f.del = ActionButton(form, "Delete", 170, 24) -- wide enough for "Reset to Default"
	f.del:SetPoint("LEFT", f.save, "RIGHT", 8, 0)
	f.del:SetScript("OnClick", function(self)
		local d = f.draft
		if d.default then
			-- built-in presets can't be deleted, only reset
			local base
			for _, t in ipairs(EVC.DEFAULT_TEMPLATES) do if t.id == d.id then base = t end end
			local wasN, wasC = EVC.PresetHistory(EVC.Template(d.id), base.name, base.code)
			EVC.Write("tpl", d.id, { name = base.name, code = base.code, type = base.type, size = base.size, groups = base.groups or false,
				roles = base.roles and true or false, t = base.t and EVC.Copy(base.t) or false, len = base.len, del = false, wasNames = wasN, wasCodes = wasC })
			f.draft = nil
			return
		end
		if not self.armed then
			self.armed = true
			self:SetText("Click to Confirm")
			C_Timer.After(3, function() self.armed = nil; self:SetText("Delete") end)
			return
		end
		self.armed = nil
		EVC.Write("tpl", d.id, { del = true })
		f.sel, f.draft = nil, nil
	end)
end

local function RefreshPresets(f)
	local list = EVC.Templates()
	local officer = EVC.IsOfficer()
	if f.sel and not f.sel.isNew and not EVC.Template(f.sel.id) then f.sel = nil end
	if not f.sel then f.sel = list[1] end
	f.rows:Sync(#list)
	for i, row in ipairs(f.rows) do
		local t = list[i + f.rows.offset]
		if t then
			row.t1:SetText(t.name .. "  |cff999999" .. t.code .. "|r")
			row.t2:SetText(PresetSummary(t))
			row.tag:SetText(t.edited and "Edited" or "")
			row:SetSelected(f.sel and f.sel.id == t.id)
			row:SetScript("OnClick", function() f.sel = t; f.draft = nil; EVC.Refresh() end)
			row:Show()
		else
			row:Hide()
		end
	end
	f.new:SetShown(officer)
	local sel = f.sel
	if not sel then f.form:Hide() return end
	f.form:Show()
	if not f.draft or f.draft.id ~= sel.id then
		f.draft = EVC.Copy(sel)
		f.name:SetText(sel.name or "")
		f.code:SetText(sel.code or "")
	end
	local d = f.draft
	local kind = EVC.TypeOf(d)
	if not d.t then d.t = { T = 1, H = 2, D = 7 } end
	f.fTitle:SetText(d.isNew and "New Event Preset" or d.name)
	f.type.text:SetText(EVC.TYPE_NAME[kind])
	f.type:SetEnabledLook(officer)
	-- "Tracks roles" only matters for Social (off by default)
	f.useRoles:SetShown(kind == "social")
	f.useRoles.text:SetText(d.roles and "Tracks roles" or "No roles")
	f.useRoles:SetActive(d.roles and true or false)
	f.useRoles:SetEnabledLook(officer)
	-- size / groups
	local opts = SizeOptions(kind)
	local sx = 16 -- "No limit" gets a wider button (it was cut off at 70); the rest follow it
	for i, b in ipairs(f.sizes) do
		local n = opts[i]
		b:SetShown(n ~= nil)
		if n then
			local bw = n == 0 and 92 or 70
			b:SetWidth(bw)
			b:ClearAllPoints(); b:SetPoint("TOPLEFT", sx, -166)
			sx = sx + bw + 4
			b.value = n
			b.text:SetText(n == 0 and "No limit" or tostring(n))
			b:SetActive((d.size or 0) == n)
			b:SetEnabledLook(officer)
		end
	end
	f.groupsBtn:SetShown(kind == "dungeon")
	f.groupsBtn.text:SetText((d.groups or 1) .. ((d.groups or 1) == 1 and " group" or " groups") .. " (" .. (d.groups or 1) * 5 .. ")")
	f.groupsBtn:SetEnabledLook(officer)
	f.sizeLabel:SetText(kind == "dungeon" and "Most groups (players split into groups of 5 automatically)" or kind == "social" and "" or "Size")
	-- role slots
	local roles = EVC.UsesRoles(d)
	f.slotLabel:SetShown(roles)
	f.slotNote:SetShown(roles)
	for _, R in ipairs(EVC.ROLES) do
		f.steps[R].val:SetShown(roles); f.steps[R].minus:SetShown(roles); f.steps[R].plus:SetShown(roles)
	end
	if roles then
		f.steps:Update(d.t, officer)
		local sum = d.t.T + d.t.H + d.t.D
		if kind == "dungeon" then
			f.slotLabel:SetText("Roles in each group")
			f.slotNote:SetText(sum == 5 and "1 group = 5 players" or ("|cffff6060" .. sum .. " per group - a dungeon group is 5|r"))
		elseif (d.size or 0) == 0 then
			f.slotLabel:SetText("Roles you want (no limit, so everyone who signs up goes)")
			f.slotNote:SetText(string.format("looking for %d tanks, %d healers, %d DPS", d.t.T, d.t.H, d.t.D))
		else
			f.slotLabel:SetText("Role slots (the rest are open slots any role can fill)")
			if sum > d.size then f.slotNote:SetText("|cffff6060" .. sum .. " slots - more than the size (" .. d.size .. ")|r")
			else f.slotNote:SetText(string.format("%d role slots + %d open slots = %d players", sum, d.size - sum, d.size)) end
		end
	end
	-- the slot icons themselves
	for _, R in ipairs(EVC.ROLES) do if f.steps[R].icon then f.steps[R].icon:SetShown(roles) end end
	f.len.text:SetText(EVC.Dur(d.len))
	f.len:SetEnabledLook(officer)
	f.help:SetText(kind == "dungeon" and "Signups are split into groups of 5 (1 tank, 1 healer, 3 DPS by default), up to the most groups you allow. Leaders can move people between groups."
		or (kind == "social" and not d.roles) and "Everyone just signs up as going - no roles. You can pick the zone when you schedule it."
		or "Events start from these slots. Officers and Raid Leaders can change them for one weekly event or a single night.")
	f.name:SetEnabled(officer); f.code:SetEnabled(officer)
	f.save:SetShown(officer)
	f.del:SetShown(officer and not d.isNew)
	if not f.del.armed then f.del:SetText(d.default and "Reset to Default" or "Delete") end
	f.del:SetWidth(d.default and 170 or 140) -- "Reset to Default" / "Click to Confirm" fit
end

-- ----- weekly raids form -----
-- realm date "YYYYMMDD" -> "Sat Nov 21"
local function DateText(dk)
	local y, m, d = tonumber(dk:sub(1, 4)), tonumber(dk:sub(5, 6)), tonumber(dk:sub(7, 8))
	local z = EVC.DaysFromCivil(y, m, d)
	return EVC.WDAY[EVC.WeekdayOfDays(z)] .. " " .. EVC.MONTH[m] .. " " .. d
end

local function RuleText(rule)
	local tpl = EVC.Template(rule.tpl)
	local h12 = EVC.Clock(rule.hr or 20, rule.mi or 0)
	local t = rule.t or (tpl and tpl.t) or { T = 0, H = 0, D = 0 }
	local when = rule.date and ("One time: " .. DateText(rule.date)) or (EVC.WDAY_LONG[rule.wd or 1] .. "s")
	-- custom name first, with the preset next to it (v0.7.0)
	local title = EVC.CleanTitle(rule.title)
	local head = title and (title .. "  |cff999999" .. (tpl and (tpl.name .. " (" .. tpl.code .. ")") or "") .. "|r")
		or ((tpl and tpl.name or "?") .. "  |cff999999" .. (tpl and tpl.code or "") .. "|r")
	return head,
		string.format("%s %s server - %s - slots %d/%d/%d%s", when, h12,
			EVC.Dur(rule.len or (tpl and tpl.len) or 180), t.T, t.H, t.D, rule.t and " (custom)" or "")
end

-- start a new raid in the schedule form (weekly by default, or one time on a date)
-- zones for Social / Other events: every zone on the player's continent world map (and the rest of the world), sorted
local zoneCache
function EVC.ZoneList()
	if zoneCache then return zoneCache end
	local seen, list = {}, {}
	local function add(n) if type(n) == "string" and n ~= "" and not seen[n] then seen[n] = true; list[#list + 1] = n end end
	if C_Map and C_Map.GetBestMapForUnit and C_Map.GetMapInfo then
		pcall(function()
			local id = C_Map.GetBestMapForUnit("player")
			local info = id and C_Map.GetMapInfo(id)
			local guard = 0
			while info and info.parentMapID and info.parentMapID ~= 0 and guard < 10 do
				local p = C_Map.GetMapInfo(info.parentMapID)
				if not p then break end
				info, guard = p, guard + 1
			end
			if info and C_Map.GetMapChildrenInfo then
				local zoneType = (Enum and Enum.UIMapType and Enum.UIMapType.Zone) or 3
				local kids = C_Map.GetMapChildrenInfo(info.mapID, zoneType, true)
				for _, k in ipairs(kids or {}) do add(k.name) end
			end
		end)
	end
	if GetRealZoneText then pcall(function() add(GetRealZoneText()) end) end
	if #list == 0 then for _, z in ipairs({ "Stormwind City", "Orgrimmar", "Ironforge", "Undercity", "Darnassus", "Thunder Bluff", "Goldshire", "Booty Bay", "Gadgetzan" }) do add(z) end end
	table.sort(list)
	if #list > 1 then zoneCache = list end
	return list
end

function EVC.NewScheduleEntry(dateKey)
	local f = panels.officer and panels.officer.subs.rules
	if not f then return end
	local first = EVC.Templates()[1]
	local wd = 3
	if dateKey then
		wd = EVC.WeekdayOfDays(EVC.DaysFromCivil(tonumber(dateKey:sub(1, 4)), tonumber(dateKey:sub(5, 6)), tonumber(dateKey:sub(7, 8))))
	end
	f.sel = { id = "r" .. string.format("%x%02x", EVC.Now() % 16777216, math.random(0, 255)), tpl = first and first.id,
		wd = wd, hr = 20, mi = 0, weeks = 4, on = true, isNew = true, date = dateKey }
	if not dateKey then f.sel.first = EVC.NextNightKey(wd, 20, 0, first and first.len) end
	f.draft = nil
end

local function BuildRules(f)
	f.rows = ListRows(f, 9, 40, 400)
	f.new = ActionButton(f, "New Weekly Event", 160, 22)
	f.new:SetPoint("TOPLEFT", 8, -40 - 9 * 43)
	f.new:SetScript("OnClick", function() EVC.NewScheduleEntry(); EVC.Refresh() end)
	f.newOnce = ActionButton(f, "New One-Time Event", 180, 22)
	f.newOnce:SetPoint("LEFT", f.new, "RIGHT", 8, 0)
	f.newOnce:SetScript("OnClick", function()
		local r = EVC.RealmDate(EVC.Now() + EVC.DAY)
		EVC.NewScheduleEntry(EVC.DateKey(r.year, r.month, r.day))
		EVC.Refresh()
	end)
	local form = Card(f)
	form:SetPoint("TOPLEFT", 424, -34)
	form:SetSize(W - 40 - 424, 530)
	f.form = form
	f.fTitle = Text(form, "GameFontNormalLarge", GOLD[1], GOLD[2], GOLD[3])
	f.fTitle:SetPoint("TOPLEFT", 16, -14)
	RibbonTitle(form, nil, f.fTitle, nil, 13)
	local function pick(btnKey, x, y, w, label, entriesFn, apply)
		f[btnKey .. "Label"] = Label(form, label, x, y)
		local b = FilterButton(form, "", w, 24, true)
		b:SetPoint("TOPLEFT", x, y - 16)
		b:SetScript("OnClick", function(self) ShowPick(self, entriesFn(), function(v) apply(v); EVC.Refresh() end, math.max(w, 150)) end)
		f[btnKey] = b
		return b
	end
	-- type first, then only that type's presets
	local function KindOf(d)
		if d.kind then return d.kind end
		local t = EVC.Template(d.tpl)
		return t and EVC.TypeOf(t) or "raid"
	end
	f.KindOf = KindOf
	pick("kindBtn", 16, -46, 132, "Type", function()
		local e = {}
		for _, k in ipairs(EVC.TYPES) do
			local any = false
			for _, t in ipairs(EVC.Templates()) do if EVC.TypeOf(t) == k then any = true break end end
			if any then e[#e + 1] = { text = "|T" .. EVC.TYPE_ICON[k] .. ":14:14|t " .. EVC.TYPE_NAME[k], value = k, checked = KindOf(f.draft) == k } end
		end
		return e
	end, function(v)
		local d = f.draft
		if KindOf(d) == v then return end
		d.kind = v
		d.tpl, d.t = nil, nil
		for _, t in ipairs(EVC.Templates()) do if EVC.TypeOf(t) == v then d.tpl = t.id break end end
		d.zone = nil -- zones and dungeon names don't carry over between types
	end)
	pick("tplBtn", 156, -46, 170, "Event", function()
		local e = {}
		local kind = KindOf(f.draft)
		for _, t in ipairs(EVC.Templates()) do
			if EVC.TypeOf(t) == kind then
				local size = (kind ~= "dungeon" and kind ~= "social") and ((t.size or 0) > 0 and tostring(t.size) or "no limit") or nil
				e[#e + 1] = { text = "|T" .. EVC.EventIcon(t) .. ":14:14|t " .. t.name, right = size, value = t.id, checked = f.draft.tpl == t.id }
			end
		end
		return e
	end, function(v) f.draft.tpl = v; f.draft.t = nil end)
	pick("dayBtn", 334, -46, 130, "Day", function()
		local e = {}
		if f.draft.date then
			-- one time: the next 90 days (server dates)
			local today = EVC.RealmDate(EVC.Now()).days
			for z = today, today + 90 do
				local y, m, d = EVC.CivilFromDays(z)
				local dk = EVC.DateKey(y, m, d)
				e[#e + 1] = { text = DateText(dk) .. (z == today and "  (today)" or ""), value = dk, checked = f.draft.date == dk }
			end
			return e
		end
		for i = 1, 7 do e[#e + 1] = { text = EVC.WDAY_LONG[i], value = i, checked = f.draft.wd == i } end
		return e
	end, function(v)
		if f.draft.date then
			f.draft.date = v
			f.draft.wd = EVC.WeekdayOfDays(EVC.DaysFromCivil(tonumber(v:sub(1, 4)), tonumber(v:sub(5, 6)), tonumber(v:sub(7, 8))))
		else
			f.draft.wd = v
			-- the start date moves to the next day that's on the new weekday
			local fk = f.draft.first
			if fk then
				local z = EVC.DaysFromCivil(tonumber(fk:sub(1, 4)), tonumber(fk:sub(5, 6)), tonumber(fk:sub(7, 8)))
				f.draft.first = EVC.DateKey(EVC.CivilFromDays(z + ((v - EVC.WeekdayOfDays(z)) % 7)))
			end
		end
	end)
	pick("hourBtn", 16, -96, 80, "Start (server time)", function()
		local e = {}
		for h = 1, 12 do e[#e + 1] = { text = tostring(h), value = h } end
		return e
	end, function(v)
		local pm = (f.draft.hr or 20) >= 12
		f.draft.hr = (v % 12) + (pm and 12 or 0)
	end)
	pick("minBtn", 102, -96, 70, "", function()
		local e = {}
		for _, m in ipairs({ 0, 15, 30, 45 }) do e[#e + 1] = { text = string.format(":%02d", m), value = m } end
		return e
	end, function(v) f.draft.mi = v end)
	f.ampm = FilterButton(form, "PM", 50, 24)
	f.ampm:SetPoint("TOPLEFT", 178, -112)
	f.ampm:SetScript("OnClick", function()
		f.draft.hr = ((f.draft.hr or 20) + 12) % 24
		EVC.Refresh()
	end)
	f.serverNow = Text(form, "GameFontHighlightSmall", DIM[1], DIM[2], DIM[3])
	f.serverNow:SetPoint("TOPLEFT", 238, -118)
	pick("lenBtn", 16, -146, 180, "Length", function()
		local tpl = EVC.Template(f.draft.tpl)
		return LenEntries(f.draft.len, true, tpl and tpl.len)
	end, function(v) f.draft.len = v or nil end)
	pick("weeksBtn", 230, -146, 150, "Show ahead", function()
		local e = {}
		for w = 2, 8 do e[#e + 1] = { text = w .. " weeks", value = w, checked = f.draft.weeks == w } end
		return e
	end, function(v) f.draft.weeks = v end)
	-- weekly only: the first night (no nights before it on any screen)
	pick("startBtn", 390, -146, 150, "Starts", function()
		local e, d = {}, f.draft
		local today = EVC.RealmDate(EVC.Now()).days
		local cur = d.first and EVC.DaysFromCivil(tonumber(d.first:sub(1, 4)), tonumber(d.first:sub(5, 6)), tonumber(d.first:sub(7, 8)))
		local z0 = today - 84
		if cur and cur < z0 then z0 = cur end
		z0 = z0 + (((d.wd or 1) - EVC.WeekdayOfDays(z0)) % 7)
		local seen = false
		for z = z0, today + 84, 7 do
			local dk = EVC.DateKey(EVC.CivilFromDays(z))
			if dk == d.first then seen = true end
			e[#e + 1] = { text = DateText(dk) .. (z == today and "  (today)" or ""), value = dk, checked = d.first == dk }
		end
		if d.first and not seen then table.insert(e, 1, { text = DateText(d.first), value = d.first, checked = true }) end
		return e
	end, function(v) f.draft.first = v; f.draft.firstGuess = nil end)
	f.slotLabelTxt = Label(form, "Role slots", 16, -196)
	f.slotMode = FilterButton(form, "", 300, 22)
	f.slotMode:SetPoint("TOPLEFT", 90, -192)
	f.slotMode:SetScript("OnClick", function()
		if f.draft.t then f.draft.t = nil
		else
			local tpl = EVC.Template(f.draft.tpl)
			f.draft.t = EVC.Copy(tpl and tpl.t or { T = 2, H = 2, D = 6 })
		end
		EVC.Refresh()
	end)
	f.steps = SlotSteppers(form, 16, -222, function() return f.draft.t end, function(t) f.draft.t = t; EVC.Refresh() end)
	-- leader: picked from the guild list (no typos); staff ranks first
	pick("leaderBtn", 16, -256, 220, "Leader (optional)", function()
		local e = { { text = "None", value = false, checked = not f.draft.leader } }
		local staff, rest = {}, {}
		for _, x in pairs(EVC.Roster() or {}) do
			if type(x) == "table" and x.name then
				local item = { text = EVC.ClassText(x.class, EVC.Display(x.name)) .. (x.rankName and ("  |cff999999" .. x.rankName .. "|r") or ""),
					value = x.name, checked = f.draft.leader and EVC.Key(f.draft.leader) == EVC.Key(x.name), sort = x.name:lower() }
				if EVC.CanRunNights(x.name) then staff[#staff + 1] = item else rest[#rest + 1] = item end
			end
		end
		table.sort(staff, function(a, b) return a.sort < b.sort end)
		table.sort(rest, function(a, b) return a.sort < b.sort end)
		for _, it in ipairs(staff) do e[#e + 1] = it end
		for _, it in ipairs(rest) do e[#e + 1] = it end
		return e
	end, function(v) f.draft.leader = v or false end)
	f.leaderNote = Text(form, "GameFontHighlightSmall", DIM[1], DIM[2], DIM[3])
	f.leaderNote:SetPoint("LEFT", f.leaderBtn, "RIGHT", 10, 0)
	pick("zoneBtn", 260, -256, 170, "Zone", function()
		local dungeon = KindOf(f.draft) == "dungeon"
		local e = { { text = dungeon and "Any / decide later" or "None", value = false, checked = not f.draft.zone } }
		for _, z in ipairs(dungeon and EVC.DUNGEONS or EVC.ZoneList()) do e[#e + 1] = { text = z, value = z, checked = f.draft.zone == z } end
		return e
	end, function(v) f.draft.zone = v or nil end)
	f.active = FilterButton(form, "", 300, 24)
	f.active:SetPoint("TOPLEFT", 16, -310)
	f.active:SetScript("OnClick", function() f.draft.on = not (f.draft.on ~= false); EVC.Refresh() end)
	-- a custom name (any type since v0.7.0): shown instead of the preset name everywhere, the game calendar too
	f.titleBox = HintBox(form, 320, EVC.TITLE_MAX, "Custom name (optional)")
	f.titleBox:SetPoint("TOPLEFT", 22, -94)
	f.titleBox:SetScript("OnEnter", function(self)
		GameTooltip:SetOwner(self, "ANCHOR_TOP")
		GameTooltip:AddLine("Custom name", GOLD[1], GOLD[2], GOLD[3])
		GameTooltip:AddLine("Shown instead of the preset name everywhere, e.g. \"Deadmines Speed Run\". On the game calendar it gets the preset's code on the end (\"Deadmines Speed Run (DUN)\") so every version of EverCalendar keeps finding it.", 1, 1, 1, true)
		GameTooltip:AddLine("Rename events here or in Edit Event, not in the game calendar. Only whoever posted an event can rename it there.", 1, 0.82, 0, true)
		GameTooltip:Show()
	end)
	f.titleBox:SetScript("OnLeave", function() GameTooltip:Hide() end)
	f.notesLabel = Label(form, "Notes (optional - shown on every night of this event)", 16, -342)
	f.notes = EVC.NotesBox(form, W - 40 - 424 - 32, 66)
	f.notes:SetPoint("TOPLEFT", 16, -358)
	f.preview = Text(form, "GameFontHighlightSmall", 0.85, 0.85, 0.85)
	f.preview:SetPoint("TOPLEFT", 16, -432)
	f.preview:SetWidth(W - 40 - 424 - 32)
	f.preview:SetJustifyH("LEFT")
	-- The custom name box sits under the first row, so the rows under it move down (up = start + length
	-- rows, low = everything from role slots down). Social without role slots has an empty slot area, so
	-- only the upper rows need to move there.
	local UPPER = { { "hourBtnLabel", 16, -96 }, { "hourBtn", 16, -112 }, { "minBtnLabel", 102, -96 }, { "minBtn", 102, -112 },
		{ "ampm", 178, -112 }, { "serverNow", 238, -118 }, { "lenBtnLabel", 16, -146 }, { "lenBtn", 16, -162 },
		{ "weeksBtnLabel", 230, -146 }, { "weeksBtn", 230, -162 }, { "startBtnLabel", 390, -146 }, { "startBtn", 390, -162 } }
	local LOWER = { { "slotLabelTxt", 16, -196 }, { "slotMode", 90, -192 }, { "leaderBtnLabel", 16, -256 }, { "leaderBtn", 16, -272 },
		{ "zoneBtnLabel", 260, -256 }, { "zoneBtn", 260, -272 }, { "active", 16, -310 } }
	local BOTTOM = { { "notesLabel", 16, -342 }, { "notes", 16, -358 }, { "preview", 16, -432 } }
	function f.PlaceRows(up, low, bottom)
		local key = up .. ":" .. low .. ":" .. bottom
		if f.placed == key then return end
		f.placed = key
		for _, it in ipairs(BOTTOM) do local w = f[it[1]] if w then w:ClearAllPoints(); w:SetPoint("TOPLEFT", it[2], it[3] - bottom) end end
		for _, it in ipairs(UPPER) do local w = f[it[1]] if w then w:ClearAllPoints(); w:SetPoint("TOPLEFT", it[2], it[3] - up) end end
		for _, it in ipairs(LOWER) do local w = f[it[1]] if w then w:ClearAllPoints(); w:SetPoint("TOPLEFT", it[2], it[3] - low) end end
		for i, R in ipairs(EVC.ROLES) do local ic = f.steps[R].icon ic:ClearAllPoints(); ic:SetPoint("TOPLEFT", 16 + (i - 1) * 120, -222 - low) end
	end
	f.save = ActionButton(form, "Save", 100, 24)
	f.save:SetPoint("BOTTOMLEFT", 16, 16)
	f.save:SetScript("OnClick", function()
		local d = f.draft
		if not EVC.Template(d.tpl) then EVC.Print("pick an event.") return end
		local lead = (type(d.leader) == "string" and d.leader ~= "") and d.leader or false
		local fields = { tpl = d.tpl, wd = d.wd, hr = d.hr, mi = d.mi, len = d.len or false, weeks = d.weeks or 4, date = d.date or false,
			t = d.t and EVC.Copy(d.t) or false, on = d.on ~= false, leader = lead, del = false, zone = d.zone or false,
			note = EVC.CleanNote(f.notes:GetValue()), first = (not d.date and d.first) or false }
		fields.title = EVC.StripCode(EVC.CleanTitle(f.titleBox:GetText(), EVC.TitleMax(EVC.Template(d.tpl))), EVC.Template(d.tpl).code) or false
		-- date / time / weekday changed on an event that's on the game calendar: those game events no longer
		-- match (Thilyl's Dec 9 edit, 2026-12-06). After a second click, take them off the game calendar on
		-- this click (signups made there stay in EverCalendar) so they can be posted again. Nights moved
		-- with Edit Event keep their own time and aren't affected.
		local old = d.id and EVC.Get(d.id)
		-- the name changed (v0.7.0): posted nights get the new title on the game calendar where this
		-- client can edit them (in the same change as a move, or a rename below)
		local saveTpl = EVC.Template(d.tpl)
		local titleChanged = old and (EVC.CleanTitle(old.title) or nil) ~= (fields.title or nil)
		local function NewGameTitle(ev)
			if not titleChanged or ev.titleCustom then return nil end
			return EVC.GameTitle({ name = saveTpl.name, code = saveTpl.code, title = fields.title or nil })
		end
		local renamed = {}
		if old and EVC.GameInfo and EVC.GameDelete and (old.hr ~= d.hr or (old.mi or 0) ~= (d.mi or 0) or old.wd ~= d.wd or (old.date or false) ~= (d.date or false)) then
			local posted = {}
			for _, ev in ipairs(EVC.Events(EVC.Now(), EVC.Now() + 62 * 86400)) do
				if ev.ruleId == d.id and not ev.moved and not ev.cancelled and EVC.GameInfo(ev) then posted[#posted + 1] = ev end
			end
			if #posted > 0 then
				-- v0.5.2: a time change on the same day (or a one-time event's new date) can move the open game
				-- event in place for its creator, and everyone signed up there stays. The rest: only some players
				-- can remove a game event (its creator, the Guild Master...): ask the game
				local movable = old.wd == d.wd and (((old.date or false) == (d.date or false)) or (type(d.date) == "string" and type(old.date) == "string"))
				local mine, theirs, moves = {}, {}, {}
				for _, ev in ipairs(posted) do
					local ns
					if movable then
						local dk = type(d.date) == "string" and d.date or ev.dateKey
						ns = EVC.RealmEpoch(tonumber(dk:sub(1, 4)), tonumber(dk:sub(5, 6)), tonumber(dk:sub(7, 8)), d.hr or 20, d.mi or 0)
					end
					if ns and EVC.GameCanMove and EVC.GameCanMove(ev) then
						moves[#moves + 1] = { ev = ev, start = ns }
					else
						local canRemove, creator = EVC.GameEditInfo(ev)
						if canRemove == false then theirs[#theirs + 1] = { ev = ev, by = creator } else mine[#mine + 1] = ev end
					end
				end
				if (#mine > 0 or #theirs > 0) and not (f.moveArmed and f.moveArmed > GetTime()) then
					f.moveArmed = GetTime() + 10
					local n = #mine + #theirs
					EVC.Print(string.format("|cffffd200%s on the game calendar at the old time.|r Click Save again to save anyway.",
						n == 1 and "This event is" or (n .. " nights of this event are")))
					if #mine > 0 then EVC.Print("  Saving takes " .. (#mine == 1 and "it" or #mine .. " of them") .. " off the game calendar (anyone who signed up there stays in EverCalendar); post again with Post to Calendar.") end
					for _, x in ipairs(theirs) do
						EVC.Print("  " .. EVC.EvName(x.ev) .. " " .. EVC.FmtDay(x.ev.start) .. " was put on the game calendar by " .. (x.by and EVC.Short(x.by) or "someone else") .. ", and your rank can't remove it there. Ask them (or the Guild Master), then post it again.")
					end
					return
				end
				f.moveArmed = nil
				for _, x in ipairs(moves) do
					local nt = NewGameTitle(x.ev)
					if nt then renamed[x.ev.id] = true end
					if not EVC.GameMove(x.ev, x.start, nt) then EVC.GameFollowMove(x.ev, x.start, nt) end
				end
				for _, ev in ipairs(mine) do EVC.GameDelete(ev) end
				for _, x in ipairs(theirs) do
					local kept = EVC.GameKeepSignups(x.ev)
					EVC.Print(EVC.EvName(x.ev) .. " " .. EVC.FmtDay(x.ev.start) .. ": ask " .. (x.by and EVC.Short(x.by) or "whoever posted it") .. " (or the Guild Master) to remove the old game calendar event, then post it again." .. (kept > 0 and string.format(" %d game calendar signup%s kept in EverCalendar.", kept, kept == 1 and "" or "s") or ""))
				end
			end
		end
		local r = EVC.Write("rule", d.id, fields)
		-- one-time event: the name set here wins over one set earlier from Edit Event
		if r and type(r.date) == "string" then
			local oid = "ev:" .. r.id .. ":" .. r.date
			local ov = EVC.Get(oid)
			if ov and type(ov.title) == "string" and (EVC.CleanTitle(ov.title) or nil) ~= (EVC.CleanTitle(r.title) or nil) then EVC.Write("ev", oid, { title = false }) end
		end
		-- renamed: give posted nights the new title on the game calendar. Only the night the game has open
		-- can be changed on this click (and only by whoever posted it); the rest keep their old title there
		-- (still linked by the code) until Update Roster on their own page renames them.
		if r and titleChanged and EVC.GameRename and EVC.GameAvailable() then
			local later = 0
			for _, ev in ipairs(EVC.Events(EVC.Now(), EVC.Now() + 62 * 86400)) do
				if ev.ruleId == r.id and not ev.cancelled and not ev.titleCustom and not renamed[ev.id] then
					local g = EVC.GameFind(ev)
					local want = EVC.GameTitle(ev)
					if g and g.title ~= want then
						if not (EVC.GameCanMove(ev) and EVC.GameRename(ev, want)) then later = later + 1 end
					end
				end
			end
			if later > 0 then
				EVC.Print(string.format("%s on the game calendar keep%s the old name there for now (still linked). %s",
					later == 1 and "1 night" or (later .. " nights"), later == 1 and "s" or "",
					fields.title and ("Whoever posted " .. (later == 1 and "it" or "them") .. " can rename " .. (later == 1 and "it" or "each") .. " with Update Roster on the event page.")
						or "Whoever posted them can rename them in the game calendar (keep the code in brackets on the end)."))
			end
		end
		if r then f.sel = r; f.draft = nil end
	end)
	f.del = ActionButton(form, "Delete", 140, 24)
	f.del:SetPoint("LEFT", f.save, "RIGHT", 8, 0)
	f.del:SetScript("OnClick", function(self)
		if not self.armed then
			self.armed = true
			self:SetText("Click to Confirm")
			C_Timer.After(3, function() self.armed = nil; self:SetText("Delete") end)
			return
		end
		self.armed = nil
		EVC.Write("rule", f.draft.id, { del = true })
		f.sel, f.draft = nil, nil
	end)
	Tip(f.del, function(tt)
		local once = f.draft and f.draft.date
		tt:AddLine(once and "Delete this one-time event" or "Delete this weekly event")
		if once then
			tt:AddLine("Removes the event and its signups.", 1, 1, 1, true)
		else
			tt:AddLine("Removes every night this event created, including past nights and their signups.", 1, 1, 1, true)
			tt:AddLine("To stop it but keep its history, use End Event.", 1, 0.82, 0, true)
		end
	end)
	-- End Event: stop a weekly event after today but keep its past nights (moving on to the next raid)
	f.endBtn = ActionButton(form, "End Event", 140, 24)
	f.endBtn:SetPoint("LEFT", f.del, "RIGHT", 8, 0)
	f.endBtn:SetScript("OnClick", function(self)
		local d = f.draft
		if not d or d.date then return end
		if type(d.last) == "string" or d.on == false then
			local r = EVC.Write("rule", d.id, { last = false, on = true })
			if r then f.sel = r; f.draft = nil end
			return
		end
		if not self.armed then
			self.armed = true
			self:SetText("Click to Confirm")
			C_Timer.After(3, function() self.armed = nil; EVC.Refresh() end)
			return
		end
		self.armed = nil
		local today = EVC.RealmDate(EVC.Now())
		local r = EVC.Write("rule", d.id, { last = EVC.DateKey(EVC.CivilFromDays(today.days)) })
		if r then f.sel = r; f.draft = nil end
	end)
	Tip(f.endBtn, function(tt)
		if f.draft and (type(f.draft.last) == "string" or f.draft.on == false) then
			tt:AddLine("Resume Event")
			tt:AddLine("Brings this weekly event back: its nights after the end date come back on the calendar.", 1, 1, 1, true)
		else
			tt:AddLine("End Event")
			tt:AddLine("Stops this weekly event after today, for when the guild moves on to another raid. Nights already played stay on the calendar with their signups.", 1, 1, 1, true)
			tt:AddLine("For a night or two off (holidays), cancel those nights on the event's page instead. An ended event is removed for good 6 months after its last night; Resume undoes it until then.", 1, 0.82, 0, true)
		end
	end)
end

local function RefreshRules(f)
	local list = EVC.Rules()
	local officer = EVC.CanRunNights() -- officers and Raid Leaders schedule events
	if f.sel and not f.sel.isNew and not EVC.Get(f.sel.id) then f.sel = nil end
	if not f.sel then f.sel = list[1] end
	f.rows:Sync(#list)
	for i, row in ipairs(f.rows) do
		local rule = list[i + f.rows.offset]
		if rule then
			local a, b = RuleText(rule)
			row.t1:SetText(a)
			row.t2:SetText(b)
			local past = rule.date and rule.date < EVC.DateKey(EVC.CivilFromDays(EVC.RealmDate(EVC.Now()).days))
			local ended = not rule.date and type(rule.last) == "string" and rule.last
			-- weekly events can't be paused any more: an old paused one counts as ended; a hidden one-time event is a draft
			row.tag:SetText(ended and ("Ended " .. EVC.MONTH[tonumber(ended:sub(5, 6))] .. " " .. tonumber(ended:sub(7, 8)))
				or (rule.on == false and not rule.date) and "Ended" or (rule.on == false and not past) and "Draft"
				or past and "Past" or rule.date and "One Time" or "Weekly")
			-- kind (Weekly / One Time) in soft gold, states (Draft / Ended / Past) in orange
			local kindTag = row.tag:GetText() == "Weekly" or row.tag:GetText() == "One Time"
			if kindTag then row.tag:SetTextColor(GOLD[1], GOLD[2], GOLD[3], 0.8) else row.tag:SetTextColor(1, 0.6, 0.2) end
			row:SetSelected(f.sel and f.sel.id == rule.id)
			row:SetScript("OnClick", function() f.sel = rule; f.draft = nil; EVC.Refresh() end)
			row:Show()
		else
			row:Hide()
		end
	end
	f.new:SetShown(officer)
	f.newOnce:SetShown(officer)
	if not f.sel then
		f.form:Hide()
		return
	end
	f.form:Show()
	if not f.draft or f.draft.id ~= f.sel.id then
		f.draft = EVC.Copy(f.sel)
		if f.draft.len == false then f.draft.len = nil end
		if f.draft.date == false then f.draft.date = nil end
		if f.draft.t == false then f.draft.t = nil end
		if f.draft.zone == false then f.draft.zone = nil end
		if f.draft.first == false then f.draft.first = nil end
		if not f.draft.date and not f.draft.first then
			-- saved before start dates existed: show the estimated one (from when it was created)
			f.draft.first = EVC.RuleStartKey(f.sel) or EVC.NextNightKey(f.draft.wd, f.draft.hr, f.draft.mi)
			f.draft.firstGuess = true
		end
		f.notes:SetValue(type(f.sel.note) == "string" and f.sel.note or "")
		f.titleBox:SetText(type(f.sel.title) == "string" and f.sel.title or ""); f.titleBox:ClearFocus(); f.titleBox.Hint()
	end
	local d = f.draft
	local tpl = EVC.Template(d.tpl)
	local once = d.date ~= nil
	f.fTitle:SetText((d.isNew and "New " or "") .. (once and "One-Time Event" or "Weekly Event"))
	local roles = tpl and EVC.UsesRoles(tpl)
	local zoned = tpl and EVC.UsesZone(tpl)
	f.dayBtnLabel:SetText(once and "Date" or "Day")
	f.weeksBtn:SetShown(not once)
	f.weeksBtnLabel:SetShown(not once)
	f.startBtn:SetShown(not once)
	f.startBtnLabel:SetShown(not once)
	if d.first then f.startBtn.text:SetText(DateText(d.first)) end
	local kind = f.KindOf(d)
	f.kindBtn.text:SetText("|T" .. EVC.TYPE_ICON[kind] .. ":14:14|t " .. EVC.TYPE_NAME[kind])
	f.tplBtn.text:SetText(tpl and tpl.name or "Pick an event")
	f.zoneBtnLabel:SetText(kind == "dungeon" and "Dungeon" or "Zone")
	f.dayBtn.text:SetText(once and DateText(d.date) or EVC.WDAY_LONG[d.wd or 1])
	local hr = d.hr or 20
	f.hourBtn.text:SetText(tostring((hr % 12 == 0) and 12 or hr % 12))
	f.minBtn.text:SetText(string.format(":%02d", d.mi or 0))
	f.ampm.text:SetText(hr >= 12 and "PM" or "AM")
	-- the start in your own time, so nobody types their local time as server time (Seth, 2026-12-06)
	local rn = EVC.RealmDate(EVC.Now())
	local ry, rm, rd = rn.year, rn.month, rn.day
	if once and type(d.date) == "string" then ry, rm, rd = tonumber(d.date:sub(1, 4)), tonumber(d.date:sub(5, 6)), tonumber(d.date:sub(7, 8)) end
	local lt = date("*t", EVC.RealmEpoch(ry, rm, rd, hr, d.mi or 0))
	f.serverNow:SetText(string.format("|cffffffff= %s your time|r   (server now %s)", EVC.Clock(lt.hour, lt.min), EVC.Clock(rn.hour, rn.min)))
	f.lenBtn.text:SetText(d.len and EVC.Dur(d.len) or ("Preset default (" .. EVC.Dur(tpl and tpl.len or 180) .. ")"))
	f.weeksBtn.text:SetText((d.weeks or 4) .. " weeks")
	f.slotMode.text:SetText(d.t and "Custom slots - click to use the preset's" or "Preset slots - click to customize")
	f.slotMode:SetActive(d.t ~= nil)
	f.slotMode:SetShown(roles)
	f.slotLabelTxt:SetShown(roles)
	for _, R in ipairs(EVC.ROLES) do
		local st = f.steps[R]
		st.val:SetShown(roles); st.minus:SetShown(roles); st.plus:SetShown(roles); st.icon:SetShown(roles)
	end
	f.steps:Update(d.t or (tpl and tpl.t) or { T = 0, H = 0, D = 0 }, officer and d.t ~= nil)
	f.leaderNote:SetText("can run these nights")
	f.leaderNote:SetShown(not zoned)
	f.zoneBtn:SetShown(zoned); f.zoneBtnLabel:SetShown(zoned)
	-- every type has the custom name row (v0.7.0); social without roles has an empty slot area,
	-- so only the upper rows move down there
	f.titleBox:SetShown(true)
	f.titleBox.SetLimit(EVC.TitleMax(tpl))
	local low = roles and 32 or 0
	f.PlaceRows(32, low, once and low or low - 34)
	f.titleBox:SetEnabled(officer)
	f.zoneBtn.text:SetText(d.zone or (kind == "dungeon" and "Any / decide later" or "None"))
	-- one-time events only: draft (hidden) or visible. Weekly events use Cancel (one night) or End Event.
	f.active:SetShown(once)
	f.active.text:SetText(d.on ~= false and "Visible  -  click to make it a draft" or "Draft (hidden)  -  click to show")
	f.leaderBtn.text:SetText((type(d.leader) == "string" and d.leader ~= "") and EVC.Display(d.leader) or "None")
	f.active:SetActive(d.on ~= false)
	-- preview: when the next night is, in your local time
	local preview = ""
	if tpl then
		local now = EVC.Now()
		local first = EVC.RealmDate(now)
		local start
		if once then
			start = EVC.RealmEpoch(tonumber(d.date:sub(1, 4)), tonumber(d.date:sub(5, 6)), tonumber(d.date:sub(7, 8)), hr, d.mi or 0)
		else
			local fz = d.first and EVC.DaysFromCivil(tonumber(d.first:sub(1, 4)), tonumber(d.first:sub(5, 6)), tonumber(d.first:sub(7, 8)))
			local nk = EVC.NextNightKey(d.wd, hr, d.mi, d.len or tpl.len, fz)
			start = EVC.RealmEpoch(tonumber(nk:sub(1, 4)), tonumber(nk:sub(5, 6)), tonumber(nk:sub(7, 8)), hr, d.mi or 0)
		end
		local other = EVC.OtherClock(start)
		preview = (once and "When: " or "Next: ") .. EVC.FmtDayLong(start) .. " at " .. EVC.FmtTime(start) .. " " .. EVC.TimeLabel() ..
			(other and (" (" .. other .. ")") or "") .. "."
		if once and start < now then preview = preview .. "  |cffff9933That's in the past.|r" end
		if not once and d.firstGuess and officer and not d.isNew then preview = preview .. "\n|cffff9933Start date estimated from when this event was created - Save to keep it.|r" end
	end
	local ended = not once and ((type(d.last) == "string" and d.last) or (d.on == false and "paused"))
	if ended == "paused" then
		preview = "|cffff9933Ended|r (it was paused before): no new nights. Past nights stay on the calendar. Resume brings it back."
	elseif ended then
		preview = string.format("|cffff9933Ended:|r no nights after %s %s. Past nights stay on the calendar.", EVC.MONTH[tonumber(ended:sub(5, 6))], tonumber(ended:sub(7, 8)))
	end
	if once and d.on == false then
		preview = preview .. "\n|cffff9933Draft:|r hidden from everyone until you click Show. Once it has started or is on the game calendar, it stays visible."
	end
	f.preview:SetText(preview .. (officer and "" or "\n|cffff9933Only officers and Raid Leaders can change the schedule.|r"))
	for _, k in ipairs({ "kindBtn", "tplBtn", "dayBtn", "hourBtn", "minBtn", "ampm", "lenBtn", "weeksBtn", "startBtn", "slotMode", "active", "zoneBtn", "leaderBtn" }) do f[k]:SetEnabledLook(officer) end
	f.notes:SetEnabled(officer)
	f.save:SetShown(officer)
	f.del:SetShown(officer and not d.isNew)
	f.endBtn:SetShown(officer and not d.isNew and not once)
	if not f.endBtn.armed then f.endBtn:SetText(ended and "Resume Event" or "End Event") end
end

-- ----- officer ranks -----
local function GuildRanks()
	if EVC.demo then return { [0] = "Guild Master", [1] = "Officer", [2] = "Raid Leader", [3] = "Raider", [4] = "Member" }, 5 end
	local list, n = {}, 0
	if GuildControlGetNumRanks then
		local ok, c = pcall(GuildControlGetNumRanks)
		if ok and type(c) == "number" then
			n = c
			for i = 1, c do
				local okN, name = pcall(GuildControlGetRankName, i)
				list[i - 1] = okN and name or ("Rank " .. i)
			end
		end
	end
	return list, n
end

-- a check box: the game's template if it exists, else a drawn one
local function CheckBox(parent)
	local ok, c = pcall(CreateFrame, "CheckButton", nil, parent, "UICheckButtonTemplate")
	if ok and c then
		c:SetSize(26, 26)
		return c
	end
	c = CreateFrame("CheckButton", nil, parent)
	c:SetSize(26, 26)
	c:SetNormalTexture("Interface\\Buttons\\UI-CheckBox-Up")
	c:SetPushedTexture("Interface\\Buttons\\UI-CheckBox-Down")
	c:SetHighlightTexture("Interface\\Buttons\\UI-CheckBox-Highlight", "ADD")
	c:SetCheckedTexture("Interface\\Buttons\\UI-CheckBox-Check")
	c:SetDisabledCheckedTexture("Interface\\Buttons\\UI-CheckBox-Check-Disabled")
	return c
end

-- a round radio button (one choice per row)
local function RadioButton(parent)
	local ok, c = pcall(CreateFrame, "CheckButton", nil, parent, "UIRadioButtonTemplate")
	if ok and c then
		c:SetSize(20, 20)
		return c
	end
	c = CreateFrame("CheckButton", nil, parent)
	c:SetSize(20, 20)
	local function tex(setter, l, r)
		c[setter](c, "Interface\\Buttons\\UI-RadioButton")
		local t = c["Get" .. setter:sub(4)](c)
		if t then t:SetTexCoord(l, r, 0, 1) end
	end
	tex("SetNormalTexture", 0, 0.25)
	tex("SetCheckedTexture", 0.25, 0.5)
	tex("SetHighlightTexture", 0.5, 0.75)
	tex("SetDisabledCheckedTexture", 0.25, 0.5)
	return c
end

-- one row per guild rank, one choice per row: what that rank can do in EverCalendar
local ACCESS = { { "none", "Signups Only", 300 }, { "rl", "Raid Leader", 450 }, { "off", "Officer", 600 } }

local function BuildRanks(f)
	f.info = Text(f, "GameFontHighlight", 0.85, 0.85, 0.85)
	f.info:SetPoint("TOPLEFT", 8, -40)
	f.info:SetWidth(W - 60)
	f.info:SetJustifyH("LEFT")
	local h = Text(f, "GameFontNormal", GOLD[1], GOLD[2], GOLD[3])
	h:SetPoint("TOPLEFT", 8, -136)
	h:SetText("Your guild's ranks")
	for _, a in ipairs(ACCESS) do
		local t = Text(f, "GameFontNormal", GOLD[1], GOLD[2], GOLD[3])
		t:SetPoint("TOP", f, "TOPLEFT", a[3], -136)
		t:SetText(a[2])
	end
	f.rows = {}
	for i = 1, 10 do
		local y = -162 - (i - 1) * 30
		local row = { boxes = {} }
		row.name = Text(f, "GameFontHighlight")
		row.name:SetPoint("TOPLEFT", 8, y - 5)
		local line = f:CreateTexture(nil, "BACKGROUND")
		line:SetColorTexture(1, 1, 1, 0.05)
		line:SetPoint("TOPLEFT", 4, y + 2); line:SetSize(660, 28)
		row.line = line
		for _, a in ipairs(ACCESS) do
			local c = RadioButton(f)
			c:SetPoint("TOP", f, "TOPLEFT", a[3], y - 3)
			row.boxes[a[1]] = c
		end
		f.rows[i] = row
	end
end

local function RefreshRanks(f)
	local names, n = GuildRanks()
	local gm = EVC.IsGM()
	local off, rl = EVC.OfficerRanks(), EVC.RaidLeaderRanks()
	f.info:SetText("Pick what each of your guild's ranks can do in EverCalendar:\n" ..
		"|cffe8b04bSignups Only|r - sign themselves up for events.\n" ..
		"|cffe8b04bRaid Leader|r - also schedule events and run them: role slots, moving players, invites, length, cancelling.\n" ..
		"|cffe8b04bOfficer|r - everything, including the event presets." ..
		(gm and "" or "\n|cffff9933Only the Guild Master can change this.|r"))
	for i, row in ipairs(f.rows) do
		local idx = i - 1
		local show = i <= n
		row.name:SetShown(show); row.line:SetShown(show)
		local level = (idx == 0 or off[idx]) and "off" or rl[idx] and "rl" or "none"
		for key, c in pairs(row.boxes) do
			c:SetShown(show)
			c:SetChecked(level == key)
			local can = show and gm and idx ~= 0
			if can then c:Enable() else c:Disable() end
			c:SetScript("OnClick", function()
				local o, r = EVC.Copy(EVC.OfficerRanks()), EVC.Copy(EVC.RaidLeaderRanks())
				o[idx] = (key == "off") and true or nil
				r[idx] = (key == "rl") and true or nil
				o[0] = true
				EVC.Write("set", "set", { ranks = o, rl = r })
				EVC.Refresh()
			end)
		end
		if show then row.name:SetText((names[idx] or ("Rank " .. i)) .. (idx == 0 and "  |cff999999(always Officer)|r" or "")) end
	end
end

-- ----- edit log -----
local function BuildLog(f)
	f.lines = {}
	for i = 1, 22 do
		local t = Text(f, "GameFontHighlightSmall", 0.85, 0.85, 0.85)
		t:SetPoint("TOPLEFT", 8, -40 - (i - 1) * 20)
		t:SetWidth(W - 60)
		t:SetJustifyH("LEFT")
		t:SetWordWrap(false)
		f.lines[i] = t
	end
	f.offset = 0
	f.bar = ScrollBar(f, -4, -40, 22 * 20, function(o) f.offset = o; EVC.Refresh() end)
	f:EnableMouseWheel(true)
	f:SetScript("OnMouseWheel", function(self, delta)
		self.offset = math.max(0, math.min((self.n or 0) - 22, self.offset - delta * 3))
		EVC.Refresh()
	end)
end

local function RefreshLog(f)
	local s = EVC.Store()
	local log = s and s.log or {}
	f.n = #log
	if f.offset > math.max(0, #log - 22) then f.offset = math.max(0, #log - 22) end
	f.bar:Update(f.offset, #log, 22)
	for i, t in ipairs(f.lines) do
		local e = log[i + f.offset]
		if e then
			local m = EVC.Member(e.by)
			t:SetText(string.format("|cff999999%s %s|r   %s  %s", EVC.FmtDay(e.t), EVC.FmtTime(e.t),
				EVC.ClassText(m and m.class, EVC.Short(e.by)), e.what))
		elseif i == 1 then
			t:SetText("|cff999999No changes yet.|r")
		else
			t:SetText("")
		end
	end
end

local SUB_BUILD = { presets = BuildPresets, rules = BuildRules, ranks = BuildRanks, log = BuildLog }
local SUB_REFRESH = { presets = RefreshPresets, rules = RefreshRules, ranks = RefreshRanks, log = RefreshLog }

local function BuildOfficer(p)
	p.subBtns, p.subs = {}, {}
	local x = 0
	for _, d in ipairs(SUBS) do
		local b = FilterButton(p, d[2], 130, 24)
		HeadPoint(b, x, 0)
		b:SetScript("OnClick", function() EVC.officerSub = d[1]; EVC.Refresh() end)
		p.subBtns[d[1]] = b
		x = x + 138
		local f = CreateFrame("Frame", nil, p)
		f:SetAllPoints()
		SUB_BUILD[d[1]](f)
		f:Hide()
		p.subs[d[1]] = f
	end
	p.empty = Text(p, "GameFontHighlight", DIM[1], DIM[2], DIM[3])
	p.empty:SetPoint("CENTER")
end

local function RefreshOfficer(p)
	local has = EVC.Store() ~= nil
	p.empty:SetShown(not has)
	if not has then p.empty:SetText("Join a guild to use EverCalendar.\n\nType |cffe8b04b/evc demo|r to try it with a made-up guild.") end
	for key, f in pairs(p.subs) do
		local on = has and key == EVC.officerSub
		f:SetShown(on)
		p.subBtns[key]:SetActive(key == EVC.officerSub)
		p.subBtns[key]:SetShown(has)
	end
	if has then SUB_REFRESH[EVC.officerSub](p.subs[EVC.officerSub]) end
end

-- ===================================================================================
-- main frame
-- ===================================================================================
local TAB_ORDER = { { "upcoming", "Upcoming" }, { "calendar", "Calendar" }, { "officer", "Officer" } }
local BUILD = { upcoming = BuildUpcoming, calendar = BuildCalendar, detail = BuildDetail, officer = BuildOfficer }
local REFRESH = { upcoming = RefreshUpcoming, calendar = RefreshCalendar, detail = RefreshDetail, officer = RefreshOfficer }

-- ----- Settings page (gear button next to the clock): your own options, most of them were slash commands -----
-- Kept in BUILD / REFRESH / EVC fields, not new file-level locals: UI.lua is near Lua's 200-locals limit.
-- Every change is live except the window look, which needs a reload.
function EVC.SetSetting(key, v)
	local db = EVC.db
	if key == "chat" then db.chatNotices = (v == "on")
	elseif key == "clock" then db.clock24 = (v == "24") or nil
	elseif key == "scale" then
		db.scale = tonumber(v)
		if main then main:SetScale(db.scale or 1) end
	elseif key == "pos" then
		db.point = nil
		if main then main:ClearAllPoints(); main:SetPoint("CENTER") end
	elseif key == "minimap" then
		if (v == "hide") ~= (db.minimap.hide and true or false) and EVC.ToggleMinimap then EVC.ToggleMinimap() end
	elseif key == "skin" then db.skin = v
	elseif key == "anim" then
		db.decorStill = (v == "off") or nil
		if EVC.DecorMotion then EVC.DecorMotion() end
	end
	pcall(EVC.ApplyLayout)
	EVC.Refresh()
end

BUILD.settings = function(p)
	p.rows = {}
	local CW = math.floor((W - 40 - 12) / 2)
	local function card(x, title)
		local c = Card(p)
		c:SetPoint("TOPLEFT", x, -6)
		c:SetSize(CW, 100)
		local t = Text(c, "GameFontNormal", GOLD[1], GOLD[2], GOLD[3])
		t:SetPoint("TOPLEFT", 14, -10)
		t:SetText(title)
		RibbonTitle(c, nil, t)
		c.y = -46
		return c
	end
	-- one setting: a label, a row of choice buttons, an optional note under them
	local function row(c, key, label, choices, bw, note)
		local l = Text(c, "GameFontHighlight")
		l:SetPoint("TOPLEFT", 16, c.y - 5)
		l:SetWidth(166); l:SetJustifyH("LEFT")
		l:SetText(label)
		local r = { label = l, btns = {} }
		for i, ch in ipairs(choices) do
			local b = FilterButton(c, ch[2], bw, 24)
			b:SetPoint("TOPLEFT", 188 + (i - 1) * (bw + 6), c.y)
			b.value = ch[1]
			b:SetScript("OnClick", function() EVC.SetSetting(key, ch[1]) end)
			r.btns[i] = b
		end
		if note then
			r.note = Text(c, "GameFontHighlightSmall", DIM[1], DIM[2], DIM[3])
			r.note:SetPoint("TOPLEFT", 188, c.y - 30)
			r.note:SetWidth(CW - 204); r.note:SetJustifyH("LEFT"); r.note:SetWordWrap(true)
			r.note:SetText(note)
			-- room for however many lines the note wraps to (at least two)
			local nh = r.note:GetStringHeight() or 0
			c.y = c.y - 30 - math.max(26, nh) - 14
		else
			c.y = c.y - 38
		end
		p.rows[key] = r
		return r
	end

	local g = card(0, "General")
	row(g, "minimap", "Minimap button", { { "show", "Shown" }, { "hide", "Hidden" } }, 134)
	row(g, "chat", "Chat messages", { { "on", "On" }, { "off", "Off" } }, 134,
		"\"You're now on the bench\" notices and the login line. Replies to your own clicks always show.")
	row(g, "clock", "Clock", { { "12", "12-hour" }, { "24", "24-hour" } }, 134,
		"How times are shown: 7:00 PM or 19:00. Picking a start time when you create or edit an event still uses AM / PM.")
	row(g, "scale", "Window size", { { "0.8", "Small" }, { "0.9", "Medium" }, { "1", "Large" } }, 88)
	row(g, "pos", "Window position", { { "reset", "Reset to Center" } }, 134)
	local hint = Text(g, "GameFontHighlightSmall", DIM[1], DIM[2], DIM[3])
	hint:SetPoint("TOPLEFT", 16, g.y - 8)
	hint:SetText("Type |cffe8b04b/evc help|r in chat for every command.")
	g:SetHeight(-g.y + 34)

	local k = card(CW + 12, "Look")
	local sk = row(k, "skin", "Window look", { { "tavern", "Tavern" }, { "simple", "Simple" }, { "classic", "Classic" } }, 88, " \n \n ") -- room for a 3-line note (filled on refresh)
	sk.note:SetWidth(CW - 204 - 116)
	p.reload = ActionButton(k, "Reload Now", 110, 22)
	p.reload:SetPoint("TOPRIGHT", k, "TOPLEFT", CW - 16, -46 - 30)
	p.reload:SetScript("OnClick", function() ReloadUI() end)
	row(k, "anim", "Animations", { { "on", "On" }, { "off", "Off" } }, 134)
	p.lookHint = Text(k, "GameFontHighlightSmall", DIM[1], DIM[2], DIM[3])
	p.lookHint:SetPoint("TOPLEFT", 16, k.y - 8)
	p.lookHint:SetWidth(CW - 32); p.lookHint:SetJustifyH("LEFT")
	p.lookHint:SetText("Animations (torch embers, glints, the ghost sword): Tavern look only.")
	k:SetHeight(-k.y + 56) -- the hint wraps to two lines; room under it
end

REFRESH.settings = function(p)
	local db = EVC.db
	local active = TAVERN and "tavern" or EVC.SIMPLE and "simple" or "classic"
	local val = {
		minimap = db.minimap.hide and "hide" or "show",
		chat = db.chatNotices == false and "off" or "on",
		clock = db.clock24 and "24" or "12",
		scale = tostring(db.scale or 1),
		skin = db.skin or "tavern",
		anim = db.decorStill and "off" or "on",
	}
	-- which rows the open look can use (the others are dimmed)
	local can = { anim = TAVERN and main.native and db.decor ~= false }
	for key, r in pairs(p.rows) do
		local on = can[key] == nil or can[key] and true or false
		r.label:SetAlpha(on and 1 or 0.45)
		for _, b in ipairs(r.btns) do
			b:SetActive(val[key] == b.value)
			b:SetEnabledLook(on)
		end
	end
	local pending = (db.skin or "tavern") ~= active
	p.reload:SetShown(pending)
	p.rows.skin.note:SetText(pending and "Switches to the new look after a reload."
		or active == "tavern" and "The full tavern: props, banner, wall."
		or active == "simple" and "Classic window with the tavern Upcoming tab, banner and wall."
		or "The original look.")
end

local function NativeFrame()
	local ok, f = pcall(CreateFrame, "Frame", "EverCalendarFrame", UIParent, "PortraitFrameTemplate")
	if not ok or not f then return nil end
	f.native = true
	pcall(function() f:SetTitle("EverCalendar") end)
	pcall(function() f:SetPortraitToAsset("Interface\\AddOns\\EverCalendar\\Art\\minimap-scroll") end)
	-- the template's X calls HideUIPanel, which goes through a secure frame and is blocked in combat
	-- (Esc worked, the X didn't): hide the window directly instead
	local x = rawget(f, "CloseButton") or _G["EverCalendarFrameCloseButton"]
	if type(x) == "table" and x.SetScript then x:SetScript("OnClick", function() f:Hide() end) end
	local bg = f:CreateTexture(nil, "BACKGROUND", nil, 1)
	bg:SetPoint("TOPLEFT", 6, -22); bg:SetPoint("BOTTOMRIGHT", -4, 4)
	bg:SetColorTexture(0.045, 0.038, 0.03, 0.9)
	f.bgTex = bg
	return f
end

-- the guild's tabard in the portrait circle (falls back to the note icon when there's no guild or no tabard)
local function UpdateTabard(f)
	if not f or not f.native then return end
	local portrait = f.GetPortrait and f:GetPortrait() or f.portrait or (f.PortraitContainer and f.PortraitContainer.portrait)
	if not portrait then return end
	if not f.tabard then
		local t = CreateFrame("Frame", nil, portrait:GetParent())
		-- same level as the portrait, so the frame's gold ring draws over our edge; a hair smaller too
		t:SetPoint("TOPLEFT", portrait, "TOPLEFT", 2, -2)
		t:SetPoint("BOTTOMRIGHT", portrait, "BOTTOMRIGHT", -2, 3)
		t:SetFrameLevel(portrait:GetParent():GetFrameLevel() or 1)
		local mask = t:CreateMaskTexture()
		mask:SetAllPoints(t)
		mask:SetTexture("Interface\\CharacterFrame\\TempPortraitAlphaMask", "CLAMPTOBLACKADDITIVE", "CLAMPTOBLACKADDITIVE")
		t.bg = t:CreateTexture(nil, "ARTWORK", nil, 1)
		t.emblem = t:CreateTexture(nil, "ARTWORK", nil, 3)
		t.border = t:CreateTexture(nil, "ARTWORK", nil, 2)
		for _, x in ipairs({ t.bg, t.emblem, t.border }) do x:SetAllPoints(t); x:AddMaskTexture(mask) end
		-- the emblem sits a little smaller and centered, like on the guild window
		t.emblem:ClearAllPoints()
		t.emblem:SetPoint("TOPLEFT", 6, -6)
		t.emblem:SetPoint("BOTTOMRIGHT", -6, 6)
		t:Hide()
		f.tabard = t
	end
	local t = f.tabard
	local shown = false
	if IsInGuild and IsInGuild() then
		if SetLargeGuildTabardTextures then
			-- Blizzard's own helper sets the emblem and only tints the background, so give it a plain
			-- white background to tint (no border: the portrait ring is the border)
			t.bg:SetColorTexture(1, 1, 1, 1)
			t.border:SetTexture(nil)
			local ok, has = pcall(SetLargeGuildTabardTextures, "player", t.emblem, t.bg, nil)
			shown = ok and has ~= false and t.emblem:GetTexture() ~= nil
		end
		if not shown and GetGuildLogoInfo then
			local ok, bgc, borderc, emc, emblemFile = pcall(GetGuildLogoInfo)
			if ok and emblemFile and not EVC.IsSecret(emblemFile) then
				local function col(tex, c)
					if type(c) == "table" and c.GetRGB then tex:SetVertexColor(c:GetRGB()) end
				end
				t.bg:SetColorTexture(1, 1, 1); col(t.bg, bgc)
				t.border:SetTexture(nil)
				t.emblem:SetTexture(emblemFile); col(t.emblem, emc)
				shown = true
			end
		end
	end
	t:SetShown(shown)
	t.hasTabard = shown
	portrait:SetAlpha(shown and 0 or 1)
	if TAVERN or EVC.SIMPLE then EVC.ResetGuildColor() end
end
EVC.UpdateTabard = function() UpdateTabard(main) end

-- tavern look: the guild banner from the Guild & Communities list, hanging from the window's top-left
-- corner (in place of the round portrait). Same three layers as Blizzard's: background (tinted with the
-- tabard background color), emblem, border (tinted with the border color); SetLargeGuildTabardTextures
-- fills in the guild's own emblem and colors.
-- banner motion (custom art): sway on unless /evc decor still; unfurl each time the window opens
function EVC.BannerMotion()
	local b = main and main.banner
	if not (b and b.sway) then return end
	local still = EVC.db.decorStill
	for _, ag in ipairs(b.sway) do
		ag:Stop()
		if not still then
			if ag.lag > 0 and C_Timer then C_Timer.After(ag.lag, function() if not EVC.db.decorStill then ag:Play() end end) else ag:Play() end
		end
	end
end
function EVC.BannerUnfurl()
	local b = main and main.banner
	if not BAN.UNFURL then return end   -- banner animation dropped 2026-12-02 (Seth); code kept
	if not (b and b.hang and b:IsShown()) or EVC.db.decorStill then return end
	local h = b:GetHeight()
	if not h or h <= 0 or not b.hang.SetClipsChildren then return end
	local rodH, dur, t = h * 0.08, 0.5, 0
	b.hang.unfurling = true
	b.hang:SetClipsChildren(true)
	b.hang:SetHeight(rodH)
	b.hang:SetScript("OnUpdate", function(self, el)
		t = t + el
		local k = math.min(1, t / dur)
		k = 1 - (1 - k) ^ 3   -- ease out: fast drop, soft landing
		self:SetHeight(rodH + (h - rodH) * k)
		if t >= dur then
			self:SetScript("OnUpdate", nil)
			self.unfurling = nil
			self:SetHeight(h)
			self:SetClipsChildren(false)
		end
	end)
end

local function GuildBanner(f)
	local custom = EVC.db.bannerStyle ~= "blizzard"
	if not f.banner or f.banner.custom ~= custom then
		if f.banner then f.banner:Hide() end
		local b = CreateFrame("Frame", nil, f)
		b.custom = custom
		b:EnableMouse(false)
		if custom then
			b:SetSize(BAN.W, BAN.W * BAN.A)
			-- every layer lives in `hang`, which clips while the banner unfurls (the textures stay pinned to b)
			b.hang = CreateFrame("Frame", nil, b)
			b.hang:SetPoint("TOPLEFT")
			b.hang:SetSize(BAN.W, BAN.W * BAN.A)
			local function art(name, layer, sub)
				local t = b.hang:CreateTexture(nil, layer, nil, sub)
				t:SetAllPoints(b)
				t:SetTexture(BAN.ART .. name)
				t:SetTexCoord(0, 1, 0, BAN.V)
				return t
			end
			-- cloth, then the emblem, then the border frame / cords / fringe over it, then the rod
			b.cloth = art("cloth", "BACKGROUND", 1)
			b.emblem = b.hang:CreateTexture(nil, "BORDER", nil, 1)
			b.trim = art("trim", "ARTWORK", 1)
			b.rod = art("rod", "OVERLAY", 2)
			b.cords = art("cords", "OVERLAY", 3)
			-- sway: the cloth, emblem and frame rock a little around the rod; the side tassels follow a beat
			-- later and a bit further. Center -> right -> left -> center as three chained turns (eased like a
			-- pendulum: fast through the middle, slow at the ends). The rod never moves.
			b.sway = {}
			local function Sway(t, deg, lag)
				local ag = t:CreateAnimationGroup()
				ag:SetLooping("REPEAT")
				local steps = { { deg, 1.5, "OUT" }, { -2 * deg, 3, "IN_OUT" }, { deg, 1.5, "IN" } }
				ag.turns = {}
				for i, st in ipairs(steps) do
					local a = ag:CreateAnimation("Rotation")
					a:SetDegrees(st[1]); a:SetDuration(st[2]); a:SetOrder(i)
					if a.SetSmoothing then a:SetSmoothing(st[3]) end
					ag.turns[i] = a
				end
				ag.tex, ag.lag = t, lag
				b.sway[#b.sway + 1] = ag
			end
			-- sway disabled 2026-12-02: in game the Rotation origins threw the layers apart (cloth off the
			-- window's left edge, cords drifted right). Kept the code; re-enable with BAN.SWAY = true once fixed.
			if BAN.SWAY then Sway(b.cloth, 1.2, 0); Sway(b.trim, 1.2, 0); Sway(b.emblem, 1.2, 0); Sway(b.cords, 1.8, 0.35) end
			-- hidden helpers: the game's tabard helper tints these, we copy the colors onto the art
			b.bg = b:CreateTexture(nil, "BACKGROUND"); b.bg:SetSize(1, 1); b.bg:SetPoint("TOPLEFT"); b.bg:SetAlpha(0)
			b.border = b:CreateTexture(nil, "BACKGROUND"); b.border:SetSize(1, 1); b.border:SetPoint("TOPLEFT"); b.border:SetAlpha(0)
		else
			b:SetSize(52 * BAN.S, 51 * BAN.S)
			b.bg = b:CreateTexture(nil, "BACKGROUND", nil, 2); b.bg:SetAllPoints()
			b.emblem = b:CreateTexture(nil, "BORDER", nil, 1)
			b.emblem:SetSize(36 * BAN.S, 42 * BAN.S); b.emblem:SetPoint("CENTER", 0, 2 * BAN.S)
			b.border = b:CreateTexture(nil, "OVERLAY"); b.border:SetAllPoints()
		end
		b:Hide()
		f.banner = b
		-- unfurl whenever the window opens (next frame, after the layout pass), and now if it's already open
		if custom and EVC.BannerUnfurl and C_Timer then
			if not f.unfurlHook then
				f.unfurlHook = true
				f:HookScript("OnShow", function() C_Timer.After(0, EVC.BannerUnfurl) end)
			end
			if f:IsShown() then C_Timer.After(0, EVC.BannerUnfurl) end
		end
	end
	local b = f.banner
	b:ClearAllPoints(); b:SetPoint("TOPLEFT", f, "TOPLEFT", BAN.X, BAN.Y)
	if custom then
		-- emblem box: size + spot as fractions of the art (/evc banner emblem <size> <x> <y> overrides, in %)
		-- on-screen size (/evc banner size <width> overrides); the art keeps its proportions
		local bw = EVC.db.bannerWidth or BAN.W
		local bh = bw * BAN.A
		b:SetSize(bw, bh)
		local e = EVC.db.bannerEmb or BAN.EMB
		local ew = bw * e[3]
		b.emblem:ClearAllPoints()
		b.emblem:SetSize(ew, ew * 42 / 36)
		b.emblem:SetPoint("CENTER", b, "TOPLEFT", bw * e[1], -bh * e[2])
		if b.hang.unfurling then b.hang:SetWidth(bw) else b.hang:SetSize(bw, bh) end
		-- all turns pivot on the rod line (4% down the art): full-size layers from their top center,
		-- the emblem from the same spot measured from its own top center
		local py = bh * 0.04
		-- only re-pivot (and restart) when the size or emblem changed, so a layout pass never snaps the sway
		local key = bw .. ":" .. e[1] .. ":" .. e[2] .. ":" .. e[3]
		if b.swayKey == key then
			if not EVC.db.decorStill and b.sway[1] and not b.sway[1]:IsPlaying() and EVC.BannerMotion then EVC.BannerMotion() end
		else
		b.swayKey = key
		for _, ag in ipairs(b.sway) do
			for _, a in ipairs(ag.turns) do
				if a.SetOrigin then
					if ag.tex == b.emblem then
						a:SetOrigin("TOP", bw * (0.5 - e[1]), bh * e[2] - ew * 42 / 36 / 2 - py)
					else
						a:SetOrigin("TOP", 0, -py)
					end
				end
			end
		end
		if EVC.BannerMotion then EVC.BannerMotion() end
		end
	end
	local ok = IsInGuild and IsInGuild() and SetLargeGuildTabardTextures and true or false
	if ok then
		if custom then
			b.bg:SetColorTexture(1, 1, 1, 1); b.border:SetColorTexture(1, 1, 1, 1)
			b.bg:SetAlpha(0); b.border:SetAlpha(0)
		else
			ok = SetAtlasSafe(b.bg, "communities-guildbanner-background") and SetAtlasSafe(b.border, "communities-guildbanner-border")
		end
	end
	if ok then
		b.emblem:SetTexCoord(0, 1, 0, 1)
		b.emblem:SetTexture("Interface\\GuildFrame\\GuildEmblemsLG_01")
		local done, has = pcall(SetLargeGuildTabardTextures, "player", b.emblem, b.bg, b.border)
		ok = done and has ~= false and b.emblem:GetTexture() ~= nil
	end
	if ok and custom then
		b.bg:SetAlpha(0); b.border:SetAlpha(0)
		local r, g, bl = b.bg:GetVertexColor()
		b.cloth:SetVertexColor(r or 1, g or 1, bl or 1)
		-- dark border colors would swallow the cords: never darker than dark iron
		local tr, tg, tb = b.border:GetVertexColor()
		tr, tg, tb = tr or 0.8, tg or 0.8, tb or 0.8
		local lift = 0.22
		b.trim:SetVertexColor(lift + tr * (1 - lift), lift + tg * (1 - lift), lift + tb * (1 - lift))
		b.cords:SetVertexColor(lift + tr * (1 - lift), lift + tg * (1 - lift), lift + tb * (1 - lift))
	end
	-- no guild (or a guild without a tabard): the player's faction banner, like EverBGStats. Custom art
	-- only. The cloth color goes on the hidden b.bg too, so EVC.GuildColor tints tabs and buttons to match.
	b.faction = nil
	if not ok and custom then
		local fac = UnitFactionGroup and UnitFactionGroup("player")
		local fc = fac and BAN.FACTION[fac]
		if fc then
			-- the same crest as EverBGStats' banner: the Timer logo, trimmed of its empty edges (52 x 59)
			b.emblem:SetVertexColor(1, 1, 1)
			local ew = b.emblem:GetWidth() * fc.es
			if pcall(b.emblem.SetTexture, b.emblem, "Interface\\Timer\\" .. fac .. "-Logo") and b.emblem:GetTexture() then
				b.emblem:SetTexCoord(0.2, 0.8, 0.2, 0.88)
				b.emblem:SetSize(ew, ew * 59 / 52)
			else
				b.emblem:SetTexCoord(0, 1, 0, 1)
				if not SetAtlasSafe(b.emblem, fac .. "Emblem") then
					b.emblem:SetTexture("Interface\\TargetingFrame\\UI-PVP-" .. fac)
					b.emblem:SetTexCoord(0, 0.62, 0, 0.62)
				end
				b.emblem:SetSize(ew, ew)
			end
			b.bg:SetColorTexture(1, 1, 1, 1); b.bg:SetVertexColor(fc.cloth[1], fc.cloth[2], fc.cloth[3]); b.bg:SetAlpha(0)
			b.cloth:SetVertexColor(fc.cloth[1], fc.cloth[2], fc.cloth[3])
			b.trim:SetVertexColor(fc.trim[1], fc.trim[2], fc.trim[3])
			b.cords:SetVertexColor(fc.trim[1], fc.trim[2], fc.trim[3])
			b.faction = fac
			ok = true
		end
	end
	b:SetShown(ok and true or false)
	return ok
end

-- keep the banner above the frame's border and title bar
local function RaiseBanner(f)
	if not (f.banner and f.banner:IsShown()) then return end
	local top = f:GetFrameLevel()
	for _, c in ipairs({ f:GetChildren() }) do
		if c ~= f.banner and c.GetFrameLevel then top = math.max(top, c:GetFrameLevel()) end
	end
	f.banner:SetFrameLevel(top + 10)
end

-- size the window (content + art margins), place the banner and move the header rows to clear it
function EVC.ApplyLayout()
	if not main then return end
	local tav = TAVERN and main.native
	if tav then
		local m = EVC.db.margins or EVC.MARGIN_DEFAULT
		MARGIN.l, MARGIN.r, MARGIN.b = m.l or 0, m.r or 0, m.b or 0
	else
		MARGIN.l, MARGIN.r, MARGIN.b = 0, 0, 0
	end
	local fw, fh
	local function size()
		fw, fh = W + MARGIN.l + MARGIN.r, H + MARGIN.b
		main:SetSize(fw, fh)
		main.content:ClearAllPoints(); main.content:SetPoint("TOPLEFT", MARGIN.l, 0)
		if main.LayoutTable then main:LayoutTable(fw, fh) end
	end
	size()

	-- banner (tavern) or round portrait
	local pc = type(main.PortraitContainer) == "table" and main.PortraitContainer or nil
	local portrait = (type(main.GetPortrait) == "function" and main:GetPortrait()) or main.portrait or (pc and pc.portrait)
	if type(portrait) ~= "table" then portrait = nil end
	local bannered = (TAVERN or EVC.SIMPLE) and main.native
	local banner = bannered and GuildBanner(main) or false
	if not bannered and main.banner then main.banner:Hide() end
	if main.native and type(main.NineSlice) == "table" and type(NineSliceUtil) == "table" and NineSliceUtil.ApplyLayoutByName and main.bannerLayout ~= banner then
		pcall(NineSliceUtil.ApplyLayoutByName, main.NineSlice, banner and "ButtonFrameTemplateNoPortrait" or "PortraitFrameTemplate")
		main.bannerLayout = banner
	end
	-- the long custom banner hangs down past the featured cards: widen the left margin so its cloth clears them
	-- the cloth sits centered in the left area (window edge .. featured cards), PAD px clear on each side
	local bx = BAN.X
	if banner and main.banner.custom then
		local bw = main.banner:GetWidth()
		local need = math.ceil(bw * (BAN.CR - BAN.CL) + 2 * BAN.PAD + 6 - 20)
		if MARGIN.l < need then MARGIN.l = need; size() end
		-- simple look: the same space on the right, so the window stays balanced around the content
		if EVC.SIMPLE and MARGIN.r ~= MARGIN.l then MARGIN.r = MARGIN.l; size() end
		bx = math.floor((6 + MARGIN.l + 20) / 2 - bw * (BAN.CL + BAN.CR) / 2 + 0.5)
		main.banner:ClearAllPoints(); main.banner:SetPoint("TOPLEFT", main, "TOPLEFT", bx, BAN.Y)
	end
	if pc then pc:SetShown(not banner) end
	if portrait and not pc then portrait:SetShown(not banner) end
	if main.tabard and banner then main.tabard:Hide() end
	if EVC.ApplyDecor then EVC.ApplyDecor(main, tav) end
	RaiseBanner(main)
	if TAVERN or EVC.SIMPLE then EVC.ResetGuildColor() end

	-- header rows clear the banner: everything that sat under it moves right
	local right = banner and (bx + main.banner:GetWidth() + (EVC.db.bannerStyle == "blizzard" and 12 or BAN.GAP)) or 0
	headIndent = banner and math.max(0, right - (MARGIN.l + 20)) or 0
	for _, a in ipairs(headAnchors) do
		a[1]:ClearAllPoints(); a[1]:SetPoint("TOPLEFT", a[2] + headIndent, a[3])
	end
	if main.firstTab and main.firstTabNative then
		-- simple look: the classic gold tabs start right of the banner
		main.firstTab:ClearAllPoints()
		main.firstTab:SetPoint("TOPLEFT", main, "TOPLEFT", banner and math.max(70, right) or 70, -26)
	elseif main.firstTab then
		main.firstTab:ClearAllPoints()
		main.firstTab:SetPoint("BOTTOMLEFT", main.content, "TOPLEFT", banner and math.max(main.banner.custom and 16 or 78, right - MARGIN.l) or (main.native and 78 or 16), -(PANEL_TOP - 14))
	end

	-- /evc margins guide: outline the content area so the art margins are easy to see
	if EVC.db.marginGuide and tav then
		if not main.guide then
			local g = CreateFrame("Frame", nil, main)
			g:SetAllPoints(main.content)
			local function edge(p1, p2, horiz)
				local t = g:CreateTexture(nil, "OVERLAY")
				t:SetColorTexture(0.3, 0.8, 1, 0.8)
				t:SetPoint(p1); t:SetPoint(p2)
				if horiz then t:SetHeight(1) else t:SetWidth(1) end
			end
			edge("TOPLEFT", "BOTTOMLEFT"); edge("TOPRIGHT", "BOTTOMRIGHT"); edge("BOTTOMLEFT", "BOTTOMRIGHT", true)
			g.text = g:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
			g.text:SetPoint("TOP", g, "BOTTOM", 0, -4)
			g.text:SetTextColor(0.3, 0.8, 1)
			main.guide = g
		end
		main.guide:SetFrameLevel(main:GetFrameLevel() + 50)
		main.guide.text:SetText(string.format("content %dx%d  -  margins: left %d, right %d, bottom %d  -  window %dx%d", W, H, MARGIN.l, MARGIN.r, MARGIN.b, fw, fh))
		main.guide:Show()
	elseif main.guide then
		main.guide:Hide()
	end
end

-- tavern look: warm wood table inside the Blizzard frame, a soft vignette and a gold line under the tabs
local function TavernTable(f, simple)
	if f.bgTex then f.bgTex:Hide() end
	f.simple = simple
	local L, T = 6, 22
	local cols, rows = 4, 3
	f.tiles = {}
	for r = 0, rows - 1 do
		for c = 0, cols - 1 do
			local t = f:CreateTexture(nil, "BACKGROUND", nil, 1)
			if not SetAtlasSafe(t, "Garr_InfoBox-BackgroundTile") and not pcall(t.SetTexture, t, "Interface\\Garrison\\GarrisonUIBackground") then
				t:SetColorTexture(0.17, 0.11, 0.07, 1)
			end
			t:SetVertexColor(0.44, 0.34, 0.26)
			f.tiles[#f.tiles + 1] = { t, c, r }
		end
	end
	-- Seth's plank wall (Art\tavern-wall.tga, 1024x457 of art in a 1024x512 file); /evc wall off = the old wood grid
	local wall = f:CreateTexture(nil, "BACKGROUND", nil, 1)
	wall:SetTexture("Interface\\AddOns\\EverCalendar\\Art\\tavern-wall")
	f.wall = wall
	-- the wood grid / wall stretches over the whole window (content + art margins)
	function f:LayoutTable(fw, fh)
		local on = EVC.db.wall ~= false
		local tw, th = (fw - L - 4) / cols, (fh - T - 4) / rows
		for _, e in ipairs(self.tiles) do
			e[1]:SetSize(tw + 0.5, th + 0.5)
			e[1]:ClearAllPoints()
			e[1]:SetPoint("TOPLEFT", L + e[2] * tw, -T - e[3] * th)
			e[1]:SetShown(not on and not self.simple)
		end
		-- simple look with the wall off: the classic plain background
		if self.simple and self.bgTex then self.bgTex:SetShown(not on) end
		local ww, wh = fw - L - 4, fh - T - 4
		wall:ClearAllPoints(); wall:SetPoint("TOPLEFT", L, -T); wall:SetSize(ww, wh)
		wall:SetShown(on)
		-- cover: keep the planks' proportions, crop the sides (or top/bottom) to the window's shape
		local V, ai, aw = 457 / 512, 1024 / 457, ww / wh
		if aw < ai then
			local u = aw / ai
			wall:SetTexCoord(0.5 - u / 2, 0.5 + u / 2, 0, V)
		else
			local v = ai / aw
			wall:SetTexCoord(0, 1, V * (0.5 - v / 2), V * (0.5 + v / 2))
		end
		local b = (EVC.db.wallBright or 45) / 100
		wall:SetVertexColor(b, b, b)
		if self.shade then self.shade:SetAlpha(1) end
	end
	f:LayoutTable(W, H)
	local shade = f:CreateTexture(nil, "BACKGROUND", nil, 2)
	shade:SetPoint("TOPLEFT", L, -T); shade:SetPoint("BOTTOMRIGHT", -4, 4)
	VGrad(shade, { 0, 0, 0, 0.10 }, { 0, 0, 0, 0.50 })
	f.shade = shade
	local head = f:CreateTexture(nil, "BACKGROUND", nil, 3)
	head:SetPoint("TOPLEFT", L, -T); head:SetPoint("TOPRIGHT", -4, -T); head:SetHeight(PANEL_TOP)
	VGrad(head, { 0, 0, 0, 0.55 }, { 0, 0, 0, 0 })
	-- simple look: keeps the classic gold tabs, so no metal line under them
	if simple then return end
	local line = f:CreateTexture(nil, "ARTWORK")
	line:SetHeight(1)
	local LY = -(PANEL_TOP - 14)
	line:SetPoint("TOPLEFT", 20, LY); line:SetPoint("TOPRIGHT", -20, LY)
	line:SetColorTexture(1, 1, 1, 1)
	-- metal line that fades out at both ends (as under the Stats tabs)
	local half = f:CreateTexture(nil, "ARTWORK"); half:SetHeight(1)
	local box = f.content or f
	half:SetPoint("TOPLEFT", box, "TOP", 0, LY); half:SetPoint("TOPRIGHT", box, "TOPRIGHT", -20, LY)
	half:SetColorTexture(1, 1, 1, 1)
	line:ClearAllPoints(); line:SetPoint("TOPLEFT", box, "TOPLEFT", 20, LY); line:SetPoint("TOPRIGHT", box, "TOP", 0, LY)
	pcall(function()
		line:SetGradient("HORIZONTAL", CreateColor(METAL.lo[1], METAL.lo[2], METAL.lo[3], 0), CreateColor(METAL.hi[1], METAL.hi[2], METAL.hi[3], 0.9))
		half:SetGradient("HORIZONTAL", CreateColor(METAL.hi[1], METAL.hi[2], METAL.hi[3], 0.9), CreateColor(METAL.lo[1], METAL.lo[2], METAL.lo[3], 0))
	end)
	f.tavern = true
end

local function BuildMain()
	TAVERN = EVC.db.skin == "tavern"
	-- "simple": the classic window and widgets, plus the tavern Upcoming tab, guild banner and plank wall
	-- (kept in EVC, not a new file-level local: UI.lua is near Lua's 200-locals limit)
	EVC.SIMPLE = EVC.db.skin == "simple"
	if EVC.SIMPLE then BUILD.upcoming, REFRESH.upcoming = BuildUpcomingTavern, RefreshUpcomingTavern end
	EVC.lookAtBuild = TAVERN and "tavern" or EVC.SIMPLE and "simple" or "classic" -- Options panel: is a reload pending?
	if TAVERN then
		-- a taller header so the tabs get breathing room under the title bar (as in EverBGStats);
		-- the content area keeps its size
		H, PANEL_TOP = 680, 92
		BUILD.upcoming, REFRESH.upcoming = BuildUpcomingTavern, RefreshUpcomingTavern
	end
	main = NativeFrame()
	if not main then
		main = Box(UIParent, 0.05, 0.055, 0.075, 0.97, 0.3)
		local title = Text(main, "GameFontNormalLarge", GOLD[1], GOLD[2], GOLD[3])
		title:SetPoint("TOPLEFT", 16, -14)
		title:SetText("EverCalendar")
		main.fallbackTitle = title
		local close = CreateFrame("Button", nil, main, "UIPanelCloseButton")
		close:SetPoint("TOPRIGHT", 2, 2)
		close:SetScript("OnClick", function() main:Hide() end)   -- not HideUIPanel: blocked in combat
	end
	-- the content area: always W x H; the window around it can grow (art margins)
	main.content = CreateFrame("Frame", nil, main)
	main.content:SetSize(W, H)
	main.content:SetPoint("TOPLEFT", 0, 0)
	if (TAVERN or EVC.SIMPLE) and main.native then TavernTable(main, EVC.SIMPLE) end
	main:SetSize(W, H)
	main:SetScale(EVC.db.scale or 1) -- Settings > Window size
	main:SetFrameStrata("HIGH")
	main:SetToplevel(true)
	main:SetClampedToScreen(true)
	local pt = EVC.db.point
	if pt then main:SetPoint(pt[1], UIParent, pt[3], pt[4], pt[5]) else main:SetPoint("CENTER") end
	main:EnableMouse(true)
	main:SetMovable(true)
	main:RegisterForDrag("LeftButton")
	main:SetScript("OnDragStart", main.StartMoving)
	main:SetScript("OnDragStop", function(self)
		self:StopMovingOrSizing()
		local a, _, b, x, y = self:GetPoint()
		EVC.db.point = { a, "UIParent", b, x, y }
	end)
	main:Hide()
	_G.EverCalendarFrame = main
	tinsert(UISpecialFrames, "EverCalendarFrame")
	main:HookScript("OnHide", function() if menu then menu:Hide() end end)

	-- which clock every time on screen uses (server by default); only changes your own view
	main.clock = FilterButton(main, "", 200, 24, true)
	main.clock:SetPoint("TOPRIGHT", main.content, "TOPRIGHT", main.native and -14 or -34, (TAVERN and main.native) and -44 or (main.native and -32 or -10))
	main.clock:SetScript("OnClick", function(self)
		ShowPick(self, {
			{ text = "Server Time", value = "server", checked = not EVC.LocalMode() },
			{ text = "My Local Time", value = "local", checked = EVC.LocalMode() },
		}, function(v) EVC.db.timeMode = v; EVC.Refresh() end, 200)
	end)
	-- tooltip opens below-left so it stays on screen at the window's right edge
	main.clock:SetScript("OnEnter", function(self)
		GameTooltip:SetOwner(self, "ANCHOR_BOTTOMLEFT")
		GameTooltip:AddLine("Which clock to show times in")
		GameTooltip:AddLine("Server Time is the realm clock everyone shares (raid times).", 1, 1, 1, true)
		GameTooltip:AddLine("My Local Time uses your computer's clock. Only changes your own screen.", 1, 1, 1, true)
		GameTooltip:Show()
	end)
	main.clock:SetScript("OnLeave", function() GameTooltip:Hide() end)
	-- gear: opens the Settings page inside the window (click again to go back)
	main.gear = FilterButton(main, "", 30, 24)
	main.gear:SetPoint("RIGHT", main.clock, "LEFT", -6, 0)
	local gi = main.gear:CreateTexture(nil, "OVERLAY")
	gi:SetSize(16, 16); gi:SetPoint("CENTER")
	local gear = "Interface\\Icons\\INV_Misc_Gear_01"
	if GetFileIDFromPath then
		local ok, id = pcall(GetFileIDFromPath, "Interface\\Buttons\\UI-OptionsButton")
		if ok and id and id ~= 0 then gear = "Interface\\Buttons\\UI-OptionsButton" end
	end
	gi:SetTexture(gear)
	main.gear:SetScript("OnClick", function()
		pcall(PlaySound, SOUNDKIT and SOUNDKIT.IG_CHARACTER_INFO_TAB or 841)
		if current == "settings" then EVC.Show(EVC.settingsBack or "upcoming")
		else EVC.settingsBack = current; EVC.Show("settings") end
	end)
	main.gear:SetScript("OnEnter", function(self)
		GameTooltip:SetOwner(self, "ANCHOR_BOTTOMLEFT")
		GameTooltip:AddLine("Settings")
		GameTooltip:AddLine("Your own options: window look and size, clock, chat messages, minimap button.", 1, 1, 1, true)
		GameTooltip:Show()
	end)
	main.gear:SetScript("OnLeave", function() GameTooltip:Hide() end)

	-- tabs: native gold top tabs if the template exists, else our buttons
	local native = main.native and PanelTemplates_SetNumTabs and not TAVERN
	local list, prev = {}, nil
	for i, def in ipairs(TAB_ORDER) do
		local tab
		if native then
			local ok, t = pcall(CreateFrame, "Button", "EverCalendarFrameTab" .. i, main, "PanelTopTabButtonTemplate")
			if ok and t then
				tab = t
				tab:SetID(i)
				tab.tabIndex = i
				tab:SetText(def[2])
				pcall(PanelTemplates_TabResize, tab, 15)
				if prev then tab:SetPoint("LEFT", prev, "RIGHT", 4, 0) else tab:SetPoint("TOPLEFT", main, "TOPLEFT", 70, -26); main.firstTab, main.firstTabNative = tab, true end
				function tab:SetActive(on) if on then pcall(PanelTemplates_SetTab, main, self.tabIndex) end end
			end
		end
		if not tab and TAVERN then
			-- tavern: Stats' rounded metal tabs, the open one in the guild color, sitting on the gold line
			tab = TavernTab(main, def[2])
			if prev then tab:SetPoint("BOTTOMLEFT", prev, "BOTTOMRIGHT", 6, 0)
			else tab:SetPoint("BOTTOMLEFT", main.content, "TOPLEFT", main.native and 78 or 16, -(PANEL_TOP - 14)); main.firstTab = tab end
		end
		if not tab then
			tab = FilterButton(main, def[2], 100, 24)
			tab:SetPoint("TOPLEFT", 16 + (i - 1) * 106, -42)
		end
		tab:SetScript("OnClick", function()
			pcall(PlaySound, SOUNDKIT and SOUNDKIT.IG_CHARACTER_INFO_TAB or 841)
			EVC.Show(def[1])
		end)
		list[i] = tab
		tabs[def[1]] = tab
		prev = tab
	end
	if native then
		main.Tabs = list
		pcall(PanelTemplates_SetNumTabs, main, #list)
	end

	for key, build in pairs(BUILD) do
		local p = CreateFrame("Frame", nil, main)
		p:SetPoint("TOPLEFT", main.content, "TOPLEFT", 20, -PANEL_TOP)
		p:SetPoint("BOTTOMRIGHT", main.content, "BOTTOMRIGHT", -20, 14)
		build(p)
		p:Hide()
		panels[key] = p
	end
	-- the tabard can change (or load late), so refresh it on these
	local tabEv = CreateFrame("Frame")
	for _, e in ipairs({ "GUILDTABARD_UPDATE", "PLAYER_GUILD_UPDATE" }) do pcall(tabEv.RegisterEvent, tabEv, e) end
	tabEv:SetScript("OnEvent", function() if main:IsShown() then pcall(UpdateTabard, main); pcall(EVC.ApplyLayout); if TAVERN or EVC.SIMPLE then EVC.Refresh() end end end)
	EVC.ApplyLayout()
	-- keep online/offline current while the window is open (the game limits roster requests anyway)
	if C_Timer and C_Timer.NewTicker then
		C_Timer.NewTicker(30, function() if main:IsShown() then EVC.RequestRoster() end end)
	end
	main:HookScript("OnHide", function() pcall(EVC.SeenAll); if EVC.UpdateMinimap then EVC.UpdateMinimap() end end)
	main:SetScript("OnShow", function()
		pcall(EVC.SeenInit)
		pcall(UpdateTabard, main)
		pcall(EVC.ApplyLayout)
		EVC.RequestRoster()
		if EVC.GameRefresh then EVC.GameRefresh() end
		EVC.Refresh()
	end)
end

-- ---------- multi-line notes box ----------
function EVC.NotesBox(parent, w, h)
	local box = CreateFrame("Frame", nil, parent, "BackdropTemplate")
	box:SetSize(w, h)
	box:SetBackdrop({ bgFile = WHITE8, edgeFile = WHITE8, edgeSize = 1 })
	box:SetBackdropColor(0, 0, 0, 0.55)
	box:SetBackdropBorderColor(0.4, 0.33, 0.22, 1)
	-- the edit box lives in a clipped scroll frame, so long notes scroll instead of spilling out
	local sf = CreateFrame("ScrollFrame", nil, box)
	sf:SetPoint("TOPLEFT", 6, -5)
	sf:SetPoint("BOTTOMRIGHT", -6, 18)
	if sf.SetClipsChildren then sf:SetClipsChildren(true) end
	local e = CreateFrame("EditBox", nil, sf)
	e:SetMultiLine(true)
	e:SetAutoFocus(false)
	e:SetFontObject(ChatFontNormal)
	e:SetWidth(w - 12)
	e:SetHeight(h - 23)
	sf:SetScrollChild(e)
	sf:EnableMouseWheel(true)
	sf:SetScript("OnMouseWheel", function(self, delta)
		local max = math.max(0, e:GetHeight() - self:GetHeight())
		self:SetVerticalScroll(math.max(0, math.min(max, self:GetVerticalScroll() - delta * 14)))
	end)
	-- keep the cursor in view while typing
	e:SetScript("OnCursorChanged", function(self, _, y, _, ch)
		y = -(y or 0)
		local top, view = sf:GetVerticalScroll(), sf:GetHeight()
		if y < top then sf:SetVerticalScroll(y)
		elseif y + (ch or 14) > top + view then sf:SetVerticalScroll(y + (ch or 14) - view) end
	end)
	e:SetMaxLetters(EVC.NOTE_MAX or 400)
	e:SetTextInsets(0, 0, 0, 0)
	e:SetScript("OnEscapePressed", function(self) self:ClearFocus() end)
	local count = Text(box, "GameFontHighlightSmall", DIM[1], DIM[2], DIM[3])
	count:SetPoint("BOTTOMRIGHT", -6, 4)
	e:SetScript("OnTextChanged", function(self)
		count:SetText(#(self:GetText() or "") .. " / " .. (EVC.NOTE_MAX or 400))
	end)
	box:EnableMouse(true)
	box:SetScript("OnMouseDown", function() if e:IsEnabled() then e:SetFocus() end end)
	box.edit = e
	function box:GetValue() return e:GetText() or "" end
	function box:SetValue(v) e:SetText(v or ""); count:SetText(#(v or "") .. " / " .. (EVC.NOTE_MAX or 400)) end
	function box:SetEnabled(on)
		e:SetEnabled(on)
		e:SetTextColor(on and 1 or 0.6, on and 1 or 0.6, on and 1 or 0.6)
	end
	return box
end

-- ---------- edit one raid night's notes ----------
local notesPop
function EVC.EditNotes(ev)
	if not ev or not EVC.CanManage(ev) then return end
	if not notesPop then
		notesPop = Card(main)
		notesPop:SetSize(520, 250)
		notesPop:SetPoint("CENTER", main, "CENTER", 0, 20)
		notesPop:SetFrameLevel(main:GetFrameLevel() + 30)
		notesPop:EnableMouse(true)
		notesPop:SetBackdropColor(0.06, 0.05, 0.04, 1)
		notesPop.title = Text(notesPop, "GameFontNormalLarge", GOLD[1], GOLD[2], GOLD[3])
		notesPop.title:SetPoint("TOPLEFT", 18, -16)
		notesPop.sub = Text(notesPop, "GameFontHighlightSmall", DIM[1], DIM[2], DIM[3])
		notesPop.sub:SetPoint("TOPLEFT", 18, -40)
		notesPop.sub:SetWidth(484); notesPop.sub:SetJustifyH("LEFT")
		notesPop.box = EVC.NotesBox(notesPop, 484, 120)
		notesPop.box:SetPoint("TOPLEFT", 18, -70)
		local save = ActionButton(notesPop, "Save", 90, 22)
		save:SetPoint("BOTTOMLEFT", 18, 14)
		save:SetScript("OnClick", function()
			local e = notesPop.ev
			EVC.EditEvent(e, { note = EVC.CleanNote(notesPop.box:GetValue()) })
			notesPop:Hide()
		end)
		notesPop.reset = ActionButton(notesPop, "Use Weekly Notes", 150, 22)
		notesPop.reset:SetPoint("LEFT", save, "RIGHT", 8, 0)
		notesPop.reset:SetScript("OnClick", function()
			EVC.EditEvent(notesPop.ev, { note = false })
			notesPop:Hide()
		end)
		local cancel = ActionButton(notesPop, "Cancel", 90, 22)
		cancel:SetPoint("BOTTOMRIGHT", -18, 14)
		cancel:SetScript("OnClick", function() notesPop:Hide() end)
		main:HookScript("OnHide", function() notesPop:Hide() end)
	end
	notesPop.ev = ev
	notesPop.title:SetText("Notes - " .. EVC.EvName(ev) .. ", " .. EVC.FmtDay(ev.start))
	local weekly = ev.rule and not ev.rule.date
	notesPop.sub:SetText(weekly and "Changes the notes for this night only. To change them for every week, edit the weekly event in Officer > Event Schedule."
		or "Everyone can read these in the raid view.")
	notesPop.box:SetValue(ev.note or "")
	notesPop.box:SetEnabled(true)
	notesPop.reset:SetShown(weekly and ev.noteCustom and true or false)
	notesPop:Show()
	notesPop.box.edit:SetFocus()
end

local function Wrappable(t)
	if not t then return t end
	return (t:gsub("(%S+)", function(w)
		if #w <= 30 then return w end
		local parts = {}
		for i = 1, #w, 30 do parts[#parts + 1] = w:sub(i, i + 29) end
		return table.concat(parts, " ")
	end))
end
EVC.Wrappable = Wrappable

-- ---------- edit one night: date, time, length, location ----------
local editPop
function EVC.EditEventPop(ev)
	if not ev or not EVC.CanManage(ev) or ev.cancelled then return end
	local P = editPop
	if not P then
		P = Card(main)
		editPop = P
		P:SetSize(520, 300)
		P:SetPoint("CENTER", main, "CENTER", 0, 20)
		P:SetFrameLevel(main:GetFrameLevel() + 30)
		P:EnableMouse(true)
		P:SetBackdropColor(0.06, 0.05, 0.04, 1)
		P.title = Text(P, "GameFontNormalLarge", GOLD[1], GOLD[2], GOLD[3])
		P.title:SetPoint("TOPLEFT", 18, -16)
		P.title:SetWidth(484); P.title:SetJustifyH("LEFT"); P.title:SetWordWrap(false)
		P.sub = Text(P, "GameFontHighlightSmall", DIM[1], DIM[2], DIM[3])
		P.sub:SetPoint("TOPLEFT", 18, -40)
		P.sub:SetWidth(484); P.sub:SetJustifyH("LEFT")
		local function lbl(t, x, y) local f = Text(P, "GameFontHighlightSmall", DIM[1], DIM[2], DIM[3]) f:SetPoint("TOPLEFT", x, y) f:SetText(t) return f end
		local function pick(key, x, y, w, entries, onPick)
			local b = FilterButton(P, "", w, 24, true)
			b:SetPoint("TOPLEFT", x, y)
			b:SetScript("OnClick", function(self) ShowPick(self, entries(), function(v) onPick(v); EVC.EditEventPopRefresh() end, w) end)
			P[key] = b
		end
		lbl("Date", 18, -82)
		pick("date", 18, -98, 180, function()
			local e = {}
			local t = EVC.RealmDate(EVC.Now())
			local noon = EVC.RealmEpoch(t.year, t.month, t.day, 12, 0)
			for i = 0, 59 do
				local d = EVC.RealmDate(noon + i * 86400)
				local dk = EVC.DateKey(d.year, d.month, d.day)
				e[#e + 1] = { text = EVC.FmtRealmDate(noon + i * 86400), value = dk, checked = P.d.dk == dk }
			end
			return e
		end, function(v) P.d.dk = v end)
		lbl("Start (server time)", 210, -82)
		pick("hour", 210, -98, 60, function()
			local e = {}
			for h = 1, 12 do e[#e + 1] = { text = tostring(h), value = h, checked = ((P.d.hr % 12 == 0) and 12 or P.d.hr % 12) == h } end
			return e
		end, function(v) P.d.hr = (v % 12) + (P.d.hr >= 12 and 12 or 0) end)
		pick("min", 276, -98, 64, function()
			local e = {}
			for m = 0, 45, 15 do e[#e + 1] = { text = string.format(":%02d", m), value = m, checked = P.d.mi == m } end
			return e
		end, function(v) P.d.mi = v end)
		P.ampm = FilterButton(P, "", 50, 24)
		P.ampm:SetPoint("TOPLEFT", 346, -98)
		P.ampm:SetScript("OnClick", function() P.d.hr = (P.d.hr + 12) % 24; EVC.EditEventPopRefresh() end)
		lbl("Length", 18, -134)
		pick("len", 18, -150, 180, function()
			local e = {}
			for m = 30, 360, 30 do e[#e + 1] = { text = EVC.Dur(m), value = m, checked = P.d.len == m } end
			return e
		end, function(v) P.d.len = v end)
		P.zoneLbl = lbl("Location", 210, -134)
		pick("zone", 210, -150, 230, function()
			local dungeon = P.ev.type == "dungeon"
			local e = { { text = dungeon and "Any / decide later" or "None", value = false, checked = not P.d.zone } }
			for _, z in ipairs(dungeon and EVC.DUNGEONS or EVC.ZoneList()) do e[#e + 1] = { text = z, value = z, checked = P.d.zone == z } end
			return e
		end, function(v) P.d.zone = v or nil end)
		P.nameLbl = lbl("Custom name", 18, -186)
		P.name = HintBox(P, 300, EVC.TITLE_MAX, "None - uses the preset name")
		P.name:SetPoint("TOPLEFT", 24, -202)
		P.name:HookScript("OnTextChanged", function(_, user) if user then EVC.EditEventPopRefresh() end end)
		P.preview = Text(P, "GameFontHighlightSmall", 0.85, 0.85, 0.85)
		P.preview:SetPoint("TOPLEFT", 18, -190)
		P.preview:SetWidth(484); P.preview:SetJustifyH("LEFT")
		local save = ActionButton(P, "Save", 90, 22)
		save:SetPoint("BOTTOMLEFT", 18, 14)
		save:SetScript("OnClick", function()
			local e, d = P.ev, P.d
			local start = EVC.RealmEpoch(tonumber(d.dk:sub(1, 4)), tonumber(d.dk:sub(5, 6)), tonumber(d.dk:sub(7, 8)), d.hr, d.mi)
			local fields = { len = d.len }
			fields.mv = (start ~= e.baseStart) and start or false
			if EVC.UsesZone(e) then
				if (d.zone or nil) == (e.baseZone or nil) then fields.zone = false else fields.zone = d.zone or "" end
			end
			-- custom name (any type since v0.7.0)
			local nt = EVC.StripCode(EVC.CleanTitle(P.name:GetText(), EVC.TitleMax(e)), e.code)
			if (nt or nil) == (e.baseTitle or nil) then fields.title = false else fields.title = nt or "" end
			local newGame = (nt or nil) ~= (e.title or nil) and EVC.GameTitle({ name = e.name, code = e.code, title = nt }) or nil
			-- moved? move the game calendar copy too (in place if you can edit it, else remove it so it can be
			-- reposted); a new name goes along in the same change. Only renamed: rename it there if you can.
			local onGame = EVC.GameInfo and EVC.GameInfo(e)
			if start ~= e.start and onGame then EVC.GameFollowMove(e, start, newGame)
			elseif newGame and onGame and EVC.GameFollowRename then EVC.GameFollowRename(e, newGame) end
			EVC.EditEvent(e, fields)
			P:Hide()
		end)
		P.reset = ActionButton(P, "Use Weekly Time and Place", 236, 22)
		P.reset:SetPoint("LEFT", save, "RIGHT", 8, 0)
		P.reset:SetScript("OnClick", function()
			local e = P.ev
			if e.moved and EVC.GameInfo and EVC.GameInfo(e) then EVC.GameFollowMove(e, e.baseStart) end
			EVC.EditEvent(e, { mv = false, zone = false })
			P:Hide()
		end)
		local cancel = ActionButton(P, "Cancel", 90, 22)
		cancel:SetPoint("BOTTOMRIGHT", -18, 14)
		cancel:SetScript("OnClick", function() P:Hide() end)
		main:HookScript("OnHide", function() P:Hide() end)
	end
	P.ev = ev
	local r = EVC.RealmDate(ev.start)
	P.d = { dk = EVC.DateKey(r.year, r.month, r.day), hr = r.hour, mi = r.min, len = ev.len, zone = ev.zone }
	local weekly = ev.rule and not ev.rule.date
	P.title:SetText("Edit Event - " .. EVC.EvName(ev))
	P.sub:SetText(weekly and "Changes this night only. Signups stay with it. To change every week, edit it in Officer > Event Schedule."
		or "Signups stay with the event.")
	P.reset:SetShown(weekly and (ev.moved or ev.zoneCustom) and true or false)
	-- every type can have a custom name (v0.7.0)
	P.nameLbl:SetText(weekly and "Custom name for this night (shown everywhere, the game calendar too)" or "Custom name (shown everywhere, the game calendar too)")
	P.nameLbl:SetShown(true); P.name:SetShown(true)
	P.name.SetLimit(EVC.TitleMax(ev))
	P.name:SetText(ev.title or ""); P.name:ClearFocus(); P.name.Hint()
	P.preview:ClearAllPoints(); P.preview:SetPoint("TOPLEFT", 18, -236)
	P:SetHeight(356)
	EVC.EditEventPopRefresh()
	P:Show()
end

function EVC.EditEventPopRefresh()
	local P = editPop
	if not P or not P.ev then return end
	local d, ev = P.d, P.ev
	local y, m, dd = tonumber(d.dk:sub(1, 4)), tonumber(d.dk:sub(5, 6)), tonumber(d.dk:sub(7, 8))
	local start = EVC.RealmEpoch(y, m, dd, d.hr, d.mi)
	P.date.text:SetText(EVC.FmtRealmDate(EVC.RealmEpoch(y, m, dd, 12, 0)))
	P.hour.text:SetText(tostring((d.hr % 12 == 0) and 12 or d.hr % 12))
	P.min.text:SetText(string.format(":%02d", d.mi))
	P.ampm.text:SetText(d.hr >= 12 and "PM" or "AM")
	P.len.text:SetText(EVC.Dur(d.len))
	local zoned = EVC.UsesZone(ev)
	P.zone:SetShown(zoned); P.zoneLbl:SetShown(zoned)
	P.zoneLbl:SetText(ev.type == "dungeon" and "Dungeon" or "Location")
	P.zone.text:SetText(d.zone or (ev.type == "dungeon" and "Any / decide later" or "None"))
	local fake = { start = start, finish = start + d.len * 60, len = d.len }
	local warn = ""
	if start < EVC.Now() then warn = "\n|cffff6060That time has already passed.|r" end
	if start ~= ev.start and EVC.GameInfo and EVC.GameInfo(ev) then
		if EVC.GameCanMove and EVC.GameCanMove(ev) then
			warn = warn .. "\n|cff80ff80It's on the game calendar: saving moves it there too, and signups made there stay.|r"
		else
			local canRemove, creator = EVC.GameEditInfo(ev)
			if canRemove == false then
				warn = warn .. "\n|cffff9933It's on the game calendar, put there by " .. (creator and EVC.Short(creator) or "someone else") .. ": only they can move it there (or the Guild Master can remove it).|r"
			else
				warn = warn .. "\n|cffff9933It's on the game calendar: saving takes it off there (signups made there stay here) so you can post it again.|r"
			end
		end
	end
	-- name change on a posted event (v0.7.0)
	local nt = EVC.StripCode(EVC.CleanTitle(P.name:GetText(), EVC.TitleMax(ev)), ev.code)
	if (nt or nil) ~= (ev.title or nil) and EVC.GameInfo and EVC.GameInfo(ev) then
		local gt = EVC.GameTitle({ name = ev.name, code = ev.code, title = nt })
		if EVC.GameCanMove and EVC.GameCanMove(ev) and C_Calendar.EventSetTitle then
			warn = warn .. "\n|cff80ff80Saving renames it on the game calendar too: \"" .. gt .. "\".|r"
		else
			warn = warn .. "\n|cffff9933On the game calendar it keeps its old name for now (it stays linked). " .. EVC.GameRenameWhy(ev) .. "|r"
		end
	end
	local lt = date("*t", start)
	P.preview:SetText("New time: " .. EVC.FmtDayLong(start) .. ", " .. TimeRange(fake) .. "\nServer " .. EVC.Clock(d.hr, d.mi) .. " = " .. EVC.Clock(lt.hour, lt.min) .. " your time" .. warn)
end

-- ---------- read the full notes ----------
local viewPop
function EVC.ViewNotes(ev)
	if not ev then return end
	if not viewPop then
		viewPop = Card(main)
		viewPop:SetSize(560, 380)
		viewPop:SetPoint("CENTER", main, "CENTER", 0, -20)
		viewPop:SetFrameLevel(main:GetFrameLevel() + 30)
		viewPop:EnableMouse(true)
		viewPop:SetBackdropColor(0.06, 0.05, 0.04, 1)
		viewPop.title = Text(viewPop, "GameFontNormalLarge", GOLD[1], GOLD[2], GOLD[3])
		viewPop.title:SetPoint("TOPLEFT", 18, -16)
		viewPop.title:SetWidth(524); viewPop.title:SetJustifyH("LEFT"); viewPop.title:SetWordWrap(false)
		viewPop.text = Text(viewPop, "GameFontHighlight", 0.95, 0.95, 0.95)
		viewPop.text:SetPoint("TOPLEFT", 18, -48)
		viewPop.text:SetPoint("BOTTOMRIGHT", -18, 50)
		viewPop.text:SetJustifyH("LEFT"); viewPop.text:SetJustifyV("TOP"); viewPop.text:SetWordWrap(true)
		local close = ActionButton(viewPop, "Close", 90, 22)
		close:SetPoint("BOTTOMRIGHT", -16, 14)
		close:SetScript("OnClick", function() viewPop:Hide() end)
		viewPop.edit = ActionButton(viewPop, "Edit Notes", 100, 22)
		viewPop.edit:SetPoint("RIGHT", close, "LEFT", -8, 0)
		viewPop.edit:SetScript("OnClick", function() local e = viewPop.ev viewPop:Hide() EVC.EditNotes(e) end)
		main:HookScript("OnHide", function() viewPop:Hide() end)
	end
	viewPop.ev = ev
	viewPop.title:SetText("Notes - " .. EVC.EvName(ev) .. ", " .. EVC.FmtDay(ev.start))
	viewPop.text:SetText(EVC.Wrappable(ev.note) or "No notes.")
	viewPop.edit:SetShown(EVC.CanManage(ev))
	viewPop:Show()
end

function EVC.Refresh()
	if not main or not main:IsShown() then return end
	if TAVERN then for _, rb in ipairs(RIBBONS) do rb:Tint() end end
	RaiseBanner(main)
	main.clock.text:SetText(EVC.LocalMode() and "My Local Time" or "Server Time")
	local title = EVC.demo and "EverCalendar  |cffff8040(Demo Data)|r" or "EverCalendar"
	if main.native then pcall(function() main:SetTitle(title) end) elseif main.fallbackTitle then main.fallbackTitle:SetText(title) end
	if current == "detail" and not EVC.viewEvent then current = "upcoming" end
	-- the Officer tab is only for the Guild Master, officers and Raid Leaders
	local staff = EVC.Store() ~= nil and EVC.CanRunNights()
	tabs.officer:SetShown(staff)
	if current == "officer" and not staff then current = "upcoming" end
	if EVC.lastTab == "officer" and not staff then EVC.lastTab = "upcoming" end
	for key, p in pairs(panels) do p:SetShown(key == current) end
	local tabKey = current == "detail" and (EVC.lastTab or "upcoming") or current
	for key, t in pairs(tabs) do t:SetActive(key == tabKey) end
	if tabKey == "settings" and main.Tabs then pcall(PanelTemplates_SetTab, main, 0) end
	if main.gear then main.gear:SetActive(current == "settings") end
	local ok, err = pcall(REFRESH[current], panels[current])
	if not ok then EVC.Print("display error: " .. tostring(err)) end
end

function EVC.Show(tab)
	if not EVC.db then return end
	if not main then BuildMain() end
	if tab then current = tab end
	main:Show()
	EVC.Refresh()
end

function EVC.Toggle()
	if main and main:IsShown() then main:Hide() else EVC.Show() end
end

-- helpers for AddPlayer.lua (a table field, not new locals). Not EVC.UIK: Holidays' helpers use that name.
EVC.UIKit = {
	Card = Card, Text = Text, ActionButton = ActionButton, FilterButton = FilterButton, HintBox = HintBox,
	ScrollBar = ScrollBar, Tip = Tip, ShowPick = ShowPick,
	GOLD = GOLD, DIM = DIM, GOOD = GOOD,
	Main = function() return main end,
}
