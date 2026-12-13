#!/usr/bin/env bash
# Deliberately does NOT tell a harness write from a normal edit: the event
# carries no skill identity. Skills limit their own write paths.
# Sees only the edit tools: a shell redirect or `sed -i` into .env gets past it.
set -uo pipefail
. "${BASH_SOURCE[0]%/*}/_common.sh"
need_payload protect-files

FILE="$(jqr '.tool_input.file_path')"
[ -n "$FILE" ] || FILE="$(jqr '.tool_input.notebook_path')"
[ -n "$FILE" ] || exit 0
case "$FILE" in /*) ;; *) FILE="$HOOK_CWD/$FILE" ;; esac
BASE="${FILE##*/}"

# git reports the resolved root (/private/tmp, not /tmp), so resolve the file's
# directory the same way or a protected glob never matches through a symlink.
DIR="${FILE%/*}"
while [ ! -d "$DIR" ] && [ "$DIR" != "${DIR%/*}" ]; do DIR="${DIR%/*}"; done
REAL="$(cd -P "$DIR" 2>/dev/null && pwd)"
REALFILE="$REAL${FILE#"$DIR"}"
TRUSTED="$(cd -P "$HOME" 2>/dev/null && pwd)/.agentic/trusted/"
NOTRUST="That is a trusted copy of a harness.yml, which the hooks obey. Only the user changes it, with agentic trust."
case "$FILE" in "$HOME/.agentic/trusted/"*) deny "$NOTRUST" trusted-copy ;; esac
[ -n "$REAL" ] && case "$REALFILE" in "$TRUSTED"*) deny "$NOTRUST" trusted-copy ;; esac
NORECORDS="That is the record store, which the gates read. Only the hooks write it."
case "$FILE" in "$HOME/.agentic/records/"*) deny "$NORECORDS" records ;; esac
[ -n "$REAL" ] && case "$REALFILE" in "${TRUSTED%trusted/}records/"*) deny "$NORECORDS" records ;; esac
# Below the trusted deny: one project's hooks.disable must not open every project's copy.
disabled protect-files && exit 0

case "$BASE" in
  .env.example|.env.sample|.env.template|.env.dist) exit 0 ;;
  .env|.env.*|.envrc)
    deny "$BASE holds secrets. Edit it yourself, or put the change in .env.example instead." env-file ;;
esac

case "$BASE" in
  package-lock.json|yarn.lock|pnpm-lock.yaml|poetry.lock|Cargo.lock|Gemfile.lock|composer.lock|uv.lock)
    deny "$BASE is generated. Change the manifest and let the package manager rewrite the lockfile." lockfile ;;
esac

# Existing only: creating a config is setting up a tool, editing one is
# usually silencing it.
if [ -e "$FILE" ]; then
  case "$BASE" in
    .eslintrc*|eslint.config.*|.prettierrc*|prettier.config.*|ruff.toml|.ruff.toml|.shellcheckrc|biome.json|biome.jsonc|\
    .stylelintrc*|stylelint.config.*|.markdownlint*|.golangci.yml|.golangci.yaml|.rubocop.yml|.flake8|.pylintrc)
      deny "$BASE configures a linter or formatter. Fix the code instead, or change the config yourself." lint-config ;;
  esac
fi

case "$FILE" in
  */.git/info/exclude) ;;
  */.git/*) deny "That is inside .git/. Use git commands rather than editing repository internals." git-internals ;;
esac

case "$FILE" in
  */.claude/settings*.json|*/.claude-*/settings*.json)
    deny "$BASE holds permissions and hooks. Change it yourself; the agent never edits settings." settings ;;
esac

[ -n "$REAL" ] || exit 0
ROOT="$(git -C "$REAL" rev-parse --show-toplevel 2>/dev/null)"
HF="$([ -n "$ROOT" ] && harness_file "$ROOT")"
if [ -n "$ROOT" ] && [ -f "$HF" ]; then
  REL="${REALFILE#"$ROOT"/}"
  while IFS= read -r pat; do
    [ -n "$pat" ] || continue
    # shellcheck disable=SC2254
    case "$REL" in $pat) deny "$REL is listed under 'protected' in .agentic/harness.yml. Change it yourself, or remove it from that list." protected ;; esac
  done < <(sed -n '/^[[:space:]]*protected:/,/^[[:alpha:]]/p' "$HF" | sed -n 's/^[[:space:]]*-[[:space:]]*//p' | tr -d '"'"'"'')
fi

if [ -e "$FILE" ]; then
  case "$FILE" in
    */.agentic/harness.yml|*/.agentic/review.md)
      ask "$BASE sets what the hooks and reviews enforce. Confirm this change; a harness.yml change takes effect only after agentic trust." ;;
  esac
fi
exit 0
