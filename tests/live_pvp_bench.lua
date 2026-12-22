-- PvP-style benchmark against slayer NPCs, one fight per breathing style. Lands a few hits so the slayer fights back,
-- then never attacks again: only Auto Parry, while moving like a player (strafes, steps in and out, stops, jumps).
-- Looks for styles not fought yet and walks between the roam points while none is near.
-- Result: _G.DH_BENCH. Options, set before running: _G.DH_BENCH_OPTS = { seconds, fight, provoke, rest, only = { Water = true }, fought = { Wind = true } }.
-- Stop early with _G.DH_BENCH.stop = true. Never targets players and skips slayers with a player next to them.
local ClientCtx = _G.__ClientCtxNS
assert(ClientCtx and ClientCtx.Movement, "run main.lua first")

local Cfg, Engine, Nav, Movement, Adapter = ClientCtx.Cfg, ClientCtx.Engine, ClientCtx.Nav, ClientCtx.Movement, ClientCtx.Adapter
local Catalogs = ClientCtx.Catalogs
local Players = game:GetService("Players")
local RunService = game:GetService("RunService")
local LocalPlayer = Players.LocalPlayer
assert(_G.DH_FIGHT_ALLOW_PERMADEATH or LocalPlayer:GetAttribute("PDMode") ~= true, "permadeath character")

local opts = _G.DH_BENCH_OPTS or {}
local SECONDS, FIGHT_SECONDS, PROVOKE_HITS = opts.seconds or 1500, opts.fight or 45, opts.provoke or 5
local RETREAT_PCT, REST_PCT, REACH, LEAVE_DIST = 0.25, opts.rest or 0.6, 6, 120
local CROWD_DIST = 40

if _G.DH_BENCH then _G.DH_BENCH.stop = true end
local out = { fights = {}, fought = opts.fought or {}, state = "start", done = false }
_G.DH_BENCH = out
local startedAt = os.clock()

local function flat(a, b)
	return Vector3.new(a.X - b.X, 0, a.Z - b.Z).Magnitude
end

local function me()
	local char = LocalPlayer.Character
	local hum = char and char:FindFirstChildOfClass("Humanoid")
	local hrp = char and char:FindFirstChild("HumanoidRootPart")
	if hum and hrp and hum.Health > 0 then return char, hum, hrp end
	return nil
end

local function running()
	return not out.stop and ClientCtx.isAlive() and os.clock() - startedAt < SECONDS
end

local function playerNear(pos)
	for _, player in ipairs(Players:GetPlayers()) do
		local root = player ~= LocalPlayer and player.Character and player.Character:FindFirstChild("HumanoidRootPart")
		if root and flat(root.Position, pos) < CROWD_DIST then return true end
	end
	return false
end

local function findSlayer(from)
	local best, bestDist = nil, math.huge
	for _, m in ipairs(workspace.Live:GetChildren()) do
		local breath, root = m:GetAttribute("Breath"), m:FindFirstChild("HumanoidRootPart")
		local hum = m:FindFirstChildOfClass("Humanoid")
		if breath and root and hum and hum.Health > hum.MaxHealth * 0.4 and not Players:GetPlayerFromCharacter(m)
			and not m:GetAttribute("NoTarget") and not m:GetAttribute("StaticDisplayNPC")
			and not out.fought[breath] and (not opts.only or opts.only[breath]) then
			local d = (root.Position - from).Magnitude
			if d < bestDist and not playerNear(root.Position) then best, bestDist = m, d end
		end
	end
	return best, bestDist
end

local function walkTo(getPos, reached, timeout)
	local deadline = os.clock() + timeout
	while running() and os.clock() < deadline and not reached() do
		local dt = RunService.Heartbeat:Wait()
		local char, hum, hrp = me()
		if not char then break end
		Nav.travel(char, hum, hrp, getPos(), dt)
	end
	Nav.stop()
	return reached()
end

local function rest()
	while running() do
		local _, hum = me()
		if hum and hum.Health >= hum.MaxHealth * REST_PCT then return end
		out.state = "resting"
		task.wait(0.5)
	end
end

-- Every attack playing nearby, because other slayers and demons join in; "*" marks the target's own
local function describeState(target, from, now)
	local list = {}
	for _, m in ipairs(workspace.Live:GetChildren()) do
		local root, hum = m:FindFirstChild("HumanoidRootPart"), m:FindFirstChildOfClass("Humanoid")
		local animator = hum and hum:FindFirstChildOfClass("Animator")
		if root and animator and m ~= LocalPlayer.Character and flat(root.Position, from) < 35 then
			for _, track in ipairs(animator:GetPlayingAnimationTracks()) do
				local spec = track.Animation and Catalogs.ATTACKS[track.Animation.AnimationId:match("%d+") or ""]
				if spec then
					list[#list + 1] = ("%s%s@%.2f/%s d%.0f"):format(m == target and "*" or "", spec.name, track.TimePosition,
						tostring(spec.hitAt), flat(root.Position, from))
				end
			end
		end
	end
	return ("%s | %s %dms ago"):format(#list > 0 and table.concat(list, "+") or "no attack playing", Engine._lastDefenseKind,
		math.floor((now - Engine._lastDefenseAt) * 1000))
end

local function fight(target)
	local _, hum, hrp = me()
	local mobRoot, mobHum = target.HumanoidRootPart, target:FindFirstChildOfClass("Humanoid")
	local breath = target:GetAttribute("Breath")
	local record = {
		breath = breath, name = target:GetAttribute("NPCName"), level = target:GetAttribute("trueLVL"), weapon = Adapter.resolveWeaponStyle(target),
		ping = math.floor(ClientCtx.getPingSec() * 1000), swings = 0, moves = {}, unknown = {}, hits = {}, lost = 0,
	}
	out.fights[#out.fights + 1] = record
	out.state = "fighting " .. breath
	local conns, startedFight = {}, os.clock()

	local function onTrack(track)
		local id = track.Animation and track.Animation.AnimationId:match("%d+")
		if not id then return end
		local spec = Catalogs.ATTACKS[id]
		if spec then
			record.swings += 1
			record.moves[spec.name] = (record.moves[spec.name] or 0) + 1
		elseif not Catalogs.NON_THREATS[id] and not Catalogs.COUNTER_STANCES[id] then
			record.unknown[id] = (record.unknown[id] or 0) + 1
		end
	end
	for _, d in ipairs(target:GetDescendants()) do
		if d:IsA("Animator") then conns[#conns + 1] = d.AnimationPlayed:Connect(onTrack) end
	end
	local lastHp = hum.Health
	conns[#conns + 1] = hum.HealthChanged:Connect(function(hp)
		if hp < lastHp - 0.5 then
			record.lost += lastHp - hp
			if #record.hits < 30 then
				record.hits[#record.hits + 1] = ("%.1fs -%.1f d=%.0f %s"):format(os.clock() - startedFight, lastHp - hp,
					flat(mobRoot.Position, hrp.Position), describeState(target, hrp.Position, os.clock()))
			end
		end
		lastHp = hp
	end)
	local mobHp, landed = mobHum.Health, 0
	conns[#conns + 1] = mobHum.HealthChanged:Connect(function(hp)
		if hp < mobHp - 0.5 then landed += 1 end
		mobHp = hp
	end)

	Engine.resetStats()
	local function alive()
		return running() and mobRoot.Parent and mobHum.Health > 0 and hum.Health > hum.MaxHealth * RETREAT_PCT
			and not playerNear(hrp.Position)
	end

	-- Hit it until it has taken enough or fights back
	local provokeUntil = os.clock() + 25
	while alive() and landed < PROVOKE_HITS and record.swings < 3 and os.clock() < provokeUntil do
		local dt = RunService.Heartbeat:Wait()
		local char = LocalPlayer.Character
		if flat(mobRoot.Position, hrp.Position) > REACH then
			Nav.travel(char, hum, hrp, mobRoot.Position, dt)
		else
			if Nav.isWalking() then Nav.stop() end
			hum:MoveTo(mobRoot.Position)
			local look = Vector3.new(mobRoot.Position.X, hrp.Position.Y, mobRoot.Position.Z)
			hrp.CFrame = CFrame.lookAt(hrp.Position, look)
			Movement.tryAutoM1(char, hum, true)
		end
	end
	record.landed, record.lostProvoking, record.swingsProvoking = landed, record.lost, record.swings

	-- Move like a player: every move lasts a moment, then another one is picked
	local pattern = { "strafe", "in", "strafe", "out", "still", "strafe", "through", "far", "in" }
	local step, moveUntil, side = 0, 0, 1
	local fightUntil = os.clock() + FIGHT_SECONDS
	while alive() and os.clock() < fightUntil do
		local dt = RunService.Heartbeat:Wait()
		local now, char = os.clock(), LocalPlayer.Character
		local offset = hrp.Position - mobRoot.Position
		local away = Vector3.new(offset.X, 0, offset.Z)
		away = away.Magnitude > 0.1 and away.Unit or Vector3.xAxis
		if away.Magnitude > 0 and flat(mobRoot.Position, hrp.Position) > 40 then
			Nav.travel(char, hum, hrp, mobRoot.Position, dt)
		else
			if Nav.isWalking() then Nav.stop() end
			if now >= moveUntil then
				step += 1
				moveUntil = now + 0.45 + (step * 37 % 10) * 0.08
				if step % 3 == 0 then side = -side end
				if step % 7 == 0 then hum.Jump = true end
			end
			local move = pattern[step % #pattern + 1]
			local across = Vector3.new(-away.Z, 0, away.X) * side
			local goal = mobRoot.Position + away * 7 + across * 10
			if move == "in" then goal = mobRoot.Position + away * 3
			elseif move == "out" then goal = mobRoot.Position + away * 18
			elseif move == "far" then goal = mobRoot.Position + away * 26 + across * 8
			elseif move == "through" then goal = mobRoot.Position - away * 8
			elseif move == "still" then goal = hrp.Position end
			hum:MoveTo(goal)
		end
	end

	local s = Engine.Stats
	record.parry, record.sparks, record.dodge, record.block, record.blockSparks, record.feints =
		s.parriesTriggered, s.oracleParrySparks, s.dodgesTriggered, s.blocksTriggered, s.oracleBlockSparks, s.feintsTriggered
	record.rtt = Adapter.lastMeasuredRttMs
	record.ended = hum.Health <= hum.MaxHealth * RETREAT_PCT and "retreat" or (mobHum.Health <= 0 and "target dead" or playerNear(hrp.Position) and "player near" or "time")
	record.seconds = math.floor(os.clock() - startedFight)
	record.report = Engine.exportForensicReport()
	for _, c in ipairs(conns) do c:Disconnect() end
	-- A slayer that never swung is no result
	if record.swings >= 5 then out.fought[breath] = true end

	out.state = "leaving"
	local from = mobRoot.Position
	local dir = Vector3.new(hrp.Position.X - from.X, 0, hrp.Position.Z - from.Z)
	dir = dir.Magnitude > 0.1 and dir.Unit or Vector3.xAxis
	walkTo(function() return from + dir * (LEAVE_DIST + 20) end, function()
		return hum.Health <= 0 or not mobRoot.Parent or flat(mobRoot.Position, hrp.Position) > LEAVE_DIST
	end, 12)
end

task.spawn(function()
	local toggle = ClientCtx.Library.Toggles.DH_Enabled
	if toggle and not Cfg.enabled then toggle:SetValue(true) end
	local roam = 1
	local ok, err = pcall(function()
		while running() do
			local char, _, hrp = me()
			if not char then
				out.state = "dead"
				task.wait(1)
				continue
			end
			rest()
			local target, dist = findSlayer(hrp.Position)
			if target then
				local root = target.HumanoidRootPart
				out.state = ("walking to %s, %d studs"):format(target:GetAttribute("Breath"), dist)
				local reached = walkTo(function() return root.Position end, function()
					return not root.Parent or not me() or flat(root.Position, hrp.Position) < 12
				end, dist / 25 + 15)
				if reached and root.Parent and me() and not playerNear(root.Position) then fight(target) end
			else
				local points = Movement.getRoamWaypoints()
				local point = points[(roam - 1) % #points + 1]
				out.state = ("looking, point %d of %d"):format((roam - 1) % #points + 1, #points)
				walkTo(function() return point end, function()
					return not me() or flat(point, hrp.Position) < 20 or findSlayer(hrp.Position) ~= nil
				end, 60)
				roam += 1
			end
		end
	end)
	if not ok then out.error = tostring(err) end
	Nav.stop()
	out.done = true
	out.state = "done"
end)
