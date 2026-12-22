-- Runs the decision core against AttackDriver and tries to break it. Works in Studio and headless.
--
--   local harness = HarnessRunner(Catalog, Provisional, Driver)
--   local result = harness.run(Runtime, { shard = 0, shards = 1, only = {...}, quick = false, pause = task.wait })

return function(Catalog, Provisional, Driver)
	local Harness = {}
	local SPEED = Catalog.Profile.rig.walkSpeed
	local RTTS, RATES = { 20, 60, 120, 200 }, { 30, 60, 144 }
	local SPACINGS = { "point_blank", "mid", "inner_edge", "outer_edge", "behind" }
	local MOTIONS = { "stand", "strafe", "backpedal", "approach", "face_away" }
	local HALF_DEPTH = 0.5 -- of the torso box
	local V, ORIGIN = Vector3.new, Vector3.new(0, 0, 0)

	-----------------------------------------------------------------------------------------------
	-- scenes. Attacker stands at the origin looking down -Z.
	-----------------------------------------------------------------------------------------------

	local function still(cframe)
		return function()
			return cframe, ORIGIN
		end
	end

	local function placeAt(size, spacing)
		local edge = size / 2 + HALF_DEPTH
		if spacing == "point_blank" then
			return -1.5
		elseif spacing == "mid" then
			return -edge / 2
		elseif spacing == "inner_edge" then
			return -(edge - 0.5)
		elseif spacing == "outer_edge" then
			return -(edge + 0.5)
		end
		return edge / 2
	end

	local function defenderAt(z, motion)
		local away = z > 0 and 1 or -1
		local from = V(0, 0, z)
		local look = motion == "face_away" and V(0, 0, away) or V(0, 0, -away)
		local velocity = ORIGIN
		if motion == "strafe" then
			velocity = V(SPEED, 0, 0)
		elseif motion == "backpedal" then
			velocity = V(0, 0, away * SPEED)
		elseif motion == "approach" then
			velocity = V(0, 0, -away * SPEED)
		end
		local base = CFrame.lookAt(from, from + look)
		return function(t)
			return base + velocity * t, velocity
		end
	end

	local function spec(fields)
		local out = {
			belief = fields.belief or Provisional.profile(),
			fps = 60,
			phase = 0,
			rttMs = 60,
		}
		for key, value in pairs(fields) do
			out[key] = value
		end
		out.truth = fields.truth or out.belief
		return out
	end

	local function attack(token, moveId, fields)
		local out = { token = token, moveId = moveId, start = 0.1, pose = still(CFrame.new(0, 0, 0)) }
		for key, value in pairs(fields or {}) do
			out[key] = value
		end
		return out
	end

	-----------------------------------------------------------------------------------------------
	-- scoring
	-----------------------------------------------------------------------------------------------

	local GATES = {
		"wrongBranchOnUnblockable",
		"zeroDamageTriggers",
		"falseTriggerOnFeint",
		"stuck",
		"outOfRangeFalsePositives",
		"nonPositiveMargin",
		"missedAnswerable",
		"firedTooLate",
		"offCentre",
		"deadTokenInput",
	}

	local function newTally()
		local tally = { cells = 0, defended = 0, unanswerable = 0, noContact = 0, minMarginMs = math.huge }
		for _, gate in ipairs(GATES) do
			tally[gate] = 0
		end
		return tally
	end

	local function isDefended(outcome)
		return outcome == "parried" or outcome == "dodged" or outcome == "blocked" or outcome == "chained"
	end

	local function noteFailure(result, gate, label)
		result.tally[gate] = result.tally[gate] + 1
		local list = result.failures
		if #list < 60 then
			list[#list + 1] = gate .. ": " .. label
		end
	end

	-- Rules that hold for any scene, whatever the resources or the timing.
	local function checkRules(result, scene, run, label)
		local byToken = {}
		for _, item in ipairs(scene.attacks) do
			byToken[item.token] = item
		end
		local touched = {}
		for _, contact in ipairs(run.contacts) do
			touched[contact.token] = true
		end
		for _, input in ipairs(run.inputs) do
			local source = byToken[input.token]
			if source then
				local flags = scene.entries[source.moveId].flags
				if flags.zeroDamage then
					noteFailure(result, "zeroDamageTriggers", label)
				end
				if input.at >= source.cancelSeenAt then
					noteFailure(result, "falseTriggerOnFeint", label)
				end
				if input.at >= (source.replacedAt or math.huge) or (scene.epochAt and input.at >= scene.epochAt and source.seenAt < scene.epochAt) then
					noteFailure(result, "deadTokenInput", label)
				end
				local needsDodge = flags.dodgeOnly or flags.unblockable
				if needsDodge and (input.kind == "parry" or input.kind == "block") and input.dodgeWasReady then
					noteFailure(result, "wrongBranchOnUnblockable", label)
				end
				-- turnAt: the attacker's aim changed later; a press sent before that could be seen was not a false positive
				local committedEarly = scene.turnAt and input.at < scene.turnAt + scene.rttMs / 2000 - 1e-9
				if not touched[source.token] and not source.cancelAt and not source.replacedAt and not scene.epochAt and not committedEarly then
					noteFailure(result, "outOfRangeFalsePositives", label)
				end
			end
		end
		if run.stuck then
			noteFailure(result, "stuck", label)
		end
		for _, contact in ipairs(run.contacts) do
			if contact.margin and contact.margin <= 0 and scene.rttMs <= 120 then
				noteFailure(result, "nonPositiveMargin", label)
			end
		end
	end

	local function expectedKind(flags)
		return (flags.dodgeOnly or flags.unblockable or flags.unparryable) and "dodge" or "parry"
	end

	-- One attack with one possible contact: here the right answer is fully determined.
	local function checkSingle(result, scene, run, label)
		local tally = result.tally
		local source, contact = scene.attacks[1], run.contacts[1]
		local flags = scene.entries[source.moveId].flags
		tally.cells = tally.cells + 1
		checkRules(result, scene, run, label)
		if not contact then
			tally.noContact = tally.noContact + 1
			return
		end
		if flags.zeroDamage then
			return
		end
		local kind = expectedKind(flags)
		local can, press = Driver.answerable(scene, source, contact, kind, run.up)
		local used
		for _, input in ipairs(run.inputs) do
			if input.kind ~= "release" and not used then
				used = input
			end
		end
		if not can then
			tally.unanswerable = tally.unanswerable + 1
			if used and used.at + run.up >= contact.at then
				noteFailure(result, "firedTooLate", label)
			end
			return
		end
		if contact.outcome ~= (kind == "dodge" and "dodged" or "parried") then
			noteFailure(result, "missedAnswerable", label .. " got " .. tostring(contact.outcome))
			return
		end
		tally.defended = tally.defended + 1
		local margin = contact.margin * 1000
		tally.minMarginMs = scene.rttMs <= 120 and math.min(tally.minMarginMs, margin) or tally.minMarginMs
		-- the best real frame is the one nearest the centre of the interval in which a press works
		local length = kind == "dodge" and scene.truth.dodgeIFrameSec or scene.truth.parryWindowSec
		local grace = scene.truth.lateGraceSec or 0
		local ideal = contact.at + (grace - length) / 2 - run.up - (kind == "parry" and scene.truth.startupDelaySec or 0)
		local best = math.max(ideal, press)
		if not scene.looseCentre and math.abs(used.at - best) > 1 / scene.fps + 1e-6 and used.at > source.seenAt + 1 / scene.fps then
			noteFailure(result, "offCentre", label)
		end
		return margin, 1000 / scene.fps
	end

	-----------------------------------------------------------------------------------------------
	-- sections
	-----------------------------------------------------------------------------------------------

	local function sortedEntries(category)
		local list = {}
		for _, entry in pairs(Catalog.Moves.entries) do
			if not category or entry.category == category then
				list[#list + 1] = entry
			end
		end
		table.sort(list, function(a, b)
			return a.moveId < b.moveId
		end)
		return list
	end
	Harness.sortedEntries = sortedEntries

	local SWEEPS = { ["Low Sweep"] = true, ["Left Blade Sweep"] = true, ["Right Blade Sweep"] = true }
	local QUICK = { ["Dashing Vertical Strike"] = true, Wheelcut = true, ["Charged Strike"] = true, ["Leap Cut"] = true }

	-- Channel A: every component x weapon scale x rtt x spacing x motion x fps x late grace x tick phase
	local function matrix(env, facing)
		local forward = facing == "forward"
		for _, entry in ipairs(sortedEntries("component")) do
			if not env.quick or QUICK[entry.name] then
				local move = Provisional.component(entry, forward and {
					offset = CFrame.new(0, 0, -entry.hitbox.size.z / 2),
				})
				local entries = { [move.moveId] = move }
				for _, weapon in ipairs(Provisional.scales) do
					local fits = not weapon.sweepsOnly or SWEEPS[entry.name]
					if facing then
						fits = weapon.scale == 1.0
					elseif env.quick then
						fits = weapon.scale == 1.0 or weapon.scale == 1.7
					end
					if fits and env.mine() then
						local size = entry.hitbox.size.x * weapon.scale
						for _, grace in ipairs((facing or env.quick) and { 0 } or { 0, 0.033 }) do
							local profile = Provisional.profile({
								lateGraceSec = grace,
								facingRule = facing == "cone" and "front_cone" or "any",
								facingAngleDeg = facing == "cone" and 120 or nil, -- SYNTHETIC
							})
							for _, rtt in ipairs(RTTS) do
								for _, spacing in ipairs(SPACINGS) do
									for _, motion in ipairs(MOTIONS) do
										for _, fps in ipairs(RATES) do
											for _, phase in ipairs((env.quick or facing) and { 0.37 } or { 0, 0.37 }) do
												local z = placeAt(forward and size * 2 or size, spacing)
												local scene = spec({
													entries = entries,
													belief = profile,
													rttMs = rtt,
													fps = fps,
													phase = phase,
													looseCentre = facing == "cone",
													defender = defenderAt(z, motion),
													attacks = { attack("a", move.moveId, { scale = weapon.scale }) },
												})
												local label = table.concat({
													facing or "matrix", entry.name, "x" .. weapon.scale, rtt .. "ms", spacing, motion,
													fps .. "fps", "grace" .. grace, "phase" .. phase,
												}, " | ")
												local run = Driver.run(scene, env.Runtime)
												local margin, frame = checkSingle(env.result, scene, run, label)
												if not facing then
													env.record(entry.moveId, rtt, spacing, motion, fps, run, margin, frame)
												else
													env.touch(entry.moveId)
												end
											end
										end
									end
								end
							end
						end
						env.breathe()
					end
				end
			end
		end
	end

	-- Channel B: every numeric visual delay as an impact; cancel and end states must kill the threat
	local function channelB(env)
		for index, entry in ipairs(sortedEntries("vfx_packet")) do
			local delays, seen, stops = {}, {}, {}
			for _, item in ipairs(entry.packet.visualDelays) do
				if type(item.value) == "number" then
					delays[#delays + 1] = item.value
				end
			end
			for _, item in ipairs(entry.packet.states) do
				if item.role ~= "fire" then
					stops[#stops + 1] = item
				end
			end
			if #delays > 0 and (not env.quick or index % 12 == 0) and env.mine() then
				for _, delay in ipairs(delays) do
					env.result.vfxDelays = env.result.vfxDelays + 1
					if not seen[delay] then
						seen[delay] = true
						local move = Provisional.vfx(entry, delay)
						local entries = { [move.moveId] = move }
						for _, rtt in ipairs(RTTS) do
							for _, fps in ipairs(delay > 5 and { 30 } or RATES) do
								for _, spacing in ipairs({ "mid", "outer_edge" }) do
									local scene = spec({
										entries = entries, rttMs = rtt, fps = fps, phase = 0.37,
										defender = defenderAt(placeAt(12, spacing), "stand"),
										attacks = { attack("a", move.moveId) },
									})
									local label = table.concat({ "vfx", entry.name, delay .. "s", rtt .. "ms", spacing, fps .. "fps" }, " | ")
									local run = Driver.run(scene, env.Runtime)
									local margin, frame = checkSingle(env.result, scene, run, label)
									env.record(entry.moveId, rtt, spacing, "stand", fps, run, margin, frame)
								end
								for _, stop in ipairs(stops) do
									for _, fraction in ipairs({ 0.25, 0.6, 0.95 }) do
										local scene = spec({
											entries = entries, rttMs = rtt, fps = fps, phase = 0.37,
											defender = defenderAt(placeAt(12, "mid"), "stand"),
											attacks = { attack("a", move.moveId, { cancelAt = 0.1 + delay * fraction }) },
										})
										env.result.tally.cells = env.result.tally.cells + 1
										local label = table.concat({ "vfx stop", entry.name, stop.value, delay .. "s", rtt .. "ms", fps .. "fps", fraction }, " | ")
										checkRules(env.result, scene, Driver.run(scene, env.Runtime), label)
									end
								end
							end
						end
					end
				end
				env.breathe()
			end
		end
	end

	-- SYNTHETIC TEST CASES: flags and shapes the catalog leaves nil
	local function fixtures(env)
		local make = Provisional.synthetic
		local singles = {
			make("unblockable", { flags = { unblockable = true } }),
			make("dodgeOnly", { flags = { dodgeOnly = true } }),
			make("unparryable", { flags = { unparryable = true } }),
			make("unparryable guardbreak", { flags = { unparryable = true, guardbreak = true } }),
			make("zeroDamage", { flags = { zeroDamage = true } }),
			make("block shape", { shape = "Block" }),
			make("lingering sweep", { timing = { hitTimesSec = { 0.4 }, activeSec = 0.5, pollSec = 0.1 } }),
		}
		for _, move in ipairs(singles) do
			if env.mine() then
				for _, rtt in ipairs(RTTS) do
					for _, fps in ipairs(RATES) do
						for _, spacing in ipairs(SPACINGS) do
							for _, motion in ipairs(MOTIONS) do
								for phase = 0, 0.75, 0.25 do
									local scene = spec({
										entries = { [move.moveId] = move }, rttMs = rtt, fps = fps, phase = phase,
										defender = defenderAt(placeAt(12, spacing), motion),
										attacks = { attack("a", move.moveId) },
									})
									local label = table.concat({ move.moveId, rtt .. "ms", spacing, motion, fps .. "fps", phase }, " | ")
									local run = Driver.run(scene, env.Runtime)
									local margin = checkSingle(env.result, scene, run, label)
									env.recordFixture(move.moveId, rtt, run, margin)
								end
							end
						end
					end
				end
				env.breathe()
			end
		end

		-- feint: the cancel is swept across the whole windup, one frame at a time
		local feint = make("feint", { flags = { feint = true } })
		if env.mine() then
			for _, rtt in ipairs(RTTS) do
				for _, fps in ipairs(RATES) do
					for _, defer in ipairs({ 0, 1 }) do
						for step = 0, math.floor(0.5 * fps) do
							local scene = spec({
								entries = { [feint.moveId] = feint }, rttMs = rtt, fps = fps, phase = 0.37, deferTicks = defer,
								defender = defenderAt(-4, "stand"),
								attacks = { attack("a", feint.moveId, { cancelAt = 0.1 + step / fps }) },
							})
							local label = table.concat({ feint.moveId, rtt .. "ms", fps .. "fps", "defer" .. defer, "cancel@" .. step }, " | ")
							local run = Driver.run(scene, env.Runtime)
							env.result.tally.cells = env.result.tally.cells + 1
							checkRules(env.result, scene, run, label)
							env.recordFixture(feint.moveId, rtt, run)
							for _, input in ipairs(run.inputs) do
								if input.kind == "parry" and #run.contacts == 0 then
									env.result.baited = env.result.baited + 1
								end
							end
						end
					end
				end
			end
			env.breathe()
		end

		-- multi-hit: gaps x multi-hit rule x cooldown reset x window consumption
		for _, gap in ipairs({ 0.08, 0.15, 0.3, 0.6, 1.3 }) do
			if env.mine() then
				for _, mode in ipairs({ "single_parry_chain", "reparry_each" }) do
					local move = make("3 hits " .. gap .. " s " .. mode, {
						kind = "multi", overrides = { multiHitMode = mode }, hits = { 0.5, 0.5 + gap, 0.5 + 2 * gap },
					})
					for _, reset in ipairs({ true, false }) do
						for _, consumed in ipairs({ true, false }) do
							local profile = Provisional.profile({ resetCdOnSuccess = reset, windowConsumedOnHit = consumed })
							for _, rtt in ipairs(RTTS) do
								for _, fps in ipairs(RATES) do
									local scene = spec({
										entries = { [move.moveId] = move }, belief = profile, rttMs = rtt, fps = fps, phase = 0.37,
										defender = defenderAt(-4, "stand"),
										attacks = { attack("a", move.moveId) },
									})
									local label = table.concat({
										move.moveId, "reset=" .. tostring(reset), "consumed=" .. tostring(consumed), rtt .. "ms", fps .. "fps",
									}, " | ")
									local run = Driver.run(scene, env.Runtime)
									env.result.tally.cells = env.result.tally.cells + 1
									checkRules(env.result, scene, run, label)
									env.recordFixture(move.moveId, rtt, run)
									for _, contact in ipairs(run.contacts) do
										if not isDefended(contact.outcome) then
											noteFailure(env.result, "missedAnswerable", label .. " hit " .. contact.index)
										end
									end
								end
							end
						end
					end
				end
				env.breathe()
			end
		end

		-- projectiles: straight and falling, stopping short of the body or reaching it
		local shots = {
			{ "straight", V(0, 0, -60), nil, 25, 0.6 },
			{ "fast", V(0, 0, -140), nil, 60, 0.6 },
			{ "falling", V(0, 20, -60), V(0, -60, 0), 30, 1.0 },
			{ "expires short", V(0, 0, -60), nil, 25, 0.38 },
			{ "expires just inside", V(0, 0, -60), nil, 25, 0.44 },
			{ "long range", V(0, 0, -60), nil, 25, 2.5 },
		}
		for _, row in ipairs(shots) do
			if env.mine() then
				local move = make("projectile " .. row[1], { kind = "projectile" })
				for _, rtt in ipairs(RTTS) do
					for _, fps in ipairs(RATES) do
						for _, motion in ipairs(MOTIONS) do
							local scene = spec({
								entries = { [move.moveId] = move }, rttMs = rtt, fps = fps, phase = 0.37, looseCentre = true,
								defender = defenderAt(-row[4], motion),
								attacks = { attack("a", move.moveId, {
									projectile = { origin = ORIGIN, velocity = row[2], gravity = row[3], radius = 1.5, launchSec = 0.2, lifeSec = row[5] },
								}) },
							})
							local label = table.concat({ move.moveId, rtt .. "ms", motion, fps .. "fps" }, " | ")
							local run = Driver.run(scene, env.Runtime)
							local margin = checkSingle(env.result, scene, run, label)
							env.recordFixture(move.moveId, rtt, run, margin)
						end
					end
				end
				env.breathe()
			end
		end
	end

	-----------------------------------------------------------------------------------------------
	-- adversarial cases: each one states its own expectation
	-----------------------------------------------------------------------------------------------

	local function adversarial(env)
		local make = Provisional.synthetic
		local swing = make("swing", { hits = { 0.5 } })
		local heavy = make("heavy", { flags = { unblockable = true }, hits = { 0.5 } })
		local lunge = make("forward swing", { hits = { 0.5 }, offset = CFrame.new(0, 0, -6) })
		local entries = { [swing.moveId] = swing, [heavy.moveId] = heavy, [lunge.moveId] = lunge }

		-- case(name, scenes..., verdict): verdict(run, scene) returns nil or the reason it failed
		local function case(name, build, verdict)
			if not env.mine() then
				return
			end
			local row = { name = name, runs = 0, failed = 0, first = "" }
			for _, rtt in ipairs(RTTS) do
				for _, fps in ipairs(RATES) do
					for _, phase in ipairs({ 0, 0.37, 0.8 }) do
						for _, fields in ipairs(build(rtt, fps, phase)) do
							fields.entries = fields.entries or entries
							fields.rttMs, fields.fps, fields.phase = rtt, fps, fields.phase or phase
							local scene = spec(fields)
							local label = table.concat({ name, fields.label or "", rtt .. "ms", fps .. "fps", "phase" .. scene.phase }, " | ")
							local before = #env.result.failures
							local run = Driver.run(scene, env.Runtime)
							env.result.tally.cells = env.result.tally.cells + 1
							checkRules(env.result, scene, run, label)
							local why = verdict(run, scene)
							row.runs = row.runs + 1
							if why or #env.result.failures > before then
								row.failed = row.failed + 1
								if row.first == "" then
									row.first = label .. " -> " .. (why or env.result.failures[#env.result.failures])
								end
							end
						end
					end
				end
			end
			env.result.adversarial[#env.result.adversarial + 1] = row
			env.breathe()
		end

		local function allDefended(run)
			for _, contact in ipairs(run.contacts) do
				if not isDefended(contact.outcome) then
					return contact.token .. " hit " .. contact.index .. " landed"
				end
			end
		end
		local function count(run, kind, token)
			local n = 0
			for _, input in ipairs(run.inputs) do
				if input.kind == kind and (not token or input.token == token) then
					n = n + 1
				end
			end
			return n
		end
		local stand = defenderAt(-4, "stand")

		case("two attackers staggered into one window", function()
			local list = {}
			for _, gap in ipairs({ 0, 0.03, 0.1, 0.17, 0.2, 0.22, 0.24, 0.26, 0.3, 0.6 }) do
				list[#list + 1] = {
					label = "gap" .. gap, defender = stand,
					attacks = { attack("a", swing.moveId), attack("b", swing.moveId, { start = 0.1 + gap }) },
				}
			end
			return list
		end, allDefended)

		case("three attackers inside one cooldown", function()
			return { {
				defender = stand,
				attacks = {
					attack("a", swing.moveId), attack("b", swing.moveId, { start = 0.45 }), attack("c", swing.moveId, { start = 0.8 }),
				},
			} }
		end, allDefended)

		case("parryable hit, then an unblockable while parry is cooling down", function()
			return { {
				defender = stand,
				attacks = {
					attack("a", swing.moveId), attack("b", swing.moveId, { start = 0.5 }), attack("c", heavy.moveId, { start = 1.0 }),
				},
			} }
		end, function(run)
			for _, contact in ipairs(run.contacts) do
				if contact.token == "c" and contact.outcome ~= "dodged" then
					return "the unblockable was " .. contact.outcome
				end
			end
			return allDefended(run)
		end)

		case("threat token replaced mid-window", function(rtt, fps)
			local list = {}
			for step = 0, 12 do
				local at = 0.1 + 0.5 - 0.12 - 0.06 + step * 0.01
				list[#list + 1] = {
					label = "swap" .. step, defender = stand,
					attacks = {
						attack("a", swing.moveId, { replacedAt = at, cancelAt = at - rtt / 2000 }),
						attack("b", swing.moveId, { start = at - rtt / 2000 }),
					},
				}
			end
			return list
		end, function(run)
			for _, contact in ipairs(run.contacts) do
				if contact.token == "b" and not isDefended(contact.outcome) then
					return "the replacement landed"
				end
			end
		end)

		case("cancel arriving on the commit frame", function(rtt, fps)
			local list = {}
			for defer = 0, 2 do
				for frame = -2, 2 do
					-- the frame the core commits on, plus or minus a few
					local commit = 0.1 + 0.5 - 0.12 - rtt / 2000
					local seen = math.ceil(commit * fps + frame) / fps
					list[#list + 1] = {
						label = "defer" .. defer .. " frame" .. frame, defender = stand, phase = 0, deferTicks = defer,
						attacks = { attack("a", swing.moveId, { cancelAt = seen - rtt / 2000 }) },
					}
				end
			end
			return list
		end, function() end)

		case("cancelled input costs no cooldown", function(rtt, fps)
			-- a is cancelled on the very frame its deferred press would leave; b must still be parried
			local commit = math.ceil((0.1 + 0.5 - 0.12 - rtt / 2000) * fps - 0.5) / fps
			return { {
				defender = stand, phase = 0, deferTicks = 1,
				attacks = {
					attack("a", swing.moveId, { cancelAt = commit + 0.5 / fps - rtt / 2000 }),
					attack("b", swing.moveId, { start = 0.6 }),
				},
			} }
		end, function(run)
			if count(run, "parry", "a") > 0 then
				return nil -- committed a frame earlier: legitimate
			end
			for _, contact in ipairs(run.contacts) do
				if contact.token == "b" and contact.outcome ~= "parried" then
					return "b was " .. contact.outcome
				end
			end
		end)

		case("press lands exactly on the late edge", function(rtt)
			local list = {}
			for _, nudge in ipairs({ -0.002, 0, 0.002 }) do
				local windup = rtt / 1000 + nudge
				local move = make("edge " .. nudge, { hits = { math.max(windup, 0) } })
				list[#list + 1] = {
					label = "nudge" .. nudge, entries = { [move.moveId] = move }, defender = stand, phase = 0,
					attacks = { attack("a", move.moveId, { start = 0.2 - rtt / 2000 }) },
				}
			end
			return list
		end, function(run, scene)
			local can = Driver.answerable(scene, scene.attacks[1], run.contacts[1], "parry", run.up)
			if #run.inputs > 0 and not can then
				return "pressed although no frame could still answer it"
			elseif can and run.contacts[1].outcome ~= "parried" then
				return "an answerable hit was " .. run.contacts[1].outcome
			end
		end)

		case("attacker turns away mid-windup", function()
			local list = {}
			for _, at in ipairs({ 0.2, 0.3 }) do
				list[#list + 1] = {
					label = "at" .. at, defender = defenderAt(-8, "stand"), turnAt = at,
					attacks = { attack("a", lunge.moveId, { pose = function(t)
						return t < at and CFrame.new(0, 0, 0) or CFrame.Angles(0, math.pi, 0), ORIGIN
					end }) },
				}
			end
			return list
		end, function(run, scene)
			-- A press that had to leave before the turn could reach us is a commitment, not a mistake.
			local seen = scene.turnAt + scene.rttMs / 2000
			for _, input in ipairs(run.inputs) do
				if input.kind ~= "release" and input.at >= seen - 1e-9 then
					return "answered a swing aimed the other way"
				end
			end
		end)

		case("attacker turns towards us mid-windup", function()
			return { {
				defender = defenderAt(-8, "stand"),
				attacks = { attack("a", lunge.moveId, { pose = function(t)
					return t < 0.3 and CFrame.Angles(0, math.pi, 0) or CFrame.new(0, 0, 0), ORIGIN
				end }) },
			} }
		end, allDefended)

		local cone = Provisional.profile({ facingRule = "front_cone", facingAngleDeg = 120 }) -- SYNTHETIC
		case("we get spun round mid-windup (front cone)", function()
			return { {
				belief = cone,
				defender = function(t)
					return CFrame.lookAt(V(0, 0, -4), t < 0.3 and ORIGIN or V(0, 0, -8)), ORIGIN
				end,
				attacks = { attack("a", swing.moveId) },
			} }
		end, allDefended)

		case("attackers on opposite sides (front cone)", function()
			local list = {}
			for _, gap in ipairs({ 0, 0.05, 0.1, 0.2, 0.4 }) do
				list[#list + 1] = {
					label = "gap" .. gap, belief = cone, defender = stand,
					attacks = {
						attack("a", swing.moveId),
						attack("b", swing.moveId, { start = 0.1 + gap, pose = still(CFrame.new(0, 0, -8)) }),
					},
				}
			end
			return list
		end, allDefended)

		case("projectile expires inside the window", function(rtt, fps)
			local list = {}
			for step = 0, 10 do
				local move = make("shot " .. step, { kind = "projectile" })
				list[#list + 1] = {
					label = "life" .. step, entries = { [move.moveId] = move }, defender = defenderAt(-25, "stand"),
					attacks = { attack("a", move.moveId, {
						projectile = { origin = ORIGIN, velocity = V(0, 0, -60), radius = 1.5, launchSec = 0.2, lifeSec = 0.3 + step * 0.0117 },
					}) },
				}
			end
			return list
		end, function(run)
			return #run.contacts > 0 and allDefended(run) or nil
		end)

		case("server refuses the release press (toggle desync)", function()
			return { {
				defender = stand, guardFeedback = true, refuse = { [2] = true },
				attacks = { attack("a", swing.moveId), attack("b", swing.moveId, { start = 1.9 }) },
			} }
		end, allDefended)

		case("server refuses the parry press (toggle desync)", function()
			return { {
				defender = stand, guardFeedback = true, refuse = { [1] = true },
				attacks = { attack("a", swing.moveId), attack("b", swing.moveId, { start = 1.9 }) },
			} }
		end, function(run)
			for _, contact in ipairs(run.contacts) do
				if contact.token == "b" and not isDefended(contact.outcome) then
					return "still inverted on the next attack"
				end
			end
		end)

		case("respawn (epoch change) mid-window", function(rtt)
			local list = {}
			for step = 0, 6 do
				list[#list + 1] = {
					-- a re-execution keeps the character, so its guard survives the new epoch;
					-- the live engine hands the core the observed Blocking state, which repairs it
					label = "step" .. step, defender = stand, epochAt = 0.4 + step * 0.02, guardFeedback = true,
					attacks = { attack("a", swing.moveId, { epoch = 1 }) },
				}
			end
			return list
		end, function(run)
			for _, input in ipairs(run.inputs) do
				if input.kind ~= "release" and input.epoch ~= 1 then
					return "input under a new epoch for an old threat"
				end
			end
		end)

		case("walk into a lingering swing", function()
			local move = make("linger", { timing = { hitTimesSec = { 0.4 }, activeSec = 0.5, pollSec = 0.1 } })
			local list = {}
			for _, distance in ipairs({ 14, 16, 18, 20 }) do
				list[#list + 1] = {
					label = distance .. " studs", entries = { [move.moveId] = move }, defender = defenderAt(-distance, "approach"),
					attacks = { attack("a", move.moveId) },
				}
			end
			return list
		end, function(run)
			if #run.contacts > 0 then
				if count(run, "parry") + count(run, "dodge") ~= 1 then
					return "used " .. (count(run, "parry") + count(run, "dodge")) .. " answers for one contact"
				end
				return allDefended(run)
			end
		end)

		case("server-stamped telegraph (anchor = server)", function()
			return { { defender = stand, attacks = { attack("a", swing.moveId, { anchor = "server" }) } } }
		end, function(run)
			local margin = run.contacts[1].margin
			return (not margin or margin < 0.12 - 1 / 30) and "off centre" or nil
		end)

		case("unknown timing, geometry and authority stay silent", function()
			local blank = make("blank", {})
			blank.timing = {}
			local shapeless = make("shapeless", {})
			shapeless.hitbox = {}
			local known = { [blank.moveId] = make("swing", {}), [shapeless.moveId] = make("swing", {}) }
			local list = {}
			for _, move in ipairs({ blank, shapeless }) do
				list[#list + 1] = { entries = known, coreEntries = { [move.moveId] = move }, defender = stand, attacks = { attack("a", move.moveId) } }
			end
			return list
		end, function(run)
			return #run.inputs > 0 and "acted on a nil field" or nil
		end)
	end

	-----------------------------------------------------------------------------------------------
	-- robustness: the core is given wrong beliefs on purpose. Rates only; these are not gated.
	-----------------------------------------------------------------------------------------------

	local function robustness(env)
		local swing = Provisional.synthetic("swing", { hits = { 0.5 } })
		local entries = { [swing.moveId] = swing }
		local function sweep(name, fieldsFor)
			if not env.mine() then
				return
			end
			for _, rtt in ipairs(RTTS) do
				local row = { name = name, rtt = rtt, runs = 0, defended = 0, minMarginMs = math.huge }
				for _, fps in ipairs(RATES) do
					for step = 0, 24 do
						local fields = fieldsFor(rtt, step)
						fields.entries, fields.rttMs, fields.fps = entries, rtt, fps
						fields.phase = (step * 0.37) % 1
						fields.defender = fields.defender or defenderAt(-4, "stand")
						fields.attacks = fields.attacks or { attack("a", swing.moveId, { start = 0.1 + step * 0.0031 }) }
						local run = Driver.run(spec(fields), env.Runtime)
						local contact = run.contacts[1]
						if contact then
							row.runs = row.runs + 1
							if isDefended(contact.outcome) then
								row.defended = row.defended + 1
								row.minMarginMs = math.min(row.minMarginMs, (contact.margin or 0) * 1000)
							end
						elseif fields.expectMiss then
							row.runs = row.runs + 1
							row.defended = row.defended + (#run.inputs == 0 and 1 or 0)
						end
					end
				end
				env.result.robustness[#env.result.robustness + 1] = row
			end
			env.breathe()
		end
		local P = Provisional.profile
		sweep("baseline: beliefs match the server", function() return {} end)
		sweep("parry window really 0.231", function() return { belief = P(), truth = P({ parryWindowSec = 0.231 }) } end)
		sweep("parry window really 0.20", function() return { belief = P(), truth = P({ parryWindowSec = 0.2 }) } end)
		sweep("parry window really 0.10", function() return { belief = P(), truth = P({ parryWindowSec = 0.1 }) } end)
		sweep("grace 0.033 on, core assumes off (hit waits)", function() return { belief = P(), truth = P({ lateGraceSec = 0.033 }) } end)
		sweep("grace 0.033 on, core assumes off (window stretches)", function()
			return { belief = P(), truth = P({ lateGraceSec = 0.033 }), graceMode = "stretch" }
		end)
		sweep("grace off, core assumes 0.033", function() return { belief = P({ lateGraceSec = 0.033 }), truth = P() } end)
		sweep("hidden startup delay 0.08", function() return { belief = P(), truth = P({ startupDelaySec = 0.08 }) } end)
		for _, hz in ipairs({ 60, 30, 20 }) do
			sweep("server ticks at " .. hz .. " Hz", function() return { serverHz = hz } end)
		end
		for _, late in ipairs({ 20, 60, 120, 200 }) do
			sweep("hit reported by an attacker with " .. late .. " ms RTT", function() return { hitDelayMs = late } end)
		end
		for _, spike in ipairs({ 40, 80, 120, 150 }) do
			sweep("telegraph arrives " .. spike .. " ms late (spike)", function()
				return { jitter = function(n) return n == 1 and spike or 0 end }
			end)
			sweep("our press arrives " .. spike .. " ms late (spike)", function()
				return { jitter = function(n) return n == 2 and spike or 0 end }
			end)
		end
		sweep("random jitter up to 40 ms on every message", function(_, step)
			return { jitter = function(n) return ((step * 7919 + n * 104729) % 41) end }
		end)
		sweep("ping estimate 50% too low", function(rtt) return { seenRttMs = rtt * 0.5 } end)
		sweep("ping estimate 100% too high", function(rtt) return { seenRttMs = rtt * 2 } end)
		sweep("lopsided link: 80% of the ping is downlink", function(rtt) return { downMs = rtt * 0.8, upMs = rtt * 0.2 } end)
		sweep("real windup 100 ms longer than declared", function() return { hitDelayMs = 100 } end)
		sweep("real windup 150 ms longer than declared", function() return { hitDelayMs = 150 } end)
		sweep("we stop dead 50 ms before impact, outside the edge", function()
			return {
				expectMiss = true,
				defender = function(t)
					local stop = 0.55
					local z = -8.2 + 16 * (math.min(t, stop) - 0.6)
					return CFrame.lookAt(V(0, 0, z), V(0, 0, 0)), t < stop and V(0, 0, 16) or ORIGIN
				end,
				attacks = { attack("a", swing.moveId) },
			}
		end)
	end

	-----------------------------------------------------------------------------------------------
	-- the catalog exactly as it is: no provisional overlay
	-----------------------------------------------------------------------------------------------

	local function asIs(env)
		if not env.mine() then
			return
		end
		local parts = Provisional.bodyParts()
		for label, profile in pairs({ raw = Catalog.Profile, ["provisional profile, raw moves"] = Provisional.profile() }) do
			local reasons, inputs = {}, 0
			for _, entry in ipairs(sortedEntries()) do
				local state = env.Runtime.new()
				for frame = 1, 90 do
					inputs = inputs + #env.Runtime.step(state, {
						now = frame / 60, rttSec = 0.06, epoch = 1, selfCFrame = CFrame.new(0, 0, -4), selfVelocity = ORIGIN,
						profile = profile, catalog = Catalog.Moves.entries,
						threats = { { token = 1, epoch = 1, moveId = entry.moveId, startedAt = 0.1, anchor = "receipt",
							attackerCFrame = CFrame.new(0, 0, 0), attackerVelocity = ORIGIN } },
					})
				end
				local why = tostring(state.notes[1])
				reasons[why] = (reasons[why] or 0) + 1
			end
			env.result.asIs[label] = { inputs = inputs, reasons = reasons, parts = #parts }
		end
	end

	-----------------------------------------------------------------------------------------------
	-- entry point
	-----------------------------------------------------------------------------------------------

	local SECTIONS = {
		{ "matrix", function(env) matrix(env) end },
		{ "forward", function(env) matrix(env, "forward") end },
		{ "cone", function(env) matrix(env, "cone") end },
		{ "channelB", channelB },
		{ "fixtures", fixtures },
		{ "adversarial", adversarial },
		{ "robustness", robustness },
		{ "asIs", asIs },
	}

	function Harness.run(Runtime, options)
		options = options or {}
		local result = {
			tally = newTally(), failures = {}, adversarial = {}, robustness = {}, asIs = {},
			moves = {}, cells = {}, fixtures = {}, touched = {}, vfxDelays = 0, baited = 0, sections = {},
		}
		local job = 0
		local env = { Runtime = Runtime, result = result, quick = options.quick }
		function env.mine()
			job = job + 1
			return (job - 1) % (options.shards or 1) == (options.shard or 0)
		end
		function env.breathe()
			if options.pause then
				options.pause()
			end
		end
		function env.touch(moveId)
			result.touched[moveId] = (result.touched[moveId] or 0) + 1
		end
		local function bump(key, run, margin, frame)
			local cell = result.cells[key] or { n = 0, contact = 0, defended = 0, underFrame = 0, minMs = math.huge }
			result.cells[key] = cell
			cell.n = cell.n + 1
			local contact = run.contacts[1]
			if contact then
				cell.contact = cell.contact + 1
				if isDefended(contact.outcome) then
					cell.defended = cell.defended + 1
				end
			end
			if margin then
				cell.minMs = math.min(cell.minMs, margin)
				if frame and margin < frame then
					cell.underFrame = cell.underFrame + 1
				end
			end
		end
		function env.record(moveId, rtt, spacing, motion, fps, run, margin, frame)
			env.touch(moveId)
			bump(table.concat({ moveId:sub(1, 3) == "vfx" and "B" or "A", rtt, spacing, motion, fps }, "|"), run, margin, frame)
			if margin then
				local list = result.moves[moveId] or { margins = {}, low = {}, underFrame = 0 }
				result.moves[moveId] = list
				list.margins[#list.margins + 1] = margin
				if rtt <= 120 then
					list.low[#list.low + 1] = margin
				end
				if margin < frame then
					list.underFrame = list.underFrame + 1
				end
			end
		end
		function env.recordFixture(moveId, rtt, run, margin)
			local row = result.fixtures[moveId] or { runs = 0, contacts = 0, outcomes = {}, minMs = math.huge }
			result.fixtures[moveId] = row
			row.runs = row.runs + 1
			for _, contact in ipairs(run.contacts) do
				row.contacts = row.contacts + 1
				row.outcomes[contact.outcome] = (row.outcomes[contact.outcome] or 0) + 1
			end
			if margin and rtt <= 120 then
				row.minMs = math.min(row.minMs, margin)
			end
		end
		for _, section in ipairs(SECTIONS) do
			if not options.only or options.only[section[1]] then
				section[2](env)
			end
		end
		return result
	end

	-- Every reason this result fails the bar. Empty = clean.
	function Harness.violations(result)
		local list = {}
		for _, gate in ipairs(GATES) do
			if result.tally[gate] > 0 then
				list[#list + 1] = gate .. "=" .. result.tally[gate]
			end
		end
		for _, row in ipairs(result.adversarial) do
			if row.failed > 0 then
				list[#list + 1] = "adversarial[" .. row.name .. "]=" .. row.failed .. "/" .. row.runs
			end
		end
		for label, row in pairs(result.asIs) do
			if row.inputs > 0 then
				list[#list + 1] = "acted on the raw catalog (" .. label .. ")=" .. row.inputs
			end
		end
		return list
	end

	Harness.GATES = GATES

	function Harness.banner()
		local lines = { "PROVISIONAL - NOT VERIFIED. This run proves the logic, not the game.", "profile values in use:" }
		for _, row in ipairs(Provisional.values) do
			lines[#lines + 1] = ("  %-20s = %-14s [%s] %s%s"):format(row[1], tostring(row[2]), row[3], row[4] and row[4] .. " - " or "", row[5] or "")
		end
		for _, row in ipairs(Provisional.scales) do
			lines[#lines + 1] = ("  weapon scale %-7s = %-14s [%s] %s"):format("", tostring(row.scale), row.basis, row.weapons)
		end
		lines[#lines + 1] = "assumptions in use:"
		for i, text in ipairs(Provisional.assumptions) do
			lines[#lines + 1] = ("  %2d. %s"):format(i, text)
		end
		return table.concat(lines, "\n")
	end

	return Harness
end
