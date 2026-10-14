#!/bin/bash
# PreToolUse hook for the Bash tool.
# Guards: gh API writes, Python JSON processing,
# direct pip use, sensitive paths, and curl downloads.

CMD=$(jq -r '.tool_input.command // ""')

block() { echo "$1" >&2; exit 2; }

strip_matches() {
  local variable="$1" pattern="$2" value="${!1}"
  while [[ $value =~ $pattern ]]; do
    value="${value//"${BASH_REMATCH[0]}"/}"
  done
  printf -v "$variable" '%s' "$value"
}

re='(^|[;&|(])[[:space:]]*gh[[:space:]]+api([^[:alnum:]_]|$)'
if [[ $CMD =~ $re ]]; then
  shopt -s nocasematch
  re='[[:space:]](--method[[:space:]]+|-X[[:space:]]*)(POST|PUT|PATCH|DELETE)|[[:space:]]--input([^[:alnum:]_]|$)|[[:space:]]-f[[:space:]]|[[:space:]]--raw-field[[:space:]]|[[:space:]]-F[[:space:]]|[[:space:]]--field[[:space:]]'
  if [[ $CMD =~ $re ]]; then
    block "gh api write operations (POST/PUT/PATCH/DELETE/input/fields) are blocked. Only read-only (GET) calls are allowed."
  fi
  shopt -u nocasematch
fi

# Attribution is disabled in settings.json, but that cannot stop the model writing it.
re='(^|[;&|(])[[:space:]]*(git[[:space:]].*commit|gh[[:space:]]+pr[[:space:]]+(create|edit|comment))'
if [[ $CMD =~ $re ]]; then
  shopt -s nocasematch
  re='co-authored-by:[[:space:]]*claude|generated[[:space:]]with[[:space:]]\[?claude[[:space:]]code'
  if [[ $CMD =~ $re ]]; then
    block "Attribution is disabled: remove the Co-Authored-By / Generated with Claude Code line."
  fi
  shopt -u nocasematch
fi

re='(^|[;&|(])[[:space:]]*python3?[[:space:]]+-c[[:space:]].*(^|[^[:alnum:]_])json([^[:alnum:]_]|$)'
if [[ $CMD =~ $re ]]; then
  block "Use jq instead of python3 -c for JSON manipulation in shell."
fi

# Standardize on uv; block pip. `uv pip ...` / `uvx pip ...` stay allowed because
# pip there is preceded by uv, not by a command boundary.
re='(^|[;&|(])[[:space:]]*(sudo[[:space:]]+)?(pip|pip3)([^[:alnum:]_]|$)'
if [[ $CMD =~ $re ]]; then
  block "pip is disabled here; use uv instead (uv pip install ..., uv add ..., or uv run --with <pkg> ...)."
fi
re='(^|[^[:alnum:]_])python[0-9.]*[[:space:]]+-m[[:space:]]+pip([^[:alnum:]_]|$)'
if [[ $CMD =~ $re ]]; then
  block "python -m pip is disabled here; use uv instead (uv pip install ..., uv add ..., or uv run --with <pkg> ...)."
fi

# Exclude dotenv loader arguments and example templates from sensitive-path scanning.
SENSITIVE_CMD=$CMD
re='(^|[[:space:]])--env-file(-if-exists)?(=|[[:space:]]+)[^[:space:]]*\.env([^a-zA-Z0-9_]|$)|(^|[^a-zA-Z0-9_])\.env\.example([^a-zA-Z0-9_]|$)'
strip_matches SENSITIVE_CMD "$re"

SENSITIVE='\.ssh/|\.aws/|\.gnupg/|\.azure/|\.config/gcloud/|\.config/gh/|\.config/op/|\.config/age/|\.docker/config\.json|\.kube/config([ /]|$)|\.terraform\.d/|\.vault-token|\.cargo/credentials|\.sops\.yaml|\.(pem|key)([ "'"'"']|$)|[^a-zA-Z0-9](\.env|\.netrc|\.npmrc|\.pypirc)([^a-zA-Z0-9]|$)'
if [[ $SENSITIVE_CMD =~ $SENSITIVE ]]; then
  block "Access to sensitive path blocked"
fi

# Allow curl with API-interaction flags (-X, -d, -H, -F, etc.), -o/--output, pipes, or > redirect
re='(^|[;&|(])[[:space:]]*curl([^[:alnum:]_]|$)'
if [[ $CMD =~ $re ]]; then
  flags_re='[[:space:]](-X|--request|-d|--data(-raw|-binary|-urlencode)?|-H|--header|-F|--form|-u|--user|-T|--upload-file|-I|--head|-o|--output)([^[:alnum:]_]|$)'
  pipe_re='(^|[^|])\|([^|]|$)'
  redir_re='>[[:space:]]*[a-zA-Z0-9._]'
  if ! [[ $CMD =~ $flags_re ]]; then
    if ! [[ $CMD =~ $pipe_re ]] && ! [[ $CMD =~ $redir_re ]]; then
      block "Use the WebFetch or WebSearch tool instead of curl."
    fi
  fi
fi
