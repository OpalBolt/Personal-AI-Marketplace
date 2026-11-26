# AGENTS.md

## Project overview

Markdown skills and shell scripts, no build step. `link.sh` stages `skills/` and each tool's agents through `~/.config/agents` into every tool's global config directory.

## Commands

- `./link.sh` — install skills and agents into all tools
- `test/check.sh` — shell and python syntax plus every `--selftest`; the
  pre-push hook runs it (once per clone: `pre-commit install`)
- `pre-commit run --all-files` — every hook by hand; the config is generated
  by `skills/setup-pre-commit/scripts/assemble.sh`, plus `.pre-commit-extra.yaml`

## Artifacts

- Artifact home: `.scratch/` — specs, tickets, maps, orchestrator topic dirs. Local markdown, untracked.

## Boundaries

### ✅ Always

- Write Conventional Commits (`feat(scope):`, `fix(scope):`, `refactor:`)
- After adding, renaming, or removing a skill or agent, ask the user to run `./link.sh` — the sandbox cannot write `~/.config/agents`, so the agent cannot run it
- Edit files with the edit tool; shell text tools (`sed`, `awk`, python
  heredocs) read, they do not write

### ⚠️ Ask first

- Add a new skill or agent
- Change `.mcp.json`

### 🚫 Never

- Commit `.env` or anything under `.scratch/` — plans and session artifacts stay untracked by design
- Edit skills in the linked global copies or the `~/.config/agents` stage — the stage is rebuilt from this repo on every run; edit the source here
- Run `git reset --hard`, `git checkout -- <path>`, or `git clean` — the tree
  can hold uncommitted user work. Discard with `git stash` and restore, or
  experiment in a worktree. Lost work: the session JSONL under
  `~/.pi/agent/sessions/` holds every edit call

## Code style

Prose and shell, KISS and human readable above all. Shell scripts use `set -euo pipefail`. Comments only for a non-obvious why, a workaround, or a hidden risk.
Workflow: orchestrated · tracker: scratch · main open · details: .scratch/projectinfo.md
