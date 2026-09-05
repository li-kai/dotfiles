#!/bin/sh
set -eu

repo_dir=$(CDPATH='' cd -- "$(dirname -- "$0")/.." && pwd)
fixture_dir=$(mktemp -d "${TMPDIR:-/tmp}/runtime-guards.XXXXXX")
fixture_dir=$(CDPATH='' cd -- "$fixture_dir" && pwd)
trap 'rm -rf "$fixture_dir"' EXIT
trap 'exit 1' HUP INT TERM

mkdir "$fixture_dir/bin"
for command_name in python python3 pip pip3 pipx node; do
	ln -s "$repo_dir/bin/runtime-guards/_runtime-guard" "$fixture_dir/bin/$command_name"
done

# Keep the fixtures independent of markers in the machine's parent directories.
mkdir "$fixture_dir/.git" "$fixture_dir/standalone" "$fixture_dir/python" \
	"$fixture_dir/locked" "$fixture_dir/flake" "$fixture_dir/shell"
touch "$fixture_dir/python/pyproject.toml" "$fixture_dir/locked/uv.lock" \
	"$fixture_dir/flake/flake.nix" "$fixture_dir/shell/shell.nix"
mkdir -p "$fixture_dir/python/nested directory" "$fixture_dir/flake/python" \
	"$fixture_dir/flake/repository/.git" "$fixture_dir/flake/worktree"
touch "$fixture_dir/flake/python/pyproject.toml" "$fixture_dir/flake/worktree/.git"

checks=0
check() {
	directory=$1
	command_name=$2
	expected=$3
	shift 3
	status=0
	(cd "$fixture_dir/$directory" && "$fixture_dir/bin/$command_name" "$@") \
		>"$fixture_dir/stdout" 2>"$fixture_dir/stderr" || status=$?
	if [ "$status" -ne 127 ] || [ -s "$fixture_dir/stdout" ] ||
		! grep -Fq -- "$expected" "$fixture_dir/stderr"; then
		printf 'FAIL: %s in %s (status %s), expected hint: %s\n' \
			"$command_name $*" "$directory" "$status" "$expected" >&2
		cat "$fixture_dir/stderr" >&2
		exit 1
	fi
	checks=$((checks + 1))
}

for command_name in python python3; do
	check standalone "$command_name" 'uv run --no-project python'
	check python "$command_name" 'uv run python'
	check 'python/nested directory' "$command_name" 'uv run python' -c 'print(1)'
	check locked "$command_name" 'uv run python'
	check standalone "$command_name" 'For temporary dependencies' -m pip install example
	check python "$command_name" 'uv add <package>' -m pip install example
	check standalone "$command_name" 'uv run --no-project python' -c 'import pip'
	check standalone "$command_name" 'uv run --no-project python' -m pipx
done
for command_name in pip pip3; do
	check standalone "$command_name" 'For temporary dependencies'
	check python "$command_name" 'uv add <package>'
done
check standalone pipx 'uvx'
check python node 'nix run nixpkgs#<package>'
check flake python 'nix develop'
check shell python 'nix-shell'
check flake pip 'nix develop'
check flake/python python 'uv run python'
check flake/python node 'nix develop'
check flake/python pipx 'nix develop'
check flake/repository python 'uv run --no-project python'
check flake/worktree python 'uv run --no-project python'

# Nix takes priority when both environments are declared at the same level.
touch "$fixture_dir/python/shell.nix"
check 'python/nested directory' python 'nix-shell'
check 'python/nested directory' python "shell.nix detected in $fixture_dir/python;"
check 'python/nested directory' python 'from that directory'
touch "$fixture_dir/python/flake.nix"
check python python 'nix develop'

printf 'Passed %s runtime guard checks.\n' "$checks"
