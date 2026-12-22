"""Moves catalog hit times to where hits were seen to land.

Reads parry-lab/data/hit_samples_*.txt and edits `hitAt` in src/03_catalogs.lua.
A time counts as measured when three or more samples, and a quarter of them all,
lie within 0.10 s. The same breathing form has one animation per weapon type and
the catalog gave them all one estimate, so a variant without samples of its own
takes the pooled time of the others.

    python -I parry-lab/tools/apply_hit_samples.py [--write]
"""
import re
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
CATALOG = ROOT / "src" / "03_catalogs.lua"
ENTRY = re.compile(r'^\t\["(\d+)"\] = \{ name = "([^"]+)".*?hitAt = ([\d.]+)')
VARIANT = re.compile(r"^(Dual Katanas|Axe and Flail|Whip Blade): ")
SPREAD, MIN_AGREE, MIN_SHARE, MIN_CHANGE = 0.10, 3, 0.25, 0.01


def densest(samples):
    ordered, best = sorted(samples), []
    for i, low in enumerate(ordered):
        group = [v for v in ordered[i:] if v - low <= SPREAD]
        if len(group) > len(best):
            best = group
    if len(best) < max(MIN_AGREE, len(ordered) * MIN_SHARE):
        return None
    mid = len(best) // 2
    return best[mid] if len(best) % 2 else (best[mid - 1] + best[mid]) / 2, len(best)


def main() -> int:
    samples = {}
    for path in sorted((ROOT / "parry-lab" / "data").glob("hit_samples_*.txt")):
        for line in path.read_text(encoding="utf8").splitlines():
            if line and not line.startswith("#"):
                anim, values = line.split(":")
                samples.setdefault(anim, []).extend(float(v) for v in values.split(","))

    lines = CATALOG.read_bytes().decode("utf8").split("\n")
    entries = [(i, m) for i, line in enumerate(lines) if (m := ENTRY.match(line)) and "release" not in line and "multiHits" not in line]
    pooled, estimates = {}, {}
    for _, m in entries:
        form = VARIANT.sub("", m[2])
        pooled.setdefault(form, []).extend(samples.get(m[1], []))
        if m[1] in samples:
            estimates.setdefault(form, set()).add(m[3])

    for i, m in entries:
        anim, name, old = m[1], m[2], float(m[3])
        form = VARIANT.sub("", name)
        found, source = densest(samples.get(anim, [])), "measured"
        if not found and "Swing" not in name and m[3] in estimates.get(form, ()):
            found, source = densest(pooled[form]), "other weapon"
        if not found or abs(found[0] - old) < MIN_CHANGE:
            continue
        print(f"{old:.3f} -> {found[0]:.3f}  {source:12} n={found[1]:<3} {name}")
        lines[i] = lines[i].replace(f"hitAt = {m[3]}", f"hitAt = {found[0]:.3f}", 1)

    if "--write" in sys.argv:
        CATALOG.write_bytes("\n".join(lines).encode("utf8"))
    return 0


if __name__ == "__main__":
    sys.exit(main())
