-- ============================================================================
-- FLUFFY (DEMON HUNTER) - 04b NAVIGATION
-- PathfindingService walker with stuck recovery, plus the speed governor every
-- CFrame-driven mover (glide, fly, speed, mission transit) must go through.
--
-- Evidence (Forest dump 20261222T102216Z, live PlaceVersion 1066):
--   * Character/LaunchGuard only looks at AssemblyLinearVelocity (>600 st/s) and
--     rolls the CFrame back, so velocity-zero CFrame stepping never trips it.
--   * Server scripts are not in the dump. A server-side anti-cheat command
--     ("anti-cheat": review / watch / show / dismiss server observations) and
--     the ServerBoundingBoxShower / ServerLagShower scripts exist, so its
--     rules are unknown. What it tolerates was measured (Physics.legalSpeed).
--     The governor keeps the total speed under that and backs off when pulled.
-- ============================================================================
local ClientCtx = rawget(_G, "__ClientCtxNS")
assert(type(ClientCtx) == "table", "[DH_AP] 01_config.lua must load before 04b_nav.lua")

local PathfindingService = game:GetService("PathfindingService")
local RunService  = ClientCtx.Services.RunService
local Workspace   = ClientCtx.Services.Workspace
local LocalPlayer = ClientCtx.Services.LocalPlayer
local Cfg         = ClientCtx.Cfg
local Physics     = ClientCtx.Physics

local Nav = {
	Corrections    = 0,
	LastCorrection = 0,
	Status         = "idle",
}
ClientCtx.Nav = Nav

-- Same list LaunchGuard treats as "legitimately moved by the game".
local FORCED_MOTION = { "UsingSkill", "PauseCharacter", "Hit", "Stun", "Ragdoll", "Grabbed", "KnockbackImmunity" }

local AGENT = {
	AgentRadius     = 2.2,
	AgentHeight     = 5.5,
	AgentCanJump    = true,
	AgentCanClimb   = false,
	WaypointSpacing = 7,
	Costs           = { Water = 12 },
}
-- Dense trees leave gaps the normal agent does not fit through. Only used when it finds no route.
local SLIM_AGENT = table.clone(AGENT)
SLIM_AGENT.AgentRadius = 1
SLIM_AGENT.AgentHeight = 5

local MIN_CAP         = 14
local BURST_COUNT     = 3
local BURST_WINDOW    = 8
local BURST_PAUSE     = 2.5
local SINGLE_PAUSE    = 0.35
local SNAP_TOLERANCE  = 6
local RECOVER_EVERY   = 1.0
local MAX_FRAME       = 0.05 -- a longer frame is not caught up, or one hitch becomes one big jump
local STEP_MEMORY     = 0.15

local gov = {
	scale       = 1,
	pausedUntil = 0,
	recent      = {},
	lastCmd     = nil,
	stepPos     = nil, -- where the last step left us
	stepAt      = 0,
	cleanSince  = 0,
	recoveredAt = 0,
}

-- ----------------------------------------------------------------------------
-- Speed governor
-- ----------------------------------------------------------------------------
local function ceiling()
	return math.clamp(tonumber(Cfg.speedCap) or Physics.legalSpeed, MIN_CAP, Physics.legalSpeed)
end

-- Highest st/s a CFrame mover may use right now. `requested` is the feature's own
-- slider value; the governor clamps it to the global cap and the back-off scale.
function Nav.speedCap(requested)
	local want = tonumber(requested) or ceiling()
	return math.max(MIN_CAP, math.min(want, ceiling()) * gov.scale)
end

-- Studs a mover may add this frame. Walking, a dash or knockback already moved us since the last step and the server
-- only sees the sum, so that part is taken off.
function Nav.stepBudget(hrp, dt, requested)
	local now, pos = os.clock(), hrp.Position
	local moved = gov.stepPos and now - gov.stepAt < STEP_MEMORY and (pos - gov.stepPos).Magnitude or 0
	gov.stepPos, gov.stepAt = pos, now
	return math.max(0, Nav.speedCap(requested) * math.min(dt, MAX_FRAME) - moved)
end

function Nav.isPaused()
	return os.clock() < gov.pausedUntil
end

local function isForcedMotion(char, hrp)
	if hrp.Anchored or hrp:FindFirstChild("__GrabAnchor") then return true end
	for _, name in ipairs(FORCED_MOTION) do
		if char:FindFirstChild(name) then return true end
	end
	return false
end

local function registerCorrection(dist)
	local now = os.clock()
	Nav.Corrections += 1
	Nav.LastCorrection = now
	Nav.LastCorrectionDist = dist

	local recent = gov.recent
	recent[#recent + 1] = now
	while recent[1] and now - recent[1] > BURST_WINDOW do
		table.remove(recent, 1)
	end

	gov.scale = math.max(MIN_CAP / ceiling(), gov.scale * 0.8)
	gov.cleanSince = now
	gov.recoveredAt = now

	if #recent >= BURST_COUNT then
		gov.pausedUntil = now + BURST_PAUSE
		Nav.Status = "cooldown"
	else
		gov.pausedUntil = math.max(gov.pausedUntil, now + SINGLE_PAUSE)
	end
end

-- Call right after writing hrp.CFrame so the next frame can tell whether the
-- server accepted the position.
function Nav.noteCommand(hrp)
	gov.lastCmd = { pos = hrp.Position, at = os.clock() }
	gov.stepPos, gov.stepAt = gov.lastCmd.pos, gov.lastCmd.at
end

-- A snap-back is the only client-visible sign of a server rejection: the root
-- ends up far from where we put it, and no game state explains the move.
local function audit(char, hrp)
	local now = os.clock()
	local cmd = gov.lastCmd
	gov.lastCmd = nil
	if cmd and now - cmd.at <= 0.25 and not isForcedMotion(char, hrp) then
		local moved = (hrp.Position - cmd.pos).Magnitude
		if moved > SNAP_TOLERANCE + Nav.speedCap() * (now - cmd.at) then
			registerCorrection(moved)
		end
	end
	if gov.scale < 1 and now - gov.cleanSince > BURST_WINDOW and now - gov.recoveredAt >= RECOVER_EVERY then
		gov.recoveredAt = now
		gov.scale = math.min(1, gov.scale + 0.05)
	end
end

-- ----------------------------------------------------------------------------
-- Raycast helpers
-- ----------------------------------------------------------------------------
local function rayParams()
	local rp = RaycastParams.new()
	rp.FilterType = Enum.RaycastFilterType.Exclude
	rp.RespectCanCollide = true
	local ignore = {}
	for _, name in ipairs({ "Live", "Thrown", "Heads" }) do
		local folder = Workspace:FindFirstChild(name)
		if folder then ignore[#ignore + 1] = folder end
	end
	if LocalPlayer.Character then ignore[#ignore + 1] = LocalPlayer.Character end
	rp.FilterDescendantsInstances = ignore
	return rp
end

-- Ground at a point far from us. Looking down from high up finds treetops and roofs, so start just above our own
-- height and go higher only where that is inside a hill (a ray from inside terrain hits nothing).
local GROUND_LOOK_HEIGHTS = { 15, 45, 90, 200 }
local function groundNear(point, params)
	for _, height in ipairs(GROUND_LOOK_HEIGHTS) do
		local hit = Workspace:Raycast(point + Vector3.new(0, height, 0), Vector3.new(0, -height - 300, 0), params)
		if hit then return hit.Position end
	end
	return nil
end

local function flatDist(a, b)
	local dx, dz = a.X - b.X, a.Z - b.Z
	return math.sqrt(dx * dx + dz * dz)
end

-- ----------------------------------------------------------------------------
-- Steering and sprint
-- Humanoid:Move after the control script gives a real MoveDirection, so the game's own sprint (animation, server
-- Running state, WalkSpeed) works exactly as if the run key were held. MoveTo leaves MoveDirection at zero.
-- ----------------------------------------------------------------------------
local STEER_STEP = "DH_NavSteer"
local STEER_HOLD = 0.25 -- seconds a direction stays valid without being refreshed

local steer = { dir = Vector3.zero, at = 0, sprintKey = nil }

local gameControls = nil
task.spawn(function()
	local ok, controls = pcall(function()
		return require(ClientCtx.Services.ReplicatedStorage.Assets.Misc.PlayerScriptsAutoLoad.PlayerControls)
	end)
	if ok and type(controls) == "table" then gameControls = controls end
end)

local function holdSprint()
	if not gameControls then return end
	if not steer.sprintKey then
		local setting = _G.Settings and _G.Settings["Toggle Sprint"]
		local key = (setting and setting.Value) and "sprintToggled" or "sprintHeld"
		if gameControls[key] then return end -- the player is sprinting already, leave it to them
		steer.sprintKey = key
	end
	gameControls[steer.sprintKey] = true
end

local function releaseSprint()
	if steer.sprintKey and gameControls then gameControls[steer.sprintKey] = false end
	steer.sprintKey = nil
end

local function steerToward(from, to)
	local flat = Vector3.new(to.X - from.X, 0, to.Z - from.Z)
	if flat.Magnitude > 0.05 then steer.dir = flat.Unit end
	steer.at = os.clock()
end

local function stepSteering()
	if os.clock() - steer.at > STEER_HOLD then
		releaseSprint()
		return
	end
	local char = LocalPlayer.Character
	local hum = char and char:FindFirstChildOfClass("Humanoid")
	if not hum then return end
	hum:Move(steer.dir, false)
	holdSprint()
end

-- Adds what the travel speed asks for on top of the running speed, along the walked path.
local function boostAlong(char, hum, hrp, target, dt, requested)
	if Nav.isPaused() or isForcedMotion(char, hrp) or char:FindFirstChild("Blocking") then return end
	local pos = hrp.Position
	local flat = Vector3.new(target.X - pos.X, 0, target.Z - pos.Z)
	local budget = Nav.stepBudget(hrp, dt, requested)
	if budget <= 0 or flat.Magnitude < 0.05 then return end

	local dir, params = flat.Unit, rayParams()
	local step = math.min(budget, flat.Magnitude)
	local wall = Workspace:Raycast(pos, dir * (step + 2), params)
	if wall and wall.Normal.Y < 0.5 then step = math.min(step, math.max(0, wall.Distance - 2)) end

	local nextPos = pos + dir * step
	local floor = Workspace:Raycast(nextPos, Vector3.new(0, -6, 0), params)
	local standY = floor and floor.Position.Y + hum.HipHeight + hrp.Size.Y * 0.5
	if standY and standY > nextPos.Y then nextPos = Vector3.new(nextPos.X, standY, nextPos.Z) end
	hrp.CFrame = hrp.CFrame + (nextPos - pos)
	Nav.noteCommand(hrp)
end

-- ----------------------------------------------------------------------------
-- Overground glide (fallback when no walkable path exists)
-- Walks the CFrame toward `dest` at the governed speed, hugging the floor and
-- stopping at walls. Returns arrived, remaining flat distance, and true when the
-- destination is straight above or below (the glide cannot climb to it).
-- ----------------------------------------------------------------------------
local ARRIVE_HEIGHT = 9
-- Stretches tried, longest first, when no path reaches the destination itself.
local SEGMENT_MIN     = 60
local SEGMENT_LENGTHS = { 160, 90, 45 }
local SEGMENT_TURNS   = { 0, 35, -35, 70, -70 } -- degrees off the straight line

function Nav.glideStep(hum, hrp, dest, dt, requested)
	local pos = hrp.Position
	local remaining = flatDist(pos, dest)
	if remaining <= 2.5 then
		local level = math.abs(pos.Y - dest.Y) < ARRIVE_HEIGHT
		return level, remaining, not level
	end
	if Nav.isPaused() then return false, remaining end

	local step = math.min(Nav.stepBudget(hrp, dt, requested), remaining)
	local dir = Vector3.new(dest.X - pos.X, 0, dest.Z - pos.Z).Unit
	local params = rayParams()

	local wall = Workspace:Raycast(pos, dir * (step + 1.5), params)
	if wall then step = math.max(0, wall.Distance - 1.5) end

	local nextXZ = pos + dir * step
	local floor = Workspace:Raycast(nextXZ + Vector3.new(0, 6, 0), Vector3.new(0, -60, 0), params)
	local standY = hum.HipHeight + hrp.Size.Y * 0.5
	local nextY = floor and (floor.Position.Y + standY) or pos.Y
	nextY = math.clamp(nextY, pos.Y - step, pos.Y + step)

	local nextPos = Vector3.new(nextXZ.X, nextY, nextXZ.Z)
	hrp.AssemblyLinearVelocity = Vector3.zero
	hrp.AssemblyAngularVelocity = Vector3.zero
	hrp.CFrame = CFrame.lookAt(nextPos, nextPos + dir)
	Nav.noteCommand(hrp)
	steerToward(pos, dest)
	return false, remaining - step
end

-- ----------------------------------------------------------------------------
-- Pathfinding walker
-- ----------------------------------------------------------------------------
local Walker = {}
Walker.__index = Walker

function Nav.newWalker(dest, opts)
	opts = opts or {}
	return setmetatable({
		dest         = dest,
		arriveRadius = opts.arriveRadius or 4,
		maxReplans   = opts.maxReplans or 4,
		state        = "idle", -- idle | planning | walking | arrived | failed
		token        = 0,
		index        = 1,
		replans      = 0,
		stuck        = 0,
		retryAt      = 0,
		failedAt     = 0,
		reason       = nil,
		waypoints    = nil,
		needReplan   = false,
		progressPos  = nil,
		progressAt   = 0,
		jumpedIndex  = nil,
		blockedConn  = nil,
	}, Walker)
end

function Walker:_dropBlocked()
	if self.blockedConn then
		self.blockedConn:Disconnect()
		self.blockedConn = nil
	end
end

function Walker:_fail(reason)
	self.state = "failed"
	self.reason = reason
	self.failedAt = os.clock()
	self:_dropBlocked()
end

function Walker:cancel()
	self.token += 1
	self:_dropBlocked()
	if self.state ~= "arrived" then self.state = "idle" end
end

function Walker:_plan(from)
	self.token += 1
	local token = self.token
	self.state = "planning"
	self.needReplan = false
	self:_dropBlocked()

	task.spawn(function()
		local function compute(goal, agent)
			local candidate = PathfindingService:CreatePath(agent)
			local computed = pcall(candidate.ComputeAsync, candidate, from, goal)
			return computed, candidate
		end
		local ok, path
		for _, agent in ipairs({ AGENT, SLIM_AGENT }) do
			ok, path = compute(self.dest, agent)
			if token ~= self.token or not ClientCtx.isAlive() then return end
			if ok and path.Status == Enum.PathStatus.Success then break end
		end

		-- Far points are often not streamed in yet, so the whole route has no path. Walk a closer stretch of it
		-- and plan again from there. Every stretch must end nearer the destination than any before it, so the
		-- walk cannot circle.
		self.partial = false
		local remaining = flatDist(from, self.dest)
		if (not ok or path.Status ~= Enum.PathStatus.Success) and remaining > SEGMENT_MIN then
			local params = rayParams()
			local heading = math.atan2(self.dest.Z - from.Z, self.dest.X - from.X)
			for _, length in ipairs(SEGMENT_LENGTHS) do
				for _, turn in ipairs(SEGMENT_TURNS) do
					if length >= remaining then break end
					local angle = heading + math.rad(turn)
					local point = from + Vector3.new(math.cos(angle) * length, 0, math.sin(angle) * length)
					local ground = groundNear(point, params)
					local goal = ground and ground + Vector3.new(0, 3, 0)
					if goal and flatDist(goal, self.dest) < (self.best or remaining) - 10 then
						local stretchOk, stretch = compute(goal, AGENT)
						if token ~= self.token or not ClientCtx.isAlive() then return end
						if stretchOk and stretch.Status == Enum.PathStatus.Success then
							ok, path, self.partial = true, stretch, true
							self.best = flatDist(goal, self.dest)
							break
						end
					end
				end
				if self.partial then break end
			end
		end

		if not ok or path.Status ~= Enum.PathStatus.Success then
			self.replans += 1
			if self.replans > self.maxReplans then
				self:_fail(ok and tostring(path.Status) or "compute error")
			else
				self.state = "idle"
				self.retryAt = os.clock() + 0.6
			end
			return
		end

		self.waypoints = path:GetWaypoints()
		self.index = 2 -- waypoint 1 is the start point
		self.progressPos = nil
		self.jumpedIndex = nil
		self.state = "walking"
		self.blockedConn = path.Blocked:Connect(function(blockedIndex)
			if token == self.token and blockedIndex >= self.index then
				self.needReplan = true
			end
		end)
	end)
end

function Walker:step(char, hum, hrp, dt, speed)
	local state = self.state
	if state == "arrived" or state == "failed" or state == "planning" then return state end

	local now = os.clock()
	local pos = hrp.Position

	if flatDist(pos, self.dest) <= self.arriveRadius and math.abs(pos.Y - self.dest.Y) < ARRIVE_HEIGHT then
		self:cancel()
		self.state = "arrived"
		return "arrived"
	end

	if state == "idle" or self.needReplan then
		if now >= self.retryAt then self:_plan(pos) end
		return self.state
	end

	-- walking
	local wps = self.waypoints
	local wp = wps[self.index]
	while wp and flatDist(pos, wp.Position) < 3.2 and math.abs(pos.Y - wp.Position.Y) < 6 do
		self.index += 1
		self.jumpedIndex = nil
		self.progressPos = nil
		wp = wps[self.index]
	end
	if not wp then
		if self.partial then self.replans = 0 end -- a finished stretch is progress, not a failed attempt
		self.needReplan = true
		return "walking"
	end

	if wp.Action == Enum.PathWaypointAction.Jump and self.jumpedIndex ~= self.index then
		self.jumpedIndex = self.index
		hum.Jump = true
	end
	steerToward(pos, wp.Position)
	boostAlong(char, hum, hrp, wp.Position, dt, speed)

	if not self.progressPos or (pos - self.progressPos).Magnitude > 1.2 then
		self.progressPos = pos
		self.progressAt = now
	elseif now - self.progressAt > 0.7 and not isForcedMotion(char, hrp) then
		self.progressAt = now
		self.stuck += 1
		if self.stuck % 2 == 1 then
			hum.Jump = true
		else
			self.replans += 1
			self.needReplan = true
			if self.replans > self.maxReplans then self:_fail("stuck") end
		end
	end
	return self.state
end

-- ----------------------------------------------------------------------------
-- Travel: one shared walker per destination; falls back to glideStep when the
-- planner cannot reach the point (island, closed gate, unstreamed terrain).
-- Returns arrived, status text.
-- ----------------------------------------------------------------------------
local FAILURE_MEMORY = 5

function Nav.travel(char, hum, hrp, dest, dt, opts)
	opts = opts or {}
	local walker = Nav._walker
	if not walker or (walker.dest - dest).Magnitude > (opts.retarget or 14) then
		if walker then walker:cancel() end
		walker = Nav.newWalker(dest, opts)
		Nav._walker = walker
	elseif walker.state == "failed" and os.clock() - walker.failedAt > FAILURE_MEMORY then
		walker = Nav.newWalker(dest, opts)
		Nav._walker = walker
	elseif walker.state == "arrived" and flatDist(hrp.Position, dest) > walker.arriveRadius + 2 then
		-- Knocked back, dashed away, or the target walked off after we arrived.
		walker = Nav.newWalker(dest, opts)
		Nav._walker = walker
	end

	if Nav.isPaused() then
		Nav.Status = "cooldown"
		return false, "cooldown"
	end

	if opts.hold and walker.state ~= "failed" then
		steer.at = 0
		walker.progressPos = nil -- standing on purpose is not being stuck
		Nav._walkingAt = os.clock()
		Nav.Status = "holding"
		return false, "holding"
	end

	local speed = opts.speed or Cfg.farmTravelSpeed
	if walker.state == "failed" then
		local arrived, _, noClimb = Nav.glideStep(hum, hrp, dest, dt, speed)
		Nav.Status = arrived and "arrived" or (noClimb and "no route" or "glide")
		return arrived, Nav.Status
	end

	local state = walker:step(char, hum, hrp, dt, speed)
	Nav.Status = state
	Nav._walkingAt = os.clock()
	return state == "arrived", state
end

-- True while the walker owns movement, planning included: with noclip still on, a character that waits for its
-- route falls through the map. Farm noclip is released meanwhile.
function Nav.isWalking()
	local walker = Nav._walker
	return walker ~= nil and walker.state ~= "failed" and walker.state ~= "arrived" and os.clock() - (Nav._walkingAt or 0) < 0.25
end

function Nav.stop()
	local walker = Nav._walker
	if walker then walker:cancel() end
	Nav._walker = nil
	steer.at = 0
	Nav.Status = "idle"
end

function Nav.describe()
	local walker = Nav._walker
	if not walker then return "idle" end
	if walker.state == "failed" then return "no path (" .. tostring(walker.reason) .. ")" end
	return walker.state
end

function Nav.start()
	if Nav.Running then return end
	Nav.Running = true
	ClientCtx.regConn(RunService.Heartbeat:Connect(function()
		if not ClientCtx.isAlive() then return end
		local char = LocalPlayer.Character
		local hrp = char and char:FindFirstChild("HumanoidRootPart")
		if hrp then audit(char, hrp) end
	end))
	-- One step after the game's control script (Input priority), which would otherwise zero the direction.
	RunService:BindToRenderStep(STEER_STEP, Enum.RenderPriority.Character.Value, stepSteering)
	ClientCtx.regCleanup(function()
		RunService:UnbindFromRenderStep(STEER_STEP)
		releaseSprint()
		Nav.stop()
	end)
end
