do -- 01_config.lua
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
	Version        = "3.0",
	VerifiedGameId = 4127666953,
	VerifiedPlaces = {
		[14220581261] = { name = "Tokyo", version = 1876 },
		[14220581641] = { name = "Forest", version = 1066 },
		[14220581884] = { name = "Plains", version = 996 },
		[15240226383] = { name = "Slayer Village", version = 0 },
		[14970367103] = { name = "Mount Fuji", version = 0 },
		[17231846331] = { name = "Entertainment District", version = 0 },
		[82773233023080] = { name = "Outskirts", version = 0 },
		[14220582083] = { name = "Infinity Fortress", version = 0 },
	},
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
	-- PingParry (~289-327ms) and Blocking.
	parryCooldown          = 1.02,  -- a missed press keeps Blocking about this long, however early we let go
	-- EVENTS.playerEvents.dash:FireServer(dir, dashLen) grants Dodge (~294ms) & BigDodge (~468ms).
	dodgeCooldown          = 1.05,  -- measured fail@0.71s, pass@1.015s
	dashLength             = 0.35,  -- MovementController/init.luau:8
	dashSpeed              = 55.0,  -- MovementController/init.luau:9, LaunchGuard reacts at 600
	-- Feint -> Block fires immediately on swing start (mirroring PlayerControls:Feint(true)) so packet lands inside server's 216ms feintTrigger window even at 300ms RTT.
	feintBlockGap          = 0.14,  -- measured: Feint at 306 ms, Block at 468 ms, the server parried
	-- LaunchGuard (live character script) only checks AssemblyLinearVelocity: >600 horizontal, >600 up,
	-- >150 angular or NaN, skipped 1s after UsingSkill/PauseCharacter/Hit/Stun/Ragdoll/Grabbed/KnockbackImmunity.
	maxSafeVelocity        = 120.0,
	-- Fastest total speed the server left alone (tests/live_rubberband.lua, Plains, 170 ms ping): 40 st/s held for
	-- 1000 studs one way. 45 was pulled back 25 studs after 5 s, 70 every second, with or without the game's sprint.
	legalSpeed             = 40.0,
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
	dodgeLeadBase     = 0.170, -- server i-frames last 294-468ms: start early enough to absorb a hit time that is off by ~0.12s
	pingCompScale     = 1.0,   -- the whole round trip; at 0.85 the slack fell from 115 to 78 ms at 250 ms ping and parries came late
	silDummyPingScale = 0.62,  -- local client-side SiL dummy has 0ms anim download delay
	maxPingComp       = 0.42,  -- enough for a round trip of about 450 ms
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
	-- Movement (every CFrame mover is clamped by Nav.speedCap; OFF on fresh exec)
	speedCap          = 40,    -- global st/s ceiling, never above Physics.legalSpeed
	navMode           = "Path", -- "Path" = walk a real path, glide when none exists | "Underground" = capped underground glide
	flyEnabled        = false,
	flySpeed          = 40,    -- studs/s, clamped to speedCap
	speedEnabled      = false,
	walkSpeed         = 40,    -- studs/s via smooth CFrame nudge (works alongside UpdateSpeeds.luau)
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
	farmTravelSpeed     = 40,         -- studs/s approach/roam speed, clamped to speedCap
	farmAutoM1          = false,      -- auto-equip Combat & M1 when attached (yields during AP parry/dodge)
	farmTargetMode      = "HostileNPC", -- "HostileNPC" | "AllCombatNPC"
	farmPrio1           = "Selected Boss", -- "Selected Boss" | "Selected Mob" | "Nearest" | "Roam Farm" | "None"
	farmPrio2           = "Selected Mob",
	farmPrio3           = "Nearest",
	farmPrio4           = "Roam Farm",
	farmSelectedBosses  = {},         -- multi-select map: { ["Rui"] = true, ... }
	farmSelectedMobs    = {},         -- multi-select map: { ["Spider Demon"] = true, ... }
	-- Auto Mission (cross-server autoload-safe mission automation; toggle OFF on fresh exec)
	autoMissionEnabled    = false,    -- master toggle; saved with the config so it continues after a teleport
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
end

do -- 02_game_adapter.lua
-- ============================================================================
-- FLUFFY (DEMON HUNTER) — 02 GAME ADAPTER (SERVER STATE, INPUTS & ORACLES)
-- Decouples Demon Hunter remotes/character flags from the universal parry engine.
-- Every remote name and character flag verified on Tokyo PlaceVersion 1869.
-- ============================================================================
local ClientCtx = rawget(_G, "__ClientCtxNS")
assert(type(ClientCtx) == "table", "[DH_AP] 01_config.lua must load before 02_game_adapter.lua")

local Players           = ClientCtx.Services.Players
local Workspace         = ClientCtx.Services.Workspace
local ReplicatedStorage = ClientCtx.Services.ReplicatedStorage
local LocalPlayer       = ClientCtx.Services.LocalPlayer

local EVENTS       = ReplicatedStorage:WaitForChild("EVENTS", 10)
local BlockRemote  = EVENTS and EVENTS:FindFirstChild("Block")
local FeintRemote  = EVENTS and EVENTS:FindFirstChild("Feint")
local PlayerEvents = EVENTS and EVENTS:FindFirstChild("playerEvents")
local DashRemote   = PlayerEvents and PlayerEvents:FindFirstChild("dash")
local EffectsRem   = EVENTS and EVENTS:FindFirstChild("Effects")
local EffectLocal  = EVENTS and EVENTS:FindFirstChild("EffectLocal")
local UpdateBall   = EVENTS and EVENTS:FindFirstChild("UpdateBallPos")
local FruitFXRem   = EVENTS and EVENTS:FindFirstChild("FruitFX")

local Adapter = {
	blockDesired           = false,
	lastBlockSendAt        = 0,
	lastBlockPressSendAt   = 0,
	lastBlockReleaseSendAt = 0,
	lastParryStartAt       = 0,
	lastParryEndAt         = 0,
	lastDodgeSendAt        = 0,
	lastFeintSendAt        = 0,
	lastM1FireAt           = 0,
	lastLocalAttackAt      = 0,
	activeAnimFXCount      = 0,
	lastParryOnAt          = 0,
	lastParryDurMs         = 0,
	stunEndsAt             = 0,
	lastMeasuredRttMs      = 0,
	serverParryActive      = false,
	serverBlockActive      = false,
	serverDodgeActive      = false,
	_pressInFlight         = false,
	_releaseInFlight       = false,
	_oracleCb              = nil,
	_charConns             = {},
	_boundChar             = nil,
	_watchdogRunning       = false,
}

function Adapter.getLocalCharacter()
	local char = LocalPlayer.Character
	if not char or not char.Parent then return nil, nil, nil end
	local hrp = char:FindFirstChild("HumanoidRootPart")
	local hum = char:FindFirstChildOfClass("Humanoid")
	if not hrp or not hum or hum.Health <= 0 then return nil, nil, nil end
	return char, hrp, hum
end

function Adapter.getEntityFolder()
	return Workspace:FindFirstChild("Live")
end

-- Mirrors ReplicatedStorage/Info/Combat.luau:GetStyleNameFromCharacter + Weapons.luau
function Adapter.resolveWeaponStyle(model)
	if not model or not model.Parent then return "Katana" end
	-- Check ForceCombatStyle overrides first
	local hi, lo = nil, nil
	for _, ch in ipairs(model:GetChildren()) do
		if ch.Name == "ForceCombatStyle" and ch:IsA("StringValue") then
			if ch:GetAttribute("LowPriority") then
				lo = lo or ch.Value
			elseif not hi then
				hi = ch.Value
			end
		end
	end
	if hi or lo then return hi or lo end

	local race = model:GetAttribute("Race")
	local isHuman = (race == "Human")
	local hybrid = (not isHuman) and (model:GetAttribute("Hybrid") == true)
	local breath = model:GetAttribute("Breath")
	local variant = model:GetAttribute("WeaponVariantEnabled") and model:GetAttribute("WeaponVariant")

	if model:GetAttribute("Heavenly") then return "Fist" end

	if isHuman or hybrid then
		if (hybrid and model:GetAttribute("DemonFinalSelection") ~= true)
			or (not hybrid and model:GetAttribute("FinalSelection") ~= true) then
			return "Bokken"
		end
		if breath == "Stone" then return "Axe and Flail" end
		if breath == "Love" then return "Whip Blade" end
		if breath == "Breathless" then return "Tanto and Shotgun" end
		if type(variant) == "string" and variant ~= "" then return variant end
		if breath == "Beast" then return "Dual Katanas" end
		if breath == "Sound" then return "Dual Chained Cleavers" end
		if breath == "Insect" then return "Stinger Katana" end
		return "Katana"
	end

	local bda = model:FindFirstChild("StyleBDALoaded")
	if bda and bda:IsA("StringValue") and bda.Value ~= "" then
		if bda.Value == "Hairo" and model:FindFirstChild("HairoForm") then
			return "HairoForm"
		end
		return bda.Value
	end
	return "Fist"
end

function Adapter.resolveWeaponReachMult(model)
	if not ClientCtx.Cfg.useWeaponScale then return 1.0 end
	local style = Adapter.resolveWeaponStyle(model)
	local tbl = ClientCtx.Catalogs and ClientCtx.Catalogs.WEAPON_REACH_MULT
	return (tbl and tbl[style]) or 1.0
end

-- Mirrors Info/Combat.luau:ValidateTarget + SharedFunctions/CanBeHit + PvPShieldBlocks
function Adapter.isHostile(model)
	local myChar = LocalPlayer.Character
	if not model or not myChar or model == myChar or not model.Parent then return false end
	if not model:IsA("Model") then return false end

	-- Allow Live SiL test dummy when explicitly flagged & SiLMode is active
	if ClientCtx.SiLMode and model:GetAttribute("__DH_SIL_DUMMY") == true then
		return true
	end

	local hum = model:FindFirstChildOfClass("Humanoid")
	local hrp = model:FindFirstChild("HumanoidRootPart")
	if not hum or not hrp or hum.Health <= 0 then return false end

	-- Non-combat / protected attributes from CanBeHit.luau
	if model:GetAttribute("NoTarget") or model:GetAttribute("STATIC_NPC") or model:FindFirstChild("Forcefield") then
		return false
	end

	-- Gauntlet arena isolation (Combat.luau:152-161)
	local myArena = myChar:GetAttribute("GauntletArena")
	local thArena = model:GetAttribute("GauntletArena")
	if (myArena or thArena) and myArena ~= thArena then
		return false
	end

	-- Friendly NPC check (Combat.luau:163-172)
	local friendlyRace = model:GetAttribute("FriendlyToRace")
	local myRace = myChar:GetAttribute("Race")
	if friendlyRace and myRace and friendlyRace == myRace then
		return false
	end

	-- PvP shield check between players (PvPShieldBlocks.luau)
	local otherPlr = Players:GetPlayerFromCharacter(model)
	if otherPlr then
		if not Workspace:GetAttribute("PvPShieldDisabled") then
			local myShield = LocalPlayer:GetAttribute("PvPShield") == true and not LocalPlayer:GetAttribute("PvPShieldPaused")
			local otShield = otherPlr:GetAttribute("PvPShield") == true and not otherPlr:GetAttribute("PvPShieldPaused")
			if (myShield or otShield) and not myChar:GetAttribute("battling") and not myArena then
				return false
			end
		end
		if ClientCtx.Cfg.ignoreSameRace and myRace and model:GetAttribute("Race") == myRace then
			return false
		end
	end

	return true
end

-- Seen in Plains PV1007: a hit stuns 0.65 s (its Length attribute says so), a blocked one 0.85 to 0.89 s.
local HIT_STUN, BLOCK_STUN = 0.65, 0.9
local STUN_MARGIN = 0.03
local PARRY_WINDOW = 0.24

-- Block is a toggle, so a second press or release must wait until the server has answered the first.
local function togglesInFlight(now)
	local window = ClientCtx.getPingSec() * 1.45 + 0.16
	return Adapter._pressInFlight and now - Adapter.lastBlockPressSendAt < window,
		Adapter._releaseInFlight and now - Adapter.lastBlockReleaseSendAt < window
end

-- Reads REAL live server-replicated defense state from LocalPlayer.Character
function Adapter.getDefenseState()
	local now = os.clock()
	local char, hrp, hum = Adapter.getLocalCharacter()
	if not char then
		return {
			alive = false, canParry = false, canDodge = false, canBlock = false,
			isParrying = false, isBlocking = false, isDodging = false,
			isStunned = true, isSwinging = false, canFeintNow = false,
			posture = 0, postureMax = 150, posturePct = 0,
		}
	end

	local isParrying  = char:FindFirstChild("Parry") ~= nil
	local isPingParry = char:FindFirstChild("PingParry") ~= nil
	local isBlocking  = char:FindFirstChild("Blocking") ~= nil
	local isDodging   = (char:FindFirstChild("Dodge") ~= nil) or (char:FindFirstChild("BigDodge") ~= nil)
	local hasNLCD     = char:FindFirstChild("NLCDSABL") ~= nil

	-- Hit stun does not stop a guard: the server raised it for presses that arrived 0.04 to 0.31 s into one. It does
	-- stop a dash, and that takes a round trip too, so one sent that long before the stun ends arrives right after it.
	local hasStun = char:FindFirstChild("Stun") ~= nil
	local inHitStun = hasStun and Adapter.stunEndsAt - now > ClientCtx.getPingSec() - STUN_MARGIN
	-- Lock states (IsNotStunned.luau, LaunchGuard.luau)
	local isStunned = (char:FindFirstChild("Ragdoll") ~= nil)
		or (char:FindFirstChild("Grabbed") ~= nil)
		or (char:FindFirstChild("PauseCharacter") ~= nil)
		or (char:FindFirstChild("Disabled") ~= nil)
		or (char:FindFirstChild("Guardbreak") ~= nil)
		or hum.Sit

	-- Swinging state: Layer 1 (_G.MySwingingState BoolValue + feintTrigger/feintMove) + Layer 2 (recent local M1)
	local states = char:FindFirstChild("States")
	local swingBool = nil
	if _G.MySwingingState and states then
		local sv = states:FindFirstChild(_G.MySwingingState)
		if sv and sv:IsA("BoolValue") then swingBool = sv.Value end
	end
	local hasFeintTrig = (char:FindFirstChild("feintTrigger") ~= nil) or (char:FindFirstChild("feintMove") ~= nil)
	local hasFeintCD   = char:FindFirstChild("FeintCD") ~= nil
	local animFXCount  = Adapter.activeAnimFXCount or 0
	-- A swing counts only while its effect, a feintTrigger or an M1 from the last 0.22 s is there
	local isSwinging   = (swingBool == true)
		or (animFXCount > 0)
		or hasFeintTrig
		or ((now - Adapter.lastM1FireAt) < 0.22)
	local canFeintNow  = hasFeintTrig and (not hasFeintCD)

	-- Posture DoubleConstrainedValue (0..150; full=150, drains toward 0 on hits)
	local postObj = char:FindFirstChild("Posture")
	local posture = postObj and postObj.Value or 150
	local postureMax = (postObj and postObj.MaxValue and postObj.MaxValue > 0) and postObj.MaxValue or 150
	local posturePct = math.clamp(posture / postureMax, 0, 1)

	local phys = ClientCtx.Physics
	local pressInFlight, releaseInFlight = togglesInFlight(now)
	if Adapter._pressInFlight and not pressInFlight then Adapter._pressInFlight = false end
	if Adapter._releaseInFlight and not releaseInFlight then Adapter._releaseInFlight = false end

	-- Blocking is the server's own lock: about 0.9 s after a miss, gone 10 ms after a parry that landed. The next press
	-- is accepted as soon as it is gone, so the remaining time is only an estimate for the log.
	local parryCdRem = isBlocking and math.max(0, phys.parryCooldown - (now - Adapter.lastParryStartAt)) or 0
	local dodgeCdRem = math.max(0, phys.dodgeCooldown - (now - Adapter.lastDodgeSendAt))

	-- One press is both: it parries early on and blocks after that
	local guardReady = (not isStunned)
		and (not isBlocking)
		and (not hasNLCD)
		and (not pressInFlight)
		and (not releaseInFlight)

	-- Dash check mirroring MovementController/CanDash.luau (note: Blocking is allowed!)
	local noDash = (char:FindFirstChild("isDashing") ~= nil and char:FindFirstChild("dashcdreset") == nil)
		or (char:FindFirstChild("NoDash") ~= nil)
		or (char:FindFirstChild("Floating") ~= nil)
		or (char:FindFirstChild("MovementImpaired") ~= nil)
		or (char:FindFirstChild("Bogged") ~= nil)
	local dodgeReady = (not isStunned)
		and (not inHitStun)
		and (not isDodging)
		and (not noDash)
		and (dodgeCdRem <= 0)

	-- How much longer a hit is parried by the press already made
	local parryLeft = 0
	if pressInFlight then
		parryLeft = Adapter.lastBlockPressSendAt + ClientCtx.getPingSec() + PARRY_WINDOW - now
	elseif isBlocking and isParrying then
		parryLeft = Adapter.lastParryOnAt + PARRY_WINDOW - now
	end

	return {
		alive             = true,
		parryLeft         = parryLeft,
		char              = char,
		hrp               = hrp,
		hum               = hum,
		isParrying        = isParrying or isPingParry,
		isCoreParry       = isParrying,
		isBlocking        = isBlocking,
		isDodging         = isDodging,
		isStunned         = isStunned,
		hasStun           = hasStun,
		inHitStun         = inHitStun,
		isUsingSkill      = char:FindFirstChild("UsingSkill") ~= nil,
		isSwinging        = isSwinging,
		canFeintNow       = canFeintNow,
		hasFeintCD        = hasFeintCD,
		activeAnimFX      = animFXCount,
		parryCdRemMs      = math.floor(parryCdRem * 1000),
		dodgeCdRemMs      = math.floor(dodgeCdRem * 1000),
		lastMeasuredRttMs = Adapter.lastMeasuredRttMs,
		posture           = posture,
		postureMax        = postureMax,
		posturePct        = posturePct,
		canParry          = guardReady,
		canBlock          = guardReady,
		canDodge          = dodgeReady,
	}
end

-- Toggle-safe Block/Parry PRESS (never double-fires into an unintended release)
function Adapter.pressBlock()
	if not BlockRemote then return false end
	local char = LocalPlayer.Character
	if not char then return false end
	local now = os.clock()
	local pressInFlight, releaseInFlight = togglesInFlight(now)

	-- Already pressing (in-flight) -> do not double-toggle
	if pressInFlight then
		Adapter.blockDesired = true
		return true
	end
	-- Already blocking on server and NOT releasing -> stay blocking
	if char:FindFirstChild("Blocking") and not releaseInFlight then
		Adapter.blockDesired = true
		return true
	end
	Adapter.blockDesired = true
	Adapter._pressInFlight = true
	Adapter._releaseInFlight = false
	Adapter.lastBlockPressSendAt = now
	Adapter.lastBlockSendAt = now
	Adapter.lastParryStartAt = now
	BlockRemote:FireServer()
	return true
end

-- Toggle-safe Block RELEASE with in-flight guard & anti-stuck watchdog
function Adapter.releaseBlock()
	if not BlockRemote then return false end
	Adapter.blockDesired = false
	local char = LocalPlayer.Character
	if not char then return false end
	local now = os.clock()
	local pressInFlight, releaseInFlight = togglesInFlight(now)

	-- Do not send a second toggle while the release is still on its way
	if releaseInFlight then
		return true
	end

	if char:FindFirstChild("Blocking") then
		Adapter._releaseInFlight = true
		Adapter._pressInFlight = false
		Adapter.lastBlockReleaseSendAt = now
		Adapter.lastBlockSendAt = now
		BlockRemote:FireServer()
	elseif pressInFlight then
		-- Press is still in-flight to server! Schedule a single watchdog release once Blocking lands.
		if not Adapter._watchdogRunning then
			Adapter._watchdogRunning = true
			task.spawn(function()
				local deadline = os.clock() + ClientCtx.getPingSec() * 1.6 + 0.28
				while ClientCtx.isAlive() and (not Adapter.blockDesired) and os.clock() < deadline do
					local c = LocalPlayer.Character
					if c and c:FindFirstChild("Blocking") and (not Adapter._releaseInFlight) then
						local tNow = os.clock()
						Adapter._releaseInFlight = true
						Adapter._pressInFlight = false
						Adapter.lastBlockReleaseSendAt = tNow
						Adapter.lastBlockSendAt = tNow
						BlockRemote:FireServer()
						break
					end
					task.wait(0.025)
				end
				Adapter._watchdogRunning = false
			end)
		end
	end
	return true
end

-- 4-way raycast safe dodge direction solver (avoids walls, SnakeSuper barriers, and cliffs)
function Adapter.solveRollDirection(hrp, threatOrigin)
	local cf = hrp.CFrame
	local dirs = {
		{ name = "Right", vec = cf.RightVector },
		{ name = "Left",  vec = -cf.RightVector },
		{ name = "Back",  vec = -cf.LookVector },
		{ name = "Front", vec = cf.LookVector },
	}
	local rp = RaycastParams.new()
	rp.FilterType = Enum.RaycastFilterType.Exclude
	rp.RespectCanCollide = true
	local excl = {}
	for _, n in ipairs({ "Live", "Thrown", "Heads" }) do
		local f = Workspace:FindFirstChild(n)
		if f then excl[#excl + 1] = f end
	end
	rp.FilterDescendantsInstances = excl

	-- Compute horizontal vector away from threat
	local away = Vector3.zero
	if threatOrigin then
		local d = hrp.Position - threatOrigin
		d = Vector3.new(d.X, 0, d.Z)
		if d.Magnitude > 0.1 then away = d.Unit end
	end

	local bestName, bestScore = "Right", -1e9
	local probeDist = 14.0
	for _, entry in ipairs(dirs) do
		local hvec = Vector3.new(entry.vec.X, 0, entry.vec.Z)
		if hvec.Magnitude > 0.01 then
			hvec = hvec.Unit
			local wallHit = Workspace:Raycast(hrp.Position, hvec * probeDist, rp)
			local clearDist = wallHit and wallHit.Distance or probeDist
			-- Check ground at destination to avoid rolling off cliffs (skip check in Sky-Arena if needed)
			local dest = hrp.Position + hvec * math.min(clearDist - 1.0, 10.0)
			local groundHit = Workspace:Raycast(dest + Vector3.new(0, 2, 0), Vector3.new(0, -18, 0), rp)
			local groundBonus = groundHit and 4.0 or -3.0
			-- Prefer lateral or away from threat; penalize rolling directly into attacker
			local alignScore = 0
			if away.Magnitude > 0.1 then
				local dot = hvec:Dot(away)
				if dot > 0.25 then alignScore = 5.0
				elseif dot > -0.35 then alignScore = 6.5 -- sideways is best
				else alignScore = -4.0 end
			end
			local score = clearDist + groundBonus + alignScore
			if score > bestScore then
				bestScore = score
				bestName = entry.name
			end
		end
	end
	return bestName
end

-- Fires real server Dash/Dodge remote + gentle physical BodyVelocity (never violates LaunchGuard 600 cap)
function Adapter.fireDodge(threatOrigin, forcedDir)
	if not DashRemote then return false, nil end
	local char, hrp, hum = Adapter.getLocalCharacter()
	if not char then return false, nil end

	local phys = ClientCtx.Physics
	local dirName = forcedDir or Adapter.solveRollDirection(hrp, threatOrigin)
	local dashLen = phys.dashLength
	local wasBlocking = (char:FindFirstChild("Blocking") ~= nil) or Adapter.blockDesired

	Adapter.lastDodgeSendAt = os.clock()
	DashRemote:FireServer(dirName, dashLen)

	-- Apply matching physical dash impulse (capped well below LaunchGuard 600 limit)
	-- Skip physical BodyVelocity in SiL mode if caller requests stationary oracle testing
	if not (ClientCtx.SiLMode and ClientCtx.SiLStationaryDodge) then
		local dirVec = ({
			Front = hrp.CFrame.LookVector,
			Back  = -hrp.CFrame.LookVector,
			Left  = -hrp.CFrame.RightVector,
			Right = hrp.CFrame.RightVector,
		})[dirName] or hrp.CFrame.RightVector
		local flat = Vector3.new(dirVec.X, 0, dirVec.Z)
		if flat.Magnitude > 0.01 then flat = flat.Unit end

		local oldBv = hrp:FindFirstChild("dashvelocity")
		if oldBv then pcall(function() oldBv:Destroy() end) end

		local bv = Instance.new("BodyVelocity")
		bv.Name = "dashvelocity"
		bv.MaxForce = Vector3.new(60000, 0, 60000)
		bv.Velocity = flat * math.min(phys.dashSpeed, phys.maxSafeVelocity)
		bv.Parent = hrp
		game:GetService("Debris"):AddItem(bv, dashLen)
	end

	-- A dash keeps Blocking on, so release it afterwards
	if wasBlocking then
		task.delay(0.08, function()
			if ClientCtx.isAlive() and not Adapter.blockDesired then
				Adapter.releaseBlock()
			end
		end)
	end

	return true, dirName
end

-- 2-layer verified Mid-Swing Feint (mirrors PlayerControls:Feint(true) + ChildAdded retry for both low & high RTT)
function Adapter.tapFeintAsync(onReadyAfterFeint)
	if not FeintRemote then
		if onReadyAfterFeint then onReadyAfterFeint(false) end
		return
	end
	local char = LocalPlayer.Character
	if not char or char:FindFirstChild("FeintCD") then
		if onReadyAfterFeint then onReadyAfterFeint(false) end
		return
	end
	task.spawn(function()
		local phys = ClientCtx.Physics
		-- Send at once: at 200 to 350 ms ping it still has to fit the server's 216 ms feintTrigger window
		Adapter.lastFeintSendAt = os.clock()
		FeintRemote:FireServer()
		-- On low ping (<150ms), if feintTrigger appears shortly after and FeintCD hasn't fired, send a follow-up tap
		local t0 = os.clock()
		local retrySent = false
		local waitTotal = phys.feintBlockGap or 0.14
		while ClientCtx.isAlive() and (os.clock() - t0) < waitTotal do
			local c = LocalPlayer.Character
			if c and (not retrySent) and (not c:FindFirstChild("FeintCD")) and (not c:FindFirstChild("Feinting")) then
				if (c:FindFirstChild("feintTrigger") or c:FindFirstChild("feintMove")) and (os.clock() - t0) >= 0.04 then
					retrySent = true
					Adapter.lastFeintSendAt = os.clock()
					FeintRemote:FireServer()
				end
			end
			task.wait(0.015)
		end
		if ClientCtx.isAlive() and onReadyAfterFeint then
			onReadyAfterFeint(true)
		end
	end)
end

-- Real Server-Oracle binding on LocalPlayer.Character (ChildAdded / ChildRemoved)
local function bindCharacterOracle(char)
	for _, c in ipairs(Adapter._charConns) do pcall(function() c:Disconnect() end) end
	table.clear(Adapter._charConns)
	Adapter._boundChar = char
	Adapter.blockDesired = false
	Adapter._pressInFlight = false
	Adapter._releaseInFlight = false
	Adapter.activeAnimFXCount = 0
	Adapter.serverParryActive = false
	Adapter.serverBlockActive = false
	Adapter.serverDodgeActive = false
	if not char then return end

	-- Count any pre-existing AnimationFX_* children
	for _, ch in ipairs(char:GetChildren()) do
		if ch.Name:sub(1, 12) == "AnimationFX_" then
			Adapter.activeAnimFXCount += 1
		end
	end

	local function emit(kind, name, extra)
		if Adapter._oracleCb then
			pcall(Adapter._oracleCb, kind, name, extra)
		end
	end

	table.insert(Adapter._charConns, char.ChildAdded:Connect(function(ch)
		local n = ch.Name
		local now = os.clock()
		if n == "Parry" or n == "PingParry" then
			Adapter.serverParryActive = true
			if n == "Parry" then
				local answersPress = Adapter.lastParryOnAt < Adapter.lastBlockPressSendAt
				Adapter.lastParryOnAt = now
				if answersPress and Adapter.lastBlockPressSendAt > 0 and (now - Adapter.lastBlockPressSendAt) < 1.2 then
					Adapter.lastMeasuredRttMs = math.floor((now - Adapter.lastBlockPressSendAt) * 1000)
				end
			end
			emit("PARRY_ON", n, Adapter.lastMeasuredRttMs)
		elseif n == "Blocking" then
			Adapter.serverBlockActive = true
			Adapter._pressInFlight = false
			emit("BLOCK_ON", n)
			if (not Adapter.blockDesired) and (not Adapter._releaseInFlight) then
				task.defer(Adapter.releaseBlock)
			end
		elseif n == "Dodge" or n == "BigDodge" then
			Adapter.serverDodgeActive = true
			emit("DODGE_ON", n, ch:IsA("StringValue") and ch.Value or nil)
		elseif n == "Hit" or n == "Stun" or n == "Guardbreak" then
			-- Stun comes first and Hit in the same frame, unless the hit was blocked
			local length = n == "Hit" and (tonumber(ch:GetAttribute("Length")) or HIT_STUN) or BLOCK_STUN
			Adapter.stunEndsAt = now + length
			Adapter.lastM1FireAt = 0
			Adapter.lastLocalAttackAt = 0
			emit("DAMAGE_FLAG", n)
		elseif n == "Feinting" then
			Adapter.lastM1FireAt = 0
			Adapter.lastLocalAttackAt = 0
		elseif n:sub(1, 12) == "AnimationFX_" then
			Adapter.activeAnimFXCount += 1
			Adapter.lastLocalAttackAt = now
		end
	end))

	table.insert(Adapter._charConns, char.ChildRemoved:Connect(function(ch)
		local n = ch.Name
		local now = os.clock()
		if n == "Parry" then
			Adapter.lastParryEndAt = now
			local durMs = Adapter.lastParryOnAt > 0 and math.floor((now - Adapter.lastParryOnAt) * 1000) or 0
			Adapter.lastParryDurMs = durMs
			if not char:FindFirstChild("PingParry") then Adapter.serverParryActive = false end
			emit("PARRY_OFF", n, ("dur=%dms"):format(durMs))
		elseif n == "PingParry" then
			if not char:FindFirstChild("Parry") then Adapter.serverParryActive = false end
			emit("PARRY_OFF", n)
		elseif n == "Blocking" then
			Adapter.serverBlockActive = false
			Adapter._releaseInFlight = false
			if not Adapter._pressInFlight then
				Adapter.blockDesired = false
			end
			emit("BLOCK_OFF", n)
		elseif n == "Dodge" or n == "BigDodge" then
			if not char:FindFirstChild("Dodge") and not char:FindFirstChild("BigDodge") then
				Adapter.serverDodgeActive = false
			end
			emit("DODGE_OFF", n)
		elseif n:sub(1, 12) == "AnimationFX_" then
			Adapter.activeAnimFXCount = math.max(0, (Adapter.activeAnimFXCount or 1) - 1)
			if Adapter.activeAnimFXCount == 0 then
				Adapter.lastM1FireAt = 0
				Adapter.lastLocalAttackAt = 0
			end
		end
	end))

	-- Also watch local player's own Animator so ANY M1/skill swing (PC, mobile, controller, scripted)
	-- is detected immediately before feintTrigger even replicates from server
	local hum = char:FindFirstChildOfClass("Humanoid")
	local localAn = hum and hum:FindFirstChildOfClass("Animator")
	if localAn then
		table.insert(Adapter._charConns, localAn.AnimationPlayed:Connect(function(tr)
			local anim = tr and tr.Animation
			local id = anim and tostring(anim.AnimationId or ""):match("(%d+)")
			if id and ClientCtx.Catalogs and ClientCtx.Catalogs.ATTACKS and ClientCtx.Catalogs.ATTACKS[id] then
				Adapter.lastLocalAttackAt = os.clock()
			end
		end))
	end

	-- Our own M1 clicks, for feint detection
	local states = char:FindFirstChild("States")
	local m1State = states and states:FindFirstChild("M1")
	if m1State and m1State:IsA("BoolValue") then
		table.insert(Adapter._charConns, m1State.Changed:Connect(function(v)
			if v == true then Adapter.lastM1FireAt = os.clock() end
		end))
	end
end

function Adapter.bindServerOracle(cb)
	Adapter._oracleCb = cb
	if LocalPlayer.Character then
		bindCharacterOracle(LocalPlayer.Character)
	end
	ClientCtx.regConn(LocalPlayer.CharacterAdded:Connect(function(c)
		task.defer(bindCharacterOracle, c)
	end))
	ClientCtx.regConn(ClientCtx.Services.UserInputService.InputBegan:Connect(function(input, gp)
		if not gp and input.UserInputType == Enum.UserInputType.MouseButton1 then
			Adapter.lastM1FireAt = os.clock()
		end
	end))
	ClientCtx.regCleanup(function()
		for _, c in ipairs(Adapter._charConns) do pcall(function() c:Disconnect() end) end
		table.clear(Adapter._charConns)
		-- Ensure we never leave the player stuck holding Block on unload
		local c = LocalPlayer.Character
		if c and c:FindFirstChild("Blocking") and BlockRemote then
			pcall(function() BlockRemote:FireServer() end)
		end
	end)
end

-- Effect packets no longer carry objects themselves but { __EffectObjectReference = name }, the name of an ObjectValue
-- in ReplicatedStorage.Runtime.EffectObjectReferences (Modules/EffectObjectReference.luau). May wait briefly for it.
local REFERENCE_WAIT = 0.25
function Adapter.resolveObjects(value)
	if type(value) ~= "table" then return value end
	local name = value.__EffectObjectReference
	if type(name) == "string" then
		local runtime = ClientCtx.Services.ReplicatedStorage:FindFirstChild("Runtime")
		local folder = runtime and runtime:FindFirstChild("EffectObjectReferences")
		local holder = folder and (folder:FindFirstChild(name) or folder:WaitForChild(name, REFERENCE_WAIT))
		return holder and holder.Value
	end
	local resolved = {}
	for key, item in pairs(value) do resolved[key] = Adapter.resolveObjects(item) end
	return resolved
end

-- Channel B VFX / Network Packet binding
function Adapter.bindVisualPackets(onPacket)
	if EffectsRem and EffectsRem:IsA("RemoteEvent") then
		ClientCtx.regConn(EffectsRem.OnClientEvent:Connect(function(name, data)
			if ClientCtx.isAlive() then pcall(onPacket, "Effects", name, data) end
		end))
	end
	if EffectLocal and EffectLocal:IsA("BindableEvent") then
		ClientCtx.regConn(EffectLocal.Event:Connect(function(name, data)
			if ClientCtx.isAlive() then pcall(onPacket, "EffectLocal", name, data) end
		end))
	end
	if UpdateBall and UpdateBall:IsA("RemoteEvent") then
		ClientCtx.regConn(UpdateBall.OnClientEvent:Connect(function(owner, pos)
			if ClientCtx.isAlive() then pcall(onPacket, "UpdateBallPos", owner, pos) end
		end))
	end
	if FruitFXRem and FruitFXRem:IsA("RemoteEvent") then
		ClientCtx.regConn(FruitFXRem.OnClientEvent:Connect(function(kind, a, b)
			if ClientCtx.isAlive() then pcall(onPacket, "FruitFX", kind, { a = a, b = b }) end
		end))
	end
end

ClientCtx.Adapter = Adapter
end

do -- 03_catalogs.lua
-- ============================================================================
-- DEMON HUNTER AUTO-PARRY — 03 CATALOGS
-- Sourced from ReplicatedStorage.Assets.Animations (PlaceVersion 1869), Info/Components.luau,
-- Info/Weapons.luau and LocalEffectModules. Animations without hit markers have an estimated hitAt
-- (arm kinematics). Entries measured against a real attacker say so.
-- ============================================================================
local ClientCtx = rawget(_G, "__ClientCtxNS")
assert(type(ClientCtx) == "table", "[DH_AP] 01_config.lua must load before 03_catalogs.lua")

local Catalogs = {}

-- Speed curve of the common demon punches, measured over 44 live swings (PV1066):
-- 0.6x until track position 0.21-0.35 (median 0.26), then 1.0x until the hit.
local NPC_RELEASE = { windup = 0.6, at = 0.26, speed = 1 }

-- Weapon hitbox scale (Info/Weapons.luau)
Catalogs.WEAPON_REACH_MULT = {
	["Tanto"]                 = 0.80,
	["Tanto and Shotgun"]     = 0.85,
	["Katana"]                = 1.00,
	["Bokken"]                = 1.00,
	["Dual Katanas"]          = 1.02,
	["Stinger Katana"]        = 1.02,
	["Dual Chained Cleavers"] = 1.12,
	["Naginata"]              = 1.18,
	["Axe and Flail"]         = 1.65,
	["Axe and Flail Old"]     = 1.60,
	["Whip Blade"]            = 1.70,
}

-- Counter stances: NEVER parry on stance; record attacker counter state
Catalogs.COUNTER_STANCES = {
	["127455658277926"] = { name = "BiwaCounter1", path = "Skills.BiwaCounter1", len = 1.5 },
	["88279774840551"] = { name = "CompassIdle", path = "Skills.CompassIdle", len = 1.5 },
	["93526805085963"] = { name = "DeadCalmIdle", path = "Skills.DeadCalmIdle", len = 9.899 },
	["75592859905197"] = { name = "FlowerCounter", path = "Skills.FlowerCounter", len = 1.233 },
	["92290385806532"] = { name = "HatredCounter", path = "Skills.HatredCounter", len = 1.5 },
	["83182746744301"] = { name = "MistCounterStart", path = "Skills.MistCounterStart", len = 2.15 },
	["97577772044621"] = { name = "Muzan Counter1", path = "Skills.Muzan Counter1", len = 0.666 },
}

-- Non-threats: Idle, Walk, Run, Block, Parry, Emote, Dash, Victim, Chase, Disguise, shared Walk placeholder
Catalogs.NON_THREATS = {
	["507765000"] = true, -- ReplicatedStorage.Assets.Misc.LocalEffectModules.Wolf Form.Rig.Animate.jump.JumpAnim
	["507765644"] = true, -- ReplicatedStorage.Assets.Misc.LocalEffectModules.Wolf Form.Rig.Animate.climb.ClimbAnim
	["507766388"] = true, -- ReplicatedStorage.Assets.Misc.LocalEffectModules.Wolf Form.Rig.Animate.idle.Animation1
	["507766666"] = true, -- ReplicatedStorage.Assets.Misc.LocalEffectModules.Wolf Form.Rig.Animate.idle.Animation2
	["507767968"] = true, -- ReplicatedStorage.Assets.Misc.LocalEffectModules.Wolf Form.Rig.Animate.fall.FallAnim
	["507768375"] = true, -- ReplicatedStorage.Assets.Misc.LocalEffectModules.Wolf Form.Rig.Animate.toolnone.ToolNoneAnim
	["507770239"] = true, -- ReplicatedStorage.Assets.Misc.LocalEffectModules.Wolf Form.Rig.Animate.wave.WaveAnim
	["507770453"] = true, -- ReplicatedStorage.Assets.Misc.LocalEffectModules.Wolf Form.Rig.Animate.point.PointAnim
	["507770677"] = true, -- ReplicatedStorage.Assets.Misc.LocalEffectModules.Wolf Form.Rig.Animate.cheer.CheerAnim
	["507770818"] = true, -- ReplicatedStorage.Assets.Misc.LocalEffectModules.Wolf Form.Rig.Animate.laugh.LaughAnim
	["507771019"] = true, -- ReplicatedStorage.Assets.Misc.LocalEffectModules.Wolf Form.Rig.Animate.dance.Animation1
	["507771955"] = true, -- ReplicatedStorage.Assets.Misc.LocalEffectModules.Wolf Form.Rig.Animate.dance.Animation2
	["507772104"] = true, -- ReplicatedStorage.Assets.Misc.LocalEffectModules.Wolf Form.Rig.Animate.dance.Animation3
	["507776043"] = true, -- ReplicatedStorage.Assets.Misc.LocalEffectModules.Wolf Form.Rig.Animate.dance2.Animation1
	["507776720"] = true, -- ReplicatedStorage.Assets.Misc.LocalEffectModules.Wolf Form.Rig.Animate.dance2.Animation2
	["507776879"] = true, -- ReplicatedStorage.Assets.Misc.LocalEffectModules.Wolf Form.Rig.Animate.dance2.Animation3
	["507777268"] = true, -- ReplicatedStorage.Assets.Misc.LocalEffectModules.Wolf Form.Rig.Animate.dance3.Animation1
	["507777451"] = true, -- ReplicatedStorage.Assets.Misc.LocalEffectModules.Wolf Form.Rig.Animate.dance3.Animation2
	["507777623"] = true, -- ReplicatedStorage.Assets.Misc.LocalEffectModules.Wolf Form.Rig.Animate.dance3.Animation3
	["522635514"] = true, -- ReplicatedStorage.Assets.Misc.LocalEffectModules.Wolf Form.Rig.Animate.toolslash.ToolSlashAnim
	["522638767"] = true, -- ReplicatedStorage.Assets.Misc.LocalEffectModules.Wolf Form.Rig.Animate.toollunge.ToolLungeAnim
	["913376220"] = true, -- ReplicatedStorage.Assets.Misc.LocalEffectModules.Wolf Form.Rig.Animate.run.RunAnim
	["913384386"] = true, -- ReplicatedStorage.Assets.Misc.LocalEffectModules.Wolf Form.Rig.Animate.swim.Swim
	["913389285"] = true, -- ReplicatedStorage.Assets.Misc.LocalEffectModules.Wolf Form.Rig.Animate.swimidle.SwimIdle
	["913402848"] = true, -- ReplicatedStorage.Assets.Misc.LocalEffectModules.Wolf Form.Rig.Animate.walk.WalkAnim
	["2506281703"] = true, -- ReplicatedStorage.Assets.Misc.LocalEffectModules.Wolf Form.Rig.Animate.sit.SitAnim
	["12378268811"] = true, -- NPCAnimPacks.Random.1.AnimPack.Idle
	["12378278284"] = true, -- NPCAnimPacks.Random.1.AnimPack.Run
	["12378375317"] = true, -- NPCAnimPacks.Random.2.AnimPack.Idle
	["12381863669"] = true, -- NPCAnimPacks.Random.1.AnimPack.Walk
	["12934346904"] = true, -- NPCAnimPacks.Random.2.AnimPack.Run
	["14366558676"] = true, -- ReplicatedStorage.Assets.Misc.LocalEffectModules.Wolf Form.Rig.Animate.mood.Animation1
	["14876461871"] = true, -- NPCAnimPacks.Custom.Hand_Demon.AnimPack.Idle
	["14878317306"] = true, -- NPCAnimPacks.Custom.Hand_Demon.AnimPack.Run
	["15011604559"] = true, -- NPCAnimPacks.Custom.Hand_Demon.AnimPack.Walk
	["15157494948"] = true, -- ReplicatedStorage.Assets.LocalEffects.Dead Calm.WaveMain.WavesAnim
	["15332597830"] = true, -- Dragons.1.Idle
	["15332775632"] = true, -- Dragons.3.Idle
	["15332787754"] = true, -- Dragons.2.Idle
	["15332793557"] = true, -- Dragons.4.Idle
	["17167863788"] = true, -- NPCAnimPacks.Custom.MuscleDemon.AnimPack.Idle
	["17167871661"] = true, -- NPCAnimPacks.Custom.MuscleDemon.AnimPack.Walk
	["17182750553"] = true, -- NPCAnimPacks.Custom.MuscleDemon.AnimPack.Run
	["17422723930"] = true, -- Crows.Sparrow.FallAnimation
	["17422725739"] = true, -- Crows.Crow.FallAnimation
	["71032877130645"] = true, -- Combat.Hantengu.ShakeBlock
	["71050494569645"] = true, -- Combat.Douma.Idle
	["71124725794503"] = true, -- Combat.Staff.Parry
	["71427912148671"] = true, -- Skills.DragonDrum2
	["71521914504970"] = true, -- NPCAnimPacks.Custom.CrawlerDemon.AnimPack.Idle
	["71598155674530"] = true, -- WalkAnims.R15.Front
	["71606063476678"] = true, -- Dash.Left
	["71693464673019"] = true, -- Combat.Tanto and Shotgun.TrueParry2
	["71800784980591"] = true, -- Combat.BloodScythe.Block
	["72171083748057"] = true, -- Combat.Akaza.Idle
	["72333654890167"] = true, -- WalkAnims.R15.Katana60.Left
	["72364695097771"] = true, -- PickupCart
	["72450142154357"] = true, -- Combat.Axe and Flail.ShakeBlock
	["72472824094931"] = true, -- Skills.FallBack
	["72597640653546"] = true, -- Skills.Gyokko Leap Tentacle Unsummon
	["72651986080809"] = true, -- Fishing.Idle
	["72674804227298"] = true, -- Skills.FlameFinish.Start
	["72683904367853"] = true, -- Combat.Dual Chained Cleavers.SheatheHip
	["72758291564957"] = true, -- Executions.Tanto_CutHead.Target
	["73040880717044"] = true, -- NPCAnimPacks.Custom.HeadlessDemon.AnimPack.Idle
	["73066968125976"] = true, -- Combat.Douma.Run
	["73079616652147"] = true, -- Skills.Leap
	["73085499674454"] = true, -- StaticPoses.Human.6
	["73091019103735"] = true, -- Combat.Katana.UnsheatheBack
	["73163750519104"] = true, -- Ravage Victim
	["73213476038034"] = true, -- Combat.WindFan.Block
	["73357363135932"] = true, -- Emotes.Hero
	["73437350165329"] = true, -- Combat.Akaza.TrueParry1
	["73656593336158"] = true, -- Dragons.4.Summon
	["73817672256866"] = true, -- Combat.Hairo.Run
	["73870334015444"] = true, -- NPCAnimPacks.Random.1.AnimPack.Stagger 1
	["73937956401541"] = true, -- Combat.KokushiboFF.Block
	["74057797513928"] = true, -- Combat.Spike.Idle
	["74171863804123"] = true, -- ReplicatedStorage.Modules.Spiderman.Modules.Functions.AnimationController.ForwardZip.LeftForwardZip
	["74201051808309"] = true, -- ReplicatedStorage.Assets.LocalEffects.Clothes.Accessory.Cat Ears and Tail.Cat Ears.Handle.EarRig.AnimationController.Idle
	["74284505044053"] = true, -- Combat.Dual Katanas.Run
	["74417041938842"] = true, -- Skills.BigTentacleIdle
	["74459846405451"] = true, -- NPCAnimPacks.Custom.TongueDemon.AnimPack.Idle
	["74547804360466"] = true, -- Combat.MuzanFF.TrueParry1
	["75160455324896"] = true, -- Emotes.Lean
	["75202916035828"] = true, -- Combat.Lightning.Run
	["75277128401149"] = true, -- Combat.Lightning.Parry
	["75300359649859"] = true, -- Combat.Tanto and Shotgun.Parry
	["75392976089397"] = true, -- Combat.Hantengu.TrueParry2
	["75421721832054"] = true, -- Fishing.Reel
	["75691260536015"] = true, -- Combat.Katana.SheatheHip
	["75758815354917"] = true, -- NPCIdle3
	["75931702704347"] = true, -- NPCAnimPacks.Custom.TongueDemon.AnimPack.Rest1
	["75976385481560"] = true, -- Combat.Tanto and Shotgun.Block
	["76129199213789"] = true, -- Combat.KokushiboFF.ShakeBlock
	["76194470402825"] = true, -- Chest_Craftable.Fall
	["76292834197907"] = true, -- Surge.Demon.3
	["76470960774946"] = true, -- Boss.Payload.CartWalk
	["76475788610473"] = true, -- Surge.Demon.Gon
	["76538480573160"] = true, -- Combat.TanjiroFF.Parry
	["76723533490274"] = true, -- NakimeIdle
	["76764782223483"] = true, -- Combat.Hantengu.Idle
	["76869741782805"] = true, -- Executions.CutHead.Character
	["76983955324300"] = true, -- Boat.BoatForward
	["77053694908834"] = true, -- Surge.Human.Point
	["77163410578144"] = true, -- Combat.Dual Chained Cleavers.TrueParry2
	["77447348107319"] = true, -- HipIdle
	["77545566335883"] = true, -- WalkAnims.R15.Katana60.Idle
	["77623887576794"] = true, -- HipIdleDual
	["77636060833428"] = true, -- NPCAnimPacks.Custom.FishDemon.AnimPack.Death
	["78507104056265"] = true, -- Yukkuri.Idle
	["78696337180989"] = true, -- Combat.Axe and Flail Old.Idle
	["78842215884900"] = true, -- Boss.Disguise.DisguiseTakeOff
	["79046104333295"] = true, -- Combat.Lightning.ShakeBlock
	["79477131646013"] = true, -- Emotes.Party
	["79524829546840"] = true, -- Combat.Zohakuten.Idle
	["79743997619193"] = true, -- Combat.Lightning.Block
	["79854314457646"] = true, -- Combat.Dual Chained Cleavers.ShakeBlock
	["79883731468594"] = true, -- WalkAnims.R15.Back
	["79917375053107"] = true, -- Chest_Craftable.Open
	["79931060920541"] = true, -- Combat.Dual Chained Cleavers.UnsheatheBack
	["80359140198314"] = true, -- Dream Demon.Idle
	["80436772670947"] = true, -- Emotes.Sit
	["80493816586079"] = true, -- Surge.Demon.2
	["80497377363701"] = true, -- Dodges.Back
	["80922745865100"] = true, -- Combat.Douma.TrueParry1
	["80925839677370"] = true, -- FruitySamaIdle
	["80930363906764"] = true, -- Skills.ChaseMove
	["81012073776578"] = true, -- Emotes.SaiyaWalk
	["81017776537126"] = true, -- Combat.MuzanFF.Block
	["81067471921915"] = true, -- Dodges.Left
	["81191219367186"] = true, -- Combat.Zohakuten.Run
	["81374843965353"] = true, -- WalkAnims.R15.Katana60.FrontLeft
	["81744172994500"] = true, -- Combat.Katana.Clean
	["81923430265298"] = true, -- Combat.Hairo.Block
	["81968103260990"] = true, -- ReplicatedStorage.Modules.Spiderman.Modules.Functions.AnimationController.WebSlingshot.SlingshotRelease.Release
	["82181532390172"] = true, -- NPCAnimPacks.Custom.LargeDemon.AnimPack.Walk
	["82244852074979"] = true, -- IDleForDemonification
	["82324761756400"] = true, -- Enmu.Idle
	["82458979142862"] = true, -- Surge.Rage
	["82477937976042"] = true, -- Surge.Demon.Dio
	["82755799717371"] = true, -- Combat.Biwa.Parry
	["83250873494294"] = true, -- Skills.BreathlessGrabVictim
	["83333085492040"] = true, -- WalkAnims.R15.FrontLeft
	["83514972355431"] = true, -- FinalForms.KokushiboFF.Awaken
	["83521880883449"] = true, -- NPCAnimPacks.Custom.SpiderDemon.AnimPack.Walk
	["83561244048152"] = true, -- Concussed
	["83653526003434"] = true, -- Combat.Hantengu.Block
	["83858219068160"] = true, -- Dash.Right
	["83883543909057"] = true, -- FinalForms.MuzanFF.Idle
	["83912348798874"] = true, -- NPCAnimPacks.Random.1.AnimPack.Stagger 4
	["83934251773658"] = true, -- Dragons.4.DeSummon
	["84113620179860"] = true, -- Combat.Douma.Parry
	["84159852769334"] = true, -- BloodSmithIdle
	["84251135698487"] = true, -- ReplicatedStorage.Modules.Spiderman.Modules.Functions.AnimationController.WebSwing.SwingRelease.Release1
	["84414311041079"] = true, -- Combat.Muzan BDA.Idle
	["84742113012145"] = true, -- Boat.BoatIdle
	["85037736919418"] = true, -- Combat.HairoForm.Idle
	["85205220393639"] = true, -- Skills.BreathlessGrabPlayer
	["85251339569471"] = true, -- ReplicatedStorage.Modules.Spiderman.Modules.Functions.AnimationController.WallClimb.WallRun
	["85424870206512"] = true, -- ReplicatedStorage.Assets.LocalEffects.Clothes.Accessory.Cat Ears and Tail.Cat Tail.Handle.TailRig.AnimationController.Idle
	["85644657271023"] = true, -- Combat.HairoForm.ShakeBlock
	["85733279724109"] = true, -- Training.Kendo
	["85775426325356"] = true, -- Combat.Spider.Idle
	["85797761111550"] = true, -- ReplicatedStorage.Modules.Spiderman.Modules.Functions.AnimationController.WallClimb.WallIdle
	["85811294873319"] = true, -- Skills.Flame Blast Charge
	["85853777091162"] = true, -- Combat.Akaza.Parry
	["85878759913943"] = true, -- Combat.Hairo.Idle
	["86106719543925"] = true, -- Combat.Axe and Flail Old.Block
	["86225524691526"] = true, -- Combat.Dual Chained Cleavers.Run
	["86231489933483"] = true, -- ReplicatedStorage.Modules.Spiderman.Modules.Functions.AnimationController.WebSwing.SwingRunning.SwingSprintRight
	["86443296832824"] = true, -- Combat.Dual Chained Cleavers.UnsheatheHip
	["86507086083195"] = true, -- Stagger.Stagger 1
	["86511726826107"] = true, -- ReplicatedStorage.Modules.Spiderman.Modules.Functions.AnimationController.WebWings.WebWingsGlide
	["86561536523108"] = true, -- NPCAnimPacks.Custom.TongueDemon.AnimPack.Run
	["86966880856914"] = true, -- Stagger.Stagger 2
	["87028473145300"] = true, -- Combat.Obi.Parry
	["87066948540277"] = true, -- Dragons.3.DeSummon
	["87103249890374"] = true, -- Boss.StringFather.Unfreeze
	["87495513814889"] = true, -- Crows.Crow.FlyAnimation
	["87548269537311"] = true, -- Skills.BirdCharge
	["87614406336679"] = true, -- WalkAnims.R6.Back
	["87809022966437"] = true, -- NPCAnimPacks.Custom.MantisDemon.AnimPack.Rest1
	["87859211715404"] = true, -- Combat.Spike.Run
	["88361827726149"] = true, -- NPCAnimPacks.Custom.SpiderDemon.AnimPack.Run
	["88368933020993"] = true, -- Combat.Dual Katanas.Parry
	["88396023546983"] = true, -- Combat.Akaza.TrueParry2
	["88458473579337"] = true, -- NPCAnimPacks.Custom.KyojinDemon.AnimPack.Run
	["88481602003355"] = true, -- WalkAnims.R6.Front
	["88752802494604"] = true, -- Executions.CutHead.Target
	["88804272106787"] = true, -- Executions.Bite.Character
	["88961740441405"] = true, -- Boss.Disguise.DisguisePutOn
	["89091955624654"] = true, -- TravellerSit2
	["89299283508044"] = true, -- ShoulderBash.RunLoop
	["89573959449482"] = true, -- Skills.ArrowBackflip
	["89765255533152"] = true, -- Combat.Hairo.ShakeBlock
	["89851876547934"] = true, -- Combat.Axe and Flail.Idle
	["89921238071461"] = true, -- GyokkoFish.NoShoot2
	["89968305646176"] = true, -- Stagger.Stagger 4
	["90174557518149"] = true, -- Coinflip
	["90435112506871"] = true, -- DashOld.Front
	["90446287780252"] = true, -- Combat.Obi.Block
	["90574371001101"] = true, -- Executions.ImpaleFist.Target
	["90604261848533"] = true, -- Dragons.1.Summon
	["90679777688877"] = true, -- NPCAnimPacks.Custom.HeadlessDemon.AnimPack.Run
	["91256311584396"] = true, -- Combat.YoriichiDoll.OffIdle
	["91312790744279"] = true, -- SisterBlackIdle
	["91371650969236"] = true, -- Combat.Dual Katanas.TrueParry2
	["91562570472342"] = true, -- Dragons.2.DeSummon
	["91794102537496"] = true, -- Emotes.Lay 2
	["91827392930431"] = true, -- Combat.Katana.SheatheBack
	["91999381267022"] = true, -- Skills.BloodTransfiguration
	["92034976433316"] = true, -- Combat.Staff.TrueParry1
	["92077092854708"] = true, -- StaticPoses.Demon.6
	["92275516271966"] = true, -- Skills.ArrowGlide
	["92352486012343"] = true, -- MaskChangeSlayer
	["92466884073490"] = true, -- Combat.HairoForm.TrueParry2
	["92472904926239"] = true, -- Skills.ChokeSlamVictim
	["92787243797189"] = true, -- Combat.Spider.Block
	["92818399467328"] = true, -- Combat.Obi.ObiIdle
	["92944632375931"] = true, -- ReplicatedStorage.Modules.Spiderman.Modules.Functions.AnimationController.WebZip.WebZipping.WebZipping
	["93003455486621"] = true, -- Boss.Enmu.GlowLoop
	["93243444392670"] = true, -- Combat.YoriichiDoll.Idle
	["93367214679595"] = true, -- Emotes.Lay
	["93388755402986"] = true, -- MaskChange
	["93394703231548"] = true, -- DemonBody.Right Arm
	["93396940740302"] = true, -- Dragons.3.Summon
	["93612766641612"] = true, -- DemonBody.Left Leg
	["93645738434511"] = true, -- Combat.Douma.TrueParry2
	["93658055869191"] = true, -- Combat.Naginata.Idle
	["93676017152660"] = true, -- NPCAnimPacks.Random.1.AnimPack.Rest2
	["93842525312842"] = true, -- Combat.Axe and Flail.Run
	["93861154974622"] = true, -- ArrowEyeBlinkLoop
	["93899802790502"] = true, -- GourdLoop
	["94007017738578"] = true, -- Combat.YoriichiDoll.TrueParry1
	["94021425258654"] = true, -- Combat.Enmu.TentacleIdle
	["94044829899451"] = true, -- MixAnim
	["94103660327565"] = true, -- WalkAnims.R15.Katana60.FrontRight
	["94178867522065"] = true, -- Chest_Craftable.Drop
	["94226430918722"] = true, -- ShoulderBash.StartUp
	["94918941506278"] = true, -- Combat.KokushiboFF.Parry
	["95518551825330"] = true, -- OrcaBarIdle
	["96065609330732"] = true, -- GatherAnim
	["96149634439351"] = true, -- CraftingSword
	["96276302852199"] = true, -- Combat.Spike.Parry
	["96277423673585"] = true, -- Knockback
	["96428750162705"] = true, -- Skills.PowerSurge
	["96624881624923"] = true, -- Skills.Gyokko Leap Tentacle Summon
	["96828940037177"] = true, -- FinalForms.KokushiboFF.Idle
	["97057492731450"] = true, -- Chest.Open
	["97308158358083"] = true, -- Combat.YoriichiDoll.TrueParry2
	["97325013684454"] = true, -- NPCAnimPacks.Custom.CrawlerDemon.AnimPack.Run
	["97972776319486"] = true, -- Combat.BloodScythe.Parry
	["97997865474556"] = true, -- StaticPoses.Demon.4
	["98046139241322"] = true, -- Executions.ImpaleFist.Character
	["98145867883177"] = true, -- FinalForms.TanjiroFF.Awaken
	["98169287473643"] = true, -- Surge.DemonRage
	["98182297336236"] = true, -- Boss.Enmu.EnmuThinking1
	["98415653883123"] = true, -- NPCAnimPacks.Custom.LargeDemon.AnimPack.Run
	["98447922312378"] = true, -- Surge.Demon.Boxer
	["98545743570641"] = true, -- ReplicatedStorage.Modules.Spiderman.Modules.Functions.AnimationController.LeapOfFaith.Leap1
	["98667244199650"] = true, -- Skills.WingRushLanded
	["98677117736472"] = true, -- Skills.ScytheGrab
	["98680835172232"] = true, -- NPCAnimPacks.Custom.LargeDemon.AnimPack.Idle
	["98688117724237"] = true, -- Combat.Hantengu.Run
	["99132336360396"] = true, -- FinalForms.MuzanFF.Awaken
	["99326649176074"] = true, -- Skills.Beast Victim
	["99337335297335"] = true, -- StaticPoses.Demon.5
	["99518441230651"] = true, -- WalkAnims.R6.Right
	["99528423578258"] = true, -- Dash.LeftHeavenly
	["99554068128725"] = true, -- Combat.Obi.TrueParry1
	["99682257335873"] = true, -- Combat.Axe and Flail Old.Run
	["99765045923472"] = true, -- Combat.MuzanFF.Parry
	["99843053829304"] = true, -- Dash.Front
	["99866841976407"] = true, -- Combat.Arrow.Idle
	["100279971334822"] = true, -- Skills.Ravage User
	["100477467113619"] = true, -- Combat.Whip Blade.SheatheHip
	["100631553451142"] = true, -- Combat.Dual Katanas.TrueParry1
	["100940212098327"] = true, -- RatAsylumIdle
	["101069319071404"] = true, -- ClownJuggle
	["101128610132870"] = true, -- Combat.Stinger Katana.Idle
	["101261368576276"] = true, -- Skills.DragonDrum1
	["101482607036277"] = true, -- NPCAnimPacks.Custom.TallDemon.AnimPack.Walk
	["101551898863362"] = true, -- Skills.Water Pot Idle
	["101578583691768"] = true, -- Training.Strength
	["102151112773078"] = true, -- DemonEyes.DemonEye.Idle
	["102191646635081"] = true, -- DashOld.Right
	["102639112186667"] = true, -- Combat.Spider.ShakeBlock
	["103254993189084"] = true, -- Gyokko Water Prison Vase Slap Victim
	["103562858477951"] = true, -- Skills.ViolentDragVictim
	["103684694554630"] = true, -- Combat.WindFan.TrueParry2
	["103695546360383"] = true, -- Combat.Douma.ShakeBlock
	["104409602179150"] = true, -- Beg
	["104738962471002"] = true, -- Skills.Left Vines
	["104913723932922"] = true, -- Dodges.Right
	["104936623268193"] = true, -- StaticPoses.Human.2
	["104968113779441"] = true, -- Skills.String Performance, Bursting Bloom Running
	["104983918382927"] = true, -- WalkAnims.R15.Katana60.Back
	["105020957541096"] = true, -- Skills.DragonDrum4
	["105238492896304"] = true, -- Combat.HairoForm.Run
	["105286948786022"] = true, -- Surge.donut_coaster
	["105491017710559"] = true, -- Skills.HoldHandOut
	["105627687084483"] = true, -- Combat.Spike.Block
	["105702841323090"] = true, -- Combat.KokushiboFF.Idle
	["105817579246790"] = true, -- Combat.MuzanFF.Idle
	["106227292273465"] = true, -- StaticPoses.Human.1
	["106240653762186"] = true, -- Combat.Enmu.Idle
	["106357662592147"] = true, -- KneelHit
	["106400975426796"] = true, -- DemonBody.Right Leg
	["106427899633271"] = true, -- ReplicatedStorage.Modules.Spiderman.Modules.Functions.AnimationController.Sprinting.Sprinting
	["106592190167482"] = true, -- Combat.YoriichiDoll.Block
	["106610687853422"] = true, -- Combat.BloodScythe.TrueParry1
	["106622986198569"] = true, -- Boss.Enmu.EnmuThinking2
	["106706012397456"] = true, -- Emotes.Win
	["106839411784865"] = true, -- WingFlap
	["106865293006767"] = true, -- Skills.Widespread Strikes User Miss
	["106888108493630"] = true, -- Executions.Tanto_CutHead.Character
	["106927628508735"] = true, -- Yukkuri.Bounce
	["106932477321060"] = true, -- Combat.Dual Katanas.Block
	["106990821208375"] = true, -- Dash.RightHeavenly
	["107128175853687"] = true, -- Skills.LB Static
	["107164284371905"] = true, -- ReplicatedStorage.Assets.Cutscenes.BDAUnlock.PlayerAnim
	["107259290877232"] = true, -- Boss.Slasher.SlasherLaugh
	["107267479831460"] = true, -- StaticPoses.Demon.3
	["107276574658660"] = true, -- Combat.Spike.TrueParry2
	["107380632772286"] = true, -- Combat.Whip Blade.Idle
	["107737193896352"] = true, -- ReplicatedStorage.Assets.Misc.LocalEffectModules.grow_limb.Animation
	["107805900369119"] = true, -- Combat.Biwa.Idle
	["107858988921663"] = true, -- Surge.Demon.DeathTheKidIdle
	["107920478133417"] = true, -- Combat.Whip Blade.TrueParry2
	["108034976866156"] = true, -- WalkCart
	["108049898723588"] = true, -- Combat.Dual Chained Cleavers.Clean
	["108055671806931"] = true, -- DashOld.Back
	["108143526383226"] = true, -- WalkAnims.R15.Right
	["108204599839299"] = true, -- Combat.Staff.Idle
	["108279877149282"] = true, -- Skills.Muzan Counter Victim
	["108295132787019"] = true, -- Combat.Hairo.TrueParry1
	["108408191432808"] = true, -- Emotes.Jojo
	["108481446426309"] = true, -- Combat.Akaza.Block
	["108531125125374"] = true, -- Skills.DragonDrum3
	["108610086662353"] = true, -- Combat.Akaza.ShakeBlock
	["108760162239083"] = true, -- GyokkoFish.Idle1
	["109004516552809"] = true, -- Combat.Hairo.Parry
	["109014956421856"] = true, -- Skills.ViolentDrag
	["109180861055962"] = true, -- NeedleIdle
	["109398150286441"] = true, -- Combat.Fist.Idle
	["109839887235552"] = true, -- Emotes.Kneel
	["109926169296501"] = true, -- Combat.WindFan.ShakeBlock
	["110337707074301"] = true, -- StaticPoses.Human.5
	["110344397836648"] = true, -- Skills.ScytheGrabbed
	["110399215810304"] = true, -- NPCAnimPacks.Custom.HeadlessDemon.AnimPack.Rest1
	["110448524653947"] = true, -- Combat.BloodScythe.ShakeBlock
	["110496387563357"] = true, -- Surge.Demon.Seven
	["110800080373296"] = true, -- WheelsCart
	["110951047736185"] = true, -- Training.Weight
	["111206993051398"] = true, -- Combat.Dual Chained Cleavers.Block
	["111573716746867"] = true, -- Skills.ScytheGrabTarget2
	["111763375192552"] = true, -- NPCAnimPacks.Custom.MantisDemon.AnimPack.Run
	["112219784974958"] = true, -- Combat.Hantengu.Parry
	["112276689252207"] = true, -- WalkAnims.R15.Katana60.BackLeft
	["112303977900560"] = true, -- Combat.Gyokko.Idle
	["112375120991004"] = true, -- Skills.CompassNeedle
	["112406188403527"] = true, -- Skills.SwampDiveIn
	["112406737271457"] = true, -- Smith
	["112477441398103"] = true, -- Combat.Biwa.Block
	["112507378587136"] = true, -- Combat.Biwa.TrueParry1
	["112538477341286"] = true, -- WalkAnims.R15.BackRight
	["112667259178582"] = true, -- Combat.Staff.TrueParry2
	["112893089167952"] = true, -- Combat.Speed Augmentation.Idle
	["113069076936337"] = true, -- ReplicatedStorage.Modules.Spiderman.Modules.Functions.AnimationController.WebSwing.Swinging.Swinging1
	["113129336171778"] = true, -- Surge.Human.Point2
	["113326591841193"] = true, -- ReplicatedStorage.Modules.Spiderman.Modules.Functions.AnimationController.WebZip.WebZipPointLaunch.WebZipLaunch
	["113439019249593"] = true, -- DemonEyes.DemonEye.Walk
	["113721486207116"] = true, -- StaticPoses.Demon.1
	["113945806494041"] = true, -- Emotes.Caramel
	["114048688983122"] = true, -- NPCAnimPacks.Custom.SpiderDemon.AnimPack.Idle
	["114074658193494"] = true, -- NPCAnimPacks.Custom.TallDemon.AnimPack.Run
	["114117162993657"] = true, -- Run
	["114135583154550"] = true, -- GourdStart
	["114354349922028"] = true, -- Combat.Tanto and Shotgun.ShakeBlock
	["114402811519895"] = true, -- ReplicatedStorage.Modules.Spiderman.Modules.Functions.AnimationController.WallClimb.WallClimb
	["114445286681719"] = true, -- Combat.Lightning.TrueParry2
	["114547147529911"] = true, -- Combat.Whip Blade.TrueParry1
	["114566594544016"] = true, -- Combat.Tanto.Idle
	["114625436002493"] = true, -- Surge.Demon.1
	["115453815231914"] = true, -- Boss.Payload.CartIdle
	["115886622311202"] = true, -- Combat.Dual Chained Cleavers.SheatheBack
	["115898286499910"] = true, -- StaticPoses.Human.4
	["115903756418657"] = true, -- GyokkoFish.NoShoot1
	["115913949125946"] = true, -- Combat.MuzanFF.TrueParry2
	["116055688589209"] = true, -- Emotes.Chocolate
	["116136847987328"] = true, -- GyokkoFish.Idle2
	["116539710010457"] = true, -- Combat.TanjiroFF.TrueParry1
	["116805124228070"] = true, -- Combat.Dual Chained Cleavers.TrueParry1
	["116918471021511"] = true, -- Emotes.Cool
	["116942788792584"] = true, -- WalkAnims.R15.Katana60.UpperBody
	["117005962782596"] = true, -- ReplicatedStorage.Assets.Cutscenes.BDAUnlock.CamRigAnim
	["117010851242485"] = true, -- DemonBody.Rest2
	["117115089419392"] = true, -- NPCAnimPacks.Custom.HeadlessDemon.AnimPack.Walk
	["117123240603493"] = true, -- Haircut
	["117163038360410"] = true, -- Combat.BloodScythe.Run
	["117321182074252"] = true, -- Dream Demon Arm.Spawn
	["117365583505454"] = true, -- DemonBody.Left Arm
	["117598323173803"] = true, -- StaticPoses.Demon.2
	["117628524806489"] = true, -- Combat.Spider.Run
	["117830292714989"] = true, -- Combat.BloodScythe.TrueParry2
	["117963914767236"] = true, -- Emotes.Mball
	["118055557103624"] = true, -- Weapon_Run
	["118160172182682"] = true, -- DashOld.Left
	["118346090976327"] = true, -- WalkAnims.R6.Left
	["118722639021579"] = true, -- Surge.Demon.Roger
	["118759574287981"] = true, -- TravellerSit
	["118913258585023"] = true, -- Combat.Hantengu.TrueParry1
	["119072685344185"] = true, -- Combat.YoriichiDoll.ShakeBlock
	["119247900640561"] = true, -- SisterWhiteIdle
	["119349797718359"] = true, -- Emotes.Griddy
	["119555053853410"] = true, -- NPCAnimPacks.Random.1.AnimPack.Stagger 2
	["119587013984794"] = true, -- Skills.ChokeSlamGrab
	["119692692428907"] = true, -- Skills.BreathlessReload
	["119894919058456"] = true, -- Surge.Demon.Nappa
	["120028870319989"] = true, -- Wolf.Walk
	["120286338786789"] = true, -- WalkAnims.R15.Left
	["120644695534327"] = true, -- Surge.Human.AlibabaIdle
	["120692899194539"] = true, -- Combat.HairoForm.Block
	["120848634323654"] = true, -- SpinRigIdle
	["121170550009303"] = true, -- Combat.Axe and Flail Old.Parry
	["121281281840937"] = true, -- Combat.WindFan.Parry
	["121327497987657"] = true, -- WalkAnims.R15.FrontRight
	["121625525304255"] = true, -- Combat.Axe and Flail.TrueParry2
	["121896631188944"] = true, -- Combat.Zohakuten.Unsheathe
	["121963299928334"] = true, -- SpinCharacterIdle
	["122292856461363"] = true, -- Combat.TanjiroFF.ShakeBlock
	["122466712054436"] = true, -- Combat.Spider BDA Form.Idle
	["122513833077667"] = true, -- Skills.DragonIdle
	["123172083997574"] = true, -- FlyinIdle
	["123311655775258"] = true, -- Skills.AkazaRun
	["123812187971848"] = true, -- Dragons.2.Summon
	["123853550644747"] = true, -- Combat.YoriichiDoll.Parry
	["124304359157304"] = true, -- Combat.Axe and Flail.Block
	["124596214105966"] = true, -- ReplicatedStorage.Modules.Spiderman.Modules.Functions.AnimationController.WebSwing.SwingRunning.DefaultSwing
	["124861049501195"] = true, -- Combat.Douma.Block
	["124881886231346"] = true, -- WingsIdle
	["124905406259409"] = true, -- Fishing.Cast
	["124916563127276"] = true, -- Combat.TanjiroFF.Idle
	["124934275009019"] = true, -- Combat.Tanto and Shotgun.TrueParry1
	["125351002497435"] = true, -- Combat.Hairo.TrueParry2
	["125360611151226"] = true, -- NPCAnimPacks.Custom.FishDemon.AnimPack.Idle
	["125420324432757"] = true, -- Skills.WingRushVictim
	["125602053151925"] = true, -- Combat.HairoForm.TrueParry1
	["125717704748279"] = true, -- NPCAnimPacks.Custom.TallDemon.AnimPack.Idle
	["125822720470610"] = true, -- NPCAnimPacks.Random.1.AnimPack.Stagger 3
	["125912849736731"] = true, -- Combat.Whip Blade.Run
	["126007974107582"] = true, -- Combat.TanjiroFF.TrueParry2
	["126021211090309"] = true, -- Combat.Staff.ShakeBlock
	["126132545746233"] = true, -- NPCAnimPacks.Custom.SpiderDemon.AnimPack.Rest1
	["126237229768718"] = true, -- Combat.Axe and Flail Old.TrueParry1
	["126367986143032"] = true, -- Boss.Temari.TemariIdle
	["126625962112811"] = true, -- LandonAsylumIdle
	["127143622170637"] = true, -- Cart Push Anim
	["127330636167524"] = true, -- Combat.Biwa.ShakeBlock
	["127810206790475"] = true, -- Combat.Dual Chained Cleavers.Idle
	["127862008679455"] = true, -- NPCIdle1
	["128183383289864"] = true, -- Combat.Katana.UnsheatheHip
	["128591939154146"] = true, -- WalkAnims.R15.BackLeft
	["128714198832917"] = true, -- ReplicatedStorage.Assets.Cutscenes.BDAUnlock.MuzanArmAnim
	["128811601483666"] = true, -- Combat.Axe and Flail Old.ShakeBlock
	["128843968369817"] = true, -- Skills.ChargeRoar
	["128936907345313"] = true, -- NPCAnimPacks.Custom.CrawlerDemon.AnimPack.Full AOE Roar (shared Walk placeholder)
	["129080844727872"] = true, -- WalkAnims.R15.Katana60.BackRight
	["129164272936028"] = true, -- Combat.Lightning.Idle
	["129261379773918"] = true, -- Skills.PuppetIdle
	["129680463593487"] = true, -- Skills.ArrowGlideLoop
	["129944987841103"] = true, -- Kneel
	["130020902917175"] = true, -- Combat.Biwa.TrueParry2
	["130069256343534"] = true, -- Combat.Axe and Flail.Parry
	["130116437131963"] = true, -- WalkAnims.R15.Katana60.Front
	["130208100902297"] = true, -- Combat.Spike.TrueParry1
	["130387604660249"] = true, -- LeaderIdle
	["130398902456012"] = true, -- WalkAnims.R15.Katana60.Right
	["130796098104664"] = true, -- Combat.Lightning.TrueParry1
	["130888408176519"] = true, -- Boss.Zenitsu.SleepLoop
	["130997589768617"] = true, -- Combat.Biwa.Run
	["131057803334387"] = true, -- Digging
	["131316011544660"] = true, -- Combat.Obi.Idle
	["131336957610161"] = true, -- Training.WeightIdle
	["131604820741683"] = true, -- Surge.Ragenavy
	["131643260964358"] = true, -- Dash.Back
	["131694692320293"] = true, -- FinalForms.TanjiroFF.Idle
	["131845025016760"] = true, -- Emotes.Thinking
	["132073401969475"] = true, -- Skills.Gyokko Water Prison Vase Slap Victim Idle
	["132117686941025"] = true, -- Combat.Demon Flames.Idle
	["132236801656952"] = true, -- Skills.ChargeFocusedRoar
	["132280220307192"] = true, -- Boat.BoatRight
	["132281601554669"] = true, -- Chest_Craftable.Shake
	["132449539858548"] = true, -- Combat.Spike.ShakeBlock
	["132450260489872"] = true, -- NPCAnimPacks.Custom.MantisDemon.AnimPack.Idle
	["132479053466655"] = true, -- ReplicatedStorage.Modules.Spiderman.Modules.Functions.AnimationController.WebSwing.SwingRunning.SwingSprintLeft
	["132525123639890"] = true, -- ReplicatedStorage.Modules.Spiderman.Modules.Functions.AnimationController.WallClimb.WallJump
	["132700641834356"] = true, -- Combat.KokushiboFF.TrueParry2
	["132785177126250"] = true, -- Combat.Whip Blade.Block
	["132863124982708"] = true, -- NPCAnimPacks.Custom.MantisDemon.AnimPack.Walk
	["133184371707693"] = true, -- Combat.WindFan.Idle
	["133203371085547"] = true, -- StaticPoses.Human.3
	["133226497780010"] = true, -- SonicWingsIdle
	["133392949142908"] = true, -- Combat.WindFan.TrueParry1
	["133491213988607"] = true, -- NPCAnimPacks.Custom.CrawlerDemon.AnimPack.Rest1
	["133570756243137"] = true, -- Combat.Axe and Flail.TrueParry1
	["133581277490404"] = true, -- Combat.Tanto and Shotgun.Idle
	["133629220231075"] = true, -- Combat.Dual Chained Cleavers.Parry
	["134111283076347"] = true, -- DemonBody.Rest1
	["134179197729684"] = true, -- NPCIdle2
	["134542019742925"] = true, -- Hostage
	["134769488191919"] = true, -- Executions.PierceChestBlade.Character
	["134836702756175"] = true, -- Combat.TanjiroFF.Block
	["135397400295572"] = true, -- Chest.Appear
	["135431737944599"] = true, -- NPCAnimPacks.Custom.TongueDemon.AnimPack.Walk
	["135810092972699"] = true, -- Skills.EnmuGrabbed
	["135855976104070"] = true, -- Skills.One Inch Victim
	["135875150591893"] = true, -- ArrowEyeIdle
	["135885628542581"] = true, -- ReplicatedStorage.Modules.Spiderman.Modules.Functions.AnimationController.WebZip.WebZipLand.WebZipLand
	["135920708784644"] = true, -- UltEnd
	["135976588578169"] = true, -- Combat.Whip Blade.ShakeBlock
	["136010417248020"] = true, -- Combat.Sonic.Idle
	["136209272921171"] = true, -- NPCAnimPacks.Custom.KyojinDemon.AnimPack.Rest1
	["136333322336401"] = true, -- Emotes.Hakari
	["136467213651679"] = true, -- NeedleUse
	["136610692833285"] = true, -- Combat.KokushiboFF.TrueParry1
	["136844734744434"] = true, -- Executions.PierceChestBlade.Target
	["136893351277027"] = true, -- ReplicatedStorage.Modules.Spiderman.Modules.Functions.AnimationController.ForwardZip.RightForwardZip
	["136945454322585"] = true, -- NPCIdlePonder
	["137119387312769"] = true, -- Crows.Sparrow.FlyAnimation
	["137180514937162"] = true, -- Surge.TyssonKidd
	["137312607338749"] = true, -- Biwa Door Open New
	["137316361717571"] = true, -- Skills.AkazaBarrageNew.Run
	["137357165890353"] = true, -- Skills.StoneUltHit
	["137393103524267"] = true, -- Combat.Dual Katanas.ShakeBlock
	["137436487987645"] = true, -- Skills.SerpentPose
	["137462257417922"] = true, -- Combat.MuzanFF.ShakeBlock
	["137659020271162"] = true, -- Boat.BoatLeft
	["137850876234434"] = true, -- Executions.Bite.Target
	["137927747805657"] = true, -- Stagger.Stagger 3
	["137974731274585"] = true, -- Combat.Tanto.ShakeBlock
	["137992129578928"] = true, -- Combat.Katana.Idle
	["138002499635339"] = true, -- NPCAnimPacks.Custom.FishDemon.AnimPack.Run
	["138105956788767"] = true, -- NPCAnimPacks.Random.1.AnimPack.Rest1
	["138325521087130"] = true, -- Combat.Spider.Parry
	["138329554429775"] = true, -- ReplicatedStorage.Modules.Spiderman.Modules.Functions.AnimationController.WebSlingshot.SlingshotPull.Pulling
	["138485359283612"] = true, -- Combat.Obi.TrueParry2
	["138690234205033"] = true, -- Kneel_2
	["138716451296446"] = true, -- Emotes.Flame
	["138721725445229"] = true, -- Skills.ScytheGrabTarget
	["138779565167341"] = true, -- Skills.HatredCounterVictim
	["138895451954816"] = true, -- Combat.Whip Blade.SheatheBack
	["138960021986806"] = true, -- TailIdle
	["139070487448210"] = true, -- IdleCart
	["139117659401583"] = true, -- Guardbreak
	["139353757614013"] = true, -- Combat.Obi.ShakeBlock
	["139376339990869"] = true, -- Skills.TransparentWorldAwaken
	["139568344738990"] = true, -- Skills.Widespread Strikes Enemy
	["139777288085913"] = true, -- Combat.Axe and Flail Old.TrueParry2
	["139809163081397"] = true, -- Biwa Door Open
	["139885908709087"] = true, -- NPCAnimPacks.Custom.KyojinDemon.AnimPack.Idle
	["139947073477903"] = true, -- Dragons.1.DeSummon
	["140241589687802"] = true, -- ArrowEyeBlink
	["140327824611631"] = true, -- Skills.Gyokko Leap Tentacle Idle
	["140528572828307"] = true, -- StoneSheathe
	["140609305848394"] = true, -- Surge.NavyXFlame
	["140642742615458"] = true, -- Combat.BloodScythe.Idle
}

-- Verified attack animations (per-AnimID timing, multiHits, hitbox geometry, flags)
Catalogs.ATTACKS = {
	["131527328533039"] = { name = "SwampDomainLunge", cat = "bda", hitAt = 0.592, len = 1.083, reach = 18.0, width = 9.0, shape = "lane" },
	["78278065055566"] = { name = "AirLunge", cat = "bda", hitAt = 0.36, len = 1.169, reach = 18.0, width = 9.0, shape = "lane" },
	["115811373840994"] = { name = "GroundLunge", cat = "bda", hitAt = 0.34, len = 2.933, reach = 18.0, width = 9.0, shape = "lane" },
	["119363116513686"] = { name = "GyokkoFish Shoot1", cat = "bda", hitAt = 0.275, len = 0.583, reach = 32.0, width = 8.0, shape = "ray" },
	["87525028513169"] = { name = "GyokkoFish Shoot2", cat = "bda", hitAt = 0.275, len = 0.583, reach = 32.0, width = 8.0, shape = "ray" },
	["119590689966678"] = { name = "MuzanTentacleM1", cat = "bda", hitAt = 0.3, len = 0.866, reach = 16.0, width = 8.5, shape = "lane" },
	["74625746895551"] = { name = "FX Crazed Wood Dragons Animation", cat = "bda", hitAt = 0.375, len = 1.333, reach = 20.0, width = 12.0, shape = "lane" },
	["96595616167678"] = { name = "FX Dragon Stomp Chomp", cat = "bda", hitAt = 0.299, len = 0.666, reach = 20.0, width = 12.0, shape = "lane" },
	["96536235503504"] = { name = "FX Flame Call Dragon", cat = "bda", hitAt = 1.5, len = 3.516, reach = 20.0, width = 12.0, shape = "lane" },
	["118930468004667"] = { name = "FX Insect Super Animation2", cat = "bda", hitAt = 0.391, len = 0.8, reach = 20.0, width = 12.0, shape = "lane" },
	["71396316517368"] = { name = "FX Speed Clones Animation2", cat = "bda", hitAt = 0.358, len = 0.833, reach = 20.0, width = 12.0, shape = "lane" },
	["118722335179354"] = { name = "ShoulderBash Bash", cat = "bda", hitAt = 0.35, len = 0.649, reach = 14.0, width = 8.5, shape = "lane" },
	["117584575203141"] = { name = "ShoulderBash Bash_", cat = "bda", hitAt = 0.35, len = 0.6, reach = 14.0, width = 8.5, shape = "lane" },
	["96957897890995"] = { name = "360° Slash", cat = "bda", hitAt = 0.332, len = 1.066, reach = 16.0, width = 10.0, shape = "circle" },
	["72563736191373"] = { name = "8LayeredObi", cat = "bda", hitAt = 0.41, len = 1.066, reach = 24.0, width = 12.0, shape = "cone", coneHalfDeg = 45 },
	["120156202736827"] = { name = "AkazaBarrage", cat = "bda", hitAt = 0.56, len = 1.933, reach = 16.0, width = 9.0, shape = "lane", multiHits = { 0.56, 0.84, 1.24, 1.48 } },
	["118609756944691"] = { name = "Barrage", cat = "bda", hitAt = 0.45, len = 2.833, reach = 18.0, width = 10.0, shape = "lane", multiHits = { 0.45, 0.7, 1.04, 1.37, 1.7, 2.36 } },
	["107953342508643"] = { name = "Startup", cat = "bda", hitAt = 0.36, len = 0.8, reach = 16.0, width = 9.0, shape = "lane" },
	["102214001755082"] = { name = "AkazaDash", cat = "bda", hitAt = 0.22, len = 0.6, reach = 20.0, width = 9.0, shape = "lane" },
	["87012249256899"] = { name = "AkazaImpact", cat = "bda", hitAt = 0.28, len = 0.899, reach = 26.0, width = 11.0, shape = "ray" },
	["91418568586803"] = { name = "Animation", cat = "bda", hitAt = 1.225, len = 6.816, reach = 16.0, width = 10.0, shape = "lane", multiHits = { 1.225, 1.925, 2.192, 2.458, 2.725, 3.008, 3.258, 3.842 } },
	["119939967381751"] = { name = "ArrowBlast", cat = "bda", hitAt = 0.65, len = 1.333, reach = 42.0, width = 9.5, shape = "ray" },
	["138257277069985"] = { name = "BigTentacleGrab", cat = "bda", hitAt = 0.46, len = 0.949, reach = 22.0, width = 10.0, shape = "lane", isGrab = true, resp = "dodge" },
	["102128152867347"] = { name = "BigTentacleGrabSlam", cat = "bda", hitAt = 0.33, len = 1.183, reach = 20.0, width = 16.0, shape = "circle" },
	["79085821896503"] = { name = "Bite Lunge", cat = "bda", hitAt = 0.36, len = 1.266, reach = 18.0, width = 8.0, shape = "lane" },
	["124518003701814"] = { name = "BiwaCounter2", cat = "bda", hitAt = 0.19, len = 0.333, reach = 18.0, width = 14.0, shape = "circle" },
	["106233325392511"] = { name = "BiwaKick", cat = "bda", hitAt = 0.42, len = 0.833, reach = 14.0, width = 8.5, shape = "lane" },
	["138423271130732"] = { name = "BiwaPlay", cat = "bda", hitAt = 0.32, len = 0.5, reach = 24.0, width = 24.0, shape = "circle" },
	["74209773625238"] = { name = "Blood Barrage", cat = "bda", hitAt = 0.35, len = 1.483, reach = 18.0, width = 10.0, shape = "lane", multiHits = { 0.35, 0.54, 0.75, 0.95, 1.14, 1.3 } },
	["92532477998146"] = { name = "ChokeSlamStart", cat = "bda", hitAt = 0.43, len = 0.899, reach = 14.0, width = 8.5, shape = "lane", isGrab = true, resp = "dodge" },
	["128032631371238"] = { name = "Claw Slash Upgrade1", cat = "bda", hitAt = 0.48, len = 1.333, reach = 22.0, width = 8.5, shape = "ray" },
	["118926680723650"] = { name = "Cross Slash", cat = "bda", hitAt = 0.45, len = 1.0, reach = 16.0, width = 10.0, shape = "lane", multiHits = { 0.45, 0.67 } },
	["77889851643606"] = { name = "Crosscut", cat = "bda", hitAt = 0.641, len = 0.833, reach = 16.0, width = 10.0, shape = "lane" },
	["104122836383954"] = { name = "Defense Slash", cat = "bda", hitAt = 0.325, len = 1.0, reach = 16.0, width = 10.0, shape = "lane" },
	["114340781713624"] = { name = "DemonRush1", cat = "bda", hitAt = 0.15, len = 0.55, reach = 16.0, width = 10.0, shape = "lane" },
	["84985418077453"] = { name = "DemonRush2", cat = "bda", hitAt = 0.508, len = 0.666, reach = 16.0, width = 10.0, shape = "lane" },
	["92152459771696"] = { name = "DemonRushSlide", cat = "bda", hitAt = 0.208, len = 0.416, reach = 16.0, width = 10.0, shape = "lane" },
	["89095510554584"] = { name = "Devastating Slash", cat = "bda", hitAt = 0.58, len = 0.883, reach = 14.0, width = 9.0, shape = "lane" },
	["113392798102136"] = { name = "Domain", cat = "bda", hitAt = 0.6, len = 0.983, reach = 24.0, width = 24.0, shape = "circle", isGrab = true, resp = "dodge" },
	["128749455197283"] = { name = "DomainThrow", cat = "bda", hitAt = 0.42, len = 0.833, reach = 30.0, width = 10.0, shape = "ray" },
	["109536961481134"] = { name = "Dragon Stomp", cat = "bda", hitAt = 0.36, len = 0.916, reach = 24.0, width = 24.0, shape = "circle", groundOnly = true },
	["117364061512809"] = { name = "DragonJump", cat = "bda", hitAt = 0.64, len = 1.116, reach = 22.0, width = 16.0, shape = "circle" },
	["78213358162314"] = { name = "DynamiteThrow", cat = "bda", hitAt = 0.175, len = 0.55, reach = 16.0, width = 10.0, shape = "lane" },
	["136551532600073"] = { name = "Earth Shatter", cat = "bda", hitAt = 0.6, len = 1.516, reach = 22.0, width = 22.0, shape = "circle", groundOnly = true },
	["124104632845715"] = { name = "Enmu Blast", cat = "bda", hitAt = 0.26, len = 0.75, reach = 28.0, width = 10.0, shape = "ray" },
	["104391580726106"] = { name = "EnmuGrab1", cat = "bda", hitAt = 0.44, len = 0.949, reach = 18.0, width = 9.0, shape = "lane", isGrab = true, resp = "dodge" },
	["96232760325828"] = { name = "EnmuGrab2", cat = "bda", hitAt = 0.58, len = 1.166, reach = 18.0, width = 9.0, shape = "lane", isGrab = true, resp = "dodge" },
	["135980981998071"] = { name = "FanJump", cat = "bda", hitAt = 0.96, len = 1.483, reach = 22.0, width = 22.0, shape = "circle" },
	["130282829339900"] = { name = "FanPush", cat = "bda", hitAt = 0.42, len = 0.75, reach = 24.0, width = 12.0, shape = "cone", coneHalfDeg = 42 },
	["112885403189948"] = { name = "FanPush__", cat = "bda", hitAt = 0.37, len = 0.649, reach = 24.0, width = 12.0, shape = "cone", coneHalfDeg = 42 },
	["82338497151562"] = { name = "Feint Kick", cat = "bda", hitAt = 0.45, len = 1.0, reach = 13.0, width = 7.5, shape = "lane" },
	["71130209460553"] = { name = "Flame Blast", cat = "bda", hitAt = 0.38, len = 0.75, reach = 38.0, width = 10.0, shape = "ray" },
	["108555089179505"] = { name = "Flame Explosion", cat = "bda", hitAt = 0.4, len = 1.883, reach = 20.0, width = 20.0, shape = "circle", multiHits = { 0.4, 0.92 } },
	["129090701038590"] = { name = "Flame Pillar", cat = "bda", hitAt = 0.36, len = 0.833, reach = 20.0, width = 20.0, shape = "circle", groundOnly = true },
	["93333371685674"] = { name = "Flame Rush", cat = "bda", hitAt = 0.46, len = 2.599, reach = 18.0, width = 10.0, shape = "lane", multiHits = { 0.46, 0.8, 1.14, 1.47, 1.8, 2.14 } },
	["86745578470012"] = { name = "Flame Rush2", cat = "bda", hitAt = 0.74, len = 1.149, reach = 18.0, width = 10.0, shape = "lane" },
	["94041242066310"] = { name = "FocusedRoar", cat = "bda", hitAt = 0.16, len = 0.316, reach = 24.0, width = 12.0, shape = "cone", coneHalfDeg = 40 },
	["127551173527438"] = { name = "Frozen Lotus", cat = "bda", hitAt = 0.27, len = 1.316, reach = 20.0, width = 20.0, shape = "circle", multiHits = { 0.27, 0.67, 0.94 } },
	["109044393391277"] = { name = "Fuga Air", cat = "bda", hitAt = 1.32, len = 2.0, reach = 36.0, width = 14.0, shape = "ray" },
	["98144156566152"] = { name = "Gyokko Leap Tentacle Attack", cat = "bda", hitAt = 0.5, len = 1.233, reach = 20.0, width = 10.0, shape = "lane" },
	["129848424776188"] = { name = "Gyokko Leap of Faith", cat = "bda", hitAt = 0.96, len = 1.416, reach = 22.0, width = 18.0, shape = "circle" },
	["74886069022901"] = { name = "Gyokko Pot", cat = "bda", hitAt = 0.62, len = 1.483, reach = 22.0, width = 16.0, shape = "circle" },
	["96192137769329"] = { name = "Gyokko Water Prison Vase Slap", cat = "bda", hitAt = 0.31, len = 0.833, reach = 14.0, width = 9.0, shape = "lane", isGrab = true, resp = "dodge" },
	["92287817572677"] = { name = "Heel Kick", cat = "bda", hitAt = 0.6, len = 1.35, reach = 18.0, width = 18.0, shape = "circle", groundOnly = true, resp = "dodge", multiHits = { 0.6, 0.85, 1.1 } },
	["125065486259545"] = { name = "Ice Buddha Anim", cat = "bda", hitAt = 0.95, len = 5.0, reach = 28.0, width = 28.0, shape = "circle" },
	["86095885131773"] = { name = "IceSpikeSlam", cat = "bda", hitAt = 0.55, len = 0.866, reach = 22.0, width = 22.0, shape = "circle", groundOnly = true },
	["107829535081168"] = { name = "Impact Wave", cat = "bda", hitAt = 0.5, len = 1.333, reach = 28.0, width = 12.0, shape = "ray", multiHits = { 0.5, 0.94 } },
	["126698916596934"] = { name = "IndividualObiAttack2", cat = "bda", hitAt = 0.78, len = 0.983, reach = 20.0, width = 9.0, shape = "lane" },
	["75283470829254"] = { name = "IndividualObiAttack3", cat = "bda", hitAt = 0.88, len = 1.083, reach = 20.0, width = 9.0, shape = "lane" },
	["121116125803094"] = { name = "Kick", cat = "bda", hitAt = 0.35, len = 0.666, reach = 12.0, width = 7.5, shape = "lane" },
	["74227261379993"] = { name = "LB Slam", cat = "bda", hitAt = 0.45, len = 1.25, reach = 20.0, width = 20.0, shape = "circle", groundOnly = true },
	["79719685315214"] = { name = "LB Windup", cat = "bda", hitAt = 0.22, len = 0.55, reach = 18.0, width = 12.0, shape = "lane" },
	["132484387104919"] = { name = "LateralWheel", cat = "bda", hitAt = 0.275, len = 2.033, reach = 16.0, width = 10.0, shape = "lane", multiHits = { 0.275, 0.658, 0.858, 1.025 } },
	["82406076046521"] = { name = "Leap Variant 2", cat = "bda", hitAt = 0.196, len = 0.516, reach = 16.0, width = 10.0, shape = "lane" },
	["84922410098078"] = { name = "LeapSmash", cat = "bda", hitAt = 0.98, len = 1.666, reach = 18.0, width = 18.0, shape = "circle", groundOnly = true },
	["102984298001397"] = { name = "Lightning Strike", cat = "bda", hitAt = 0.37, len = 0.75, reach = 24.0, width = 12.0, shape = "circle" },
	["93111251516718"] = { name = "LightningHook", cat = "bda", hitAt = 0.22, len = 1.649, reach = 26.0, width = 9.0, shape = "ray", multiHits = { 0.22, 1.22 } },
	["94328035844734"] = { name = "LungStrike", cat = "bda", hitAt = 0.4, len = 0.816, reach = 12.0, width = 7.5, shape = "lane" },
	["80031196851550"] = { name = "Muzan Claw", cat = "bda", hitAt = 0.36, len = 2.166, reach = 22.0, width = 12.0, shape = "lane", multiHits = { 0.36, 1.22, 1.55 } },
	["83590010173810"] = { name = "Muzan Counter Hit", cat = "bda", hitAt = 0.65, len = 3.466, reach = 18.0, width = 14.0, shape = "circle" },
	["85582895045861"] = { name = "Muzan Dash1", cat = "bda", hitAt = 0.17, len = 0.449, reach = 18.0, width = 9.0, shape = "lane" },
	["102065320127906"] = { name = "Muzan Dash2", cat = "bda", hitAt = 0.14, len = 0.516, reach = 18.0, width = 9.0, shape = "lane" },
	["89210108069119"] = { name = "Muzan Dash23", cat = "bda", hitAt = 0.26, len = 0.683, reach = 18.0, width = 9.0, shape = "lane" },
	["70372480060604"] = { name = "MuzanSlashes", cat = "bda", hitAt = 1.9, len = 3.016, reach = 22.0, width = 14.0, shape = "lane", multiHits = { 1.9, 2.65 } },
	["71565647889488"] = { name = "NewAkaza StartUp", cat = "bda", hitAt = 0.541, len = 0.916, reach = 16.0, width = 10.0, shape = "lane" },
	["110091496796760"] = { name = "ObiDash", cat = "bda", hitAt = 0.44, len = 1.766, reach = 22.0, width = 12.0, shape = "lane", multiHits = { 0.44, 0.98, 1.17 } },
	["112378817814076"] = { name = "ObiGroundStart", cat = "bda", hitAt = 0.4, len = 0.533, reach = 22.0, width = 16.0, shape = "circle", unparryable = true, guardbreak = true, resp = "dodge" },
	["81697554680433"] = { name = "One Inch Hit", cat = "bda", hitAt = 0.28, len = 2.383, reach = 14.0, width = 8.5, shape = "lane" },
	["135046069810851"] = { name = "Party Table", cat = "bda", hitAt = 0.26, len = 2.766, reach = 14.0, width = 14.0, shape = "circle", multiHits = { 0.26, 0.55, 1.55, 1.88, 2.22 } },
	["97011891366759"] = { name = "Party Table End", cat = "bda", hitAt = 0.22, len = 0.5, reach = 14.0, width = 14.0, shape = "circle" },
	["99103782008163"] = { name = "Party Table Spin", cat = "bda", hitAt = 0.2, len = 0.366, reach = 13.0, width = 13.0, shape = "circle" },
	["114249805809017"] = { name = "Party Table Start", cat = "bda", hitAt = 0.28, len = 0.466, reach = 13.0, width = 13.0, shape = "circle" },
	["90012386860338"] = { name = "Play Ball", cat = "bda", hitAt = 0.48, len = 1.483, reach = 40.0, width = 10.0, shape = "ray", multiHits = { 0.48, 0.84 } },
	["76719820881875"] = { name = "Poison Slash", cat = "bda", hitAt = 0.358, len = 0.566, reach = 16.0, width = 10.0, shape = "lane" },
	["98518915082836"] = { name = "ProjectileScratch1", cat = "bda", hitAt = 0.43, len = 0.85, reach = 26.0, width = 8.0, shape = "ray" },
	["127039387035082"] = { name = "ProjectileScratch2", cat = "bda", hitAt = 0.43, len = 0.85, reach = 26.0, width = 8.0, shape = "ray" },
	["81137095976478"] = { name = "PuppetControl1", cat = "bda", hitAt = 0.16, len = 0.75, reach = 28.0, width = 10.0, shape = "lockon", unparryable = true, resp = "dodge" },
	["109869827765373"] = { name = "PuppetControl2", cat = "bda", hitAt = 0.16, len = 0.75, reach = 28.0, width = 10.0, shape = "lockon", unparryable = true, resp = "dodge" },
	["132039842060223"] = { name = "PuppetControl3", cat = "bda", hitAt = 0.16, len = 0.75, reach = 28.0, width = 10.0, shape = "lockon", unparryable = true, resp = "dodge" },
	["133332604906270"] = { name = "Ravage Grab", cat = "bda", hitAt = 0.34, len = 1.166, reach = 14.0, width = 8.5, shape = "lane", isGrab = true, resp = "dodge" },
	["120940409913502"] = { name = "Reverse Defense Slash", cat = "bda", hitAt = 0.325, len = 1.0, reach = 16.0, width = 10.0, shape = "lane" },
	["131426833666901"] = { name = "Roar", cat = "bda", hitAt = 0.126, len = 0.3, reach = 18.0, width = 18.0, shape = "circle" },
	["127374399492278"] = { name = "RockSwipe", cat = "bda", hitAt = 0.2, len = 1.399, reach = 24.0, width = 10.0, shape = "ray", groundOnly = true, multiHits = { 0.2, 0.42, 0.64, 0.86 } },
	["73127850580237"] = { name = "SC Jump", cat = "bda", hitAt = 0.308, len = 2.333, reach = 16.0, width = 10.0, shape = "lane", multiHits = { 0.308, 0.525, 0.758 } },
	["109276407900412"] = { name = "Scratch1", cat = "bda", hitAt = 0.296, len = 0.8, reach = 12.0, width = 7.5, shape = "lane" },
	["116296922464690"] = { name = "Scratch2", cat = "bda", hitAt = 0.22, len = 0.8, reach = 12.0, width = 7.5, shape = "lane" },
	["123848808479074"] = { name = "ScytheGrab1", cat = "bda", hitAt = 0.35, len = 0.449, reach = 16.0, width = 8.5, shape = "lane", isGrab = true, resp = "dodge" },
	["80530019297468"] = { name = "ScytheGrab2", cat = "bda", hitAt = 0.28, len = 0.666, reach = 16.0, width = 8.5, shape = "lane", isGrab = true, resp = "dodge" },
	["76563517437609"] = { name = "ScytheGrab3", cat = "bda", hitAt = 0.21, len = 2.816, reach = 18.0, width = 12.0, shape = "lane", isGrab = true, resp = "dodge", multiHits = { 0.21, 0.61 } },
	["108340919515695"] = { name = "Shadow Strike", cat = "bda", hitAt = 0.44, len = 0.833, reach = 19.0, width = 10.0, shape = "lane", unparryable = true, resp = "dodge" },
	["88592438513905"] = { name = "Sixfold Temari", cat = "bda", hitAt = 0.53, len = 2.333, reach = 42.0, width = 10.0, shape = "ray", multiHits = { 0.53, 0.77, 0.97, 1.2, 1.43, 2.03 } },
	["101870610141984"] = { name = "Slash 1", cat = "bda", hitAt = 0.325, len = 1.133, reach = 16.0, width = 10.0, shape = "lane" },
	["102615007314288"] = { name = "Slash 2", cat = "bda", hitAt = 0.292, len = 0.85, reach = 16.0, width = 10.0, shape = "lane" },
	["138133917741924"] = { name = "Slash 3", cat = "bda", hitAt = 0.283, len = 0.833, reach = 16.0, width = 10.0, shape = "lane" },
	["127290951140901"] = { name = "Slash 4", cat = "bda", hitAt = 0.317, len = 0.699, reach = 16.0, width = 10.0, shape = "lane" },
	["102283623024106"] = { name = "SlayerDash", cat = "bda", hitAt = 0.208, len = 1.0, reach = 16.0, width = 10.0, shape = "lane" },
	["83663416771947"] = { name = "Smash", cat = "bda", hitAt = 0.42, len = 1.0, reach = 16.0, width = 16.0, shape = "circle", groundOnly = true },
	["82803399988810"] = { name = "Smash Flipped", cat = "bda", hitAt = 0.42, len = 1.0, reach = 16.0, width = 16.0, shape = "circle", groundOnly = true },
	["78240886247144"] = { name = "Snap", cat = "bda", hitAt = 0.25, len = 0.3, reach = 16.0, width = 10.0, shape = "lane" },
	["130960537735893"] = { name = "SpearProjection", cat = "bda", hitAt = 0.44, len = 3.466, reach = 24.0, width = 10.0, shape = "ray", multiHits = { 0.44, 1.34, 2.05, 2.7 } },
	["75481590136426"] = { name = "Spike360", cat = "bda", hitAt = 0.4, len = 1.566, reach = 20.0, width = 20.0, shape = "circle", multiHits = { 0.4, 0.72, 1.04, 1.27 } },
	["89306245902056"] = { name = "SpikeDoubleJump", cat = "bda", hitAt = 0.62, len = 1.899, reach = 22.0, width = 22.0, shape = "circle", groundOnly = true, multiHits = { 0.62, 1.6 } },
	["115259901404801"] = { name = "SpikeNew", cat = "bda", hitAt = 0.62, len = 1.899, reach = 20.0, width = 16.0, shape = "circle", multiHits = { 0.62, 1.6 } },
	["76359238226317"] = { name = "SpikeNew2", cat = "bda", hitAt = 0.4, len = 1.566, reach = 20.0, width = 20.0, shape = "circle", multiHits = { 0.4, 0.72, 1.04, 1.27 } },
	["100586020013629"] = { name = "SpikeSlam", cat = "bda", hitAt = 0.37, len = 1.133, reach = 20.0, width = 20.0, shape = "circle", groundOnly = true },
	["112450785233654"] = { name = "Spinning Kick", cat = "bda", hitAt = 0.5, len = 1.6, reach = 14.0, width = 9.0, shape = "lane", multiHits = { 0.5, 0.7, 0.9 } },
	["98833882792583"] = { name = "Spinning Kick 2", cat = "bda", hitAt = 0.28, len = 1.283, reach = 14.0, width = 9.0, shape = "lane", multiHits = { 0.28, 0.58 } },
	["96664181460197"] = { name = "StaffAttack1", cat = "bda", hitAt = 0.64, len = 2.4, reach = 20.0, width = 11.0, shape = "lane" },
	["89673009244062"] = { name = "StaffAttack2", cat = "bda", hitAt = 0.98, len = 1.6, reach = 22.0, width = 12.0, shape = "lane" },
	["88935990891461"] = { name = "String Swipe", cat = "bda", hitAt = 0.58, len = 1.149, reach = 22.0, width = 12.0, shape = "cone", coneHalfDeg = 45 },
	["73843515458798"] = { name = "Surf Slash", cat = "bda", hitAt = 0.55, len = 1.666, reach = 16.0, width = 10.0, shape = "lane" },
	["84502188551601"] = { name = "SwampDiveUppercut", cat = "bda", hitAt = 0.35, len = 1.25, reach = 15.0, width = 11.0, shape = "circle" },
	["105194802958536"] = { name = "Sweep1", cat = "bda", hitAt = 0.391, len = 0.833, reach = 16.0, width = 10.0, shape = "lane" },
	["137833605474742"] = { name = "Sweep2", cat = "bda", hitAt = 0.308, len = 0.833, reach = 16.0, width = 10.0, shape = "lane" },
	["113266577472054"] = { name = "Sweep3", cat = "bda", hitAt = 0.299, len = 0.833, reach = 16.0, width = 10.0, shape = "lane" },
	["91385431699352"] = { name = "Temari Barrage", cat = "bda", hitAt = 0.39, len = 3.333, reach = 34.0, width = 12.0, shape = "ray", multiHits = { 0.39, 0.77, 1.02, 1.27, 1.54, 1.94 } },
	["86782456581696"] = { name = "TentacleWriggle", cat = "bda", hitAt = 0.833, len = 3.333, reach = 16.0, width = 10.0, shape = "lane" },
	["80539941713416"] = { name = "Throat Slice User", cat = "bda", hitAt = 0.66, len = 1.733, reach = 20.0, width = 10.0, shape = "lane", multiHits = { 0.66, 1.02 } },
	["79559337510749"] = { name = "Tornado Swing", cat = "bda", hitAt = 0.841, len = 1.333, reach = 16.0, width = 10.0, shape = "lane" },
	["102459533237925"] = { name = "TrainerKarateChop", cat = "bda", hitAt = 0.245, len = 1.25, reach = 16.0, width = 10.0, shape = "lane" },
	["103587528161545"] = { name = "ViolentDragCast", cat = "bda", hitAt = 0.54, len = 1.216, reach = 16.0, width = 9.0, shape = "lane", isGrab = true, resp = "dodge" },
	["117710302763643"] = { name = "WeepingSpears", cat = "bda", hitAt = 0.8, len = 1.216, reach = 22.0, width = 11.0, shape = "lane" },
	["96442441824733"] = { name = "Widespread Strikes User", cat = "bda", hitAt = 0.55, len = 10.233, reach = 22.0, width = 16.0, shape = "circle", multiHits = { 0.55, 1.25, 2.0, 4.75, 5.67, 6.42, 6.8, 7.5 } },
	["105655087986308"] = { name = "Wind Swipes", cat = "bda", hitAt = 0.36, len = 1.833, reach = 24.0, width = 12.0, shape = "cone", coneHalfDeg = 45, multiHits = { 0.36, 0.74, 1.38 } },
	["139279913081225"] = { name = "WindBall", cat = "bda", hitAt = 0.38, len = 0.833, reach = 28.0, width = 12.0, shape = "ray" },
	["77366085377034"] = { name = "WingRushStartUp", cat = "bda", hitAt = 0.34, len = 1.966, reach = 20.0, width = 10.0, shape = "lane", isGrab = true, resp = "dodge" },
	["77789684089255"] = { name = "Wings of Freedom", cat = "bda", hitAt = 1.52, len = 2.983, reach = 26.0, width = 26.0, shape = "circle" },
	["72902517960472"] = { name = "Slamdown", cat = "bda", hitAt = 0.24, len = 0.716, reach = 16.0, width = 16.0, shape = "circle", groundOnly = true },
	["92536588780407"] = { name = "Wolf Attack1", cat = "bda", hitAt = 0.347, len = 1.066, reach = 13.0, width = 8.0, shape = "lane" },
	["120438173076395"] = { name = "Wolf Attack2", cat = "bda", hitAt = 0.196, len = 0.733, reach = 13.0, width = 8.0, shape = "lane" },
	["106774438308060"] = { name = "Dragons 1 Shoot", cat = "boss", hitAt = 0.816, len = 1.166, reach = 34.0, width = 10.0, shape = "ray" },
	["100251282199322"] = { name = "Dragons 2 Shoot", cat = "boss", hitAt = 0.816, len = 1.166, reach = 34.0, width = 10.0, shape = "ray" },
	["70796604000746"] = { name = "Dragons 3 Shoot", cat = "boss", hitAt = 0.816, len = 1.166, reach = 34.0, width = 10.0, shape = "ray" },
	["130661806252932"] = { name = "Dragons 4 Shoot", cat = "boss", hitAt = 0.816, len = 1.166, reach = 34.0, width = 10.0, shape = "ray" },
	["123919527640049"] = { name = "Dream Demon Hand Beam Left", cat = "boss", hitAt = 1.47, len = 1.5, reach = 55.0, width = 18.0, shape = "ray" },
	["78576370662388"] = { name = "Dream Demon Hand Beam Right", cat = "boss", hitAt = 1.47, len = 1.5, reach = 55.0, width = 18.0, shape = "ray" },
	["134431430883415"] = { name = "Dream Demon Hand Punches", cat = "boss", hitAt = 1.15, len = 2.783, reach = 42.0, width = 28.0, shape = "cone", coneHalfDeg = 60, multiHits = { 1.15, 1.6 } },
	["81144829940052"] = { name = "Dream Demon Hand Smacks", cat = "boss", hitAt = 2.25, len = 3.733, reach = 44.0, width = 32.0, shape = "circle" },
	["96695102209119"] = { name = "Dream Demon Hand Spears", cat = "boss", hitAt = 1.65, len = 2.666, reach = 45.0, width = 45.0, shape = "circle", groundOnly = true },
	["106014426401418"] = { name = "Enmu Hand_Beam_Left", cat = "boss", hitAt = 1.47, len = 1.5, reach = 55.0, width = 18.0, shape = "ray" },
	["137898438550326"] = { name = "Enmu Hand_Beam_Right", cat = "boss", hitAt = 1.47, len = 1.5, reach = 55.0, width = 18.0, shape = "ray" },
	["74774474164267"] = { name = "Enmu Hand_Punches", cat = "boss", hitAt = 1.15, len = 2.783, reach = 42.0, width = 28.0, shape = "cone", coneHalfDeg = 60, multiHits = { 1.15, 1.6 } },
	["80936095453676"] = { name = "Enmu Hand_Smacks", cat = "boss", hitAt = 2.25, len = 3.733, reach = 44.0, width = 32.0, shape = "circle" },
	["103364249461623"] = { name = "Enmu Hand_Spears", cat = "boss", hitAt = 1.65, len = 2.666, reach = 45.0, width = 45.0, shape = "circle", groundOnly = true },
	["103544484195738"] = { name = "Enmu Tentacle_Spawn", cat = "boss", hitAt = 0.35, len = 2.0, reach = 18.0, width = 18.0, shape = "circle", groundOnly = true },
	["88169450522439"] = { name = "FX Yoriichi_Doll 3 Slash Animation", cat = "boss", hitAt = 0.458, len = 2.166, reach = 20.0, width = 12.0, shape = "lane" },
	["79235217320719"] = { name = "FX Yoriichi_Doll Surround Slash Animation", cat = "boss", hitAt = 0.558, len = 0.916, reach = 22.0, width = 22.0, shape = "circle" },
	["117660180553654"] = { name = "FX Yoriichi_Doll Tornado Slash Animation", cat = "boss", hitAt = 1.075, len = 2.0, reach = 22.0, width = 22.0, shape = "circle" },
	["77342586454625"] = { name = "Gear Third", cat = "boss", hitAt = 1.26, len = 2.416, reach = 22.0, width = 14.0, shape = "lane" },
	["80508644818076"] = { name = "Hakari", cat = "boss", hitAt = 0.36, len = 1.25, reach = 18.0, width = 12.0, shape = "lane", multiHits = { 0.36, 0.7 } },
	["88615677075081"] = { name = "HakariRock", cat = "boss", hitAt = 0.72, len = 2.483, reach = 22.0, width = 12.0, shape = "ray" },
	["130052597440660"] = { name = "KokushiboMove", cat = "boss", hitAt = 1.28, len = 2.833, reach = 32.0, width = 14.0, shape = "cone", coneHalfDeg = 50, multiHits = { 1.28, 1.68, 2.12 } },
	["131778264503196"] = { name = "Red Roc", cat = "boss", hitAt = 2.2, len = 3.833, reach = 24.0, width = 14.0, shape = "lane" },
	["92133810672065"] = { name = "TanjiroBarrage", cat = "boss", hitAt = 1.34, len = 2.822, reach = 18.0, width = 11.0, shape = "lane", multiHits = { 1.34, 1.54, 1.9, 2.45 } },
	["116824601452599"] = { name = "Yoriichi_Doll Surround_Slash", cat = "boss", hitAt = 0.34, len = 0.916, reach = 20.0, width = 20.0, shape = "circle", multiHits = { 0.34, 0.62 } },
	["82359581527365"] = { name = "Yoriichi_Doll Tornado_Slash", cat = "boss", hitAt = 0.45, len = 2.0, reach = 22.0, width = 22.0, shape = "circle" },
	["102252089279193"] = { name = "Yoriichi_Doll Triple_Slash", cat = "boss", hitAt = 0.45, len = 2.166, reach = 18.0, width = 10.0, shape = "lane", multiHits = { 0.45, 0.85, 1.24, 1.72 } },
	["88619624852658"] = { name = "Beast Initiate", cat = "breathing", hitAt = 0.26, len = 0.583, reach = 18.0, width = 10.0, shape = "lane", isGrab = true, resp = "dodge" },
	["89794269701587"] = { name = "Beast Saw", cat = "breathing", hitAt = 0.58, len = 5.316, reach = 16.0, width = 16.0, shape = "circle", multiHits = { 0.58, 1.0, 1.45, 2.33, 3.0, 3.58, 4.25 } },
	["81141273169812"] = { name = "Bisection", cat = "breathing", hitAt = 0.205, len = 0.983, reach = 13.9, width = 9.4, shape = "lane", weaponScale = true },
	["120798496842118"] = { name = "Blade Screen", cat = "breathing", hitAt = 0.338, len = 1.149, reach = 11.4, width = 9.4, shape = "lane", weaponScale = true },
	["118184796138330"] = { name = "BreathlessFeast", cat = "breathing", hitAt = 0.36, len = 0.8, reach = 13.0, width = 8.0, shape = "lane", isGrab = true, resp = "dodge" },
	["134968671761863"] = { name = "BreathlessGrabStartUp", cat = "breathing", hitAt = 0.42, len = 0.8, reach = 14.0, width = 8.5, shape = "lane", isGrab = true, resp = "dodge" },
	["107645984826464"] = { name = "BreathlessShoot1", cat = "breathing", hitAt = 0.38, len = 0.683, reach = 28.0, width = 8.0, shape = "cone", coneHalfDeg = 28 },
	["94549400654736"] = { name = "BreathlessShoot2", cat = "breathing", hitAt = 0.42, len = 0.666, reach = 28.0, width = 8.0, shape = "cone", coneHalfDeg = 28 },
	["110463530377535"] = { name = "Charged Strike", cat = "breathing", hitAt = 0.6, len = 1.149, reach = 11.4, width = 9.4, shape = "lane", unparryable = true, guardbreak = true, blockable = false, resp = "dodge", weaponScale = true },
	["89817371365365"] = { name = "Cleave", cat = "breathing", hitAt = 0.320, len = 0.983, reach = 14.8, width = 10.1, shape = "lane", weaponScale = true },
	["92506149922959"] = { name = "Constant Flux Attack", cat = "breathing", hitAt = 0.45, len = 4.0, reach = 22.0, width = 12.0, shape = "lane", multiHits = { 0.45, 0.77, 1.22, 1.94, 3.44 } },
	["90911407805938"] = { name = "Constant Flux Trigger", cat = "breathing", hitAt = 0.82, len = 1.566, reach = 22.0, width = 11.0, shape = "lane" },
	["137849748189124"] = { name = "Dashing Draw", cat = "breathing", hitAt = 0.567, len = 0.983, reach = 19.6, width = 14.0, shape = "lane", weaponScale = true },
	["86538140927802"] = { name = "Dashing Strike", cat = "breathing", hitAt = 0.554, len = 0.983, reach = 14.2, width = 9.6, shape = "lane", weaponScale = true },
	["93668794419491"] = { name = "Dashing Vertical Strike", cat = "breathing", hitAt = 0.542, len = 0.983, reach = 14.8, width = 10.1, shape = "lane", weaponScale = true },
	["118385876741193"] = { name = "Deflecting Slash", cat = "breathing", hitAt = 0.276, len = 1.0, reach = 10.4, width = 8.6, shape = "lane", weaponScale = true },
	["135126991448456"] = { name = "Fancy Draw", cat = "breathing", hitAt = 0.422, len = 0.983, reach = 14.8, width = 10.1, shape = "lane", weaponScale = true },
	["121892521405281"] = { name = "Slash", cat = "breathing", hitAt = 0.14, len = 0.733, reach = 18.0, width = 10.0, shape = "lane" },
	["119123536369877"] = { name = "FlameUltimate", cat = "breathing", hitAt = 1.18, len = 1.666, reach = 24.0, width = 14.0, shape = "lane", guardbreak = true, resp = "dodge" },
	["73411127351583"] = { name = "FlowerStrike", cat = "breathing", hitAt = 0.22, len = 0.816, reach = 16.0, width = 9.0, shape = "lane" },
	["107694643687594"] = { name = "GunBash", cat = "breathing", hitAt = 0.3, len = 0.55, reach = 11.5, width = 7.5, shape = "lane" },
	["70850582197552"] = { name = "Horizontal Cut", cat = "breathing", hitAt = 0.414, len = 0.983, reach = 11.4, width = 9.4, shape = "lane", weaponScale = true },
	["112042992590979"] = { name = "Insect Super", cat = "breathing", hitAt = 0.75, len = 5.766, reach = 20.0, width = 10.0, shape = "lane", multiHits = { 0.75, 1.47, 1.74, 2.0, 2.27, 2.55, 2.8, 3.39 } },
	["81142631458201"] = { name = "InsectUltimate", cat = "breathing", hitAt = 1.95, len = 5.983, reach = 22.0, width = 12.0, shape = "lane" },
	["94974349145857"] = { name = "Leap Cut", cat = "breathing", hitAt = 0.525, len = 1.149, reach = 19.6, width = 14.0, shape = "lane", weaponScale = true },
	["83954113772334"] = { name = "Left Ascending Slash", cat = "breathing", hitAt = 0.279, len = 0.766, reach = 10.4, width = 8.6, shape = "lane", weaponScale = true },
	["92483985212649"] = { name = "Left Blade Sweep", cat = "breathing", hitAt = 0.405, len = 0.983, reach = 12.3, width = 10.1, shape = "lane", weaponScale = true },
	["124081542432422"] = { name = "Log Throw", cat = "breathing", hitAt = 1.1, len = 1.983, reach = 45.0, width = 9.0, shape = "ray" },
	["73300071471229"] = { name = "Low Sweep", cat = "breathing", hitAt = 0.344, len = 0.983, reach = 11.4, width = 9.4, shape = "lane", weaponScale = true },
	["93425934290786"] = { name = "MistCounter", cat = "breathing", hitAt = 0.78, len = 5.066, reach = 18.0, width = 14.0, shape = "circle", multiHits = { 0.78, 1.12, 1.58, 2.3, 3.18 } },
	["131437321411676"] = { name = "MistCounter_2", cat = "breathing", hitAt = 0.78, len = 2.983, reach = 18.0, width = 14.0, shape = "circle", multiHits = { 0.78, 1.07, 1.32, 1.57, 1.82, 2.32, 2.57 } },
	["83271627029817"] = { name = "PuncturingStab", cat = "breathing", hitAt = 0.29, len = 0.566, reach = 14.0, width = 7.0, shape = "lane" },
	["109862351425934"] = { name = "Razor Slash", cat = "breathing", hitAt = 0.379, len = 0.983, reach = 11.4, width = 9.4, shape = "lane", weaponScale = true },
	["77377502968818"] = { name = "Reverse Deflecting Slash", cat = "breathing", hitAt = 0.281, len = 1.0, reach = 10.4, width = 8.6, shape = "lane", weaponScale = true },
	["122967157784719"] = { name = "Right Ascending Slash", cat = "breathing", hitAt = 0.300, len = 0.766, reach = 10.4, width = 8.6, shape = "lane", weaponScale = true },
	["72522149225706"] = { name = "Right Blade Sweep", cat = "breathing", hitAt = 0.366, len = 0.983, reach = 12.3, width = 10.1, shape = "lane", weaponScale = true },
	["100436114818064"] = { name = "Rising Vertical Slash", cat = "breathing", hitAt = 0.240, len = 0.983, reach = 11.4, width = 9.4, shape = "lane", weaponScale = true },
	["72320572966654"] = { name = "Shifting Thrust", cat = "breathing", hitAt = 0.300, len = 0.983, reach = 13.9, width = 9.4, shape = "lane", weaponScale = true },
	["116634767170748"] = { name = "Skyscraper", cat = "breathing", hitAt = 0.28, len = 0.75, reach = 14.2, width = 11.7, shape = "lane", weaponScale = true },
	["126671933936816"] = { name = "StoneUlt1", cat = "breathing", hitAt = 0.66, len = 1.166, reach = 22.0, width = 12.0, shape = "lane" },
	["78261294631140"] = { name = "StoneUlt2", cat = "breathing", hitAt = 0.28, len = 0.666, reach = 20.0, width = 12.0, shape = "lane" },
	["113851423559354"] = { name = "StoneUlt3", cat = "breathing", hitAt = 1.65, len = 2.549, reach = 24.0, width = 24.0, shape = "circle", guardbreak = true, resp = "dodge" },
	["85283772458880"] = { name = "String Performance, Bursting Bloom Attack", cat = "breathing", hitAt = 0.54, len = 1.049, reach = 20.0, width = 14.0, shape = "circle" },
	["71957187089045"] = { name = "String Performance, Bursting Bloom Startup", cat = "breathing", hitAt = 0.45, len = 0.816, reach = 20.0, width = 12.0, shape = "lane" },
	["110459686571998"] = { name = "Surface Slash", cat = "breathing", hitAt = 0.542, len = 0.983, reach = 16.8, width = 11.7, shape = "lane", weaponScale = true },
	["110295561450800"] = { name = "Thrust", cat = "breathing", hitAt = 0.329, len = 0.983, reach = 12.3, width = 10.1, shape = "lane", weaponScale = true },
	["75626377405623"] = { name = "Thunderclap and Flash", cat = "breathing", hitAt = 0.68, len = 1.666, reach = 38.0, width = 11.0, shape = "ray", multiHits = { 0.68, 1.3 } },
	["92450137405039"] = { name = "Vertical Slash", cat = "breathing", hitAt = 0.35, len = 0.983, reach = 11.4, width = 9.4, shape = "lane", weaponScale = true },
	["92022596098087"] = { name = "Water Dragon Attack", cat = "breathing", hitAt = 2.52, len = 3.666, reach = 26.0, width = 14.0, shape = "lane" },
	["95201557692619"] = { name = "Water Dragon Trigger", cat = "breathing", hitAt = 1.2, len = 1.566, reach = 24.0, width = 12.0, shape = "lane" },
	["96650971986904"] = { name = "Wheelcut", cat = "breathing", hitAt = 0.187, len = 0.866, reach = 16.8, width = 11.7, shape = "lane", weaponScale = true, multiHits = { 0.187, 0.297, 0.407, 0.517 } },
	["134511187868427"] = { name = "Whirling Rising Slash", cat = "breathing", hitAt = 0.315, len = 0.983, reach = 16.8, width = 11.7, shape = "lane", weaponScale = true },
	["102228076842817"] = { name = "Axe and Flail: 360° Slash", cat = "breathing", hitAt = 0.325, len = 1.166, reach = 23.1, width = 14.8, shape = "circle" },
	["102034180660717"] = { name = "Axe and Flail: Bisection", cat = "breathing", hitAt = 0.200, len = 1.0, reach = 20.7, width = 14.3, shape = "lane" },
	["136209992367906"] = { name = "Axe and Flail: Blade Screen", cat = "breathing", hitAt = 0.338, len = 1.0, reach = 18.2, width = 14.3, shape = "lane" },
	["84790596028656"] = { name = "Axe and Flail: Charged Strike", cat = "breathing", hitAt = 0.72, len = 1.5, reach = 18.2, width = 14.3, shape = "lane", unparryable = true, guardbreak = true, blockable = false, resp = "dodge" },
	["78549063320103"] = { name = "Axe and Flail: Cleave", cat = "breathing", hitAt = 0.320, len = 1.166, reach = 22.2, width = 15.4, shape = "lane" },
	["95133925911240"] = { name = "Axe and Flail: Dashing Draw", cat = "breathing", hitAt = 0.567, len = 1.016, reach = 29.8, width = 21.4, shape = "lane" },
	["124068894263063"] = { name = "Axe and Flail: Dashing Strike", cat = "breathing", hitAt = 0.552, len = 1.333, reach = 21.2, width = 14.6, shape = "lane" },
	["126605606669012"] = { name = "Axe and Flail: Dashing Vertical Strike", cat = "breathing", hitAt = 0.32, len = 1.0, reach = 22.2, width = 15.4, shape = "lane" },
	["116596541271857"] = { name = "Axe and Flail: Deflecting Slash", cat = "breathing", hitAt = 0.276, len = 1.0, reach = 16.7, width = 13.1, shape = "lane" },
	["121030390212655"] = { name = "Axe and Flail: Fancy Draw", cat = "breathing", hitAt = 0.426, len = 1.0, reach = 22.2, width = 15.4, shape = "lane" },
	["120878668112112"] = { name = "Axe and Flail: Horizontal Cut", cat = "breathing", hitAt = 0.414, len = 1.149, reach = 18.2, width = 14.3, shape = "lane" },
	["119377552211100"] = { name = "Axe and Flail: Leap Cut", cat = "breathing", hitAt = 0.525, len = 1.366, reach = 29.8, width = 21.4, shape = "lane" },
	["73869668635578"] = { name = "Axe and Flail: Left Ascending Slash", cat = "breathing", hitAt = 0.267, len = 0.75, reach = 16.7, width = 13.1, shape = "lane" },
	["103235478978957"] = { name = "Axe and Flail: Left Blade Sweep", cat = "breathing", hitAt = 0.405, len = 1.016, reach = 19.7, width = 15.4, shape = "lane" },
	["99754666846218"] = { name = "Axe and Flail: Low Sweep", cat = "breathing", hitAt = 0.344, len = 1.0, reach = 18.2, width = 14.3, shape = "lane" },
	["123174663833735"] = { name = "Axe and Flail: Razor Slash", cat = "breathing", hitAt = 0.388, len = 1.016, reach = 18.2, width = 14.3, shape = "lane" },
	["75600176467906"] = { name = "Axe and Flail: Reverse Deflecting Slash", cat = "breathing", hitAt = 0.271, len = 1.0, reach = 16.7, width = 13.1, shape = "lane" },
	["123366598899761"] = { name = "Axe and Flail: Right Ascending Slash", cat = "breathing", hitAt = 0.300, len = 0.75, reach = 16.7, width = 13.1, shape = "lane" },
	["106561048957795"] = { name = "Axe and Flail: Right Blade Sweep", cat = "breathing", hitAt = 0.357, len = 1.0, reach = 19.7, width = 15.4, shape = "lane" },
	["133808293054177"] = { name = "Axe and Flail: Rising Vertical Slash", cat = "breathing", hitAt = 0.240, len = 1.0, reach = 18.2, width = 14.3, shape = "lane" },
	["78571525189903"] = { name = "Axe and Flail: Shifting Thrust", cat = "breathing", hitAt = 0.300, len = 1.0, reach = 20.7, width = 14.3, shape = "lane" },
	["101376356487138"] = { name = "Axe and Flail: Skyscraper", cat = "breathing", hitAt = 0.28, len = 1.0, reach = 22.8, width = 17.8, shape = "lane" },
	["92637237945434"] = { name = "Axe and Flail: Surface Slash", cat = "breathing", hitAt = 0.542, len = 1.216, reach = 25.3, width = 17.8, shape = "lane" },
	["112409007112838"] = { name = "Axe and Flail: Thrust", cat = "breathing", hitAt = 0.329, len = 1.0, reach = 19.7, width = 15.4, shape = "lane" },
	["80024788239977"] = { name = "Axe and Flail: Vertical Slash", cat = "breathing", hitAt = 0.35, len = 1.166, reach = 18.2, width = 14.3, shape = "lane" },
	["73848868615467"] = { name = "Axe and Flail: Wheelcut", cat = "breathing", hitAt = 0.187, len = 1.666, reach = 25.3, width = 17.8, shape = "lane", multiHits = { 0.187, 0.297, 0.407, 0.517 } },
	["83430322556601"] = { name = "Axe and Flail: Whirling Rising Slash", cat = "breathing", hitAt = 0.315, len = 0.85, reach = 25.3, width = 17.8, shape = "lane" },
	["138006268699237"] = { name = "Dual Katanas: 360° Slash", cat = "breathing", hitAt = 0.325, len = 1.066, reach = 14.7, width = 9.5, shape = "circle" },
	["94875958382680"] = { name = "Dual Katanas: Bisection", cat = "breathing", hitAt = 0.200, len = 0.983, reach = 14.1, width = 9.1, shape = "lane" },
	["132752614630493"] = { name = "Dual Katanas: Blade Screen", cat = "breathing", hitAt = 0.323, len = 1.149, reach = 11.6, width = 9.1, shape = "lane" },
	["78276636693839"] = { name = "Dual Katanas: Charged Strike", cat = "breathing", hitAt = 0.6, len = 1.149, reach = 11.6, width = 9.1, shape = "lane", unparryable = true, guardbreak = true, blockable = false, resp = "dodge" },
	["92533536977293"] = { name = "Dual Katanas: Cleave", cat = "breathing", hitAt = 0.320, len = 0.983, reach = 15.1, width = 9.8, shape = "lane" },
	["105864439668467"] = { name = "Dual Katanas: Crosscut", cat = "breathing", hitAt = 0.625, len = 0.833, reach = 14.7, width = 9.5, shape = "lane" },
	["116351523989705"] = { name = "Dual Katanas: Dashing Draw", cat = "breathing", hitAt = 0.567, len = 0.983, reach = 19.9, width = 13.6, shape = "lane" },
	["112945367118544"] = { name = "Dual Katanas: Dashing Strike", cat = "breathing", hitAt = 0.613, len = 0.983, reach = 14.4, width = 9.3, shape = "lane" },
	["139566551106205"] = { name = "Dual Katanas: Dashing Vertical Strike", cat = "breathing", hitAt = 0.337, len = 0.983, reach = 15.1, width = 9.8, shape = "lane" },
	["85621954061666"] = { name = "Dual Katanas: Deflecting Slash", cat = "breathing", hitAt = 0.276, len = 1.0, reach = 10.6, width = 8.3, shape = "lane" },
	["97663328200199"] = { name = "Dual Katanas: Fancy Draw", cat = "breathing", hitAt = 0.426, len = 0.983, reach = 15.1, width = 9.8, shape = "lane" },
	["127889462510427"] = { name = "Dual Katanas: Horizontal Cut", cat = "breathing", hitAt = 0.426, len = 0.983, reach = 11.6, width = 9.1, shape = "lane" },
	["93502856786121"] = { name = "Dual Katanas: LateralWheel", cat = "breathing", hitAt = 0.658, len = 2.033, reach = 14.7, width = 9.5, shape = "lane" },
	["128496462597825"] = { name = "Dual Katanas: Leap Cut", cat = "breathing", hitAt = 0.525, len = 1.149, reach = 19.9, width = 13.6, shape = "lane" },
	["72642790606502"] = { name = "Dual Katanas: Left Ascending Slash", cat = "breathing", hitAt = 0.267, len = 0.766, reach = 10.6, width = 8.3, shape = "lane" },
	["123489467717732"] = { name = "Dual Katanas: Left Blade Sweep", cat = "breathing", hitAt = 0.405, len = 1.0, reach = 12.6, width = 9.8, shape = "lane" },
	["88296764957898"] = { name = "Dual Katanas: Low Sweep", cat = "breathing", hitAt = 0.344, len = 1.0, reach = 11.6, width = 9.1, shape = "lane" },
	["129979814269477"] = { name = "Dual Katanas: Razor Slash", cat = "breathing", hitAt = 0.388, len = 0.983, reach = 11.6, width = 9.1, shape = "lane" },
	["105055975605365"] = { name = "Dual Katanas: Reverse Deflecting Slash", cat = "breathing", hitAt = 0.271, len = 1.0, reach = 10.6, width = 8.3, shape = "lane" },
	["118458817131541"] = { name = "Dual Katanas: Right Ascending Slash", cat = "breathing", hitAt = 0.298, len = 0.766, reach = 10.6, width = 8.3, shape = "lane" },
	["83477095064393"] = { name = "Dual Katanas: Right Blade Sweep", cat = "breathing", hitAt = 0.357, len = 0.983, reach = 12.6, width = 9.8, shape = "lane" },
	["109723145745607"] = { name = "Dual Katanas: Rising Vertical Slash", cat = "breathing", hitAt = 0.240, len = 0.983, reach = 11.6, width = 9.1, shape = "lane" },
	["111262299858742"] = { name = "Dual Katanas: Shifting Thrust", cat = "breathing", hitAt = 0.300, len = 0.983, reach = 14.1, width = 9.1, shape = "lane" },
	["80812885747182"] = { name = "Dual Katanas: Surface Slash", cat = "breathing", hitAt = 0.525, len = 0.983, reach = 17.0, width = 11.3, shape = "lane" },
	["119743876975903"] = { name = "Dual Katanas: Thrust", cat = "breathing", hitAt = 0.329, len = 0.983, reach = 12.6, width = 9.8, shape = "lane" },
	["104594614993155"] = { name = "Dual Katanas: Vertical Slash", cat = "breathing", hitAt = 0.35, len = 0.983, reach = 11.6, width = 9.1, shape = "lane" },
	["102688228343773"] = { name = "Dual Katanas: Wheelcut", cat = "breathing", hitAt = 0.187, len = 0.866, reach = 17.0, width = 11.3, shape = "lane", multiHits = { 0.187, 0.297, 0.407, 0.517 } },
	["139827274631896"] = { name = "Dual Katanas: Whirling Rising Slash", cat = "breathing", hitAt = 0.315, len = 0.983, reach = 17.0, width = 11.3, shape = "lane" },
	["78347753088902"] = { name = "Whip Blade: 360° Slash", cat = "breathing", hitAt = 0.517, len = 1.166, reach = 23.8, width = 15.3, shape = "circle" },
	["89148937225339"] = { name = "Whip Blade: Bisection", cat = "breathing", hitAt = 0.200, len = 1.0, reach = 21.3, width = 14.7, shape = "lane" },
	["78984170407095"] = { name = "Whip Blade: Blade Screen", cat = "breathing", hitAt = 0.338, len = 1.166, reach = 18.8, width = 14.7, shape = "lane" },
	["93768214650846"] = { name = "Whip Blade: Charged Strike", cat = "breathing", hitAt = 0.6, len = 1.333, reach = 18.8, width = 14.7, shape = "lane", unparryable = true, guardbreak = true, blockable = false, resp = "dodge" },
	["100430706050141"] = { name = "Whip Blade: Cleave", cat = "breathing", hitAt = 0.320, len = 1.0, reach = 22.8, width = 15.9, shape = "lane" },
	["119133808259426"] = { name = "Whip Blade: Crosscut", cat = "breathing", hitAt = 0.641, len = 0.833, reach = 23.8, width = 15.3, shape = "lane" },
	["76726735762666"] = { name = "Whip Blade: Dashing Draw", cat = "breathing", hitAt = 0.567, len = 1.0, reach = 30.7, width = 22.0, shape = "lane" },
	["80501132033501"] = { name = "Whip Blade: Dashing Strike", cat = "breathing", hitAt = 0.552, len = 1.666, reach = 21.7, width = 15.1, shape = "lane" },
	["139452747541837"] = { name = "Whip Blade: Dashing Vertical Strike", cat = "breathing", hitAt = 0.2, len = 1.0, reach = 22.8, width = 15.9, shape = "lane" },
	["137443115523738"] = { name = "Whip Blade: Deflecting Slash", cat = "breathing", hitAt = 0.276, len = 1.0, reach = 17.2, width = 13.5, shape = "lane" },
	["76288603637672"] = { name = "Whip Blade: Fancy Draw", cat = "breathing", hitAt = 0.426, len = 1.0, reach = 22.8, width = 15.9, shape = "lane" },
	["126984020707739"] = { name = "Whip Blade: Horizontal Cut", cat = "breathing", hitAt = 0.414, len = 1.0, reach = 18.8, width = 14.7, shape = "lane" },
	["135183753909148"] = { name = "Whip Blade: LateralWheel", cat = "breathing", hitAt = 0.675, len = 2.033, reach = 23.8, width = 15.3, shape = "lane" },
	["114187419844994"] = { name = "Whip Blade: Leap Cut", cat = "breathing", hitAt = 0.525, len = 1.666, reach = 30.7, width = 22.0, shape = "lane" },
	["135873959411814"] = { name = "Whip Blade: Left Ascending Slash", cat = "breathing", hitAt = 0.267, len = 0.75, reach = 17.2, width = 13.5, shape = "lane" },
	["97931451183476"] = { name = "Whip Blade: Left Blade Sweep", cat = "breathing", hitAt = 0.405, len = 1.0, reach = 20.3, width = 15.9, shape = "lane" },
	["100515622257002"] = { name = "Whip Blade: Low Sweep", cat = "breathing", hitAt = 0.344, len = 1.0, reach = 18.8, width = 14.7, shape = "lane" },
	["93606523254327"] = { name = "Whip Blade: Razor Slash", cat = "breathing", hitAt = 0.388, len = 1.0, reach = 18.8, width = 14.7, shape = "lane" },
	["111643235450282"] = { name = "Whip Blade: Reverse Deflecting Slash", cat = "breathing", hitAt = 0.271, len = 1.0, reach = 17.2, width = 13.5, shape = "lane" },
	["122351283248619"] = { name = "Whip Blade: Right Ascending Slash", cat = "breathing", hitAt = 0.300, len = 0.75, reach = 17.2, width = 13.5, shape = "lane" },
	["108901078044840"] = { name = "Whip Blade: Right Blade Sweep", cat = "breathing", hitAt = 0.357, len = 1.0, reach = 20.3, width = 15.9, shape = "lane" },
	["136281912863528"] = { name = "Whip Blade: Rising Vertical Slash", cat = "breathing", hitAt = 0.240, len = 1.0, reach = 18.8, width = 14.7, shape = "lane" },
	["100990285405088"] = { name = "Whip Blade: Shifting Thrust", cat = "breathing", hitAt = 0.300, len = 1.0, reach = 21.3, width = 14.7, shape = "lane" },
	["95400068788207"] = { name = "Whip Blade: Surface Slash", cat = "breathing", hitAt = 0.542, len = 1.216, reach = 26.0, width = 18.4, shape = "lane" },
	["134020577619971"] = { name = "Whip Blade: Thrust", cat = "breathing", hitAt = 0.329, len = 1.0, reach = 20.3, width = 15.9, shape = "lane" },
	["131224529193765"] = { name = "Whip Blade: Thrust", cat = "breathing", hitAt = 0.329, len = 1.0, reach = 20.3, width = 15.9, shape = "lane" },
	["82067081765871"] = { name = "Whip Blade: Wheelcut", cat = "breathing", hitAt = 0.187, len = 1.666, reach = 26.0, width = 18.4, shape = "lane", multiHits = { 0.187, 0.297, 0.407, 0.517 } },
	["97482492158334"] = { name = "Whip Blade: Whirling Rising Slash", cat = "breathing", hitAt = 0.315, len = 0.85, reach = 26.0, width = 18.4, shape = "lane" },
	["78755473676699"] = { name = "NPC CrawlerDemon ChargeRoar", cat = "npc", hitAt = 1.075, len = 2.0, reach = 18.0, width = 18.0, shape = "circle" },
	["75988784806489"] = { name = "NPC CrawlerDemon Swing 1", cat = "npc", hitAt = 0.458, len = 0.833, reach = 12.5, width = 8.0, shape = "lane" },
	["123793554722807"] = { name = "NPC CrawlerDemon Swing 2", cat = "npc", hitAt = 0.375, len = 0.833, reach = 12.5, width = 8.0, shape = "lane" },
	["131324907921733"] = { name = "NPC CrawlerDemon SwingHeavy", cat = "npc", hitAt = 0.35, len = 1.0, reach = 16.0, width = 12.0, shape = "lane", guardbreak = true, blockable = false, resp = "dodge" },
	["106489322754283"] = { name = "NPC FishDemon ChargeRoar", cat = "npc", hitAt = 0.791, len = 1.416, reach = 20.5, width = 19.5, shape = "circle" },
	["100406776445551"] = { name = "NPC FishDemon SLAM ANIM", cat = "npc", hitAt = 2.391, len = 3.5, reach = 17.5, width = 12.5, shape = "circle", groundOnly = true },
	["89840346428051"] = { name = "NPC FishDemon Swing 1", cat = "npc", hitAt = 0.55, len = 1.0, reach = 15.0, width = 9.5, shape = "lane" },
	["112155766524595"] = { name = "NPC FishDemon Swing 2", cat = "npc", hitAt = 0.381, len = 1.0, reach = 15.0, width = 9.5, shape = "lane" },
	["95893358311161"] = { name = "NPC FishDemon SwingHeavy", cat = "npc", hitAt = 0.791, len = 1.416, reach = 17.5, width = 12.5, shape = "lane", guardbreak = true, blockable = false, resp = "dodge" },
	-- Measured on PV1066: damage ticks from track position 0.65 to 1.73. The server ends any guard after ~0.9 s,
	-- so one block cannot cover it: dash out on the first tick and block what still reaches us.
	["12479234506"] = { name = "NPC Hand_Demon ChargeRoar", cat = "npc", hitAt = 0.69, multiHits = { 0.69, 0.95, 1.2, 1.45, 1.7 }, len = 2.0, reach = 20.5, width = 19.5, shape = "circle", resp = "dodge" },
	["82165133143657"] = { name = "NPC HeadlessDemon ChargeRoar", cat = "npc", hitAt = 0.958, len = 2.0, reach = 18.0, width = 18.0, shape = "circle" },
	["130642179790781"] = { name = "NPC HeadlessDemon Swing 1", cat = "npc", hitAt = 0.275, len = 0.5, reach = 12.5, width = 8.0, shape = "lane" },
	["104624076057366"] = { name = "NPC HeadlessDemon Swing 2", cat = "npc", hitAt = 0.291, len = 0.5, reach = 12.5, width = 8.0, shape = "lane" },
	["139456444965718"] = { name = "NPC HeadlessDemon SwingHeavy", cat = "npc", hitAt = 0.325, len = 1.0, reach = 16.0, width = 12.0, shape = "lane", guardbreak = true, blockable = false, resp = "dodge" },
	["95237831104838"] = { name = "NPC LargeDemon ChargeRoar", cat = "npc", hitAt = 3.041, len = 5.9, reach = 20.5, width = 19.5, shape = "circle" },
	["108020193616924"] = { name = "NPC LargeDemon Swing 1", cat = "npc", hitAt = 0.458, len = 0.666, reach = 15.0, width = 9.5, shape = "lane" },
	["131927728467967"] = { name = "NPC LargeDemon Swing 2", cat = "npc", hitAt = 0.408, len = 0.8, reach = 15.0, width = 9.5, shape = "lane" },
	["135368705043784"] = { name = "NPC LargeDemon SwingHeavy", cat = "npc", hitAt = 0.975, len = 1.833, reach = 18.0, width = 12.5, shape = "lane", guardbreak = true, blockable = false, resp = "dodge" },
	["128553590268465"] = { name = "NPC MantisDemon ChargeRoar", cat = "npc", hitAt = 0.958, len = 2.0, reach = 18.0, width = 18.0, shape = "circle" },
	["98302460831762"] = { name = "NPC MantisDemon Swing 1", cat = "npc", hitAt = 0.375, len = 0.833, reach = 12.5, width = 8.0, shape = "lane" },
	["96868996638479"] = { name = "NPC MantisDemon Swing 2", cat = "npc", hitAt = 0.291, len = 0.833, reach = 12.5, width = 8.0, shape = "lane" },
	["78566332076418"] = { name = "NPC MantisDemon SwingHeavy", cat = "npc", hitAt = 0.375, len = 1.0, reach = 16.0, width = 12.0, shape = "lane", guardbreak = true, blockable = false, resp = "dodge" },
	["17248083631"] = { name = "NPC MuscleDemon ChargeRoar", cat = "npc", hitAt = 1.191, len = 2.849, reach = 20.5, width = 19.5, shape = "circle" },
	["17172838294"] = { name = "NPC MuscleDemon Swing 1", cat = "npc", hitAt = 0.481, len = 1.183, reach = 15.0, width = 9.5, shape = "lane" },
	["17172841381"] = { name = "NPC MuscleDemon Swing 2", cat = "npc", hitAt = 0.498, len = 1.299, reach = 15.0, width = 9.5, shape = "lane" },
	["17167876049"] = { name = "NPC MuscleDemon SwingHeavy", cat = "npc", hitAt = 0.683, len = 1.316, reach = 18.0, width = 12.5, shape = "lane", guardbreak = true, blockable = false, resp = "dodge" },
	["92750400594973"] = { name = "NPC SpiderDemon ChargeRoar", cat = "npc", hitAt = 0.958, len = 2.0, reach = 18.0, width = 18.0, shape = "circle" },
	["91704076119884"] = { name = "NPC SpiderDemon SpitAttack", cat = "npc", hitAt = 0.55, len = 1.0, reach = 28.0, width = 8.0, shape = "ray" },
	["97765623615161"] = { name = "NPC SpiderDemon Swing 1", cat = "npc", hitAt = 0.358, len = 0.883, reach = 12.5, width = 8.0, shape = "lane" },
	["118839283516161"] = { name = "NPC SpiderDemon Swing 2", cat = "npc", hitAt = 0.375, len = 0.866, reach = 12.5, width = 8.0, shape = "lane" },
	["128588988263790"] = { name = "NPC SpiderDemon SwingHeavy", cat = "npc", hitAt = 0.325, len = 1.183, reach = 16.0, width = 12.0, shape = "lane", guardbreak = true, blockable = false, resp = "dodge" },
	["125676322028908"] = { name = "NPC TallDemon ChargeRoar", cat = "npc", hitAt = 1.075, len = 2.0, reach = 20.5, width = 19.5, shape = "circle" },
	["137486230728939"] = { name = "NPC TallDemon Swing 1", cat = "npc", hitAt = 0.317, len = 0.833, reach = 15.0, width = 9.5, shape = "lane" },
	["95851786218933"] = { name = "NPC TallDemon Swing 2", cat = "npc", hitAt = 0.317, len = 0.833, reach = 15.0, width = 9.5, shape = "lane" },
	["113917586308171"] = { name = "NPC TallDemon SwingHeavy", cat = "npc", hitAt = 0.399, len = 1.0, reach = 18.0, width = 12.5, shape = "lane", guardbreak = true, blockable = false, resp = "dodge" },
	["100921399227121"] = { name = "NPC TongueDemon ChargeRoar", cat = "npc", hitAt = 1.083, len = 2.0, reach = 18.0, width = 18.0, shape = "circle" },
	["127692314562393"] = { name = "NPC TongueDemon Swing 1", cat = "npc", hitAt = 0.391, len = 0.833, reach = 12.5, width = 8.0, shape = "lane" },
	["72892713377575"] = { name = "NPC TongueDemon Swing 2", cat = "npc", hitAt = 0.133, len = 0.833, reach = 12.5, width = 8.0, shape = "lane" },
	["77211261155160"] = { name = "NPC TongueDemon SwingHeavy", cat = "npc", hitAt = 0.375, len = 1.0, reach = 16.0, width = 12.0, shape = "lane", guardbreak = true, blockable = false, resp = "dodge" },
	["12378289241"] = { name = "NPC 1 Swing 1", cat = "npc", hitAt = 0.365, len = 0.833, reach = 14.5, width = 11.0, shape = "lane", release = NPC_RELEASE },
	["12378293285"] = { name = "NPC 1 Swing 2", cat = "npc", hitAt = 0.365, len = 0.833, reach = 14.5, width = 11.0, shape = "lane", release = NPC_RELEASE },
	["12471770267"] = { name = "NPC 1 SwingHeavy", cat = "npc", hitAt = 0.380, len = 1.0, reach = 16.0, width = 12.0, shape = "lane", guardbreak = true, blockable = false, resp = "dodge" },
	["12934301557"] = { name = "NPC 2 Swing 1", cat = "npc", hitAt = 0.365, len = 0.833, reach = 14.5, width = 11.0, shape = "lane", release = NPC_RELEASE },
	["12934303610"] = { name = "NPC 2 Swing 2", cat = "npc", hitAt = 0.365, len = 0.833, reach = 14.5, width = 11.0, shape = "lane", release = NPC_RELEASE },
	-- Measured on Fat Savage Demon, PV1066: damage at track position 0.378 and 0.401 (was a 0.474 kinematic guess).
	["12934568935"] = { name = "NPC 2 SwingHeavy", cat = "npc", hitAt = 0.385, len = 1.0, reach = 16.0, width = 12.0, shape = "lane", guardbreak = true, blockable = false, resp = "dodge" },
	["114963944500430"] = { name = "Akaza Swing 1", cat = "weapon", hitAt = 0.275, len = 0.5, reach = 11.5, width = 7.0, shape = "lane", weaponScale = true },
	["140516316607535"] = { name = "Akaza Swing 2", cat = "weapon", hitAt = 0.275, len = 0.5, reach = 11.5, width = 7.0, shape = "lane", weaponScale = true },
	["110422029540939"] = { name = "Akaza Swing 3", cat = "weapon", hitAt = 0.316, len = 0.833, reach = 11.5, width = 7.0, shape = "lane", weaponScale = true },
	["117495825093770"] = { name = "Arrow Swing 1", cat = "weapon", hitAt = 0.391, len = 0.616, reach = 11.0, width = 7.0, shape = "lane", weaponScale = true },
	["84167779514722"] = { name = "Arrow Swing 2", cat = "weapon", hitAt = 0.375, len = 0.883, reach = 11.0, width = 7.0, shape = "lane", weaponScale = true },
	["116193058630291"] = { name = "Arrow Swing 3", cat = "weapon", hitAt = 0.247, len = 0.649, reach = 11.0, width = 7.0, shape = "lane", weaponScale = true },
	["105005281614769"] = { name = "Arrow Swing 4", cat = "weapon", hitAt = 0.375, len = 0.683, reach = 11.0, width = 7.0, shape = "lane", weaponScale = true },
	["133075846041696"] = { name = "Axe and Flail Old Swing 1", cat = "weapon", hitAt = 0.325, len = 1.25, reach = 15.0, width = 8.5, shape = "lane", weaponScale = true },
	["130063443100275"] = { name = "Axe and Flail Old Swing 2", cat = "weapon", hitAt = 0.35, len = 1.25, reach = 15.0, width = 8.5, shape = "lane", weaponScale = true },
	["86552312023244"] = { name = "Axe and Flail Old Swing 3", cat = "weapon", hitAt = 0.45, len = 1.116, reach = 15.0, width = 8.5, shape = "lane", weaponScale = true },
	["78644074055527"] = { name = "Axe and Flail Swing 1", cat = "weapon", hitAt = 0.542, len = 1.25, reach = 15.5, width = 9.0, shape = "lane", weaponScale = true },
	["94063332863303"] = { name = "Axe and Flail Swing 2", cat = "weapon", hitAt = 0.542, len = 1.25, reach = 15.5, width = 9.0, shape = "lane", weaponScale = true },
	["74150618189972"] = { name = "Axe and Flail Swing 3", cat = "weapon", hitAt = 0.583, len = 1.25, reach = 15.5, width = 9.0, shape = "lane", weaponScale = true },
	["90794013898855"] = { name = "Biwa Swing 1", cat = "weapon", hitAt = 0.275, len = 0.566, reach = 11.5, width = 7.5, shape = "lane", weaponScale = true },
	["94955230561615"] = { name = "Biwa Swing 2", cat = "weapon", hitAt = 0.316, len = 0.5, reach = 11.5, width = 7.5, shape = "lane", weaponScale = true },
	["78970968124809"] = { name = "Biwa Swing 3", cat = "weapon", hitAt = 0.316, len = 0.55, reach = 11.5, width = 7.5, shape = "lane", weaponScale = true },
	["136002081462705"] = { name = "BloodScythe Swing 1", cat = "weapon", hitAt = 0.325, len = 0.833, reach = 12.0, width = 7.5, shape = "lane", weaponScale = true },
	["118748761326059"] = { name = "BloodScythe Swing 2", cat = "weapon", hitAt = 0.325, len = 0.833, reach = 12.0, width = 7.5, shape = "lane", weaponScale = true },
	["82751510798029"] = { name = "BloodScythe Swing 3", cat = "weapon", hitAt = 0.275, len = 0.833, reach = 12.0, width = 7.5, shape = "lane", weaponScale = true },
	["122957609064426"] = { name = "Demon Flames Swing 1", cat = "weapon", hitAt = 0.358, len = 0.583, reach = 10.5, width = 7.0, shape = "lane", weaponScale = true },
	["70730933037601"] = { name = "Demon Flames Swing 2", cat = "weapon", hitAt = 0.358, len = 0.583, reach = 10.5, width = 7.0, shape = "lane", weaponScale = true },
	["129977521732344"] = { name = "Demon Flames Swing 3", cat = "weapon", hitAt = 0.358, len = 0.583, reach = 10.5, width = 7.0, shape = "lane", weaponScale = true },
	["93509317884368"] = { name = "Demon Flames Swing 4", cat = "weapon", hitAt = 0.358, len = 0.583, reach = 10.5, width = 7.0, shape = "lane", weaponScale = true },
	["131018898540176"] = { name = "Douma Swing 1", cat = "weapon", hitAt = 0.325, len = 0.833, reach = 11.5, width = 7.5, shape = "lane", weaponScale = true },
	["87050600796543"] = { name = "Douma Swing 2", cat = "weapon", hitAt = 0.325, len = 0.833, reach = 11.5, width = 7.5, shape = "lane", weaponScale = true },
	["133467971807935"] = { name = "Douma Swing 3", cat = "weapon", hitAt = 0.375, len = 0.949, reach = 11.5, width = 7.5, shape = "lane", weaponScale = true },
	["106512854050219"] = { name = "Dual Chained Cleavers Swing 1", cat = "weapon", hitAt = 0.325, len = 0.833, reach = 11.5, width = 7.5, shape = "lane", weaponScale = true },
	["98407683592963"] = { name = "Dual Chained Cleavers Swing 2", cat = "weapon", hitAt = 0.308, len = 0.833, reach = 11.5, width = 7.5, shape = "lane", weaponScale = true },
	["107780513052787"] = { name = "Dual Chained Cleavers Swing 3", cat = "weapon", hitAt = 0.267, len = 0.699, reach = 11.5, width = 7.5, shape = "lane", weaponScale = true },
	["128960804765215"] = { name = "Dual Katanas Swing 1", cat = "weapon", hitAt = 0.235, len = 0.833, reach = 10.5, width = 7.0, shape = "lane", weaponScale = true },
	["79852390175718"] = { name = "Dual Katanas Swing 2", cat = "weapon", hitAt = 0.235, len = 0.833, reach = 10.5, width = 7.0, shape = "lane", weaponScale = true },
	["139523947244480"] = { name = "Dual Katanas Swing 3", cat = "weapon", hitAt = 0.230, len = 0.833, reach = 10.5, width = 7.0, shape = "lane", weaponScale = true },
	["104501855908218"] = { name = "Enmu Swing 1", cat = "weapon", hitAt = 0.216, len = 0.833, reach = 12.5, width = 7.5, shape = "lane", weaponScale = true },
	["108085668986090"] = { name = "Enmu Swing 2", cat = "weapon", hitAt = 0.308, len = 0.833, reach = 12.5, width = 7.5, shape = "lane", weaponScale = true },
	["109389209093322"] = { name = "Enmu Swing 3", cat = "weapon", hitAt = 0.308, len = 0.833, reach = 12.5, width = 7.5, shape = "lane", weaponScale = true },
	["87278558209945"] = { name = "Enmu TentacleSwing 1", cat = "weapon", hitAt = 0.275, len = 0.666, reach = 12.5, width = 7.5, shape = "lane", weaponScale = true },
	["114747878732868"] = { name = "Enmu TentacleSwing 2", cat = "weapon", hitAt = 0.35, len = 0.833, reach = 12.5, width = 7.5, shape = "lane", weaponScale = true },
	["117323285054877"] = { name = "Enmu TentacleSwing 3", cat = "weapon", hitAt = 0.35, len = 0.833, reach = 12.5, width = 7.5, shape = "lane", weaponScale = true },
	["136896697359366"] = { name = "Fist Swing 1", cat = "weapon", hitAt = 0.275, len = 0.8, reach = 10.0, width = 6.5, shape = "lane", weaponScale = true },
	["85951209744804"] = { name = "Fist Swing 2", cat = "weapon", hitAt = 0.275, len = 0.5, reach = 10.0, width = 6.5, shape = "lane", weaponScale = true },
	["71699905210172"] = { name = "Fist Swing 3", cat = "weapon", hitAt = 0.291, len = 0.5, reach = 10.0, width = 6.5, shape = "lane", weaponScale = true },
	["85095741237424"] = { name = "Fist Swing 4", cat = "weapon", hitAt = 0.291, len = 0.5, reach = 10.0, width = 6.5, shape = "lane", weaponScale = true },
	["72073358962771"] = { name = "Gyokko Swing 1", cat = "weapon", hitAt = 0.275, len = 0.583, reach = 10.5, width = 7.0, shape = "lane", weaponScale = true },
	["81015250378796"] = { name = "Gyokko Swing 2", cat = "weapon", hitAt = 0.275, len = 0.583, reach = 10.5, width = 7.0, shape = "lane", weaponScale = true },
	["96218306799741"] = { name = "Gyokko Swing 3", cat = "weapon", hitAt = 0.308, len = 0.583, reach = 10.5, width = 7.0, shape = "lane", weaponScale = true },
	["85491555652322"] = { name = "Hairo Swing 1", cat = "weapon", hitAt = 0.275, len = 0.583, reach = 10.5, width = 7.0, shape = "lane", weaponScale = true },
	["74930723516307"] = { name = "Hairo Swing 2", cat = "weapon", hitAt = 0.316, len = 0.5, reach = 10.5, width = 7.0, shape = "lane", weaponScale = true },
	["133178078574015"] = { name = "Hairo Swing 3", cat = "weapon", hitAt = 0.275, len = 0.583, reach = 10.5, width = 7.0, shape = "lane", weaponScale = true },
	["134929736595308"] = { name = "HairoForm Swing 1", cat = "weapon", hitAt = 0.308, len = 0.616, reach = 11.5, width = 7.5, shape = "lane", weaponScale = true },
	["81779390960559"] = { name = "HairoForm Swing 2", cat = "weapon", hitAt = 0.291, len = 0.649, reach = 11.5, width = 7.5, shape = "lane", weaponScale = true },
	["134854562885949"] = { name = "HairoForm Swing 3", cat = "weapon", hitAt = 0.366, len = 0.616, reach = 11.5, width = 7.5, shape = "lane", weaponScale = true },
	["14876474667"] = { name = "HandDemon Swing 1", cat = "weapon", hitAt = 1.042, len = 1.566, reach = 14.0, width = 8.5, shape = "lane", weaponScale = true },
	["14876478177"] = { name = "HandDemon SwingHeavy", cat = "weapon", hitAt = 0.658, len = 1.566, reach = 15.5, width = 9.5, shape = "lane", weaponScale = true },
	["129491950553351"] = { name = "Hantengu Swing 1", cat = "weapon", hitAt = 0.291, len = 0.833, reach = 12.5, width = 7.5, shape = "lane", weaponScale = true },
	["104266093870045"] = { name = "Hantengu Swing 2", cat = "weapon", hitAt = 0.291, len = 0.833, reach = 12.5, width = 7.5, shape = "lane", weaponScale = true },
	["73932785329033"] = { name = "Hantengu Swing 3", cat = "weapon", hitAt = 0.275, len = 0.833, reach = 12.5, width = 7.5, shape = "lane", weaponScale = true },
	["115303424547856"] = { name = "Hiasobi Temari Swing 1", cat = "weapon", hitAt = 0.325, len = 0.6, reach = 11.0, width = 7.0, shape = "lane", weaponScale = true },
	["125418011270929"] = { name = "Hiasobi Temari Swing 2", cat = "weapon", hitAt = 0.341, len = 0.683, reach = 11.0, width = 7.0, shape = "lane", weaponScale = true },
	["120259486116215"] = { name = "Hiasobi Temari Swing 3", cat = "weapon", hitAt = 0.341, len = 0.649, reach = 11.0, width = 7.0, shape = "lane", weaponScale = true },
	["94317075057628"] = { name = "Hiasobi Temari Swing 4", cat = "weapon", hitAt = 0.625, len = 0.966, reach = 11.0, width = 7.0, shape = "lane", weaponScale = true },
	["130259369625634"] = { name = "Hiasobi Temari Swing 5", cat = "weapon", hitAt = 0.525, len = 1.083, reach = 11.0, width = 7.0, shape = "lane", weaponScale = true },
	["96747725033769"] = { name = "Katana Swing 1", cat = "weapon", hitAt = 0.237, len = 0.816, reach = 10.5, width = 6.8, shape = "lane", weaponScale = true },
	["126497145789890"] = { name = "Katana Swing 2", cat = "weapon", hitAt = 0.233, len = 0.733, reach = 10.5, width = 6.8, shape = "lane", weaponScale = true },
	["82783009023595"] = { name = "Katana Swing 3", cat = "weapon", hitAt = 0.247, len = 0.816, reach = 10.5, width = 6.8, shape = "lane", weaponScale = true },
	["86345034464310"] = { name = "KokushiboFF Swing 1", cat = "weapon", hitAt = 0.424, len = 0.716, reach = 14.5, width = 8.5, shape = "lane", weaponScale = true },
	["94987219493777"] = { name = "KokushiboFF Swing 2", cat = "weapon", hitAt = 0.258, len = 0.55, reach = 14.5, width = 8.5, shape = "lane", weaponScale = true },
	["77119445485125"] = { name = "KokushiboFF Swing 3", cat = "weapon", hitAt = 0.341, len = 0.699, reach = 14.5, width = 8.5, shape = "lane", weaponScale = true },
	["130144241017237"] = { name = "Lightning Swing 1", cat = "weapon", hitAt = 0.316, len = 0.733, reach = 11.0, width = 7.0, shape = "lane", weaponScale = true },
	["133137627707113"] = { name = "Lightning Swing 2", cat = "weapon", hitAt = 0.275, len = 0.583, reach = 11.0, width = 7.0, shape = "lane", weaponScale = true },
	["78327356937686"] = { name = "Lightning Swing 3", cat = "weapon", hitAt = 0.266, len = 0.866, reach = 11.0, width = 7.0, shape = "lane", weaponScale = true },
	["85322541676882"] = { name = "Monster Swing 1", cat = "weapon", hitAt = 0.391, len = 0.833, reach = 13.0, width = 8.0, shape = "lane", weaponScale = true },
	["73645759634005"] = { name = "Monster Swing 2", cat = "weapon", hitAt = 0.391, len = 0.833, reach = 13.0, width = 8.0, shape = "lane", weaponScale = true },
	["80171917152178"] = { name = "Muzan BDA Swing 1", cat = "weapon", hitAt = 0.358, len = 0.616, reach = 12.5, width = 7.5, shape = "lane", weaponScale = true },
	["85878027087029"] = { name = "Muzan BDA Swing 2", cat = "weapon", hitAt = 0.375, len = 0.649, reach = 12.5, width = 7.5, shape = "lane", weaponScale = true },
	["85882075992564"] = { name = "Muzan BDA Swing 3", cat = "weapon", hitAt = 0.525, len = 1.299, reach = 12.5, width = 7.5, shape = "lane", weaponScale = true },
	["94965198201580"] = { name = "MuzanFF Swing 1", cat = "weapon", hitAt = 0.411, len = 0.833, reach = 14.0, width = 8.5, shape = "lane", weaponScale = true },
	["116085977835739"] = { name = "MuzanFF Swing 2", cat = "weapon", hitAt = 0.45, len = 0.666, reach = 14.0, width = 8.5, shape = "lane", weaponScale = true },
	["125459345265734"] = { name = "MuzanFF Swing 3", cat = "weapon", hitAt = 0.266, len = 0.666, reach = 14.0, width = 8.5, shape = "lane", weaponScale = true },
	["83483440924341"] = { name = "Naginata Swing 1", cat = "weapon", hitAt = 0.325, len = 0.666, reach = 12.5, width = 7.0, shape = "lane", weaponScale = true },
	["87449532757549"] = { name = "Naginata Swing 2", cat = "weapon", hitAt = 0.342, len = 0.666, reach = 12.5, width = 7.0, shape = "lane", weaponScale = true },
	["72560267200339"] = { name = "Naginata Swing 3", cat = "weapon", hitAt = 0.325, len = 0.666, reach = 12.5, width = 7.0, shape = "lane", weaponScale = true },
	["103392604743092"] = { name = "Obi Swing 1", cat = "weapon", hitAt = 0.275, len = 0.75, reach = 13.5, width = 7.5, shape = "lane", weaponScale = true },
	["132226941300083"] = { name = "Obi Swing 2", cat = "weapon", hitAt = 0.258, len = 0.75, reach = 13.5, width = 7.5, shape = "lane", weaponScale = true },
	["101906411866165"] = { name = "Obi Swing 3", cat = "weapon", hitAt = 0.266, len = 0.75, reach = 13.5, width = 7.5, shape = "lane", weaponScale = true },
	["90341621448829"] = { name = "RockSpike Swing 1", cat = "weapon", hitAt = 0.308, len = 0.833, reach = 12.0, width = 7.5, shape = "lane", weaponScale = true },
	["99724603421632"] = { name = "RockSpike Swing 2", cat = "weapon", hitAt = 0.308, len = 0.833, reach = 12.0, width = 7.5, shape = "lane", weaponScale = true },
	["98383348511613"] = { name = "RockSpike Swing 3", cat = "weapon", hitAt = 0.275, len = 0.75, reach = 12.0, width = 7.5, shape = "lane", weaponScale = true },
	["136415704944403"] = { name = "Sonic Swing 1", cat = "weapon", hitAt = 0.258, len = 0.833, reach = 11.0, width = 7.0, shape = "lane", weaponScale = true },
	["114120072757764"] = { name = "Sonic Swing 2", cat = "weapon", hitAt = 0.258, len = 0.833, reach = 11.0, width = 7.0, shape = "lane", weaponScale = true },
	["96987598064367"] = { name = "Sonic Swing 3", cat = "weapon", hitAt = 0.233, len = 0.833, reach = 11.0, width = 7.0, shape = "lane", weaponScale = true },
	["114088259546637"] = { name = "Speed Augmentation Swing 1", cat = "weapon", hitAt = 0.291, len = 0.616, reach = 11.0, width = 7.0, shape = "lane", weaponScale = true },
	["106533517596001"] = { name = "Speed Augmentation Swing 2", cat = "weapon", hitAt = 0.325, len = 0.649, reach = 11.0, width = 7.0, shape = "lane", weaponScale = true },
	["128265585313187"] = { name = "Speed Augmentation Swing 3", cat = "weapon", hitAt = 0.325, len = 0.649, reach = 11.0, width = 7.0, shape = "lane", weaponScale = true },
	["129454469366608"] = { name = "Speed Augmentation Swing 4", cat = "weapon", hitAt = 0.341, len = 0.649, reach = 11.0, width = 7.0, shape = "lane", weaponScale = true },
	["140421139545548"] = { name = "Spider BDA Form Swing 1", cat = "weapon", hitAt = 0.341, len = 0.666, reach = 12.5, width = 8.0, shape = "lane", weaponScale = true },
	["133729797375435"] = { name = "Spider BDA Form Swing 2", cat = "weapon", hitAt = 0.341, len = 0.666, reach = 12.5, width = 8.0, shape = "lane", weaponScale = true },
	["97158533614354"] = { name = "Spider BDA Form Swing 3", cat = "weapon", hitAt = 0.441, len = 0.75, reach = 12.5, width = 8.0, shape = "lane", weaponScale = true },
	["135919343879354"] = { name = "Spider BDA Swing 3", cat = "weapon", hitAt = 0.391, len = 0.666, reach = 11.5, width = 7.5, shape = "lane", weaponScale = true },
	["97906627974769"] = { name = "Spider Swing 1", cat = "weapon", hitAt = 0.275, len = 0.583, reach = 11.5, width = 7.5, shape = "lane", weaponScale = true },
	["123630253663381"] = { name = "Spider Swing 2", cat = "weapon", hitAt = 0.316, len = 0.5, reach = 11.5, width = 7.5, shape = "lane", weaponScale = true },
	["97338764506248"] = { name = "Spider Swing 3", cat = "weapon", hitAt = 0.275, len = 0.583, reach = 11.5, width = 7.5, shape = "lane", weaponScale = true },
	["108231766039469"] = { name = "SpiderForm Swing 1", cat = "weapon", hitAt = 0.275, len = 0.583, reach = 12.0, width = 7.5, shape = "lane", weaponScale = true },
	["89304135158663"] = { name = "SpiderForm Swing 2", cat = "weapon", hitAt = 0.299, len = 0.583, reach = 12.0, width = 7.5, shape = "lane", weaponScale = true },
	["136126736341263"] = { name = "SpiderForm Swing 3", cat = "weapon", hitAt = 0.333, len = 0.583, reach = 12.0, width = 7.5, shape = "lane", weaponScale = true },
	["138456227461905"] = { name = "Spike Swing 1", cat = "weapon", hitAt = 0.399, len = 0.833, reach = 12.5, width = 8.0, shape = "lane", weaponScale = true },
	["107784518416060"] = { name = "Spike Swing 2", cat = "weapon", hitAt = 0.399, len = 0.833, reach = 12.5, width = 8.0, shape = "lane", weaponScale = true },
	["133158254031903"] = { name = "Spike Swing 3", cat = "weapon", hitAt = 0.4, len = 0.833, reach = 12.5, width = 8.0, shape = "lane", weaponScale = true },
	["101090686670599"] = { name = "Staff Swing 1", cat = "weapon", hitAt = 0.325, len = 0.833, reach = 12.5, width = 7.0, shape = "lane", weaponScale = true },
	["80457823911514"] = { name = "Staff Swing 2", cat = "weapon", hitAt = 0.267, len = 0.833, reach = 12.5, width = 7.0, shape = "lane", weaponScale = true },
	["95017028127543"] = { name = "Staff Swing 3", cat = "weapon", hitAt = 0.258, len = 0.816, reach = 12.5, width = 7.0, shape = "lane", weaponScale = true },
	["122249028818150"] = { name = "Stinger Katana Swing 1", cat = "weapon", hitAt = 0.275, len = 0.666, reach = 10.5, width = 6.5, shape = "lane", weaponScale = true },
	["82107891348605"] = { name = "Stinger Katana Swing 2", cat = "weapon", hitAt = 0.275, len = 0.833, reach = 10.5, width = 6.5, shape = "lane", weaponScale = true },
	["138743272746288"] = { name = "String Swing 1", cat = "weapon", hitAt = 0.275, len = 0.716, reach = 13.0, width = 7.5, shape = "lane", weaponScale = true },
	["96544456803887"] = { name = "String Swing 2", cat = "weapon", hitAt = 0.275, len = 0.716, reach = 13.0, width = 7.5, shape = "lane", weaponScale = true },
	["108722662056522"] = { name = "String Swing 3", cat = "weapon", hitAt = 0.266, len = 0.683, reach = 13.0, width = 7.5, shape = "lane", weaponScale = true },
	["137406664074568"] = { name = "TanjiroFF Swing 1", cat = "weapon", hitAt = 0.691, len = 1.183, reach = 13.0, width = 8.0, shape = "lane", weaponScale = true },
	["114842685571450"] = { name = "TanjiroFF Swing 2", cat = "weapon", hitAt = 0.758, len = 1.333, reach = 13.0, width = 8.0, shape = "lane", weaponScale = true },
	["108626880147016"] = { name = "TanjiroFF Swing 3", cat = "weapon", hitAt = 0.708, len = 1.649, reach = 13.0, width = 8.0, shape = "lane", weaponScale = true },
	["105168905236797"] = { name = "Tanto and Shotgun Swing 1", cat = "weapon", hitAt = 0.275, len = 0.55, reach = 9.5, width = 6.5, shape = "lane", weaponScale = true },
	["99833867695710"] = { name = "Tanto and Shotgun Swing 2", cat = "weapon", hitAt = 0.25, len = 0.583, reach = 9.5, width = 6.5, shape = "lane", weaponScale = true },
	["115088385557886"] = { name = "Tanto and Shotgun Swing 3", cat = "weapon", hitAt = 0.292, len = 0.6, reach = 9.5, width = 6.5, shape = "lane", weaponScale = true },
	["121872951497335"] = { name = "Swamp Swing 1", cat = "weapon", hitAt = 0.275, len = 0.8, reach = 11.5, width = 7.5, shape = "lane", weaponScale = true },
	["138571528471265"] = { name = "Swamp Swing 2", cat = "weapon", hitAt = 0.242, len = 0.766, reach = 11.5, width = 7.5, shape = "lane", weaponScale = true },
	["82021176268032"] = { name = "Swamp Swing 3", cat = "weapon", hitAt = 0.292, len = 0.766, reach = 11.5, width = 7.5, shape = "lane", weaponScale = true },
	["77205070699470"] = { name = "Tanto Swing 1", cat = "weapon", hitAt = 0.292, len = 0.666, reach = 9.0, width = 6.0, shape = "lane", weaponScale = true },
	["128367306934142"] = { name = "Tanto Swing 2", cat = "weapon", hitAt = 0.308, len = 0.666, reach = 9.0, width = 6.0, shape = "lane", weaponScale = true },
	["131686287650090"] = { name = "Tanto Swing 3", cat = "weapon", hitAt = 0.342, len = 0.666, reach = 9.0, width = 6.0, shape = "lane", weaponScale = true },
	["80331022433919"] = { name = "Whip Blade Swing 1", cat = "weapon", hitAt = 0.342, len = 0.866, reach = 16.5, width = 9.0, shape = "lane", weaponScale = true },
	["115514970039743"] = { name = "Whip Blade Swing 2", cat = "weapon", hitAt = 0.367, len = 0.833, reach = 16.5, width = 9.0, shape = "lane", weaponScale = true },
	["110942134194602"] = { name = "WindFan Swing 1", cat = "weapon", hitAt = 0.275, len = 0.833, reach = 12.0, width = 8.0, shape = "lane", weaponScale = true },
	["131714791842980"] = { name = "WindFan Swing 2", cat = "weapon", hitAt = 0.275, len = 0.833, reach = 12.0, width = 8.0, shape = "lane", weaponScale = true },
	["73069323228951"] = { name = "WindFan Swing 3", cat = "weapon", hitAt = 0.299, len = 0.833, reach = 12.0, width = 8.0, shape = "lane", weaponScale = true },
	["108653091880837"] = { name = "YoriichiDoll Swing 1", cat = "weapon", hitAt = 0.291, len = 0.833, reach = 12.5, width = 7.5, shape = "lane", weaponScale = true },
	["133165252633922"] = { name = "YoriichiDoll Swing 2", cat = "weapon", hitAt = 0.291, len = 0.833, reach = 12.5, width = 7.5, shape = "lane", weaponScale = true },
	["130268732137655"] = { name = "YoriichiDoll Swing 3", cat = "weapon", hitAt = 0.291, len = 0.833, reach = 12.5, width = 7.5, shape = "lane", weaponScale = true },
	["94743470142079"] = { name = "Zohakuten Swing 1", cat = "weapon", hitAt = 0.316, len = 0.666, reach = 11.5, width = 7.5, shape = "lane", weaponScale = true },
	["116348744452098"] = { name = "Zohakuten Swing 2", cat = "weapon", hitAt = 0.316, len = 0.666, reach = 11.5, width = 7.5, shape = "lane", weaponScale = true },
	["103483862078181"] = { name = "Zohakuten Swing 3", cat = "weapon", hitAt = 0.275, len = 0.666, reach = 11.5, width = 7.5, shape = "lane", weaponScale = true },
}

-- Effects and projectiles sent to the client (LocalEffectModules/*.luau)
Catalogs.PACKETS = {
	-- Live server BasePart projectiles (tracked via RenderStepped velocity + 3D CPA)
	["Play-Ball-Projectile"]      = { kind = "part_proj", field = "Projectile", radius = 5.5, resp = "parry", cat = "projectiles", label = "Temari Play Ball" },
	["Sixfold-Temari-Projectile"] = { kind = "part_proj", field = "Projectile", radius = 6.0, resp = "parry", cat = "projectiles", label = "Sixfold Temari" },
	["Log-Throw-Projectile"]      = { kind = "part_proj", field = "Projectile", radius = 6.5, resp = "parry", cat = "projectiles", label = "Breathless Log Throw" },
	["Claw-Slash-Upgrade1"]       = { kind = "part_proj", field = "Projectile", state = "Projectile", radius = 6.0, resp = "parry", cat = "projectiles", label = "Flying Claw Slash" },
	["Flame-Blast"]               = { kind = "part_proj", field = "CosmeticBullet", state = "Shoot", cancelState = "Cancel", radius = 7.0, resp = "parry", cat = "projectiles", label = "Demon Flame Blast" },
	["Kokushibo-Move"]            = { kind = "part_proj", field = "CosmeticBullet", state = "Shoot", radius = 8.0, resp = "parry", cat = "projectiles", label = "Kokushibo Moon Slash" },
	-- Tweened Origin->End projectiles with exact travel duration
	["ArrowBlast"]                = { kind = "tween_proj", stateField = "SkillType", fireState = "Blast", cancelState = "Cancel", idField = "ID", duration = 0.35, radius = 6.5, resp = "parry", cat = "projectiles", label = "Arrow Blast" },
	["ArrowM1Blast"]              = { kind = "tween_proj", intervalField = "Interval", steps = 10, idField = "ID", radius = 5.5, resp = "parry", cat = "projectiles", label = "Arrow M1 Blast" },
	["enmuBallThrow"]             = { kind = "tween_proj", startField = "startCF", endField = "targetPos", durField = "travel", defaultDur = 0.70, cancelField = "action", cancelVal = "detonate", idField = "id", radius = 7.5, resp = "parry", cat = "projectiles", label = "Enmu Ball Throw" },
	-- Ground and area hazards with their server delay
	["HeelCrush"]                 = { kind = "heel_rings", radius = 8.5, groundOnly = true, resp = "dodge", unparryable = false, cat = "vfx", label = "Heel Crush Rings" },
	["iceShards"]                 = { kind = "timed_aoe", posField = "startPos", hitAt = 0.52, radius = 12.0, resp = "parry", cat = "vfx", label = "Douma Ice Shards" },
	["iceBuddha"]                 = { kind = "timed_aoe", cfField = "spawnCF", hitAt = 0.96, radius = 26.0, resp = "parry", cat = "vfx", label = "Douma Ice Buddha" },
	["Flame-Call"]                = { kind = "timed_aoe", state = "Summon", cfField = "impactCFrame", durField = "impactDelay", hitAt = 1.80, radius = 20.0, resp = "dodge", guardbreak = true, cat = "vfx", label = "Flame Call Dragon" },
	["Nagi-Guardbreak"]           = { kind = "timed_aoe", cfField = "impactCFrame", hitAt = 0.16, radius = 20.0, resp = "dodge", unparryable = true, cat = "vfx", label = "Nagi Burst" },
	["Full-AOE-Spin"]             = { kind = "char_aoe", hitAt = 0.28, radius = 18.0, resp = "parry", cat = "vfx", label = "NPC Full AOE Spin" },
	["Slam-Forward-Backward"]     = { kind = "char_aoe", hitAt = 0.30, radius = 18.0, groundOnly = true, resp = "parry", cat = "vfx", label = "NPC Slam Fwd/Back" },
	["rockSwipe"]                 = { kind = "timed_aoe", cfField = "spawnCF", hitAt = 0.20, radius = 14.0, groundOnly = true, resp = "parry", cat = "vfx", label = "Rock Swipe" },
	["rockSwipe2"]                = { kind = "timed_aoe", cfField = "spawnCF", hitAt = 0.22, radius = 16.0, groundOnly = true, resp = "parry", cat = "vfx", label = "Rock Swipe Wave" },
	["Swamp-Spin"]                = { kind = "char_aoe", state = "Start", cancelState = "End", hitAt = 0.24, radius = 18.0, resp = "parry", cat = "vfx", label = "Swamp Spin" },
	["Swamp-Undertow"]            = { kind = "char_aoe", state = "Whirlpool", cancelState = "WhirlpoolEnd", hitAt = 0.30, radius = 18.0, resp = "dodge", cat = "vfx", label = "Swamp Undertow" },
	["Wind-ball"]                 = { kind = "wind_ball", radius = 13.0, resp = "parry", cat = "projectiles", label = "Wind Ball" },
	-- Enmu's monster form (EnmuBoss.luau)
	["EnmuBoss"]                  = { kind = "enmu_boss", cat = "boss", label = "Enmu Monster Boss" },
	-- Counter VFX signals (reinforce COUNTER_STANCES when VFX arrives)
	["Hatred-Counter"]            = { kind = "counter_fx", state = "Enable", duration = 2.0 },
	["Muzan-Counter"]             = { kind = "counter_fx", state = "StartUp", duration = 1.6 },
	["Mist-Counter"]              = { kind = "counter_fx", state = "StartUp", duration = 1.6 },
	["Dead-Calm-V2"]              = { kind = "counter_fx", duration = 4.0 },
	-- Real Server Outcome Oracles
	["Parry-Effect"]              = { kind = "oracle_parry" },
	["Parry Effect"]              = { kind = "oracle_parry" },
	["dodgeSmear"]                = { kind = "oracle_dodge" },
	["SuperFeint"]                = { kind = "feint_cancel" },
}

-- R6 bodies play the animation in the "ID" attribute instead of AnimationId (MovementController/Run does the same
-- swap). Of 416 attacks with such a version 407 have the same length; these differ, so they carry their own timing.
local R6_TIMING = {
	["73185032034375"]  = { hitAt = 0.550, len = 1.667 }, -- Axe and Flail: Dashing Strike
	["77315305386818"]  = { hitAt = 0.275, len = 0.850 }, -- Axe and Flail: Left Ascending Slash
	["84038699694538"]  = { hitAt = 0.275, len = 0.850 }, -- Axe and Flail: Right Ascending Slash
	["96994499778218"]  = { hitAt = 0.358, len = 1.167 }, -- Axe and Flail: Blade Screen
	["73855358335028"]  = { hitAt = 0.792, len = 1.333 }, -- Axe and Flail: Charged Strike
	["140231244307304"] = { hitAt = 0.225, len = 1.000 }, -- Axe and Flail: Cleave
	["109273997400301"] = { hitAt = 0.675, len = 1.667 }, -- Axe and Flail: Leap Cut
	["108128627360541"] = { hitAt = 0.400, len = 1.000 }, -- Axe and Flail: Horizontal Cut
}

-- Gives every R6 version the entry of its main animation. Listed ids are never overwritten, an attack beats a
-- non-threat, and when two attacks share an id the earlier hit wins: a guard can be held longer, not sent back.
function Catalogs.linkR6(root)
	local attacks, others = {}, {}
	for _, anim in ipairs(root:GetDescendants()) do
		local alt = anim:IsA("Animation") and anim:GetAttribute("ID")
		local altId = type(alt) == "string" and alt:match("%d+")
		local mainId = altId and anim.AnimationId:match("%d+")
		local listed = altId and (Catalogs.ATTACKS[altId] or Catalogs.NON_THREATS[altId] or Catalogs.COUNTER_STANCES[altId])
		if mainId and mainId ~= altId and not listed then
			local spec = Catalogs.ATTACKS[mainId]
			if spec then
				if not attacks[altId] or spec.hitAt < attacks[altId].hitAt then attacks[altId] = spec end
			elseif Catalogs.COUNTER_STANCES[mainId] then
				others[altId] = "COUNTER_STANCES"
			elseif Catalogs.NON_THREATS[mainId] and not others[altId] then
				others[altId] = "NON_THREATS"
			end
		end
	end

	local linked = 0
	for altId, spec in pairs(attacks) do
		local own = R6_TIMING[altId]
		if own then
			spec = table.clone(spec)
			spec.hitAt, spec.len, spec.multiHits = own.hitAt, own.len, nil
		end
		Catalogs.ATTACKS[altId] = spec
		linked += 1
	end
	for altId, list in pairs(others) do
		if not attacks[altId] then
			Catalogs[list][altId] = (list == "NON_THREATS") or { name = "R6 counter", len = 1.5 }
		end
	end
	Catalogs.R6Linked = linked
	return linked
end
Catalogs.linkR6(ClientCtx.Services.ReplicatedStorage)

ClientCtx.Catalogs = Catalogs
end

do -- 04_hitbox_trajectory.lua
-- ============================================================================
-- FLUFFY (DEMON HUNTER) — 04 PURE 3D HITBOX, TRAJECTORY & 3D VISUALIZER
-- Pure geometry (lane box, circle, cone, ray, lock-on,
-- Point-Blank XZ cross-up guard, 3D swept CPA projectile intercept, track time).
-- ============================================================================
local ClientCtx = rawget(_G, "__ClientCtxNS")
assert(type(ClientCtx) == "table", "[DH_AP] 01_config.lua must load before 04_hitbox_trajectory.lua")

local Geometry = {}

local COS_MAX_LANE_ANGLE = math.cos(math.rad(105)) -- reject attackers facing >105 deg away

-- Computes remaining real-time seconds until `targetTime` on an AnimationTrack
-- Handles scaled, reversed and near-zero playback speed.
-- `release` = { windup, at, speed }: the swing plays at `windup` speed and jumps to `speed` at track position `at`.
-- The first frame still reports full speed (the slow-down replicates a moment later), hence the min().
function Geometry.computeTrackRemainingSec(timePos, targetTime, speed, release)
	local spd = tonumber(speed) or 1.0
	if spd < 0.05 then
		return nil -- paused or reversed
	end
	local tp = tonumber(timePos) or 0
	local dtAnim = targetTime - tp
	if dtAnim < -0.08 then
		return nil -- already past this hit point
	end
	if release and targetTime > release.at then
		local windup = math.max(release.at - tp, 0) / math.min(spd, release.windup)
		return windup + (targetTime - math.max(tp, release.at)) / math.max(spd, release.speed)
	end
	return dtAnim / spd
end

-- Measured on PV1066: NPC punches landed on us while we were 10.0 studs straight below them.
local DEFAULT_Y_TOL = 11

-- Pure 3D spatial hitbox evaluation
-- originCF: attacker HRP CFrame (predicted or current)
-- myPos:    defender HRP Position (predicted or current)
-- spec:     { reach, width, shape, yTol, coneHalfDeg, groundOnly }
-- pad:      extra studs from user config
-- reachMult: weapon scale multiplier (from Info/Weapons.luau)
-- lunge:    studs the attacker still travels forward before the hit
-- Returns: inHitbox (bool), dist3D (number), reason (string)
function Geometry.evalHitbox(spec, originCF, myPos, pad, reachMult, lunge)
	local p = tonumber(pad) or 0
	local mult = tonumber(reachMult) or 1.0
	local effReach = (spec.reach or 11.5) * mult + (lunge or 0)
	local effWidth = (spec.width or 7.5) * (0.5 + 0.5 * mult)
	local yTol = spec.yTol or DEFAULT_Y_TOL
	local shape = spec.shape or "lane"

	local originPos = originCF.Position
	local diff = myPos - originPos
	local horiz = Vector3.new(diff.X, 0, diff.Z)
	local horizDist = horiz.Magnitude
	local dy = diff.Y
	local dist3D = diff.Magnitude

	-- Ground-only shockwave jump evasion check (Heel Crush, Smash, Dragon Stomp, SpikeSlam, etc.)
	if spec.groundOnly and dy > 4.2 then
		return false, dist3D, "jumped_over_ground_aoe"
	end

	-- Vertical tolerance guard
	if math.abs(dy) > yTol then
		return false, dist3D, "vertical_out"
	end

	-- Point-Blank XZ Cross-Up Guard ("Stay Below" / "Hover Above" / body overlap):
	-- Two bodies in contact are 2.4 to 3.0 studs apart; in reach whatever the facing
	local pbRadius = 3.2 + 0.25 * p
	if horizDist <= pbRadius and math.abs(dy) <= yTol then
		return true, dist3D, "point_blank_xz"
	end

	if shape == "circle" then
		if horizDist <= (effReach + p) then
			return true, dist3D, "circle_in"
		end
		return false, dist3D, "circle_out"
	elseif shape == "lockon" then
		if dist3D <= (effReach + p) then
			return true, dist3D, "lockon_in"
		end
		return false, dist3D, "lockon_out"
	end

	-- Directional shapes (lane / cone / ray) compute attacker horizontal forward vector
	local look = originCF.LookVector
	local fwd = Vector3.new(look.X, 0, look.Z)
	if fwd.Magnitude < 0.001 then
		fwd = Vector3.new(0, 0, -1)
	else
		fwd = fwd.Unit
	end
	local right = Vector3.new(-fwd.Z, 0, fwd.X) -- Y-up right-hand horizontal perpendicular

	local forwardDist = horiz:Dot(fwd)
	local lateralDist = math.abs(horiz:Dot(right))

	if shape == "cone" then
		if horizDist > (effReach + p) then
			return false, dist3D, "cone_range_out"
		end
		local dirToMe = horiz.Unit
		local cosHalf = math.cos(math.rad(spec.coneHalfDeg or 50))
		if dirToMe:Dot(fwd) >= cosHalf then
			return true, dist3D, "cone_in"
		end
		return false, dist3D, "cone_angle_out"
	elseif shape == "ray" then
		if forwardDist < -1.5 or forwardDist > (effReach + p) then
			return false, dist3D, "ray_range_out"
		end
		local halfW = effWidth * 0.5 + p * 0.45
		if lateralDist <= halfW then
			return true, dist3D, "ray_in"
		end
		return false, dist3D, "ray_lateral_out"
	else
		-- Default "lane" (3D OBB in front of attacker + facing >105 deg rejection!)
		local dirToMe = horiz.Unit
		if dirToMe:Dot(fwd) < COS_MAX_LANE_ANGLE then
			return false, dist3D, "lane_facing_away"
		end
		local minBack = -2.0
		local maxFwd = effReach + p
		local halfW = effWidth * 0.5 + p * 0.5
		if forwardDist >= minBack and forwardDist <= maxFwd and lateralDist <= halfW then
			return true, dist3D, "lane_in"
		end
		return false, dist3D, "lane_oob"
	end
end

-- Seconds until the attacker is closest to us, at most `dt`. A dash slows down at its target; carried on at full
-- speed it ended up behind us, and at 340 ms ping the parry then waited until the attacker had arrived.
function Geometry.closestApproach(originPos, originVel, myPos, myVel, dt)
	local gap = Vector3.new(originPos.X - myPos.X, 0, originPos.Z - myPos.Z)
	local closing = Vector3.new(originVel.X - myVel.X, 0, originVel.Z - myVel.Z)
	local speedSq = closing:Dot(closing)
	if speedSq < 1 then return dt end
	return math.clamp(-gap:Dot(closing) / speedSq, 0, dt)
end

-- Predict attacker & defender positions forward by `dt` seconds (clamped for stability)
function Geometry.predictPositions(originCF, originVel, myPos, myVel, dt)
	local cdt = math.clamp(tonumber(dt) or 0, 0, 0.35)
	local predOriginPos = originCF.Position + Vector3.new(originVel.X, 0, originVel.Z) * cdt
	local predOriginCF  = CFrame.fromMatrix(predOriginPos, originCF.XVector, originCF.YVector, originCF.ZVector)
	local predMyPos     = myPos + Vector3.new(myVel.X, math.clamp(myVel.Y, -35, 35) * 0.4, myVel.Z) * cdt
	return predOriginCF, predMyPos
end

-- Where the server judges the hit from: we are still `rtt` plus the interpolation buffer behind our own screen,
-- while the attacker keeps chasing until impact. Measured: a punch landed at 20.6 studs on screen while running away.
local INTERP_BUFFER = 0.1
function Geometry.serverPositions(originCF, originVel, myPos, myVel, dt, rtt)
	local lag = math.clamp(rtt, 0, 0.3) + INTERP_BUFFER
	local chase = Vector3.new(originVel.X, 0, originVel.Z) * math.clamp(dt, 0, 0.35)
	return originCF + chase, myPos - Vector3.new(myVel.X, 0, myVel.Z) * lag
end

-- When and how close a projectile passes, for straight and accelerating paths
-- p0: projectile start/current position
-- v0: projectile velocity (studs/s)
-- a0: projectile acceleration (e.g. Vector3.new(0, -gravity, 0) or Vector3.zero)
-- myPos, myVel: defender position & velocity
-- radius: combined hit radius (projectile radius + character radius ~2.0)
-- maxT: lookahead window in seconds
-- Returns: willHit (bool), tEnter (number or nil), closestDist (number)
function Geometry.computeProjectileIntercept(p0, v0, a0, myPos, myVel, radius, maxT)
	local horizon = math.clamp(tonumber(maxT) or 2.0, 0.05, 5.0)
	local r = (tonumber(radius) or 5.0) + 1.8
	local rSq = r * r
	local rPos = p0 - myPos
	local rVel = v0 - myVel
	local acc = a0 or Vector3.zero

	-- Already inside
	local curDistSq = rPos.X * rPos.X + rPos.Y * rPos.Y + rPos.Z * rPos.Z
	if curDistSq <= rSq then
		return true, 0, math.sqrt(curDistSq)
	end

	-- Fast analytical quadratic solution when acceleration is zero
	if acc.Magnitude < 0.01 then
		local a = rVel:Dot(rVel)
		if a < 1e-4 then
			return false, nil, math.sqrt(curDistSq)
		end
		local b = 2 * rPos:Dot(rVel)
		local c = curDistSq - rSq
		local disc = b * b - 4 * a * c
		if disc < 0 then
			local tCpa = math.clamp(-b / (2 * a), 0, horizon)
			local d = (rPos + rVel * tCpa).Magnitude
			return false, nil, d
		end
		local sqrtD = math.sqrt(disc)
		local t1 = (-b - sqrtD) / (2 * a)
		local t2 = (-b + sqrtD) / (2 * a)
		if t2 < 0 or t1 > horizon then
			local tCpa = math.clamp(-b / (2 * a), 0, horizon)
			return false, nil, (rPos + rVel * tCpa).Magnitude
		end
		local tEnter = math.max(0, t1)
		return true, tEnter, r
	end

	-- Accelerating / parabolic trajectory: coarse 24-step scan + binary refinement
	local steps = 24
	local dtStep = horizon / steps
	local prevT = 0
	local bestDist = math.sqrt(curDistSq)
	for i = 1, steps do
		local t = i * dtStep
		local dp = rPos + rVel * t + acc * (0.5 * t * t)
		local d = dp.Magnitude
		if d < bestDist then bestDist = d end
		if d <= r then
			-- Binary search exact entry time in [prevT, t]
			local lo, hi = prevT, t
			for _ = 1, 8 do
				local mid = 0.5 * (lo + hi)
				local md = (rPos + rVel * mid + acc * (0.5 * mid * mid)).Magnitude
				if md <= r then hi = mid else lo = mid end
			end
			return true, hi, d
		end
		prevT = t
	end
	return false, nil, bestDist
end

-- ============================================================================
-- OPTIONAL LIGHTWEIGHT 3D HITBOX VISUALIZER (Workspace.CurrentCamera, zero Workspace pollution)
-- ============================================================================
local visFolder = nil
local visActive = {}

local function getVisFolder()
	if visFolder and visFolder.Parent then return visFolder end
	local cam = ClientCtx.Services.Workspace.CurrentCamera
	if not cam then return nil end
	local f = Instance.new("Folder")
	f.Name = "DH_AP_Hitbox3D"
	f.Parent = cam
	visFolder = f
	return f
end

function Geometry.drawDebugHitbox(spec, originCF, pad, reachMult, color, ttl)
	if not ClientCtx.Cfg.showHitbox3D then return end
	local folder = getVisFolder()
	if not folder then return end
	local p = tonumber(pad) or 0
	local mult = tonumber(reachMult) or 1.0
	local effReach = (spec.reach or 11.5) * mult + p
	local effWidth = (spec.width or 7.5) * (0.5 + 0.5 * mult) + p
	local yTol = (spec.yTol or DEFAULT_Y_TOL) * 1.2

	local part = Instance.new("Part")
	part.Name = "HB"
	part.Anchored = true
	part.CanCollide = false
	part.CanQuery = false
	part.CanTouch = false
	part.CastShadow = false
	part.Material = Enum.Material.ForceField
	part.Transparency = 0.72
	part.Color = color or Color3.fromRGB(255, 80, 80)

	if spec.shape == "circle" or spec.shape == "lockon" then
		part.Shape = Enum.PartType.Cylinder
		part.Size = Vector3.new(yTol, effReach * 2, effReach * 2)
		part.CFrame = CFrame.new(originCF.Position) * CFrame.Angles(0, 0, math.rad(90))
	else
		part.Shape = Enum.PartType.Block
		part.Size = Vector3.new(effWidth, yTol, effReach)
		local look = originCF.LookVector
		local flat = Vector3.new(look.X, 0, look.Z)
		flat = flat.Magnitude > 0.01 and flat.Unit or Vector3.new(0, 0, -1)
		local baseCF = CFrame.lookAt(originCF.Position, originCF.Position + flat)
		part.CFrame = baseCF * CFrame.new(0, 0, -effReach * 0.5)
	end
	part.Parent = folder
	visActive[#visActive + 1] = { part = part, expire = os.clock() + (ttl or 0.35) }
end

function Geometry.pruneDebugHitboxes()
	local now = os.clock()
	for i = #visActive, 1, -1 do
		local entry = visActive[i]
		if now >= entry.expire or not ClientCtx.Cfg.showHitbox3D then
			if entry.part and entry.part.Parent then
				pcall(function() entry.part:Destroy() end)
			end
			table.remove(visActive, i)
		end
	end
end

ClientCtx.regCleanup(function()
	for _, entry in ipairs(visActive) do
		if entry.part and entry.part.Parent then pcall(function() entry.part:Destroy() end) end
	end
	table.clear(visActive)
	if visFolder and visFolder.Parent then pcall(function() visFolder:Destroy() end) end
	visFolder = nil
end)

ClientCtx.Geometry = Geometry
end

do -- 04b_nav.lua
-- ============================================================================
-- FLUFFY (DEMON HUNTER) - 04b NAVIGATION
-- PathfindingService walker with stuck recovery, plus the speed governor every
-- CFrame-driven mover (glide, fly, speed, mission transit) must go through.
--
-- Evidence (Forest dump 20261222T102216Z, live PlaceVersion 1066):
--   * Character/LaunchGuard only looks at AssemblyLinearVelocity (>600 st/s) and
--     rolls the CFrame back, so velocity-zero CFrame stepping never trips it.
--   * Server scripts are not in the dump. A server-side anti-cheat command
--     ("anti-cheat": review / watch / show / dismiss server observations) and
--     the ServerBoundingBoxShower / ServerLagShower scripts exist, so its
--     rules are unknown. What it tolerates was measured (Physics.legalSpeed).
--     The governor keeps the total speed under that and backs off when pulled.
-- ============================================================================
local ClientCtx = rawget(_G, "__ClientCtxNS")
assert(type(ClientCtx) == "table", "[DH_AP] 01_config.lua must load before 04b_nav.lua")

local PathfindingService = game:GetService("PathfindingService")
local RunService  = ClientCtx.Services.RunService
local Workspace   = ClientCtx.Services.Workspace
local LocalPlayer = ClientCtx.Services.LocalPlayer
local Cfg         = ClientCtx.Cfg
local Physics     = ClientCtx.Physics

local Nav = {
	Corrections    = 0,
	LastCorrection = 0,
	Status         = "idle",
}
ClientCtx.Nav = Nav

-- Same list LaunchGuard treats as "legitimately moved by the game".
local FORCED_MOTION = { "UsingSkill", "PauseCharacter", "Hit", "Stun", "Ragdoll", "Grabbed", "KnockbackImmunity" }

local AGENT = {
	AgentRadius     = 2.2,
	AgentHeight     = 5.5,
	AgentCanJump    = true,
	AgentCanClimb   = false,
	WaypointSpacing = 7,
	Costs           = { Water = 12 },
}
-- Dense trees leave gaps the normal agent does not fit through. Only used when it finds no route.
local SLIM_AGENT = table.clone(AGENT)
SLIM_AGENT.AgentRadius = 1
SLIM_AGENT.AgentHeight = 5

local MIN_CAP         = 14
local BURST_COUNT     = 3
local BURST_WINDOW    = 8
local BURST_PAUSE     = 2.5
local SINGLE_PAUSE    = 0.35
local SNAP_TOLERANCE  = 6
local RECOVER_EVERY   = 1.0
local MAX_FRAME       = 0.05 -- a longer frame is not caught up, or one hitch becomes one big jump
local STEP_MEMORY     = 0.15

local gov = {
	scale       = 1,
	pausedUntil = 0,
	recent      = {},
	lastCmd     = nil,
	stepPos     = nil, -- where the last step left us
	stepAt      = 0,
	cleanSince  = 0,
	recoveredAt = 0,
}

-- ----------------------------------------------------------------------------
-- Speed governor
-- ----------------------------------------------------------------------------
local function ceiling()
	return math.clamp(tonumber(Cfg.speedCap) or Physics.legalSpeed, MIN_CAP, Physics.legalSpeed)
end

-- Highest st/s a CFrame mover may use right now. `requested` is the feature's own
-- slider value; the governor clamps it to the global cap and the back-off scale.
function Nav.speedCap(requested)
	local want = tonumber(requested) or ceiling()
	return math.max(MIN_CAP, math.min(want, ceiling()) * gov.scale)
end

-- Studs a mover may add this frame. Walking, a dash or knockback already moved us since the last step and the server
-- only sees the sum, so that part is taken off.
function Nav.stepBudget(hrp, dt, requested)
	local now, pos = os.clock(), hrp.Position
	local moved = gov.stepPos and now - gov.stepAt < STEP_MEMORY and (pos - gov.stepPos).Magnitude or 0
	gov.stepPos, gov.stepAt = pos, now
	return math.max(0, Nav.speedCap(requested) * math.min(dt, MAX_FRAME) - moved)
end

function Nav.isPaused()
	return os.clock() < gov.pausedUntil
end

local function isForcedMotion(char, hrp)
	if hrp.Anchored or hrp:FindFirstChild("__GrabAnchor") then return true end
	for _, name in ipairs(FORCED_MOTION) do
		if char:FindFirstChild(name) then return true end
	end
	return false
end

local function registerCorrection(dist)
	local now = os.clock()
	Nav.Corrections += 1
	Nav.LastCorrection = now
	Nav.LastCorrectionDist = dist

	local recent = gov.recent
	recent[#recent + 1] = now
	while recent[1] and now - recent[1] > BURST_WINDOW do
		table.remove(recent, 1)
	end

	gov.scale = math.max(MIN_CAP / ceiling(), gov.scale * 0.8)
	gov.cleanSince = now
	gov.recoveredAt = now

	if #recent >= BURST_COUNT then
		gov.pausedUntil = now + BURST_PAUSE
		Nav.Status = "cooldown"
	else
		gov.pausedUntil = math.max(gov.pausedUntil, now + SINGLE_PAUSE)
	end
end

-- Call right after writing hrp.CFrame so the next frame can tell whether the
-- server accepted the position.
function Nav.noteCommand(hrp)
	gov.lastCmd = { pos = hrp.Position, at = os.clock() }
	gov.stepPos, gov.stepAt = gov.lastCmd.pos, gov.lastCmd.at
end

-- A snap-back is the only client-visible sign of a server rejection: the root
-- ends up far from where we put it, and no game state explains the move.
local function audit(char, hrp)
	local now = os.clock()
	local cmd = gov.lastCmd
	gov.lastCmd = nil
	if cmd and now - cmd.at <= 0.25 and not isForcedMotion(char, hrp) then
		local moved = (hrp.Position - cmd.pos).Magnitude
		if moved > SNAP_TOLERANCE + Nav.speedCap() * (now - cmd.at) then
			registerCorrection(moved)
		end
	end
	if gov.scale < 1 and now - gov.cleanSince > BURST_WINDOW and now - gov.recoveredAt >= RECOVER_EVERY then
		gov.recoveredAt = now
		gov.scale = math.min(1, gov.scale + 0.05)
	end
end

-- ----------------------------------------------------------------------------
-- Raycast helpers
-- ----------------------------------------------------------------------------
local function rayParams()
	local rp = RaycastParams.new()
	rp.FilterType = Enum.RaycastFilterType.Exclude
	rp.RespectCanCollide = true
	local ignore = {}
	for _, name in ipairs({ "Live", "Thrown", "Heads" }) do
		local folder = Workspace:FindFirstChild(name)
		if folder then ignore[#ignore + 1] = folder end
	end
	if LocalPlayer.Character then ignore[#ignore + 1] = LocalPlayer.Character end
	rp.FilterDescendantsInstances = ignore
	return rp
end

-- Ground at a point far from us. Looking down from high up finds treetops and roofs, so start just above our own
-- height and go higher only where that is inside a hill (a ray from inside terrain hits nothing).
local GROUND_LOOK_HEIGHTS = { 15, 45, 90, 200 }
local function groundNear(point, params)
	for _, height in ipairs(GROUND_LOOK_HEIGHTS) do
		local hit = Workspace:Raycast(point + Vector3.new(0, height, 0), Vector3.new(0, -height - 300, 0), params)
		if hit then return hit.Position end
	end
	return nil
end

local function flatDist(a, b)
	local dx, dz = a.X - b.X, a.Z - b.Z
	return math.sqrt(dx * dx + dz * dz)
end

-- ----------------------------------------------------------------------------
-- Steering and sprint
-- Humanoid:Move after the control script gives a real MoveDirection, so the game's own sprint (animation, server
-- Running state, WalkSpeed) works exactly as if the run key were held. MoveTo leaves MoveDirection at zero.
-- ----------------------------------------------------------------------------
local STEER_STEP = "DH_NavSteer"
local STEER_HOLD = 0.25 -- seconds a direction stays valid without being refreshed

local steer = { dir = Vector3.zero, at = 0, sprintKey = nil }

local gameControls = nil
task.spawn(function()
	local ok, controls = pcall(function()
		return require(ClientCtx.Services.ReplicatedStorage.Assets.Misc.PlayerScriptsAutoLoad.PlayerControls)
	end)
	if ok and type(controls) == "table" then gameControls = controls end
end)

local function holdSprint()
	if not gameControls then return end
	if not steer.sprintKey then
		local setting = _G.Settings and _G.Settings["Toggle Sprint"]
		local key = (setting and setting.Value) and "sprintToggled" or "sprintHeld"
		if gameControls[key] then return end -- the player is sprinting already, leave it to them
		steer.sprintKey = key
	end
	gameControls[steer.sprintKey] = true
end

local function releaseSprint()
	if steer.sprintKey and gameControls then gameControls[steer.sprintKey] = false end
	steer.sprintKey = nil
end

local function steerToward(from, to)
	local flat = Vector3.new(to.X - from.X, 0, to.Z - from.Z)
	if flat.Magnitude > 0.05 then steer.dir = flat.Unit end
	steer.at = os.clock()
end

local function stepSteering()
	if os.clock() - steer.at > STEER_HOLD then
		releaseSprint()
		return
	end
	local char = LocalPlayer.Character
	local hum = char and char:FindFirstChildOfClass("Humanoid")
	if not hum then return end
	hum:Move(steer.dir, false)
	holdSprint()
end

-- Adds what the travel speed asks for on top of the running speed, along the walked path.
local function boostAlong(char, hum, hrp, target, dt, requested)
	if Nav.isPaused() or isForcedMotion(char, hrp) or char:FindFirstChild("Blocking") then return end
	local pos = hrp.Position
	local flat = Vector3.new(target.X - pos.X, 0, target.Z - pos.Z)
	local budget = Nav.stepBudget(hrp, dt, requested)
	if budget <= 0 or flat.Magnitude < 0.05 then return end

	local dir, params = flat.Unit, rayParams()
	local step = math.min(budget, flat.Magnitude)
	local wall = Workspace:Raycast(pos, dir * (step + 2), params)
	if wall and wall.Normal.Y < 0.5 then step = math.min(step, math.max(0, wall.Distance - 2)) end

	local nextPos = pos + dir * step
	local floor = Workspace:Raycast(nextPos, Vector3.new(0, -6, 0), params)
	local standY = floor and floor.Position.Y + hum.HipHeight + hrp.Size.Y * 0.5
	if standY and standY > nextPos.Y then nextPos = Vector3.new(nextPos.X, standY, nextPos.Z) end
	hrp.CFrame = hrp.CFrame + (nextPos - pos)
	Nav.noteCommand(hrp)
end

-- ----------------------------------------------------------------------------
-- Overground glide (fallback when no walkable path exists)
-- Walks the CFrame toward `dest` at the governed speed, hugging the floor and
-- stopping at walls. Returns arrived, remaining flat distance, and true when the
-- destination is straight above or below (the glide cannot climb to it).
-- ----------------------------------------------------------------------------
local ARRIVE_HEIGHT = 9
-- Stretches tried, longest first, when no path reaches the destination itself.
local SEGMENT_MIN     = 60
local SEGMENT_LENGTHS = { 160, 90, 45 }
local SEGMENT_TURNS   = { 0, 35, -35, 70, -70 } -- degrees off the straight line

function Nav.glideStep(hum, hrp, dest, dt, requested)
	local pos = hrp.Position
	local remaining = flatDist(pos, dest)
	if remaining <= 2.5 then
		local level = math.abs(pos.Y - dest.Y) < ARRIVE_HEIGHT
		return level, remaining, not level
	end
	if Nav.isPaused() then return false, remaining end

	local step = math.min(Nav.stepBudget(hrp, dt, requested), remaining)
	local dir = Vector3.new(dest.X - pos.X, 0, dest.Z - pos.Z).Unit
	local params = rayParams()

	local wall = Workspace:Raycast(pos, dir * (step + 1.5), params)
	if wall then step = math.max(0, wall.Distance - 1.5) end

	local nextXZ = pos + dir * step
	local floor = Workspace:Raycast(nextXZ + Vector3.new(0, 6, 0), Vector3.new(0, -60, 0), params)
	local standY = hum.HipHeight + hrp.Size.Y * 0.5
	local nextY = floor and (floor.Position.Y + standY) or pos.Y
	nextY = math.clamp(nextY, pos.Y - step, pos.Y + step)

	local nextPos = Vector3.new(nextXZ.X, nextY, nextXZ.Z)
	hrp.AssemblyLinearVelocity = Vector3.zero
	hrp.AssemblyAngularVelocity = Vector3.zero
	hrp.CFrame = CFrame.lookAt(nextPos, nextPos + dir)
	Nav.noteCommand(hrp)
	steerToward(pos, dest)
	return false, remaining - step
end

-- ----------------------------------------------------------------------------
-- Pathfinding walker
-- ----------------------------------------------------------------------------
local Walker = {}
Walker.__index = Walker

function Nav.newWalker(dest, opts)
	opts = opts or {}
	return setmetatable({
		dest         = dest,
		arriveRadius = opts.arriveRadius or 4,
		maxReplans   = opts.maxReplans or 4,
		state        = "idle", -- idle | planning | walking | arrived | failed
		token        = 0,
		index        = 1,
		replans      = 0,
		stuck        = 0,
		retryAt      = 0,
		failedAt     = 0,
		reason       = nil,
		waypoints    = nil,
		needReplan   = false,
		progressPos  = nil,
		progressAt   = 0,
		jumpedIndex  = nil,
		blockedConn  = nil,
	}, Walker)
end

function Walker:_dropBlocked()
	if self.blockedConn then
		self.blockedConn:Disconnect()
		self.blockedConn = nil
	end
end

function Walker:_fail(reason)
	self.state = "failed"
	self.reason = reason
	self.failedAt = os.clock()
	self:_dropBlocked()
end

function Walker:cancel()
	self.token += 1
	self:_dropBlocked()
	if self.state ~= "arrived" then self.state = "idle" end
end

function Walker:_plan(from)
	self.token += 1
	local token = self.token
	self.state = "planning"
	self.needReplan = false
	self:_dropBlocked()

	task.spawn(function()
		local function compute(goal, agent)
			local candidate = PathfindingService:CreatePath(agent)
			local computed = pcall(candidate.ComputeAsync, candidate, from, goal)
			return computed, candidate
		end
		local ok, path
		for _, agent in ipairs({ AGENT, SLIM_AGENT }) do
			ok, path = compute(self.dest, agent)
			if token ~= self.token or not ClientCtx.isAlive() then return end
			if ok and path.Status == Enum.PathStatus.Success then break end
		end

		-- Far points are often not streamed in yet, so the whole route has no path. Walk a closer stretch of it
		-- and plan again from there. Every stretch must end nearer the destination than any before it, so the
		-- walk cannot circle.
		self.partial = false
		local remaining = flatDist(from, self.dest)
		if (not ok or path.Status ~= Enum.PathStatus.Success) and remaining > SEGMENT_MIN then
			local params = rayParams()
			local heading = math.atan2(self.dest.Z - from.Z, self.dest.X - from.X)
			for _, length in ipairs(SEGMENT_LENGTHS) do
				for _, turn in ipairs(SEGMENT_TURNS) do
					if length >= remaining then break end
					local angle = heading + math.rad(turn)
					local point = from + Vector3.new(math.cos(angle) * length, 0, math.sin(angle) * length)
					local ground = groundNear(point, params)
					local goal = ground and ground + Vector3.new(0, 3, 0)
					if goal and flatDist(goal, self.dest) < (self.best or remaining) - 10 then
						local stretchOk, stretch = compute(goal, AGENT)
						if token ~= self.token or not ClientCtx.isAlive() then return end
						if stretchOk and stretch.Status == Enum.PathStatus.Success then
							ok, path, self.partial = true, stretch, true
							self.best = flatDist(goal, self.dest)
							break
						end
					end
				end
				if self.partial then break end
			end
		end

		if not ok or path.Status ~= Enum.PathStatus.Success then
			self.replans += 1
			if self.replans > self.maxReplans then
				self:_fail(ok and tostring(path.Status) or "compute error")
			else
				self.state = "idle"
				self.retryAt = os.clock() + 0.6
			end
			return
		end

		self.waypoints = path:GetWaypoints()
		self.index = 2 -- waypoint 1 is the start point
		self.progressPos = nil
		self.jumpedIndex = nil
		self.state = "walking"
		self.blockedConn = path.Blocked:Connect(function(blockedIndex)
			if token == self.token and blockedIndex >= self.index then
				self.needReplan = true
			end
		end)
	end)
end

function Walker:step(char, hum, hrp, dt, speed)
	local state = self.state
	if state == "arrived" or state == "failed" or state == "planning" then return state end

	local now = os.clock()
	local pos = hrp.Position

	if flatDist(pos, self.dest) <= self.arriveRadius and math.abs(pos.Y - self.dest.Y) < ARRIVE_HEIGHT then
		self:cancel()
		self.state = "arrived"
		return "arrived"
	end

	if state == "idle" or self.needReplan then
		if now >= self.retryAt then self:_plan(pos) end
		return self.state
	end

	-- walking
	local wps = self.waypoints
	local wp = wps[self.index]
	while wp and flatDist(pos, wp.Position) < 3.2 and math.abs(pos.Y - wp.Position.Y) < 6 do
		self.index += 1
		self.jumpedIndex = nil
		self.progressPos = nil
		wp = wps[self.index]
	end
	if not wp then
		if self.partial then self.replans = 0 end -- a finished stretch is progress, not a failed attempt
		self.needReplan = true
		return "walking"
	end

	if wp.Action == Enum.PathWaypointAction.Jump and self.jumpedIndex ~= self.index then
		self.jumpedIndex = self.index
		hum.Jump = true
	end
	steerToward(pos, wp.Position)
	boostAlong(char, hum, hrp, wp.Position, dt, speed)

	if not self.progressPos or (pos - self.progressPos).Magnitude > 1.2 then
		self.progressPos = pos
		self.progressAt = now
	elseif now - self.progressAt > 0.7 and not isForcedMotion(char, hrp) then
		self.progressAt = now
		self.stuck += 1
		if self.stuck % 2 == 1 then
			hum.Jump = true
		else
			self.replans += 1
			self.needReplan = true
			if self.replans > self.maxReplans then self:_fail("stuck") end
		end
	end
	return self.state
end

-- ----------------------------------------------------------------------------
-- Travel: one shared walker per destination; falls back to glideStep when the
-- planner cannot reach the point (island, closed gate, unstreamed terrain).
-- Returns arrived, status text.
-- ----------------------------------------------------------------------------
local FAILURE_MEMORY = 5

function Nav.travel(char, hum, hrp, dest, dt, opts)
	opts = opts or {}
	local walker = Nav._walker
	if not walker or (walker.dest - dest).Magnitude > (opts.retarget or 14) then
		if walker then walker:cancel() end
		walker = Nav.newWalker(dest, opts)
		Nav._walker = walker
	elseif walker.state == "failed" and os.clock() - walker.failedAt > FAILURE_MEMORY then
		walker = Nav.newWalker(dest, opts)
		Nav._walker = walker
	elseif walker.state == "arrived" and flatDist(hrp.Position, dest) > walker.arriveRadius + 2 then
		-- Knocked back, dashed away, or the target walked off after we arrived.
		walker = Nav.newWalker(dest, opts)
		Nav._walker = walker
	end

	if Nav.isPaused() then
		Nav.Status = "cooldown"
		return false, "cooldown"
	end

	if opts.hold and walker.state ~= "failed" then
		steer.at = 0
		walker.progressPos = nil -- standing on purpose is not being stuck
		Nav._walkingAt = os.clock()
		Nav.Status = "holding"
		return false, "holding"
	end

	local speed = opts.speed or Cfg.farmTravelSpeed
	if walker.state == "failed" then
		local arrived, _, noClimb = Nav.glideStep(hum, hrp, dest, dt, speed)
		Nav.Status = arrived and "arrived" or (noClimb and "no route" or "glide")
		return arrived, Nav.Status
	end

	local state = walker:step(char, hum, hrp, dt, speed)
	Nav.Status = state
	Nav._walkingAt = os.clock()
	return state == "arrived", state
end

-- True while the walker owns movement, planning included: with noclip still on, a character that waits for its
-- route falls through the map. Farm noclip is released meanwhile.
function Nav.isWalking()
	local walker = Nav._walker
	return walker ~= nil and walker.state ~= "failed" and walker.state ~= "arrived" and os.clock() - (Nav._walkingAt or 0) < 0.25
end

function Nav.stop()
	local walker = Nav._walker
	if walker then walker:cancel() end
	Nav._walker = nil
	steer.at = 0
	Nav.Status = "idle"
end

function Nav.describe()
	local walker = Nav._walker
	if not walker then return "idle" end
	if walker.state == "failed" then return "no path (" .. tostring(walker.reason) .. ")" end
	return walker.state
end

function Nav.start()
	if Nav.Running then return end
	Nav.Running = true
	ClientCtx.regConn(RunService.Heartbeat:Connect(function()
		if not ClientCtx.isAlive() then return end
		local char = LocalPlayer.Character
		local hrp = char and char:FindFirstChild("HumanoidRootPart")
		if hrp then audit(char, hrp) end
	end))
	-- One step after the game's control script (Input priority), which would otherwise zero the direction.
	RunService:BindToRenderStep(STEER_STEP, Enum.RenderPriority.Character.Value, stepSteering)
	ClientCtx.regCleanup(function()
		RunService:UnbindFromRenderStep(STEER_STEP)
		releaseSprint()
		Nav.stop()
	end)
end
end

do -- 04c_parry_calibration.lua
-- ============================================================================
-- FLUFFY (DEMON HUNTER) - 04c PARRY CALIBRATION
-- The catalog stores one hit time per animation, measured once. The server is
-- the judge, so any drift (weapon speed, patch, lag compensation) makes the
-- press land early or late. This module learns the drift per animation from
-- what the server actually did to us:
--
--   predict()  every frame the engine records when it expects a swing to land
--   resolve()  damage taken / a parry or block spark marks when it really did
--   offset()   median error per animation, added to the engine's remaining time
--
-- Residual = resolveTime - predictedHitTime. Both timestamps are seen on this
-- client after the same one-way download delay, so ping cancels out and what
-- is left is the catalog error. Samples are kept per PlaceVersion on disk.
--
-- It also learns how far an attack carries its attacker before it lands. A lunge
-- starts from a standstill, so current speed says nothing about it in time:
--
--   watchLunge()   follows every swing nearby, whoever it is aimed at
--   lungeAhead()   how much of the learned travel is still to come
-- ============================================================================
local ClientCtx = rawget(_G, "__ClientCtxNS")
assert(type(ClientCtx) == "table", "[DH_AP] 01_config.lua must load before 04c_parry_calibration.lua")

local HttpService = ClientCtx.Services.HttpService
local LocalPlayer = ClientCtx.Services.LocalPlayer

local Cal = {
	Observed = 0,
	Accepted = 0,
	Rejected = 0,
}
ClientCtx.ParryCal = Cal

local MATCH_WINDOW   = 0.35  -- how far a resolution may be from the prediction
local AMBIGUITY_GAP = 0.10  -- two swings closer than this cannot be told apart
local MAX_OFFSET    = 0.12
local MIN_SAMPLES   = 3
local PAIR_AGREE    = 0.05  -- two samples are enough when they agree this closely
local RING_SIZE     = 9
local LEDGER_TTL    = 1.5
local SAVE_EVERY    = 30
local LUNGE_WINDOW  = 0.45  -- travel is measured over this long before the hit
local LUNGE_MIN_VIEW = 0.12 -- a swing seen later than this before its hit is not measured
local LUNGE_MIN     = 2     -- studs; less is ordinary footwork
local LUNGE_MAX     = 35    -- studs; more is a teleport
local LUNGE_AGREE   = 3     -- studs two samples may differ by to count as a pair
local SAVE_DIR      = "Fluffy"
local SAVE_SUBDIR   = "Fluffy/demon-hunter"

local ledger  = {} -- ["uid:animId#hit"] = { animId, expectedAt, seenAt }
local samples = {} -- [animId] = { residual, ... } newest last
local offsets = {} -- [animId] = seconds
local travels = {} -- [animId] = { studs beyond what the starting speed explains, ... } newest last
local lunges  = {} -- [animId] = studs
local dirty, lastSaveAt = false, 0

local function fileName()
	return ("parry_cal_%d.json"):format(game.PlaceVersion)
end

local function canUseFiles()
	return type(writefile) == "function" and type(readfile) == "function"
		and type(isfile) == "function" and type(makefolder) == "function" and type(isfolder) == "function"
end

-- JSON files next to the calibration, also used by 04d_hit_learning
function Cal.writeFile(name, data)
	if not canUseFiles() then return end
	pcall(function()
		if not isfolder(SAVE_DIR) then makefolder(SAVE_DIR) end
		if not isfolder(SAVE_SUBDIR) then makefolder(SAVE_SUBDIR) end
		writefile(SAVE_SUBDIR .. "/" .. name, HttpService:JSONEncode(data))
	end)
end

function Cal.readFile(name)
	if not canUseFiles() then return nil end
	local ok, data = pcall(function()
		local path = SAVE_SUBDIR .. "/" .. name
		return isfile(path) and HttpService:JSONDecode(readfile(path)) or nil
	end)
	return ok and type(data) == "table" and data or nil
end

local function median(list)
	local copy = table.clone(list)
	table.sort(copy)
	local n = #copy
	if n % 2 == 1 then return copy[(n + 1) // 2] end
	return (copy[n // 2] + copy[n // 2 + 1]) * 0.5
end

local function rebuildOffset(animId)
	local ring = samples[animId]
	local agreeingPair = ring and #ring == 2 and math.abs(ring[1] - ring[2]) <= PAIR_AGREE
	if not ring or (#ring < MIN_SAMPLES and not agreeingPair) then
		offsets[animId] = nil
		return
	end
	offsets[animId] = math.clamp(median(ring), -MAX_OFFSET, MAX_OFFSET)
end

local function rebuildLunge(animId)
	local ring = travels[animId]
	local agreeingPair = ring and #ring == 2 and math.abs(ring[1] - ring[2]) <= LUNGE_AGREE
	local studs = ring and (#ring >= MIN_SAMPLES or agreeingPair) and median(ring) or 0
	lunges[animId] = studs >= LUNGE_MIN and studs or nil
end

-- Residuals only mean something against the catalog time they were measured with,
-- so the file key carries it and a corrected catalog entry drops its old samples.
local function fileKey(animId)
	local spec = ClientCtx.Catalogs and ClientCtx.Catalogs.ATTACKS[animId]
	return ("%s@%.3f%s"):format(animId, spec and spec.hitAt or 0, spec and spec.release and "r" or "")
end

function Cal.offset(animId)
	return offsets[animId] or 0
end

function Cal.learnedCount()
	local n = 0
	for _ in pairs(offsets) do n += 1 end
	return n
end

function Cal.lungeStuds(animId)
	return lunges[animId] or 0
end

function Cal.forgetLunge(animId)
	travels[animId], lunges[animId] = nil, nil
	dirty = true
end

-- Call every frame for a swing in view. `view` is kept by the caller for this one hit; returns it, or nil when done.
function Cal.watchLunge(view, animId, remaining, position, forward, velocity)
	if not view then
		if remaining > LUNGE_WINDOW or remaining < LUNGE_MIN_VIEW then return nil end
		return { from = position, forward = forward, expected = velocity:Dot(forward) * remaining }
	end
	if remaining > 0 or view.done then return view end
	view.done = true
	local extra = (position - view.from):Dot(view.forward) - view.expected
	if math.abs(extra) <= LUNGE_MAX then
		local ring = travels[animId]
		if not ring then
			ring = {}
			travels[animId] = ring
		end
		ring[#ring + 1] = extra
		if #ring > RING_SIZE then table.remove(ring, 1) end
		rebuildLunge(animId)
		dirty = true
	end
	return view
end

-- Learned travel that has not happened yet and that the current speed does not already account for.
function Cal.lungeAhead(view, animId, remaining, position, velocity)
	local studs = lunges[animId]
	if not studs or not view or view.done then return 0 end
	local left = view.expected + studs - (position - view.from):Dot(view.forward)
	return math.clamp(left - math.max(velocity:Dot(view.forward) * remaining, 0), 0, LUNGE_MAX)
end

-- Engine calls this each frame for every swing that has not been answered yet.
function Cal.predict(key, animId, expectedAt, now)
	local slot = ledger[key]
	if slot then
		slot.expectedAt = expectedAt
		slot.seenAt = now
	else
		ledger[key] = { animId = animId, expectedAt = expectedAt, seenAt = now }
	end
end

local function pruneLedger(now)
	for key, slot in pairs(ledger) do
		if now - slot.seenAt > LEDGER_TTL then ledger[key] = nil end
	end
end

-- A server-side outcome reached us (damage, parry spark, block spark).
function Cal.resolve(now)
	pruneLedger(now)
	Cal.Observed += 1

	local best, bestGap, second = nil, math.huge, math.huge
	for _, slot in pairs(ledger) do
		local gap = math.abs(now - slot.expectedAt)
		if gap < bestGap then
			best, second, bestGap = slot, bestGap, gap
		elseif gap < second then
			second = gap
		end
	end

	-- Unrelated damage, or two swings too close together to attribute.
	local ambiguous = second <= MATCH_WINDOW and (second - bestGap) < AMBIGUITY_GAP
	if not best or bestGap > MATCH_WINDOW or ambiguous then
		Cal.Rejected += 1
		return
	end

	local ring = samples[best.animId]
	if not ring then
		ring = {}
		samples[best.animId] = ring
	end
	ring[#ring + 1] = now - best.expectedAt
	if #ring > RING_SIZE then table.remove(ring, 1) end
	rebuildOffset(best.animId)

	-- One swing answers one outcome.
	for key, slot in pairs(ledger) do
		if slot == best then ledger[key] = nil end
	end
	Cal.Accepted += 1
	dirty = true
end

function Cal.reset()
	table.clear(ledger)
	table.clear(samples)
	table.clear(offsets)
	table.clear(travels)
	table.clear(lunges)
	Cal.Observed, Cal.Accepted, Cal.Rejected = 0, 0, 0
	dirty = true
end

function Cal.save()
	if not dirty then return end
	dirty = false
	lastSaveAt = os.clock()
	local keyed = {}
	for animId, ring in pairs(samples) do keyed[fileKey(animId)] = ring end
	for animId, ring in pairs(travels) do keyed["lunge:" .. fileKey(animId)] = ring end
	Cal.writeFile(fileName(), keyed)
end

local function numbersWithin(list, limit)
	local clean = {}
	for _, v in ipairs(type(list) == "table" and list or {}) do
		if type(v) == "number" and math.abs(v) <= limit then clean[#clean + 1] = v end
	end
	return clean
end

local function load()
	for key, ring in pairs(Cal.readFile(fileName()) or {}) do
		local animId = tostring(key):match("^(%d+)@")
		if animId and key == fileKey(animId) then
			samples[animId] = numbersWithin(ring, MATCH_WINDOW)
			rebuildOffset(animId)
		end
		local lungeId = tostring(key):match("^lunge:(%d+)@")
		if lungeId and key == "lunge:" .. fileKey(lungeId) then
			travels[lungeId] = numbersWithin(ring, LUNGE_MAX)
			rebuildLunge(lungeId)
		end
	end
end

local function watchHumanoid(char)
	local hum = char:WaitForChild("Humanoid", 5)
	if not hum or not ClientCtx.isAlive() then return end
	local last = hum.Health
	ClientCtx.regConn(hum.HealthChanged:Connect(function(health)
		if health < last and ClientCtx.isAlive() then
			Cal.resolve(os.clock())
			ClientCtx.HitLearn.hitLanded(char)
		end
		last = health
	end))
end

function Cal.start()
	if Cal.Running then return end
	Cal.Running = true
	load()

	if LocalPlayer.Character then task.spawn(watchHumanoid, LocalPlayer.Character) end
	ClientCtx.regConn(LocalPlayer.CharacterAdded:Connect(function(char)
		task.spawn(watchHumanoid, char)
	end))

	ClientCtx.regConn(game:GetService("RunService").Heartbeat:Connect(function()
		if dirty and os.clock() - lastSaveAt >= SAVE_EVERY then Cal.save() end
	end))
	ClientCtx.regCleanup(Cal.save)
end
end

do -- 04d_hit_learning.lua
-- ============================================================================
-- FLUFFY (DEMON HUNTER) - 04d HIT LEARNING
-- Weapon swings in the catalog were measured, but most breathing and demon art
-- times are estimates ("Dashing Draw" was 0.27 s off). The fights around us show
-- the real ones: whenever anybody takes damage or parries, the animation position
-- of the one attacker in reach is where that attack hits.
--
--   watch()      an attack animation started, whoever plays it
--   hitLanded()  somebody was damaged, parried or blocked
--   hits()       learned hit positions, earliest first; nil until enough agree
--
-- An attack that hits several times forms several clusters. Samples are kept per
-- PlaceVersion on disk.
-- ============================================================================
local ClientCtx = rawget(_G, "__ClientCtxNS")
assert(type(ClientCtx) == "table" and ClientCtx.ParryCal, "[DH_AP] 04c_parry_calibration.lua must load before 04d_hit_learning.lua")

local Cal = ClientCtx.ParryCal

local Learn = {
	Accepted = 0,
	Rejected = 0,
}
ClientCtx.HitLearn = Learn

local EARLIEST      = 0.08 -- a hit this soon belongs to the attack before
local REACH_SLACK   = 8    -- studs added to the reach when looking for the attacker
local SAME_HIT      = 0.06 -- damage and spark of one hit arrive this close together
local CLUSTER_HALF  = 0.05 -- samples of one hit lie within this of each other
local MIN_AGREE     = 3
local MIN_SHARE     = 0.25 -- of all samples; fewer is somebody else's damage
local MAX_HITS      = 6
local RING_SIZE     = 24
local SAVE_EVERY    = 30

local swings  = {} -- [track] = { model, animId, spec, startedAt, lastHitAt }
local samples = {} -- [animId] = { track position, ... } newest last
local learned = {} -- [animId] = { track position, ... } ascending
local dirty, lastSaveAt = false, 0

local function fileName()
	return ("hit_times_%d.json"):format(game.PlaceVersion)
end

-- Repeatedly takes the densest group of samples until none is dense enough.
local function findHits(ring)
	local rest = table.clone(ring)
	table.sort(rest)
	local need = math.max(MIN_AGREE, #ring * MIN_SHARE)
	local found = {}
	while #found < MAX_HITS do
		local bestFrom, bestCount = 0, 0
		for i = 1, #rest do
			local j = i
			while rest[j + 1] and rest[j + 1] - rest[i] <= CLUSTER_HALF * 2 do j += 1 end
			if j - i + 1 > bestCount then bestFrom, bestCount = i, j - i + 1 end
		end
		if bestCount < need then break end
		local center = rest[bestFrom + bestCount // 2]
		found[#found + 1] = center
		local left = {}
		for _, v in ipairs(rest) do
			if math.abs(v - center) > CLUSTER_HALF * 2 then left[#left + 1] = v end
		end
		rest = left
	end
	table.sort(found)
	return #found > 0 and found or nil
end

function Learn.hits(animId)
	return learned[animId]
end

function Learn.learnedCount()
	local n = 0
	for _ in pairs(learned) do n += 1 end
	return n
end

function Learn.addSample(animId, position)
	local ring = samples[animId]
	if not ring then
		ring = {}
		samples[animId] = ring
	end
	ring[#ring + 1] = position
	if #ring > RING_SIZE then table.remove(ring, 1) end
	learned[animId] = findHits(ring)
	Learn.Accepted += 1
	dirty = true
end

-- NPC swings change speed in the middle and are measured to a few ms already; listed hits (the roar) are
-- chosen for how the engine answers them
local function isLearnable(spec)
	return spec and not spec.release and not spec.multiHits
end

function Learn.watch(model, track, animId, spec)
	if not isLearnable(spec) then return end
	swings[track] = { model = model, animId = animId, spec = spec, startedAt = os.clock(), lastHitAt = 0 }
end

function Learn.hitLanded(victim)
	local victimRoot = victim and victim:FindFirstChild("HumanoidRootPart")
	if not victimRoot then return end
	local now = os.clock()
	local attacker
	for track, swing in pairs(swings) do
		local root = track.IsPlaying and swing.model.Parent and swing.model:FindFirstChild("HumanoidRootPart")
		if not root then
			swings[track] = nil
		elseif swing.model ~= victim and track.TimePosition >= EARLIEST
			and (root.Position - victimRoot.Position).Magnitude <= (swing.spec.reach or 12) + REACH_SLACK then
			if attacker and attacker.model ~= swing.model then
				Learn.Rejected += 1 -- two attackers in reach: no telling whose hit it was
				return
			end
			if not attacker or swing.startedAt > attacker.startedAt then
				attacker = swing
				attacker.position = track.TimePosition
			end
		end
	end
	if not attacker or now - attacker.lastHitAt < SAME_HIT then return end
	attacker.lastHitAt = now
	Learn.addSample(attacker.animId, attacker.position)
end

function Learn.reset()
	table.clear(samples)
	table.clear(learned)
	Learn.Accepted, Learn.Rejected = 0, 0
	dirty = true
end

function Learn.save()
	if not dirty then return end
	dirty = false
	lastSaveAt = os.clock()
	Cal.writeFile(fileName(), samples)
end

function Learn.start()
	if Learn.Running then return end
	Learn.Running = true
	for animId, ring in pairs(Cal.readFile(fileName()) or {}) do
		if type(ring) == "table" and isLearnable(ClientCtx.Catalogs.ATTACKS[animId]) then
			local clean = {}
			for _, v in ipairs(ring) do
				if type(v) == "number" and v >= EARLIEST then clean[#clean + 1] = v end
			end
			samples[animId] = clean
			learned[animId] = findHits(clean)
		end
	end
	ClientCtx.regConn(game:GetService("RunService").Heartbeat:Connect(function()
		if dirty and os.clock() - lastSaveAt >= SAVE_EVERY then Learn.save() end
	end))
	ClientCtx.regCleanup(Learn.save)
end
end

do -- 05_parry_engine.lua
-- ============================================================================
-- FLUFFY (DEMON HUNTER) — 05 DUAL-CHANNEL AUTO-PARRY ENGINE
-- Channel A: Multi-Animator AnimationTrack scheduler (T0 anchor, DidLoop, multiHits)
-- Channel B: VFX & live-projectile 3D swept CPA tracker + Server Outcome Oracles
-- ============================================================================
local ClientCtx = rawget(_G, "__ClientCtxNS")
assert(type(ClientCtx) == "table", "[DH_AP] 01_config.lua must load before 05_parry_engine.lua")

local RunService  = ClientCtx.Services.RunService
local LocalPlayer = ClientCtx.Services.LocalPlayer
local Adapter     = ClientCtx.Adapter
local Catalogs    = ClientCtx.Catalogs
local Geometry    = ClientCtx.Geometry
local Cal         = ClientCtx.ParryCal
local HitLearn    = ClientCtx.HitLearn

-- Only swings this close can hurt us, so only they are worth learning from.
local CAL_RANGE = 40
local THREAT_MARGIN = 6 -- studs beyond an attack's reach that still count as threatened
local FEINT_REPEAT = 0.6 -- seconds one feint is trusted to have ended our swing
local TOO_LATE_SHARE = 0.7 -- of the round trip; a second press with less time left comes after the hit
local FOLLOW_UP_PING = 0.2 -- from this round trip on, a light attack lands before a press made on sight
local FOLLOW_UP_RANGE = 14
local M1_REPEAT = 0.74 -- seconds between the hits of an M1 combo: 44 pairs in Plains PV1007, most of them 0.62 to 0.88
local M1_TOO_LATE = 0.04 -- a press this much later than the hit only spoils the guard for the next one
local OUT_NOTE_RANGE = 16
local PARRY_CENTRE = 0.12 -- half the parry window
local MIN_HIT_DAMAGE = 3 -- less is bleeding or poison, not a hit

local Engine = {
	Running           = false,
	Stats             = {
		parriesTriggered   = 0,
		dodgesTriggered    = 0,
		blocksTriggered    = 0,
		feintsTriggered    = 0,
		oracleParrySparks  = 0,
		oracleBlockSparks  = 0,
		oracleDodgeSmears  = 0,
		unhandledHits      = 0,
		countersSkipped    = 0,
		nonThreatsSkipped  = 0,
		lastActionText     = "Idle",
		lastActionAt       = 0,
		lastThreatName     = "None",
	},
	-- Forensic telemetry ring buffer (256 records) + dedicated miss forensics buffer (64 misses)
	Telemetry         = { buf = {}, head = 0, count = 0, cap = 256 },
	MissLog           = {},
	_recentVfx        = {}, -- recent Channel B packets for miss attribution (last 16)
	-- Active Channel A & B tracking tables
	_instUid          = setmetatable({}, { __mode = "k" }),
	_uidSeq           = 0,
	_boundModels      = {}, -- uid -> { model, conns, animators = { [animator] = conns } }
	_activeTracks     = {}, -- trackKey -> threat entry
	_activePackets    = {}, -- packetId -> channel B threat entry
	_liveProjs        = {}, -- projPart -> live projectile tracker
	_windBalls        = {}, -- ownerModel -> { pos, vel, lastAt }
	_counterUntil     = {}, -- uid -> os.clock() expiry
	_feintBusy        = false,
	_blockReleaseAt   = 0,
	_emaLagDt         = 0.016,
	_lastDefenseAt    = 0,
	_threatUntil      = 0, -- when the last attack that can reach us lands
	_lastDefenseKind  = "",
	_hbConn           = nil,
}

local function getUid(inst)
	if not inst then return 0 end
	local u = Engine._instUid[inst]
	if not u then
		Engine._uidSeq += 1
		u = Engine._uidSeq
		Engine._instUid[inst] = u
	end
	return u
end

local function extractAnimId(track)
	if not track then return nil end
	local anim = track.Animation
	if not anim then return nil end
	local raw = tostring(anim.AnimationId or "")
	return raw:match("(%d+)")
end

function Engine.recordEvent(ev)
	local T = Engine.Telemetry
	T.head = (T.head % T.cap) + 1
	ev.t = math.floor(os.clock() * 1000) / 1000
	T.buf[T.head] = ev
	if T.count < T.cap then T.count += 1 end
	if ClientCtx.Cfg.debugTelemetry then
		print(("[DH_AP] %s | %s | rem=%.0fms | %s"):format(
			tostring(ev.kind or "EV"),
			tostring(ev.name or "?"),
			tonumber(ev.remMs) or 0,
			tostring(ev.note or "")
		))
	end
end

function Engine.getRecentEvents(n)
	local T = Engine.Telemetry
	local want = math.min(n or 40, T.count)
	local out = {}
	for i = 0, want - 1 do
		local idx = ((T.head - 1 - i) % T.cap) + 1
		if T.buf[idx] then out[#out + 1] = T.buf[idx] end
	end
	return out
end

function Engine.exportForensicReport()
	local lines = {
		("=== Demon Hunter AP v%s Forensic Telemetry (PV%d | DataPing %dms | RealRTT %dms) ==="):format(
			ClientCtx.Version, game.PlaceVersion, math.floor(ClientCtx.getPingSec() * 1000), Adapter.lastMeasuredRttMs or 0
		),
		("Stats: Parries=%d | Dodges=%d | Blocks=%d | Feints=%d | Sparks(P/B/D)=%d/%d/%d | UniqueMisses=%d"):format(
			Engine.Stats.parriesTriggered,
			Engine.Stats.dodgesTriggered,
			Engine.Stats.blocksTriggered,
			Engine.Stats.feintsTriggered,
			Engine.Stats.oracleParrySparks,
			Engine.Stats.oracleBlockSparks,
			Engine.Stats.oracleDodgeSmears,
			#Engine.MissLog
		),
	}
	if #Engine.MissLog == 0 then
		lines[#lines + 1] = "Misses: None recorded."
	else
		lines[#lines + 1] = "--- MISS FORENSICS (newest first, Stun+Hit deduplicated) ---"
		for i = #Engine.MissLog, math.max(1, #Engine.MissLog - 24), -1 do
			local m = Engine.MissLog[i]
			lines[#lines + 1] = ("[MISS #%d t=%.2f] flag=%s | cause=%s | dataPing=%dms realRTT=%dms | lastDef=%s(%dms ago, lastParryDur=%dms) | %s"):format(
				i, m.t or 0, tostring(m.flag), tostring(m.cause or "?"),
				m.pingMs or 0, m.realRttMs or 0,
				tostring(m.lastDefKind), m.sinceLastDefMs or -1, m.lastParryDurMs or 0,
				tostring(m.stateNote)
			)
			for _, en in ipairs(m.nearbyAnims or {}) do
				lines[#lines + 1] = ("   enemy=%s wep=%s dist=%.1f(h=%.1f) ang=%.0fdeg | anim=%s tp=%.3f/%.3f spd=%.2f | hb=%s rem=%dms | [%s]"):format(
					tostring(en.enemy), tostring(en.weapon), en.dist or 0, en.hdist or 0, en.angDeg or 0,
					tostring(en.animId), en.tp or 0, en.len or 0, en.spd or 1,
					tostring(en.hbReason or "-"), tonumber(en.remMs) or -9999,
					tostring(en.status)
				)
			end
			if m.recentVfx and #m.recentVfx > 0 then
				local vnames = {}
				for _, v in ipairs(m.recentVfx) do
					vnames[#vnames + 1] = ("%s(%dms ago)"):format(tostring(v.name), v.ageMs or 0)
				end
				lines[#lines + 1] = "   recentVFX: " .. table.concat(vnames, ", ")
			end
		end
	end
	lines[#lines + 1] = "--- RECENT EVENTS (last 60) ---"
	for _, ev in ipairs(Engine.getRecentEvents(60)) do
		lines[#lines + 1] = ("t=%.2f | %s | %s | rem=%dms | %s"):format(
			ev.t or 0, tostring(ev.kind), tostring(ev.name), tonumber(ev.remMs) or 0, tostring(ev.note or "")
		)
	end
	return table.concat(lines, "\n")
end

local function isCategoryEnabled(cat)
	local c = ClientCtx.Cfg
	if cat == "weapon"      then return c.catWeapon end
	if cat == "breathing"   then return c.catBreathing end
	if cat == "bda"         then return c.catBda end
	if cat == "boss"        then return c.catBoss end
	if cat == "npc"         then return c.catNpc end
	if cat == "vfx"         then return c.catVfx end
	if cat == "projectiles" then return c.catProjectiles end
	return true
end

-- Pure decision function (exposed for offline unit tests!)
-- `rem` = seconds until the hit, if known.
-- Returns: "parry" | "dodge" | "block" | nil
function Engine.chooseAction(spec, defState, cfg, rem)
	cfg = cfg or ClientCtx.Cfg
	if not defState or not defState.alive or defState.isStunned then
		return nil
	end
	if defState.isDodging then
		return nil
	end

	local wantDodge = (spec.resp == "dodge")
		or (cfg.avoidGuardbreak and (spec.unparryable or spec.guardbreak))
		or (cfg.dodgeGrabs and spec.isGrab)

	if wantDodge then
		if defState.canDodge then return "dodge" end
		-- Only fallback to block if the attack is actually blockable and not a guardbreak
		if cfg.blockFallback and spec.blockable ~= false and (not spec.guardbreak) and defState.canBlock then
			if (not cfg.avoidGuardbreak) or (defState.posturePct > cfg.lowPosturePct) then
				return "block"
			end
		end
		return nil
	end

	-- The parry covers this one too. Its marker outlasts a parry that landed by about 80 ms; the server already takes
	-- the next press then, and canParry says so.
	if defState.isParrying and not defState.canParry then
		return nil
	end

	-- Parryable threat: Parry -> Block -> Dodge. The dash has the longest cooldown and is the only answer to an
	-- unblockable that may not be visible yet, so an ordinary hit spends it last (parry lab mutant "last dodge not
	-- kept for the unblockable"). Low posture is the exception: a block could break the guard, so dash first.
	local postureOk = (not cfg.avoidGuardbreak) or (defState.posturePct > cfg.lowPosturePct)
	-- The press already made parries this hit too, if it lands inside the window. Later than that the guard only
	-- blocks, and a blocked hit stuns for 0.87 s, so the dash is the better answer when it is ready.
	if rem and spec.blockable ~= false and defState.parryLeft and defState.parryLeft >= rem then
		return nil
	end
	if defState.isBlocking and spec.blockable ~= false and postureOk then
		if rem and defState.canDodge then return "dodge" end
		return nil
	end
	if defState.canParry then
		return "parry"
	end
	local canBlock = cfg.blockFallback and spec.blockable ~= false and defState.canBlock
	if canBlock and postureOk then
		return "block"
	end
	if defState.canDodge then
		return "dodge"
	end
	return nil
end

-- chooseAction returns nil while our own guard is up: keep that guard raised until the hit has landed.
local function keepGuard(spec, rem)
	if Adapter.blockDesired and spec.blockable ~= false and not spec.guardbreak then
		Engine._blockReleaseAt = math.max(Engine._blockReleaseAt, os.clock() + math.max(rem, 0) + 0.12)
	end
end

-- Computes total lead time (seconds before impact when input must be sent)
-- Real server entities require full 2-way RTT (0.5*RTT anim download + 0.5*RTT input upload).
-- Local client-side SiL dummies have 0ms anim download delay, so they use silDummyPingScale.
function Engine.computeLeadSec(actionKind, isSwinging, isLocalDummy, hasFeintCD)
	local cfg = ClientCtx.Cfg
	local base = (actionKind == "dodge") and cfg.dodgeLeadBase or cfg.parryLeadBase
	local rtt = ClientCtx.getPingSec()
	local scale = isLocalDummy and (cfg.silDummyPingScale or 0.62) or (cfg.pingCompScale or 1)
	local pingComp = math.min(rtt * scale, cfg.maxPingComp or 0.42)
	local lagComp = math.clamp(Engine._emaLagDt * 1.25, 0.01, 0.08)
	local bias = (tonumber(cfg.leadBiasMs) or 0) / 1000
	local feintExtra = (isSwinging and cfg.feintOwnSwing and (not hasFeintCD)) and (ClientCtx.Physics.feintBlockGap or 0.14) or 0
	return math.clamp(base + pingComp + lagComp + bias + feintExtra, 0.05, 0.72)
end

-- Ends our own swing as soon as an attack that can reach us starts. Feinting only when the parry is already due was
-- too late: the server then took the guard up to 350 ms after the press instead of about 80.
local function feintEarly(name)
	Engine._feintBusy = true
	Engine.Stats.feintsTriggered += 1
	Engine.recordEvent({ kind = "FEINT_EARLY", name = name, remMs = 0 })
	Adapter.tapFeintAsync(function() Engine._feintBusy = false end)
end

local DEFENSE_STAT = { parry = "parriesTriggered", block = "blocksTriggered", dodge = "dodgesTriggered" }

local function noteDefense(kind, threatName)
	local now = os.clock()
	Engine.Stats[DEFENSE_STAT[kind]] += 1
	Engine.Stats.lastActionText = ("%s <- %s"):format(kind:upper(), tostring(threatName))
	Engine.Stats.lastActionAt = now
	Engine.Stats.lastThreatName = tostring(threatName)
	Engine._lastDefenseAt = now
	Engine._lastDefenseKind = kind
end

-- Sends the press or the dash and records it. `threat` = { name, rem, origin, animId }.
local function sendDefense(kind, threat)
	local cfg = ClientCtx.Cfg
	local note
	if kind == "dodge" then
		local sent, direction = Adapter.fireDodge(threat.origin)
		if not sent then return false end
		note = "dir=" .. tostring(direction)
	else
		if not Adapter.pressBlock() then return false end
		local hold = math.clamp(cfg.minHoldSec + ClientCtx.getPingSec() * 0.35 + math.max(0, threat.rem), cfg.minHoldSec, cfg.maxHoldSec)
		Engine._blockReleaseAt = math.max(Engine._blockReleaseAt, os.clock() + hold)
		note = ("hold=%.0fms"):format(hold * 1000)
	end
	noteDefense(kind, threat.name)
	Engine.recordEvent({ kind = kind:upper(), name = threat.name, animId = threat.animId, remMs = math.floor(threat.rem * 1000), note = note })
	return true
end

-- The same once our own swing has ended, if we are still able to.
local function sendAfterSwing(kind, threat, dueAt)
	Engine._feintBusy = false
	if not ClientCtx.isAlive() or not ClientCtx.Cfg.enabled then return end
	local state = Adapter.getDefenseState()
	if not state.alive or state.isStunned or (kind == "dodge" and not state.canDodge) then return end
	threat.rem = dueAt - os.clock()
	sendDefense(kind, threat)
end

-- Answers a threat. The server refuses a guard while we swing, so the swing is feinted first; with the feint on
-- cooldown we dash, or wait for the swing to end.
local function executeDefense(kind, threat)
	local now = os.clock()
	local state = Adapter.getDefenseState()
	if not state.alive or state.isStunned then return false end

	local function record(event)
		Engine.recordEvent({ kind = event, name = threat.name, animId = threat.animId, remMs = math.floor(threat.rem * 1000),
			note = "animFX=" .. state.activeAnimFX })
	end

	if ClientCtx.Cfg.feintOwnSwing and state.isSwinging then
		local dueAt = now + threat.rem
		if state.hasFeintCD then
			if state.canDodge and sendDefense("dodge", threat) then return true end
			if state.activeAnimFX > 0 and not Engine._feintBusy then
				Engine._feintBusy = true
				record("FEINT_CD_WAIT")
				task.spawn(function()
					while ClientCtx.isAlive() and Adapter.activeAnimFXCount > 0 and os.clock() - now < 0.16 do
						task.wait(0.012)
					end
					sendAfterSwing("parry", threat, dueAt)
				end)
				return true
			end
		elseif not Engine._feintBusy and now - Adapter.lastFeintSendAt > FEINT_REPEAT then
			Engine._feintBusy = true
			Engine.Stats.feintsTriggered += 1
			record("FEINT_BEFORE_" .. kind:upper())
			Adapter.tapFeintAsync(function() sendAfterSwing(kind, threat, dueAt) end)
			return true
		end
	end

	return sendDefense(kind, threat)
end

-- ============================================================================
-- CHANNEL A: MULTI-ANIMATOR BINDER & ANIMATION TRACK SCHEDULER
-- ============================================================================
local function registerTrack(model, uid, track)
	if not track or not model or not model.Parent then return end
	local animId = extractAnimId(track)
	if not animId or animId == "0" then return end
	if Catalogs.ATTACKS[animId] then HitLearn.watch(model, track, animId, Catalogs.ATTACKS[animId]) end
	if not Adapter.isHostile(model) then return end

	-- O(1) Counter Stance check
	local counterSpec = Catalogs.COUNTER_STANCES[animId]
	if counterSpec then
		Engine._counterUntil[uid] = os.clock() + math.max(counterSpec.len or 1.5, 1.2)
		Engine.Stats.countersSkipped += 1
		Engine.recordEvent({ kind = "COUNTER_STANCE", name = counterSpec.name, animId = animId, remMs = 0 })
		return
	end

	-- O(1) Non-Threat skip
	if Catalogs.NON_THREATS[animId] then
		Engine.Stats.nonThreatsSkipped += 1
		return
	end

	local spec = Catalogs.ATTACKS[animId]
	if not spec then return end
	if not isCategoryEnabled(spec.cat) then return end

	local bound = Engine._boundModels[uid]
	local attack = Catalogs.ATTACKS[animId]
	if bound and attack then
		local isM1 = attack.cat == "weapon" and attack.name:match("Swing %d$")
		bound.followUpAt = isM1 and os.clock() + attack.hitAt + M1_REPEAT or nil
	end

	local key = tostring(uid) .. ":" .. tostring(animId) .. ":" .. tostring(track)
	local now = os.clock()
	local spd = math.max(track.Speed or 1, 0.05)
	local tp = track.TimePosition or 0
	local learned = HitLearn.hits(animId)
	local hits = learned or spec.multiHits or { spec.hitAt }

	local entry = {
		key       = key,
		uid       = uid,
		model     = model,
		track     = track,
		animId    = animId,
		spec      = spec,
		hits      = hits,
		learned   = learned ~= nil,
		fired     = {}, -- [hitIdx] = true
		held      = {}, -- [hitIdx] = true while our guard was already up for another hit
		lunges    = {}, -- [hitIdx] = Cal.watchLunge view
		t0        = now - (tp / spd),
		lastSpd   = spd,
		loopCount = 0,
		conns     = {},
	}

	-- Looping attacks start over on DidLoop
	local okLoop, loopSig = pcall(function() return track.DidLoop end)
	if okLoop and loopSig then
		entry.conns[#entry.conns + 1] = loopSig:Connect(function()
			entry.loopCount += 1
			table.clear(entry.fired)
			table.clear(entry.held)
			table.clear(entry.lunges)
			local s = math.max(track.Speed or 1, 0.05)
			entry.t0 = os.clock() - ((track.TimePosition or 0) / s)
			entry.lastSpd = s
		end)
	end

	local okStop, stopSig = pcall(function() return track.Stopped end)
	if okStop and stopSig then
		entry.conns[#entry.conns + 1] = stopSig:Connect(function()
			for _, c in ipairs(entry.conns) do pcall(function() c:Disconnect() end) end
			Engine._activeTracks[key] = nil
		end)
	end

	Engine._activeTracks[key] = entry
end

local function bindAnimator(model, uid, animator)
	local rec = Engine._boundModels[uid]
	if not rec or not animator or rec.animators[animator] then return end
	local aconns = {}
	rec.animators[animator] = aconns

	-- Capture already-playing tracks immediately
	local okPlay, tracks = pcall(function() return animator:GetPlayingAnimationTracks() end)
	if okPlay and type(tracks) == "table" then
		for _, tr in ipairs(tracks) do
			registerTrack(model, uid, tr)
		end
	end

	-- Listen for future animations
	local okSig, sig = pcall(function() return animator.AnimationPlayed end)
	if okSig and sig then
		aconns[#aconns + 1] = sig:Connect(function(tr)
			if ClientCtx.isAlive() and ClientCtx.Cfg.enabled then
				registerTrack(model, uid, tr)
			end
		end)
	end
end

local function unbindModel(model)
	local uid = Engine._instUid[model]
	if not uid then return end
	local rec = Engine._boundModels[uid]
	if not rec then return end
	for _, c in ipairs(rec.conns) do pcall(function() c:Disconnect() end) end
	for _, aconns in pairs(rec.animators) do
		for _, c in ipairs(aconns) do pcall(function() c:Disconnect() end) end
	end
	Engine._boundModels[uid] = nil
	Engine._counterUntil[uid] = nil
	-- Purge active tracks belonging to this model
	for k, e in pairs(Engine._activeTracks) do
		if e.uid == uid then
			for _, c in ipairs(e.conns) do pcall(function() c:Disconnect() end) end
			Engine._activeTracks[k] = nil
		end
	end
end

local function bindModel(model)
	if not model or not model:IsA("Model") or model == LocalPlayer.Character then return end
	local uid = getUid(model)
	if Engine._boundModels[uid] then return end

	local rec = { model = model, conns = {}, animators = {} }
	Engine._boundModels[uid] = rec
	task.spawn(function()
		local hum = model:WaitForChild("Humanoid", 5)
		if not hum or not hum:IsA("Humanoid") or Engine._boundModels[uid] ~= rec then return end
		local last = hum.Health
		rec.conns[#rec.conns + 1] = hum.HealthChanged:Connect(function(health)
			if last - health >= MIN_HIT_DAMAGE then HitLearn.hitLanded(model) end
			last = health
		end)
	end)

	-- Scan ALL existing Animators & AnimationControllers (handles multi-animator boss rigs!)
	for _, desc in ipairs(model:GetDescendants()) do
		if desc:IsA("Animator") then
			bindAnimator(model, uid, desc)
		elseif desc:IsA("AnimationController") then
			local an = desc:FindFirstChildOfClass("Animator")
			if an then bindAnimator(model, uid, an) end
		end
	end

	-- Catch dynamically spawned Animators / AnimationControllers (e.g. tentacles, dragons, weapon rigs)
	rec.conns[#rec.conns + 1] = model.DescendantAdded:Connect(function(desc)
		if not ClientCtx.isAlive() then return end
		if desc:IsA("Animator") then
			bindAnimator(model, uid, desc)
		elseif desc:IsA("AnimationController") then
			task.defer(function()
				if desc.Parent then
					local an = desc:FindFirstChildOfClass("Animator")
					if an then bindAnimator(model, uid, an) end
				end
			end)
		end
	end)

	rec.conns[#rec.conns + 1] = model.AncestryChanged:Connect(function(_, parent)
		if not parent then unbindModel(model) end
	end)
end

-- ============================================================================
-- CHANNEL B: VFX PACKETS, LIVE PROJECTILES & REAL SERVER OUTCOME ORACLES
-- ============================================================================
local pktSeq = 0
local function addPacketThreat(id, threat)
	pktSeq += 1
	local key = id and tostring(id) or ("pkt_" .. tostring(pktSeq))
	threat.key = key
	threat.fired = false
	Engine._activePackets[key] = threat
end

local function handleVisualPacket(source, name, data)
	if not ClientCtx.Cfg.enabled then return end
	local myChar, myHrp = Adapter.getLocalCharacter()

	-- Special remote: UpdateBallPos(owner, pos) for Wind-ball tracking
	if source == "UpdateBallPos" then
		local owner, pos = Adapter.resolveObjects(name), data
		if typeof(owner) == "Instance" and owner ~= myChar and typeof(pos) == "Vector3" then
			local now = os.clock()
			local prev = Engine._windBalls[owner]
			local vel = Vector3.zero
			if prev and (now - prev.lastAt) > 0.005 and (now - prev.lastAt) < 0.5 then
				vel = (pos - prev.pos) / (now - prev.lastAt)
			end
			Engine._windBalls[owner] = { pos = pos, vel = vel, lastAt = now, owner = owner }
		end
		return
	end

	-- Track recent visual packets for miss forensics (last 16 packets)
	if source == "Effects" or source == "EffectLocal" then
		local vname = tostring(name)
		if vname ~= "Parry-Effect" and vname ~= "Parry Effect" and vname ~= "dodgeSmear" then
			Engine._recentVfx[#Engine._recentVfx + 1] = { t = os.clock(), name = vname }
			if #Engine._recentVfx > 16 then table.remove(Engine._recentVfx, 1) end
		end
	end

	local rawName = tostring(name)
	-- Module names use spaces, catalog keys use hyphens
	local pspec = Catalogs.PACKETS[rawName] or Catalogs.PACKETS[rawName:gsub(" ", "-")]
	if not pspec then return end
	data = type(data) == "table" and Adapter.resolveObjects(data) or {}

	-- 1. Real Server Outcome Oracles
	if pspec.kind == "oracle_parry" then
		local targetChar = data.character or data.Character or data.target
		local st = tostring(data.state or data.State or "")
		if typeof(targetChar) == "Instance" then HitLearn.hitLanded(targetChar) end
		if targetChar == myChar then
			-- Only a confirmation: the guard can stay up after a spark, so its state comes from the character itself
			if st == "Parry" or st == "" then
				Engine.Stats.oracleParrySparks += 1
				Cal.resolve(os.clock())
				Engine.recordEvent({ kind = "ORACLE_PARRY_SPARK", name = Engine.Stats.lastThreatName, remMs = 0, note = "state=" .. st })
			elseif st == "Block" or st == "BlockWeapon" then
				Engine.Stats.oracleBlockSparks += 1
				Cal.resolve(os.clock())
				Engine.recordEvent({ kind = "ORACLE_BLOCK_SPARK", name = Engine.Stats.lastThreatName, remMs = 0, note = "state=" .. st })
			end
		end
		return
	elseif pspec.kind == "oracle_dodge" then
		local targetChar = data.character or data.Character or data.target
		if targetChar == myChar then
			Engine.Stats.oracleDodgeSmears += 1
			Engine.recordEvent({ kind = "ORACLE_DODGE_SMEAR", name = Engine.Stats.lastThreatName, remMs = 0 })
		end
		return
	elseif pspec.kind == "feint_cancel" then
		return
	elseif pspec.kind == "counter_fx" then
		local ch = data.character
		if typeof(ch) == "Instance" and ch ~= myChar then
			if (not pspec.state) or (data.State == pspec.state) then
				local uid = getUid(ch)
				Engine._counterUntil[uid] = os.clock() + (pspec.duration or 1.8)
				Engine.Stats.countersSkipped += 1
			end
		end
		return
	end

	-- Respect category toggles
	if pspec.cat and not isCategoryEnabled(pspec.cat) then return end

	local caster = data.character or data.Character or data.owner or data.object
	if typeof(caster) == "Instance" and caster == myChar then return end
	if typeof(caster) == "Instance" and caster:IsA("Model") and not Adapter.isHostile(caster) then return end

	local now = os.clock()
	local stateVal = data.State or data.SkillType or data.action

	-- Cancel support (ArrowBlast Cancel, Flame-Blast Cancel, enmuBallThrow detonate, Swamp End)
	if pspec.cancelState and stateVal == pspec.cancelState then
		local cid = pspec.idField and data[pspec.idField]
		if cid and Engine._activePackets[tostring(cid)] then
			Engine._activePackets[tostring(cid)] = nil
		end
		return
	end
	if pspec.cancelField and data[pspec.cancelField] == pspec.cancelVal then
		local cid = pspec.idField and data[pspec.idField]
		if cid and Engine._activePackets[tostring(cid)] then
			Engine._activePackets[tostring(cid)] = nil
		end
		return
	end
	if pspec.state and stateVal ~= pspec.state then return end
	if pspec.stateField and pspec.fireState and data[pspec.stateField] ~= pspec.fireState then return end

	-- 2. Live BasePart server projectiles (Play-Ball, Sixfold-Temari, Log-Throw, Claw-Slash-Upgrade1, Flame-Blast, Kokushibo-Move)
	if pspec.kind == "part_proj" then
		local part = data[pspec.field]
		if typeof(part) == "Instance" and part:IsA("ObjectValue") then part = part.Value end
		if typeof(part) == "Instance" and part:IsA("BasePart") then
			Engine._liveProjs[part] = {
				part      = part,
				lastPos   = part.Position,
				lastAt    = now,
				vel       = part.AssemblyLinearVelocity,
				radius    = pspec.radius or 6.0,
				resp      = pspec.resp or "parry",
				label     = pspec.label or tostring(name),
				fired     = false,
				bornAt    = now,
			}
		end
		return
	end

	-- 3. Tweened origin -> end projectiles (ArrowBlast, ArrowM1Blast, enmuBallThrow)
	if pspec.kind == "tween_proj" then
		local origCF = data[pspec.startField or "OriginCFrame"]
		local endVal = data[pspec.endField or "EndCFrame"]
		if not origCF or not endVal then return end
		local p0 = typeof(origCF) == "CFrame" and origCF.Position or origCF
		local p1 = typeof(endVal) == "CFrame" and endVal.Position or endVal
		if typeof(p0) ~= "Vector3" or typeof(p1) ~= "Vector3" then return end

		local dur = pspec.duration
		if pspec.durField and tonumber(data[pspec.durField]) then
			dur = tonumber(data[pspec.durField])
		elseif pspec.intervalField and tonumber(data[pspec.intervalField]) then
			dur = tonumber(data[pspec.intervalField]) * (pspec.steps or 10)
		end
		dur = math.clamp(dur or pspec.defaultDur or 0.45, 0.08, 3.0)
		local vel = (p1 - p0) / dur
		addPacketThreat(pspec.idField and data[pspec.idField], {
			kind   = "proj_linear",
			p0     = p0,
			v0     = vel,
			tStart = now,
			tEnd   = now + dur,
			radius = pspec.radius or 6.0,
			spec   = { name = pspec.label, resp = pspec.resp or "parry", blockable = true },
		})
		return
	end

	-- 4. HeelCrush rings (HeelCrush.luau)
	if pspec.kind == "heel_rings" then
		local positions = data.positions
		local speed = tonumber(data.speed) or 0.25
		if type(positions) == "table" then
			for i, ring in ipairs(positions) do
				if type(ring) == "table" then
					local sum = Vector3.zero
					local cnt = 0
					for _, cf in ipairs(ring) do
						local pt = typeof(cf) == "CFrame" and cf.Position or (typeof(cf) == "Vector3" and cf or nil)
						if pt then sum += pt; cnt += 1 end
					end
					if cnt > 0 then
						addPacketThreat(nil, {
							kind    = "aoe_point",
							pos     = sum / cnt,
							tImpact = now + (i - 1) * speed + 0.14,
							spec    = {
								name = ("HeelCrush Ring %d"):format(i),
								shape = "circle", reach = pspec.radius or 9.0, width = 18.0,
								groundOnly = true, resp = pspec.resp or "dodge", blockable = true,
							},
						})
					end
				end
			end
		end
		return
	end

	-- 5. Timed static-point AoE (iceShards, iceBuddha, Flame-Call, Nagi-Guardbreak, rockSwipe)
	if pspec.kind == "timed_aoe" then
		local pos = nil
		if pspec.posField and typeof(data[pspec.posField]) == "Vector3" then
			pos = data[pspec.posField]
		elseif pspec.cfField and typeof(data[pspec.cfField]) == "CFrame" then
			pos = data[pspec.cfField].Position
		elseif typeof(caster) == "Instance" then
			local hrp = caster:FindFirstChild("HumanoidRootPart")
			if hrp then pos = hrp.Position end
		end
		if not pos then return end
		local delaySec = (pspec.durField and tonumber(data[pspec.durField])) or pspec.hitAt or 0.45
		addPacketThreat(nil, {
			kind    = "aoe_point",
			pos     = pos,
			tImpact = now + delaySec,
			spec    = {
				name = pspec.label,
				shape = "circle",
				reach = pspec.radius or 16.0,
				width = (pspec.radius or 16.0) * 2,
				groundOnly = pspec.groundOnly == true,
				unparryable = pspec.unparryable == true,
				guardbreak = pspec.guardbreak == true,
				resp = pspec.resp or "parry",
				blockable = not pspec.guardbreak,
			},
		})
		return
	end

	-- 6. Character-centered AoE (Full-AOE-Spin, Slam-Forward-Backward, Swamp-Spin, Swamp-Undertow)
	if pspec.kind == "char_aoe" then
		if typeof(caster) ~= "Instance" then return end
		local hrp = caster:FindFirstChild("HumanoidRootPart")
		if not hrp then return end
		addPacketThreat(nil, {
			kind    = "aoe_char",
			caster  = caster,
			tImpact = now + (pspec.hitAt or 0.28),
			spec    = {
				name = pspec.label,
				shape = "circle",
				reach = pspec.radius or 18.0,
				width = (pspec.radius or 18.0) * 2,
				groundOnly = pspec.groundOnly == true,
				resp = pspec.resp or "parry",
				blockable = true,
			},
		})
		return
	end

	-- 7. Wind-ball start / detonate
	if pspec.kind == "wind_ball" then
		if data.SkillType == "WindBallDetonate" then
			local pos = typeof(data.pos) == "CFrame" and data.pos.Position or data.pos
			if typeof(pos) == "Vector3" then
				addPacketThreat(nil, {
					kind    = "aoe_point",
					pos     = pos,
					tImpact = now + 0.06,
					spec    = { name = "WindBall Detonate", shape = "circle", reach = pspec.radius or 14.0, width = 28.0, resp = "parry", blockable = true },
				})
			end
			if data.owner then Engine._windBalls[data.owner] = nil end
		end
		return
	end

	-- 8. Enmu's monster form (EnmuBoss.luau)
	if pspec.kind == "enmu_boss" then
		local act = data.action
		local pos = typeof(data.position) == "Vector3" and data.position
			or (typeof(data.object) == "Instance" and data.object.PrimaryPart and data.object.PrimaryPart.Position)
		if not pos then return end
		if act == "hand_punches" then
			addPacketThreat(nil, { kind = "aoe_point", pos = pos, tImpact = now + 1.15, spec = { name = "Enmu Punch R", shape = "circle", reach = 42, width = 42, resp = "parry", blockable = true } })
			addPacketThreat(nil, { kind = "aoe_point", pos = pos, tImpact = now + 1.60, spec = { name = "Enmu Punch L", shape = "circle", reach = 42, width = 42, resp = "parry", blockable = true } })
		elseif act == "hand_smacks" then
			addPacketThreat(nil, { kind = "aoe_point", pos = pos, tImpact = now + 2.25, spec = { name = "Enmu Hand Smacks", shape = "circle", reach = 44, width = 44, resp = "parry", blockable = true } })
		elseif act == "hand_beam" then
			addPacketThreat(nil, { kind = "aoe_point", pos = pos, tImpact = now + 1.50, spec = { name = "Enmu Hand Beam", shape = "circle", reach = 52, width = 52, resp = "parry", blockable = true } })
		elseif act == "hand_spears" then
			local delayS = (data.step == 1) and 1.65 or 0.40
			addPacketThreat(nil, { kind = "aoe_point", pos = pos, tImpact = now + delayS, spec = { name = "Enmu Hand Spears", shape = "circle", reach = 18, width = 18, groundOnly = true, resp = "parry", blockable = true } })
		end
	end
end

-- ============================================================================
-- MAIN HEARTBEAT EVALUATION LOOP (UNIFIED CHANNEL A + CHANNEL B)
-- ============================================================================
-- Glide, fly, speed and some lunges move a character by CFrame with zero physics velocity, so the engine could not
-- see anyone entering a hitbox. Measure the horizontal speed from the position; a respawn or teleport is no speed.
local TELEPORT_SPEED = 250
local motions = setmetatable({}, { __mode = "k" }) -- [root part] = { pos, at, vel }

local function measureVelocity(root, now)
	local pos, physics = root.Position, root.AssemblyLinearVelocity
	local m = motions[root]
	if not m or now - m.at > 0.2 then
		motions[root] = { pos = pos, at = now, vel = physics }
		return physics
	end
	local elapsed = now - m.at
	if elapsed < 0.004 then return m.vel end
	local moved = Vector3.new(pos.X - m.pos.X, 0, pos.Z - m.pos.Z) / elapsed
	if moved.Magnitude < TELEPORT_SPEED then
		local flat = Vector3.new(m.vel.X, 0, m.vel.Z):Lerp(moved, 0.5)
		m.vel = Vector3.new(flat.X, physics.Y, flat.Z)
	end
	m.pos, m.at = pos, now
	return m.vel
end

-- Replicated physics velocity is smoother than positions, so an attacker is only measured when it has none.
local function attackerVelocity(root, now)
	local measured, physics = measureVelocity(root, now), root.AssemblyLinearVelocity
	return physics.Magnitude > 1 and physics or measured
end

-- At a high ping a light attack lands before a press made on sight can arrive, but the next one of the combo follows
-- at a steady pace. True when a press sent now would have its parry window centred on that next hit. Only while the
-- last one has us stunned: a parried attacker does not follow up, and the wasted press locks the guard for 0.9 s.
local function followUpDue(myPos, state)
	local ping = ClientCtx.getPingSec()
	if ping < FOLLOW_UP_PING or not state.canParry or not state.hasStun then return false end
	local now = os.clock()
	for _, rec in pairs(Engine._boundModels) do
		local untilHit = rec.followUpAt and rec.followUpAt - now
		if untilHit and untilHit <= ping + PARRY_CENTRE then
			rec.followUpAt = nil
			local root = rec.model:FindFirstChild("HumanoidRootPart")
			local toMe = root and myPos - root.Position
			if untilHit > ping and toMe and toMe.Magnitude < FOLLOW_UP_RANGE and toMe.Unit:Dot(root.CFrame.LookVector) > 0.3 then
				return true, untilHit
			end
		end
	end
	return false
end

local function stepEngine(dt)
	if not ClientCtx.isAlive() then return end

	-- Rolling EMA low-FPS absorber
	local clampedDt = math.clamp(dt or 0.016, 0.004, 0.15)
	Engine._emaLagDt = Engine._emaLagDt * 0.85 + clampedDt * 0.15

	Geometry.pruneDebugHitboxes()

	local now = os.clock()

	-- Dynamic block release timer
	if Adapter.blockDesired and Engine._blockReleaseAt > 0 and now >= Engine._blockReleaseAt then
		Engine._blockReleaseAt = 0
		Adapter.releaseBlock()
	end

	if not ClientCtx.Cfg.enabled then return end

	local myChar, myHrp, myHum = Adapter.getLocalCharacter()
	if not myChar then return end
	local myPos = myHrp.Position
	local myVel = measureVelocity(myHrp, now)
	local defState = Adapter.getDefenseState()
	local cfg = ClientCtx.Cfg

	local bestCandidate = nil -- { rem, actionKind, name, originPos, animId, spec, originCF, reachMult, onFire }

	-- ------------------------------------------------------------------------
	-- 1. EVALUATE CHANNEL A (Active AnimationTracks)
	-- ------------------------------------------------------------------------
	for key, entry in pairs(Engine._activeTracks) do
		local model = entry.model
		local track = entry.track
		if (not model) or (not model.Parent) or (not track) or (not track.IsPlaying) then
			for _, c in ipairs(entry.conns) do pcall(function() c:Disconnect() end) end
			Engine._activeTracks[key] = nil
		else
			local hrp = model:FindFirstChild("HumanoidRootPart")
			if hrp then
				local distNow = (hrp.Position - myPos).Magnitude
				if distNow <= cfg.maxTrackDist then
					local spd = track.Speed or 1.0
					local tp = track.TimePosition or 0
					local trLen = track.Length or 0
					-- Re-anchor T0 if track is still streaming (Length==0), speed changed, or TimePosition jumped (>140ms)
					local estTp = (now - entry.t0) * math.max(spd, 0.05)
					if trLen <= 0 then
						entry.t0 = now
						entry.lastSpd = math.max(spd, 0.05)
					elseif spd >= 0.05 and (math.abs(spd - entry.lastSpd) > 0.04 or math.abs(estTp - tp) > 0.14) then
						entry.t0 = now - (tp / spd)
						entry.lastSpd = spd
					end

					if trLen > 0 then
						local spec = entry.spec
						local reachMult = spec.weaponScale and Adapter.resolveWeaponReachMult(model) or 1.0
						local originVel = attackerVelocity(hrp, now)
						local look = hrp.CFrame.LookVector
						local forward = Vector3.new(look.X, 0, look.Z)
						forward = forward.Magnitude > 0.01 and forward.Unit or Vector3.zAxis

						for hitIdx, hitAt in ipairs(entry.hits) do
							-- Watched even after we answered it, because the swing still teaches us its travel
							local untilHit = Geometry.computeTrackRemainingSec(tp, hitAt, spd, spec.release)
							if untilHit then
								entry.lunges[hitIdx] = Cal.watchLunge(entry.lunges[hitIdx], entry.animId, untilHit, hrp.Position, forward, originVel)
							end
							if not entry.fired[hitIdx] then
								local rem = untilHit
								if rem ~= nil then
									local lunge = Cal.lungeAhead(entry.lunges[hitIdx], entry.animId, rem, hrp.Position, originVel)
									-- Also cross-check against T0 anchor to eliminate replication jitter
									local remT0 = Geometry.computeTrackRemainingSec(
										(now - entry.t0) * math.max(spd, 0.05), hitAt, spd, spec.release)
									if remT0 then rem = math.min(rem, remT0 + 0.02) end

									-- Offsets were measured against the catalog time, so they do not apply to a learned one.
									if not entry.learned then
										if distNow <= CAL_RANGE then
											Cal.predict(key .. "#" .. hitIdx, entry.animId, now + rem, now)
										end
										rem += Cal.offset(entry.animId)
									end
									if rem < 1.5 and distNow <= (spec.reach or 11.5) * reachMult + lunge + THREAT_MARGIN then
										Engine._threatUntil = math.max(Engine._threatUntil, now + rem)
										if cfg.feintOwnSwing and rem > 0.1 and defState.isSwinging and not defState.hasFeintCD
											and not Engine._feintBusy and now - Adapter.lastFeintSendAt > FEINT_REPEAT then
											feintEarly(spec.name)
										end
									end

									local actionKind = Engine.chooseAction(spec, defState, cfg, rem)
									local isDummy = ClientCtx.SiLMode and (model:GetAttribute("__DH_SIL_DUMMY") == true)
									local lead = Engine.computeLeadSec(actionKind or "parry", defState.isSwinging, isDummy, defState.hasFeintCD)

									-- A second press that reaches the server after the hit only locks the guard for 0.9 s
									local pingSec = ClientCtx.getPingSec()
									local tooLate = entry.held[hitIdx] and rem < pingSec * TOO_LATE_SHARE
										or pingSec >= FOLLOW_UP_PING and spec.cat == "weapon" and rem < pingSec - M1_TOO_LATE
									if tooLate and defState.canParry then
										entry.fired[hitIdx] = true
									elseif rem <= lead and rem >= -0.06 then
										-- Predict positions at impact if enabled
										local evalCF, evalMyPos = hrp.CFrame, myPos
										if cfg.useVelPrediction and rem > 0 then
											evalCF, evalMyPos = Geometry.predictPositions(hrp.CFrame, originVel, myPos, myVel, rem)
										end
										local inHb = Geometry.evalHitbox(spec, evalCF, evalMyPos, cfg.rangePad, reachMult, lunge)
										if not inHb then
											local serverCF, serverPos = Geometry.serverPositions(hrp.CFrame, originVel, myPos, myVel, rem, ClientCtx.getPingSec())
											inHb = Geometry.evalHitbox(spec, serverCF, serverPos, cfg.rangePad, reachMult, lunge)
										end
										if not inHb and rem > 0 then
											local nearest = Geometry.closestApproach(hrp.Position, originVel, myPos, myVel, rem)
											evalCF, evalMyPos = Geometry.predictPositions(hrp.CFrame, originVel, myPos, myVel, nearest)
											inHb = Geometry.evalHitbox(spec, evalCF, evalMyPos, cfg.rangePad, reachMult, lunge)
										end
										if not inHb and not entry.outNoted and distNow <= OUT_NOTE_RANGE then
											entry.outNoted = true
											Engine.recordEvent({ kind = "OUT_OF_HITBOX", name = spec.name, animId = entry.animId,
												remMs = math.floor(rem * 1000), note = ("d=%.1f v=%.0f"):format(distNow, originVel.Magnitude) })
										end
										if inHb then
											Geometry.drawDebugHitbox(spec, evalCF, cfg.rangePad, reachMult,
												(actionKind == "dodge") and Color3.fromRGB(255, 190, 40) or Color3.fromRGB(255, 70, 70), 0.30)
											if actionKind and ((not bestCandidate) or rem < bestCandidate.rem) then
												bestCandidate = {
													rem        = rem,
													actionKind = actionKind,
													name       = spec.name,
													originPos  = evalCF.Position,
													animId     = entry.animId,
													onFire     = function() entry.fired[hitIdx] = true end,
												}
											elseif (not actionKind) and Adapter.blockDesired and spec.blockable ~= false and (not spec.guardbreak) then
												-- Our guard is up for another hit. Hold it, but keep this one open: the server drops the
												-- guard as soon as the other hit is parried, and then this one needs a press of its own.
												keepGuard(spec, rem)
												entry.held[hitIdx] = true
											end
										end
									elseif rem < -0.06 then
										entry.fired[hitIdx] = true
									end
								end
							end
						end
					end
				end
			end
		end
	end

	-- ------------------------------------------------------------------------
	-- 2. EVALUATE CHANNEL B — LIVE BASEPART PROJECTILES
	-- ------------------------------------------------------------------------
	for part, p in pairs(Engine._liveProjs) do
		local dead = (not part) or (not part.Parent)
			or part:GetAttribute("RayHit") or part:GetAttribute("RayTerminated")
			or ((now - p.bornAt) > 6.0)
		if dead then
			Engine._liveProjs[part] = nil
		else
			local curPos = part.Position
			local dtP = now - p.lastAt
			if dtP > 0.004 then
				local instVel = (curPos - p.lastPos) / dtP
				if instVel.Magnitude > 1.0 then
					p.vel = (p.vel.Magnitude > 1.0) and p.vel:Lerp(instVel, 0.55) or instVel
				elseif part.AssemblyLinearVelocity.Magnitude > 1.0 then
					p.vel = part.AssemblyLinearVelocity
				end
				p.lastPos = curPos
				p.lastAt = now
			end
			if (not p.fired) and p.vel.Magnitude > 4.0 then
				local willHit, tEnter = Geometry.computeProjectileIntercept(curPos, p.vel, Vector3.zero, myPos, myVel, p.radius, 1.5)
				if willHit and tEnter ~= nil then
					local pspec = { name = p.label, resp = p.resp, blockable = true }
					local actionKind = Engine.chooseAction(pspec, defState, cfg)
					local lead = Engine.computeLeadSec(actionKind or "parry")
					if tEnter <= lead and not actionKind then
						keepGuard(pspec, tEnter)
					elseif tEnter <= lead and actionKind and ((not bestCandidate) or tEnter < bestCandidate.rem) then
						bestCandidate = {
							rem        = tEnter,
							actionKind = actionKind,
							name       = p.label,
							originPos  = curPos,
							animId     = "PROJ",
							onFire     = function() p.fired = true end,
						}
					end
				end
			end
		end
	end

	-- ------------------------------------------------------------------------
	-- 3. EVALUATE CHANNEL B — WIND BALLS & TIMED VFX / TWEEN PROJECTILES
	-- ------------------------------------------------------------------------
	for owner, wb in pairs(Engine._windBalls) do
		if (now - wb.lastAt) > 1.2 or not owner.Parent then
			Engine._windBalls[owner] = nil
		elseif wb.vel.Magnitude > 3.0 then
			local willHit, tEnter = Geometry.computeProjectileIntercept(wb.pos, wb.vel, Vector3.zero, myPos, myVel, 12.0, 1.0)
			if willHit and tEnter ~= nil then
				local pspec = { name = "Wind Ball", resp = "parry", blockable = true }
				local actionKind = Engine.chooseAction(pspec, defState, cfg)
				local lead = Engine.computeLeadSec(actionKind or "parry")
				if tEnter <= lead and not actionKind then
					keepGuard(pspec, tEnter)
				elseif tEnter <= lead and actionKind and ((not bestCandidate) or tEnter < bestCandidate.rem) then
					bestCandidate = {
						rem        = tEnter,
						actionKind = actionKind,
						name       = "Wind Ball",
						originPos  = wb.pos,
						animId     = "VFX:Wind-ball",
						onFire     = function() wb.lastAt = 0 end,
					}
				end
			end
		end
	end

	for key, pkt in pairs(Engine._activePackets) do
		if pkt.fired then
			Engine._activePackets[key] = nil
		elseif pkt.kind == "proj_linear" then
			if now > pkt.tEnd + 0.1 then
				Engine._activePackets[key] = nil
			else
				local elapsed = math.max(0, now - pkt.tStart)
				local curP = pkt.p0 + pkt.v0 * elapsed
				local remFlight = math.max(0.05, pkt.tEnd - now)
				local willHit, tEnter = Geometry.computeProjectileIntercept(curP, pkt.v0, Vector3.zero, myPos, myVel, pkt.radius, remFlight)
				if willHit and tEnter ~= nil then
					local actionKind = Engine.chooseAction(pkt.spec, defState, cfg)
					local lead = Engine.computeLeadSec(actionKind or "parry")
					if tEnter <= lead and not actionKind then
						keepGuard(pkt.spec, tEnter)
					elseif tEnter <= lead and actionKind and ((not bestCandidate) or tEnter < bestCandidate.rem) then
						bestCandidate = {
							rem        = tEnter,
							actionKind = actionKind,
							name       = pkt.spec.name,
							originPos  = curP,
							animId     = "VFX:" .. tostring(pkt.spec.name),
							onFire     = function() pkt.fired = true end,
						}
					end
				end
			end
		elseif pkt.kind == "aoe_point" or pkt.kind == "aoe_char" then
			local rem = pkt.tImpact - now
			if rem < -0.10 then
				Engine._activePackets[key] = nil
			else
				local originCF = nil
				if pkt.kind == "aoe_point" then
					originCF = CFrame.new(pkt.pos)
				elseif pkt.caster and pkt.caster.Parent then
					local chrp = pkt.caster:FindFirstChild("HumanoidRootPart")
					if chrp then originCF = chrp.CFrame end
				end
				if originCF then
					local actionKind = Engine.chooseAction(pkt.spec, defState, cfg)
					local lead = Engine.computeLeadSec(actionKind or "parry")
					if rem <= lead then
						local inHb = Geometry.evalHitbox(pkt.spec, originCF, myPos, cfg.rangePad, 1.0)
						if inHb then
							Geometry.drawDebugHitbox(pkt.spec, originCF, cfg.rangePad, 1.0, Color3.fromRGB(80, 210, 255), 0.30)
							if not actionKind then
								keepGuard(pkt.spec, rem)
							elseif (not bestCandidate) or rem < bestCandidate.rem then
								bestCandidate = {
									rem        = rem,
									actionKind = actionKind,
									name       = pkt.spec.name,
									originPos  = originCF.Position,
									animId     = "VFX:" .. tostring(pkt.spec.name),
									onFire     = function() pkt.fired = true end,
								}
							end
						end
					end
				end
			end
		end
	end

	-- ------------------------------------------------------------------------
	-- 4. FIRE EARLIEST URGENT DEFENSE ACTION
	-- ------------------------------------------------------------------------
	if bestCandidate then
		local threat = { name = bestCandidate.name, rem = bestCandidate.rem, origin = bestCandidate.originPos, animId = bestCandidate.animId }
		if executeDefense(bestCandidate.actionKind, threat) then bestCandidate.onFire() end
	else
		local due, untilHit = followUpDue(myPos, defState)
		if due and defState.posturePct > cfg.lowPosturePct then
			executeDefense("parry", { name = "follow-up", rem = untilHit })
		end
	end
end

-- ============================================================================
-- ENGINE START / STOP & LIVE SiL API
-- ============================================================================
function Engine.start()
	if Engine.Running then return end
	Engine.Running = true

	-- Captures full forensic snapshot whenever LocalPlayer takes a Hit / Stun / Guardbreak
	local function captureMissForensics(flagName)
		local now = os.clock()
		local tRounded = math.floor(now * 100) / 100
		-- Stun and Hit within 35 ms are one miss
		local prevRec = Engine.MissLog[#Engine.MissLog]
		if prevRec and prevRec._rawT and (now - prevRec._rawT) <= 0.035 then
			if not tostring(prevRec.flag):find(tostring(flagName), 1, true) then
				prevRec.flag = tostring(prevRec.flag) .. "+" .. tostring(flagName)
			end
			return
		end

		local sinceDefMs = Engine._lastDefenseAt > 0 and math.floor((now - Engine._lastDefenseAt) * 1000) or -1
		local def = Adapter.getDefenseState()
		local myChar, myHrp = Adapter.getLocalCharacter()
		local nearby = {}
		local sawAttack, sawUnknown, sawRejectedReason = false, false, nil

		if myHrp then
			local myPos = myHrp.Position
			local live = Adapter.getEntityFolder()
			if live then
				for _, m in ipairs(live:GetChildren()) do
					if m:IsA("Model") and m ~= myChar then
						local hrp = m:FindFirstChild("HumanoidRootPart")
						if hrp then
							local delta = myPos - hrp.Position
							local dist = delta.Magnitude
							if dist <= 48 then
								local horiz = Vector3.new(delta.X, 0, delta.Z)
								local hdist = horiz.Magnitude
								local look = hrp.CFrame.LookVector
								local fwd = Vector3.new(look.X, 0, look.Z)
								local angDeg = 0
								if hdist > 0.05 and fwd.Magnitude > 0.05 then
									angDeg = math.deg(math.acos(math.clamp(horiz.Unit:Dot(fwd.Unit), -1, 1)))
								end
								local wep = Adapter.resolveWeaponStyle(m)
								local rMult = Adapter.resolveWeaponReachMult(m)
								for _, desc in ipairs(m:GetDescendants()) do
									if desc:IsA("Animator") then
										local okT, trs = pcall(function() return desc:GetPlayingAnimationTracks() end)
										if okT and type(trs) == "table" then
											for _, tr in ipairs(trs) do
												local aid = extractAnimId(tr)
												if aid and aid ~= "0" then
													local status = "UNKNOWN"
													local hbReason = "-"
													local remMs = -9999
													local sp = Catalogs.ATTACKS[aid]
													if sp then
														sawAttack = true
														status = ("ATTACK:%s(hit=%.3f,r=%.1f,%s%s)"):format(
															sp.name, sp.hitAt, sp.reach, sp.shape,
															sp.guardbreak and ",GB" or (sp.isGrab and ",GRAB" or "")
														)
														local inHb, _, reason = Geometry.evalHitbox(sp, hrp.CFrame, myPos, ClientCtx.Cfg.rangePad, sp.weaponScale and rMult or 1.0)
														hbReason = (inHb and "IN:" or "OUT:") .. tostring(reason)
														if not inHb and dist <= 22 then sawRejectedReason = reason end
														local rSec = Geometry.computeTrackRemainingSec(tr.TimePosition or 0, sp.hitAt, tr.Speed or 1, sp.release)
														if rSec then remMs = math.floor(rSec * 1000) end
													elseif Catalogs.COUNTER_STANCES[aid] then
														status = "COUNTER:" .. Catalogs.COUNTER_STANCES[aid].name
													elseif Catalogs.NON_THREATS[aid] then
														status = "NON_THREAT"
													else
														if dist <= 18 then sawUnknown = true end
													end
													if status ~= "NON_THREAT" or dist <= 16 then
														nearby[#nearby + 1] = {
															enemy    = m.Name,
															weapon   = wep,
															dist     = math.floor(dist * 10) / 10,
															hdist    = math.floor(hdist * 10) / 10,
															angDeg   = math.floor(angDeg),
															animId   = aid,
															tp       = math.floor((tr.TimePosition or 0) * 1000) / 1000,
															len      = math.floor((tr.Length or 0) * 1000) / 1000,
															spd      = math.floor((tr.Speed or 1) * 100) / 100,
															hbReason = hbReason,
															remMs    = remMs,
															status   = status,
														}
													end
												end
											end
										end
									end
								end
							end
						end
					end
				end
			end
		end

		local vfxSnap = {}
		for i = #Engine._recentVfx, 1, -1 do
			local rv = Engine._recentVfx[i]
			local ageMs = math.floor((now - rv.t) * 1000)
			if ageMs <= 2500 and #vfxSnap < 6 then
				vfxSnap[#vfxSnap + 1] = { name = rv.name, ageMs = ageMs }
			end
		end

		local pingMs = math.floor(ClientCtx.getPingSec() * 1000)
		local realRttMs = Adapter.lastMeasuredRttMs or 0
		local effRtt = (realRttMs > 0) and realRttMs or pingMs
		local cause = "OTHER"
		if sinceDefMs >= 0 and sinceDefMs < effRtt then
			cause = "IN_FLIGHT_LATE"
		elseif def.isSwinging and def.hasFeintCD then
			cause = "SWING_LOCKED_FEINTCD"
		elseif sinceDefMs >= effRtt and sinceDefMs <= 650 and (not def.isParrying) and (not def.isDodging) then
			cause = "DEFENSE_EXPIRED_EARLY"
		elseif (not sawAttack) and sawUnknown then
			cause = "UNKNOWN_ANIM"
		elseif sawRejectedReason then
			cause = "HITBOX_OUT:" .. tostring(sawRejectedReason)
		elseif (not def.canParry) and (not def.canDodge) then
			cause = ("CD_LOCKED(pCD=%d,dCD=%d)"):format(def.parryCdRemMs or 0, def.dodgeCdRemMs or 0)
		end

		local stateNote = ("P=%s B=%s D=%s Sw=%s FCD=%s FX=%d canP=%s(%dms) canD=%s(%dms) Post=%.0f%%"):format(
			tostring(def.isParrying), tostring(def.isBlocking), tostring(def.isDodging),
			tostring(def.isSwinging), tostring(def.hasFeintCD), def.activeAnimFX or 0,
			tostring(def.canParry), def.parryCdRemMs or 0,
			tostring(def.canDodge), def.dodgeCdRemMs or 0,
			(def.posturePct or 0) * 100
		)
		local rec = {
			_rawT          = now,
			t              = tRounded,
			flag           = tostring(flagName),
			cause          = cause,
			pingMs         = pingMs,
			realRttMs      = realRttMs,
			sinceLastDefMs = sinceDefMs,
			lastParryDurMs = Adapter.lastParryDurMs or 0,
			lastDefKind    = tostring(Engine._lastDefenseKind or "none"),
			lastThreatName = tostring(Engine.Stats.lastThreatName or "None"),
			stateNote      = stateNote,
			nearbyAnims    = nearby,
			recentVfx      = vfxSnap,
		}
		Engine.MissLog[#Engine.MissLog + 1] = rec
		if #Engine.MissLog > 64 then table.remove(Engine.MissLog, 1) end

		if ClientCtx.Cfg.debugTelemetry then
			local topAnim = nearby[1] and ("%s(%s tp=%.2f/%.2f dist=%.1f %s)"):format(
				nearby[1].animId, nearby[1].status, nearby[1].tp, nearby[1].len, nearby[1].dist, nearby[1].hbReason
			) or "none"
			warn(("[DH_AP MISS] %s | %s | ping=%d/%dms | lastDef=%s(%dms) | %s | top=%s"):format(
				rec.flag, rec.cause, rec.pingMs, rec.realRttMs, rec.lastDefKind, rec.sinceLastDefMs, stateNote, topAnim
			))
		end
	end

	-- Bind Real Server Oracle
	Adapter.bindServerOracle(function(kind, name, extra)
		if kind == "DAMAGE_FLAG" then
			local sinceDef = os.clock() - Engine._lastDefenseAt
			Engine.Stats.unhandledHits += 1
			Engine.recordEvent({ kind = "UNHANDLED_HIT", name = tostring(name), remMs = math.floor(sinceDef * 1000) })
			captureMissForensics(name)
		else
			Engine.recordEvent({ kind = "ORACLE_" .. tostring(kind), name = tostring(name), remMs = 0, note = tostring(extra or "") })
		end
	end)

	-- Bind Channel B Visual Packets
	Adapter.bindVisualPackets(handleVisualPacket)

	-- Bind all existing & future models in Workspace.Live
	local liveFolder = Adapter.getEntityFolder()
	if liveFolder then
		for _, ch in ipairs(liveFolder:GetChildren()) do
			bindModel(ch)
		end
		ClientCtx.regConn(liveFolder.ChildAdded:Connect(function(ch)
			if ClientCtx.isAlive() then bindModel(ch) end
		end))
		ClientCtx.regConn(liveFolder.ChildRemoved:Connect(function(ch)
			unbindModel(ch)
		end))
	end

	Engine._hbConn = ClientCtx.regConn(RunService.Heartbeat:Connect(stepEngine))

	ClientCtx.regCleanup(function()
		Engine.Running = false
		for _, rec in pairs(Engine._boundModels) do
			for _, c in ipairs(rec.conns) do pcall(function() c:Disconnect() end) end
			for _, aconns in pairs(rec.animators) do
				for _, c in ipairs(aconns) do pcall(function() c:Disconnect() end) end
			end
		end
		table.clear(Engine._boundModels)
		for _, e in pairs(Engine._activeTracks) do
			for _, c in ipairs(e.conns) do pcall(function() c:Disconnect() end) end
		end
		table.clear(Engine._activeTracks)
		table.clear(Engine._activePackets)
		table.clear(Engine._liveProjs)
		table.clear(Engine._windBalls)
	end)
end

-- Public helper for Live SiL Harness: inject a Channel B packet directly or bind a dummy rig
function Engine.injectPacket(source, name, data)
	handleVisualPacket(source or "Effects", name, data)
end

function Engine.bindDummy(model)
	bindModel(model)
end

function Engine.unbindDummy(model)
	unbindModel(model)
end

function Engine.resetStats()
	for k, v in pairs(Engine.Stats) do
		if type(v) == "number" then Engine.Stats[k] = 0 end
	end
	table.clear(Engine.MissLog)
	table.clear(Engine._recentVfx)
	Engine.Stats.lastActionText = "Idle"
	Engine.Stats.lastThreatName = "None"
	table.clear(Engine.Telemetry.buf)
	Engine.Telemetry.head = 0
	Engine.Telemetry.count = 0
end

ClientCtx.Engine = Engine
end

do -- 05b_esp.lua
-- ============================================================================
-- FLUFFY (DEMON HUNTER) — 05B CLEAN DRAWING ESP (PLAYERS, COMBAT NPCS & BOSSES)
-- 2D boxes, health bars, race/breath/BDA/level tags, live Parry/Block/Stun state and distance (Drawing API).
-- Attributes checked live in Forest PV1066: trueLVL, Race, Breath, StyleBDA, NPCName, HumanoidTitle, NoTarget,
-- StaticDisplayNPC. Parry/Blocking/Stun are direct character children, as the game reads them (Hitbox.luau:170).
-- ============================================================================
local ClientCtx = rawget(_G, "__ClientCtxNS")
assert(type(ClientCtx) == "table", "[DH_AP] 01_config.lua must load before 05b_esp.lua")

local Players     = ClientCtx.Services.Players
local RunService  = ClientCtx.Services.RunService
local Workspace   = ClientCtx.Services.Workspace
local LocalPlayer = ClientCtx.Services.LocalPlayer
local Cfg         = ClientCtx.Cfg

local HAS_DRAWING = (type(Drawing) == "table" or type(Drawing) == "userdata")
	and pcall(function() return Drawing.new end)
	and type(Drawing.new) == "function"

local COLOR_STAFF       = Color3.fromRGB(255, 75, 255)
local COLOR_PLR_DEMON   = Color3.fromRGB(255, 80, 80)
local COLOR_PLR_HUMAN   = Color3.fromRGB(85, 200, 255)
local COLOR_BOSS        = Color3.fromRGB(255, 205, 65)
local COLOR_NPC_DEMON   = Color3.fromRGB(255, 135, 65)
local COLOR_NPC_HUMAN   = Color3.fromRGB(125, 235, 165)
local COLOR_BLACK       = Color3.fromRGB(0, 0, 0)
local COLOR_SUBTEXT     = Color3.fromRGB(220, 226, 240)

local ESP = {
	Running     = false,
	Supported   = HAS_DRAWING,
	_entries    = {}, -- [model] = { boxOut, box, hpBg, hpFill, topTxt, botTxt, meta }
	_metaTick   = 0,
	ActiveCount = 0,
	VisibleCount = 0,
}

local function makeDrawing(kind, props)
	local ok, obj = pcall(Drawing.new, kind)
	if not ok or not obj then return nil end
	for k, v in pairs(props) do
		pcall(function() obj[k] = v end)
	end
	return obj
end

local function safeRemove(d)
	if d then pcall(function() d:Remove() end) end
end

local function lerpHpColor(frac)
	local f = math.clamp(frac or 0, 0, 1)
	if f >= 0.5 then
		local t = (f - 0.5) * 2
		return Color3.fromRGB(math.floor(255 * (1 - t) + 75 * t), 235, math.floor(65 * (1 - t) + 100 * t))
	else
		local t = f * 2
		return Color3.fromRGB(255, math.floor(65 * (1 - t) + 220 * t), 65)
	end
end

-- Entity classification from the attributes listed above
-- Returns nil if model should be skipped (local player, static display NPC, SiL dummy, dead)
function ESP.classifyModel(model)
	if not model or not model:IsA("Model") or not model.Parent then return nil end
	if model == LocalPlayer.Character then return nil end
	if model:GetAttribute("__DH_SIL_DUMMY") == true then return nil end

	local hum = model:FindFirstChildOfClass("Humanoid")
	local hrp = model:FindFirstChild("HumanoidRootPart")
	if not hum or not hrp or hum.Health <= 0 then return nil end

	local plr = Players:GetPlayerFromCharacter(model)
	if plr then
		local race = tostring(model:GetAttribute("Race") or "")
		local breath = tostring(model:GetAttribute("Breath") or "")
		local bdaObj = model:FindFirstChild("StyleBDALoaded")
		local bda = (bdaObj and bdaObj:IsA("StringValue") and bdaObj.Value ~= "") and bdaObj.Value
			or tostring(model:GetAttribute("StyleBDA") or "")
		local lvl = tonumber(model:GetAttribute("trueLVL"))
		local staffRole = ClientCtx.StaffUserIds and ClientCtx.StaffUserIds[plr.UserId]

		local style = (race == "Demon") and (bda ~= "" and bda or "Demon")
			or (breath ~= "" and breath or (race ~= "" and race or "Player"))
		local tagParts = {}
		if staffRole then tagParts[#tagParts + 1] = "STAFF:" .. tostring(staffRole) end
		if lvl and lvl > 0 then tagParts[#tagParts + 1] = "Lv." .. math.floor(lvl) end
		if style ~= "" then tagParts[#tagParts + 1] = style end

		local color = staffRole and COLOR_STAFF
			or ((race == "Demon") and COLOR_PLR_DEMON or COLOR_PLR_HUMAN)

		return {
			kind     = "player",
			isBoss   = false,
			name     = (plr.DisplayName and plr.DisplayName ~= "") and plr.DisplayName or plr.Name,
			tag      = #tagParts > 0 and ("[" .. table.concat(tagParts, ", ") .. "]") or "",
			color    = color,
			maxDist  = Cfg.espPlayerMaxDist or 1200,
			hum      = hum,
			hrp      = hrp,
			head     = model:FindFirstChild("Head"),
		}
	end

	-- Filter out static quest/shop/decoration NPCs
	if model:GetAttribute("NoTarget") == true
		or model:GetAttribute("StaticDisplayNPC") == true
		or model:GetAttribute("STATIC_NPC") == true then
		return nil
	end

	local race = tostring(model:GetAttribute("Race") or "")
	local npcName = model:GetAttribute("NPCName")
	local title = model:GetAttribute("HumanoidTitle")
	local breath = tostring(model:GetAttribute("Breath") or "")
	local bdaObj = model:FindFirstChild("StyleBDALoaded")
	local bda = (bdaObj and bdaObj:IsA("StringValue") and bdaObj.Value ~= "") and bdaObj.Value
		or tostring(model:GetAttribute("StyleBDA") or "")
	local isBoss = (model:GetAttribute("Boss") == true)
		or (model:GetAttribute("IsBoss") == true)
		or (model:GetAttribute("RaidBoss") == true)
		or (hum.MaxHealth >= 400)

	local labelName = (type(npcName) == "string" and npcName ~= "") and npcName
		or ((type(title) == "string" and title ~= "") and title or model.Name)

	local tagParts = {}
	if isBoss then tagParts[#tagParts + 1] = "BOSS" end
	if bda ~= "" then tagParts[#tagParts + 1] = bda
	elseif breath ~= "" then tagParts[#tagParts + 1] = breath
	elseif race ~= "" then tagParts[#tagParts + 1] = race end

	local color = isBoss and COLOR_BOSS
		or ((race == "Demon") and COLOR_NPC_DEMON or COLOR_NPC_HUMAN)

	return {
		kind     = "npc",
		isBoss   = isBoss,
		name     = labelName,
		tag      = #tagParts > 0 and ("[" .. table.concat(tagParts, ", ") .. "]") or "",
		color    = color,
		maxDist  = isBoss and (Cfg.espPlayerMaxDist or 1200) or (Cfg.espNpcMaxDist or 450),
		hum      = hum,
		hrp      = hrp,
		head     = model:FindFirstChild("Head"),
	}
end

-- Pure 2D screen-space bounding box projection (handles behind-camera rejection & resize/clamping)
-- Returns: visible (bool), x, y, w, h, depth
function ESP.projectBox(cam, hrpPos, headPos)
	if not cam or not hrpPos then return false, 0, 0, 0, 0, 0 end
	local topWorld = (headPos and (headPos + Vector3.new(0, 1.25, 0))) or (hrpPos + Vector3.new(0, 2.85, 0))
	local botWorld = hrpPos - Vector3.new(0, 3.15, 0)

	local topV, topOn = cam:WorldToViewportPoint(topWorld)
	local botV, botOn = cam:WorldToViewportPoint(botWorld)
	if (topV.Z <= 0.5) or (botV.Z <= 0.5) or (not topOn and not botOn) then
		return false, 0, 0, 0, 0, 0
	end

	local h = math.clamp(math.abs(botV.Y - topV.Y), 14, 420)
	local w = math.clamp(h * 0.56, 9, 250)
	local cx = (topV.X + botV.X) * 0.5
	local yTop = math.min(topV.Y, botV.Y)
	return true, math.floor(cx - w * 0.5), math.floor(yTop), math.floor(w), math.floor(h), topV.Z
end

local function setEntryVisible(entry, vis)
	if entry.boxOut then entry.boxOut.Visible = vis end
	if entry.box then entry.box.Visible = vis end
	if entry.hpBg then entry.hpBg.Visible = vis end
	if entry.hpFill then entry.hpFill.Visible = vis end
	if entry.topTxt then entry.topTxt.Visible = vis end
	if entry.botTxt then entry.botTxt.Visible = vis end
end

local function createEntry(model, meta)
	if not HAS_DRAWING then return nil end
	local entry = {
		meta   = meta,
		boxOut = makeDrawing("Square", { Visible = false, Filled = false, Thickness = 3, Color = COLOR_BLACK, Transparency = 0.75 }),
		box    = makeDrawing("Square", { Visible = false, Filled = false, Thickness = 1.2, Color = meta.color, Transparency = 0.95 }),
		hpBg   = makeDrawing("Square", { Visible = false, Filled = true, Thickness = 1, Color = COLOR_BLACK, Transparency = 0.7 }),
		hpFill = makeDrawing("Square", { Visible = false, Filled = true, Thickness = 1, Color = Color3.fromRGB(80, 235, 100), Transparency = 0.95 }),
		topTxt = makeDrawing("Text",   { Visible = false, Size = 13, Center = true, Outline = true, OutlineColor = COLOR_BLACK, Color = meta.color, Font = 2 }),
		botTxt = makeDrawing("Text",   { Visible = false, Size = 12, Center = true, Outline = true, OutlineColor = COLOR_BLACK, Color = COLOR_SUBTEXT, Font = 2 }),
	}
	ESP._entries[model] = entry
	return entry
end

local function destroyEntry(model)
	local entry = ESP._entries[model]
	if not entry then return end
	ESP._entries[model] = nil
	safeRemove(entry.boxOut)
	safeRemove(entry.box)
	safeRemove(entry.hpBg)
	safeRemove(entry.hpFill)
	safeRemove(entry.topTxt)
	safeRemove(entry.botTxt)
end

local function refreshEntries()
	local seen = {}
	local function consider(m)
		if m and m:IsA("Model") and not seen[m] then
			local meta = ESP.classifyModel(m)
			if meta then
				seen[m] = true
				local existing = ESP._entries[m]
				if existing then
					existing.meta = meta
				else
					createEntry(m, meta)
				end
			end
		end
	end

	local live = Workspace:FindFirstChild("Live")
	if live then
		for _, m in ipairs(live:GetChildren()) do
			consider(m)
		end
	end
	-- Fallback scan across Players so Player ESP works even in sub-places/arenas outside Workspace.Live
	for _, plr in ipairs(Players:GetPlayers()) do
		if plr ~= LocalPlayer and plr.Character then
			consider(plr.Character)
		end
	end

	for m in pairs(ESP._entries) do
		if not seen[m] then
			destroyEntry(m)
		end
	end
end

local function stepESP()
	if not ClientCtx.isAlive() or not HAS_DRAWING then return end

	local wantPlayers = Cfg.espPlayers == true
	local wantNpcs    = Cfg.espNpcs == true
	if (not wantPlayers) and (not wantNpcs) then
		ESP.VisibleCount = 0
		for _, entry in pairs(ESP._entries) do
			setEntryVisible(entry, false)
		end
		return
	end

	local now = os.clock()
	if (now - ESP._metaTick) >= 0.65 then
		ESP._metaTick = now
		refreshEntries()
	end

	local cam = Workspace.CurrentCamera
	local myChar = LocalPlayer.Character
	local myHrp = myChar and myChar:FindFirstChild("HumanoidRootPart")
	if not cam or not myHrp then
		ESP.VisibleCount = 0
		for _, entry in pairs(ESP._entries) do setEntryVisible(entry, false) end
		return
	end
	local myPos = myHrp.Position

	local activeN, visN = 0, 0
	for model, entry in pairs(ESP._entries) do
		local meta = entry.meta
		local hrp = meta and meta.hrp
		local hum = meta and meta.hum
		if (not model.Parent) or (not hrp) or (not hrp.Parent) or (not hum) or hum.Health <= 0 then
			destroyEntry(model)
		else
			activeN += 1
			local enabledKind = (meta.kind == "player" and wantPlayers) or (meta.kind == "npc" and wantNpcs)
			local dist = (hrp.Position - myPos).Magnitude
			if (not enabledKind) or dist > (meta.maxDist or 600) then
				setEntryVisible(entry, false)
			else
				local headPos = (meta.head and meta.head.Parent) and meta.head.Position or nil
				local okVis, x, y, w, h = ESP.projectBox(cam, hrp.Position, headPos)
				if not okVis then
					setEntryVisible(entry, false)
				else
					visN += 1
					local col = meta.color
					local hp = math.max(0, hum.Health)
					local maxHp = math.max(1, hum.MaxHealth)
					local hpFrac = math.clamp(hp / maxHp, 0, 1)

					-- 2D Box + outline
					if entry.boxOut then
						entry.boxOut.Position = Vector2.new(x, y)
						entry.boxOut.Size = Vector2.new(w, h)
						entry.boxOut.Visible = true
					end
					if entry.box then
						entry.box.Position = Vector2.new(x, y)
						entry.box.Size = Vector2.new(w, h)
						entry.box.Color = col
						entry.box.Visible = true
					end

					-- Left-side vertical Health Bar
					local barW = 3
					local barX = x - barW - 3
					local fillH = math.max(1, math.floor(h * hpFrac))
					if entry.hpBg then
						entry.hpBg.Position = Vector2.new(barX - 1, y - 1)
						entry.hpBg.Size = Vector2.new(barW + 2, h + 2)
						entry.hpBg.Visible = true
					end
					if entry.hpFill then
						entry.hpFill.Position = Vector2.new(barX, y + (h - fillH))
						entry.hpFill.Size = Vector2.new(barW, fillH)
						entry.hpFill.Color = lerpHpColor(hpFrac)
						entry.hpFill.Visible = true
					end

					-- Live combat state tag (Parry / Block / Guardbreak / Stun)
					local stateTag = ""
					if model:FindFirstChild("Parry") or model:FindFirstChild("PingParry") then
						stateTag = " [PARRY]"
					elseif model:FindFirstChild("Guardbreak") then
						stateTag = " [GB]"
					elseif model:FindFirstChild("Blocking") then
						stateTag = " [BLK]"
					elseif model:FindFirstChild("Stun") then
						stateTag = " [STUN]"
					end

					local cx = x + math.floor(w * 0.5)
					if entry.topTxt then
						local topStr = meta.tag ~= "" and (meta.name .. " " .. meta.tag .. stateTag) or (meta.name .. stateTag)
						entry.topTxt.Text = topStr
						entry.topTxt.Color = col
						entry.topTxt.Position = Vector2.new(cx, y - 16)
						entry.topTxt.Visible = true
					end
					if entry.botTxt then
						entry.botTxt.Text = ("%d/%d HP, %dm"):format(math.floor(hp + 0.5), math.floor(maxHp + 0.5), math.floor(dist + 0.5))
						entry.botTxt.Position = Vector2.new(cx, y + h + 2)
						entry.botTxt.Visible = true
					end
				end
			end
		end
	end

	ESP.ActiveCount = activeN
	ESP.VisibleCount = visN
end

function ESP.start()
	if ESP.Running or not HAS_DRAWING then return end
	ESP.Running = true

	refreshEntries()
	local live = Workspace:FindFirstChild("Live")
	if live then
		ClientCtx.regConn(live.ChildAdded:Connect(function(ch)
			if ClientCtx.isAlive() and ch:IsA("Model") then
				task.delay(0.15, function()
					if ClientCtx.isAlive() and ch.Parent and not ESP._entries[ch] then
						local meta = ESP.classifyModel(ch)
						if meta then createEntry(ch, meta) end
					end
				end)
			end
		end))
		ClientCtx.regConn(live.ChildRemoved:Connect(function(ch)
			destroyEntry(ch)
		end))
	end

	ClientCtx.regConn(RunService.RenderStepped:Connect(stepESP))
	ClientCtx.regCleanup(function()
		ESP.Running = false
		ESP.ActiveCount = 0
		ESP.VisibleCount = 0
		local models = {}
		for m in pairs(ESP._entries) do models[#models + 1] = m end
		for _, m in ipairs(models) do destroyEntry(m) end
	end)
end

ClientCtx.ESP = ESP
end

do -- 05c_movement_farm.lua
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
end

do -- 05d_auto_mission.lua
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
end

do -- 05e_mission_escort.lua
-- ============================================================================
-- FLUFFY (DEMON HUNTER), 05E MISSION ESCORT
-- The villager walks after us, so we lead it along the streets and around dead ends.
-- ============================================================================
do
	local ClientCtx = rawget(_G, "__ClientCtxNS")
	assert(type(ClientCtx) == "table", "[DH_AP] 01_config.lua must load before 05e_mission_escort.lua")

	local Workspace          = ClientCtx.Services.Workspace
	local LocalPlayer        = ClientCtx.Services.LocalPlayer
	local PathfindingService = game:GetService("PathfindingService")
	local AutoMission        = ClientCtx.AutoMission

	local ESCORT_SPEED = 34
	local ESCORT_TETHER = 40
	local FIRST_AMBUSH_WAIT = 400

	local Escort = {}
	local state

	function Escort.reset(now)
		state = {
			waypoints = nil,
			waypointIndex = 1,
			pathAt = 0,
			computing = false,
			-- The villager does not walk before the first ambush is beaten (it came 130 to 284 s into the mission)
			startedAt = nil,
			hasWalked = false,
			lastVipPos = nil,
			lastVipMove = 0,
			bestGoalDistance = math.huge,
			bestGoalAt = now,
			-- A detour is one committed way out of a dead end
			detourDir = nil,
			detourOrigin = nil,
			detourDistance = 55,
			detourUntil = 0,
			lastTurnAt = 0,
			avoidZones = {}, -- { pos, radius, expireAt }
		}
	end
	Escort.reset(os.clock())

	-- Street level only: with roofs, trees and props excluded the escort path stays off the roofs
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
		for _, z in ipairs(state.avoidZones) do
			local r = z.radius or 48
			if now < z.expireAt and (Vector3.new(pos.X - z.pos.X, 0, pos.Z - z.pos.Z)).Magnitude < r then
				return true
			end
		end
		return false
	end

	-- True when a step enters an avoid zone or goes deeper into one; walking out is fine
	local function isMovingIntoAvoidZone(fromPos, toPos, now)
		for _, z in ipairs(state.avoidZones) do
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
		for _, z in ipairs(state.avoidZones) do
			if (Vector3.new(pos.X - z.pos.X, 0, pos.Z - z.pos.Z)).Magnitude < 25 then
				z.expireAt = math.max(z.expireAt, now + ttl)
				z.radius = math.max(z.radius or 48, radius)
				return
			end
		end
		state.avoidZones[#state.avoidZones + 1] = {
			pos = pos,
			radius = radius,
			expireAt = now + ttl,
		}
		if #state.avoidZones > 14 then
			table.remove(state.avoidZones, 1)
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

	-- Looks in 12 directions for the most open street, including side streets that open around a corner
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
				-- An alley that opens into a side street scores higher,
				-- but not above a road that is already wide open (clearDist >= 36)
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
				-- Roads toward the goal score higher the more open they are
				if clearDist >= 24 then
					score += dir:Dot(goalDir) * 18.0
				elseif clearDist >= 16 then
					score += dir:Dot(goalDir) * 8.0
				end
				-- Turning back down the alley we came from scores lower
				if prevDir and dir:Dot(-prevDir) > 0.55 then
					score -= 45.0
				end
				-- Going deeper into a known dead end scores much lower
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

	-- Plans the escort route in the background: no jumping, no buildings, and every segment is checked
	-- with a raycast because the navmesh ignores some walls
	local function requestEscortPathAsync(fromPos, areaPos, myChar, vipModel, now)
		if state.computing then return end
		if (now - state.pathAt) < 2.2 then return end
		local planned = state -- a new mission replaces it
		state.computing = true
		state.pathAt = now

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
					local path = PathfindingService:CreatePath({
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
									-- The first 8 segments must not cross walls the navmesh does not know (Cube.006 in Tokyo)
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
			planned.computing = false
			if ok and type(wps) == "table" and #wps > 0 then
				planned.waypoints = wps
				planned.waypointIndex = 1
			end
		end)
	end

	local function flatVector(from, to)
		return Vector3.new(to.X - from.X, 0, to.Z - from.Z)
	end

	local function escortGoal(markers)
		for _, marker in ipairs(markers) do
			if marker.kind == "Area" then return marker.pos end
		end
		return nil
	end

	local function clearDetour()
		state.detourDir = nil
		state.detourOrigin = nil
		state.detourUntil = 0
		state.waypoints = nil
		state.pathAt = 0
	end

	-- Marks a spot as a dead end and commits to one way out, so the VIP does not turn around every frame.
	local function startDetour(frame, vipPos, goal, avoid, radius, distance, duration)
		addAvoidZone(avoid, radius, 120, frame.now)
		local dir = pickBestEscapeDirection(vipPos, goal, frame.char, frame.vip, frame.now, state.detourDir)
		if not dir then return end
		state.detourDir = dir
		state.detourOrigin = vipPos
		state.detourDistance = distance
		state.detourUntil = frame.now + duration
		state.waypoints = nil
		state.pathAt = 0
	end

	-- Starts a detour when the VIP stands still, or keeps moving without getting closer.
	local function trackVipProgress(frame, vipPos, goal, goalDistance)
		local now = frame.now
		if not state.lastVipPos then
			state.startedAt = now
			state.lastVipPos = vipPos
			state.lastVipMove = now
			state.bestGoalDistance = goalDistance
			state.bestGoalAt = now
			return
		end
		if (vipPos - state.lastVipPos).Magnitude >= 3.5 then
			state.lastVipPos = vipPos
			state.lastVipMove = now
			state.hasWalked = true
		end
		if not state.hasWalked and now - state.startedAt < FIRST_AMBUSH_WAIT then return end
		if goalDistance > 0 and goalDistance < state.bestGoalDistance - 10 then
			state.bestGoalDistance = goalDistance
			state.bestGoalAt = now
		end

		local standing = now - state.lastVipMove >= 3.5
		local circling = not state.detourDir and goalDistance > 25 and now - state.bestGoalAt >= 7.5
		if (standing or circling) and (frame.pos - vipPos).Magnitude <= 30 then
			if circling then
				startDetour(frame, vipPos, goal, vipPos, 56, 85, 9)
			else
				startDetour(frame, vipPos, goal, vipPos, 44, 55, 6)
			end
			state.lastVipPos = vipPos
			state.lastVipMove = now
			state.bestGoalDistance = goalDistance
			state.bestGoalAt = now
		end
	end

	local function pointAlong(from, dir, distance)
		return Vector3.new(from.X + dir.X * distance, from.Y, from.Z + dir.Z * distance)
	end

	-- As far ahead as the street allows, staying short of the wall.
	local function leadAlong(frame, vipPos, dir, reach)
		local clear = measureStreetClearance(vipPos, dir, reach, frame.char, frame.vip)
		return pointAlong(vipPos, dir, math.clamp(clear - 2.2, 3.5, 12)), clear
	end

	-- A side street that is open and, while the way ahead is still open, leads more toward the goal.
	local function pickSideStreet(frame, vipPos, dir, goalDir, clearAhead)
		local bestDir, bestScore = nil, -math.huge
		for _, side in ipairs({ Vector3.new(-dir.Z, 0, dir.X), Vector3.new(dir.Z, 0, -dir.X) }) do
			local clear, walkable = measureStreetClearance(vipPos, side, 28, frame.char, frame.vip)
			local toward = goalDir and side:Dot(goalDir) or 0
			local better = clearAhead < 12 or toward > (goalDir and dir:Dot(goalDir) or 0) + 0.15
			if walkable and clear >= 18 and better and not isMovingIntoAvoidZone(vipPos, vipPos + side * 16, frame.now) then
				local score = clear + toward * 22
				if score > bestScore then bestDir, bestScore = side, score end
			end
		end
		return bestDir
	end

	local function detourLead(frame, vipPos, goal)
		local now = frame.now
		local dir = state.detourDir
		local lead, clear = leadAlong(frame, vipPos, dir, 18)
		local walked = state.detourOrigin and (vipPos - state.detourOrigin).Magnitude or 0
		if clear < 9.5 or (walked >= 8 and now - state.lastTurnAt >= 1.8) then
			local toGoal = goal and flatVector(vipPos, goal)
			local side = pickSideStreet(frame, vipPos, dir, toGoal and toGoal.Magnitude > 5 and toGoal.Unit or nil, clear)
			if side then
				state.detourDir = side
				state.detourOrigin = vipPos
				state.lastTurnAt = now
				state.detourUntil = math.max(state.detourUntil, now + 5.5)
				dir = side
				lead, clear = leadAlong(frame, vipPos, dir, 18)
			end
		end
		if clear >= 5.5 then return lead end

		-- Facing a wall
		addAvoidZone(vipPos + dir * 8, 36, 90, now)
		local fresh = pickBestEscapeDirection(vipPos, goal, frame.char, frame.vip, now, dir)
		if fresh then
			state.detourDir = fresh
			state.detourOrigin = vipPos
		end
		return pointAlong(vipPos, fresh or dir, 10)
	end

	-- The first waypoint far enough ahead of the VIP to keep it walking.
	local function nextEscortWaypoint(vipPos)
		local points = state.waypoints
		if type(points) ~= "table" or #points == 0 then return nil end
		while state.waypointIndex < #points and (points[state.waypointIndex] - vipPos).Magnitude < 9 do
			state.waypointIndex += 1
		end
		local chosen = points[#points]
		for i = state.waypointIndex, #points do
			if (points[i] - vipPos).Magnitude >= 10 then
				chosen = points[i]
				break
			end
		end
		local offset = chosen - vipPos
		return offset.Magnitude > 14 and vipPos + offset.Unit * 14 or chosen
	end

	local function pathLead(frame, vipPos, goal, goalDistance)
		if not goal then return nextEscortWaypoint(vipPos) or vipPos end
		if goalDistance > 12 then
			requestEscortPathAsync(vipPos, goal, frame.char, frame.vip, frame.now)
			local toGoal = flatVector(vipPos, goal).Unit
			AutoMission.requestStreamIfFar(vipPos + toGoal * math.min(goalDistance, 180), frame.pos, frame.now)
		end
		if goalDistance <= 14 then return goal end

		local point = nextEscortWaypoint(vipPos) or pointAlong(vipPos, flatVector(vipPos, goal).Unit, 10)
		if hasClearStreetLOS(vipPos, point, frame.char, frame.vip) and not isPosInAvoidZones(point, frame.now) then
			return point
		end
		startDetour(frame, vipPos, goal, point, 48, 65, 7.5)
		if not state.detourDir then return point end
		return (leadAlong(frame, vipPos, state.detourDir, 16))
	end

	local function walkAhead(frame, vipPos, lead)
		local hrp = frame.hrp
		local stand = Vector3.new(lead.X, math.min(lead.Y, vipPos.Y + 4) + 2.2, lead.Z)
		local offset = stand - frame.pos
		local budget = ClientCtx.Nav.stepBudget(hrp, frame.dt, ESCORT_SPEED)
		AutoMission._needNoclip = false
		hrp.AssemblyLinearVelocity = Vector3.zero
		hrp.AssemblyAngularVelocity = Vector3.zero
		if offset.Magnitude <= 2 or ClientCtx.Nav.isPaused() then return end
		local position = frame.pos + offset.Unit * math.min(offset.Magnitude, budget)
		local flat = Vector3.new(offset.X, 0, offset.Z)
		hrp.CFrame = flat.Magnitude > 0.05 and CFrame.lookAt(position, position + flat.Unit) or CFrame.new(position)
		ClientCtx.Nav.noteCommand(hrp)
	end

	function Escort.step(frame)
		local now, vipPos = frame.now, frame.vipRoot.Position
		local goal = escortGoal(frame.markers)
		local goalDistance = goal and flatVector(vipPos, goal).Magnitude or 0

		for i = #state.avoidZones, 1, -1 do
			if now >= state.avoidZones[i].expireAt then
				table.remove(state.avoidZones, i)
			end
		end
		trackVipProgress(frame, vipPos, goal, goalDistance)
		if state.detourDir and state.detourOrigin then
			local escaped = (vipPos - state.detourOrigin).Magnitude
			if now >= state.detourUntil or escaped >= (state.detourDistance or 55) then
				clearDetour()
				state.bestGoalDistance = goalDistance
				state.bestGoalAt = now
			end
		end

		local detouring = state.detourDir ~= nil
		local lead = detouring and detourLead(frame, vipPos, goal) or pathLead(frame, vipPos, goal, goalDistance)
		if (frame.pos - vipPos).Magnitude > ESCORT_TETHER then
			AutoMission.moveToPosition(frame.hrp, vipPos, frame.dt, true, 2.5)
		else
			walkAhead(frame, vipPos, lead)
		end

		if not state.hasWalked then
			AutoMission.setMissionStatus(frame, "Escort", "Waiting for the first ambush")
			return
		end
		local vipHum = frame.vip:FindFirstChildOfClass("Humanoid")
		AutoMission.setMissionStatus(frame, detouring and "EscortDetour" or "Escort", "%s VIP (HP %d, %dst to goal)",
			detouring and "Finding a way around with" or "Escorting",
			vipHum and math.floor(vipHum.Health) or 0, math.floor(goalDistance))
	end

	ClientCtx.MissionEscort = Escort
end
end

do -- 06_ui_lifecycle.lua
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
end
