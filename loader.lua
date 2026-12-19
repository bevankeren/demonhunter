-- ============================================================================
-- LOADER — Fluffy / Demon Hunter (Auto-Parry + ESP)
-- Fetches main.lua from GitHub and executes it with cache-busting.
-- Usage: loadstring(game:HttpGet("https://raw.githubusercontent.com/bevankeren/demonhunter/main/loader.lua"))()
-- ============================================================================

local BRANCH = "main"
local REPO   = "bevankeren/demonhunter"
local FILE   = "main.lua"

local URL = string.format(
	"https://raw.githubusercontent.com/%s/%s/%s",
	REPO, BRANCH, FILE
)

local bust = string.format("%d", os.time())

if _G.__DH_LOADING then
	warn("[DemonHunter] already loading, aborting duplicate run")
	return
end
_G.__DH_LOADING = true

local function fail(msg)
	_G.__DH_LOADING = false
	warn("[DemonHunter] load failed: " .. tostring(msg))
end

local okReq, body = pcall(function()
	return game:HttpGet(URL .. "?t=" .. bust, true)
end)

if not okReq or type(body) ~= "string" or #body < 1000 then
	return fail(okReq and ("short response (" .. tostring(body and #body) .. " bytes)") or body)
end

if not body:find("FLUFFY", 1, true) and not body:find("DEMON HUNTER", 1, true) then
	return fail("response is not the Demon Hunter bundle")
end

local chunk, compileErr = loadstring(body, "@demonhunter/main.lua")
if not chunk then
	return fail("compile error: " .. tostring(compileErr))
end

local okRun, runErr = pcall(chunk)
_G.__DH_LOADING = false

if not okRun then
	return fail("runtime error: " .. tostring(runErr))
end

print(string.format("[DemonHunter] loaded %s (%d KB, %s)", BRANCH, math.floor(#body / 1024), bust))
