import json, math, statistics, sys
from collections import defaultdict

rows = [json.loads(l) for l in open(sys.argv[1]) if l.strip()]
by = defaultdict(list)
for r in rows:
    by[(r["task"], r["arm"])].append(r)
tasks = sorted({r["task"] for r in rows})

def med(task, arm, key):
    vals = [r.get(key) for r in by[(task, arm)] if r.get(key) is not None]
    return statistics.median(vals) if vals else None

print(f"{len(rows)} runs\n")
print(f"{'task':14} {'arm':8} {'pass':>5} {'code':>5} {'gz':>5} {'cmts':>5} {'tests':>6} {'files':>5} {'out_tok':>8} {'cost$':>6} {'sec':>5}")
for t in tasks:
    for a in ("without", "with"):
        rs = by[(t, a)]
        if not rs:
            continue
        p = sum(r["pass"] for r in rs)
        tw = sum(r["test_lines"] > 0 for r in rs)
        gz = med(t, a, "gz"); gz = "-" if gz is None else gz
        print(f"{t:14} {a:8} {p}/{len(rs):<3} {med(t,a,'code'):>5} {gz:>5} {med(t,a,'comments'):>5} {tw}/{len(rs):<4} {med(t,a,'files'):>5} "
              f"{med(t,a,'out_tokens'):>8} {med(t,a,'cost'):>6.3f} {med(t,a,'ms')/1000:>5.0f}")

print("\nwith / without, geometric mean of per-task median ratios (below 1 = the section shrinks it):")
for key in ("code", "out_tokens", "cost", "ms", "turns"):
    ratios, better, worse = [], 0, 0
    for t in tasks:
        b, l = med(t, "without", key), med(t, "with", key)
        if b is None or l is None:
            continue
        # +1 only for counts, which can be zero; it would wash out dollars.
        ratios.append((l + 1) / (b + 1) if key in ("code", "turns") else l / b)
        better += l < b
        worse += l > b
    g = math.exp(sum(map(math.log, ratios)) / len(ratios))
    print(f"  {key:10} {g:6.2f}  ({(g-1)*100:+.0f}%)   smaller with it on {better}/{len(ratios)}, larger on {worse}")

for a in ("without", "with"):
    rs = [r for r in rows if r["arm"] == a]
    print(f"\n{a}: pass {sum(r['pass'] for r in rs)}/{len(rs)}, wrote tests {sum(r['test_lines']>0 for r in rs)}/{len(rs)}, "
          f"comment lines total {sum(r['comments'] for r in rs)}, errors {sum(bool(r['error']) for r in rs)}, "
          f"cost total ${sum(r['cost'] or 0 for r in rs):.2f}")
    need = [r for r in rs if r.get("needs_test") == "yes"]
    if need:
        print(f"  tested where needed: {sum(r['test_lines'] > 0 for r in need)}/{len(need)} (needs_test is a hand sort)")
