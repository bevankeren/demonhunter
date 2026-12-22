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
