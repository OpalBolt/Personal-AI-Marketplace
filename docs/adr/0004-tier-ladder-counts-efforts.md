# The tier ladder counts efforts, not workflow weight

The old tiers — `solo`, `assisted`, `full` — graded how much process a repo
used, but the property the owner actually picks is how many efforts may run
at once. The ladder is now `solo` (one stream, subagent lanes on `main`),
`orchestrated` (one effort at a time; an orchestration run holds the repo
exclusively) and `concurrent` (many efforts, one branch each). `assisted`
and `full` retire on purpose: an old `AGENTS.md` line naming them stops
matching and forces a re-settle through `onboard-repo`, instead of silently
changing meaning under a live repo.

## Consequences

- The Workflow line's protection field is real now: `solo` and
  `orchestrated` always write `main open` (the orchestrator's merge-back
  needs it), `concurrent` picks via an onboard question, default
  `main open`.
- The orchestrator refuses under `main protected`; the `pr` skill's home is
  `concurrent` with the `github` tracker.
- The gh token check narrowed to tracker `github`; the tier dropped out of
  the trigger.
