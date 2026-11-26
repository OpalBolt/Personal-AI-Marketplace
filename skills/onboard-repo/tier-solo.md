# Tier: solo

The light tier. One effort — the main agent's stream, subagents in
disjoint file lanes — and work lands on `main`.

- Split the effort so every subagent owns disjoint files — never two
  agents editing the same file.
- Work and commit on `main` — there is no branch step.
- Run `git branch --show-current` before every commit and confirm it
  prints `main` — a stray branch means work went somewhere no one is
  watching.
- No issue-number step: commit messages carry no issue reference.
- The orchestrator refuses to run here.

## Skip-lookup rule

`solo` with no branch protection leaves nothing else to know. An agent
needs nothing beyond the one-liner in `AGENTS.md`, so it never reads
`.scratch/projectinfo.md`.
