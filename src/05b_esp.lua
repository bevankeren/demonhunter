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
