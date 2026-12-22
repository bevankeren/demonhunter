-- ============================================================================
-- FLUFFY (DEMON HUNTER) — 04 PURE 3D HITBOX, TRAJECTORY & 3D VISUALIZER
-- Pure geometry (lane box, circle, cone, ray, lock-on,
-- Point-Blank XZ cross-up guard, 3D swept CPA projectile intercept, track time).
-- ============================================================================
local ClientCtx = rawget(_G, "__ClientCtxNS")
assert(type(ClientCtx) == "table", "[DH_AP] 01_config.lua must load before 04_hitbox_trajectory.lua")

local Geometry = {}

local COS_MAX_LANE_ANGLE = math.cos(math.rad(105)) -- reject attackers facing >105 deg away

-- Computes remaining real-time seconds until `targetTime` on an AnimationTrack
-- Handles scaled, reversed and near-zero playback speed.
-- `release` = { windup, at, speed }: the swing plays at `windup` speed and jumps to `speed` at track position `at`.
-- The first frame still reports full speed (the slow-down replicates a moment later), hence the min().
function Geometry.computeTrackRemainingSec(timePos, targetTime, speed, release)
	local spd = tonumber(speed) or 1.0
	if spd < 0.05 then
		return nil -- paused or reversed
	end
	local tp = tonumber(timePos) or 0
	local dtAnim = targetTime - tp
	if dtAnim < -0.08 then
		return nil -- already past this hit point
	end
	if release and targetTime > release.at then
		local windup = math.max(release.at - tp, 0) / math.min(spd, release.windup)
		return windup + (targetTime - math.max(tp, release.at)) / math.max(spd, release.speed)
	end
	return dtAnim / spd
end

-- Measured on PV1066: NPC punches landed on us while we were 10.0 studs straight below them.
local DEFAULT_Y_TOL = 11

-- Pure 3D spatial hitbox evaluation
-- originCF: attacker HRP CFrame (predicted or current)
-- myPos:    defender HRP Position (predicted or current)
-- spec:     { reach, width, shape, yTol, coneHalfDeg, groundOnly }
-- pad:      extra studs from user config
-- reachMult: weapon scale multiplier (from Info/Weapons.luau)
-- lunge:    studs the attacker still travels forward before the hit
-- Returns: inHitbox (bool), dist3D (number), reason (string)
function Geometry.evalHitbox(spec, originCF, myPos, pad, reachMult, lunge)
	local p = tonumber(pad) or 0
	local mult = tonumber(reachMult) or 1.0
	local effReach = (spec.reach or 11.5) * mult + (lunge or 0)
	local effWidth = (spec.width or 7.5) * (0.5 + 0.5 * mult)
	local yTol = spec.yTol or DEFAULT_Y_TOL
	local shape = spec.shape or "lane"

	local originPos = originCF.Position
	local diff = myPos - originPos
	local horiz = Vector3.new(diff.X, 0, diff.Z)
	local horizDist = horiz.Magnitude
	local dy = diff.Y
	local dist3D = diff.Magnitude

	-- Ground-only shockwave jump evasion check (Heel Crush, Smash, Dragon Stomp, SpikeSlam, etc.)
	if spec.groundOnly and dy > 4.2 then
		return false, dist3D, "jumped_over_ground_aoe"
	end

	-- Vertical tolerance guard
	if math.abs(dy) > yTol then
		return false, dist3D, "vertical_out"
	end

	-- Point-Blank XZ Cross-Up Guard ("Stay Below" / "Hover Above" / body overlap):
	-- Two bodies in contact are 2.4 to 3.0 studs apart; in reach whatever the facing
	local pbRadius = 3.2 + 0.25 * p
	if horizDist <= pbRadius and math.abs(dy) <= yTol then
		return true, dist3D, "point_blank_xz"
	end

	if shape == "circle" then
		if horizDist <= (effReach + p) then
			return true, dist3D, "circle_in"
		end
		return false, dist3D, "circle_out"
	elseif shape == "lockon" then
		if dist3D <= (effReach + p) then
			return true, dist3D, "lockon_in"
		end
		return false, dist3D, "lockon_out"
	end

	-- Directional shapes (lane / cone / ray) compute attacker horizontal forward vector
	local look = originCF.LookVector
	local fwd = Vector3.new(look.X, 0, look.Z)
	if fwd.Magnitude < 0.001 then
		fwd = Vector3.new(0, 0, -1)
	else
		fwd = fwd.Unit
	end
	local right = Vector3.new(-fwd.Z, 0, fwd.X) -- Y-up right-hand horizontal perpendicular

	local forwardDist = horiz:Dot(fwd)
	local lateralDist = math.abs(horiz:Dot(right))

	if shape == "cone" then
		if horizDist > (effReach + p) then
			return false, dist3D, "cone_range_out"
		end
		local dirToMe = horiz.Unit
		local cosHalf = math.cos(math.rad(spec.coneHalfDeg or 50))
		if dirToMe:Dot(fwd) >= cosHalf then
			return true, dist3D, "cone_in"
		end
		return false, dist3D, "cone_angle_out"
	elseif shape == "ray" then
		if forwardDist < -1.5 or forwardDist > (effReach + p) then
			return false, dist3D, "ray_range_out"
		end
		local halfW = effWidth * 0.5 + p * 0.45
		if lateralDist <= halfW then
			return true, dist3D, "ray_in"
		end
		return false, dist3D, "ray_lateral_out"
	else
		-- Default "lane" (3D OBB in front of attacker + facing >105 deg rejection!)
		local dirToMe = horiz.Unit
		if dirToMe:Dot(fwd) < COS_MAX_LANE_ANGLE then
			return false, dist3D, "lane_facing_away"
		end
		local minBack = -2.0
		local maxFwd = effReach + p
		local halfW = effWidth * 0.5 + p * 0.5
		if forwardDist >= minBack and forwardDist <= maxFwd and lateralDist <= halfW then
			return true, dist3D, "lane_in"
		end
		return false, dist3D, "lane_oob"
	end
end

-- Seconds until the attacker is closest to us, at most `dt`. A dash slows down at its target; carried on at full
-- speed it ended up behind us, and at 340 ms ping the parry then waited until the attacker had arrived.
function Geometry.closestApproach(originPos, originVel, myPos, myVel, dt)
	local gap = Vector3.new(originPos.X - myPos.X, 0, originPos.Z - myPos.Z)
	local closing = Vector3.new(originVel.X - myVel.X, 0, originVel.Z - myVel.Z)
	local speedSq = closing:Dot(closing)
	if speedSq < 1 then return dt end
	return math.clamp(-gap:Dot(closing) / speedSq, 0, dt)
end

-- Predict attacker & defender positions forward by `dt` seconds (clamped for stability)
function Geometry.predictPositions(originCF, originVel, myPos, myVel, dt)
	local cdt = math.clamp(tonumber(dt) or 0, 0, 0.35)
	local predOriginPos = originCF.Position + Vector3.new(originVel.X, 0, originVel.Z) * cdt
	local predOriginCF  = CFrame.fromMatrix(predOriginPos, originCF.XVector, originCF.YVector, originCF.ZVector)
	local predMyPos     = myPos + Vector3.new(myVel.X, math.clamp(myVel.Y, -35, 35) * 0.4, myVel.Z) * cdt
	return predOriginCF, predMyPos
end

-- Where the server judges the hit from: we are still `rtt` plus the interpolation buffer behind our own screen,
-- while the attacker keeps chasing until impact. Measured: a punch landed at 20.6 studs on screen while running away.
local INTERP_BUFFER = 0.1
function Geometry.serverPositions(originCF, originVel, myPos, myVel, dt, rtt)
	local lag = math.clamp(rtt, 0, 0.3) + INTERP_BUFFER
	local chase = Vector3.new(originVel.X, 0, originVel.Z) * math.clamp(dt, 0, 0.35)
	return originCF + chase, myPos - Vector3.new(myVel.X, 0, myVel.Z) * lag
end

-- When and how close a projectile passes, for straight and accelerating paths
-- p0: projectile start/current position
-- v0: projectile velocity (studs/s)
-- a0: projectile acceleration (e.g. Vector3.new(0, -gravity, 0) or Vector3.zero)
-- myPos, myVel: defender position & velocity
-- radius: combined hit radius (projectile radius + character radius ~2.0)
-- maxT: lookahead window in seconds
-- Returns: willHit (bool), tEnter (number or nil), closestDist (number)
function Geometry.computeProjectileIntercept(p0, v0, a0, myPos, myVel, radius, maxT)
	local horizon = math.clamp(tonumber(maxT) or 2.0, 0.05, 5.0)
	local r = (tonumber(radius) or 5.0) + 1.8
	local rSq = r * r
	local rPos = p0 - myPos
	local rVel = v0 - myVel
	local acc = a0 or Vector3.zero

	-- Already inside
	local curDistSq = rPos.X * rPos.X + rPos.Y * rPos.Y + rPos.Z * rPos.Z
	if curDistSq <= rSq then
		return true, 0, math.sqrt(curDistSq)
	end

	-- Fast analytical quadratic solution when acceleration is zero
	if acc.Magnitude < 0.01 then
		local a = rVel:Dot(rVel)
		if a < 1e-4 then
			return false, nil, math.sqrt(curDistSq)
		end
		local b = 2 * rPos:Dot(rVel)
		local c = curDistSq - rSq
		local disc = b * b - 4 * a * c
		if disc < 0 then
			local tCpa = math.clamp(-b / (2 * a), 0, horizon)
			local d = (rPos + rVel * tCpa).Magnitude
			return false, nil, d
		end
		local sqrtD = math.sqrt(disc)
		local t1 = (-b - sqrtD) / (2 * a)
		local t2 = (-b + sqrtD) / (2 * a)
		if t2 < 0 or t1 > horizon then
			local tCpa = math.clamp(-b / (2 * a), 0, horizon)
			return false, nil, (rPos + rVel * tCpa).Magnitude
		end
		local tEnter = math.max(0, t1)
		return true, tEnter, r
	end

	-- Accelerating / parabolic trajectory: coarse 24-step scan + binary refinement
	local steps = 24
	local dtStep = horizon / steps
	local prevT = 0
	local bestDist = math.sqrt(curDistSq)
	for i = 1, steps do
		local t = i * dtStep
		local dp = rPos + rVel * t + acc * (0.5 * t * t)
		local d = dp.Magnitude
		if d < bestDist then bestDist = d end
		if d <= r then
			-- Binary search exact entry time in [prevT, t]
			local lo, hi = prevT, t
			for _ = 1, 8 do
				local mid = 0.5 * (lo + hi)
				local md = (rPos + rVel * mid + acc * (0.5 * mid * mid)).Magnitude
				if md <= r then hi = mid else lo = mid end
			end
			return true, hi, d
		end
		prevT = t
	end
	return false, nil, bestDist
end

-- ============================================================================
-- OPTIONAL LIGHTWEIGHT 3D HITBOX VISUALIZER (Workspace.CurrentCamera, zero Workspace pollution)
-- ============================================================================
local visFolder = nil
local visActive = {}

local function getVisFolder()
	if visFolder and visFolder.Parent then return visFolder end
	local cam = ClientCtx.Services.Workspace.CurrentCamera
	if not cam then return nil end
	local f = Instance.new("Folder")
	f.Name = "DH_AP_Hitbox3D"
	f.Parent = cam
	visFolder = f
	return f
end

function Geometry.drawDebugHitbox(spec, originCF, pad, reachMult, color, ttl)
	if not ClientCtx.Cfg.showHitbox3D then return end
	local folder = getVisFolder()
	if not folder then return end
	local p = tonumber(pad) or 0
	local mult = tonumber(reachMult) or 1.0
	local effReach = (spec.reach or 11.5) * mult + p
	local effWidth = (spec.width or 7.5) * (0.5 + 0.5 * mult) + p
	local yTol = (spec.yTol or DEFAULT_Y_TOL) * 1.2

	local part = Instance.new("Part")
	part.Name = "HB"
	part.Anchored = true
	part.CanCollide = false
	part.CanQuery = false
	part.CanTouch = false
	part.CastShadow = false
	part.Material = Enum.Material.ForceField
	part.Transparency = 0.72
	part.Color = color or Color3.fromRGB(255, 80, 80)

	if spec.shape == "circle" or spec.shape == "lockon" then
		part.Shape = Enum.PartType.Cylinder
		part.Size = Vector3.new(yTol, effReach * 2, effReach * 2)
		part.CFrame = CFrame.new(originCF.Position) * CFrame.Angles(0, 0, math.rad(90))
	else
		part.Shape = Enum.PartType.Block
		part.Size = Vector3.new(effWidth, yTol, effReach)
		local look = originCF.LookVector
		local flat = Vector3.new(look.X, 0, look.Z)
		flat = flat.Magnitude > 0.01 and flat.Unit or Vector3.new(0, 0, -1)
		local baseCF = CFrame.lookAt(originCF.Position, originCF.Position + flat)
		part.CFrame = baseCF * CFrame.new(0, 0, -effReach * 0.5)
	end
	part.Parent = folder
	visActive[#visActive + 1] = { part = part, expire = os.clock() + (ttl or 0.35) }
end

function Geometry.pruneDebugHitboxes()
	local now = os.clock()
	for i = #visActive, 1, -1 do
		local entry = visActive[i]
		if now >= entry.expire or not ClientCtx.Cfg.showHitbox3D then
			if entry.part and entry.part.Parent then
				pcall(function() entry.part:Destroy() end)
			end
			table.remove(visActive, i)
		end
	end
end

ClientCtx.regCleanup(function()
	for _, entry in ipairs(visActive) do
		if entry.part and entry.part.Parent then pcall(function() entry.part:Destroy() end) end
	end
	table.clear(visActive)
	if visFolder and visFolder.Parent then pcall(function() visFolder:Destroy() end) end
	visFolder = nil
end)

ClientCtx.Geometry = Geometry
