#!/usr/bin/env bash
# Checks that every way zsh starts gets the same environment: `zsh -c` (scripts,
# Claude Code), `zsh -lc` (Codex), and interactive shells, inside a Nix shell
# and out. Runs the repository's dotfiles from a scratch home directory.
# shellcheck disable=SC2016 # scripts are literal text for the shells under test

repo=$(cd -- "$(dirname -- "$0")/.." && pwd)
work=$(mktemp -d "${TMPDIR:-/tmp}/zsh-startup.XXXXXX")
work=$(cd -- "$work" && pwd -P)
trap 'rm -rf "$work"' EXIT
checks=0 failures=0

home=$work/home
mkdir -p "$home/bin/runtime-guards" "$work/glob"
for file in .zshenv .zprofile .zshrc .shell-paths .exports .aliases .functions .config; do
	ln -s "$repo/$file" "$home/$file"
done
touch "$work/glob/.hidden" "$work/glob/visible"
guards=$home/bin/runtime-guards

# What a login shell's path_helper would build, plus an entry from the parent.
base=$(env -i /usr/libexec/path_helper -s | sed -n 's/^PATH="\(.*\)"; export PATH;$/\1/p')
base=$base:/opt/inherited/bin
store=/nix/store/aaaa-shell/bin:/nix/store/bbbb-tools/bin

check() { # check NAME GOT WANT
	checks=$(( checks + 1 ))
	if [[ $2 != "$3" ]]; then
		failures=$(( failures + 1 ))
		printf 'FAIL: %s\n  want: %s\n  got:  %s\n' "$1" "$3" "$2" >&2
	fi
}

report='print -r -- "PATH=$PATH"
print -r -- "SED=${commands[sed]}"
print -r -- "LANG=$LANG"
print -r -- "NESTED=$(zsh -c '\''print -r -- $PATH'\'')"
cd '"'$work/glob'"' && files=(*) && print -r -- "GLOB=$files"'

start() { # start FLAGS [VAR=VALUE...]: run zsh FLAGS on the report
	local flags=$1
	shift
	(cd "$work" && env -i HOME="$home" USER="$USER" TERM=xterm-256color "$@" zsh "$flags" "$report" 2>&1) |
		grep -E '^(PATH|SED|LANG|NESTED|GLOB)='
}

field() { sed -n "s/^$1=//p" <<<"$2"; }

scenario() { # scenario NAME WANT_FRONT VAR=VALUE...: every zsh start agrees
	local name=$1 want_front=$2 flags out path
	shift 2
	baseline=''
	for flags in -c -lc -ic -lic; do
		out=$(start "$flags" "$@")
		path=$(field PATH "$out")
		if [[ -z $baseline ]]; then
			baseline=$path
			check "$name: starts with" "${path:0:${#want_front}}" "$want_front"
		else
			check "$name, zsh $flags: PATH matches zsh -c" "$path" "$baseline"
		fi
		check "$name, zsh $flags: nested zsh keeps PATH" "$(field NESTED "$out")" "$path"
		check "$name, zsh $flags: LANG" "$(field LANG "$out")" en_US.UTF-8
		[[ -d /opt/homebrew/opt/gnu-sed ]] &&
			check "$name, zsh $flags: GNU sed" "$(field SED "$out")" /opt/homebrew/opt/gnu-sed/libexec/gnubin/sed
		[[ $flags == *i* ]] || check "$name, zsh $flags: globs skip dotfiles" "$(field GLOB "$out")" visible
	done
}

scenario "first shell" "$guards" PATH="$base"
set_up=$baseline
scenario "first shell in Nix" "$store:$guards" PATH="$store:$guards:$base" IN_NIX_SHELL=impure
nix_first=$baseline

# Under a shell that set PATH up, what the parent put first stays first.
scenario "venv" "/opt/venv/bin:$guards" PATH="/opt/venv/bin:$set_up" _SHELL_PATHS="$set_up"
scenario "nix develop" "$store:$guards" PATH="$store:$set_up" _SHELL_PATHS="$set_up" IN_NIX_SHELL=impure
check "nix develop matches a first shell in Nix" "$baseline" "$nix_first"
scenario "appended" "$guards" PATH="$set_up:/opt/late/bin" _SHELL_PATHS="$set_up"
check "appended entry stays last" "${baseline##*:}" /opt/late/bin

# A GUI app's minimal PATH: path_helper's additions go after the placed ones.
out=$(start -lc PATH=/usr/bin:/bin:/usr/sbin:/sbin)
path=$(field PATH "$out")
check "GUI login shell starts with" "${path:0:${#guards}}" "$guards"
check "GUI login shell keeps /usr/local/bin after Homebrew" \
	"$([[ $path == */opt/homebrew/bin:*/usr/local/bin* ]] && echo yes)" yes

# Claude Code snapshots its shell by sourcing .zshrc non-interactively: that
# adds nothing, neither PATH changes nor options.
out=$(cd "$work" && env -i HOME="$home" PATH="$base" zsh -c \
	'before=$PATH; source ~/.zshrc; [[ $PATH == "$before" ]] && print -r -- same; [[ -o globdots ]] || print -r -- noglobdots' 2>&1)
check "non-interactive .zshrc changes nothing" "$out" $'same\nnoglobdots'

printf '%d of %d zsh startup checks passed.\n' $(( checks - failures )) "$checks"
(( failures == 0 ))
