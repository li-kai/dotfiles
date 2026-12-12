#!/usr/bin/env bash
# SessionStart and CwdChanged hook: give Claude's Bash commands the direnv
# environment of the directory each one runs in, in the CLI and the app alike.
#
# Claude Code runs CLAUDE_ENV_FILE before every Bash command and clears it at
# each CwdChanged. Its shells are non-interactive, so direnv's prompt hook never
# fires. This writes two things:
#   1. The environment of the directory the next commands most likely start in,
#      so direnv finds it already loaded and its per-command check is a no-op.
#   2. A per-command `direnv export`, also run on every cd, which loads, unloads
#      or reloads whatever differs: another project, no project, a changed
#      .envrc or flake. It costs ~10 ms when nothing differs.
# direnv's messages, including devShell banners, are dropped. For a blocked
# .envrc, `direnv export` fails but still unloads the previous environment and
# applies nothing of the blocked one, so its output is applied and a note added.
# The preload is written only when the export succeeds.

[[ -n ${CLAUDE_ENV_FILE-} ]] && command -v direnv >/dev/null || exit 0
dir=$(jq -r '.new_cwd // .cwd // empty') && [[ -d $dir ]] || exit 0

# Claude Code returns to the project directory, without a CwdChanged, after a
# command that leaves it, so outside the project preload the project instead.
project=${CLAUDE_PROJECT_DIR:-$dir}
[[ $dir == "$project" || $dir == "$project"/* ]] || dir=$project

env=$(cd "$dir" && direnv export bash 2>/dev/null) &&
  printf '%s\n' "$env" >>"$CLAUDE_ENV_FILE"

cat >>"$CLAUDE_ENV_FILE" <<'EOF'
if command -v direnv >/dev/null 2>&1; then
  # SessionStart and CwdChanged both leave a copy of this; define and register once.
  if ! typeset -f _claude_direnv >/dev/null 2>&1; then
    _claude_direnv() {
      local shell=bash env
      [ -n "${ZSH_VERSION-}" ] && shell=zsh
      if ! env=$(direnv export "$shell" 2>/dev/null) && [ "${_claude_direnv_noted-}" != "$PWD" ]; then
        echo "direnv: no environment loaded for $PWD (blocked .envrc? run 'direnv allow')" >&2
        _claude_direnv_noted=$PWD # once, though each env file runs this
      fi
      eval "$env"
    }
    [ -n "${ZSH_VERSION-}" ] && chpwd_functions+=(_claude_direnv)
  fi
  _claude_direnv
fi
EOF
exit 0
