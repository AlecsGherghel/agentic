#!/usr/bin/env bash
# Only ever touches the one edited file, and must never block or fail the tool
# call — a formatter that is missing or broken is not the edit's problem.
set -uo pipefail
. "${BASH_SOURCE[0]%/*}/_common.sh"
disabled format-on-edit && exit 0

FILE="$(jqr '.tool_input.file_path')"
[ -n "$FILE" ] && [ -f "$FILE" ] || exit 0
ROOT="$(git -C "${FILE%/*}" rev-parse --show-toplevel 2>/dev/null)"; [ -n "$ROOT" ] || exit 0
BIN="$ROOT/node_modules/.bin"
EXT="${FILE##*.}"
ran=""

case "$EXT" in
  js|jsx|ts|tsx|mjs|cjs|json|css|scss|less|html|md|yml|yaml)
    if [ -x "$BIN/biome" ] && ls "$ROOT"/biome.json* >/dev/null 2>&1; then
      "$BIN/biome" format --write "$FILE" >/dev/null 2>&1 && ran="biome"
    elif [ -x "$BIN/prettier" ]; then
      "$BIN/prettier" --write "$FILE" >/dev/null 2>&1 && ran="prettier"
    fi ;;
  py)
    # Only a formatter the repo opted into: a global one would rewrite whole
    # files in repos that never used it.
    PYPROJECT="$ROOT/pyproject.toml"
    if command -v ruff >/dev/null 2>&1 && { [ -f "$ROOT/ruff.toml" ] || [ -f "$ROOT/.ruff.toml" ] || grep -q '^\[tool\.ruff' "$PYPROJECT" 2>/dev/null; }; then
      ruff format "$FILE" >/dev/null 2>&1 && ran="ruff"
    elif command -v black >/dev/null 2>&1 && grep -q '^\[tool\.black' "$PYPROJECT" 2>/dev/null; then
      black -q "$FILE" >/dev/null 2>&1 && ran="black"
    fi ;;
  go)  command -v gofmt   >/dev/null 2>&1 && gofmt -w "$FILE"   >/dev/null 2>&1 && ran="gofmt" ;;
  rs)  command -v rustfmt >/dev/null 2>&1 && rustfmt "$FILE"    >/dev/null 2>&1 && ran="rustfmt" ;;
esac

[ -n "$ran" ] && printf '{"suppressOutput":true,"systemMessage":%s}\n' "$(jstr "formatted $(basename "$FILE") with $ran")"
exit 0
