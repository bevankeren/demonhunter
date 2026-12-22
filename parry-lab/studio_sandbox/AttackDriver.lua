-- Ground truth. Plays attacks on a simulated server, shows them to the decision core through a delayed link, and
-- judges what really happened. Shares no code with 04_timing_runtime.lua: if both agree, two derivations agree.
--
-- spec = {
--   entries, belief, truth,          -- catalog the server plays; profile the core sees; profile the server enforces
--   coreEntries,                     -- optional: catalog the core believes when it must differ from the truth
--   rttMs, upMs, downMs, seenRttMs,  -- link; up/down default to half, seenRttMs is the core's estimate if it is wrong
--   jitter = function(n) -> ms,      -- extra delay of the n-th message
--   fps, phase, serverHz,            -- client tick quantization; optional server tick quantization
--   attacks = { { token, moveId, start, pose = function(t) -> CFrame, velocity, scale, anchor, cancelAt, projectile } },
--   defender = function(t) -> CFrame, Vector3,
--   deferTicks, refuse = { [n] = true }, epochAt, guardFeedback, graceMode = "wait" | "stretch", hitDelayMs,
-- }

local Driver = {}

local HUGE = math.huge

---------------------------------------------------------------------------------------------------
-- overlap, solved from the target's side
---------------------------------------------------------------------------------------------------

local function clampTo(v, half)
	return Vector3.new(
		math.max(-half.X, math.min(half.X, v.X)),
		math.max(-half.Y, math.min(half.Y, v.Y)),
		math.max(-half.Z, math.min(half.Z, v.Z))
	)
end

function Driver.overlaps(hitboxCFrame, size, shape, partCFrame, partSize)
	local half = partSize * 0.5
	if shape ~= "Block" then
		local centre = partCFrame:PointToObjectSpace(hitboxCFrame.Position)
		return (centre - clampTo(centre, half)).Magnitude <= math.max(size.X, size.Y, size.Z) / 2
	end
	-- alternating projections converge on the closest pair of two convex bodies
	local point, gap = partCFrame.Position, HUGE
	for _ = 1, 400 do
		local onHitbox = hitboxCFrame:PointToWorldSpace(clampTo(hitboxCFrame:PointToObjectSpace(point), size * 0.5))
		point = partCFrame:PointToWorldSpace(clampTo(partCFrame:PointToObjectSpace(onHitbox), half))
		gap = (point - onHitbox).Magnitude
		if gap < 1e-4 then
			return true
		end
	end
	return false
end

local function touchesBody(hitboxCFrame, size, shape, body, parts)
	for _, part in ipairs(parts) do
		if Driver.overlaps(hitboxCFrame, size, shape, body * part.offset, part.size) then
			return true
		end
	end
	return false
end

---------------------------------------------------------------------------------------------------
-- server side
---------------------------------------------------------------------------------------------------

local function onServerTick(spec, t)
	return spec.serverHz and math.ceil(t * spec.serverHz - 1e-9) / spec.serverHz or t
end

-- Every contact each attack really makes, in server time.
local function contactsOf(spec, attack, up, bodyAt)
	local move, parts = spec.entries[attack.moveId], spec.truth.rig.parts
	local cancelAt = attack.cancelAt or HUGE
	local contacts = {}
	local late = (spec.hitDelayMs or 0) / 1000

	local shot = attack.projectile
	if shot then
		local t = attack.start + shot.launchSec
		local last = t + shot.lifeSec
		while t <= last do
			local flown = t - attack.start - shot.launchSec
			local centre = shot.origin + shot.velocity * flown + (shot.gravity or Vector3.new(0, 0, 0)) * (0.5 * flown * flown)
			if t < cancelAt and touchesBody(CFrame.new(centre), Vector3.new(2, 2, 2) * shot.radius, nil, bodyAt(t - up), parts) then
				return { { index = 1, at = onServerTick(spec, t) } }
			end
			t = t + 1 / 960
		end
		return contacts
	end

	local size = move.hitbox.size * (attack.scale or 1)
	for index, offset in ipairs(move.timing.hitTimesSec) do
		local active, poll = move.timing.activeSec or 0, move.timing.pollSec or 0
		for k = 0, poll > 0 and math.floor(active / poll + 1e-6) or 0 do
			local at = attack.start + offset + k * poll
			if at < cancelAt then
				local frame = attack.pose(at)
				if move.hitbox.offset then
					frame = frame * move.hitbox.offset
				end
				if touchesBody(frame, size, move.hitbox.shape, bodyAt(at - up), parts) then
					contacts[#contacts + 1] = { index = index, at = onServerTick(spec, at + late) }
					break
				end
			end
		end
	end
	return contacts
end

local function facedAt(spec, turns, serverTime, up, attackerPosition)
	if spec.truth.facingRule ~= "front_cone" then
		return true
	end
	local sentBy = serverTime - up
	local body = spec.defender(sentBy)
	local look = body.LookVector
	for _, turn in ipairs(turns) do
		if turn.at <= sentBy then
			look = turn.look
		end
	end
	local to = attackerPosition - body.Position
	local a, b = math.atan2(look.X, look.Z), math.atan2(to.X, to.Z)
	local delta = math.abs((a - b + math.pi) % (2 * math.pi) - math.pi)
	return math.deg(delta) <= spec.truth.facingAngleDeg / 2 + 1e-6
end

local function judge(spec, contacts, inputs, turns, up)
	local truth = spec.truth
	local grace = truth.lateGraceSec or 0
	local events = {}
	for i, input in ipairs(inputs) do
		if not input.refused then
			events[#events + 1] = { at = input.arrives, rank = 1, order = i, input = input }
		end
	end
	for i, contact in ipairs(contacts) do
		events[#events + 1] = { at = contact.at + grace, rank = 0, order = i, contact = contact }
	end
	table.sort(events, function(a, b)
		if a.at ~= b.at then
			return a.at < b.at
		elseif a.rank ~= b.rank then
			return a.rank < b.rank -- a tie goes against the defender
		end
		return a.order < b.order
	end)

	local guard, parryOpen, parryClose, parryReady = false, HUGE, -HUGE, -HUGE
	local dodgeOpen, dodgeClose, dodgeReady = HUGE, -HUGE, -HUGE
	local chained = {}
	for _, event in ipairs(events) do
		local input, contact = event.input, event.contact
		if input and input.kind == "dodge" then
			input.wasReady = input.at >= dodgeReady
			if input.wasReady then
				dodgeOpen, dodgeClose = event.at, event.at + truth.dodgeIFrameSec
				dodgeReady = input.at + truth.dodgeLengthSec + truth.dodgeCooldownSec
			end
		elseif input then
			input.dodgeWasReady = input.at >= dodgeReady
			if guard then
				guard = false
				parryClose = math.min(parryClose, event.at)
			else
				guard = true
				if event.at >= parryReady then
					parryOpen = event.at + truth.startupDelaySec
					parryClose = parryOpen + truth.parryWindowSec
					parryReady = event.at + truth.whiffCooldownSec
				end
			end
		else
			local move = contact.move
			local flags = move.flags
			local mode = move.overrides.multiHitMode or truth.multiHitDefault
			local at = event.at
			local faced = facedAt(spec, turns, contact.at, up, contact.from)
			local parryable = not flags.unparryable and not flags.dodgeOnly and faced
			-- "wait": the hit is judged once, after the grace. "stretch": it is judged at both ends of it.
			local inParry = parryOpen < at and at < parryClose
			if spec.graceMode == "stretch" and not inParry then
				inParry = parryOpen < at and contact.at < parryClose
			end
			if chained[contact.token] then
				contact.outcome = "chained"
			elseif dodgeOpen < at and at < dodgeClose then
				contact.outcome = "dodged"
				contact.margin = math.min(at - dodgeOpen, dodgeClose - at)
			elseif inParry and parryable then
				contact.outcome = "parried"
				contact.margin = math.min(at - parryOpen, parryClose - (spec.graceMode == "stretch" and contact.at or at))
				contact.open = parryOpen
				if truth.resetCdOnSuccess then
					parryReady = at
				end
				if truth.windowConsumedOnHit then
					parryClose = at
				end
				if mode == "single_parry_chain" then
					chained[contact.token] = true
				end
			elseif guard and faced and not flags.unblockable and not flags.dodgeOnly then
				contact.outcome = "blocked"
			else
				contact.outcome = "hit"
			end
		end
	end
	return guard
end

---------------------------------------------------------------------------------------------------
-- run
---------------------------------------------------------------------------------------------------

function Driver.run(spec, Runtime)
	local rtt = spec.rttMs / 1000
	local up = spec.upMs and spec.upMs / 1000 or rtt / 2
	local down = spec.downMs and spec.downMs / 1000 or rtt / 2
	local tick = 1 / spec.fps
	local messages = 0
	local function wobble()
		messages = messages + 1
		return spec.jitter and spec.jitter(messages) / 1000 or 0
	end

	local finish = 0
	for _, attack in ipairs(spec.attacks) do
		local move = spec.entries[attack.moveId]
		attack.seenAt = attack.start + down + wobble()
		attack.cancelSeenAt = attack.cancelAt and math.max(attack.cancelAt + down + wobble(), attack.seenAt) or HUGE
		local times = move.timing.hitTimesSec
		local ends = attack.projectile and attack.projectile.launchSec + attack.projectile.lifeSec
			or times[#times] + (move.timing.activeSec or 0)
		attack.goneAt = attack.start + ends + down + 0.3
		finish = math.max(finish, attack.goneAt)
	end
	finish = finish + rtt + 0.3

	local state = Runtime.new()
	local inputs, turns, deferred, frames = {}, {}, {}, {}
	local sentPresses, lastArrival, guardLog = 0, -HUGE, { { at = -HUGE, up = false } }
	-- Frame times are computed, not accumulated, and a message that arrives on a frame is visible on it: both
	-- must match Driver.answerable, or the two disagree on the cells built to sit exactly on a boundary.
	local frame = 0
	local now = (spec.phase or 0) * tick
	while now <= finish do
		local body, velocity = spec.defender(now)
		if #turns > 0 then
			local look = turns[#turns].look
			body = CFrame.lookAt(body.Position, body.Position + look)
		end
		local epoch = spec.epochAt and now >= spec.epochAt and 2 or 1
		local threats = {}
		for _, attack in ipairs(spec.attacks) do
			if now >= attack.seenAt - 1e-9 and now < attack.goneAt and now < (attack.replacedAt or HUGE) then
				local threat = {
					token = attack.token,
					epoch = attack.epoch or (spec.epochAt and attack.seenAt >= spec.epochAt and 2 or 1),
					moveId = attack.moveId,
					anchor = attack.anchor or "receipt",
					startedAt = attack.anchor == "server" and attack.start or attack.seenAt,
					cancelled = now >= attack.cancelSeenAt,
					scale = attack.scale,
				}
				threat.attackerCFrame, threat.attackerVelocity = attack.pose(now - down)
				local shot = attack.projectile
				if shot then
					local flown = math.max(now - down - attack.start - shot.launchSec, 0)
					local gravity = shot.gravity or Vector3.new(0, 0, 0)
					threat.projectile = {
						position = shot.origin + shot.velocity * flown + gravity * (0.5 * flown * flown),
						velocity = shot.velocity + gravity * flown,
						gravity = shot.gravity,
						radius = shot.radius,
						launchedAt = threat.startedAt + shot.launchSec,
						expiresAt = threat.startedAt + shot.launchSec + shot.lifeSec,
					}
				end
				threats[#threats + 1] = threat
			end
		end
		local ctx = {
			now = now,
			rttSec = (spec.seenRttMs or (up + down) * 1000) / 1000,
			epoch = epoch,
			selfCFrame = body,
			selfVelocity = velocity,
			profile = spec.belief,
			catalog = spec.coreEntries or spec.entries, -- what the core believes; entries stay the truth the judge uses
			threats = threats,
		}
		if spec.guardFeedback then
			for _, entry in ipairs(guardLog) do
				if entry.at <= now - down then
					ctx.guardUp = entry.up
				end
			end
		end

		local due = {}
		if (spec.deferTicks or 0) > 0 then
			for _, action in ipairs(Runtime.step(state, ctx)) do
				deferred[#deferred + 1] = { action = action, left = spec.deferTicks }
			end
			for i = #deferred, 1, -1 do
				local item = deferred[i]
				if item.left == 0 then
					table.insert(due, 1, item.action)
					table.remove(deferred, i)
				else
					item.left = item.left - 1
				end
			end
		else
			due = Runtime.step(state, ctx)
		end
		for _, action in ipairs(due) do
			if not Runtime.authorize(action, ctx) then
				Runtime.abort(state, action)
			elseif action.kind == "turn" then
				local to = action.towards - body.Position
				turns[#turns + 1] = { at = now, look = Vector3.new(to.X, 0, to.Z).Unit }
			else
				local arrives = onServerTick(spec, math.max(now + up + wobble(), lastArrival))
				lastArrival = arrives
				local input = { kind = action.kind, token = action.token, at = now, arrives = arrives, epoch = action.epoch }
				if action.kind ~= "dodge" then
					sentPresses = sentPresses + 1
					input.refused = spec.refuse and spec.refuse[sentPresses] or nil
					if not input.refused then
						guardLog[#guardLog + 1] = { at = arrives, up = not guardLog[#guardLog].up }
					end
				end
				inputs[#inputs + 1] = input
			end
		end
		if spec.trace then
			frames[#frames + 1] = { now = now, body = body, actions = due, threats = threats }
		end
		frame = frame + 1
		now = ((spec.phase or 0) + frame) * tick
	end

	-- Contacts are found after the run: a turn the core sent rotates the body the hitbox is tested against, the
	-- same way facedAt reads it. Nothing in the frame loop may depend on them.
	local function bodyAt(t)
		local body = spec.defender(t)
		local look
		for _, turn in ipairs(turns) do
			if turn.at <= t then
				look = turn.look
			end
		end
		return look and CFrame.lookAt(body.Position, body.Position + look) or body
	end
	local contacts = {}
	for _, attack in ipairs(spec.attacks) do
		local move = spec.entries[attack.moveId]
		for _, contact in ipairs(contactsOf(spec, attack, up, bodyAt)) do
			contact.token, contact.move = attack.token, move
			contact.from = attack.projectile and attack.projectile.origin or attack.pose(contact.at).Position
			contacts[#contacts + 1] = contact
		end
	end

	local guardLeftUp = judge(spec, contacts, inputs, turns, up)
	return {
		contacts = contacts,
		inputs = inputs,
		turns = turns,
		stuck = guardLeftUp or state.guardUp,
		frames = frames,
		up = up,
		notes = state.notes,
	}
end

-- Could any press on a real client frame have answered this contact? Independent of what the core chose.
function Driver.answerable(spec, attack, contact, kind, up)
	local length = kind == "dodge" and spec.truth.dodgeIFrameSec or spec.truth.parryWindowSec
	local startup = kind == "parry" and spec.truth.startupDelaySec or 0
	local grace = spec.truth.lateGraceSec or 0
	local tick, phase = 1 / spec.fps, (spec.phase or 0) / spec.fps
	local from = math.max(attack.seenAt, contact.at + grace - length - startup - up + 1e-4)
	local press = phase + math.ceil((from - phase) / tick - 1e-9) * tick
	return press + up + startup < contact.at - 1e-4, press
end

return Driver
