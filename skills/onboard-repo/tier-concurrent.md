# Tier: concurrent

Branches, PRs, worktrees and parallel orchestration runs. This file is
onboard's own view; the full rule set lives in git-commit's
`tier-concurrent.md` — read that before working in a concurrent repo.

- Work lands on feature branches; `main` changes through merges the
  owner makes when the line says `main protected`.
- A second concurrent effort gets its own worktree under
  `.scratch/worktrees/branches/<branch-dashed>`; subagent worktrees go
  under `.scratch/worktrees/subagents/`. Never run `checkout` in the
  main tree — HEAD must not flip under another agent.
- The orchestrator runs here — several runs at once, or a run beside a
  manual stream — and refuses under `main protected`.
- A merged branch gets no new effort.
