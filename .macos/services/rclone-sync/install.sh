#!/usr/bin/env bash

set -euo pipefail

readonly LABEL="com.kai.rclone-sync"
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
readonly SCRIPT_DIR
readonly SOURCE_PATH="$SCRIPT_DIR/rclone-sync.sh"
readonly FILTER_PATH="$SCRIPT_DIR/rclone-filters.txt"
readonly INSTALL_DIR="$HOME/.local/libexec/rclone-sync"
readonly EXECUTABLE_PATH="$INSTALL_DIR/rclone-sync"
readonly INSTALLED_FILTER_PATH="$INSTALL_DIR/rclone-filters.txt"
readonly LAUNCH_AGENTS_DIR="$HOME/Library/LaunchAgents"
readonly PLIST_PATH="$LAUNCH_AGENTS_DIR/$LABEL.plist"
readonly LOG_DIR="$HOME/Library/Logs"
readonly STDOUT_PATH="$LOG_DIR/$LABEL.log"
readonly STDERR_PATH="$LOG_DIR/$LABEL.error.log"
DOMAIN="gui/$(id -u)"
readonly DOMAIN

uninstall=0

usage() {
	cat <<'EOF'
Usage: ./.macos/services/rclone-sync/install.sh [options]

  --uninstall           Unload the agent and remove its installed files
  -h, --help            Show this help
EOF
}

service_is_loaded() {
	launchctl print "$DOMAIN/$LABEL" >/dev/null 2>&1
}

stop_service() {
	local message attempt

	service_is_loaded || return 0
	if ! message="$(launchctl bootout "$DOMAIN/$LABEL" 2>&1)"; then
		echo "Could not unload $LABEL: $message" >&2
		return 1
	fi

	for attempt in 1 2 3 4 5; do
		service_is_loaded || return 0
		sleep 0.2
	done
	echo "Could not unload $LABEL: service is still registered" >&2
	return 1
}

start_service() {
	local message attempt

	for attempt in 1 2 3; do
		if message="$(launchctl bootstrap "$DOMAIN" "$PLIST_PATH" 2>&1)"; then
			launchctl enable "$DOMAIN/$LABEL"
			service_is_loaded && return 0
			message="service was not registered after bootstrap"
		fi
		if (( attempt < 3 )); then
			sleep 0.5
		fi
	done
	echo "Could not load $LABEL: $message" >&2
	return 1
}

while [[ $# -gt 0 ]]; do
	case "$1" in
		--uninstall)
			uninstall=1
			shift
			;;
		-h|--help)
			usage
			exit 0
			;;
		*)
			echo "Unknown argument: $1" >&2
			usage >&2
			exit 2
			;;
	esac
done

if [[ "$uninstall" == 1 ]]; then
	stop_service
	rm -f "$PLIST_PATH" "$EXECUTABLE_PATH" "$INSTALLED_FILTER_PATH"
	rmdir "$INSTALL_DIR" 2>/dev/null || true
	echo "Uninstalled $LABEL. Logs were preserved in $LOG_DIR."
	exit 0
fi

export PATH="/opt/homebrew/bin:/usr/local/bin:/usr/bin:/bin"
if ! rclone_bin="$(command -v rclone)"; then
	echo "rclone is required. Install it with: brew install rclone" >&2
	exit 1
fi
readonly rclone_bin
if ! "$rclone_bin" listremotes | grep -Fxq 'gdrive:'; then
	echo "The rclone remote gdrive: is required. Configure it with: rclone config" >&2
	exit 1
fi
if [[ ! -f "$FILTER_PATH" ]]; then
	echo "Filter file not found: $FILTER_PATH" >&2
	exit 1
fi
bash -n "$SOURCE_PATH"

tmp_dir="$(mktemp -d "${TMPDIR:-/tmp}/rclone-sync.XXXXXX")"
trap 'rm -rf "$tmp_dir"' EXIT
tmp_plist="$tmp_dir/$LABEL.plist"

plutil -create xml1 "$tmp_plist"
plutil -insert Label -string "$LABEL" "$tmp_plist"
plutil -insert ProgramArguments -array "$tmp_plist"
plutil -insert ProgramArguments.0 -string "$EXECUTABLE_PATH" "$tmp_plist"
plutil -insert StartCalendarInterval -dictionary "$tmp_plist"
plutil -insert StartCalendarInterval.Hour -integer 5 "$tmp_plist"
plutil -insert StartCalendarInterval.Minute -integer 0 "$tmp_plist"
plutil -insert EnvironmentVariables -dictionary "$tmp_plist"
plutil -insert EnvironmentVariables.HOME -string "$HOME" "$tmp_plist"
plutil -insert StandardOutPath -string "$STDOUT_PATH" "$tmp_plist"
plutil -insert StandardErrorPath -string "$STDERR_PATH" "$tmp_plist"
plutil -lint "$tmp_plist"

mkdir -p "$INSTALL_DIR" "$LAUNCH_AGENTS_DIR" "$LOG_DIR"
if [[ ! -L "$PLIST_PATH" ]] &&
	cmp -s "$tmp_plist" "$PLIST_PATH" &&
	cmp -s "$SOURCE_PATH" "$EXECUTABLE_PATH" &&
	cmp -s "$FILTER_PATH" "$INSTALLED_FILTER_PATH" &&
	service_is_loaded; then
	launchctl enable "$DOMAIN/$LABEL"
	echo "$LABEL is already installed and scheduled."
	exit 0
fi

was_loaded=0
if [[ -f "$PLIST_PATH" ]]; then
	cp -p "$PLIST_PATH" "$tmp_dir/previous.plist"
fi
if [[ -f "$EXECUTABLE_PATH" ]]; then
	cp -p "$EXECUTABLE_PATH" "$tmp_dir/previous-executable"
fi
if [[ -f "$INSTALLED_FILTER_PATH" ]]; then
	cp -p "$INSTALLED_FILTER_PATH" "$tmp_dir/previous-filter"
fi
if service_is_loaded; then
	was_loaded=1
	stop_service
fi

rm -f "$PLIST_PATH"
install -m 0755 "$SOURCE_PATH" "$EXECUTABLE_PATH"
install -m 0644 "$FILTER_PATH" "$INSTALLED_FILTER_PATH"
install -m 0644 "$tmp_plist" "$PLIST_PATH"

if ! start_service; then
	echo "Activation failed; restoring the previous installation." >&2
	stop_service || true
	if [[ -f "$tmp_dir/previous.plist" ]]; then
		install -m 0644 "$tmp_dir/previous.plist" "$PLIST_PATH"
	else
		rm -f "$PLIST_PATH"
	fi
	if [[ -f "$tmp_dir/previous-executable" ]]; then
		install -m 0755 "$tmp_dir/previous-executable" "$EXECUTABLE_PATH"
	else
		rm -f "$EXECUTABLE_PATH"
	fi
	if [[ -f "$tmp_dir/previous-filter" ]]; then
		install -m 0644 "$tmp_dir/previous-filter" "$INSTALLED_FILTER_PATH"
	else
		rm -f "$INSTALLED_FILTER_PATH"
	fi
	if [[ "$was_loaded" == 1 && -f "$tmp_dir/previous.plist" ]]; then
		start_service || echo "Previous installation was restored but could not be restarted." >&2
	fi
	exit 1
fi

echo "Installed and scheduled $LABEL."
echo "Schedule: daily at 05:00 local time (21:00 UTC in Asia/Singapore)"
echo "Agent status: launchctl print $DOMAIN/$LABEL"
echo "Log: $STDOUT_PATH"
echo "Errors: $STDERR_PATH"
