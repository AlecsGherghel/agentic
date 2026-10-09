#!/usr/bin/env bash
# Spends real money: each session is a headless Claude run (~$0.15 on Opus).
# The two arms differ only in one section of context/AGENTS.md; user settings
# and CLAUDE.md are off (--setting-sources project,local) and Bash is disabled.
set -uo pipefail
BENCH="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

if [ "${1:-}" = "--one" ]; then
  OUT="$2"; T="$3"; ARM="$4"; N="$5"
  export PYTHONDONTWRITEBYTECODE=1
  W="$OUT/runs/$T-$ARM-$N"; rm -rf "$W"; mkdir -p "$OUT/runs"; cp -R "$BENCH/tasks/$T/repo" "$W"
  git -C "$W" init -q && git -C "$W" add -A && git -C "$W" -c user.email=b@b -c user.name=b commit -qm base
  ( cd "$W" && claude -p --setting-sources project,local --append-system-prompt-file "$OUT/$ARM.md" \
      --permission-mode acceptEdits --allowedTools Read Edit Write Glob Grep --disallowedTools Bash \
      --output-format json --no-session-persistence --max-turns 30 \
      < "$BENCH/tasks/$T/prompt.txt" > "$W.json" 2> "$W.err" )
  case "$(ls "$BENCH/tasks/$T/hidden")" in
    *.py) python3 -I "$BENCH/tasks/$T/hidden/check.py" "$W" > "$W.check" 2>&1 ;;
    *.js) node "$BENCH/tasks/$T/hidden/check.js" "$W" > "$W.check" 2>&1 ;;
  esac
  echo $? > "$W.rc"
  python3 -I "$BENCH/metrics.py" "$W" "$T" "$ARM" "$N" >> "$OUT/results.jsonl"
  exit 0
fi

case "${1:-}" in -h|--help) echo 'usage: bench/run.sh ["## Section heading" (default "## Lean code")] [runs per task and arm (default 3)]'; exit 0 ;; esac
SECTION="${1:-## Lean code}"; RUNS="${2:-3}"
OUT="$(mktemp -d "${TMPDIR:-/tmp}/agentic-bench.XXXXXX")"
python3 -I - "$BENCH/../context/AGENTS.md" "$SECTION" "$OUT" <<'PY' || exit 1
import re, sys
src, heading, out = sys.argv[1:4]
text = open(src).read()
start = text.find(heading + "\n")
if start < 0:
    sys.exit(f"no section {heading!r} in {src}")
nxt = re.search(r"^## ", text[start + len(heading):], re.M)
end = start + len(heading) + nxt.start() if nxt else len(text)
open(f"{out}/with.md", "w").write(text)
open(f"{out}/without.md", "w").write(text[:start] + text[end:])
PY

for t in "$BENCH"/tasks/*/; do for a in without with; do for n in $(seq 1 "$RUNS"); do
  echo "$(basename "$t") $a $n"
done; done; done | sort -R | xargs -P 4 -L 1 bash "$BENCH/run.sh" --one "$OUT"

python3 -I "$BENCH/analyze.py" "$OUT/results.jsonl"
echo "runs and diffs: $OUT"
