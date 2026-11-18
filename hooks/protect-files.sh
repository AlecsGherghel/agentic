#!/usr/bin/env bash
# Deliberately does NOT tell a harness write from a normal edit: the event
# carries no skill identity. Skills limit their own write paths.
# Sees only the edit tools: a shell redirect or `sed -i` into .env gets past it.
set -uo pipefail
. "${BASH_SOURCE[0]%/*}/_common.sh"
disabled protect-files && exit 0

FILE="$(jqr '.tool_input.file_path')"
[ -n "$FILE" ] || FILE="$(jqr '.tool_input.notebook_path')"
[ -n "$FILE" ] || exit 0
case "$FILE" in /*) ;; *) FILE="$HOOK_CWD/$FILE" ;; esac
BASE="${FILE##*/}"

case "$BASE" in
  .env.example|.env.sample|.env.template|.env.dist) exit 0 ;;
  .env|.env.*|.envrc)
    deny "$BASE holds secrets. Edit it yourself, or put the change in .env.example instead." ;;
esac

case "$BASE" in
  package-lock.json|yarn.lock|pnpm-lock.yaml|poetry.lock|Cargo.lock|Gemfile.lock|composer.lock|uv.lock)
    deny "$BASE is generated. Change the manifest and let the package manager rewrite the lockfile." ;;
esac

# Existing only: creating a config is setting up a tool, editing one is
# usually silencing it.
if [ -e "$FILE" ]; then
  case "$BASE" in
    .eslintrc*|eslint.config.*|.prettierrc*|prettier.config.*|ruff.toml|.ruff.toml|.shellcheckrc|biome.json|biome.jsonc|\
    .stylelintrc*|stylelint.config.*|.markdownlint*|.golangci.yml|.golangci.yaml|.rubocop.yml|.flake8|.pylintrc)
      deny "$BASE configures a linter or formatter. Fix the code instead, or change the config yourself." ;;
  esac
fi

case "$FILE" in
  */.git/info/exclude) ;;
  */.git/*) deny "That is inside .git/. Use git commands rather than editing repository internals." ;;
esac

case "$FILE" in
  */.claude/settings*.json|*/.claude-*/settings*.json)
    deny "$BASE holds permissions and hooks. Change it yourself; the agent never edits settings." ;;
esac

# git reports the resolved root (/private/tmp, not /tmp), so resolve the file's
# directory the same way or a protected glob never matches through a symlink.
DIR="${FILE%/*}"
while [ ! -d "$DIR" ] && [ "$DIR" != "${DIR%/*}" ]; do DIR="${DIR%/*}"; done
REAL="$(cd -P "$DIR" 2>/dev/null && pwd)" || exit 0
ROOT="$(git -C "$REAL" rev-parse --show-toplevel 2>/dev/null)"
if [ -n "$ROOT" ] && [ -f "$ROOT/.agentic/harness.yml" ]; then
  REL="$REAL${FILE#"$DIR"}"; REL="${REL#"$ROOT"/}"
  while IFS= read -r pat; do
    [ -n "$pat" ] || continue
    # shellcheck disable=SC2254
    case "$REL" in $pat) deny "$REL is listed under 'protected' in .agentic/harness.yml. Change it yourself, or remove it from that list." ;; esac
  done < <(sed -n '/^[[:space:]]*protected:/,/^[[:alpha:]]/p' "$ROOT/.agentic/harness.yml" | sed -n 's/^[[:space:]]*-[[:space:]]*//p' | tr -d '"'"'"'')
fi
exit 0
