#!/usr/bin/env bash

# Check if we are in the right directory
cd "$(dirname "${BASH_SOURCE[0]}")" || exit;

# Check if we have commited all changes
# if [[ $(git status --porcelain) ]]; then
# 	echo "There are uncommited changes. Please commit or stash them before running this script."
# 	exit 1
# fi

while [[ $# -gt 0 ]]; do
	case "$1" in
		-f) FORCE=1 ;;
		-n|--dry-run) DRY_RUN=1 ;;
		*) echo "Usage: $0 [-f] [-n|--dry-run]" >&2
			echo "  -f           Force installation without confirmation" >&2
			echo "  -n,--dry-run Show what would be done without making changes" >&2
			echo "" >&2
			echo "For updating dotfiles and submodules, use: ./update.sh" >&2
			exit 1 ;;
	esac
	shift
done

# Ask for the administrator password upfront
if [ "$DRY_RUN" != "1" ]; then
	sudo -v
fi

_run() {
	if [ "$DRY_RUN" == "1" ]; then
		echo "[dry-run] $*"
	else
		"$@"
	fi
}

_link() {
	local source="$1" target="$2"
	if [ -L "$target" ] || [ -e "$target" ]; then
		_run rm -rf "$target"
	fi
	_run ln -sfv "$source" "$target"
}

function linkIt() {
	if [ "$DRY_RUN" == "1" ]; then
		echo "=== Dry run — no changes will be made ==="
		echo ""
	fi

	# Install starship prompt if not already installed
	if ! command -v starship &> /dev/null; then
		_run brew install starship
	fi

	# Install nix-direnv into the user Nix profile when Nix is available
	if command -v nix &> /dev/null; then
		if ! nix profile list --json 2>/dev/null | grep -q '"nix-direnv":'; then
			_run nix profile add nixpkgs#nix-direnv
		fi
	fi

	# Initialize and update git submodules for zsh plugins
	_run git submodule update --init --recursive

	# Symlink files and directories
	local paths
	paths=()
	while read -r path; do
		paths+=("$path")
	done < <(
		find "$(pwd)" \
			-mindepth 1 \
			-maxdepth 1 \
			-not -name assets \
			-not -name .git \
			-not -name .claude \
			-not -name .codex \
			-not -name .cache \
			-not -name .zcompdump \
			-not -name .DS_Store \
			-not -name .editorconfig \
			-not -name .gitmodules \
			-not -name "*.sh" \
			-not -name "*.md" \
			-not -name "*.txt" \
			2> /dev/null
	)
	for path in "${paths[@]}"; do
		if [ -d "$path" ] && [ -e "$path/.bootstrap-skip" ]; then
			continue
		fi
		relative_path=${path#"$(pwd)"/}
		if [[ "$relative_path" == claude || "$relative_path" == codex ]]; then
			# Agent folders: symlink their contents into ~/.claude/ or ~/.codex/,
			# which the tools also write their own state into.
			local agent_home="$HOME/.$relative_path"
			if [ -L "$agent_home" ]; then
				_run rm -f "$agent_home"
			fi
			_run mkdir -p "$agent_home"
			for item in "$path"/*; do
				target_name="$(basename "$item")"
				source_path="$item"
				if [ -d "$item" ]; then
					source_path="$item/"
				fi
				_link "$source_path" "$agent_home/$target_name"
			done
		elif [[ "$relative_path" == .config ]]; then
			# For .config folder, symlink its contents to ~/.config/
			_run mkdir -p "$HOME/.config"
			for item in "$path"/*; do
				target_name="$(basename "$item")"
				target_path="$HOME/.config/$target_name"

				source_path="$item"
				if [ -d "$item" ]; then
					source_path="$item/"
				fi

				_link "$source_path" "$target_path"
			done
		else
			source_path="$path"
			if [ -d "$path" ]; then
				source_path="$path/"
			fi

			_link "$source_path" "$HOME/$relative_path"
		fi
	done
}

setupRuntimeGuards() {
	local guard_dir="$HOME/bin/runtime-guards"
	local command_name
	local guarded_commands=(
		bun bunx corepack deno node nodejs npm npx
		pip pip3 pipx pnpm pnpx python python3 yarn yarnpkg
	)

	_run mkdir -p "$guard_dir"
	for command_name in "${guarded_commands[@]}"; do
		_run ln -sfn _runtime-guard "$guard_dir/$command_name"
	done
}

if [ "$DRY_RUN" == "1" ] || [ "$FORCE" == "1" ]; then
	linkIt
	setupRuntimeGuards
else
	read -r -p "This may overwrite existing files in your home directory. Are you sure? (y/n) " -n 1
	echo
	if [[ $REPLY =~ ^[Yy]$ ]]; then
		linkIt
		setupRuntimeGuards
	else
		echo "Installation cancelled."
		exit 0
	fi
fi

if [ "$DRY_RUN" != "1" ]; then
	echo ""
	echo "Setting up git maintenance..."
	# Register in the untracked local config first. Left to itself, `start`
	# appends this checkout's path to ~/.gitconfig, which is the tracked
	# .gitconfig of this repository.
	git maintenance register --config-file "$HOME/.gitconfig.local" 2>/dev/null
	if git maintenance start 2>/dev/null; then
		echo "Git maintenance started successfully"
	else
		echo "Note: Git maintenance requires git 2.30+. Skipping."
	fi
	echo ""
fi

unset linkIt

if [ "$DRY_RUN" != "1" ]; then
	echo ""
	echo "Post-install steps:"
	echo ""
	echo "1. Edit .gitconfig.local in the dotfiles repo with your personal git settings:"
	echo "   [user]"
	echo "       name = Your Name"
	echo "       email = your@email.com"
	echo "       signingkey = /path/to/your/key.pub"
	echo "   (This file is gitignored and symlinked to ~/.gitconfig.local)"
	echo ""
	echo "2. Download Efficient Compression Tool (ect):"
	echo "   https://github.com/fhanau/Efficient-Compression-Tool/releases"
	echo "   sudo mv ~/Downloads/ect /usr/local/bin/"
	echo ""
	echo "3. To enable git maintenance for specific repos, cd into them and run:"
	echo "   git maintenance register --config-file ~/.gitconfig.local"
	echo ""
	echo "Done. Reload your terminal to see the changes."
fi
