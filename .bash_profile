# PATH and environment shared with zsh, set after macOS path_helper.
_shell_paths_login=1
[ -r ~/.shell-paths ] && source ~/.shell-paths
unset _shell_paths_login
[ -r ~/.exports ] && source ~/.exports

# If not running interactively, don't do anything else
case $- in
    *i*) ;;
      *) return;;
esac

# Load shared dotfiles
for file in ~/.{aliases,functions,extra}; do
	[ -r "$file" ] && [ -f "$file" ] && source "$file"
done
unset file
[ -f ~/.secrets ] && source ~/.secrets

# Bash-specific history
HISTSIZE=5000
HISTFILESIZE=5000
HISTCONTROL=ignoreboth
shopt -s histappend nocaseglob cdspell checkwinsize

for option in autocd globstar; do
	shopt -s "$option" 2>/dev/null
done

# Tab completion for git alias
if type _git &>/dev/null; then
	complete -o default -o nospace -F _git g
fi

_cached_shell_init starship-full.bash "$HOMEBREW_PREFIX/bin/starship" -- "$HOMEBREW_PREFIX/bin/starship" init bash --print-full-init
_cached_shell_init zoxide.bash "$HOMEBREW_PREFIX/bin/zoxide" -- "$HOMEBREW_PREFIX/bin/zoxide" init bash
unset -f _cached_shell_init
