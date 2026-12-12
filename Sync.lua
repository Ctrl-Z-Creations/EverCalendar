-- EverCalendar: guild sync. Every addon user keeps a copy of everything and passes it on.
--   H (hello)   on login / every 15 min: "I have everything up to <since>"
--   O (offer)   "I'll answer <name>'s hello" - others drop their own answer
--   R (record)  one record; anyone who hears it merges it (higher rev wins)
--   D (done)    a guild-chat command was handled (see Chat.lua)
--   Q / G       ask for / share game calendar signups of a night (v0.6.3, GameCal.lua)
-- Messages are serialized tables (our own format, parsed safely - never loadstring'd).
local _, ns = ...
local EVC = ns.EVC

-- ---------- serializer ----------
-- s<len>:<bytes>  i<int>;  n<float>;  T  F  { key value ... }
local function Ser(v, out, depth)
	local t = type(v)
	if t == "string" then
		out[#out + 1] = "s" .. #v .. ":" .. v
	elseif t == "number" then
		if v == math.floor(v) and v > -1e15 and v < 1e15 then out[#out + 1] = string.format("i%d;", v)
		else out[#out + 1] = "n" .. string.format("%.10g", v) .. ";" end
	elseif t == "boolean" then
		out[#out + 1] = v and "T" or "F"
	elseif t == "table" then
		if depth > 8 then error("too deep") end
		out[#out + 1] = "{"
		for k, val in pairs(v) do
			if not (type(k) == "string" and k:sub(1, 1) == "_") then -- "_x" fields are local only
				Ser(k, out, depth + 1)
				Ser(val, out, depth + 1)
			end
		end
		out[#out + 1] = "}"
	end
end

function EVC.Serialize(v)
	local out = {}
	Ser(v, out, 0)
	return table.concat(out)
end

local function De(s, pos, depth)
	local c = s:sub(pos, pos)
	if c == "s" then
		local colon = s:find(":", pos + 1, true)
		if not colon then return nil end
		local len = tonumber(s:sub(pos + 1, colon - 1))
		if not len or len < 0 or colon + len > #s then return nil end
		return s:sub(colon + 1, colon + len), colon + len + 1
	elseif c == "i" or c == "n" then
		local semi = s:find(";", pos + 1, true)
		if not semi then return nil end
		local n = tonumber(s:sub(pos + 1, semi - 1))
		if not n then return nil end
		return n, semi + 1
	elseif c == "T" then return true, pos + 1
	elseif c == "F" then return false, pos + 1
	elseif c == "{" then
		if depth > 8 then return nil end
		local t, p, count = {}, pos + 1, 0
		while true do
			if p > #s then return nil end
			if s:sub(p, p) == "}" then return t, p + 1 end
			local k, np = De(s, p, depth + 1)
			if k == nil then return nil end
			local val, np2 = De(s, np, depth + 1)
			if val == nil then return nil end
			t[k] = val
			p = np2
			count = count + 1
			if count > 500 then return nil end
		end
	end
	return nil
end

function EVC.Deserialize(s)
	if type(s) ~= "string" or s == "" then return nil end
	local ok, v, nextPos = pcall(De, s, 1, 0)
	if not ok or nextPos ~= #s + 1 then return nil end
	return v
end

-- ---------- sending (with a simple throttle) ----------
local MAX = 245
local queue = {}
local budget, lastTick = 2000, nil
local ticker

local function SendRaw(text, chan, target)
	local fn = C_ChatInfo and C_ChatInfo.SendAddonMessage or SendAddonMessage
	if not fn then return true end
	local ok, res = pcall(fn, EVC.PREFIX, text, chan, target)
	if not ok then return false, "error" end
	-- newer clients return a result code (0 = success); older ones a boolean / nothing
	if type(res) == "number" then
		if res == 0 then return true end
		return false, res
	end
	if res == false then return false, "fail" end
	return true
end

local function Pump()
	local now = GetTime()
	if lastTick then budget = math.min(4000, budget + (now - lastTick) * 800) end
	lastTick = now
	while queue[1] do
		local m = queue[1]
		if m.wait and m.wait > now then break end
		if #m.text > budget then break end
		local ok, why = SendRaw(m.text, m.chan, m.target)
		if ok then
			budget = budget - #m.text - 20
			table.remove(queue, 1)
		elseif why == 11 then
			-- 11 = AddOnMessageLockdown (a boss encounter): every send fails until ENCOUNTER_END,
			-- so wait it out instead of using up the retries and dropping the message
			m.wait = now + 3
			break
		else
			m.tries = (m.tries or 0) + 1
			if m.tries > 6 then
				table.remove(queue, 1)
				EVC.Debug("dropped a sync message (" .. tostring(why) .. ")")
			else
				m.wait = now + 1.5 * m.tries -- throttled or locked down: try again a bit later
			end
			break
		end
	end
	if not queue[1] and ticker then ticker:Cancel(); ticker = nil end
end

local function Enqueue(text, chan, target)
	queue[#queue + 1] = { text = text, chan = chan or "GUILD", target = target }
	if not ticker and C_Timer.NewTicker then ticker = C_Timer.NewTicker(0.1, Pump) end
	if not C_Timer.NewTicker then Pump() end
end

local seq = 0
function EVC.Send(msg, chan, target)
	if EVC.demo then return end
	if not EVC.GuildKey() then return end
	local text = EVC.Serialize(msg)
	if #text <= MAX then
		Enqueue(text, chan, target)
		return
	end
	-- split: "~" + id(4) + part(2 hex) + total(2 hex) + data
	seq = (seq + 1) % 65536
	local id = string.format("%04x", (seq + math.random(0, 4095) * 16) % 65536)
	local size = MAX - 9
	local n = math.ceil(#text / size)
	if n > 255 then EVC.Debug("record too large to send") return end
	for i = 1, n do
		Enqueue("~" .. id .. string.format("%02x%02x", i, n) .. text:sub((i - 1) * size + 1, i * size), chan, target)
	end
end

-- ---------- receiving ----------
local parts = {}      -- [sender..id] = { n, got, list, t }
EVC.peers = {}        -- [key] = { name, t, officer }

local function Peer(sender)
	local key = EVC.Key(sender)
	local p = EVC.peers[key] or { name = EVC.Full(sender) }
	p.t = GetTime()
	EVC.peers[key] = p
	return p
end

-- merge an incoming record; returns true if it changed anything
local pendingRoster = {}
function EVC.Receive(r, sender)
	if type(r) ~= "table" or type(r.id) ~= "string" or type(r.k) ~= "string" then return false end
	if type(r.rev) ~= "number" or type(r.mod) ~= "number" or type(r.by) ~= "string" then return false end
	if r.id:find("|", 1, true) then return false end
	for k, v in pairs(r) do
		if type(v) == "string" and k ~= "id" then r[k] = v:gsub("|", "/") end -- no chat escape codes from others
	end
	local s = EVC.Store()
	if not s then return false end
	if not EVC.rosterReady then
		pendingRoster[#pendingRoster + 1] = { r, sender }
		return false
	end
	local l = s.recs[r.id]
	if l then
		if r.rev < l.rev then return false end
		if r.rev == l.rev then
			if r.mod < l.mod then return false end
			if r.mod == l.mod and r.by <= l.by then return false end
		end
	end
	-- don't accept stamps from the future (over a day ahead): someone's clock or data is off
	if r.mod > EVC.Now() + 86400 then return false end
	if not EVC.Authorized(r, l) then
		EVC.Debug("rejected " .. r.id .. " from " .. tostring(r.by))
		return false
	end
	r._unsent = nil
	s.recs[r.id] = r
	if r.mod > (s.maxMod or 0) then s.maxMod = r.mod end
	EVC.Log(r, l)
	EVC.Changed()
	return true
end

local answering = {} -- [requesterKey] = timer handle

-- fingerprint of every record changed after <since>: count + checksum of id / rev / mod.
-- A hello carries the asker's fingerprint; if mine is the same we already agree and nobody answers.
-- (Before v0.6.2 every hello - login, /reload, every 15 min per user - got the last 3 days of
-- records sent to the whole guild again, even when nothing had changed.)
local HMOD = 2147483647
function EVC.SyncDigest(s, since)
	local n, sum = 0, 0
	for id, r in pairs(s.recs) do
		if (r.mod or 0) > since then
			n = n + 1
			local h = ((r.rev or 0) * 131 + (r.mod or 0)) % HMOD
			for i = 1, #id do h = (h * 31 + id:byte(i)) % HMOD end
			sum = (sum + h) % HMOD
		end
	end
	return n, sum
end

local function HandleHello(msg, sender)
	local since = tonumber(msg[2]) or 0
	local p = Peer(sender)
	p.officer = msg[3] == 1
	p.ver = msg[4]
	-- whatever I wrote while nobody else was online goes out now
	local s = EVC.Store()
	if not s then return end
	for _, r in pairs(s.recs) do
		if r._unsent then
			r._unsent = nil
			EVC.Send({ "R", r })
		end
	end
	-- same records as they have (v0.6.2+ hellos carry a fingerprint)? then there's nothing to send
	if type(msg[5]) == "number" and type(msg[6]) == "number" then
		local n, sum = EVC.SyncDigest(s, since)
		if n == msg[5] and sum == msg[6] then return end
	end
	-- do I have anything newer than what they have?
	local list = {}
	for _, r in pairs(s.recs) do if (r.mod or 0) > since then list[#list + 1] = r end end
	if #list == 0 then return end
	table.sort(list, function(a, b) return (a.mod or 0) < (b.mod or 0) end)
	local key = EVC.Key(sender)
	if answering[key] then return end
	-- officers answer a bit sooner; whoever goes first tells the rest with an O message
	local delay = (EVC.CanRunNights() and 0.3 or 1.2) + math.random() * 2.5
	answering[key] = true
	C_Timer.After(delay, function()
		if answering[key] ~= true then answering[key] = nil return end
		answering[key] = nil
		EVC.Send({ "O", EVC.Full(sender) })
		for _, r in ipairs(list) do EVC.Send({ "R", r }) end
		EVC.Debug("sent " .. #list .. " records to " .. EVC.Short(sender))
	end)
end

local function HandleMessage(msg, sender)
	if type(msg) ~= "table" then return end
	local kind = msg[1]
	if kind == "R" then
		Peer(sender)
		EVC.Receive(msg[2], sender)
	elseif kind == "H" then
		HandleHello(msg, sender)
	elseif kind == "O" then
		Peer(sender)
		local key = EVC.Key(msg[2])
		if answering[key] then answering[key] = "cancel" end
	elseif kind == "D" then
		Peer(sender)
		if EVC.ChatHandled then EVC.ChatHandled(msg[2]) end
	elseif kind == "G" then -- v0.6.3: someone's game calendar signups for a night (GameCal.lua)
		Peer(sender)
		if EVC.GameOnShared then EVC.GameOnShared(msg, sender) end
	elseif kind == "Q" then -- v0.6.3: someone asks for those
		Peer(sender)
		if EVC.GameOnAsk then EVC.GameOnAsk(msg, sender) end
	end
end

local heldWhileDemo = {}
function EVC.OnAddonMessage(prefix, text, chan, sender)
	if prefix ~= EVC.PREFIX then return end
	if EVC.demo then
		-- demo mode swaps in fake data; keep real messages until demo is switched off
		if #heldWhileDemo < 2000 then heldWhileDemo[#heldWhileDemo + 1] = { prefix, text, chan, sender } end
		return
	end
	if EVC.IsSecret(text) or EVC.IsSecret(sender) then return end
	if type(text) ~= "string" or type(sender) ~= "string" then return end
	if EVC.Key(sender) == EVC.Key(EVC.Me()) then return end
	-- guild channel only: nothing sends whispers (chat signups are gone), and a whisper can come from
	-- anyone, in or out of the guild
	if chan ~= "GUILD" then return end
	if text:sub(1, 1) == "~" then
		local id, i, n = text:sub(2, 5), tonumber(text:sub(6, 7), 16), tonumber(text:sub(8, 9), 16)
		if not i or not n or i < 1 or i > n then return end
		local key = sender .. id
		local b = parts[key]
		if not b or b.n ~= n then b = { n = n, got = 0, list = {} }; parts[key] = b end
		b.t = GetTime()
		if not b.list[i] then b.got = b.got + 1 end
		b.list[i] = text:sub(10)
		if b.got < n then return end
		parts[key] = nil
		text = table.concat(b.list)
	end
	HandleMessage(EVC.Deserialize(text), sender)
end

function EVC.ReplayHeld()
	local list = heldWhileDemo
	heldWhileDemo = {}
	for _, m in ipairs(list) do EVC.OnAddonMessage(m[1], m[2], m[3], m[4]) end
end

-- ---------- hello ----------
function EVC.SendHello(manual)
	local s = EVC.Store()
	if not s then
		if manual then EVC.Print("you need to be in a guild to sync.") end
		return
	end
	-- ask for everything changed in the last 3 days before my newest record (clock slack)
	local since = math.max(0, (s.maxMod or 0) - 3 * 86400)
	if manual then since = 0 end
	-- /evc sync asks for everything, so it sends no fingerprint (everyone with records answers)
	local n, sum
	if not manual then n, sum = EVC.SyncDigest(s, since) end
	EVC.Send({ "H", since, EVC.CanRunNights() and 1 or 0, 2, n, sum })
	if manual then EVC.Print("asked the guild for updates.") end
end

function EVC.Push(r)
	EVC.Send({ "R", r })
end

function EVC.SyncReady()
	for _, x in ipairs(pendingRoster) do EVC.Receive(x[1], x[2]) end
	pendingRoster = {}
	if EVC.helloSent then return end
	EVC.helloSent = true
	C_Timer.After(4, function() EVC.SendHello() end)
	if C_Timer.NewTicker then
		C_Timer.NewTicker(900, function() EVC.SendHello() end)
		C_Timer.NewTicker(30, function()
			local now = GetTime()
			for k, b in pairs(parts) do if now - (b.t or now) > 60 then parts[k] = nil end end
		end)
	end
end

function EVC.SyncInit()
	if C_ChatInfo and C_ChatInfo.RegisterAddonMessagePrefix then
		pcall(C_ChatInfo.RegisterAddonMessagePrefix, EVC.PREFIX)
	elseif RegisterAddonMessagePrefix then
		pcall(RegisterAddonMessagePrefix, EVC.PREFIX)
	end
	EVC.On("CHAT_MSG_ADDON", function(_, prefix, text, chan, sender) EVC.OnAddonMessage(prefix, text, chan, sender) end)
end

-- online addon users (for chat-command elections)
function EVC.OnlinePeers()
	local list = {}
	local now = GetTime()
	for key, p in pairs(EVC.peers) do
		local m = EVC.Member(p.name)
		if now - (p.t or 0) < 3600 and (not m or m.online) then list[#list + 1] = p end
	end
	return list
end

function EVC.Status()
	local s = EVC.Store()
	local n = 0
	if s then for _ in pairs(s.recs) do n = n + 1 end end
	local peers = EVC.OnlinePeers()
	EVC.Print(string.format("guild: %s, %d records, %d other addon users heard from, officer: %s, raid leader rank: %s, queue: %d",
		tostring(EVC.GuildName() or "none"), n, #peers, EVC.IsOfficer() and "yes" or "no", EVC.IsRaidLeaderRank() and "yes" or "no", #queue))
end
