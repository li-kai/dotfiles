#!/usr/bin/env bash
# Claude Code status line (bash 5+).
# Everything except the git branch comes from the stdin JSON, and the branch is
# read from .git/HEAD, so a render is a single jq call — no caches, no network.

NOW=${EPOCHSECONDS:-$(date +%s)} # EPOCHSECONDS needs bash 5
RESET=$'\e[0m'

# Extract all fields as shell assignments in one jq call (model.id reflects /model switches).
# Model name: drop "(...)", "claude-" prefix and date suffix, version dashes to dots, title case.
eval "$(jq -r '
    def title: split(" ") | map(select(length > 0) | (.[:1] | ascii_upcase) + .[1:]) | join(" ");
    def pct: if . == null then "" else round end;
    ((.model.display_name // .model.id // "unknown")
        | gsub(" *\\([^)]*\\)"; "") | sub("^[Cc]laude[ -]"; "") | sub("-[0-9]{8}$"; "")
        | gsub("(?<a>[0-9])-(?<b>[0-9])"; "\(.a).\(.b)") | gsub("-"; " ") | title) as $model
    | @sh "MODEL=\([$model, .effort.level // empty] | join(" "))
        CONTEXT_PCT=\(.context_window.used_percentage // 0 | round)
        CWD=\(.workspace.current_dir // .cwd // "")
        REPO_NAME=\(.workspace.repo.name // "")
        FIVE_HOUR_PCT=\(.rate_limits.five_hour.used_percentage | pct)
        FIVE_HOUR_RESET=\(.rate_limits.five_hour.resets_at // 0 | floor)
        SEVEN_DAY_PCT=\(.rate_limits.seven_day.used_percentage | pct)
        SEVEN_DAY_RESET=\(.rate_limits.seven_day.resets_at // 0 | floor)"')"

# Color coding for context
CONTEXT_COLOR=""
if (( CONTEXT_PCT >= 80 )); then
    CONTEXT_COLOR=$'\e[31m'
elif (( CONTEXT_PCT >= 50 )); then
    CONTEXT_COLOR=$'\e[33m'
fi

# ============================================================================
# Usage limits
# ============================================================================

# Build one usage segment ("3h: 72%") into REPLY.
# Label is time to reset; pct is bold when ahead of linear pace, italic when behind.
# Usage: usage_segment <pct> <reset_epoch> <window_minutes> <hm|dh> <fallback_label>
usage_segment() {
    local pct="$1" reset_epoch="$2" window_minutes="$3" format="$4" label="$5"

    if (( reset_epoch > 0 )); then
        local remaining=$(( reset_epoch - NOW ))
        (( remaining < 0 )) && remaining=0

        if (( remaining == 0 )); then
            label="0m"
        elif [[ "$format" == "dh" ]]; then
            local days=$(( remaining / 86400 ))
            (( days >= 2 )) && label="${days}d" || label="$(( remaining / 3600 ))h"
        else
            local hours=$(( remaining / 3600 ))
            (( hours > 0 )) && label="${hours}h" || label="$(( (remaining % 3600) / 60 ))m"
        fi

        # Compare against fair (linear) usage based on elapsed time
        local elapsed=$(( window_minutes - remaining / 60 ))
        (( elapsed < 0 )) && elapsed=0
        local diff=$(( pct - elapsed * 100 / window_minutes ))
        if (( diff > 10 )); then
            pct=$'\e[1m'"$pct$RESET"
        elif (( diff < -10 )); then
            pct=$'\e[3m'"$pct$RESET"
        fi
    fi

    REPLY="${label}: ${pct}%"
}

USAGE_INFO=""
if [[ -n "$FIVE_HOUR_PCT" && -n "$SEVEN_DAY_PCT" ]]; then
    usage_segment "$FIVE_HOUR_PCT" "$FIVE_HOUR_RESET" 300 hm 5h
    USAGE_INFO=" · $REPLY"
    usage_segment "$SEVEN_DAY_PCT" "$SEVEN_DAY_RESET" 10080 dh 7d
    USAGE_INFO+=" $REPLY"
fi

# ============================================================================
# Repo and branch
# Read without forking git: walk up to .git, follow the "gitdir:" pointer
# used by worktrees and submodules, then read HEAD.
# ============================================================================
REPO_INFO=""
REPO_ROOT="$CWD"
while [[ -n "$REPO_ROOT" && ! -e "$REPO_ROOT/.git" ]]; do REPO_ROOT="${REPO_ROOT%/*}"; done

if [[ -n "$REPO_ROOT" ]]; then
    # workspace.repo comes from the origin remote; fall back to the directory name
    REPO_INFO=" · ${REPO_NAME:-${REPO_ROOT##*/}}"

    GIT_DIR="$REPO_ROOT/.git"
    if [[ -f "$GIT_DIR" ]]; then
        read -r _ GIT_DIR < "$GIT_DIR"
        [[ "$GIT_DIR" == /* ]] || GIT_DIR="$REPO_ROOT/$GIT_DIR"
    fi

    # HEAD is "ref: refs/heads/<branch>", or a bare SHA when detached
    HEAD=""
    read -r HEAD < "$GIT_DIR/HEAD" 2>/dev/null
    if [[ "$HEAD" == "ref: refs/heads/"* && "$HEAD" != "ref: refs/heads/main" ]]; then
        REPO_INFO+=" · ${HEAD#ref: refs/heads/}"
    fi
fi

# Output the status line
printf '%s\n' "$MODEL · Ctx: ${CONTEXT_COLOR}${CONTEXT_PCT}%${CONTEXT_COLOR:+$RESET}${REPO_INFO}${USAGE_INFO}"
