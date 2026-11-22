#!/bin/bash
# SessionEnd hook: auto-delete ghost sessions left behind by /clear.
# A "ghost" is a session with no meaningful user messages — just
# file-history-snapshot lines or empty content.

set -euo pipefail

INPUT=$(cat)
TRANSCRIPT_PATH=$(jq -r '.transcript_path // ""' <<< "$INPUT")

[ -z "$TRANSCRIPT_PATH" ] && exit 0
[ ! -f "$TRANSCRIPT_PATH" ] && exit 0

# Count lines that are actual user/assistant messages (not file-history-snapshot or empty)
MEANINGFUL=$(jq -r '.type // ""' "$TRANSCRIPT_PATH" 2>/dev/null \
  | grep -cvE '^(file-history-snapshot|)$' || true)

if [ "$MEANINGFUL" -gt 0 ]; then
  exit 0
fi

# This session is a ghost — nuke the JSONL
rm -f "$TRANSCRIPT_PATH"

# Also remove its session directory (subagent transcripts) if it exists
SESSION_DIR="${TRANSCRIPT_PATH%.jsonl}"
[ -d "$SESSION_DIR" ] && rm -rf "$SESSION_DIR"

exit 0
