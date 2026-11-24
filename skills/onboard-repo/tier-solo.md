# Tier: solo

The light tier. One agent, one checkout, work lands on `main`.

- No subagents. The agent does the whole task itself.
- Work and commit on `main` — there is no branch step.
- No issue-number step: commit messages carry no issue reference.

## Skip-lookup rule

`solo` with no branch protection leaves nothing else to know. An agent
needs nothing beyond the one-liner in `AGENTS.md`, so it never reads
`.scratch/projectinfo.md`.
