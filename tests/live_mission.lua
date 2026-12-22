-- Runs Auto Mission and records what it does. Execute after main.lua, in the overworld at night or inside a mission.
-- A teleport ends the run: execute main.lua and this file again on the other side.
-- _G.DH_MISSION_OPTS = { seconds = 900 }; result in _G.DH_MISSION.

local ctx = assert(rawget(_G, "__ClientCtxNS"), "execute main.lua first")
local Cfg, AutoMission, Nav = ctx.Cfg, ctx.AutoMission, ctx.Nav
local LocalPlayer = game:GetService("Players").LocalPlayer
local missionsFolder = game:GetService("ReplicatedStorage"):WaitForChild("State"):WaitForChild("missions")

local options = _G.DH_MISSION_OPTS or {}
local seconds = options.seconds or 900

local result = {
	done = false,
	gamemode = workspace:GetAttribute("MissionGamemode"),
	objectives = {},
	events = {},
	damageTaken = 0,
	rankBefore = LocalPlayer:GetAttribute("RankPoints"),
	corrections = 0,
	completed = false,
}
_G.DH_MISSION = result

local t0 = os.clock()
local correctionsBefore = Nav.Corrections

local function log(text)
	table.insert(result.events, ("%5.1f %s"):format(os.clock() - t0, text))
end

-- Who was around when we lost health: name, race, distance and what marks it as an enemy.
local function describeNearby(root)
	local tags = LocalPlayer:FindFirstChild("CombatTags")
	local nearby = {}
	for _, model in ipairs(workspace.Live:GetChildren()) do
		local other = model:FindFirstChild("HumanoidRootPart")
		local distance = other and (other.Position - root.Position).Magnitude
		if distance and distance < 60 and model ~= LocalPlayer.Character then
			table.insert(nearby, ("%s race %s, %d st, TargetAll %s, valid %s, tagged %s"):format(
				tostring(model:GetAttribute("NPCName") or model.Name), tostring(model:GetAttribute("Race")), distance,
				tostring(model:GetAttribute("TargetAll")),
				tostring(ctx.Movement.isValidFarmTarget(model, LocalPlayer.Character, LocalPlayer.Character:GetAttribute("Race"), "HostileNPC")),
				tostring(tags ~= nil and tags:FindFirstChild(model.Name) ~= nil)))
		end
	end
	return #nearby > 0 and table.concat(nearby, "; ") or "nobody within 60 studs"
end

local seenObjectives = {}
local function recordObjectives()
	for _, mission in ipairs(missionsFolder:GetChildren()) do
		local name = mission:FindFirstChild("name")
		local objectives = mission:FindFirstChild("objectives")
		for _, objective in ipairs(objectives and objectives:GetChildren() or {}) do
			local kind, label = objective:FindFirstChild("Type"), objective:FindFirstChild("Name")
			local text = ("%s, %s: %s"):format(name and name.Value or "?", kind and kind.Value or "?", label and label.Value or objective.Name)
			if not seenObjectives[text] then
				seenObjectives[text] = true
				table.insert(result.objectives, text)
			end
		end
	end
end

local enabledBefore, missionBefore = Cfg.enabled, Cfg.autoMissionEnabled
Cfg.enabled, Cfg.autoMissionEnabled = true, true

task.spawn(function()
	local lastStatus, lastHealth
	while os.clock() - t0 < seconds and rawget(_G, "__ClientCtxNS") == ctx do
		recordObjectives()
		local character = LocalPlayer.Character
		local humanoid = character and character:FindFirstChildOfClass("Humanoid")
		local root = character and character:FindFirstChild("HumanoidRootPart")

		-- Counters and timers change all the time; only a new kind of status is worth a line.
		local status = (AutoMission.Phase .. ": " .. AutoMission.StatusText):gsub("%d+", "N")
		if status ~= lastStatus then
			lastStatus = status
			local at = root and ("%d, %d, %d"):format(root.Position.X, root.Position.Y, root.Position.Z) or "no character"
			log(("%s: %s | hp %d at %s"):format(AutoMission.Phase, AutoMission.StatusText, humanoid and humanoid.Health or 0, at))
		end

		if humanoid then
			if lastHealth and humanoid.Health < lastHealth then
				result.damageTaken += lastHealth - humanoid.Health
				if root then log(("hit for %d, hp %d: %s"):format(lastHealth - humanoid.Health, humanoid.Health, describeNearby(root))) end
			end
			lastHealth = humanoid.Health
		end
		result.corrections = Nav.Corrections - correctionsBefore
		result.seconds = math.floor(os.clock() - t0)
		if AutoMission.Phase == "Completed" then result.completed = true end
		if LocalPlayer:GetAttribute("Teleporting") then break end
		task.wait(0.1)
	end
	-- After a teleport starts there is nothing left to restore.
	if not LocalPlayer:GetAttribute("Teleporting") then
		Cfg.enabled, Cfg.autoMissionEnabled = enabledBefore, missionBefore
	end
	result.done = true
end)
