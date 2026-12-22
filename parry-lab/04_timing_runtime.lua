-- Defense decision core. Pure: no clock, no services, no instances. Uses only math, table, Vector3 and CFrame.
--
--   local state = Runtime.new()
--   local actions = Runtime.step(state, ctx)            -- once per frame
--   if Runtime.authorize(action, ctx) then send(action) else Runtime.abort(state, action) end
--
-- ctx = {
--   now, rttSec, epoch,                 -- seconds, seconds, any value that changes on respawn / re-execution
--   selfCFrame, selfVelocity,
--   guardUp,                            -- optional: observed Blocking state, repairs a lost toggle press
--   lowPosture,                         -- optional: true when a block could break the guard; spends the dodge first
--   profile,                            -- Catalog.Profile shape
--   catalog,                            -- moveId -> entry (Catalog.Moves.entries shape)
--   threats = { {
--     token, epoch, moveId, startedAt,
--     anchor = "receipt" | "server",    -- was startedAt taken when the telegraph arrived, or stamped by the server?
--     attackerCFrame, attackerVelocity, cancelled, scale,
--     projectile = { position, velocity, gravity, radius, launchedAt, expiresAt },   -- live observation, optional
--   } },
-- }
--
-- There is no scheduler. Every plan is recomputed each frame from the threats that are live in that frame, so a
-- cancelled, expired or replaced threat has nothing left to fire. authorize() closes the gap between decide and send.
--
-- All impact times below are "effective" times: the instant, on the local clock, at which the judge of the hit
-- compares it with our guard. An input sent at t takes effect at t + lead.

local Runtime = {}

local EPS = 1e-6
local HUGE = math.huge
local NO_PARTS = {}

function Runtime.new()
	return {
		epoch = nil,
		lastNow = nil,
		windows = {}, -- { kind, open, close, token } in effective time
		done = {}, -- token -> { [hitIndex] = "defended" | "undefended" | "missed" }
		expected = {}, -- token -> { [hitIndex] = predicted contact time }
		chained = {}, -- token -> true once a parry has answered a single_parry_chain move
		parryReadyAt = -HUGE, -- effective time
		dodgeReadyAt = -HUGE, -- local time; the dash gate is client side
		guardUp = false,
		guardFrom = HUGE,
		holdMin = -HUGE,
		holdMax = -HUGE,
		lastGuardInputAt = -HUGE,
		faceHold = nil, -- { at, towards, token, hit }: keep facing the hit a parry or block answers until it has landed
		notes = {}, -- token -> why nothing is being done about it
	}
end

---------------------------------------------------------------------------------------------------
-- latency
---------------------------------------------------------------------------------------------------

-- lead:  how long after we send it an input takes effect
-- shift: added to startedAt + hitTime to land on the effective timeline
function Runtime.latency(authority, anchor, rttSec)
	local oneWay = rttSec * 0.5
	if authority == "client_hit" then
		return 0, anchor == "server" and oneWay or 0
	end
	local shift = anchor == "server" and 0 or -oneWay
	if authority == "server_backtrack" then
		shift = shift - oneWay
	end
	return oneWay, shift
end

---------------------------------------------------------------------------------------------------
-- geometry, in the hitbox's own space
---------------------------------------------------------------------------------------------------

local function clamp(x, limit)
	return x < -limit and -limit or (x > limit and limit or x)
end

-- Separating-axis test between the hitbox box (axis aligned here) and the target part.
local function boxTouches(hx, hy, hz, p, a, half)
	local e = { half.X, half.Y, half.Z }
	local h = { hx, hy, hz }
	local d = { p.X, p.Y, p.Z }
	local r = { { a[1].X, a[2].X, a[3].X }, { a[1].Y, a[2].Y, a[3].Y }, { a[1].Z, a[2].Z, a[3].Z } }
	for i = 1, 3 do
		local reach = h[i]
		for j = 1, 3 do
			reach = reach + e[j] * math.abs(r[i][j])
		end
		if math.abs(d[i]) > reach then
			return false
		end
	end
	for j = 1, 3 do
		local reach, along = e[j], 0
		for i = 1, 3 do
			reach = reach + h[i] * math.abs(r[i][j])
			along = along + d[i] * r[i][j]
		end
		if math.abs(along) > reach then
			return false
		end
	end
	for i = 1, 3 do
		local i1, i2 = i % 3 + 1, (i + 1) % 3 + 1
		for j = 1, 3 do
			local j1, j2 = j % 3 + 1, (j + 1) % 3 + 1
			local reach = h[i1] * math.abs(r[i2][j]) + h[i2] * math.abs(r[i1][j]) + e[j1] * math.abs(r[i][j2]) + e[j2] * math.abs(r[i][j1])
			if math.abs(d[i2] * r[i1][j] - d[i1] * r[i2][j]) > reach + EPS then
				return false
			end
		end
	end
	return true
end

-- Hitbox.luau:60-77. The half-extent + target-radius check is only its prefilter; the hit itself is the
-- convex overlap that follows (CastPart), so both steps are needed to agree with it.
-- shortcut: a non-uniform Ball is treated as a sphere of its largest half-extent; every catalogued size is
-- uniform. Upgrade when an entry with an ellipsoid appears.
function Runtime.hitboxTouches(hitboxCFrame, size, shape, partCFrame, partSize)
	local p = hitboxCFrame:PointToObjectSpace(partCFrame.Position)
	local pad = partSize.Magnitude / 2 + 0.01
	local hx, hy, hz = size.X / 2, size.Y / 2, size.Z / 2
	if math.abs(p.X) > hx + pad or math.abs(p.Y) > hy + pad or math.abs(p.Z) > hz + pad then
		return false
	end

	local half = partSize * 0.5
	local axes = {
		hitboxCFrame:VectorToObjectSpace(partCFrame.RightVector),
		hitboxCFrame:VectorToObjectSpace(partCFrame.UpVector),
		hitboxCFrame:VectorToObjectSpace(partCFrame.LookVector),
	}
	if shape == "Block" then
		return boxTouches(hx, hy, hz, p, axes, half)
	end
	local radius = math.max(hx, hy, hz)
	local nearest = p
		- axes[1] * clamp(p:Dot(axes[1]), half.X)
		- axes[2] * clamp(p:Dot(axes[2]), half.Y)
		- axes[3] * clamp(p:Dot(axes[3]), half.Z)
	return nearest.Magnitude <= radius
end

local function bodyTouched(hitboxCFrame, size, shape, rootCFrame, parts)
	for i = 1, #parts do
		local part = parts[i]
		if Runtime.hitboxTouches(hitboxCFrame, size, shape, rootCFrame * part.offset, part.size) then
			return true
		end
	end
	return false
end

local function facingOk(profile, selfCFrame, towards)
	if profile.facingRule ~= "front_cone" then
		return true
	end
	local look = selfCFrame.LookVector
	local dx, dz = towards.X - selfCFrame.Position.X, towards.Z - selfCFrame.Position.Z
	local flat = math.sqrt(dx * dx + dz * dz) * math.sqrt(look.X * look.X + look.Z * look.Z)
	if flat < EPS then
		return true
	end
	return (look.X * dx + look.Z * dz) / flat >= math.cos(math.rad(profile.facingAngleDeg * 0.5))
end

---------------------------------------------------------------------------------------------------
-- first contact
---------------------------------------------------------------------------------------------------

-- What we see of the attacker is one trip old and what the judge sees of us is one trip old, so the two
-- bodies are extrapolated by different amounts.
local function posesAt(threat, ctx, lead, at)
	local ahead = at - ctx.now
	return threat.attackerCFrame + threat.attackerVelocity * (ahead + lead), ctx.selfCFrame + ctx.selfVelocity * (ahead - lead)
end

-- A swing is swept: it lands on the first poll inside [start, start + activeSec] that touches us. Polls we can no
-- longer answer are skipped; whether one of them landed is settled from the last prediction (see collectHits).
local function meleeContact(threat, move, startAt, ctx, lead, parts)
	local hitbox, timing = move.hitbox, move.timing
	local size = hitbox.size * (threat.scale or 1)
	local active, poll = timing.activeSec or 0, timing.pollSec or 0
	local polls = (active > 0 and poll > 0) and math.floor(active / poll + EPS) or 0
	for k = 0, polls do
		local at = startAt + k * poll
		if at > ctx.now + lead + EPS then
			local attacker, body = posesAt(threat, ctx, lead, at)
			local frame = hitbox.offset and attacker * hitbox.offset or attacker
			if bodyTouched(frame, size, hitbox.shape, body, parts) then
				return at
			end
		end
	end
	return nil, startAt + polls * poll
end

-- First entry of the projectile volume into the body, never the end of its range.
local function projectileContact(threat, ctx, lead, shift, parts)
	local shot = threat.projectile
	local relative = shot.velocity - ctx.selfVelocity
	local speed = relative.Magnitude
	local size = Vector3.new(2, 2, 2) * shot.radius
	-- shortcut: contacts shorter than half the volume can be stepped over; use a swept solve if thin shots matter
	local step = math.max(shot.radius, 0.25) * 0.5 / math.max(speed, 1)
	local first = math.max(ctx.now + lead, shot.launchedAt + shift)
	local last = shot.expiresAt + shift

	local function touches(at)
		local flown = at - ctx.now + lead
		local centre = shot.position + shot.velocity * flown
		if shot.gravity then
			centre = centre + shot.gravity * (0.5 * flown * flown)
		end
		return bodyTouched(CFrame.new(centre), size, "Ball", ctx.selfCFrame + ctx.selfVelocity * (at - ctx.now - lead), parts)
	end

	local previous, at = first, first
	while true do
		if touches(at) then
			for _ = 1, 20 do
				local middle = (previous + at) * 0.5
				if touches(middle) then
					at = middle
				else
					previous = middle
				end
			end
			return at
		end
		if at >= last then
			return nil, last
		end
		previous, at = at, math.min(at + step, last)
	end
end

---------------------------------------------------------------------------------------------------
-- routing
---------------------------------------------------------------------------------------------------

local ROUTES = {
	open = { "parry", "block", "dodge" },
	openLowPosture = { "parry", "dodge", "block" },
	noParry = { "dodge", "block" },
	noBlock = { "dodge", "parry" },
	dodgeOnly = { "dodge" },
}

-- nil flags are not false flags, but the only usable default for an unknown move is the ordinary answer.
-- An ordinary hit is blocked rather than dodged: the dash has the longest cooldown and is the only answer
-- to an unblockable that may not be visible yet. Low posture flips that, since a block could break the guard.
local function routesFor(flags, lowPosture)
	if flags.dodgeOnly or (flags.unblockable and flags.unparryable) then
		return ROUTES.dodgeOnly
	elseif flags.unblockable then
		return ROUTES.noBlock
	elseif flags.unparryable then
		return flags.guardbreak and ROUTES.dodgeOnly or ROUTES.noParry
	end
	return lowPosture and ROUTES.openLowPosture or ROUTES.open
end

local function allows(hit, kind)
	for _, route in ipairs(hit.routes) do
		if route == kind then
			return true
		end
	end
	return false
end

local function beatsLateEdge(open, impactAt)
	return open < impactAt - EPS
end

local function covers(window, hit, profile)
	if window.kind == "parry" and profile.windowConsumedOnHit and not (window.token == hit.token and window.hit == hit.index) then
		return false
	end
	return allows(hit, window.kind) and beatsLateEdge(window.open, hit.at) and hit.at + hit.grace < window.close
end

---------------------------------------------------------------------------------------------------
-- step
---------------------------------------------------------------------------------------------------

local function slot(memory, token)
	local entry = memory[token]
	if not entry then
		entry = {}
		memory[token] = entry
	end
	return entry
end

-- Judges a predicted contact whose moment has passed. Telemetry only: either way it is over.
local function verdictFor(state, hit, profile)
	for _, window in ipairs(state.windows) do
		if covers(window, hit, profile) then
			return "defended"
		end
	end
	return state.guardUp and allows(hit, "block") and state.guardFrom < hit.at and "defended" or "undefended"
end

local function collectHits(state, ctx, lead)
	local profile = ctx.profile
	local parts = profile.rig and profile.rig.parts or NO_PARTS
	local hits, live = {}, {}

	for _, threat in ipairs(ctx.threats) do
		live[threat.token] = true
		local move = ctx.catalog[threat.moveId]
		local note
		if threat.epoch ~= ctx.epoch then
			note = "stale epoch"
		elseif threat.cancelled then
			note = "cancelled"
		elseif not move then
			note = "move not in catalog"
		elseif move.flags.zeroDamage or move.kind == "nonDamage" then
			note = "deals no damage"
		elseif not threat.projectile and not move.timing.hitTimesSec then
			note = "timing.hitTimesSec is nil"
		elseif not threat.projectile and not move.hitbox.size then
			note = "hitbox.size is nil"
		elseif #parts == 0 then
			note = "profile.rig.parts is nil"
		end

		if not note then
			local _, shift = Runtime.latency(profile.hitAuthority, threat.anchor, ctx.rttSec)
			local mode = move.overrides.multiHitMode or profile.multiHitDefault
			local done, expected = slot(state.done, threat.token), slot(state.expected, threat.token)
			local times = threat.projectile and { 0 } or move.timing.hitTimesSec
			for index = 1, #times do
				if state.chained[threat.token] and mode == "single_parry_chain" then
					note = "answered by an earlier parry"
					break
				end
				if not done[index] then
					local hit = {
						token = threat.token,
						index = index,
						grace = profile.lateGraceSec or 0,
						routes = routesFor(move.flags, ctx.lowPosture),
						chain = mode == "single_parry_chain",
						order = #hits + 1,
					}
					local at, over
					if expected[index] and expected[index] <= ctx.now + lead + EPS then
						hit.at = expected[index]
						done[index] = verdictFor(state, hit, profile)
					elseif threat.projectile then
						at, over = projectileContact(threat, ctx, lead, shift, parts)
					else
						at, over = meleeContact(threat, move, threat.startedAt + shift + times[index], ctx, lead, parts)
					end
					if at and at > ctx.now + lead + EPS then
						expected[index] = at
						hit.at = at
						hit.from = threat.attackerCFrame.Position + threat.attackerVelocity * (at - ctx.now + lead)
						hits[#hits + 1] = hit
					elseif not done[index] then
						expected[index] = nil
						if at or over <= ctx.now + lead + EPS then
							done[index] = at and "undefended" or "missed"
						else
							note = "outside the hitbox"
						end
					end
				end
			end
		end
		state.notes[threat.token] = note
	end

	for _, memory in ipairs({ state.done, state.expected, state.chained, state.notes }) do
		for token in pairs(memory) do
			if not live[token] then
				memory[token] = nil
			end
		end
	end

	table.sort(hits, function(a, b)
		if a.at ~= b.at then
			return a.at < b.at
		end
		return a.order < b.order
	end)
	return hits
end

-- Can one facing answer both? Either we already face both, or turning to the first also faces the second.
local function sharesFacing(profile, selfCFrame, first, second)
	if profile.facingRule ~= "front_cone" then
		return true
	end
	if facingOk(profile, selfCFrame, first) then
		return facingOk(profile, selfCFrame, second)
	end
	local a, b = first - selfCFrame.Position, second - selfCFrame.Position
	local flat = math.sqrt((a.X * a.X + a.Z * a.Z) * (b.X * b.X + b.Z * b.Z))
	return flat < EPS or (a.X * b.X + a.Z * b.Z) / flat >= math.cos(math.rad(profile.facingAngleDeg * 0.5))
end

-- Hits that one window can answer together, starting from `head`. The window is centred on the group.
local function groupFor(kind, head, pending, from, length, slack, profile, ctx)
	local group = { head }
	if kind == "parry" and profile.windowConsumedOnHit then
		return group
	end
	for i = from + 1, #pending do
		local hit = pending[i]
		if hit.at + hit.grace - head.at > length - 2 * slack then
			break
		end
		local together = kind ~= "parry" or sharesFacing(profile, ctx.selfCFrame, head.from, hit.from)
		if not hit.held and allows(hit, kind) and together then
			group[#group + 1] = hit
		end
	end
	return group
end

function Runtime.step(state, ctx)
	local profile, now = ctx.profile, ctx.now
	local actions = {}

	if state.epoch ~= ctx.epoch then
		local lastNow = state.lastNow
		for key, value in pairs(Runtime.new()) do
			state[key] = value
		end
		state.epoch, state.lastNow = ctx.epoch, lastNow
	end
	local tick = state.lastNow and math.max(now - state.lastNow, 0) or 0
	state.lastNow = now

	if not profile.hitAuthority then
		for _, threat in ipairs(ctx.threats) do
			state.notes[threat.token] = "profile.hitAuthority is nil"
		end
		return actions
	end
	local lead = (Runtime.latency(profile.hitAuthority, "server", ctx.rttSec)) + (profile.leadSec or 0)

	-- Block is a toggle: one lost or refused press inverts every later one, so trust an observation once
	-- nothing of ours can still be in flight.
	if ctx.guardUp ~= nil and ctx.guardUp ~= state.guardUp and now - state.lastGuardInputAt > ctx.rttSec + 2 * tick then
		state.guardUp = ctx.guardUp
		state.guardFrom = ctx.guardUp and now or HUGE
	end

	for i = #state.windows, 1, -1 do
		if state.windows[i].close < now + lead - 1 then
			table.remove(state.windows, i)
		end
	end

	local function send(kind, hit, undo)
		local action = { kind = kind, token = hit and hit.token, hit = hit and hit.index, epoch = ctx.epoch, at = now, undo = undo }
		actions[#actions + 1] = action
		return action
	end
	-- One facing per frame, owned by the earliest hit that needs it. Returns whether `hit` is faced already, and
	-- whether this hit owns the facing (so waiting for the turn can pay off).
	local facingOwned = profile.facingRule ~= "front_cone"
	-- The judge checks facing from where we stand when the hit is judged (posesAt), not from here. A turn is a fixed
	-- direction, so aim it at the attacker as seen from that spot; at point blank a strafe swings the angle fast.
	local function aim(from, at)
		local shift = ctx.selfVelocity * math.max(at - now - lead, 0)
		return facingOk(profile, ctx.selfCFrame + shift, from), from - shift
	end
	local function face(hit)
		local ok, towards = aim(hit.from, hit.at)
		if facingOwned then
			return ok, false
		end
		facingOwned = true
		if not ok then
			send("turn", hit).towards = towards
		end
		return ok, true
	end
	local function snapshot()
		return {
			parryReadyAt = state.parryReadyAt,
			dodgeReadyAt = state.dodgeReadyAt,
			guardUp = state.guardUp,
			guardFrom = state.guardFrom,
			holdMin = state.holdMin,
			holdMax = state.holdMax,
			lastGuardInputAt = state.lastGuardInputAt,
		}
	end

	local hits = collectHits(state, ctx, lead)

	-- A hit stops being predicted once a new input could no longer reach it, but a turn sent on that frame still
	-- reaches the judge on the same tick as the contact. The answered hit keeps the facing until it has landed.
	local hold = state.faceHold
	if hold and now + lead <= hold.at + EPS then
		if not facingOwned then
			facingOwned = true
			local ok, towards = aim(hold.towards, hold.at)
			if not ok then
				send("turn", hold).towards = towards
			end
		end
	else
		state.faceHold = nil
	end

	local pending = {}
	for _, hit in ipairs(hits) do
		local by
		for _, window in ipairs(state.windows) do
			if covers(window, hit, profile) then
				by = window.kind
				if by == "dodge" then
					break
				end
			end
		end
		if by == "parry" then
			face(hit) -- keep facing it until it lands
		elseif not by then
			pending[#pending + 1] = hit
		end
	end

	local parryFree, dodgeFree = state.parryReadyAt, state.dodgeReadyAt
	local wantsGuardDown = false

	for i, head in ipairs(pending) do
		if not head.held then
			for routeIndex, kind in ipairs(head.routes) do
				local length = kind == "dodge" and profile.dodgeIFrameSec or profile.parryWindowSec
				local startup = kind == "parry" and profile.startupDelaySec or 0
				local group = length and groupFor(kind, head, pending, i, length, tick, profile, ctx) or { head }
				local last = group[#group]
				local open, usable

				if kind == "block" then
					open = math.max(head.at - (profile.parryWindowSec or 0) * 0.5, now + lead)
					usable = beatsLateEdge(open, head.at)
				elseif length then
					local earliest = now + lead + startup
					if kind == "parry" then
						earliest = math.max(earliest, parryFree + startup)
						if state.guardUp then
							earliest = math.max(earliest, state.holdMin + startup + tick)
						end
					else
						earliest = math.max(earliest, dodgeFree + lead)
					end
					local function aim()
						return math.max((head.at + last.at + last.grace - length) * 0.5, earliest)
					end
					open = aim()
					if #group > 1 and not beatsLateEdge(open, head.at) then
						group, last = { head }, head
						open = aim()
					end
					usable = beatsLateEdge(open, head.at) and last.at + last.grace < open + length
				end

				-- keep the only dodge for a hit that has no other answer
				if usable and kind == "dodge" and routeIndex < #head.routes and head.routes[1] ~= "dodge" then
					local readyAgain = open - lead + (profile.dodgeLengthSec or 0) + (profile.dodgeCooldownSec or 0)
					for j = i + 1, #pending do
						local later = pending[j]
						if later.routes[1] == "dodge" and later.at - lead <= readyAgain and later.at + later.grace >= open + length then
							usable = false
							break
						end
					end
				end

				if usable then
					local due = now + tick * 0.5 >= open - startup - lead
					local lastChance = not beatsLateEdge(now + tick + lead + startup, head.at)
					local faced, turning = true, false
					if kind ~= "dodge" then
						faced, turning = face(head)
					end
					-- Waiting only helps if the turn is ours; otherwise try the next answer now.
					if faced or (turning and not lastChance) then
						for _, hit in ipairs(group) do
							hit.held = true
						end
						if kind == "parry" then
							wantsGuardDown = state.guardUp
							if due and faced and not state.guardUp then
								local undo = snapshot()
								local opens = now + lead + startup
								local window = { kind = "parry", open = opens, close = opens + length, token = head.token, hit = head.index }
								state.windows[#state.windows + 1] = window
								undo.window = window
								send("parry", head, undo)
								state.parryReadyAt = profile.resetCdOnSuccess and last.at + tick or now + lead + (profile.whiffCooldownSec or 0)
								state.guardUp, state.guardFrom = true, opens
								state.holdMin, state.holdMax = last.at + last.grace + tick, window.close
								state.lastGuardInputAt = now
								state.faceHold = { at = last.at + last.grace, towards = head.from, token = head.token, index = head.index }
								for _, hit in ipairs(group) do
									if hit.chain then
										state.chained[hit.token] = true
									end
								end
							end
							parryFree = profile.resetCdOnSuccess and last.at + tick or open - startup + (profile.whiffCooldownSec or 0)
						elseif kind == "dodge" then
							if due then
								local undo = snapshot()
								local window = { kind = "dodge", open = now + lead, close = now + lead + length, token = head.token }
								state.windows[#state.windows + 1] = window
								undo.window = window
								send("dodge", head, undo)
								state.dodgeReadyAt = now + (profile.dodgeLengthSec or 0) + (profile.dodgeCooldownSec or 0)
							end
							dodgeFree = open - lead + (profile.dodgeLengthSec or 0) + (profile.dodgeCooldownSec or 0)
						elseif due and faced then
							local undo = snapshot()
							state.holdMax = math.max(state.holdMax, head.at + head.grace + tick)
							if not state.guardUp then
								state.guardUp, state.guardFrom = true, now + lead
								state.holdMin = head.at + head.grace + tick
								state.lastGuardInputAt = now
								state.faceHold = { at = head.at + head.grace, towards = head.from, token = head.token, index = head.index }
								send("block", head, undo)
							end
						end
						break
					end
				end
			end
		end
	end

	-- The release answers our own press, not a threat: it must go out even if the threat is gone, or the guard sticks.
	if state.guardUp and state.lastGuardInputAt < now then
		local at = now + lead
		if at >= state.holdMax or (wantsGuardDown and at >= state.holdMin) then
			local undo = snapshot()
			state.guardUp, state.guardFrom, state.lastGuardInputAt = false, HUGE, now
			send("release", nil, undo)
		end
	end
	return actions
end

-- Last gate before an input leaves the client.
function Runtime.authorize(action, ctx)
	if action.epoch ~= ctx.epoch then
		return false
	end
	if action.kind == "release" then
		return true
	end
	for _, threat in ipairs(ctx.threats) do
		if threat.token == action.token then
			return threat.epoch == ctx.epoch and not threat.cancelled
		end
	end
	return false
end

-- Undo the bookkeeping of an action that authorize() refused, so it costs no cooldown.
function Runtime.abort(state, action)
	local undo = action.undo
	if not undo or action.epoch ~= state.epoch then
		return
	end
	for key, value in pairs(undo) do
		if key ~= "window" then
			state[key] = value
		end
	end
	for i, window in ipairs(state.windows) do
		if window == undo.window then
			table.remove(state.windows, i)
			break
		end
	end
	if action.token then
		state.chained[action.token] = nil
	end
end

return Runtime
