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

-- ============================================================================
-- MINIMALIST BEVERLYLIB (OBSIDIAN) WINDOW (Auto-Parry + Hitbox + Logger)
-- ============================================================================
local function initUI()
	local base = "https://raw.githubusercontent.com/bevankeren/BeverlyLIB/refs/heads/main/"
	local okGet, libSrc = pcall(function() return game:HttpGet(base .. "Library.lua?v=b2dc65c") end)
	if not okGet or type(libSrc) ~= "string" or #libSrc < 200 then
		warn("[DH_AP] Could not fetch BeverlyLIB; running headless with HUD.")
		return
	end
	local fn = loadstring(libSrc)
	if type(fn) ~= "function" then return end
	local okRun, Library = pcall(fn)
	if not okRun or type(Library) ~= "table" then return end
	DH.Library = Library

	local Window = Library:CreateWindow({
		Title       = "Fluffy",
		Version     = "Demon Hunter",
		Badge       = "v" .. DH.Version,
		TabLayout   = "Top",
		ShowProfile = true,
		Username    = true,
		Footer      = ("Tokyo PV%d | %d Attacks | %d VFX"):format(game.PlaceVersion, nAttacks, nPackets),
	})
	DH.Window = Window

	local tabAP   = Window:AddTab("Auto-Parry", "shield")
	local leftAP  = tabAP:AddLeftGroupbox("Controls")
	local rightAP = tabAP:AddRightGroupbox("Telemetry & Miss Logger")

	leftAP:AddToggle("DH_Enabled", {
		Text = "Auto-Parry",
		Default = Cfg.enabled,
		Callback = function(v) Cfg.enabled = v end,
	})
	leftAP:AddToggle("DH_Hitbox3D", {
		Text = "Hitbox Visualizer (3D)",
		Default = Cfg.showHitbox3D,
		Callback = function(v) Cfg.showHitbox3D = v end,
	})
	leftAP:AddToggle("DH_EspPlayers", {
		Text = "Player ESP",
		Default = Cfg.espPlayers,
		Callback = function(v) Cfg.espPlayers = v end,
	})
	leftAP:AddToggle("DH_EspNpcs", {
		Text = "NPC / Boss ESP",
		Default = Cfg.espNpcs,
		Callback = function(v) Cfg.espNpcs = v end,
	})
	leftAP:AddToggle("DH_TelemetryLogger", {
		Text = "Telemetry Logger & HUD",
		Default = Cfg.showParryHud,
		Callback = function(v)
			Cfg.showParryHud = v
			Cfg.debugTelemetry = v
		end,
	})
	leftAP:AddLabel(
		("Built-In Coverage:\n%d Moves | %d Counters | %d VFX/Proj\nAuto-Feint, GB/Grab Dodge & Ping Comp ON"):format(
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
	rightAP:AddButton({
		Text = "Unload Script",
		Func = function()
			if type(DH.Unload) == "function" then DH.Unload() end
		end,
	})

	local tabMove   = Window:AddTab("Movement & Farm", "zap")
	local leftMove  = tabMove:AddLeftGroupbox("Fly & Speed")
	local rightFarm = tabMove:AddRightGroupbox("Auto-Farm Attach")

	leftMove:AddToggle("DH_Fly", {
		Text = "Fly (WASD + Space/Ctrl)",
		Default = Cfg.flyEnabled,
		Callback = function(v) Cfg.flyEnabled = v end,
	})
	leftMove:AddSlider("DH_FlySpeed", {
		Text = "Fly Speed",
		Default = Cfg.flySpeed,
		Min = 30,
		Max = 350,
		Rounding = 0,
		Callback = function(v) Cfg.flySpeed = v end,
	})
	leftMove:AddToggle("DH_Speed", {
		Text = "High Speed",
		Default = Cfg.speedEnabled,
		Callback = function(v) Cfg.speedEnabled = v end,
	})
	leftMove:AddSlider("DH_WalkSpeed", {
		Text = "Walk Speed",
		Default = Cfg.walkSpeed,
		Min = 24,
		Max = 220,
		Rounding = 0,
		Callback = function(v) Cfg.walkSpeed = v end,
	})

	rightFarm:AddToggle("DH_Farm", {
		Text = "Auto-Farm NPC",
		Default = Cfg.farmEnabled,
		Callback = function(v) Cfg.farmEnabled = v end,
	})
	rightFarm:AddDropdown("DH_FarmMode", {
		Text = "Attach Mode",
		Values = { "Behind", "Below", "Above", "Orbit" },
		Default = Cfg.farmMode,
		Callback = function(v) Cfg.farmMode = v end,
	})
	rightFarm:AddSlider("DH_FarmDist", {
		Text = "Attach Distance",
		Default = Cfg.farmDist,
		Min = 9,
		Max = 12,
		Rounding = 1,
		Suffix = " st",
		Callback = function(v) Cfg.farmDist = v end,
	})
	rightFarm:AddSlider("DH_OrbitSpd", {
		Text = "Orbit Speed",
		Default = Cfg.farmOrbitSpeed,
		Min = 1,
		Max = 8,
		Rounding = 1,
		Callback = function(v) Cfg.farmOrbitSpeed = v end,
	})
	rightFarm:AddToggle("DH_FarmM1", {
		Text = "Auto M1 Attack",
		Default = Cfg.farmAutoM1,
		Callback = function(v) Cfg.farmAutoM1 = v end,
	})
	rightFarm:AddDropdown("DH_FarmTarget", {
		Text = "Target Filter",
		Values = { "HostileNPC", "AllCombatNPC" },
		Default = Cfg.farmTargetMode,
		Callback = function(v) Cfg.farmTargetMode = v end,
	})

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
	Engine     = DH.Engine,
	ESP        = DH.ESP,
	Movement   = DH.Movement,
	Stats      = DH.Engine.Stats,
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
task.spawn(initUI)
DH.notify("Demon Hunter AP v" .. DH.Version, ("Loaded (%d Attacks, %d VFX)"):format(nAttacks, nPackets), 4)
