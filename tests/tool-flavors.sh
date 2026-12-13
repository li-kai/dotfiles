#!/usr/bin/env bash
# Runs every test suite twice: with GNU tools first, as in zsh, bash and Nix
# shells, and with only macOS's own tools, as apps and launchd jobs may get.
# A script that relies on one flavor's options fails under the other.

tests=$(cd -- "$(dirname -- "$0")" && pwd)
gnubins=''
for tool in grep coreutils gnu-sed findutils; do
	gnubins+="/opt/homebrew/opt/$tool/libexec/gnubin:"
done
# The rest of PATH stays (bash 5, jq, zsh), minus anything providing GNU tools.
rest=$(tr ':' '\n' <<<"$PATH" | grep -v -e '/gnubin$' -e '^/nix/' -e '/nix-profile/' | paste -sd: -)

status=0
for flavor in gnu macos; do
	case $flavor in
		gnu) path="$gnubins$rest" ;;
		macos) path=$rest ;;
	esac
	# Make sure the flavor is the one intended before trusting its results.
	if PATH=$path sed --version >/dev/null 2>&1; then actual=gnu; else actual=macos; fi
	if [[ $actual != "$flavor" ]]; then
		echo "FAIL: wanted $flavor tools but sed is $actual" >&2
		status=1
		continue
	fi
	for suite in "$tests"/*.sh; do
		[[ $suite -ef "$0" ]] && continue
		case $(head -n 1 "$suite") in
			*bash*) runner='bash' ;;
			*) runner='sh' ;;
		esac
		if output=$(PATH=$path "$runner" "$suite" 2>&1); then
			printf '%-6s %-22s %s\n' "$flavor" "${suite##*/}" "${output##*$'\n'}"
		else
			printf '%-6s %-22s FAILED\n%s\n' "$flavor" "${suite##*/}" "$output" >&2
			status=1
		fi
	done
done
exit "$status"
