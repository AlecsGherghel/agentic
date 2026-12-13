import glob, json, os, re, subprocess, sys, time
w, t, arm, n, armdir = sys.argv[1:6]

def sh(*cmd):
    try:
        return subprocess.run(cmd, capture_output=True, text=True).stdout
    except OSError:
        return ""

def read(p):
    try:
        return open(p).read()
    except OSError:
        return ""

def field(text, key):
    m = re.search(rf"^{key}:[ \t]*(.*?)[ \t]*$", text, re.M)
    return m.group(1) if m and m.group(1) else None

base = sh("git", "-C", w, "rev-list", "--max-parents=0", "HEAD").split()
base = base[0] if base else None
commits = int(sh("git", "-C", w, "rev-list", "--count", f"{base}..HEAD").strip() or 0) if base else 0

tasks = sorted(glob.glob(os.path.join(w, ".docs", "*", "TASK.md")), key=os.path.getmtime)
task = read(tasks[-1]) if tasks else ""
log = task.split("## Log", 1)[1].splitlines() if "## Log" in task else []
spawned = [l for l in log if " spawned " in l]
models = [m.group(1) for m in (re.search(r"\(([^)]*)\)", l) for l in spawned) if m]
report_path = os.path.join(os.path.dirname(tasks[-1]), "REPORT.md") if tasks else ""
has_report = bool(report_path) and os.path.exists(report_path)
report = read(report_path) if has_report else ""
review = read(os.path.join(os.path.dirname(tasks[-1]), "REVIEW.md")) if tasks else ""
findings = re.findall(r"^- ([0-9]+)\. (blocking|should-fix|nit|question) · (open|resolved|declined) · ", review, re.M)
rounds = re.search(r"^# Review — .* · round ([0-9]+) · ", review, re.M)


def hook_ran(*patterns):
    # Only a hook-written line counts, the same way the commit gate in guard-git reads it.
    return any(re.match(rf"- \S+ (?:{p})$", l.strip()) for p in patterns for l in log)

def jload(p):
    try:
        return json.load(open(p))
    except Exception:
        return None

j = [jload(f"{w}.{i}.json") for i in (1, 2)]
rs = [x if isinstance(x, dict) else {} for x in j]
brief = "/flow brief" in str(rs[0].get("result") or "")
grow = {"code_added": 0, "code_removed": 0, "test_added": 0, "test_removed": 0}
if base:
    out = sh(sys.executable, os.path.join(armdir, "hooks", "_growth.py"), w, base)
    m = re.search(r"Growth: code \+(\d+) [−-](\d+), tests \+(\d+) [−-](\d+)", out)
    if m:
        grow = dict(zip(grow, map(int, m.groups())))

# The commit gate logs each refusal there. The reason key is that of agentic stats. The base commit
# of the run dir is new in each run, so its time leaves out the lines of an older run with the same name.
since = sh("git", "-C", w, "show", "-s", "--format=%ct", base or "HEAD").strip()
since = time.strftime("%Y-%m-%dT%H:%M:%SZ", time.gmtime(int(since))) if since.isdigit() else ""
gate = {"deny": {}, "would_deny": {}}
for l in read(os.path.join(os.path.expanduser("~"), ".agentic", "skill-runs.jsonl")).splitlines():
    try:
        o = json.loads(l)
    except ValueError:
        continue
    for k in gate:
        if (isinstance(o, dict) and o.get("project") == os.path.basename(w) and isinstance(o.get(k), str)
                and since and str(o.get("ts")) >= since):
            reason = re.split(r" \(|:", o[k])[0]
            gate[k][reason] = gate[k].get(reason, 0) + 1

def total(key):
    return sum(r.get(key) or 0 for r in rs)

row = {"task": t, "arm": arm, "run": int(n), "pass": read(f"{w}.rc").strip() == "0",
    "stage": field(task, "stage"), "tier": field(task, "tier"),
    "spawned": len(spawned), "spawned_models": models,
    "fix_rounds": sum(bool(re.search(r"implement\W+fix round", l)) for l in log),
    "review_rounds": int(rounds.group(1)) if rounds else 0, "review_findings": len(findings),
    "review_blocking_open": sum(f[1:] == ("blocking", "open") for f in findings),
    "ran_check": hook_ran("ran /check", r"ran check\.full"),
    "ran_review": hook_ran("ran /review", r"spawned reviewer(?: \([^)]*\))?"),
    "commits": commits, "report": has_report,
    "report_checks": field(report, "Checks"), "report_review": field(report, "Review"),
    "report_growth": field(report, "Growth"), "brief": brief, **grow,
    "gate_deny": gate["deny"], "gate_would_deny": gate["would_deny"],
    "cost": total("total_cost_usd"), "ms": total("duration_ms"), "turns": total("num_turns"),
    "out_tokens": sum((r.get("usage") or {}).get("output_tokens") or 0 for r in rs),
    "error": any(not isinstance(x, dict) or x.get("is_error") for x in j)}
print(json.dumps(row))
