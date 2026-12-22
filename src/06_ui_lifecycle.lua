-- ============================================================================
-- FLUFFY (DEMON HUNTER) - 06 UI, TELEMETRY HUD & LIFECYCLE
-- Everything (491 attacks, 29 VFX/projectiles, auto-feint, GB/Grab dodge, reach
-- scaling, velocity prediction, staff guard, anti-AFK) runs built-in. The UI
-- exposes Auto-Parry, the farm/mission toggles, hitbox visualizer and telemetry.
-- House UI: BeverlyLIB 326e5a3, Side layout, 172px sidebar, 740x540, r=10.
-- ============================================================================
local ClientCtx = rawget(_G, "__ClientCtxNS")
assert(type(ClientCtx) == "table", "[DH_AP] 01_config.lua must load before 06_ui_lifecycle.lua")

local Players     = ClientCtx.Services.Players
local RunService  = ClientCtx.Services.RunService
local CoreGui     = ClientCtx.Services.CoreGui
local VirtualUser = ClientCtx.Services.VirtualUser
local LocalPlayer = ClientCtx.Services.LocalPlayer
local Cfg         = ClientCtx.Cfg
local Engine      = ClientCtx.Engine
local Catalogs    = ClientCtx.Catalogs

-- Catalog totals for the UI summary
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
	local role = ClientCtx.StaffUserIds[plr.UserId]
	if not role then return end
	ClientCtx.notify("Staff Guard Alert", ("%s (%s) detected in server"):format(plr.Name, role), 8)
	if Cfg.staffGuardAction == "DisableAP" then
		Cfg.enabled = false
		ClientCtx.notify("Staff Guard", "Auto-Parry paused automatically.", 5)
	end
end

for _, plr in ipairs(Players:GetPlayers()) do
	checkStaffPlayer(plr)
end
ClientCtx.regConn(Players.PlayerAdded:Connect(function(plr)
	if ClientCtx.isAlive() then checkStaffPlayer(plr) end
end))

-- ============================================================================
-- SAFE ANTI-AFK (VirtualUser only; LocalPlayer.Idled is never touched)
-- ============================================================================
do
	local lastPoke = os.clock()
	ClientCtx.regConn(RunService.Heartbeat:Connect(function()
		if not ClientCtx.isAlive() or not Cfg.antiAfk then return end
		if os.clock() - lastPoke < 240 then return end
		lastPoke = os.clock()
		pcall(function()
			VirtualUser:CaptureController()
			VirtualUser:ClickButton2(Vector2.new())
		end)
	end))
end

-- ============================================================================
-- FLOATING TELEMETRY HUD (Dusty Rose, toggled with the telemetry logger)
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
	hudGui.Name = "FluffyHud"
	hudGui.ResetOnSpawn = false
	hudGui.IgnoreGuiInset = true
	hudGui:SetAttribute("FluffyOwner", "DemonHunter")

	local pill = Instance.new("Frame")
	pill.Name = "StatusPill"
	pill.Size = UDim2.fromOffset(440, 30)
	pill.Position = UDim2.new(0.5, -220, 0, 10)
	pill.BackgroundColor3 = Color3.fromRGB(20, 16, 17)
	pill.BackgroundTransparency = 0.12
	pill.BorderSizePixel = 0
	pill.Parent = hudGui
	Instance.new("UICorner", pill).CornerRadius = UDim.new(0, 15)

	hudLabel = Instance.new("TextLabel")
	hudLabel.Size = UDim2.fromScale(1, 1)
	hudLabel.BackgroundTransparency = 1
	hudLabel.Font = Enum.Font.GothamMedium
	hudLabel.TextSize = 12
	hudLabel.TextColor3 = Color3.fromRGB(245, 236, 238)
	pill.BackgroundColor3 = Color3.fromRGB(20, 16, 17)
	hudLabel.Text = "Demon Hunter AP v" .. ClientCtx.Version .. " | Ready"
	hudLabel.Parent = pill

	hudGui.Enabled = Cfg.showParryHud
	hudGui.Parent = parentGui

	ClientCtx.regCleanup(function()
		if hudGui and hudGui.Parent then pcall(function() hudGui:Destroy() end) end
	end)

	local lastHudTick = 0
	ClientCtx.regConn(RunService.Heartbeat:Connect(function()
		if not ClientCtx.isAlive() or not hudGui then return end
		hudGui.Enabled = Cfg.showParryHud == true
		if not hudGui.Enabled then return end
		local now = os.clock()
		if now - lastHudTick < 0.12 then return end
		lastHudTick = now
		local st = Engine.Stats
		local pingMs = math.floor(ClientCtx.getPingSec() * 1000)
		hudLabel.Text = ("DH %s, P:%d D:%d, spark %d/%d, miss %d, %dms, %s"):format(
			Cfg.enabled and "ON" or "OFF",
			st.parriesTriggered,
			st.dodgesTriggered,
			st.oracleParrySparks,
			st.oracleDodgeSmears,
			#Engine.MissLog,
			pingMs,
			tostring(st.lastActionText):sub(1, 22)
		)
	end))
end

-- ============================================================================
-- BRAND LOGO: the 256px Fluffy fox (eldforge assets/fluffy-logo-ui.png, sha256 a15c144f...),
-- fetched from a pinned commit, checked by size and PNG header, cached as a flat file.
-- ============================================================================
local LOGO = {
	bytes = 49117,
	cache = "FluffyBrandLogo-a15c144f.png",
	urls  = {
		"https://raw.githubusercontent.com/bevankeren/eldforge/0ce81e9ee657f33877535393d9afea2d5c2f7ffb/assets/fluffy-logo-ui.png",
		"https://raw.githubusercontent.com/bevankeren/eldforge/refs/heads/main/assets/fluffy-logo-ui.png",
	},
}

local function validLogo(data)
	return type(data) == "string" and #data == LOGO.bytes and data:sub(1, 8) == "\137PNG\r\n\26\n"
end

local function resolveBrandLogo()
	if ClientCtx.__brandLogoResolved then
		return ClientCtx.__brandLogo
	end
	ClientCtx.__brandLogoResolved = true
	-- Executor functions live in the script environment, not in _G: rawget(_G, ...) never finds them.
	local register = (type(getcustomasset) == "function" and getcustomasset)
		or (type(getsynasset) == "function" and getsynasset)
		or nil
	if not register or type(readfile) ~= "function" or type(writefile) ~= "function" then
		ClientCtx.BrandLogoState = "no custom assets"
		return nil
	end

	local okRead, cached = pcall(readfile, LOGO.cache)
	if not (okRead and validLogo(cached)) then
		cached = nil
		for _, url in ipairs(LOGO.urls) do
			local okGet, body = pcall(function() return game:HttpGet(url) end)
			if okGet and validLogo(body) then
				cached = body
				break
			end
		end
		if not cached then
			ClientCtx.BrandLogoState = "download failed"
			return nil
		end
		pcall(writefile, LOGO.cache, cached)
	end

	local okAsset, asset = pcall(register, LOGO.cache)
	if okAsset and type(asset) == "string" and asset ~= "" then
		ClientCtx.__brandLogo = asset
		ClientCtx.BrandLogoState = "ready"
		return asset
	end
	ClientCtx.BrandLogoState = "register failed"
	return nil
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
-- WINDOW & MODULES
-- ============================================================================
local function initUI()
	local LIB_REV = "326e5a3"
	local LIB_PIN = "https://raw.githubusercontent.com/bevankeren/BeverlyLIB/" .. LIB_REV .. "/"
	local LIB_REPO = "https://raw.githubusercontent.com/bevankeren/BeverlyLIB/refs/heads/main/"

	local Library = loadAddon(LIB_PIN, "Library.lua") or loadAddon(LIB_REPO, "Library.lua")
	if not Library then
		warn("[DH_AP] Could not fetch BeverlyLIB; running headless.")
		return
	end
	ClientCtx.Library = Library

	local ThemeManager = loadAddon(LIB_PIN, "addons/ThemeManager.lua")
	local SaveManager  = loadAddon(LIB_PIN, "addons/SaveManager.lua")
	local brandLogo    = resolveBrandLogo()

	local Window = Library:CreateWindow({
		Title                  = "Fluffy",
		Version                = "Demon Hunter",
		Icon                   = brandLogo,
		Badge                  = "v" .. ClientCtx.Version,
		TabLayout              = "Side",
		SideTabsWidth          = 172,
		Size                   = UDim2.fromOffset(740, 540),
		CornerRadius           = 10,
		IconRail               = false,
		ExpandIconRail         = false,
		ModuleAccents          = false,
		AdaptiveColumns        = true,
		ShowProfile            = true,
		Username               = true,
		ScriptStatus           = false,
		GlobalSearch           = true,
		Center                 = true,
		AutoShow               = true,
		Resizable              = true,
		ToggleKeybind          = Enum.KeyCode.RightShift,
		Animations             = {
			ToggleWindow = true,
			TabSwitch    = true,
			Groupbox     = true,
			Dropdown     = true,
			KeyPicker    = true,
			ScriptPulse  = false,
		},
	})
	ClientCtx.Window = Window

	if Library.ScreenGui then
		pcall(function() Library.ScreenGui:SetAttribute("FluffyOwner", "DemonHunter") end)
	end
	if Library.OverlayScreenGui then
		pcall(function() Library.OverlayScreenGui:SetAttribute("FluffyOwner", "DemonHunter") end)
	end
	if type(Window.SetProfile) == "function" then
		pcall(Window.SetProfile, Window, { Name = LocalPlayer.DisplayName, Game = "Demon Hunter" })
	end

	local catMain  = Window:AddCategory({ Name = "Main",  Order = 1 })
	local catOther = Window:AddCategory({ Name = "Other", Order = 2 })

	Window:AddHomeTemplate({
		Name     = "Home",
		Icon     = "home",
		Order    = 0,
		Category = catMain,
		Version  = "v" .. ClientCtx.Version,
		Edition  = "Premium",
		Stats    = false,
		Changes  = {
			"Pathfinding walker with stuck recovery",
			"Speed governor, backs off when the server pulls you back",
			"Parry learns hit timing from real outcomes",
			"Keeps the dash for unblockables, holds facing on parried hits",
			"Crow and prop missions move at legit speeds",
			("%d moves, %d counters, %d VFX"):format(nAttacks, nCounters, nPackets),
		},
	})

	local modParry    = catMain:AddTab({ Name = "Parry",    Icon = "shield" })
	local modFarm     = catMain:AddTab({ Name = "Farm",     Icon = "swords" })
	local modMission  = catMain:AddTab({ Name = "Mission",  Icon = "compass" })
	local modVisual   = catMain:AddTab({ Name = "Visual",   Icon = "eye" })
	local modMove     = catMain:AddTab({ Name = "Movement", Icon = "zap" })
	local modSettings = catOther:AddTab({ Name = "Settings", Icon = "settings" })

	local ui = {}
	ClientCtx.UI = ui

	-- // PARRY \\ --
	do
		local tab = modParry:AddSubTab("Parry", "shield", "Auto-parry, hitbox visualizer and logger")
		local gbL = tab:AddGroupbox({ Side = "Left",  Name = "Controls",  IconName = "shield" })
		local gbR = tab:AddGroupbox({ Side = "Right", Name = "Logger", IconName = "activity" })

		local tgParry = gbL:AddToggle("DH_Enabled", {
			Text = "Auto-Parry", Default = false,
			Callback = function(v) Cfg.enabled = v end,
		})
		tgParry:AddKeyPicker("DH_Key_AutoParry", { Default = "None", Mode = "Toggle", SyncToggleState = true, Text = "Auto-Parry" })
		ui.pillParry = gbL:AddStatusPill("Parry", "off", false)

		gbL:AddToggle("DH_TelemetryLogger", {
			Text = "Logger & HUD", Default = false,
			Callback = function(v)
				Cfg.showParryHud = v
				Cfg.debugTelemetry = v
			end,
		}):AddKeyPicker("DH_Key_Telemetry", { Default = "None", Mode = "Toggle", SyncToggleState = true, Text = "Logger HUD" })
		gbL:AddToggle("DH_Hitbox3D", {
			Text = "Hitbox Visualizer", Default = false,
			Callback = function(v) Cfg.showHitbox3D = v end,
		}):AddKeyPicker("DH_Key_Hitbox3D", { Default = "None", Mode = "Toggle", SyncToggleState = true, Text = "Hitbox 3D" })

		ui.lblParry = gbR:AddLabel("0 parries, 0 dodges", true)
		gbR:AddButton({
			Text = "Copy Forensic Log",
			Func = function()
				local copied = false
				if type(setclipboard) == "function" then
					copied = pcall(setclipboard, Engine.exportForensicReport())
				end
				ClientCtx.notify("Forensic Log", copied and "Copied to clipboard" or "Clipboard unavailable", 3)
			end,
		})
		gbR:AddButton({
			Text = "Clear Log", Risky = true,
			Func = function()
				Engine.resetStats()
				ClientCtx.ParryCal.reset()
				ClientCtx.notify("Logger", "Stats, miss log and learned timings reset.", 3)
			end,
		})
	end

	-- // FARM \\ --
	do
		local Movement    = ClientCtx.Movement
		local prioModes   = (Movement and Movement.PRIO_MODES) or { "Selected Boss", "Selected Mob", "Nearest", "Roam Farm", "None" }
		local bossValues  = (Movement and Movement.BOSS_ORDER) or { "Rui" }
		local mobValues   = (Movement and Movement.MOB_ORDER) or { "Spider Demon", "Savage Demon", "Demon NPC (Any)" }

		local tabSolo  = modFarm:AddSubTab("Farm", "swords", "Standalone mob, boss and roam farm")
		local gbMob    = tabSolo:AddGroupbox({ Side = "Left",  Name = "Mobs & Bosses", IconName = "swords" })
		local gbAttach = tabSolo:AddGroupbox({ Side = "Right", Name = "Attach & Combat", IconName = "crosshair" })

		gbMob:AddToggle("DH_FarmMob", {
			Text = "Auto-Farm Mob", Default = false,
			Tooltip = "Nearest or selected mobs, without priority",
			Callback = function(v) Cfg.farmMobEnabled = v end,
		}):AddKeyPicker("DH_Key_FarmMob", { Default = "None", Mode = "Toggle", SyncToggleState = true, Text = "Auto-Farm Mob" })
		gbMob:AddDropdown("DH_FarmMobMode", {
			Text = "Mob Mode", Values = { "Nearest", "Selected Mob" }, Default = Cfg.farmMobMode,
			Callback = function(v) Cfg.farmMobMode = v end,
		})
		gbMob:AddDropdown("DH_SelectedMobs", {
			Text = "Selected Mobs", Values = mobValues, Default = {},
			Multi = true, Searchable = true, MaxVisibleDropdownItems = 6,
			Tooltip = "Used by Selected Mob and Priority Farm",
			Callback = function(val) Cfg.farmSelectedMobs = Movement and Movement.normalizeMultiSelection(val) or {} end,
		})
		gbMob:AddDivider()
		gbMob:AddToggle("DH_FarmBoss", {
			Text = "Auto Boss / Raid", Default = false,
			Tooltip = "Boss and raid ring farm including underground join and force start",
			Callback = function(v) Cfg.farmBossEnabled = v end,
		}):AddKeyPicker("DH_Key_FarmBoss", { Default = "None", Mode = "Toggle", SyncToggleState = true, Text = "Auto Boss / Raid" })
		gbMob:AddDropdown("DH_SelectedBosses", {
			Text = "Selected Bosses", Values = bossValues, Default = {},
			Multi = true, Searchable = true, MaxVisibleDropdownItems = 6,
			Tooltip = "Pick one or more bosses",
			Callback = function(val) Cfg.farmSelectedBosses = Movement and Movement.normalizeMultiSelection(val) or {} end,
		})
		gbMob:AddDivider()
		gbMob:AddToggle("DH_FarmRoam", {
			Text = "Auto Roam Farm", Default = false,
			Tooltip = "Underground patrol across waypoints, engages on stream-in",
			Callback = function(v) Cfg.farmRoamEnabled = v end,
		}):AddKeyPicker("DH_Key_FarmRoam", { Default = "None", Mode = "Toggle", SyncToggleState = true, Text = "Auto Roam Farm" })

		gbAttach:AddToggle("DH_FarmM1", {
			Text = "Auto M1 Attack", Default = false,
			Tooltip = "Equips combat and swings while attached; yields during auto-parry",
			Callback = function(v) Cfg.farmAutoM1 = v end,
		}):AddKeyPicker("DH_Key_FarmM1", { Default = "None", Mode = "Toggle", SyncToggleState = true, Text = "Auto M1 Attack" })
		gbAttach:AddDropdown("DH_FarmMode", {
			Text = "Attach Mode", Values = { "Below", "Behind", "Above", "Orbit" }, Default = Cfg.farmMode,
			Callback = function(v) Cfg.farmMode = v end,
		})
		gbAttach:AddSlider("DH_FarmDist", {
			Text = "Attach Distance", Default = Cfg.farmDist, Min = 9, Max = 16, Rounding = 1, Suffix = " st",
			Callback = function(v) Cfg.farmDist = v end,
		})
		gbAttach:AddSlider("DH_OrbitSpd", {
			Text = "Orbit Speed", Default = Cfg.farmOrbitSpeed, Min = 1, Max = 8, Rounding = 1,
			Callback = function(v) Cfg.farmOrbitSpeed = v end,
		})
		gbAttach:AddSlider("DH_TravelSpd", {
			Text = "Travel Speed", Default = Cfg.farmTravelSpeed, Min = 30, Max = 120, Rounding = 0, Suffix = " st/s",
			Callback = function(v) Cfg.farmTravelSpeed = v end,
		})
		gbAttach:AddDropdown("DH_FarmTarget", {
			Text = "Target Filter", Values = { "HostileNPC", "AllCombatNPC" }, Default = Cfg.farmTargetMode,
			Callback = function(v) Cfg.farmTargetMode = v end,
		})
		gbAttach:AddToggle("DH_InstaKill", {
			Text = "Insta-Kill (Owned)", Default = Cfg.instaKillEnabled, Risky = true,
			Tooltip = "Only when this client holds the target's network ownership",
			Callback = function(v) Cfg.instaKillEnabled = v end,
		}):AddKeyPicker("DH_Key_InstaKill", { Default = "None", Mode = "Toggle", SyncToggleState = true, Text = "Insta-Kill (Owned)" })
		gbAttach:AddSlider("DH_InstaKillRadius", {
			Text = "Insta-Kill Radius", Default = Cfg.instaKillRadius, Min = 10, Max = 200, Rounding = 0, Suffix = " st",
			Callback = function(v) Cfg.instaKillRadius = v end,
		})
		gbAttach:AddSlider("DH_InstaKillHp", {
			Text = "Insta-Kill HP", Default = Cfg.instaKillHpPct, Min = 5, Max = 100, Rounding = 0, Suffix = "%",
			Callback = function(v) Cfg.instaKillHpPct = v end,
		})
		gbAttach:AddToggle("DH_FarmBackoff", {
			Text = "Backoff When Low", Default = Cfg.farmAutoBackoff,
			Tooltip = "Retreats below Backoff HP and resumes at Comeback HP",
			Callback = function(v) Cfg.farmAutoBackoff = v end,
		})
		gbAttach:AddSlider("DH_BackoffHp", {
			Text = "Backoff HP", Default = Cfg.farmBackoffHpPct, Min = 5, Max = 90, Rounding = 0, Suffix = "%",
			Callback = function(v) Cfg.farmBackoffHpPct = v end,
		})
		gbAttach:AddSlider("DH_ComebackHp", {
			Text = "Comeback HP", Default = Cfg.farmComebackHpPct, Min = 10, Max = 100, Rounding = 0, Suffix = "%",
			Callback = function(v) Cfg.farmComebackHpPct = math.max(v, (Cfg.farmBackoffHpPct or 35) + 1) end,
		})

		-- // PRIORITY \\ --
		local tabPrio  = modFarm:AddSubTab("Priority", "list-ordered", "Priority 1 to 4 order")
		local gbPrio   = tabPrio:AddGroupbox({ Side = "Left",  Name = "Priority Order", IconName = "list-ordered" })
		local gbStatus = tabPrio:AddGroupbox({ Side = "Right", Name = "Status",         IconName = "activity" })

		gbPrio:AddToggle("DH_FarmPriority", {
			Text = "Auto Priority Farm", Default = false,
			Tooltip = "Runs Priority 1 to 4 in order and overrides the standalone toggles",
			Callback = function(v) Cfg.farmPriorityEnabled = v end,
		}):AddKeyPicker("DH_Key_FarmPriority", { Default = "None", Mode = "Toggle", SyncToggleState = true, Text = "Auto Priority Farm" })
		for i = 1, 4 do
			gbPrio:AddDropdown("DH_Prio" .. i, {
				Text = "Priority " .. i,
				Values = prioModes,
				Default = Cfg["farmPrio" .. i],
				Callback = function(v) Cfg["farmPrio" .. i] = v end,
			})
		end
		ui.pillFarm = gbStatus:AddStatusPill("Farm", "off", false)
		ui.lblFarmStatus = gbStatus:AddLabel("Off", true)
	end

	-- // MISSION \\ --
	do
		local AutoMission = ClientCtx.AutoMission
		local tab = modMission:AddSubTab("Mission", "compass", "Night queue, objectives and autoload-safe transit")
		local gbL = tab:AddGroupbox({ Side = "Left",  Name = "Auto Mission", IconName = "compass" })
		local gbR = tab:AddGroupbox({ Side = "Right", Name = "Status",       IconName = "activity" })

		gbL:AddToggle("DH_AutoMission", {
			Text = "Auto Mission", Default = false,
			Tooltip = "Queues at night, solves objectives, survives teleports",
			Callback = function(v) Cfg.autoMissionEnabled = v end,
		}):AddKeyPicker("DH_Key_AutoMission", { Default = "None", Mode = "Toggle", SyncToggleState = true, Text = "Auto Mission" })
		gbL:AddToggle("DH_MissionAutoQueue", {
			Text = "Auto Queue (Crow)", Default = true,
			Tooltip = "Calls Crow and confirms the mission popup at night",
			Callback = function(v) Cfg.missionAutoQueue = v end,
		})
		gbL:AddToggle("DH_MissionAutoAttack", {
			Text = "Auto Attack Targets", Default = true,
			Tooltip = "Equips combat and M1s mission NPCs and totems; yields to auto-parry",
			Callback = function(v) Cfg.missionAutoAttack = v end,
		})
		gbL:AddToggle("DH_MissionUnderground", {
			Text = "Underground Transit", Default = true,
			Tooltip = "Travels underground between markers and attaches below enemies",
			Callback = function(v) Cfg.missionUseUnderground = v end,
		})
		gbL:AddToggle("DH_MissionHideWait", {
			Text = "Hide While Waiting", Default = true,
			Tooltip = "Stays underground in hostile overworlds so mobs cannot tag you",
			Callback = function(v) Cfg.missionHideWhileWait = v end,
		})
		gbL:AddToggle("DH_MissionAutoSkip", {
			Text = "Skip Loading Screen", Default = true,
			Tooltip = "Clicks Skip during autoload server hops",
			Callback = function(v) Cfg.missionAutoSkipLoad = v end,
		})
		gbL:AddToggle("DH_MissionAutoUnstuck", {
			Text = "Unstuck NPC Watchdog", Default = true,
			Tooltip = "Fires UnstuckNPCEvent if mission progress stalls",
			Callback = function(v) Cfg.missionAutoUnstuck = v end,
		})

		ui.pillMission = gbR:AddStatusPill("Mission", "off", false)
		ui.lblMissionStatus = gbR:AddLabel("Off", true)
		ui.lblMissionMode = gbR:AddLabel("-, off", true)
		gbR:AddButton({
			Text = "Queue Mission Now",
			Func = function()
				if AutoMission and AutoMission.triggerQueueNow() then
					ClientCtx.notify("Auto Mission", "Called Crow / mission queue.", 3)
				end
			end,
		})
		gbR:AddButton({
			Text = "Unstuck Mission NPC",
			Func = function()
				if AutoMission and AutoMission.triggerUnstuckNow() then
					ClientCtx.notify("Auto Mission", "Sent UnstuckNPCEvent.", 3)
				end
			end,
		})
	end

	-- // VISUAL \\ --
	do
		local tab = modVisual:AddSubTab("Visual", "eye", "Player and NPC ESP")
		local gbL = tab:AddGroupbox({ Side = "Left",  Name = "ESP",   IconName = "eye" })
		local gbR = tab:AddGroupbox({ Side = "Right", Name = "Range", IconName = "gauge" })

		gbL:AddToggle("DH_EspPlayers", {
			Text = "Player ESP", Default = false,
			Callback = function(v) Cfg.espPlayers = v end,
		}):AddKeyPicker("DH_Key_EspPlayers", { Default = "None", Mode = "Toggle", SyncToggleState = true, Text = "Player ESP" })
		gbL:AddToggle("DH_EspNpcs", {
			Text = "NPC / Boss ESP", Default = false,
			Callback = function(v) Cfg.espNpcs = v end,
		}):AddKeyPicker("DH_Key_EspNpcs", { Default = "None", Mode = "Toggle", SyncToggleState = true, Text = "NPC / Boss ESP" })
		ui.lblEsp = gbR:AddLabel("0 tracked", true)
	end

	-- // MOVEMENT \\ --
	do
		local tab = modMove:AddSubTab("Movement", "zap", "Fly and high speed")
		local gbL = tab:AddGroupbox({ Side = "Left",  Name = "Fly",  IconName = "wind" })
		local gbR = tab:AddGroupbox({ Side = "Right", Name = "High Speed", IconName = "footprints" })

		gbL:AddToggle("DH_Fly", {
			Text = "Fly (WASD + Space/Ctrl)", Default = false,
			Callback = function(v) Cfg.flyEnabled = v end,
		}):AddKeyPicker("DH_Key_Fly", { Default = "None", Mode = "Toggle", SyncToggleState = true, Text = "Fly" })
		gbL:AddSlider("DH_FlySpeed", {
			Text = "Fly Speed", Default = Cfg.flySpeed, Min = 20, Max = ClientCtx.Physics.legalSpeed, Rounding = 0, Suffix = " st/s",
			Callback = function(v) Cfg.flySpeed = v end,
		})
		gbL:AddDropdown("DH_NavMode", {
			Text = "Travel Mode", Values = { "Path", "Underground" }, Default = Cfg.navMode,
			Tooltip = "Path walks a real route and glides only when none exists",
			Callback = function(v) Cfg.navMode = v end,
		})
		gbR:AddToggle("DH_Speed", {
			Text = "High Speed", Default = false,
			Callback = function(v) Cfg.speedEnabled = v end,
		}):AddKeyPicker("DH_Key_Speed", { Default = "None", Mode = "Toggle", SyncToggleState = true, Text = "High Speed" })
		gbR:AddSlider("DH_WalkSpeed", {
			Text = "Walk Speed", Default = Cfg.walkSpeed, Min = 24, Max = ClientCtx.Physics.legalSpeed, Rounding = 0, Suffix = " st/s",
			Callback = function(v) Cfg.walkSpeed = v end,
		})
		gbR:AddSlider("DH_SpeedCap", {
			Text = "Speed Cap", Default = Cfg.speedCap, Min = 30, Max = ClientCtx.Physics.legalSpeed, Rounding = 0, Suffix = " st/s",
			Tooltip = "Ceiling for fly, speed and travel; the script lowers it by itself when the server pulls you back",
			Callback = function(v) Cfg.speedCap = v end,
		})
		ui.pillMove = gbR:AddStatusPill("Speed", "off", false)
		ui.lblNav = gbR:AddLabel("path idle", true)
	end

	-- // SETTINGS \\ --
	do
		local tabGeneral = modSettings:AddSubTab("General", "sliders-horizontal", "Menu bind and unload")
		local tabCfg     = modSettings:AddSubTab("Themes & Configs", "palette", "Themes and saved profiles")

		local gbMenu = tabGeneral:AddGroupbox({ Side = "Left",  Name = "Menu",  IconName = "sliders-horizontal" })
		local gbInfo = tabGeneral:AddGroupbox({ Side = "Right", Name = "Build", IconName = "cpu" })

		if Library.KeybindFrame then
			Library.KeybindFrame.Visible = false
		end
		gbMenu:AddLabel("Menu Keybind"):AddKeyPicker("MenuKeybind", { Default = "RightShift", NoUI = true, Text = "Menu keybind" })
		if Library.Options and Library.Options.MenuKeybind then
			Library.ToggleKeybind = Library.Options.MenuKeybind
		end
		gbMenu:AddButton({
			Text = "Unload Script", Risky = true,
			Func = function()
				if type(ClientCtx.Unload) == "function" then ClientCtx.Unload() end
			end,
		})

		ui.lblBuild = gbInfo:AddLabel(("v%s on PlaceVersion %d"):format(ClientCtx.Version, game.PlaceVersion), true)

		if ThemeManager then
			pcall(function()
				ThemeManager:SetLibrary(Library)
				ThemeManager:SetFolder("Fluffy")
				ThemeManager:ApplyToTab(tabCfg, "palette")
			end)
		end
		if SaveManager then
			pcall(function()
				SaveManager:SetLibrary(Library)
				SaveManager:IgnoreThemeSettings()
				SaveManager:SetIgnoreIndexes({ "MenuKeybind" })
				SaveManager:SetFolder("Fluffy/demon-hunter")
				SaveManager:BuildConfigSection(tabCfg, "folder-cog")
				SaveManager:LoadAutoloadConfig()
			end)
		end
		ClientCtx.SaveManager  = SaveManager
		ClientCtx.ThemeManager = ThemeManager

		ClientCtx.regCleanup(function()
			pcall(function() Library:Unload() end)
		end)
	end

	-- // HEARTBEAT (diff-throttled) \\ --
	local function setLbl(lbl, text)
		if lbl and lbl.Text ~= text then
			pcall(lbl.SetText, lbl, text)
		end
	end

	local function setPill(pill, text, active)
		if pill then pcall(pill.Set, pill, text, active and true or false) end
	end

	local lastTick = 0
	local function tickUi()
		if not ClientCtx.isAlive() or not Window then return end
		local now = os.clock()
		if now - lastTick < 0.5 then return end
		lastTick = now
		if Library.Toggled == false then return end
		local st = Engine.Stats
		setPill(ui.pillParry, Cfg.enabled and "on" or "off", Cfg.enabled)
		setLbl(ui.lblParry, ("%d parries, %d dodges, %d misses, %d timings learned"):format(
			st.parriesTriggered, st.dodgesTriggered, #Engine.MissLog, ClientCtx.ParryCal.learnedCount()))
		local farmOn = Cfg.farmPriorityEnabled or Cfg.farmMobEnabled or Cfg.farmBossEnabled or Cfg.farmRoamEnabled
		setPill(ui.pillFarm, farmOn and "on" or "off", farmOn)
		local Movement = ClientCtx.Movement
		setLbl(ui.lblFarmStatus, tostring((Movement and Movement.StatusText) or "Idle"))
		local AutoMission = ClientCtx.AutoMission
		local missOn = Cfg.autoMissionEnabled == true
		setPill(ui.pillMission, missOn and "on" or "off", missOn)
		setLbl(ui.lblMissionStatus, tostring((AutoMission and AutoMission.StatusText) or "Off"))
		setLbl(ui.lblMissionMode, ("%s, %s"):format(tostring((AutoMission and AutoMission.ActiveGamemode) or "-"), tostring((AutoMission and AutoMission.Phase) or "Off")))
		local ESP = ClientCtx.ESP
		if ESP and not ESP.Supported then
			setLbl(ui.lblEsp, "Drawing API unavailable")
		elseif ESP then
			setLbl(ui.lblEsp, ("%d tracked, %d on screen"):format(ESP.ActiveCount or 0, ESP.VisibleCount or 0))
		end
		setPill(ui.pillMove, Cfg.speedEnabled and "on" or "off", Cfg.speedEnabled)
		local Nav = ClientCtx.Nav
		if Nav then
			setLbl(ui.lblNav, ("%s, %d corrections"):format(Nav.describe(), Nav.Corrections))
		end
	end

	ClientCtx.regConn(RunService.Heartbeat:Connect(function()
		local ok, err = pcall(tickUi)
		if not ok then warn("[DH_AP] ui tick: " .. tostring(err)) end
	end))
end

-- ============================================================================
-- UNLOAD HANDLER & PUBLIC API EXPORT
-- ============================================================================
function ClientCtx.Unload()
	if ClientCtx.Unloaded then return end
	ClientCtx.Unloading = true
	ClientCtx.Unloaded = true
	for _, th in ipairs(ClientCtx.Threads) do pcall(task.cancel, th) end
	for _, fn in ipairs(ClientCtx.Cleanups) do pcall(fn) end
	for _, conn in ipairs(ClientCtx.Connections) do pcall(function() conn:Disconnect() end) end
	table.clear(ClientCtx.Threads)
	table.clear(ClientCtx.Cleanups)
	table.clear(ClientCtx.Connections)
end

_G.DH_AP = {
	Version    = ClientCtx.Version,
	Config     = ClientCtx.Cfg,
	Physics    = ClientCtx.Physics,
	Adapter    = ClientCtx.Adapter,
	Catalogs   = ClientCtx.Catalogs,
	Geometry   = ClientCtx.Geometry,
	Engine     = ClientCtx.Engine,
	ESP        = ClientCtx.ESP,
	Movement   = ClientCtx.Movement,
	Nav        = ClientCtx.Nav,
	AutoMission = ClientCtx.AutoMission,
	Stats      = ClientCtx.Engine.Stats,
	Unload     = ClientCtx.Unload,
	SetSiLMode = function(enabled, stationaryDodge)
		ClientCtx.SiLMode = enabled == true
		ClientCtx.SiLStationaryDodge = stationaryDodge == true
	end,
	Counts     = {
		attacks    = nAttacks,
		counters   = nCounters,
		nonThreats = nNonThreats,
		packets    = nPackets,
	},
}

-- Start engine, ESP and movement immediately, then build the UI async so
-- auto-parry is live on frame 1.
ClientCtx.ParryCal.start()
ClientCtx.HitLearn.start()
Engine.start()
if ClientCtx.Nav then ClientCtx.Nav.start() end
if ClientCtx.ESP then ClientCtx.ESP.start() end
if ClientCtx.Movement then ClientCtx.Movement.start() end
if ClientCtx.AutoMission then ClientCtx.AutoMission.start() end
task.spawn(initUI)
ClientCtx.notify("Demon Hunter AP v" .. ClientCtx.Version, ("Loaded (%d attacks, %d VFX)"):format(nAttacks, nPackets), 4)
