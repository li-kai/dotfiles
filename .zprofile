# /etc/zprofile's path_helper moved macOS's directories first; put .zshenv's
# order back, with anything path_helper added last.
_shell_paths_login=1
[[ -r ~/.shell-paths ]] && source ~/.shell-paths
unset _shell_paths_login
