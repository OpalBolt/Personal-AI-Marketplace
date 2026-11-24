# Tier: assisted

Subagents, all on `main`, each in its own file lane.

- Split the effort so every subagent owns disjoint files — never two
  agents editing the same file.
- Work and commit on `main`; there is no branch step.
- Run `git branch --show-current` before every commit and confirm it
  prints `main` — a stray branch means work went somewhere no one is
  watching.
- No issue-number step: commit messages carry no issue reference.
