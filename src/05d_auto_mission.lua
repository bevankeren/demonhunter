-- ============================================================================
-- FLUFFY (DEMON HUNTER) — 05D AUTO MISSION (AUTOLOAD-SAFE, MULTI-SOLVER, ANTI-STUCK)
-- Verified against live Slayer Village (15240226383) & Forest MissionServer (14220581641)
-- and client source:
--   - Queue: EVENTS.Familiars.FamiliarToggle -> Questions popup "MISSION" -> "Mission" btn
--   - Night Gate: ReplicatedStorage.Modules.DayNightWheel (day = xx:59..xx:07 UTC)
--   - Load Skip: LoadingScreen.LoadingText.SkipButton / EVENTS.SpawnStreaming("Skip")
--   - Active Mission: workspace:GetAttribute("MissionServer") + ReplicatedStorage.State.missions
--   - Objectives:
--       * CrowDispatch / DemonEyeRecon (CrowMissionEvent / DemonEyeReconEvent)
--       * Kill List (State.missions -> objectives -> List ObjectValues + Enemy markers + Live NPCs)
--       * Destructible Props (Workspace.Props PropType="Totem" / PropHealth > 0)
--       * Gather ClickDetectors (Workspace.Thrown.BlueFlower / SpiderLily + marker-adjacent CDs)
--       * Payload Cart (CollectionService "PayloadCart" + PayloadCartEvent onGreen/drop)
--       * ProximityPrompt & NPC Dialogue (Escort / Delivery / Interact)
--       * Area Checkpoints (brief surface touch at Area markers so server zones register)
--   - Anti-Stuck: UnstuckNPCEvent watchdog, per-item rotation cooldown, hard-stuck recovery,
--                 stale-queue recycle, and seamless cross-server autoload handoff.
-- ============================================================================
do
	local ClientCtx = rawget(_G, "__ClientCtxNS")
	assert(type(ClientCtx) == "table", "[DH_AP] 01_config.lua must load before 05d_auto_mission.lua")

	local Players           = ClientCtx.Services.Players
	local RunService        = ClientCtx.Services.RunService
	local Workspace         = ClientCtx.Services.Workspace
	local ReplicatedStorage = ClientCtx.Services.ReplicatedStorage
	local CollectionService = game:GetService("CollectionService")
	local PathfindingSvc    = game:GetService("PathfindingService")
	local VirtualInputMgr   = nil
	pcall(function() VirtualInputMgr = game:GetService("VirtualInputManager") end)

	local LocalPlayer = ClientCtx.Services.LocalPlayer
	local Cfg         = ClientCtx.Cfg
	local Adapter     = ClientCtx.Adapter
	local Movement    = ClientCtx.Movement

	local EVENTS             = nil
	local FamiliarsFolder    = nil
	local FamiliarToggle     = nil
	local SpawnStreamingEv   = nil
	local UnstuckNPCEvent    = nil
	local CrowMissionEvent   = nil
	local DemonEyeReconEvent = nil
	local PayloadCartEvent   = nil
	local DialogueEvent      = nil

	local SharedFunctions  = nil
	local DayNightWheel    = nil
	local DialogueLocalMod = nil
	local _crowHooked      = false
	local _eyeHooked       = false

	local function bindGameRefs()
		if not EVENTS then EVENTS = ReplicatedStorage:FindFirstChild("EVENTS") end
		if EVENTS then
			if not FamiliarsFolder then FamiliarsFolder = EVENTS:FindFirstChild("Familiars") end
			if FamiliarsFolder and not FamiliarToggle then
				FamiliarToggle = FamiliarsFolder:FindFirstChild("FamiliarToggle")
			end
			if not SpawnStreamingEv then SpawnStreamingEv = EVENTS:FindFirstChild("SpawnStreaming") end
			if not UnstuckNPCEvent then UnstuckNPCEvent = EVENTS:FindFirstChild("UnstuckNPCEvent") end
			if not CrowMissionEvent then CrowMissionEvent = EVENTS:FindFirstChild("CrowMissionEvent") end
			if not DemonEyeReconEvent then DemonEyeReconEvent = EVENTS:FindFirstChild("DemonEyeReconEvent") end
			if not PayloadCartEvent then PayloadCartEvent = EVENTS:FindFirstChild("PayloadCartEvent") end
			if not DialogueEvent then DialogueEvent = EVENTS:FindFirstChild("Dialogue") end
		end
		if not SharedFunctions then
			pcall(function()
				local m = ReplicatedStorage:FindFirstChild("SharedFunctions")
				if m then SharedFunctions = require(m) end
			end)
		end
		if not DayNightWheel then
			pcall(function()
				local mods = ReplicatedStorage:FindFirstChild("Modules")
				local m = mods and mods:FindFirstChild("DayNightWheel")
				if m then DayNightWheel = require(m) end
			end)
		end
		if not DialogueLocalMod then
			pcall(function()
				local assets = ReplicatedStorage:FindFirstChild("Assets")
				local misc = assets and assets:FindFirstChild("Misc")
				local lem = misc and misc:FindFirstChild("LocalEffectModules")
				local d = lem and lem:FindFirstChild("Dialogue")
				if d then DialogueLocalMod = require(d) end
			end)
		end
	end
	bindGameRefs()

	local SAFE_HUB_WORLDS = {
		["Slayer Village"]    = true,
		["Infinity Fortress"] = true,
	}

	local NON_PLAY_WORLDS = {
		["Menu"]            = true,
		["Death World"]     = true,
		["Balance Testing"] = true,
	}

	local COMBAT_GAMEMODES = {
		["Clean Town"]      = true,
		["Patrol"]          = true,
		["ClearTrain"]      = true,
		["Demon Hideout"]   = true,
		["Ex-Upper Moon"]   = true,
		["Protect Village"] = true,
		["Survival"]        = true,
		["Gore Nest"]       = true,
		["MizunoeWipe"]     = true,
		["WipeTown"]        = true,
		["Village Takeover"]= true,
		["Ex-HashiraWipe"]  = true,
		["Breathless Wipe"] = true,
		["FirstHunt"]       = true,
		["FirstPrey"]       = true,
	}

	local PROP_MISSION_GAMEMODES = {
		["Gore Nest"]         = true,
		["Pipe"]              = true,
		["Supply Cache"]      = true,
		["Mysterious Weapon"] = true,
	}

	local PROP_TARGET_TYPES = {
		["Totem"]       = true,
		["Pipe"]        = true,
		["SupplyCache"] = true,
		["Weapon"]      = true,
	}

	local AutoMission = {
		Running          = false,
		StatusText       = "Off",
		ActiveGamemode   = "",
		ActiveTitle      = "",
		Phase            = "Off",
		Stats            = {
			queuesTriggered = 0,
			itemsClicked    = 0,
			unstucksFired   = 0,
			missionsSeen    = 0,
		},
		-- Runtime state
		_bootAt          = os.clock(),
		_spawnedAt       = 0,
		_lastChar        = nil,
		_skipSent        = false,
		_lastToggleAt    = 0,
		_lastPopupClick  = 0,
		_queuedSince     = 0,
		_cancelResetMode = false,
		_needNoclip      = false,
		-- Crow / Demon Eye flight state
		_crowActive      = false,
		_crowFrozen      = false,
		_crowPos         = nil,
		_crowDest        = nil,
		_lastCrowSend    = 0,
		_eyeActive       = false,
		_eyeFrozen       = false,
		_eyePos          = nil,
		_eyeDest         = nil,
		_lastEyeSend     = 0,
		_flightKeyW      = false,
		_flightKeySpace  = false,
		_flightStallPos  = nil,
		_flightStallAt   = 0,
		_lastFlightJump  = 0,
		_lastFlightUnstk = 0,
		_lastSpectateClk = 0,
		-- Payload state
		_lastGreenSend   = 0,
		_lastDropSend    = 0,
		-- Gather / ClickDetector state
		_lastClickAt     = 0,
		_clickFirstAt    = setmetatable({}, { __mode = "k" }),
		_itemCooldown    = setmetatable({}, { __mode = "k" }),
		_lastCamClickAt  = 0,
		-- Throttled world-scan cache (prevents 60Hz QueryDescendants FPS drops!)
		_lastScanAt      = 0,
		_cachedMarkers   = {},
		_cachedPropModel = nil,
		_cachedPropPart  = nil,
		_cachedClickItem = nil,
		_cachedClickCD   = nil,
		_cachedClickPart = nil,
		_cachedPrompt    = nil,
		_cachedPromptPos = nil,
		_cachedCart      = nil,
		_cachedCartPart  = nil,
		-- Escort PathfindingService navmesh + 360-deg dead-end escape & anti-pingpong state
		_escortWaypoints    = nil,
		_escortWpIdx        = 1,
		_escortPathAt       = 0,
		_escortComputing    = false,
		_escortLastVipPos   = nil,
		_escortLastVipMove  = 0,
		_escortBestGoalDist = 1e9,
		_escortBestGoalAt   = 0,
		_escortDetourDir    = nil,
		_escortDetourUntil  = 0,
		_escortDetourOrigin = nil,
		_escortDetourTarget = 55,
		_escortLastTurnAt   = 0,
		_escortAvoidZones   = {}, -- array of { pos = Vector3, radius = number, expireAt = number }
		-- Area surface touch & dialogue state
		_markerIdx       = 1,
		_surfaceUntil    = 0,
		_surfaceHoldPos  = nil,
		_lastDialogueAt  = 0,
		_lastStreamReqAt = 0,
		-- Anti-stuck watchdog state
		_lastProgressSig = "",
		_lastProgressAt  = os.clock(),
		_lastUnstuckAt   = 0,
		_stuckCheckPos   = nil,
		_stuckCheckAt    = os.clock(),
		_lastMissionId   = nil,
		_hadActiveMission= false,
	}

	-- ========================================================================
	-- PURE TESTABLE HELPERS (verified via isolated checks + live client)
	-- ========================================================================
	function AutoMission.isDayMinute(serverMin)
		local m = tonumber(serverMin)
		if not m then return false end
		return ((math.floor(m) + 1) % 60) <= 7
	end

	function AutoMission.secondsUntilNight(serverMin)
		local m = tonumber(serverMin)
		if not m or not AutoMission.isDayMinute(m) then return 0 end
		return math.max(0, math.ceil(((7 - (m % 60)) % 60) * 60))
	end

	function AutoMission.missionAppliesToUser(forUserIds, userId)
		if type(forUserIds) ~= "string" or forUserIds == "" then
			return true
		end
		local target = tostring(userId)
		for tok in string.gmatch(forUserIds, "[^,]+") do
			local trimmed = tok:match("^%s*(.-)%s*$")
			if trimmed == target then
				return true
			end
		end
		return false
	end

	-- Classifies a Questions popup safely so we NEVER accidentally click "Cancel Queue" or spend Yen
	function AutoMission.classifyPopup(titleText, bodyText, buttonNames, allowCancelReset)
		local title = tostring(titleText or ""):lower()
		local body  = tostring(bodyText or ""):lower()
		local names = type(buttonNames) == "table" and buttonNames or {}

		local isCancel = title:find("cancel", 1, true) ~= nil
			or body:find("cancel", 1, true) ~= nil
			or body:find("leave queue", 1, true) ~= nil

		if isCancel then
			if allowCancelReset then
				for _, b in ipairs(names) do
					local bl = tostring(b):lower()
					if bl == "yes" or bl == "confirm" or bl:find("cancel", 1, true) then
						return "confirm_cancel", b
					end
				end
			end
			return "ignore_cancel", nil
		end

		local isMission = title:find("mission", 1, true) ~= nil
			or body:find("go on a mission", 1, true) ~= nil
			or body:find("start a mission", 1, true) ~= nil

		if isMission then
			for _, b in ipairs(names) do
				local bl = tostring(b):lower()
				if bl == "mission" or bl == "yes" or bl == "confirm" or bl == "accept" then
					return "confirm_mission", b
				end
			end
		end

		return "other", nil
	end

	-- Pure mission action priority resolver (deterministic, zero Ping-Pong)
	function AutoMission.resolveMissionStep(snap)
		if snap.crowFlying then return "crow_fly" end
		if snap.eyeFlying then return "eye_fly" end
		if snap.hasDialogue then return "dialogue_advance" end
		if snap.payloadThreat then return "payload_drop_and_kill" end
		if snap.escortThreat then return "escort_kill" end
		if snap.hasKillListTarget then return "kill_list" end
		if snap.hasEnemyMarkerTarget then return "kill_marker" end
		if snap.hasPropTarget then return "prop_destroy" end
		if snap.hasClickTarget then return "click_gather" end
		if snap.hasPayloadCart then return "payload_pull" end
		if snap.hasEscortVip then return "escort_follow" end
		if snap.hasPromptTarget then return "prompt_interact" end
		if snap.hasAreaSurface then return "area_surface" end
		if snap.hasMarker then return "goto_marker" end
		if snap.hasFallbackHostile then return "combat_fallback" end
		return "wait_finish"
	end

	-- ========================================================================
	-- COEXISTENCE HOOKS (read by 05c_movement_farm.lua)
	-- ========================================================================
	function AutoMission.isControllingMovement()
		if not Cfg.autoMissionEnabled then return false end
		local curWorld = Movement and Movement.getCurrentWorld and Movement.getCurrentWorld() or ""
		if NON_PLAY_WORLDS[curWorld] then return false end
		return true
	end

	function AutoMission.needsNoclip()
		return (Cfg.autoMissionEnabled == true) and (AutoMission._needNoclip == true)
	end

	-- ========================================================================
	-- INTERNAL UTILITIES (UI CLICK, SERVER CLOCK, LOADING SKIP, MARKERS)
	-- ========================================================================
	local function fireGuiButton(btn)
		if not btn or not btn.Parent then return false end
		local fired = false
		if type(firesignal) == "function" then
			local ok1 = pcall(firesignal, btn.MouseButton1Click)
			local ok2 = pcall(firesignal, btn.Activated)
			fired = ok1 or ok2
		end
		if (not fired) and type(getconnections) == "function" then
			for _, sig in ipairs({ btn.MouseButton1Click, btn.Activated }) do
				local okC, conns = pcall(getconnections, sig)
				if okC and type(conns) == "table" then
					for _, c in ipairs(conns) do
						pcall(function() c:Fire() end)
						fired = true
					end
				end
			end
		end
		return fired
	end

	local function getServerMinute()
		if DayNightWheel and type(DayNightWheel.serverMinute) == "function" then
			local ok, m = pcall(DayNightWheel.serverMinute)
			if ok and type(m) == "number" then return m end
		end
		local st = Workspace:GetServerTimeNow()
		local d = os.date("!*t", math.floor(st))
		return d.min + d.sec / 60 + (st % 1) / 60
	end

	local function isNightLockedHere()
		if DayNightWheel and type(DayNightWheel.isLockedHere) == "function" then
			local ok, locked = pcall(DayNightWheel.isLockedHere)
			if ok then return locked == true end
		end
		return Workspace:GetAttribute("MissionServer") ~= nil and Workspace:GetAttribute("MissionServer") ~= false
	end

	local function isDaytimeNow()
		if isNightLockedHere() then return false, 0 end
		local m = getServerMinute()
		if AutoMission.isDayMinute(m) then
			return true, AutoMission.secondsUntilNight(m)
		end
		return false, 0
	end

	local function formatMMSS(sec)
		local s = math.max(0, math.floor(sec))
		return ("%d:%02d"):format(math.floor(s / 60), s % 60)
	end

	local function isLoadingBlocking()
		local pg = LocalPlayer:FindFirstChild("PlayerGui")
		local ls = pg and pg:FindFirstChild("LoadingScreen")
		if ls and ls:IsA("ScreenGui") and ls.Enabled then
			local lt = ls:FindFirstChild("LoadingText", true)
			if lt and lt:IsA("GuiObject") and lt.Visible then
				return true, ls
			end
			-- Also check if a full-screen opaque loading backdrop is still visible
			for _, ch in ipairs(ls:GetChildren()) do
				if ch:IsA("Frame") and ch.Visible and ch.BackgroundTransparency < 0.5 and ch.AbsoluteSize.X > 200 then
					return true, ls
				end
			end
		end
		return false, ls
	end

	local function tryAutoSkipLoading(ls)
		if not Cfg.missionAutoSkipLoad or AutoMission._skipSent then return end
		if (os.clock() - AutoMission._bootAt) < 3.5 then return end
		AutoMission._skipSent = true
		if ls then
			local skipBtn = ls:FindFirstChild("SkipButton", true)
			if skipBtn and skipBtn:IsA("GuiButton") and skipBtn.Visible then
				fireGuiButton(skipBtn)
			end
		end
		if SpawnStreamingEv and SpawnStreamingEv:IsA("RemoteEvent") then
			pcall(function() SpawnStreamingEv:FireServer("Skip") end)
		end
	end

	local function isInMissionServer()
		local ms = Workspace:GetAttribute("MissionServer")
		return ms ~= nil and ms ~= false and ms ~= ""
	end

	local function getActiveMissionInstances()
		local out = {}
		local state = ReplicatedStorage:FindFirstChild("State")
		local missions = state and state:FindFirstChild("missions")
		if not missions then return out end
		local uid = LocalPlayer.UserId
		for _, m in ipairs(missions:GetChildren()) do
			local forIds = m:GetAttribute("ForUserIds")
			if AutoMission.missionAppliesToUser(forIds, uid) then
				out[#out + 1] = m
			end
		end
		return out
	end

	local function getMissionMeta(missions)
		local title, desc, timerTag = "", "", ""
		if #missions > 0 and SharedFunctions and SharedFunctions.Converter then
			local ok, tbl = pcall(function() return SharedFunctions.Converter:ToTable(missions[1]) end)
			if ok and type(tbl) == "table" then
				local isDemon = LocalPlayer.Character and LocalPlayer.Character:GetAttribute("Race") == "Demon"
				title = tostring((isDemon and tbl.demonname) or tbl.name or "")
				desc  = tostring((isDemon and tbl.demondescription) or tbl.description or "")
				if typeof(tbl.timer) == "Instance" and tbl.timer:IsA("ValueBase") then
					local rem = tonumber(tbl.timer.Value)
					if rem then timerTag = (" [%s left]"):format(formatMMSS(rem)) end
				elseif type(tbl.timer) == "number" then
					-- Plain number is Unix start timestamp (MissionInfo.luau:272)
					local elapsed = math.max(0, Workspace:GetServerTimeNow() - tbl.timer)
					if elapsed < 86400 then
						timerTag = (" [%s]"):format(formatMMSS(elapsed))
					end
				end
			end
		end
		return title, desc, timerTag
	end

	-- Collects all alive NPC targets listed directly in ReplicatedStorage.State.missions[*].objectives[*].List
	local function getMissionKillListTargets(missions, myChar, myPos)
		local best, bestDist = nil, 1e9
		local totalAlive = 0
		for _, m in ipairs(missions) do
			local objs = m:FindFirstChild("objectives")
			if objs then
				for _, obj in ipairs(objs:GetChildren()) do
					local lf = obj:FindFirstChild("List")
					if lf then
						for _, ov in ipairs(lf:GetChildren()) do
							if ov:IsA("ObjectValue") then
								local npc = ov.Value
								if npc and npc:IsA("Model") and npc.Parent and npc ~= myChar then
									local hum = npc:FindFirstChildOfClass("Humanoid")
									local nhrp = npc:FindFirstChild("HumanoidRootPart")
									if hum and nhrp and hum.Health > 0 then
										totalAlive += 1
										local d = (nhrp.Position - myPos).Magnitude
										if d < bestDist then
											bestDist = d
											best = npc
										end
									end
								end
							end
						end
					end
				end
			end
		end
		return best, totalAlive
	end

	-- Collects ALL live mission markers (Workspace.missionMarker Parts + CollectionService slayerOnly/stalkerOnly/marker)
	-- CRITICAL: Never uses Model:GetPivot() on Workspace.missionMarker (stale origin); always reads inner BasePart.Position!
	local function collectMissionMarkers(myChar)
		local list = {}
		local seen = {}
		local myRace = myChar and myChar:GetAttribute("Race") or "Human"

		local function pushMarker(pos, kind, targetInst, sourceName, camSubject)
			if not pos or pos.Y < -500 or pos.Y > 3000 then return end
			local key = ("%d_%d_%d_%s"):format(math.floor(pos.X / 4), math.floor(pos.Y / 4), math.floor(pos.Z / 4), tostring(kind or ""))
			if seen[key] then return end
			seen[key] = true
			list[#list + 1] = {
				pos        = pos,
				kind       = tostring(kind or "Objective"),
				target     = targetInst,
				name       = tostring(sourceName or "marker"),
				camSubject = camSubject,
			}
		end

		-- 1. Workspace.missionMarker models (verified live in Forest Medicine Retrival!)
		for _, ch in ipairs(Workspace:GetChildren()) do
			if ch.Name == "missionMarker" then
				local part = ch:IsA("BasePart") and ch
					or ch:FindFirstChild("missionMarker")
					or ch:FindFirstChildWhichIsA("BasePart", true)
				if part and part:IsA("BasePart") then
					local gui = part:FindFirstChild("ui") or ch:FindFirstChildWhichIsA("BillboardGui", true)
					local kind = gui and gui:GetAttribute("MarkerKind") or "Objective"
					local mt = part:FindFirstChild("MarkerTarget")
					local target = (mt and mt:IsA("ObjectValue") and mt.Value and mt.Value:IsDescendantOf(Workspace)) and mt.Value or nil
					local pos = part.Position
					if target then
						if target:IsA("BasePart") then
							pos = target.Position
						elseif target:IsA("Model") then
							local p = target:FindFirstChild("HumanoidRootPart") or target.PrimaryPart or target:FindFirstChildWhichIsA("BasePart", true)
							if p then pos = p.Position end
						end
					end
					pushMarker(pos, kind, target, ch.Name)
				end
			end
		end

		-- 2. WorldMarkers CollectionService tags (verified from WorldMarkers.luau:142-153, 243-245)
		local propsFolder = Workspace:FindFirstChild("Props")
		local playerGui = LocalPlayer:FindFirstChildOfClass("PlayerGui")
		local tags = (myRace == "Demon") and { "stalkerOnly", "marker" } or { "slayerOnly", "marker" }
		for _, tag in ipairs(tags) do
			for _, gui in ipairs(CollectionService:GetTagged(tag)) do
				local inValidRoot = gui:IsDescendantOf(Workspace) or (playerGui and gui:IsDescendantOf(playerGui))
				if gui:IsA("BillboardGui") and inValidRoot and gui.PlayerToHideFrom ~= LocalPlayer then
					local par = gui.Parent
					-- Skip dead demon/slayer corpses moved into Workspace.Props (verified live in Tokyo Escort!)
					if propsFolder and par and par:IsDescendantOf(propsFolder) then
						local parentModel = par:FindFirstAncestorOfClass("Model")
						local propHp = parentModel and tonumber(parentModel:GetAttribute("PropHealth"))
						if not (propHp and propHp > 0) then
							continue
						end
					end
					-- Skip disabled enemy/save marks left behind after death
					if (gui.Name == "demonMark" or gui.Name == "slayernpcMark") and gui.Enabled == false then
						continue
					end
					local adr = gui.Adornee or par
					local mt = par and par:FindFirstChild("MarkerTarget")
					local target = (mt and mt:IsA("ObjectValue") and mt.Value and mt.Value:IsDescendantOf(Workspace)) and mt.Value or nil
					local pos = nil
					if target then
						if target:IsA("BasePart") then pos = target.Position
						elseif target:IsA("Model") then
							local p = target:FindFirstChild("HumanoidRootPart") or target.PrimaryPart or target:FindFirstChildWhichIsA("BasePart", true)
							if p then pos = p.Position end
						end
					elseif adr and adr:IsDescendantOf(Workspace) then
						if adr:IsA("BasePart") then pos = adr.Position
						elseif adr:IsA("Attachment") then pos = adr.WorldPosition
						elseif adr:IsA("Model") then
							local p = adr:FindFirstChild("HumanoidRootPart") or adr.PrimaryPart or adr:FindFirstChildWhichIsA("BasePart", true)
							if p then pos = p.Position end
						end
					end
					local kind = gui:GetAttribute("MarkerKind")
					if gui.Name == "saveMark" then
						kind = "Escort"
					elseif not kind then
						if gui.Name == "demonMark" or gui.Name == "slayernpcMark" then
							kind = "Enemy"
						else
							kind = "Objective"
						end
					end
					pushMarker(pos, kind, target, gui.Name, gui:GetAttribute("MarkerCameraSubject"))
				end
			end
		end

		return list
	end

	-- Finds active Villager Escort VIP NPC (verified live: attribute EscortStalkActive on Workspace.Live NPC!)
	local function findEscortVip(myChar)
		local live = Workspace:FindFirstChild("Live")
		if not live then return nil, nil end
		for _, m in ipairs(live:GetChildren()) do
			if m ~= myChar and m:IsA("Model") and m:GetAttribute("EscortStalkActive") ~= nil then
				local hum = m:FindFirstChildOfClass("Humanoid")
				local nhrp = m:FindFirstChild("HumanoidRootPart")
				if hum and nhrp and hum.Health > 0 then
					return m, nhrp
				end
			end
		end
		return nil, nil
	end

	-- Finds a live hostile NPC pointed to by an Enemy marker (or directly near an Enemy marker)
	local function findEnemyMarkerTarget(markers, myChar, myPos)
		local myRace = myChar:GetAttribute("Race")
		local live = Workspace:FindFirstChild("Live")
		local best, bestDist = nil, 1e9

		for _, mk in ipairs(markers) do
			if mk.target and mk.target:IsA("Model") and Movement.isValidFarmTarget(mk.target, myChar, myRace, "HostileNPC") then
				local nhrp = mk.target:FindFirstChild("HumanoidRootPart")
				local d = nhrp and (nhrp.Position - myPos).Magnitude or 1e9
				if d < bestDist then
					bestDist = d
					best = mk.target
				end
			elseif mk.kind == "Enemy" and live then
				for _, m in ipairs(live:GetChildren()) do
					if Movement.isValidFarmTarget(m, myChar, myRace, "HostileNPC") then
						local nhrp = m:FindFirstChild("HumanoidRootPart")
						if nhrp and (nhrp.Position - mk.pos).Magnitude < 45 then
							local d = (nhrp.Position - myPos).Magnitude
							if d < bestDist then
								bestDist = d
								best = m
							end
						end
					end
				end
			end
		end
		return best
	end

	-- Finds strictly whitelisted destructible mission props (Gore Nest Totems / Pipe / Supply Cache ONLY —
	-- NEVER decorative map props like Bucket, Barrel, Crate, Fence, Chair!)
	local function findDestructiblePropTarget(gamemode, markers, myPos)
		local props = Workspace:FindFirstChild("Props")
		if not props then return nil, nil end
		local allowGamemode = PROP_MISSION_GAMEMODES[gamemode] == true
		local bestModel, bestPart, bestDist = nil, nil, 1e9
		for _, m in ipairs(props:GetChildren()) do
			if m:IsA("Model") then
				local hp = tonumber(m:GetAttribute("PropHealth"))
				local pType = tostring(m:GetAttribute("PropType") or "")
				if hp and hp > 0 then
					local nLow = m.Name:lower()
					local isMissionProp = (PROP_TARGET_TYPES[pType] == true)
						or (allowGamemode and (
							nLow:find("totem", 1, true) ~= nil
							or nLow:find("nest", 1, true) ~= nil
							or nLow:find("pipe", 1, true) ~= nil
							or nLow:find("cache", 1, true) ~= nil
							or nLow:find("weapon", 1, true) ~= nil
						))
					if isMissionProp then
						local part = m.PrimaryPart or m:FindFirstChildWhichIsA("BasePart", true)
						if part then
							local d = (part.Position - myPos).Magnitude
							if d < bestDist then
								bestDist = d
								bestModel = m
								bestPart = part
							end
						end
					end
				end
			end
		end
		return bestModel, bestPart
	end

	-- Finds mission ClickDetector collectibles (Workspace.Thrown.BlueFlower / SpiderLily / near Objective markers)
	local function findClickGatherTarget(gamemode, markers, myPos, now)
		-- Fast exit: combat / escort / payload missions never use ClickDetector flowers (avoids costly QueryDescendants!)
		if gamemode == "Escort" or gamemode == "Payload" or COMBAT_GAMEMODES[gamemode] then
			return nil, nil, nil
		end
		local bestItem, bestCD, bestPart, bestDist = nil, nil, nil, 1e9
		local thrown = Workspace:FindFirstChild("Thrown")

		local function considerModelOrPart(obj, cd)
			if not obj or not obj.Parent or not cd or not cd.Parent then return end
			local cdUntil = AutoMission._itemCooldown[obj]
			if cdUntil and now < cdUntil then return end
			local part = obj:IsA("BasePart") and obj
				or obj:FindFirstChild("Root")
				or obj.PrimaryPart
				or obj:FindFirstChildWhichIsA("BasePart", true)
			if not part then return end

			local nLow = obj.Name:lower()
			local nearObjective = false
			for _, mk in ipairs(markers) do
				if mk.kind ~= "Escort" and (part.Position - mk.pos).Magnitude <= 35 then
					nearObjective = true
					break
				end
			end
			local nameMatch = nLow:find("flower", 1, true) ~= nil
				or nLow:find("lily", 1, true) ~= nil
				or nLow:find("herb", 1, true) ~= nil
				or nLow:find("medicin", 1, true) ~= nil
				or nLow:find("scroll", 1, true) ~= nil
				or nLow:find("ingredient", 1, true) ~= nil
				or nLow:find("sample", 1, true) ~= nil

			if nearObjective or nameMatch then
				local d = (part.Position - myPos).Magnitude
				if d < bestDist then
					bestDist = d
					bestItem = obj
					bestCD = cd
					bestPart = part
				end
			end
		end

		if thrown then
			for _, ch in ipairs(thrown:GetChildren()) do
				local cd = ch:FindFirstChildOfClass("ClickDetector") or ch:FindFirstChildWhichIsA("ClickDetector", true)
				if cd then
					considerModelOrPart(ch, cd)
				end
			end
		end

		-- Only scan broader Workspace for ClickDetectors if Gather mission has non-Thrown items
		if (not bestItem) and #markers > 0 and (gamemode == "" or gamemode:lower():find("gather", 1, true) or gamemode:lower():find("lily", 1, true)) then
			local ok, cds = pcall(function() return Workspace:QueryDescendants("ClickDetector") end)
			if ok and type(cds) == "table" then
				for _, cd in ipairs(cds) do
					local par = cd.Parent
					if par and (not thrown or not par:IsDescendantOf(thrown)) then
						local model = par:IsA("Model") and par or (par.Parent and par.Parent:IsA("Model") and par.Parent) or par
						considerModelOrPart(model, cd)
					end
				end
			end
		end

		return bestItem, bestCD, bestPart
	end

	-- Finds active Payload Cart (Supply Delivery)
	local function findPayloadCart(myPos)
		local best, bestPart, bestDist = nil, nil, 1e9
		for _, cart in ipairs(CollectionService:GetTagged("PayloadCart")) do
			if cart and cart.Parent and cart:IsDescendantOf(Workspace) then
				local part = (cart:IsA("BasePart") and cart)
					or cart.PrimaryPart
					or cart:FindFirstChild("HumanoidRootPart")
					or cart:FindFirstChildWhichIsA("BasePart", true)
				if part then
					local d = (part.Position - myPos).Magnitude
					if d < bestDist then
						bestDist = d
						best = cart
						bestPart = part
					end
				end
			end
		end
		return best, bestPart
	end

	-- Finds mission ProximityPrompts strictly near Objective/Talk markers (excludes shop clothes & unrelated static NPCs)
	local function findMissionPromptTarget(gamemode, markers, myPos, now)
		if #markers == 0 then return nil, nil end
		-- Skip expensive full-Workspace QueryDescendants on pure combat / escort / gather modes with no Talk/Objective prompt markers
		if gamemode == "Escort" or gamemode == "Gather Medicinal Flowers" or COMBAT_GAMEMODES[gamemode] then
			local hasTalk = false
			for _, mk in ipairs(markers) do
				if mk.kind == "Talk" then hasTalk = true; break end
			end
			if not hasTalk then return nil, nil end
		end
		local clothes = Workspace:FindFirstChild("Clothes")
		local bestP, bestPos, bestDist = nil, nil, 1e9
		local ok, prompts = pcall(function() return Workspace:QueryDescendants("ProximityPrompt") end)
		if not ok or type(prompts) ~= "table" then return nil, nil end

		for _, p in ipairs(prompts) do
			if p.Enabled and (not clothes or not p:IsDescendantOf(clothes)) then
				local cdUntil = AutoMission._itemCooldown[p]
				if not cdUntil or now >= cdUntil then
					local objLow = tostring(p.ObjectText or ""):lower()
					local actLow = tostring(p.ActionText or ""):lower()
					-- Never touch paid shops or unrelated house doors
					if not objLow:find("buy ", 1, true) and not objLow:find("¥", 1, true) and not actLow:find("buy ", 1, true) then
						local par = p.Parent
						local pos = par and (
							(par:IsA("BasePart") and par.Position)
							or (par:IsA("Attachment") and par.WorldPosition)
							or (par:IsA("Model") and (par.PrimaryPart and par.PrimaryPart.Position or par:FindFirstChildWhichIsA("BasePart", true) and par:FindFirstChildWhichIsA("BasePart", true).Position))
						)
						if pos then
							for _, mk in ipairs(markers) do
								if (mk.kind == "Objective" or mk.kind == "Talk") and (pos - mk.pos).Magnitude <= 30 then
									local d = (pos - myPos).Magnitude
									if d < bestDist then
										bestDist = d
										bestP = p
										bestPos = pos
									end
									break
								end
							end
						end
					end
				end
			end
		end
		return bestP, bestPos
	end

	-- Street-only raycast (excludes Buildings/Roofs/Trees/Props so Escort navmesh NEVER climbs onto roofs!)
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
		for _, z in ipairs(AutoMission._escortAvoidZones) do
			local r = z.radius or 48
			if now < z.expireAt and (Vector3.new(pos.X - z.pos.X, 0, pos.Z - z.pos.Z)).Magnitude < r then
				return true
			end
		end
		return false
	end

	-- True only when stepping fromPos -> toPos enters or moves DEEPER into an avoid zone (allows escaping outward!)
	local function isMovingIntoAvoidZone(fromPos, toPos, now)
		for _, z in ipairs(AutoMission._escortAvoidZones) do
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
		for _, z in ipairs(AutoMission._escortAvoidZones) do
			if (Vector3.new(pos.X - z.pos.X, 0, pos.Z - z.pos.Z)).Magnitude < 25 then
				z.expireAt = math.max(z.expireAt, now + ttl)
				z.radius = math.max(z.radius or 48, radius)
				return
			end
		end
		AutoMission._escortAvoidZones[#AutoMission._escortAvoidZones + 1] = {
			pos = pos,
			radius = radius,
			expireAt = now + ttl,
		}
		if #AutoMission._escortAvoidZones > 14 then
			table.remove(AutoMission._escortAvoidZones, 1)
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

	-- 360-degree 12-ray clearance + corner-lookahead scanner: finds unobstructed corridors & L-turn exits!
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
				-- Bonus for short/walled alleys that open into a perpendicular street (L-turn exits!),
				-- without outscoring an already wide-open straight road (clearDist >= 36)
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
				-- Goal alignment bonus scales up on open roads
				if clearDist >= 24 then
					score += dir:Dot(goalDir) * 18.0
				elseif clearDist >= 16 then
					score += dir:Dot(goalDir) * 8.0
				end
				-- Penalize reversing 180-deg straight back down the alley we just walked
				if prevDir and dir:Dot(-prevDir) > 0.55 then
					score -= 45.0
				end
				-- Strong penalty if probe leads deeper into a blacklisted dead-end pocket (allows escaping outward!)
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

	-- Async PathfindingService street-only segment planner for Villager Escort
	-- Uses AgentCanJump=false + Building exclusion + Raycast LOS verification (rejects MeshPart wall clips!) + angle fan!
	local function requestEscortPathAsync(fromPos, areaPos, myChar, vipModel, now)
		if AutoMission._escortComputing then return end
		if (now - AutoMission._escortPathAt) < 2.2 then return end
		AutoMission._escortComputing = true
		AutoMission._escortPathAt = now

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
					local path = PathfindingSvc:CreatePath({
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
									-- Verify first 8 segments do NOT clip through non-navmesh MeshParts (e.g. Tokyo Cube.006!)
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
			AutoMission._escortComputing = false
			if ok and type(wps) == "table" and #wps > 0 then
				AutoMission._escortWaypoints = wps
				AutoMission._escortWpIdx = 1
			end
		end)
	end

	local function findNearestHostileMissionNPC(myChar, refPos, maxDist)
		local myRace = myChar:GetAttribute("Race")
		local live = Workspace:FindFirstChild("Live")
		if not live then return nil end
		local limit = maxDist or 1e9
		local best, bestDist = nil, limit
		for _, m in ipairs(live:GetChildren()) do
			if Movement.isValidFarmTarget(m, myChar, myRace, "HostileNPC") then
				local nhrp = m:FindFirstChild("HumanoidRootPart")
				if nhrp then
					local d = (nhrp.Position - refPos).Magnitude
					if d < bestDist then
						bestDist = d
						best = m
					end
				end
			end
		end
		return best
	end

	-- ========================================================================
	-- INTERACTORS: POPUP CONFIRM, DIALOGUE ADVANCE, CLICKDETECTOR, PROXIMITY
	-- ========================================================================
	local function stepMissionQuestionPopup(now)
		local pg = LocalPlayer:FindFirstChild("PlayerGui")
		local hud = pg and pg:FindFirstChild("HUD_Stay_Inset")
		local notifs = hud and hud:FindFirstChild("Notifications")
		local qFolder = notifs and notifs:FindFirstChild("Questions")
		if not qFolder then return false end

		for _, frame in ipairs(qFolder:GetChildren()) do
			if frame:IsA("GuiObject") and frame.Visible then
				local titleText = ""
				local bodyParts = {}
				local btnMap = {}
				local btnNames = {}
				for _, d in ipairs(frame:GetDescendants()) do
					if d:IsA("GuiButton") and d.Visible then
						local bKey = d.Name
						if d:IsA("TextButton") and d.Text ~= "" then
							bKey = d.Text
						end
						btnMap[bKey] = d
						btnMap[d.Name] = d
						btnNames[#btnNames + 1] = bKey
					elseif d:IsA("TextLabel") and d.Visible and d.Text ~= "" then
						if d.Name == "Title" then
							titleText = d.Text
						else
							bodyParts[#bodyParts + 1] = d.Text
						end
					end
				end
				if #btnNames > 0 then
					local action, pickKey = AutoMission.classifyPopup(titleText, table.concat(bodyParts, " "), btnNames, AutoMission._cancelResetMode)
					if action == "confirm_mission" and pickKey and btnMap[pickKey] then
						if (now - AutoMission._lastPopupClick) >= 0.8 then
							AutoMission._lastPopupClick = now
							fireGuiButton(btnMap[pickKey])
							AutoMission.Stats.queuesTriggered += 1
							AutoMission.StatusText = "Confirmed Mission Queue!"
						end
						return true
					elseif action == "confirm_cancel" and pickKey and btnMap[pickKey] then
						if (now - AutoMission._lastPopupClick) >= 0.8 then
							AutoMission._lastPopupClick = now
							fireGuiButton(btnMap[pickKey])
							AutoMission._cancelResetMode = false
							AutoMission._queuedSince = 0
							AutoMission.StatusText = "Resetting stale queue..."
						end
						return true
					elseif action == "ignore_cancel" then
						-- Never cancel an active healthy queue; dismiss the cancel popup if accidentally opened
						local denyBtn = btnMap["no"] or btnMap["Deny"] or btnMap["Dismiss"] or btnMap["Cancel"]
						if denyBtn and (now - AutoMission._lastPopupClick) >= 0.8 then
							AutoMission._lastPopupClick = now
							fireGuiButton(denyBtn)
						end
						return true
					end
				end
			end
		end
		return false
	end

	local function stepMissionDialogue(now)
		if not DialogueLocalMod or not DialogueEvent then return false end
		local active = DialogueLocalMod.ActiveDialogue
		if not active or active.Destroyed then return false end
		if (now - AutoMission._lastDialogueAt) < 0.45 then return true end
		AutoMission._lastDialogueAt = now

		pcall(function()
			if active.Message and active.Message.Message then
				if active.Message.Message.TypingText and type(active.Message.Message.SkipText) == "function" then
					active.Message.Message:SkipText()
				end
				active.MessageConfirmed = true
			end
		end)

		local choices = active.Choices and active.Choices.CurrentChoices
		if type(choices) == "table" and #choices > 0 then
			local preferred = nil
			local fallback = nil
			for _, ch in ipairs(choices) do
				local txt = tostring(ch.Text or ""):lower()
				-- Never spend money or click exit if a positive mission choice exists
				if not txt:find("¥", 1, true) and not txt:find("yen", 1, true) then
					if txt:find("follow", 1, true) or txt:find("lead", 1, true) or txt:find("escort", 1, true)
						or txt:find("complete", 1, true) or txt:find("turn in", 1, true) or txt:find("deliver", 1, true)
						or txt:find("yes", 1, true) or txt:find("ready", 1, true) or txt:find("here", 1, true)
						or txt:find("help", 1, true) or txt:find("start", 1, true) or txt:find("accept", 1, true) then
						preferred = ch
						break
					elseif ch.SendPacket ~= nil and ch.SendPacket ~= -1 and not txt:find("bye", 1, true) and not txt:find("nevermind", 1, true) then
						fallback = fallback or ch
					end
				end
			end
			local pick = preferred or fallback
			if pick and pick.SendPacket ~= nil then
				pcall(function() DialogueEvent:FireServer({ choice = pick.SendPacket }) end)
			else
				pcall(function() DialogueEvent:FireServer({ exit = true }) end)
			end
		end
		return true
	end

	local function triggerMissionPrompt(prompt)
		if not prompt or not prompt.Parent or not prompt.Enabled then return false end
		local ok = Movement.triggerPrompt(prompt)
		if ok then return true end
		-- Extra InputHoldBegin/End fallback (verified on Demon Hunter custom prompts!)
		pcall(function()
			prompt:InputHoldBegin()
			task.delay(math.clamp((prompt.HoldDuration or 0.1) + 0.08, 0.12, 2.0), function()
				if prompt and prompt.Parent then
					pcall(function() prompt:InputHoldEnd() end)
				end
			end)
		end)
		return true
	end

	local function tryClickCollectible(char, hrp, hum, item, cd, part, now)
		-- CRITICAL: Unequip tools before ClickDetector (Cursors.luau checks ToolsEquipped <= 0)
		if char:FindFirstChildOfClass("Tool") then
			pcall(function() hum:UnequipTools() end)
		end

		local firstAt = AutoMission._clickFirstAt[item]
		if not firstAt then
			firstAt = now
			AutoMission._clickFirstAt[item] = now
		end

		-- Rotation guard: if an item stubbornly refuses to vanish for 6.5s, temporarily rotate to next collectible
		if (now - firstAt) > 6.5 then
			AutoMission._itemCooldown[item] = now + 8.0
			AutoMission._clickFirstAt[item] = nil
			return
		end

		if (now - AutoMission._lastClickAt) >= 0.45 then
			AutoMission._lastClickAt = now
			if type(fireclickdetector) == "function" then
				local ok = pcall(fireclickdetector, cd)
				if ok then AutoMission.Stats.itemsClicked += 1 end
			end
		end

		-- Camera center-screen VIM fallback if still present after 2.2s (works even under LockCenter ShiftLock!)
		if (now - firstAt) >= 2.2 and (now - AutoMission._lastCamClickAt) >= 0.9 and VirtualInputMgr then
			AutoMission._lastCamClickAt = now
			local cam = Workspace.CurrentCamera
			if cam then
				local p = part.Position
				local vp = cam.ViewportSize
				local cx, cy = vp.X * 0.5, vp.Y * 0.5
				pcall(function()
					cam.CFrame = CFrame.lookAt(p + Vector3.new(0, 2.6, 2.6), p)
					VirtualInputMgr:SendMouseButtonEvent(cx, cy, 0, true, game, 0)
					task.delay(0.06, function()
						pcall(function()
							VirtualInputMgr:SendMouseButtonEvent(cx, cy, 0, false, game, 0)
						end)
					end)
				end)
			end
		end
	end

	-- ========================================================================
	-- MOVEMENT & STREAMING HELPER FOR MISSIONS
	-- ========================================================================
	local function requestStreamIfFar(destPos, curPos, now)
		if (destPos - curPos).Magnitude > 140 and (now - AutoMission._lastStreamReqAt) >= 1.5 then
			AutoMission._lastStreamReqAt = now
			task.spawn(function()
				pcall(function() LocalPlayer:RequestStreamAroundAsync(destPos, 1.0) end)
			end)
		end
	end

	local function moveToPosition(hrp, destPos, cdt, stayAboveGround, arriveYOffset)
		local speed = math.clamp(tonumber(Cfg.farmTravelSpeed) or 220, 60, 320)
		if (not stayAboveGround) and Cfg.missionUseUnderground then
			AutoMission._needNoclip = true
			return Movement.stepUndergroundGlide(hrp, destPos, cdt, arriveYOffset)
		end

		-- Surface/air smooth glide (LaunchGuard-safe velocity = 0)
		AutoMission._needNoclip = true
		local goal = destPos + Vector3.new(0, arriveYOffset or 3.2, 0)
		local diff = goal - hrp.Position
		local dist = diff.Magnitude
		local step = speed * cdt
		hrp.AssemblyLinearVelocity = Vector3.zero
		hrp.AssemblyAngularVelocity = Vector3.zero
		if dist <= step or dist <= 3.0 then
			hrp.CFrame = CFrame.new(goal)
			return true, dist
		end
		local nextPos = hrp.Position + diff.Unit * step
		local flat = Vector3.new(diff.X, 0, diff.Z)
		if flat.Magnitude > 0.05 then
			hrp.CFrame = CFrame.lookAt(nextPos, nextPos + flat.Unit)
		else
			hrp.CFrame = CFrame.new(nextPos)
		end
		return false, dist
	end

	-- ========================================================================
	-- CROW DISPATCH & DEMON EYE RECON CONFLICT-FREE NATIVE AUTO-PILOT
	-- Verified against CrowMissionClient.luau & DemonEyeReconClient.luau:
	--   - Primary mode drives the game's own client controller via CurrentCamera +
	--     VirtualInputManager (W / Space) so ONLY ONE clean crowPosition/eyePosition
	--     stream is sent to server (eliminates 2-stream rubber-banding!).
	--   - Direct remote fallback runs ONLY if VirtualInputManager is unavailable.
	-- ========================================================================
	local function setFlightKey(keyCode, isDown)
		if not VirtualInputMgr then return end
		if keyCode == Enum.KeyCode.W then
			if AutoMission._flightKeyW == isDown then return end
			AutoMission._flightKeyW = isDown
		elseif keyCode == Enum.KeyCode.Space then
			if AutoMission._flightKeySpace == isDown then return end
			AutoMission._flightKeySpace = isDown
		end
		pcall(function()
			VirtualInputMgr:SendKeyEvent(isDown, keyCode, false, game)
		end)
	end

	local function releaseFlightKeys()
		setFlightKey(Enum.KeyCode.W, false)
		setFlightKey(Enum.KeyCode.Space, false)
		AutoMission._flightStallPos = nil
	end

	local function tryClickFlightUnstuck(isCrow, now)
		if (now - AutoMission._lastFlightUnstk) < 5.5 then return end
		local pg = LocalPlayer:FindFirstChildOfClass("PlayerGui")
		local hud = pg and pg:FindFirstChild("HUD_Stay_Inset")
		local holder = hud and hud:FindFirstChild(isCrow and "CrowUnstuck" or "EyeUnstuck")
		local btn = holder and holder:FindFirstChild("Unstuck")
		if btn and btn:IsA("GuiButton") and holder.Visible then
			AutoMission._lastFlightUnstk = now
			fireGuiButton(btn)
		end
	end

	local function stepRemoteFlight(isCrow, cdt, now, markers)
		local active = isCrow and AutoMission._crowActive or AutoMission._eyeActive
		local frozen = isCrow and AutoMission._crowFrozen or AutoMission._eyeFrozen
		if not active or frozen then
			releaseFlightKeys()
			return false
		end

		-- Discover destination: (1) event arg, (2) MarkerCameraSubject match, (3) CrowDelivery, (4) markers[1]
		local dest = isCrow and AutoMission._crowDest or AutoMission._eyeDest
		if not dest then
			local wantSubj = isCrow and "CrowCamTarget" or "EyeCamTarget"
			for _, mk in ipairs(markers) do
				if mk.camSubject == wantSubj then
					dest = mk.pos
					break
				end
			end
			if (not dest) and isCrow then
				local cdFolder = Workspace:FindFirstChild("CrowDelivery")
				if cdFolder then
					local p = cdFolder:FindFirstChildWhichIsA("BasePart", true)
					if p then dest = p.Position end
				end
			end
			if (not dest) and #markers > 0 then
				dest = markers[1].pos
			end
			if not dest then
				releaseFlightKeys()
				return false
			end
			if isCrow then AutoMission._crowDest = dest else AutoMission._eyeDest = dest end
		end

		local thrown = Workspace:FindFirstChild("Thrown")
		-- Exact verified model names (CrowMissionClient.luau:168, DemonEyeReconClient.luau:512)
		local modelName = isCrow and "CrowMission_ActiveCrow" or "DemonEyeRecon_Active"
		local activeModel = thrown and thrown:FindFirstChild(modelName)
		local prim = activeModel and (activeModel.PrimaryPart or activeModel:FindFirstChildWhichIsA("BasePart", true))
		local camTarget = Workspace:FindFirstChild(isCrow and "CrowCamTarget" or "EyeCamTarget")
		local cam = Workspace.CurrentCamera

		local curPos = (prim and prim.Position)
			or (camTarget and camTarget.Position)
			or (isCrow and AutoMission._crowPos or AutoMission._eyePos)
		if not curPos then
			local char = LocalPlayer.Character
			local hrp = char and char:FindFirstChild("HumanoidRootPart")
			curPos = hrp and (hrp.Position + Vector3.new(0, isCrow and 15 or 2, 0)) or dest
		end

		local dx = dest.X - curPos.X
		local dz = dest.Z - curPos.Z
		local horizDist = math.sqrt(dx * dx + dz * dz)

		-- PRIMARY CONFLICT-FREE MODE: drive CrowMissionClient / DemonEyeReconClient natively via Camera + VIM!
		if VirtualInputMgr and cam and (prim or camTarget) then
			if isCrow then AutoMission._crowPos = curPos else AutoMission._eyePos = curPos end

			local hDir = (horizDist > 0.5) and Vector3.new(dx / horizDist, 0, dz / horizDist) or Vector3.new(0, 0, -1)
			local lookTarget
			if isCrow then
				local surfHere = Movement.resolveGroundSurfaceY(curPos.X, curPos.Z, math.max(curPos.Y, dest.Y)) or curPos.Y
				local aheadP = curPos + hDir * math.min(35, horizDist)
				local surfAhead = Movement.resolveGroundSurfaceY(aheadP.X, aheadP.Z, math.max(curPos.Y, dest.Y)) or surfHere
				local maxSurf = math.max(surfHere, surfAhead)
				if horizDist > 75 then
					-- High safe cruise over all buildings/trees
					local cruiseY = math.max(maxSurf + 42, dest.Y + 32)
					lookTarget = Vector3.new(dest.X, cruiseY, dest.Z)
					setFlightKey(Enum.KeyCode.Space, curPos.Y < (maxSurf + 18))
				else
					-- Smooth dive straight into arrival cylinder (distance <= 30 triggers native crowArrived!)
					lookTarget = Vector3.new(dest.X, math.max(dest.Y + 6, maxSurf + 8), dest.Z)
					setFlightKey(Enum.KeyCode.Space, false)
				end
			else
				-- DemonEye ground runner: aim horizontally toward destination, hop over curbs/obstacles
				lookTarget = Vector3.new(dest.X, curPos.Y, dest.Z)
				setFlightKey(Enum.KeyCode.Space, false)
			end

			local camDir = (lookTarget - curPos)
			if camDir.Magnitude > 0.2 then
				local u = camDir.Unit
				pcall(function()
					cam.CFrame = CFrame.lookAt(curPos - u * 12 + Vector3.new(0, 3, 0), curPos + u * 40)
				end)
			end
			setFlightKey(Enum.KeyCode.W, horizDist > 8)

			-- Stall detector: jump (DemonEye) or fire native CrowUnstuck / EyeUnstuck button
			if not AutoMission._flightStallPos or (curPos - AutoMission._flightStallPos).Magnitude >= 3.0 then
				AutoMission._flightStallPos = curPos
				AutoMission._flightStallAt = now
			else
				local stalledFor = now - AutoMission._flightStallAt
				if (not isCrow) and stalledFor >= 0.9 and (now - AutoMission._lastFlightJump) >= 1.1 then
					AutoMission._lastFlightJump = now
					pcall(function()
						VirtualInputMgr:SendKeyEvent(true, Enum.KeyCode.Space, false, game)
						task.delay(0.08, function()
							pcall(function() VirtualInputMgr:SendKeyEvent(false, Enum.KeyCode.Space, false, game) end)
						end)
					end)
				end
				if stalledFor >= 3.5 then
					tryClickFlightUnstuck(isCrow, now)
					AutoMission._flightStallAt = now
				end
			end

			requestStreamIfFar(dest, curPos, now)
			AutoMission.Phase = isCrow and "CrowFly" or "EyeFly"
			AutoMission.StatusText = ("%s native pilot (%dst)"):format(isCrow and "Crow Dispatch" or "Demon Eye", math.floor(horizDist))
			return true
		end

		-- FALLBACK MODE (only if VirtualInputManager is unavailable on executor)
		local flySpeed = isCrow and 96 or 42 -- strictly below Crow 120 / DemonEye 45 st/s client caps
		local step = flySpeed * cdt
		local nextX, nextZ
		if horizDist <= step or horizDist <= 22 then
			nextX, nextZ = dest.X, dest.Z
		else
			nextX = curPos.X + (dx / horizDist) * step
			nextZ = curPos.Z + (dz / horizDist) * step
		end

		local surfY = Movement.resolveGroundSurfaceY(nextX, nextZ, math.max(curPos.Y, dest.Y))
		local targetY = isCrow
			and math.max((surfY or dest.Y) + 18, dest.Y + 12)
			or ((surfY or dest.Y) + 0.8)
		local nextY = curPos.Y + math.clamp(targetY - curPos.Y, -step, step)
		local nextPos = Vector3.new(nextX, nextY, nextZ)

		if isCrow then AutoMission._crowPos = nextPos else AutoMission._eyePos = nextPos end
		if prim and prim.Parent then
			pcall(function()
				local flat = Vector3.new(dx, 0, dz)
				if flat.Magnitude > 0.1 then
					prim.CFrame = CFrame.lookAt(nextPos, nextPos + flat.Unit)
				else
					prim.CFrame = CFrame.new(nextPos)
				end
			end)
		end

		requestStreamIfFar(dest, nextPos, now)

		local lastSend = isCrow and AutoMission._lastCrowSend or AutoMission._lastEyeSend
		if (now - lastSend) >= 0.1 then
			if isCrow then
				AutoMission._lastCrowSend = now
				if CrowMissionEvent then
					pcall(function() CrowMissionEvent:FireServer("crowPosition", nextPos) end)
					if horizDist <= 30 then
						pcall(function() CrowMissionEvent:FireServer("crowArrived") end)
					end
				end
			else
				AutoMission._lastEyeSend = now
				if DemonEyeReconEvent then
					pcall(function() DemonEyeReconEvent:FireServer("eyePosition", nextPos) end)
					if horizDist <= 30 then
						pcall(function() DemonEyeReconEvent:FireServer("eyeArrived") end)
					end
				end
			end
		end

		AutoMission.Phase = isCrow and "CrowFly" or "EyeFly"
		AutoMission.StatusText = ("%s autopilot (%dst)"):format(isCrow and "Crow Dispatch" or "Demon Eye", math.floor(horizDist))
		return true
	end

	-- ========================================================================
	-- ANTI-STUCK WATCHDOG (PROGRESS MONITOR + UNSTUCK NPC + HARD-STUCK NUDGE)
	-- ========================================================================
	local function updateProgressAndWatchdog(progressSig, hrp, inMission, now)
		if progressSig ~= AutoMission._lastProgressSig then
			AutoMission._lastProgressSig = progressSig
			AutoMission._lastProgressAt = now
			return
		end
		if not inMission or not Cfg.missionAutoUnstuck then return end

		local stalledSec = now - AutoMission._lastProgressAt
		if stalledSec >= 16.0 and (now - AutoMission._lastUnstuckAt) >= 20.0 then
			AutoMission._lastUnstuckAt = now
			AutoMission.Stats.unstucksFired += 1
			table.clear(AutoMission._itemCooldown)
			table.clear(AutoMission._clickFirstAt)
			AutoMission._markerIdx += 1
			if UnstuckNPCEvent and UnstuckNPCEvent:IsA("RemoteEvent") then
				pcall(function() UnstuckNPCEvent:FireServer() end)
			end
			-- Brief surface hop to wake any Area/Zone trigger that might need above-ground presence
			if hrp then
				local surfY = Movement.resolveGroundSurfaceY(hrp.Position.X, hrp.Position.Z, hrp.Position.Y)
				if surfY and hrp.Position.Y < surfY - 2 then
					AutoMission._surfaceHoldPos = Vector3.new(hrp.Position.X, surfY + 3.5, hrp.Position.Z)
					AutoMission._surfaceUntil = now + 1.4
				end
			end
		end
	end

	local function ensureRemoteHooks()
		bindGameRefs()
		if (not _crowHooked) and CrowMissionEvent and CrowMissionEvent:IsA("RemoteEvent") then
			_crowHooked = true
			ClientCtx.regConn(CrowMissionEvent.OnClientEvent:Connect(function(cmd, a, b)
				if not ClientCtx.isAlive() then return end
				if cmd == "startCrow" then
					AutoMission._crowActive = true
					AutoMission._crowFrozen = false
					AutoMission._crowPos    = typeof(a) == "Vector3" and (a + Vector3.new(0, 15, 0)) or nil
					AutoMission._crowDest   = typeof(b) == "Vector3" and b or nil
				elseif cmd == "freezeCrow" then
					AutoMission._crowFrozen = true
					releaseFlightKeys()
				elseif cmd == "resumeCrow" then
					AutoMission._crowActive = true
					AutoMission._crowFrozen = false
					if typeof(a) == "Vector3" then AutoMission._crowPos = a end
					if typeof(b) == "Vector3" then AutoMission._crowDest = b end
				elseif cmd == "stopCrow" then
					AutoMission._crowActive = false
					AutoMission._crowFrozen = false
					AutoMission._crowPos    = nil
					AutoMission._crowDest   = nil
					releaseFlightKeys()
				end
			end))
		end
		if (not _eyeHooked) and DemonEyeReconEvent and DemonEyeReconEvent:IsA("RemoteEvent") then
			_eyeHooked = true
			ClientCtx.regConn(DemonEyeReconEvent.OnClientEvent:Connect(function(cmd, a, b)
				if not ClientCtx.isAlive() then return end
				-- Verified remote name from DemonEyeReconClient.luau:1018 ("startEye", NOT "startGroundMovement")
				if cmd == "startEye" or cmd == "resumeEye" then
					AutoMission._eyeActive = true
					AutoMission._eyeFrozen = false
					if typeof(a) == "Vector3" then AutoMission._eyePos = a end
					if typeof(b) == "Vector3" then AutoMission._eyeDest = b end
				elseif cmd == "freezeEye" then
					AutoMission._eyeFrozen = true
					releaseFlightKeys()
				elseif cmd == "stopEye" then
					AutoMission._eyeActive = false
					AutoMission._eyeFrozen = false
					AutoMission._eyePos    = nil
					AutoMission._eyeDest   = nil
					releaseFlightKeys()
				end
			end))
		end
	end

	-- Manual helpers exposed for UI buttons
	function AutoMission.triggerQueueNow()
		bindGameRefs()
		if FamiliarToggle and FamiliarToggle:IsA("RemoteEvent") then
			pcall(function() FamiliarToggle:FireServer() end)
			AutoMission._lastToggleAt = os.clock()
			return true
		end
		return false
	end

	function AutoMission.triggerUnstuckNow()
		bindGameRefs()
		if UnstuckNPCEvent and UnstuckNPCEvent:IsA("RemoteEvent") then
			pcall(function() UnstuckNPCEvent:FireServer() end)
			AutoMission.Stats.unstucksFired += 1
			AutoMission._lastUnstuckAt = os.clock()
			return true
		end
		return false
	end

	-- ========================================================================
	-- MAIN HEARTBEAT CONTROLLER
	-- ========================================================================
	local function stepMissionHeartbeat(dt)
		if not ClientCtx.isAlive() then return end
		if (not FamiliarToggle) or (not _crowHooked) or (not DayNightWheel) then
			ensureRemoteHooks()
		end
		if not Cfg.autoMissionEnabled then
			releaseFlightKeys()
			AutoMission._needNoclip = false
			AutoMission.Phase = "Off"
			AutoMission.StatusText = "Off"
			return
		end

		local now = os.clock()
		local cdt = math.clamp(dt or 0.016, 0.002, 0.08)
		local curWorld = Movement.getCurrentWorld()

		-- Guard 1: Non-playable lobby / Menu / Death World / Tutorial
		if NON_PLAY_WORLDS[curWorld] or Workspace:GetAttribute("MissionGamemode") == "Tutorial" then
			releaseFlightKeys()
			AutoMission._needNoclip = false
			AutoMission.Phase = "Lobby"
			AutoMission.StatusText = "Idle (" .. curWorld .. ")"
			return
		end

		-- Guard 2: Server teleport in progress
		if LocalPlayer:GetAttribute("Teleporting") == true then
			releaseFlightKeys()
			AutoMission._needNoclip = false
			AutoMission._crowActive = false
			AutoMission._eyeActive = false
			AutoMission.Phase = "Teleporting"
			AutoMission.StatusText = "Teleporting..."
			return
		end

		-- Guard 2b: Co-op Mission Spectate auto-exit (verified from SpectateMission.luau:15-17)
		do
			local pg = LocalPlayer:FindFirstChildOfClass("PlayerGui")
			local spec = pg and pg:FindFirstChild("Spectate")
			if spec and spec:IsA("ScreenGui") and spec.Enabled then
				local mainF = spec:FindFirstChild("Main")
				local sendBack = mainF and mainF:FindFirstChild("SendBack")
				if sendBack and sendBack:IsA("GuiButton") and sendBack.Visible and (now - AutoMission._lastSpectateClk) >= 1.5 then
					AutoMission._lastSpectateClk = now
					fireGuiButton(sendBack)
					releaseFlightKeys()
					AutoMission._needNoclip = false
					AutoMission.Phase = "SpectateExit"
					AutoMission.StatusText = "Exiting mission spectate..."
					return
				end
			end
		end

		-- Guard 3: LoadingScreen / Spawn readiness (critical for clean Autoload!)
		local loadBlocked, lsGui = isLoadingBlocking()
		if loadBlocked then
			releaseFlightKeys()
			tryAutoSkipLoading(lsGui)
			AutoMission._needNoclip = false
			AutoMission.Phase = "Loading"
			AutoMission.StatusText = "Waiting for load..."
			return
		end

		local char, hrp, hum = Adapter.getLocalCharacter()
		if not char or not hrp or not hum or hum.Health <= 0 then
			releaseFlightKeys()
			AutoMission._needNoclip = false
			AutoMission.Phase = "Respawn"
			AutoMission.StatusText = "Waiting for character..."
			return
		end

		if char ~= AutoMission._lastChar then
			AutoMission._lastChar = char
			AutoMission._spawnedAt = now
			AutoMission._lastProgressAt = now
			AutoMission._stuckCheckPos = hrp.Position
			AutoMission._stuckCheckAt = now
		end

		-- Short settle window right after spawn / autoload so server initializes character state cleanly
		if (LocalPlayer:GetAttribute("HasSpawned") == false) or (now - AutoMission._spawnedAt) < 1.8 then
			AutoMission._needNoclip = false
			AutoMission.Phase = "Settle"
			AutoMission.StatusText = "Spawning & settling..."
			return
		end

		-- Check whether we are inside a Mission Server or have an active mission entry
		local missions = getActiveMissionInstances()
		local inMissionServer = isInMissionServer()
		local hasActiveMission = (#missions > 0)
		local gamemode = tostring(Workspace:GetAttribute("MissionGamemode") or "")
		AutoMission.ActiveGamemode = gamemode

		if hasActiveMission then
			local mId = missions[1].Name
			if mId ~= AutoMission._lastMissionId then
				AutoMission._lastMissionId = mId
				AutoMission._hadActiveMission = true
				AutoMission._lastProgressAt = now
				AutoMission._markerIdx = 1
				AutoMission._escortWaypoints = nil
				AutoMission._escortDetourDir = nil
				AutoMission._escortDetourUntil = 0
				AutoMission._escortLastTurnAt = 0
				AutoMission._escortLastVipPos = nil
				AutoMission._escortBestGoalDist = 1e9
				AutoMission._escortBestGoalAt = now
				table.clear(AutoMission._escortAvoidZones)
				table.clear(AutoMission._itemCooldown)
				table.clear(AutoMission._clickFirstAt)
				AutoMission.Stats.missionsSeen += 1
			end
		end

		-- ====================================================================
		-- MODE A: OVERWORLD QUEUE LOOP (not in a Mission Server & no active mission)
		-- ====================================================================
		if (not inMissionServer) and (not hasActiveMission) then
			releaseFlightKeys()
			AutoMission._crowActive = false
			AutoMission._eyeActive = false
			AutoMission._hadActiveMission = false
			AutoMission.ActiveTitle = ""

			-- 1. Always handle MISSION popup first!
			if stepMissionQuestionPopup(now) then
				AutoMission.Phase = "ConfirmQueue"
				return
			end

			-- 2. In hostile overworld, optionally stay safely underground while waiting so mobs never combat-tag us
			local inSafeHub = SAFE_HUB_WORLDS[curWorld] == true
			if (not inSafeHub) and Cfg.missionHideWhileWait then
				AutoMission._needNoclip = true
				Movement.holdUndergroundFloat(hrp, cdt)
			else
				if AutoMission._needNoclip then
					Movement.popToSurfaceIfUnderground(char)
				end
				AutoMission._needNoclip = false
			end

			if not Cfg.missionAutoQueue then
				AutoMission.Phase = "Idle"
				AutoMission.StatusText = "Idle (Auto Queue OFF)"
				return
			end

			-- 3. Check if already queued (FamiliarOn == true or StartingQueue == true)
			local isQueued = (char:GetAttribute("FamiliarOn") == true) or (LocalPlayer:GetAttribute("StartingQueue") == true)
			if isQueued then
				if AutoMission._queuedSince <= 0 then
					AutoMission._queuedSince = now
				end
				local waited = math.floor(now - AutoMission._queuedSince)
				local isDayNow, secToNight = isDaytimeNow()
				-- Anti-stuck stale queue recycle: if queued > 105s during Night without teleporting, re-cycle once
				if (not isDayNow) and waited >= 105 and (now - AutoMission._lastToggleAt) >= 12.0 then
					AutoMission._lastToggleAt = now
					AutoMission._cancelResetMode = true
					if FamiliarToggle and FamiliarToggle:IsA("RemoteEvent") then
						pcall(function() FamiliarToggle:FireServer() end)
					end
					AutoMission.Phase = "RecycleQueue"
					AutoMission.StatusText = "Stale queue >105s — recycling..."
					return
				end
				AutoMission.Phase = "Queued"
				AutoMission.StatusText = isDayNow
					and ("Queued (Day — night in %s)"):format(formatMMSS(secToNight))
					or ("Queued for Mission (%ds)"):format(waited)
				return
			end

			AutoMission._queuedSince = 0
			AutoMission._cancelResetMode = false

			-- 4. Daytime gate: wait cleanly for night (xx:07 UTC) without spamming FamiliarToggle
			local isDay, secToNight = isDaytimeNow()
			if isDay then
				AutoMission.Phase = "WaitNight"
				AutoMission.StatusText = ("Daytime — missions open in %s"):format(formatMMSS(secToNight))
				return
			end

			-- 5. Combat tag gate: server rejects mission queue while InCombat
			if Movement.isInCombat(char) then
				AutoMission.Phase = "WaitCombat"
				AutoMission.StatusText = "Waiting for combat tag to clear..."
				return
			end

			-- 6. Fire FamiliarToggle to open MISSION confirmation popup
			if (now - AutoMission._lastToggleAt) >= 5.5 then
				AutoMission._lastToggleAt = now
				if FamiliarToggle and FamiliarToggle:IsA("RemoteEvent") then
					pcall(function() FamiliarToggle:FireServer() end)
					AutoMission.Phase = "RequestQueue"
					AutoMission.StatusText = "Calling Crow / Mission Queue..."
					return
				end
			end

			AutoMission.Phase = "QueueWait"
			AutoMission.StatusText = "Waiting for Mission prompt..."
			return
		end

		-- ====================================================================
		-- MODE B: ACTIVE MISSION SOLVER (MissionServer or active State.missions)
		-- ====================================================================
		local mTitle, _, timerTag = getMissionMeta(missions)
		AutoMission.ActiveTitle = (mTitle ~= "" and mTitle) or (gamemode ~= "" and gamemode) or "Mission"

		-- Post-completion state: inside MissionServer after State.missions cleared -> pop to surface & await auto-teleport!
		if inMissionServer and (not hasActiveMission) and AutoMission._hadActiveMission then
			if AutoMission._needNoclip then
				Movement.popToSurfaceIfUnderground(char)
			end
			AutoMission._needNoclip = false
			AutoMission.Phase = "Completed"
			AutoMission.StatusText = "Mission complete — waiting return TP..."
			return
		end

		local myPos = hrp.Position

		-- Brief surface checkpoint hold (for Area triggers & watchdog wakes)
		if now < AutoMission._surfaceUntil and AutoMission._surfaceHoldPos then
			AutoMission._needNoclip = false
			hrp.AssemblyLinearVelocity = Vector3.zero
			hrp.AssemblyAngularVelocity = Vector3.zero
			hrp.CFrame = CFrame.new(AutoMission._surfaceHoldPos)
			AutoMission.Phase = "AreaTouch"
			AutoMission.StatusText = ("%s: Triggering area checkpoint..."):format(AutoMission.ActiveTitle)
			return
		end

		-- Throttled world scans (~2 Hz) to eliminate 60Hz QueryDescendants FPS spikes!
		if (now - AutoMission._lastScanAt) >= 0.45 then
			AutoMission._lastScanAt = now
			local mks = collectMissionMarkers(char)
			AutoMission._cachedMarkers = mks
			AutoMission._cachedPropModel, AutoMission._cachedPropPart = findDestructiblePropTarget(gamemode, mks, myPos)
			AutoMission._cachedClickItem, AutoMission._cachedClickCD, AutoMission._cachedClickPart = findClickGatherTarget(gamemode, mks, myPos, now)
			AutoMission._cachedCart, AutoMission._cachedCartPart = findPayloadCart(myPos)
			if not AutoMission._cachedClickItem then
				AutoMission._cachedPrompt, AutoMission._cachedPromptPos = findMissionPromptTarget(gamemode, mks, myPos, now)
			else
				AutoMission._cachedPrompt, AutoMission._cachedPromptPos = nil, nil
			end
		end

		local markers = AutoMission._cachedMarkers
		local propModel, propPart = AutoMission._cachedPropModel, AutoMission._cachedPropPart
		if propModel and (not propModel.Parent or (tonumber(propModel:GetAttribute("PropHealth")) or 0) <= 0) then
			propModel, propPart = nil, nil
			AutoMission._cachedPropModel, AutoMission._cachedPropPart = nil, nil
		end
		local clickItem, clickCD, clickPart = AutoMission._cachedClickItem, AutoMission._cachedClickCD, AutoMission._cachedClickPart
		if clickItem and (not clickItem.Parent or not clickCD or not clickCD.Parent) then
			clickItem, clickCD, clickPart = nil, nil, nil
			AutoMission._cachedClickItem, AutoMission._cachedClickCD, AutoMission._cachedClickPart = nil, nil, nil
		end
		local cartModel, cartPart = AutoMission._cachedCart, AutoMission._cachedCartPart
		if cartModel and not cartModel.Parent then
			cartModel, cartPart = nil, nil
			AutoMission._cachedCart, AutoMission._cachedCartPart = nil, nil
		end
		local promptTarget, promptPos = AutoMission._cachedPrompt, AutoMission._cachedPromptPos
		if promptTarget and (not promptTarget.Parent or not promptTarget.Enabled) then
			promptTarget, promptPos = nil, nil
			AutoMission._cachedPrompt, AutoMission._cachedPromptPos = nil, nil
		end

		-- Fast per-frame live entity checks (O(N) on small Workspace.Live)
		local killTarget, killAliveCount = getMissionKillListTargets(missions, char, myPos)
		local enemyMkTarget = (not killTarget) and findEnemyMarkerTarget(markers, char, myPos) or nil
		local escortVip, escortHrp = findEscortVip(char)
		local escortThreat = escortHrp and findNearestHostileMissionNPC(char, escortHrp.Position, 95) or nil
		local pullingCart = cartModel and cartModel:FindFirstChild("CharacterPulling") and (cartModel.CharacterPulling.Value == char) or false
		local cartThreat = cartPart and findNearestHostileMissionNPC(char, cartPart.Position, 50) or nil
		local hasDlg = DialogueLocalMod and DialogueLocalMod.ActiveDialogue ~= nil and (not DialogueLocalMod.ActiveDialogue.Destroyed) or false
		local fallbackHostile = (COMBAT_GAMEMODES[gamemode] or AutoMission._crowFrozen or AutoMission._eyeFrozen)
			and findNearestHostileMissionNPC(char, myPos, 450) or nil

		-- Build progress signature for anti-stuck watchdog (includes Escort VIP position!)
		local targetHpBucket = 0
		local activeCombatRef = escortThreat or killTarget or enemyMkTarget or cartThreat or fallbackHostile
		if activeCombatRef then
			local th = activeCombatRef:FindFirstChildOfClass("Humanoid")
			targetHpBucket = th and math.floor(th.Health / 10) or 0
		elseif propModel then
			targetHpBucket = math.floor((tonumber(propModel:GetAttribute("PropHealth")) or 0) / 10)
		end
		local vipPosTag = escortHrp and ("%d,%d"):format(math.floor(escortHrp.Position.X / 4), math.floor(escortHrp.Position.Z / 4)) or ""
		local progressSig = ("%s|%d|%d|%s|%d|%s"):format(
			AutoMission.ActiveTitle,
			killAliveCount,
			#markers,
			clickItem and clickItem.Name or (propModel and propModel.Name or ""),
			targetHpBucket,
			vipPosTag
		)
		updateProgressAndWatchdog(progressSig, hrp, hasActiveMission, now)

		-- Late-join recovery for CrowDispatch / DemonEyeRecon when autoload runs after startCrow / startEye
		-- Verified model & camera subject names (CrowMissionClient.luau:168,224; DemonEyeReconClient.luau:512,575)
		local thrownF = Workspace:FindFirstChild("Thrown")
		local curCamSubj = Workspace.CurrentCamera and Workspace.CurrentCamera.CameraSubject
		if thrownF then
			local activeCrow = thrownF:FindFirstChild("CrowMission_ActiveCrow")
			if activeCrow and (not AutoMission._crowActive) and (not AutoMission._crowFrozen) then
				if (not curCamSubj) or curCamSubj.Name == "CrowCamTarget" then
					AutoMission._crowActive = true
					local cp = activeCrow.PrimaryPart or activeCrow:FindFirstChildWhichIsA("BasePart", true)
					if cp then AutoMission._crowPos = cp.Position end
				end
			end
			local activeEye = thrownF:FindFirstChild("DemonEyeRecon_Active")
			if activeEye and (not AutoMission._eyeActive) and (not AutoMission._eyeFrozen) then
				if (not curCamSubj) or curCamSubj.Name == "EyeCamTarget" then
					AutoMission._eyeActive = true
					local ep = activeEye.PrimaryPart or activeEye:FindFirstChildWhichIsA("BasePart", true)
					if ep then AutoMission._eyePos = ep.Position end
				end
			end
		end

		-- Resolve highest-priority action deterministically
		local snap = {
			crowFlying           = AutoMission._crowActive and (not AutoMission._crowFrozen),
			eyeFlying            = AutoMission._eyeActive and (not AutoMission._eyeFrozen),
			hasDialogue          = hasDlg,
			payloadThreat        = (cartThreat ~= nil),
			escortThreat         = (escortThreat ~= nil),
			hasKillListTarget    = (killTarget ~= nil),
			hasEnemyMarkerTarget = (enemyMkTarget ~= nil),
			hasPropTarget        = (propModel ~= nil and propPart ~= nil),
			hasClickTarget       = (clickItem ~= nil and clickCD ~= nil and clickPart ~= nil),
			hasPayloadCart       = (cartModel ~= nil and cartPart ~= nil),
			hasEscortVip         = (escortVip ~= nil and escortHrp ~= nil),
			hasPromptTarget      = (promptTarget ~= nil and promptPos ~= nil),
			hasAreaSurface       = false,
			hasMarker            = (#markers > 0),
			hasFallbackHostile   = (fallbackHostile ~= nil),
		}
		local action = AutoMission.resolveMissionStep(snap)

		if action == "crow_fly" then
			stepRemoteFlight(true, cdt, now, markers)
			return
		elseif action == "eye_fly" then
			stepRemoteFlight(false, cdt, now, markers)
			return
		end

		-- Release flight keys whenever not actively piloting Crow / DemonEye (unless legacy CartDrag needs W)
		local inLegacyCartDrag = (action == "payload_pull") and pullingCart and (char:FindFirstChild("PauseCharacter") ~= nil) and (char:FindFirstChild("NoAutoRotate") ~= nil)
		if not inLegacyCartDrag then
			releaseFlightKeys()
		end

		if action == "dialogue_advance" then
			stepMissionDialogue(now)
			AutoMission.Phase = "Dialogue"
			AutoMission.StatusText = ("%s: Advancing dialogue%s"):format(AutoMission.ActiveTitle, timerTag)
			return
		elseif action == "payload_drop_and_kill" and cartThreat then
			if pullingCart then
				if PayloadCartEvent and (now - AutoMission._lastDropSend) >= 0.5 then
					AutoMission._lastDropSend = now
					pcall(function() PayloadCartEvent:FireServer("drop") end)
				end
				-- Wait 1-2 frames for CharacterPulling + AlignPosition to release cleanly before diving underground
				AutoMission.Phase = "PayloadDrop"
				AutoMission.StatusText = ("%s: Dropping cart for ambush%s"):format(AutoMission.ActiveTitle, timerTag)
				return
			end
			AutoMission._needNoclip = true
			Movement.engageTargetModel(char, hrp, hum, cartThreat, cdt, Cfg.missionAutoAttack)
			AutoMission.Phase = "Combat"
			AutoMission.StatusText = ("%s: Clearing cart ambush%s"):format(AutoMission.ActiveTitle, timerTag)
			return
		elseif action == "escort_kill" and escortThreat then
			local tHrp = escortThreat:FindFirstChild("HumanoidRootPart")
			local tHum = escortThreat:FindFirstChildOfClass("Humanoid")
			local tName = tostring(escortThreat:GetAttribute("NPCName") or escortThreat.Name)
			if tHrp then requestStreamIfFar(tHrp.Position, myPos, now) end
			AutoMission._needNoclip = true
			Movement.engageTargetModel(char, hrp, hum, escortThreat, cdt, Cfg.missionAutoAttack)
			AutoMission.Phase = "EscortCombat"
			AutoMission.StatusText = ("%s: Defending VIP vs %s (%d/%d)%s"):format(
				AutoMission.ActiveTitle, tName,
				tHum and math.floor(tHum.Health) or 0,
				tHum and math.floor(tHum.MaxHealth) or 0,
				timerTag
			)
			return
		elseif (action == "kill_list" and killTarget) or (action == "kill_marker" and enemyMkTarget) or (action == "combat_fallback" and fallbackHostile) then
			local target = (action == "kill_list" and killTarget)
				or (action == "kill_marker" and enemyMkTarget)
				or fallbackHostile
			local tHrp = target:FindFirstChild("HumanoidRootPart")
			local tHum = target:FindFirstChildOfClass("Humanoid")
			local tName = tostring(target:GetAttribute("NPCName") or target.Name)
			if tHrp then requestStreamIfFar(tHrp.Position, myPos, now) end
			AutoMission._needNoclip = true
			Movement.engageTargetModel(char, hrp, hum, target, cdt, Cfg.missionAutoAttack)
			AutoMission.Phase = "Combat"
			AutoMission.StatusText = ("%s: %s (%d/%d)%s"):format(
				AutoMission.ActiveTitle, tName,
				tHum and math.floor(tHum.Health) or 0,
				tHum and math.floor(tHum.MaxHealth) or 0,
				timerTag
			)
			return
		elseif action == "prop_destroy" and propModel and propPart then
			requestStreamIfFar(propPart.Position, myPos, now)
			AutoMission._needNoclip = true
			local arrived, dist = moveToPosition(hrp, propPart.Position, cdt, false, 8.5)
			if arrived then
				hrp.CFrame = Movement.computeAttachCFrame(propPart.CFrame, "Below", 8.5, 0)
				hrp.AssemblyLinearVelocity = Vector3.zero
				Movement.tryAutoM1(char, hum, Cfg.missionAutoAttack)
			end
			local php = math.floor(tonumber(propModel:GetAttribute("PropHealth")) or 0)
			AutoMission.Phase = "DestroyProp"
			AutoMission.StatusText = ("%s: Destroying %s (HP %d, %dst)%s"):format(
				AutoMission.ActiveTitle, tostring(propModel:GetAttribute("PropType") or propModel.Name), php, math.floor(dist), timerTag
			)
			return
		elseif action == "click_gather" and clickItem and clickCD and clickPart then
			requestStreamIfFar(clickPart.Position, myPos, now)
			-- Glide smoothly right above collectible (distance ~3 st, strictly within ClickDetector 15 st radius!)
			local arrived, dist = moveToPosition(hrp, clickPart.Position, cdt, true, 3.0)
			if arrived or dist <= 7.0 then
				tryClickCollectible(char, hrp, hum, clickItem, clickCD, clickPart, now)
			end
			AutoMission.Phase = "Gather"
			AutoMission.StatusText = ("%s: Gathering %s (%dst)%s"):format(
				AutoMission.ActiveTitle, clickItem.Name, math.floor(dist), timerTag
			)
			return
		elseif action == "payload_pull" and cartModel and cartPart then
			if pullingCart then
				AutoMission._needNoclip = false
				if inLegacyCartDrag then
					setFlightKey(Enum.KeyCode.W, true)
				end
				if PayloadCartEvent and (now - AutoMission._lastGreenSend) >= 0.30 then
					AutoMission._lastGreenSend = now
					pcall(function() PayloadCartEvent:FireServer("onGreen", true, true) end)
				end
				AutoMission.Phase = "Payload"
				AutoMission.StatusText = ("%s: Pulling supply cart (Max Speed)%s"):format(AutoMission.ActiveTitle, timerTag)
			else
				local arrived, dist = moveToPosition(hrp, cartPart.Position, cdt, true, 3.2)
				if arrived or dist <= 10.0 then
					local cartPrompt = cartModel:FindFirstChildWhichIsA("ProximityPrompt", true)
					if cartPrompt and cartPrompt.Enabled then
						triggerMissionPrompt(cartPrompt)
					end
				end
				AutoMission.Phase = "Payload"
				AutoMission.StatusText = ("%s: Moving to supply cart (%dst)%s"):format(AutoMission.ActiveTitle, math.floor(dist), timerTag)
			end
			return
		elseif action == "escort_follow" and escortVip and escortHrp then
			-- Street-level navmesh Escort leader + Net-Progress anti-pingpong + 360-deg committed dead-end escape!
			local vPos = escortHrp.Position
			local areaPos = nil
			for _, mk in ipairs(markers) do
				if mk.kind == "Area" then areaPos = mk.pos; break end
			end
			local distToGoal = areaPos and Vector3.new(areaPos.X - vPos.X, 0, areaPos.Z - vPos.Z).Magnitude or 0

			-- Prune expired avoid zones
			for i = #AutoMission._escortAvoidZones, 1, -1 do
				if now >= AutoMission._escortAvoidZones[i].expireAt then
					table.remove(AutoMission._escortAvoidZones, i)
				end
			end

			-- Helper to enter a committed dead-end escape detour (never flip-flops on single frames!)
			local function startCommittedDetour(avoidPos, avoidRadius, escapeDist, maxDur)
				addAvoidZone(avoidPos, avoidRadius, 120.0, now)
				local escDir = pickBestEscapeDirection(vPos, areaPos, char, escortVip, now, AutoMission._escortDetourDir)
				if escDir then
					AutoMission._escortDetourDir    = escDir
					AutoMission._escortDetourOrigin = vPos
					AutoMission._escortDetourTarget = escapeDist
					AutoMission._escortDetourUntil  = now + maxDur
					AutoMission._escortWaypoints    = nil
					AutoMission._escortPathAt       = 0
				end
			end

			-- Track BOTH raw VIP stall (3.5s) AND net progress toward destination (7.5s anti-pingpong!)
			if not AutoMission._escortLastVipPos then
				AutoMission._escortLastVipPos   = vPos
				AutoMission._escortLastVipMove  = now
				AutoMission._escortBestGoalDist = distToGoal
				AutoMission._escortBestGoalAt   = now
			else
				if (vPos - AutoMission._escortLastVipPos).Magnitude >= 3.5 then
					AutoMission._escortLastVipPos  = vPos
					AutoMission._escortLastVipMove = now
				end
				if distToGoal > 0 and distToGoal < (AutoMission._escortBestGoalDist - 10) then
					AutoMission._escortBestGoalDist = distToGoal
					AutoMission._escortBestGoalAt   = now
				end

				local rawStalled = (now - AutoMission._escortLastVipMove) >= 3.5
				local pingPongStalled = (not AutoMission._escortDetourDir) and distToGoal > 25 and (now - AutoMission._escortBestGoalAt) >= 7.5
				if (rawStalled or pingPongStalled) and (myPos - vPos).Magnitude <= 30 then
					startCommittedDetour(vPos, pingPongStalled and 56 or 44, pingPongStalled and 85 or 55, pingPongStalled and 9.0 or 6.0)
					AutoMission._escortLastVipPos   = vPos
					AutoMission._escortLastVipMove  = now
					AutoMission._escortBestGoalDist = distToGoal
					AutoMission._escortBestGoalAt   = now
				end
			end

			-- Exit committed detour only once VIP cleared the full escape distance (or detour timed out)
			if AutoMission._escortDetourDir and AutoMission._escortDetourOrigin then
				local escapedDist = (vPos - AutoMission._escortDetourOrigin).Magnitude
				local targetEsc = AutoMission._escortDetourTarget or 55
				if now >= AutoMission._escortDetourUntil or escapedDist >= targetEsc then
					AutoMission._escortDetourDir    = nil
					AutoMission._escortDetourOrigin = nil
					AutoMission._escortDetourUntil  = 0
					AutoMission._escortWaypoints    = nil
					AutoMission._escortPathAt       = 0
					AutoMission._escortBestGoalDist = distToGoal
					AutoMission._escortBestGoalAt   = now
				end
			end

			local leadPos = vPos
			local inDetour = AutoMission._escortDetourDir ~= nil
			if inDetour then
				local dDir = AutoMission._escortDetourDir
				local fwdClear = measureStreetClearance(vPos, dDir, 18, char, escortVip)
				local walked = AutoMission._escortDetourOrigin and (vPos - AutoMission._escortDetourOrigin).Magnitude or 0
				local goalDir = areaPos and Vector3.new(areaPos.X - vPos.X, 0, areaPos.Z - vPos.Z) or nil
				goalDir = (goalDir and goalDir.Magnitude > 5) and goalDir.Unit or nil

				-- Check perpendicular side-street openings (L-turn exits like Tokyo -968 -> +Z!)
				local canTurn = (fwdClear < 9.5) or (walked >= 8 and (now - AutoMission._escortLastTurnAt) >= 1.8)
				if canTurn then
					local leftDir = Vector3.new(-dDir.Z, 0, dDir.X)
					local rightDir = Vector3.new(dDir.Z, 0, -dDir.X)
					local lClear, lWalk = measureStreetClearance(vPos, leftDir, 28, char, escortVip)
					local rClear, rWalk = measureStreetClearance(vPos, rightDir, 28, char, escortVip)
					local curGoalDot = goalDir and dDir:Dot(goalDir) or 0
					local bestSide, bestSideScore = nil, -1e9
					local function considerSide(sDir, sClear, sWalk)
						if not (sWalk and sClear >= 18) then return end
						if isMovingIntoAvoidZone(vPos, vPos + sDir * 16, now) then return end
						local sDot = goalDir and sDir:Dot(goalDir) or 0
						-- If ahead is still wide open (>=12 st), only turn if side road improves goal alignment!
						if fwdClear >= 12 and sDot <= (curGoalDot + 0.15) then return end
						local sc = sClear + sDot * 22
						if sc > bestSideScore then
							bestSideScore = sc
							bestSide = sDir
						end
					end
					considerSide(leftDir, lClear, lWalk)
					considerSide(rightDir, rClear, rWalk)
					if bestSide then
						AutoMission._escortDetourDir    = bestSide
						AutoMission._escortDetourOrigin = vPos
						AutoMission._escortLastTurnAt   = now
						AutoMission._escortDetourUntil  = math.max(AutoMission._escortDetourUntil, now + 5.5)
						dDir = bestSide
						fwdClear = measureStreetClearance(vPos, dDir, 18, char, escortVip)
					end
				end

				-- Walk ALL the way to the corner (never bounce early 13 studs before an L-turn!)
				if fwdClear >= 5.5 then
					local stepDist = math.min(12, math.max(3.5, fwdClear - 2.2))
					local cand = vPos + dDir * stepDist
					leadPos = Vector3.new(cand.X, vPos.Y, cand.Z)
				else
					-- True dead-end wall reached (<5.5 st ahead): blacklist wall & pick non-reversing escape
					addAvoidZone(vPos + dDir * 8, 36, 90.0, now)
					local fresh = pickBestEscapeDirection(vPos, areaPos, char, escortVip, now, dDir)
					if fresh then
						AutoMission._escortDetourDir    = fresh
						AutoMission._escortDetourOrigin = vPos
						dDir = fresh
					end
					local cand = vPos + dDir * 10
					leadPos = Vector3.new(cand.X, vPos.Y, cand.Z)
				end
			else
				if areaPos and distToGoal > 12 then
					requestEscortPathAsync(vPos, areaPos, char, escortVip, now)
					local flatDir = Vector3.new(areaPos.X - vPos.X, 0, areaPos.Z - vPos.Z).Unit
					requestStreamIfFar(vPos + flatDir * math.min(distToGoal, 180), myPos, now)
				end

				local wps = AutoMission._escortWaypoints
				if areaPos and distToGoal <= 14 then
					-- Walk VIP all the way into the center of the destination zone!
					leadPos = areaPos
				elseif type(wps) == "table" and #wps > 0 then
					while AutoMission._escortWpIdx < #wps and (wps[AutoMission._escortWpIdx] - vPos).Magnitude < 9 do
						AutoMission._escortWpIdx += 1
					end
					local chosen = wps[AutoMission._escortWpIdx]
					for i = AutoMission._escortWpIdx, #wps do
						local dVip = (wps[i] - vPos).Magnitude
						chosen = wps[i]
						if dVip >= 10 then break end
					end
					local toChosen = chosen - vPos
					if toChosen.Magnitude > 14 then
						chosen = vPos + toChosen.Unit * 14
					end
					-- Committed LOS guard: if chosen waypoint is blocked by a solid box/wall, blacklist it & commit to detour!
					if hasClearStreetLOS(vPos, chosen, char, escortVip) and (not isPosInAvoidZones(chosen, now)) then
						leadPos = chosen
					else
						startCommittedDetour(chosen, 48, 65, 7.5)
						if AutoMission._escortDetourDir then
							local fClr = measureStreetClearance(vPos, AutoMission._escortDetourDir, 16, char, escortVip)
							local stepD = math.min(12, math.max(3.5, fClr - 2.2))
							leadPos = Vector3.new(vPos.X + AutoMission._escortDetourDir.X * stepD, vPos.Y, vPos.Z + AutoMission._escortDetourDir.Z * stepD)
						else
							leadPos = chosen
						end
					end
				elseif areaPos and distToGoal > 14 then
					local flatDir = Vector3.new(areaPos.X - vPos.X, 0, areaPos.Z - vPos.Z).Unit
					local cand = Vector3.new(vPos.X + flatDir.X * 10, vPos.Y, vPos.Z + flatDir.Z * 10)
					if hasClearStreetLOS(vPos, cand, char, escortVip) and (not isPosInAvoidZones(cand, now)) then
						leadPos = cand
					else
						startCommittedDetour(cand, 48, 65, 7.5)
						if AutoMission._escortDetourDir then
							local fClr = measureStreetClearance(vPos, AutoMission._escortDetourDir, 16, char, escortVip)
							local stepD = math.min(12, math.max(3.5, fClr - 2.2))
							leadPos = Vector3.new(vPos.X + AutoMission._escortDetourDir.X * stepD, vPos.Y, vPos.Z + AutoMission._escortDetourDir.Z * stepD)
						else
							leadPos = cand
						end
					end
				end
			end

			-- Tether check: never outrun the VIP!
			local meToVip = (myPos - vPos).Magnitude
			local targetStand = Vector3.new(leadPos.X, math.min(leadPos.Y, vPos.Y + 4) + 2.2, leadPos.Z)
			if meToVip > 40 then
				moveToPosition(hrp, vPos, cdt, true, 2.5)
			else
				AutoMission._needNoclip = false
				local diff = targetStand - myPos
				local dStep = diff.Magnitude
				local escortMoveSpd = 34
				if dStep > 2.0 then
					hrp.AssemblyLinearVelocity = Vector3.zero
					hrp.AssemblyAngularVelocity = Vector3.zero
					local nextP = myPos + diff.Unit * math.min(dStep, escortMoveSpd * cdt)
					local flat = Vector3.new(diff.X, 0, diff.Z)
					if flat.Magnitude > 0.05 then
						hrp.CFrame = CFrame.lookAt(nextP, nextP + flat.Unit)
					else
						hrp.CFrame = CFrame.new(nextP)
					end
				else
					hrp.AssemblyLinearVelocity = Vector3.zero
					hrp.AssemblyAngularVelocity = Vector3.zero
				end
			end

			local vHum = escortVip:FindFirstChildOfClass("Humanoid")
			AutoMission.Phase = inDetour and "EscortDetour" or "Escort"
			AutoMission.StatusText = ("%s: %s VIP (HP %d, %dst to goal)%s"):format(
				AutoMission.ActiveTitle,
				inDetour and "Unstucking" or "Escorting",
				vHum and math.floor(vHum.Health) or 0,
				math.floor(distToGoal),
				timerTag
			)
			return
		elseif action == "prompt_interact" and promptTarget and promptPos then
			requestStreamIfFar(promptPos, myPos, now)
			local stayAbove = (promptTarget.RequiresLineOfSight == true) or ((promptTarget.MaxActivationDistance or 10) < 9)
			local arrived, dist = moveToPosition(hrp, promptPos, cdt, stayAbove, stayAbove and 3.0 or 6.5)
			if arrived or dist <= math.max(5.0, (promptTarget.MaxActivationDistance or 10) - 2.0) then
				if triggerMissionPrompt(promptTarget) then
					AutoMission._itemCooldown[promptTarget] = now + 2.5
				end
			end
			AutoMission.Phase = "Interact"
			AutoMission.StatusText = ("%s: Interacting (%s, %dst)%s"):format(
				AutoMission.ActiveTitle,
				tostring(promptTarget.ObjectText ~= "" and promptTarget.ObjectText or "Prompt"),
				math.floor(dist),
				timerTag
			)
			return
		elseif action == "goto_marker" and #markers > 0 then
			local idx = ((AutoMission._markerIdx - 1) % #markers) + 1
			local mk = markers[idx]
			requestStreamIfFar(mk.pos, myPos, now)
			local arrived, dist = moveToPosition(hrp, mk.pos, cdt, false, nil)
			if arrived then
				-- Brief surface touch on Area/Objective arrival so server zone triggers fire reliably!
				local surfY = Movement.resolveGroundSurfaceY(mk.pos.X, mk.pos.Z, mk.pos.Y)
				AutoMission._surfaceHoldPos = Vector3.new(mk.pos.X, (surfY or mk.pos.Y) + 3.5, mk.pos.Z)
				AutoMission._surfaceUntil = now + 1.5
				AutoMission._markerIdx = (idx % #markers) + 1
			end
			AutoMission.Phase = "Navigate"
			AutoMission.StatusText = ("%s: To %s %d/%d (%dst)%s"):format(
				AutoMission.ActiveTitle, mk.kind, idx, #markers, math.floor(dist), timerTag
			)
			return
		else
			-- Waiting for server stage transition or mission completion
			if Cfg.missionUseUnderground then
				AutoMission._needNoclip = true
				Movement.holdUndergroundFloat(hrp, cdt)
			else
				AutoMission._needNoclip = false
			end
			AutoMission.Phase = "WaitingStage"
			AutoMission.StatusText = ("%s: Waiting next objective%s"):format(AutoMission.ActiveTitle, timerTag)
		end
	end

	-- ========================================================================
	-- STARTUP & REMOTE LISTENERS (CrowMissionEvent + DemonEyeReconEvent)
	-- ========================================================================
	function AutoMission.start()
		if AutoMission.Running then return end
		AutoMission.Running = true
		AutoMission._bootAt = os.clock()
		AutoMission._lastProgressAt = os.clock()

		ensureRemoteHooks()
		ClientCtx.regConn(RunService.Heartbeat:Connect(stepMissionHeartbeat))

		ClientCtx.regCleanup(function()
			releaseFlightKeys()
			AutoMission.Running = false
			AutoMission._needNoclip = false
			AutoMission._crowActive = false
			AutoMission._eyeActive = false
		end)
	end

	ClientCtx.AutoMission = AutoMission
end
