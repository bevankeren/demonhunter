"""Headless check of the shipped src/05_parry_engine.lua on lupa.

Runs the real Heartbeat step against stand-ins for the game: attackers with a
playing track, and a guard that follows the rule measured on the server. A press
arrives after one round trip, Blocking then locks the next press until a parry
lands or 0.9 s have passed, and the Parry marker outlasts a landed parry by 80 ms.
Hitboxes, the feint and the network are not simulated.

    python -I parry-lab/tools/test_engine.py [path to another 05_parry_engine.lua]
"""
import re
import sys
from pathlib import Path

from lupa import LuaRuntime

ENGINE = Path(__file__).resolve().parents[2] / "src" / "05_parry_engine.lua"

STAGE = """
local clock = 0
os.clock = function() return clock end
table.clear = function(t) for k in pairs(t) do t[k] = nil end end
math.clamp = function(v, lo, hi) return math.max(lo, math.min(hi, v)) end
typeof = type
task = { spawn = function(f) f() end, defer = function(f) f() end, wait = function() end }

local V = {}
V.__index = function(v, k)
  if k == "Magnitude" then return math.sqrt(v.X ^ 2 + v.Y ^ 2 + v.Z ^ 2) end
  if k == "Unit" then return v / v.Magnitude end
  return V[k]
end
local function vec(x, y, z) return setmetatable({ X = x, Y = y, Z = z }, V) end
V.__add = function(a, b) return vec(a.X + b.X, a.Y + b.Y, a.Z + b.Z) end
V.__sub = function(a, b) return vec(a.X - b.X, a.Y - b.Y, a.Z - b.Z) end
V.__mul = function(a, n) return vec(a.X * n, a.Y * n, a.Z * n) end
V.__div = function(a, n) return vec(a.X / n, a.Y / n, a.Z / n) end
V.Dot = function(a, b) return a.X * b.X + a.Y * b.Y + a.Z * b.Z end
V.Lerp = function(a, b, n) return a + (b - a) * n end
Vector3 = { new = vec, zero = vec(0, 0, 0), zAxis = vec(0, 0, 1) }
Color3 = { fromRGB = function() end }

local signal = { Connect = function() return { Disconnect = function() end } end }
local step
local RTT, FRAME = 0.13, 1 / 60
local guard

local function root(x)
  local at = vec(x, 0, 0)
  return { Position = at, AssemblyLinearVelocity = vec(0, 0, 0), CFrame = { Position = at, LookVector = vec(0, 0, 1) } }
end
local me, myRoot = { FindFirstChild = function() end }, root(0)

local cfg = { enabled = true, catWeapon = true, maxTrackDist = 100, rangePad = 0, blockFallback = true, avoidGuardbreak = true, lowPosturePct = 0.3,
  feintOwnSwing = true, dodgeGrabs = true, minHoldSec = 0.12, maxHoldSec = 0.5, parryLeadBase = 0.105, dodgeLeadBase = 0.14 }
local attacks = {}
local Adapter = { lastFeintSendAt = 0, activeAnimFXCount = 0 }
function Adapter.getLocalCharacter() return me, myRoot, {} end
function Adapter.getDefenseState()
  local free = not guard.blocking and not guard.arrivesAt
  return { alive = true, isStunned = false, hasStun = guard.stunUntil > clock, isSwinging = false, hasFeintCD = false, activeAnimFX = 0, posturePct = 1,
    isParrying = guard.parryUntil > clock, isBlocking = guard.blocking, isDodging = guard.dodgeUntil > clock,
    parryLeft = (guard.arrivesAt and guard.arrivesAt + 0.25 or guard.blocking and guard.parryUntil or clock) - clock,
    canParry = free, canBlock = free, canDodge = clock >= guard.dashAt }
end
function Adapter.pressBlock()
  if guard.blocking or guard.arrivesAt then return true end
  Adapter.blockDesired = true
  guard.arrivesAt = clock + RTT
  guard.log[#guard.log + 1] = { "press", clock }
  return true
end
function Adapter.releaseBlock() Adapter.blockDesired = false end
function Adapter.fireDodge()
  guard.dashAt, guard.dodgeUntil = clock + 1.05, clock + RTT + 0.29
  guard.dodgeFrom = clock + RTT
  guard.log[#guard.log + 1] = { "dash", clock }
  return true, "Back"
end
function Adapter.isHostile() return true end
function Adapter.bindServerOracle() end
function Adapter.bindVisualPackets() end
function Adapter.resolveWeaponReachMult() return 1 end

local live = { list = {}, ChildAdded = signal, ChildRemoved = signal }
function live:GetChildren() return self.list end
function Adapter.getEntityFolder() return live end

_G.__ClientCtxNS = {
  Version = "test", Cfg = cfg, Adapter = Adapter, Physics = {},
  Services = { RunService = { Heartbeat = { Connect = function(_, f) step = f end } }, LocalPlayer = {} },
  Catalogs = { ATTACKS = attacks, COUNTER_STANCES = {}, NON_THREATS = {}, PACKETS = {} },
  ParryCal = { watchLunge = function() end, lungeAhead = function() return 0 end, predict = function() end, offset = function() return 0 end },
  HitLearn = { hits = function() end, watch = function() end, hitLanded = function() end },
  Geometry = {
    pruneDebugHitboxes = function() end, drawDebugHitbox = function() end,
    computeTrackRemainingSec = function(position, hitAt) return hitAt - position end,
    evalHitbox = function() return true end,
    closestApproach = function(_, _, _, _, dt) return dt end,
  },
  getPingSec = function() return RTT end, isAlive = function() return true end,
  regConn = function(c) return c end, regCleanup = function() end,
}

local function attacker(id, startsAt)
  local track = { Animation = { AnimationId = "rbxassetid://" .. id }, Speed = 1, Length = 2, TimePosition = 0, IsPlaying = true,
    DidLoop = signal, Stopped = signal }
  local animator, onPlayed = {}, {}
  animator.AnimationPlayed = { Connect = function(_, f) onPlayed[#onPlayed + 1] = f return { Disconnect = function() end } end }
  function animator:IsA(class) return class == "Animator" end
  function animator:GetPlayingAnimationTracks() return {} end
  local body = root(5)
  body.CFrame.LookVector = vec(-1, 0, 0)
  local model = { Parent = true, DescendantAdded = signal, AncestryChanged = signal, track = track, startsAt = startsAt, spec = attacks[id], onPlayed = onPlayed }
  function model:IsA(class) return class == "Model" end
  function model:FindFirstChild(name) return name == "HumanoidRootPart" and body or nil end
  function model:WaitForChild() end
  function model:GetDescendants() return { animator } end
  function model:GetAttribute() end
  return model
end

-- Plays the attacks and returns what was sent and how every hit ended.
function play(rtt, ...)
  clock, RTT = 10, rtt
  guard = { log = {}, blocking = false, parryUntil = 0, dodgeUntil = 0, dodgeFrom = 0, dashAt = 0, lockUntil = 0, stunUntil = 0 }
  Adapter.blockDesired = false
  live.list = {}
  for i, swing in ipairs({ ... }) do live.list[i] = attacker(swing[1], clock + swing[2]) end
  local Engine = loadEngine()
  Engine.start()
  local out = { hits = {}, log = guard.log }
  while clock < 12.5 do
    clock = clock + FRAME
    if guard.arrivesAt and clock >= guard.arrivesAt then
      guard.arrivesAt, guard.blocking = nil, true
      guard.parryUntil, guard.lockUntil = clock + 0.25, clock + 0.9
    end
    if guard.blocking and clock >= guard.lockUntil then guard.blocking = false end
    for i, model in ipairs(live.list) do
      model.track.TimePosition = clock - model.startsAt
      if not model.started and clock >= model.startsAt then
        model.started = true
        for _, f in ipairs(model.onPlayed) do f(model.track) end
      end
      if not out.hits[i] and model.track.TimePosition >= model.spec.hitAt then
        if clock >= guard.dodgeFrom and clock <= guard.dodgeUntil then
          out.hits[i] = "dodged"
        elseif guard.blocking and clock <= guard.parryUntil and not model.spec.unparryable then
          out.hits[i] = "parried"
          guard.blocking, guard.parryUntil = false, clock + 0.08
          Adapter.blockDesired = false
        else
          out.hits[i] = "HIT"
          guard.stunUntil = clock + 0.65
        end
      end
    end
    step(FRAME)
  end
  return table.concat(out.hits, " "), #out.log
end

attacks["1"] = { name = "Swing", cat = "weapon", hitAt = 0.5, reach = 12 }
attacks["2"] = { name = "Heavy", cat = "weapon", hitAt = 0.5, reach = 12, unparryable = true, blockable = false }
attacks["3"] = { name = "Katana Swing 1", cat = "weapon", hitAt = 0.24, reach = 12 }
attacks["4"] = { name = "Katana Swing 2", cat = "weapon", hitAt = 0.5, reach = 12 }
"""

LOW, HIGH = 0.13, 0.34 # round trip in seconds; at HIGH a press on sight cannot reach an M1 in time

# name -> attacks as { id, start delay }, expected outcome, actions sent, round trip
SCENES = {
    "one swing": ("{'1', 0}", "parried", 1),
    "one heavy": ("{'2', 0}", "dodged", 1),
    "second swing 0.18 s later": ("{'1', 0}, {'1', 0.18}", "parried parried", 2),
    "second swing 0.30 s later": ("{'1', 0}, {'1', 0.30}", "parried parried", 2),
    "second swing 0.60 s later": ("{'1', 0}, {'1', 0.60}", "parried parried", 2),
    "three swings 0.32 s apart": ("{'1', 0}, {'1', 0.32}, {'1', 0.64}", "parried parried parried", 3),
    "heavy 0.10 s after a swing": ("{'1', 0}, {'2', 0.10}", "dodged dodged", None),
    "heavy 0.20 s after a swing": ("{'1', 0}, {'2', 0.20}", "parried dodged", 2),
    "heavy 0.30 s after a swing": ("{'1', 0}, {'2', 0.30}", "parried dodged", 2),
    "high ping, one swing": ("{'1', 0}", "parried", 1, HIGH),
    "high ping, M1 combo": ("{'3', 0}, {'3', 0.74}", "HIT parried", 1, HIGH),
    "high ping, fast M1 combo": ("{'3', 0}, {'3', 0.66}", "HIT parried", 1, HIGH),
    "high ping, no extra guard after a parried M1": ("{'4', 0}", "parried", 1, HIGH),
}


def luau_to_lua(src: str) -> str:
    return re.sub(r"([\w.\[\]]+) \+= ([^\n;]+?)(?=;| end\b|\n)", r"\1 = \1 + (\2)", src)


def main() -> int:
    path = Path(sys.argv[1]) if len(sys.argv) > 1 else ENGINE
    lua = LuaRuntime(unpack_returned_tuples=True)
    lua.globals().engineSource = luau_to_lua(path.read_text(encoding="utf8"))
    lua.execute("""
        local chunk = assert(load(engineSource, "engine"))
        function loadEngine() chunk() return _G.__ClientCtxNS.Engine end
    """)
    lua.execute(STAGE)
    failed = 0
    for name, (swings, want, count, *rtt) in SCENES.items():
        have, sent = lua.eval(f"function() return play({rtt[0] if rtt else LOW}, {swings}) end")()
        ok = have == want and count in (None, sent)
        failed += not ok
        print(f"{'ok  ' if ok else 'FAIL'} {name}: {have}, {sent} sent (want {want})")
    return 1 if failed else 0


if __name__ == "__main__":
    sys.exit(main())
