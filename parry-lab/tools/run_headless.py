"""Runs the harness on LuaJIT with tools/shim.lua. Usage:
  python tools/run_headless.py            full run + mutants, writes reports/
  python tools/run_headless.py quick      quick suite on the unmodified core only
"""
import sys, json, time
from pathlib import Path
from multiprocessing import Pool

LAB = Path(__file__).resolve().parent.parent
SHARDS = 24
FULL = ["matrix", "forward", "cone", "channelB", "fixtures", "adversarial", "robustness", "asIs"]
QUICK = ["matrix", "forward", "cone", "channelB", "fixtures", "adversarial", "asIs"]


def read(rel):
    return (LAB / rel).read_text(encoding="utf-8")


def plain(value):
    from lupa.luajit21 import lua_type
    if lua_type(value) != "table":
        if value in (float("inf"), float("-inf")):
            return None
        return value.decode() if isinstance(value, bytes) else value
    keys = list(value.keys())
    if keys and all(isinstance(k, int) for k in keys):
        return [plain(value[i]) for i in range(1, len(keys) + 1)]
    return {str(k): plain(value[k]) for k in keys}


def harness(runtime_source):
    from lupa.luajit21 import LuaRuntime
    lua = LuaRuntime(unpack_returned_tuples=True)
    lua.execute(read("tools/shim.lua"))
    load = lambda rel: lua.execute(read(rel))
    make = load("studio_sandbox/HarnessRunner.lua")
    built = make(load("../03_anim_catalog.lua"), load("studio_sandbox/ProvisionalSimProfile.lua"), load("studio_sandbox/AttackDriver.lua"))
    return lua, built, lua.execute(runtime_source)


def mutants():
    from lupa.luajit21 import LuaRuntime
    source, out = read("04_timing_runtime.lua"), []
    for row in plain(LuaRuntime().execute(read("studio_sandbox/Mutants.lua"))):
        text = source
        for find, replace in zip(row[1::2], row[2::2]):
            if text.count(find) != 1:
                raise SystemExit(f"mutant '{row[0]}': pattern found {text.count(find)} times: {find[:70]!r}")
            text = text.replace(find, replace)
        out.append((row[0], text))
    return out


def job(args):
    name, source, sections, shard, shards, quick = args
    started = time.time()
    try:
        lua, h, runtime = harness(source)
        opts = lua.table_from({"shard": shard, "shards": shards, "quick": quick, "only": lua.table_from({s: True for s in sections})})
        result = h.run(runtime, opts)
        return name, plain(result), plain(h.violations(result)) or [], time.time() - started
    except Exception as error:  # a mutant that crashes is a detected mutant
        return name, None, ["error: " + str(error).splitlines()[0]], time.time() - started


def merge(results):
    out = None
    for r in results:
        if out is None:
            out = r
            for k in ("failures", "adversarial", "robustness"):
                out[k] = list(out[k] or [])
            for k in ("moves", "cells", "fixtures", "touched", "asIs"):
                out[k] = dict(out[k] or {})
            continue
        for k, v in r["tally"].items():
            a = out["tally"][k]
            out["tally"][k] = (min(x for x in (a, v, 1e9) if x is not None)) if k == "minMarginMs" else a + v
        for k in ("failures", "adversarial", "robustness"):
            out[k] += list(r[k] or [])
        for k in ("vfxDelays", "baited"):
            out[k] += r[k]
        out["asIs"].update(r["asIs"] or {})
        for k, n in (r["touched"] or {}).items():
            out["touched"][k] = out["touched"].get(k, 0) + n
        for k, m in (r["moves"] or {}).items():
            t = out["moves"].setdefault(k, {"margins": [], "low": [], "underFrame": 0})
            t["margins"] = list(t["margins"]) + list(m["margins"]); t["low"] = list(t["low"]) + list(m["low"]); t["underFrame"] += m["underFrame"]
        for name in ("cells", "fixtures"):
            for k, c in (r[name] or {}).items():
                t = out[name].get(k)
                if not t:
                    out[name][k] = c
                    continue
                for f, v in c.items():
                    if f == "minMs":
                        t[f] = min((x for x in (t.get(f), v) if x is not None), default=None)
                    elif f == "outcomes":
                        t[f] = dict(t[f] or {})
                        for o, n in (v or {}).items():
                            t[f][o] = t[f].get(o, 0) + n
                    else:
                        t[f] += v
    return out


if __name__ == "__main__":
    mode = sys.argv[1] if len(sys.argv) > 1 else "full"
    source = read("04_timing_runtime.lua")
    began = time.time()
    with Pool(4) as pool:
        if mode == "quick":
            parts = pool.map(job, [("core", source, QUICK, i, 4, True) for i in range(4)], chunksize=1)
            result = merge([p[1] for p in parts if p[1]])
            for p in parts:
                if p[1] is None:
                    print(p[2])
            print(json.dumps(result["tally"], indent=1))
            print("\n".join(result["failures"][:40]))
            for row in result["adversarial"]:
                print(("ok  " if not row["failed"] else "FAIL"), row["name"], f'{row["runs"] - row["failed"]}/{row["runs"]}', row["first"])
            print(json.dumps(result["asIs"]))
        else:
            jobs = [("core", source, FULL, i, SHARDS, False) for i in range(SHARDS)]
            parts = list(pool.imap_unordered(job, jobs))
            crashed = [p[2] for p in parts if p[1] is None]
            if crashed:
                raise SystemExit(crashed)
            result = merge([p[1] for p in parts])
            print("core", json.dumps(result["tally"]), f"{time.time() - began:.0f}s")
            kills = pool.map(job, [(n, s, QUICK, 0, 1, True) for n, s in mutants()], chunksize=1)
            result["mutants"] = [{"name": k[0], "killedBy": k[2]} for k in kills]
            for k in kills:
                print("KILLED  " if k[2] else "SURVIVED", k[0], k[2][:3])
            (LAB / "reports/results.json").write_text(json.dumps(result), encoding="utf-8")
    print(f"{time.time() - began:.0f}s")
