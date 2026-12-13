# Kai's dotfiles

![Screenshot of my shell prompt](/assets/screenshot.png)

Personal dotfiles for an Apple Silicon Mac, originally forked from
[Mathias Bynens' dotfiles](https://github.com/mathiasbynens/dotfiles).

## First-time setup

`bootstrap.sh` replaces existing files with symlinks, so back up anything you
want to keep.

1. Install Apple's Command Line Tools and [Homebrew](https://brew.sh/).
2. Clone the repository and install its packages:

   ```sh
   git clone --recurse-submodules https://github.com/li-kai/dotfiles.git
   cd dotfiles
   ./.macos/brew.sh
   ```

3. Create `.gitconfig.local` in the repository (gitignored, linked to
   `~/.gitconfig.local`). Commits are SSH-signed by default:

   ```gitconfig
   [user]
       name = Your Name
       email = you@example.com
       signingkey = /absolute/path/to/your/signing-key.pub
   ```

4. Preview and apply the symlinks, then run `gh auth login` and open a new terminal:

   ```sh
   ./bootstrap.sh --dry-run
   ./bootstrap.sh
   ```

Install Nix separately if you use Nix development environments; bootstrap then
adds nix-direnv.

## Local customization

Every zsh, including scripts and agents' commands, gets its PATH from
`.shell-paths` and its environment from the top of `.exports`; `.zshrc` is for
terminals only. Untracked, per-machine files:

- `~/.path`: local PATH additions, for every shell.
- `~/.extra`: personal terminal settings and overrides.
- `~/.secrets`: API keys and other secrets, for terminals only; keep this outside
  the repository.

## Managed runtimes

Outside Nix development shells, guards block direct Python, pip, Node, and
related commands and print what to run instead:

```sh
uv run python script.py                   # Python project
uv run --no-project python script.py      # Standalone script
uv add requests                           # Add a project dependency
uvx ruff check .                          # Run a Python tool
nix develop -c pnpm build                 # Run one command in a flake environment
nix-shell                                 # Enter a shell.nix environment
```

Claude Code loads each project's direnv environment into its Bash commands.

Shared helpers:

```sh
compsize README.md         # Compare installed gzip/brotli/zstd compressors
serve                      # Serve the current directory on 127.0.0.1:8000
serve -cors public 8080    # Serve public/ with CORS headers
serve --public . 8000      # Listen on all IPv4 interfaces
```

## macOS defaults and services

Review `.macos/settings.sh` before applying it. The full installer also
installs the audio service:

```sh
./.macos/settings.sh   # Defaults only
./.macos/install.sh    # Defaults and services
```

- [Audio input priority](.macos/services/audio-input-priority/README.md)

## Updating

```sh
./update.sh
```

This pulls the repository and advances plugins to their latest upstream versions;
commit the submodule upgrades you want to keep. Rerun bootstrap if new files need
linking, and the service installers after changing a service, since they install
copies.

## Checks

```sh
bash tests/tool-flavors.sh
```

Runs every test suite twice, with GNU tools first and with only macOS's own tools.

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
