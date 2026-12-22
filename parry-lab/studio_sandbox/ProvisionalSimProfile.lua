-- PROVISIONAL - NOT VERIFIED
-- The only door through which unproven numbers enter the simulation. Nothing here is written back to
-- 03_anim_catalog.lua, and nothing here may be shipped as a game constant.
--
-- basis: "verified-code"  literal in the dump and used by client code (still not proof of a server rule)
--        "declared"       literal in Components.luau; nothing shows the server uses it
--        "project-claim"  number from this repo's src/01_config.lua, labelled "measured" there, for ANOTHER place
--                         (PlaceId 14220581261, PV1869; the dump is PlaceId 11641576792). Not reproduced here.
--        "assumption"     no source at all; needed to run
--        "SYNTHETIC"      invented test input, not a claim about the game

local Provisional = {}

local CONFIG = "src/01_config.lua"

Provisional.values = {
	{ "inputModel", "tap_window", "project-claim", CONFIG .. " (Physics)", "Block is a toggle; one press opens the parry window and raises the guard, the next lowers it" },
	{ "parryWindowSec", 0.24, "project-claim", CONFIG .. " (Physics)", "claimed range 0.231-0.295" },
	{ "startupDelaySec", 0, "assumption", nil, "the parry opens the moment the press is processed" },
	{ "whiffCooldownSec", 1.02, "project-claim", CONFIG .. " (Physics.parryCooldown)", "claimed range 0.95-1.15, counted from the press" },
	{ "resetCdOnSuccess", false, "assumption", nil, "swept true / false on the multi-hit fixtures" },
	{ "multiHitDefault", "reparry_each", "assumption", nil, "the stricter reading; single_parry_chain is swept" },
	{ "windowConsumedOnHit", false, "assumption", nil, "one open window answers every hit inside it; true is swept" },
	{ "facingRule", "any", "project-claim", "src/04_hitbox_trajectory.lua:60", "front_cone is swept as SYNTHETIC" },
	{ "dodgeIFrameSec", 0.29, "project-claim", CONFIG .. " (Physics)", "claimed ~0.294" },
	{ "dodgeCooldownSec", 0.8, "verified-code", "ReplicatedStorage/Assets/Misc/MovementController/Dash.luau:513", "client gate, from the END of the dash" },
	{ "dodgeLengthSec", 0.35, "verified-code", "ReplicatedStorage/Assets/Misc/MovementController/init.luau:8", "dash length; so 1.15 s press to press" },
	{ "hitAuthority", "server_hit", "assumption", nil, "damage runs only on the server (Info/Combat.luau:259), but LocalHitbox.luau:49 lets a client report targets" },
	{ "lateGraceSec", 0, "assumption", nil, "0.033 is swept; its meaning (hit waits, or window stretches) is unknown" },
	{ "leadSec", 0, "assumption", nil, "no extra delay between deciding and sending" },
}

Provisional.assumptions = {
	"component declared.windupSec == time from swing start to server hit (declared)",
	"component hitbox: Ball centred on the attacker's root. Default of Hitbox.luau:12 and LocalHitbox.luau:21, not stated per component",
	"a component swing is one hit test; LocalHitbox.luau can sweep for 0.5 s, polled every 0.1 s (covered by a SYNTHETIC fixture)",
	"weapon scale 1.0 for the 7 weapons with no declared multiplier",
	"VFX visual delay == impact time, and every numeric delay is a possible impact on its own",
	"VFX packets carry no hit volume, so channel B uses a SYNTHETIC 12-stud ball",
	"the telegraph is timed from its arrival (anchor = receipt); swings start when the server says so",
	"defender body = R6 part boxes; rig.type is nil in the catalog",
	"flags that are nil are treated as an ordinary parryable hit",
	"a dodge protects by i-frames only; the 19 studs of dash travel are not simulated",
	"lowering the guard also ends the parry window (the harsher reading)",
	"a block counts as defended although its damage reduction is unknown",
	"uplink and downlink are each half of the round trip unless a case says otherwise",
}

-- R6 rest pose, relative to HumanoidRootPart
function Provisional.bodyParts()
	return {
		{ offset = CFrame.new(0, 0, 0), size = Vector3.new(2, 2, 1) },
		{ offset = CFrame.new(-1.5, 0, 0), size = Vector3.new(1, 2, 1) },
		{ offset = CFrame.new(1.5, 0, 0), size = Vector3.new(1, 2, 1) },
		{ offset = CFrame.new(-0.5, -2, 0), size = Vector3.new(1, 2, 1) },
		{ offset = CFrame.new(0.5, -2, 0), size = Vector3.new(1, 2, 1) },
		{ offset = CFrame.new(0, 1.5, 0), size = Vector3.new(2, 1, 1) },
	}
end

function Provisional.profile(overrides)
	local profile = { rig = { walkSpeed = 16, parts = Provisional.bodyParts() } }
	for _, row in ipairs(Provisional.values) do
		profile[row[1]] = row[2]
	end
	for key, value in pairs(overrides or {}) do
		profile[key] = value
	end
	return profile
end

-- Copies a catalog component and fills timing from `declared`. The catalog entry itself is left alone.
function Provisional.component(entry, hitboxOverrides)
	local size = entry.hitbox.size
	local hitbox = { size = Vector3.new(size.x, size.y, size.z) }
	for key, value in pairs(hitboxOverrides or {}) do
		hitbox[key] = value
	end
	return {
		moveId = entry.moveId,
		kind = entry.kind,
		flags = entry.flags,
		overrides = entry.overrides,
		timing = { hitTimesSec = { entry.declared.windupSec.value }, recoverySec = entry.declared.endLagSec.value },
		hitbox = hitbox,
	}
end

function Provisional.vfx(entry, delay)
	return {
		moveId = entry.moveId,
		kind = entry.kind,
		flags = entry.flags,
		overrides = entry.overrides,
		timing = { hitTimesSec = { delay } },
		hitbox = { size = Vector3.new(12, 12, 12) },
	}
end

-- SYNTHETIC TEST CASE factory: the catalog has no value for these fields.
function Provisional.synthetic(id, fields)
	return {
		moveId = "SYNTHETIC TEST CASE/" .. id,
		kind = fields.kind or "melee",
		flags = fields.flags or {},
		overrides = fields.overrides or {},
		timing = fields.timing or { hitTimesSec = fields.hits or { 0.5 } },
		hitbox = { size = fields.size or Vector3.new(12, 12, 12), shape = fields.shape, offset = fields.offset },
	}
end

-- weapon scale -> weapons it stands for. Axe and Flail drops to 1.6 when the technique contains a sweep.
Provisional.scales = {
	{ scale = 0.8, basis = "verified-code", weapons = "Tanto", source = "Info/Weapons.luau:22" },
	{ scale = 1.0, basis = "assumption", weapons = "Bokken, Dual Chained Cleavers, Dual Katanas, Katana, Naginata, Stinger Katana, Tanto and Shotgun" },
	{ scale = 1.6, basis = "verified-code", weapons = "Axe and Flail (sweeps)", source = "Info/Weapons.luau:67", sweepsOnly = true },
	{ scale = 1.7, basis = "verified-code", weapons = "Whip Blade; Axe and Flail (no sweep)", source = "Info/Weapons.luau:71, :90" },
}

return Provisional
