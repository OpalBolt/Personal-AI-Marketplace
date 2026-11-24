# Tracker: github

Opt-in tracker: efforts live as GitHub issues, slices stay in the repo.

- Needs a token in any tier: `GH_TOKEN` with `contents`, `pull-requests`
  and `issues` write — no merge or admin rights, humans merge.
- The `token source` line in `.scratch/projectinfo.md` points at the
  owner's source — an env var or a file the owner exposes read-only.
  Onboard never writes or echoes a token; a missing one is a manual step.
- One issue per effort, slices refined in `.scratch/<effort>/`. Agents
  create, refine and comment on issues; they never close or delete one.

The full hybrid rules live in the `to-tickets` and `issue` skills'
`tracker-github.md` — read that before working issues in this repo.
