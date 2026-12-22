-- ============================================================================
-- FLUFFY (DEMON HUNTER) — 05C MOVEMENT (FLY / HIGH SPEED) & PRIORITY AUTO-FARM
-- LaunchGuard-safe (strictly below 600 velocity cap; zero angular velocity).
-- Supports:
--   - 3D Fly + CFrame High Speed (coexists with UpdateSpeeds.luau)
--   - Single-Toggle Auto-Farm with 4-Slot Priority Queue:
--       Selected Boss (multi-select, real BossCD check, Raid Ring Join + Force Start,
--                      Boss NPC Talk/Start Raid + Force Start, arena boss lock)
--       Selected Mob  (multi-select, zone streaming tween when unstreamed)
--       Nearest       (nearest valid combat NPC)
--       Roam Farm     (dynamic world patrol waypoints -> auto-engage on stream-in)
--   - Safe underground surface pop-up on disabling Below/Fly
-- ============================================================================
do
	local ClientCtx = rawget(_G, "__ClientCtxNS")
	assert(type(ClientCtx) == "table", "[DH_AP] 01_config.lua must load before 05c_movement_farm.lua")

	local Players           = ClientCtx.Services.Players
	local RunService        = ClientCtx.Services.RunService
	local Workspace         = ClientCtx.Services.Workspace
	local ReplicatedStorage = ClientCtx.Services.ReplicatedStorage
	local UserInputService  = ClientCtx.Services.UserInputService
	local CollectionService = game:GetService("CollectionService")
	local LocalPlayer       = ClientCtx.Services.LocalPlayer
	local Cfg               = ClientCtx.Cfg
	local Adapter           = ClientCtx.Adapter
	local Nav               = ClientCtx.Nav

	local EVENTS        = ReplicatedStorage:FindFirstChild("EVENTS")
	local ServerInput   = EVENTS and EVENTS:FindFirstChild("ServerInput")
	local TriggerMouse1 = EVENTS and EVENTS:FindFirstChild("TriggerMouse1")
	local DialogueEvent = EVENTS and EVENTS:FindFirstChild("Dialogue")
	local BossHPEvent   = EVENTS and EVENTS:FindFirstChild("bossHP")

	local SharedFunctions = nil
	pcall(function()
		local mod = ReplicatedStorage:FindFirstChild("SharedFunctions")
		if mod then SharedFunctions = require(mod) end
	end)

	local WorldInfo = nil
	pcall(function()
		local info = ReplicatedStorage:FindFirstChild("Info")
		local w = info and info:FindFirstChild("World")
		if w then WorldInfo = require(w) end
	end)

	local DialogueLocalMod = nil
	pcall(function()
		local assets = ReplicatedStorage:FindFirstChild("Assets")
		local misc = assets and assets:FindFirstChild("Misc")
		local lem = misc and misc:FindFirstChild("LocalEffectModules")
		local d = lem and lem:FindFirstChild("Dialogue")
		if d then DialogueLocalMod = require(d) end
	end)

	-- ========================================================================
	-- VERIFIED BOSS & MOB CATALOGS (sourced from Info/Guides.luau + Bosses.luau + live Forest PV1055)
	-- ========================================================================
	local WORLD_FALLBACK = {
		[14220581261] = "Tokyo",
		[14220581641] = "Forest",
		[14220581884] = "Plains",
		[14220582083] = "Infinity Fortress",
		[14970367103] = "Mount Fuji",
		[15240226383] = "Slayer Village",
		[17231846331] = "Entertainment District",
		[82773233023080] = "Outskirts",
	}

	local BOSS_ORDER = {
		"Rui",
		"Susamaru & Yahaba",
		"Obanai & Sanemi",
		"Water Students",
		"String Father",
		"String Mother",
		"Tanjiro",
		"Hand Demon",
		"Zenitsu",
		"Slasher",
		"Kanae",
		"Gyokko",
		"Hantengu",
		"Akaza",
		"Rengoku",
	}

	local BOSS_CATALOG = {
		["Rui"] = {
			kind = "ring", cdKey = "String", spawnerType = "String", world = "Forest", minLvl = 0,
			verifiedPos = Vector3.new(333, 5, -1203),
			liveMatch = { "rui", "string" },
		},
		["Susamaru & Yahaba"] = {
			kind = "ring", cdKey = "Temari Arrow", spawnerType = "Temari Arrow", world = "Forest", minLvl = 0,
			verifiedPos = nil, -- dynamically discovered from Forest bossspawn_MapMarkers
			liveMatch = { "temari", "arrow", "susamaru", "yahaba" },
		},
		["Obanai & Sanemi"] = {
			kind = "ring", cdKey = "Snake Wind", spawnerType = "Snake Wind", world = "Forest", minLvl = 0,
			verifiedPos = nil, -- dynamically discovered from Forest bossspawn_MapMarkers
			liveMatch = { "snake_boss", "wind_boss", "obanai", "sanemi" },
		},
		["Water Students"] = {
			kind = "npc", cdKey = "Water Students", world = "Forest", minLvl = 20,
			marker = "WaterStudentRaidSpot_MapMarker",
			verifiedPos = Vector3.new(-664, 258, 519),
			dialogueHint = "water",
			liveMatch = { "makomo", "sabito", "water student" },
		},
		["String Father"] = {
			kind = "npc", cdKey = "String Father", world = "Forest", minLvl = 35,
			marker = "StringFatherRaidSpot_MapMarker",
			verifiedPos = Vector3.new(458, 2, -1338),
			dialogueId = "Demon_StringFather",
			dialogueHint = "father",
			liveMatch = { "string father", "spider father", "stringfather" },
		},
		["String Mother"] = {
			kind = "npc", cdKey = "String Mother", world = "Forest", minLvl = 50,
			marker = "StringMotherRaidSpot_MapMarker",
			verifiedPos = Vector3.new(550, 3, -1317),
			dialogueId = "Demon_StringMother",
			dialogueHint = "mother",
			liveMatch = { "string mother", "spider mother", "stringmother" },
		},
		["Tanjiro"] = {
			kind = "npc", cdKey = "Tanjiro", world = "Forest", minLvl = 75,
			marker = "TanjiroRaidSpot_MapMarker",
			verifiedPos = Vector3.new(134, 2, -1199),
			dialogueId = "Slayer_Tanjiro",
			dialogueHint = "tanjiro",
			liveMatch = { "tanjiro" },
		},
		["Hand Demon"] = {
			kind = "npc", cdKey = "Hand Demon", world = "Forest", minLvl = 100,
			marker = "HandDemonRaidSpot_MapMarker",
			verifiedPos = Vector3.new(0, 138, 1046),
			dialogueHint = "hand",
			liveMatch = { "hand demon", "handdemon" },
		},
		["Zenitsu"] = {
			kind = "npc", cdKey = "Zenitsu", world = "Outskirts", minLvl = 125,
			marker = "ZenitsuRaidSpot_MapMarker",
			dialogueHint = "zenitsu",
			liveMatch = { "zenitsu" },
		},
		["Slasher"] = {
			kind = "npc", cdKey = "Slasher", world = "Tokyo", minLvl = 150,
			marker = "SlasherRaidSpot_MapMarker",
			dialogueHint = "slasher",
			liveMatch = { "slasher" },
		},
		["Kanae"] = {
			kind = "npc", cdKey = "Kanae", world = "Tokyo", minLvl = 175,
			marker = "KanaeRaidSpot_MapMarker",
			dialogueHint = "kanae",
			liveMatch = { "kanae" },
		},
		["Gyokko"] = {
			kind = "npc", cdKey = "Gyokko", world = "Plains", minLvl = 185,
			marker = "GyokkoRaidSpot_MapMarker",
			dialogueHint = "gyokko",
			liveMatch = { "gyokko" },
		},
		["Hantengu"] = {
			kind = "npc", cdKey = "Hantengu", world = "Plains", minLvl = 195,
			marker = "HantenguRaidSpot_MapMarker",
			dialogueHint = "hantengu",
			liveMatch = { "hantengu" },
		},
		["Akaza"] = {
			kind = "npc", cdKey = "Akaza", world = "Outskirts", minLvl = 200,
			marker = "AkazaRaidSpot_MapMarker",
			dialogueHint = "akaza",
			liveMatch = { "akaza" },
		},
		["Rengoku"] = {
			kind = "npc", cdKey = "Rengoku", world = "Outskirts", minLvl = 200,
			marker = "RengokuRaidSpot_MapMarker",
			dialogueHint = "rengoku",
			liveMatch = { "rengoku" },
		},
	}

	local MOB_ORDER = {
		"Spider Demon",
		"Savage Demon",
		"Fat Savage Demon",
		"Skinny Savage Demon",
		"Mantis Demon",
		"Demon NPC (Any)",
		"Slayer NPC (Any)",
	}

	local PRIO_MODES = {
		"Selected Boss",
		"Selected Mob",
		"Nearest",
		"Roam Farm",
		"None",
	}

	local Movement = {
		Running          = false,
		CurrentTarget    = nil,
		StatusText       = "Idle",
		ActivePrioSlot   = 0,
		ActivePrioMode   = "Idle",
		BOSS_ORDER       = BOSS_ORDER,
		BOSS_CATALOG     = BOSS_CATALOG,
		MOB_ORDER        = MOB_ORDER,
		PRIO_MODES       = PRIO_MODES,
		_orbitAngle      = 0,
		_lastM1At        = 0,
		_lastEquipAt     = 0,
		_noclipActive    = false,
		_origCollide     = setmetatable({}, { __mode = "k" }),
		_discoveredRings = {}, -- [spawnerType] = Vector3
		_ringProbeIdx    = 1,
		_ringDwellUntil  = 0,
		_lastPromptAt    = 0,
		_lastDialogueAt  = 0,
		_activeBossUntil = 0,
		_roamIdx         = 1,
		_roamDwellUntil  = 0,
		_mobZoneIdx      = 1,
		_mobDwellUntil   = 0,
		_lastSeenMobPos  = {}, -- [mobKey] = Vector3 (camps real spawn point when mob respawns)
		_roamCacheWorld  = nil,
		_roamWaypoints   = {},
		_backoffActive   = false,
	}

	-- ========================================================================
	-- PURE MATH & PRIORITY RESOLVER HELPERS (exposed for isolated unit tests)
	-- ========================================================================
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
			desiredPos = tPos - flatLook * d
			return CFrame.lookAt(desiredPos, tPos)
		end
	end

	function Movement.normalizeMultiSelection(val)
		local out = {}
		if type(val) ~= "table" then return out end
		for k, v in pairs(val) do
			if type(k) == "string" and v == true then
				out[k] = true
			elseif type(k) == "number" and type(v) == "string" and v ~= "" then
				out[v] = true
			end
		end
		return out
	end

	function Movement.countSelected(selMap)
		local n = 0
		if type(selMap) == "table" then
			for _, on in pairs(selMap) do
				if on == true then n += 1 end
			end
		end
		return n
	end

	-- Pure 4-slot priority decision helper (easy to unit test offline & live)
	function Movement.resolvePrioritySlot(prios, availability)
		for idx = 1, 4 do
			local mode = prios[idx]
			if type(mode) == "string" and mode ~= "" and mode ~= "None" then
				local avail = availability[mode]
				if avail == true then
					return idx, mode
				end
			end
		end
		return 0, "None"
	end

	-- Pure controller selector: distinguishes Priority Farm vs Standalone Boss / Mob / Roam toggles
	-- Returns: slot (1..4 for Priority, 0 for Standalone/None), mode, tagPrefix
	function Movement.resolveActiveFarmMode(cfg, availability)
		if cfg.farmPriorityEnabled == true then
			local prios = { cfg.farmPrio1, cfg.farmPrio2, cfg.farmPrio3, cfg.farmPrio4 }
			local slot, mode = Movement.resolvePrioritySlot(prios, availability)
			return slot, mode, ("P%d"):format(slot)
		end
		if cfg.farmBossEnabled == true and availability["Selected Boss"] == true then
			return 0, "Selected Boss", "Boss"
		end
		if cfg.farmMobEnabled == true then
			local mMode = (cfg.farmMobMode == "Selected Mob") and "Selected Mob" or "Nearest"
			if availability[mMode] == true then
				return 0, mMode, "Mob"
			end
		end
		if cfg.farmRoamEnabled == true then
			return 0, "Roam Farm", "Roam"
		end
		return 0, "None", "Wait"
	end

	local function isAnyFarmEnabled()
		return (Cfg.farmPriorityEnabled == true)
			or (Cfg.farmMobEnabled == true)
			or (Cfg.farmBossEnabled == true)
			or (Cfg.farmRoamEnabled == true)
	end

	-- ========================================================================
	-- WORLD / COOLDOWN / TARGET CLASSIFICATION HELPERS
	-- ========================================================================
	local function getCurrentWorld()
		if WorldInfo and type(WorldInfo.GetWorld) == "function" then
			local ok, w = pcall(WorldInfo.GetWorld)
			if ok and type(w) == "string" and w ~= "" then return w end
		end
		return WORLD_FALLBACK[game.PlaceId] or "Unknown"
	end

	local function getPlayerLevel(char)
		if char then
			local tl = tonumber(char:GetAttribute("trueLVL"))
			if tl and tl > 0 then return tl end
			local l = tonumber(char:GetAttribute("LVL"))
			if l then return l end
		end
		return 0
	end

	local function getServerNow()
		local tj = tonumber(LocalPlayer:GetAttribute("TimeJoined")) or 0
		return tj + (Workspace.DistributedGameTime or 0)
	end

	local function getProfileData()
		if SharedFunctions and type(SharedFunctions.GetData) == "function" then
			local ok, d = pcall(SharedFunctions.GetData, LocalPlayer)
			if ok and type(d) == "table" then return d end
		end
		return nil
	end

	function Movement.getBossCooldownRemaining(bossName)
		local entry = BOSS_CATALOG[bossName]
		if not entry or not entry.cdKey then return 0 end
		local data = getProfileData()
		if not data then return 0 end
		local cdEnd = tonumber(data["BossCD" .. entry.cdKey])
		if not cdEnd then return 0 end
		local rem = cdEnd - getServerNow()
		return rem > 0 and rem or 0
	end

	local function formatShortDuration(sec)
		local s = math.max(0, math.floor(sec))
		local h = math.floor(s / 3600)
		local m = math.floor((s % 3600) / 60)
		if h > 0 then return ("%dh%02dm"):format(h, m) end
		if m > 0 then return ("%dm%02ds"):format(m, s % 60) end
		return ("%ds"):format(s)
	end

	local function isInCombat(char)
		if SharedFunctions and type(SharedFunctions.InCombat) == "function" then
			local ok, res = pcall(SharedFunctions.InCombat, char)
			if ok then return res == true end
		end
		local tags = LocalPlayer:FindFirstChild("CombatTags")
		return tags ~= nil and #tags:GetChildren() > 0
	end

	local function isModelBoss(model, hum)
		if not model then return false end
		if model:GetAttribute("Boss") == true
			or model:GetAttribute("IsBoss") == true
			or model:GetAttribute("RaidBoss") == true then
			return true
		end
		if hum and hum.MaxHealth >= 350 then return true end
		local tag = (tostring(model:GetAttribute("NPCName") or "") .. " " .. tostring(model:GetAttribute("ModelName") or "") .. " " .. tostring(model.Name)):lower()
		if tag:find("_boss", 1, true) or tag:find("boss", 1, true) then
			return true
		end
		return false
	end

	local function isValidFarmTarget(model, myChar, myRace, targetMode)
		if not model or not model:IsA("Model") or not model.Parent or model == myChar then return false end
		if Players:GetPlayerFromCharacter(model) then return false end
		if model:GetAttribute("__DH_SIL_DUMMY") == true then return false end
		if model:GetAttribute("NoTarget") == true
			or model:GetAttribute("StaticDisplayNPC") == true
			or model:GetAttribute("STATIC_NPC") == true
			or model:GetAttribute("Civ") == true then
			return false
		end
		local npcName = tostring(model:GetAttribute("NPCName") or "")
		if npcName == "Civilian" or npcName == "Hair Stylist" or model.Name == "DemonHairdresser" then return false end
		if model:GetAttribute("EscortStalkActive") ~= nil and myRace == "Human" then return false end

		local hum = model:FindFirstChildOfClass("Humanoid")
		local hrp = model:FindFirstChild("HumanoidRootPart")
		if not hum or not hrp or hum.Health <= 0 or hum.MaxHealth >= 1000000 then return false end

		if targetMode ~= "AllCombatNPC" then
			local friendlyRace = model:GetAttribute("FriendlyToRace")
			if friendlyRace and myRace and friendlyRace == myRace then return false end
			local tRace = model:GetAttribute("Race")
			-- TargetAll NPCs attack their own race too
			if tRace and tRace == myRace and not isModelBoss(model, hum) and model:GetAttribute("TargetAll") ~= true then
				return false
			end
		end
		return true
	end
	Movement.isValidFarmTarget = isValidFarmTarget

	-- ========================================================================
	-- INSTA-KILL (only targets this client simulates)
	-- ========================================================================
	-- Part:GetNetworkOwner() errors on the client, so ask the executor, or fall back to
	-- ReceiveAge, which stays 0 for parts we simulate ourselves.
	local function ownsNetworkOf(part)
		if type(isnetworkowner) == "function" then
			local ok, owned = pcall(isnetworkowner, part)
			if ok then return owned == true end
		end
		return not part.Anchored and part.ReceiveAge == 0
	end

	local function tryInstaKill(char, myPos)
		if not Cfg.instaKillEnabled then return 0 end
		local radius = math.clamp(tonumber(Cfg.instaKillRadius) or 60, 5, 200)
		local hpPctMax = math.clamp(tonumber(Cfg.instaKillHpPct) or 100, 1, 100)
		local live = Workspace:FindFirstChild("Live")
		if not live then return 0 end

		local myRace, targetMode = char:GetAttribute("Race"), Cfg.farmTargetMode or "HostileNPC"
		local killed = 0
		for _, m in ipairs(live:GetChildren()) do
			if isValidFarmTarget(m, char, myRace, targetMode) then
				local hrp = m:FindFirstChild("HumanoidRootPart")
				local hum = m:FindFirstChildOfClass("Humanoid")
				local hpPct = hum.Health / math.max(hum.MaxHealth, 1) * 100
				if hpPct <= hpPctMax and (hrp.Position - myPos).Magnitude <= radius and ownsNetworkOf(hrp) then
					hum.Health = 0
					killed += 1
					local now = os.clock()
					if ClientCtx.notify and now - (Movement._lastInstaKillAt or 0) > 2 then
						Movement._lastInstaKillAt = now
						ClientCtx.notify("Insta-Kill", tostring(m:GetAttribute("NPCName") or m.Name), 2)
					end
				end
			end
		end
		return killed
	end

	local function matchesMobEntry(model, selectedMobs)
		local npcName = tostring(model:GetAttribute("NPCName") or ""):lower()
		local modelName = tostring(model:GetAttribute("ModelName") or ""):lower()
		local race = tostring(model:GetAttribute("Race") or ""):lower()

		if selectedMobs["Demon NPC (Any)"] and race == "demon" then
			return true
		end
		if selectedMobs["Slayer NPC (Any)"] and race == "human" then
			return true
		end
		if selectedMobs["Spider Demon"] and (npcName:find("spider demon", 1, true) or modelName:find("spider", 1, true)) then
			return true
		end
		if selectedMobs["Fat Savage Demon"] and npcName:find("fat savage", 1, true) then
			return true
		end
		if selectedMobs["Skinny Savage Demon"] and npcName:find("skinny savage", 1, true) then
			return true
		end
		if selectedMobs["Savage Demon"] and npcName:find("savage demon", 1, true) then
			return true
		end
		if selectedMobs["Mantis Demon"] and (npcName:find("mantis", 1, true) or modelName:find("mantis", 1, true)) then
			return true
		end
		return false
	end

	local function matchesBossModel(model, bossName)
		local entry = BOSS_CATALOG[bossName]
		if not entry then return false end
		local hay = (
			tostring(model:GetAttribute("NPCName") or "") .. " " ..
			tostring(model:GetAttribute("ModelName") or "") .. " " ..
			tostring(model:GetAttribute("StyleBDA") or "") .. " " ..
			tostring(model.Name)
		):lower()
		for _, tok in ipairs(entry.liveMatch or {}) do
			if hay:find(tok, 1, true) then return true end
		end
		return false
	end

	-- ========================================================================
	-- SAFE MOVEMENT, GROUND-CONTOUR UNDERGROUND TRAVEL, NOCLIP & SURFACE POP-UP
	-- ========================================================================
	local GROUND_EXCLUDE_NAMES = {
		"Live", "Thrown", "Heads",
		"NewTrees", "Yasu's_Stylized_Tree_Pack", "Props", "Brushables", "MapProps",
		"Clothes", "InvisibleWalls", "DarknessBarriers", "Riverfronts",
		"Debris", "LightningDebri", "SnowForest",
	}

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

	local function makeGroundRayParams()
		local rp = RaycastParams.new()
		rp.FilterType = Enum.RaycastFilterType.Exclude
		rp.RespectCanCollide = true
		local excl = {}
		for _, n in ipairs(GROUND_EXCLUDE_NAMES) do
			local f = Workspace:FindFirstChild(n)
			if f then excl[#excl + 1] = f end
		end
		if LocalPlayer.Character then excl[#excl + 1] = LocalPlayer.Character end
		rp.FilterDescendantsInstances = excl
		return rp
	end

	-- Resolves real terrain/floor surface Y at (x, z), ignoring trees/foliage/props. Ground near refY wins over
	-- whatever is above it, so a valley or cave does not resolve to the mountain top.
	local function resolveGroundSurfaceY(x, z, refY)
		local rp = makeGroundRayParams()
		if refY then
			local near = Workspace:Raycast(Vector3.new(x, refY + 40, z), Vector3.new(0, -100, 0), rp)
			if near then return near.Position.Y end
		end
		local topY = math.max((refY or 120) + 260, 700)
		local hit = Workspace:Raycast(Vector3.new(x, topY, z), Vector3.new(0, -(topY + 600), 0), rp)
		if hit then
			return hit.Position.Y
		end
		return nil
	end

	-- Where to stand at `point`: the floor right below it, so roofs and treetops above do not count.
	-- Points under the terrain (or not streamed in) use the surface instead.
	local function resolveStandPoint(point)
		local hit = Workspace:Raycast(point + Vector3.new(0, 2, 0), Vector3.new(0, -500, 0), makeWallRayParams())
		local floorY = (hit and hit.Position.Y) or resolveGroundSurfaceY(point.X, point.Z, point.Y) or point.Y
		return Vector3.new(point.X, floorY + 3, point.Z)
	end

	-- Pure helper (exposed for isolated unit verification): computes safe underground Y
	-- strictly below the minimum terrain contour across current & look-ahead samples.
	function Movement.computeUndergroundY(curY, hereSurfY, aheadMinSurfY, destY, depth, maxRiseStep, voidFloorY)
		local d = math.clamp(tonumber(depth) or 14.0, 8.0, 26.0)
		local floorLimit = (tonumber(voidFloorY) or -2800)
		local minSurf = hereSurfY
		if aheadMinSurfY ~= nil then
			minSurf = (minSurf ~= nil) and math.min(minSurf, aheadMinSurfY) or aheadMinSurfY
		end

		local desiredY
		if minSurf ~= nil then
			-- Never rise above (minSurf - d), so we never poke out of cliffs or valleys
			desiredY = minSurf - d
		elseif destY ~= nil then
			-- Terrain chunk not streamed yet: stay at or below current depth and below destY - d
			desiredY = math.min(curY, destY - d)
		else
			desiredY = curY
		end
		desiredY = math.max(desiredY, floorLimit)

		-- Too close to the surface
		if minSurf ~= nil and curY > (minSurf - math.min(d, 9.0)) then
			return desiredY
		end
		-- Going deeper: drop briskly (up to 3x step) so cliffs never expose us
		if desiredY < curY then
			local maxDrop = math.max((maxRiseStep or 4.0) * 3.0, 12.0)
			return math.max(desiredY, curY - maxDrop)
		end
		-- Climbing uphill: rise smoothly while staying strictly underground
		local maxRise = maxRiseStep or 4.0
		local nextY = math.min(desiredY, curY + maxRise)
		if hereSurfY ~= nil then
			nextY = math.min(nextY, hereSurfY - d)
		end
		return math.max(nextY, floorLimit)
	end

	local function getUndergroundDepth()
		return math.clamp((tonumber(Cfg.farmDist) or 10.0) + 4.0, 12.0, 18.0)
	end

	local function getVoidFloorY()
		local fpdh = Workspace.FallenPartsDestroyHeight
		if type(fpdh) == "number" and fpdh == fpdh and fpdh < 0 then
			return fpdh + 150
		end
		return -2800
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

	local function hasFloorBelow(pos)
		return Workspace:Raycast(pos, Vector3.new(0, -8, 0), makeWallRayParams()) ~= nil
	end

	-- Height to move to when sinking from standing. The Humanoid holds itself above any floor in reach, noclip or not,
	-- and at the travel speed it wins (1 of 10 studs in 1.5 s), so the floor itself is passed in one step.
	local FLOOR_CLEARANCE = 4
	local function sinkY(pos, wantY)
		if wantY >= pos.Y then return wantY end
		local floor = Workspace:Raycast(pos, Vector3.new(0, -5, 0), makeWallRayParams())
		return floor and math.min(wantY, floor.Position.Y - FLOOR_CLEARANCE) or wantY
	end
	Movement.sinkY = sinkY

	-- Closest surface over a point inside the ground. Rays that start inside terrain hit nothing, so look down from
	-- rising heights until one starts above the surface.
	local function surfaceAbove(pos)
		local rp = makeGroundRayParams()
		for height = 4, 40, 4 do
			local hit = Workspace:Raycast(pos + Vector3.new(0, height, 0), Vector3.new(0, -height, 0), rp)
			if hit then return hit.Position.Y end
		end
		return nil
	end

	local function placeOnSurface(hrp, surfY)
		hrp.AssemblyLinearVelocity = Vector3.zero
		hrp.AssemblyAngularVelocity = Vector3.zero
		hrp.CFrame = CFrame.new(hrp.Position.X, surfY + 3.5, hrp.Position.Z)
		Nav.noteCommand(hrp) -- our own jump, not a server snap-back
	end

	local function popToSurfaceIfUnderground(char)
		local hrp = char and char:FindFirstChild("HumanoidRootPart")
		if not hrp or hasFloorBelow(hrp.Position) then return end
		local pos = hrp.Position
		local surfY = surfaceAbove(pos) or resolveGroundSurfaceY(pos.X, pos.Z, pos.Y)
		if surfY and surfY + 3.5 > pos.Y then placeOnSurface(hrp, surfY) end
	end

	-- Float safely underground when waiting/idle/dwelling (never surfaces, never falls to void)
	local function holdUndergroundFloat(hrp, cdt, customDepth)
		local pos = hrp.Position
		local depth = customDepth or getUndergroundDepth()
		local surfY = resolveGroundSurfaceY(pos.X, pos.Z, pos.Y)
		local maxStep = Nav.stepBudget(hrp, cdt, Cfg.farmTravelSpeed)
		local safeY = Movement.computeUndergroundY(pos.Y, surfY, nil, nil, depth, maxStep, getVoidFloorY())
		hrp.AssemblyLinearVelocity = Vector3.zero
		hrp.AssemblyAngularVelocity = Vector3.zero
		local look = hrp.CFrame.LookVector
		local flat = Vector3.new(look.X, 0, look.Z)
		flat = (flat.Magnitude > 0.01) and flat.Unit or Vector3.new(0, 0, -1)
		local targetPos = Vector3.new(pos.X, sinkY(pos, safeY), pos.Z)
		hrp.CFrame = CFrame.lookAt(targetPos, targetPos + flat)
		Nav.noteCommand(hrp)
	end

	-- Terrain-following underground glide: travels horizontally while staying buried beneath
	-- current + look-ahead ground contour so player NEVER emerges into open air.
	local function glideUnderground(hrp, destPos, cdt, arriveDepth)
		local pos = hrp.Position
		local dx = destPos.X - pos.X
		local dz = destPos.Z - pos.Z
		local horizDist = math.sqrt(dx * dx + dz * dz)
		if Nav.isPaused() then return false, horizDist end
		local maxStep = Nav.stepBudget(hrp, cdt, Cfg.farmTravelSpeed)
		local transitDepth = getUndergroundDepth()
		local finalDepth = arriveDepth or transitDepth

		local nextX, nextZ
		local dirX, dirZ = 0, 0
		local arrived = false
		if horizDist <= maxStep or horizDist <= 2.5 then
			nextX, nextZ = destPos.X, destPos.Z
			arrived = true
		else
			dirX = dx / horizDist
			dirZ = dz / horizDist
			nextX = pos.X + dirX * maxStep
			nextZ = pos.Z + dirZ * maxStep
		end

		local hereSurfY = resolveGroundSurfaceY(nextX, nextZ, math.max(pos.Y, destPos.Y))
		local aheadMinY = nil
		if not arrived then
			for _, lookAhead in ipairs({ 22, 48 }) do
				if lookAhead < horizDist then
					local sy = resolveGroundSurfaceY(nextX + dirX * lookAhead, nextZ + dirZ * lookAhead, math.max(pos.Y, destPos.Y))
					if sy ~= nil then
						aheadMinY = (aheadMinY ~= nil) and math.min(aheadMinY, sy) or sy
					end
				end
			end
		end

		local useDepth = arrived and finalDepth or transitDepth
		local refDestY = arrived and destPos.Y or destPos.Y
		local nextY
		if arrived and arriveDepth then
			-- Arrive at exact underground offset relative to target/ring/NPC (clamped below real surface too!)
			local desiredArrY = destPos.Y - arriveDepth
			if hereSurfY ~= nil then
				desiredArrY = math.min(desiredArrY, hereSurfY - math.min(arriveDepth, 5.5))
			end
			nextY = math.max(desiredArrY, getVoidFloorY())
		else
			nextY = Movement.computeUndergroundY(pos.Y, hereSurfY, aheadMinY, refDestY, useDepth, maxStep, getVoidFloorY())
		end

		hrp.AssemblyLinearVelocity = Vector3.zero
		hrp.AssemblyAngularVelocity = Vector3.zero
		local nextPos = Vector3.new(nextX, sinkY(pos, nextY), nextZ)
		local flatLook = (not arrived) and Vector3.new(dirX, 0, dirZ) or Vector3.new(0, 0, -1)
		if flatLook.Magnitude < 0.01 then flatLook = Vector3.new(0, 0, -1) end
		hrp.CFrame = CFrame.lookAt(nextPos, nextPos + flatLook.Unit)
		Nav.noteCommand(hrp)
		return arrived, horizDist
	end

	-- Far targets are walked along a real path (Nav); the last stretch and any
	-- explicit underground arrival stay on the capped underground glide.
	local WALK_ENGAGE_DIST, WALK_RELEASE_DIST = 14, 8

	local function stepUndergroundGlide(hrp, destPos, cdt, arriveDepth)
		local flat = math.sqrt((destPos.X - hrp.Position.X) ^ 2 + (destPos.Z - hrp.Position.Z) ^ 2)
		local walkable = Cfg.navMode == "Path" and arriveDepth == nil
		local threshold = Nav.isWalking() and WALK_RELEASE_DIST or WALK_ENGAGE_DIST
		if walkable and flat > threshold then
			local char, _, hum = Adapter.getLocalCharacter()
			if char and hum then
				if Movement._noclipActive then
					if not hasFloorBelow(hrp.Position) then
						local surfY = surfaceAbove(hrp.Position)
						if not surfY then return glideUnderground(hrp, destPos, cdt, arriveDepth) end
						placeOnSurface(hrp, surfY)
					end
					setNoclip(char, false)
				end
				-- Walking into a swing that has already started leaves too little time to answer it.
				local threatened = ClientCtx.Engine and os.clock() < ClientCtx.Engine._threatUntil
				local arrived = Nav.travel(char, hum, hrp, resolveStandPoint(destPos), cdt, { hold = threatened })
				return arrived, flat
			end
		end
		if Nav.isWalking() then Nav.stop() end
		return glideUnderground(hrp, destPos, cdt, arriveDepth)
	end

	-- ========================================================================
	-- AUTO-M1 (AP-YIELDING) & PROXIMITY PROMPT / DIALOGUE INTERACTORS
	-- ========================================================================
	local function tryAutoM1(char, hum, forceEnable)
		if (not forceEnable) and (not Cfg.farmAutoM1) then return end
		local now = os.clock()
		if (now - Movement._lastM1At) < 0.38 then return end

		local def = Adapter.getDefenseState()
		if (not def.alive) or def.isStunned or def.inHitStun or def.isParrying or def.isBlocking or def.isDodging then return end
		-- A swing cancels a dodge or parry the server has not confirmed yet, so wait from the moment it was sent.
		local Engine = ClientCtx.Engine
		if Engine and (Engine._feintBusy or now - Engine._lastDefenseAt < ClientCtx.getPingSec() + 0.35) then return end
		-- A dodge out of our own swing needs a feint first and arrives too late, so let a coming attack pass.
		if Engine and now < Engine._threatUntil then return end

		-- Same calls as the game's PlayerControls (Equip, Attack). The weapon is drawn by the server through
		-- ToggleEquip; Humanoid:EquipTool leaves it sheathed and every swing is ignored.
		local bp = LocalPlayer:FindFirstChildOfClass("Backpack")
		local combat = (bp and bp:FindFirstChild("Combat")) or char:FindFirstChild("Combat")
		if not combat then return end
		if not combat:GetAttribute("ToolEquipped") then
			local toggleEquip = combat:FindFirstChild("ToggleEquip")
			if toggleEquip and now - Movement._lastEquipAt > 1.5 and not char:FindFirstChild("PauseCharacter") then
				Movement._lastEquipAt = now
				toggleEquip:FireServer(true)
			end
			return
		end

		Movement._lastM1At = now
		Adapter.lastM1FireAt = now
		local toggleAct = combat:FindFirstChild("ToggleActivated")
		if toggleAct and toggleAct:IsA("RemoteEvent") then
			pcall(function() toggleAct:FireServer(true) end)
		end
		if ServerInput and ServerInput:IsA("RemoteEvent") then
			pcall(function() ServerInput:FireServer("M1", true) end)
		end
		if TriggerMouse1 and TriggerMouse1:IsA("RemoteEvent") then
			pcall(function() TriggerMouse1:FireServer() end)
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

	local function triggerPrompt(prompt)
		if not prompt or not prompt.Parent or not prompt.Enabled then return false end
		local now = os.clock()
		if (now - Movement._lastPromptAt) < 1.15 then return false end
		Movement._lastPromptAt = now
		if type(fireproximityprompt) == "function" then
			local ok = pcall(fireproximityprompt, prompt)
			if ok then return true end
		end
		pcall(function()
			prompt:InputHoldBegin()
			task.delay(math.clamp(prompt.HoldDuration or 0.1, 0.05, 1.8), function()
				if prompt and prompt.Parent then
					pcall(function() prompt:InputHoldEnd() end)
				end
			end)
		end)
		return true
	end

	local function stepBossDialogueAutoSelect()
		if not DialogueLocalMod or not DialogueEvent then return false end
		local active = DialogueLocalMod.ActiveDialogue
		if not active or active.Destroyed then return false end
		local now = os.clock()
		if (now - Movement._lastDialogueAt) < 0.35 then return true end
		Movement._lastDialogueAt = now

		pcall(function()
			if active.Message and active.Message.Message then
				if active.Message.Message.TypingText and type(active.Message.Message.SkipText) == "function" then
					active.Message.Message:SkipText()
				end
				active.MessageConfirmed = true
			end
		end)

		local choicesObj = active.Choices
		local list = choicesObj and choicesObj.CurrentChoices
		if type(list) == "table" and #list > 0 then
			for _, ch in ipairs(list) do
				local txt = tostring(ch.Text or ""):lower()
				if txt:find("force start", 1, true) or txt:find("start raid", 1, true)
					or txt:find("join raid", 1, true) or txt:find("challenge", 1, true)
					or txt:find("fight", 1, true) or txt:find("begin", 1, true) then
					if ch.SendPacket ~= nil and ch.SendPacket ~= -1 then
						pcall(function() DialogueEvent:FireServer({ choice = ch.SendPacket }) end)
						return true
					end
				end
			end
		end
		return true
	end

	-- ========================================================================
	-- BOSS DISCOVERY, RING / NPC RESOLUTION & ARENA COMBAT DETECTION
	-- ========================================================================
	local function cacheStreamedBossSpawners()
		for _, sp in ipairs(CollectionService:GetTagged("BossSpawner")) do
			local spType = sp:GetAttribute("Type") or sp:GetAttribute("BossToSpawn")
			if type(spType) == "string" and spType ~= "" then
				local p = sp:IsA("BasePart") and sp.Position or (sp:IsA("Model") and pcall(function() return sp:GetPivot().Position end) and sp:GetPivot().Position)
				if p then
					Movement._discoveredRings[spType] = p
				end
			end
		end
	end

	local function getAllBossRingMarkers()
		local pts = {}
		local mm = Workspace:FindFirstChild("MapMarkers")
		if mm then
			for _, c in ipairs(mm:GetChildren()) do
				if c.Name:lower():find("bossspawn", 1, true) then
					local p = c:IsA("BasePart") and c.Position or (c:IsA("Model") and pcall(function() return c:GetPivot().Position end) and c:GetPivot().Position)
					if p and p.Y > -400 and p.Y < 2500 then
						pts[#pts + 1] = p
					end
				end
			end
		end
		table.sort(pts, function(a, b) return a.X < b.X end)
		return pts
	end

	local function findStreamedBossSpawner(spawnerType, nearPos)
		for _, sp in ipairs(CollectionService:GetTagged("BossSpawner")) do
			local t = sp:GetAttribute("Type") or sp:GetAttribute("BossToSpawn")
			if t == spawnerType then
				local p = sp:IsA("BasePart") and sp.Position or (sp:IsA("Model") and sp:GetPivot().Position)
				if p then return sp, p end
			end
		end
		if nearPos then
			for _, sp in ipairs(CollectionService:GetTagged("BossSpawner")) do
				local p = sp:IsA("BasePart") and sp.Position or (sp:IsA("Model") and sp:GetPivot().Position)
				if p and (p - nearPos).Magnitude < 45 then
					return sp, p
				end
			end
		end
		return nil, nil
	end

	local function findBossSpotPos(bossName)
		local entry = BOSS_CATALOG[bossName]
		if not entry then return nil, false end
		cacheStreamedBossSpawners()

		if entry.kind == "ring" then
			local cached = Movement._discoveredRings[entry.spawnerType]
			if cached then return cached, false end
			if entry.verifiedPos then return entry.verifiedPos, false end
			local ringPts = getAllBossRingMarkers()
			if #ringPts > 0 then
				-- Pick next uncached bossspawn marker to probe & discover which boss it belongs to
				local uncached = {}
				for _, pt in ipairs(ringPts) do
					local known = false
					for _, cp in pairs(Movement._discoveredRings) do
						if (cp - pt).Magnitude < 40 then known = true; break end
					end
					if not known then uncached[#uncached + 1] = pt end
				end
				local list = (#uncached > 0) and uncached or ringPts
				local idx = ((Movement._ringProbeIdx - 1) % #list) + 1
				return list[idx], true
			end
			return nil, false
		else
			-- Boss Raid NPC: prefer live streamed NPC -> MapMarker -> verifiedPos
			local live = Workspace:FindFirstChild("Live")
			if live and entry.dialogueId then
				for _, m in ipairs(live:GetChildren()) do
					if m:GetAttribute("RaidDialogueId") == entry.dialogueId then
						local nhrp = m:FindFirstChild("HumanoidRootPart")
						if nhrp then return nhrp.Position, false end
					end
				end
			end
			local mm = Workspace:FindFirstChild("MapMarkers")
			if mm and entry.marker then
				local mk = mm:FindFirstChild(entry.marker)
				if mk then
					local p = mk:IsA("BasePart") and mk.Position or (mk:IsA("Model") and mk:GetPivot().Position)
					if p and p.Y > -400 and p.Y < 2500 then return p, false end
				end
			end
			if entry.verifiedPos then return entry.verifiedPos, false end
			return nil, false
		end
	end

	local function findActiveBossInArena(myChar, myPos, selectedBosses)
		local live = Workspace:FindFirstChild("Live")
		if not live then return nil end
		local bossBarActive = (os.clock() < Movement._activeBossUntil)
		local pg = LocalPlayer:FindFirstChild("PlayerGui")
		if not bossBarActive and pg then
			local hud = pg:FindFirstChild("HUD_Stay_IgnoreInset")
			local gp = hud and hud:FindFirstChild("Gameplay")
			local bb = gp and gp:FindFirstChild("BossBars")
			if bb then
				for _, ch in ipairs(bb:GetChildren()) do
					if ch:IsA("GuiObject") and ch.Visible then bossBarActive = true; break end
				end
			end
		end

		local best, bestDist = nil, 1e9
		for _, m in ipairs(live:GetChildren()) do
			if isValidFarmTarget(m, myChar, myChar:GetAttribute("Race"), "AllCombatNPC") then
				local nhrp = m:FindFirstChild("HumanoidRootPart")
				local nhum = m:FindFirstChildOfClass("Humanoid")
				local d = (nhrp.Position - myPos).Magnitude
				local matched = false
				if isModelBoss(m, nhum) and d <= 260 then
					matched = true
				elseif bossBarActive and d <= 220 then
					matched = true
				elseif selectedBosses then
					for bName, on in pairs(selectedBosses) do
						if on == true and matchesBossModel(m, bName) and d <= 260 then
							matched = true
							break
						end
					end
				end
				if matched and d < bestDist then
					best = m
					bestDist = d
				end
			end
		end
		return best
	end

	local function pickNextReadyBoss(char, selectedBosses)
		local curWorld = getCurrentWorld()
		local myLvl = getPlayerLevel(char)
		local skipReason = nil
		for _, bName in ipairs(BOSS_ORDER) do
			if selectedBosses[bName] == true then
				local entry = BOSS_CATALOG[bName]
				if entry then
					if entry.world ~= curWorld then
						skipReason = skipReason or (bName .. " in " .. entry.world)
					elseif myLvl < (entry.minLvl or 0) then
						skipReason = skipReason or (bName .. " needs Lv." .. tostring(entry.minLvl))
					else
						local cd = Movement.getBossCooldownRemaining(bName)
						if cd > 0 then
							skipReason = skipReason or (bName .. " CD " .. formatShortDuration(cd))
						else
							return bName, nil
						end
					end
				end
			end
		end
		return nil, skipReason
	end

	-- ========================================================================
	-- MOB ZONE & ROAM FARM WAYPOINTS (dynamic per-world + verified Forest zones)
	-- ========================================================================
	local function addUniqueWaypoint(list, pos)
		if not pos or pos.Y < -400 or pos.Y > 2200 then return end
		for _, p in ipairs(list) do
			if (p - pos).Magnitude < 160 then return end
		end
		-- Store ground reference position; stepUndergroundGlide automatically cruises underground beneath terrain
		list[#list + 1] = Vector3.new(pos.X, pos.Y, pos.Z)
	end

	local function recordSeenMobPos(model, pos)
		if not model or not pos or pos.Y < -400 or pos.Y > 2200 then return end
		local npcName = tostring(model:GetAttribute("NPCName") or ""):lower()
		local modelName = tostring(model:GetAttribute("ModelName") or ""):lower()
		local race = tostring(model:GetAttribute("Race") or ""):lower()
		if npcName:find("spider demon", 1, true) or modelName:find("spider", 1, true) then
			Movement._lastSeenMobPos["Spider Demon"] = pos
		elseif npcName:find("mantis", 1, true) or modelName:find("mantis", 1, true) then
			Movement._lastSeenMobPos["Mantis Demon"] = pos
		elseif npcName:find("fat savage", 1, true) then
			Movement._lastSeenMobPos["Fat Savage Demon"] = pos
			Movement._lastSeenMobPos["Savage Demon"] = pos
		elseif npcName:find("skinny savage", 1, true) then
			Movement._lastSeenMobPos["Skinny Savage Demon"] = pos
			Movement._lastSeenMobPos["Savage Demon"] = pos
		elseif npcName:find("savage demon", 1, true) then
			Movement._lastSeenMobPos["Savage Demon"] = pos
		end
		if race == "demon" then
			Movement._lastSeenMobPos["Demon NPC (Any)"] = pos
		elseif race == "human" then
			Movement._lastSeenMobPos["Slayer NPC (Any)"] = pos
		end
	end

	local function getMobZoneWaypoints(selectedMobs, worldOverride)
		local pts = {}
		local curWorld = worldOverride or getCurrentWorld()
		local isForest = (curWorld == "Forest") or (game.PlaceId == 14220581641)

		-- 1. The last place a selected mob was seen
		if type(selectedMobs) == "table" then
			for _, mKey in ipairs(MOB_ORDER) do
				if selectedMobs[mKey] == true then
					local seen = Movement._lastSeenMobPos[mKey]
					if seen then
						addUniqueWaypoint(pts, seen)
					end
				end
			end
		end

		-- 2. Tight verified spawn zones ONLY (never drags the player across the whole map!)
		if isForest and type(selectedMobs) == "table" then
			if selectedMobs["Spider Demon"] then
				-- Spider Forest valley only (spawn seen at 246, 3, -1157), about 350 studs across
				addUniqueWaypoint(pts, Vector3.new(246, 10, -1157))
				addUniqueWaypoint(pts, Vector3.new(430, 20, -960))
				addUniqueWaypoint(pts, Vector3.new(180, 20, -860))
			end
			if selectedMobs["Mantis Demon"] then
				-- Strictly inside Snow Village / SnowForest
				local mm = Workspace:FindFirstChild("MapMarkers")
				local sv = mm and mm:FindFirstChild("Snow Village Exit_MapMarker")
				if sv then
					local p = sv:IsA("BasePart") and sv.Position or sv:GetPivot().Position
					addUniqueWaypoint(pts, p)
				end
				addUniqueWaypoint(pts, Vector3.new(-1485, 292, 299))
			end
		end

		-- Mobs that live in one zone are not searched for on the whole map
		if #pts > 0 then return pts end

		-- For generic overworld mobs (e.g. Savage Demon / Demon NPC Any) with no seen spawn yet, stay underground where we are
		-- unless user explicitly enabled Roam Farm.
		return {}
	end
	Movement.getMobZoneWaypoints = getMobZoneWaypoints

	function Movement.getRoamWaypoints()
		local curWorld = getCurrentWorld()
		if Movement._roamCacheWorld == curWorld and #Movement._roamWaypoints > 0 then
			return Movement._roamWaypoints
		end
		local pts = {}
		local tz = Workspace:FindFirstChild("townZones")
		if tz then
			for _, c in ipairs(tz:GetChildren()) do
				local ok, p = pcall(function() return c:IsA("BasePart") and c.Position or c:GetPivot().Position end)
				if ok and p then addUniqueWaypoint(pts, p) end
			end
		end
		local mm = Workspace:FindFirstChild("MapMarkers")
		if mm then
			for _, c in ipairs(mm:GetChildren()) do
				local n = c.Name:lower()
				if not n:find("teleport") and not n:find("fuji") then
					local ok, p = pcall(function() return c:IsA("BasePart") and c.Position or c:GetPivot().Position end)
					if ok and p then addUniqueWaypoint(pts, p) end
				end
				if #pts >= 10 then break end
			end
		end
		if #pts == 0 and curWorld == "Forest" then
			addUniqueWaypoint(pts, Vector3.new(1600, 140, -760))
			addUniqueWaypoint(pts, Vector3.new(618, 140, -646))
			addUniqueWaypoint(pts, Vector3.new(246, 20, -1157))
			addUniqueWaypoint(pts, Vector3.new(1100, 20, 100))
			addUniqueWaypoint(pts, Vector3.new(-664, 260, 519))
		end
		Movement._roamCacheWorld = curWorld
		Movement._roamWaypoints = pts
		return pts
	end

	-- ========================================================================
	-- ATTACH & COMBAT ENGAGEMENT HELPER (underground transit -> attach lock)
	-- ========================================================================
	local function engageTargetModel(char, hrp, hum, target, cdt, forceAutoM1)
		Movement.CurrentTarget = target
		local tHrp = target:FindFirstChild("HumanoidRootPart")
		if not tHrp then return end
		local mode = Cfg.farmMode or "Below"
		if mode == "Orbit" then
			Movement._orbitAngle = (Movement._orbitAngle + cdt * (Cfg.farmOrbitSpeed or 3.2)) % (math.pi * 2)
		end
		local desiredCF = Movement.computeAttachCFrame(tHrp.CFrame, mode, Cfg.farmDist or 10.0, Movement._orbitAngle)
		local dx = desiredCF.Position.X - hrp.Position.X
		local dz = desiredCF.Position.Z - hrp.Position.Z
		local horizDist = math.sqrt(dx * dx + dz * dz)

		-- Stay underground until under the target
		if horizDist > 8.0 then
			stepUndergroundGlide(hrp, tHrp.Position, cdt, nil)
			return
		end

		if Nav.isPaused() then return end
		local toDest = desiredCF.Position - hrp.Position
		local dist = toDest.Magnitude
		local maxStep = Nav.stepBudget(hrp, cdt, Cfg.farmTravelSpeed)

		hrp.AssemblyLinearVelocity = Vector3.zero
		hrp.AssemblyAngularVelocity = Vector3.zero
		if dist <= maxStep or dist <= 3.0 then
			hrp.CFrame = desiredCF
			tryAutoM1(char, hum, forceAutoM1)
		else
			local nextPos = hrp.Position + toDest.Unit * maxStep
			nextPos = Vector3.new(nextPos.X, sinkY(hrp.Position, nextPos.Y), nextPos.Z)
			hrp.CFrame = CFrame.lookAt(nextPos, tHrp.Position)
		end
		Nav.noteCommand(hrp)
	end

	local function findNearestMob(myChar, myPos, selectedMobs)
		local myRace = myChar:GetAttribute("Race")
		local targetMode = Cfg.farmTargetMode or "HostileNPC"
		local live = Workspace:FindFirstChild("Live")
		if not live then return nil end

		if Movement.CurrentTarget and isValidFarmTarget(Movement.CurrentTarget, myChar, myRace, targetMode) then
			if (not selectedMobs) or matchesMobEntry(Movement.CurrentTarget, selectedMobs) then
				return Movement.CurrentTarget
			end
		end

		local best, bestDist = nil, 1e9
		for _, m in ipairs(live:GetChildren()) do
			if isValidFarmTarget(m, myChar, myRace, targetMode) then
				if (not selectedMobs) or matchesMobEntry(m, selectedMobs) then
					local nhrp = m:FindFirstChild("HumanoidRootPart")
					local d = (nhrp.Position - myPos).Magnitude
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
	-- BOSS RAID EXECUTION STEP (Ring Join + Force Start | NPC Talk + Force Start)
	-- ========================================================================
	local function stepBossRaid(char, hrp, hum, bossName, cdt, tag)
		local prefix = tag or "Boss"
		local entry = BOSS_CATALOG[bossName]
		if not entry then
			holdUndergroundFloat(hrp, cdt)
			return
		end

		if isInCombat(char) then
			holdUndergroundFloat(hrp, cdt)
			Movement.StatusText = ("%s: %s (underground wait combat tag)"):format(prefix, bossName)
			return
		end

		local spotPos, isProbe = findBossSpotPos(bossName)
		if not spotPos then
			holdUndergroundFloat(hrp, cdt)
			Movement.StatusText = ("%s: %s (spot not found, underground hold)"):format(prefix, bossName)
			return
		end

		-- Raid ring prompts reach 23 studs without line of sight, so 11 studs below works
		-- Raid NPC prompts reach 10 studs, so stay 8.2 below
		local interactDepth = (entry.kind == "ring") and 11.0 or 8.2
		local arrived, dist = stepUndergroundGlide(hrp, spotPos, cdt, interactDepth)
		if not arrived then
			Movement.StatusText = ("%s: Underground tween %s (%dst)"):format(prefix, bossName, math.floor(dist))
			return
		end

		cacheStreamedBossSpawners()
		if isProbe then
			if Movement._discoveredRings[entry.spawnerType] then
				return
			end
			local now = os.clock()
			if Movement._ringDwellUntil <= 0 then
				Movement._ringDwellUntil = now + 1.2
			elseif now >= Movement._ringDwellUntil then
				Movement._ringDwellUntil = 0
				Movement._ringProbeIdx += 1
			end
			Movement.StatusText = ("%s: Discovering %s ring..."):format(prefix, bossName)
			return
		end

		if entry.kind == "ring" then
			local sp = findStreamedBossSpawner(entry.spawnerType, spotPos)
			if sp then
				local joinP, forceP = nil, nil
				for _, ch in ipairs(sp:GetDescendants()) do
					if ch:IsA("ProximityPrompt") then
						local obj = tostring(ch.ObjectText or ""):lower()
						local act = tostring(ch.ActionText or ""):lower()
						if obj:find("force start", 1, true) or act:find("hold to start", 1, true) then
							forceP = ch
						elseif obj:find("join raid", 1, true) or obj:find("raid", 1, true) then
							joinP = ch
						end
					end
				end
				if forceP and forceP.Enabled then
					triggerPrompt(forceP)
					Movement.StatusText = ("%s: Force Starting %s!"):format(prefix, bossName)
					return
				elseif joinP and joinP.Enabled then
					triggerPrompt(joinP)
					Movement.StatusText = ("%s: Joining %s ring..."):format(prefix, bossName)
					return
				end
			end
			Movement.StatusText = ("%s: Waiting %s raid start..."):format(prefix, bossName)
		else
			-- NPC Raid Boss: handle open dialogue OR nearby Force Start prompt OR trigger Talk prompt
			if stepBossDialogueAutoSelect() then
				Movement.StatusText = ("%s: Selecting Start Raid (%s)"):format(prefix, bossName)
				return
			end
			for _, sp in ipairs(CollectionService:GetTagged("BossSpawner")) do
				local spPos = sp:IsA("BasePart") and sp.Position or (sp:IsA("Model") and sp:GetPivot().Position)
				if spPos and (spPos - hrp.Position).Magnitude < 45 then
					for _, ch in ipairs(sp:GetDescendants()) do
						if ch:IsA("ProximityPrompt") and ch.Enabled then
							local obj = tostring(ch.ObjectText or ""):lower()
							if obj:find("force start", 1, true) then
								triggerPrompt(ch)
								Movement.StatusText = ("%s: Force Starting %s!"):format(prefix, bossName)
								return
							end
						end
					end
				end
			end
			local live = Workspace:FindFirstChild("Live")
			if live then
				for _, m in ipairs(live:GetChildren()) do
					local nhrp = m:FindFirstChild("HumanoidRootPart")
					if nhrp and (nhrp.Position - spotPos).Magnitude < 25 then
						local matchId = entry.dialogueId and (m:GetAttribute("RaidDialogueId") == entry.dialogueId)
						local matchHint = entry.dialogueHint and tostring(m:GetAttribute("RaidDialogueSpeaker") or m:GetAttribute("RaidDialogueId") or ""):lower():find(entry.dialogueHint, 1, true)
						if matchId or matchHint or m:GetAttribute("StaticDisplayNPC") == true then
							for _, d in ipairs(m:GetDescendants()) do
								if d:IsA("ProximityPrompt") and d.Enabled then
									triggerPrompt(d)
									Movement.StatusText = ("%s: Talking to %s NPC..."):format(prefix, bossName)
									return
								end
							end
						end
					end
				end
			end
			Movement.StatusText = ("%s: Waiting %s NPC..."):format(prefix, bossName)
		end
	end

	-- ========================================================================
	-- MAIN HEARTBEAT & STEPPED LOOPS
	-- ========================================================================
	local function stepHeartbeat(dt)
		if not ClientCtx.isAlive() then return end
		if ClientCtx.AutoMission and type(ClientCtx.AutoMission.isControllingMovement) == "function" and ClientCtx.AutoMission.isControllingMovement() then
			Movement.CurrentTarget = nil
			Movement.ActivePrioSlot = 0
			Movement.ActivePrioMode = "Mission"
			Movement.StatusText = "Yielded to Auto Mission"
			return
		end
		local char, hrp, hum = Adapter.getLocalCharacter()
		if not char then return end
		local cdt = math.clamp(dt or 0.016, 0.002, 0.08)

		if Nav.isPaused() and (Cfg.flyEnabled or Cfg.speedEnabled or isAnyFarmEnabled()) then
			Movement.StatusText = "Server moved us, cooling down"
			return
		end

		-- Insta-Kill (ownership-gated): runs before farm priority so owned targets die instantly
		local killedNow = tryInstaKill(char, hrp.Position)
		if killedNow > 0 then
			Movement.StatusText = ("INSTA-KILL x%d"):format(killedNow)
		end

		-- Auto Backoff When Low HP: retreat underground and hold until comeback threshold
		if isAnyFarmEnabled() and Cfg.farmAutoBackoff then
			local hpPct = hum and (hum.Health / math.max(hum.MaxHealth, 1)) * 100 or 100
			local backoffAt = tonumber(Cfg.farmBackoffHpPct) or 35
			local comebackAt = math.max(tonumber(Cfg.farmComebackHpPct) or 70, backoffAt + 1)
			if not Movement._backoffActive then
				if hpPct <= backoffAt then
					Movement._backoffActive = true
					Movement.CurrentTarget = nil
				end
			elseif hpPct >= comebackAt then
				Movement._backoffActive = false
			end
			if Movement._backoffActive then
				holdUndergroundFloat(hrp, cdt, math.max(getUndergroundDepth(), 16))
				Movement.StatusText = ("BACKOFF: HP %d%% (resume at %d%%)"):format(math.floor(hpPct), math.floor(comebackAt))
				return
			end
		elseif Movement._backoffActive then
			Movement._backoffActive = false
		end

		-- Priority 1: Auto-Farm (Dedicated Auto Priority Farm OR Standalone Mob / Boss-Raid / Roam)
		if isAnyFarmEnabled() then
			local selBosses = Movement.normalizeMultiSelection(Cfg.farmSelectedBosses)
			local selMobs   = Movement.normalizeMultiSelection(Cfg.farmSelectedMobs)

			-- Finish a boss fight we are already in
			if Cfg.farmPriorityEnabled or Cfg.farmBossEnabled then
				local liveBoss = findActiveBossInArena(char, hrp.Position, selBosses)
				if liveBoss then
					local bHum = liveBoss:FindFirstChildOfClass("Humanoid")
					local bLabel = tostring(liveBoss:GetAttribute("NPCName") or liveBoss:GetAttribute("ModelName") or liveBoss.Name)
					Movement.ActivePrioSlot = Cfg.farmPriorityEnabled and 1 or 0
					Movement.ActivePrioMode = "Active Boss"
					Movement.StatusText = ("Boss Arena: %s (%d/%d)"):format(bLabel, bHum and math.floor(bHum.Health) or 0, bHum and math.floor(bHum.MaxHealth) or 0)
					engageTargetModel(char, hrp, hum, liveBoss, cdt)
					return
				end
			end

			local readyBoss, bossSkip = pickNextReadyBoss(char, selBosses)
			local hasSelectedMobs = Movement.countSelected(selMobs) > 0
			local matchedMob = hasSelectedMobs and findNearestMob(char, hrp.Position, selMobs) or nil
			local nearestMob = findNearestMob(char, hrp.Position, nil)

			local avail = {
				["Selected Boss"] = (readyBoss ~= nil),
				["Selected Mob"]  = hasSelectedMobs,
				["Nearest"]       = (nearestMob ~= nil),
				["Roam Farm"]     = true,
			}
			local slot, mode, tag = Movement.resolveActiveFarmMode(Cfg, avail)
			Movement.ActivePrioSlot = slot
			Movement.ActivePrioMode = mode

			if mode == "Selected Boss" and readyBoss then
				Movement.CurrentTarget = nil
				stepBossRaid(char, hrp, hum, readyBoss, cdt, tag .. " Boss")
				return
			elseif mode == "Selected Mob" then
				if matchedMob then
					Movement._mobDwellUntil = 0
					local mHrp = matchedMob:FindFirstChild("HumanoidRootPart")
					if mHrp then recordSeenMobPos(matchedMob, mHrp.Position) end
					local mHum = matchedMob:FindFirstChildOfClass("Humanoid")
					local mName = tostring(matchedMob:GetAttribute("NPCName") or matchedMob.Name)
					local cdNote = (Cfg.farmPriorityEnabled and bossSkip) and (" | " .. bossSkip) or ""
					Movement.StatusText = ("%s Mob: %s (%d/%d)%s"):format(tag, mName, mHum and math.floor(mHum.Health) or 0, mHum and math.floor(mHum.MaxHealth) or 0, cdNote)
					engageTargetModel(char, hrp, hum, matchedMob, cdt)
				else
					Movement.CurrentTarget = nil
					local wps = getMobZoneWaypoints(selMobs)
					if #wps > 0 then
						local idx = ((Movement._mobZoneIdx - 1) % #wps) + 1
						local arrived, dist = stepUndergroundGlide(hrp, wps[idx], cdt, nil)
						if arrived then
							local now = os.clock()
							if Movement._mobDwellUntil <= 0 then
								Movement._mobDwellUntil = now + 6.0
							elseif now >= Movement._mobDwellUntil then
								Movement._mobDwellUntil = 0
								Movement._mobZoneIdx = (idx % #wps) + 1
							end
							Movement.StatusText = ("%s Mob: Underground camp %d/%d (wait respawn)"):format(tag, idx, #wps)
						else
							Movement.StatusText = ("%s Mob: Underground to zone %d/%d (%dst)"):format(tag, idx, #wps, math.floor(dist))
						end
					else
						holdUndergroundFloat(hrp, cdt)
						Movement.StatusText = ("%s Mob: Underground float (waiting respawn)"):format(tag)
					end
				end
				return
			elseif mode == "Nearest" and nearestMob then
				local mHum = nearestMob:FindFirstChildOfClass("Humanoid")
				local mName = tostring(nearestMob:GetAttribute("NPCName") or nearestMob.Name)
				Movement.StatusText = ("%s Nearest: %s (%d/%d)"):format(tag, mName, mHum and math.floor(mHum.Health) or 0, mHum and math.floor(mHum.MaxHealth) or 0)
				engageTargetModel(char, hrp, hum, nearestMob, cdt)
				return
			elseif mode == "Roam Farm" then
				if nearestMob then
					Movement._roamDwellUntil = 0
					local mHum = nearestMob:FindFirstChildOfClass("Humanoid")
					local mName = tostring(nearestMob:GetAttribute("NPCName") or nearestMob.Name)
					Movement.StatusText = ("%s: %s (%d/%d)"):format(tag, mName, mHum and math.floor(mHum.Health) or 0, mHum and math.floor(mHum.MaxHealth) or 0)
					engageTargetModel(char, hrp, hum, nearestMob, cdt)
				else
					Movement.CurrentTarget = nil
					local wps = Movement.getRoamWaypoints()
					if #wps > 0 then
						local idx = ((Movement._roamIdx - 1) % #wps) + 1
						local arrived, dist = stepUndergroundGlide(hrp, wps[idx], cdt, nil)
						if arrived then
							local now = os.clock()
							if Movement._roamDwellUntil <= 0 then
								Movement._roamDwellUntil = now + 1.8
							elseif now >= Movement._roamDwellUntil then
								Movement._roamDwellUntil = 0
								Movement._roamIdx = (idx % #wps) + 1
							end
							Movement.StatusText = ("%s: Underground scan %d/%d"):format(tag, idx, #wps)
						else
							Movement.StatusText = ("%s: Underground patrol %d/%d (%dst)"):format(tag, idx, #wps, math.floor(dist))
						end
					else
						holdUndergroundFloat(hrp, cdt)
						Movement.StatusText = ("%s: Underground float"):format(tag)
					end
				end
				return
			else
				Movement.CurrentTarget = nil
				holdUndergroundFloat(hrp, cdt)
				local reason = bossSkip
					or (Cfg.farmBossEnabled and Movement.countSelected(selBosses) == 0 and "select a boss")
					or (Cfg.farmMobEnabled and Cfg.farmMobMode == "Selected Mob" and not hasSelectedMobs and "select a mob")
					or "waiting target"
				Movement.StatusText = "Underground float (" .. reason .. ")"
				return
			end
		else
			Movement.CurrentTarget = nil
			Movement.ActivePrioSlot = 0
			Movement.ActivePrioMode = "Off"
			Movement.StatusText = "Off"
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

			local budget = Nav.stepBudget(hrp, cdt, Cfg.flySpeed)
			hrp.AssemblyLinearVelocity = Vector3.zero
			hrp.AssemblyAngularVelocity = Vector3.zero
			if moveVec.Magnitude > 0.01 and not Nav.isPaused() then
				local step = moveVec.Unit * budget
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
				Nav.noteCommand(hrp)
			end
			return
		end

		-- Priority 3: High Speed
		if Cfg.speedEnabled then
			local def = Adapter.getDefenseState()
			if not (def.isStunned or def.inHitStun) then
				local moveDir = hum.MoveDirection
				local flat = Vector3.new(moveDir.X, 0, moveDir.Z)
				if flat.Magnitude > 0.05 then
					flat = flat.Unit
					local stepDist = Nav.stepBudget(hrp, cdt, Cfg.walkSpeed)
					if stepDist > 0 and not Nav.isPaused() then
						local hit = Workspace:Raycast(hrp.Position, flat * (stepDist + 1.8), makeWallRayParams())
						if hit then
							stepDist = math.max(0, hit.Distance - 1.8)
						end
						if stepDist > 0.001 then
							hrp.CFrame = hrp.CFrame + flat * stepDist
							Nav.noteCommand(hrp)
						end
					end
				end
			end
		end
	end

	local function stepStepped()
		if not ClientCtx.isAlive() then return end
		local char = LocalPlayer.Character
		if not char then return end
		local missionNoclip = ClientCtx.AutoMission and type(ClientCtx.AutoMission.needsNoclip) == "function" and ClientCtx.AutoMission.needsNoclip() or false
		local needNoclip = (Cfg.flyEnabled == true) or isAnyFarmEnabled() or missionNoclip
		if Nav.isPaused() then
			-- Cooldown after a server correction: collide again and let physics settle.
			setNoclip(char, false)
			return
		end
		if Nav.isWalking() then needNoclip = false end
		if (not needNoclip) and Movement._noclipActive then
			popToSurfaceIfUnderground(char)
		end
		setNoclip(char, needNoclip)
	end

	-- Shared safe physics & helper exports for 05d_auto_mission.lua
	Movement.resolveGroundSurfaceY     = resolveGroundSurfaceY
	Movement.resolveStandPoint         = resolveStandPoint
	Movement.getVoidFloorY             = getVoidFloorY
	Movement.stepUndergroundGlide      = stepUndergroundGlide
	Movement.holdUndergroundFloat      = holdUndergroundFloat
	Movement.popToSurfaceIfUnderground = popToSurfaceIfUnderground
	Movement.setNoclip                 = setNoclip
	Movement.tryAutoM1                 = tryAutoM1
	Movement.triggerPrompt             = triggerPrompt
	Movement.isInCombat                = isInCombat
	Movement.getCurrentWorld           = getCurrentWorld
	Movement.engageTargetModel         = engageTargetModel

	function Movement.start()
		if Movement.Running then return end
		Movement.Running = true
		cacheStreamedBossSpawners()
		ClientCtx.regConn(CollectionService:GetInstanceAddedSignal("BossSpawner"):Connect(function()
			if ClientCtx.isAlive() then cacheStreamedBossSpawners() end
		end))
		if BossHPEvent and BossHPEvent:IsA("RemoteEvent") then
			ClientCtx.regConn(BossHPEvent.OnClientEvent:Connect(function()
				if ClientCtx.isAlive() then
					Movement._activeBossUntil = os.clock() + 12.0
				end
			end))
		end
		ClientCtx.regConn(RunService.Heartbeat:Connect(stepHeartbeat))
		ClientCtx.regConn(RunService.Stepped:Connect(stepStepped))
		ClientCtx.regCleanup(function()
			Movement.Running = false
			Movement.CurrentTarget = nil
			if Movement._noclipActive then
				popToSurfaceIfUnderground(LocalPlayer.Character)
			end
			setNoclip(LocalPlayer.Character, false)
		end)
	end

	ClientCtx.Movement = Movement
end
