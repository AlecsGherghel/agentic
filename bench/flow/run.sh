#!/usr/bin/env bash
# Spends real money: every run is two headless /flow turns. Bash 3.2 (macOS): no
# associative arrays, no mapfile, and no possibly-empty "${array[@]}" under set -u.
set -uo pipefail
FLOW="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="$(cd "$FLOW/../.." && pwd)"
USAGE='usage: bench/flow/run.sh [--dry-run] [--yes] [--out DIR] [--arms NAME=REF,NAME=REF] [--runs N] [--model M] TASK...'
die() { echo "run.sh: $*" >&2; exit 1; }

DRY=; YES=; OUT=; ARMS=HEAD=HEAD,worktree=worktree; RUNS=1; MODEL=; TASKS=
while [ $# -gt 0 ]; do
  case "$1" in
    -h|--help) echo "$USAGE"; exit 0 ;;
    --dry-run) DRY=1 ;;
    --yes) YES=1 ;;
    --out) OUT="${2:?--out needs a directory}"; shift ;;
    --arms) ARMS="${2:?--arms needs NAME=REF,NAME=REF}"; shift ;;
    --runs) RUNS="${2:?--runs needs a number}"; shift ;;
    --model) MODEL="${2:?--model needs a model}"; shift ;;
    -*) echo "$USAGE" >&2; exit 1 ;;
    *) TASKS="$TASKS $1" ;;
  esac
  shift
done
if [ -z "$TASKS" ]; then echo "$USAGE"; echo "tasks:"; ls "$FLOW/tasks"; exit 0; fi
case "$RUNS" in ''|*[!0-9]*|0) die "--runs must be a positive number" ;; esac
for t in $TASKS; do [ -f "$FLOW/tasks/$t/prompt.txt" ] || die "no task $t in $FLOW/tasks"; done
ARM_LIST="$(echo "$ARMS" | tr ',' ' ')"

NT=$(set -- $TASKS; echo $#); NA=$(set -- $ARM_LIST; echo $#)
SESSIONS=$((NT * NA * RUNS))
if [ -z "$DRY$YES" ]; then
  echo "$SESSIONS runs, two turns each, about \$2 per run: ~\$$((SESSIONS * 2)). Re-run with --yes to spend."
  exit 2
fi

[ -n "$OUT" ] || OUT="$(mktemp -d "${TMPDIR:-/tmp}/agentic-floweval.XXXXXX")"
mkdir -p "$OUT/runs" && OUT="$(cd "$OUT" && pwd)" || die "cannot create $OUT"
[ -n "$DRY" ] || : > "$OUT/results.jsonl"

for a in $ARM_LIST; do
  name="${a%%=*}"; ref="${a#*=}"; A="$OUT/arm-$name"
  rm -rf "$A" "$OUT/home-$name"; mkdir -p "$A"
  if [ "$ref" = worktree ]; then
    for d in skills hooks agents context lib; do cp -R "$REPO_ROOT/$d" "$A/" || die "cannot copy $d"; done
  else
    git -C "$REPO_ROOT" archive "$ref" skills hooks agents context lib | tar -x -C "$A" || die "cannot export $ref"
  fi
  AGENTIC_HOOKS= HOME="$OUT/home-$name" node "$A/lib/settings.mjs" merge "$A/settings.json" "$A" >/dev/null \
    || die "arm $name: settings merge failed"
  grep -q "$A/hooks/guard-git.sh" "$A/settings.json" || die "arm $name: settings.json does not register its hooks"
done

for t in $TASKS; do
  PROMPT="/flow \"$(cat "$FLOW/tasks/$t/prompt.txt")\""
  for a in $ARM_LIST; do
    name="${a%%=*}"; A="$OUT/arm-$name"; n=1
    FLAGS=(--setting-sources project,local --settings "$A/settings.json" --permission-mode bypassPermissions --output-format json)
    [ -n "$MODEL" ] && FLAGS+=(--model "$MODEL")
    while [ "$n" -le "$RUNS" ]; do
      W="$OUT/runs/$t-$name-$n"
      rm -rf "$W" "$W".*
      bash "$FLOW/fixture.sh" "$W" || die "fixture failed for $W"
      mkdir -p "$W/.claude/skills" "$W/.claude/agents"
      for s in "$A"/skills/*/; do s="${s%/}"; ln -s "$s" "$W/.claude/skills/$(basename "$s")"; done
      for f in "$A"/agents/*; do ln -s "$f" "$W/.claude/agents/$(basename "$f")"; done
      printf '@%s\n' "$A/context/AGENTS.md" > "$W/CLAUDE.md"
      [ -z "$(git -C "$W" status --porcelain)" ] || die "$W: the overlays show in git status"

      if [ -n "$DRY" ]; then
        printf 'cd %q && claude -p' "$W"; printf ' %q' "${FLAGS[@]}" --max-turns 20 "$PROMPT"; echo
        printf 'cd %q && claude -p --resume <session_id>' "$W"; printf ' %q' "${FLAGS[@]}" --max-turns 80 go; echo
        n=$((n+1)); continue
      fi

      echo "== $t $name $n"
      ( cd "$W" && claude -p "${FLAGS[@]}" --max-turns 20 "$PROMPT" > "$W.1.json" 2> "$W.1.err" )
      SID="$(python3 -I -c 'import json,sys; print(json.load(open(sys.argv[1]))["session_id"])' "$W.1.json" 2>/dev/null)"
      # A second turn that ends non-zero (max-turns, say) may still have committed a
      # fix, so the hidden check runs whenever there was a session; metrics records the error.
      if [ -n "$SID" ]; then
        ( cd "$W" && claude -p --resume "$SID" "${FLAGS[@]}" --max-turns 80 go > "$W.2.json" 2> "$W.2.err" )
        node "$FLOW/tasks/$t/hidden/check.js" "$W" > "$W.check" 2>&1
        echo $? > "$W.rc"
      else
        echo 99 > "$W.rc"
      fi
      # Growth is measured with the current repo's tool, not the arm's, so two arms share one scale.
      python3 -I "$REPO_ROOT/bench/flow/metrics.py" "$W" "$t" "$name" "$n" "$REPO_ROOT" >> "$OUT/results.jsonl"
      n=$((n+1))
    done
  done
done
echo "$OUT"
