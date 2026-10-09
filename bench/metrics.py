import json, re, subprocess, sys
w, t, arm, n = sys.argv[1:5]
subprocess.run(["git", "-C", w, "add", "-A"], check=True)
diff = subprocess.run(["git", "-C", w, "diff", "--cached", "-U0", "--no-color"], capture_output=True, text=True).stdout
code = comments = test = 0; files = set(); f = ""
for line in diff.splitlines():
    if line.startswith("+++ "):
        f = line[6:] if line.startswith("+++ b/") else ""; continue
    if not line.startswith("+") or not f:
        continue
    files.add(f)
    body = line[1:].strip()
    if not body:
        continue
    if re.search(r"(^|/)(test|tests|__tests__)/|test_|_test\.|\.test\.|\.spec\.", f):
        test += 1
    elif body.startswith(("#", "//", "/*", "*", '"""')):
        comments += 1
    else:
        code += 1
try:
    r = json.load(open(f"{w}.json"))
except Exception:
    r = {}
deps_changed = any(x.endswith(("package.json", "requirements.txt", "pyproject.toml")) for x in files)
print(json.dumps({"task": t, "arm": arm, "run": int(n), "pass": open(f"{w}.rc").read().strip() == "0",
    "code": code, "comments": comments, "test_lines": test, "files": len(files), "deps_changed": deps_changed,
    "cost": r.get("total_cost_usd"), "ms": r.get("duration_ms"), "turns": r.get("num_turns"),
    "out_tokens": (r.get("usage") or {}).get("output_tokens"), "error": r.get("is_error", not r)}))
