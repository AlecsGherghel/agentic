import json, os, statistics, sys
from collections import Counter, defaultdict
HERE = os.path.dirname(os.path.abspath(__file__))
rows = [json.loads(l) for l in open(sys.argv[1]) if l.strip()]

def trace(r):
    return bool((r.get("spawned") or 0) >= 1 and r.get("ran_check") and r.get("ran_review") and (r.get("commits") or 0) >= 1 and r.get("report"))

def med(rs, key):
    v = [r[key] for r in rs if r.get(key) is not None]
    return statistics.median(v) if v else None

def fmt(v, spec=""):
    return "-" if v is None else format(v, spec)

def needs_test(task):
    try:
        return open(os.path.join(HERE, "tasks", task, "needs_test")).read().strip() == "yes"
    except OSError:
        return False

print(f"{len(rows)} runs")
for tier in sorted({str(r.get("tier")) for r in rows}):
    sub = [r for r in rows if str(r.get("tier")) == tier]
    by = defaultdict(list)
    for r in sub:
        by[(r.get("task", "-"), r.get("arm", "-"))].append(r)
    print(f"\ntier {tier}")
    print(f"{'task':18} {'arm':10} {'pass':>5} {'stage':10} {'trace':>6} {'code':>5} {'tests':>5} {'cost$':>6} {'sec':>5}")
    for (task, arm), rs in sorted(by.items()):
        stage = Counter(r.get("stage") for r in rs).most_common(1)[0][0]
        k = sum(bool(r.get("pass")) for r in rs)
        ms = med(rs, "ms")
        print(f"{task:18} {arm:10} {f'{k}/{len(rs)}':>5} {fmt(stage):10} {f'{sum(map(trace, rs))}/{len(rs)}':>6} "
              f"{fmt(med(rs, 'code_added')):>5} {fmt(med(rs, 'test_added')):>5} {fmt(med(rs, 'cost'), '.3f'):>6} {fmt(ms and ms / 1000, '.0f'):>5}")

for arm in sorted({r.get("arm", "-") for r in rows}):
    rs = [r for r in rows if r.get("arm", "-") == arm]
    print(f"\n{arm}: cost total ${sum(r.get('cost') or 0 for r in rs):.2f}, pass {sum(bool(r.get('pass')) for r in rs)}/{len(rs)}, "
          f"trace {sum(map(trace, rs))}/{len(rs)}, fix rounds {sum(r.get('fix_rounds') or 0 for r in rs)}, "
          f"findings {sum(r.get('review_findings') or 0 for r in rs)}, blocking open {sum(r.get('review_blocking_open') or 0 for r in rs)}")
    need = [r for r in rs if needs_test(r.get("task", ""))]
    if need:
        print(f"  tested where needed: {sum((r.get('test_added') or 0) > 0 for r in need)}/{len(need)} (needs_test is a hand sort)")
