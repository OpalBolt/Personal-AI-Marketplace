# Tracker: github

Opt-in tracker: efforts live as GitHub issues, slices stay in the repo.

- Needs a Session token in any tier: `contents`, `pull-requests` and
  `issues` write — no merge or admin rights, humans merge.
- The `token source` line in `.scratch/projectinfo.md` has two values.
  `none` mints nothing. `scm-token` makes the Launcher mint a Session
  token outside the sandbox (docs/tokens.md). Onboard writes `scm-token`
  for this tracker, never rewrites an owner-edited line, and reports an
  old `TODO(owner)` placeholder as a manual step — the gate fails closed
  on it.
- One issue per effort, slices refined in `.scratch/<effort>/`. Agents
  create, refine and comment on issues; they never close or delete one.

The full hybrid rules live in the `to-tickets` and `issue` skills'
`tracker-github.md` — read that before working issues in this repo.
