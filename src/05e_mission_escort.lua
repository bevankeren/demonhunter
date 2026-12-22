-- ============================================================================
-- FLUFFY (DEMON HUNTER), 05E MISSION ESCORT
-- The villager walks after us, so we lead it along the streets and around dead ends.
-- ============================================================================
do
	local ClientCtx = rawget(_G, "__ClientCtxNS")
	assert(type(ClientCtx) == "table", "[DH_AP] 01_config.lua must load before 05e_mission_escort.lua")

	local Workspace          = ClientCtx.Services.Workspace
	local LocalPlayer        = ClientCtx.Services.LocalPlayer
	local PathfindingService = game:GetService("PathfindingService")
	local AutoMission        = ClientCtx.AutoMission

	local ESCORT_SPEED = 34
	local ESCORT_TETHER = 40
	local FIRST_AMBUSH_WAIT = 400

	local Escort = {}
	local state

	function Escort.reset(now)
		state = {
			waypoints = nil,
			waypointIndex = 1,
			pathAt = 0,
			computing = false,
			-- The villager does not walk before the first ambush is beaten (it came 130 to 284 s into the mission)
			startedAt = nil,
			hasWalked = false,
			lastVipPos = nil,
			lastVipMove = 0,
			bestGoalDistance = math.huge,
			bestGoalAt = now,
			-- A detour is one committed way out of a dead end
			detourDir = nil,
			detourOrigin = nil,
			detourDistance = 55,
			detourUntil = 0,
			lastTurnAt = 0,
			avoidZones = {}, -- { pos, radius, expireAt }
		}
	end
	Escort.reset(os.clock())

	-- Street level only: with roofs, trees and props excluded the escort path stays off the roofs
	local function resolveStreetGroundY(x, z, refY)
		local rp = RaycastParams.new()
		rp.FilterType = Enum.RaycastFilterType.Exclude
		rp.RespectCanCollide = true
		local excl = {}
		for _, n in ipairs({ "Live", "Thrown", "Heads", "NewTrees", "Yasu's_Stylized_Tree_Pack", "Props", "Brushables", "MapProps", "Clothes", "InvisibleWalls", "DarknessBarriers", "Debris", "SnowForest" }) do
			local f = Workspace:FindFirstChild(n)
			if f then excl[#excl + 1] = f end
		end
		local mapF = Workspace:FindFirstChild("Map")
		if mapF then
			local bld = mapF:FindFirstChild("Buildings")
			if bld then excl[#excl + 1] = bld end
			local loose = mapF:FindFirstChild("Loose Parts")
			if loose then excl[#excl + 1] = loose end
		end
		if LocalPlayer.Character then excl[#excl + 1] = LocalPlayer.Character end
		rp.FilterDescendantsInstances = excl
		local topY = math.max((refY or 60) + 180, 450)
		local hit = Workspace:Raycast(Vector3.new(x, topY, z), Vector3.new(0, -(topY + 400), 0), rp)
		if hit then
			return hit.Position.Y
		end
		return nil
	end

	local function isPosInAvoidZones(pos, now)
		for _, z in ipairs(state.avoidZones) do
			local r = z.radius or 48
			if now < z.expireAt and (Vector3.new(pos.X - z.pos.X, 0, pos.Z - z.pos.Z)).Magnitude < r then
				return true
			end
		end
		return false
	end

	-- True when a step enters an avoid zone or goes deeper into one; walking out is fine
	local function isMovingIntoAvoidZone(fromPos, toPos, now)
		for _, z in ipairs(state.avoidZones) do
			local r = z.radius or 48
			if now < z.expireAt then
				local dFrom = Vector3.new(fromPos.X - z.pos.X, 0, fromPos.Z - z.pos.Z).Magnitude
				local dTo   = Vector3.new(toPos.X - z.pos.X, 0, toPos.Z - z.pos.Z).Magnitude
				if dTo < r and dTo < (dFrom - 1.5) then
					return true
				end
			end
		end
		return false
	end

	local function addAvoidZone(pos, radius, ttl, now)
		for _, z in ipairs(state.avoidZones) do
			if (Vector3.new(pos.X - z.pos.X, 0, pos.Z - z.pos.Z)).Magnitude < 25 then
				z.expireAt = math.max(z.expireAt, now + ttl)
				z.radius = math.max(z.radius or 48, radius)
				return
			end
		end
		state.avoidZones[#state.avoidZones + 1] = {
			pos = pos,
			radius = radius,
			expireAt = now + ttl,
		}
		if #state.avoidZones > 14 then
			table.remove(state.avoidZones, 1)
		end
	end

	local function buildStreetRaycastParams(myChar, vipModel)
		local rp = RaycastParams.new()
		rp.FilterType = Enum.RaycastFilterType.Exclude
		rp.RespectCanCollide = true
		local excl = {}
		if myChar then excl[#excl + 1] = myChar end
		if vipModel then excl[#excl + 1] = vipModel end
		local live = Workspace:FindFirstChild("Live")
		if live then excl[#excl + 1] = live end
		local thrown = Workspace:FindFirstChild("Thrown")
		if thrown then excl[#excl + 1] = thrown end
		rp.FilterDescendantsInstances = excl
		return rp
	end

	local function hasClearStreetLOS(fromPos, toPos, myChar, vipModel)
		local rp = buildStreetRaycastParams(myChar, vipModel)
		local origin = fromPos + Vector3.new(0, 1.4, 0)
		local delta = (toPos + Vector3.new(0, 1.4, 0)) - origin
		if delta.Magnitude < 0.5 then return true end
		local hit = Workspace:Raycast(origin, delta, rp)
		return hit == nil
	end

	local function measureStreetClearance(fromPos, dir, maxDist, myChar, vipModel)
		local rp = buildStreetRaycastParams(myChar, vipModel)
		local origin = fromPos + Vector3.new(0, 1.4, 0)
		local hit = Workspace:Raycast(origin, dir * maxDist, rp)
		local clearDist = hit and hit.Distance or maxDist
		local probeDist = math.min(12, math.max(3, clearDist * 0.7))
		local probe = fromPos + dir * probeDist
		local fl = Workspace:Raycast(probe + Vector3.new(0, 6, 0), Vector3.new(0, -28, 0), rp)
		local walkable = (fl ~= nil) and (math.abs(fl.Position.Y - fromPos.Y) <= 14)
		return clearDist, walkable
	end

	-- Looks in 12 directions for the most open street, including side streets that open around a corner
	local function pickBestEscapeDirection(vPos, areaPos, myChar, vipModel, now, prevDir)
		local rp = buildStreetRaycastParams(myChar, vipModel)

		local goalDir = areaPos and Vector3.new(areaPos.X - vPos.X, 0, areaPos.Z - vPos.Z) or Vector3.new(0, 0, -1)
		goalDir = (goalDir.Magnitude > 0.1) and goalDir.Unit or Vector3.new(0, 0, -1)

		local bestDir, bestScore = nil, -1e9
		for deg = 0, 330, 30 do
			local rad = math.rad(deg)
			local dir = Vector3.new(math.cos(rad), 0, math.sin(rad))
			local hit = Workspace:Raycast(vPos + Vector3.new(0, 1.4, 0), dir * 48, rp)
			local clearDist = hit and hit.Distance or 48
			-- Check walkable floor ahead
			local probe = vPos + dir * math.min(12, math.max(3.5, clearDist * 0.75))
			local fl = Workspace:Raycast(probe + Vector3.new(0, 6, 0), Vector3.new(0, -28, 0), rp)
			if fl and math.abs(fl.Position.Y - vPos.Y) <= 14 then
				local score = clearDist * 2.5
				-- An alley that opens into a side street scores higher,
				-- but not above a road that is already wide open (clearDist >= 36)
				if clearDist >= 8 and clearDist < 36 then
					local leftD = Vector3.new(-dir.Z, 0, dir.X)
					local rightD = Vector3.new(dir.Z, 0, -dir.X)
					local cornerD = math.min(20, math.max(6, clearDist - 2.5))
					local cPos = vPos + dir * cornerD + Vector3.new(0, 1.4, 0)
					local hL = Workspace:Raycast(cPos, leftD * 30, rp)
					local hR = Workspace:Raycast(cPos, rightD * 30, rp)
					local cL = hL and hL.Distance or 30
					local cR = hR and hR.Distance or 30
					local maxSide = math.max(cL, cR)
					if maxSide >= 16 then
						score += 28.0 + math.min(maxSide, 30) * 0.6
						local bestSideDir = (cL >= cR) and leftD or rightD
						score += bestSideDir:Dot(goalDir) * 14.0
					end
				end
				-- Roads toward the goal score higher the more open they are
				if clearDist >= 24 then
					score += dir:Dot(goalDir) * 18.0
				elseif clearDist >= 16 then
					score += dir:Dot(goalDir) * 8.0
				end
				-- Turning back down the alley we came from scores lower
				if prevDir and dir:Dot(-prevDir) > 0.55 then
					score -= 45.0
				end
				-- Going deeper into a known dead end scores much lower
				if isMovingIntoAvoidZone(vPos, vPos + dir * math.min(20, clearDist), now) then
					score -= 60.0
				end
				if score > bestScore then
					bestScore = score
					bestDir = dir
				end
			end
		end
		return bestDir
	end

	-- Plans the escort route in the background: no jumping, no buildings, and every segment is checked
	-- with a raycast because the navmesh ignores some walls
	local function requestEscortPathAsync(fromPos, areaPos, myChar, vipModel, now)
		if state.computing then return end
		if (now - state.pathAt) < 2.2 then return end
		local planned = state -- a new mission replaces it
		state.computing = true
		state.pathAt = now

		task.spawn(function()
			local ok, wps = pcall(function()
				local flat = Vector3.new(areaPos.X - fromPos.X, 0, areaPos.Z - fromPos.Z)
				local dist = flat.Magnitude
				if dist < 8 then return { areaPos } end
				local baseDir = flat.Unit

				local candidates = {}
				if dist <= 340 then
					candidates[#candidates + 1] = areaPos
				end
				for _, segLen in ipairs({ math.min(dist, 220), math.min(dist, 120), math.min(dist, 55) }) do
					for _, deg in ipairs({ 0, 25, -25, 55, -55, 85, -85, 115, -115, 145, -145, 180 }) do
						local rad = math.rad(deg)
						local c, s = math.cos(rad), math.sin(rad)
						local dir = Vector3.new(baseDir.X * c - baseDir.Z * s, 0, baseDir.X * s + baseDir.Z * c)
						local tx = fromPos.X + dir.X * segLen
						local tz = fromPos.Z + dir.Z * segLen
						local sy = resolveStreetGroundY(tx, tz, fromPos.Y)
						if sy and math.abs(sy - fromPos.Y) <= 45 then
							local cand = Vector3.new(tx, sy + 1.0, tz)
							if not isPosInAvoidZones(cand, os.clock()) then
								candidates[#candidates + 1] = cand
							end
						end
					end
				end

				local nowCheck = os.clock()
				for _, segGoal in ipairs(candidates) do
					local path = PathfindingService:CreatePath({
						AgentRadius = 3.2,
						AgentHeight = 5.5,
						AgentCanJump = false,
						WaypointSpacing = 9,
					})
					path:ComputeAsync(fromPos, segGoal)
					if path.Status == Enum.PathStatus.Success or path.Status == Enum.PathStatus.ClosestNoPath then
						local raw = path:GetWaypoints()
						if raw and #raw >= 2 then
							local pts = {}
							local invalid = false
							local prevPt = fromPos
							for i = 2, #raw do
								local wpPos = raw[i].Position
								if wpPos.Y <= fromPos.Y + 14 then
									if i <= 6 and isPosInAvoidZones(wpPos, nowCheck) then
										invalid = true
										break
									end
									-- The first 8 segments must not cross walls the navmesh does not know (Cube.006 in Tokyo)
									if i <= 9 and (not hasClearStreetLOS(prevPt, wpPos, myChar, vipModel)) then
										invalid = true
										break
									end
									pts[#pts + 1] = wpPos
									prevPt = wpPos
								end
							end
							if (not invalid) and #pts >= 2 then
								return pts
							end
						end
					end
				end
				return nil
			end)
			planned.computing = false
			if ok and type(wps) == "table" and #wps > 0 then
				planned.waypoints = wps
				planned.waypointIndex = 1
			end
		end)
	end

	local function flatVector(from, to)
		return Vector3.new(to.X - from.X, 0, to.Z - from.Z)
	end

	local function escortGoal(markers)
		for _, marker in ipairs(markers) do
			if marker.kind == "Area" then return marker.pos end
		end
		return nil
	end

	local function clearDetour()
		state.detourDir = nil
		state.detourOrigin = nil
		state.detourUntil = 0
		state.waypoints = nil
		state.pathAt = 0
	end

	-- Marks a spot as a dead end and commits to one way out, so the VIP does not turn around every frame.
	local function startDetour(frame, vipPos, goal, avoid, radius, distance, duration)
		addAvoidZone(avoid, radius, 120, frame.now)
		local dir = pickBestEscapeDirection(vipPos, goal, frame.char, frame.vip, frame.now, state.detourDir)
		if not dir then return end
		state.detourDir = dir
		state.detourOrigin = vipPos
		state.detourDistance = distance
		state.detourUntil = frame.now + duration
		state.waypoints = nil
		state.pathAt = 0
	end

	-- Starts a detour when the VIP stands still, or keeps moving without getting closer.
	local function trackVipProgress(frame, vipPos, goal, goalDistance)
		local now = frame.now
		if not state.lastVipPos then
			state.startedAt = now
			state.lastVipPos = vipPos
			state.lastVipMove = now
			state.bestGoalDistance = goalDistance
			state.bestGoalAt = now
			return
		end
		if (vipPos - state.lastVipPos).Magnitude >= 3.5 then
			state.lastVipPos = vipPos
			state.lastVipMove = now
			state.hasWalked = true
		end
		if not state.hasWalked and now - state.startedAt < FIRST_AMBUSH_WAIT then return end
		if goalDistance > 0 and goalDistance < state.bestGoalDistance - 10 then
			state.bestGoalDistance = goalDistance
			state.bestGoalAt = now
		end

		local standing = now - state.lastVipMove >= 3.5
		local circling = not state.detourDir and goalDistance > 25 and now - state.bestGoalAt >= 7.5
		if (standing or circling) and (frame.pos - vipPos).Magnitude <= 30 then
			if circling then
				startDetour(frame, vipPos, goal, vipPos, 56, 85, 9)
			else
				startDetour(frame, vipPos, goal, vipPos, 44, 55, 6)
			end
			state.lastVipPos = vipPos
			state.lastVipMove = now
			state.bestGoalDistance = goalDistance
			state.bestGoalAt = now
		end
	end

	local function pointAlong(from, dir, distance)
		return Vector3.new(from.X + dir.X * distance, from.Y, from.Z + dir.Z * distance)
	end

	-- As far ahead as the street allows, staying short of the wall.
	local function leadAlong(frame, vipPos, dir, reach)
		local clear = measureStreetClearance(vipPos, dir, reach, frame.char, frame.vip)
		return pointAlong(vipPos, dir, math.clamp(clear - 2.2, 3.5, 12)), clear
	end

	-- A side street that is open and, while the way ahead is still open, leads more toward the goal.
	local function pickSideStreet(frame, vipPos, dir, goalDir, clearAhead)
		local bestDir, bestScore = nil, -math.huge
		for _, side in ipairs({ Vector3.new(-dir.Z, 0, dir.X), Vector3.new(dir.Z, 0, -dir.X) }) do
			local clear, walkable = measureStreetClearance(vipPos, side, 28, frame.char, frame.vip)
			local toward = goalDir and side:Dot(goalDir) or 0
			local better = clearAhead < 12 or toward > (goalDir and dir:Dot(goalDir) or 0) + 0.15
			if walkable and clear >= 18 and better and not isMovingIntoAvoidZone(vipPos, vipPos + side * 16, frame.now) then
				local score = clear + toward * 22
				if score > bestScore then bestDir, bestScore = side, score end
			end
		end
		return bestDir
	end

	local function detourLead(frame, vipPos, goal)
		local now = frame.now
		local dir = state.detourDir
		local lead, clear = leadAlong(frame, vipPos, dir, 18)
		local walked = state.detourOrigin and (vipPos - state.detourOrigin).Magnitude or 0
		if clear < 9.5 or (walked >= 8 and now - state.lastTurnAt >= 1.8) then
			local toGoal = goal and flatVector(vipPos, goal)
			local side = pickSideStreet(frame, vipPos, dir, toGoal and toGoal.Magnitude > 5 and toGoal.Unit or nil, clear)
			if side then
				state.detourDir = side
				state.detourOrigin = vipPos
				state.lastTurnAt = now
				state.detourUntil = math.max(state.detourUntil, now + 5.5)
				dir = side
				lead, clear = leadAlong(frame, vipPos, dir, 18)
			end
		end
		if clear >= 5.5 then return lead end

		-- Facing a wall
		addAvoidZone(vipPos + dir * 8, 36, 90, now)
		local fresh = pickBestEscapeDirection(vipPos, goal, frame.char, frame.vip, now, dir)
		if fresh then
			state.detourDir = fresh
			state.detourOrigin = vipPos
		end
		return pointAlong(vipPos, fresh or dir, 10)
	end

	-- The first waypoint far enough ahead of the VIP to keep it walking.
	local function nextEscortWaypoint(vipPos)
		local points = state.waypoints
		if type(points) ~= "table" or #points == 0 then return nil end
		while state.waypointIndex < #points and (points[state.waypointIndex] - vipPos).Magnitude < 9 do
			state.waypointIndex += 1
		end
		local chosen = points[#points]
		for i = state.waypointIndex, #points do
			if (points[i] - vipPos).Magnitude >= 10 then
				chosen = points[i]
				break
			end
		end
		local offset = chosen - vipPos
		return offset.Magnitude > 14 and vipPos + offset.Unit * 14 or chosen
	end

	local function pathLead(frame, vipPos, goal, goalDistance)
		if not goal then return nextEscortWaypoint(vipPos) or vipPos end
		if goalDistance > 12 then
			requestEscortPathAsync(vipPos, goal, frame.char, frame.vip, frame.now)
			local toGoal = flatVector(vipPos, goal).Unit
			AutoMission.requestStreamIfFar(vipPos + toGoal * math.min(goalDistance, 180), frame.pos, frame.now)
		end
		if goalDistance <= 14 then return goal end

		local point = nextEscortWaypoint(vipPos) or pointAlong(vipPos, flatVector(vipPos, goal).Unit, 10)
		if hasClearStreetLOS(vipPos, point, frame.char, frame.vip) and not isPosInAvoidZones(point, frame.now) then
			return point
		end
		startDetour(frame, vipPos, goal, point, 48, 65, 7.5)
		if not state.detourDir then return point end
		return (leadAlong(frame, vipPos, state.detourDir, 16))
	end

	local function walkAhead(frame, vipPos, lead)
		local hrp = frame.hrp
		local stand = Vector3.new(lead.X, math.min(lead.Y, vipPos.Y + 4) + 2.2, lead.Z)
		local offset = stand - frame.pos
		local budget = ClientCtx.Nav.stepBudget(hrp, frame.dt, ESCORT_SPEED)
		AutoMission._needNoclip = false
		hrp.AssemblyLinearVelocity = Vector3.zero
		hrp.AssemblyAngularVelocity = Vector3.zero
		if offset.Magnitude <= 2 or ClientCtx.Nav.isPaused() then return end
		local position = frame.pos + offset.Unit * math.min(offset.Magnitude, budget)
		local flat = Vector3.new(offset.X, 0, offset.Z)
		hrp.CFrame = flat.Magnitude > 0.05 and CFrame.lookAt(position, position + flat.Unit) or CFrame.new(position)
		ClientCtx.Nav.noteCommand(hrp)
	end

	function Escort.step(frame)
		local now, vipPos = frame.now, frame.vipRoot.Position
		local goal = escortGoal(frame.markers)
		local goalDistance = goal and flatVector(vipPos, goal).Magnitude or 0

		for i = #state.avoidZones, 1, -1 do
			if now >= state.avoidZones[i].expireAt then
				table.remove(state.avoidZones, i)
			end
		end
		trackVipProgress(frame, vipPos, goal, goalDistance)
		if state.detourDir and state.detourOrigin then
			local escaped = (vipPos - state.detourOrigin).Magnitude
			if now >= state.detourUntil or escaped >= (state.detourDistance or 55) then
				clearDetour()
				state.bestGoalDistance = goalDistance
				state.bestGoalAt = now
			end
		end

		local detouring = state.detourDir ~= nil
		local lead = detouring and detourLead(frame, vipPos, goal) or pathLead(frame, vipPos, goal, goalDistance)
		if (frame.pos - vipPos).Magnitude > ESCORT_TETHER then
			AutoMission.moveToPosition(frame.hrp, vipPos, frame.dt, true, 2.5)
		else
			walkAhead(frame, vipPos, lead)
		end

		if not state.hasWalked then
			AutoMission.setMissionStatus(frame, "Escort", "Waiting for the first ambush")
			return
		end
		local vipHum = frame.vip:FindFirstChildOfClass("Humanoid")
		AutoMission.setMissionStatus(frame, detouring and "EscortDetour" or "Escort", "%s VIP (HP %d, %dst to goal)",
			detouring and "Finding a way around with" or "Escorting",
			vipHum and math.floor(vipHum.Health) or 0, math.floor(goalDistance))
	end

	ClientCtx.MissionEscort = Escort
end
