-- Parry against moving fights: entering a hitbox at the last moment, strafing, leaving, and swings that never reach.
-- A local copy of our character plays real attack animations and is moved around us; nothing real gets hit.
-- Needs an open spot without hostiles nearby. Result: _G.DH_MOTION.
local ns = _G.__ClientCtxNS
assert(ns and ns.Engine, "run main.lua first")
local LocalPlayer = game:GetService("Players").LocalPlayer
local Cfg, Engine, Geometry, Catalogs = ns.Cfg, ns.Engine, ns.Geometry, ns.Catalogs

local ATTACKS = {
	{ id = "75988784806489", label = "demon punch" },
	{ id = "96747725033769", label = "katana M1" },
	{ id = "131324907921733", label = "demon heavy" },
}
-- distance(t, hitAt): studs between us and the attacker, t seconds into the swing. angle(t): degrees around us.
local MOVES = {
	{ name = "standing", distance = function() return 6 end },
	{ name = "runs in, inside 150 ms before the hit", distance = function(t, hit) return math.clamp(9 + (hit - 0.15 - t) * 40, 5, 30) end },
	{ name = "runs in, inside 80 ms before the hit", distance = function(t, hit) return math.clamp(9 + (hit - 0.08 - t) * 60, 5, 40) end },
	{ name = "blinks in 110 ms before the hit", distance = function(t, hit) return t < hit - 0.11 and 30 or 6 end },
	{ name = "we glide in at 50 st/s", distance = function(t, hit) return math.clamp(9 + (hit - 0.12 - t) * 50, 6, 24) end, ownMove = true },
	{ name = "circles at 40 st/s", distance = function() return 7 end, angle = function(t) return t * 330 end },
	{ name = "leaves before the hit", distance = function(t, hit) return math.clamp(7 + math.max(0, t - (hit - 0.35)) * 60, 7, 40) end },
	{ name = "never in range", distance = function() return 32 end },
}
local REPEATS = 2

local out = { rows = {}, pass = 0, fail = 0, done = false }
_G.DH_MOTION = out

task.spawn(function()
	local char = LocalPlayer.Character
	local hrp = char.HumanoidRootPart
	local saved = { Cfg.enabled, ns.SiLMode, ns.SiLStationaryDodge }
	char.Archivable = true
	local dummy = char:Clone()
	for _, d in ipairs(dummy:GetDescendants()) do
		if d:IsA("LuaSourceContainer") or d:IsA("ForceField") then d:Destroy() end
		if d:IsA("BasePart") then d.CanCollide = false end
	end
	dummy.Name = "DH_SIL_Dummy"
	dummy:SetAttribute("__DH_SIL_DUMMY", true)
	dummy.HumanoidRootPart.Anchored = true
	dummy.Parent = workspace

	local ok, err = pcall(function()
		local animator = dummy:FindFirstChildOfClass("Humanoid"):FindFirstChildOfClass("Animator")
		ns.SiLMode, ns.SiLStationaryDodge, Cfg.enabled = true, true, true
		local base, home = hrp.CFrame.LookVector, hrp.CFrame

		local function place(distance, degrees)
			local dir = CFrame.Angles(0, math.rad(degrees or 0), 0):VectorToWorldSpace(base)
			local pos = hrp.Position + Vector3.new(dir.X, 0, dir.Z).Unit * distance
			dummy:PivotTo(CFrame.lookAt(pos, Vector3.new(hrp.Position.X, pos.Y, hrp.Position.Z)))
		end

		-- Moves us toward a dummy that stays where it is, the way glide does it: CFrame steps, no velocity.
		local function placeUs(distance)
			local target = dummy.HumanoidRootPart.Position
			local point = target - Vector3.new(base.X, 0, base.Z).Unit * distance
			hrp.AssemblyLinearVelocity = Vector3.zero
			hrp.CFrame = CFrame.lookAt(ns.Movement.resolveStandPoint(point), Vector3.new(target.X, hrp.Position.Y, target.Z))
			ns.Nav.noteCommand(hrp)
		end

		place(30)
		Engine.bindDummy(dummy)
		for _, attack in ipairs(ATTACKS) do
			local spec = Catalogs.ATTACKS[attack.id]
			local anim = Instance.new("Animation")
			anim.AnimationId = "rbxassetid://" .. attack.id
			local warm = animator:LoadAnimation(anim)
			Cfg.enabled = false
			warm:Play(0)
			local t0 = os.clock()
			while warm.Length == 0 and os.clock() - t0 < 5 do task.wait() end
			warm:Stop(0)
			Cfg.enabled = true

			for _, move in ipairs(MOVES) do
				for _ = 1, REPEATS do
					place(move.distance(0, spec.hitAt), move.angle and move.angle(0))
					task.wait(1.5) -- parry and dodge cooldowns
					local before, actAt, action, hitClock, inside = Engine.Stats.lastActionAt, nil, "none", nil, nil
					local track = animator:LoadAnimation(anim)
					track:Play(0)
					local start = os.clock()
					while os.clock() - start < spec.hitAt + 0.3 do
						task.wait()
						local t = track.TimePosition
						if move.ownMove then
							placeUs(move.distance(t, spec.hitAt))
						else
							place(move.distance(t, spec.hitAt), move.angle and move.angle(t))
						end
						if not actAt and Engine.Stats.lastActionAt ~= before then
							actAt, action = Engine.Stats.lastActionAt, Engine.Stats.lastActionText
						end
						if not hitClock and t >= spec.hitAt then
							hitClock = os.clock()
							inside = Geometry.evalHitbox(spec, dummy.HumanoidRootPart.CFrame, hrp.Position, 0, 1)
						end
					end
					track:Stop(0)
					if move.ownMove then
						hrp.CFrame = home
						ns.Nav.noteCommand(hrp)
					end
					local lead = actAt and hitClock and (hitClock - actAt) * 1000
					local good
					if inside then
						good = lead ~= nil and lead >= 60 and lead <= 420
					elseif move.name == "never in range" then
						good = actAt == nil
					else
						good = true -- a guard for a hit we escaped costs little, only reported
					end
					out[good and "pass" or "fail"] += 1
					out.rows[#out.rows + 1] = ("%s %s, %s: %s, %s ms before, in hitbox %s"):format(good and "PASS" or "FAIL",
						attack.label, move.name, action:sub(1, 14), lead and math.floor(lead) or "-", tostring(inside))
				end
			end
		end
	end)
	pcall(Engine.unbindDummy, dummy)
	dummy:Destroy()
	Cfg.enabled, ns.SiLMode, ns.SiLStationaryDodge = saved[1], saved[2], saved[3]
	out.error = not ok and tostring(err) or nil
	out.done = true
end)
