-- Live Auto Farm test: turns on Auto-Farm Mob, Auto M1 and Auto Parry and watches real kills.
-- Result: _G.DH_FARM. Stops after `seconds`, after `kills` kills, or when HP drops to 30%.
-- Options (set before running): _G.DH_FARM_OPTS = { seconds, kills, cfg = { any Cfg field to change } }
local ClientCtx = _G.__ClientCtxNS
assert(ClientCtx and ClientCtx.Movement, "run main.lua first")
local LocalPlayer = game:GetService("Players").LocalPlayer
-- Dying to an NPC costs a permadeath character one of its lives, and 0 lives wipes it.
assert(_G.DH_FIGHT_ALLOW_PERMADEATH or LocalPlayer:GetAttribute("PDMode") ~= true,
	"permadeath character: set _G.DH_FIGHT_ALLOW_PERMADEATH = true only if losing it is acceptable")

local Cfg, Engine, Nav, Movement = ClientCtx.Cfg, ClientCtx.Engine, ClientCtx.Nav, ClientCtx.Movement
local opts = _G.DH_FARM_OPTS or {}
_G.DH_FARM_OPTS = nil

local settings = {
	enabled = true,
	farmMobEnabled = true,
	farmMobMode = "Nearest",
	farmAutoM1 = true,
}
for key, value in pairs(opts.cfg or {}) do settings[key] = value end

local out = { events = {}, kills = 0, damageDealt = 0, damageTaken = 0, backoffs = 0, done = false }
_G.DH_FARM = out
local started = os.clock()
local function log(fmt, ...)
	if #out.events < 120 then
		out.events[#out.events + 1] = ("%5.1f "):format(os.clock() - started) .. fmt:format(...)
	end
end

task.spawn(function()
	local char = LocalPlayer.Character
	local hrp, hum = char.HumanoidRootPart, char:FindFirstChildOfClass("Humanoid")
	local saved, correctionsBefore = {}, Nav.Corrections
	for key, value in pairs(settings) do
		saved[key] = Cfg[key]
		Cfg[key] = value
	end
	Engine.resetStats()

	local lastHp, lastStatus, lastNote, target, targetHp, backingOff = hum.Health, "", 0, nil, 0, false
	local ok, err = pcall(function()
		local deadline = started + (opts.seconds or 90)
		while os.clock() < deadline and out.kills < (opts.kills or 1) and hum.Health > hum.MaxHealth * 0.3 do
			task.wait(0.05)
			if hum.Health < lastHp then
				out.damageTaken += lastHp - hum.Health
				log("took %.1f, hp %.0f, last action %s", lastHp - hum.Health, hum.Health, tostring(Engine.Stats.lastActionText))
			end
			lastHp = hum.Health

			local mobHum = target and target:FindFirstChildOfClass("Humanoid")
			if mobHum and targetHp > 0 then
				if mobHum.Health < targetHp then out.damageDealt += targetHp - mobHum.Health end
				if mobHum.Health <= 0 then
					out.kills += 1
					log("killed %s, last hit by us: %s", tostring(target:GetAttribute("NPCName")),
						tostring(target:GetAttribute("_LastHitBy") == LocalPlayer.Name))
				end
				targetHp = mobHum.Health
			end
			if target and targetHp > 0 and not target.Parent then
				log("target removed with %.0f hp left, last hit by us: %s", targetHp,
					tostring(target:GetAttribute("_LastHitBy") == LocalPlayer.Name))
				targetHp = 0
			end
			local current = Movement.CurrentTarget
			if current ~= target and current then
				target = current
				targetHp = target:FindFirstChildOfClass("Humanoid").Health
				log("target %s, hp %.0f", tostring(target:GetAttribute("NPCName")), targetHp)
			end

			if Movement._backoffActive ~= backingOff then
				backingOff = Movement._backoffActive
				if backingOff then out.backoffs += 1 end
				log("backoff %s at hp %.0f", backingOff and "on" or "off", hum.Health)
			end
			local status = tostring(Movement.StatusText):gsub("%d+", "#")
			if status ~= lastStatus or os.clock() - lastNote > 5 then
				lastStatus, lastNote = status, os.clock()
				local root = target and target:FindFirstChild("HumanoidRootPart")
				log("%s | nav %s, d=%.1f, y=%.0f", Movement.StatusText, Nav.describe(),
					root and (root.Position - hrp.Position).Magnitude or -1, hrp.Position.Y)
			end
		end
	end)
	out.error = not ok and tostring(err) or nil
	out.seconds = math.floor(os.clock() - started)

	-- Auto Parry stays on: whatever is still alive follows us.
	for key, value in pairs(saved) do
		if key ~= "enabled" then Cfg[key] = value end
	end
	task.wait(1.5)
	out.hpEnd, out.corrections = hum.Health, Nav.Corrections - correctionsBefore
	local ground = workspace:Raycast(hrp.Position, Vector3.new(0, -8, 0))
	out.onGround = ground ~= nil
	out.parries, out.dodges, out.blocks = Engine.Stats.parriesTriggered, Engine.Stats.dodgesTriggered, Engine.Stats.blocksTriggered
	out.done = true
end)
