# Kai's dotfiles

![Screenshot of my shell prompt](/assets/screenshot.png)

Personal dotfiles for an Apple Silicon Mac, originally forked from
[Mathias Bynens' dotfiles](https://github.com/mathiasbynens/dotfiles).
Zsh is the primary interactive shell, with shared helpers for Bash.

## What's included

- Starship prompts, with a minimal configuration for VS Code and Cursor terminals.
- Standalone Zsh plugins tracked as Git submodules: fzf-tab, autosuggestions,
  history substring search, and syntax highlighting.
- Shell helpers and CLI tools including eza, bat, ripgrep, fzf, zoxide, and uv.
- Git, Ghostty, tmux, Vim, direnv, and Claude Code configuration.
- One set of global agent instructions, `codex/AGENTS.md`, linked to
  `~/.codex/AGENTS.md` and (through `claude/CLAUDE.md`) `~/.claude/CLAUDE.md`.
- Runtime guards that direct Python and JavaScript commands toward managed environments.
- Homebrew packages, macOS defaults, and a per-user audio-input service.

## First-time setup

Review the files before installing. `bootstrap.sh` replaces existing destination
files and directories with symlinks, so back up any configuration you want to keep.
The shell configuration assumes Homebrew is installed at `/opt/homebrew`.

1. Install Apple's Command Line Tools and [Homebrew](https://brew.sh/).
2. Clone the repository and install its packages:

   ```sh
   git clone --recurse-submodules https://github.com/li-kai/dotfiles.git
   cd dotfiles
   ./.macos/brew.sh
   ```

   `brew.sh` updates Homebrew metadata, installs missing Brewfile dependencies,
   and runs cleanup. Run `brew upgrade` separately when you want package upgrades.
   The Brewfile includes `gh` for GitHub authentication. It preserves Bitwarden's
   App Store installation when present.

3. Create `.gitconfig.local` in the repository before bootstrapping:

   ```gitconfig
   [user]
       name = Your Name
       email = you@example.com
       signingkey = /absolute/path/to/your/signing-key.pub
   ```

   This file is gitignored and will be linked to `~/.gitconfig.local`. Git commits
   use SSH signing by default. Configure a signing key, or add `[commit]` with
   `gpgsign = false` to this local file. Keep machine-specific Git settings here.

4. Preview and apply the symlinks:

   ```sh
   ./bootstrap.sh --dry-run
   ./bootstrap.sh
   ```

   Bootstrap initializes submodules, installs Starship if missing, installs
   nix-direnv if Nix is available, creates runtime guard links, and starts Git
   maintenance. Use `-f` to skip the installation confirmation.

5. Run `gh auth login` and open a new terminal.

If you cloned without submodules, run `git submodule update --init --recursive`.

## Local customization

Both interactive shells source these files in order:

- `~/.path`: local PATH additions.
- `~/.exports`, `~/.aliases`, `~/.functions`: shared configuration from this repository.
- `~/.extra`: personal settings and overrides; gitignored when stored in this repository.
- `~/.secrets`: API keys and other secrets; keep this outside the repository.

Edit the symlinked configuration in this checkout to version your changes.
Zsh plugins live under `.config/zsh/plugins`; no Oh My Zsh framework is required.

## Managed runtimes

Outside Nix development shells, PATH guards block direct Python, pip, Node, and
related runtime commands. Python execution always points to `uv run python`.
Dependency commands and other runtimes get suggestions based on the nearest
applicable project markers, stopping at repository boundaries. pip always points
to uv.

Apps and agents run commands without direnv's prompt hook, so they never load a
project's Nix environment themselves. Claude Code loads the whole environment
into its Bash commands with a hook on session start and on every directory
change. Elsewhere, under an allowed `.envrc`, the guards rerun the guarded
runtimes through `direnv exec`; other devShell tools stay unavailable there.

```sh
uv run python script.py                   # Python project
uv run --no-project python script.py      # Standalone script
uv add requests                          # Add a project dependency
uvx ruff check .                          # Run a Python tool
nix develop -c pnpm build                 # Run one command in a flake environment
nix-shell                                # Enter a shell.nix environment
```

Install Nix separately if you use Nix development environments. The direnv
configuration sources nix-direnv from `~/.nix-profile/share/nix-direnv/direnvrc`;
that integration requires Nix and nix-direnv. Bootstrap installs the latter when
Nix is available.

Useful shared helpers:

```sh
compsize README.md         # Compare installed gzip/brotli/zstd compressors
serve                     # Serve the current directory on 127.0.0.1:8000
serve -cors public 8080    # Serve public/ with CORS headers
serve --public . 8000     # Listen on all IPv4 interfaces
```

`serve` uses `uv run --no-project python`, so it works with runtime guards enabled
and skips Python project discovery. See [uv's command reference](https://docs.astral.sh/uv/reference/cli/#uv-run)
for interpreter selection behavior. `compsize` skips compressors that are not installed.

## macOS defaults and services

Review `.macos/settings.sh` before applying system preferences. To apply only defaults:

```sh
./.macos/settings.sh
```

The full installer also installs the audio service:

```sh
./.macos/install.sh
```

The audio agent keeps an Elgato Wave:3 selected as the default input. It can
also be installed independently; see its documentation for prerequisites,
diagnostics, and removal:

- [Audio input priority](.macos/services/audio-input-priority/README.md)

## Updating

From a clean checkout, run:

```sh
./update.sh
```

This pulls the repository and advances plugins to their latest upstream versions.
Review any changed submodule commits and commit the upgrades you want to retain.
Rerun bootstrap if new files need linking; rerun service installers after changing
service sources, since they install copies rather than symlinks.

To restore plugins to the versions recorded in the checkout:

```sh
git submodule update --init --recursive
```

Inspect plugin state with `git submodule status` and `git diff --submodule=log`.
Preserve any local plugin edits before resetting or upgrading them.

## Checks

Run the runtime guard and Claude Code Bash guard regression checks:

```sh
sh tests/runtime-guards.sh
bash tests/bash-guard.sh
```

## Thanks to…

- [Mathias Bynens](https://mathiasbynens.be/) and his [dotfiles repository](https://github.com/mathiasbynens/dotfiles)
- @ptb and [his _macOS Setup_ repository](https://github.com/ptb/mac-setup)
- [Ben Alman](http://benalman.com/) and his [dotfiles repository](https://github.com/cowboy/dotfiles)
- [Cătălin Mariș](https://github.com/alrra) and his [dotfiles repository](https://github.com/alrra/dotfiles)
- [Gianni Chiappetta](https://butt.zone/) for sharing his [amazing collection of dotfiles](https://github.com/gf3/dotfiles)
- [Jan Moesen](http://jan.moesen.nu/) and his [ancient `.bash_profile`](https://gist.github.com/1156154) + [shiny _tilde_ repository](https://github.com/janmoesen/tilde)
- Lauri ‘Lri’ Ranta for sharing [loads of hidden preferences](https://web.archive.org/web/20161104144204/http://osxnotes.net/defaults.html)
- [Matijs Brinkhuis](https://matijs.brinkhu.is/) and his [dotfiles repository](https://github.com/matijs/dotfiles)
- [Nicolas Gallagher](http://nicolasgallagher.com/) and his [dotfiles repository](https://github.com/necolas/dotfiles)
- [Sindre Sorhus](https://sindresorhus.com/)
- [Tom Ryder](https://sanctum.geek.nz/) and his [dotfiles repository](https://sanctum.geek.nz/cgit/dotfiles.git/about)
- [Kevin Suttle](http://kevinsuttle.com/) and his [dotfiles repository](https://github.com/kevinSuttle/dotfiles) and [macOS-Defaults project](https://github.com/kevinSuttle/macOS-Defaults), which aims to provide better documentation for [`~/.macos`](https://mths.be/macos)
- [Haralan Dobrev](https://hkdobrev.com/)
- Anyone who [contributed a patch](https://github.com/mathiasbynens/dotfiles/contributors) or [made a helpful suggestion](https://github.com/mathiasbynens/dotfiles/issues)
