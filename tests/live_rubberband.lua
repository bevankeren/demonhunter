-- Compares ways to move and records every time the server pulls us back, from 1 stud up.
-- Needs a long flat lane. Options: _G.DH_RB_OPTS = { angle = degrees, length = studs, legs = { names }, custom = { leg, ... } }
-- Result: _G.DH_RB.
local ns = _G.__ClientCtxNS
assert(ns and ns.Nav, "run main.lua first")
local RunService = game:GetService("RunService")
local LocalPlayer = game:GetService("Players").LocalPlayer
local Nav = ns.Nav

local opts = _G.DH_RB_OPTS or {}
_G.DH_RB_OPTS = nil
local PULL = 1 -- studs away from where the last frame should have left us

-- bounce: turn around at the ends for `seconds` instead of one way. sprint: Nav.glideStep, which holds the game's sprint.
-- cruise: fixed altitude `height` above the start, for lanes longer than the open ground. Run legs ONE WAY to compare
-- speeds: turning around hides the pull-back (48 st/s looked clean on a 180 stud bounce and is not).
-- velocity: what we report to physics while the position is stepped. hitch: one 0.3 s frame, taken whole.
local LEGS = {
	{ name = "glide 45, velocity 0", speed = 45 },
	{ name = "glide 70, velocity 0", speed = 70 },
	{ name = "glide 70, velocity matches", speed = 70, velocity = true },
	{ name = "air 70, velocity 0", speed = 70, height = 25 },
	{ name = "air 70, velocity matches", speed = 70, height = 25, velocity = true },
	{ name = "glide 70 with a 0.3 s hitch", speed = 70, hitch = true },
	{ name = "walker 70", speed = 70, walker = true },
}

local out = { rows = {}, done = false }
_G.DH_RB = out

task.spawn(function()
	local char = LocalPlayer.Character
	local hum, hrp = char:FindFirstChildOfClass("Humanoid"), char.HumanoidRootPart
	local home = hrp.Position
	local a = math.rad(opts.angle or 0)
	local far = home + Vector3.new(math.cos(a), 0, math.sin(a)) * (opts.length or 200)
	local params = RaycastParams.new()
	params.FilterDescendantsInstances = { workspace:FindFirstChild("Live") }
	params.RespectCanCollide = true
	local stand = hum.HipHeight + hrp.Size.Y * 0.5

	local function run(leg, dest)
		local pulls, worst, travelled, frames, longest = 0, 0, 0, 0, 0
		local expected, hitchDone = nil, false
		local log, topWalk, last = {}, 0, nil
		local t0 = os.clock()
		while os.clock() - t0 < (leg.seconds or 12) do
			local dt = RunService.Heartbeat:Wait()
			longest = math.max(longest, dt)
			frames += 1
			local pos = hrp.Position
			local moved = last and (pos - last).Magnitude or 0
			if moved < 12 then travelled += moved end
			last = pos
			if expected then
				local off = Vector3.new(pos.X - expected.X, 0, pos.Z - expected.Z)
				local allowed = PULL + (leg.velocity and leg.speed * dt or 0) + ((leg.walker or leg.sprint) and leg.speed * dt * 1.5 or 0)
				if off.Magnitude > allowed then
					pulls += 1
					worst = math.max(worst, off.Magnitude)
					local back = (dest - hrp.Position) * Vector3.new(1, 0, 1)
					log[#log + 1] = ("%.2fs %+.0f"):format(os.clock() - t0, -off:Dot(back.Unit))
				end
			end
			local flat = Vector3.new(dest.X - pos.X, 0, dest.Z - pos.Z)
			if flat.Magnitude < 5 then
				if not leg.bounce then break end
				dest = dest == far and home or far
				flat = Vector3.new(dest.X - pos.X, 0, dest.Z - pos.Z)
			end

			if leg.sprint then
				Nav.glideStep(hum, hrp, dest, dt, leg.speed)
				expected = hrp.Position
				topWalk = math.max(topWalk, hum.WalkSpeed)
			elseif leg.walker then
				expected = pos
				topWalk = math.max(topWalk, hum.WalkSpeed)
				Nav.travel(char, hum, hrp, dest, dt, { speed = leg.speed })
			else
				local stepTime = math.min(dt, 0.05)
				if leg.hitch and not hitchDone and os.clock() - t0 > 1 then stepTime, hitchDone = 0.3, true end
				local dir = flat.Unit
				local nextPos = pos + dir * math.min(leg.speed * stepTime, flat.Magnitude)
				local floor = workspace:Raycast(nextPos + Vector3.new(0, 10, 0), Vector3.new(0, -80, 0), params)
				local wantY = (floor and floor.Position.Y + stand or pos.Y) + (leg.height or 0)
				if leg.cruise then wantY = home.Y + leg.height end
				local y = pos.Y + math.clamp(wantY - pos.Y, -leg.speed * stepTime, leg.speed * stepTime)
				nextPos = Vector3.new(nextPos.X, y, nextPos.Z)
				hrp.CFrame = CFrame.lookAt(nextPos, nextPos + dir)
				hrp.AssemblyLinearVelocity = leg.velocity and dir * leg.speed or Vector3.zero
				hrp.AssemblyAngularVelocity = Vector3.zero
				expected = nextPos
			end
		end
		Nav.stop()
		hrp.AssemblyLinearVelocity = Vector3.zero
		local left = Vector3.new(dest.X - hrp.Position.X, 0, dest.Z - hrp.Position.Z).Magnitude
		out.rows[#out.rows + 1] = ("%s: %d pulls, worst %.1f, %.1f s, average %.0f st/s, left %.0f, longest frame %d ms, WalkSpeed %.0f [%s]"):format(
			leg.name, pulls, worst, os.clock() - t0, travelled / (os.clock() - t0), left, longest * 1000, topWalk, table.concat(log, ", "))
	end

	local limit, cap = ns.Physics.legalSpeed, ns.Cfg.speedCap
	local ok, err = pcall(function()
		for _, leg in ipairs(opts.custom or LEGS) do
			if not opts.legs or table.find(opts.legs, leg.name) then
				ns.Physics.legalSpeed, ns.Cfg.speedCap = leg.speed, leg.speed
				run(leg, far)
				task.wait(1.5)
				if not leg.bounce then
					run(leg, home)
					task.wait(1.5)
				end
			end
		end
	end)
	ns.Physics.legalSpeed, ns.Cfg.speedCap = limit, cap
	out.error = not ok and tostring(err) or nil
	out.done = true
end)
