-- EverCalendar: guild-chat signups for players without the addon.
--   !sign [code] <role> [role...]   accept (roles in your order of preference)
--   !tent [code] [roles]            tentative
--   !decline [code]                 decline
-- One addon user answers (officers first, then alphabetical); the rest stand by and only step in
-- if nobody answered within a few seconds.
local _, ns = ...
local EVC = ns.EVC

local VERBS = {
	["!sign"] = "A", ["!signup"] = "A", ["!accept"] = "A", ["!yes"] = "A",
	["!tent"] = "T", ["!tentative"] = "T", ["!maybe"] = "T",
	["!decline"] = "D", ["!no"] = "D", ["!out"] = "D",
}
local ROLE_WORDS = {
	tank = "T", tanks = "T", t = "T", prot = "T",
	heal = "H", heals = "H", healer = "H", healing = "H", h = "H", resto = "H", holy = "H",
	dps = "D", dd = "D", damage = "D", d = "D", melee = "D", ranged = "D",
}
EVC.CHAT_VERBS, EVC.CHAT_ROLES = VERBS, ROLE_WORDS

-- events you can sign up for by chat: starting in the next 24 hours, or already under way
function EVC.ChatWindowEvents()
	local now = EVC.Now()
	local list = {}
	for _, ev in ipairs(EVC.Events(now - 6 * 3600, now + 24 * 3600)) do
		if not ev.cancelled and ev.finish > now and ev.start <= now + 24 * 3600 then list[#list + 1] = ev end
	end
	-- the same raid twice in the window gets numbered codes (BD1, BD2) by start time
	local byCode = {}
	for _, ev in ipairs(list) do
		local c = (ev.code or "?"):upper()
		byCode[c] = byCode[c] or {}
		table.insert(byCode[c], ev)
	end
	for c, evs in pairs(byCode) do
		for i, ev in ipairs(evs) do ev.chatCode = (#evs > 1) and (c .. i) or c end
	end
	return list
end

-- parse a guild message; returns nil if it isn't one of ours
function EVC.ParseCommand(text)
	if type(text) ~= "string" or text:sub(1, 1) ~= "!" then return nil end
	local words = {}
	for w in text:lower():gmatch("%S+") do words[#words + 1] = w end
	local status = VERBS[words[1] or ""]
	if not status then return nil end
	local cmd = { status = status, roles = {}, code = nil, unknown = {} }
	local seen = {}
	for i = 2, #words do
		-- "heal/dps" or "heal,dps" -> split
		local pieces = {}
		for piece in words[i]:gmatch("[^,/>]+") do pieces[#pieces + 1] = piece end
		for _, piece in ipairs(pieces) do
			local role = ROLE_WORDS[piece]
			if role then
				if not seen[role] then cmd.roles[#cmd.roles + 1] = role; seen[role] = true end
			elseif not cmd.code and piece:match("^%a+%d?$") then
				cmd.code = piece:upper()
			elseif piece ~= "" then
				cmd.unknown[#cmd.unknown + 1] = piece
			end
		end
	end
	return cmd
end

local function RoleList(roles)
	local t = {}
	for _, r in ipairs(roles) do t[#t + 1] = EVC.ROLE_WORD[r] end
	return table.concat(t, " > ")
end

-- work out the answer to a command (pure apart from the signup write); returns reply text
function EVC.HandleCommand(sender, text)
	local cmd = EVC.ParseCommand(text)
	if not cmd then return nil end
	local char = EVC.Full(sender)
	local member = EVC.Member(char)
	if not member then return nil end -- only guild members
	local class = member.class
	local events = EVC.ChatWindowEvents()
	if #events == 0 then return "EverCalendar: no events in the next 24 hours." end

	local ev
	if cmd.code then
		local same = 0
		for _, e in ipairs(events) do
			if e.chatCode == cmd.code then ev = e end
			if (e.code or ""):upper() == cmd.code then same = same + 1 end
		end
		if not ev and same == 0 then
			-- it wasn't a raid code after all ("!sign heals pls")
			cmd.unknown[#cmd.unknown + 1] = cmd.code:lower()
			cmd.code = nil
		end
		-- same > 1 and no number ("BD" while BD1 and BD2 exist): ask which one
	end
	if not ev and not cmd.code and #events == 1 then ev = events[1] end
	if not ev then
		local opts = {}
		for _, e in ipairs(events) do
			local example = "!" .. (cmd.status == "A" and "sign" or cmd.status == "T" and "tent" or "decline") .. " " .. e.chatCode
			if cmd.status ~= "D" and #cmd.roles > 0 then example = example .. " " .. RoleList(cmd.roles):gsub(" > ", " ") end
			opts[#opts + 1] = example .. " (" .. EVC.FmtServer(e.start) .. ")"
		end
		local head = #events == 1 and "EverCalendar: no event with that code. Try: " or
			string.format("EverCalendar: %d events in the next 24h - add the code: ", #events)
		return head .. table.concat(opts, " or ") .. " (server time)"
	end

	-- roles: what they typed, else what they used before, else their class's only role
	local roles = {}
	for _, r in ipairs(cmd.roles) do if EVC.CanPlay(class, r) then roles[#roles + 1] = r end end
	local dropped = #cmd.roles - #roles
	if #roles == 0 then roles = EVC.SuggestRoles(char, class) end
	if not ev.roles then roles = {} end
	if ev.roles and cmd.status ~= "D" and #roles == 0 then
		local can = {}
		for _, r in ipairs(EVC.ClassRoles(class)) do can[#can + 1] = EVC.ROLE_WORD[r] end
		return string.format("EverCalendar: which role? e.g. !sign %s %s", ev.chatCode, table.concat(can, " "))
	end

	local pid = EVC.PlayerOf(char)
	local old = EVC.Signups(ev.id)[pid]
	if cmd.status == "D" and #roles == 0 and old and old.roles then roles = old.roles end
	EVC.SignUp(ev, cmd.status, char, class, roles, "chat", pid)

	local when = string.format("%s %s", ev.name, EVC.FmtServer(ev.start))
	local reply
	if cmd.status == "A" then
		reply = string.format("EverCalendar: signed %s for %s%s.", EVC.Short(char), when, #roles > 0 and (": " .. RoleList(roles)) or "")
	elseif cmd.status == "T" then
		reply = string.format("EverCalendar: %s is tentative for %s%s. Tentative doesn't hold a spot.", EVC.Short(char), when, #roles > 0 and (" (" .. RoleList(roles) .. ")") or "")
	else
		reply = string.format("EverCalendar: %s declined %s.", EVC.Short(char), when)
	end
	if dropped > 0 and ev.roles then reply = reply .. " (left out roles your class can't play)" end
	return reply
end

-- ---------- who answers ----------
local handled = {}   -- [hash] = time
local pending = {}   -- [hash] = true while waiting our turn

local function Hash(sender, text) return EVC.Key(sender) .. ":" .. text:lower():gsub("%s+", " ") end

function EVC.ChatHandled(hash)
	if type(hash) == "string" then handled[hash] = GetTime() end
end

-- my place in line: officers and raid leaders first, then alphabetical by name
function EVC.ChatPosition()
	local me = EVC.Me()
	local list = { { name = me, officer = EVC.CanRunNights(me) } }
	for _, p in ipairs(EVC.OnlinePeers()) do
		list[#list + 1] = { name = p.name, officer = EVC.CanRunNights(p.name) }
	end
	table.sort(list, function(a, b)
		if a.officer ~= b.officer then return a.officer end
		return EVC.Key(a.name) < EVC.Key(b.name)
	end)
	for i, p in ipairs(list) do if EVC.Key(p.name) == EVC.Key(me) then return i end end
	return 1
end

function EVC.Reply(target, text)
	if EVC.demo then
		EVC.Print("|cffb0b0ff[demo reply to " .. EVC.Short(target) .. "]|r " .. text)
		return
	end
	local send = (C_ChatInfo and C_ChatInfo.SendChatMessage) or SendChatMessage
	if EVC.db.chatReply == "guild" then
		pcall(send, text, "GUILD")
	else
		pcall(send, text, "WHISPER", nil, target)
	end
end

function EVC.OnGuildChat(text, sender)
	if EVC.IsSecret(text) or EVC.IsSecret(sender) then return end
	if type(text) ~= "string" or text:sub(1, 1) ~= "!" then return end
	if not EVC.ParseCommand(text) then return end
	if not EVC.Store() then return end
	local hash = Hash(sender, text)
	local now = GetTime()
	for h, t in pairs(handled) do if now - t > 60 then handled[h] = nil end end
	if handled[hash] or pending[hash] then return end
	local pos = EVC.ChatPosition()
	pending[hash] = true
	C_Timer.After((pos - 1) * 3, function()
		pending[hash] = nil
		if handled[hash] then return end
		handled[hash] = GetTime()
		local ok, reply = pcall(EVC.HandleCommand, sender, text)
		if not ok then EVC.Debug("chat command error: " .. tostring(reply)) return end
		EVC.Send({ "D", hash })
		if reply then EVC.Reply(EVC.Full(sender), reply) end
	end)
end

function EVC.ChatInit()
	EVC.On("CHAT_MSG_GUILD", function(_, text, sender) EVC.OnGuildChat(text, sender) end)
end
