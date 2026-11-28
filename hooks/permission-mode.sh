#!/usr/bin/env bash
set -uo pipefail
. "${BASH_SOURCE[0]%/*}/_common.sh"
disabled permission-mode && exit 0
MODE="$(jqr '.permission_mode')"
case "$MODE" in
  default|plan|acceptEdits|auto|dontAsk|bypassPermissions) context "Permission mode: $MODE" UserPromptSubmit ;;
esac
exit 0
