# Tracker: scratch

The default tracker. Planning, slicing and tickets never leave the repo.

- Plans, specs and ticket files live under `.scratch/` — plain markdown,
  untracked.
- Nothing leaves the repo: no issues, no PR tooling, no `gh`.
- Progress is the files themselves — checklists in the plan or ticket
  file, kept current as work lands.

`scratch` pairs with any tier and needs no token of its own; at `full`
the tier still needs one for PRs, so the `token source` line in
`.scratch/projectinfo.md` follows the tier.
