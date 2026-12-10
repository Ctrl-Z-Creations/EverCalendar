-- EverCalendar: fills a raid roster from signups. Pure logic (no game calls), deterministic:
-- every client computes the same roster from the same signups, so only leader moves are synced.
--
-- Order of play (accepted signups, earliest Accept first):
--   1. leader placements (pins) stay exactly where the leader put them
--   2. main pass:  your #1 role, if it has an open slot
--   3. flex pass:  your #2, then #3 role, if one has an open slot
--   4. rebalance:  a role still short? move an in-raid player who also plays it (the one who ranked
--                  it highest, latest accept first) - only if someone waiting can take their old slot
--   5. extra:      slots beyond the role targets (size - targets) go to whoever is next, in their #1 role
--   6. bench:      everyone left, in order
-- Nobody who accepted earlier is ever pushed out by a later signup.
local _, ns = ...
local EVC = ns.EVC

local ROLES = { "T", "H", "D" }

local function RankOf(p, role)
	for i, r in ipairs(p.roles) do if r == role then return i end end
	return nil
end

function EVC.Fill(targets, size, signups, pins)
	targets = targets or {}
	size = size or 10
	pins = pins or {}
	local tgt = { T = targets.T or 0, H = targets.H or 0, D = targets.D or 0 }
	local extra = math.max(0, size - (tgt.T + tgt.H + tgt.D))

	local res = {
		raid = { T = {}, H = {}, D = {} }, bench = {}, tent = {}, decl = {},
		byPl = {}, count = { T = 0, H = 0, D = 0 }, total = 0, size = size, targets = tgt,
		cover = { T = 0, H = 0, D = 0 }, classes = {},
	}

	-- normalise signups
	local accepted = {}
	for _, s in ipairs(signups) do
		local roles = {}
		for _, r in ipairs(type(s.roles) == "table" and s.roles or {}) do
			if tgt[r] ~= nil then roles[#roles + 1] = r end
		end
		if #roles == 0 then roles = { "D" } end
		local p = { pl = s.pl, ch = s.ch, cl = s.cl, roles = roles, at = s.at or s.st0 or 0, st0 = s.st0 or 0, src = s.src, rec = s, noRole = (s.noRole and not (type(s.roles) == "table" and #s.roles > 0)) or nil }
		if s.st == "A" then accepted[#accepted + 1] = p
		elseif s.st == "T" then res.tent[#res.tent + 1] = p
		elseif s.st == "D" then res.decl[#res.decl + 1] = p end
	end
	local function order(a, b)
		if a.at ~= b.at then return a.at < b.at end
		return tostring(a.pl) < tostring(b.pl)
	end
	table.sort(accepted, order)
	table.sort(res.tent, function(a, b) if a.st0 ~= b.st0 then return a.st0 < b.st0 end return tostring(a.pl) < tostring(b.pl) end)
	table.sort(res.decl, function(a, b) return tostring(a.ch) < tostring(b.ch) end)

	local function place(p, role, manual)
		p.role, p.slot, p.manual = role, "R", manual or nil
		p.pos = RankOf(p, role) -- 1 = main role, 2+ = playing a flex role, nil = leader put them off-role
		res.count[role] = res.count[role] + 1
		res.total = res.total + 1
		res.byPl[p.pl] = p
	end
	local function bench(p, manual)
		p.slot, p.role, p.manual = "B", nil, manual or nil
		res.bench[#res.bench + 1] = p
		res.byPl[p.pl] = p
	end

	-- 1. leader placements
	local waiting = {}
	for _, p in ipairs(accepted) do
		local pin = pins[p.pl]
		if pin and not pin.del and pin.slot == "B" then
			bench(p, true)
		elseif pin and not pin.del and pin.slot == "R" and res.total < size then
			local role = (pin.role and tgt[pin.role] ~= nil) and pin.role or p.roles[1]
			place(p, role, true)
		else
			waiting[#waiting + 1] = p
		end
	end

	local function open(role) return res.count[role] < tgt[role] and res.total < size end
	local function take(i) return table.remove(waiting, i) end

	-- 2. main pass
	local i = 1
	while i <= #waiting do
		local p = waiting[i]
		if open(p.roles[1]) then place(take(i), p.roles[1]) else i = i + 1 end
	end

	-- 3. flex pass
	i = 1
	while i <= #waiting do
		local p, done = waiting[i], false
		for j = 2, #p.roles do
			if open(p.roles[j]) then place(take(i), p.roles[j]); done = true; break end
		end
		if not done then i = i + 1 end
	end

	-- 4. rebalance: fill short roles by moving flexible raiders, refilling their slot from the wait list
	for _, p in pairs(res.byPl) do if p.slot == "R" then table.insert(res.raid[p.role], p) end end
	local guard = 0
	local changed = true
	while changed and #waiting > 0 and guard < 200 do
		changed = false
		guard = guard + 1
		for _, R in ipairs(ROLES) do
			if open(R) then
				local best, bestRank, bestFiller
				for _, X in ipairs(ROLES) do
					if X ~= R then
						-- earliest waiting player who can take an X slot
						local filler
						for wi, w in ipairs(waiting) do
							if RankOf(w, X) then filler = wi break end
						end
						if filler then
							for _, p in ipairs(res.raid[X]) do
								local rk = RankOf(p, R)
								if rk and not p.manual then
									if not best or rk < bestRank or (rk == bestRank and order(best, p)) then
										best, bestRank, bestFiller = p, rk, filler
									end
								end
							end
						end
					end
				end
				-- res.raid lists are built at the end; while filling we track placements in byPl
				if best then
					local X = best.role
					res.count[X] = res.count[X] - 1
					res.total = res.total - 1
					place(best, R)
					local f = take(bestFiller)
					place(f, X)
					changed = true
				end
			end
		end
		-- keep res.raid in sync for the next round
		res.raid = { T = {}, H = {}, D = {} }
		for _, p in pairs(res.byPl) do if p.slot == "R" then table.insert(res.raid[p.role], p) end end
	end

	-- 5. extra slots beyond the role targets
	local used = 0
	while #waiting > 0 and used < extra and res.total < size do
		local p = take(1)
		place(p, p.roles[1])
		used = used + 1
	end

	-- 6. bench
	for _, p in ipairs(waiting) do bench(p) end

	-- final lists, each column in accept order
	res.raid = { T = {}, H = {}, D = {} }
	for _, p in pairs(res.byPl) do
		if p.slot == "R" then
			table.insert(res.raid[p.role], p)
			if p.cl then res.classes[p.cl] = (res.classes[p.cl] or 0) + 1 end
		end
	end
	for _, R in ipairs(ROLES) do table.sort(res.raid[R], order) end
	table.sort(res.bench, function(a, b)
		if (a.manual and 1 or 0) ~= (b.manual and 1 or 0) then return (a.manual and 1 or 0) < (b.manual and 1 or 0) end
		return order(a, b)
	end)
	-- flex coverage: accepted players (raid or bench) not in a role who could play it
	for _, p in pairs(res.byPl) do
		for _, R in ipairs(ROLES) do
			if p.role ~= R and RankOf(p, R) then res.cover[R] = res.cover[R] + 1 end
		end
	end
	return res
end

-- ---------- event types ----------
-- no roles: everyone who accepted is "going" (in accept order); a size cap puts the rest on the bench
local function FillList(size, signups, pins)
	local res = { raid = { T = {}, H = {}, D = {} }, going = {}, bench = {}, tent = {}, decl = {}, byPl = {},
		count = { T = 0, H = 0, D = 0 }, total = 0, size = size, targets = { T = 0, H = 0, D = 0 }, cover = { T = 0, H = 0, D = 0 }, classes = {} }
	local acc = {}
	for _, s in ipairs(signups) do
		local p = { pl = s.pl, ch = s.ch, cl = s.cl, roles = {}, at = s.at or s.st0 or 0, st0 = s.st0 or 0, src = s.src, rec = s }
		if s.st == "A" then acc[#acc + 1] = p elseif s.st == "T" then res.tent[#res.tent + 1] = p elseif s.st == "D" then res.decl[#res.decl + 1] = p end
	end
	table.sort(acc, function(a, b) if a.at ~= b.at then return a.at < b.at end return tostring(a.pl) < tostring(b.pl) end)
	table.sort(res.tent, function(a, b) return (a.st0 or 0) < (b.st0 or 0) end)
	table.sort(res.decl, function(a, b) return tostring(a.ch) < tostring(b.ch) end)
	local cap = (size and size > 0) and size or 100000
	local benched = {}
	for _, p in ipairs(acc) do
		local pin = pins[p.pl]
		if pin and not pin.del and pin.slot == "B" then benched[#benched + 1] = p; p.manual = true end
	end
	for _, p in ipairs(acc) do
		if not p.manual then
			if res.total < cap then
				p.slot = "R"; res.total = res.total + 1
				res.going[#res.going + 1] = p
				if p.cl then res.classes[p.cl] = (res.classes[p.cl] or 0) + 1 end
			else
				benched[#benched + 1] = p
			end
		end
		res.byPl[p.pl] = p
	end
	for _, p in ipairs(benched) do p.slot = "B"; res.bench[#res.bench + 1] = p; res.byPl[p.pl] = p end
	res.raid.D = res.going -- so invites and the game calendar see everyone going
	return res
end

-- dungeon: one roster with group-sized targets, then split into groups of 5 (leader moves stick)
local function FillGroups(ev, signups, pins)
	local per = ev.t or { T = 1, H = 1, D = 3 }
	local perSize = (per.T or 0) + (per.H or 0) + (per.D or 0)
	if perSize <= 0 then perSize = 5 end
	local accepted = 0
	for _, s in ipairs(signups) do if s.st == "A" then accepted = accepted + 1 end end
	local maxG = math.max(1, ev.groups or 1)
	-- groups that fill automatically, by signups; leaders can still place people in any group up to the max
	local gAuto = math.max(1, math.min(maxG, math.ceil(accepted / perSize)))
	local top = gAuto
	for _, s in ipairs(signups) do
		local pin = s.st == "A" and pins[s.pl]
		local want = pin and not pin.del and tonumber(pin.grp)
		if want and want <= maxG and want > top then top = want end
	end
	local tgt = { T = (per.T or 0) * top, H = (per.H or 0) * top, D = (per.D or 0) * top }
	local res = EVC.Fill(tgt, perSize * top, signups, pins)
	res.per, res.maxGroups, res.autoGroups = per, maxG, gAuto
	res.groups = {}
	for i = 1, maxG do res.groups[i] = { T = {}, H = {}, D = {}, n = 0 } end
	for _, R in ipairs(ROLES) do
		local need = per[R] or 0
		local rest = {}
		-- leader placements first
		for _, p in ipairs(res.raid[R]) do
			local pin = pins[p.pl]
			local want = pin and not pin.del and tonumber(pin.grp)
			local grp = want and res.groups[want]
			if grp and #grp[R] < need then
				table.insert(grp[R], p); p.grp = want; grp.n = grp.n + 1
			else
				rest[#rest + 1] = p
			end
		end
		for _, p in ipairs(rest) do
			local placed = false
			for i = 1, gAuto do
				local grp = res.groups[i]
				if #grp[R] < need then table.insert(grp[R], p); p.grp = i; grp.n = grp.n + 1; placed = true break end
			end
			if not placed then
				-- no open slot in the automatic groups: next group with room, else the emptiest automatic one
				for i = gAuto + 1, maxG do
					local grp = res.groups[i]
					if #grp[R] < need then table.insert(grp[R], p); p.grp = i; grp.n = grp.n + 1; placed = true break end
				end
			end
			if not placed then
				local best = 1
				for i = 1, gAuto do if res.groups[i].n < res.groups[best].n then best = i end end
				table.insert(res.groups[best][R], p); p.grp = best; res.groups[best].n = res.groups[best].n + 1
			end
		end
	end
	-- groups in use: the automatic ones plus any a leader has put people in
	local used = gAuto
	for i = gAuto + 1, maxG do if res.groups[i].n > 0 then used = i end end
	res.groupCount = used
	return res
end

function EVC.FillEvent(ev, signups, pins)
	pins = pins or {}
	if not ev.roles then return FillList(ev.size, signups, pins) end
	if ev.type == "dungeon" then return FillGroups(ev, signups, pins) end
	local size = (ev.size and ev.size > 0) and ev.size or 1000 -- no limit: everyone in their main role
	return EVC.Fill(ev.t, size, signups, pins)
end
