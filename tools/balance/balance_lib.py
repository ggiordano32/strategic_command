"""Shared helpers for tools/balance: code hash, plan loading, result loading, statistics."""
import hashlib, json, math, os, re, subprocess, sys

HERE = os.path.dirname(os.path.abspath(__file__))
ROOT = os.path.dirname(os.path.dirname(HERE))
OUT = os.path.join(HERE, "out")


def code_hash():
    """The OLD cache key: short hash of every file under sim/ and campaign/ (path + bytes, sorted). Kept so caches
    written before 2026-11-26 can still be read by naming them (`plan@<old hash>`); new runs use plan_hash(). An old cache
    is never taken for the new key on its own: the probe scripts and Godot version of an old run were not recorded."""
    h = hashlib.sha1()
    for top in ("sim", "campaign"):
        base = os.path.join(ROOT, top)
        for dp, dn, fn in os.walk(base):
            dn.sort()
            for f in sorted(fn):
                if f.endswith(".uid") or f.endswith(".import"):
                    continue
                p = os.path.join(dp, f)
                h.update(os.path.relpath(p, ROOT).encode() + b"\0")
                with open(p, "rb") as fh:
                    h.update(fh.read())
                h.update(b"\0")
    return h.hexdigest()[:10]


PROBE_SCRIPT = {"town_balance": "town_balance", "open_town": "open_town_probe", "sea": "sea_probe",
                "campaign_sim": "campaign_sim", "unit_probe": "unit_probe"}
_GODOT_VER = []


def godot_version():
    if not _GODOT_VER:
        try:
            out = subprocess.run([os.environ.get("GODOT", "godot"), "--version"], capture_output=True, text=True, timeout=60).stdout
            _GODOT_VER.append(out.strip().splitlines()[0] if out.strip() else "unknown")
        except (OSError, subprocess.SubprocessError):
            _GODOT_VER.append("unknown")
    return _GODOT_VER[0]


def probe_files(plan):
    """The test script the plan's probe runs and every .gd it preloads / loads under tests/, tools/, game/ (transitively)
    -> sorted list of repo-relative paths (sim/ and campaign/ are in the key already)."""
    start = "tests/%s.gd" % PROBE_SCRIPT.get(plan["probe"], plan["probe"])
    seen, todo = set(), [start]
    while todo:
        f = todo.pop()
        if f in seen or not os.path.isfile(os.path.join(ROOT, f)):
            continue
        seen.add(f)
        with open(os.path.join(ROOT, f), errors="replace") as fh:
            for m in re.finditer(r'(?:preload|load)\(\s*"res://([^"]+\.gd)"', fh.read()):
                r = m.group(1)
                if r.split("/")[0] in ("tests", "tools", "game"):
                    todo.append(r)
    return sorted(seen)


def plan_hash(plan):
    """The cache key of a plan: the old sim/ + campaign/ hash, the probe scripts it runs (and what they load) and
    the Godot version."""
    h = hashlib.sha1(code_hash().encode())
    for f in probe_files(plan):
        with open(os.path.join(ROOT, f), "rb") as fh:
            h.update(b"\0" + f.encode() + b"\0" + fh.read())
    h.update(b"\0godot " + godot_version().encode())
    return h.hexdigest()[:10]


def load_plan(path):
    with open(path) as f:
        plan = json.load(f)
    plan["name"] = os.path.splitext(os.path.basename(path))[0]
    return plan


def read_jsonl(path):
    rows = []
    if os.path.exists(path):
        with open(path) as f:
            for line in f:
                line = line.strip()
                if line.startswith("{"):
                    rows.append(json.loads(line))
    return rows


def resolve(spec):
    """A results spec -> results.jsonl path. Accepts a file, a run directory, 'plan' (current code) or 'plan@hash'."""
    if os.path.isfile(spec):
        return spec
    if os.path.isdir(spec):
        return os.path.join(spec, "results.jsonl")
    name, _, h = spec.partition("@")
    if not h:
        pf = os.path.join(HERE, "plans", name + ".json")
        if os.path.isfile(pf):
            h = plan_hash(load_plan(pf))
        else:
            h = code_hash()
    return os.path.join(OUT, name, h, "results.jsonl")


def wilson(k, n, z=1.96):
    """Wilson 95 % interval of a proportion, in percent: (centre, lo, hi, half-width)."""
    if n == 0:
        return (0.0, 0.0, 0.0, 0.0)
    p = k / n
    d = 1 + z * z / n
    c = (p + z * z / (2 * n)) / d
    hw = z * math.sqrt(p * (1 - p) / n + z * z / (4 * n * n)) / d
    return (100 * p, 100 * max(0, c - hw), 100 * min(1, c + hw), 100 * hw)


def median(v):
    v = sorted(v)
    if not v:
        return None
    m = len(v) // 2
    return v[m] if len(v) % 2 else (v[m - 1] + v[m]) / 2


def mean(v):
    v = list(v)
    return sum(v) / len(v) if v else None
