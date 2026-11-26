# Tier solo — subagent lanes on main

You are committing in a `solo` repo. One effort: the main agent's stream, with subagents
working disjoint file lanes — and all of it commits on `main`. There is no branch step, no
warn-and-branch, no escape hatch. The core's rules are all that apply.

Before committing, run `git branch --show-current` and confirm it says `main`. If it does
not, stop and reconcile with the owner before committing: a lane that drifted off `main`
mixes two efforts into one history.

The orchestrator refuses to run at this tier. The scratch tracker (the default) brings no
issue step. Tier and tracker are independent: a `solo` repo with the `github` tracker still
loads `tracker-github.md` through the pointer line in `SKILL.md`.
