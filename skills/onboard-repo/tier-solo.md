# Tier: solo

The light tier. One effort — the main agent's stream, subagents in
disjoint file lanes — and work lands on `main`.

- Split the effort so every subagent owns disjoint files — never two
  agents editing the same file.
- Work and commit on `main` — there is no branch step.
- Commit on the branch the tree is on. When
  `git branch --show-current` prints something other than `main`, name the
  branch in your reply — no stop, no branch step.
- No issue-number step: commit messages carry no issue reference.
- The orchestrator refuses to run here.

## Skip-lookup rule

`solo` with no branch protection leaves nothing else to know. An agent
needs nothing beyond the one-liner in `AGENTS.md`, so it never reads
`.scratch/projectinfo.md`.
