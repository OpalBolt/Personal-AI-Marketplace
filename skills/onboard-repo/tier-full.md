# Tier: full

Branches, PRs, worktrees and the orchestrator. This file is onboard's
own view; the full rule set lives in git-commit's `tier-full.md` — read
that before working in a full-tier repo.

- Work lands on feature branches; `main` changes only through PRs the
  owner merges.
- A second concurrent effort gets its own worktree under
  `.scratch/worktrees/branches/<branch-dashed>`; subagent worktrees go
  under `.scratch/worktrees/subagents/`. Never run `checkout` in the
  main tree — HEAD must not flip under another agent.
- The orchestrator skill coordinates parallel efforts and refuses to
  work below `full`.
- A merged branch gets no new effort.
