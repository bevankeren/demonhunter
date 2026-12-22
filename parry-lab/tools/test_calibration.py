"""Headless check of src/04c_parry_calibration.lua and src/04d_hit_learning.lua on lupa.

The modules are Luau; lupa runs plain Lua, so the few Luau-only forms they use
(`+=`, `table.clone`, `math.clamp`) are shimmed here. This proves the learning
logic (offset sign, clamp, rejection of unrelated or ambiguous outcomes), not
Roblox behaviour.

    python -I parry-lab/tools/test_calibration.py
"""
import re
import sys
from pathlib import Path

from lupa import LuaRuntime

SRC = Path(__file__).resolve().parents[2] / "src"
MODULES = ("04c_parry_calibration.lua", "04d_hit_learning.lua")

PRELUDE = """
local signal = { Connect = function() return {} end }
local disk = {}
writefile = function(path, data) disk[path] = data end
readfile = function(path) return disk[path] end
isfile = function(path) return disk[path] ~= nil end
makefolder = function() end
isfolder = function() return true end
game = { PlaceVersion = 1066, GetService = function() return { Heartbeat = signal } end }
_G.__ClientCtxNS = {
  Services = {
    -- The files stay in memory; a copy is all "encoding" has to do.
    HttpService = {
      JSONEncode = function(_, t) local c = {} for k, v in pairs(t) do c[k] = v end return c end,
      JSONDecode = function(_, t) return t end,
    },
    LocalPlayer = { CharacterAdded = signal },
  },
  Catalogs = { ATTACKS = { ["111"] = { hitAt = 0.4 }, ["222"] = { hitAt = 0.5 }, H1 = { hitAt = 0.3 } } },
  isAlive = function() return true end,
  regConn = function(c) return c end,
  regCleanup = function() end,
}
table.clear = function(t) for k in pairs(t) do t[k] = nil end end
math.clamp = function(v, lo, hi) return math.max(lo, math.min(hi, v)) end
"""

SCENARIOS = """
function()
  local Cal = _G.__ClientCtxNS.ParryCal
  local out = {}

  for i = 1, 5 do                                  -- catalog is 50 ms early
    local t = i * 3
    Cal.predict("a" .. i .. "#1", "A", t, t - 0.4)
    Cal.resolve(t + 0.05)
  end
  out.late_swing_offset = Cal.offset("A")

  Cal.resolve(100)                                 -- damage with nothing in flight
  out.rejected_unrelated = Cal.Rejected

  Cal.predict("x#1", "B", 200, 199.6)              -- two swings 40 ms apart
  Cal.predict("y#1", "C", 200.04, 199.6)
  local before = Cal.Accepted
  Cal.resolve(200.02)
  out.ambiguous_accepted = Cal.Accepted - before

  for i = 1, 4 do                                  -- swing lands 80 ms earlier
    local t = 300 + i * 3
    Cal.predict("d" .. i .. "#1", "D", t, t - 0.4)
    Cal.resolve(t - 0.08)
  end
  out.early_swing_offset = Cal.offset("D")

  for i = 1, 4 do                                  -- 300 ms error is capped
    local t = 400 + i * 3
    Cal.predict("e" .. i .. "#1", "E", t, t - 0.4)
    Cal.resolve(t + 0.30)
  end
  out.capped_offset = Cal.offset("E")

  Cal.predict("f1#1", "F", 500, 499.6); Cal.resolve(500.05)
  out.one_sample = Cal.offset("F")
  Cal.predict("f2#1", "F", 503, 502.6); Cal.resolve(503.07)
  out.agreeing_pair = Cal.offset("F")

  Cal.predict("g1#1", "G", 510, 509.6); Cal.resolve(510.10)
  Cal.predict("g2#1", "G", 513, 512.6); Cal.resolve(512.95)
  out.disagreeing_pair = Cal.offset("G")

  for i = 1, 3 do                                  -- saved, then one catalog entry is corrected
    for _, id in ipairs({ "111", "222" }) do
      local t = 600 + i * 6 + (id == "222" and 3 or 0)
      Cal.predict(id .. i, id, t, t - 0.4); Cal.resolve(t + 0.06)
    end
  end
  Cal.save()
  Cal.reset()
  _G.__ClientCtxNS.Catalogs.ATTACKS["222"].hitAt = 0.44
  Cal.start()
  out.reloaded_same_catalog = Cal.offset("111")
  out.reloaded_corrected_catalog = Cal.offset("222")

  -- Lunges: a flat vector is enough, the module only subtracts positions and takes dot products
  local V = {}
  V.__index = V
  V.__sub = function(a, b) return setmetatable({ x = a.x - b.x }, V) end
  V.Dot = function(a, b) return a.x * b.x end
  local function v(x) return setmetatable({ x = x }, V) end
  -- Stands for `still` seconds of the last 0.45, then covers `studs`; or walks the whole time at `speed`
  local function swing(id, studs, speed, still)
    local view, pos = nil, 0
    for ms = 450, 0, -10 do
      local rem = ms / 1000
      local dashing = rem < 0.45 - still
      local velocity = dashing and studs / (0.45 - still) or speed
      if ms < 450 then pos = pos + velocity * 0.01 end
      view = Cal.watchLunge(view, id, rem, v(pos), v(1), v(velocity))
    end
  end
  for _ = 1, 3 do swing("111", 18, 0, 0.25) end
  out.lunge_from_standstill = Cal.lungeStuds("111")
  for _ = 1, 3 do swing("W", 0, 16, 0.45) end
  out.walking_is_no_lunge = Cal.lungeStuds("W")
  swing("S", 18, 0, 0.25)
  out.single_lunge_not_trusted = Cal.lungeStuds("S")

  local view = Cal.watchLunge(nil, "111", 0.4, v(0), v(1), v(0))
  out.ahead_before_dash = Cal.lungeAhead(view, "111", 0.4, v(0), v(0))
  out.ahead_not_counted_twice = Cal.lungeAhead(view, "111", 0.1, v(8), v(90))
  out.ahead_other_animation = Cal.lungeAhead(view, "W", 0.4, v(0), v(0))
  Cal.save()
  Cal.reset()
  out.lunge_after_reset = Cal.lungeStuds("111")
  Cal.Running = false
  Cal.start()
  out.lunge_reloaded = Cal.lungeStuds("111")

  -- Hit learning: positions where the damage of an animation landed
  local Learn = _G.__ClientCtxNS.HitLearn
  local function learn(id, list)
    for _, p in ipairs(list) do Learn.addSample(id, p) end
    return Learn.hits(id) or {}
  end
  out.two_samples_not_enough = #learn("H2", { 0.58, 0.57 })
  out.corrected_time = learn("H1", { 0.55, 0.57, 0.62, 0.58 })[1]
  local double = learn("HH", { 0.30, 0.71, 0.31, 0.29, 0.70, 0.72 })
  out.double_hit_count, out.double_hit_first, out.double_hit_second = #double, double[1], double[2]
  out.scattered_damage = #learn("HX", { 0.1, 0.3, 0.5, 0.7, 0.9, 1.1 })
  out.stray_ignored = #learn("HS", { 0.40, 0.41, 0.39, 0.42, 0.95, 0.12 })

  local P = {}
  P.__sub = function(a, b) return { Magnitude = math.abs(a.x - b.x) } end
  local function body(x)
    local root = { Position = setmetatable({ x = x }, P) }
    return { Parent = true, FindFirstChild = function() return root end }
  end
  local victim, attacker, other = body(0), body(6), body(9)
  local function play(model, id, position, spec)
    Learn.watch(model, { IsPlaying = true, TimePosition = position }, id, spec or { reach = 14 })
  end
  play(attacker, "L1", 0.4)
  local count = Learn.Accepted
  Learn.hitLanded(victim); Learn.hitLanded(victim)  -- damage and spark of the same hit
  out.one_hit_one_sample = Learn.Accepted - count
  play(other, "L2", 0.2)
  count = Learn.Accepted
  Learn.hitLanded(victim)
  out.two_attackers_rejected = Learn.Accepted - count
  Learn.hitLanded(body(200))
  out.out_of_reach_rejected = Learn.Accepted - count
  Learn.save(); Learn.reset(); Learn.Running = false; Learn.start()
  out.hits_reloaded = (Learn.hits("H1") or {})[1] or 0
  return out
end
"""


def luau_to_lua(src: str) -> str:
    src = re.sub(r"([A-Za-z_][\w.]*)\s*\+=\s*(\d+)", r"\1 = \1 + \2", src)
    return re.sub(
        r"table\.clone\((\w+)\)",
        r"(function(t) local c = {} for i, v in ipairs(t) do c[i] = v end return c end)(\1)",
        src,
    )


def main() -> int:
    lua = LuaRuntime(unpack_returned_tuples=True)
    lua.execute(PRELUDE)
    loader = lua.eval("function(code) local f, e = load(code, 'cal') if not f then error(e) end return f() end")
    for name in MODULES:
        loader(luau_to_lua((SRC / name).read_text(encoding="utf8")))
    got = lua.eval(SCENARIOS)()

    expected = {
        "late_swing_offset": (0.05, 1e-6),
        "early_swing_offset": (-0.08, 1e-6),
        "capped_offset": (0.12, 1e-6),
        "one_sample": (0.0, 1e-9),
        "agreeing_pair": (0.06, 1e-6),
        "disagreeing_pair": (0.0, 1e-9),
        "reloaded_same_catalog": (0.06, 1e-6),
        "reloaded_corrected_catalog": (0.0, 1e-9),
        "rejected_unrelated": (1, 0),
        "ambiguous_accepted": (0, 0),
        "lunge_from_standstill": (18, 0.5),
        "walking_is_no_lunge": (0, 0),
        "single_lunge_not_trusted": (0, 0),
        "ahead_before_dash": (18, 0.5),
        "ahead_not_counted_twice": (1, 0.5),
        "ahead_other_animation": (0, 0),
        "lunge_after_reset": (0, 0),
        "lunge_reloaded": (18, 0.5),
        "two_samples_not_enough": (0, 0),
        "corrected_time": (0.58, 1e-6),
        "double_hit_count": (2, 0),
        "double_hit_first": (0.30, 0.011),
        "double_hit_second": (0.71, 0.011),
        "scattered_damage": (0, 0),
        "stray_ignored": (1, 0),
        "one_hit_one_sample": (1, 0),
        "two_attackers_rejected": (0, 0),
        "out_of_reach_rejected": (0, 0),
        "hits_reloaded": (0.58, 1e-6),
    }
    failed = 0
    for key, (want, tol) in expected.items():
        have = got[key]
        ok = abs(have - want) <= tol
        failed += not ok
        print(f"{'ok  ' if ok else 'FAIL'} {key}: {have} (want {want})")
    return 1 if failed else 0


if __name__ == "__main__":
    sys.exit(main())
