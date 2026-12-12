#!/usr/bin/env bash
# PreToolUse hook for the Bash tool: policy the permission rules can't express.
#
#   - gh api calls must be reads (GET)
#   - commits and pull requests carry no Claude attribution
#   - pip never runs, not even as python -m pip or under uv run; JSON goes through jq
#   - credential paths stay unread
#   - plain curl downloads go through WebFetch
#
# The command is read the way the shell reads it: quotes, escapes, comments,
# heredocs, $(...), `...`, subshells, and bash -c / eval scripts. Each simple
# command is then checked by the program it runs, so /usr/bin/curl, \curl and a
# curl on a later line are all seen. Exit 2 blocks the call and shows stderr to
# Claude; settings.json sets onFailure: block, so a crash or timeout blocks too.

# shellcheck disable=SC1003 # '\' is a literal backslash, not an escaped quote

export LC_ALL=C # byte-wise indexing keeps the lexer linear

CMD=$(jq -r '.tool_input.command // ""') || exit 1

block() { printf '%s\n' "$1" >&2; exit 2; }

has() {
  local word=$1 arg; shift
  for arg; do [[ $arg == "$word" ]] && return 0; done
  return 1
}

# ---------------------------------------------------------------------------
# Lexer. lex SCRIPT START CLOSER reads SCRIPT from START until CLOSER (")" or
# "`") or the end, passing each simple command to check, and sets LEX_END to
# where it stopped. Helpers below share lex's locals through dynamic scope.
# ---------------------------------------------------------------------------

lex() {
  local s=$1 i=$2 closer=$3 n=${#1} c q='' word='' inword=0 words=() heredocs=()

  while (( i < n )); do
    c=${s:i:1}
    if [[ $q == "'" ]]; then
      if [[ $c == "'" ]]; then q=''; else word+=$c; fi
    elif [[ $c == '\' ]]; then
      (( i++ ))
      [[ ${s:i:1} == $'\n' ]] || { word+=${s:i:1}; inword=1; }
    elif [[ $c == '$' && ${s:i+1:1} == '(' ]]; then
      lex "$s" $(( i + 2 )) ')'; i=$LEX_END; inword=1
    elif [[ $c == '`' ]]; then
      if [[ $closer == '`' ]]; then _end ''; LEX_END=$i; return; fi
      lex "$s" $(( i + 1 )) '`'; i=$LEX_END; inword=1
    elif [[ $q == '"' ]]; then
      if [[ $c == '"' ]]; then q=''; else word+=$c; fi
    else
      case $c in
        "'" | '"') q=$c; inword=1 ;;
        ' ' | $'\t') _word ;;
        $'\n') _end $'\n'; _skip_heredocs ;;
        ';') _end ';' ;;
        '&')
          case ${s:i+1:1} in
            '>') _redirect ;;
            '&') (( i++ )); _end '&&' ;;
            *) _end '&' ;;
          esac ;;
        '|')
          case ${s:i+1:1} in
            '|' | '&') (( i++ )); _end "|${s:i:1}" ;;
            *) _end '|' ;;
          esac ;;
        '(') _end '('; lex "$s" $(( i + 1 )) ')'; i=$LEX_END ;;
        ')') _end ')'; [[ $closer == ')' ]] && { LEX_END=$i; return; } ;;
        '>') _redirect ;;
        '<')
          _word
          if [[ ${s:i:3} == '<<<' ]]; then (( i += 2 ))
          elif [[ ${s:i:2} == '<<' ]]; then (( i++ )); _heredoc
          fi ;;
        '#')
          if (( inword )); then
            word+=$c
          else # comment: skip to the end of the line
            while (( i + 1 < n )) && [[ ${s:i+1:1} != $'\n' ]]; do (( i++ )); done
          fi ;;
        *) word+=$c; inword=1 ;;
      esac
    fi
    (( i++ ))
  done
  _end ''
  LEX_END=$n
}

_word() {
  if (( inword )); then words+=("$word"); fi
  word='' inword=0
}

_end() { # $1 is the operator that ended the simple command
  _word
  if (( ${#words[@]} )); then check "$1" "${words[@]}"; fi
  words=()
}

_redirect() { # at ">" or "&>": record the operator, with its fd, as one word
  local fd=''
  if (( inword )) && [[ $word =~ ^[0-9]+$ ]]; then fd=$word word='' inword=0; else _word; fi
  local op=$c
  while [[ ${s:i+1:1} == [\>\&\|] ]]; do (( i++ )); op+=${s:i:1}; done
  words+=("$fd$op")
}

_heredoc() { # after "<<": queue the delimiter; its body starts at the next newline
  local tabs=0 delimiter=''
  [[ ${s:i+1:1} == '-' ]] && { tabs=1; (( i++ )); }
  while [[ ${s:i+1:1} == [[:blank:]] ]]; do (( i++ )); done
  while (( i + 1 < n )); do
    case ${s:i+1:1} in
      [[:space:]] | ';' | '&' | '|' | '<' | '>' | '(' | ')') break ;;
      "'" | '"' | '\') ;;
      *) delimiter+=${s:i+1:1} ;;
    esac
    (( i++ ))
  done
  heredocs+=("$tabs$delimiter")
}

_skip_heredocs() { # at a newline: step over the bodies of queued heredocs
  local heredoc rest line
  for heredoc in "${heredocs[@]}"; do
    while (( i < n )); do
      rest=${s:i+1}; line=${rest%%$'\n'*}
      (( i += ${#line} + 1 ))
      [[ ${heredoc:0:1} == 1 ]] && line=${line#"${line%%[!$'\t']*}"}
      [[ $line == "${heredoc:1}" ]] && break
    done
  done
  heredocs=()
}

# ---------------------------------------------------------------------------
# Policy. check OP WORD... applies it to one simple command; OP is the operator
# that ended the command, so "curl ... | jq" counts as piped.
# ---------------------------------------------------------------------------

check() {
  local op=$1; shift
  # Step past assignments, keywords and wrappers to the program that runs.
  while (( $# )); do
    case $1 in
      [A-Za-z_]*=*) shift ;;
      '!' | '{' | if | then | elif | else | do | while | until | time | \
      builtin | caffeinate | command | env | exec | nice | nohup | sudo | timeout | xargs)
        shift
        while (( $# )) && [[ $1 == -* || $1 == '{}' || $1 =~ ^[0-9.]+[smhd]?$ ]]; do shift; done ;;
      *) break ;;
    esac
  done
  (( $# )) || return 0

  local name=${1##*/}; shift
  case $name in
    curl) check_curl "$op" "$@" ;;
    gh)
      case "${1-} ${2-}" in
        'api '*) shift; check_gh_api "$@" ;;
        'pr create' | 'pr edit' | 'pr comment') check_attribution ;;
      esac ;;
    git) has commit "$@" && check_attribution ;;
    pip | pip[0-9]*) block "pip is disabled here; use uv instead (uv pip install ..., uv add ..., or uv run --with <pkg> ...)." ;;
    python | python[0-9]*) check_python "$@" ;;
    uv) [[ ${1-} == run ]] && { shift; check_uv_run "$@"; } ;;
    bash | sh | zsh | dash) check_shell "$@" ;;
    eval) lex "$*" 0 '' ;;
  esac
  return 0
}

check_gh_api() { # gh sends fields as a POST body unless a method is given
  local method='' fields=0
  while (( $# )); do
    case $1 in
      -X | --method) method=${2-}; shift ;;
      -X*) method=${1#-X} ;;
      --method=*) method=${1#*=} ;;
      -f | -F | --field | --raw-field | --input) fields=1; shift ;;
      -f* | -F* | --field=* | --raw-field=* | --input=*) fields=1 ;;
    esac
    shift
  done
  (( fields )) && method=${method:-POST}
  [[ ${method:-GET} == [Gg][Ee][Tt] ]] ||
    block "gh api write operations (POST/PUT/PATCH/DELETE/input/fields) are blocked. Only read-only (GET) calls are allowed."
}

check_attribution() {
  local re='co-authored-by:[[:space:]]*claude|generated[[:space:]]with[[:space:]]\[?claude[[:space:]]code' found
  shopt -s nocasematch; [[ $CMD =~ $re ]]; found=$?; shopt -u nocasematch
  (( found )) || block "Attribution is disabled: remove the Co-Authored-By / Generated with Claude Code line."
}

check_python() { # python stops reading its own options at -m, -c or a script
  while (( $# )); do
    case $1 in
      -m)
        [[ ${2-} == pip || ${2-} == ensurepip ]] && block "python -m pip is disabled here; use uv instead (uv pip install ..., uv add ..., or uv run --with <pkg> ...)."
        return ;;
      -c)
        [[ ${2-} =~ (^|[^[:alnum:]_])json([^[:alnum:]_]|$) ]] && block "Use jq instead of python -c for JSON manipulation in shell."
        return ;;
      -*) shift ;;
      *) return ;;
    esac
  done
}

check_uv_run() { # uv run [OPTIONS] COMMAND: check COMMAND, or -m MODULE, as if run directly
  while (( $# )); do
    case $1 in
      -m | --module) check_python "$@"; return ;;
      -w | --with | --with-editable | --with-requirements | -p | --python | --project | \
      --directory | --package | --extra | --group | --only-group | --env-file | --index | \
      --default-index | -i | --index-url | --extra-index-url | -f | --find-links | \
      -P | --upgrade-package | -C | --config-setting | --cache-dir | --config-file | --color) shift 2 ;;
      --) shift; break ;;
      -*) shift ;;
      *) break ;;
    esac
  done
  (( $# )) && check '' "$@"
}

check_shell() { # sh -c SCRIPT: check the script's commands too
  while (( $# )); do
    case $1 in
      --*) shift ;;
      -*c*) lex "${2-}" 0 ''; return ;;
      -*) shift ;;
      *) return ;;
    esac
  done
}

check_curl() { # API calls, saved files and piped output are fine; plain fetches use WebFetch
  local op=$1 arg; shift
  [[ $op == '|' || $op == '|&' ]] && return
  for arg; do
    case $arg in
      --request* | --data* | --header* | --form* | --user | --user=* | --upload-file* | \
      --head | --output* | --remote-name* | '>'* | '1>'* | '&>'*) return ;;
      --*) ;;
      -*[XdHFuTIoO]*) return ;;
    esac
  done
  block "Use the WebFetch or WebSearch tool instead of curl."
}

# ---------------------------------------------------------------------------
# Credential paths are matched on the raw text, heredoc bodies included.
# Dotenv loader flags and .env.example templates are fine.
# ---------------------------------------------------------------------------

scan=$CMD
re='(^|[[:space:]])--env-file(-if-exists)?(=|[[:space:]]+)[^[:space:]]*\.env([^a-zA-Z0-9_]|$)|(^|[^a-zA-Z0-9_])\.env\.example([^a-zA-Z0-9_]|$)'
while [[ $scan =~ $re ]]; do scan=${scan//"${BASH_REMATCH[0]}"/}; done
re='\.ssh/|\.aws/|\.gnupg/|\.azure/|\.config/gcloud/|\.config/gh/|\.config/op/|\.config/age/|\.docker/config\.json|\.kube/config([ /]|$)|\.terraform\.d/|\.vault-token|\.cargo/credentials|\.sops\.yaml|\.(pem|key)([ "'"'"']|$)|[^a-zA-Z0-9](\.env|\.netrc|\.npmrc|\.pypirc)([^a-zA-Z0-9]|$)'
[[ $scan =~ $re ]] && block "Access to sensitive path blocked"

lex "$CMD" 0 ''
exit 0
