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
