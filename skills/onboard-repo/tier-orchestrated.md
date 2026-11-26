# Tier: orchestrated

One effort at a time: the main agent's stream — subagents on `main`,
each in its own file lane — or a single orchestration run holding the
repo exclusively.

- While an orchestration runs, the repo is the orchestrator's: it owns
  `main` and merges each slice back; nothing else commits.
- With no run in flight, work like `solo`: disjoint lanes, all on
  `main`, no branch step.
- Slices merge to `main` one by one; no long-lived branch exists.
- No issue-number step: commit messages carry no issue reference.

This file is onboard's own view; the commit-time rule set lives in
git-commit's `tier-orchestrated.md` — read that before working in an
orchestrated repo.
