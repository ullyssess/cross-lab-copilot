#!/usr/bin/env bash
# Cross-lab-copilot preflight: prerequisites + roster in one call.
# Usage: bash "${CLAUDE_SKILL_DIR}/scripts/preflight.sh"
# Exit 0 = all present; 1 = something missing (details on stdout).

set -uo pipefail  # no -e: report EVERY gap, not the first one

HERE="$(cd "$(dirname "$0")" && pwd)"
MISSING=0

if command -v copilot >/dev/null; then
  echo "copilot: $(copilot --version 2>/dev/null | head -1)"
else
  echo "MISSING: copilot CLI (npm i -g @github/copilot, then run copilot once and /login)"; MISSING=1
fi
command -v jq    >/dev/null || { echo "MISSING: jq (brew install jq)"; MISSING=1; }
command -v git   >/dev/null || { echo "MISSING: git"; MISSING=1; }
command -v shasum >/dev/null || { echo "MISSING: shasum"; MISSING=1; }

SP="$(bash "$HERE/superpowers-dir.sh" 2>/dev/null || true)"
echo "SP=$SP"
[ -n "$SP" ] || { echo "MISSING: superpowers plugin (/plugin install superpowers)"; MISSING=1; }

if [ -n "$SP" ]; then
  f="$SP/subagent-driven-development/scripts/task-brief"
  [ -e "$f" ] || { echo "MISSING: $f"; MISSING=1; }
fi

ROSTER="$(bash "$HERE/roster-path.sh")"
if [ -f "$ROSTER" ]; then
  echo "== roster: $ROSTER"
  cat "$ROSTER"
else
  echo "WARN: no roster at $ROSTER - using SKILL.md defaults"
fi

exit "$MISSING"
