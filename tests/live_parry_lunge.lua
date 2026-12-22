-- Lunges: the attacker stands out of reach and dashes in just before the hit, first unknown, then learned.
-- A local copy of our character plays a real attack animation; nothing real gets hit.
-- Needs an open spot without hostiles nearby. Forgets the learned lunge of this one animation. Result: _G.DH_LUNGE.
local ns = _G.__ClientCtxNS
assert(ns and ns.Engine, "run main.lua first")
local LocalPlayer = game:GetService("Players").LocalPlayer
local Cfg, Engine, Geometry, Cal = ns.Cfg, ns.Engine, ns.Geometry, ns.ParryCal

local ANIM_ID = "93668794419491" -- Dashing Vertical Strike
local FAR, NEAR = 24, 6
local DASHES = { 0.20, 0.15, 0.10 } -- seconds before the hit at which the dash starts
local TEACH, REPEATS = 3, 3

local out = { rows = {}, done = false, ping = ns.getPingSec() }
_G.DH_LUNGE = out

task.spawn(function()
	local char = LocalPlayer.Character
	local hrp = char.HumanoidRootPart
	local spec = ns.Catalogs.ATTACKS[ANIM_ID]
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
		local anim = Instance.new("Animation")
		anim.AnimationId = "rbxassetid://" .. ANIM_ID
		local look = hrp.CFrame.LookVector
		local towards = Vector3.new(look.X, 0, look.Z).Unit

		-- `turn` rotates the attacker, 0 faces us. The dash follows where it faces.
		local function place(travelled, turn)
			local start = hrp.Position + towards * FAR
			local facing = CFrame.Angles(0, math.rad(turn), 0):VectorToWorldSpace(-towards)
			local pos = start + facing * travelled
			dummy:PivotTo(CFrame.lookAt(pos, pos + facing))
		end

		-- Returns how long before the hit we acted in ms, or nil, and whether the hit reached us.
		local function swing(dashAt, turn, wait)
			place(0, turn)
			task.wait(wait)
			local before, actAt, hitClock, inside = Engine.Stats.lastActionAt, nil, nil, nil
			local track = animator:LoadAnimation(anim)
			track:Play(0)
			local start = os.clock()
			while os.clock() - start < spec.hitAt + 0.3 do
				task.wait()
				local t = track.TimePosition
				local progress = dashAt and math.clamp((t - (spec.hitAt - dashAt)) / dashAt, 0, 1) or 0
				place((FAR - NEAR) * progress, turn)
				if not actAt and Engine.Stats.lastActionAt ~= before then actAt = Engine.Stats.lastActionAt end
				if not hitClock and t >= spec.hitAt then
					hitClock = os.clock()
					inside = Geometry.evalHitbox(spec, dummy.HumanoidRootPart.CFrame, hrp.Position, 0, 1)
				end
			end
			track:Stop(0)
			return actAt and hitClock and math.floor((hitClock - actAt) * 1000), inside
		end

		local function measure(label, dashAt, turn, beforeEach)
			local leads, reached = {}, 0
			for _ = 1, REPEATS do
				if beforeEach then beforeEach() end
				local lead, inside = swing(dashAt, turn, 1.5) -- parry and dodge cooldowns
				leads[#leads + 1] = tostring(lead or "none")
				if inside then reached += 1 end
			end
			out.rows[#out.rows + 1] = ("%s: acted %s ms before, hit reached us %d/%d"):format(label, table.concat(leads, ", "), reached, REPEATS)
		end

		ns.SiLMode, ns.SiLStationaryDodge = true, true
		Cfg.enabled = false
		place(0, 0)
		local warm = animator:LoadAnimation(anim)
		warm:Play(0)
		task.wait(1)
		warm:Stop(0)
		Engine.bindDummy(dummy)
		Cfg.enabled = true

		local function forget() Cal.forgetLunge(ANIM_ID) end
		for _, dashAt in ipairs(DASHES) do
			measure(("unknown lunge, dash %d ms before"):format(dashAt * 1000), dashAt, 0, forget)
			forget()
			for _ = 1, TEACH do swing(dashAt, 0, 0.4) end
			out.rows[#out.rows + 1] = ("learned %.1f studs"):format(Cal.lungeStuds(ANIM_ID))
			measure(("learned lunge, dash %d ms before"):format(dashAt * 1000), dashAt, 0)
		end
		measure("learned, but lunges past us", 0.15, 90)
		forget()
		for _ = 1, TEACH do swing(0.15, 0, 0.4) end
		measure("learned, but does not lunge", nil, 0)
		forget()
	end)
	pcall(Engine.unbindDummy, dummy)
	dummy:Destroy()
	Cfg.enabled, ns.SiLMode, ns.SiLStationaryDodge = saved[1], saved[2], saved[3]
	out.error = not ok and tostring(err) or nil
	out.done = true
end)
