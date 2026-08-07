#!/usr/bin/env bash

set -euo pipefail

readonly LABEL="com.kai.audio-input-priority"
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
readonly SCRIPT_DIR
readonly INSTALLER_PATH="$SCRIPT_DIR/install.sh"
readonly SOURCE_PATH="$SCRIPT_DIR/main.swift"
readonly INSTALL_DIR="$HOME/.local/libexec"
readonly EXECUTABLE_PATH="$INSTALL_DIR/audio-input-priority"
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
Usage: ./.macos/services/audio-input-priority/install.sh [options]

  --uninstall           Unload the agent and remove its installed files
  -h, --help            Show this help
EOF
}

service_is_loaded() {
	launchctl print "$DOMAIN/$LABEL" >/dev/null 2>&1
}

service_is_running() {
	local details

	details="$(launchctl print "$DOMAIN/$LABEL" 2>/dev/null)" || return 1
	[[ "$details" == *$'\n\tstate = running'* ]]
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
			for _health_check in 1 2 3 4 5 6 7 8 9 10; do
				service_is_running && return 0
				sleep 0.2
			done
			message="service registered but did not remain running"
			stop_service || return 1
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
	rm -f "$PLIST_PATH" "$EXECUTABLE_PATH"
	echo "Uninstalled $LABEL."
	exit 0
fi

tmp_dir="$(mktemp -d "${TMPDIR:-/tmp}/audio-input-priority.XXXXXX")"
trap 'rm -rf "$tmp_dir"' EXIT

tmp_executable="$tmp_dir/audio-input-priority"
tmp_plist="$tmp_dir/$LABEL.plist"

plutil -create xml1 "$tmp_plist"
plutil -insert Label -string "$LABEL" "$tmp_plist"
plutil -insert ProgramArguments -array "$tmp_plist"
plutil -insert ProgramArguments.0 -string "$EXECUTABLE_PATH" "$tmp_plist"

plutil -insert KeepAlive -bool true "$tmp_plist"
plutil -insert ThrottleInterval -integer 10 "$tmp_plist"
plutil -insert StandardOutPath -string "$STDOUT_PATH" "$tmp_plist"
plutil -insert StandardErrorPath -string "$STDERR_PATH" "$tmp_plist"
plutil -lint "$tmp_plist"

if [[ ! -L "$PLIST_PATH" ]] &&
	[[ "$EXECUTABLE_PATH" -nt "$SOURCE_PATH" ]] &&
	[[ "$EXECUTABLE_PATH" -nt "$INSTALLER_PATH" ]] &&
	cmp -s "$tmp_plist" "$PLIST_PATH" &&
	service_is_running; then
	launchctl enable "$DOMAIN/$LABEL"
	echo "$LABEL is already installed and running."
	exit 0
fi

if ! command -v xcrun >/dev/null 2>&1 || ! xcrun --find swiftc >/dev/null 2>&1; then
	echo "Apple Command Line Tools with Swift are required to build the agent." >&2
	exit 1
fi

echo "Building native CoreAudio agent..."
xcrun swiftc \
	-O \
	-warnings-as-errors \
	-module-cache-path "$tmp_dir/module-cache" \
	-framework CoreAudio \
	-o "$tmp_executable" \
	"$SOURCE_PATH"
"$tmp_executable" --self-test
"$tmp_executable" --help >/dev/null

mkdir -p "$INSTALL_DIR" "$LAUNCH_AGENTS_DIR" "$LOG_DIR"
was_loaded=0

if [[ -f "$EXECUTABLE_PATH" ]]; then
	cp -p "$EXECUTABLE_PATH" "$tmp_dir/previous-executable"
fi
if [[ -f "$PLIST_PATH" ]]; then
	cp -p "$PLIST_PATH" "$tmp_dir/previous.plist"
fi
if service_is_loaded; then
	was_loaded=1
	stop_service
fi

install -m 0755 "$tmp_executable" "$EXECUTABLE_PATH"
install -m 0644 "$tmp_plist" "$PLIST_PATH"

if ! start_service; then
	echo "Activation failed; restoring the previous installation." >&2
	if service_is_loaded && ! stop_service; then
		echo "The failed installation is still loaded; refusing to overwrite its files." >&2
		exit 1
	fi
	if [[ -f "$tmp_dir/previous-executable" ]]; then
		install -m 0755 "$tmp_dir/previous-executable" "$EXECUTABLE_PATH"
	else
		rm -f "$EXECUTABLE_PATH"
	fi
	if [[ -f "$tmp_dir/previous.plist" ]]; then
		install -m 0644 "$tmp_dir/previous.plist" "$PLIST_PATH"
	else
		rm -f "$PLIST_PATH"
	fi

	if [[ "$was_loaded" == 1 && -f "$tmp_dir/previous.plist" ]]; then
		start_service || echo "Previous installation was restored but could not be restarted." >&2
	fi
	exit 1
fi

echo "Installed and started $LABEL."
echo "Preferred input: Elgato Wave:3"
echo "List devices: $EXECUTABLE_PATH --list"
echo "Agent status: launchctl print $DOMAIN/$LABEL"
echo "Errors: $STDERR_PATH"
