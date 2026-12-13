#!/usr/bin/env bash
# Checks for claude/hooks/direnv-env.sh with a stub direnv: the hook preloads the
# right directory, and each command loads, unloads or skips an environment by
# the directory it runs in, in zsh and bash.
# shellcheck disable=SC2016 # scripts are literal text for the shells under test

hook="$(cd -- "$(dirname -- "$0")/.." && pwd)/claude/hooks/direnv-env.sh"
work=$(mktemp -d "${TMPDIR:-/tmp}/direnv-env.XXXXXX")
work=$(cd -- "$work" && pwd -P)
trap 'rm -rf "$work"' EXIT
checks=0 failures=0

# The stub loads FOO=<name of the .envrc's directory> and unloads it outside.
# Like direnv, on an .envrc containing "blocked" it unloads and fails.
mkdir "$work/stub"
cat >"$work/stub/direnv" <<'EOF'
#!/bin/sh
[ "$1" = export ] || exit 1
root=$(pwd -P)
while [ -n "$root" ] && [ ! -f "$root/.envrc" ]; do root=${root%/*}; done
unload() { [ -z "${DIRENV_DIR:-}" ] || echo 'unset FOO DIRENV_DIR;'; }
[ -n "$root" ] || { unload; exit 0; }
grep -q blocked "$root/.envrc" && { unload; exit 1; }
[ "${DIRENV_DIR:-}" = "-$root" ] && exit 0
echo "export DIRENV_DIR='-$root'; export FOO='${root##*/}';"
EOF
chmod +x "$work/stub/direnv"
mkdir -p "$work/project/sub" "$work/other" "$work/plain" "$work/blocked"
echo 'use flake' >"$work/project/.envrc"
echo 'use flake' >"$work/other/.envrc"
echo 'blocked' >"$work/blocked/.envrc"
export PATH="$work/stub:$PATH"

run_hook() { # run_hook NEW_CWD PROJECT_DIR: fire the hook into a fresh env file
	: >"$work/envfile"
	jq -n --arg cwd "$1" '{new_cwd: $cwd}' |
		CLAUDE_ENV_FILE="$work/envfile" CLAUDE_PROJECT_DIR=$2 "$hook"
}

expect() { # expect SHELL DIR SCRIPT WANT: SCRIPT's output after the env file, run from DIR
	# ZDOTDIR keeps zsh from reading the dotfiles, which put the real direnv first.
	local got
	got=$(cd "$2" && env -u DIRENV_DIR -u FOO ZDOTDIR="$work" "$1" -c "source '$work/envfile'; $3" 2>&1)
	checks=$(( checks + 1 ))
	if [[ $got != "$4" ]]; then
		failures=$(( failures + 1 ))
		printf 'FAIL: %s in %s: %s\n  want: %s\n  got:  %s\n' "$1" "${2#"$work"/}" "$3" "$4" "$got" >&2
	fi
}
show_foo='echo "${FOO-none}"'

for shell in zsh bash; do
	# Preload: a cd inside the project preloads that directory.
	run_hook "$work/project/sub" "$work/project"
	expect "$shell" "$work/project/sub" "$show_foo" project
	expect "$shell" "$work/plain" "$show_foo" none
	expect "$shell" "$work/other" "$show_foo" other

	# A cd that leaves the project preloads the project, where Claude Code returns.
	run_hook "$work/other" "$work/project"
	expect "$shell" "$work/project" "$show_foo" project

	# A blocked .envrc unloads the preloaded project, applies nothing and says so.
	expect "$shell" "$work/blocked" "$show_foo" \
		"direnv: no environment loaded for $work/blocked (blocked .envrc? run 'direnv allow')"$'\nnone'
done

# zsh also follows a cd inside one command; bash keeps the starting directory's.
expect zsh "$work/plain" "cd '$work/other'; $show_foo; cd '$work/plain'; $show_foo" $'other\nnone'

# Claude Code sources the SessionStart and CwdChanged env files together: the
# check is registered once, and a blocked .envrc is reported once.
run_hook "$work/project" "$work/project"
cp "$work/envfile" "$work/first"
run_hook "$work/project/sub" "$work/project"
cat "$work/first" >>"$work/envfile"
expect zsh "$work/plain" 'echo $chpwd_functions' _claude_direnv
for shell in zsh bash; do
	expect "$shell" "$work/blocked" "$show_foo" \
		"direnv: no environment loaded for $work/blocked (blocked .envrc? run 'direnv allow')"$'\nnone'
	expect "$shell" "$work/other" "$show_foo" other
done

# Without an env file the hook does nothing.
: >"$work/envfile"
jq -n --arg cwd "$work/project" '{new_cwd: $cwd}' | env -u CLAUDE_ENV_FILE "$hook"
checks=$(( checks + 1 ))
[[ ! -s $work/envfile ]] || { failures=$(( failures + 1 )); echo 'FAIL: wrote without CLAUDE_ENV_FILE' >&2; }

printf '%d of %d direnv hook checks passed.\n' $(( checks - failures )) "$checks"
(( failures == 0 ))
