#!/usr/bin/env bash
# Runs GitHub Copilot CLI READ-ONLY on a brief file and captures its final answer.
#
# Copilot is ALWAYS a reviewer in this skill, never a writer: `write` and
# `shell` tools are denied, built-in MCP servers are off, it cannot ask
# questions. Whatever it needs to see (plan, diff) is inlined in the brief.
#
# The brief goes in a FILE, not argv (argv limits, process-listing leaks):
# copilot gets a one-line prompt pointing at it plus --add-dir for its folder.
#
# Usage:
#   bash xlab-copilot.sh --cwd <dir> --brief <file> --model <model> --body <out> [--log <file>] [--json]
#
#   --json   extract a JSON object from the answer (strips ``` fences and prose
#            around it) and require `jq` to parse it.
#
# Extra copilot flags (e.g. a reasoning-effort flag your CLI version supports):
#   XLAB_COPILOT_ARGS="--flag value" bash xlab-copilot.sh ...
#
# Exit: 0 ok | 7 copilot failed / empty / unparsable answer | 1 copilot not on PATH | 2 usage

set -euo pipefail

CWD=""; BRIEF=""; MODEL=""; BODY=""; LOG=""; JSON=0

usage() {
  echo "usage: xlab-copilot.sh --cwd <dir> --brief <file> --model <model> --body <out> [--log <file>] [--json]" >&2
  exit 2
}

while [ $# -gt 0 ]; do
  case "$1" in
    --cwd)   CWD=${2:-};   [ -n "$CWD" ]   || usage; shift 2 ;;
    --brief) BRIEF=${2:-}; [ -n "$BRIEF" ] || usage; shift 2 ;;
    --model) MODEL=${2:-}; [ -n "$MODEL" ] || usage; shift 2 ;;
    --body)  BODY=${2:-};  [ -n "$BODY" ]  || usage; shift 2 ;;
    --log)   LOG=${2:-};   [ -n "$LOG" ]   || usage; shift 2 ;;
    --json)  JSON=1; shift ;;
    *) usage ;;
  esac
done

[ -n "$CWD" ] && [ -n "$BRIEF" ] && [ -n "$MODEL" ] && [ -n "$BODY" ] || usage
[ -d "$CWD" ]   || { echo "xlab-copilot: no such directory: $CWD" >&2; exit 2; }
[ -f "$BRIEF" ] || { echo "xlab-copilot: no such brief: $BRIEF" >&2; exit 2; }
command -v copilot >/dev/null 2>&1 || { echo "xlab-copilot: copilot is not on PATH (npm i -g @github/copilot, then run copilot once and /login)." >&2; exit 1; }

case "$MODEL" in
  claude*|*anthropic*)
    echo "xlab-copilot: '$MODEL' is an Anthropic model - Claude wrote this code/plan, the reviewer must be the OTHER lab." >&2
    exit 2 ;;
esac

BRIEF_ABS="$(cd "$(dirname "$BRIEF")" && pwd -P)/$(basename "$BRIEF")"
BRIEF_DIR="$(dirname "$BRIEF_ABS")"
[ -n "$LOG" ] || LOG="$BODY.log"
RAW="$(mktemp -t xlab-copilot-raw.XXXXXX)"
trap 'rm -f "$RAW"' EXIT

PROMPT="Read the file $BRIEF_ABS and follow the instructions in it exactly. You are a read-only reviewer: do not try to modify files or run commands. Your final message must contain only what that file asks for."

# shellcheck disable=SC2086  # XLAB_COPILOT_ARGS is intentionally word-split
( cd "$CWD" && copilot -p "$PROMPT" -s \
    --model "$MODEL" \
    --no-ask-user \
    --add-dir "$BRIEF_DIR" \
    --deny-tool='write, shell' \
    --disable-builtin-mcps \
    ${XLAB_COPILOT_ARGS:-} ) > "$RAW" 2> "$LOG" \
  || { echo "xlab-copilot: copilot exited non-zero. Log: $LOG" >&2; tail -5 "$LOG" >&2 || true; exit 7; }

[ -s "$RAW" ] || { echo "xlab-copilot: empty answer. Log: $LOG" >&2; exit 7; }

if [ "$JSON" -eq 0 ]; then
  cp "$RAW" "$BODY"
  exit 0
fi

# 1) the whole answer is JSON; 2) a ```json fenced block; 3) first '{' .. last '}'.
if jq -e 'type == "object"' "$RAW" >/dev/null 2>&1; then
  cp "$RAW" "$BODY"
else
  awk '/^[[:space:]]*```/ { if (inb) { exit } else { inb = 1; next } } inb { print }' "$RAW" > "$BODY"
  if ! jq -e 'type == "object"' "$BODY" >/dev/null 2>&1; then
    awk '{ buf = buf $0 "\n" } END {
           s = index(buf, "{"); e = 0
           for (i = length(buf); i > 0; i--) if (substr(buf, i, 1) == "}") { e = i; break }
           if (s > 0 && e > s) printf "%s", substr(buf, s, e - s + 1)
         }' "$RAW" > "$BODY"
  fi
  if ! jq -e 'type == "object"' "$BODY" >/dev/null 2>&1; then
    cp "$RAW" "$BODY"
    echo "xlab-copilot: answer has no parsable JSON object (raw answer kept in $BODY)." >&2
    exit 7
  fi
fi
