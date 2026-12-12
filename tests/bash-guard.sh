#!/usr/bin/env bash
# Regression checks for claude/hooks/bash-guard.sh: each case feeds a command
# to the hook and expects it to be blocked (exit 2) or allowed (exit 0).
# shellcheck disable=SC2016 # commands are literal text for the hook, not to expand

guard="$(cd -- "$(dirname -- "$0")/.." && pwd)/claude/hooks/bash-guard.sh"
checks=0 failures=0

expect() { # expect block|allow COMMAND
  local want=$1 command=$2 status
  jq -n --arg command "$command" '{tool_input: {command: $command}}' | "$guard" 2>/dev/null
  status=$?
  checks=$(( checks + 1 ))
  case $want:$status in
    block:2 | allow:0) ;;
    *) failures=$(( failures + 1 ))
       printf 'FAIL: expected %s, got exit %s: %s\n' "$want" "$status" "$command" >&2 ;;
  esac
}

nl=$'\n'

# curl: plain fetches are blocked however the command is spelled or placed.
expect block 'curl https://example.com'
expect block '/usr/bin/curl https://example.com'
expect block '\curl https://example.com'
expect block '"curl" https://example.com'
expect block "cd /tmp${nl}curl https://example.com"
expect block 'echo hi; curl -sSL https://example.com'
expect block 'true && curl https://example.com'
expect block 'echo "$(curl https://example.com)"'
expect block 'echo `curl https://example.com`'
expect block '(cd /tmp && curl https://example.com)'
expect block 'FOO=1 curl https://example.com'
expect block 'env -i curl https://example.com'
expect block 'timeout 10 curl https://example.com'
expect block 'xargs -I {} curl {}'
expect block 'curl https://example.com 2>/dev/null'
expect block "bash -c 'curl https://example.com'"
expect block "sh -ec 'curl https://example.com'"
expect block "eval 'curl https://example.com'"
expect block 'if true; then curl https://example.com; fi'
# ...but API calls, saved files and piped output are fine.
expect allow 'curl https://example.com | jq .'
expect allow 'curl -s https://example.com |& tee out'
expect allow 'curl -sSLo out.tar.gz https://example.com/a.tar.gz'
expect allow 'curl -O https://example.com/a.tar.gz'
expect allow 'curl --output out https://example.com'
expect allow 'curl https://example.com > out.html'
expect allow 'curl https://example.com &> out.log'
expect allow 'curl -X POST https://localhost:3000/api'
expect allow 'curl -H "Accept: application/json" https://example.com'
expect allow 'curl --data=x https://example.com'
expect allow 'curl -I https://example.com'
# Text that merely mentions curl is not a command.
expect allow 'echo "curl https://example.com"'
expect allow "echo 'a; curl https://example.com'"
expect allow 'grep -n curl README.md'
expect allow "echo hi # curl https://example.com"
expect allow "cat <<'EOF' > notes.txt${nl}curl https://example.com${nl}EOF"
expect allow "cat <<-EOF${nl}	curl https://example.com${nl}	EOF${nl}echo done"

# gh api: reads only.
expect allow 'gh api repos/o/r/pulls'
expect allow 'gh api -X GET search/issues -f q=repo:o/r'
expect allow 'gh api --method=get repos/o/r'
expect block 'gh api -X POST repos/o/r/issues'
expect block 'gh api -XDELETE repos/o/r'
expect block 'gh api --method PATCH repos/o/r'
expect block 'gh api repos/o/r/issues -f title=x'
expect block 'gh api repos/o/r/issues --field=title=x'
expect block 'gh api repos/o/r/issues --raw-field title=x'
expect block 'gh api repos/o/r/issues -Ftitle=x'
expect block 'gh api repos/o/r/issues --input body.json'
expect block "true${nl}gh api graphql -f query=x"
expect block '/opt/homebrew/bin/gh api -X PUT repos/o/r'
expect allow 'echo "gh api -X POST x"'

# Attribution in commits and pull requests.
expect block "git commit -m \"Fix bug${nl}${nl}Co-Authored-By: Claude <noreply@anthropic.com>\""
expect block "git commit -F - <<'EOF'${nl}Fix bug${nl}${nl}co-authored-by: claude${nl}EOF"
expect block "git -C repo commit -m \"\$(cat <<'EOF'${nl}Fix bug${nl}${nl}Generated with [Claude Code](https://claude.com)${nl}EOF${nl})\""
expect block 'gh pr create --body "Generated with Claude Code"'
expect allow "git commit -m \"Fix bug${nl}${nl}Co-Authored-By: Ada <ada@example.com>\""
expect allow "git commit -m \"\$(cat <<'EOF'${nl}Fix curl handling${nl}${nl}curl now retries.${nl}EOF${nl})\""
expect allow 'git log --grep "Generated with Claude Code"'

# pip and Python.
expect block 'pip install requests'
expect block 'pip3 install requests'
expect block 'sudo pip install requests'
expect block '/usr/bin/pip3 list'
expect block 'python -m pip install requests'
expect block 'python3.12 -m pip list'
expect block "python3 -c 'import json; print(json.load(open(\"a\")))'"
expect block "echo x | python3 -c 'import json,sys'"
expect allow 'uv pip install requests'
expect block 'uv run pip install requests'
expect block 'uv run --with requests python -m pip install x'
expect block 'uv run -m pip list'
expect block 'uv run --python 3.12 -- python3 -m pip list'
expect block 'uv run bash -c "pip install x"'
expect block 'python -m ensurepip'
expect allow 'uv run --with pip-tools pytest'
expect allow 'uv run grep pip README.md'
expect allow 'uv run python -m pytest'
expect allow 'uv run python -c "print(1)"'
expect allow "python3 -c 'print(\"jsonish\")'"
expect allow 'python3 script.py -m pip'
expect allow 'echo pip'

# Credential paths.
expect block 'cat ~/.ssh/id_ed25519'
expect block 'ls ~/.aws/'
expect block 'cat .env'
expect block 'cat server.pem'
expect allow 'cat .env.example'
expect allow 'node --env-file=.env app.js'
expect allow 'git status'

printf '%s of %s bash guard checks passed.\n' $(( checks - failures )) "$checks"
(( failures == 0 ))
