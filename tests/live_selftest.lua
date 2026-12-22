-- Fluffy (Demon Hunter) live self-test. Not bundled by build.ps1.
-- Run main.lua first, then this file. Results land in _G.DH_SELFTEST (lines, pass, fail, skip, done).
--
-- Safety: never fires a remote itself. The parry section makes the engine send its normal Block/dash
-- remotes against a client-only clone. Movement keeps every leg at least 60 studs from any hostile.
-- Every setting it changes is put back.

local ns = _G.__ClientCtxNS
assert(type(ns) == "table" and ns.Engine, "run main.lua first")

local RunService = game:GetService("RunService")
local LocalPlayer = game:GetService("Players").LocalPlayer
local Cfg, Engine, Adapter, Geometry = ns.Cfg, ns.Engine, ns.Adapter, ns.Geometry
local Nav, Movement, AutoMission, ESP, Catalogs = ns.Nav, ns.Movement, ns.AutoMission, ns.ESP, ns.Catalogs

local out = { lines = {}, pass = 0, fail = 0, skip = 0, done = false }
_G.DH_SELFTEST = out

local function line(status, name, detail)
	out[status:lower()] += 1
	out.lines[#out.lines + 1] = ("%s | %s%s"):format(status, name, detail and (" | " .. tostring(detail)) or "")
end
local function check(name, ok, detail) line(ok and "PASS" or "FAIL", name, detail) end
local function skip(name, why) line("SKIP", name, why) end
local function section(name, fn)
	local ok, err = pcall(fn)
	if not ok then check(name .. " (section crashed)", false, err) end
end

local startedAt = os.clock()
local errorsBefore = {}
for _, m in ipairs(game:GetService("LogService"):GetLogHistory()) do
	if m.messageType == Enum.MessageType.MessageError then errorsBefore[m.message] = true end
end

---------------------------------------------------------------------------
section("boot", function()
	local guis = 0
	for _, c in ipairs(gethui():GetChildren()) do
		if c.Name == "Obsidian" and c:GetAttribute("FluffyOwner") == "DemonHunter" then guis += 1 end
	end
	check("one main window after re-exec", guis == 1, "count=" .. guis)
	check("public API exported", type(_G.DH_AP) == "table" and _G.DH_AP.Version == ns.Version, ns.Version)

	local shown = {}
	for _, gui in ipairs({ ns.Library.ScreenGui, ns.Library.OverlayScreenGui }) do
		for _, o in ipairs(gui:GetDescendants()) do
			if o:IsA("ImageLabel") and ns.__brandLogo and o.Image == ns.__brandLogo and o.IsLoaded then
				shown[#shown + 1] = math.floor(o.AbsoluteSize.X)
			end
		end
	end
	check("brand logo loaded in window and pill", ns.BrandLogoState == "ready" and #shown >= 2,
		"state=" .. tostring(ns.BrandLogoState) .. " sizes=" .. table.concat(shown, ","))
end)

---------------------------------------------------------------------------
section("catalog data", function()
	local n, bad = 0, {}
	for id, spec in pairs(Catalogs.ATTACKS) do
		n += 1
		local hits = spec.multiHits or { spec.hitAt }
		for _, t in ipairs(hits) do
			if type(t) ~= "number" or t <= 0 or (spec.len and t > spec.len + 0.05) then
				bad[#bad + 1] = tostring(spec.name or id)
				break
			end
		end
	end
	check("every attack hit time is inside its animation", #bad == 0, ("%d attacks, bad: %s"):format(n, table.concat(bad, ", "):sub(1, 200)))
end)

---------------------------------------------------------------------------
section("parry decisions", function()
	local function state(o)
		local s = { alive = true, isStunned = false, isParrying = false, isDodging = false, isBlocking = false,
			canParry = true, canDodge = true, canBlock = true, posturePct = 1 }
		for k, v in pairs(o) do s[k] = v end
		return s
	end
	local hit = { blockable = true }
	local cases = {
		{ "all ready -> parry", hit, {}, "parry" },
		{ "parry on cooldown -> block", hit, { canParry = false }, "block" },
		{ "low posture -> dash first", hit, { canParry = false, posturePct = 0.1 }, "dodge" },
		{ "no block available -> dash", hit, { canParry = false, canBlock = false }, "dodge" },
		{ "low posture, no dash -> nothing", hit, { canParry = false, canDodge = false, posturePct = 0.1 }, nil },
		{ "guard already up -> nothing", hit, { canParry = false, canBlock = false, isBlocking = true }, nil },
		{ "guard up, unblockable -> dash", { blockable = false }, { canParry = false, isBlocking = true }, "dodge" },
		{ "unparryable -> dash", { blockable = true, unparryable = true }, {}, "dodge" },
		{ "parrying, unparryable from another -> dash", { blockable = false, unparryable = true },
			{ isParrying = true, isBlocking = true, canParry = false, canBlock = false }, "dodge" },
		{ "parry landed, marker still there -> parry", hit, { isParrying = true }, "parry" },
		{ "stunned -> nothing", hit, { isStunned = true }, nil },
		{ "guard up, hit inside the parry window -> nothing", hit,
			{ canParry = false, canBlock = false, isBlocking = true, parryLeft = 0.2 }, nil, 0.1 },
		{ "guard up, hit after the parry window -> dash", hit,
			{ canParry = false, canBlock = false, isBlocking = true, parryLeft = 0.05 }, "dodge", 0.3 },
	}
	for _, c in ipairs(cases) do
		local got = Engine.chooseAction(c[2], state(c[3]), Cfg, c[5])
		check("chooseAction: " .. c[1], got == c[4], "got " .. tostring(got))
	end
	local lead = Engine.computeLeadSec("parry", false, false, false)
	check("parry lead stays inside 50-720 ms", lead >= 0.05 and lead <= 0.72, math.floor(lead * 1000) .. " ms")

	local spec = { shape = "lane", reach = 12.5, width = 8 }
	local origin = CFrame.new(0, 0, 0)
	check("hitbox: 7 studs ahead is inside", (Geometry.evalHitbox(spec, origin, Vector3.new(0, 0, -7), 2, 1)) == true)
	check("hitbox: 40 studs behind is outside", not (Geometry.evalHitbox(spec, origin, Vector3.new(0, 0, 40), 2, 1)))
	check("forensic log export returns text", #Engine.exportForensicReport() > 50)
end)

---------------------------------------------------------------------------
section("navigation logic", function()
	-- Early-return paths of glideStep only read Position, so a stand-in table is enough.
	local function glide(offsetY)
		return Nav.glideStep(nil, { Position = Vector3.new(0, 100, 0) }, Vector3.new(1, 100 + offsetY, 0), 1 / 60, 16)
	end
	check("glide: level destination is an arrival", (glide(0)) == true)
	for _, dy in ipairs({ 55, -55 }) do
		local arrived, _, noClimb = glide(dy)
		check(("glide: %+d studs away is not an arrival"):format(dy), arrived == false and noClimb == true)
	end
	check("speed cap never exceeds the global cap", Nav.speedCap(500) <= Cfg.speedCap, Nav.speedCap(500))

	-- Planning only, nothing moves. Far waypoints are unstreamed, so they need a partial route.
	local from = LocalPlayer.Character.HumanoidRootPart.Position
	local planned, partial, failed = 0, 0, {}
	for i, point in ipairs(Movement.getRoamWaypoints()) do
		local walker = Nav.newWalker(point)
		walker:_plan(from)
		local t0 = os.clock()
		while walker.state == "planning" and os.clock() - t0 < 6 do task.wait() end
		if walker.waypoints then
			planned += 1
			if walker.partial then partial += 1 end
		else
			failed[#failed + 1] = i
		end
		walker:cancel()
	end
	check("a route is planned toward every roam waypoint", planned > 0 and #failed == 0,
		("%d planned (%d in stretches), failed: %s"):format(planned, partial, table.concat(failed, ",")))
end)

---------------------------------------------------------------------------
section("farm logic", function()
	local sel = Movement.normalizeMultiSelection({ A = true, B = false, "C" })
	check("multi-select normalises both shapes", sel.A and sel.C and not sel.B and Movement.countSelected(sel) == 2)
	local slot, mode = Movement.resolvePrioritySlot({ "None", "Selected Boss", "Nearest" }, { Nearest = true })
	check("priority skips unavailable slots", slot == 3 and mode == "Nearest", slot .. " " .. mode)
	local _, standalone = Movement.resolveActiveFarmMode({ farmMobEnabled = true, farmMobMode = "Selected Mob" }, { ["Selected Mob"] = true })
	check("standalone mob farm picks the selected mode", standalone == "Selected Mob", standalone)

	local target = CFrame.new(10, 20, 30)
	for _, m in ipairs({ "Below", "Behind", "Above", "Orbit" }) do
		local cf = Movement.computeAttachCFrame(target, m, 10, 0)
		local d = (cf.Position - target.Position).Magnitude
		check("attach " .. m .. " keeps its distance", math.abs(d - 10) < 3, ("%.1f studs"):format(d))
	end
	local y = Movement.computeUndergroundY(50, 100, 80, 90, 14)
	check("underground height stays below the lowest surface", y <= 80 - 8, ("y=%.1f, surface 80"):format(y))
	check("roam waypoints exist in this world", #Movement.getRoamWaypoints() > 0, #Movement.getRoamWaypoints())
	check("boss cooldown reads as a number", type(Movement.getBossCooldownRemaining("Rui")) == "number")

	local char = LocalPlayer.Character
	local race, targets, wrong = char:GetAttribute("Race"), 0, 0
	for _, m in ipairs(workspace:FindFirstChild("Live") and workspace.Live:GetChildren() or {}) do
		if Movement.isValidFarmTarget(m, char, race, "HostileNPC") then
			targets += 1
			if m:GetAttribute("Race") == race and (m:FindFirstChildOfClass("Humanoid").MaxHealth < 350) then wrong += 1 end
		end
	end
	check("farm never targets non-boss NPCs of our own race", race ~= nil and wrong == 0,
		("race=%s targets in range=%d"):format(tostring(race), targets))
end)

---------------------------------------------------------------------------
section("mission logic", function()
	check("day minute is detected", AutoMission.isDayMinute(0) == true and AutoMission.isDayMinute(30) == false)
	check("seconds until night is zero at night", AutoMission.secondsUntilNight(30) == 0)
	check("mission user filter", AutoMission.missionAppliesToUser("1, 2,3", 2) and not AutoMission.missionAppliesToUser("1,3", 2))
	local verdict = AutoMission.classifyPopup("Cancel Queue", "Do you want to leave queue?", { "Yes", "No" }, false)
	check("never clicks a cancel-queue popup", verdict == "ignore_cancel", verdict)
	check("objective order: crow flight first", AutoMission.resolveMissionStep({ crowFlying = true, hasMarker = true }) == "crow_fly")
	check("objective order: idle waits", AutoMission.resolveMissionStep({}) == "wait_finish")
end)

---------------------------------------------------------------------------
section("UI wiring", function()
	-- Flip and restore inside one frame, so no feature loop ever sees the new value.
	local toggles = {
		DH_Enabled = "enabled", DH_TelemetryLogger = "showParryHud", DH_Hitbox3D = "showHitbox3D",
		DH_FarmMob = "farmMobEnabled", DH_FarmBoss = "farmBossEnabled", DH_FarmRoam = "farmRoamEnabled",
		DH_FarmM1 = "farmAutoM1", DH_InstaKill = "instaKillEnabled", DH_FarmBackoff = "farmAutoBackoff",
		DH_FarmPriority = "farmPriorityEnabled", DH_AutoMission = "autoMissionEnabled",
		DH_MissionAutoQueue = "missionAutoQueue", DH_MissionAutoAttack = "missionAutoAttack",
		DH_MissionUnderground = "missionUseUnderground", DH_MissionHideWait = "missionHideWhileWait",
		DH_MissionAutoSkip = "missionAutoSkipLoad", DH_MissionAutoUnstuck = "missionAutoUnstuck",
		DH_EspPlayers = "espPlayers", DH_EspNpcs = "espNpcs", DH_Fly = "flyEnabled", DH_Speed = "speedEnabled",
	}
	local total, bad = 0, {}
	for id, key in pairs(toggles) do
		total += 1
		local t = ns.Library.Toggles[id]
		if not t then
			bad[#bad + 1] = id .. " missing"
		else
			local was = t.Value
			t:SetValue(not was)
			local flipped = Cfg[key] == (not was)
			t:SetValue(was)
			if not flipped or Cfg[key] ~= was then bad[#bad + 1] = id end
		end
	end
	check("every toggle drives its setting", #bad == 0, ("%d toggles %s"):format(total, table.concat(bad, ", ")))

	local missing = {}
	for _, id in ipairs({ "DH_FarmMobMode", "DH_SelectedMobs", "DH_SelectedBosses", "DH_FarmMode", "DH_FarmDist",
		"DH_OrbitSpd", "DH_TravelSpd", "DH_FarmTarget", "DH_InstaKillRadius", "DH_InstaKillHp", "DH_BackoffHp",
		"DH_ComebackHp", "DH_Prio1", "DH_Prio2", "DH_Prio3", "DH_Prio4", "DH_FlySpeed", "DH_NavMode",
		"DH_WalkSpeed", "DH_SpeedCap", "MenuKeybind" }) do
		if not ns.Library.Options[id] then missing[#missing + 1] = id end
	end
	check("every slider, dropdown and keybind exists", #missing == 0, table.concat(missing, ", "))
end)

---------------------------------------------------------------------------
section("ESP", function()
	if not ESP.Supported then return skip("ESP draws", "no Drawing API") end
	local p, n = Cfg.espPlayers, Cfg.espNpcs
	Cfg.espPlayers, Cfg.espNpcs = true, true
	task.wait(1.5)
	check("ESP tracks NPCs", (ESP.ActiveCount or 0) > 0, ("tracked=%d on screen=%d"):format(ESP.ActiveCount or 0, ESP.VisibleCount or 0))
	Cfg.espPlayers, Cfg.espNpcs = false, false
	task.wait(0.8)
	check("ESP hides when off", (ESP.VisibleCount or 0) == 0, ESP.VisibleCount)
	Cfg.espPlayers, Cfg.espNpcs = p, n
end)

---------------------------------------------------------------------------
section("effect packets", function()
	local folder = game:GetService("ReplicatedStorage").Runtime:FindFirstChild("EffectObjectReferences")
	local holder = folder and folder:FindFirstChildWhichIsA("ObjectValue")
	if not holder then return skip("object references resolve", "no references exist right now") end
	local got = Adapter.resolveObjects({ character = { __EffectObjectReference = holder.Name }, state = "Parry", list = { 1, 2 } })
	check("object references resolve", got.character == holder.Value and got.state == "Parry" and got.list[2] == 2)

	local before = Engine.Stats.oracleParrySparks
	local enabled = Cfg.enabled
	Cfg.enabled = true
	local own
	for _, ref in ipairs(folder:GetChildren()) do
		if ref.Value == LocalPlayer.Character then own = ref break end
	end
	if own then
		Engine.injectPacket("Effects", "Parry Effect", { state = "Parry", character = { __EffectObjectReference = own.Name } })
		check("a parry spark on us is recognised", Engine.Stats.oracleParrySparks == before + 1)
	else
		skip("a parry spark on us is recognised", "the server has not referenced our character yet")
	end
	Cfg.enabled = enabled
end)

---------------------------------------------------------------------------
section("parry SiL", function()
	local char = LocalPlayer.Character
	-- The server ignores Block while spawn protection is on, so nothing below could work.
	if char:FindFirstChild("Forcefield") then return skip("parry SiL", "spawn protection is on, leave the spawn first") end
	local hrp = char.HumanoidRootPart
	local saved = { Cfg.enabled, ns.SiLMode, ns.SiLStationaryDodge }
	local arch = char.Archivable
	char.Archivable = true
	local dummy = char:Clone()
	char.Archivable = arch
	for _, d in ipairs(dummy:GetDescendants()) do
		if d:IsA("LuaSourceContainer") or d:IsA("ForceField") then d:Destroy() end
	end
	dummy.Name = "DH_SIL_Dummy"
	dummy:SetAttribute("__DH_SIL_DUMMY", true)
	dummy.HumanoidRootPart.Anchored = true
	local pos = hrp.Position + hrp.CFrame.LookVector * 7
	dummy:PivotTo(CFrame.lookAt(pos, Vector3.new(hrp.Position.X, pos.Y, hrp.Position.Z)))
	dummy.Parent = workspace
	local ok, err = pcall(function()
		local hum = dummy:FindFirstChildOfClass("Humanoid")
		local animator = hum:FindFirstChildOfClass("Animator") or Instance.new("Animator", hum)
		local anim = Instance.new("Animation")
		anim.AnimationId = "rbxassetid://75988784806489" -- NPC CrawlerDemon Swing 1, hit 0.458 s
		local warm = animator:LoadAnimation(anim)
		warm:Play(0)
		task.wait(1)
		warm:Stop(0)
		ns.SiLMode, ns.SiLStationaryDodge, Cfg.enabled = true, true, true
		Engine.bindDummy(dummy)
		task.wait(0.4)

		local function swing()
			local before, result = Engine.Stats.lastActionAt, { action = "none" }
			local track = animator:LoadAnimation(anim)
			track:Play(0)
			local t0 = os.clock()
			while os.clock() - t0 < 1.1 do
				task.wait()
				if not result.actAt and Engine.Stats.lastActionAt ~= before then
					result.actAt, result.action = Engine.Stats.lastActionAt, Engine.Stats.lastActionText
					result.pingMs = ns.getPingSec() * 1000
				end
				if not result.hitAt and track.TimePosition >= 0.458 then
					result.hitAt = os.clock()
					result.guard = char:FindFirstChild("Blocking") ~= nil or Adapter.blockDesired
				end
			end
			track:Stop(0)
			return result
		end

		for i = 1, 3 do
			local r = swing()
			local leadMs = r.actAt and r.hitAt and (r.hitAt - r.actAt) * 1000
			check("SiL single swing " .. i .. " parried in time",
				-- The guard is up a round trip after the press and parries for 240 ms
				r.action:sub(1, 5) == "PARRY" and leadMs ~= nil and leadMs > r.pingMs - 20 and leadMs < r.pingMs + 240 and r.guard == true,
				("%s, %s ms before hit, ping %d ms"):format(r.action, leadMs and math.floor(leadMs) or "?", r.pingMs or 0))
			task.wait(1.6)
		end
		local first
		task.spawn(function() first = swing() end)
		task.wait(0.35)
		local second = swing()
		repeat task.wait() until first
		check("SiL paired swing is answered", second.guard == true or second.action:sub(1, 5) == "DODGE",
			("second=%s guardAtHit=%s"):format(second.action, tostring(second.guard)))
	end)
	pcall(Engine.unbindDummy, dummy)
	dummy:Destroy()
	Cfg.enabled, ns.SiLMode, ns.SiLStationaryDodge = saved[1], saved[2], saved[3]
	assert(ok, err)
end)

---------------------------------------------------------------------------
section("movement", function()
	local char = LocalPlayer.Character
	local hum, hrp = char:FindFirstChildOfClass("Humanoid"), char.HumanoidRootPart
	local live = workspace:FindFirstChild("Live")
	local KEEP_AWAY, hostiles = 60, {}
	for _, m in ipairs(live and live:GetChildren() or {}) do
		local root = m ~= char and m:FindFirstChild("HumanoidRootPart")
		if root and Adapter.isHostile(m) then hostiles[#hostiles + 1] = root.Position end
	end
	local function clearOfHostiles(point)
		for _, h in ipairs(hostiles) do
			if (h - point).Magnitude < KEEP_AWAY then return false end
		end
		return true
	end
	if not clearOfHostiles(hrp.Position) then return skip("movement tests", "hostile within 60 studs") end

	local rp = RaycastParams.new()
	rp.FilterType = Enum.RaycastFilterType.Exclude
	rp.RespectCanCollide = true
	rp.FilterDescendantsInstances = { char, live }
	local home, dest = hrp.Position, nil
	local length
	for _, len in ipairs({ 30, 22, 16, 12 }) do
		for i = 0, 35 do
			local a = i * math.pi / 18
			local dir = Vector3.new(math.cos(a), 0, math.sin(a))
			if clearOfHostiles(home + dir * (len + 4)) and not workspace:Raycast(home, dir * (len + 3), rp) then
				local ground = workspace:Raycast(home + dir * len + Vector3.new(0, 20, 0), Vector3.new(0, -40, 0), rp)
				if ground and math.abs(ground.Position.Y - (home.Y - 3.4)) < 6 then
					dest, length = ground.Position + Vector3.new(0, 3.4, 0), len
					break
				end
			end
		end
		if dest then break end
	end
	if not dest then return skip("movement tests", "no clear line of 12 studs or more here") end
	line("PASS", "movement test leg chosen", length .. " studs, at least " .. KEEP_AWAY .. " from hostiles")

	local function drive(target, stepFn, limit)
		local c0, t0 = Nav.Corrections, os.clock()
		local arrived, status = false, "?"
		while os.clock() - t0 < limit and not arrived do
			local dt = RunService.Heartbeat:Wait()
			arrived, status = stepFn(target, dt)
		end
		Nav.stop(hrp)
		return arrived, ("%.1fs left=%.1f corrections=%d %s"):format(os.clock() - t0,
			(hrp.Position - target).Magnitude, Nav.Corrections - c0, tostring(status)), Nav.Corrections - c0
	end
	local function walk(target, dt) return Nav.travel(char, hum, hrp, target, dt, { speed = Cfg.walkSpeed }) end
	local function glide(target, dt) return (Nav.glideStep(hum, hrp, target, dt, Cfg.walkSpeed)), "glide" end

	for _, leg in ipairs({ { "walker out", dest, walk }, { "walker back", home, walk }, { "glide out", dest, glide }, { "glide back", home, glide } }) do
		local arrived, detail, corrections = drive(leg[2], leg[3], 15)
		check(leg[1] .. " arrives without a server correction", arrived and corrections == 0, detail)
		task.wait(0.4)
	end

	local fly, speed = Cfg.flyEnabled, Cfg.speedEnabled
	local c0, from = Nav.Corrections, hrp.Position
	Cfg.flyEnabled = true
	task.wait(3)
	check("fly hovers in place", (hrp.Position - from).Magnitude < 4 and Nav.Corrections == c0,
		("drift=%.2f corrections=%d"):format((hrp.Position - from).Magnitude, Nav.Corrections - c0))
	Cfg.flyEnabled = fly
	task.wait(1)

	Cfg.speedEnabled = true
	c0 = Nav.Corrections
	local start, t0 = hrp.Position, os.clock()
	while os.clock() - t0 < 1 do
		hum:Move((dest - start).Unit)
		RunService.Heartbeat:Wait()
	end
	local rate = Vector3.new(hrp.Position.X - start.X, 0, hrp.Position.Z - start.Z).Magnitude / (os.clock() - t0)
	hum:Move(Vector3.zero)
	Cfg.speedEnabled = speed
	check("high speed stays under the cap with no correction", Nav.Corrections == c0 and rate <= Cfg.speedCap * 1.1,
		("measured %.0f st/s, cap %d, corrections=%d"):format(rate, Cfg.speedCap, Nav.Corrections - c0))
	task.wait(0.5)
	drive(home, walk, 15)
	check("character ends on the ground near the start", (hrp.Position - home).Magnitude < 8 and hum.FloorMaterial ~= Enum.Material.Air,
		("%.1f studs from start, floor=%s"):format((hrp.Position - home).Magnitude, hum.FloorMaterial.Name))
end)

---------------------------------------------------------------------------
section("console", function()
	local new = {}
	for _, m in ipairs(game:GetService("LogService"):GetLogHistory()) do
		if m.messageType == Enum.MessageType.MessageError and not errorsBefore[m.message]
			and not m.message:find("Failed to load sound", 1, true) then
			new[#new + 1] = m.message:sub(1, 160)
		end
	end
	check("no new script errors during the run", #new == 0, table.concat(new, " ;; "))
end)

out.seconds = math.floor(os.clock() - startedAt)
out.done = true
print(("[DH_SELFTEST] %d pass, %d fail, %d skip in %ds"):format(out.pass, out.fail, out.skip, out.seconds))
