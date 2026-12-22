-- ============================================================================
-- FLUFFY (DEMON HUNTER) — 02 GAME ADAPTER (SERVER STATE, INPUTS & ORACLES)
-- Decouples Demon Hunter remotes/character flags from the universal parry engine.
-- Every remote name and character flag verified on Tokyo PlaceVersion 1869.
-- ============================================================================
local ClientCtx = rawget(_G, "__ClientCtxNS")
assert(type(ClientCtx) == "table", "[DH_AP] 01_config.lua must load before 02_game_adapter.lua")

local Players           = ClientCtx.Services.Players
local Workspace         = ClientCtx.Services.Workspace
local ReplicatedStorage = ClientCtx.Services.ReplicatedStorage
local LocalPlayer       = ClientCtx.Services.LocalPlayer

local EVENTS       = ReplicatedStorage:WaitForChild("EVENTS", 10)
local BlockRemote  = EVENTS and EVENTS:FindFirstChild("Block")
local FeintRemote  = EVENTS and EVENTS:FindFirstChild("Feint")
local PlayerEvents = EVENTS and EVENTS:FindFirstChild("playerEvents")
local DashRemote   = PlayerEvents and PlayerEvents:FindFirstChild("dash")
local EffectsRem   = EVENTS and EVENTS:FindFirstChild("Effects")
local EffectLocal  = EVENTS and EVENTS:FindFirstChild("EffectLocal")
local UpdateBall   = EVENTS and EVENTS:FindFirstChild("UpdateBallPos")
local FruitFXRem   = EVENTS and EVENTS:FindFirstChild("FruitFX")

local Adapter = {
	blockDesired           = false,
	lastBlockSendAt        = 0,
	lastBlockPressSendAt   = 0,
	lastBlockReleaseSendAt = 0,
	lastParryStartAt       = 0,
	lastParryEndAt         = 0,
	lastDodgeSendAt        = 0,
	lastFeintSendAt        = 0,
	lastM1FireAt           = 0,
	lastLocalAttackAt      = 0,
	activeAnimFXCount      = 0,
	lastParryOnAt          = 0,
	lastParryDurMs         = 0,
	stunEndsAt             = 0,
	lastMeasuredRttMs      = 0,
	serverParryActive      = false,
	serverBlockActive      = false,
	serverDodgeActive      = false,
	_pressInFlight         = false,
	_releaseInFlight       = false,
	_oracleCb              = nil,
	_charConns             = {},
	_boundChar             = nil,
	_watchdogRunning       = false,
}

function Adapter.getLocalCharacter()
	local char = LocalPlayer.Character
	if not char or not char.Parent then return nil, nil, nil end
	local hrp = char:FindFirstChild("HumanoidRootPart")
	local hum = char:FindFirstChildOfClass("Humanoid")
	if not hrp or not hum or hum.Health <= 0 then return nil, nil, nil end
	return char, hrp, hum
end

function Adapter.getEntityFolder()
	return Workspace:FindFirstChild("Live")
end

-- Mirrors ReplicatedStorage/Info/Combat.luau:GetStyleNameFromCharacter + Weapons.luau
function Adapter.resolveWeaponStyle(model)
	if not model or not model.Parent then return "Katana" end
	-- Check ForceCombatStyle overrides first
	local hi, lo = nil, nil
	for _, ch in ipairs(model:GetChildren()) do
		if ch.Name == "ForceCombatStyle" and ch:IsA("StringValue") then
			if ch:GetAttribute("LowPriority") then
				lo = lo or ch.Value
			elseif not hi then
				hi = ch.Value
			end
		end
	end
	if hi or lo then return hi or lo end

	local race = model:GetAttribute("Race")
	local isHuman = (race == "Human")
	local hybrid = (not isHuman) and (model:GetAttribute("Hybrid") == true)
	local breath = model:GetAttribute("Breath")
	local variant = model:GetAttribute("WeaponVariantEnabled") and model:GetAttribute("WeaponVariant")

	if model:GetAttribute("Heavenly") then return "Fist" end

	if isHuman or hybrid then
		if (hybrid and model:GetAttribute("DemonFinalSelection") ~= true)
			or (not hybrid and model:GetAttribute("FinalSelection") ~= true) then
			return "Bokken"
		end
		if breath == "Stone" then return "Axe and Flail" end
		if breath == "Love" then return "Whip Blade" end
		if breath == "Breathless" then return "Tanto and Shotgun" end
		if type(variant) == "string" and variant ~= "" then return variant end
		if breath == "Beast" then return "Dual Katanas" end
		if breath == "Sound" then return "Dual Chained Cleavers" end
		if breath == "Insect" then return "Stinger Katana" end
		return "Katana"
	end

	local bda = model:FindFirstChild("StyleBDALoaded")
	if bda and bda:IsA("StringValue") and bda.Value ~= "" then
		if bda.Value == "Hairo" and model:FindFirstChild("HairoForm") then
			return "HairoForm"
		end
		return bda.Value
	end
	return "Fist"
end

function Adapter.resolveWeaponReachMult(model)
	if not ClientCtx.Cfg.useWeaponScale then return 1.0 end
	local style = Adapter.resolveWeaponStyle(model)
	local tbl = ClientCtx.Catalogs and ClientCtx.Catalogs.WEAPON_REACH_MULT
	return (tbl and tbl[style]) or 1.0
end

-- Mirrors Info/Combat.luau:ValidateTarget + SharedFunctions/CanBeHit + PvPShieldBlocks
function Adapter.isHostile(model)
	local myChar = LocalPlayer.Character
	if not model or not myChar or model == myChar or not model.Parent then return false end
	if not model:IsA("Model") then return false end

	-- Allow Live SiL test dummy when explicitly flagged & SiLMode is active
	if ClientCtx.SiLMode and model:GetAttribute("__DH_SIL_DUMMY") == true then
		return true
	end

	local hum = model:FindFirstChildOfClass("Humanoid")
	local hrp = model:FindFirstChild("HumanoidRootPart")
	if not hum or not hrp or hum.Health <= 0 then return false end

	-- Non-combat / protected attributes from CanBeHit.luau
	if model:GetAttribute("NoTarget") or model:GetAttribute("STATIC_NPC") or model:FindFirstChild("Forcefield") then
		return false
	end

	-- Gauntlet arena isolation (Combat.luau:152-161)
	local myArena = myChar:GetAttribute("GauntletArena")
	local thArena = model:GetAttribute("GauntletArena")
	if (myArena or thArena) and myArena ~= thArena then
		return false
	end

	-- Friendly NPC check (Combat.luau:163-172)
	local friendlyRace = model:GetAttribute("FriendlyToRace")
	local myRace = myChar:GetAttribute("Race")
	if friendlyRace and myRace and friendlyRace == myRace then
		return false
	end

	-- PvP shield check between players (PvPShieldBlocks.luau)
	local otherPlr = Players:GetPlayerFromCharacter(model)
	if otherPlr then
		if not Workspace:GetAttribute("PvPShieldDisabled") then
			local myShield = LocalPlayer:GetAttribute("PvPShield") == true and not LocalPlayer:GetAttribute("PvPShieldPaused")
			local otShield = otherPlr:GetAttribute("PvPShield") == true and not otherPlr:GetAttribute("PvPShieldPaused")
			if (myShield or otShield) and not myChar:GetAttribute("battling") and not myArena then
				return false
			end
		end
		if ClientCtx.Cfg.ignoreSameRace and myRace and model:GetAttribute("Race") == myRace then
			return false
		end
	end

	return true
end

-- Seen in Plains PV1007: a hit stuns 0.65 s (its Length attribute says so), a blocked one 0.85 to 0.89 s.
local HIT_STUN, BLOCK_STUN = 0.65, 0.9
local STUN_MARGIN = 0.03
local PARRY_WINDOW = 0.24

-- Block is a toggle, so a second press or release must wait until the server has answered the first.
local function togglesInFlight(now)
	local window = ClientCtx.getPingSec() * 1.45 + 0.16
	return Adapter._pressInFlight and now - Adapter.lastBlockPressSendAt < window,
		Adapter._releaseInFlight and now - Adapter.lastBlockReleaseSendAt < window
end

-- Reads REAL live server-replicated defense state from LocalPlayer.Character
function Adapter.getDefenseState()
	local now = os.clock()
	local char, hrp, hum = Adapter.getLocalCharacter()
	if not char then
		return {
			alive = false, canParry = false, canDodge = false, canBlock = false,
			isParrying = false, isBlocking = false, isDodging = false,
			isStunned = true, isSwinging = false, canFeintNow = false,
			posture = 0, postureMax = 150, posturePct = 0,
		}
	end

	local isParrying  = char:FindFirstChild("Parry") ~= nil
	local isPingParry = char:FindFirstChild("PingParry") ~= nil
	local isBlocking  = char:FindFirstChild("Blocking") ~= nil
	local isDodging   = (char:FindFirstChild("Dodge") ~= nil) or (char:FindFirstChild("BigDodge") ~= nil)
	local hasNLCD     = char:FindFirstChild("NLCDSABL") ~= nil

	-- Hit stun does not stop a guard: the server raised it for presses that arrived 0.04 to 0.31 s into one. It does
	-- stop a dash, and that takes a round trip too, so one sent that long before the stun ends arrives right after it.
	local hasStun = char:FindFirstChild("Stun") ~= nil
	local inHitStun = hasStun and Adapter.stunEndsAt - now > ClientCtx.getPingSec() - STUN_MARGIN
	-- Lock states (IsNotStunned.luau, LaunchGuard.luau)
	local isStunned = (char:FindFirstChild("Ragdoll") ~= nil)
		or (char:FindFirstChild("Grabbed") ~= nil)
		or (char:FindFirstChild("PauseCharacter") ~= nil)
		or (char:FindFirstChild("Disabled") ~= nil)
		or (char:FindFirstChild("Guardbreak") ~= nil)
		or hum.Sit

	-- Swinging state: Layer 1 (_G.MySwingingState BoolValue + feintTrigger/feintMove) + Layer 2 (recent local M1)
	local states = char:FindFirstChild("States")
	local swingBool = nil
	if _G.MySwingingState and states then
		local sv = states:FindFirstChild(_G.MySwingingState)
		if sv and sv:IsA("BoolValue") then swingBool = sv.Value end
	end
	local hasFeintTrig = (char:FindFirstChild("feintTrigger") ~= nil) or (char:FindFirstChild("feintMove") ~= nil)
	local hasFeintCD   = char:FindFirstChild("FeintCD") ~= nil
	local animFXCount  = Adapter.activeAnimFXCount or 0
	-- A swing counts only while its effect, a feintTrigger or an M1 from the last 0.22 s is there
	local isSwinging   = (swingBool == true)
		or (animFXCount > 0)
		or hasFeintTrig
		or ((now - Adapter.lastM1FireAt) < 0.22)
	local canFeintNow  = hasFeintTrig and (not hasFeintCD)

	-- Posture DoubleConstrainedValue (0..150; full=150, drains toward 0 on hits)
	local postObj = char:FindFirstChild("Posture")
	local posture = postObj and postObj.Value or 150
	local postureMax = (postObj and postObj.MaxValue and postObj.MaxValue > 0) and postObj.MaxValue or 150
	local posturePct = math.clamp(posture / postureMax, 0, 1)

	local phys = ClientCtx.Physics
	local pressInFlight, releaseInFlight = togglesInFlight(now)
	if Adapter._pressInFlight and not pressInFlight then Adapter._pressInFlight = false end
	if Adapter._releaseInFlight and not releaseInFlight then Adapter._releaseInFlight = false end

	-- Blocking is the server's own lock: about 0.9 s after a miss, gone 10 ms after a parry that landed. The next press
	-- is accepted as soon as it is gone, so the remaining time is only an estimate for the log.
	local parryCdRem = isBlocking and math.max(0, phys.parryCooldown - (now - Adapter.lastParryStartAt)) or 0
	local dodgeCdRem = math.max(0, phys.dodgeCooldown - (now - Adapter.lastDodgeSendAt))

	-- One press is both: it parries early on and blocks after that
	local guardReady = (not isStunned)
		and (not isBlocking)
		and (not hasNLCD)
		and (not pressInFlight)
		and (not releaseInFlight)

	-- Dash check mirroring MovementController/CanDash.luau (note: Blocking is allowed!)
	local noDash = (char:FindFirstChild("isDashing") ~= nil and char:FindFirstChild("dashcdreset") == nil)
		or (char:FindFirstChild("NoDash") ~= nil)
		or (char:FindFirstChild("Floating") ~= nil)
		or (char:FindFirstChild("MovementImpaired") ~= nil)
		or (char:FindFirstChild("Bogged") ~= nil)
	local dodgeReady = (not isStunned)
		and (not inHitStun)
		and (not isDodging)
		and (not noDash)
		and (dodgeCdRem <= 0)

	-- How much longer a hit is parried by the press already made
	local parryLeft = 0
	if pressInFlight then
		parryLeft = Adapter.lastBlockPressSendAt + ClientCtx.getPingSec() + PARRY_WINDOW - now
	elseif isBlocking and isParrying then
		parryLeft = Adapter.lastParryOnAt + PARRY_WINDOW - now
	end

	return {
		alive             = true,
		parryLeft         = parryLeft,
		char              = char,
		hrp               = hrp,
		hum               = hum,
		isParrying        = isParrying or isPingParry,
		isCoreParry       = isParrying,
		isBlocking        = isBlocking,
		isDodging         = isDodging,
		isStunned         = isStunned,
		hasStun           = hasStun,
		inHitStun         = inHitStun,
		isUsingSkill      = char:FindFirstChild("UsingSkill") ~= nil,
		isSwinging        = isSwinging,
		canFeintNow       = canFeintNow,
		hasFeintCD        = hasFeintCD,
		activeAnimFX      = animFXCount,
		parryCdRemMs      = math.floor(parryCdRem * 1000),
		dodgeCdRemMs      = math.floor(dodgeCdRem * 1000),
		lastMeasuredRttMs = Adapter.lastMeasuredRttMs,
		posture           = posture,
		postureMax        = postureMax,
		posturePct        = posturePct,
		canParry          = guardReady,
		canBlock          = guardReady,
		canDodge          = dodgeReady,
	}
end

-- Toggle-safe Block/Parry PRESS (never double-fires into an unintended release)
function Adapter.pressBlock()
	if not BlockRemote then return false end
	local char = LocalPlayer.Character
	if not char then return false end
	local now = os.clock()
	local pressInFlight, releaseInFlight = togglesInFlight(now)

	-- Already pressing (in-flight) -> do not double-toggle
	if pressInFlight then
		Adapter.blockDesired = true
		return true
	end
	-- Already blocking on server and NOT releasing -> stay blocking
	if char:FindFirstChild("Blocking") and not releaseInFlight then
		Adapter.blockDesired = true
		return true
	end
	Adapter.blockDesired = true
	Adapter._pressInFlight = true
	Adapter._releaseInFlight = false
	Adapter.lastBlockPressSendAt = now
	Adapter.lastBlockSendAt = now
	Adapter.lastParryStartAt = now
	BlockRemote:FireServer()
	return true
end

-- Toggle-safe Block RELEASE with in-flight guard & anti-stuck watchdog
function Adapter.releaseBlock()
	if not BlockRemote then return false end
	Adapter.blockDesired = false
	local char = LocalPlayer.Character
	if not char then return false end
	local now = os.clock()
	local pressInFlight, releaseInFlight = togglesInFlight(now)

	-- Do not send a second toggle while the release is still on its way
	if releaseInFlight then
		return true
	end

	if char:FindFirstChild("Blocking") then
		Adapter._releaseInFlight = true
		Adapter._pressInFlight = false
		Adapter.lastBlockReleaseSendAt = now
		Adapter.lastBlockSendAt = now
		BlockRemote:FireServer()
	elseif pressInFlight then
		-- Press is still in-flight to server! Schedule a single watchdog release once Blocking lands.
		if not Adapter._watchdogRunning then
			Adapter._watchdogRunning = true
			task.spawn(function()
				local deadline = os.clock() + ClientCtx.getPingSec() * 1.6 + 0.28
				while ClientCtx.isAlive() and (not Adapter.blockDesired) and os.clock() < deadline do
					local c = LocalPlayer.Character
					if c and c:FindFirstChild("Blocking") and (not Adapter._releaseInFlight) then
						local tNow = os.clock()
						Adapter._releaseInFlight = true
						Adapter._pressInFlight = false
						Adapter.lastBlockReleaseSendAt = tNow
						Adapter.lastBlockSendAt = tNow
						BlockRemote:FireServer()
						break
					end
					task.wait(0.025)
				end
				Adapter._watchdogRunning = false
			end)
		end
	end
	return true
end

-- 4-way raycast safe dodge direction solver (avoids walls, SnakeSuper barriers, and cliffs)
function Adapter.solveRollDirection(hrp, threatOrigin)
	local cf = hrp.CFrame
	local dirs = {
		{ name = "Right", vec = cf.RightVector },
		{ name = "Left",  vec = -cf.RightVector },
		{ name = "Back",  vec = -cf.LookVector },
		{ name = "Front", vec = cf.LookVector },
	}
	local rp = RaycastParams.new()
	rp.FilterType = Enum.RaycastFilterType.Exclude
	rp.RespectCanCollide = true
	local excl = {}
	for _, n in ipairs({ "Live", "Thrown", "Heads" }) do
		local f = Workspace:FindFirstChild(n)
		if f then excl[#excl + 1] = f end
	end
	rp.FilterDescendantsInstances = excl

	-- Compute horizontal vector away from threat
	local away = Vector3.zero
	if threatOrigin then
		local d = hrp.Position - threatOrigin
		d = Vector3.new(d.X, 0, d.Z)
		if d.Magnitude > 0.1 then away = d.Unit end
	end

	local bestName, bestScore = "Right", -1e9
	local probeDist = 14.0
	for _, entry in ipairs(dirs) do
		local hvec = Vector3.new(entry.vec.X, 0, entry.vec.Z)
		if hvec.Magnitude > 0.01 then
			hvec = hvec.Unit
			local wallHit = Workspace:Raycast(hrp.Position, hvec * probeDist, rp)
			local clearDist = wallHit and wallHit.Distance or probeDist
			-- Check ground at destination to avoid rolling off cliffs (skip check in Sky-Arena if needed)
			local dest = hrp.Position + hvec * math.min(clearDist - 1.0, 10.0)
			local groundHit = Workspace:Raycast(dest + Vector3.new(0, 2, 0), Vector3.new(0, -18, 0), rp)
			local groundBonus = groundHit and 4.0 or -3.0
			-- Prefer lateral or away from threat; penalize rolling directly into attacker
			local alignScore = 0
			if away.Magnitude > 0.1 then
				local dot = hvec:Dot(away)
				if dot > 0.25 then alignScore = 5.0
				elseif dot > -0.35 then alignScore = 6.5 -- sideways is best
				else alignScore = -4.0 end
			end
			local score = clearDist + groundBonus + alignScore
			if score > bestScore then
				bestScore = score
				bestName = entry.name
			end
		end
	end
	return bestName
end

-- Fires real server Dash/Dodge remote + gentle physical BodyVelocity (never violates LaunchGuard 600 cap)
function Adapter.fireDodge(threatOrigin, forcedDir)
	if not DashRemote then return false, nil end
	local char, hrp, hum = Adapter.getLocalCharacter()
	if not char then return false, nil end

	local phys = ClientCtx.Physics
	local dirName = forcedDir or Adapter.solveRollDirection(hrp, threatOrigin)
	local dashLen = phys.dashLength
	local wasBlocking = (char:FindFirstChild("Blocking") ~= nil) or Adapter.blockDesired

	Adapter.lastDodgeSendAt = os.clock()
	DashRemote:FireServer(dirName, dashLen)

	-- Apply matching physical dash impulse (capped well below LaunchGuard 600 limit)
	-- Skip physical BodyVelocity in SiL mode if caller requests stationary oracle testing
	if not (ClientCtx.SiLMode and ClientCtx.SiLStationaryDodge) then
		local dirVec = ({
			Front = hrp.CFrame.LookVector,
			Back  = -hrp.CFrame.LookVector,
			Left  = -hrp.CFrame.RightVector,
			Right = hrp.CFrame.RightVector,
		})[dirName] or hrp.CFrame.RightVector
		local flat = Vector3.new(dirVec.X, 0, dirVec.Z)
		if flat.Magnitude > 0.01 then flat = flat.Unit end

		local oldBv = hrp:FindFirstChild("dashvelocity")
		if oldBv then pcall(function() oldBv:Destroy() end) end

		local bv = Instance.new("BodyVelocity")
		bv.Name = "dashvelocity"
		bv.MaxForce = Vector3.new(60000, 0, 60000)
		bv.Velocity = flat * math.min(phys.dashSpeed, phys.maxSafeVelocity)
		bv.Parent = hrp
		game:GetService("Debris"):AddItem(bv, dashLen)
	end

	-- A dash keeps Blocking on, so release it afterwards
	if wasBlocking then
		task.delay(0.08, function()
			if ClientCtx.isAlive() and not Adapter.blockDesired then
				Adapter.releaseBlock()
			end
		end)
	end

	return true, dirName
end

-- 2-layer verified Mid-Swing Feint (mirrors PlayerControls:Feint(true) + ChildAdded retry for both low & high RTT)
function Adapter.tapFeintAsync(onReadyAfterFeint)
	if not FeintRemote then
		if onReadyAfterFeint then onReadyAfterFeint(false) end
		return
	end
	local char = LocalPlayer.Character
	if not char or char:FindFirstChild("FeintCD") then
		if onReadyAfterFeint then onReadyAfterFeint(false) end
		return
	end
	task.spawn(function()
		local phys = ClientCtx.Physics
		-- Send at once: at 200 to 350 ms ping it still has to fit the server's 216 ms feintTrigger window
		Adapter.lastFeintSendAt = os.clock()
		FeintRemote:FireServer()
		-- On low ping (<150ms), if feintTrigger appears shortly after and FeintCD hasn't fired, send a follow-up tap
		local t0 = os.clock()
		local retrySent = false
		local waitTotal = phys.feintBlockGap or 0.14
		while ClientCtx.isAlive() and (os.clock() - t0) < waitTotal do
			local c = LocalPlayer.Character
			if c and (not retrySent) and (not c:FindFirstChild("FeintCD")) and (not c:FindFirstChild("Feinting")) then
				if (c:FindFirstChild("feintTrigger") or c:FindFirstChild("feintMove")) and (os.clock() - t0) >= 0.04 then
					retrySent = true
					Adapter.lastFeintSendAt = os.clock()
					FeintRemote:FireServer()
				end
			end
			task.wait(0.015)
		end
		if ClientCtx.isAlive() and onReadyAfterFeint then
			onReadyAfterFeint(true)
		end
	end)
end

-- Real Server-Oracle binding on LocalPlayer.Character (ChildAdded / ChildRemoved)
local function bindCharacterOracle(char)
	for _, c in ipairs(Adapter._charConns) do pcall(function() c:Disconnect() end) end
	table.clear(Adapter._charConns)
	Adapter._boundChar = char
	Adapter.blockDesired = false
	Adapter._pressInFlight = false
	Adapter._releaseInFlight = false
	Adapter.activeAnimFXCount = 0
	Adapter.serverParryActive = false
	Adapter.serverBlockActive = false
	Adapter.serverDodgeActive = false
	if not char then return end

	-- Count any pre-existing AnimationFX_* children
	for _, ch in ipairs(char:GetChildren()) do
		if ch.Name:sub(1, 12) == "AnimationFX_" then
			Adapter.activeAnimFXCount += 1
		end
	end

	local function emit(kind, name, extra)
		if Adapter._oracleCb then
			pcall(Adapter._oracleCb, kind, name, extra)
		end
	end

	table.insert(Adapter._charConns, char.ChildAdded:Connect(function(ch)
		local n = ch.Name
		local now = os.clock()
		if n == "Parry" or n == "PingParry" then
			Adapter.serverParryActive = true
			if n == "Parry" then
				local answersPress = Adapter.lastParryOnAt < Adapter.lastBlockPressSendAt
				Adapter.lastParryOnAt = now
				if answersPress and Adapter.lastBlockPressSendAt > 0 and (now - Adapter.lastBlockPressSendAt) < 1.2 then
					Adapter.lastMeasuredRttMs = math.floor((now - Adapter.lastBlockPressSendAt) * 1000)
				end
			end
			emit("PARRY_ON", n, Adapter.lastMeasuredRttMs)
		elseif n == "Blocking" then
			Adapter.serverBlockActive = true
			Adapter._pressInFlight = false
			emit("BLOCK_ON", n)
			if (not Adapter.blockDesired) and (not Adapter._releaseInFlight) then
				task.defer(Adapter.releaseBlock)
			end
		elseif n == "Dodge" or n == "BigDodge" then
			Adapter.serverDodgeActive = true
			emit("DODGE_ON", n, ch:IsA("StringValue") and ch.Value or nil)
		elseif n == "Hit" or n == "Stun" or n == "Guardbreak" then
			-- Stun comes first and Hit in the same frame, unless the hit was blocked
			local length = n == "Hit" and (tonumber(ch:GetAttribute("Length")) or HIT_STUN) or BLOCK_STUN
			Adapter.stunEndsAt = now + length
			Adapter.lastM1FireAt = 0
			Adapter.lastLocalAttackAt = 0
			emit("DAMAGE_FLAG", n)
		elseif n == "Feinting" then
			Adapter.lastM1FireAt = 0
			Adapter.lastLocalAttackAt = 0
		elseif n:sub(1, 12) == "AnimationFX_" then
			Adapter.activeAnimFXCount += 1
			Adapter.lastLocalAttackAt = now
		end
	end))

	table.insert(Adapter._charConns, char.ChildRemoved:Connect(function(ch)
		local n = ch.Name
		local now = os.clock()
		if n == "Parry" then
			Adapter.lastParryEndAt = now
			local durMs = Adapter.lastParryOnAt > 0 and math.floor((now - Adapter.lastParryOnAt) * 1000) or 0
			Adapter.lastParryDurMs = durMs
			if not char:FindFirstChild("PingParry") then Adapter.serverParryActive = false end
			emit("PARRY_OFF", n, ("dur=%dms"):format(durMs))
		elseif n == "PingParry" then
			if not char:FindFirstChild("Parry") then Adapter.serverParryActive = false end
			emit("PARRY_OFF", n)
		elseif n == "Blocking" then
			Adapter.serverBlockActive = false
			Adapter._releaseInFlight = false
			if not Adapter._pressInFlight then
				Adapter.blockDesired = false
			end
			emit("BLOCK_OFF", n)
		elseif n == "Dodge" or n == "BigDodge" then
			if not char:FindFirstChild("Dodge") and not char:FindFirstChild("BigDodge") then
				Adapter.serverDodgeActive = false
			end
			emit("DODGE_OFF", n)
		elseif n:sub(1, 12) == "AnimationFX_" then
			Adapter.activeAnimFXCount = math.max(0, (Adapter.activeAnimFXCount or 1) - 1)
			if Adapter.activeAnimFXCount == 0 then
				Adapter.lastM1FireAt = 0
				Adapter.lastLocalAttackAt = 0
			end
		end
	end))

	-- Also watch local player's own Animator so ANY M1/skill swing (PC, mobile, controller, scripted)
	-- is detected immediately before feintTrigger even replicates from server
	local hum = char:FindFirstChildOfClass("Humanoid")
	local localAn = hum and hum:FindFirstChildOfClass("Animator")
	if localAn then
		table.insert(Adapter._charConns, localAn.AnimationPlayed:Connect(function(tr)
			local anim = tr and tr.Animation
			local id = anim and tostring(anim.AnimationId or ""):match("(%d+)")
			if id and ClientCtx.Catalogs and ClientCtx.Catalogs.ATTACKS and ClientCtx.Catalogs.ATTACKS[id] then
				Adapter.lastLocalAttackAt = os.clock()
			end
		end))
	end

	-- Our own M1 clicks, for feint detection
	local states = char:FindFirstChild("States")
	local m1State = states and states:FindFirstChild("M1")
	if m1State and m1State:IsA("BoolValue") then
		table.insert(Adapter._charConns, m1State.Changed:Connect(function(v)
			if v == true then Adapter.lastM1FireAt = os.clock() end
		end))
	end
end

function Adapter.bindServerOracle(cb)
	Adapter._oracleCb = cb
	if LocalPlayer.Character then
		bindCharacterOracle(LocalPlayer.Character)
	end
	ClientCtx.regConn(LocalPlayer.CharacterAdded:Connect(function(c)
		task.defer(bindCharacterOracle, c)
	end))
	ClientCtx.regConn(ClientCtx.Services.UserInputService.InputBegan:Connect(function(input, gp)
		if not gp and input.UserInputType == Enum.UserInputType.MouseButton1 then
			Adapter.lastM1FireAt = os.clock()
		end
	end))
	ClientCtx.regCleanup(function()
		for _, c in ipairs(Adapter._charConns) do pcall(function() c:Disconnect() end) end
		table.clear(Adapter._charConns)
		-- Ensure we never leave the player stuck holding Block on unload
		local c = LocalPlayer.Character
		if c and c:FindFirstChild("Blocking") and BlockRemote then
			pcall(function() BlockRemote:FireServer() end)
		end
	end)
end

-- Effect packets no longer carry objects themselves but { __EffectObjectReference = name }, the name of an ObjectValue
-- in ReplicatedStorage.Runtime.EffectObjectReferences (Modules/EffectObjectReference.luau). May wait briefly for it.
local REFERENCE_WAIT = 0.25
function Adapter.resolveObjects(value)
	if type(value) ~= "table" then return value end
	local name = value.__EffectObjectReference
	if type(name) == "string" then
		local runtime = ClientCtx.Services.ReplicatedStorage:FindFirstChild("Runtime")
		local folder = runtime and runtime:FindFirstChild("EffectObjectReferences")
		local holder = folder and (folder:FindFirstChild(name) or folder:WaitForChild(name, REFERENCE_WAIT))
		return holder and holder.Value
	end
	local resolved = {}
	for key, item in pairs(value) do resolved[key] = Adapter.resolveObjects(item) end
	return resolved
end

-- Channel B VFX / Network Packet binding
function Adapter.bindVisualPackets(onPacket)
	if EffectsRem and EffectsRem:IsA("RemoteEvent") then
		ClientCtx.regConn(EffectsRem.OnClientEvent:Connect(function(name, data)
			if ClientCtx.isAlive() then pcall(onPacket, "Effects", name, data) end
		end))
	end
	if EffectLocal and EffectLocal:IsA("BindableEvent") then
		ClientCtx.regConn(EffectLocal.Event:Connect(function(name, data)
			if ClientCtx.isAlive() then pcall(onPacket, "EffectLocal", name, data) end
		end))
	end
	if UpdateBall and UpdateBall:IsA("RemoteEvent") then
		ClientCtx.regConn(UpdateBall.OnClientEvent:Connect(function(owner, pos)
			if ClientCtx.isAlive() then pcall(onPacket, "UpdateBallPos", owner, pos) end
		end))
	end
	if FruitFXRem and FruitFXRem:IsA("RemoteEvent") then
		ClientCtx.regConn(FruitFXRem.OnClientEvent:Connect(function(kind, a, b)
			if ClientCtx.isAlive() then pcall(onPacket, "FruitFX", kind, { a = a, b = b }) end
		end))
	end
end

ClientCtx.Adapter = Adapter
