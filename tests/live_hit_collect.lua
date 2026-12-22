-- Collects hit times from the fights of others (src/04d_hit_learning.lua). Walks to where humans and demons
-- stand close together and watches from a distance with Auto Parry on. Progress and result: _G.DH_COLLECT.
-- Set _G.DH_COLLECT_SECONDS first to change the duration (default 600). Set _G.DH_COLLECT.stop = true to end it.
local ClientCtx = _G.__ClientCtxNS
assert(ClientCtx and ClientCtx.HitLearn, "run main.lua first")

local Nav, Learn = ClientCtx.Nav, ClientCtx.HitLearn
local RunService = game:GetService("RunService")
local LocalPlayer = game:GetService("Players").LocalPlayer

local WATCH_DIST, FIGHT_RADIUS, SEARCH_DIST, REST_PCT = 40, 60, 2500, 0.6
local seconds = _G.DH_COLLECT_SECONDS or 600
_G.DH_COLLECT_SECONDS = nil

local out = { done = false, before = Learn.Accepted, spots = 0 }
_G.DH_COLLECT = out

local function flat(a, b)
	return Vector3.new(a.X - b.X, 0, a.Z - b.Z).Magnitude
end

-- The spot with the most human and demon pairs in reach of each other
local function findFight(from)
	local humans, demons = {}, {}
	for _, m in ipairs(workspace.Live:GetChildren()) do
		local root, hum = m:FindFirstChild("HumanoidRootPart"), m:FindFirstChildOfClass("Humanoid")
		if root and hum and hum.Health > 0 and m ~= LocalPlayer.Character and flat(root.Position, from) < SEARCH_DIST then
			local race = m:GetAttribute("Race")
			if race == "Human" then humans[#humans + 1] = root elseif race == "Demon" then demons[#demons + 1] = root end
		end
	end
	local best, bestScore = nil, 0
	for _, d in ipairs(demons) do
		local score = 0
		for _, h in ipairs(humans) do
			if flat(d.Position, h.Position) < FIGHT_RADIUS then score += 1 end
		end
		score -= flat(d.Position, from) / SEARCH_DIST
		if score > bestScore then best, bestScore = d, score end
	end
	return best
end

task.spawn(function()
	local untilAt, target, lookAgainAt = os.clock() + seconds, nil, 0
	ClientCtx.Cfg.enabled = true
	while os.clock() < untilAt and not out.stop and ClientCtx.isAlive() do
		local dt = RunService.Heartbeat:Wait()
		local char = LocalPlayer.Character
		local root, hum = char and char:FindFirstChild("HumanoidRootPart"), char and char:FindFirstChildOfClass("Humanoid")
		if not root or not hum or hum.Health <= 0 then break end
		if os.clock() > lookAgainAt or not target or not target.Parent then
			lookAgainAt = os.clock() + 15
			local found = findFight(root.Position)
			if found ~= target then out.spots += 1 end
			target = found
		end
		local tooClose = hum.Health < hum.MaxHealth * REST_PCT
		if target and not tooClose and flat(target.Position, root.Position) > WATCH_DIST then
			Nav.travel(char, hum, root, target.Position, dt)
		else
			Nav.stop(root)
		end
		out.samples = Learn.Accepted - out.before
		out.state = target and ("%.0f studs from the fight"):format(flat(target.Position, root.Position)) or "no fight in view"
	end
	Learn.save()
	out.done = true
end)
