#!/usr/bin/env bash

# fetch-repos.sh — fetch the default branch for every git repo under $REPOS_ROOT.
#
# Designed to run unattended from a launchd LaunchAgent (see
# launchd/com.kaili.fetch-repos.plist.template). Git access is gated on a
# non-interactive SSH probe so the job fails closed: if the SSH agent can't
# authenticate without a prompt — e.g. offline, locked, or Touch ID / Secure
# Enclave approval would be required — the whole run is skipped instead of
# erroring or popping a prompt.
#
# Env overrides:
#   REPOS_ROOT       directory to scan for repos      (default: ~/repos)
#   FETCH_REPOS_LOG  log file path                    (default: ~/Library/Logs/fetch-repos.log)
#   FETCH_REPOS_JOBS parallel fetches                 (default: 6)
#   SSH_AUTH_SOCK    SSH agent socket                 (default: auto-detected)
#
# Note: launchd runs this under /bin/bash 3.2, so avoid bash 4+ features
# (wait -n, mapfile, associative arrays).

set -uo pipefail

REPOS_ROOT="${REPOS_ROOT:-$HOME/repos}"
LOG_FILE="${FETCH_REPOS_LOG:-$HOME/Library/Logs/fetch-repos.log}"
# Kept small so every fetch can multiplex over the shared control connection;
# assumes the server allows at least OpenSSH's default MaxSessions (10), which
# GitHub doesn't document.
JOBS="${FETCH_REPOS_JOBS:-6}"

# launchd starts with a bare environment, so SSH_AUTH_SOCK is usually unset.
# Machines with plain on-disk SSH keys need no agent — ssh finds the key in
# ~/.ssh by itself. The only setup that needs a socket is an agent-backed key
# store like Secretive (Secure Enclave); point at it only if it's present.
# Override per machine by exporting SSH_AUTH_SOCK before this script runs.
if [ -z "${SSH_AUTH_SOCK:-}" ]; then
	secretive_sock="$HOME/Library/Containers/com.maxgoedjen.Secretive.SecretAgent/Data/socket.ssh"
	if [ -S "$secretive_sock" ]; then
		export SSH_AUTH_SOCK="$secretive_sock"
	fi
fi

mkdir -p "$(dirname "$LOG_FILE")"
export LOG_FILE

log() {
	printf '%s %s\n' "$(date '+%Y-%m-%dT%H:%M:%S%z')" "$*" >>"$LOG_FILE"
}

# --- Shared SSH connection -------------------------------------------------
# The probe opens a ControlMaster connection that every fetch then multiplexes
# over: one handshake (and one agent signature / Touch ID approval) per run
# instead of one per repo. BatchMode also applies to the fetches, so a run can
# never stall on a prompt. The socket dir lives under /tmp to keep the path
# under the ~104-byte Unix socket limit. GIT_SSH_COMMAND takes precedence over
# core.sshCommand, so this would replace one if it were ever configured.
ssh_ctl_dir="$(mktemp -d /tmp/fetch-repos.XXXXXX)" || exit 1
ssh_opts="-o BatchMode=yes -o ConnectTimeout=5 -o StrictHostKeyChecking=accept-new"
ssh_opts+=" -o ControlMaster=auto -o ControlPath=$ssh_ctl_dir/%C -o ControlPersist=60"
export GIT_SSH_COMMAND="ssh $ssh_opts"

# Close every master in the socket dir, not just GitHub's: repos on other hosts
# open their own. With a literal ControlPath, -O ignores the destination host.
cleanup() {
	local sock
	for sock in "$ssh_ctl_dir"/*; do
		[ -S "$sock" ] && ssh -o ControlPath="$sock" -O exit _ >/dev/null 2>&1
	done
	rm -rf "$ssh_ctl_dir"
}
trap cleanup EXIT

# --- Gate: non-interactive probe of git SSH access -------------------------
# GitHub closes the SSH session with exit code 1 even on success, so detect the
# success banner rather than relying on the exit status.
# shellcheck disable=SC2086
probe_out="$(ssh $ssh_opts -T git@github.com 2>&1)"

if [[ "$probe_out" != *"successfully authenticated"* ]]; then
	log "SKIP: git SSH access unavailable — ${probe_out//$'\n'/ }"
	exit 0
fi

# --- Fetch -----------------------------------------------------------------
# Fetches run in parallel via xargs -P; each worker prints one status word
# (ok / fail) on stdout for the parent to tally. Error lines go straight to the
# log — each is a single short O_APPEND write, so workers don't interleave.
fetch_repo() {
	local repo="$1" branch candidate out

	# Resolve origin's default branch, falling back to main/master.
	branch="$(git -C "$repo" symbolic-ref --quiet --short refs/remotes/origin/HEAD 2>/dev/null)"
	branch="${branch#origin/}"
	if [ -z "$branch" ]; then
		for candidate in main master; do
			if git -C "$repo" show-ref --verify --quiet "refs/remotes/origin/$candidate"; then
				branch="$candidate"
				break
			fi
		done
	fi
	[ -z "$branch" ] && branch="main"

	# No auto-maintenance: a detached gc would outlive the job and could hit
	# several repos at once.
	if out="$(git -C "$repo" fetch --quiet --no-auto-maintenance origin "$branch" 2>&1)"; then
		echo ok
	else
		echo fail
		log "ERROR: fetch failed in $repo ($branch): ${out//$'\n'/ }"
	fi
}
export -f log fetch_repo

skipped=0
shared=0

# Fetch each underlying repo once: worktrees share their main checkout's git
# dir, and fetching both concurrently races on the same remote-tracking ref.
repos=()
seen=$'\n'
for dir in "$REPOS_ROOT"/*/; do
	common="$(git -C "$dir" rev-parse --path-format=absolute --git-common-dir 2>/dev/null)" || {
		skipped=$((skipped + 1))
		continue
	}
	case "$seen" in
	*$'\n'"$common"$'\n'*)
		shared=$((shared + 1))
		continue
		;;
	esac
	seen+="$common"$'\n'
	repos+=("${dir%/}")
done

# Guarded because bash 3.2 treats an empty "${repos[@]}" as unbound under -u.
results=
if [ "${#repos[@]}" -gt 0 ]; then
	results="$(printf '%s\0' "${repos[@]}" |
		xargs -0 -n1 -P "$JOBS" "$BASH" -c 'fetch_repo "$1"' _)"
fi
fetched="$(grep -cx ok <<<"$results")"
failed="$(grep -cx fail <<<"$results")"

log "DONE: fetched=$fetched failed=$failed worktrees=$shared non-repos=$skipped"
