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

function Cal.lungeCount()
	local n = 0
	for _ in pairs(lunges) do n += 1 end
	return n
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
