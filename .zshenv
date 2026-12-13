# Environment for every zsh: scripts, agents' commands and terminals alike.
# Keep it silent and free of process starts; interactive setup is in .zshrc.
typeset -U path PATH # Keeps later additions, such as direnv's, from duplicating.
[[ -r ~/.shell-paths ]] && source ~/.shell-paths
[[ -r ~/.exports ]] && source ~/.exports
