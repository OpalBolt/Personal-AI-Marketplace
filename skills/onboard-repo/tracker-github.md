# Tracker: github

Opt-in tracker: efforts live as GitHub issues, slices stay in the repo.

- Needs GitHub credentials in any tier: `contents`, `pull-requests` and
  `issues` write — no merge or admin rights, humans merge. A permint
  Session supplies them; the `permint` skill says how an agent fetches one.
- The `token source` line in `.scratch/projectinfo.md` has two values.
  `none` opens no Session. `permint` makes the Launcher open one for the
  repo. Onboard writes `permint` for this tracker, never rewrites an
  owner-edited line, and reports an old `TODO(owner)` placeholder as a
  manual step — the gate fails closed on it.
- One issue per effort, slices refined in `.scratch/<effort>/`. Agents
  create, refine and comment on issues; they never close or delete one.

The full hybrid rules live in the `to-tickets` and `issue` skills'
`tracker-github.md` — read that before working issues in this repo.
