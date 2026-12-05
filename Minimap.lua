-- EverCalendar: minimap button through LibDBIcon-1.0 + LibDataBroker-1.1 (click = open, drag = move),
-- with your next events in the tooltip. Using the shared library means minimap addons (SexyMap, square
-- minimaps, button bags, Titan/ChocolateBar-style broker bars) can find, skin and place the button.
local _, ns = ...
local EVC = ns.EVC

local NAME = "EverCalendar"
local button, ldbObj

local function FillTooltip(tt)
	tt:AddLine("EverCalendar" .. (EVC.demo and "  |cffff8040(Demo)|r" or ""), 0.91, 0.69, 0.29)
	local news = EVC.SeenCount and EVC.SeenCount() or 0
	if news > 0 then tt:AddLine(EVC.DIAMOND_TEXT .. string.format(" %d new or changed event%s", news, news == 1 and "" or "s"), 0.4, 0.85, 1) end
	if not EVC.Store() then
		tt:AddLine("Join a guild to see its events.", 0.7, 0.7, 0.7)
	else
		local list = EVC.Upcoming(14)
		if #list == 0 then tt:AddLine("No events coming up.", 0.7, 0.7, 0.7) end
		for i = 1, math.min(5, #list) do
			local ev = list[i]
			local r = EVC.RosterFor(ev)
			local mine = EVC.MySignup(ev.id)
			local status, cr, cg, cb = "not signed up", 0.6, 0.6, 0.6
			if ev.cancelled then status, cr, cg, cb = "cancelled", 1, 0.35, 0.3
			elseif mine then
				if mine.st == "A" and not ev.roles then status, cr, cg, cb = "going", 0.3, 0.9, 0.35
				elseif mine.st == "A" then
					local p = r.byPl[mine.pl]
					if p and p.slot == "R" then
						status, cr, cg, cb = (p.role == "H" and "healing" or p.role == "T" and "tanking" or "DPS") .. " (" .. EVC.Short(p.ch) .. ")", 0.3, 0.9, 0.35
					else
						status, cr, cg, cb = "bench", 1, 0.6, 0.25
					end
				elseif mine.st == "T" then status, cr, cg, cb = "tentative", 1, 0.8, 0.25
				else status, cr, cg, cb = "declined", 1, 0.35, 0.3 end
			end
			tt:AddDoubleLine((EVC.SeenChanges and EVC.SeenChanges(ev) and ("|A:" .. EVC.DIAMOND .. ":12:12|a") or "") .. EVC.FmtDay(ev.start) .. " " .. EVC.FmtTime(ev.start) .. "  " .. ev.code,
				status, 1, 1, 1, cr, cg, cb)
			if ev.roles then
				tt:AddLine(string.format("    %d/%d tanks  %d/%d healers  %d/%d DPS%s", r.count.T, r.targets.T,
					r.count.H, r.targets.H, r.count.D, r.targets.D, #r.bench > 0 and ("  +" .. #r.bench .. " bench") or ""), 0.65, 0.65, 0.65)
			else
				tt:AddLine(string.format("    %d going%s", r.total or 0, (ev.size or 0) > 0 and (" of " .. ev.size) or ""), 0.65, 0.65, 0.65)
			end
		end
	end
	tt:AddLine(" ")
	tt:AddLine("|cffe8b04bClick|r to open  |cffe8b04bDrag|r to move", 1, 1, 1)
end

-- the blue diamond: something's new or changed since you last opened the window. Its own little frame
-- above the button, so skinning addons that restyle the button's textures leave it alone.
local function AddDiamond(b)
	if not b or b.evcDiamond then return end
	local d = CreateFrame("Frame", nil, b)
	d:SetSize(19, 19)
	d:SetPoint("CENTER", b, "TOPLEFT", 8, -7)
	d:SetFrameLevel(b:GetFrameLevel() + 5)
	local dt = d:CreateTexture(nil, "OVERLAY")
	dt:SetAllPoints()
	if not pcall(dt.SetAtlas, dt, EVC.DIAMOND) or not dt:GetAtlas() then dt:SetColorTexture(0.3, 0.8, 1, 1) end
	d:Hide()
	b.evcDiamond = d
end

function EVC.BuildMinimap()
	local LibStub = _G.LibStub
	local ldb = LibStub and LibStub("LibDataBroker-1.1", true)
	local icon = LibStub and LibStub("LibDBIcon-1.0", true)
	if not (ldb and icon) then EVC.Print("minimap button: LibDBIcon / LibDataBroker didn't load.") return end
	local db = EVC.db.minimap
	-- LibDBIcon keeps its position in db.minimapPos (degrees, same direction as our old db.minimap.angle)
	if db.minimapPos == nil then db.minimapPos = db.angle or 160 end
	ldbObj = ldb:GetDataObjectByName(NAME) or ldb:NewDataObject(NAME, {
		type = "launcher",
		label = "EverCalendar",
		icon = "Interface\\AddOns\\EverCalendar\\Art\\minimap-scroll", -- Seth's gold scroll (64x64 TGA)
		OnClick = function() EVC.Toggle() end,
		OnTooltipShow = FillTooltip,
	})
	if not icon:IsRegistered(NAME) then icon:Register(NAME, ldbObj, db) end
	button = icon:GetMinimapButton(NAME)
	-- the scroll sits on top of the gold ring, a bit bigger than the ring's opening (Seth, 2026-12-04):
	-- our own texture above the border; LibDBIcon's small icon stays but is hidden (alpha 0)
	if button and not button.evcScroll then
		local t = button:CreateTexture(nil, "OVERLAY", nil, 7)
		t:SetTexture(ldbObj.icon)
		t:SetSize(28, 28)
		t:SetPoint("CENTER", button.icon or button, "CENTER", 0, 0)
		button.evcScroll = t
		if button.icon then button.icon:SetAlpha(0) end
	end
	AddDiamond(button)
	EVC.UpdateMinimap()
end

-- /evc minimap: show / hide the button
function EVC.ToggleMinimap()
	local icon = _G.LibStub and LibStub("LibDBIcon-1.0", true)
	local db = EVC.db.minimap
	db.hide = not db.hide
	if icon and icon:IsRegistered(NAME) then
		if db.hide then icon:Hide(NAME) else icon:Show(NAME) end
	end
	EVC.UpdateMinimap()
	return db.hide
end

-- for /evc demo news: is the diamond showing, and if not, why
function EVC.MinimapDiamondState()
	if not button then return "the minimap button isn't there" end
	if EVC.db.minimap.hide then return "the minimap button is hidden (/evc minimap)" end
	if EverCalendarFrame and EverCalendarFrame:IsShown() then return "the window is open: close it to see the diamond" end
	return button.evcDiamond and button.evcDiamond:IsShown() and "the diamond is on the minimap button now" or "the diamond didn't turn on"
end

function EVC.UpdateMinimap()
	if not (button and button.evcDiamond) then return end
	local ok, n = pcall(EVC.SeenCount)
	button.evcDiamond:SetShown(ok and (n or 0) > 0 and not EVC.db.minimap.hide and not (EverCalendarFrame and EverCalendarFrame:IsShown()))
end
