-- Plays every attack id in the catalog on local dummies next to us and checks what the engine answers and when.
-- The adapter is replaced for the test: every defence is always ready and nothing is sent to the server, so Auto Parry
-- does NOT protect the character while this runs. Result: _G.DH_SWEEP.
-- Runs in parts, because all ids at once on 16 full character copies crashed the client:
-- _G.DH_SWEEP_FROM = 1 (default), then the returned `next` until it is nil.
local ns = _G.__ClientCtxNS
assert(ns and ns.Engine, "run main.lua first")
local LocalPlayer = game:GetService("Players").LocalPlayer
local Cfg, Engine, Adapter, Catalogs = ns.Cfg, ns.Engine, ns.Adapter, ns.Catalogs

local DUMMIES = 4
local PART = 100
local LOAD_TIMEOUT = 8
local MIN_LEAD, MAX_LEAD = 60, 450 -- ms between the answer and the hit

local from = tonumber(_G.DH_SWEEP_FROM) or 1
local out = { from = from, total = 0, ok = 0, bad = {}, notLoaded = {}, done = false }
_G.DH_SWEEP = out

task.spawn(function()
	local char = LocalPlayer.Character
	local hrp = char.HumanoidRootPart
	local ids = {}
	for id in pairs(Catalogs.ATTACKS) do ids[#ids + 1] = id end
	table.sort(ids)
	local queue = table.move(ids, from, math.min(from + PART - 1, #ids), 1, {})
	out.total = #queue
	out.next = from + PART <= #ids and from + PART or nil

	local real = {
		getDefenseState = Adapter.getDefenseState, pressBlock = Adapter.pressBlock,
		fireDodge = Adapter.fireDodge, releaseBlock = Adapter.releaseBlock, recordEvent = Engine.recordEvent,
	}
	local saved = { Cfg.enabled, ns.SiLMode, ns.SiLStationaryDodge }
	local answers = {} -- [animId] = { kind, at }
	Adapter.getDefenseState = function()
		return {
			alive = true, canParry = true, canBlock = true, canDodge = true, posturePct = 1, posture = 150, postureMax = 150,
			isParrying = false, isBlocking = false, isDodging = false, isStunned = false, isSwinging = false, hasFeintCD = false,
		}
	end
	Adapter.pressBlock = function() return true end
	Adapter.releaseBlock = function() end
	Adapter.fireDodge = function() return true, "Back" end
	Engine.recordEvent = function(ev)
		if ev.animId and not answers[ev.animId] then answers[ev.animId] = { kind = ev.kind, at = os.clock() } end
	end

	local dummies = {}
	local ok, err = pcall(function()
		ns.SiLMode, ns.SiLStationaryDodge, Cfg.enabled = true, true, true
		char.Archivable = true
		local running = DUMMIES
		for n = 1, DUMMIES do
			local dummy = char:Clone()
			for _, d in ipairs(dummy:GetDescendants()) do
				if d:IsA("BasePart") then
					d.CanCollide, d.Transparency = false, 1
				elseif d:IsA("LuaSourceContainer") or d:IsA("Accessory") or d:IsA("Clothing") or d:IsA("Decal")
					or d:IsA("ParticleEmitter") or d:IsA("ForceField") then
					d:Destroy()
				end
			end
			dummy.Name = "DH_SIL_Dummy"
			dummy:SetAttribute("__DH_SIL_DUMMY", true)
			dummy.HumanoidRootPart.Anchored = true
			dummy.Parent = workspace
			dummies[n] = dummy
			local angle = n / DUMMIES * math.pi * 2
			local pos = hrp.Position + Vector3.new(math.cos(angle), 0, math.sin(angle)) * 5
			dummy:PivotTo(CFrame.lookAt(pos, hrp.Position))
			local animator = dummy:FindFirstChildOfClass("Humanoid"):FindFirstChildOfClass("Animator")
			for _, track in ipairs(animator:GetPlayingAnimationTracks()) do track:Stop(0) end

			task.spawn(function()
				while #queue > 0 do
					local id = table.remove(queue)
					local spec = Catalogs.ATTACKS[id]
					local anim = Instance.new("Animation")
					anim.AnimationId = "rbxassetid://" .. id
					local track = animator:LoadAnimation(anim)
					local t0 = os.clock()
					while track.Length == 0 and os.clock() - t0 < LOAD_TIMEOUT do task.wait() end
					if track.Length == 0 then
						table.insert(out.notLoaded, id .. " " .. spec.name)
					else
						Engine.bindDummy(dummy)
						track:Play(0)
						local hitClock
						local first = spec.multiHits and spec.multiHits[1] or spec.hitAt
						local start = os.clock()
						while os.clock() - start < first + 0.4 do
							if track.TimePosition >= first then hitClock = os.clock() break end
							task.wait()
						end
						track:Stop(0)
						Engine.unbindDummy(dummy)
						local answer = answers[id]
						local lead = answer and hitClock and (hitClock - answer.at) * 1000
						local want = (spec.resp == "dodge" or spec.guardbreak or spec.unparryable or spec.isGrab) and "DODGE" or "PARRY"
						local problem
						if not hitClock then problem = ("hit %.3f is not inside the animation (%.3f)"):format(first, track.Length)
						elseif not answer then problem = "no answer"
						elseif answer.kind ~= want then problem = ("%s, expected %s"):format(answer.kind, want)
						elseif lead < math.min(MIN_LEAD, first * 500) or lead > MAX_LEAD then problem = ("%d ms before the hit"):format(lead) end
						if problem then table.insert(out.bad, ("%s %s: %s"):format(id, spec.name, problem)) else out.ok += 1 end
					end
					track:Destroy()
					anim:Destroy()
				end
				running -= 1
			end)
		end
		while running > 0 do task.wait(0.1) end
	end)

	for _, dummy in ipairs(dummies) do
		pcall(Engine.unbindDummy, dummy)
		dummy:Destroy()
	end
	for name, fn in pairs(real) do
		if name == "recordEvent" then Engine[name] = fn else Adapter[name] = fn end
	end
	Cfg.enabled, ns.SiLMode, ns.SiLStationaryDodge = saved[1], saved[2], saved[3]
	out.error = not ok and tostring(err) or nil
	out.done = true
end)
