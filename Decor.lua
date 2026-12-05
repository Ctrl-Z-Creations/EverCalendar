-- EverCalendar: tavern decor (Seth's props around the window: counter, keg, books, torch, window, poster...)
-- Placed from Seth's 2026-12-02 mockup (2051x1265 of a 1274x790 window, scale 1.604).
-- Each piece is anchored to the nearest window corner / edge, so the props stay put when the margins change.
local _, ns = ...
local EVC = ns.EVC

local DIR = "Interface\\AddOns\\EverCalendar\\Art\\decor\\"

-- name = { art w, art h, canvas w, canvas h, anchor, x, y, width, height, sublevel }
-- x / y: offset of the matching corner of the piece from the same corner of the window
-- (BOTTOM: the piece's bottom-center from the window's bottom-center; STRETCH: the counter spans the width)
local PIECES = {
	-- counter pulled in from the window's rounded corners (2026-12-04: its square ends showed past them)
	{ "table",        2048, 67,  2048, 128, "STRETCH",     5,      2,     1276.8, 41.8, -7 },
	-- shield + gold moved 23 px left 2026-12-02 (Seth): the shield now hangs ~8 px past the right edge (was 31)
	{ "shield",       211, 272,  256, 512,  "BOTTOMRIGHT", 8.2,    10.6,  131.5, 169.6, -6 },
	{ "gold",         151, 132,  256, 256,  "BOTTOMRIGHT", -89.1,  1.9,   94.1,  82.3,  -5 },
	{ "keg",          246, 214,  256, 256,  "BOTTOMLEFT",  0.0,    2.5,   153.4, 133.4, -6 },
	{ "whelp",        150, 125,  256, 128,  "BOTTOMLEFT",  18.7,   115.3, 93.5,  77.9,  -5 },
	{ "ale",          104, 99,   128, 128,  "BOTTOMLEFT",  145.3,  13.1,  64.8,  61.7,  -5 },
	{ "plaque",       295, 126,  512, 128,  "BOTTOMLEFT",  256.9,  50.5,  183.9, 78.6,  -6 },
	{ "blade",        295, 126,  512, 128,  "BOTTOMLEFT",  256.9,  50.5,  183.9, 78.6,  -5 },
	{ "books",        453, 167,  512, 256,  "BOTTOM",      40.2,   1.2,   282.4, 104.1, -4 },
	{ "egg",          109, 117,  128, 128,  "BOTTOM",      -125.6, 18.7,  68.0,  72.9,  -5 },
	{ "elixir",       93, 119,   128, 128,  "BOTTOM",      205.4,  18.7,  58.0,  74.2,  -5 },
	{ "fish-smile",   225, 132,  256, 256,  "BOTTOM",      351.9,  11.2,  140.3, 82.3,  -5 },
	{ "fish-wink",    225, 132,  256, 256,  "BOTTOM",      351.3,  11.2,  140.3, 82.3,  -4 },   -- 0.6 left: the wink art sits 1 art px right of the smile
	{ "torch",        80, 228,   128, 256,  "TOPLEFT",     52.4,   -374.1, 49.9, 142.1, -5 },
	{ "poster",       188, 323,  256, 512,  "TOPRIGHT",    -7.5,   -351.0, 117.2, 201.4, -5 },
	{ "window-day",   161, 320,  256, 512,  "TOPRIGHT",    -6.2,   -89.8, 100.4, 199.5, -5 },
	{ "window-night", 161, 320,  256, 512,  "TOPRIGHT",    -6.2,   -89.8, 100.4, 199.5, -4 },
}

local D = {}   -- built textures by name
EVC.DECOR = D
-- every animated texture: { texture, animation group }; /evc decor still stops them all
local FX = {}
local function Track(t, ag)
	FX[#FX + 1] = { t, ag }
	if EVC.db and EVC.db.decorStill then
		ag:Stop()
		if t == D.blade then t:SetAlpha(1) else t:Hide() end   -- the blade is a prop: it stays, solid
	else
		ag:Play()
	end
	return ag
end

local function Place(f, t, p)
	local a, x, y, w, h = p[6], p[7], p[8], p[9], p[10]
	t:ClearAllPoints()
	if a == "STRETCH" then
		t:SetPoint("BOTTOMLEFT", f, "BOTTOMLEFT", x, y)
		t:SetPoint("BOTTOMRIGHT", f, "BOTTOMRIGHT", -x, y)
		t:SetHeight(h)
	else
		t:SetPoint(a, f, a, x, y)
		t:SetSize(w, h)
	end
end

-- looping alpha pulse (BOUNCE: from -> to -> from ...)
local function Pulse(t, from, to, dur, delay)
	t:SetAlpha(from)   -- start at the loop's own value, so nothing pops before / between loops
	local ag = t:CreateAnimationGroup()
	ag:SetLooping("BOUNCE")
	local a = ag:CreateAnimation("Alpha")
	a:SetFromAlpha(from); a:SetToAlpha(to); a:SetDuration(dur)
	if a.SetSmoothing then a:SetSmoothing("IN_OUT") end
	if delay then a:SetStartDelay(delay) end
	return Track(t, ag)
end

-- a soft additive light (glow.tga) centered on a spot of a piece, as fractions of the piece
local function Halo(f, piece, fx, fy, size, r, g, b)
	local p = D[piece]
	local t = f:CreateTexture(nil, "OVERLAY", nil, 1)
	t:SetTexture(DIR .. "glow")
	t:SetBlendMode("ADD")
	t:SetVertexColor(r, g, b)
	t:SetSize(size, size)
	t:SetPoint("CENTER", p, "TOPLEFT", p:GetWidth() * fx, -p:GetHeight() * fy)
	return t
end

-- the piece's own art again, additive, cropped to a region (fractions of the piece): makes that part shimmer
local function Inner(f, piece, x0, y0, x1, y1)
	local p, def = D[piece], D[piece].def
	local t = f:CreateTexture(nil, "OVERLAY", nil, 2)
	t:SetTexture(DIR .. piece)
	t:SetBlendMode("ADD")
	local u, v = def[2] / def[4], def[3] / def[5]
	t:SetTexCoord(u * x0, u * x1, v * y0, v * y1)
	local w, h = p:GetWidth(), p:GetHeight()
	t:SetPoint("TOPLEFT", p, "TOPLEFT", w * x0, -h * y0)
	t:SetSize(w * (x1 - x0), h * (y1 - y0))
	return t
end

-- a star glint: hidden, then a quick twinkle (fade in, then a small turn while it fades out), then hidden again for `wait` seconds
local function Glint(f, piece, fx, fy, size, wait)
	local p = D[piece]
	local t = f:CreateTexture(nil, "OVERLAY", nil, 3)
	t:SetTexture(DIR .. "glint")
	t:SetBlendMode("ADD")
	t:SetVertexColor(1, 0.95, 0.75)
	t:SetSize(size, size)
	t:SetPoint("CENTER", p, "TOPLEFT", p:GetWidth() * fx, -p:GetHeight() * fy)
	t:SetAlpha(0)
	local ag = t:CreateAnimationGroup()
	ag:SetLooping("REPEAT")
	local hold = ag:CreateAnimation("Alpha")
	hold:SetFromAlpha(0); hold:SetToAlpha(0); hold:SetDuration(wait); hold:SetOrder(1)
	local up = ag:CreateAnimation("Alpha")
	up:SetFromAlpha(0); up:SetToAlpha(1); up:SetDuration(0.2); up:SetOrder(2)
	if up.SetSmoothing then up:SetSmoothing("OUT") end
	local down = ag:CreateAnimation("Alpha")
	down:SetFromAlpha(1); down:SetToAlpha(0); down:SetDuration(0.5); down:SetOrder(3)
	-- the turn happens while it fades out, so whatever it does at the end of the loop is invisible
	local turn = ag:CreateAnimation("Rotation")
	turn:SetDegrees(-40); turn:SetDuration(0.5); turn:SetOrder(3)
	if turn.SetOrigin then turn:SetOrigin("CENTER", 0, 0) end
	if down.SetSmoothing then down:SetSmoothing("IN") end
	Track(t, ag)
	return t
end

-- a rising mote (ember / bubble): fades in, drifts up and sideways while fading out, then waits `hold` seconds.
-- Each step is its own animation in order, so the motion is one smooth path; it starts hidden, so nothing pops.
local function Mote(f, piece, fx, fy, size, r, g, b, peak, dx, dy, dur, hold)
	local p = D[piece]
	local t = f:CreateTexture(nil, "OVERLAY", nil, 4)
	t:SetTexture(DIR .. "glow")
	t:SetBlendMode("ADD")
	t:SetVertexColor(r, g, b)
	t:SetSize(size, size)
	t:SetPoint("CENTER", p, "TOPLEFT", p:GetWidth() * fx, -p:GetHeight() * fy)
	t:SetAlpha(0)
	local ag = t:CreateAnimationGroup()
	ag:SetLooping("REPEAT")
	local wait = ag:CreateAnimation("Alpha")
	wait:SetFromAlpha(0); wait:SetToAlpha(0); wait:SetDuration(hold); wait:SetOrder(1)
	local a1 = ag:CreateAnimation("Alpha")
	a1:SetFromAlpha(0); a1:SetToAlpha(peak); a1:SetDuration(dur * 0.25); a1:SetOrder(2)
	local m1 = ag:CreateAnimation("Translation")
	m1:SetOffset(dx * 0.25, dy * 0.25); m1:SetDuration(dur * 0.25); m1:SetOrder(2)
	local a2 = ag:CreateAnimation("Alpha")
	a2:SetFromAlpha(peak); a2:SetToAlpha(0); a2:SetDuration(dur * 0.75); a2:SetOrder(3)
	if a2.SetSmoothing then a2:SetSmoothing("IN") end
	local m2 = ag:CreateAnimation("Translation")
	m2:SetOffset(dx * 0.75, dy * 0.75); m2:SetDuration(dur * 0.75); m2:SetOrder(3)
	Track(t, ag)
	return t
end

-- the game's own "resting" Zzz (the flipbook on the player portrait), copied from the live player frame so the
-- atlas and frame grid are the game's; falls back to the Dragonflight values if that frame isn't found.
-- EVC.zzzInfo says what it used (shown by /evc decor).
local function SleepZzz(f, piece, fx, fy, height)
	local atlas, rows, cols, frames, dur, src = "UI-HUD-UnitFrame-Player-Rest-Flipbook", 7, 6, 42, 1.5, "fallback"
	local pf = PlayerFrame and PlayerFrame.PlayerFrameContent
	local loop = pf and pf.PlayerFrameContentContextual and pf.PlayerFrameContentContextual.PlayerRestLoop
	if type(loop) == "table" then
		local tex = loop.PlayerRestTexture
		if type(tex) == "table" and tex.GetAtlas and tex:GetAtlas() then atlas = tex:GetAtlas(); src = "player frame" end
		local ag = loop.PlayerRestLoopAnim
		if type(ag) == "table" and ag.GetAnimations then
			for _, a in ipairs({ ag:GetAnimations() }) do
				if a.GetFlipBookRows and a:GetFlipBookRows() > 0 then
					rows, cols, frames, dur = a:GetFlipBookRows(), a:GetFlipBookColumns(), a:GetFlipBookFrames(), a:GetDuration()
				end
			end
		end
	end
	local info = C_Texture and C_Texture.GetAtlasInfo and C_Texture.GetAtlasInfo(atlas)
	if type(info) ~= "table" or not info.width then EVC.zzzInfo = "Zzz: atlas " .. atlas .. " not found"; return end
	local t = f:CreateTexture(nil, "OVERLAY", nil, 4)
	t:SetAtlas(atlas)
	-- green for the sprite darter: drop the gold to gray first, so the tint reads as a clean green
	if t.SetDesaturated then t:SetDesaturated(true) end
	t:SetVertexColor(0.45, 1, 0.5)
	local fw, fh = info.width / cols, info.height / rows
	t:SetSize(height * fw / fh, height)
	local p = D[piece]
	t:SetPoint("BOTTOMLEFT", p, "TOPLEFT", p:GetWidth() * fx, -p:GetHeight() * fy)
	local ag = t:CreateAnimationGroup()
	ag:SetLooping("REPEAT")
	local a = ag:CreateAnimation("FlipBook")
	if not a.SetFlipBookRows then t:Hide(); EVC.zzzInfo = "Zzz: no FlipBook animations in this client"; return end
	a:SetFlipBookRows(rows); a:SetFlipBookColumns(cols); a:SetFlipBookFrames(frames); a:SetDuration(dur)
	Track(t, ag)
	EVC.zzzInfo = string.format("Zzz: %s (%s), %dx%d grid, %d frames, %.1f s", atlas, src, rows, cols, frames, dur)
end

-- game time decides the window: day 6:00 - 19:59 (realm time, like the sky), else night
local function WantDay()
	local m = EVC.db and EVC.db.decorWindow
	if m == "day" then return true elseif m == "night" then return false end
	local h = GetGameTime and GetGameTime() or 12
	return h >= 6 and h < 20
end

-- pieces drawn behind the cards (they reach into the content area); the rest sit in front of the window border
-- (the counter sits behind the window border too, at Seth's request)
local BACK = { plaque = true, blade = true, table = true }

local function Build(main)
	local f = CreateFrame("Frame", nil, main)
	f:SetAllPoints(main)
	f:EnableMouse(false)
	local fb = CreateFrame("Frame", nil, main)
	fb:SetAllPoints(main)
	fb:EnableMouse(false)
	f.back = fb
	for _, p in ipairs(PIECES) do
		local t = (BACK[p[1]] and fb or f):CreateTexture(nil, "ARTWORK", nil, p[11])
		t:SetTexture(DIR .. p[1])
		t:SetTexCoord(0, p[2] / p[4], 0, p[3] / p[5])
		t.def = p
		Place(f, t, p)
		D[p[1]] = t
	end

	-- wanted poster: 70% opacity, so it sits back on the wall
	D.poster:SetAlpha(0.7)

	-- ghost sword: the blade slowly fades in and out over the solid plaque + hilt
	Pulse(D.blade, 1, 0.35, 2.4)

	-- elixir: slow green glow + the liquid shimmering
	local eh = Halo(f, "elixir", 0.5, 0.62, 90, 0.3, 1, 0.5)
	Pulse(eh, 0.06, 0.22, 3.2)
	local el = Inner(f, "elixir", 0.08, 0.3, 0.92, 0.97)
	Pulse(el, 0, 0.15, 3.2)

	-- gold: little star glints that catch the light now and then (each on its own rhythm)
	for _, g in ipairs({ { 0.54, 0.08, 3.1 }, { 0.31, 0.11, 4.6 }, { 0.58, 0.21, 6.2 }, { 0.64, 0.73, 3.8 }, { 0.72, 0.87, 5.4 }, { 0.13, 0.89, 4.2 } }) do
		Glint(f, "gold", g[1], g[2], 16, g[3])
	end

	-- torch: embers rising off the flame (x, y on the torch art, size, drift x, rise, seconds, wait)
	for _, m in ipairs({
		{ 0.47, 0.20, 4, 6, 70, 2.6, 0.4 }, { 0.40, 0.22, 3, -7, 55, 2.2, 1.3 }, { 0.55, 0.21, 3, 9, 62, 2.9, 0.9 },
		{ 0.50, 0.24, 4, -4, 78, 3.2, 2.1 }, { 0.43, 0.19, 3, 3, 48, 2.0, 1.7 }, { 0.53, 0.23, 3, -9, 66, 2.7, 2.6 },
		{ 0.46, 0.22, 4, 8, 58, 2.4, 3.0 },
	}) do
		Mote(f, "torch", m[1], m[2], m[3], 1, 0.55, 0.18, 0.9, m[4], m[5], m[6], m[7])
	end

	-- ale: a few faint bubbles rising off the foam
	for _, m in ipairs({ { 0.35, 0.16, 3, -2, 20, 2.6, 1.0 }, { 0.55, 0.12, 3, 3, 24, 3.0, 2.4 }, { 0.68, 0.18, 2, 2, 16, 2.2, 3.4 }, { 0.45, 0.14, 2, -3, 18, 2.8, 4.2 } }) do
		Mote(f, "ale", m[1], m[2], m[3], 1, 0.93, 0.75, 0.5, m[4], m[5], m[6], m[7])
	end

	-- sprite darter: sleeping, with the game's resting Zzz above its head
	SleepZzz(f, "whelp", 0.30, 0.22, 28)

	-- fish: hover = it winks and "Hey Boo!" appears (instant swap, no fade); the hover area is the fish, not the text
	D["fish-wink"]:SetAlpha(0)
	local hit = CreateFrame("Frame", nil, f)
	hit:SetPoint("TOPLEFT", D["fish-smile"], "TOPLEFT", D["fish-smile"]:GetWidth() * 0.2, 0)
	hit:SetPoint("BOTTOMRIGHT", D["fish-smile"], "BOTTOMRIGHT")
	hit:EnableMouse(true)
	hit:SetScript("OnEnter", function() D["fish-wink"]:SetAlpha(1); D["fish-smile"]:SetAlpha(0) end)
	hit:SetScript("OnLeave", function() D["fish-wink"]:SetAlpha(0); D["fish-smile"]:SetAlpha(1) end)
	f.fish = hit

	-- window: day or night by game time, cross-fading over 3 s when it changes (checked every 30 s)
	f.day = WantDay() and 1 or 0
	f.dayWant = f.day
	D["window-day"]:SetAlpha(f.day); D["window-night"]:SetAlpha(1 - f.day)
	f:SetScript("OnUpdate", function(s, el)
		s.tick = (s.tick or 0) + el
		if s.tick > 30 then s.tick = 0; s.dayWant = WantDay() and 1 or 0 end
		if s.day ~= s.dayWant then
			local step = el / 3
			if s.day < s.dayWant then s.day = math.min(1, s.day + step) else s.day = math.max(0, s.day - step) end
			D["window-day"]:SetAlpha(s.day); D["window-night"]:SetAlpha(1 - s.day)
		end
	end)
	return f
end

-- /evc decor still | moving: stop or restart every animation (the props themselves stay; the ghost blade shows solid)
function EVC.DecorMotion()
	local still = EVC.db.decorStill
	for _, e in ipairs(FX) do
		if still then
			e[2]:Stop()
			if e[1] == D.blade then e[1]:SetAlpha(1) else e[1]:Hide() end
		else
			e[1]:Show(); e[2]:Play()
		end
	end
	if EVC.BannerMotion then EVC.BannerMotion() end   -- the banner's sway follows the same switch
end

-- check the window right away (used by /evc decor window ...)
function EVC.DecorWindowNow()
	local f = EVC.decorFrame
	if f then f.dayWant = WantDay() and 1 or 0; f.tick = 0 end
	return WantDay()
end

-- called from EVC.ApplyLayout: show in the tavern look unless /evc decor off
function EVC.ApplyDecor(main, tav)
	local on = tav and EVC.db.decor ~= false
	if not on then
		if EVC.decorFrame then EVC.decorFrame:Hide(); EVC.decorFrame.back:Hide() end
		return
	end
	if not EVC.decorFrame then EVC.decorFrame = Build(main) end
	local f = EVC.decorFrame
	f:Show(); f.back:Show()
	-- props in front of the window border (the keg and shield hang over it; the banner still stays on top);
	-- the sword reaches into the content area, so it sits behind the cards (above the background) unless /evc decor front
	local top = main:GetFrameLevel()
	for _, c in ipairs({ main:GetChildren() }) do
		if c ~= f and c ~= f.back and c ~= main.banner and c.GetFrameLevel then top = math.max(top, c:GetFrameLevel()) end
	end
	f:SetFrameLevel(top + 5)
	f.back:SetFrameLevel(EVC.db.decorFront and top + 5 or main:GetFrameLevel() + 1)
end
