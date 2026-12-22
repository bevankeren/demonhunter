-- ============================================================================
-- FLUFFY (DEMON HUNTER), 05D AUTO MISSION
-- Checked against Slayer Village (15240226383), the Forest mission server (14220581641)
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
--   - Stuck: UnstuckNPCEvent watchdog, item rotation, stale queue recycle
-- ============================================================================
do
	local ClientCtx = rawget(_G, "__ClientCtxNS")
	assert(type(ClientCtx) == "table", "[DH_AP] 01_config.lua must load before 05d_auto_mission.lua")

	local Players           = ClientCtx.Services.Players
	local RunService        = ClientCtx.Services.RunService
	local Workspace         = ClientCtx.Services.Workspace
	local ReplicatedStorage = ClientCtx.Services.ReplicatedStorage
	local CollectionService = game:GetService("CollectionService")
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
		_flightDetourDir = nil,
		_flightDetourUntil = 0,
		_flightStallPos  = nil,
		_flightStallAt   = 0,
		_lastFlightJump  = 0,
		_lastFlightPress = 0,
		_lastFlightUnstk = 0,
		_lastSpectateClk = 0,
		-- Payload state
		_lastGreenSend   = 0,
		_lastDropSend    = 0,
		-- Gathering
		_lastClickAt     = 0,
		_clickFirstAt    = setmetatable({}, { __mode = "k" }),
		_itemCooldown    = setmetatable({}, { __mode = "k" }),
		_lastCamClickAt  = 0,
		-- Last world search, see scanMission
		_scan            = { at = 0, markers = {} },
		-- Area surface touch & dialogue state
		_markerIdx       = 1,
		_enemy           = nil,
		_surfaceUntil    = 0,
		_surfaceHoldPos  = nil,
		_lastDialogueAt  = 0,
		_lastStreamReqAt = 0,
		-- Stuck watchdog
		_lastProgressSig = "",
		_lastProgressAt  = os.clock(),
		_lastUnstuckAt   = 0,
		_stuckCheckPos   = nil,
		_stuckCheckAt    = os.clock(),
		_lastMissionId   = nil,
		_hadActiveMission= false,
	}

	-- ========================================================================
	-- PURE HELPERS (covered by tests/live_selftest.lua)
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

	-- Reads a Questions popup, so that "Cancel Queue" and anything that costs Yen is left alone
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

	-- Picks one action per frame, first match wins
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
		if snap.hasMarker then return "goto_marker" end
		if snap.hasFallbackHostile then return "combat_fallback" end
		return "wait_finish"
	end

	-- ========================================================================
	-- READ BY 05c_movement_farm.lua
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
		local title, timerTag = "", ""
		if #missions > 0 and SharedFunctions and SharedFunctions.Converter then
			local ok, tbl = pcall(function() return SharedFunctions.Converter:ToTable(missions[1]) end)
			if ok and type(tbl) == "table" then
				local isDemon = LocalPlayer.Character and LocalPlayer.Character:GetAttribute("Race") == "Demon"
				title = tostring((isDemon and tbl.demonname) or tbl.name or "")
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
		return title, timerTag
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

	-- Collects mission markers (Workspace.missionMarker parts and the slayerOnly/stalkerOnly/marker tags).
	-- Reads the inner part's position: Model:GetPivot() on missionMarker returns a stale origin.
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

		-- 1. Workspace.missionMarker models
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

		-- 2. WorldMarkers tags (WorldMarkers.luau:142-153, 243-245)
		local propsFolder = Workspace:FindFirstChild("Props")
		local playerGui = LocalPlayer:FindFirstChildOfClass("PlayerGui")
		local tags = (myRace == "Demon") and { "stalkerOnly", "marker" } or { "slayerOnly", "marker" }
		for _, tag in ipairs(tags) do
			for _, gui in ipairs(CollectionService:GetTagged(tag)) do
				local inValidRoot = gui:IsDescendantOf(Workspace) or (playerGui and gui:IsDescendantOf(playerGui))
				if gui:IsA("BillboardGui") and inValidRoot and gui.PlayerToHideFrom ~= LocalPlayer then
					local par = gui.Parent
					-- Corpses are moved into Workspace.Props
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

	-- The escort VIP is an NPC with the EscortStalkActive attribute in Workspace.Live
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

	-- Finds a live hostile NPC at an Enemy marker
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

	-- Finds mission props that must be destroyed (totem, pipe, supply cache, weapon), not map
	-- decoration such as buckets and barrels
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

	-- Finds things to click: flowers in Workspace.Thrown, or anything clickable near an objective marker
	local function findClickGatherTarget(gamemode, markers, myPos, now)
		-- These modes have nothing to click, and the wide search is slow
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

		-- Wide search only when a gather mission has nothing in Thrown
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

	-- Finds the supply cart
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

	-- Finds prompts near Objective and Talk markers, not shops or unrelated NPCs
	local function findMissionPromptTarget(gamemode, markers, myPos, now)
		if #markers == 0 then return nil, nil end
		-- Same here: skip the wide search where no prompt can belong to the mission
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
					-- Paid shops and house doors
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
	-- POPUPS, DIALOGUE, CLICKS, PROMPTS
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
						-- Dismiss the cancel popup if it was opened by accident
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
				-- Ignore paid and exit answers while a mission answer exists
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
		-- Some of the game's prompts only react to a held input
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

	local function tryClickCollectible(char, hum, item, cd, part, now)
		-- The game only allows clicks with no tool equipped (Cursors.luau)
		if char:FindFirstChildOfClass("Tool") then
			pcall(function() hum:UnequipTools() end)
		end

		local firstAt = AutoMission._clickFirstAt[item]
		if not firstAt then
			firstAt = now
			AutoMission._clickFirstAt[item] = now
		end

		-- An item that does not go away is skipped for a while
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

		-- After 2.2 s, click it with the mouse in the middle of the screen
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
	-- MISSION MOVEMENT
	-- ========================================================================
	local function requestStreamIfFar(destPos, curPos, now)
		if (destPos - curPos).Magnitude > 140 and (now - AutoMission._lastStreamReqAt) >= 1.5 then
			AutoMission._lastStreamReqAt = now
			task.spawn(function()
				pcall(function() LocalPlayer:RequestStreamAroundAsync(destPos, 1.0) end)
			end)
		end
	end

	local function requestStreamAhead(from, dir, distance, now)
		if now - AutoMission._lastStreamReqAt < 1.5 then return end
		AutoMission._lastStreamReqAt = now
		local point = from + dir * math.min(distance, 200)
		task.spawn(function()
			pcall(function() LocalPlayer:RequestStreamAroundAsync(point, 1) end)
		end)
	end

	local function moveToPosition(hrp, destPos, cdt, stayAboveGround, arriveYOffset)
		local Nav = ClientCtx.Nav
		if (not stayAboveGround) and Cfg.missionUseUnderground then
			AutoMission._needNoclip = true
			return Movement.stepUndergroundGlide(hrp, destPos, cdt, arriveYOffset)
		end

		-- Velocity stays zero for LaunchGuard
		AutoMission._needNoclip = true
		local goal = destPos + Vector3.new(0, arriveYOffset or 3.2, 0)
		local diff = goal - hrp.Position
		local dist = diff.Magnitude
		if Nav.isPaused() then return false, dist end
		local step = Nav.stepBudget(hrp, cdt, Cfg.farmTravelSpeed)
		hrp.AssemblyLinearVelocity = Vector3.zero
		hrp.AssemblyAngularVelocity = Vector3.zero
		if dist <= step or dist <= 3.0 then
			hrp.CFrame = CFrame.new(goal)
			Nav.noteCommand(hrp)
			return true, dist
		end
		local nextPos = hrp.Position + diff.Unit * step
		if goal.Y < hrp.Position.Y - 5 then -- really going under, not just down a slope
			nextPos = Vector3.new(nextPos.X, Movement.sinkY(hrp.Position, nextPos.Y), nextPos.Z)
		end
		local flat = Vector3.new(diff.X, 0, diff.Z)
		if flat.Magnitude > 0.05 then
			hrp.CFrame = CFrame.lookAt(nextPos, nextPos + flat.Unit)
		else
			hrp.CFrame = CFrame.new(nextPos)
		end
		Nav.noteCommand(hrp)
		return false, dist
	end

	-- ========================================================================
	-- CROW DISPATCH AND DEMON EYE FLIGHT
	-- (CrowMissionClient.luau, DemonEyeReconClient.luau)
	-- Normally steers the game's own controller with the camera and W / Space, so the server gets one
	-- position stream. Sends positions itself only without VirtualInputManager.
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

	-- Ways around an obstacle as { turn, climb } in degrees: over it first, then past it, then back out.
	local FLIGHT_LOOKAHEAD = 45
	local FLIGHT_DETOURS = {
		{ 0, 0 }, { 0, 35 }, { 0, 65 }, { 35, 20 }, { -35, 20 }, { 70, 20 }, { -70, 20 },
		{ 60, 65 }, { -60, 65 }, { 110, 35 }, { -110, 35 }, { 150, 35 }, { -150, 35 }, { 180, 65 },
	}

	-- The wanted direction when it is open, otherwise the first way around, held long enough to get past the wall.
	local function openFlightDirection(from, wanted, distance, ignore, now)
		if now < AutoMission._flightDetourUntil then return AutoMission._flightDetourDir end
		local params = RaycastParams.new()
		params.FilterType = Enum.RaycastFilterType.Exclude
		params.RespectCanCollide = true
		params.FilterDescendantsInstances = ignore
		local reach = math.min(FLIGHT_LOOKAHEAD, distance)
		for i, detour in ipairs(FLIGHT_DETOURS) do
			local turned = CFrame.Angles(0, math.rad(detour[1]), 0):VectorToWorldSpace(wanted)
			local dir = (turned + Vector3.yAxis * math.tan(math.rad(detour[2]))).Unit
			if not Workspace:Spherecast(from, 2, dir * reach, params) then
				if i > 1 then
					AutoMission._flightDetourDir = dir
					AutoMission._flightDetourUntil = now + 0.8
				end
				return dir
			end
		end
		return Vector3.yAxis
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
		-- Model names: CrowMissionClient.luau:168, DemonEyeReconClient.luau:512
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

		-- Steer the game's own controller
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
					-- Cruise above buildings and trees
					local cruiseY = math.max(maxSurf + 42, dest.Y + 32)
					lookTarget = Vector3.new(dest.X, cruiseY, dest.Z)
					setFlightKey(Enum.KeyCode.Space, curPos.Y < (maxSurf + 18))
				else
					-- Dive into the arrival cylinder; the game reports arrival within 30 studs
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
				if isCrow then
					u = openFlightDirection(curPos, u, camDir.Magnitude, { activeModel, camTarget, LocalPlayer.Character, Workspace:FindFirstChild("Live") }, now)
				end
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
				-- Losing window focus releases W without telling us, so press it again
				if stalledFor >= 1 and now - AutoMission._lastFlightPress >= 1 then
					AutoMission._lastFlightPress = now
					releaseFlightKeys()
				end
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

			-- The game takes missing ground for a fall and puts the crow back, so load the stretch ahead
			requestStreamAhead(curPos, hDir, horizDist, now)
			AutoMission.Phase = isCrow and "CrowFly" or "EyeFly"
			AutoMission.StatusText = ("%s: Flying (%dst)"):format(isCrow and "Crow Dispatch" or "Demon Eye", math.floor(horizDist))
			return true
		end

		-- No VirtualInputManager: send positions ourselves
		-- Crow cruises at 40 in level flight and only passes it while diving (CrowMissionClient.luau:811-835);
		-- the eye animates against 45 (DemonEyeReconClient.luau:822). Stay at what the real client sends.
		local flySpeed = isCrow and 40 or 42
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

		requestStreamAhead(nextPos, Vector3.new(dx, 0, dz) / math.max(horizDist, 0.01), horizDist, now)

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
		AutoMission.StatusText = ("%s: Flying (%dst)"):format(isCrow and "Crow Dispatch" or "Demon Eye", math.floor(horizDist))
		return true
	end

	-- ========================================================================
	-- STUCK WATCHDOG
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
			-- Come up for a moment in case a zone needs someone standing in it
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
				-- Command name: DemonEyeReconClient.luau:1018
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
	-- HEARTBEAT
	-- ========================================================================
	local GREEN_INTERVAL = 0.30
	local STALE_QUEUE_SECONDS = 105
	local PROP_DEPTH = 8.5

	local function setStatus(phase, text, ...)
		AutoMission.Phase = phase
		AutoMission.StatusText = select("#", ...) > 0 and text:format(...) or text
	end

	-- The same for a running mission: title in front, timer behind.
	local function setMissionStatus(frame, phase, text, ...)
		local body = select("#", ...) > 0 and text:format(...) or text
		setStatus(phase, "%s: %s%s", AutoMission.ActiveTitle, body, frame.timerTag)
	end

	-- Shared with 05e_mission_escort.lua
	AutoMission.moveToPosition = moveToPosition
	AutoMission.requestStreamIfFar = requestStreamIfFar
	AutoMission.setMissionStatus = setMissionStatus

	local function standDown(phase, text)
		releaseFlightKeys()
		AutoMission._needNoclip = false
		setStatus(phase, text)
	end

	-- Leaves the spectator screen after a co-op death.
	local function exitSpectate(now)
		local gui = LocalPlayer:FindFirstChildOfClass("PlayerGui")
		local spectate = gui and gui:FindFirstChild("Spectate")
		if not (spectate and spectate:IsA("ScreenGui") and spectate.Enabled) then return false end
		local main = spectate:FindFirstChild("Main")
		local sendBack = main and main:FindFirstChild("SendBack")
		if not (sendBack and sendBack:IsA("GuiButton") and sendBack.Visible) then return false end
		if now - AutoMission._lastSpectateClk < 1.5 then return false end
		AutoMission._lastSpectateClk = now
		fireGuiButton(sendBack)
		return true
	end

	-- Returns the character parts once it is safe to act, or nil with the reason already shown.
	local function readyCharacter(now, world)
		if NON_PLAY_WORLDS[world] or Workspace:GetAttribute("MissionGamemode") == "Tutorial" then
			standDown("Lobby", "Idle (" .. world .. ")")
			return nil
		end
		if LocalPlayer:GetAttribute("Teleporting") == true then
			AutoMission._crowActive = false
			AutoMission._eyeActive = false
			standDown("Teleporting", "Teleporting...")
			return nil
		end
		if exitSpectate(now) then
			standDown("SpectateExit", "Exiting mission spectate...")
			return nil
		end
		local loading, loadingScreen = isLoadingBlocking()
		if loading then
			tryAutoSkipLoading(loadingScreen)
			standDown("Loading", "Waiting for load...")
			return nil
		end

		local char, hrp, hum = Adapter.getLocalCharacter()
		if not char or not hrp or not hum or hum.Health <= 0 then
			standDown("Respawn", "Waiting for character...")
			return nil
		end
		if char ~= AutoMission._lastChar then
			AutoMission._lastChar = char
			AutoMission._spawnedAt = now
			AutoMission._lastProgressAt = now
			AutoMission._stuckCheckPos = hrp.Position
			AutoMission._stuckCheckAt = now
		end
		-- The server needs a moment to set up a new character.
		if LocalPlayer:GetAttribute("HasSpawned") == false or now - AutoMission._spawnedAt < 1.8 then
			AutoMission._needNoclip = false
			setStatus("Settle", "Spawning & settling...")
			return nil
		end
		return char, hrp, hum
	end

	local function resetForMission(missionId, now)
		AutoMission._lastMissionId = missionId
		AutoMission._hadActiveMission = true
		AutoMission._lastProgressAt = now
		AutoMission._markerIdx = 1
		AutoMission._enemy = nil
		ClientCtx.MissionEscort.reset(now)
		table.clear(AutoMission._itemCooldown)
		table.clear(AutoMission._clickFirstAt)
		AutoMission.Stats.missionsSeen += 1
	end

	local function toggleFamiliar(now)
		AutoMission._lastToggleAt = now
		if not (FamiliarToggle and FamiliarToggle:IsA("RemoteEvent")) then return false end
		pcall(function() FamiliarToggle:FireServer() end)
		return true
	end

	-- Overworld: queue for a mission at night and wait for the teleport.
	local function stepQueue(char, hrp, dt, now, world)
		releaseFlightKeys()
		AutoMission._crowActive = false
		AutoMission._eyeActive = false
		AutoMission._hadActiveMission = false
		AutoMission.ActiveTitle = ""

		if stepMissionQuestionPopup(now) then
			AutoMission.Phase = "ConfirmQueue"
			return
		end

		-- A combat tag blocks the queue, so wait where mobs cannot reach us.
		if Cfg.missionHideWhileWait and not SAFE_HUB_WORLDS[world] then
			AutoMission._needNoclip = true
			Movement.holdUndergroundFloat(hrp, dt)
		else
			if AutoMission._needNoclip then Movement.popToSurfaceIfUnderground(char) end
			AutoMission._needNoclip = false
		end

		if not Cfg.missionAutoQueue then
			setStatus("Idle", "Idle (Auto Queue OFF)")
			return
		end

		local isDay, untilNight = isDaytimeNow()
		if char:GetAttribute("FamiliarOn") == true or LocalPlayer:GetAttribute("StartingQueue") == true then
			if AutoMission._queuedSince <= 0 then AutoMission._queuedSince = now end
			local waited = math.floor(now - AutoMission._queuedSince)
			if not isDay and waited >= STALE_QUEUE_SECONDS and now - AutoMission._lastToggleAt >= 12 then
				AutoMission._cancelResetMode = true
				toggleFamiliar(now)
				setStatus("RecycleQueue", "No mission after %ds, queueing again...", STALE_QUEUE_SECONDS)
			elseif isDay then
				setStatus("Queued", "Queued (Day, night in %s)", formatMMSS(untilNight))
			else
				setStatus("Queued", "Queued for Mission (%ds)", waited)
			end
			return
		end

		AutoMission._queuedSince = 0
		AutoMission._cancelResetMode = false
		if isDay then
			setStatus("WaitNight", "Daytime, missions open in %s", formatMMSS(untilNight))
		elseif Movement.isInCombat(char) then
			setStatus("WaitCombat", "Waiting for combat tag to clear...")
		elseif now - AutoMission._lastToggleAt >= 5.5 and toggleFamiliar(now) then
			setStatus("RequestQueue", "Calling the crow...")
		else
			setStatus("QueueWait", "Waiting for Mission prompt...")
		end
	end

	-- World searches are slow, so they run about twice a second; the rest of the frame reads the last result.
	local function scanMission(gamemode, char, pos, now)
		local scan = AutoMission._scan
		if now - scan.at >= 0.45 then
			local markers = collectMissionMarkers(char)
			scan = { at = now, markers = markers }
			scan.prop, scan.propPart = findDestructiblePropTarget(gamemode, markers, pos)
			scan.item, scan.itemDetector, scan.itemPart = findClickGatherTarget(gamemode, markers, pos, now)
			scan.cart, scan.cartPart = findPayloadCart(pos)
			if not scan.item then
				scan.prompt, scan.promptPos = findMissionPromptTarget(gamemode, markers, pos, now)
			end
			AutoMission._scan = scan
		end
		if scan.prop and (not scan.prop.Parent or (tonumber(scan.prop:GetAttribute("PropHealth")) or 0) <= 0) then
			scan.prop, scan.propPart = nil, nil
		end
		if scan.item and not (scan.item.Parent and scan.itemDetector and scan.itemDetector.Parent) then
			scan.item, scan.itemDetector, scan.itemPart = nil, nil, nil
		end
		if scan.cart and not scan.cart.Parent then
			scan.cart, scan.cartPart = nil, nil
		end
		if scan.prompt and not (scan.prompt.Parent and scan.prompt.Enabled) then
			scan.prompt, scan.promptPos = nil, nil
		end
		return scan
	end

	-- Enemies chase us away from the marker or villager they were found by, so finish the one we are fighting.
	local function currentEnemy(char, pos)
		local enemy = AutoMission._enemy
		if enemy and Movement.isValidFarmTarget(enemy, char, char:GetAttribute("Race"), "HostileNPC")
			and (enemy.HumanoidRootPart.Position - pos).Magnitude < 150 then
			return enemy
		end
		AutoMission._enemy = nil
		return nil
	end

	-- Whoever is fighting us, even when it does not look like an enemy. Our tags carry the names of the models.
	local function taggedAttacker(pos)
		local live, tags = Workspace:FindFirstChild("Live"), LocalPlayer:FindFirstChild("CombatTags")
		if not live or not tags then return nil end
		local best, bestDist = nil, 60
		for _, tag in ipairs(tags:GetChildren()) do
			local model = live:FindFirstChild(tag.Name)
			local root = model and model:FindFirstChild("HumanoidRootPart")
			local hum = model and model:FindFirstChildOfClass("Humanoid")
			if root and hum and hum.Health > 0 and not Players:GetPlayerFromCharacter(model)
				and model:GetAttribute("EscortStalkActive") == nil and model:GetAttribute("Civ") ~= true then
				local distance = (root.Position - pos).Magnitude
				if distance < bestDist then best, bestDist = model, distance end
			end
		end
		return best
	end

	-- Everything one mission frame needs, gathered once.
	local function buildFrame(char, hrp, hum, dt, now, missions, gamemode, timerTag)
		local pos = hrp.Position
		local scan = scanMission(gamemode, char, pos, now)
		local frame = {
			char = char, hrp = hrp, hum = hum, pos = pos, dt = dt, now = now,
			timerTag = timerTag, markers = scan.markers, scan = scan,
		}
		frame.killTarget, frame.killsLeft = getMissionKillListTargets(missions, char, pos)
		local enemy = currentEnemy(char, pos) or taggedAttacker(pos)
		frame.markerTarget = not frame.killTarget and (enemy or findEnemyMarkerTarget(scan.markers, char, pos)) or nil
		frame.vip, frame.vipRoot = findEscortVip(char)
		frame.vipThreat = frame.vipRoot and (enemy or findNearestHostileMissionNPC(char, frame.vipRoot.Position, 95)) or nil
		frame.cartThreat = scan.cartPart and findNearestHostileMissionNPC(char, scan.cartPart.Position, 50) or nil
		local pulling = scan.cart and scan.cart:FindFirstChild("CharacterPulling")
		frame.pullingCart = pulling ~= nil and pulling.Value == char
		if COMBAT_GAMEMODES[gamemode] or AutoMission._crowFrozen or AutoMission._eyeFrozen then
			frame.nearestHostile = findNearestHostileMissionNPC(char, pos, 450)
		end
		return frame
	end

	-- Changes whenever the mission moves forward; the watchdog acts when it stays the same.
	local function progressSignature(frame)
		local scan = frame.scan
		local health = 0
		local enemy = frame.vipThreat or frame.killTarget or frame.markerTarget or frame.cartThreat or frame.nearestHostile
		if enemy then
			local enemyHum = enemy:FindFirstChildOfClass("Humanoid")
			health = enemyHum and enemyHum.Health or 0
		elseif scan.prop then
			health = tonumber(scan.prop:GetAttribute("PropHealth")) or 0
		end
		-- Whatever travels: the villager, the crow or the eye, otherwise the item we are picking
		local moving = frame.vipRoot and frame.vipRoot.Position
			or AutoMission._crowActive and AutoMission._crowPos
			or AutoMission._eyeActive and AutoMission._eyePos
			or scan.itemPart and scan.itemPart.Position
		return ("%s|%d|%d|%s|%d|%s"):format(
			AutoMission.ActiveTitle, frame.killsLeft, #frame.markers,
			scan.item and scan.item.Name or (scan.prop and scan.prop.Name or ""),
			math.floor(health / 10),
			moving and ("%d,%d"):format(math.floor(moving.X / 4), math.floor(moving.Z / 4)) or ""
		)
	end

	-- When the script starts mid-flight the start event is long gone; the flying model and the camera tell us instead.
	local function adoptRunningFlight()
		local thrown = Workspace:FindFirstChild("Thrown")
		if not thrown then return end
		local camera = Workspace.CurrentCamera
		local subject = camera and camera.CameraSubject
		for _, flight in ipairs({
			{ model = "CrowMission_ActiveCrow", subject = "CrowCamTarget", active = "_crowActive", frozen = "_crowFrozen", pos = "_crowPos" },
			{ model = "DemonEyeRecon_Active", subject = "EyeCamTarget", active = "_eyeActive", frozen = "_eyeFrozen", pos = "_eyePos" },
		}) do
			local model = thrown:FindFirstChild(flight.model)
			if model and not AutoMission[flight.active] and not AutoMission[flight.frozen]
				and (not subject or subject.Name == flight.subject) then
				AutoMission[flight.active] = true
				local part = model.PrimaryPart or model:FindFirstChildWhichIsA("BasePart", true)
				if part then AutoMission[flight.pos] = part.Position end
			end
		end
	end

	local function fight(frame, target, phase, prefix)
		local root = target:FindFirstChild("HumanoidRootPart")
		local hum = target:FindFirstChildOfClass("Humanoid")
		if root then requestStreamIfFar(root.Position, frame.pos, frame.now) end
		AutoMission._needNoclip = true
		AutoMission._enemy = target
		Movement.engageTargetModel(frame.char, frame.hrp, frame.hum, target, frame.dt, Cfg.missionAutoAttack)
		setMissionStatus(frame, phase, "%s%s (%d/%d)", prefix,
			tostring(target:GetAttribute("NPCName") or target.Name),
			hum and math.floor(hum.Health) or 0, hum and math.floor(hum.MaxHealth) or 0)
	end

	-- ------------------------------------------------------------------------
	-- One handler per result of AutoMission.resolveMissionStep
	-- ------------------------------------------------------------------------
	local STEPS = {}

	function STEPS.crow_fly(frame)
		stepRemoteFlight(true, frame.dt, frame.now, frame.markers)
	end

	function STEPS.eye_fly(frame)
		stepRemoteFlight(false, frame.dt, frame.now, frame.markers)
	end

	function STEPS.dialogue_advance(frame)
		stepMissionDialogue(frame.now)
		setMissionStatus(frame, "Dialogue", "Advancing dialogue")
	end

	function STEPS.payload_drop_and_kill(frame)
		if not frame.pullingCart then
			fight(frame, frame.cartThreat, "Combat", "Cart ambush, ")
			return
		end
		-- The cart holds the character until the server lets go.
		if PayloadCartEvent and frame.now - AutoMission._lastDropSend >= 0.5 then
			AutoMission._lastDropSend = frame.now
			pcall(function() PayloadCartEvent:FireServer("drop") end)
		end
		setMissionStatus(frame, "PayloadDrop", "Dropping cart for ambush")
	end

	function STEPS.escort_kill(frame)
		fight(frame, frame.vipThreat, "EscortCombat", "Defending VIP vs ")
	end

	function STEPS.kill_list(frame)
		fight(frame, frame.killTarget, "Combat", "")
	end

	function STEPS.kill_marker(frame)
		fight(frame, frame.markerTarget, "Combat", "")
	end

	function STEPS.combat_fallback(frame)
		fight(frame, frame.nearestHostile, "Combat", "")
	end

	function STEPS.prop_destroy(frame)
		local hrp, prop, part = frame.hrp, frame.scan.prop, frame.scan.propPart
		requestStreamIfFar(part.Position, frame.pos, frame.now)
		AutoMission._needNoclip = true
		-- The underground glide reads this as a depth below the prop, the surface glide as a Y offset: both must
		-- end at the same "Below" point, or the attach snaps 17 studs every time the surface glide arrives.
		local offset = Cfg.missionUseUnderground and PROP_DEPTH or -PROP_DEPTH
		local arrived, distance = moveToPosition(hrp, part.Position, frame.dt, false, offset)
		if arrived then
			local attach = Movement.computeAttachCFrame(part.CFrame, "Below", PROP_DEPTH, 0)
			if (attach.Position - hrp.Position).Magnitude <= 3.5 then
				hrp.CFrame = attach
				hrp.AssemblyLinearVelocity = Vector3.zero
				ClientCtx.Nav.noteCommand(hrp)
			end
			Movement.tryAutoM1(frame.char, frame.hum, Cfg.missionAutoAttack)
		end
		setMissionStatus(frame, "DestroyProp", "Destroying %s (HP %d, %dst)",
			tostring(prop:GetAttribute("PropType") or prop.Name),
			math.floor(tonumber(prop:GetAttribute("PropHealth")) or 0), math.floor(distance))
	end

	function STEPS.click_gather(frame)
		local scan = frame.scan
		requestStreamIfFar(scan.itemPart.Position, frame.pos, frame.now)
		local arrived, distance = moveToPosition(frame.hrp, scan.itemPart.Position, frame.dt, true, 3)
		if arrived or distance <= 7 then
			tryClickCollectible(frame.char, frame.hum, scan.item, scan.itemDetector, scan.itemPart, frame.now)
		end
		setMissionStatus(frame, "Gather", "Gathering %s (%dst)", scan.item.Name, math.floor(distance))
	end

	function STEPS.payload_pull(frame)
		local scan = frame.scan
		if frame.pullingCart then
			AutoMission._needNoclip = false
			if frame.dragsCart then setFlightKey(Enum.KeyCode.W, true) end
			if PayloadCartEvent and frame.now - AutoMission._lastGreenSend >= GREEN_INTERVAL then
				AutoMission._lastGreenSend = frame.now
				pcall(function() PayloadCartEvent:FireServer("onGreen", true, true) end)
			end
			setMissionStatus(frame, "Payload", "Pulling supply cart")
			return
		end
		local arrived, distance = moveToPosition(frame.hrp, scan.cartPart.Position, frame.dt, true, 3.2)
		if arrived or distance <= 10 then
			local prompt = scan.cart:FindFirstChildWhichIsA("ProximityPrompt", true)
			if prompt and prompt.Enabled then triggerMissionPrompt(prompt) end
		end
		setMissionStatus(frame, "Payload", "Moving to supply cart (%dst)", math.floor(distance))
	end

	function STEPS.escort_follow(frame)
		ClientCtx.MissionEscort.step(frame)
	end

	function STEPS.prompt_interact(frame)
		local prompt, position = frame.scan.prompt, frame.scan.promptPos
		requestStreamIfFar(position, frame.pos, frame.now)
		local range = prompt.MaxActivationDistance
		local surface = prompt.RequiresLineOfSight or range < 9
		local arrived, distance = moveToPosition(frame.hrp, position, frame.dt, surface, surface and 3 or 6.5)
		if (arrived or distance <= math.max(5, range - 2)) and triggerMissionPrompt(prompt) then
			AutoMission._itemCooldown[prompt] = frame.now + 2.5
		end
		setMissionStatus(frame, "Interact", "Interacting (%s, %dst)",
			prompt.ObjectText ~= "" and prompt.ObjectText or "Prompt", math.floor(distance))
	end

	function STEPS.goto_marker(frame)
		local markers = frame.markers
		local index = (AutoMission._markerIdx - 1) % #markers + 1
		local marker = markers[index]
		requestStreamIfFar(marker.pos, frame.pos, frame.now)
		local arrived, distance = moveToPosition(frame.hrp, marker.pos, frame.dt, false, nil)
		if arrived then
			-- Zones only count someone standing in them, so come up for a moment, but not onto a treetop.
			local surfaceY = Movement.resolveGroundSurfaceY(marker.pos.X, marker.pos.Z, marker.pos.Y) or marker.pos.Y
			surfaceY = math.min(surfaceY, marker.pos.Y + 3)
			AutoMission._surfaceHoldPos = Vector3.new(marker.pos.X, surfaceY + 3.5, marker.pos.Z)
			AutoMission._surfaceUntil = frame.now + 1.5
			AutoMission._markerIdx = index % #markers + 1
		end
		setMissionStatus(frame, "Navigate", "To %s %d/%d (%dst)", marker.kind, index, #markers, math.floor(distance))
	end

	function STEPS.wait_finish(frame)
		AutoMission._needNoclip = Cfg.missionUseUnderground
		if Cfg.missionUseUnderground then Movement.holdUndergroundFloat(frame.hrp, frame.dt) end
		setMissionStatus(frame, "WaitingStage", "Waiting next objective")
	end

	local function chooseStep(frame)
		local scan = frame.scan
		local dialogue = DialogueLocalMod and DialogueLocalMod.ActiveDialogue
		return AutoMission.resolveMissionStep({
			crowFlying           = AutoMission._crowActive and not AutoMission._crowFrozen,
			eyeFlying            = AutoMission._eyeActive and not AutoMission._eyeFrozen,
			hasDialogue          = dialogue ~= nil and not dialogue.Destroyed,
			payloadThreat        = frame.cartThreat ~= nil,
			escortThreat         = frame.vipThreat ~= nil,
			hasKillListTarget    = frame.killTarget ~= nil,
			hasEnemyMarkerTarget = frame.markerTarget ~= nil,
			hasPropTarget        = scan.propPart ~= nil,
			hasClickTarget       = scan.itemPart ~= nil,
			hasPayloadCart       = scan.cartPart ~= nil,
			hasEscortVip         = frame.vipRoot ~= nil,
			hasPromptTarget      = scan.promptPos ~= nil,
			hasMarker            = #frame.markers > 0,
			hasFallbackHostile   = frame.nearestHostile ~= nil,
		})
	end

	local function stepMission(char, hrp, hum, dt, now, missions, gamemode, timerTag)
		if now < AutoMission._surfaceUntil and AutoMission._surfaceHoldPos then
			AutoMission._needNoclip = false
			hrp.AssemblyLinearVelocity = Vector3.zero
			hrp.AssemblyAngularVelocity = Vector3.zero
			hrp.CFrame = CFrame.new(AutoMission._surfaceHoldPos)
			ClientCtx.Nav.noteCommand(hrp)
			setStatus("AreaTouch", "%s: Standing in the area", AutoMission.ActiveTitle)
			return
		end

		local frame = buildFrame(char, hrp, hum, dt, now, missions, gamemode, timerTag)
		updateProgressAndWatchdog(progressSignature(frame), hrp, #missions > 0, now)
		adoptRunningFlight()

		local step = chooseStep(frame)
		-- An older cart has no remote for its speed and is dragged with W.
		frame.dragsCart = step == "payload_pull" and frame.pullingCart
			and char:FindFirstChild("PauseCharacter") ~= nil and char:FindFirstChild("NoAutoRotate") ~= nil
		if step ~= "crow_fly" and step ~= "eye_fly" and not frame.dragsCart then releaseFlightKeys() end
		STEPS[step](frame)
	end

	local function stepMissionHeartbeat(dt)
		if not ClientCtx.isAlive() then return end
		if not FamiliarToggle or not _crowHooked or not DayNightWheel then ensureRemoteHooks() end
		if not Cfg.autoMissionEnabled then
			standDown("Off", "Off")
			return
		end

		local now = os.clock()
		dt = math.clamp(dt or 0.016, 0.002, 0.08)
		local world = Movement.getCurrentWorld()
		local char, hrp, hum = readyCharacter(now, world)
		if not char then return end

		local missions = getActiveMissionInstances()
		local gamemode = tostring(Workspace:GetAttribute("MissionGamemode") or "")
		AutoMission.ActiveGamemode = gamemode
		if #missions > 0 then
			if missions[1].Name ~= AutoMission._lastMissionId then resetForMission(missions[1].Name, now) end
		elseif not isInMissionServer() then
			stepQueue(char, hrp, dt, now, world)
			return
		end

		local title, timerTag = getMissionMeta(missions)
		AutoMission.ActiveTitle = (title ~= "" and title) or (gamemode ~= "" and gamemode) or "Mission"
		if #missions == 0 and AutoMission._hadActiveMission then
			if AutoMission._needNoclip then Movement.popToSurfaceIfUnderground(char) end
			AutoMission._needNoclip = false
			setStatus("Completed", "Mission complete, waiting for the return teleport...")
			return
		end
		stepMission(char, hrp, hum, dt, now, missions, gamemode, timerTag)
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
