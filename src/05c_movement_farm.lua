-- ============================================================================
-- FLUFFY (DEMON HUNTER) — 05C MOVEMENT (FLY / HIGH SPEED) & AUTO-FARM ATTACH
-- LaunchGuard-safe (strictly below 600 velocity cap; zero angular velocity).
-- Supports Fly, CFrame High Speed (coexists with UpdateSpeeds.luau), and
-- Auto-Farm Attach modes: Behind, Below, Above, Orbit + AP-friendly Auto-M1.
-- ============================================================================
local DH = rawget(_G, "__DH_AP_NS")
assert(type(DH) == "table", "[DH_AP] 01_config.lua must load before 05c_movement_farm.lua")

local Players           = DH.Services.Players
local RunService        = DH.Services.RunService
local Workspace         = DH.Services.Workspace
local ReplicatedStorage = DH.Services.ReplicatedStorage
local UserInputService  = DH.Services.UserInputService
local LocalPlayer       = DH.Services.LocalPlayer
local Cfg               = DH.Cfg
local Adapter           = DH.Adapter

local EVENTS        = ReplicatedStorage:FindFirstChild("EVENTS")
local ServerInput   = EVENTS and EVENTS:FindFirstChild("ServerInput")

local Movement = {
	Running         = false,
	CurrentTarget   = nil,
	_orbitAngle     = 0,
	_lastM1At       = 0,
	_noclipActive   = false,
	_origCollide    = setmetatable({}, { __mode = "k" }),
}

-- Pure attach position/CFrame solver (exposed for isolated unit verification)
-- mode: "Behind" | "Below" | "Above" | "Orbit"
function Movement.computeAttachCFrame(targetCF, mode, dist, orbitAngle)
	local d = math.clamp(tonumber(dist) or 10.0, 2.0, 24.0)
	local tPos = targetCF.Position
	local look = targetCF.LookVector
	local flatLook = Vector3.new(look.X, 0, look.Z)
	if flatLook.Magnitude < 0.01 then
		flatLook = Vector3.new(0, 0, -1)
	else
		flatLook = flatLook.Unit
	end

	local desiredPos
	if mode == "Below" then
		desiredPos = tPos - Vector3.new(0, d, 0)
		return CFrame.lookAt(desiredPos, tPos, flatLook)
	elseif mode == "Above" then
		desiredPos = tPos + Vector3.new(0, d, 0)
		return CFrame.lookAt(desiredPos, tPos, flatLook)
	elseif mode == "Orbit" then
		local ang = tonumber(orbitAngle) or 0
		desiredPos = tPos + Vector3.new(math.cos(ang) * d, 0.5, math.sin(ang) * d)
		return CFrame.lookAt(desiredPos, tPos)
	else
		-- Default "Behind"
		desiredPos = tPos - flatLook * d
		return CFrame.lookAt(desiredPos, tPos)
	end
end

local function setNoclip(char, enabled)
	if not char then return end
	if enabled then
		Movement._noclipActive = true
		for _, p in ipairs(char:GetDescendants()) do
			if p:IsA("BasePart") then
				if Movement._origCollide[p] == nil then
					Movement._origCollide[p] = p.CanCollide
				end
				p.CanCollide = false
			end
		end
	elseif Movement._noclipActive then
		Movement._noclipActive = false
		for p, orig in pairs(Movement._origCollide) do
			if p and p.Parent then
				pcall(function() p.CanCollide = orig end)
			end
		end
		table.clear(Movement._origCollide)
	end
end

local function isValidFarmTarget(model, myChar, myRace, targetMode)
	if not model or not model:IsA("Model") or not model.Parent or model == myChar then return false end
	if Players:GetPlayerFromCharacter(model) then return false end
	if model:GetAttribute("__DH_SIL_DUMMY") == true then return false end
	if model:GetAttribute("NoTarget") == true
		or model:GetAttribute("StaticDisplayNPC") == true
		or model:GetAttribute("STATIC_NPC") == true then
		return false
	end
	local hum = model:FindFirstChildOfClass("Humanoid")
	local hrp = model:FindFirstChild("HumanoidRootPart")
	if not hum or not hrp or hum.Health <= 0 then return false end

	if targetMode ~= "AllCombatNPC" then
		local friendlyRace = model:GetAttribute("FriendlyToRace")
		if friendlyRace and myRace and friendlyRace == myRace then return false end
		local tRace = model:GetAttribute("Race")
		local isBoss = (model:GetAttribute("Boss") == true)
			or (model:GetAttribute("IsBoss") == true)
			or (model:GetAttribute("RaidBoss") == true)
			or (hum.MaxHealth >= 400)
		if (not isBoss) and myRace and tRace and tRace == myRace then
			return false
		end
	end
	return true
end

local function acquireFarmTarget(myChar, myPos)
	local myRace = myChar:GetAttribute("Race")
	local targetMode = Cfg.farmTargetMode or "HostileNPC"

	if Movement.CurrentTarget and isValidFarmTarget(Movement.CurrentTarget, myChar, myRace, targetMode) then
		return Movement.CurrentTarget
	end
	Movement.CurrentTarget = nil

	local live = Workspace:FindFirstChild("Live")
	if not live then return nil end

	local best, bestDist = nil, 1e9
	for _, m in ipairs(live:GetChildren()) do
		if isValidFarmTarget(m, myChar, myRace, targetMode) then
			local hrp = m:FindFirstChild("HumanoidRootPart")
			local d = (hrp.Position - myPos).Magnitude
			if d < bestDist then
				bestDist = d
				best = m
			end
		end
	end
	Movement.CurrentTarget = best
	return best
end

local function tryAutoM1(char, hum)
	local now = os.clock()
	if (now - Movement._lastM1At) < 0.38 then return end

	-- Yield cleanly when Auto-Parry is actively parrying, blocking, dodging, feinting, or stunned!
	local def = Adapter.getDefenseState()
	if (not def.alive) or def.isStunned or def.isParrying or def.isBlocking or def.isDodging then return end
	if DH.Engine and DH.Engine._feintBusy then return end

	local combat = char:FindFirstChild("Combat")
	if not combat then
		local bp = LocalPlayer:FindFirstChild("Backpack")
		local tool = bp and bp:FindFirstChild("Combat")
		if tool then
			pcall(function() hum:EquipTool(tool) end)
			Movement._lastM1At = now
			return
		end
	end

	Movement._lastM1At = now
	Adapter.lastM1FireAt = now
	local toggleAct = combat and combat:FindFirstChild("ToggleActivated")
	if toggleAct and toggleAct:IsA("RemoteEvent") then
		pcall(function() toggleAct:FireServer(true) end)
	end
	if ServerInput and ServerInput:IsA("RemoteEvent") then
		pcall(function() ServerInput:FireServer("M1", true) end)
	end
	task.delay(0.06, function()
		if toggleAct and toggleAct.Parent then
			pcall(function() toggleAct:FireServer(false) end)
		end
		if ServerInput and ServerInput.Parent then
			pcall(function() ServerInput:FireServer("M1", false) end)
		end
	end)
end

local function makeWallRayParams()
	local rp = RaycastParams.new()
	rp.FilterType = Enum.RaycastFilterType.Exclude
	rp.RespectCanCollide = true
	local excl = {}
	for _, n in ipairs({ "Live", "Thrown", "Heads" }) do
		local f = Workspace:FindFirstChild(n)
		if f then excl[#excl + 1] = f end
	end
	if LocalPlayer.Character then excl[#excl + 1] = LocalPlayer.Character end
	rp.FilterDescendantsInstances = excl
	return rp
end

local function stepHeartbeat(dt)
	if not DH.isAlive() then return end
	local char, hrp, hum = Adapter.getLocalCharacter()
	if not char then return end
	local cdt = math.clamp(dt or 0.016, 0.002, 0.08)

	-- Priority 1: Auto-Farm Attach (Behind / Below / Above / Orbit)
	if Cfg.farmEnabled then
		local target = acquireFarmTarget(char, hrp.Position)
		if target then
			local tHrp = target:FindFirstChild("HumanoidRootPart")
			if tHrp then
				local mode = Cfg.farmMode or "Below"
				if mode == "Orbit" then
					Movement._orbitAngle = (Movement._orbitAngle + cdt * (Cfg.farmOrbitSpeed or 3.2)) % (math.pi * 2)
				end
				local desiredCF = Movement.computeAttachCFrame(tHrp.CFrame, mode, Cfg.farmDist or 10.0, Movement._orbitAngle)
				local toDest = desiredCF.Position - hrp.Position
				local dist = toDest.Magnitude
				local travelSpeed = math.clamp(Cfg.farmTravelSpeed or 220, 40, 420)
				local maxStep = travelSpeed * cdt

				hrp.AssemblyLinearVelocity = Vector3.zero
				hrp.AssemblyAngularVelocity = Vector3.zero
				if dist <= maxStep or dist <= 2.5 then
					hrp.CFrame = desiredCF
					if Cfg.farmAutoM1 then
						tryAutoM1(char, hum)
					end
				else
					local nextPos = hrp.Position + toDest.Unit * maxStep
					hrp.CFrame = CFrame.lookAt(nextPos, tHrp.Position)
				end
			end
		end
		return
	else
		Movement.CurrentTarget = nil
	end

	-- Priority 2: Safe Camera-Relative 3D Fly (LaunchGuard-safe velocity=0 CFrame step)
	if Cfg.flyEnabled then
		local cam = Workspace.CurrentCamera
		local moveVec = Vector3.zero
		if cam and not UserInputService:GetFocusedTextBox() then
			local cf = cam.CFrame
			if UserInputService:IsKeyDown(Enum.KeyCode.W) then moveVec += cf.LookVector end
			if UserInputService:IsKeyDown(Enum.KeyCode.S) then moveVec -= cf.LookVector end
			if UserInputService:IsKeyDown(Enum.KeyCode.D) then moveVec += cf.RightVector end
			if UserInputService:IsKeyDown(Enum.KeyCode.A) then moveVec -= cf.RightVector end
			if UserInputService:IsKeyDown(Enum.KeyCode.Space) then moveVec += Vector3.new(0, 1, 0) end
			if UserInputService:IsKeyDown(Enum.KeyCode.LeftControl) or UserInputService:IsKeyDown(Enum.KeyCode.C) then
				moveVec -= Vector3.new(0, 1, 0)
			end
		end

		local speed = math.clamp(Cfg.flySpeed or 120, 20, 380)
		hrp.AssemblyLinearVelocity = Vector3.zero
		hrp.AssemblyAngularVelocity = Vector3.zero
		if moveVec.Magnitude > 0.01 then
			local step = moveVec.Unit * speed * cdt
			local nextPos = hrp.Position + step
			if cam then
				local flatLook = Vector3.new(cam.CFrame.LookVector.X, 0, cam.CFrame.LookVector.Z)
				if flatLook.Magnitude > 0.01 then
					hrp.CFrame = CFrame.lookAt(nextPos, nextPos + flatLook.Unit)
				else
					hrp.CFrame = hrp.CFrame + step
				end
			else
				hrp.CFrame = hrp.CFrame + step
			end
		end
		return
	end

	-- Priority 3: Smooth CFrame High Speed (coexists cleanly with UpdateSpeeds.luau & LaunchGuard)
	if Cfg.speedEnabled then
		local def = Adapter.getDefenseState()
		if not def.isStunned then
			local moveDir = hum.MoveDirection
			local flat = Vector3.new(moveDir.X, 0, moveDir.Z)
			if flat.Magnitude > 0.05 then
				flat = flat.Unit
				local targetSpeed = math.clamp(Cfg.walkSpeed or 70, 16, 240)
				local curSpeed = math.max(0, hum.WalkSpeed or 16)
				local extra = targetSpeed - curSpeed
				if extra > 0.5 then
					local stepDist = extra * cdt
					local hit = Workspace:Raycast(hrp.Position, flat * (stepDist + 1.8), makeWallRayParams())
					if hit then
						stepDist = math.max(0, hit.Distance - 1.8)
					end
					if stepDist > 0.001 then
						hrp.CFrame = hrp.CFrame + flat * stepDist
					end
				end
			end
		end
	end
end

local function popToSurfaceIfUnderground(char)
	local hrp = char and char:FindFirstChild("HumanoidRootPart")
	if not hrp then return end
	local rp = makeWallRayParams()
	local upHit = Workspace:Raycast(hrp.Position, Vector3.new(0, 45, 0), rp)
	if not upHit then return end
	local topStart = Vector3.new(hrp.Position.X, upHit.Position.Y + 35, hrp.Position.Z)
	local downHit = Workspace:Raycast(topStart, Vector3.new(0, -80, 0), rp)
	local targetY = downHit and (downHit.Position.Y + 3.5) or (upHit.Position.Y + 4.0)
	hrp.AssemblyLinearVelocity = Vector3.zero
	hrp.AssemblyAngularVelocity = Vector3.zero
	hrp.CFrame = CFrame.new(hrp.Position.X, targetY, hrp.Position.Z)
end

local function stepStepped()
	if not DH.isAlive() then return end
	local char = LocalPlayer.Character
	if not char then return end
	local needNoclip = (Cfg.flyEnabled == true) or (Cfg.farmEnabled == true)
	if (not needNoclip) and Movement._noclipActive then
		popToSurfaceIfUnderground(char)
	end
	setNoclip(char, needNoclip)
end

function Movement.start()
	if Movement.Running then return end
	Movement.Running = true
	DH.regConn(RunService.Heartbeat:Connect(stepHeartbeat))
	DH.regConn(RunService.Stepped:Connect(stepStepped))
	DH.regCleanup(function()
		Movement.Running = false
		Movement.CurrentTarget = nil
		setNoclip(LocalPlayer.Character, false)
	end)
end

DH.Movement = Movement
