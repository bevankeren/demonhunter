-- ============================================================================
-- FLUFFY (DEMON HUNTER) — 01 CONFIG, LIFECYCLE, STAFF GUARD & PHYSICS CONSTANTS
-- Verified Build: Tokyo (PlaceId = 14220581261, GameId = 4127666953, PlaceVersion = 1869)
-- Server Physics: Measured live in Tahap 1 Calibration (2026-12-19)
-- ============================================================================
if not game:IsLoaded() then
	pcall(function() game.Loaded:Wait() end)
end

-- Cleanly unload any previous instance of Demon Hunter Auto-Parry on re-exec
do
	local env = type(getgenv) == "function" and getgenv() or _G
	local seen = {}
	for _, root in ipairs({ env, _G, shared }) do
		if type(root) == "table" then
			local prev = rawget(root, "__ClientCtxNS")
			if type(prev) == "table" and not seen[prev] then
				seen[prev] = true
				if type(prev.Unload) == "function" and not prev.Unloaded then
					pcall(prev.Unload, { isReexec = true })
					task.wait(0.05)
				end
				prev.Unloading = true
				prev.Unloaded = true
				for _, th in ipairs(prev.Threads or {}) do pcall(task.cancel, th) end
				for _, fn in ipairs(prev.Cleanups or {}) do pcall(fn) end
				for _, conn in ipairs(prev.Connections or {}) do pcall(function() conn:Disconnect() end) end
			end
		end
	end
end

local EPOCH = ((rawget(_G, "__DH_AP_EPOCH") or 0) + 1)
_G.__DH_AP_EPOCH = EPOCH

if type(setthreadidentity) == "function" then
	pcall(setthreadidentity, 8)
end

local Players           = game:GetService("Players")
local RunService        = game:GetService("RunService")
local Workspace         = game:GetService("Workspace")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local UserInputService  = game:GetService("UserInputService")
local HttpService       = game:GetService("HttpService")
local Stats             = game:GetService("Stats")
local CoreGui           = game:GetService("CoreGui")
local VirtualUser       = game:GetService("VirtualUser")

local LocalPlayer = Players.LocalPlayer
if not LocalPlayer then
	Players:GetPropertyChangedSignal("LocalPlayer"):Wait()
	LocalPlayer = Players.LocalPlayer
end

-- Clean orphaned ClientCtx Auto-Parry UIs before boot
do
	local guiNames = { DH_AP_Hud = true, DH_AP_Hitbox3D = true, DH_AP_VersionWarn = true }
	local roots = {}
	if type(gethui) == "function" then
		local ok, hui = pcall(gethui)
		if ok and hui then roots[#roots + 1] = hui end
	end
	roots[#roots + 1] = CoreGui
	local pg = LocalPlayer:FindFirstChild("PlayerGui")
	if pg then roots[#roots + 1] = pg end
	for _, root in ipairs(roots) do
		for _, ch in ipairs(root:GetChildren()) do
			if guiNames[ch.Name] or (ch:IsA("ScreenGui") and ch:GetAttribute("FluffyOwner") == "DemonHunter") then
				pcall(function() ch:Destroy() end)
			end
		end
	end
end

local ClientCtx = {
	Version        = "2.6",
	VerifiedGameId = 4127666953,
	VerifiedPlaces = {
		[14220581261] = { name = "Tokyo", version = 1876 },
		[14220581641] = { name = "Forest", version = 1055 },
		[14220581884] = { name = "Plains", version = 996 },
		[15240226383] = { name = "Slayer Village", version = 0 },
		[14970367103] = { name = "Mount Fuji", version = 0 },
		[17231846331] = { name = "Entertainment District", version = 0 },
		[82773233023080] = { name = "Outskirts", version = 0 },
		[14220582083] = { name = "Infinity Fortress", version = 0 },
	},
	Epoch          = EPOCH,
	Unloading      = false,
	Unloaded       = false,
	SiLMode        = false, -- true during automated Live SiL dummy testing
	Connections    = {},
	Threads        = {},
	Cleanups       = {},
	Services       = {
		Players           = Players,
		RunService        = RunService,
		Workspace         = Workspace,
		ReplicatedStorage = ReplicatedStorage,
		UserInputService  = UserInputService,
		HttpService       = HttpService,
		Stats             = Stats,
		CoreGui           = CoreGui,
		VirtualUser       = VirtualUser,
		LocalPlayer       = LocalPlayer,
	},
}

-- ============================================================================
-- VERIFIED SERVER PHYSICS (Tahap 1 Live Measurements on PlaceVersion 1869)
-- ============================================================================
ClientCtx.Physics = {
	-- EVENTS.Block:FireServer() is a server toggle: 1st call adds Parry (~231-295ms),
	-- PingParry (~289-327ms), Blocking, NLCDSABL; 2nd call removes Blocking (NLCDSABL lingers ~215ms).
	blockIsToggle          = true,
	parryWindow            = 0.24,  -- conservative core Parry window (measured 231-295ms)
	pingParryWindow        = 0.30,  -- measured PingParry window (289-327ms)
	parryCooldown          = 1.02,  -- conservative full server ParryCD (~0.95-1.15s); falls back cleanly to Dodge during CD
	nlcdPostRelease        = 0.22,  -- measured NLCDSABL removal ~215ms after Blocking removal
	-- EVENTS.playerEvents.dash:FireServer(dir, dashLen) grants Dodge (~294ms) & BigDodge (~468ms).
	dodgeIFrame            = 0.29,  -- measured Dodge window (~294ms)
	bigDodgeIFrame         = 0.45,  -- measured BigDodge window (~442-468ms)
	dodgeCooldown          = 1.05,  -- measured fail@0.71s, pass@1.015s
	dashLength             = 0.35,  -- verified from MovementController/init.luau:8
	dashSpeed              = 55.0,  -- verified from MovementController/init.luau:9 (well below LaunchGuard 600 limit!)
	dashWorksWhileBlocking = true,  -- verified live: dashDuringBlock = { gotDodge=true, stillBlocking=true }
	-- Feint -> Block fires immediately on swing start (mirroring PlayerControls:Feint(true)) so packet lands inside server's 216ms feintTrigger window even at 300ms RTT.
	feintBlockGap          = 0.14,  -- verified live: Feint@306ms -> Block@468ms -> server Feinting + Parry/PingParry!
	feintWaitMax           = 0.10,  -- low-ping fallback window if feintTrigger arrives after initial tap
	-- LaunchGuard safety ceiling (StarterCharacterScripts/LaunchGuard.luau: max velocity 600)
	maxSafeVelocity        = 120.0,
}

-- ============================================================================
-- USER-CONFIGURABLE AUTO-PARRY SETTINGS
-- ============================================================================
ClientCtx.Cfg = {
	enabled           = false, -- ALL UI toggles default OFF on fresh exec (use Config Autoload to persist)
	-- Per-category toggles (built-in active whenever Auto-Parry is turned ON)
	catWeapon         = true,
	catBreathing      = true,
	catBda            = true,
	catBoss           = true,
	catNpc            = true,
	catVfx            = true,
	catProjectiles    = true,
	-- Timing & Latency (calibrated from PV1055 live miss forensics @ 100-200ms RTT + PV1876 491-anim SiL)
	leadBiasMs        = 0,     -- fine-tune lead (+ms triggers earlier, -ms later)
	parryLeadBase     = 0.105, -- centers real server activation inside 230-300ms Parry/PingParry window
	dodgeLeadBase     = 0.120, -- centers real server activation inside 294-468ms Dodge/BigDodge window
	pingCompScale     = 0.85,  -- balanced 2-way RTT comp (avoids firing too early at 100-150ms ping)
	silDummyPingScale = 0.62,  -- local client-side SiL dummy has 0ms anim download delay
	maxPingComp       = 0.42,  -- supports up to ~450ms RTT cleanly
	minHoldSec        = 0.25,  -- minimum block hold duration before auto-release toggle
	maxHoldSec        = 0.45,  -- max dynamic hold duration
	-- Spatial & Hitbox
	rangePad          = 2.0,   -- extra forgiving stud pad on melee reach
	useVelPrediction  = true,  -- project attacker + self velocity forward to tImpact
	useWeaponScale    = true,  -- apply Info/Weapons.luau reach multiplier dynamically
	maxTrackDist      = 85.0,  -- ignore enemies farther than this for Channel A
	-- Smart Combat Rules
	avoidGuardbreak   = true,  -- Dodge unparryables/guardbreaks & low-posture attacks
	lowPosturePct     = 0.25,  -- below 25% posture, prefer Dodge over raw Block fallback
	dodgeGrabs        = true,  -- prioritize Dodge against grabs (ScytheGrab, ChokeSlam, Feast, etc.)
	respectCounters   = true,  -- track COUNTER_STANCES and never false-parry on stance
	feintOwnSwing     = true,  -- 2-layer mid-swing Feint -> 0.12s -> Block/Dodge
	blockFallback     = true,  -- allow raw Block fallback when both Parry & Dodge are on CD
	ignoreSameRace    = false, -- keep false by default so PvP sparring / same-race duels still parry
	-- Visuals, ESP & Diagnostics (all OFF on fresh exec)
	showHitbox3D      = false,
	showParryHud      = false,
	debugTelemetry    = false,
	espPlayers        = false,
	espNpcs           = false,
	espPlayerMaxDist  = 3500,
	espNpcMaxDist     = 900,
	-- Movement (strictly below LaunchGuard 600 velocity ceiling; OFF on fresh exec)
	flyEnabled        = false,
	flySpeed          = 120,   -- studs/s (clamped 30..350)
	speedEnabled      = false,
	walkSpeed         = 70,    -- studs/s via smooth CFrame nudge (works alongside UpdateSpeeds.luau)
	-- Auto-Farm (Standalone Mob / Boss-Raid / Roam toggles + Dedicated 4-Slot Auto Priority Farm)
	farmMobEnabled      = false,      -- standalone Auto-Farm Mob (Nearest / Selected Mob)
	farmMobMode         = "Nearest",  -- "Nearest" | "Selected Mob"
	farmBossEnabled     = false,      -- standalone Auto Boss / Raid (Ring Join + Force Start / NPC Raid)
	farmRoamEnabled     = false,      -- standalone Auto Roam Farm (underground world patrol)
	farmPriorityEnabled = false,      -- dedicated 4-slot Auto Priority Farm runner (Priority 1 -> 4)
	farmMode            = "Below",    -- "Below" | "Behind" | "Above" | "Orbit"
	farmDist            = 10.0,       -- studs offset from target (range 9..16; measured Bokken hit 9..11, long weapons up to 12)
	-- Auto Backoff When Low HP (retreat underground under a threshold, resume after comeback)
	farmAutoBackoff     = false,      -- master toggle
	farmBackoffHpPct    = 35,         -- HP % at or below which farm backs off
	farmComebackHpPct   = 70,         -- HP % at or above which farm resumes
	-- Insta-Kill (only on targets whose network ownership we hold)
	instaKillEnabled    = false,      -- master toggle
	instaKillRadius     = 60,         -- studs scan radius around player
	instaKillHpPct      = 100,        -- only targets at or below this HP %
	farmOrbitSpeed      = 3.2,        -- rad/s in Orbit mode
	farmTravelSpeed     = 220,        -- studs/s approach/roam speed (< 600 LaunchGuard cap)
	farmAutoM1          = false,      -- auto-equip Combat & M1 when attached (yields during AP parry/dodge)
	farmTargetMode      = "HostileNPC", -- "HostileNPC" | "AllCombatNPC"
	farmPrio1           = "Selected Boss", -- "Selected Boss" | "Selected Mob" | "Nearest" | "Roam Farm" | "None"
	farmPrio2           = "Selected Mob",
	farmPrio3           = "Nearest",
	farmPrio4           = "Roam Farm",
	farmSelectedBosses  = {},         -- multi-select map: { ["Rui"] = true, ... }
	farmSelectedMobs    = {},         -- multi-select map: { ["Spider Demon"] = true, ... }
	-- Auto Mission (cross-server autoload-safe mission automation; toggle OFF on fresh exec)
	autoMissionEnabled    = false,    -- master toggle (save to Autoload in Config for seamless multi-server loop)
	missionAutoQueue      = true,     -- auto-queue via FamiliarToggle at night when in overworld
	missionAutoSkipLoad   = true,     -- auto-skip LoadingScreen after 3.5s on teleport/autoload
	missionHideWhileWait  = true,     -- float underground in hostile overworld worlds while waiting for night/queue
	missionAutoUnstuck    = true,     -- auto-fire UnstuckNPCEvent when mission progress stalls
	missionAutoAttack     = true,     -- auto-equip Combat & M1 mission targets (yields during Auto-Parry)
	missionUseUnderground = true,     -- underground transit between mission markers & attach below NPCs
	-- Safety
	staffGuardEnabled = true,
	staffGuardAction  = "Notify", -- "Notify" | "DisableAP"
	antiAfk           = true,
}

-- ============================================================================
-- VERIFIED STAFF USER IDS (sourced directly from ReplicatedStorage/Info/Perms.luau)
-- ============================================================================
ClientCtx.StaffUserIds = {
	-- Admin
	[3520967]    = "Admin",
	[1388391899] = "Admin",
	[109927308]  = "Admin",
	[221025778]  = "Admin",
	[71305185]   = "Admin",
	[62028634]   = "Admin",
	[4847866632] = "Admin",
	-- SuperHeadManagers
	[284688478]  = "SuperHeadManager",
	-- HeadMods
	[548339117]  = "HeadMod",
	[289471113]  = "HeadMod",
	[759900780]  = "HeadMod",
	[2269735191] = "HeadMod",
	-- Mods
	[7327920830] = "Mod",
	[282184822]  = "Mod",
	-- JrMods
	[13920371]   = "JrMod",
	[426859289]  = "JrMod",
	[37973312]   = "JrMod",
	[671241]     = "JrMod",
}

-- ============================================================================
-- LIFECYCLE & NETWORK HELPERS
-- ============================================================================
function ClientCtx.isAlive()
	return (not ClientCtx.Unloaded) and (not ClientCtx.Unloading) and (_G.__DH_AP_EPOCH == EPOCH)
end

function ClientCtx.regConn(conn)
	if conn then
		ClientCtx.Connections[#ClientCtx.Connections + 1] = conn
	end
	return conn
end

function ClientCtx.regCleanup(fn)
	if type(fn) == "function" then
		ClientCtx.Cleanups[#ClientCtx.Cleanups + 1] = fn
	end
end

function ClientCtx.spawnLoop(fn)
	local th = task.spawn(function()
		xpcall(fn, function(err)
			warn("[DH_AP] Thread error: " .. tostring(err) .. "\n" .. debug.traceback())
		end)
	end)
	ClientCtx.Threads[#ClientCtx.Threads + 1] = th
	return th
end

function ClientCtx.getPingSec()
	-- Prefer LocalPlayer:GetNetworkPing() (in seconds, one-way on some engines / RTT on others —
	-- compare with DataPing ms from Stats to stay exact)
	local rttSec = nil
	local okS, dp = pcall(function()
		return Stats.Network.ServerStatsItem["Data Ping"]:GetValue()
	end)
	if okS and type(dp) == "number" and dp > 0 and dp < 5000 then
		rttSec = dp / 1000
	end
	if not rttSec then
		local okP, lpPing = pcall(function() return LocalPlayer:GetNetworkPing() end)
		if okP and type(lpPing) == "number" and lpPing > 0 and lpPing < 5 then
			-- GetNetworkPing() returns one-way in seconds; RTT ~= 2x
			rttSec = lpPing * 2
		end
	end
	return math.clamp(rttSec or 0.12, 0.015, 0.80)
end

function ClientCtx.notify(title, text, duration)
	if ClientCtx.Library and type(ClientCtx.Library.Notify) == "function" then
		pcall(function()
			ClientCtx.Library:Notify({
				Title = tostring(title or "Demon Hunter AP"),
				Description = tostring(text or ""),
				Time = duration or 4,
			})
		end)
	else
		print(("[DH_AP] %s: %s"):format(tostring(title or "Info"), tostring(text or "")))
	end
end

-- Check PlaceVersion provenance (non-blocking warning so script never deadlocks in headless SiL)
do
	local pInfo = ClientCtx.VerifiedPlaces[game.PlaceId]
	if game.GameId ~= ClientCtx.VerifiedGameId then
		warn(("[DH_AP] Unverified GameId=%s (expected %s); proceed with caution."):format(tostring(game.GameId), tostring(ClientCtx.VerifiedGameId)))
	elseif pInfo and pInfo.version and pInfo.version > 0 and game.PlaceVersion ~= pInfo.version then
		warn(("[DH_AP] %s PlaceVersion=%s differs from verified %s; verify offsets/animations."):format(pInfo.name, tostring(game.PlaceVersion), tostring(pInfo.version)))
	end
end

-- Publish namespace
do
	local env = type(getgenv) == "function" and getgenv() or _G
	if type(env) == "table" then env.__ClientCtxNS = ClientCtx end
	_G.__ClientCtxNS = ClientCtx
	shared.__ClientCtxNS = ClientCtx
end
