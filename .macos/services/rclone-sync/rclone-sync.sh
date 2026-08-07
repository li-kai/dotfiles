#!/usr/bin/env bash

set -euo pipefail

readonly LABEL="com.kai.rclone-sync"
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
readonly SCRIPT_DIR
readonly LOG_FILE="$HOME/Library/Logs/$LABEL.log"
readonly FILTER_FILE="$SCRIPT_DIR/rclone-filters.txt"
readonly DESTINATION_DIR="$HOME/Music/GoogleDriveAudio"

export PATH="/opt/homebrew/bin:/usr/local/bin:/usr/bin:/bin"

timestamp() {
	date -u '+%Y-%m-%dT%H:%M:%SZ'
}

log() {
	printf '[%s] %s\n' "$(timestamp)" "$1" >> "$LOG_FILE"
}

mkdir -p "$DESTINATION_DIR" "$(dirname "$LOG_FILE")"

if ! RCLONE_BIN="$(command -v rclone)"; then
	log "Rclone sync FAILED: rclone was not found in PATH"
	exit 127
fi
readonly RCLONE_BIN

log "Starting rclone sync..."

if "$RCLONE_BIN" sync gdrive:"Neuro Karaoke Archive V3" "$DESTINATION_DIR" \
	--filter-from="$FILTER_FILE" \
	--transfers 8 \
	--checkers 16 \
	--buffer-size 64M \
	--fast-list \
	--log-level INFO \
	--log-file "$LOG_FILE" 2>&1; then
	log "Rclone sync completed successfully"
else
	exit_code=$?
	log "Rclone sync FAILED with exit code $exit_code"
	exit "$exit_code"
fi
