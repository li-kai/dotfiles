# Global agent instructions

Shared by Claude Code (`~/.claude/CLAUDE.md`) and Codex (`~/.codex/AGENTS.md`).
Project instructions take precedence over these.

## Runtimes

- Python goes through uv: `uv run python`, `uv add`, `uvx <tool>`. Never use pip.
- Outside Nix development shells, PATH guards block bare `python`, `pip`, `node`,
  `npm` and similar commands. Follow the hint the guard prints (`uv run`,
  `nix develop`, `nix-shell`) instead of working around it.
- Process JSON in the shell with `jq`, not inline Python.

## Git

- Never add AI attribution: no `Co-Authored-By` trailers or "Generated with" lines
  in commits or pull requests.
- Write commit subjects in the imperative, sentence case, without type prefixes
  (for example "Fix local serving with managed Python").
