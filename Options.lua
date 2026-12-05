-- EverCalendar: the same settings as the in-window Settings page (gear button), also listed in the
-- game's Options > AddOns > EverCalendar. Changes go through EVC.SetSetting (UI.lua), so both stay in sync.
-- Every change is live except the window look, which needs a reload.
local _, ns = ...
local EVC = ns.EVC

local SCALES = { { "0.8", "Small" }, { "0.9", "Medium" }, { "1", "Large" } }
local LOOKS = { { "tavern", "Tavern" }, { "simple", "Simple" }, { "classic", "Classic" } }

local function Values()
	local db = EVC.db
	return {
		minimap = db.minimap.hide and "hide" or "show",
		chat = db.chatNotices == false and "off" or "on",
		clock = db.clock24 and "24" or "12",
		scale = tostring(db.scale or 1),
		skin = db.skin or "tavern",
		anim = db.decorStill and "off" or "on",
	}
end

-- the look only changes after a reload (the window is built once)
local function LookPending()
	return EVC.lookAtBuild ~= nil and EVC.lookAtBuild ~= (EVC.db.skin or "tavern")
end

local function Label(f, text, x, y, font)
	local fs = f:CreateFontString(nil, "OVERLAY", font or "GameFontHighlight")
	fs:SetPoint("TOPLEFT", x, y); fs:SetText(text)
	return fs
end

local function Note(f, text, x, y)
	local n = f:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
	n:SetPoint("TOPLEFT", x, y); n:SetWidth(540); n:SetJustifyH("LEFT"); n:SetText(text)
	return n
end

local function Plain(f, text, w)
	local b = CreateFrame("Button", nil, f, "UIPanelButtonTemplate")
	b:SetSize(w or 110, 22); b:SetText(text)
	return b
end

local function Check(f, y, key, label, onValue, offValue, note)
	local cb = CreateFrame("CheckButton", nil, f, "UICheckButtonTemplate")
	cb:SetPoint("TOPLEFT", 16, y)
	local fs = cb.Text or cb.text or f:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
	fs:ClearAllPoints(); fs:SetPoint("LEFT", cb, "RIGHT", 4, 1)
	fs:SetFontObject(GameFontHighlight); fs:SetText(label)
	if note then Note(f, note, 46, y - 26) end
	cb:SetScript("OnClick", function(self)
		EVC.SetSetting(key, self:GetChecked() and onValue or offValue)
	end)
	cb.key, cb.on = key, onValue
	return cb
end

-- a row of buttons; the current choice shows as a disabled (pressed-looking) button
local function Choices(f, y, label, key, list, w)
	Label(f, label, 20, y - 4)
	local btns = {}
	for i, c in ipairs(list) do
		local b = Plain(f, c[2], w)
		b:SetPoint("TOPLEFT", 160 + (i - 1) * (w + 6), y)
		b:SetScript("OnClick", function() EVC.SetSetting(key, c[1]) end)
		b.value = c[1]
		btns[i] = b
	end
	return { key = key, btns = btns }
end

local function BuildOptions()
	if not (EVC.db and EVC.SetSetting) then return end
	local f = CreateFrame("Frame")
	f.name = "EverCalendar"
	Label(f, "EverCalendar", 16, -16, "GameFontNormalLarge")
	Label(f, "Guild raid calendar and signups. The same options are on the gear button in the EverCalendar window.", 16, -40, "GameFontHighlightSmall")
	local open = Plain(f, "Open EverCalendar", 150)
	open:SetPoint("TOPRIGHT", -16, -14)
	open:SetScript("OnClick", function()
		if SettingsPanel and SettingsPanel:IsShown() then pcall(HideUIPanel, SettingsPanel) end
		if EVC.Show then EVC.Show("settings") end
	end)

	Label(f, "General", 16, -68, "GameFontNormal")
	f.checks = {
		Check(f, -86, "minimap", "Minimap button", "show", "hide"),
		Check(f, -114, "chat", "Chat messages", "on", "off",
			"\"You're now on the bench\" notices and the login line. Replies to your own clicks always show."),
	}
	f.rows = {
		Choices(f, -166, "Clock", "clock", { { "12", "12-hour" }, { "24", "24-hour" } }, 90),
		Choices(f, -216, "Window size", "scale", SCALES, 90),
	}
	Note(f, "Picking a start time when you create or edit an event still uses AM / PM.", 160, -192)
	Label(f, "Window position", 20, -252)
	local pos = Plain(f, "Reset to Center", 140)
	pos:SetPoint("TOPLEFT", 160, -248)
	pos:SetScript("OnClick", function() EVC.SetSetting("pos", "reset") end)

	Label(f, "Look", 16, -292, "GameFontNormal")
	f.rows[#f.rows + 1] = Choices(f, -312, "Window look", "skin", LOOKS, 90)
	local reload = Plain(f, "Reload Now", 110)
	reload:SetPoint("TOPLEFT", 160 + 3 * 96 + 10, -312)
	reload:SetScript("OnClick", function() ReloadUI() end)
	f.lookNote = Note(f, "", 160, -340)
	f.checks[#f.checks + 1] = Check(f, -362, "anim", "Animations", "on", "off",
		"Torch embers, glints and the ghost sword. Tavern look only.")
	Note(f, "Type |cffe8b04b/evc help|r in chat for every command.", 20, -424)

	function f.Sync()
		if not EVC.db then return end
		local val = Values()
		for _, cb in ipairs(f.checks) do cb:SetChecked(val[cb.key] == cb.on) end
		for _, r in ipairs(f.rows) do
			for _, b in ipairs(r.btns) do b:SetEnabled(b.value ~= val[r.key]) end
		end
		local pending = LookPending()
		reload:SetShown(pending)
		f.lookNote:SetText(pending and "Switches to the new look after a reload."
			or val.skin == "tavern" and "The full tavern: props, banner, wall."
			or val.skin == "simple" and "Classic window with the tavern Upcoming tab, banner and wall."
			or "The original look.")
	end
	f:SetScript("OnShow", f.Sync)

	-- modern Settings API first, the old Interface Options list as a fallback
	local ok = pcall(function()
		local cat = Settings.RegisterCanvasLayoutCategory(f, "EverCalendar")
		Settings.RegisterAddOnCategory(cat)
		EVC.optionsCategory = cat
	end)
	if not ok and InterfaceOptions_AddCategory then pcall(InterfaceOptions_AddCategory, f) end
	EVC.optionsPanel = f

	-- keep this panel current when a setting changes anywhere (gear page, slash commands)
	local set = EVC.SetSetting
	EVC.SetSetting = function(...)
		set(...)
		if f:IsVisible() then f.Sync() end
	end
end

EVC.On("PLAYER_LOGIN", function() pcall(BuildOptions) end)
