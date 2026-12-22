-- Live parry test against a real NPC. Walks up to the nearest valid farm target, stands
-- in its reach with Auto Parry on and never attacks. Result: _G.DH_FIGHT.
-- Set _G.DH_FIGHT_MODE first to change how we stand:
--   "back"  turn our back to the target at the start of every swing
--   "kite"  keep walking in a circle around the starting point
-- Set _G.DH_FIGHT_GROUP = true to walk to the nearest group of three or more instead (3v1).
-- Auto Parry stays on afterwards: the target follows us.
-- Stops after 75 s, or when HP drops to 55%, then walks back to where it started.
local ClientCtx = _G.__ClientCtxNS
assert(ClientCtx and ClientCtx.Movement, "run main.lua first")

-- Dying to an NPC costs a permadeath character one of its lives, and 0 lives wipes it.
assert(_G.DH_FIGHT_ALLOW_PERMADEATH or game:GetService("Players").LocalPlayer:GetAttribute("PDMode") ~= true,
	"permadeath character: set _G.DH_FIGHT_ALLOW_PERMADEATH = true only if losing it is acceptable")

local Cfg, Engine, Nav, Movement = ClientCtx.Cfg, ClientCtx.Engine, ClientCtx.Nav, ClientCtx.Movement
local RunService = game:GetService("RunService")
local LocalPlayer = game:GetService("Players").LocalPlayer

local SECONDS, RETREAT_PCT, MAX_START_DIST, STAND_DIST = 75, 0.55, 2000, 6
local GROUP_RADIUS = 45

local out = { events = {}, curves = {}, done = false, swings = 0, damageTaken = 0, hits = 0 }
_G.DH_FIGHT = out
local mode = _G.DH_FIGHT_MODE or "stand"
_G.DH_FIGHT_MODE = nil
local wantGroup = _G.DH_FIGHT_GROUP == true
_G.DH_FIGHT_GROUP = nil
out.mode = mode
local started = os.clock()
local function log(fmt, ...)
	if #out.events < 150 then
		out.events[#out.events + 1] = ("%5.2f "):format(os.clock() - started) .. fmt:format(...)
	end
end

local function flat(a, b)
	return Vector3.new(a.X - b.X, 0, a.Z - b.Z).Magnitude
end

-- Walks until `reached()` is true or the time runs out.
local function walkTo(getDest, reached, timeout)
	local char = LocalPlayer.Character
	local hrp, hum = char.HumanoidRootPart, char:FindFirstChildOfClass("Humanoid")
	local deadline, navState = os.clock() + timeout, nil
	while os.clock() < deadline and not reached() do
		local dt = RunService.Heartbeat:Wait()
		Nav.travel(char, hum, hrp, getDest(), dt)
		if Nav.describe() ~= navState then
			navState = Nav.describe()
			log("nav  %s, %.0f studs left", navState, flat(getDest(), hrp.Position))
		end
	end
	Nav.stop(hrp)
	return reached()
end

task.spawn(function()
	local char = LocalPlayer.Character
	local hrp, hum = char.HumanoidRootPart, char:FindFirstChildOfClass("Humanoid")
	local home = hrp.Position
	local correctionsBefore = Nav.Corrections
	local conns = {}

	local ok, err = pcall(function()
		local candidates = {}
		for _, m in ipairs(workspace.Live:GetChildren()) do
			if Movement.isValidFarmTarget(m, char, char:GetAttribute("Race"), "HostileNPC") then
				candidates[#candidates + 1] = m
			end
		end
		local target, best = nil, MAX_START_DIST
		for _, m in ipairs(candidates) do
			local pos, together = m.HumanoidRootPart.Position, 0
			for _, other in ipairs(candidates) do
				if flat(other.HumanoidRootPart.Position, pos) < GROUP_RADIUS then together += 1 end
			end
			local d = flat(pos, home)
			if d < best and (not wantGroup or together >= 3) then target, best = m, d end
		end
		assert(target, "no valid target within " .. MAX_START_DIST .. " studs")
		local mobRoot, mobHum = target.HumanoidRootPart, target:FindFirstChildOfClass("Humanoid")
		out.target = tostring(target:GetAttribute("NPCName"))
		log("target %s at %.0f studs, hp %d", out.target, best, mobHum.Health)

		Engine.resetStats()
		Cfg.enabled = true

		local lastHp, lastSwing = hum.Health, nil
		conns[1] = hum.HealthChanged:Connect(function(hp)
			if hp < lastHp then
				out.hits += 1
				out.damageTaken += lastHp - hp
				local swing = lastSwing and ("%s, track %.3f of %.3f"):format(lastSwing.spec.name, lastSwing.track.TimePosition,
					lastSwing.spec.hitAt or -1) or "no swing seen"
				log("HIT  -%.1f hp=%.0f (%s) last=%s", lastHp - hp, hp, swing, tostring(Engine.Stats.lastActionText))
			end
			lastHp = hp
		end)
		for _, d in ipairs(target:GetDescendants()) do
			if d:IsA("Animator") then
				conns[#conns + 1] = d.AnimationPlayed:Connect(function(track)
					local id = track.Animation and track.Animation.AnimationId:match("%d+") or "?"
					local spec = ClientCtx.Catalogs.ATTACKS[id]
					if not spec then return end
					out.swings += 1
					lastSwing = { track = track, spec = spec }
					if mode == "back" then
						local away = hrp.Position - mobRoot.Position
						hrp.CFrame = CFrame.lookAt(hrp.Position, hrp.Position + Vector3.new(away.X, 0, away.Z))
					end
					task.spawn(function() -- speed curve: elapsed, track position and speed at every speed change
						local t0, speed, points = os.clock(), nil, {}
						repeat
							if track.Speed ~= speed then
								speed = track.Speed
								points[#points + 1] = ("%.3f@%.3f x%.2f"):format(os.clock() - t0, track.TimePosition, speed)
							end
							RunService.Heartbeat:Wait()
						until not track.IsPlaying or os.clock() - t0 > 2
						out.curves[#out.curves + 1] = spec.name .. ": " .. table.concat(points, ", ")
					end)
					local d0 = flat(mobRoot.Position, hrp.Position)
					task.delay(0.1, function()
						log("SWING %s id=%s spd=%.2f hitAt=%.3f d=%.1f", spec.name, id, track.Speed, spec.hitAt or -1, d0)
					end)
				end)
			end
		end
		local function alive()
			return mobRoot.Parent and mobHum.Health > 0 and hum.Health > hum.MaxHealth * RETREAT_PCT
		end
		out.reached = walkTo(function() return mobRoot.Position end, function()
			return not alive() or flat(mobRoot.Position, hrp.Position) <= STAND_DIST
		end, 180)
		log("in reach=%s d=%.1f", tostring(out.reached), flat(mobRoot.Position, hrp.Position))

		local center = mobRoot.Position
		local lastAction, lastNote, untilAt = "", 0, os.clock() + SECONDS
		while os.clock() < untilAt and alive() do
			local dt = RunService.Heartbeat:Wait()
			local d = flat(mobRoot.Position, hrp.Position)
			if os.clock() - lastNote > 4 then
				lastNote = os.clock()
				log("mob d=%.1f dy=%.1f hp=%d nav=%s", d, mobRoot.Position.Y - hrp.Position.Y, mobHum.Health, Nav.describe())
			end
			if mode == "kite" and d < 14 then
				local angle = os.clock() * 0.9
				hum:MoveTo(center + Vector3.new(math.cos(angle), 0, math.sin(angle)) * 16)
			elseif d > STAND_DIST then
				Nav.travel(char, hum, hrp, mobRoot.Position, dt)
			elseif Nav.isWalking() then
				Nav.stop(hrp)
			end
			if Engine.Stats.lastActionText ~= lastAction then
				lastAction = Engine.Stats.lastActionText
				log("ACT  %s", lastAction)
			end
		end
		out.ended = hum.Health <= hum.MaxHealth * RETREAT_PCT and "retreat hp" or (mobHum.Health <= 0 and "target dead" or "time")
	end)
	if not ok then out.error = tostring(err) end

	out.report = Engine.exportForensicReport()
	walkTo(function() return home end, function() return flat(hrp.Position, home) < 6 or hum.Health <= 0 end, 15)
	for _, c in ipairs(conns) do c:Disconnect() end
	out.hpEnd, out.corrections = hum.Health, Nav.Corrections - correctionsBefore
	out.stats = { parry = Engine.Stats.parriesTriggered, dodge = Engine.Stats.dodgesTriggered,
		block = Engine.Stats.blocksTriggered, sparkP = Engine.Stats.oracleParrySparks, sparkB = Engine.Stats.oracleBlockSparks,
		smear = Engine.Stats.oracleDodgeSmears, unhandled = Engine.Stats.unhandledHits }
	out.done = true
end)
