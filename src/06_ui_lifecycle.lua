-- ============================================================================
-- FLUFFY (DEMON HUNTER) — 06 MINIMAL UI, TELEMETRY LOGGER & LIFECYCLE
-- Everything (491 attacks, 29 VFX/projectiles, Auto-Feint, GB/Grab Dodge,
-- Weapon Reach Scaling, Velocity Prediction, Staff Guard, Anti-AFK) runs
-- built-in automatically; UI exposes only Auto-Parry, Hitbox Visualizer,
-- and Forensic Telemetry Logger.
-- ============================================================================
local DH = rawget(_G, "__DH_AP_NS")
assert(type(DH) == "table", "[DH_AP] 01_config.lua must load before 06_ui_lifecycle.lua")

local Players     = DH.Services.Players
local RunService  = DH.Services.RunService
local CoreGui     = DH.Services.CoreGui
local VirtualUser = DH.Services.VirtualUser
local LocalPlayer = DH.Services.LocalPlayer
local Cfg         = DH.Cfg
local Engine      = DH.Engine
local Catalogs    = DH.Catalogs

-- Count catalog totals once for UI summary
local nAttacks, nCounters, nNonThreats, nPackets = 0, 0, 0, 0
for _ in pairs(Catalogs.ATTACKS) do nAttacks += 1 end
for _ in pairs(Catalogs.COUNTER_STANCES) do nCounters += 1 end
for _ in pairs(Catalogs.NON_THREATS) do nNonThreats += 1 end
for _ in pairs(Catalogs.PACKETS) do nPackets += 1 end

-- ============================================================================
-- BUILT-IN STAFF GUARD (verified UserIds from ReplicatedStorage/Info/Perms.luau)
-- ============================================================================
local function checkStaffPlayer(plr)
	if not Cfg.staffGuardEnabled or not plr or plr == LocalPlayer then return end
	local role = DH.StaffUserIds[plr.UserId]
	if not role then return end
	DH.notify("Staff Guard Alert", ("%s (%s) detected in server!"):format(plr.Name, role), 8)
	if Cfg.staffGuardAction == "DisableAP" then
		Cfg.enabled = false
		DH.notify("Staff Guard", "Auto-Parry paused automatically.", 5)
	end
end

for _, plr in ipairs(Players:GetPlayers()) do
	checkStaffPlayer(plr)
end
DH.regConn(Players.PlayerAdded:Connect(function(plr)
	if DH.isAlive() then checkStaffPlayer(plr) end
end))

-- ============================================================================
-- BUILT-IN ANTI-AFK
-- ============================================================================
DH.regConn(LocalPlayer.Idled:Connect(function()
	if DH.isAlive() and Cfg.antiAfk then
		pcall(function()
			VirtualUser:CaptureController()
			VirtualUser:ClickButton2(Vector2.new())
		end)
	end
end))

-- ============================================================================
-- FLOATING COMPACT TELEMETRY HUD (toggled with Telemetry Logger)
-- ============================================================================
local hudGui, hudLabel
do
	local parentGui = CoreGui
	if type(gethui) == "function" then
		local ok, h = pcall(gethui)
		if ok and h then parentGui = h end
	elseif LocalPlayer:FindFirstChild("PlayerGui") then
		parentGui = LocalPlayer:FindFirstChild("PlayerGui")
	end

	hudGui = Instance.new("ScreenGui")
	hudGui.Name = "DH_AP_Hud"
	hudGui.ResetOnSpawn = false
	hudGui.IgnoreGuiInset = true
	hudGui:SetAttribute("FluffyOwner", "DemonHunter")

	local pill = Instance.new("Frame")
	pill.Name = "StatusPill"
	pill.Size = UDim2.fromOffset(440, 30)
	pill.Position = UDim2.new(0.5, -220, 0, 10)
	pill.BackgroundColor3 = Color3.fromRGB(16, 18, 26)
	pill.BackgroundTransparency = 0.16
	pill.BorderSizePixel = 0
	pill.Parent = hudGui
	Instance.new("UICorner", pill).CornerRadius = UDim.new(0, 8)
	local stroke = Instance.new("UIStroke", pill)
	stroke.Color = Color3.fromRGB(95, 165, 255)
	stroke.Thickness = 1.2

	hudLabel = Instance.new("TextLabel")
	hudLabel.Size = UDim2.fromScale(1, 1)
	hudLabel.BackgroundTransparency = 1
	hudLabel.Font = Enum.Font.GothamMedium
	hudLabel.TextSize = 12
	hudLabel.TextColor3 = Color3.fromRGB(235, 240, 255)
	hudLabel.Text = "Demon Hunter AP v" .. DH.Version .. " | Ready"
	hudLabel.Parent = pill

	hudGui.Enabled = Cfg.showParryHud
	hudGui.Parent = parentGui

	DH.regCleanup(function()
		if hudGui and hudGui.Parent then pcall(function() hudGui:Destroy() end) end
	end)

	local lastHudTick = 0
	DH.regConn(RunService.Heartbeat:Connect(function()
		if not DH.isAlive() or not hudGui then return end
		hudGui.Enabled = Cfg.showParryHud == true
		if not hudGui.Enabled then return end
		local now = os.clock()
		if now - lastHudTick < 0.12 then return end
		lastHudTick = now
		local st = Engine.Stats
		local pingMs = math.floor(DH.getPingSec() * 1000)
		local missN = #Engine.MissLog
		hudLabel.Text = ("DH AP %s | P:%d D:%d | Spark:%d/%d | Miss:%d | %dms | %s"):format(
			Cfg.enabled and "ON" or "OFF",
			st.parriesTriggered,
			st.dodgesTriggered,
			st.oracleParrySparks,
			st.oracleDodgeSmears,
			missN,
			pingMs,
			tostring(st.lastActionText):sub(1, 22)
		)
	end))
end

local function loadAddon(baseUrl, relPath)
	for attempt = 1, 3 do
		local okG, src = pcall(function() return game:HttpGet(baseUrl .. relPath) end)
		if okG and type(src) == "string" and #src >= 100 then
			local fn = loadstring(src)
			if type(fn) == "function" then
				local okR, mod = pcall(fn)
				if okR and type(mod) == "table" then
					return mod
				end
			end
		end
		if attempt < 3 then task.wait(1.2) end
	end
	return nil
end

-- ============================================================================
-- BEVERLYLIB (OBSIDIAN) WINDOW — 5 TABS + SAVEMANAGER / THEMEMANAGER CONFIG
-- ============================================================================
local function initUI()
	local base = "https://raw.githubusercontent.com/bevankeren/BeverlyLIB/refs/heads/main/"
	local Library = loadAddon(base, "Library.lua?v=b2dc65c")
	if not Library then
		warn("[DH_AP] Could not fetch BeverlyLIB; running headless.")
		return
	end
	DH.Library = Library

	local ThemeManager = loadAddon(base, "addons/ThemeManager.lua")
	local SaveManager  = loadAddon(base, "addons/SaveManager.lua")

	local Window = Library:CreateWindow({
		Title       = "Fluffy",
		Version     = "Demon Hunter",
		Badge       = "v" .. DH.Version,
		TabLayout   = "Top",
		ShowProfile = true,
		Username    = true,
		Footer      = ("PV%d | %d Attacks | %d VFX"):format(game.PlaceVersion, nAttacks, nPackets),
	})
	DH.Window = Window

	-- ------------------------------------------------------------------------
	-- TAB 1: AUTO-PARRY (all toggles default OFF on fresh exec)
	-- ------------------------------------------------------------------------
	local tabAP   = Window:AddTab("Auto-Parry", "shield")
	local leftAP  = tabAP:AddLeftGroupbox("Controls")
	local rightAP = tabAP:AddRightGroupbox("Telemetry & Miss Logger")

	leftAP:AddToggle("DH_Enabled", {
		Text = "Auto-Parry",
		Default = false,
		Callback = function(v) Cfg.enabled = v end,
	}):AddKeyPicker("DH_Key_AutoParry", {
		Default = "None",
		Mode = "Toggle",
		SyncToggleState = true,
		Text = "Auto-Parry",
	})
	leftAP:AddToggle("DH_TelemetryLogger", {
		Text = "Telemetry Logger & HUD",
		Default = false,
		Callback = function(v)
			Cfg.showParryHud = v
			Cfg.debugTelemetry = v
		end,
	}):AddKeyPicker("DH_Key_Telemetry", {
		Default = "None",
		Mode = "Toggle",
		SyncToggleState = true,
		Text = "Telemetry HUD",
	})
	leftAP:AddLabel(
		("Built-In Coverage:\n%d Moves | %d Counters | %d VFX/Proj\nAuto-Feint, GB/Grab Dodge & Ping Comp"):format(
			nAttacks, nCounters, nPackets
		),
		true
	)

	rightAP:AddButton({
		Text = "Copy Miss & Telemetry Log",
		Func = function()
			local reportText = Engine.exportForensicReport()
			local jsonText = Engine.exportTelemetryJson()
			local copied, saved = false, false
			if type(setclipboard) == "function" then
				copied = pcall(setclipboard, reportText)
			end
			if type(writefile) == "function" then
				saved = pcall(writefile, "dh_ap_telemetry.json", jsonText)
			end
			local note = (copied and "Copied report to clipboard" or "Saved log")
				.. (saved and " + dh_ap_telemetry.json" or "")
			DH.notify("Forensic Log Ready", note, 4)
		end,
	})
	rightAP:AddButton({
		Text = "Clear Telemetry Log",
		Func = function()
			Engine.resetStats()
			DH.notify("Telemetry Cleared", "Stats & miss log reset.", 3)
		end,
	})

	-- ------------------------------------------------------------------------
	-- TAB 2: AUTO-FARM (Standalone Mob / Boss-Raid / Roam + Dedicated Priority Farm)
	-- ------------------------------------------------------------------------
	local Movement   = DH.Movement
	local prioModes  = (Movement and Movement.PRIO_MODES) or { "Selected Boss", "Selected Mob", "Nearest", "Roam Farm", "None" }
	local bossValues = (Movement and Movement.BOSS_ORDER) or { "Rui" }
	local mobValues  = (Movement and Movement.MOB_ORDER) or { "Spider Demon", "Savage Demon", "Demon NPC (Any)" }

	local tabFarm     = Window:AddTab("Auto-Farm", "swords")
	local leftSolo    = tabFarm:AddLeftGroupbox("Standalone Auto-Farm")
	local rightPrio   = tabFarm:AddRightGroupbox("Auto Priority Farm")
	local leftAttach  = tabFarm:AddRightGroupbox("Attach & Combat")

	leftSolo:AddToggle("DH_FarmMob", {
		Text = "Auto-Farm Mob",
		Default = false,
		Tooltip = "Standalone mob farm without Priority (Nearest or Selected Mobs)",
		Callback = function(v) Cfg.farmMobEnabled = v end,
	}):AddKeyPicker("DH_Key_FarmMob", {
		Default = "None",
		Mode = "Toggle",
		SyncToggleState = true,
		Text = "Auto-Farm Mob",
	})
	leftSolo:AddDropdown("DH_FarmMobMode", {
		Text = "Mob Mode",
		Values = { "Nearest", "Selected Mob" },
		Default = Cfg.farmMobMode,
		Callback = function(v) Cfg.farmMobMode = v end,
	})
	leftSolo:AddDropdown("DH_SelectedMobs", {
		Text = "Selected Mobs",
		Values = mobValues,
		Default = {},
		Multi = true,
		Searchable = true,
		MaxVisibleDropdownItems = 6,
		Tooltip = "Pick 1 or more mobs (used by Standalone Selected Mob & Priority Farm)",
		Callback = function(val)
			Cfg.farmSelectedMobs = Movement and Movement.normalizeMultiSelection(val) or {}
		end,
	})
	leftSolo:AddDivider()
	leftSolo:AddToggle("DH_FarmBoss", {
		Text = "Auto Boss / Raid",
		Default = false,
		Tooltip = "Standalone Boss & Raid Ring farm (underground Join Raid + Force Start)",
		Callback = function(v) Cfg.farmBossEnabled = v end,
	}):AddKeyPicker("DH_Key_FarmBoss", {
		Default = "None",
		Mode = "Toggle",
		SyncToggleState = true,
		Text = "Auto Boss / Raid",
	})
	leftSolo:AddDropdown("DH_SelectedBosses", {
		Text = "Selected Bosses",
		Values = bossValues,
		Default = {},
		Multi = true,
		Searchable = true,
		MaxVisibleDropdownItems = 6,
		Tooltip = "Pick 1 or more bosses (used by Standalone Auto Boss & Priority Farm)",
		Callback = function(val)
			Cfg.farmSelectedBosses = Movement and Movement.normalizeMultiSelection(val) or {}
		end,
	})
	leftSolo:AddDivider()
	leftSolo:AddToggle("DH_FarmRoam", {
		Text = "Auto Roam Farm",
		Default = false,
		Tooltip = "Standalone underground patrol across map waypoints -> engage on stream-in",
		Callback = function(v) Cfg.farmRoamEnabled = v end,
	}):AddKeyPicker("DH_Key_FarmRoam", {
		Default = "None",
		Mode = "Toggle",
		SyncToggleState = true,
		Text = "Auto Roam Farm",
	})

	leftAttach:AddToggle("DH_FarmM1", {
		Text = "Auto M1 Attack",
		Default = false,
		Tooltip = "Equips Combat & swings M1 while attached (yields during Auto-Parry)",
		Callback = function(v) Cfg.farmAutoM1 = v end,
	}):AddKeyPicker("DH_Key_FarmM1", {
		Default = "None",
		Mode = "Toggle",
		SyncToggleState = true,
		Text = "Auto M1 Attack",
	})
	leftAttach:AddDropdown("DH_FarmMode", {
		Text = "Attach Mode",
		Values = { "Below", "Behind", "Above", "Orbit" },
		Default = Cfg.farmMode,
		Callback = function(v) Cfg.farmMode = v end,
	})
	leftAttach:AddSlider("DH_FarmDist", {
		Text = "Attach Distance",
		Default = Cfg.farmDist,
		Min = 9,
		Max = 16,
		Rounding = 1,
		Suffix = " st",
		Callback = function(v) Cfg.farmDist = v end,
	})
	leftAttach:AddToggle("DH_FarmBackoff", {
		Text = "Auto Backoff When Low",
		Default = Cfg.farmAutoBackoff,
		Tooltip = "Retreat underground below Backoff HP and resume farm at Comeback HP",
		Callback = function(v) Cfg.farmAutoBackoff = v end,
	})
	leftAttach:AddSlider("DH_BackoffHp", {
		Text = "Backoff HP %",
		Default = Cfg.farmBackoffHpPct,
		Min = 5,
		Max = 90,
		Rounding = 0,
		Suffix = "%",
		Callback = function(v) Cfg.farmBackoffHpPct = v end,
	})
	leftAttach:AddSlider("DH_ComebackHp", {
		Text = "Comeback HP %",
		Default = Cfg.farmComebackHpPct,
		Min = 10,
		Max = 100,
		Rounding = 0,
		Suffix = "%",
		Callback = function(v) Cfg.farmComebackHpPct = math.max(v, (Cfg.farmBackoffHpPct or 35) + 1) end,
	})
	leftAttach:AddToggle("DH_InstaKill", {
		Text = "Insta-Kill (Owned)",
		Default = Cfg.instaKillEnabled,
		Tooltip = "Kills targets within radius only when this client holds their network ownership",
		Callback = function(v) Cfg.instaKillEnabled = v end,
	}):AddKeyPicker("DH_Key_InstaKill", {
		Default = "None",
		Mode = "Toggle",
		SyncToggleState = true,
		Text = "Insta-Kill (Owned)",
	})
	leftAttach:AddSlider("DH_InstaKillRadius", {
		Text = "Insta-Kill Radius",
		Default = Cfg.instaKillRadius,
		Min = 10,
		Max = 200,
		Rounding = 0,
		Suffix = " st",
		Callback = function(v) Cfg.instaKillRadius = v end,
	})
	leftAttach:AddSlider("DH_InstaKillHp", {
		Text = "Insta-Kill HP Threshold",
		Default = Cfg.instaKillHpPct,
		Min = 5,
		Max = 100,
		Rounding = 0,
		Suffix = "%",
		Callback = function(v) Cfg.instaKillHpPct = v end,
	})
	leftAttach:AddSlider("DH_OrbitSpd", {
		Text = "Orbit Speed",
		Default = Cfg.farmOrbitSpeed,
		Min = 1,
		Max = 8,
		Rounding = 1,
		Callback = function(v) Cfg.farmOrbitSpeed = v end,
	})
	leftAttach:AddSlider("DH_TravelSpd", {
		Text = "Tween Speed",
		Default = Cfg.farmTravelSpeed,
		Min = 80,
		Max = 320,
		Rounding = 0,
		Suffix = " st/s",
		Callback = function(v) Cfg.farmTravelSpeed = v end,
	})
	leftAttach:AddDropdown("DH_FarmTarget", {
		Text = "Target Filter",
		Values = { "HostileNPC", "AllCombatNPC" },
		Default = Cfg.farmTargetMode,
		Callback = function(v) Cfg.farmTargetMode = v end,
	})

	rightPrio:AddToggle("DH_FarmPriority", {
		Text = "Auto Priority Farm",
		Default = false,
		Tooltip = "1 toggle to run Priority 1 -> 4 automatically (overrides standalone toggles while ON)",
		Callback = function(v) Cfg.farmPriorityEnabled = v end,
	}):AddKeyPicker("DH_Key_FarmPriority", {
		Default = "None",
		Mode = "Toggle",
		SyncToggleState = true,
		Text = "Auto Priority Farm",
	})
	rightPrio:AddDropdown("DH_Prio1", {
		Text = "Priority 1",
		Values = prioModes,
		Default = Cfg.farmPrio1,
		Callback = function(v) Cfg.farmPrio1 = v end,
	})
	rightPrio:AddDropdown("DH_Prio2", {
		Text = "Priority 2",
		Values = prioModes,
		Default = Cfg.farmPrio2,
		Callback = function(v) Cfg.farmPrio2 = v end,
	})
	rightPrio:AddDropdown("DH_Prio3", {
		Text = "Priority 3",
		Values = prioModes,
		Default = Cfg.farmPrio3,
		Callback = function(v) Cfg.farmPrio3 = v end,
	})
	rightPrio:AddDropdown("DH_Prio4", {
		Text = "Priority 4",
		Values = prioModes,
		Default = Cfg.farmPrio4,
		Callback = function(v) Cfg.farmPrio4 = v end,
	})
	rightPrio:AddDivider()
	local lblFarmStatus = rightPrio:AddLabel("Status: Off", true)

	local lastFarmLblTick = 0
	DH.regConn(RunService.Heartbeat:Connect(function()
		if not DH.isAlive() or not Movement or not lblFarmStatus then return end
		local now = os.clock()
		if now - lastFarmLblTick < 0.25 then return end
		lastFarmLblTick = now
		pcall(function()
			lblFarmStatus:SetText("Status: " .. tostring(Movement.StatusText or "Idle"))
		end)
	end))

	-- ------------------------------------------------------------------------
	-- TAB 3: AUTO MISSION (Cross-Server Autoload-Safe Mission Runner)
	-- ------------------------------------------------------------------------
	local AutoMission  = DH.AutoMission
	local tabMission   = Window:AddTab("Mission", "compass")
	local leftMission  = tabMission:AddLeftGroupbox("Auto Mission")
	local rightMission = tabMission:AddRightGroupbox("Status & Controls")

	leftMission:AddToggle("DH_AutoMission", {
		Text = "Auto Mission",
		Default = false,
		Tooltip = "Full auto mission loop (queue at night, solve objectives, autoload-safe across teleports)",
		Callback = function(v) Cfg.autoMissionEnabled = v end,
	}):AddKeyPicker("DH_Key_AutoMission", {
		Default = "None",
		Mode = "Toggle",
		SyncToggleState = true,
		Text = "Auto Mission",
	})
	leftMission:AddToggle("DH_MissionAutoQueue", {
		Text = "Auto Queue (Crow)",
		Default = true,
		Tooltip = "Automatically calls Crow & confirms Mission popup at night in overworld",
		Callback = function(v) Cfg.missionAutoQueue = v end,
	})
	leftMission:AddToggle("DH_MissionAutoAttack", {
		Text = "Auto Attack Targets",
		Default = true,
		Tooltip = "Equips Combat & M1s mission NPCs / Totems (yields to Auto-Parry)",
		Callback = function(v) Cfg.missionAutoAttack = v end,
	})
	leftMission:AddToggle("DH_MissionUnderground", {
		Text = "Underground Transit",
		Default = true,
		Tooltip = "Travels underground between markers & attaches below mission enemies",
		Callback = function(v) Cfg.missionUseUnderground = v end,
	})
	leftMission:AddToggle("DH_MissionHideWait", {
		Text = "Hide Underground While Waiting",
		Default = true,
		Tooltip = "Stays underground in hostile overworlds while waiting for night/queue so mobs cannot combat-tag you",
		Callback = function(v) Cfg.missionHideWhileWait = v end,
	})
	leftMission:AddToggle("DH_MissionAutoSkip", {
		Text = "Auto Skip Loading Screen",
		Default = true,
		Tooltip = "Automatically clicks Skip on LoadingScreen during autoload server hops",
		Callback = function(v) Cfg.missionAutoSkipLoad = v end,
	})
	leftMission:AddToggle("DH_MissionAutoUnstuck", {
		Text = "Auto Unstuck NPC Watchdog",
		Default = true,
		Tooltip = "Fires UnstuckNPCEvent & refreshes checkpoints if mission progress stalls",
		Callback = function(v) Cfg.missionAutoUnstuck = v end,
	})

	local lblMissionStatus = rightMission:AddLabel("Status: Off", true)
	local lblMissionMode   = rightMission:AddLabel("Mode: -", true)
	rightMission:AddDivider()
	rightMission:AddButton({
		Text = "Queue Mission Now",
		Func = function()
			if AutoMission and AutoMission.triggerQueueNow() then
				DH.notify("Auto Mission", "Called Crow / Mission Queue.", 3)
			end
		end,
	})
	rightMission:AddButton({
		Text = "Unstuck Mission NPC",
		Func = function()
			if AutoMission and AutoMission.triggerUnstuckNow() then
				DH.notify("Auto Mission", "Sent UnstuckNPCEvent to server.", 3)
			end
		end,
	})
	rightMission:AddLabel(
		"Autoload Tip:\nEnable Auto Mission + Save Config -> Set as Autoload.\nPut loader.lua in your executor autoexec folder.",
		true
	)

	local lastMissionLblTick = 0
	DH.regConn(RunService.Heartbeat:Connect(function()
		if not DH.isAlive() or not AutoMission or not lblMissionStatus then return end
		local now = os.clock()
		if now - lastMissionLblTick < 0.25 then return end
		lastMissionLblTick = now
		pcall(function()
			lblMissionStatus:SetText("Status: " .. tostring(AutoMission.StatusText or "Off"))
			local gm = (AutoMission.ActiveGamemode ~= "" and AutoMission.ActiveGamemode) or "-"
			lblMissionMode:SetText(("Gamemode: %s | Phase: %s"):format(gm, tostring(AutoMission.Phase or "Off")))
		end)
	end))

	-- ------------------------------------------------------------------------
	-- TAB 4: VISUAL (ESP & Combat Hitbox Visualizer — all OFF by default)
	-- ------------------------------------------------------------------------
	local tabVisual   = Window:AddTab("Visual", "eye")
	local leftVisual  = tabVisual:AddLeftGroupbox("ESP")
	local rightVisual = tabVisual:AddRightGroupbox("Combat Visuals")

	leftVisual:AddToggle("DH_EspPlayers", {
		Text = "Player ESP",
		Default = false,
		Callback = function(v) Cfg.espPlayers = v end,
	}):AddKeyPicker("DH_Key_EspPlayers", {
		Default = "None",
		Mode = "Toggle",
		SyncToggleState = true,
		Text = "Player ESP",
	})
	leftVisual:AddToggle("DH_EspNpcs", {
		Text = "NPC / Boss ESP",
		Default = false,
		Callback = function(v) Cfg.espNpcs = v end,
	}):AddKeyPicker("DH_Key_EspNpcs", {
		Default = "None",
		Mode = "Toggle",
		SyncToggleState = true,
		Text = "NPC / Boss ESP",
	})
	rightVisual:AddToggle("DH_Hitbox3D", {
		Text = "Hitbox Visualizer (3D)",
		Default = false,
		Callback = function(v) Cfg.showHitbox3D = v end,
	}):AddKeyPicker("DH_Key_Hitbox3D", {
		Default = "None",
		Mode = "Toggle",
		SyncToggleState = true,
		Text = "Hitbox 3D",
	})

	-- ------------------------------------------------------------------------
	-- TAB 4: MOVEMENT (Fly & High Speed — separate from Auto-Farm)
	-- ------------------------------------------------------------------------
	local tabMove   = Window:AddTab("Movement", "zap")
	local leftMove  = tabMove:AddLeftGroupbox("Fly")
	local rightMove = tabMove:AddRightGroupbox("High Speed")

	leftMove:AddToggle("DH_Fly", {
		Text = "Fly (WASD + Space/Ctrl)",
		Default = false,
		Callback = function(v) Cfg.flyEnabled = v end,
	}):AddKeyPicker("DH_Key_Fly", {
		Default = "None",
		Mode = "Toggle",
		SyncToggleState = true,
		Text = "Fly",
	})
	leftMove:AddSlider("DH_FlySpeed", {
		Text = "Fly Speed",
		Default = Cfg.flySpeed,
		Min = 30,
		Max = 350,
		Rounding = 0,
		Suffix = " st/s",
		Callback = function(v) Cfg.flySpeed = v end,
	})
	rightMove:AddToggle("DH_Speed", {
		Text = "High Speed",
		Default = false,
		Callback = function(v) Cfg.speedEnabled = v end,
	}):AddKeyPicker("DH_Key_Speed", {
		Default = "None",
		Mode = "Toggle",
		SyncToggleState = true,
		Text = "High Speed",
	})
	rightMove:AddSlider("DH_WalkSpeed", {
		Text = "Walk Speed",
		Default = Cfg.walkSpeed,
		Min = 24,
		Max = 220,
		Rounding = 0,
		Suffix = " st/s",
		Callback = function(v) Cfg.walkSpeed = v end,
	})

	-- ------------------------------------------------------------------------
	-- TAB 5: CONFIG (BeverlyLIB SaveManager + ThemeManager + Menu Controls)
	-- ------------------------------------------------------------------------
	local tabConfig = Window:AddTab("Config", "settings")
	local menuBox   = tabConfig:AddLeftGroupbox("Menu")

	if Library.KeybindFrame then
		Library.KeybindFrame.Visible = false
	end
	menuBox:AddToggle("DH_ShowKeybinds", {
		Text = "Show Keybind List",
		Default = false,
		Callback = function(v)
			if Library.KeybindFrame then
				Library.KeybindFrame.Visible = v
			end
		end,
	})
	menuBox:AddLabel("Menu bind"):AddKeyPicker("MenuKeybind", {
		Default = "RightShift",
		NoUI = true,
		Text = "Menu keybind",
	})
	if Library.Options and Library.Options.MenuKeybind then
		Library.ToggleKeybind = Library.Options.MenuKeybind
	end
	menuBox:AddButton({
		Text = "Unload Script",
		Func = function()
			if type(DH.Unload) == "function" then DH.Unload() end
		end,
	})

	if ThemeManager then
		pcall(function()
			ThemeManager:SetLibrary(Library)
			ThemeManager:SetFolder("Fluffy")
			ThemeManager:ApplyToTab(tabConfig)
		end)
	end
	if SaveManager then
		pcall(function()
			SaveManager:SetLibrary(Library)
			SaveManager:IgnoreThemeSettings()
			SaveManager:SetIgnoreIndexes({ "MenuKeybind" })
			SaveManager:SetFolder("Fluffy/demon-hunter")
			SaveManager:BuildConfigSection(tabConfig)
			SaveManager:LoadAutoloadConfig()
		end)
	end
	DH.SaveManager  = SaveManager
	DH.ThemeManager = ThemeManager

	DH.regCleanup(function()
		pcall(function() Library:Unload() end)
	end)
end

-- ============================================================================
-- UNLOAD HANDLER & PUBLIC API EXPORT
-- ============================================================================
function DH.Unload()
	if DH.Unloaded then return end
	DH.Unloading = true
	DH.Unloaded = true
	for _, th in ipairs(DH.Threads) do pcall(task.cancel, th) end
	for _, fn in ipairs(DH.Cleanups) do pcall(fn) end
	for _, conn in ipairs(DH.Connections) do pcall(function() conn:Disconnect() end) end
	table.clear(DH.Threads)
	table.clear(DH.Cleanups)
	table.clear(DH.Connections)
end

-- Expose clean SiL & debug handle on _G.DH_AP
_G.DH_AP = {
	Version    = DH.Version,
	Config     = DH.Cfg,
	Physics    = DH.Physics,
	Adapter    = DH.Adapter,
	Catalogs   = DH.Catalogs,
	Geometry   = DH.Geometry,
	Engine      = DH.Engine,
	ESP         = DH.ESP,
	Movement    = DH.Movement,
	AutoMission = DH.AutoMission,
	Stats       = DH.Engine.Stats,
	Unload     = DH.Unload,
	SetSiLMode = function(enabled, stationaryDodge)
		DH.SiLMode = enabled == true
		DH.SiLStationaryDodge = stationaryDodge == true
	end,
	Counts     = {
		attacks    = nAttacks,
		counters   = nCounters,
		nonThreats = nNonThreats,
		packets    = nPackets,
	},
}

-- Start engine, ESP & movement immediately, then load UI asynchronously so Auto-Parry is active on frame 1!
Engine.start()
if DH.ESP then DH.ESP.start() end
if DH.Movement then DH.Movement.start() end
if DH.AutoMission then DH.AutoMission.start() end
task.spawn(initUI)
DH.notify("Demon Hunter AP v" .. DH.Version, ("Loaded (%d Attacks, %d VFX)"):format(nAttacks, nPackets), 4)
